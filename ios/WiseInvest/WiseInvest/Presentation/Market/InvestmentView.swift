import SwiftUI

private enum InvestmentMarket: String, CaseIterable, Identifiable {
    case all, aShare = "a_share", usStock = "us_stock", hkStock = "hk_stock"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .aShare: return "A 股"
        case .usStock: return "美股"
        case .hkStock: return "港股"
        }
    }
}

struct InvestmentView: View {
    @EnvironmentObject private var authState: AuthState
    @State private var tab = 0
    @State private var marketFilter = "all"
    @State private var stocks: [InvestmentStock] = []
    @State private var theses: [InvestmentThesis] = []
    @State private var query = ""
    @State private var results: [InvestmentStock] = []
    @State private var alertState: InvestmentAlertResponse?
    @State private var email = ""
    @State private var emailStatus: String?
    @State private var loading = false
    @State private var error: String?
    private let service = InvestmentDataService.shared

    private var filteredStocks: [InvestmentStock] {
        marketFilter == "all" ? stocks : stocks.filter { $0.market == marketFilter }
    }

    private var filteredTheses: [InvestmentThesis] {
        marketFilter == "all" ? theses : theses.filter { $0.market == marketFilter }
    }

    private var thesisByKey: [String: InvestmentThesis] {
        Dictionary(uniqueKeysWithValues: theses.map { ("\($0.market):\($0.stockCode.lowercased())", $0) })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("公司研究工作台").font(.caption).foregroundStyle(.secondary)
                        Text("自选与逻辑库").font(.system(size: 31, weight: .semibold))
                        Text("一手财报成绩单、反方泼冷水排雷与你的研究逻辑卡").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.top, 14)

                    Picker("内容", selection: $tab) {
                        Text("自选公司").tag(0)
                        Text("研究逻辑卡").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if authState.isAuthenticated {
                        if tab == 0 { watchlistContent } else { thesesContent }
                    } else {
                        SignInGate(feature: tab == 0 ? "自选研究库" : "研究逻辑卡")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .background(Color.primaryBackground)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: InvestmentStock.self) { stock in
                InvestmentResearchView(stock: stock)
            }
            .refreshable { await load() }
            .task(id: tab) { await load() }
            .task(id: query) { await search() }
        }
    }

    private var watchlistContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error {
                issueNotice("请求暂未完成", details: error)
            }
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索 A 股 / 港股 / 美股名称或代码", text: $query)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 12))

            if !results.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(results) { stock in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(stock.name).font(.subheadline.weight(.medium))
                                Text("\(stock.symbol) · \(stock.marketLabel)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("加入自选") { Task { await add(stock) } }
                                .font(.subheadline.weight(.medium))
                        }
                        .padding(.vertical, 6)
                    }
                }
                .investmentCard()
            }

            HStack {
                Text("关注列表").font(.headline)
                Spacer()
                Text("点击公司进入财报成绩单、泼冷水与逻辑卡").font(.caption).foregroundStyle(.secondary)
            }

            marketFilterBar

            if loading && stocks.isEmpty {
                ProgressView("正在更新数据…").frame(maxWidth: .infinity).padding(30)
            } else if filteredStocks.isEmpty {
                Text("暂无自选公司，可在上方搜索 A 股、美股或港股添加。")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .investmentCard()
            }

            ForEach(filteredStocks) { stock in
                let attachedThesis = thesisByKey["\(stock.market):\(stock.id.lowercased())"]
                NavigationLink(value: stock) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(stock.name).font(.headline).foregroundStyle(.primary)
                                    if let attachedThesis {
                                        thesisBadge(attachedThesis)
                                    }
                                }
                                Text("\(stock.symbol) · \(stock.marketLabel)").font(.caption).foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    Text(stock.currentPrice.map { String(format: "%.2f", $0) } ?? "—")
                                        .font(.title3.weight(.semibold)).foregroundStyle(.primary)
                                    Text(stock.currency ?? "").font(.caption).foregroundStyle(.secondary)
                                    if let change = stock.changePercent {
                                        Text(String(format: "%+.2f%%", change)).font(.caption)
                                            .foregroundStyle(change >= 0 ? .red : .green)
                                    }
                                }
                            }
                            Spacer()
                            Button { Task { await remove(stock) } } label: {
                                Image(systemName: "trash").font(.subheadline).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        if let attachedThesis {
                            Text("关注逻辑：\(attachedThesis.bullThesis)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .investmentCard()
                }
                .buttonStyle(.plain)
            }

            emailNotificationCard
        }
    }

    private var thesesContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error {
                issueNotice("请求暂未完成", details: error)
            }

            marketFilterBar

            if loading && theses.isEmpty {
                ProgressView("正在读取研究逻辑卡…").frame(maxWidth: .infinity).padding(30)
            } else if filteredTheses.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("还没有记录研究逻辑卡").font(.headline)
                    Text("在自选公司或个股详情页进入「深度体检」，写下你看好一家公司的核心理由与证伪红线。后续出新财报或公告时，可由 AI 一键核对当初逻辑是否动摇。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .investmentCard()
            }

            ForEach(filteredTheses) { item in
                NavigationLink(value: item.asStock) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.stockName).font(.headline).foregroundStyle(.primary)
                                Text("\(item.symbol) · \(item.asStock.marketLabel)" + (item.baselinePrice > 0 ? String(format: " · 记录基准价 %.2f", item.baselinePrice) : ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            thesisBadge(item)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("关注理由：\(item.bullThesis)")
                                .font(.subheadline)
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(3)
                            if !item.invalidation.isEmpty {
                                Text("证伪红线：\(item.invalidation)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }

                        HStack {
                            Text("点击核对最新逻辑 / 查看财报体检")
                                .font(.caption)
                                .foregroundStyle(Color.accentBlue)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .investmentCard()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var marketFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton("全部", id: "all")
                ForEach(InvestmentMarket.allCases.filter { $0 != .all }) { market in
                    filterButton(market.title, id: market.id)
                }
            }
        }
    }

    private var emailNotificationCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("目标价提醒邮箱").font(.headline)
            Text("在公司深度研究页设定目标价后，触达时将发送邮件提醒。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                TextField("接收提醒的邮箱", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .padding(10)
                    .background(Color.primaryBackground, in: RoundedRectangle(cornerRadius: 8))
                Button("保存") { Task { await saveEmail() } }
                    .font(.subheadline.weight(.medium))
            }
            if let emailStatus {
                Text(emailStatus).font(.caption).foregroundStyle(Color.accentBlue)
            } else if alertState?.mailerConfigured == false {
                Text("服务端邮件尚未配置，提醒暂不会发送。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .investmentCard()
    }

    private func thesisBadge(_ item: InvestmentThesis) -> some View {
        let color: Color = {
            switch item.checkStatus {
            case "intact": return .green
            case "watch": return .orange
            case "challenged": return .red
            default: return .secondary
            }
        }()
        return Text(item.statusLabel)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func filterButton(_ title: String, id: String) -> some View {
        Button(title) { marketFilter = id }
            .font(.subheadline)
            .foregroundStyle(marketFilter == id ? Color.white : Color.textPrimary)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(marketFilter == id ? Color.accentBlue : Color.secondaryBackground, in: Capsule())
    }

    private func issueNotice(_ title: String, details: String) -> some View {
        DisclosureGroup {
            Text(details)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        } label: {
            Label(title, systemImage: "exclamationmark.circle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.textPrimary)
        }
        .tint(Color.textSecondary)
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    @MainActor private func load() async {
        guard authState.isAuthenticated else { return }
        loading = true
        defer { loading = false }
        error = nil
        async let watchlistTask = try? service.watchlist()
        async let thesesTask = try? service.theses()
        async let alertsTask = try? service.alerts()
        let (loadedStocks, loadedTheses, loadedAlerts) = await (watchlistTask, thesesTask, alertsTask)
        guard !Task.isCancelled else { return }
        if let loadedStocks { stocks = loadedStocks }
        if let loadedTheses { theses = loadedTheses }
        if let loadedAlerts {
            alertState = loadedAlerts
            if email.isEmpty { email = loadedAlerts.email }
        }
    }

    @MainActor private func search() async {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { results = []; return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        do { results = try await service.search(value, market: InvestmentMarket.all.rawValue) }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    @MainActor private func add(_ stock: InvestmentStock) async {
        do { try await service.add(stock); query = ""; results = []; stocks = try await service.watchlist() }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func remove(_ stock: InvestmentStock) async {
        do { try await service.remove(stock); stocks = try await service.watchlist() }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func saveEmail() async {
        emailStatus = nil
        do {
            try await service.saveEmail(email.trimmingCharacters(in: .whitespacesAndNewlines))
            alertState = try await service.alerts()
            emailStatus = "提醒邮箱已保存"
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct InvestmentCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(16)
            .foregroundStyle(Color.textPrimary)
            .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func investmentCard() -> some View { modifier(InvestmentCardModifier()) }
}
