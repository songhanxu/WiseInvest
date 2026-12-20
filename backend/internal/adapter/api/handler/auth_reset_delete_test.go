package handler

import (
	"bufio"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/auth"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
)

func TestResetPasswordValidationAndDeleteUnauthorized(t *testing.T) {
	gin.SetMode(gin.TestMode)
	h := NewAuthHandler(nil, auth.NewJWTService("test-secret-at-least-32-characters-long", time.Hour), nil, fakeCodeService{}, fakeCodeService{}, logger.NewLogger())

	// Missing contact
	w1 := httptest.NewRecorder()
	c1, _ := gin.CreateTestContext(w1)
	c1.Request = httptest.NewRequest("POST", "/api/v1/auth/password/reset", strings.NewReader(`{"code":"123456","password":"valid-new-password"}`))
	c1.Request.Header.Set("Content-Type", "application/json")
	h.ResetPassword(c1)
	if w1.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 when contact missing, got %d", w1.Code)
	}

	// Short password
	w2 := httptest.NewRecorder()
	c2, _ := gin.CreateTestContext(w2)
	c2.Request = httptest.NewRequest("POST", "/api/v1/auth/password/reset", strings.NewReader(`{"email":"user@example.com","code":"123456","password":"short"}`))
	c2.Request.Header.Set("Content-Type", "application/json")
	h.ResetPassword(c2)
	if w2.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for short password, got %d", w2.Code)
	}

	// Invalid verification code rejected before DB lookup (prevents account enumeration)
	w3 := httptest.NewRecorder()
	c3, _ := gin.CreateTestContext(w3)
	c3.Request = httptest.NewRequest("POST", "/api/v1/auth/password/reset", strings.NewReader(`{"email":"user@example.com","code":"000000","password":"valid-new-password"}`))
	c3.Request.Header.Set("Content-Type", "application/json")
	h.ResetPassword(c3)
	if w3.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 for wrong reset code, got %d", w3.Code)
	}

	// Unauthenticated delete account rejected
	w4 := httptest.NewRecorder()
	c4, _ := gin.CreateTestContext(w4)
	c4.Request = httptest.NewRequest("DELETE", "/api/v1/auth/account", nil)
	h.DeleteAccount(c4)
	if w4.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 for unauthenticated delete, got %d", w4.Code)
	}
}

func TestSynchronizedSSEFrameWriterNoRace(t *testing.T) {
	recorder := httptest.NewRecorder()
	writer := bufio.NewWriter(recorder)
	var writeMu sync.Mutex
	writeFrame := func(frame string) error {
		writeMu.Lock()
		defer writeMu.Unlock()
		if _, err := writer.WriteString(frame); err != nil {
			return err
		}
		if err := writer.Flush(); err != nil {
			return err
		}
		recorder.Flush()
		return nil
	}

	var wg sync.WaitGroup
	for g := 0; g < 4; g++ {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			for i := 0; i < 50; i++ {
				if id == 0 {
					_ = writeFrame(": heartbeat\n\n")
				} else {
					_ = writeFrame("data: {\"type\":\"content\",\"content\":\"chunk\"}\n\n")
				}
			}
		}(g)
	}
	wg.Wait()

	out := recorder.Body.String()
	if !strings.Contains(out, ": heartbeat\n\n") || !strings.Contains(out, "data: {\"type\":\"content\",\"content\":\"chunk\"}\n\n") {
		t.Fatalf("unexpected SSE output: %q", out)
	}
}
