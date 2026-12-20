package handler

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/gin-gonic/gin"
	"github.com/songhanxu/wiseinvest/internal/domain/model"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/bitget"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/llm"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/search"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/skill"
	"gorm.io/gorm"
)

// ResearchThesisHandler manages user research thesis cards, AI thesis verification,
// devil's-advocate ("cold water") risk checks, and cross-market financial report cards.
type ResearchThesisHandler struct {
	db           *gorm.DB
	stockHandler *StockHandler
	llmClient    *llm.OpenAIClient
	searcher     search.Searcher
	aShareDetail *skill.AShareStockDetailSkill
	logger       *logger.Logger
}

func NewResearchThesisHandler(
	db *gorm.DB,
	stockHandler *StockHandler,
	llmClient *llm.OpenAIClient,
	searcher search.Searcher,
	log *logger.Logger,
) *ResearchThesisHandler {
	return &ResearchThesisHandler{
		db:           db,
		stockHandler: stockHandler,
		llmClient:    llmClient,
		searcher:     searcher,
		aShareDetail: skill.NewAShareStockDetailSkill(),
		logger:       log,
	}
}

func validPublicStockMarket(market string) bool {
	return market == "a_share" || market == "us_stock" || market == "hk_stock"
}

func normalizeThesisStockCode(market, rawCode, rawSymbol string) string {
	code := canonicalWatchCode(market, strings.TrimSpace(rawCode), strings.TrimSpace(rawSymbol))
	if market == "us_stock" || market == "hk_stock" {
		code = bitget.NormalizeCode(market, code)
	}
	return code
}

// List returns all saved research thesis cards for the authenticated user.
// GET /api/v1/stocks/theses?market=us_stock&code=AAPL
func (h *ResearchThesisHandler) List(c *gin.Context) {
	userID := c.GetUint("userID")
	if userID == 0 || h.db == nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "请先登录"})
		return
	}
	query := h.db.WithContext(c.Request.Context()).Where("user_id = ?", userID)
	if market := strings.TrimSpace(c.Query("market")); market != "" {
		if !validPublicStockMarket(market) {
			c.JSON(http.StatusBadRequest, gin.H{"error": "仅支持 A 股、港股与美股"})
			return
		}
		query = query.Where("market = ?", market)
		if rawCode := strings.TrimSpace(c.Query("code")); rawCode != "" {
			code := normalizeThesisStockCode(market, rawCode, rawCode)
			query = query.Where("stock_code = ?", code)
		}
	}
	var theses []model.ResearchThesis
	if err := query.Order("updated_at DESC, id DESC").Find(&theses).Error; err != nil {
		h.logger.WithField("error", err).Error("Failed to list research theses")
		c.JSON(http.StatusInternalServerError, gin.H{"error": "读取研究逻辑卡失败"})
		return
	}
	c.JSON(http.StatusOK, theses)
}

type upsertThesisRequest struct {
	Market        string   `json:"market" binding:"required"`
	StockCode     string   `json:"stock_code" binding:"required"`
	Symbol        string   `json:"symbol"`
	StockName     string   `json:"stock_name"`
	BullThesis    string   `json:"bull_thesis" binding:"required"`
	Invalidation  string   `json:"invalidation"`
	BaselinePrice *float64 `json:"baseline_price"`
	BaselinePE    *float64 `json:"baseline_pe"`
}

// Upsert creates or updates a user's research thesis card for one stock.
// PUT /api/v1/stocks/theses
func (h *ResearchThesisHandler) Upsert(c *gin.Context) {
	userID := c.GetUint("userID")
	if userID == 0 || h.db == nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "请先登录"})
		return
	}
	var req upsertThesisRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "请填写股票与核心关注理由"})
		return
	}
	market := strings.TrimSpace(req.Market)
	if !validPublicStockMarket(market) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "仅支持 A 股、港股与美股研究逻辑卡"})
		return
	}
	code := normalizeThesisStockCode(market, req.StockCode, req.Symbol)
	if code == "" || len(code) > 30 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "股票代码格式无效"})
		return
	}
	bull := strings.TrimSpace(req.BullThesis)
	invalidation := strings.TrimSpace(req.Invalidation)
	if bull == "" || utf8.RuneCountInString(bull) > 2000 || utf8.RuneCountInString(invalidation) > 2000 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "关注理由不能为空，且单段不超过 2000 字"})
		return
	}

	symbol := strings.TrimSpace(req.Symbol)
	if symbol == "" {
		symbol = code
	}
	name := strings.TrimSpace(req.StockName)
	if name == "" {
		name = symbol
	}

	var existing model.ResearchThesis
	err := h.db.WithContext(c.Request.Context()).
		Where("user_id = ? AND market = ? AND stock_code = ?", userID, market, code).
		First(&existing).Error
	exists := err == nil
	if err != nil && !errors.Is(err, gorm.ErrRecordNotFound) {
		h.logger.WithField("error", err).Error("Failed to query research thesis")
		c.JSON(http.StatusInternalServerError, gin.H{"error": "保存研究逻辑卡失败"})
		return
	}

	baselinePrice := existing.BaselinePrice
	if req.BaselinePrice != nil && *req.BaselinePrice > 0 && !math.IsNaN(*req.BaselinePrice) && !math.IsInf(*req.BaselinePrice, 0) {
		baselinePrice = *req.BaselinePrice
	} else if baselinePrice <= 0 && h.stockHandler != nil {
		qCtx, cancel := context.WithTimeout(c.Request.Context(), 4*time.Second)
		if quotes, qErr := h.stockHandler.watchlistQuotes(qCtx, market, []string{code}); qErr == nil && len(quotes) > 0 && quotes[0].CurrentPrice > 0 {
			baselinePrice = quotes[0].CurrentPrice
			if name == symbol && quotes[0].Name != "" {
				name = quotes[0].Name
			}
		}
		cancel()
	}

	var baselinePE *float64
	if req.BaselinePE != nil && *req.BaselinePE > 0 && !math.IsNaN(*req.BaselinePE) && !math.IsInf(*req.BaselinePE, 0) {
		v := *req.BaselinePE
		baselinePE = &v
	} else if exists {
		baselinePE = existing.BaselinePE
	}

	if exists {
		thesisChanged := existing.BullThesis != bull || existing.Invalidation != invalidation
		existing.Symbol = symbol
		existing.StockName = name
		existing.BullThesis = bull
		existing.Invalidation = invalidation
		existing.BaselinePrice = baselinePrice
		existing.BaselinePE = baselinePE
		if thesisChanged {
			existing.CheckStatus = "unverified"
		}
		if err := h.db.WithContext(c.Request.Context()).Save(&existing).Error; err != nil {
			h.logger.WithField("error", err).Error("Failed to update research thesis")
			c.JSON(http.StatusInternalServerError, gin.H{"error": "更新研究逻辑卡失败"})
			return
		}
		c.JSON(http.StatusOK, existing)
		return
	}

	created := model.ResearchThesis{
		UserID:        userID,
		Market:        market,
		StockCode:     code,
		Symbol:        symbol,
		StockName:     name,
		BullThesis:    bull,
		Invalidation:  invalidation,
		BaselinePrice: baselinePrice,
		BaselinePE:    baselinePE,
		CheckStatus:   "unverified",
	}
	if err := h.db.WithContext(c.Request.Context()).Create(&created).Error; err != nil {
		h.logger.WithField("error", err).Error("Failed to create research thesis")
		c.JSON(http.StatusInternalServerError, gin.H{"error": "创建研究逻辑卡失败"})
		return
	}
	c.JSON(http.StatusOK, created)
}

// Remove deletes a user's research thesis card.
// DELETE /api/v1/stocks/theses?market=us_stock&code=AAPL
func (h *ResearchThesisHandler) Remove(c *gin.Context) {
	userID := c.GetUint("userID")
	if userID == 0 || h.db == nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "请先登录"})
		return
	}
	market := strings.TrimSpace(c.Query("market"))
	rawCode := strings.TrimSpace(c.Query("code"))
	if market == "" || rawCode == "" {
		var body struct {
			Market    string `json:"market"`
			StockCode string `json:"stock_code"`
		}
		_ = c.ShouldBindJSON(&body)
		if market == "" {
			market = strings.TrimSpace(body.Market)
		}
		if rawCode == "" {
			rawCode = strings.TrimSpace(body.StockCode)
		}
	}
	if !validPublicStockMarket(market) || rawCode == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "请提供有效的市场和股票代码"})
		return
	}
	code := normalizeThesisStockCode(market, rawCode, rawCode)
	if err := h.db.WithContext(c.Request.Context()).
		Where("user_id = ? AND market = ? AND stock_code = ?", userID, market, code).
		Delete(&model.ResearchThesis{}).Error; err != nil {
		h.logger.WithField("error", err).Error("Failed to delete research thesis")
		c.JSON(http.StatusInternalServerError, gin.H{"error": "删除研究逻辑卡失败"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"message": "研究逻辑卡已删除"})
}

type stockActionRequest struct {
	Market    string `json:"market" binding:"required"`
	StockCode string `json:"stock_code" binding:"required"`
	Name      string `json:"name"`
}

// VerifyThesis checks the user's saved research thesis against live market data,
// financial reports/fundamentals, and recent news.
// POST /api/v1/stocks/theses/check
func (h *ResearchThesisHandler) VerifyThesis(c *gin.Context) {
	userID := c.GetUint("userID")
	if userID == 0 || h.db == nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "请先登录"})
		return
	}
	if h.llmClient == nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "AI 研究服务暂不可用"})
		return
	}
	var req stockActionRequest
	if err := c.ShouldBindJSON(&req); err != nil || !validPublicStockMarket(strings.TrimSpace(req.Market)) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "请提供有效的市场和股票代码"})
		return
	}
	market := strings.TrimSpace(req.Market)
	code := normalizeThesisStockCode(market, req.StockCode, req.StockCode)

	var thesis model.ResearchThesis
	if err := h.db.WithContext(c.Request.Context()).
		Where("user_id = ? AND market = ? AND stock_code = ?", userID, market, code).
		First(&thesis).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			c.JSON(http.StatusNotFound, gin.H{"error": "尚未保存该股票的研究逻辑卡，请先添加关注理由"})
			return
		}
		c.JSON(http.StatusInternalServerError, gin.H{"error": "读取研究逻辑卡失败"})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), 90*time.Second)
	defer cancel()

	evidence := h.gatherStockEvidence(ctx, market, code, thesis.StockName)
	baselineNote := "未记录基准价"
	if thesis.BaselinePrice > 0 {
		baselineNote = fmt.Sprintf("%.2f", thesis.BaselinePrice)
	}
	if thesis.BaselinePE != nil && *thesis.BaselinePE > 0 {
		baselineNote += fmt.Sprintf("（基准 PE %.2f）", *thesis.BaselinePE)
	}

	systemPrompt := `你是严谨客观的个人投研笔记核对助手。用户将提供他过去记录的一张「研究逻辑卡」（包含关注理由与证伪条件）以及当前最新的公开行情、财务指标与新闻摘要。
你的任务是客观核对最新公开证据是否支撑或动摇了用户当初写下的研究逻辑。
第一行必须严格输出以下三种状态标记之一（独占一行）：
[STATUS:intact]（代表核心逻辑仍在兑现或维持）
[STATUS:watch]（代表出现边际分歧或数据待验证，需重点观察）
[STATUS:challenged]（代表已触发或接近用户设定的证伪红线，逻辑动摇）

从第二行起，用简洁清晰的 Markdown（350–650 字）按以下三节输出：
### 1. 基准与最新基本面对照
对比记录基准与当前价格/估值/最新财务表现（仅使用输入中的可验证数字，缺失项注明暂无，严禁编造）。
### 2. 关注理由与证伪红线核查
逐条对照用户的「关注理由」和「证伪条件」，指出哪些有数据支撑、哪些出现反例或不确定性。
### 3. 下一步跟踪指标
给出下一季度最应盯紧的 1–2 个公开财务或经营指标。
合规要求：严禁给出任何买入、卖出、加仓、减仓或止损建议，结尾附“*仅供个人公开资料研读与逻辑复盘参考，不构成投资建议。*”。`

	userPrompt := fmt.Sprintf(
		"股票：%s（%s · %s）\n记录时间：%s\n记录时基准：%s\n用户关注理由：%s\n用户设定证伪条件：%s\n\n【当前公开数据与资讯】\n%s",
		thesis.StockName, thesis.Symbol, marketDisplayLabel(market),
		thesis.CreatedAt.Format("2006-01-02"),
		baselineNote,
		thesis.BullThesis,
		 emptyFallback(thesis.Invalidation, "（未填写显式证伪条件，请根据关注理由反推潜在失效风险）"),
		evidence,
	)

	resp, err := h.llmClient.CreateChatCompletion(ctx, llm.ChatCompletionRequest{
		Messages: []llm.ChatMessage{
			{Role: "system", Content: systemPrompt},
			{Role: "user", Content: userPrompt},
		},
		Temperature: 0.3,
		MaxTokens:   1800,
	})
	if err != nil || strings.TrimSpace(resp.Content) == "" {
		h.logger.WithField("error", err).Error("Thesis verification LLM call failed")
		c.JSON(http.StatusBadGateway, gin.H{"error": "AI 逻辑核对暂时失败，请稍后重试"})
		return
	}

	status, summary := parseThesisVerificationOutput(resp.Content)
	now := time.Now()
	thesis.CheckStatus = status
	thesis.CheckSummary = summary
	thesis.CheckedAt = &now

	if err := h.db.WithContext(ctx).Save(&thesis).Error; err != nil {
		h.logger.WithField("error", err).Error("Failed to persist thesis verification result")
	}
	c.JSON(http.StatusOK, thesis)
}

// ColdWaterRiskCheck runs a devil's-advocate ("泼冷水排雷") risk audit on any public stock.
// POST /api/v1/stocks/risk-check
func (h *ResearchThesisHandler) ColdWaterRiskCheck(c *gin.Context) {
	if h.llmClient == nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "AI 研究服务暂不可用"})
		return
	}
	var req stockActionRequest
	if err := c.ShouldBindJSON(&req); err != nil || !validPublicStockMarket(strings.TrimSpace(req.Market)) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "请提供有效的市场（A 股/港股/美股）与股票代码"})
		return
	}
	market := strings.TrimSpace(req.Market)
	code := normalizeThesisStockCode(market, req.StockCode, req.StockCode)
	if code == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "股票代码无效"})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), 90*time.Second)
	defer cancel()

	name := strings.TrimSpace(req.Name)
	if name == "" {
		name = code
	}
	evidence := h.gatherStockEvidence(ctx, market, code, name)

	systemPrompt := `你是慧投的「反方排雷研究员（魔鬼代言人）」，职责是在个人研究者对某只股票产生兴趣时帮他“泼盆冷水”，克服确认偏误。
请仅基于提供的公开行情、财务指标与资讯线索（严禁捏造未提供的财务数字），用犀利、克制、讲证据的中文（450–800 字）按以下四个小标题输出：
### 1. 估值与市场预期透支风险
审视当前估值倍数、近期涨幅及市场乐观预期是否已充分计价，在什么假设落空时会出现估值压缩。
### 2. 财务含金量与经营隐患
排查盈利持续性、现金流匹配度、毛利率/费用压力、负债或一次性损益等潜在薄弱环节（若某项报表科目未提供，指出应去季报重点核查哪个科目）。
### 3. 行业竞争与外部逆风
梳理同业竞争加剧、技术路线替代、客户集中度、宏观/汇率或政策层面的逆风因素。
### 4. 两个核心证伪信号
明确给出未来 1–2 个财报季最该警惕的定量/定性恶化信号（方便用户写入自己的研究逻辑卡）。
合规要求：严禁给出任何买入、卖出、做空或仓位操作指令，结尾注明“*以上为反方风险审视视角，仅供公开资料研读参考，不构成任何投资建议。*”。`

	userPrompt := fmt.Sprintf("请对 **%s（%s · %s）** 进行反方风险排雷审视。\n\n【最新公开数据与资讯】\n%s", name, code, marketDisplayLabel(market), evidence)

	resp, err := h.llmClient.CreateChatCompletion(ctx, llm.ChatCompletionRequest{
		Messages: []llm.ChatMessage{
			{Role: "system", Content: systemPrompt},
			{Role: "user", Content: userPrompt},
		},
		Temperature: 0.4,
		MaxTokens:   2000,
	})
	if err != nil || strings.TrimSpace(resp.Content) == "" {
		h.logger.WithField("error", err).Error("ColdWaterRiskCheck LLM call failed")
		c.JSON(http.StatusBadGateway, gin.H{"error": "风险排雷生成失败，请稍后重试"})
		return
	}

	c.JSON(http.StatusOK, gin.H{
		"market":       market,
		"stock_code":   code,
		"name":         name,
		"generated_at": time.Now().Format(time.RFC3339),
		"content":      strings.TrimSpace(resp.Content),
	})
}

// FinancialCheckup generates a structured "财报与基本面成绩单" across A-share, HK-stock, and US-stock.
// POST /api/v1/stocks/financial-checkup
func (h *ResearchThesisHandler) FinancialCheckup(c *gin.Context) {
	if h.llmClient == nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "AI 研究服务暂不可用"})
		return
	}
	var req stockActionRequest
	if err := c.ShouldBindJSON(&req); err != nil || !validPublicStockMarket(strings.TrimSpace(req.Market)) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "请提供有效的市场（A 股/港股/美股）与股票代码"})
		return
	}
	market := strings.TrimSpace(req.Market)
	code := normalizeThesisStockCode(market, req.StockCode, req.StockCode)
	if code == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "股票代码无效"})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), 90*time.Second)
	defer cancel()

	name := strings.TrimSpace(req.Name)
	if name == "" {
		name = code
	}
	evidence := h.gatherStockEvidence(ctx, market, code, name)

	systemPrompt := `你是严谨的上市公司财务与基本面研究员。请基于提供的最新公开财务指标、申报数据与业绩资讯（严禁编造输入中不存在的精确财务数字；若某指标缺失请如实说明），为个人研究者输出一份清晰好读的「财报与基本面成绩单」（500–850 字）：
### 1. 最新业绩与估值成绩单
梳理最近披露期的核心营收/盈利表现及当前 PE/PB/市值所处水平，回答“近期主业增长是加速还是放缓”。
### 2. 增长驱动力与盈利质量
区分增长来自核心业务量价齐升，还是费用压缩/非经常性因素；核对现金流与资产负债稳健度。
### 3. 多空分歧与下季必看指标
客观列出【支撑基本面的亮点（2-3条）】、【主要经营与估值隐患（2-3条）】，以及【下一份财报最值得跟踪的 1-2 个核心指标】。
合规要求：严禁给出任何买入、卖出、持有或目标价建议，结尾注明“*基于公开披露信息整理，仅供个人研究参考，不构成任何投资建议。*”。`

	userPrompt := fmt.Sprintf("请生成 **%s（%s · %s）** 的财报与基本面成绩单。\n\n【最新公开财务数据与资讯】\n%s", name, code, marketDisplayLabel(market), evidence)

	resp, err := h.llmClient.CreateChatCompletion(ctx, llm.ChatCompletionRequest{
		Messages: []llm.ChatMessage{
			{Role: "system", Content: systemPrompt},
			{Role: "user", Content: userPrompt},
		},
		Temperature: 0.3,
		MaxTokens:   2200,
	})
	if err != nil || strings.TrimSpace(resp.Content) == "" {
		h.logger.WithField("error", err).Error("FinancialCheckup LLM call failed")
		c.JSON(http.StatusBadGateway, gin.H{"error": "财报成绩单生成失败，请稍后重试"})
		return
	}

	c.JSON(http.StatusOK, gin.H{
		"market":       market,
		"stock_code":   code,
		"name":         name,
		"generated_at": time.Now().Format(time.RFC3339),
		"content":      strings.TrimSpace(resp.Content),
	})
}

func (h *ResearchThesisHandler) gatherStockEvidence(ctx context.Context, market, code, name string) string {
	var (
		wg            sync.WaitGroup
		quoteText     string
		fundText      string
		aShareValText string
		newsText      string
	)

	evCtx, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()

	if h.stockHandler != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if quotes, err := h.stockHandler.watchlistQuotes(evCtx, market, []string{code}); err == nil && len(quotes) > 0 {
				q := quotes[0]
				quoteText = fmt.Sprintf("参考价格：%.2f %s（涨跌幅 %+.2f%%，最高 %.2f，最低 %.2f）",
					q.CurrentPrice, emptyFallback(q.Currency, marketCurrency(market)), q.ChangePercent, q.High, q.Low)
			}
		}()

		if h.stockHandler.fundamentals != nil {
			wg.Add(1)
			go func() {
				defer wg.Done()
				fund := h.stockHandler.fundamentals.Fetch(evCtx, market, code)
				if raw, err := json.Marshal(fund); err == nil {
					fundText = string(raw)
				}
			}()
		}
	}

	if market == "a_share" && h.aShareDetail != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if res, err := h.aShareDetail.Execute(evCtx, map[string]interface{}{"codes": code}); err == nil && res != nil {
				aShareValText = strings.TrimSpace(fmt.Sprintf("%v", res))
			}
		}()
	}

	if h.searcher != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			searchQuery := fmt.Sprintf("%s %s 最新财报 业绩 公告 风险", name, code)
			if results, err := h.searcher.Search(evCtx, searchQuery, 5); err == nil && len(results) > 0 {
				var sb strings.Builder
				for i, r := range results {
					fmt.Fprintf(&sb, "%d. %s — %s（来源：%s）\n", i+1, r.Title, r.Snippet, r.URL)
				}
				newsText = sb.String()
			}
		}()
	}

	wg.Wait()

	var out strings.Builder
	fmt.Fprintf(&out, "核验日期：%s\n", time.Now().In(time.FixedZone("Asia/Shanghai", 8*3600)).Format("2006-01-02"))
	if quoteText != "" {
		fmt.Fprintf(&out, "最新行情：%s\n", quoteText)
	}
	if aShareValText != "" {
		fmt.Fprintf(&out, "A股实时估值与市值指标：\n%s\n", aShareValText)
	}
	if fundText != "" {
		fmt.Fprintf(&out, "结构化财务与财报披露数据：%s\n", fundText)
	}
	if newsText != "" {
		fmt.Fprintf(&out, "近期公开财报与新闻线索：\n%s\n", newsText)
	}
	return out.String()
}

func parseThesisVerificationOutput(raw string) (string, string) {
	trimmed := strings.TrimSpace(raw)
	status := "watch"
	lines := strings.SplitN(trimmed, "\n", 2)
	first := strings.ToLower(strings.TrimSpace(lines[0]))
	switch {
	case strings.Contains(first, "status:intact"):
		status = "intact"
	case strings.Contains(first, "status:challenged"):
		status = "challenged"
	case strings.Contains(first, "status:watch"):
		status = "watch"
	default:
		return status, trimmed
	}
	body := ""
	if len(lines) > 1 {
		body = strings.TrimSpace(lines[1])
	}
	if body == "" {
		body = trimmed
	}
	return status, body
}

func marketDisplayLabel(market string) string {
	switch market {
	case "a_share":
		return "A 股"
	case "us_stock":
		return "美股"
	case "hk_stock":
		return "港股"
	default:
		return market
	}
}

func marketCurrency(market string) string {
	switch market {
	case "a_share":
		return "CNY"
	case "hk_stock":
		return "HKD"
	default:
		return "USD"
	}
}

func emptyFallback(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return v
}
