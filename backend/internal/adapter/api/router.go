package api

import (
	"time"

	"github.com/gin-gonic/gin"
	"github.com/songhanxu/wiseinvest/internal/adapter/api/handler"
	"github.com/songhanxu/wiseinvest/internal/adapter/api/middleware"
	"github.com/songhanxu/wiseinvest/internal/application/service"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/auth"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
)

// NewRouter creates a new HTTP router
func NewRouter(
	conversationService *service.ConversationService,
	authHandler *handler.AuthHandler,
	deviceHandler *handler.DeviceHandler,
	stockHandler *handler.StockHandler,
	thesisHandler *handler.ResearchThesisHandler,
	alertHandler *handler.PriceAlertHandler,
	jwtSvc *auth.JWTService,
	logger *logger.Logger,
	allowedOrigins []string,
) *gin.Engine {
	gin.SetMode(gin.ReleaseMode)
	stockHandler.WSHub().SetAllowedOrigins(allowedOrigins)

	router := gin.New()
	if err := router.SetTrustedProxies([]string{"127.0.0.1", "::1", "172.16.0.0/12"}); err != nil {
		logger.WithField("error", err).Warn("Failed to set trusted proxies")
	}
	router.Use(middleware.Logger(logger))
	router.Use(middleware.Recovery(logger))
	router.Use(middleware.BodySizeLimit(2 << 20)) // 2MB max request body
	router.Use(middleware.CORS(allowedOrigins...))

	router.GET("/health", func(c *gin.Context) {
		c.JSON(200, gin.H{"status": "ok", "service": "wiseinvest-api"})
	})

	v1 := router.Group("/api/v1")
	{
		// ── Auth (public) ─────────────────────────────────────────────────
		authGroup := v1.Group("/auth")
		{
			authGroup.POST("/register", authHandler.Register)
			authGroup.POST("/login", authHandler.Login)
			authGroup.POST("/password/reset", authHandler.ResetPassword)
			authGroup.POST("/email/send-code", authHandler.SendEmailCode)
			authGroup.POST("/email/login", authHandler.EmailLogin)
			authGroup.POST("/wechat/login", authHandler.WeChatLogin)
			authGroup.POST("/wechat/miniprogram/login", authHandler.MiniProgramLogin)
			authGroup.POST("/phone/send-code", authHandler.SendPhoneCode)
			authGroup.POST("/phone/login", authHandler.PhoneLogin)
		}

		// ── Auth (requires token) ─────────────────────────────────────────
		authProtected := v1.Group("/auth")
		authProtected.Use(middleware.Auth(jwtSvc))
		{
			authProtected.POST("/phone/bind", authHandler.BindPhone)
			authProtected.POST("/email/bind", authHandler.BindEmail)
			authProtected.GET("/me", authHandler.GetMe)
			authProtected.POST("/refresh", authHandler.RefreshSession)
			authProtected.DELETE("/account", authHandler.DeleteAccount)
		}

		// ── Agents (public) ───────────────────────────────────────────────
		conversationHandler := handler.NewConversationHandler(conversationService, logger)
		v1.GET("/agents", conversationHandler.GetAvailableAgents)

		// ── Stock Market Data (public — no auth needed) ─────────────────
		stocks := v1.Group("/stocks")
		{
			stocks.GET("/indices", stockHandler.GetIndices)
			stocks.GET("/search", stockHandler.SearchStocks)
			stocks.GET("/quote", stockHandler.GetStockQuote)
			stocks.GET("/fundamentals", stockHandler.GetFundamentals)
			stocks.GET("/kline", stockHandler.GetKLineData)
			stocks.GET("/news", stockHandler.GetStockNews)
			stocks.POST("/news/batch", stockHandler.GetBatchNews)
			stocks.GET("/analysis/conclusion", stockHandler.GetAnalysisConclusion)
			stocks.GET("/analysis/cached", stockHandler.GetCachedAnalysis)
		}

		// ── WebSocket (public — real-time market data push) ──────────────
		v1.GET("/ws", stockHandler.WSHub().HandleWS)

		// ── Protected API ─────────────────────────────────────────────────
		protected := v1.Group("")
		protected.Use(middleware.Auth(jwtSvc))
		{
			// LLM-backed stock research & news enhancement (auth + per-user rate limit)
			llmStocks := protected.Group("/stocks")
			llmStocks.Use(middleware.RateLimit(30, time.Minute))
			{
				llmStocks.GET("/news/enhance", stockHandler.EnhanceNewsItem)
				llmStocks.POST("/news/enhance/batch", stockHandler.EnhanceBatchNews)
				llmStocks.POST("/analysis/enhance", stockHandler.EnhanceAnalysis)
				llmStocks.POST("/analysis/batch-conclusion", stockHandler.BatchAnalysisConclusion)
				llmStocks.POST("/analysis/batch-enhance", stockHandler.BatchEnhanceAnalysis)
			}
			// Device token registration for push notifications
			devices := protected.Group("/devices")
			{
				devices.POST("/token", deviceHandler.RegisterToken)
			}

			conversations := protected.Group("/conversations")
			{
				conversations.POST("", conversationHandler.CreateConversation)
				conversations.GET("/:id", conversationHandler.GetConversation)
				conversations.GET("/user/:userId", conversationHandler.GetUserConversations)
				conversations.DELETE("/:id", conversationHandler.DeleteConversation)
			}

			messages := protected.Group("/messages")
			messages.Use(middleware.RateLimit(20, time.Minute))
			{
				messages.POST("", conversationHandler.SendMessage)
				messages.POST("/stream", conversationHandler.SendMessageStream)

				// Multi-agent roundtable (慧投圆桌)
				groupChatHandler := handler.NewGroupChatHandler(conversationService, logger)
				messages.POST("/group-chat/stream", groupChatHandler.SendGroupChatStream)
			}

			// ── Watchlist, Research Theses & Price Alerts (requires auth, bound to UserID) ──
			protected.GET("/price-alerts", alertHandler.List)
			protected.PUT("/price-alerts/settings", alertHandler.Settings)
			protected.PUT("/price-alerts", alertHandler.Save)
			protected.DELETE("/price-alerts", alertHandler.Remove)
			watchlist := protected.Group("/stocks")
			{
				watchlist.GET("/watchlist", stockHandler.GetWatchlist)
				watchlist.GET("/watchlist/all", stockHandler.GetAllWatchlist)
				watchlist.POST("/watchlist", stockHandler.AddToWatchlist)
				watchlist.DELETE("/watchlist", stockHandler.RemoveFromWatchlist)
				watchlist.GET("/watchlist/filing-insights", stockHandler.GetFilingInsights)
				watchlist.POST("/watchlist/filing-insights/refresh", middleware.RateLimit(10, time.Minute), stockHandler.RefreshFilingInsights)

				if thesisHandler != nil {
					watchlist.GET("/theses", thesisHandler.List)
					watchlist.PUT("/theses", thesisHandler.Upsert)
					watchlist.DELETE("/theses", thesisHandler.Remove)
					watchlist.POST("/theses/check", middleware.RateLimit(15, time.Minute), thesisHandler.VerifyThesis)
					watchlist.POST("/risk-check", middleware.RateLimit(15, time.Minute), thesisHandler.ColdWaterRiskCheck)
					watchlist.POST("/financial-checkup", middleware.RateLimit(15, time.Minute), thesisHandler.FinancialCheckup)
				}
			}
		}
	}

	return router
}
