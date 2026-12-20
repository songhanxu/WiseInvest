import Foundation
import Combine

/// Handles all authentication-related API calls
class AuthService {
    static let shared = AuthService()

    private var baseURL: String { APIConfig.baseURL }

    private init() {}

    // MARK: - Models & Errors

    struct AccountLoginResponse: Codable {
        let token: String
        let user: User
    }

    struct WeChatLoginResponse: Codable {
        let token: String
        let needsPhoneBinding: Bool
        let user: User

        enum CodingKeys: String, CodingKey {
            case token
            case needsPhoneBinding = "needs_phone_binding"
            case user
        }
    }

    typealias PhoneLoginResponse = AccountLoginResponse
    typealias BindPhoneResponse = AccountLoginResponse

    enum ContactKind: String {
        case email
        case phone
    }

    private struct AuthErrorResponse: Decodable {
        let error: String?
    }

    enum AuthServiceError: LocalizedError {
        case message(String)

        var errorDescription: String? {
            switch self {
            case .message(let text): return text
            }
        }
    }

    private func decodeRequest<T: Decodable>(
        _ request: URLRequest,
        fallbackError: String
    ) -> AnyPublisher<T, Error> {
        URLSession.shared.dataTaskPublisher(for: request)
            .tryMap { data, response in
                guard let http = response as? HTTPURLResponse else {
                    throw AuthServiceError.message("无法连接服务，请检查网络后重试")
                }
                guard (200..<300).contains(http.statusCode) else {
                    let serverMessage = try? JSONDecoder().decode(AuthErrorResponse.self, from: data).error
                    throw AuthServiceError.message(serverMessage ?? fallbackError)
                }
                return data
            }
            .decode(type: T.self, decoder: JSONDecoder())
            .mapError { error in
                if error is URLError {
                    return AuthServiceError.message("无法连接服务，请检查网络后重试") as Error
                }
                if error is DecodingError {
                    return AuthServiceError.message("服务返回了无效的结果") as Error
                }
                return error
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    private func voidRequest(
        _ request: URLRequest,
        fallbackError: String
    ) -> AnyPublisher<Void, Error> {
        URLSession.shared.dataTaskPublisher(for: request)
            .tryMap { data, response in
                guard let http = response as? HTTPURLResponse else {
                    throw AuthServiceError.message("无法连接服务，请检查网络后重试")
                }
                guard (200..<300).contains(http.statusCode) else {
                    let serverMessage = try? JSONDecoder().decode(AuthErrorResponse.self, from: data).error
                    throw AuthServiceError.message(serverMessage ?? fallbackError)
                }
            }
            .mapError { error in
                if error is URLError {
                    return AuthServiceError.message("无法连接服务，请检查网络后重试") as Error
                }
                return error
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    // MARK: - Account Password Login / Register / Reset

    func accountLogin(identifier: String, password: String) -> AnyPublisher<AccountLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/login") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "identifier": identifier,
            "username": identifier,
            "password": password
        ])
        return decodeRequest(request, fallbackError: "登录失败，请稍后重试")
    }

    func register(
        username: String,
        contactKind: ContactKind,
        contact: String,
        code: String,
        password: String
    ) -> AnyPublisher<AccountLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/register") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = [
            "username": username,
            "code": code,
            "password": password
        ]
        payload[contactKind.rawValue] = contactKind == .email ? contact.lowercased() : contact
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        return decodeRequest(request, fallbackError: "注册失败，请稍后重试")
    }

    func resetPassword(
        contactKind: ContactKind,
        contact: String,
        code: String,
        password: String
    ) -> AnyPublisher<AccountLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/password/reset") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload: [String: Any] = [
            "code": code,
            "password": password
        ]
        payload[contactKind.rawValue] = contactKind == .email ? contact.lowercased() : contact
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        return decodeRequest(request, fallbackError: "重置密码失败，请稍后重试")
    }

    // MARK: - Email & Phone Verification Codes

    func sendEmailCode(email: String) -> AnyPublisher<Void, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/email/send-code") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["email": email.lowercased()])
        return voidRequest(request, fallbackError: "验证码发送失败，请稍后重试")
    }

    func emailLogin(email: String, code: String) -> AnyPublisher<AccountLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/email/login") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["email": email.lowercased(), "code": code])
        return decodeRequest(request, fallbackError: "验证码登录失败，请稍后重试")
    }

    func sendPhoneCode(phone: String) -> AnyPublisher<Void, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/phone/send-code") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["phone": phone])
        if let token = AuthState.shared.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return voidRequest(request, fallbackError: "验证码发送失败，请稍后重试")
    }

    func phoneLogin(phone: String, code: String) -> AnyPublisher<PhoneLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/phone/login") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["phone": phone, "code": code, "create": false])
        return decodeRequest(request, fallbackError: "手机号登录失败，请稍后重试")
    }

    func bindPhone(phone: String, code: String) -> AnyPublisher<BindPhoneResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/phone/bind") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["phone": phone, "code": code])
        if let token = AuthState.shared.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return decodeRequest(request, fallbackError: "手机号绑定失败，请稍后重试")
    }

    // MARK: - WeChat Login

    func wechatLogin(code: String) -> AnyPublisher<WeChatLoginResponse, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/wechat/login") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code])
        return decodeRequest(request, fallbackError: "微信登录失败，请稍后重试")
    }

    // MARK: - Profile & Account Deletion

    func getMe() -> AnyPublisher<User, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/me") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let token = AuthState.shared.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return decodeRequest(request, fallbackError: "获取账户信息失败")
    }

    func deleteAccount() -> AnyPublisher<Void, Error> {
        guard let url = URL(string: "\(baseURL)/api/v1/auth/account") else {
            return Fail(error: APIError.invalidURL).eraseToAnyPublisher()
        }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if let token = AuthState.shared.token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return voidRequest(request, fallbackError: "注销账号失败，请稍后重试")
    }
}
