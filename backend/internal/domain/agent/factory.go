package agent

import (
	"fmt"

	"github.com/songhanxu/wiseinvest/internal/infrastructure/llm"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/logger"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/search"
	"github.com/songhanxu/wiseinvest/internal/infrastructure/skill"
)

// Factory creates agents
type Factory struct {
	llmClient       *llm.OpenAIClient
	searcher        search.Searcher
	logger          *logger.Logger
	aShareRegistry  *skill.Registry
	usStockRegistry *skill.Registry
	cryptoRegistry  *skill.Registry
	groupRegistry   *skill.Registry // combined registry for group chat agents
}

// NewAgentFactory creates a new agent factory.
// groupRegistry should contain skills from all three markets so that group
// chat persona agents can query any market.
func NewAgentFactory(
	llmClient *llm.OpenAIClient,
	searcher search.Searcher,
	logger *logger.Logger,
	aShareRegistry *skill.Registry,
	usStockRegistry *skill.Registry,
	cryptoRegistry *skill.Registry,
	groupRegistry *skill.Registry,
) *Factory {
	return &Factory{
		llmClient:       llmClient,
		searcher:        searcher,
		logger:          logger,
		aShareRegistry:  aShareRegistry,
		usStockRegistry: usStockRegistry,
		cryptoRegistry:  cryptoRegistry,
		groupRegistry:   groupRegistry,
	}
}

// CreateAgent creates an agent by type
func (f *Factory) CreateAgent(agentType string) (Agent, error) {
	switch agentType {
	// Market agents (primary)
	case TypeAShare:
		return NewAShareAgent(f.llmClient, f.searcher, f.aShareRegistry, f.logger), nil
	case TypeHKStock:
		return NewHKStockAgent(f.llmClient, f.searcher, f.usStockRegistry, f.logger), nil
	case TypeUSStock:
		return NewUSStockAgent(f.llmClient, f.searcher, f.usStockRegistry, f.logger), nil
	case TypeCrypto, TypeTradingAgent, TypeTrading:
		return nil, fmt.Errorf("market module %s is not available", agentType)

	// Group chat agent (any persona ID works; defaults to orchestrator for single-agent use)
	case TypeGroupChat:
		return NewGroupPersonaAgent(GroupAgentIDOrchestrator, f.llmClient, f.groupRegistry, f.logger), nil

	// Legacy agents (kept for backward compatibility)
	case TypeOrchestrator:
		return NewOrchestratorAgent(f.llmClient, f.logger), nil
	case TypeConversation:
		return NewConversationAgent(f.llmClient, f.logger), nil
	case TypeInvestmentAdvisor:
		return NewAShareAgent(f.llmClient, f.searcher, f.aShareRegistry, f.logger), nil

	default:
		return nil, fmt.Errorf("unknown agent type: %s", agentType)
	}
}

// CreateGroupChatAgents returns the ordered set of persona agents for a roundtable session.
// participants filters and orders the agents; pass nil/empty for all four in default order.
func (f *Factory) CreateGroupChatAgents(participants []string) []*GroupPersonaAgent {
	ids := OrderedParticipants(participants)
	agents := make([]*GroupPersonaAgent, 0, len(ids))
	for _, id := range ids {
		agents = append(agents, NewGroupPersonaAgent(id, f.llmClient, f.groupRegistry, f.logger))
	}
	return agents
}

func (f *Factory) ValidateChatSelection(model, effort string) (llm.ChatSelection, error) {
	return f.llmClient.ValidateChatSelection(model, effort)
}

// GetAvailableAgents returns the public stock market research modules available to users
func (f *Factory) GetAvailableAgents() []AgentInfo {
	return []AgentInfo{
		{
			Type:        TypeAShare,
			Name:        "A 股",
			Description: "沪深北交所 · 财报体检、行业景气与商业模式研读",
			Icon:        "chart.bar.xaxis",
			Color:       "#C62828",
		},
		{
			Type:        TypeUSStock,
			Name:        "美 股",
			Description: "NYSE/NASDAQ · SEC 一手财报深读、成长性与估值拆解",
			Icon:        "dollarsign.circle",
			Color:       "#1565C0",
		},
		{
			Type:        TypeHKStock,
			Name:        "港 股",
			Description: "香港交易所 · 港股财报解读、估值比较与行业研究",
			Icon:        "building.2",
			Color:       "#20534C",
		},
	}
}

// AgentInfo represents agent information
type AgentInfo struct {
	Type        string `json:"type"`
	Name        string `json:"name"`
	Description string `json:"description"`
	Icon        string `json:"icon"`
	Color       string `json:"color"`
}
