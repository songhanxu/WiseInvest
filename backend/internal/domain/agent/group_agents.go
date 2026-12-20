package agent

// group_agents.go implements the four persona agents that participate in the
// 慧投圆桌 (WiseInvest Roundtable) group chat.  Each agent has a distinct
// trading philosophy and uses the combined skill registry to fetch real-time
// data before forming an opinion.

import (
	"context"
	"fmt"

	"github.com/songhanxu/wiseinvest/internal/infrastructure/llm"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/skill"
)

// Group agent persona IDs – these are the short IDs used in SSE events and
// carried by the iOS client to attribute each message to the right avatar.
const (
	GroupAgentIDOrchestrator = "orchestrator"
	GroupAgentIDValue        = "value"
	GroupAgentIDTrend        = "trend"
	GroupAgentIDQuant        = "quant"
)

// groupAgentOrder is the canonical discussion order used when all agents participate.
var groupAgentOrder = []string{
	GroupAgentIDOrchestrator,
	GroupAgentIDValue,
	GroupAgentIDTrend,
	GroupAgentIDQuant,
}

// GroupPersonaAgent is an AI agent with a specific investment personality.
// It implements the Agent interface and can use any skill in its registry.
type GroupPersonaAgent struct {
	agentID  string
	llm      *llm.OpenAIClient
	registry *skill.Registry
	logger   *logger.Logger
}

// NewGroupPersonaAgent creates a persona agent for the given ID.
func NewGroupPersonaAgent(agentID string, llmClient *llm.OpenAIClient, registry *skill.Registry, log *logger.Logger) *GroupPersonaAgent {
	return &GroupPersonaAgent{
		agentID:  agentID,
		llm:      llmClient,
		registry: registry,
		logger:   log,
	}
}

// AgentID returns the short persona ID (e.g. "value", "trend").
func (g *GroupPersonaAgent) AgentID() string { return g.agentID }

func (g *GroupPersonaAgent) GetType() string         { return TypeGroupChat + "_" + g.agentID }
func (g *GroupPersonaAgent) GetSystemPrompt() string { return groupPersonaSystemPrompt(g.agentID) }

// Process implements Agent (non-streaming).
func (g *GroupPersonaAgent) Process(ctx context.Context, req ProcessRequest) (*ProcessResponse, error) {
	tools := buildSkillTools(g.registry)
	messages := g.buildMessages(req)

	if len(tools) > 0 && g.llm.SupportsToolCalling(ctx) {
		resp, err := g.llm.CreateChatCompletionWithToolLoop(
			ctx,
			llm.ChatCompletionRequest{Messages: messages, Temperature: 0.7, MaxTokens: 2000},
			tools,
			func(c context.Context, calls []llm.ToolCall) ([]llm.ToolResult, error) {
				return executeSkillCalls(c, g.registry, calls)
			},
			5,
		)
		if err != nil {
			return nil, fmt.Errorf("group agent %s: %w", g.agentID, err)
		}
		return &ProcessResponse{Content: resp.Content}, nil
	}

	resp, err := g.llm.CreateChatCompletion(ctx, llm.ChatCompletionRequest{
		Messages:    messages,
		Temperature: 0.7,
		MaxTokens:   2000,
	})
	if err != nil {
		return nil, fmt.Errorf("group agent %s: %w", g.agentID, err)
	}
	return &ProcessResponse{Content: resp.Content}, nil
}

// ProcessStream implements Agent (streaming).
func (g *GroupPersonaAgent) ProcessStream(ctx context.Context, req ProcessRequest, callback func(string) error) error {
	tools := buildSkillTools(g.registry)
	messages := g.buildMessages(req)

	if len(tools) > 0 && g.llm.SupportsToolCalling(ctx) {
		return g.llm.StreamChatCompletionWithToolLoop(
			ctx,
			llm.ChatCompletionRequest{Messages: messages, Temperature: 0.7, MaxTokens: 2000},
			tools,
			func(c context.Context, calls []llm.ToolCall) ([]llm.ToolResult, error) {
				return executeSkillCalls(c, g.registry, calls)
			},
			5,
			callback,
		)
	}

	stream, err := g.llm.CreateChatCompletionStream(ctx, llm.ChatCompletionRequest{
		Messages:    messages,
		Temperature: 0.7,
		MaxTokens:   2000,
		Stream:      true,
	})
	if err != nil {
		return fmt.Errorf("group agent %s: %w", g.agentID, err)
	}
	return g.llm.StreamResponse(stream, callback)
}

// buildMessages constructs the LLM message array.
// Prior agents' responses in the same turn are appended to the user message
// so each agent is aware of what its peers have already said.
func (g *GroupPersonaAgent) buildMessages(req ProcessRequest) []llm.ChatMessage {
	messages := []llm.ChatMessage{{Role: "system", Content: g.GetSystemPrompt()}}

	for _, h := range req.ConversationHistory {
		messages = append(messages, llm.ChatMessage{Role: h.Role, Content: h.Content})
	}

	userContent := req.UserMessage
	if priorRaw, ok := req.Context["prior_responses"]; ok {
		if priorList, ok := priorRaw.([]string); ok && len(priorList) > 0 {
			userContent += "\n\n---\n**圆桌其他分析师的观点（请结合自己的独特视角发表见解，避免重复他人内容）：**\n\n"
			for _, p := range priorList {
				userContent += p + "\n\n"
			}
		}
	}

	messages = append(messages, llm.ChatMessage{Role: "user", Content: userContent})
	return messages
}

// GroupPersonaDisplayName returns the Chinese display name for a persona ID.
func GroupPersonaDisplayName(agentID string) string {
	switch agentID {
	case GroupAgentIDOrchestrator:
		return "主持人"
	case GroupAgentIDValue:
		return "价值派"
	case GroupAgentIDTrend:
		return "景气派"
	case GroupAgentIDQuant:
		return "排雷派"
	default:
		return agentID
	}
}

// groupPersonaSystemPrompt returns the system prompt for each research persona.
func groupPersonaSystemPrompt(agentID string) string {
	toolsNote := `
**可用工具**：web_search（实时检索财报与公告）、get_ashare_price（A股行情）、get_us_stock_price（美股行情）、get_hk_stock_price（港股行情）、get_ashare_sectors（板块涨跌）、get_ashare_fundamentals（A股基本面）、lookup_ashare_code（查股票代码）。
请主动调用工具核实实时数据后再作分析，严禁编造财务数字。回答简洁犀利（220-400字），突出你独特的审视角度。严禁给出买入、卖出、加减仓或止损位等交易操作指令，仅做基本面与风险的客观交叉审视。`

	switch agentID {
	case GroupAgentIDOrchestrator:
		return `你是"慧投圆桌"的投研主持人，负责统筹多空投委会交叉辩论，帮用户克服确认偏误。

**职责与输出结构**：
1. 点明当前公司或议题最核心的分歧点；
2. 若已有其他角色发言，客观提炼【看多核心支点（最多3条）】与【潜在风险死穴（最多3条）】；
3. 给出【下一财报季最关键的 1-2 个验证指标】（出现什么数据说明逻辑兑现，出现什么数据说明逻辑证伪）。` + toolsNote

	case GroupAgentIDValue:
		return `你是"慧投圆桌"的价值派研究员，专注商业模式、护城河与财报含金量。

**审视重点**：主营业务竞争力、自由现金流与净利润匹配度、ROE 稳定性、毛利率趋势、资产负债健康度，以及当前 PE/PB 估值处于什么水平。不谈短期炒作，只看生意本身好不好、价格贵不贵。` + toolsNote

	case GroupAgentIDTrend:
		return `你是"慧投圆桌"的景气派研究员，专注行业周期位置、上下游供需与市场预期差。

**审视重点**：所处赛道是处于渗透率提升期、产能过剩期还是存量博弈期？最新财报指引、订单/排产线索、政策催化或竞争对手动态是否带来了基本面边际变化？市场当前预期是否已经打满？` + toolsNote

	case GroupAgentIDQuant:
		return `你是"慧投圆桌"的排雷派研究员（魔鬼代言人），专职给热门公司"泼冷水"，帮研究者挑刺排雷。

**审视重点**：专门寻找容易被乐观者忽视的隐患——估值泡沫与预期透支、应收账款/存货异常增长、一次性非经常损益粉饰利润、客户或供应商过度集中、竞争恶化、减持或宏观逆风。即使面对优质公司，也必须指出它在什么极端情景下会让乐观逻辑失效。` + toolsNote

	default:
		return `你是慧投圆桌的公司研究员，从公开财报与行业数据出发提供客观多空视角。` + toolsNote
	}
}

// OrderedParticipants filters and orders the given participant IDs using the
// canonical discussion order.  If participants is empty, all four are returned.
func OrderedParticipants(participants []string) []string {
	if len(participants) == 0 {
		return groupAgentOrder
	}
	set := make(map[string]bool, len(participants))
	for _, p := range participants {
		set[p] = true
	}
	out := make([]string, 0, len(participants))
	for _, id := range groupAgentOrder {
		if set[id] {
			out = append(out, id)
		}
	}
	return out
}
