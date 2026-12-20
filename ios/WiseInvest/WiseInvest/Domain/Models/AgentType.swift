import Foundation

/// AgentType maps conversation sessions to backend research agents.
enum AgentType: String, Codable, CaseIterable, Identifiable {
    // Market-based types (primary)
    case aShare  = "a_share"
    case usStock = "us_stock"
    case hkStock = "hk_stock"

    // Group chat roundtable
    case groupChat = "group_chat"

    // Legacy types (kept for backward compatibility with local history)
    case orchestrator      = "orchestrator"
    case conversation      = "conversation"
    case investmentAdvisor = "investment_advisor"

    var id: String { rawValue }

    init(market: Market) {
        switch market {
        case .aShare:  self = .aShare
        case .usStock: self = .usStock
        case .hkStock: self = .hkStock
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "a_share"
        self = AgentType(rawValue: raw) ?? .aShare
    }

    var displayName: String {
        switch self {
        case .aShare:          return "A 股"
        case .usStock:         return "美 股"
        case .hkStock:         return "港 股"
        case .groupChat:       return "慧投圆桌"
        case .orchestrator:    return "研究助手"
        case .conversation,
             .investmentAdvisor: return "公司研究"
        }
    }

    var description: String {
        switch self {
        case .aShare:          return "沪深北交所 · 财报体检与公司研究"
        case .usStock:         return "NYSE/NASDAQ · SEC 财报与基本面研究"
        case .hkStock:         return "香港交易所 · 港股财报与估值研究"
        case .groupChat:       return "多视角投委会辩论与反方排雷"
        case .orchestrator:    return "综合研究助手"
        case .conversation,
             .investmentAdvisor: return "公开市场资料整理"
        }
    }

    var icon: String {
        switch self {
        case .aShare:          return "chart.bar.xaxis"
        case .usStock:         return "dollarsign.circle"
        case .hkStock:         return "building.2"
        case .groupChat:       return "person.3"
        case .orchestrator:    return "brain.head.profile"
        case .conversation,
             .investmentAdvisor: return "doc.text.magnifyingglass"
        }
    }

    var gradientColors: [String] {
        switch self {
        case .aShare:          return ["B71C1C", "E53935"]
        case .usStock:         return ["0D47A1", "1976D2"]
        case .hkStock:         return ["20534C", "377C70"]
        case .groupChat:       return ["1A237E", "4A90E2"]
        case .orchestrator:    return ["9C27B0", "AB47BC"]
        case .conversation,
             .investmentAdvisor: return ["4CAF50", "66BB6A"]
        }
    }
}
