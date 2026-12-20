import Foundation

struct InvestmentStock: Codable, Identifiable, Hashable {
    let id: String
    let symbol: String
    let name: String
    let market: String
    let currentPrice: Double?
    let changePercent: Double?
    let currency: String?
    let source: String?
    let quoteTime: String?
    let quoteAvailable: Bool?

    var key: String { "\(market):\(id)" }
    var marketLabel: String {
        switch market {
        case "a_share": return "A 股"
        case "us_stock": return "美股"
        case "hk_stock": return "港股"
        default: return market
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, symbol, name, market, currency, source
        case currentPrice = "current_price", changePercent = "change_percent"
        case quoteTime = "quote_time", quoteAvailable = "quote_available"
    }
}

struct InvestmentMetric: Codable {
    let value: Double
    let unit: String
    let periodStart: String?
    let periodEnd: String?
    enum CodingKeys: String, CodingKey { case value, unit, periodStart = "period_start", periodEnd = "period_end" }
}

struct InvestmentReport: Codable, Identifiable {
    let form: String
    let kind: String?
    let filedDate: String
    let reportDate: String
    let accession: String
    let sourceURL: String
    let metrics: [String: InvestmentMetric]?
    var id: String { accession }
    var displayForm: String { kind == "earnings_release" ? "8-K 业绩公告" : form }
    enum CodingKeys: String, CodingKey {
        case form, kind, accession, metrics
        case filedDate = "filed_date", reportDate = "report_date", sourceURL = "source_url"
    }
}

struct InvestmentFundamentals: Codable {
    let eps: Double?
    let pe: Double?
    let forwardPE: Double?
    let nextEarningsDate: String?
    let status: String
    let message: String?
    let financialReports: [InvestmentReport]?
    enum CodingKeys: String, CodingKey {
        case eps, pe, status, message
        case forwardPE = "forward_pe", nextEarningsDate = "next_earnings_date"
        case financialReports = "financial_reports"
    }
}

struct InvestmentInsightSource: Codable, Identifiable {
    let label: String
    let url: String
    let date: String?
    var id: String { url }
}

struct InvestmentInsight: Codable {
    let code: String
    let status: String
    let accession: String?
    let reportDate: String?
    let generatedAt: String?
    let content: String?
    let message: String?
    let sources: [InvestmentInsightSource]?
    enum CodingKeys: String, CodingKey {
        case code, status, accession, content, message, sources
        case reportDate = "report_date", generatedAt = "generated_at"
    }
}

struct InvestmentInsightResponse: Codable { let insights: [String: InvestmentInsight] }
private struct InvestmentIgnoredResponse: Decodable {}

struct InvestmentThesis: Codable, Identifiable, Hashable {
    let id: UInt
    let market: String
    let stockCode: String
    let symbol: String
    let stockName: String
    let bullThesis: String
    let invalidation: String
    let baselinePrice: Double
    let baselinePE: Double?
    let checkStatus: String
    let checkSummary: String?
    let checkedAt: String?
    let updatedAt: String?

    var statusLabel: String {
        switch checkStatus {
        case "intact": return "逻辑维持"
        case "watch": return "需重点观察"
        case "challenged": return "触发证伪警示"
        default: return "待核对"
        }
    }

    var asStock: InvestmentStock {
        InvestmentStock(
            id: stockCode,
            symbol: symbol,
            name: stockName,
            market: market,
            currentPrice: baselinePrice > 0 ? baselinePrice : nil,
            changePercent: nil,
            currency: nil,
            source: nil,
            quoteTime: nil,
            quoteAvailable: nil
        )
    }

    enum CodingKeys: String, CodingKey {
        case id, market, symbol
        case stockCode = "stock_code"
        case stockName = "stock_name"
        case bullThesis = "bull_thesis"
        case invalidation
        case baselinePrice = "baseline_price"
        case baselinePE = "baseline_pe"
        case checkStatus = "check_status"
        case checkSummary = "check_summary"
        case checkedAt = "checked_at"
        case updatedAt = "updated_at"
    }
}

struct AIQuickAuditResult: Codable {
    let market: String
    let stockCode: String
    let name: String
    let generatedAt: String
    let content: String

    enum CodingKeys: String, CodingKey {
        case market, name, content
        case stockCode = "stock_code"
        case generatedAt = "generated_at"
    }
}

struct InvestmentAlert: Codable, Identifiable {
    let holdingID: String
    let targetPrice: Double
    var id: String { holdingID }
    enum CodingKeys: String, CodingKey { case holdingID = "holding_id", targetPrice = "target_price" }
}

struct InvestmentAlertResponse: Codable {
    let alerts: [InvestmentAlert]
    let email: String
    let mailerConfigured: Bool
    enum CodingKeys: String, CodingKey { case alerts, email, mailerConfigured = "mailer_configured" }
}

enum InvestmentRequestError: LocalizedError {
    case unauthenticated
    case invalidResponse
    case server(String)
    var errorDescription: String? {
        switch self {
        case .unauthenticated: return "请先登录后查看研究数据"
        case .invalidResponse: return "服务器返回的数据无法读取"
        case .server(let message): return message
        }
    }
}

final class InvestmentDataService {
    static let shared = InvestmentDataService()
    private let session: URLSession
    private let aiSession: URLSession
    private let decoder = JSONDecoder()

    private static let supportedMarkets: Set<String> = ["a_share", "us_stock", "hk_stock"]

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 40
        session = URLSession(configuration: configuration)

        let aiConfig = URLSessionConfiguration.default
        aiConfig.timeoutIntervalForRequest = 100
        aiConfig.timeoutIntervalForResource = 120
        aiSession = URLSession(configuration: aiConfig)
    }

    func get<T: Decodable>(_ path: String, authenticated: Bool = true) async throws -> T {
        try await send(path, method: "GET", authenticated: authenticated)
    }

    func send<T: Decodable>(
        _ path: String,
        method: String,
        body: [String: Any]? = nil,
        authenticated: Bool = true,
        longRunning: Bool = false
    ) async throws -> T {
        guard let url = URL(string: APIConfig.baseURL + path) else { throw InvestmentRequestError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let requestToken = authenticated ? AuthState.shared.token : nil
        if authenticated {
            guard let token = requestToken else { throw InvestmentRequestError.unauthenticated }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let client = longRunning ? aiSession : session
        let (data, response) = try await client.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw InvestmentRequestError.invalidResponse }
        if authenticated && response.statusCode == 401 {
            await MainActor.run {
                if AuthState.shared.token == requestToken {
                    AuthState.shared.signOut()
                }
            }
            throw InvestmentRequestError.unauthenticated
        }
        guard (200..<300).contains(response.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: String])?["error"]
            throw InvestmentRequestError.server(message ?? "请求失败 (\(response.statusCode))")
        }
        do { return try decoder.decode(T.self, from: data) }
        catch { throw InvestmentRequestError.invalidResponse }
    }

    func watchlist() async throws -> [InvestmentStock] {
        let rows: [InvestmentStock] = try await get("/api/v1/stocks/watchlist/all")
        return rows.filter { Self.supportedMarkets.contains($0.market) }
    }

    func search(_ query: String, market: String) async throws -> [InvestmentStock] {
        if market == "all" {
            return await withTaskGroup(of: [InvestmentStock].self) { group in
                for market in ["a_share", "us_stock", "hk_stock"] {
                    group.addTask { (try? await self.search(query, market: market)) ?? [] }
                }
                var rows: [InvestmentStock] = []
                for await result in group { rows.append(contentsOf: result) }
                return rows
            }
        }
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        return try await get("/api/v1/stocks/search?q=\(q)&market=\(market)", authenticated: false)
    }

    func add(_ stock: InvestmentStock) async throws {
        let _: [String: String] = try await send("/api/v1/stocks/watchlist", method: "POST", body: [
            "stock_code": stock.id, "symbol": stock.symbol, "name": stock.name, "market": stock.market
        ])
    }

    func remove(_ stock: InvestmentStock) async throws {
        let _: [String: String] = try await send("/api/v1/stocks/watchlist", method: "DELETE", body: ["stock_code": stock.id, "market": stock.market])
    }

    func fundamentals(_ stock: InvestmentStock) async throws -> InvestmentFundamentals {
        let code = stock.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? stock.id
        return try await get("/api/v1/stocks/fundamentals?market=\(stock.market)&code=\(code)", authenticated: false)
    }

    func insights() async throws -> [String: InvestmentInsight] {
        let response: InvestmentInsightResponse = try await get("/api/v1/stocks/watchlist/filing-insights")
        return response.insights
    }

    func refreshInsight(code: String, retry: Bool = false, accession: String? = nil) async throws {
        var body: [String: Any] = ["code": code, "retry": retry]
        if let accession { body["accession"] = accession }
        let _: InvestmentIgnoredResponse = try await send("/api/v1/stocks/watchlist/filing-insights/refresh", method: "POST", body: body)
    }

    // MARK: - Research Thesis Cards & AI Checkups

    func theses(market: String? = nil, code: String? = nil) async throws -> [InvestmentThesis] {
        var items: [String] = []
        if let market, !market.isEmpty {
            items.append("market=\(market.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? market)")
        }
        if let code, !code.isEmpty {
            items.append("code=\(code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code)")
        }
        let suffix = items.isEmpty ? "" : "?" + items.joined(separator: "&")
        return try await get("/api/v1/stocks/theses\(suffix)")
    }

    func saveThesis(
        stock: InvestmentStock,
        bullThesis: String,
        invalidation: String,
        baselinePrice: Double? = nil,
        baselinePE: Double? = nil
    ) async throws -> InvestmentThesis {
        var payload: [String: Any] = [
            "market": stock.market,
            "stock_code": stock.id,
            "symbol": stock.symbol,
            "stock_name": stock.name,
            "bull_thesis": bullThesis,
            "invalidation": invalidation
        ]
        if let price = baselinePrice, price > 0 { payload["baseline_price"] = price }
        if let pe = baselinePE, pe > 0 { payload["baseline_pe"] = pe }
        return try await send("/api/v1/stocks/theses", method: "PUT", body: payload)
    }

    func deleteThesis(market: String, code: String) async throws {
        let m = market.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? market
        let c = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code
        let _: [String: String] = try await send("/api/v1/stocks/theses?market=\(m)&code=\(c)", method: "DELETE")
    }

    func verifyThesis(market: String, code: String) async throws -> InvestmentThesis {
        try await send("/api/v1/stocks/theses/check", method: "POST", body: [
            "market": market,
            "stock_code": code
        ], longRunning: true)
    }

    func coldWaterRiskCheck(_ stock: InvestmentStock) async throws -> AIQuickAuditResult {
        try await send("/api/v1/stocks/risk-check", method: "POST", body: [
            "market": stock.market,
            "stock_code": stock.id,
            "name": stock.name
        ], longRunning: true)
    }

    func financialCheckup(_ stock: InvestmentStock) async throws -> AIQuickAuditResult {
        try await send("/api/v1/stocks/financial-checkup", method: "POST", body: [
            "market": stock.market,
            "stock_code": stock.id,
            "name": stock.name
        ], longRunning: true)
    }

    // MARK: - Price Alerts

    func alerts() async throws -> InvestmentAlertResponse { try await get("/api/v1/price-alerts") }

    func saveEmail(_ email: String) async throws {
        let _: [String: Bool] = try await send("/api/v1/price-alerts/settings", method: "PUT", body: ["email": email])
    }

    func saveAlert(holdingID: String, targetPrice: Double) async throws {
        let _: InvestmentAlert = try await send("/api/v1/price-alerts", method: "PUT", body: [
            "account_id": "watchlist", "holding_id": holdingID, "target_price": targetPrice, "direction": "auto"
        ])
    }

    func removeAlert(holdingID: String) async throws {
        let encoded = holdingID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? holdingID
        let _: [String: Bool] = try await send("/api/v1/price-alerts?holding_id=\(encoded)", method: "DELETE")
    }
}
