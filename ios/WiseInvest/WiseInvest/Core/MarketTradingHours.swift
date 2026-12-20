import Foundation

/// Determines whether a given stock market is currently in a trading session.
struct MarketTradingHours {

    static func isTradingNow(market: Market) -> Bool {
        switch market {
        case .aShare:  return isAShareTrading()
        case .usStock: return isUSStockTrading()
        case .hkStock: return isHKStockTrading()
        }
    }

    static func refreshInterval(market: Market) -> TimeInterval? {
        switch market {
        case .aShare:
            return isAShareTrading() ? 1 : nil
        case .usStock:
            return isUSStockTrading() ? 2 : nil
        case .hkStock:
            return isHKStockTrading() ? 3 : nil
        }
    }

    static func tradingStatus(market: Market) -> TradingStatus {
        switch market {
        case .aShare:
            if isAShareTrading() {
                return .open("交易中")
            } else if isAShareLunchBreak() {
                return .lunchBreak("午间休市")
            } else {
                return .closed("已收盘")
            }
        case .usStock:
            if isUSStockTrading() {
                return .open("交易中")
            } else if isUSPreMarket() {
                return .preMarket("盘前交易")
            } else if isUSAfterHours() {
                return .afterHours("盘后交易")
            } else {
                return .closed("已收盘")
            }
        case .hkStock:
            if isHKStockTrading() {
                return .open("交易中")
            } else if isHKLunchBreak() {
                return .lunchBreak("午间休市")
            } else {
                return .closed("已收盘")
            }
        }
    }

    enum TradingStatus {
        case open(String)
        case lunchBreak(String)
        case preMarket(String)
        case afterHours(String)
        case closed(String)

        var label: String {
            switch self {
            case .open(let s), .lunchBreak(let s), .preMarket(let s),
                 .afterHours(let s), .closed(let s):
                return s
            }
        }

        var isActive: Bool {
            switch self {
            case .open, .preMarket, .afterHours: return true
            case .lunchBreak, .closed: return false
            }
        }
    }

    // MARK: - A-Share (Mon–Fri 09:30–11:30, 13:00–15:00 CST)

    private static func isAShareTrading() -> Bool {
        guard let minute = weekdayMinute(in: "Asia/Shanghai") else { return false }
        return (minute >= 9 * 60 + 30 && minute < 11 * 60 + 30)
            || (minute >= 13 * 60 && minute < 15 * 60)
    }

    private static func isAShareLunchBreak() -> Bool {
        guard let minute = weekdayMinute(in: "Asia/Shanghai") else { return false }
        return minute >= 11 * 60 + 30 && minute < 13 * 60
    }

    // MARK: - HKEX (Mon–Fri 09:30–12:00, 13:00–16:00 HKT)

    private static func isHKStockTrading() -> Bool {
        guard let minute = weekdayMinute(in: "Asia/Hong_Kong") else { return false }
        return (minute >= 9 * 60 + 30 && minute < 12 * 60)
            || (minute >= 13 * 60 && minute < 16 * 60)
    }

    private static func isHKLunchBreak() -> Bool {
        guard let minute = weekdayMinute(in: "Asia/Hong_Kong") else { return false }
        return minute >= 12 * 60 && minute < 13 * 60
    }

    // MARK: - US Stock (NYSE / NASDAQ)

    private static func isUSStockTrading() -> Bool {
        guard let minute = weekdayMinute(in: "America/New_York") else { return false }
        return minute >= 9 * 60 + 30 && minute < 16 * 60
    }

    private static func isUSPreMarket() -> Bool {
        guard let minute = weekdayMinute(in: "America/New_York") else { return false }
        return minute >= 4 * 60 && minute < 9 * 60 + 30
    }

    private static func isUSAfterHours() -> Bool {
        guard let minute = weekdayMinute(in: "America/New_York") else { return false }
        return minute >= 16 * 60 && minute < 20 * 60
    }

    private static func weekdayMinute(in identifier: String) -> Int? {
        guard let tz = TimeZone(identifier: identifier) else { return nil }
        var cal = Calendar.current
        cal.timeZone = tz
        let comps = cal.dateComponents([.weekday, .hour, .minute], from: Date())
        guard let wd = comps.weekday, (2...6).contains(wd),
              let h = comps.hour, let m = comps.minute else { return nil }
        return h * 60 + m
    }
}
