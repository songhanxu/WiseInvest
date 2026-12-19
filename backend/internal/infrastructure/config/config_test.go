package config

import (
	"testing"
)

func TestLoadRejectsWeakJWTSecret(t *testing.T) {
	cases := []struct {
		name   string
		secret string
	}{
		{"empty", ""},
		{"default placeholder", "change-me-in-production"},
		{"example placeholder", "your-super-secret-jwt-key-minimum-32-chars"},
		{"too short", "short-secret-123"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("JWT_SECRET", tc.secret)
			if _, err := Load(); err == nil {
				t.Fatalf("expected Load() to reject JWT_SECRET=%q", tc.secret)
			}
		})
	}
}

func TestLoadAcceptsStrongJWTSecretAndParsesCORSOrigins(t *testing.T) {
	t.Setenv("JWT_SECRET", "a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6q7r8")
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://hanxusong.asia, http://localhost:5173 , ")

	cfg, err := Load()
	if err != nil {
		t.Fatalf("expected Load() to succeed, got %v", err)
	}
	if len(cfg.CORS.AllowedOrigins) != 2 {
		t.Fatalf("expected 2 CORS origins, got %v", cfg.CORS.AllowedOrigins)
	}
	if cfg.CORS.AllowedOrigins[0] != "https://hanxusong.asia" || cfg.CORS.AllowedOrigins[1] != "http://localhost:5173" {
		t.Fatalf("unexpected CORS origins: %v", cfg.CORS.AllowedOrigins)
	}
}
