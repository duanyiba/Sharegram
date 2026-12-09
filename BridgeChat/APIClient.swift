import Foundation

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

/// HTTPS with system certificate validation. Redirects are never followed with credentials.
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

    init(address: String) throws {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https", let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.query == nil,
              components.fragment == nil, let url = components.url else {
            throw APIError(status: 0, message: "请输入有效的 HTTPS 服务器地址，不能包含账号或查询参数。")
        }
        baseURL = url
        super.init()
    }

    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil,
                               token: String? = nil) async throws -> T {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        components.path = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
            ? "/" + String(parts[0])
            : baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).withLeadingSlash + "/" + String(parts[0])
        components.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : nil
        guard let url = components.url else { throw APIError(status: 0, message: "请求地址无效。") }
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
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https",
              url.host?.lowercased() == baseURL.host?.lowercased(),
              (url.port ?? 443) == (baseURL.port ?? 443), url.user == nil, url.password == nil else { return nil }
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
