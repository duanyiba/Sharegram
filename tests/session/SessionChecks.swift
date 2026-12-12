// Separate macOS test executable; none of these substitutes enter the iOS target.
import Foundation

@MainActor enum TokenVault {
    static var value: String?
    static func load() -> String? { value }
    static func save(_ token: String) throws { value = token }
    static func clear() { value = nil }
}

@MainActor final class APIClient {
    let baseURL = URL(string: "https://isolated.invalid")!
    static var paths: [String] = []
    static var state = "ready"
    static var mode = "telegram"
    static var account: String? = nil
    static var shortExpiry = false
    static var failChats = false
    static var holdNextMessages = false
    static var heldMessages: CheckedContinuation<Data, Error>?
    static var holdNextSend = false
    static var heldSend: CheckedContinuation<Data, Error>?
    static func configured() throws -> APIClient { APIClient() }
    func cancel() {}
    func sameOriginInstallURL(_ raw: String) -> URL? { nil }
    static func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }
    static var messages: Data { json(["messages":[["id":"101", "chat_id":"10", "text":"Isolated test message", "outgoing":false, "date":1]], "has_more":false]) }
    static var sent: Data { json(["id":"102", "chat_id":"10", "text":"Test send", "outgoing":true, "date":2, "status":"sent"]) }
    static var authData: Data {
        let now = Date().timeIntervalSince1970
        let expiry: Any = account == nil ? NSNull() : now + (shortExpiry ? 0.1 : 3600)
        return json(["token":"isolated-session", "state":state, "mode":mode, "server_time":now, "expires_at":expiry,
                     "user":["id":"isolated-user", "username":"tester", "account_id":account.map { $0 as Any } ?? NSNull(), "license_expires_at":expiry]])
    }
    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, token: String? = nil) async throws -> T {
        Self.paths.append(path)
        let data: Data
        if path == "v1/users/login" || path == "v1/auth" {
            data = Self.authData
        } else if path == "v1/licenses/activate" {
            Self.account = "test-account"; Self.state = "ready"
            data = Self.authData
        } else if path == "v1/chats" {
            if Self.failChats { throw URLError(.notConnectedToInternet) }
            data = Self.json(["chats":[["id":"10", "title":"Isolated conversation", "last_message":"Test", "unread_count":1]]])
        } else if path.hasSuffix("/messages") && method == "POST" {
            if Self.holdNextSend {
                Self.holdNextSend = false
                data = try await withCheckedThrowingContinuation { Self.heldSend = $0 }
            } else { data = Self.sent }
        } else if path.contains("/messages?") {
            if Self.holdNextMessages {
                Self.holdNextMessages = false
                data = try await withCheckedThrowingContinuation { Self.heldMessages = $0 }
            } else { data = Self.messages }
        } else { data = Self.json(["ok":true]) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

@main struct SessionChecks {
    @MainActor static func eventually(_ label: String, _ condition: () -> Bool) async {
        for _ in 0..<300 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out: " + label)
    }
    @MainActor static func check(_ condition: Bool, _ label: String) {
        precondition(condition, label)
        print("PASS " + label)
    }
    @MainActor static func main() async {
        let store = SessionStore()
        APIClient.state = "unassigned"
        store.foregroundChanged(true)
        await store.login(username: "tester", password: "isolated-password", register: false)
        check(store.phase == .waiting && store.auth?.canActivate == true && !APIClient.paths.contains("v1/chats"), "unbound login is authenticated without requesting chats")
        await store.activate("isolated-license")
        check(store.auth?.expires_at != nil && store.auth?.user?.license_expires_at != nil, "binding exposes expiry and opens real service")
        await eventually("initial list") { store.chats.count == 1 && !store.loadingChats }
        check(store.phase == .ready && store.auth?.canChat == true, "real ready state loads conversations")
        let chat = store.chats[0]

        APIClient.holdNextMessages = true
        store.open(chat)
        await eventually("pending initial messages") { APIClient.heldMessages != nil }
        check(store.loadingMessages && store.messages.isEmpty, "initial messages expose loading state")
        let requestCount = APIClient.paths.count
        await store.refreshCurrentChat()
        check(APIClient.paths.count == requestCount, "overlapping refresh does not duplicate request")
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        await eventually("initial message completion") { !store.loadingMessages && store.messages.count == 1 }
        check(store.messages[0].id == "101", "messages populate after successful load")

        APIClient.holdNextMessages = true
        let staleError = Task { await store.refreshCurrentChat() }
        await eventually("stale error request") { APIClient.heldMessages != nil }
        store.back(); store.open(chat)
        APIClient.heldMessages?.resume(throwing: URLError(.notConnectedToInternet)); APIClient.heldMessages = nil
        await staleError.value
        await eventually("reopened message load") { !store.loadingMessages && !store.messages.isEmpty }
        check(store.errorMessage == nil, "reopening same chat ignores previous view's network error")

        APIClient.holdNextMessages = true
        let lateRefresh = Task { await store.refreshCurrentChat() }
        await eventually("late history request") { APIClient.heldMessages != nil }
        store.back()
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        await lateRefresh.value
        check(store.chat == nil && store.messages.isEmpty && !store.loadingMessages, "back rejects late message response")
        await eventually("back list completion") { !store.loadingChats }

        APIClient.failChats = true
        await store.refreshChats()
        check(store.errorMessage != nil && !store.loadingChats, "list failure ends spinner and exposes retry error")
        APIClient.failChats = false
        await store.refreshChats()
        check(store.errorMessage == nil && store.chats.count == 1, "manual refresh recovers and clears error")

        APIClient.holdNextMessages = true
        store.open(chat)
        await eventually("background pending messages") { APIClient.heldMessages != nil }
        store.foregroundChanged(false)
        check(store.chat == nil && store.chats.isEmpty && store.messages.isEmpty, "background clears private visible content")
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check(store.messages.isEmpty && store.errorMessage == nil, "background rejects late content without cancellation error")
        store.foregroundChanged(true)
        await eventually("foreground restoration") { store.phase == .ready && store.chat?.id == "10" && store.messages.count == 1 }
        check(store.auth?.canChat == true, "foreground restores chat only after fresh authorization")

        APIClient.state = "unconfigured"; APIClient.mode = "unconfigured"
        await store.refreshStatus()
        check(store.phase == .waiting && store.chats.isEmpty && store.messages.isEmpty && store.chat == nil, "lost real readiness clears conversation data")
        let deniedCount = APIClient.paths.count
        await store.refreshChats(); await store.refreshCurrentChat(); store.open(chat)
        let deniedSend = await store.send("must not send")
        check(!deniedSend && APIClient.paths.count == deniedCount, "waiting state blocks chat requests and send")

        APIClient.state = "ready"; APIClient.mode = "telegram"
        await store.refreshStatus()
        store.open(chat)
        await eventually("restored messages") { store.messages.count == 1 && !store.loadingMessages }
        APIClient.account = "replacement-account"
        await store.refreshStatus()
        check(store.phase == .ready && store.messages.isEmpty && store.chat == nil, "account change clears previous messages")

        store.open(chat)
        await eventually("send setup") { store.messages.count == 1 && !store.loadingMessages }
        APIClient.holdNextSend = true
        let lateSend = Task { await store.send("Test send") }
        await eventually("pending send") { APIClient.heldSend != nil }
        await store.logout()
        APIClient.heldSend?.resume(returning: APIClient.sent); APIClient.heldSend = nil
        let sendAccepted = await lateSend.value
        check(!sendAccepted && store.phase == .signedOut && store.messages.isEmpty && store.errorMessage == nil, "logout rejects late send result without stale error")

        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("second login") { !store.chats.isEmpty }
        store.open(chat)
        await eventually("second chat") { !store.loadingMessages && !store.messages.isEmpty }
        APIClient.holdNextMessages = true
        let lateSendRefresh = Task { await store.send("Test send refresh") }
        await eventually("post-send refresh") { APIClient.heldMessages != nil }
        await store.logout()
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        let refreshedSendAccepted = await lateSendRefresh.value
        check(!refreshedSendAccepted && store.phase == .signedOut && store.errorMessage == nil, "logout during post-send refresh cannot revive success or errors")

        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("third login") { !store.chats.isEmpty }
        store.open(chat)
        await eventually("third chat") { !store.loadingMessages && !store.messages.isEmpty }
        APIClient.holdNextSend = true
        let reopenedSend = Task { await store.send("Test reopened send") }
        await eventually("reopened pending send") { APIClient.heldSend != nil }
        store.back(); store.open(chat)
        APIClient.heldSend?.resume(returning: APIClient.sent); APIClient.heldSend = nil
        let reopenedAccepted = await reopenedSend.value
        check(!reopenedAccepted && store.chat?.id == "10", "reopening same chat rejects previous view's send completion")
        await store.logout()

        APIClient.shortExpiry = true
        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("automatic expiry") { store.phase == .signedOut }
        check(store.messages.isEmpty && store.auth == nil && store.errorMessage?.contains("有效期") == true, "bound expiry still signs out automatically")
        store.foregroundChanged(false)
        check(TokenVault.value == nil && !store.loadingChats && !store.loadingMessages, "logout clears token and loading state")
        print("Session lifecycle checks passed; isolated transport only; no network or real keychain.")
    }
}
