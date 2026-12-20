import SwiftUI

enum LegalDocumentKind: String, Identifiable {
    case terms
    case privacy
    case disclaimer

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: return "用户服务协议"
        case .privacy: return "隐私政策"
        case .disclaimer: return "研究参考与免责声明"
        }
    }
}

struct LegalDocumentSheet: View {
    let kind: LegalDocumentKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch kind {
                    case .terms:
                        section("一、服务定位", "慧投（WiseInvest）是一款面向个人研究者的公开市场信息整理与辅助阅读工具，提供公开行情查阅、财务报告摘要整理与研究问答记录同步功能。")
                        section("二、非投资咨询声明", "本应用不具备证券、期货或基金投资咨询机构资质，不提供任何荐股、买卖点指令、代客理财或交易执行服务。应用内由算法或人工智能生成的任何文字、图表、摘要均仅供个人学习与信息整理参考，不构成任何投资建议。")
                        section("三、账号使用与安全", "您应妥善保管账号及密码，不得利用本服务从事违反法律法规或侵害他人合法权益的行为。您可随时在「我的 → 账号信息」中申请永久注销账号。")
                    case .privacy:
                        section("一、我们收集的信息", "1. 账号凭证：仅在您主动注册或绑定时收集账号名、邮箱或手机号，密码仅以单向加密哈希（bcrypt）存储。\n2. 同步数据：您在登录状态下主动保存的自选研究列表、价格提醒设置与云端研究对话。\n3. 本机偏好：外观深浅色设置保存在本机 UserDefaults；登录令牌加密保存在系统钥匙串（Keychain）。")
                        section("二、信息使用与第三方处理", "当您主动发起 AI 研究问答或财报摘要整理时，您输入的查询问题会发送至模型接口以生成回复。我们不会出售您的个人信息，也不会用于广告追踪（NSPrivacyTracking 为关闭状态）。")
                        section("三、数据删除与账号注销", "您可在「我的 → 账号信息 → 注销账号」中一键永久删除您的账号及云端关联的自选、价格提醒、推送令牌和对话记录，本机缓存亦会同步清除。")
                    case .disclaimer:
                        section("重要风险与免责声明", "1. 本应用展示的公开行情、财务指标、新闻资讯及 AI 研究摘要均来自公开渠道或算法自动整理，可能存在延迟、遗漏或模型幻觉，请以交易所及上市公司官方披露公告为准。\n2. 本应用所有输出内容仅供个人研究学习参考，在任何情况下均不构成对任何证券或资产的买入、卖出或持有建议。\n3. 市场有风险，决策需谨慎。用户应独立作出判断并自行承担全部风险。")
                    }
                }
                .padding(20)
            }
            .background(Color.primaryBackground)
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .tint(.accentBlue)
    }

    private func section(_ heading: String, _ bodyText: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(heading)
                .font(.headline)
                .foregroundStyle(Color.textPrimary)
            Text(bodyText)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}
