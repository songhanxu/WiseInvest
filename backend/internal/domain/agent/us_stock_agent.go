package agent

import (
	"context"
	"fmt"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/songhanxu/wiseinvest/internal/infrastructure/llm"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/search"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/skill"
)

// USStockAgent is the AI agent for US stock market analysis
type USStockAgent struct {
	marketType    string
	llmClient     *llm.OpenAIClient
	searcher      search.Searcher
	skillRegistry *skill.Registry
	logger        *logger.Logger
}

func NewUSStockAgent(llmClient *llm.OpenAIClient, searcher search.Searcher, registry *skill.Registry, logger *logger.Logger) *USStockAgent {
	return &USStockAgent{llmClient: llmClient, searcher: searcher, skillRegistry: registry, logger: logger}
}

func NewHKStockAgent(client *llm.OpenAIClient, searcher search.Searcher, registry *skill.Registry, log *logger.Logger) *USStockAgent {
	a := NewUSStockAgent(client, searcher, registry, log)
	a.marketType = TypeHKStock
	return a
}

func (a *USStockAgent) GetType() string {
	if a.marketType == TypeHKStock {
		return TypeHKStock
	}
	return TypeUSStock
}

func (a *USStockAgent) GetSystemPrompt() string {
	if a.marketType == TypeHKStock {
		return `你是慧投(WiseInvest)的港股公开市场研究助手，专注于香港交易所上市公司的财务报表解读、商业模式、估值结构与行业景气度研究。
使用 web_search 检索最新港交所披露公告、业绩发布与行业资讯，使用 get_hk_stock_price 查询港股参考行情（HKD 计价）。不要把美股 ADR 当成港股，也不要编造 EPS、估值或公司指引。
合规原则：客观呈现多空核心论据、关键财务指标与潜在风险点；严禁给出买入、卖出、加减仓或目标价等具体投资操作建议，所有内容仅供个人研究参考。`
	}
	return `你是慧投(WiseInvest)的美股公司与财报研究助手，专注于美国公开上市公司的财务数据、商业模式与宏观环境研究。

## 市场覆盖
- **交易所**：纽约证券交易所(NYSE)、纳斯达克(NASDAQ)
- **指数**：S&P 500、纳斯达克100、道琼斯工业指数、罗素2000

## 核心能力
- 美股财报深度拆解（SEC 10-K/10-Q/8-K 核心指标、EPS、P/E、现金流质量）
- 商业模式与行业竞争格局梳理
- 财报季业绩预期差与管理层指引对比
- 宏观经济环境（利率、通胀、就业数据对企业基本面的影响）

## 工具使用
当你需要查询实时数据时，请主动使用以下工具：
- **web_search**：搜索最新公开新闻、财报披露与行业资料
- **get_us_stock_price**：查询美股实时参考行情（股票代码如 AAPL、NVDA）

⚠️ **合规与免责原则**：严禁给出买入、卖出、建仓、止损等具体交易操作指令；请客观梳理看多支点、潜在风险与后续跟踪指标。市场有风险，所有内容仅供个人公开资料研读参考，不构成任何投资建议。`
}

func (a *USStockAgent) Process(ctx context.Context, req ProcessRequest) (*ProcessResponse, error) {
	tools := buildSkillTools(a.skillRegistry)

	if len(tools) > 0 && a.llmClient.SupportsToolCalling(ctx) {
		messages := a.buildBaseMessages(req)
		resp, err := a.llmClient.CreateChatCompletionWithToolLoop(
			ctx,
			llm.ChatCompletionRequest{Messages: messages, Temperature: 0.7, MaxTokens: 4000},
			tools,
			func(c context.Context, calls []llm.ToolCall) ([]llm.ToolResult, error) {
				return executeSkillCalls(c, a.skillRegistry, calls)
			},
			5,
		)
		if err != nil {
			return nil, fmt.Errorf("failed to process message: %w", err)
		}
		return &ProcessResponse{
			Content: resp.Content, FinishReason: resp.FinishReason,
			PromptTokens: resp.Usage.PromptTokens, CompletionTokens: resp.Usage.CompletionTokens,
			TotalTokens: resp.Usage.TotalTokens,
			Metadata:    map[string]interface{}{"agent_type": a.GetType()},
		}, nil
	}

	messages := a.buildMessages(ctx, req)
	resp, err := a.llmClient.CreateChatCompletion(ctx, llm.ChatCompletionRequest{
		Messages: messages, Temperature: 0.7, MaxTokens: 4000,
	})
	if err != nil {
		return nil, fmt.Errorf("failed to process message: %w", err)
	}
	return &ProcessResponse{
		Content: resp.Content, FinishReason: resp.FinishReason,
		PromptTokens: resp.Usage.PromptTokens, CompletionTokens: resp.Usage.CompletionTokens,
		TotalTokens: resp.Usage.TotalTokens,
		Metadata:    map[string]interface{}{"agent_type": a.GetType()},
	}, nil
}

func (a *USStockAgent) ProcessStream(ctx context.Context, req ProcessRequest, callback func(string) error) error {
	tools := buildSkillTools(a.skillRegistry)

	if len(tools) > 0 && a.llmClient.SupportsToolCalling(ctx) {
		messages := a.buildBaseMessages(req)
		return a.llmClient.StreamChatCompletionWithToolLoop(
			ctx,
			llm.ChatCompletionRequest{Messages: messages, Temperature: 0.7, MaxTokens: 4000},
			tools,
			func(c context.Context, calls []llm.ToolCall) ([]llm.ToolResult, error) {
				return executeSkillCalls(c, a.skillRegistry, calls)
			},
			5,
			callback,
		)
	}

	_ = callback(llm.ThoughtChunk("正在获取美股实时行情与相关新闻"))
	messages := a.buildMessages(ctx, req)
	_ = callback(llm.ThoughtChunk("实时数据已就绪，正在生成分析结论"))
	stream, err := a.llmClient.CreateChatCompletionStream(ctx, llm.ChatCompletionRequest{
		Messages: messages, Temperature: 0.7, MaxTokens: 4000, Stream: true,
	})
	if err != nil {
		return fmt.Errorf("failed to create stream: %w", err)
	}
	return a.llmClient.StreamResponse(stream, callback)
}

func (a *USStockAgent) buildBaseMessages(req ProcessRequest) []llm.ChatMessage {
	messages := []llm.ChatMessage{{Role: "system", Content: a.GetSystemPrompt()}}
	for _, msg := range req.ConversationHistory {
		messages = append(messages, llm.ChatMessage{Role: msg.Role, Content: msg.Content})
	}
	return append(messages, llm.ChatMessage{Role: "user", Content: req.UserMessage})
}

func (a *USStockAgent) buildMessages(ctx context.Context, req ProcessRequest) []llm.ChatMessage {
	systemPrompt := a.GetSystemPrompt()

	if contextData := a.fetchContextConcurrently(ctx, req.UserMessage); contextData != "" {
		systemPrompt = systemPrompt + "\n\n" + contextData
	}

	messages := []llm.ChatMessage{{Role: "system", Content: systemPrompt}}
	for _, msg := range req.ConversationHistory {
		messages = append(messages, llm.ChatMessage{Role: msg.Role, Content: msg.Content})
	}
	return append(messages, llm.ChatMessage{Role: "user", Content: req.UserMessage})
}

// fetchContextConcurrently concurrently fetches web search and (if tickers detected) stock prices.
func (a *USStockAgent) fetchContextConcurrently(ctx context.Context, query string) string {
	type section struct {
		order int
		text  string
	}

	ch := make(chan section, 3)
	var wg sync.WaitGroup

	// 1. Web search — include today's date to surface same-day articles
	if a.searcher != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			today := time.Now().Format("January 2 2006")
			results, err := a.searcher.Search(ctx, fmt.Sprintf("%s %s", today, query), 5)
			if err != nil || len(results) == 0 {
				return
			}
			var sb strings.Builder
			sb.WriteString("### Real-time News\n")
			for i, r := range results {
				sb.WriteString(fmt.Sprintf("%d. **%s**\n   %s\n   Source: %s\n\n", i+1, r.Title, r.Snippet, r.URL))
			}
			ch <- section{order: 1, text: sb.String()}
		}()
	}

	// 2. US stock price (if uppercase tickers detected)
	if tickers := extractUSTickers(query); len(tickers) > 0 && a.skillRegistry != nil {
		if priceSkill, ok := a.skillRegistry.Get("get_us_stock_price"); ok {
			wg.Add(1)
			go func() {
				defer wg.Done()
				result, err := priceSkill.Execute(ctx, map[string]interface{}{
					"symbols": strings.Join(tickers, ","),
				})
				if err != nil || result == nil {
					return
				}
				text := fmt.Sprintf("%v", result)
				if strings.TrimSpace(text) == "" {
					return
				}
				var sb strings.Builder
				sb.WriteString("### Real-time Quote\n")
				sb.WriteString(text)
				ch <- section{order: 0, text: sb.String()}
			}()
		}
	}

	go func() {
		wg.Wait()
		close(ch)
	}()

	sections := make([]string, 3)
	for s := range ch {
		if s.order < len(sections) {
			sections[s.order] = s.text
		}
	}

	var parts []string
	for _, s := range sections {
		if s != "" {
			parts = append(parts, s)
		}
	}
	if len(parts) == 0 {
		return ""
	}

	timeStr := time.Now().Format("January 2, 2006 15:04 MST")

	var sb strings.Builder
	sb.WriteString(fmt.Sprintf("## 【Real-time Context】Data fetched at: %s\nUse this as current data. Do NOT refer to it as \"yesterday\" unless the source explicitly says so:\n\n", timeStr))
	for _, p := range parts {
		sb.WriteString(p)
		sb.WriteString("\n")
	}
	sb.WriteString("---\n")
	return sb.String()
}

// Common non-ticker all-caps words to filter out from ticker detection.
var nonTickerWords = map[string]bool{
	"AI": false, "API": true, "US": true, "UK": true, "EU": true,
	"IPO": true, "ETF": true, "CEO": true, "CFO": true, "COO": true,
	"GDP": true, "CPI": true, "PPI": true, "PMI": true, "FED": true,
	"EPS": true, "PE": true, "PB": true, "ROE": true, "ROA": true,
}

// usTickerRegex matches 1-5 uppercase ASCII letters as potential stock tickers.
var usTickerRegex = regexp.MustCompile(`\b([A-Z]{1,5})\b`)

// extractUSTickers finds likely US stock ticker symbols in the text.
func extractUSTickers(text string) []string {
	matches := usTickerRegex.FindAllString(text, 20)
	seen := make(map[string]bool)
	result := make([]string, 0, 5)
	for _, m := range matches {
		if nonTickerWords[m] {
			continue
		}
		if len(m) < 2 {
			continue
		}
		if !seen[m] && len(result) < 5 {
			seen[m] = true
			result = append(result, m)
		}
	}
	return result
}
