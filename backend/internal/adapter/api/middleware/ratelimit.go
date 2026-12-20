package middleware

import (
	"fmt"
	"net/http"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
)

type rateBucket struct {
	count int
	reset time.Time
}

// RateLimit returns a per-user (or per-IP for unauthenticated requests) fixed-window rate limiter.
// Bounded in memory: expired buckets are evicted before capping size so a burst of distinct IPs
// cannot cause unbounded memory growth or lock out legitimate users.
func RateLimit(maxRequests int, window time.Duration) gin.HandlerFunc {
	const maxTrackedKeys = 10000
	var (
		mu      sync.Mutex
		buckets = make(map[string]*rateBucket)
	)

	return func(c *gin.Context) {
		key := "ip:" + c.ClientIP()
		if uid, exists := c.Get("userID"); exists && uid != uint(0) {
			key = fmt.Sprintf("u:%v", uid)
		} else if uid, exists := c.Get("user_id"); exists {
			key = fmt.Sprintf("u:%v", uid)
		}

		now := time.Now()
		mu.Lock()
		b, ok := buckets[key]
		if !ok || now.After(b.reset) {
			if !ok && len(buckets) >= maxTrackedKeys {
				for k, v := range buckets {
					if now.After(v.reset) {
						delete(buckets, k)
					}
				}
				if len(buckets) >= maxTrackedKeys {
					// Evict an arbitrary entry rather than globally denying service.
					for k := range buckets {
						delete(buckets, k)
						break
					}
				}
			}
			b = &rateBucket{count: 0, reset: now.Add(window)}
			buckets[key] = b
		}
		b.count++
		allowed := b.count <= maxRequests
		retryAfter := int(time.Until(b.reset).Seconds()) + 1
		mu.Unlock()

		if !allowed {
			c.Header("Retry-After", fmt.Sprintf("%d", retryAfter))
			c.AbortWithStatusJSON(http.StatusTooManyRequests, gin.H{
				"error": "Too many requests, please try again later",
			})
			return
		}
		c.Next()
	}
}

// BodySizeLimit restricts the maximum HTTP request body size to protect memory and downstream services.
func BodySizeLimit(maxBytes int64) gin.HandlerFunc {
	return func(c *gin.Context) {
		if c.Request.Body != nil {
			c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxBytes)
		}
		c.Next()
	}
}
