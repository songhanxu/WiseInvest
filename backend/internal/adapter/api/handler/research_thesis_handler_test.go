package handler

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
)

func TestParseThesisVerificationOutput(t *testing.T) {
	status, body := parseThesisVerificationOutput("[STATUS:intact]\n### 1. 基准与最新基本面对照\n营收同比增长 18%。")
	if status != "intact" || !strings.HasPrefix(body, "### 1.") {
		t.Fatalf("expected intact + markdown body, got %q / %q", status, body)
	}

	status2, body2 := parseThesisVerificationOutput("[STATUS:challenged]\n毛利率跌破阈值。")
	if status2 != "challenged" || body2 != "毛利率跌破阈值。" {
		t.Fatalf("expected challenged, got %q / %q", status2, body2)
	}

	status3, body3 := parseThesisVerificationOutput("无状态行直接返回正文")
	if status3 != "watch" || body3 != "无状态行直接返回正文" {
		t.Fatalf("expected default watch, got %q / %q", status3, body3)
	}
}

func TestResearchThesisRejectsCryptoAndUnauthenticated(t *testing.T) {
	gin.SetMode(gin.TestMode)
	h := NewResearchThesisHandler(nil, nil, nil, nil, logger.NewLogger())

	// Unauthenticated upsert rejected
	w1 := httptest.NewRecorder()
	c1, _ := gin.CreateTestContext(w1)
	c1.Request = httptest.NewRequest("PUT", "/api/v1/stocks/theses", strings.NewReader(`{"market":"us_stock","stock_code":"AAPL","bull_thesis":"生态壁垒"}`))
	c1.Request.Header.Set("Content-Type", "application/json")
	h.Upsert(c1)
	if w1.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 when unauthenticated, got %d", w1.Code)
	}

	// Crypto market rejected in validPublicStockMarket
	if validPublicStockMarket("crypto") {
		t.Fatal("crypto must not be accepted as a public stock market")
	}
	if !validPublicStockMarket("a_share") || !validPublicStockMarket("us_stock") || !validPublicStockMarket("hk_stock") {
		t.Fatal("expected a_share, us_stock, hk_stock to be valid public stock markets")
	}
}
