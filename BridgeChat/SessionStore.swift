import Foundation
import SwiftUI

@MainActor final class SessionStore: ObservableObject {
    enum Phase { case signedOut, validating, waiting, ready }
    @Published var phase: Phase = .signedOut
    @Published var busy = false
    @Published var errorMessage: String?
    @Published var auth: AuthReply?
    @Published var chats: [Chat] = []
    @Published var messages: [Message] = []
    @Published var chat: Chat?
    @Published var hasMore = false
    @Published var installURL: URL?
    @Published var updateDescription = ""
    private var api: APIClient?
    private var token: String?
    private var epoch = 0
    private var foreground = false
    private var poller: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var deadline: TimeInterval?
    private var messageLimit = 50
    private var pendingText: String?
    private var pendingID: String?
    private var pendingChatID: String?
    private var visibleIDs = Set<String>()
    private var sentReadIDs = Set<String>()

    init() {
        // Retire the former editable address without ever reading or using it.
        UserDefaults.standard.removeObject(forKey: "serverAddress")
    }

    func foregroundChanged(_ active: Bool) {
        foreground = active
        poller?.cancel()
        if !active {
            // Remove private content before a background/app-switcher snapshot.
            chats = []; messages = []; chat = nil; visibleIDs = []; sentReadIDs = []
            if token != nil { phase = .validating }
            return
        }
        if isExpired() { expire(); return }
        poller = Task { [weak self] in
            guard let self = self else { return }
            if self.token == nil, let savedToken = TokenVault.load() {
                do { self.api = try APIClient.configured(); self.token = savedToken; self.phase = .validating }
                catch { self.signOutLocal(); self.errorMessage = error.localizedDescription }
            }
            while !Task.isCancelled && self.foreground {
                if self.isExpired() { self.expire(); return }
                if self.token != nil {
                    do {
                        let reply: AuthReply = try await self.authorized("v1/auth")
                        self.applyAuth(reply)
                        if self.phase == .ready {
                            if self.chat != nil { try await self.refreshMessages() }
                            else { let result: ChatsReply = try await self.authorized("v1/chats"); self.chats = result.chats }
                        }
                    } catch { if !(error is CancellationError) { self.errorMessage = error.localizedDescription } }
                }
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
            }
        }
    }

    func login(username: String, password: String, register: Bool) async {
        guard !busy else { return }
        guard username.range(of: "^[A-Za-z0-9_]{3,32}$", options: .regularExpression) != nil,
              (12...128).contains(password.count) else {
            errorMessage = "用户名须为 3–32 位英文字母、数字或下划线，密码须为 12–128 位。"; return
        }
        busy = true; errorMessage = nil
        defer { busy = false }
        let requestEpoch = epoch
        var candidateClient: APIClient?
        var acceptedClient = false
        defer { if !acceptedClient { candidateClient?.cancel() } }
        do {
            let client = try APIClient.configured()
            candidateClient = client
            if register {
                let _: RegisterReply = try await client.request("v1/users/register", method: "POST", body: ["username": username, "password": password])
            }
            let reply: AuthReply = try await client.request("v1/users/login", method: "POST", body: ["username": username, "password": password])
            guard requestEpoch == epoch, let newToken = reply.token else { throw CancellationError() }
            try TokenVault.save(newToken)
            api = client; token = newToken
            acceptedClient = true
            applyAuth(reply)
            if foreground { foregroundChanged(true) }
        } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
    }

    func activate(_ key: String) async {
        guard !busy, auth?.canActivate == true else { return }
        busy = true; defer { busy = false }
        do {
            let reply: AuthReply = try await authorized("v1/licenses/activate", method: "POST", body: ["key": key.trimmingCharacters(in: .whitespacesAndNewlines)])
            applyAuth(reply); errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func refreshStatus() async {
        guard !busy, token != nil else { return }
        busy = true; defer { busy = false }
        do {
            let reply: AuthReply = try await authorized("v1/auth")
            applyAuth(reply); errorMessage = nil
        } catch { if !(error is CancellationError) { errorMessage = error.localizedDescription } }
    }

    private func applyAuth(_ reply: AuthReply) {
        guard token != nil else { return }
        auth = reply
        if reply.user?.account_id != nil, reply.state != "unassigned",
           let expiry = reply.expires_at ?? reply.user?.license_expires_at, let serverTime = reply.server_time {
            deadline = ProcessInfo.processInfo.systemUptime + max(0, expiry - serverTime)
            if isExpired() { expire(); return }
            expiryTask?.cancel()
            let remaining = max(0, expiry - serverTime)
            expiryTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: UInt64(min(remaining, 31_536_000 * 10) * 1_000_000_000)) }
                catch { return }
                guard let self = self else { return }
                if self.isExpired() { self.expire() }
            }
        } else { deadline = nil; expiryTask?.cancel(); expiryTask = nil }
        let nextPhase: Phase = reply.canChat ? .ready : .waiting
        if nextPhase != .ready {
            if phase == .ready { epoch += 1 }
            chats = []; messages = []; chat = nil; hasMore = false
            visibleIDs = []; sentReadIDs = []
            pendingText = nil; pendingID = nil; pendingChatID = nil
        }
        phase = nextPhase
    }
    private func isExpired() -> Bool { deadline.map { ProcessInfo.processInfo.systemUptime >= $0 } ?? false }
    private func expire() { signOutLocal(); errorMessage = "激活有效期已结束，已退出并清除本机聊天数据。请重新登录并激活。" }

    private func authorized<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> T {
        if isExpired() { expire(); throw CancellationError() }
        guard let api = api, let token = token else { throw CancellationError() }
        let chatRequest = path == "v1/chats" || path.hasPrefix("v1/chats/")
        if chatRequest && (phase != .ready || auth?.canChat != true) { throw CancellationError() }
        let requestEpoch = epoch
        do {
            let result: T = try await api.request(path, method: method, body: body, token: token)
            guard requestEpoch == epoch, foreground, !isExpired() else {
                if isExpired() { expire() }
                throw CancellationError()
            }
            if chatRequest && (phase != .ready || auth?.canChat != true) { throw CancellationError() }
            return result
        } catch let error as APIError {
            if error.status == 401 && requestEpoch == epoch { signOutLocal() }
            throw error
        }
    }

    func open(_ selected: Chat) {
        guard phase == .ready, auth?.canChat == true else { return }
        chat = selected; messages = []; messageLimit = 50; visibleIDs = []; sentReadIDs = []
        Task { do { try await refreshMessages() } catch { errorMessage = error.localizedDescription } }
    }
    func back() { chat = nil; messages = []; visibleIDs = []; sentReadIDs = [] }
    func loadMore() async {
        guard phase == .ready, auth?.canChat == true else { return }
        messageLimit = min(200, messageLimit + 50)
        do { try await refreshMessages() } catch { errorMessage = error.localizedDescription }
    }
    private func chatPath(_ id: String) throws -> String {
        guard id.range(of: "^-?[0-9]{1,16}$", options: .regularExpression) != nil else { throw APIError(status: 0, message: "会话标识无效。") }
        return "v1/chats/" + id
    }
    private func refreshMessages() async throws {
        guard phase == .ready, auth?.canChat == true, let selected = chat else { return }
        let result: MessagesReply = try await authorized(try chatPath(selected.id) + "/messages?limit=\(messageLimit)")
        guard chat?.id == selected.id else { return }
        // Replace the authoritative window so edits/deletions cannot linger in an old page.
        messages = result.messages; hasMore = result.has_more && messageLimit < 200
        let visible = visibleIDs.subtracting(sentReadIDs)
        if !visible.isEmpty {
            let _: OKReply = try await authorized(try chatPath(selected.id) + "/read", method: "POST", body: ["message_ids": Array(visible)])
            sentReadIDs.formUnion(visible)
        }
    }
    func setVisible(_ id: String, visible: Bool) {
        if visible { visibleIDs.insert(id) } else { visibleIDs.remove(id) }
    }
    func replaceVisible(_ ids: Set<String>) { visibleIDs = ids }
    func send(_ text: String) async -> Bool {
        guard !busy, phase == .ready, auth?.canChat == true, let selected = chat, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf16.count <= 4096 else { return false }
        busy = true; defer { busy = false }
        if pendingText != text || pendingChatID != selected.id || pendingID == nil {
            pendingText = text; pendingChatID = selected.id; pendingID = UUID().uuidString.lowercased()
        }
        do {
            let result: Message = try await authorized(try chatPath(selected.id) + "/messages", method: "POST", body: ["text": text, "request_id": pendingID!])
            if result.status == "failed" {
                // A definitive failure keeps the draft. A later explicit button press gets
                // a new UUID; uncertain network errors still reuse the previous UUID.
                pendingID = nil
                errorMessage = "消息发送失败，草稿已保留。请检查会话权限或稍后主动重试。"
                return false
            }
            pendingText = nil; pendingID = nil; pendingChatID = nil; errorMessage = nil
            do { try await refreshMessages() } catch { errorMessage = "消息已提交，刷新暂未完成，请查看后续同步结果。" }
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
    func logout() async {
        let oldToken = token
        let client = try? APIClient.configured()
        signOutLocal()
        if let client = client, let oldToken = oldToken {
            defer { client.cancel() }
            let _: OKReply? = try? await client.request("v1/logout", method: "POST", body: [:], token: oldToken)
        }
    }
    private func signOutLocal() {
        epoch += 1; TokenVault.clear(); token = nil; api?.cancel(); api = nil
        expiryTask?.cancel(); expiryTask = nil
        deadline = nil; auth = nil; chats = []; messages = []; chat = nil
        visibleIDs = []; sentReadIDs = []; pendingID = nil; pendingText = nil; pendingChatID = nil
        installURL = nil; updateDescription = ""; phase = .signedOut
    }
    func checkUpdate() async {
        guard api?.baseURL.scheme?.lowercased() == "https" else {
            installURL = nil
            updateDescription = "当前服务暂不支持 iOS 在线安装更新，请联系管理员获取签名安装包。"
            return
        }
        do {
            let update: IOSUpdate = try await authorized("v1/updates/ios")
            let current = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3") ?? 3
            guard update.available, (update.version_code ?? 0) > current else { updateDescription = "当前已是最新发布版本。"; installURL = nil; return }
            guard let raw = update.install_url, let url = api?.sameOriginInstallURL(raw) else { throw APIError(status: 0, message: "更新安装页必须与服务器使用同一个 HTTPS 来源。") }
            installURL = url; updateDescription = "发现 \(update.version_name ?? "新版本")。将打开签名安装页面，由你确认安装。"
        } catch { errorMessage = error.localizedDescription }
    }
}
