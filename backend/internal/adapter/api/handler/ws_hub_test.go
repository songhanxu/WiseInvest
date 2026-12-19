package handler

import (
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
)

func TestWSHubSlowClientMultiChannelNoPanic(t *testing.T) {
	hub := NewWSHub(logger.NewLogger())

	// Create a client with a tiny send buffer and no reader so it overflows on broadcast.
	client := &WSClient{
		hub:      hub,
		send:     make(chan []byte, 1),
		channels: make(map[channelKey]bool),
	}

	chA := indicesChannelKey("a_share")
	chB := quoteChannelKey("crypto", "BTC")

	hub.register <- client
	hub.subscribe <- subscription{client: client, channel: chA}
	hub.subscribe <- subscription{client: client, channel: chB}

	// Wait for registration and subscriptions to be processed.
	deadline := time.Now().Add(time.Second)
	for time.Now().Before(deadline) {
		if hub.ClientCount() == 1 && hub.ChannelSubscriberCount(chA) == 1 && hub.ChannelSubscriberCount(chB) == 1 {
			break
		}
		time.Sleep(5 * time.Millisecond)
	}

	// Overflow send buffer on chA, then broadcast to chB — previously panicked on closed channel.
	hub.Broadcast(chA, WSMessage{Type: "indices", Market: "a_share", Data: "msg1"})
	hub.Broadcast(chA, WSMessage{Type: "indices", Market: "a_share", Data: "msg2"})
	hub.Broadcast(chB, WSMessage{Type: "quote", Market: "crypto", Code: "BTC", Data: "msg3"})

	// Concurrent reads of stats and unregister/sendLastData must not race or panic.
	var wg sync.WaitGroup
	wg.Add(3)
	go func() {
		defer wg.Done()
		for i := 0; i < 50; i++ {
			_ = hub.ClientCount()
			_ = hub.ChannelSubscriberCount(chA)
			_ = hub.ChannelSubscriberCount(chB)
		}
	}()
	go func() {
		defer wg.Done()
		hub.sendLastData(client, chB)
	}()
	go func() {
		defer wg.Done()
		hub.unregister <- client
	}()
	wg.Wait()

	deadline = time.Now().Add(time.Second)
	for time.Now().Before(deadline) {
		if hub.ClientCount() == 0 && hub.ChannelSubscriberCount(chA) == 0 && hub.ChannelSubscriberCount(chB) == 0 {
			break
		}
		time.Sleep(5 * time.Millisecond)
	}

	if got := hub.ClientCount(); got != 0 {
		t.Fatalf("expected 0 clients after disconnect, got %d", got)
	}
	if got := hub.ChannelSubscriberCount(chB); got != 0 {
		t.Fatalf("expected 0 subscribers on chB after disconnect, got %d", got)
	}
}

func TestWSHubCheckOrigin(t *testing.T) {
	hub := NewWSHub(logger.NewLogger())
	hub.SetAllowedOrigins([]string{"https://hanxusong.asia", "http://localhost:5173"})

	// Native client without Origin header is allowed.
	reqNoOrigin := httptest.NewRequest("GET", "https://hanxusong.asia/api/v1/ws", nil)
	if !hub.checkOrigin(reqNoOrigin) {
		t.Fatal("expected empty Origin to be allowed for native clients")
	}

	// Allowed browser Origin is permitted.
	reqAllowed := httptest.NewRequest("GET", "https://hanxusong.asia/api/v1/ws", nil)
	reqAllowed.Header.Set("Origin", "https://hanxusong.asia")
	if !hub.checkOrigin(reqAllowed) {
		t.Fatal("expected allowlisted Origin to be allowed")
	}

	// Unknown Origin is rejected.
	reqEvil := httptest.NewRequest("GET", "https://hanxusong.asia/api/v1/ws", nil)
	reqEvil.Header.Set("Origin", "https://evil.example")
	if hub.checkOrigin(reqEvil) {
		t.Fatal("expected untrusted Origin to be rejected")
	}
}
