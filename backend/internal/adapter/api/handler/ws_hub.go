package handler

import (
	"encoding/json"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/gorilla/websocket"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
)

// ──────────────────────────────────────────────────────────────────────────────
// WebSocket Message Protocol
// ──────────────────────────────────────────────────────────────────────────────

// WSMessage is the unified envelope for all WebSocket messages (both directions).
//
// Client → Server (subscribe/unsubscribe):
//
//	{"type":"subscribe","channel":"indices","params":{"market":"a_share"}}
//	{"type":"subscribe","channel":"quote","params":{"market":"crypto","code":"BTC"}}
//	{"type":"subscribe","channel":"kline","params":{"market":"a_share","code":"sh600519","period":"1d"}}
//	{"type":"unsubscribe","channel":"indices","params":{"market":"a_share"}}
//	{"type":"ping"}
//
// Server → Client (push):
//
//	{"type":"indices","market":"a_share","data":[...]}
//	{"type":"quote","market":"crypto","code":"BTC","data":{...}}
//	{"type":"kline","market":"a_share","code":"sh600519","period":"1d","data":[...]}
//	{"type":"pong"}
type WSMessage struct {
	Type    string          `json:"type"`
	Channel string          `json:"channel,omitempty"`
	Market  string          `json:"market,omitempty"`
	Code    string          `json:"code,omitempty"`
	Period  string          `json:"period,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
	Data    interface{}     `json:"data,omitempty"`
}

// WSSubscribeParams is parsed from WSMessage.Params for subscribe/unsubscribe.
type WSSubscribeParams struct {
	Market string `json:"market"`
	Code   string `json:"code,omitempty"`
	Period string `json:"period,omitempty"`
}

// ──────────────────────────────────────────────────────────────────────────────
// Channel Key — unique identifier for a subscription channel
// ──────────────────────────────────────────────────────────────────────────────

// channelKey uniquely identifies a data stream.
// Examples: "indices:a_share", "quote:crypto:BTC", "kline:a_share:sh600519:1d"
type channelKey string

func indicesChannelKey(market string) channelKey {
	return channelKey("indices:" + market)
}

func quoteChannelKey(market, code string) channelKey {
	return channelKey("quote:" + market + ":" + code)
}

func klineChannelKey(market, code, period string) channelKey {
	return channelKey("kline:" + market + ":" + code + ":" + period)
}

// ──────────────────────────────────────────────────────────────────────────────
// WSClient — represents a single WebSocket connection
// ──────────────────────────────────────────────────────────────────────────────

type WSClient struct {
	hub  *WSHub
	conn *websocket.Conn
	send chan []byte // Buffered channel of outbound messages

	sendMu sync.RWMutex
	closed bool

	mu       sync.Mutex
	channels map[channelKey]bool // Channels this client is subscribed to
}

// trySend non-blockingly enqueues data if the client send channel is still open.
func (c *WSClient) trySend(data []byte) bool {
	c.sendMu.RLock()
	defer c.sendMu.RUnlock()
	if c.closed {
		return false
	}
	select {
	case c.send <- data:
		return true
	default:
		return false
	}
}

// closeSend idempotently marks the client closed and closes its outbound channel.
func (c *WSClient) closeSend() {
	c.sendMu.Lock()
	if !c.closed {
		c.closed = true
		close(c.send)
	}
	c.sendMu.Unlock()
}

const (
	// Time allowed to write a message to the peer
	writeWait = 10 * time.Second
	// Time allowed to read the next pong message from the peer
	pongWait = 60 * time.Second
	// Send pings to peer with this period (must be less than pongWait)
	pingPeriod = 30 * time.Second
	// Maximum message size allowed from peer
	maxMessageSize = 4096
	// Send buffer size
	sendBufSize = 256
	// Maximum concurrent WebSocket connections per hub
	maxWSClients = 1000
	// Maximum cached channel payloads in lastData
	maxLastDataEntries = 500
)

// readPump pumps messages from the WebSocket connection to the hub.
func (c *WSClient) readPump() {
	defer func() {
		c.hub.unregister <- c
		c.conn.Close()
	}()

	c.conn.SetReadLimit(maxMessageSize)
	c.conn.SetReadDeadline(time.Now().Add(pongWait))
	c.conn.SetPongHandler(func(string) error {
		c.conn.SetReadDeadline(time.Now().Add(pongWait))
		return nil
	})

	for {
		_, msgBytes, err := c.conn.ReadMessage()
		if err != nil {
			break
		}

		var msg WSMessage
		if err := json.Unmarshal(msgBytes, &msg); err != nil {
			continue
		}

		switch msg.Type {
		case "ping":
			// Respond with pong
			pong, _ := json.Marshal(WSMessage{Type: "pong"})
			c.trySend(pong)

		case "subscribe":
			var params WSSubscribeParams
			if msg.Params != nil {
				json.Unmarshal(msg.Params, &params)
			}
			key := c.resolveChannelKey(msg.Channel, params)
			if key != "" {
				c.mu.Lock()
				c.channels[key] = true
				c.mu.Unlock()
				c.hub.subscribe <- subscription{client: c, channel: key}

				// Send last cached data for this channel immediately
				c.hub.sendLastData(c, key)
			}

		case "unsubscribe":
			var params WSSubscribeParams
			if msg.Params != nil {
				json.Unmarshal(msg.Params, &params)
			}
			key := c.resolveChannelKey(msg.Channel, params)
			if key != "" {
				c.mu.Lock()
				delete(c.channels, key)
				c.mu.Unlock()
				c.hub.unsubscribe <- subscription{client: c, channel: key}
			}
		}
	}
}

// writePump pumps messages from the hub to the WebSocket connection.
func (c *WSClient) writePump() {
	ticker := time.NewTicker(pingPeriod)
	defer func() {
		ticker.Stop()
		c.conn.Close()
	}()

	for {
		select {
		case message, ok := <-c.send:
			c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if !ok {
				// Hub closed the channel
				c.conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, message); err != nil {
				return
			}

		case <-ticker.C:
			c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

// resolveChannelKey converts channel name + params to a channelKey.
func (c *WSClient) resolveChannelKey(channel string, params WSSubscribeParams) channelKey {
	switch channel {
	case "indices":
		if params.Market == "" {
			return ""
		}
		return indicesChannelKey(params.Market)
	case "quote":
		if params.Market == "" || params.Code == "" {
			return ""
		}
		return quoteChannelKey(params.Market, params.Code)
	case "kline":
		if params.Market == "" || params.Code == "" || params.Period == "" {
			return ""
		}
		return klineChannelKey(params.Market, params.Code, params.Period)
	default:
		return ""
	}
}

// ──────────────────────────────────────────────────────────────────────────────
// subscription pairs a client with a channel
// ──────────────────────────────────────────────────────────────────────────────

type subscription struct {
	client  *WSClient
	channel channelKey
}

// ──────────────────────────────────────────────────────────────────────────────
// broadcast carries channel data + the serialized JSON payload
// ──────────────────────────────────────────────────────────────────────────────

type broadcast struct {
	channel channelKey
	data    []byte
}

// ──────────────────────────────────────────────────────────────────────────────
// WSHub — central coordinator for all WebSocket connections
// ──────────────────────────────────────────────────────────────────────────────

type WSHub struct {
	logger *logger.Logger

	// Protects reads of clients/channels counts from outside run()
	stateMu sync.RWMutex

	// Registered clients
	clients map[*WSClient]bool

	// Channel → set of subscribed clients
	channels map[channelKey]map[*WSClient]bool

	// Last data for each channel (for instant delivery on subscribe)
	lastData   map[channelKey][]byte
	lastDataMu sync.RWMutex

	// Allowed browser origins for WebSocket upgrades (empty Origin is allowed for native clients)
	originsMu      sync.RWMutex
	allowedOrigins map[string]struct{}

	// Inbound channels
	register    chan *WSClient
	unregister  chan *WSClient
	subscribe   chan subscription
	unsubscribe chan subscription
	broadcastCh chan broadcast
}

// NewWSHub creates and starts a new WebSocket hub.
func NewWSHub(log *logger.Logger) *WSHub {
	hub := &WSHub{
		logger:         log,
		clients:        make(map[*WSClient]bool),
		channels:       make(map[channelKey]map[*WSClient]bool),
		lastData:       make(map[channelKey][]byte),
		allowedOrigins: make(map[string]struct{}),
		register:       make(chan *WSClient, 64),
		unregister:     make(chan *WSClient, 64),
		subscribe:      make(chan subscription, 256),
		unsubscribe:    make(chan subscription, 256),
		broadcastCh:    make(chan broadcast, 512),
	}
	go hub.run()
	return hub
}

// SetAllowedOrigins configures allowed browser Origin headers for WebSocket upgrades.
func (h *WSHub) SetAllowedOrigins(origins []string) {
	allowed := make(map[string]struct{}, len(origins))
	for _, origin := range origins {
		o := strings.TrimRight(strings.TrimSpace(origin), "/")
		if o != "" && o != "*" {
			allowed[o] = struct{}{}
		}
	}
	h.originsMu.Lock()
	h.allowedOrigins = allowed
	h.originsMu.Unlock()
}

func (h *WSHub) checkOrigin(r *http.Request) bool {
	origin := strings.TrimRight(strings.TrimSpace(r.Header.Get("Origin")), "/")
	// Native iOS / mini program / non-browser clients do not send an Origin header.
	if origin == "" {
		return true
	}
	h.originsMu.RLock()
	defer h.originsMu.RUnlock()
	if len(h.allowedOrigins) == 0 {
		// Fallback when SetAllowedOrigins hasn't been called: match Host header.
		return strings.HasSuffix(origin, "://"+r.Host)
	}
	_, ok := h.allowedOrigins[origin]
	return ok
}

// removeClient unregisters a client from all channels and idempotently closes its send channel.
// Must only be called from h.run().
func (h *WSHub) removeClient(client *WSClient) {
	h.stateMu.Lock()
	if _, ok := h.clients[client]; ok {
		for ch, subscribers := range h.channels {
			delete(subscribers, client)
			if len(subscribers) == 0 {
				delete(h.channels, ch)
			}
		}
		delete(h.clients, client)
	}
	remaining := len(h.clients)
	h.stateMu.Unlock()

	client.closeSend()
	h.logger.Infof("[WS] Client disconnected (%d remaining)", remaining)
}

// run is the main event loop — processes all hub events sequentially.
func (h *WSHub) run() {
	for {
		select {
		case client := <-h.register:
			h.stateMu.Lock()
			h.clients[client] = true
			total := len(h.clients)
			h.stateMu.Unlock()
			h.logger.Infof("[WS] Client connected (%d total)", total)

		case client := <-h.unregister:
			h.removeClient(client)

		case sub := <-h.subscribe:
			h.stateMu.Lock()
			if h.clients[sub.client] {
				if h.channels[sub.channel] == nil {
					h.channels[sub.channel] = make(map[*WSClient]bool)
				}
				h.channels[sub.channel][sub.client] = true
			}
			h.stateMu.Unlock()

		case sub := <-h.unsubscribe:
			h.stateMu.Lock()
			if subscribers, ok := h.channels[sub.channel]; ok {
				delete(subscribers, sub.client)
				if len(subscribers) == 0 {
					delete(h.channels, sub.channel)
				}
			}
			h.stateMu.Unlock()

		case bc := <-h.broadcastCh:
			// Store as last data for new subscribers (bounded cache)
			h.lastDataMu.Lock()
			if _, exists := h.lastData[bc.channel]; !exists && len(h.lastData) >= maxLastDataEntries {
				for k := range h.lastData {
					delete(h.lastData, k)
					break
				}
			}
			h.lastData[bc.channel] = bc.data
			h.lastDataMu.Unlock()

			// Push to all subscribed clients; collect slow/closed clients to remove cleanly
			var toRemove []*WSClient
			for client := range h.channels[bc.channel] {
				if !client.trySend(bc.data) {
					toRemove = append(toRemove, client)
				}
			}
			for _, client := range toRemove {
				h.removeClient(client)
			}
		}
	}
}

// Broadcast sends data to all clients subscribed to the given channel.
func (h *WSHub) Broadcast(channel channelKey, msg WSMessage) {
	data, err := json.Marshal(msg)
	if err != nil {
		return
	}
	h.broadcastCh <- broadcast{channel: channel, data: data}
}

// sendLastData sends the last cached payload for a channel to a newly subscribed client.
func (h *WSHub) sendLastData(client *WSClient, channel channelKey) {
	h.lastDataMu.RLock()
	data, ok := h.lastData[channel]
	h.lastDataMu.RUnlock()

	if ok && len(data) > 0 {
		client.trySend(data)
	}
}

// ClientCount returns the number of currently connected clients.
func (h *WSHub) ClientCount() int {
	h.stateMu.RLock()
	defer h.stateMu.RUnlock()
	return len(h.clients)
}

// ChannelSubscriberCount returns the number of subscribers for a given channel.
func (h *WSHub) ChannelSubscriberCount(channel channelKey) int {
	h.stateMu.RLock()
	defer h.stateMu.RUnlock()
	if subs, ok := h.channels[channel]; ok {
		return len(subs)
	}
	return 0
}

// ──────────────────────────────────────────────────────────────────────────────
// HTTP Upgrade Handler — Gin compatible
// ──────────────────────────────────────────────────────────────────────────────

// HandleWS upgrades HTTP to WebSocket and registers the client with the hub.
func (h *WSHub) HandleWS(c *gin.Context) {
	if h.ClientCount() >= maxWSClients {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "WebSocket connection limit reached"})
		return
	}

	upgrader := websocket.Upgrader{
		ReadBufferSize:  1024,
		WriteBufferSize: 4096,
		CheckOrigin:     h.checkOrigin,
	}

	conn, err := upgrader.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		h.logger.WithField("error", err).Warn("[WS] Upgrade failed")
		return
	}

	client := &WSClient{
		hub:      h,
		conn:     conn,
		send:     make(chan []byte, sendBufSize),
		channels: make(map[channelKey]bool),
	}

	h.register <- client

	go client.writePump()
	go client.readPump()
}
