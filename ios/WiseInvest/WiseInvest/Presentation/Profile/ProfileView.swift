import SwiftUI
import Combine

struct ProfileView: View {
    @EnvironmentObject var authState: AuthState
    @AppStorage("appearance") private var appearance = "dark"
    @State private var showSignOutConfirmation = false
    @State private var showDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var presentedInfo: ProfileInfo?
    @State private var legalSheet: LegalDocumentKind?
    @State private var versionTapCount = 0
    @State private var showDeveloperEndpointEditor = false
    @State private var customEndpointDraft = APIConfig.customBaseURL ?? ""
    @State private var deleteCancellable: AnyCancellable?

    private enum ProfileInfo: String, Identifiable {
        case account, data, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .account: return "账号信息"
            case .data: return "数据与同步"
            case .about: return "关于慧投"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        if authState.isAuthenticated { presentedInfo = .account }
                        else { authState.showLogin() }
                    } label: {
                        HStack(spacing: 14) {
                            accountAvatar
                            VStack(alignment: .leading, spacing: 5) {
                                Text(authState.isAuthenticated ? authState.currentUser?.effectiveName ?? "我的账户" : "登录慧投")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.textPrimary)
                                Text(authState.isAuthenticated ? "查看账号信息与安全设置" : "同步自选与研究记录")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.textSecondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.textTertiary)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile.account")
                }
                .listRowBackground(Color.secondaryBackground)

                Section("外观") {
                    Toggle(isOn: Binding(
                        get: { appearance == "dark" },
                        set: { appearance = $0 ? "dark" : "light" }
                    )) {
                        settingsLabel("深色模式", icon: "moon")
                    }
                    .tint(.accentBlue)
                    .accessibilityIdentifier("profile.appearance")
                }
                .listRowBackground(Color.secondaryBackground)

                Section("通用") {
                    Button { presentedInfo = .data } label: {
                        settingsRow("数据与同步", icon: "arrow.triangle.2.circlepath")
                    }
                    Button { presentedInfo = .about } label: {
                        settingsRow("关于慧投", icon: "info.circle")
                    }
                }
                .listRowBackground(Color.secondaryBackground)

                Section("协议与声明") {
                    Button { legalSheet = .disclaimer } label: {
                        settingsRow("研究参考与免责声明", icon: "exclamationmark.shield")
                    }
                    Button { legalSheet = .terms } label: {
                        settingsRow("用户服务协议", icon: "doc.text")
                    }
                    Button { legalSheet = .privacy } label: {
                        settingsRow("隐私政策", icon: "hand.raised")
                    }
                }
                .listRowBackground(Color.secondaryBackground)

                if authState.isAuthenticated {
                    Section {
                        Button("退出登录", role: .destructive) { showSignOutConfirmation = true }
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }
                    .listRowBackground(Color.secondaryBackground)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(24)
            .scrollContentBackground(.hidden)
            .background(Color.primaryBackground)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
        }
        .confirmationDialog("确认退出登录？", isPresented: $showSignOutConfirmation) {
            Button("退出登录", role: .destructive) { authState.signOut() }
            Button("取消", role: .cancel) {}
        }
        .alert("无法注销账号", isPresented: Binding(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button("好", role: .cancel) { deleteAccountError = nil }
        } message: {
            Text(deleteAccountError ?? "")
        }
        .sheet(item: $legalSheet) { doc in
            LegalDocumentSheet(kind: doc)
        }
        .sheet(item: $presentedInfo) { info in
            NavigationStack {
                List {
                    switch info {
                    case .account:
                        if let user = authState.currentUser {
                            Section("基本信息") {
                                LabeledContent("昵称", value: user.effectiveName)
                                LabeledContent("用户 ID", value: String(user.id))
                                if let email = user.email, !email.isEmpty {
                                    LabeledContent("邮箱", value: email)
                                }
                                if let phone = user.phone, !phone.isEmpty {
                                    LabeledContent("手机号", value: phone)
                                }
                            }
                            Section {
                                Button(role: .destructive) {
                                    showDeleteAccountConfirmation = true
                                } label: {
                                    HStack {
                                        if isDeletingAccount {
                                            ProgressView().padding(.trailing, 6)
                                        }
                                        Text(isDeletingAccount ? "正在注销账号…" : "注销账号")
                                    }
                                    .frame(maxWidth: .infinity, alignment: .center)
                                }
                                .disabled(isDeletingAccount)
                                .accessibilityIdentifier("profile.deleteAccount")
                            } footer: {
                                Text("注销后将永久删除您的账号及云端所有自选列表、价格提醒和研究对话记录，且不可恢复。")
                            }
                        }
                    case .data:
                        Section("账户数据") {
                            Text("登录后可访问你的自选列表、研究对话和价格提醒。")
                        }
                        Section("当前设备") {
                            Text("对话记录保存在当前设备。登录凭证加密存储于系统钥匙串（Keychain），外观选择会在下次打开时恢复。")
                        }
                    case .about:
                        Section {
                            LabeledContent("应用", value: "慧投 WiseInvest")
                            Button {
                                versionTapCount += 1
                                if versionTapCount >= 5 {
                                    customEndpointDraft = APIConfig.customBaseURL ?? ""
                                    showDeveloperEndpointEditor = true
                                }
                            } label: {
                                LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                            }
                            .buttonStyle(.plain)
                        }
                        Section("免责声明") {
                            Text("本应用展示的市场行情、财报数据与 AI 研究输出仅供个人学习与信息整理参考，不构成任何证券或投资建议。")
                                .font(.footnote)
                                .foregroundStyle(Color.textSecondary)
                        }
                        if showDeveloperEndpointEditor {
                            Section("开发者连接设置") {
                                TextField("自定义服务地址（留空使用默认）", text: $customEndpointDraft)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.URL)
                                LabeledContent("当前生效", value: APIConfig.baseURL)
                                    .font(.caption)
                                Button("保存服务地址") {
                                    APIConfig.customBaseURL = customEndpointDraft
                                }
                                Button("恢复默认地址", role: .destructive) {
                                    customEndpointDraft = ""
                                    APIConfig.customBaseURL = nil
                                }
                            }
                        }
                    }
                }
                .navigationTitle(info.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { presentedInfo = nil } } }
                .confirmationDialog(
                    "确认永久注销账号？",
                    isPresented: $showDeleteAccountConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("确认永久注销", role: .destructive) {
                        performDeleteAccount()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("此操作不可撤销，您的账号、自选列表、价格提醒及所有研究对话将被永久删除。")
                }
            }
            .tint(.accentBlue)
        }
    }

    private func performDeleteAccount() {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        deleteCancellable = AuthService.shared.deleteAccount()
            .sink(receiveCompletion: { completion in
                isDeletingAccount = false
                if case .failure(let error) = completion {
                    deleteAccountError = error.localizedDescription
                }
            }, receiveValue: {
                presentedInfo = nil
                authState.purgeLocalAccountData()
            })
    }

    private var accountAvatar: some View {
        Group {
            if authState.isAuthenticated, let value = authState.currentUser?.effectiveAvatar,
               !value.isEmpty, let url = URL(string: value) {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() }
                    placeholder: { avatarPlaceholder }
            } else { avatarPlaceholder }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
    }

    private var avatarPlaceholder: some View {
        Image(systemName: "person.crop.circle.fill")
            .resizable().scaledToFit()
            .foregroundStyle(Color.textTertiary.opacity(0.6))
    }

    private func settingsLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 24)
            Text(title).foregroundStyle(Color.textPrimary)
        }
        .padding(.vertical, 3)
    }

    private func settingsRow(_ title: String, icon: String) -> some View {
        HStack {
            settingsLabel(title, icon: icon)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.textTertiary)
        }
        .contentShape(Rectangle())
    }
}
