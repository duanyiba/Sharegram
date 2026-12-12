import Foundation

/// Deployment configuration is compiled into the app, never restored from user preferences.
enum AppEndpoint {
    static let address = "http://203.91.74.14:9979"

    static func url() throws -> URL {
        guard let parts = URLComponents(string: address),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let value = parts.url else {
            throw APIError(status: 0, message: "服务连接配置异常，请联系管理员更新客户端。")
        }
        return value
    }

    static func permits(_ candidate: URL) -> Bool {
        guard let fixed = try? url(), candidate.user == nil, candidate.password == nil else { return false }
        let expectedScheme = fixed.scheme?.lowercased()
        let defaultPort = expectedScheme == "https" ? 443 : 80
        return candidate.scheme?.lowercased() == expectedScheme
            && candidate.host?.lowercased() == fixed.host?.lowercased()
            && (candidate.port ?? defaultPort) == (fixed.port ?? defaultPort)
    }

    static func matchesSavedEndpoint(_ stored: String) -> Bool {
        guard let candidate = URL(string: stored.trimmingCharacters(in: .whitespacesAndNewlines)),
              candidate.query == nil, candidate.fragment == nil,
              let fixed = try? url(), permits(candidate) else { return false }
        let slashes = CharacterSet(charactersIn: "/")
        return candidate.path.trimmingCharacters(in: slashes) == fixed.path.trimmingCharacters(in: slashes)
    }
}

struct PlatformUser: Decodable {
    let id: String
    let username: String
    let account_id: String?
    let license_expires_at: Double?
}
struct AuthReply: Decodable {
    let token: String?
    let state: String
    let mode: String?
    let detail: String?
    let user: PlatformUser?
    let server_time: Double?
    let expires_at: Double?

    var canChat: Bool { mode == "telegram" && state == "ready" && user?.account_id != nil }
    var canActivate: Bool { mode == "telegram" && state == "unassigned" && user?.account_id == nil }
    var waitingTitle: String {
        if mode != "telegram" || state == "unconfigured" { return "等待服务器配置" }
        if canActivate { return "激活使用权限" }
        return "等待账号就绪"
    }
    var waitingDetail: String {
        if mode != "telegram" || state == "unconfigured" {
            return "服务器尚未启用真实 Telegram 服务，请等待管理员完成后台配置后刷新。"
        }
        if canActivate { return "输入管理员提供的激活码，成功后会为你分配可用账号。" }
        return detail ?? "账号尚未准备完成，请等待管理员处理后刷新。"
    }
}
struct Chat: Decodable, Identifiable {
    let id: String
    let title: String
    let last_message: String
    let unread_count: Int
}
struct Message: Decodable, Identifiable {
    let id: String
    let chat_id: String
    let text: String
    let outgoing: Bool
    let date: Double
    let status: String?
}
struct ChatsReply: Decodable { let chats: [Chat] }
struct MessagesReply: Decodable { let messages: [Message]; let has_more: Bool }
struct OKReply: Decodable { let ok: Bool? }
struct RegisterReply: Decodable { let user: PlatformUser }
struct IOSUpdate: Decodable {
    let available: Bool
    let version_code: Int?
    let version_name: String?
    let install_url: String?
}
struct ErrorEnvelope: Decodable {
    struct Detail: Decodable { let code: String; let message: String; let retry_after: Int? }
    let error: Detail
}
struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

/// Only the compiled API origin is allowed. TLS still uses system trust when applicable.
/// Redirects are never followed with credentials.
// URLSession retains its delegate and may call it off the main actor. Mutable
// session state is lock-protected; the delegate never accesses UI state.
final class APIClient: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let baseURL: URL
    private let sessionLock = NSLock()
    private var sessionStorage: URLSession?
    private var cancelled = false

    private func sessionForRequest() throws -> URLSession {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        guard !cancelled else { throw CancellationError() }
        if let existing = sessionStorage { return existing }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 40
        let created = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        sessionStorage = created
        return created
    }

    private init(baseURL: URL) {
        self.baseURL = baseURL
        super.init()
    }

    static func configured() throws -> APIClient {
        APIClient(baseURL: try AppEndpoint.url())
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil,
                               token: String? = nil) async throws -> T {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        components.path = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
            ? "/" + String(parts[0])
            : baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).withLeadingSlash + "/" + String(parts[0])
        components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
        guard let url = components.url, AppEndpoint.permits(url) else {
            throw APIError(status: 0, message: "服务连接配置异常，请联系管理员。")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let session = try sessionForRequest()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, message: "服务器响应无效。") }
        guard (200..<300).contains(http.statusCode) else {
            let detail = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw APIError(status: http.statusCode, message: detail?.error.message ?? "服务器请求失败（\(http.statusCode)）。")
        }
        guard data.count <= 2 * 1024 * 1024 else { throw APIError(status: 0, message: "服务器响应过大。") }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func sameOriginInstallURL(_ raw: String) -> URL? {
        guard baseURL.scheme?.lowercased() == "https", let url = URL(string: raw),
              url.scheme?.lowercased() == "https", AppEndpoint.permits(url) else { return nil }
        return url
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }

    func cancel() {
        sessionLock.lock()
        cancelled = true
        let existing = sessionStorage
        sessionStorage = nil
        sessionLock.unlock()
        existing?.invalidateAndCancel()
    }
}

private extension String { var withLeadingSlash: String { "/" + self } }
