import SwiftUI
import Combine

struct LoginView: View {
    @EnvironmentObject private var authState: AuthState
    @AppStorage("appearance") private var appearance = "dark"
    @StateObject private var viewModel = LoginViewModel()
    @State private var showsPassword = false
    @State private var legalSheet: LegalDocumentKind?
    @FocusState private var focusedField: Field?

    private enum Field { case username, identifier, contact, code, password, confirmPassword }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("慧投")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                    Spacer()
                    Button {
                        appearance = appearance == "dark" ? "light" : "dark"
                    } label: {
                        Image(systemName: appearance == "dark" ? "sun.max" : "moon")
                            .font(.system(size: 19))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(appearance == "dark" ? "切换到浅色模式" : "切换到深色模式")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(viewModel.headingTitle)
                        .font(.largeTitle.bold())
                        .foregroundStyle(Color.textPrimary)
                    Text(viewModel.headingSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.top, 32)
                .padding(.bottom, 20)

                Picker("模式", selection: $viewModel.mode) {
                    Text("登录").tag(LoginViewModel.Mode.login)
                    Text("注册").tag(LoginViewModel.Mode.register)
                    Text("找回密码").tag(LoginViewModel.Mode.reset)
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 20)
                .onChange(of: viewModel.mode) { _, _ in
                    viewModel.clearTransientFeedback()
                }

                if viewModel.mode == .login {
                    Picker("登录方式", selection: $viewModel.loginMethod) {
                        Text("密码登录").tag(LoginViewModel.LoginMethod.password)
                        Text("验证码登录").tag(LoginViewModel.LoginMethod.code)
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 16)
                    .onChange(of: viewModel.loginMethod) { _, _ in
                        viewModel.clearTransientFeedback()
                    }
                } else {
                    Picker("验证渠道", selection: $viewModel.contactChannel) {
                        Text("邮箱验证").tag(AuthService.ContactKind.email)
                        Text("手机号验证").tag(AuthService.ContactKind.phone)
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 16)
                    .onChange(of: viewModel.contactChannel) { _, _ in
                        viewModel.code = ""
                        viewModel.clearTransientFeedback()
                    }
                }

                formCard
                    .disabled(viewModel.isLoading)

                agreementRow
                    .padding(.top, 16)

                if !viewModel.errorMessage.isEmpty {
                    Text(viewModel.errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.top, 12)
                        .accessibilityIdentifier("login.error")
                }

                if !viewModel.infoMessage.isEmpty {
                    Text(viewModel.infoMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.accentBlue)
                        .padding(.top, 12)
                }

                Button(action: submit) {
                    HStack(spacing: 10) {
                        if viewModel.isLoading { ProgressView().tint(.white) }
                        Text(viewModel.submitTitle)
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(viewModel.canSubmit || viewModel.isLoading ? Color.white : Color.textTertiary)
                    .background(viewModel.canSubmit || viewModel.isLoading ? Color.accentBlue : Color.subtleBackground, in: RoundedRectangle(cornerRadius: 14))
                }
                .disabled(!viewModel.canSubmit)
                .padding(.top, 20)
                .accessibilityIdentifier("login.submit")

                Button("先试用") { authState.startTrial() }
                    .font(.body)
                    .foregroundStyle(Color.accentBlue)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.top, 10)
                    .accessibilityIdentifier("login.trial")

                Text("免责声明：本应用提供的公开行情与 AI 分析仅供个人研究参考，不构成任何投资建议。")
                    .font(.caption2)
                    .foregroundStyle(Color.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 28)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.primaryBackground.ignoresSafeArea())
        .sheet(item: $legalSheet) { doc in
            LegalDocumentSheet(kind: doc)
        }
    }

    @ViewBuilder
    private var formCard: some View {
        VStack(spacing: 0) {
            if viewModel.mode == .login {
                TextField(
                    viewModel.loginMethod == .password ? "账号、邮箱或手机号" : "已绑定的邮箱或手机号",
                    text: $viewModel.identifier
                )
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .focused($focusedField, equals: .identifier)
                .padding(.horizontal, 18)
                .frame(minHeight: 56)
                .accessibilityIdentifier("login.identifier")

                Divider().padding(.leading, 18)

                if viewModel.loginMethod == .password {
                    passwordRow(placeholder: "密码", text: $viewModel.password, field: .password, accessibilityID: "login.password")
                } else {
                    codeRow
                }
            } else {
                if viewModel.mode == .register {
                    TextField("账号名（3-32 位字母/数字/下划线）", text: $viewModel.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .username)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 56)
                    Divider().padding(.leading, 18)
                }

                TextField(
                    viewModel.contactChannel == .email ? "邮箱地址" : "中国大陆手机号",
                    text: $viewModel.contact
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(viewModel.contactChannel == .email ? .emailAddress : .phonePad)
                .focused($focusedField, equals: .contact)
                .padding(.horizontal, 18)
                .frame(minHeight: 56)

                Divider().padding(.leading, 18)
                codeRow
                Divider().padding(.leading, 18)
                passwordRow(
                    placeholder: viewModel.mode == .reset ? "新密码（至少 10 位）" : "设置密码（至少 10 位）",
                    text: $viewModel.password,
                    field: .password,
                    accessibilityID: "login.password"
                )
                Divider().padding(.leading, 18)
                passwordRow(
                    placeholder: "确认密码",
                    text: $viewModel.confirmPassword,
                    field: .confirmPassword,
                    accessibilityID: "login.confirmPassword"
                )
            }
        }
        .font(.body)
        .foregroundStyle(Color.textPrimary)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 14))
    }

    private var codeRow: some View {
        HStack(spacing: 8) {
            TextField("6 位验证码", text: $viewModel.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focusedField, equals: .code)
                .onChange(of: viewModel.code) { _, newValue in
                    let filtered = String(newValue.filter(\.isNumber).prefix(6))
                    if filtered != newValue { viewModel.code = filtered }
                }
                .padding(.leading, 18)
                .frame(minHeight: 56)

            Button {
                focusedField = nil
                viewModel.sendVerificationCode()
            } label: {
                Text(viewModel.sendCodeTitle)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(viewModel.canSendCode ? Color.accentBlue : Color.textTertiary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.subtleBackground, in: Capsule())
            }
            .disabled(!viewModel.canSendCode)
            .padding(.trailing, 12)
        }
    }

    private func passwordRow(placeholder: String, text: Binding<String>, field: Field, accessibilityID: String) -> some View {
        HStack(spacing: 0) {
            Group {
                if showsPassword {
                    TextField(placeholder, text: text)
                } else {
                    SecureField(placeholder, text: text)
                }
            }
            .textContentType(viewModel.mode == .login ? .password : .newPassword)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: field)
            .onSubmit(submit)
            .padding(.leading, 18)
            .frame(minHeight: 56)
            .accessibilityIdentifier(accessibilityID)

            Button {
                showsPassword.toggle()
            } label: {
                Image(systemName: showsPassword ? "eye.slash" : "eye")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: 52, height: 56)
            }
            .accessibilityLabel(showsPassword ? "隐藏密码" : "显示密码")
        }
    }

    private var agreementRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                viewModel.agreedToTerms.toggle()
            } label: {
                Image(systemName: viewModel.agreedToTerms ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(viewModel.agreedToTerms ? Color.accentBlue : Color.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("login.agreement")

            HStack(spacing: 2) {
                Text("我已阅读并同意")
                    .foregroundStyle(Color.textSecondary)
                Button("《用户协议》") { legalSheet = .terms }
                    .foregroundStyle(Color.accentBlue)
                Text("、")
                    .foregroundStyle(Color.textSecondary)
                Button("《隐私政策》") { legalSheet = .privacy }
                    .foregroundStyle(Color.accentBlue)
                Text("与")
                    .foregroundStyle(Color.textSecondary)
                Button("《免责声明》") { legalSheet = .disclaimer }
                    .foregroundStyle(Color.accentBlue)
            }
            .font(.caption)
            .buttonStyle(.plain)
        }
    }

    private func submit() {
        guard viewModel.canSubmit else { return }
        focusedField = nil
        viewModel.submit(authState: authState)
    }
}

final class LoginViewModel: ObservableObject {
    enum Mode: Hashable { case login, register, reset }
    enum LoginMethod: Hashable { case password, code }

    @Published var mode: Mode = .login
    @Published var loginMethod: LoginMethod = .password
    @Published var contactChannel: AuthService.ContactKind = .email

    @Published var identifier = ""
    @Published var username = ""
    @Published var contact = ""
    @Published var code = ""
    @Published var password = ""
    @Published var confirmPassword = ""
    @Published var agreedToTerms = true

    @Published var isLoading = false
    @Published var isSendingCode = false
    @Published var countdown = 0
    @Published var errorMessage = ""
    @Published var infoMessage = ""

    private var cancellables = Set<AnyCancellable>()
    private var timerCancellable: AnyCancellable?

    var headingTitle: String {
        switch mode {
        case .login: return "登录"
        case .register: return "创建账号"
        case .reset: return "找回密码"
        }
    }

    var headingSubtitle: String {
        switch mode {
        case .login: return "同步你的自选与研究记录。"
        case .register: return "使用邮箱或手机号验证，创建你的研究空间。"
        case .reset: return "验证已绑定的邮箱或手机号后重新设置密码。"
        }
    }

    var submitTitle: String {
        if isLoading {
            switch mode {
            case .login: return "正在登录"
            case .register: return "正在注册"
            case .reset: return "正在重置"
            }
        }
        switch mode {
        case .login: return "登录"
        case .register: return "注册并登录"
        case .reset: return "重置密码并登录"
        }
    }

    var sendCodeTitle: String {
        if countdown > 0 { return "\(countdown)s" }
        return isSendingCode ? "发送中" : "获取验证码"
    }

    private var activeContactTarget: (kind: AuthService.ContactKind, value: String)? {
        let raw = (mode == .login ? identifier : contact).trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .login {
            if Self.isValidPhone(raw) { return (.phone, raw) }
            if Self.isValidEmail(raw) { return (.email, raw.lowercased()) }
            return nil
        }
        switch contactChannel {
        case .email:
            return Self.isValidEmail(raw) ? (.email, raw.lowercased()) : nil
        case .phone:
            return Self.isValidPhone(raw) ? (.phone, raw) : nil
        }
    }

    var canSendCode: Bool {
        !isLoading && !isSendingCode && countdown == 0 && activeContactTarget != nil
    }

    var canSubmit: Bool {
        guard !isLoading && agreedToTerms else { return false }
        switch mode {
        case .login:
            if loginMethod == .password {
                return !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
            } else {
                return activeContactTarget != nil && code.count == 6
            }
        case .register:
            let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleanUser.count >= 3 && activeContactTarget != nil && code.count == 6 && password.count >= 10 && password == confirmPassword
        case .reset:
            return activeContactTarget != nil && code.count == 6 && password.count >= 10 && password == confirmPassword
        }
    }

    func clearTransientFeedback() {
        errorMessage = ""
        infoMessage = ""
    }

    func sendVerificationCode() {
        guard let target = activeContactTarget, canSendCode else {
            errorMessage = "请输入有效的邮箱或 11 位中国大陆手机号"
            return
        }
        isSendingCode = true
        clearTransientFeedback()
        let publisher: AnyPublisher<Void, Error> = target.kind == .email
            ? AuthService.shared.sendEmailCode(email: target.value)
            : AuthService.shared.sendPhoneCode(phone: target.value)

        publisher
            .sink(receiveCompletion: { [weak self] completion in
                self?.isSendingCode = false
                if case .failure(let error) = completion {
                    self?.errorMessage = error.localizedDescription
                }
            }, receiveValue: { [weak self] in
                self?.infoMessage = "验证码已发送，请在 5 分钟内填写"
                self?.startCountdown()
            })
            .store(in: &cancellables)
    }

    func submit(authState: AuthState) {
        guard agreedToTerms else {
            errorMessage = "请先阅读并同意《用户协议》《隐私政策》与《免责声明》"
            return
        }
        guard canSubmit else { return }
        isLoading = true
        clearTransientFeedback()

        let publisher: AnyPublisher<AuthService.AccountLoginResponse, Error>
        switch mode {
        case .login:
            if loginMethod == .password {
                let account = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
                publisher = AuthService.shared.accountLogin(identifier: account, password: password)
            } else {
                guard let target = activeContactTarget else {
                    isLoading = false
                    errorMessage = "请输入有效的邮箱或手机号"
                    return
                }
                publisher = target.kind == .email
                    ? AuthService.shared.emailLogin(email: target.value, code: code)
                    : AuthService.shared.phoneLogin(phone: target.value, code: code)
            }
        case .register:
            guard let target = activeContactTarget else {
                isLoading = false
                errorMessage = "请输入有效的邮箱或手机号"
                return
            }
            let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
            publisher = AuthService.shared.register(
                username: cleanUser,
                contactKind: target.kind,
                contact: target.value,
                code: code,
                password: password
            )
        case .reset:
            guard let target = activeContactTarget else {
                isLoading = false
                errorMessage = "请输入有效的邮箱或手机号"
                return
            }
            publisher = AuthService.shared.resetPassword(
                contactKind: target.kind,
                contact: target.value,
                code: code,
                password: password
            )
        }

        publisher
            .sink(receiveCompletion: { [weak self] completion in
                self?.isLoading = false
                if case .failure(let error) = completion {
                    self?.errorMessage = error.localizedDescription
                }
            }, receiveValue: { [weak self] response in
                self?.password = ""
                self?.confirmPassword = ""
                self?.code = ""
                authState.signIn(token: response.token, user: response.user)
            })
            .store(in: &cancellables)
    }

    private func startCountdown() {
        countdown = 60
        timerCancellable?.cancel()
        timerCancellable = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                if self.countdown > 1 {
                    self.countdown -= 1
                } else {
                    self.countdown = 0
                    self.timerCancellable?.cancel()
                }
            }
    }

    private static func isValidPhone(_ value: String) -> Bool {
        value.range(of: #"^1[3-9]\d{9}$"#, options: .regularExpression) != nil
    }

    private static func isValidEmail(_ value: String) -> Bool {
        value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }
}
