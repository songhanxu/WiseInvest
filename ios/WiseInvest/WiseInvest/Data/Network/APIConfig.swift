import Foundation

/// Backend API configuration
enum APIConfig {
    static let productionURL = "https://hanxusong.asia"
    static let localPort = 8080
    private static let overrideStorageKey = "wiseinvest_custom_api_base_url"

    static var customBaseURL: String? {
        get {
            let raw = UserDefaults.standard.string(forKey: overrideStorageKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return raw.isEmpty ? nil : raw.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: overrideStorageKey)
            } else {
                let normalized = trimmed.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
                UserDefaults.standard.set(normalized, forKey: overrideStorageKey)
            }
        }
    }

    static var defaultBaseURL: String {
        #if targetEnvironment(simulator)
        return "http://localhost:\(localPort)"
        #else
        return productionURL
        #endif
    }

    static var baseURL: String {
        if let override = customBaseURL {
            return override
        }
        return defaultBaseURL
    }

    /// WebSocket URL — auto-derived from baseURL (http→ws, https→wss)
    static var wsURL: String {
        let base = baseURL
        if base.hasPrefix("https://") {
            return "wss://" + base.dropFirst("https://".count) + "/api/v1/ws"
        } else if base.hasPrefix("http://") {
            return "ws://" + base.dropFirst("http://".count) + "/api/v1/ws"
        }
        return "wss://" + base + "/api/v1/ws"
    }
}
