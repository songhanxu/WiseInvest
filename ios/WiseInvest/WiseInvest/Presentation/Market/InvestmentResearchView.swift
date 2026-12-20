import SwiftUI

struct InvestmentResearchView: View {
    @EnvironmentObject private var authState: AuthState
    let stock: InvestmentStock

    @State private var fundamentals: InvestmentFundamentals?
    @State private var insight: InvestmentInsight?
    @State private var financialReportCard: AIQuickAuditResult?
    @State private var isGeneratingReportCard = false
    @State private var coldWaterAudit: AIQuickAuditResult?
    @State private var isRunningColdWater = false

    @State private var thesis: InvestmentThesis?
    @State private var bullDraft = ""
    @State private var invalidationDraft = ""
    @State private var isSavingThesis = false
    @State private var isVerifyingThesis = false
    @State private var thesisFeedback: String?

    @State private var targetPrice = ""
    @State private var hasAlert = false
    @State private var loading = true
    @State private var error: String?

    private let service = InvestmentDataService.shared

    private var holdingID: String { "watchlist:\(stock.market):\(stock.id)" }
    private var latestReport: InvestmentReport? { fundamentals?.financialReports?.first }
    private var insightIsCurrent: Bool {
        insight?.status == "ready" && insight?.accession == latestReport?.accession
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(stock.marketLabel) · \(stock.symbol)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(stock.name).font(.system(size: 30, weight: .semibold))
                    Text("一手财报成绩单 · 反方泼冷水排雷 · 研究逻辑追踪").font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.top, 14)

                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 10))
                }
                if loading { ProgressView("正在读取公开财务与研究数据…").frame(maxWidth: .infinity).padding(30) }

                if let fundamentals {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("核心财务概览").font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 16) {
                            metric("每股收益 EPS", value: fundamentals.eps)
                            metric("市盈率 PE", value: fundamentals.pe)
                            metric("预期 PE", value: fundamentals.forwardPE)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("下次财报").font(.caption).foregroundStyle(.secondary)
                                Text(fundamentals.nextEarningsDate ?? "待确认")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let message = fundamentals.message, !message.isEmpty {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .researchCard()
                }

                // ── 招牌一：财报与基本面成绩单（跨三大市场） ─────────────────────────
                financialReportSection

                // ── 招牌二：一键泼冷水（反方风险排雷） ─────────────────────────────
                coldWaterSection

                // ── 招牌三：我的研究逻辑卡与 AI 兑现核对 ───────────────────────────
                thesisSection

                if stock.market == "us_stock" {
                    VStack(alignment: .leading, spacing: 14) {
                        DisclosureGroup("SEC 财报申报原文与标准化科目") {
                            if fundamentals?.financialReports?.isEmpty != false {
                                Text("暂无可核验的 SEC 财报").font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(fundamentals?.financialReports ?? []) { report in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(report.displayForm) · \(report.reportDate)").font(.subheadline.weight(.semibold))
                                    Text("提交 SEC \(report.filedDate)").font(.caption).foregroundStyle(.secondary)
                                    if report.kind == "earnings_release" {
                                        Text("业绩发布稿；完整 10-Q/10-K 尚未提交。")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    ForEach((report.metrics ?? [:]).keys.sorted(), id: \.self) { key in
                                        if let metric = report.metrics?[key] {
                                            HStack(alignment: .top) {
                                                Text(Self.metricLabel(key)).foregroundStyle(.secondary)
                                                Spacer()
                                                Text("\(metric.value.formatted()) \(metric.unit)")
                                            }.font(.caption)
                                        }
                                    }
                                    if let url = URL(string: report.sourceURL), url.scheme == "https" {
                                        Link("查看 SEC 官方原文 ↗", destination: url).font(.subheadline)
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                    .researchCard()
                }

                // ── 目标价邮件提醒 ───────────────────────────────────────────────
                if !authState.isAuthenticated {
                    SignInGate(feature: "目标价提醒")
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("目标价提醒").font(.headline)
                        Text("达到目标价后发送邮件通知。接收邮箱可在「研究库」页底部设置。")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            TextField("目标价格", text: $targetPrice).keyboardType(.decimalPad)
                                .padding(10).background(Color.primaryBackground, in: RoundedRectangle(cornerRadius: 8))
                            Button("保存") { Task { await saveAlert() } }
                            if hasAlert { Button("删除", role: .destructive) { Task { await removeAlert() } } }
                        }
                        .font(.subheadline)
                    }
                    .researchCard()
                }

                Text("免责声明：以上所有公开财务数据、排雷审视与逻辑核对内容仅供个人研究参考，不构成任何证券投资建议。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .background(Color.primaryBackground)
        .navigationTitle("公司深度体检")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .task(id: insight?.status) {
            guard insight?.status == "pending" else { return }
            while !Task.isCancelled && insight?.status == "pending" {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { await fetchInsight() }
            }
        }
    }

    // MARK: - Section 1: Financial Report Card

    @ViewBuilder
    private var financialReportSection: some View {
        if !authState.isAuthenticated {
            SignInGate(feature: "财报与基本面成绩单")
        } else if stock.market == "us_stock" && latestReport != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("SEC 一手财报成绩单", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(Color.accentBlue)
                    Spacer()
                    if insight != nil {
                        Button(insight?.status == "pending" ? "生成中…" : "重新解读") {
                            Task { await refreshInsight(retry: true) }
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(insight?.status == "pending")
                    }
                }
                if insightIsCurrent, let insight {
                    Text("报告期末 \(insight.reportDate ?? "—") · 更新 \(Self.displayDate(insight.generatedAt))")
                        .font(.caption).foregroundStyle(.secondary)
                    ResearchInsightText(content: insight.content ?? "")
                    if let sources = insight.sources, !sources.isEmpty {
                        Divider()
                        Text("一手核验来源").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(sources) { source in
                            if let url = URL(string: source.url), url.scheme == "https" {
                                Link(source.label + " ↗", destination: url).font(.caption)
                            }
                        }
                    }
                } else if insight?.status == "pending" {
                    HStack(spacing: 10) { ProgressView(); Text("正在核对 SEC 申报原文并生成财报成绩单…") }
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text(insight?.message ?? "直连 SEC 最新定期报告或 8-K 业绩公告，核验同口径同比与盈利含金量。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        Task { await refreshInsight(retry: true) }
                    } label: {
                        Text(insight?.status == "failed" ? "重试财报解读" : "生成最新 SEC 财报成绩单")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(.white)
                            .background(Color.accentBlue, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .researchCard()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("财报与基本面成绩单", systemImage: "doc.text.magnifyingglass")
                        .font(.headline)
                    Spacer()
                    if financialReportCard != nil {
                        Button(isGeneratingReportCard ? "生成中…" : "刷新成绩单") {
                            Task { await runFinancialCheckup() }
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(isGeneratingReportCard)
                    }
                }
                Text("结合公开估值数据与最新业绩披露，梳理业绩表现、盈利含金量及下季必看指标。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if isGeneratingReportCard {
                    HStack(spacing: 10) { ProgressView(); Text("正在检索公开财报与基本面指标…") }
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if let card = financialReportCard {
                    ResearchInsightText(content: card.content)
                } else {
                    Button {
                        Task { await runFinancialCheckup() }
                    } label: {
                        Text("生成财报与基本面成绩单")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(.white)
                            .background(Color.accentBlue, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .researchCard()
        }
    }

    // MARK: - Section 2: Cold Water Risk Check

    @ViewBuilder
    private var coldWaterSection: some View {
        if !authState.isAuthenticated {
            SignInGate(feature: "反方泼冷水排雷")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("帮我泼盆冷水 · 反方排雷", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Spacer()
                    if coldWaterAudit != nil {
                        Button(isRunningColdWater ? "排雷中…" : "重新排雷") {
                            Task { await runColdWater() }
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(isRunningColdWater)
                    }
                }
                Text("专治冲动上头：站在“魔鬼代言人”反方视角，专挑估值透支、财务隐患、竞争恶化与证伪红线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if isRunningColdWater {
                    HStack(spacing: 10) { ProgressView(); Text("正在从反方视角排查潜在隐患…") }
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if let audit = coldWaterAudit {
                    ResearchInsightText(content: audit.content)
                } else {
                    Button {
                        Task { await runColdWater() }
                    } label: {
                        Text("一键泼冷水（排查潜在风险）")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(.orange)
                            .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .researchCard()
        }
    }

    // MARK: - Section 3: Research Thesis Card

    @ViewBuilder
    private var thesisSection: some View {
        if !authState.isAuthenticated {
            SignInGate(feature: "研究逻辑卡")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("我的研究逻辑卡", systemImage: "note.text")
                        .font(.headline)
                    Spacer()
                    if let thesis {
                        statusPill(thesis)
                    }
                }
                Text("记下你关注这家公司的核心理由与证伪红线（自动记录基准价）。后续财报或消息更新时，让 AI 对照核验逻辑是否动摇。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let thesis, thesis.baselinePrice > 0 {
                    Text(String(format: "记录时基准价：%.2f", thesis.baselinePrice))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentBlue)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("核心关注理由（为什么关注它）").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    TextField("例如：AI 带动数据中心高毛利业务维持 30%+ 增长", text: $bullDraft, axis: .vertical)
                        .lineLimit(2...5)
                        .padding(10)
                        .background(Color.primaryBackground, in: RoundedRectangle(cornerRadius: 8))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("证伪条件（出现什么信号说明我看错了）").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    TextField("例如：核心业务毛利率连续两季下滑或大客户资本开支转负", text: $invalidationDraft, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(10)
                        .background(Color.primaryBackground, in: RoundedRectangle(cornerRadius: 8))
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await saveThesis() }
                    } label: {
                        Text(isSavingThesis ? "保存中…" : "保存逻辑卡")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(.white)
                            .background(bullDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.gray : Color.accentBlue, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .disabled(isSavingThesis || bullDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if thesis != nil {
                        Button {
                            Task { await verifyThesis() }
                        } label: {
                            HStack(spacing: 6) {
                                if isVerifyingThesis { ProgressView().controlSize(.small) }
                                Text(isVerifyingThesis ? "核对中…" : "AI 核对逻辑")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(Color.accentBlue)
                            .background(Color.accentBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .disabled(isVerifyingThesis || isSavingThesis)
                    }
                }

                if let thesisFeedback {
                    Text(thesisFeedback).font(.caption).foregroundStyle(Color.accentBlue)
                }

                if let summary = thesis?.checkSummary, !summary.isEmpty {
                    Divider()
                    HStack {
                        Text("最近一次 AI 逻辑核对").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        if let checkedAt = thesis?.checkedAt {
                            Text(Self.displayDate(checkedAt)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    ResearchInsightText(content: summary)
                }
            }
            .researchCard()
        }
    }

    private func statusPill(_ item: InvestmentThesis) -> some View {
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

    private func metric(_ title: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.map { $0.formatted() } ?? "—").font(.title3.weight(.semibold))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func metricLabel(_ key: String) -> String {
        ["revenue": "营业收入", "net_income": "净利润", "assets": "总资产", "liabilities": "总负债",
         "equity": "股东权益", "operating_cash_flow": "经营现金流" ][key] ?? key.replacingOccurrences(of: "_", with: " ")
    }

    private static func displayDate(_ value: String?) -> String {
        guard let value, let date = ISO8601DateFormatter().date(from: value) else { return value ?? "—" }
        return date.formatted(date: .numeric, time: .shortened)
    }

    @MainActor private func load() async {
        loading = true; error = nil
        do { fundamentals = try await service.fundamentals(stock) }
        catch { self.error = error.localizedDescription }

        if authState.isAuthenticated {
            if let alerts = try? await service.alerts() {
                let alert = alerts.alerts.first { $0.holdingID == holdingID }
                hasAlert = alert != nil
                targetPrice = alert.map { String($0.targetPrice) } ?? ""
            }
            if let saved = try? await service.theses(market: stock.market, code: stock.id).first {
                thesis = saved
                bullDraft = saved.bullThesis
                invalidationDraft = saved.invalidation
            }
            if stock.market == "us_stock" && latestReport != nil {
                await fetchInsight()
            }
        }
        loading = false
    }

    @MainActor private func fetchInsight() async {
        do {
            let map = try await service.insights()
            insight = map[stock.id.uppercased()] ?? map[stock.id]
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func refreshInsight(retry: Bool) async {
        do {
            try await service.refreshInsight(code: stock.id, retry: retry, accession: retry ? latestReport?.accession : nil)
            await fetchInsight()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func runFinancialCheckup() async {
        guard !isGeneratingReportCard else { return }
        isGeneratingReportCard = true
        error = nil
        defer { isGeneratingReportCard = false }
        do { financialReportCard = try await service.financialCheckup(stock) }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func runColdWater() async {
        guard !isRunningColdWater else { return }
        isRunningColdWater = true
        error = nil
        defer { isRunningColdWater = false }
        do { coldWaterAudit = try await service.coldWaterRiskCheck(stock) }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func saveThesis() async {
        let bull = bullDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bull.isEmpty, !isSavingThesis else { return }
        isSavingThesis = true
        thesisFeedback = nil
        error = nil
        defer { isSavingThesis = false }
        do {
            let saved = try await service.saveThesis(
                stock: stock,
                bullThesis: bull,
                invalidation: invalidationDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                baselinePrice: stock.currentPrice,
                baselinePE: fundamentals?.pe
            )
            thesis = saved
            thesisFeedback = "研究逻辑卡已保存"
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor private func verifyThesis() async {
        guard !isVerifyingThesis else { return }
        isVerifyingThesis = true
        thesisFeedback = nil
        error = nil
        defer { isVerifyingThesis = false }
        do {
            if thesis == nil || thesis?.bullThesis != bullDraft.trimmingCharacters(in: .whitespacesAndNewlines) || thesis?.invalidation != invalidationDraft.trimmingCharacters(in: .whitespacesAndNewlines) {
                _ = try await service.saveThesis(
                    stock: stock,
                    bullThesis: bullDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                    invalidation: invalidationDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                    baselinePrice: stock.currentPrice,
                    baselinePE: fundamentals?.pe
                )
            }
            let verified = try await service.verifyThesis(market: stock.market, code: stock.id)
            thesis = verified
            thesisFeedback = "已结合最新公开数据完成逻辑核对"
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor private func saveAlert() async {
        guard let price = Double(targetPrice), price.isFinite, price > 0 else {
            error = "请输入有效的目标价格"; return
        }
        do { try await service.saveAlert(holdingID: holdingID, targetPrice: price); hasAlert = true; error = nil }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func removeAlert() async {
        do { try await service.removeAlert(holdingID: holdingID); hasAlert = false; targetPrice = "" }
        catch { self.error = error.localizedDescription }
    }
}

private struct InvestmentResearchCard: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .foregroundStyle(Color.textPrimary)
            .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func researchCard() -> some View { modifier(InvestmentResearchCard()) }
}

private struct ResearchInsightText: View {
    let content: String

    private struct Block {
        enum Kind { case paragraph, heading, bullet, numbered, quote, divider }
        let kind: Kind
        let text: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block.kind {
                case .paragraph:
                    Text(LocalizedStringKey("　　" + block.text))
                        .font(.body)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 6)
                case .heading:
                    Text(LocalizedStringKey(block.text))
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 4)
                case .bullet:
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("•")
                        Text(LocalizedStringKey(block.text))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.body)
                case .numbered:
                    Text(LocalizedStringKey(block.text))
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                case .quote:
                    Text(LocalizedStringKey(block.text))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 10)
                case .divider:
                    Divider()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var blocks: [Block] {
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var result: [Block] = []
        var paragraph: [String] = []
        func flushParagraph() {
            if !paragraph.isEmpty {
                let text = paragraph.reduce("") { joined, line in
                    guard !joined.isEmpty else { return line }
                    let needsSpace = (joined.unicodeScalars.last?.isASCII ?? false)
                        && (line.unicodeScalars.first?.isASCII ?? false)
                    return joined + (needsSpace ? " " : "") + line
                }
                result.append(Block(kind: .paragraph, text: text))
                paragraph.removeAll()
            }
        }
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { flushParagraph(); continue }
            if line.range(of: #"^#{1,6} "#, options: .regularExpression) != nil {
                flushParagraph()
                result.append(Block(kind: .heading, text: String(line.drop { $0 == "#" || $0 == " " })))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                flushParagraph()
                result.append(Block(kind: .bullet, text: String(line.dropFirst(2))))
            } else if line.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil {
                flushParagraph()
                result.append(Block(kind: .numbered, text: line))
            } else if line.hasPrefix("> ") {
                flushParagraph()
                result.append(Block(kind: .quote, text: String(line.dropFirst(2))))
            } else if line == "---" || line == "***" {
                flushParagraph()
                result.append(Block(kind: .divider, text: ""))
            } else {
                if let previous = paragraph.last, let end = previous.last, "。！？".contains(end) {
                    flushParagraph()
                }
                paragraph.append(line)
            }
        }
        flushParagraph()
        return result
    }
}
