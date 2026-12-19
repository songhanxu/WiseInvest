package handler

import (
	"sync"
	"time"
)

type authLimitEntry struct {
	count int
	reset time.Time
}

// The limiter bounds password hashing and login attempts per key with bounded memory.
type authLimit struct {
	mu      sync.Mutex
	entries map[string]authLimitEntry
}

func (l *authLimit) allow(key string, maximum int) bool {
	const maxTrackedKeys = 10000
	now := time.Now()
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.entries == nil {
		l.entries = make(map[string]authLimitEntry)
	}
	entry, ok := l.entries[key]
	if !ok || now.After(entry.reset) {
		if !ok && len(l.entries) >= maxTrackedKeys {
			for k, v := range l.entries {
				if now.After(v.reset) {
					delete(l.entries, k)
				}
			}
			if len(l.entries) >= maxTrackedKeys {
				for k := range l.entries {
					delete(l.entries, k)
					break
				}
			}
		}
		entry = authLimitEntry{count: 0, reset: now.Add(time.Minute)}
	}
	if entry.count >= maximum {
		return false
	}
	entry.count++
	l.entries[key] = entry
	return true
}
