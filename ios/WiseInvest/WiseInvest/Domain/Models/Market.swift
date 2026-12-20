import SwiftUI

/// The public stock market modules of WiseInvest.
enum Market: String, Codable, CaseIterable, Identifiable {
    case aShare  = "a_share"
    case usStock = "us_stock"
    case hkStock = "hk_stock"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .aShare:  return "A 股"
        case .usStock: return "美 股"
        case .hkStock: return "港 股"
        }
    }

    var subtitle: String {
        switch self {
        case .aShare:  return "沪深北交所"
        case .usStock: return "NYSE · NASDAQ"
        case .hkStock: return "香港交易所 · HKD"
        }
    }

    var description: String {
        switch self {
        case .aShare:  return "财报体检 · 行业景气 · 风险排雷"
        case .usStock: return "SEC 一手财报 · 商业模式 · 预期差"
        case .hkStock: return "港股财报 · 估值比较 · 行业研究"
        }
    }

    var icon: String {
        switch self {
        case .aShare:  return "chart.bar.xaxis"
        case .usStock: return "dollarsign.circle"
        case .hkStock: return "building.2"
        }
    }

    var gradientColors: [Color] {
        [.accentBlue, .accentBlue]
    }

    var accentColor: Color { .accentBlue }

    /// Maps to the backend agent_type string
    var agentType: String { rawValue }

    /// Welcome message shown when opening a new conversation
    var welcomeMessage: String {
        switch self {
        case .aShare:
            return "你好！我是你的 A 股公司与财报研究助手。\n\n我可以帮你拆解上市公司财务质量、梳理行业景气周期、排查估值与经营风险。\n\n想研究哪家公司？"
        case .usStock:
            return "Hi！我是你的美股财报与基本面研究助手。\n\n我可以帮你深读 SEC 财报披露、对比管理层指引预期差以及梳理宏观环境影响。\n\n想研究哪只美股？"
        case .hkStock:
            return "你好！我是你的港股公开市场研究助手。\n\n可以帮你研读港股上市公司财报、对比商业模式与估值结构、排查潜在风险点。\n\n想研究哪家港股公司？"
        }
    }
}
