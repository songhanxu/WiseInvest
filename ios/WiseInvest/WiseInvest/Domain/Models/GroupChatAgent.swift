import SwiftUI

/// Represents an AI research persona participating in the WiseInvest Roundtable
struct GroupChatAgent: Identifiable {
    let id: String
    let name: String
    let icon: String
    let colorHex: String
    let role: String
    let tradingStyle: TradingStyle

    enum TradingStyle {
        case orchestrator   // 主持人：多空汇总与验证指标
        case value          // 价值派：商业模式与财报含金量
        case trend          // 景气派：行业周期与预期差
        case quant          // 排雷派：反方泼冷水与风险挑刺

        var description: String {
            switch self {
            case .orchestrator: return "综合多空支点 · 提炼关键验证指标"
            case .value:        return "商业模式护城河 · 财报与现金流质量"
            case .trend:        return "行业景气周期 · 供需格局与预期差"
            case .quant:        return "反方泼冷水 · 估值泡沫与财务排雷"
            }
        }
    }

    var color: Color { Color(hex: colorHex) }

    static let allAgents: [GroupChatAgent] = [
        GroupChatAgent(
            id: "orchestrator",
            name: "主持人",
            icon: "brain.head.profile",
            colorHex: "8B5CF6",
            role: "投研主理人",
            tradingStyle: .orchestrator
        ),
        GroupChatAgent(
            id: "value",
            name: "价值派",
            icon: "scalemass",
            colorHex: "10B981",
            role: "基本面研究员",
            tradingStyle: .value
        ),
        GroupChatAgent(
            id: "trend",
            name: "景气派",
            icon: "chart.line.uptrend.xyaxis",
            colorHex: "3B82F6",
            role: "行业周期研究员",
            tradingStyle: .trend
        ),
        GroupChatAgent(
            id: "quant",
            name: "排雷派",
            icon: "exclamationmark.shield",
            colorHex: "F59E0B",
            role: "反方排雷员",
            tradingStyle: .quant
        ),
    ]

    static func agent(for id: String) -> GroupChatAgent? {
        allAgents.first { $0.id == id }
    }

    static var orchestrator: GroupChatAgent { allAgents[0] }
}
