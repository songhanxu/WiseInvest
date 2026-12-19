package skill

import (
	"net/http"
	"time"
)

// sharedHTTPClient reuses TCP/TLS connections across skill invocations.
var sharedHTTPClient = &http.Client{
	Timeout: 10 * time.Second,
	Transport: &http.Transport{
		MaxIdleConns:        64,
		MaxIdleConnsPerHost: 16,
		IdleConnTimeout:     90 * time.Second,
	},
}
