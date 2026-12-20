package middleware

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
)

func TestCORSAllowlist(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(CORS("https://hanxusong.asia", "http://localhost:5173", "*"))
	r.GET("/ping", func(c *gin.Context) { c.String(200, "pong") })

	// Allowed origin gets exact echo + credentials
	req := httptest.NewRequest("GET", "/ping", nil)
	req.Header.Set("Origin", "https://hanxusong.asia")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	if got := w.Header().Get("Access-Control-Allow-Origin"); got != "https://hanxusong.asia" {
		t.Fatalf("expected exact origin echo, got %q", got)
	}
	if got := w.Header().Get("Access-Control-Allow-Credentials"); got != "true" {
		t.Fatalf("expected Allow-Credentials=true, got %q", got)
	}

	// Disallowed origin gets no Access-Control-Allow-Origin
	req2 := httptest.NewRequest("GET", "/ping", nil)
	req2.Header.Set("Origin", "https://evil.example")
	w2 := httptest.NewRecorder()
	r.ServeHTTP(w2, req2)
	if got := w2.Header().Get("Access-Control-Allow-Origin"); got != "" {
		t.Fatalf("expected no ACAO for untrusted origin, got %q", got)
	}
}

func TestRateLimit(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(RateLimit(2, time.Minute))
	r.GET("/test", func(c *gin.Context) { c.String(200, "ok") })

	for i := 0; i < 2; i++ {
		w := httptest.NewRecorder()
		req := httptest.NewRequest("GET", "/test", nil)
		req.RemoteAddr = "1.2.3.4:1234"
		r.ServeHTTP(w, req)
		if w.Code != http.StatusOK {
			t.Fatalf("request %d expected 200, got %d", i+1, w.Code)
		}
	}

	w := httptest.NewRecorder()
	req := httptest.NewRequest("GET", "/test", nil)
	req.RemoteAddr = "1.2.3.4:1234"
	r.ServeHTTP(w, req)
	if w.Code != http.StatusTooManyRequests {
		t.Fatalf("3rd request expected 429, got %d", w.Code)
	}
}

func TestRateLimitPerAuthenticatedUser(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(func(c *gin.Context) {
		if uid := c.GetHeader("X-Test-UID"); uid == "1" {
			c.Set("userID", uint(1))
		} else if uid == "2" {
			c.Set("userID", uint(2))
		}
		c.Next()
	})
	r.Use(RateLimit(1, time.Minute))
	r.GET("/llm", func(c *gin.Context) { c.String(200, "ok") })

	// User 1 first request succeeds
	w1 := httptest.NewRecorder()
	req1 := httptest.NewRequest("GET", "/llm", nil)
	req1.RemoteAddr = "10.0.0.1:1111"
	req1.Header.Set("X-Test-UID", "1")
	r.ServeHTTP(w1, req1)
	if w1.Code != http.StatusOK {
		t.Fatalf("user 1 first request expected 200, got %d", w1.Code)
	}

	// User 1 second request from a different IP is still rate-limited by userID
	w2 := httptest.NewRecorder()
	req2 := httptest.NewRequest("GET", "/llm", nil)
	req2.RemoteAddr = "10.0.0.2:2222"
	req2.Header.Set("X-Test-UID", "1")
	r.ServeHTTP(w2, req2)
	if w2.Code != http.StatusTooManyRequests {
		t.Fatalf("user 1 second request expected 429, got %d", w2.Code)
	}

	// User 2 sharing the first IP still has an independent quota
	w3 := httptest.NewRecorder()
	req3 := httptest.NewRequest("GET", "/llm", nil)
	req3.RemoteAddr = "10.0.0.1:1111"
	req3.Header.Set("X-Test-UID", "2")
	r.ServeHTTP(w3, req3)
	if w3.Code != http.StatusOK {
		t.Fatalf("user 2 request expected 200, got %d", w3.Code)
	}
}
