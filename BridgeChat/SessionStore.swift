import Foundation
import SwiftUI
import CryptoKit

struct CustomEmojiArtwork {
    let data: Data
    let animated: Bool
    let repaint: Bool
}

@MainActor final class SessionStore: ObservableObject {
    enum Phase { case signedOut, validating, waiting, ready }
    @Published var phase: Phase = .signedOut
    @Published var busy = false
    @Published var errorMessage: String?
    @Published var auth: AuthReply?
    @Published var chats: [Chat] = []
    @Published var messages: [Message] = []
    @Published var chat: Chat?
    @Published var jumpMessageID: String?
    private var previousChats: [Chat] = []
    @Published var hasMore = false
    @Published var loadingOlderMessages = false
    @Published var loadingChats = false
    @Published var loadingMessages = false
    @Published var availableStickerSources: Set<String> = ["public"]
    @Published var contacts: [Contact] = []
    @Published var loadingContacts = false
    @Published var contactsErrorMessage: String?
    @Published var openingContactID: String?
    @Published var addingContact = false
    @Published var contactActionID: String?
    @Published var renewingLicense = false
    @Published var renewalMessage: String?
    @Published var chatActionID: String?
    @Published var searchQuery = ""
    @Published var searchContacts: [Contact] = []
    @Published var searchChats: [Chat] = []
    @Published var searchMessages: [SearchMessage] = []
    @Published var searchPublicUsers: [Contact] = []
    @Published var searchPublicChats: [PublicChat] = []
    var searchPublicUser: Contact? { searchPublicUsers.first }
    @Published var loadingSearch = false
    @Published var searchErrorMessage: String?
    @Published var searchNotice: String?
    @Published var searchPartial = false
    @Published var searchHasMore = false
    @Published var searchActionID: String?
    @Published var selectedSearchMessage: SearchMessage?
    @Published var searchContext: SearchContextReply?
    @Published var loadingSearchContext = false
    @Published var searchContextError: String?
    @Published var installURL: URL?
    @Published var updateDescription = ""
    private var api: APIClient?
    private var token: String?
    private var epoch = 0
    private var foreground = false
    private var poller: Task<Void, Never>?
    private var messageWatcher: Task<Void, Never>?
    private var messageWatchID: UUID?
    private var messageWatchFailed = false
    private var openChatListPoller: Task<Void, Never>?
    private var openChatListPollID: UUID?
    private var lastOpenChatListPollAt: TimeInterval = 0
    private var expiryTask: Task<Void, Never>?
    private var deadline: TimeInterval?
    private var messageLimit = 50
    private var messageFetchRevision = 0
    private var lastFullMessagesAt: TimeInterval = 0
    private var lastOlderReconciliationAt: TimeInterval = 0
    private var olderAuditCursor: Int64?
    private var lastCommunityAt: TimeInterval = 0
    private var pendingText: String?
    private var pendingID: String?
    private var pendingChatID: String?
    private var pendingIsSticker = false
    private var pendingContext = ""
    private var avatars: [ProfileSource: (data: Data?, deadline: TimeInterval)] = [:]
    private var stickerImages: [String: Data] = [:]
    private var activeImages = 0
    private var visibleIDs = Set<String>()
    private var sentReadIDs = Set<String>()
    private var resumeChatID: String?
    private var chatsRequest: UUID?
    private var messagesRequest: UUID?
    private var queuedOlderPage = false
    private var queuedManualRefresh = false
    private var chatSelection = UUID()
    private var contactsRequest: UUID?
    private var recentlyAddedContacts: [String: (contact: Contact, expiresAt: TimeInterval)] = [:]
    private var contactOpeningRequest: UUID?
    private var contactAddingRequest: UUID?
    private var contactActionRequest: UUID?
    private var busyOperation: UUID?
    private var renewalRequest: UUID?
    private var expiryValidationRequest: UUID?
    private var authorizationRevision = 0
    private var chatActionRequest: UUID?
    private var searchGeneration = UUID()
    private var searchRequest: UUID?
    private var searchTask: Task<Void, Never>?
    private var searchCursor: String?
    private var searchActionRequest: UUID?
    private var searchContextRequest: UUID?

    var remainingLicenseSeconds: TimeInterval? {
        guard auth?.user?.account_id != nil else { return nil }
        return deadline.map { max(0, $0 - ProcessInfo.processInfo.systemUptime) }
    }

    private func startBusy() -> UUID {
        let operation = UUID(); busyOperation = operation; busy = true
        return operation
    }
    private func finishBusy(_ operation: UUID) {
        guard busyOperation == operation else { return }
        busyOperation = nil; busy = false
    }

    init() {
        // Retire the former editable address without ever reading or using it.
        UserDefaults.standard.removeObject(forKey: "serverAddress")
    }

    func foregroundChanged(_ active: Bool) {
        foreground = active
        poller?.cancel()
        if !active { cancelMessageWatch() }
        cancelOpenChatListPoll()
        if !active {
            epoch += 1
            lastFullMessagesAt = 0
            lastOlderReconciliationAt = 0
            olderAuditCursor = nil
            lastCommunityAt = 0
            expiryTask?.cancel(); expiryTask = nil; expiryValidationRequest = nil
            cancelLicenseRenewal()
            cancelChatAction()
            chatSelection = UUID(); busyOperation = nil; busy = false
            pendingText = nil; pendingID = nil; pendingChatID = nil
            clearContactContent()
            if let selected = chat { resumeChatID = selected.id }
            // Remove private content before a background/app-switcher snapshot.
            chats = []; messages = []; chat = nil; visibleIDs = []; sentReadIDs = []; hasMore = false
            chatsRequest = nil; messagesRequest = nil; loadingChats = false; loadingMessages = false
            loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false
            availableStickerSources = ["public"]
            if token != nil { phase = .validating }
            return
        }
        poller = Task { [weak self] in
            guard let self = self else { return }
            if self.token == nil, let savedToken = TokenVault.load() {
                do { self.api = try APIClient.configured(); self.token = savedToken; self.phase = .validating }
                catch { self.signOutLocal(); self.errorMessage = error.localizedDescription }
            }
            while !Task.isCancelled && self.foreground {
                if self.isExpired() {
                    await self.validateExpiry()
                    if self.token == nil { return }
                }
                if self.token != nil {
                    do {
                        let revision = self.authorizationRevision
                        let reply: AuthReply = try await self.authorized("v1/auth")
                        guard revision == self.authorizationRevision else { continue }
                        self.applyAuth(reply)
                        if self.phase == .ready {
                            // A full chat-list snapshot can take many upstream RPCs.
                            // While a conversation is open, poll its authoritative
                            // history first so incoming edits and deletions arrive
                            // without waiting behind the hidden list refresh.
                            if self.chat != nil {
                                defer { self.refreshOtherChatsIfDue() }
                                try await self.pollCurrentChat()
                            }
                            else { await self.refreshChats(clearError: false) }
                        }
                    } catch { if !Task.isCancelled { self.present(error) } }
                }
                // The visible conversation is cheaper to refresh than the
                // entire chat list and needs a shorter foreground interval.
                let interval: UInt64 = self.chat == nil ? 3_000_000_000 : 2_000_000_000
                do { try await Task.sleep(nanoseconds: interval) } catch { return }
            }
        }
    }

    private func cancelOpenChatListPoll() {
        openChatListPoller?.cancel(); openChatListPoller = nil
        openChatListPollID = nil; lastOpenChatListPollAt = 0
    }

    private func refreshOtherChatsIfDue() {
        guard foreground, phase == .ready, chat != nil, auth?.canChat == true,
              !loadingChats, openChatListPoller == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastOpenChatListPollAt >= 5 else { return }
        lastOpenChatListPollAt = now
        let pollID = UUID()
        openChatListPollID = pollID
        openChatListPoller = Task { [weak self] in
            guard let self = self else { return }
            await self.refreshChats(clearError: false, reportError: false)
            if self.openChatListPollID == pollID {
                self.openChatListPoller = nil
                self.openChatListPollID = nil
            }
        }
    }

    func login(username: String, password: String, register: Bool) async {
        guard !busy else { return }
        guard username.range(of: "^[A-Za-z0-9_]{3,32}$", options: .regularExpression) != nil,
              (12...128).contains(password.count) else {
            errorMessage = "用户名须为 3–32 位英文字母、数字或下划线，密码须为 12–128 位。"; return
        }
        let operation = startBusy(); errorMessage = nil
        defer { finishBusy(operation) }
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
        } catch { if requestEpoch == epoch { present(error) } }
    }

    @discardableResult func activate(_ key: String) async -> String? {
        guard foreground, !busy, auth?.canActivate == true else { return nil }
        let submittedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submittedKey.isEmpty else { return "请输入卡密。" }
        let operation = startBusy(); errorMessage = nil
        defer { finishBusy(operation) }
        let requestEpoch = epoch
        do {
            let reply: AuthReply = try await authorized("v1/licenses/activate", method: "POST", body: ["key": submittedKey])
            guard reply.needsTelegramUsername || reply.canChat else {
                return "账号分配结果无法确认，请刷新账号状态后重试。"
            }
            applyAuth(reply); errorMessage = nil
            if phase == .ready { await refreshChats() }
            return nil
        } catch {
            guard requestEpoch == epoch, foreground,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return nil }
            if auth?.needsTelegramUsername == true || auth?.canChat == true { return nil }
            if (error as? APIError)?.code == "NO_ACCOUNT_AVAILABLE" {
                return "暂无可用的已授权账号，卡密未消耗。请稍后重试或联系管理员。"
            }
            if error is URLError {
                // The server may have committed the card before the response was lost.
                // Reconcile with authoritative state before offering another activation.
                if let status: AuthReply = try? await authorized("v1/auth") {
                    guard requestEpoch == epoch, foreground else { return nil }
                    applyAuth(status)
                    if status.canChat { await refreshChats(); return nil }
                    if status.needsTelegramUsername { return nil }
                }
                if auth?.needsTelegramUsername == true || auth?.canChat == true { return nil }
                return "暂时无法确认激活结果，请刷新账号状态后再操作。"
            }
            return error.localizedDescription
        }
    }

    func checkTelegramUsername(_ input: String) async -> UsernameAvailability {
        var handle = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if handle.hasPrefix("@") { handle.removeFirst() }
        guard handle.range(of: "^[A-Za-z][A-Za-z0-9_]{4,31}$", options: .regularExpression) != nil else {
            return .unavailable("用户名需 5–32 位，以字母开头，只能包含字母、数字和下划线")
        }
        guard foreground, !busy, auth?.needsTelegramUsername == true,
              auth?.suggested_username == nil, let requestToken = token,
              let accountID = auth?.user?.account_id else {
            return .unknown("请刷新账号状态后重试")
        }
        let requestEpoch = epoch, requestRevision = authorizationRevision
        do {
            let reply: UsernameCheckReply = try await authorized("v1/licenses/username/check", method: "POST", body: [
                "telegram_username": handle
            ])
            guard !Task.isCancelled, requestEpoch == epoch, requestRevision == authorizationRevision,
                  token == requestToken, auth?.needsTelegramUsername == true,
                  auth?.suggested_username == nil, auth?.user?.account_id == accountID,
                  reply.username.caseInsensitiveCompare(handle) == .orderedSame else {
                return .unknown("")
            }
            switch reply.status {
            case "available": return reply.can_submit ? .available : .unknown("暂时无法确认用户名")
            case "occupied", "invalid": return .unavailable("用户名不可用")
            default: return .unknown("暂时无法确认用户名，请稍后重试")
            }
        } catch {
            guard !Task.isCancelled, requestEpoch == epoch, token == requestToken,
                  auth?.needsTelegramUsername == true, auth?.user?.account_id == accountID else {
                return .unknown("")
            }
            if let failure = error as? APIError {
                if failure.status == 429 { return .unknown("检测过于频繁，请稍后重试") }
                if failure.status == 404 { return .unknown("服务器需要更新后才能检测用户名") }
            }
            return .unknown("暂时无法确认用户名，请稍后重试")
        }
    }

    @discardableResult func setTelegramUsername(_ input: String) async -> String? {
        guard foreground, !busy, auth?.needsTelegramUsername == true else { return nil }
        var handle = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if handle.hasPrefix("@") { handle.removeFirst() }
        guard handle.range(of: "^[A-Za-z][A-Za-z0-9_]{4,31}$", options: .regularExpression) != nil else {
            return "Telegram 公开用户名须为 5–32 位，以英文字母开头，只能包含英文字母、数字和下划线。"
        }
        if let pending = auth?.suggested_username, pending.caseInsensitiveCompare(handle) != .orderedSame {
            return "请使用上次提交的 @\(pending) 重试；Telegram 正在确认该用户名。"
        }
        let operation = startBusy(); errorMessage = nil
        defer { finishBusy(operation) }
        let requestEpoch = epoch
        do {
            let reply: AuthReply = try await authorized("v1/licenses/username", method: "POST", body: [
                "telegram_username": handle
            ])
            guard reply.canChat else { return "Telegram 用户名尚未确认，请刷新状态后用同一用户名重试。" }
            applyAuth(reply); errorMessage = nil
            if phase == .ready { await refreshChats() }
            return nil
        } catch {
            guard requestEpoch == epoch, foreground, auth?.needsTelegramUsername == true,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return nil }
            if error is URLError {
                if let status: AuthReply = try? await authorized("v1/auth") {
                    guard requestEpoch == epoch, foreground else { return nil }
                    applyAuth(status)
                    if status.canChat { await refreshChats(); return nil }
                    if let pending = status.suggested_username {
                        return "用户名设置结果尚未确认，请用 @\(pending) 重试。"
                    }
                }
                return "用户名设置结果暂时无法确认，请刷新状态后重试。"
            }
            return error.localizedDescription
        }
    }

    func refreshStatus() async {
        guard !busy, token != nil else { return }
        let operation = startBusy(); defer { finishBusy(operation) }
        let requestEpoch = epoch
        do {
            let reply: AuthReply = try await authorized("v1/auth")
            applyAuth(reply); errorMessage = nil
            if phase == .ready, chat == nil { await refreshChats() }
        } catch { if requestEpoch == epoch { present(error) } }
    }

    func renewLicense(_ input: String) async -> Bool {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard foreground, !busy, !renewingLicense, !key.isEmpty, !isExpired(),
              auth?.canRenewTimedLicense == true, let identity = auth?.contentIdentity,
              let previousExpiry = auth?.licenseExpiry, let requestToken = token else { return false }
        let requestID = UUID(), requestEpoch = epoch, requestRevision = authorizationRevision
        renewalRequest = requestID; renewingLicense = true; renewalMessage = nil; errorMessage = nil
        defer { if renewalRequest == requestID { renewalRequest = nil; renewingLicense = false } }
        do {
            let reply: AuthReply = try await authorized("v1/licenses/renew", method: "POST", body: ["key": key])
            guard renewalRequest == requestID, requestEpoch == epoch, token == requestToken,
                  auth?.contentIdentity == identity, foreground else { return false }
            guard reply.contentIdentity == identity, reply.canRenewTimedLicense,
                  let expiry = reply.licenseExpiry, expiry > previousExpiry else {
                signOutLocal()
                errorMessage = "续期返回的账号或有效期无法确认，请重新登录核实。"
                return false
            }
            applyAuth(reply)
            guard token == requestToken, auth?.contentIdentity == identity, phase == .ready else { return false }
            renewalMessage = "续期成功，有效期已从原到期时间累加。"
            return true
        } catch {
            guard renewalRequest == requestID, requestEpoch == epoch, token == requestToken,
                  auth?.contentIdentity == identity, foreground,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
            if let failure = error as? APIError,
               ["RENEWAL_NOT_ACTIVE", "ASSIGNMENT_CHANGED", "USER_DISABLED"].contains(failure.code ?? ""),
               requestRevision == authorizationRevision {
                signOutLocal(); errorMessage = failure.message
                return false
            }
            if error is URLError {
                errorMessage = "续期请求未确认，请先刷新有效期再决定是否重试。"
            } else {
                errorMessage = (error as? APIError)?.status == 404
                    ? "服务器尚未支持续期，请联系管理员更新服务端。" : error.localizedDescription
            }
            return false
        }
    }
    func cancelLicenseRenewal() {
        renewalRequest = nil; renewingLicense = false; renewalMessage = nil
    }

    private func validateExpiry() async {
        guard foreground, isExpired(), expiryValidationRequest == nil,
              let client = api, let requestToken = token else { return }
        let requestID = UUID(), requestEpoch = epoch, revision = authorizationRevision
        expiryValidationRequest = requestID
        // Hide content while confirming whether another device extended this lease.
        // No content request is permitted against the elapsed local deadline.
        phase = .validating
        clearSearch()
        defer { if expiryValidationRequest == requestID { expiryValidationRequest = nil } }
        do {
            let reply: AuthReply = try await client.request("v1/auth", token: requestToken)
            guard expiryValidationRequest == requestID, requestEpoch == epoch,
                  token == requestToken, foreground else { return }
            if revision != authorizationRevision && !isExpired() { return }
            guard reply.canChat, let expiry = reply.licenseExpiry, let now = reply.server_time,
                  expiry.isFinite, now.isFinite, expiry > now else { expire(); return }
            applyAuth(reply)
        } catch {
            guard expiryValidationRequest == requestID, requestEpoch == epoch,
                  token == requestToken, foreground else { return }
            if revision != authorizationRevision && !isExpired() { return }
            expire()
        }
    }

    private func applyAuth(_ reply: AuthReply) {
        guard token != nil else { return }
        // A delayed pre-renewal status reply must not roll this same lease backward.
        if let identity = auth?.contentIdentity, identity == reply.contentIdentity,
           let currentExpiry = auth?.licenseExpiry, let replyExpiry = reply.licenseExpiry,
           replyExpiry < currentExpiry { return }
        let previousExpiry = auth?.licenseExpiry
        let assignmentChanged = auth != nil && (
            auth?.user?.id != reply.user?.id || auth?.user?.account_id != reply.user?.account_id ||
            auth?.license_kind != reply.license_kind || auth?.content_policy != reply.content_policy ||
            auth?.content_scope != reply.content_scope || auth?.hasContentContract != reply.hasContentContract)
        if assignmentChanged {
            epoch += 1; resumeChatID = nil
            cancelMessageWatch()
            cancelOpenChatListPoll()
            cancelLicenseRenewal(); expiryValidationRequest = nil
            cancelChatAction()
            chatSelection = UUID(); busyOperation = nil; busy = false
            clearContactContent()
            chats = []; messages = []; chat = nil; hasMore = false
            lastFullMessagesAt = 0
            lastOlderReconciliationAt = 0
            olderAuditCursor = nil
            lastCommunityAt = 0
            chatsRequest = nil; messagesRequest = nil; loadingChats = false; loadingMessages = false
            loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false
            availableStickerSources = ["public"]
            visibleIDs = []; sentReadIDs = []
            pendingText = nil; pendingID = nil; pendingChatID = nil
            errorMessage = nil; installURL = nil; updateDescription = ""
        }
        auth = reply
        if assignmentChanged || (reply.licenseExpiry ?? 0) > (previousExpiry ?? 0) { authorizationRevision += 1 }
        if reply.user?.account_id != nil, reply.state != "unassigned",
           let expiry = reply.expires_at ?? reply.user?.license_expires_at, let serverTime = reply.server_time {
            let candidateDeadline = ProcessInfo.processInfo.systemUptime + max(0, expiry - serverTime)
            if !assignmentChanged, previousExpiry == expiry, let currentDeadline = deadline {
                // Replaying an older status sample cannot restart the same countdown.
                deadline = min(currentDeadline, candidateDeadline)
            } else { deadline = candidateDeadline }
            if isExpired() { expire(); return }
            expiryTask?.cancel()
            let remaining = max(0, (deadline ?? candidateDeadline) - ProcessInfo.processInfo.systemUptime)
            expiryTask = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: UInt64(min(remaining, 31_536_000 * 10) * 1_000_000_000)) }
                catch { return }
                guard let self = self else { return }
                if self.isExpired() { await self.validateExpiry() }
            }
        } else { deadline = nil; expiryTask?.cancel(); expiryTask = nil }
        let nextPhase: Phase = reply.canChat ? .ready : .waiting
        if nextPhase != .ready {
            if phase == .ready { epoch += 1; busyOperation = nil; busy = false }
            cancelMessageWatch()
            cancelOpenChatListPoll()
            chatSelection = UUID()
            clearContactContent()
            cancelLicenseRenewal()
            cancelChatAction()
            chats = []; messages = []; chat = nil; hasMore = false
            lastFullMessagesAt = 0
            lastOlderReconciliationAt = 0
            olderAuditCursor = nil
            lastCommunityAt = 0
            visibleIDs = []; sentReadIDs = []
            pendingText = nil; pendingID = nil; pendingChatID = nil
            resumeChatID = nil; chatsRequest = nil; messagesRequest = nil
            loadingChats = false; loadingMessages = false
            loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false
            availableStickerSources = ["public"]
        }
        phase = nextPhase
    }
    private func isExpired() -> Bool { deadline.map { ProcessInfo.processInfo.systemUptime >= $0 } ?? false }
    private func expire() { signOutLocal(); errorMessage = "激活有效期已结束，已退出并清除本机聊天数据。请重新登录并激活。" }

    private func authorized<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> T {
        let authorityRequest = path == "v1/auth" || path == "v1/licenses/renew"
        if isExpired() && !authorityRequest { await validateExpiry(); throw CancellationError() }
        guard let api = api, let requestToken = token else { throw CancellationError() }
        let chatRequest = path == "v1/chats" || path.hasPrefix("v1/chats/")
            || path == "v1/contacts" || path.hasPrefix("v1/contacts/")
            || path == "v1/search" || path.hasPrefix("v1/search/")
            || path == "v1/profile" || path == "v1/avatar" || path == "v1/stickers" || path == "v1/stickers/image"
            || path == "v1/media" || path.hasPrefix("v1/links/") || path == "v1/actions" || path.hasPrefix("v1/uploads/")
        if chatRequest && (phase != .ready || auth?.canChat != true) { throw CancellationError() }
        let requestEpoch = epoch, revision = authorizationRevision
        do {
            let result: T = try await api.request(path, method: method, body: body, token: requestToken)
            guard requestEpoch == epoch, token == requestToken, foreground, authorityRequest || !isExpired() else {
                throw CancellationError()
            }
            if chatRequest && (phase != .ready || auth?.canChat != true) { throw CancellationError() }
            return result
        } catch let error as APIError {
            if error.status == 401 {
                guard requestEpoch == epoch, token == requestToken, revision == authorizationRevision else { throw CancellationError() }
                signOutLocal()
            }
            throw error
        }
    }

    func open(_ selected: Chat) {
        guard phase == .ready, auth?.canChat == true else { return }
        cancelMessageWatch()
        jumpMessageID = nil
        clearSearch()
        chatSelection = UUID()
        resumeChatID = nil; messagesRequest = nil; loadingMessages = false; errorMessage = nil
        loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false; hasMore = false
        var initial = selected
        if initial.isChannel { initial.can_send = nil }
        chat = initial; messages = []; messageLimit = 50; lastFullMessagesAt = 0
        lastOlderReconciliationAt = 0
        olderAuditCursor = nil
        lastCommunityAt = 0
        visibleIDs = []; sentReadIDs = []
        let selection = chatSelection
        Task {
            await refreshCurrentChat()
            if selection == chatSelection { startMessageWatch() }
        }
    }
    func back() {
        if let previous = previousChats.popLast() { open(previous); return }
        cancelMessageWatch()
        jumpMessageID = nil
        chatSelection = UUID()
        chat = nil; messages = []; lastFullMessagesAt = 0; lastCommunityAt = 0
        lastOlderReconciliationAt = 0
        olderAuditCursor = nil
        visibleIDs = []; sentReadIDs = []; resumeChatID = nil
        messagesRequest = nil; loadingMessages = false; hasMore = false; errorMessage = nil
        loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false
        Task { await refreshChats() }
    }
    func refreshChats(clearError: Bool = true, reportError: Bool = true) async {
        guard foreground, phase == .ready, auth?.canChat == true, !loadingChats,
              let identity = auth?.contentIdentity else { return }
        if clearError { errorMessage = nil }
        let requestID = UUID(), requestEpoch = epoch
        chatsRequest = requestID; loadingChats = true
        defer { if chatsRequest == requestID { chatsRequest = nil; loadingChats = false } }
        do {
            let result: ChatsReply = try await authorized("v1/chats")
            guard !Task.isCancelled, foreground, chatsRequest == requestID,
                  requestEpoch == epoch, auth?.contentIdentity == identity else { return }
            chats = result.chats
            if let selectedID = resumeChatID {
                resumeChatID = nil
                if let selected = chats.first(where: { $0.id == selectedID }) { open(selected) }
            }
        } catch {
            if reportError, !Task.isCancelled, requestEpoch == epoch,
               auth?.contentIdentity == identity { present(error) }
        }
    }
    func refreshCurrentChat() async {
        guard phase == .ready, auth?.canChat == true, chat != nil else { return }
        if loadingMessages { queuedManualRefresh = true; return }
        let requestEpoch = epoch, selectedID = chat?.id
        let hadOlderPages = messages.count > messageLimit
        do {
            try await refreshMessages()
            if hadOlderPages, requestEpoch == epoch, chat?.id == selectedID {
                try await auditOlderPage()
            }
            if requestEpoch == epoch && chat?.id == selectedID { errorMessage = nil }
        }
        catch { if requestEpoch == epoch && chat?.id == selectedID { present(error) } }
    }
    func setPinned(_ selected: Chat, pinned: Bool) async -> Bool {
        await changeChat(selected, pinned: pinned)
    }
    func setArchived(_ selected: Chat, archived: Bool) async -> Bool {
        await changeChat(selected, pinned: nil, archived: archived)
    }
    func deleteChatMessages(_ selected: Chat) async -> Bool {
        await changeChat(selected, pinned: nil)
    }
    func cancelChatAction() { chatActionRequest = nil; chatActionID = nil }
    private func changeChat(_ selected: Chat, pinned: Bool?, archived: Bool? = nil) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity,
              chatActionID == nil, chats.contains(where: { $0.id == selected.id }) else { return false }
        let requestID = UUID(), requestEpoch = epoch
        chatActionRequest = requestID; chatActionID = selected.id; errorMessage = nil
        defer { if chatActionRequest == requestID { cancelChatAction() } }
        do {
            let suffix = archived != nil ? "/archive" : (pinned == nil ? "/delete" : "/pin")
            let body: [String: Any] = archived.map { ["archived": $0] }
                ?? pinned.map { ["pinned": $0] } ?? ["confirm": true]
            let result: OKReply = try await authorized(try chatPath(selected.id) + suffix, method: "POST", body: body)
            guard chatActionRequest == requestID, requestEpoch == epoch, foreground,
                  auth?.contentIdentity == identity else { return false }
            guard result.ok == true else { throw APIError(status: 0, message: "会话操作未得到确认，请刷新后重试。") }
            // A list started before this mutation must not restore its old row state.
            chatsRequest = nil; loadingChats = false
            if let archived = archived {
                chats = chats.map { row in
                    var updated = row
                    if row.id == selected.id { updated.is_archived = archived }
                    return updated
                }
                if var selectedChat = chat, selectedChat.id == selected.id {
                    selectedChat.is_archived = archived
                    chat = selectedChat
                }
            } else if let pinned = pinned {
                chats = chats.map { row in
                    var updated = row
                    if row.id == selected.id { updated.is_pinned = pinned }
                    return updated
                }.enumerated().sorted { lhs, rhs in
                    lhs.element.isPinned == rhs.element.isPinned ? lhs.offset < rhs.offset : lhs.element.isPinned
                }.map { $0.element }
            } else {
                chats.removeAll { $0.id == selected.id }
            }
            await refreshChats(clearError: false)
            return chatActionRequest == requestID && requestEpoch == epoch && foreground && auth?.contentIdentity == identity
        } catch {
            guard chatActionRequest == requestID, requestEpoch == epoch, foreground,
                  auth?.contentIdentity == identity, !(error is CancellationError),
                  (error as? URLError)?.code != .cancelled else { return false }
            errorMessage = (error as? APIError)?.status == 404
                ? "服务器尚未支持此会话操作，请联系管理员更新服务端。" : error.localizedDescription
            return false
        }
    }
    // Search is transient, scoped to the current lease, and never written to disk.
    func updateSearchQuery(_ input: String) {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != searchQuery else { return }
        clearSearch()
        guard foreground, phase == .ready, auth?.canChat == true, !isExpired() else { return }
        searchQuery = query
        guard !query.isEmpty else { return }
        guard query.count <= 100 else { searchErrorMessage = "搜索内容最多为 100 个字符。"; return }
        let generation = searchGeneration
        loadingSearch = true
        searchTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
            guard let self = self, generation == self.searchGeneration else { return }
            await self.fetchSearch(nextPage: false)
        }
    }
    func retrySearch() async {
        guard foreground, phase == .ready, auth?.canChat == true, !isExpired(),
              !searchQuery.isEmpty, searchQuery.count <= 100 else { return }
        searchTask?.cancel(); searchTask = nil
        searchGeneration = UUID(); searchRequest = nil
        searchContacts = []; searchChats = []; searchMessages = []; searchPublicUsers = []; searchPublicChats = []
        searchCursor = nil; searchHasMore = false; searchPartial = false; searchNotice = nil
        clearSearchContext(); searchActionRequest = nil; searchActionID = nil
        await fetchSearch(nextPage: false)
    }
    func loadMoreSearch() async {
        guard !loadingSearch, searchHasMore, searchCursor != nil else { return }
        await fetchSearch(nextPage: true)
    }
    private func fetchSearch(nextPage: Bool) async {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !isExpired(),
              !searchQuery.isEmpty, searchQuery.count <= 100 else { return }
        let generation = searchGeneration, requestEpoch = epoch, requestID = UUID(), query = searchQuery
        let cursor = nextPage ? searchCursor : nil
        if nextPage && cursor == nil { return }
        searchRequest = requestID; loadingSearch = true; searchErrorMessage = nil
        defer { if searchRequest == requestID { searchRequest = nil; loadingSearch = false } }
        do {
            var body: [String: Any] = ["query": query]
            if let cursor = cursor { body["cursor"] = cursor }
            let result: SearchReply = try await authorized("v1/search", method: "POST", body: body)
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchRequest == requestID else { return }
            guard result.contacts.allSatisfy({ validContactID($0.id) }),
                  result.chats.allSatisfy({ (try? chatPath($0.id)) != nil }),
                  result.messages.allSatisfy({ $0.chat.id == $0.message.chat_id && validMessageID($0.message.id) && (try? chatPath($0.chat.id)) != nil }) else {
                throw APIError(status: 0, message: "搜索结果无法确认，请刷新后重试。")
            }
            let publicMatches = (result.public_user.map { [$0] } ?? []) + (result.public_users ?? [])
            for person in publicMatches {
                guard validContactID(person.id), let username = person.username,
                      username.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil,
                      !query.hasPrefix("@") || username.lowercased() == String(query.dropFirst()).lowercased() else {
                    throw APIError(status: 0, message: "公开用户名结果无法确认，请重新查找。")
                }
            }
            let publicChats = result.public_chats ?? []
            for community in publicChats {
                guard community.id.range(of: "^-[1-9][0-9]{0,15}$", options: .regularExpression) != nil,
                      community.is_channel != community.is_group,
                      !community.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      community.title.count <= 256,
                      community.username.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil,
                      !query.hasPrefix("@") || community.username.caseInsensitiveCompare(String(query.dropFirst())) == .orderedSame else {
                    throw APIError(status: 0, message: "公开群组或频道结果无法确认，请重新查找。")
                }
            }
            searchContacts = uniqueSearchItems((nextPage ? searchContacts : []) + result.contacts)
            searchChats = uniqueSearchItems((nextPage ? searchChats : []) + result.chats)
            searchMessages = uniqueSearchItems((nextPage ? searchMessages : []) + result.messages)
            let friendIDs = Set(searchContacts.map(\.id))
            searchPublicUsers = uniqueSearchItems((nextPage ? searchPublicUsers : []) + publicMatches)
                .filter { !friendIDs.contains($0.id) }
            let visibleChatIDs = Set(searchChats.map(\.id))
            searchPublicChats = uniqueSearchItems((nextPage ? searchPublicChats : []) + publicChats)
                .filter { !visibleChatIDs.contains($0.id) }
            let next = result.next_cursor.flatMap { $0.isEmpty ? nil : $0 }
            let validNext = result.has_more && next != nil && next != cursor
            searchCursor = validNext ? next : nil; searchHasMore = validNext
            searchPartial = (nextPage && searchPartial) || result.partial || (result.has_more && !validNext)
        } catch {
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchRequest == requestID,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            searchErrorMessage = (error as? APIError)?.status == 404
                ? "服务器尚未支持全局搜索，请联系管理员更新服务端。" : error.localizedDescription
        }
    }
    private func uniqueSearchItems<T: Identifiable>(_ items: [T]) -> [T] {
        var seen = Set<T.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }
    private func currentSearch(_ generation: UUID, epoch requestEpoch: Int, identity: ContentIdentity) -> Bool {
        generation == searchGeneration && requestEpoch == epoch && foreground && phase == .ready
            && !isExpired() && auth?.contentIdentity == identity
    }
    private func validContactID(_ id: String) -> Bool { id.range(of: "^[1-9][0-9]{0,15}$", options: .regularExpression) != nil }
    private func validMessageID(_ id: String) -> Bool { id.range(of: "^[1-9][0-9]{0,18}$", options: .regularExpression) != nil }
    func clearSearch() {
        searchTask?.cancel(); searchTask = nil
        searchGeneration = UUID(); searchRequest = nil; searchCursor = nil
        searchQuery = ""; searchContacts = []; searchChats = []; searchMessages = []; searchPublicUsers = []; searchPublicChats = []
        loadingSearch = false; searchHasMore = false; searchPartial = false; searchErrorMessage = nil; searchNotice = nil
        searchActionRequest = nil; searchActionID = nil
        clearSearchContext()
    }
    func clearSearchContext() {
        searchContextRequest = nil; selectedSearchMessage = nil; searchContext = nil
        loadingSearchContext = false; searchContextError = nil
    }
    func openSearchChat(_ selected: Chat) -> Bool {
        guard foreground, phase == .ready, auth?.canChat == true, !isExpired(),
              searchChats.contains(where: { $0.id == selected.id }) else { return false }
        open(selected); return true
    }
    func openSearchContact(_ selected: Contact) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !isExpired(),
              searchActionID == nil, validContactID(selected.id),
              searchContacts.contains(where: { $0.id == selected.id }) else { return false }
        let generation = searchGeneration, requestEpoch = epoch, requestID = UUID(), selection = chatSelection
        searchActionRequest = requestID; searchActionID = selected.id; searchErrorMessage = nil
        defer { if searchActionRequest == requestID { searchActionRequest = nil; searchActionID = nil } }
        do {
            let result: ContactChatReply = try await authorized("v1/contacts/" + selected.id + "/chat", method: "POST", body: [:])
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchActionRequest == requestID,
                  selection == chatSelection else { return false }
            _ = try chatPath(result.chat.id)
            open(result.chat); return true
        } catch {
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchActionRequest == requestID,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
            searchErrorMessage = error.localizedDescription; return false
        }
    }
    func addSearchPublicContact(_ selected: Contact) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !isExpired(),
              searchActionID == nil, let username = selected.username, validContactID(selected.id),
              searchPublicUsers.contains(where: { $0.id == selected.id && $0.username == username }) else { return false }
        let generation = searchGeneration, requestEpoch = epoch, requestID = UUID()
        searchActionRequest = requestID; searchActionID = selected.id; searchErrorMessage = nil; searchNotice = nil
        defer { if searchActionRequest == requestID { searchActionRequest = nil; searchActionID = nil } }
        do {
            let result: ContactAddReply = try await authorized("v1/contacts", method: "POST",
                body: ["username": "@" + username, "expected_user_id": selected.id])
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchActionRequest == requestID else { return false }
            guard result.contact.id == selected.id else { throw APIError(status: 0, message: "用户名对应的账号已变化，请重新查找并确认。") }
            contactsRequest = nil; loadingContacts = false
            contacts = uniqueSearchItems(contacts + [result.contact])
            searchContacts = uniqueSearchItems(searchContacts + [result.contact])
            searchPublicUsers.removeAll { $0.id == selected.id }
            searchNotice = "已添加好友，尚未发送消息。"
            return true
        } catch {
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchActionRequest == requestID,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
            searchErrorMessage = error.localizedDescription; return false
        }
    }
    func loadSearchContext(_ selected: SearchMessage) async {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !isExpired(),
              searchMessages.contains(where: { $0.id == selected.id }), validMessageID(selected.message.id) else { return }
        let generation = searchGeneration, requestEpoch = epoch, requestID = UUID()
        selectedSearchMessage = selected; searchContext = nil; searchContextError = nil
        searchContextRequest = requestID; loadingSearchContext = true
        defer { if searchContextRequest == requestID { searchContextRequest = nil; loadingSearchContext = false } }
        do {
            let result: SearchContextReply = try await authorized("v1/search/context", method: "POST",
                body: ["chat_id": selected.chat.id, "message_id": selected.message.id])
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchContextRequest == requestID else { return }
            guard result.chat.id == selected.chat.id, result.message_id == selected.message.id,
                  result.messages.contains(where: { $0.id == result.message_id }),
                  result.messages.allSatisfy({ $0.chat_id == result.chat.id && validMessageID($0.id) }) else {
                throw APIError(status: 0, message: "这条消息的上下文无法确认，可能已被删除或不再可用。")
            }
            searchContext = result
        } catch {
            guard currentSearch(generation, epoch: requestEpoch, identity: identity), searchContextRequest == requestID,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            searchContextError = error.localizedDescription
        }
    }
    func openSearchContextChat() -> Bool {
        guard foreground, phase == .ready, auth?.canChat == true, !isExpired(), let context = searchContext,
              selectedSearchMessage?.chat.id == context.chat.id else { return false }
        open(context.chat); return true
    }
    func refreshContacts() async {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity,
              !loadingContacts else { return }
        let requestID = UUID(), requestEpoch = epoch
        contactsRequest = requestID; loadingContacts = true; contactsErrorMessage = nil
        defer { if contactsRequest == requestID { contactsRequest = nil; loadingContacts = false } }
        do {
            let result: ContactsReply = try await authorized("v1/contacts")
            guard contactsRequest == requestID, requestEpoch == epoch,
                  auth?.contentIdentity == identity, foreground else { return }
            let serverIDs = Set(result.contacts.map(\.id))
            let now = ProcessInfo.processInfo.systemUptime
            recentlyAddedContacts = recentlyAddedContacts.filter { entry in
                !serverIDs.contains(entry.key) && entry.value.expiresAt > now
            }
            contacts = uniqueSearchItems(result.contacts + recentlyAddedContacts.values.map { $0.contact })
        } catch {
            guard requestEpoch == epoch, contactsRequest == requestID,
                  auth?.contentIdentity == identity, foreground,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            contactsErrorMessage = (error as? APIError)?.status == 404
                ? "服务器尚未支持好友功能，请联系管理员更新服务端。" : error.localizedDescription
        }
    }
    func openContact(_ contact: Contact) async {
        guard foreground, phase == .ready, auth?.canChat == true, openingContactID == nil,
              contacts.contains(where: { $0.id == contact.id }),
              contact.id.range(of: "^[1-9][0-9]{0,15}$", options: .regularExpression) != nil else { return }
        let requestID = UUID(), requestEpoch = epoch, selection = chatSelection
        contactOpeningRequest = requestID; openingContactID = contact.id; contactsErrorMessage = nil
        defer { if contactOpeningRequest == requestID { cancelContactOpening() } }
        do {
            let result: ContactChatReply = try await authorized("v1/contacts/" + contact.id + "/chat", method: "POST", body: [:])
            guard contactOpeningRequest == requestID, requestEpoch == epoch, selection == chatSelection else { return }
            _ = try chatPath(result.chat.id)
            open(result.chat)
        } catch {
            guard requestEpoch == epoch, contactOpeningRequest == requestID, selection == chatSelection, foreground,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            contactsErrorMessage = error.localizedDescription
        }
    }
    func cancelContactOpening() {
        contactOpeningRequest = nil; openingContactID = nil
    }
    func addContact(_ input: String, expectedUserID: String? = nil) async -> Bool {
        var username = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if username.hasPrefix("@") { username.removeFirst() }
        guard username.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil else {
            contactsErrorMessage = "用户名须为 1–32 位英文字母、数字或下划线，并以字母开头。"
            return false
        }
        if let expectedUserID = expectedUserID, !validContactID(expectedUserID) { return false }
        var body: [String: Any] = ["username": username]
        if let expectedUserID = expectedUserID { body["expected_user_id"] = expectedUserID }
        return await submitContactAdd(path: "v1/contacts", body: body, expectedUserID: expectedUserID)
    }
    func addMemberContact(chatID: String, userID: String) async -> Bool {
        guard chatID.range(of: "^-[1-9][0-9]{0,15}$", options: .regularExpression) != nil,
              validContactID(userID) else { return false }
        return await submitContactAdd(path: "v1/contacts/member",
                                      body: ["chat_id": chatID, "user_id": userID], expectedUserID: userID)
    }
    private func submitContactAdd(path: String, body: [String: Any], expectedUserID: String? = nil) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !addingContact else { return false }
        let requestID = UUID(), requestEpoch = epoch
        contactAddingRequest = requestID; addingContact = true; contactsErrorMessage = nil
        defer { if contactAddingRequest == requestID { cancelContactAdding() } }
        do {
            let result: ContactAddReply = try await authorized(path, method: "POST", body: body)
            guard contactAddingRequest == requestID, requestEpoch == epoch, auth?.contentIdentity == identity else { return false }
            guard validContactID(result.contact.id), expectedUserID == nil || result.contact.id == expectedUserID else {
                throw APIError(status: 0, message: "成员身份已变化，请刷新后重试。")
            }
            // Supersede an older list so it cannot erase the just-added contact.
            contactsRequest = nil; loadingContacts = false
            contacts.removeAll { $0.id == result.contact.id }; contacts.append(result.contact)
            recentlyAddedContacts[result.contact.id] = (result.contact, ProcessInfo.processInfo.systemUptime + 30)
            Task { [weak self] in
                guard let self = self, self.foreground, self.phase == .ready,
                      self.epoch == requestEpoch, self.auth?.contentIdentity == identity else { return }
                await self.refreshContacts()
            }
            return contactAddingRequest == requestID && requestEpoch == epoch
                && auth?.contentIdentity == identity && foreground
        } catch {
            guard contactAddingRequest == requestID, requestEpoch == epoch, auth?.contentIdentity == identity, foreground,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
            contactsErrorMessage = error.localizedDescription
            return false
        }
    }
    func cancelContactAdding() {
        contactAddingRequest = nil; addingContact = false
    }
    func cancelContactAction() {
        contactActionRequest = nil; contactActionID = nil
    }
    func removeContact(_ person: Contact) async throws {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity,
              !isExpired(), contactActionID == nil, validContactID(person.id),
              contacts.contains(where: { $0.id == person.id }) else { throw CancellationError() }
        let requestID = UUID(), requestEpoch = epoch
        contactActionRequest = requestID; contactActionID = person.id
        defer { if contactActionRequest == requestID { cancelContactAction() } }
        let result: OKReply = try await authorized("v1/contacts/" + person.id + "/remove",
                                                    method: "POST", body: [:])
        guard result.ok == true, contactActionRequest == requestID, requestEpoch == epoch,
              foreground, auth?.contentIdentity == identity else { throw CancellationError() }
        contactsRequest = nil; loadingContacts = false
        contacts.removeAll { $0.id == person.id }
        recentlyAddedContacts.removeValue(forKey: person.id)
        searchContacts.removeAll { $0.id == person.id }
    }
    func setContactBlocked(_ userID: String, blocked: Bool) async throws {
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              let identity = auth?.contentIdentity, !isExpired(),
              contactActionID == nil, validContactID(userID),
              (!blocked || contacts.contains(where: { $0.id == userID })) else { throw CancellationError() }
        let requestID = UUID(), requestEpoch = epoch
        contactActionRequest = requestID; contactActionID = userID
        defer { if contactActionRequest == requestID { cancelContactAction() } }
        let result: OKReply = try await authorized("v1/contacts/" + userID + "/block",
                                                    method: "POST", body: ["blocked": blocked])
        guard result.ok == true, contactActionRequest == requestID, requestEpoch == epoch,
              foreground, auth?.contentIdentity == identity else { throw CancellationError() }
        contacts = contacts.map { item in
            var updated = item
            if updated.id == userID { updated.blocked = blocked }
            return updated
        }
    }
    func blockedContactsPage(offset: Int = 0) async throws -> BlockedContactsReply {
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              let identity = auth?.contentIdentity, !isExpired(), 0 <= offset && offset <= 10000
        else { throw CancellationError() }
        let requestEpoch = epoch
        let result: BlockedContactsReply = try await authorized("v1/contacts/blocked?offset=\(offset)&limit=50")
        guard foreground, phase == .ready, requestEpoch == epoch,
              auth?.contentIdentity == identity else { throw CancellationError() }
        guard result.contacts.count <= 50,
              result.contacts.allSatisfy({ validContactID($0.id) && $0.blocked == true }),
              result.next_offset == nil || (result.next_offset! > offset && result.next_offset! <= 10000)
        else { throw APIError(status: 502, message: "黑名单数据无效，请稍后刷新。") }
        return result
    }
    private func clearContactContent() {
        clearSearch()
        previousChats.removeAll(); jumpMessageID = nil; pendingContext = ""
        avatars.removeAll(); stickerImages.removeAll()
        recentlyAddedContacts.removeAll()
        contacts = []; loadingContacts = false; contactsRequest = nil; contactsErrorMessage = nil
        cancelContactOpening()
        cancelContactAdding()
        cancelContactAction()
    }
    private func present(_ error: Error) {
        guard foreground, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        errorMessage = error.localizedDescription
    }
    func loadMore() async {
        guard phase == .ready, auth?.canChat == true, hasMore,
              let selected = chat, let cursor = messages.first?.id,
              let boundary = Int64(cursor), boundary > 0,
              let identity = auth?.contentIdentity else { return }
        if loadingMessages {
            // A tap during a live refresh is served once that refresh finishes.
            // Repeated taps during an older-page request do not queue extra pages.
            if !loadingOlderMessages { queuedOlderPage = true }
            return
        }
        let requestID = UUID(), requestEpoch = epoch, selection = chatSelection
        messageFetchRevision += 1
        messagesRequest = requestID; loadingMessages = true; loadingOlderMessages = true
        defer { finishMessageRequest(requestID, older: true) }
        do {
            let page: MessagesReply = try await authorized(try chatPath(selected.id)
                + "/messages?before=\(cursor)&limit=50")
            guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
                  selection == chatSelection, auth?.contentIdentity == identity,
                  messages.first?.id == cursor else { return }
            guard validMessagePage(page, chatID: selected.id, limit: 50, before: boundary) else {
                // A repeated cursor must not make scroll-to-top retry indefinitely.
                hasMore = false
                throw APIError(status: 0, message: "历史消息分页没有前进，请刷新会话后重试。")
            }
            guard !page.messages.isEmpty else { hasMore = false; return }
            messages = page.messages + messages
            hasMore = page.has_more
            errorMessage = nil
        } catch {
            guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
                  selection == chatSelection, auth?.contentIdentity == identity else { return }
            present(error)
        }
    }
    private func chatPath(_ id: String) throws -> String {
        guard id.range(of: "^-?[0-9]{1,16}$", options: .regularExpression) != nil else { throw APIError(status: 0, message: "会话标识无效。") }
        return "v1/chats/" + id
    }
    private func cancelMessageWatch() {
        messageWatcher?.cancel()
        messageWatcher = nil
        messageWatchID = nil
        messageWatchFailed = false
    }
    private func currentMessageWatch(_ id: UUID, chatID: String, selection: UUID,
                                     requestEpoch: Int, identity: ContentIdentity) -> Bool {
        foreground && phase == .ready && auth?.contentIdentity == identity &&
        epoch == requestEpoch && chatSelection == selection && chat?.id == chatID &&
        messageWatchID == id
    }
    private func startMessageWatch() {
        guard foreground, phase == .ready, auth?.canChat == true,
              let selected = chat, let identity = auth?.contentIdentity,
              messageWatcher == nil else { return }
        let watchID = UUID(), selection = chatSelection, requestEpoch = epoch
        messageWatchID = watchID
        messageWatchFailed = false
        messageWatcher = Task { [weak self] in
            guard let self = self else { return }
            defer {
                if self.messageWatchID == watchID {
                    self.messageWatcher = nil
                    self.messageWatchID = nil
                }
            }
            var known: String?
            var failures = 0
            while !Task.isCancelled && self.currentMessageWatch(watchID, chatID: selected.id,
                                                                  selection: selection,
                                                                  requestEpoch: requestEpoch,
                                                                  identity: identity) {
                do {
                    let suffix = known.map { "?known=" + $0 } ?? ""
                    let fetchRevision = self.messageFetchRevision
                    let reply: MessageWatchReply = try await self.authorized(
                        try self.chatPath(selected.id) + "/messages/watch" + suffix)
                    guard !Task.isCancelled,
                          self.currentMessageWatch(watchID, chatID: selected.id,
                                                   selection: selection, requestEpoch: requestEpoch,
                                                   identity: identity) else { return }
                    guard reply.fingerprint.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
                        throw APIError(status: 502, message: "消息同步标识无效。")
                    }
                    // A newer normal refresh or older-page audit may have
                    // completed while the watch was waiting. Drop either kind
                    // of stale reply, including changed=false, and restart
                    // without its old fingerprint.
                    if self.loadingMessages || self.messageFetchRevision != fetchRevision {
                        while self.loadingMessages && !Task.isCancelled &&
                              self.currentMessageWatch(watchID, chatID: selected.id,
                                                       selection: selection, requestEpoch: requestEpoch,
                                                       identity: identity) {
                            try await Task.sleep(nanoseconds: 200_000_000)
                        }
                        known = nil
                        continue
                    }
                    if reply.changed {
                        guard let page = reply.messages, let more = reply.has_more,
                              self.validMessagePage(MessagesReply(messages: page, has_more: more),
                                                    chatID: selected.id, limit: 50) else {
                            throw APIError(status: 502, message: "消息同步页面无效。")
                        }
                        if let first = page.first.flatMap({ Int64($0.id) }) {
                            let existing = Set(self.messages.map(\.id))
                            let connected = self.messages.isEmpty || !Set(page.map(\.id)).isDisjoint(with: existing)
                            let older = connected ? self.messages.filter { (Int64($0.id) ?? 0) < first } : []
                            self.messages = older + page
                            if older.isEmpty { self.hasMore = more }
                        } else {
                            self.messages = []
                            self.hasMore = false
                        }
                        self.lastFullMessagesAt = ProcessInfo.processInfo.systemUptime
                    } else {
                        guard known == reply.fingerprint, reply.messages == nil,
                              reply.has_more == nil else {
                            throw APIError(status: 502, message: "消息同步状态无效。")
                        }
                    }
                    known = reply.fingerprint
                    self.messageWatchFailed = false
                    failures = 0
                } catch {
                    guard !Task.isCancelled,
                          self.currentMessageWatch(watchID, chatID: selected.id,
                                                   selection: selection, requestEpoch: requestEpoch,
                                                   identity: identity) else { return }
                    // The existing foreground refresh remains active until a
                    // scoped watch succeeds again. Never reuse an uncertain cursor.
                    self.messageWatchFailed = true
                    known = nil
                    failures = min(failures + 1, 10)
                    do { try await Task.sleep(nanoseconds: UInt64(min(30, failures * 3)) * 1_000_000_000) }
                    catch { return }
                }
            }
        }
    }
    func pollCurrentChat() async throws {
        let recentFull = lastFullMessagesAt > 0 && ProcessInfo.processInfo.systemUptime - lastFullMessagesAt < 15
        let incoming = Set(messages.filter { !$0.outgoing }.map(\.id))
        let needsRead = !visibleIDs.intersection(incoming).subtracting(sentReadIDs).isEmpty
        if (messageWatcher == nil || messageWatchFailed) || needsRead {
            try await refreshMessages(latestOnly: recentFull)
        }
        if !loadingMessages, messages.count > messageLimit,
           ProcessInfo.processInfo.systemUptime - lastOlderReconciliationAt >= 60,
           messages.first != nil {
            // Revisit the loaded older pages so remote edits/deletions do not
            // remain visible indefinitely after they leave the newest window.
            lastOlderReconciliationAt = ProcessInfo.processInfo.systemUptime
            try await auditOlderPage()
        }
        guard let selected = chat, selected.isChannel, phase == .ready, auth?.canChat == true,
              ProcessInfo.processInfo.systemUptime - lastCommunityAt >= 15 else { return }
        let selection = chatSelection, requestEpoch = epoch, identity = auth?.contentIdentity
        lastCommunityAt = ProcessInfo.processInfo.systemUptime
        do {
            _ = try await community(selected.id)
        } catch {
            // An uncertain role must never leave a previously writable channel
            // composer enabled. A later poll can restore it after verification.
            if requestEpoch == epoch, selection == chatSelection, identity == auth?.contentIdentity,
               var current = chat, current.id == selected.id {
                current.can_send = false
                chat = current
            }
        }
    }
    private func refreshMessages(latestOnly: Bool = false) async throws {
        guard phase == .ready, auth?.canChat == true, let selected = chat, !loadingMessages,
              let identity = auth?.contentIdentity else { return }
        let requestID = UUID(), requestEpoch = epoch, selection = chatSelection
        messageFetchRevision += 1
        var limit = latestOnly ? min(50, messageLimit) : messageLimit
        messagesRequest = requestID; loadingMessages = true
        defer { finishMessageRequest(requestID) }
        do {
        var result: MessagesReply = try await authorized(try chatPath(selected.id) + "/messages?limit=\(limit)")
        guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
              selection == chatSelection, auth?.contentIdentity == identity else { return }
        guard validMessagePage(result, chatID: selected.id, limit: limit) else {
            throw APIError(status: 0, message: "消息列表无法确认，请刷新后重试。")
        }
        var effectiveLatestOnly = latestOnly
        if latestOnly, !messages.isEmpty, !result.messages.isEmpty,
           Set(messages.map(\.id)).isDisjoint(with: Set(result.messages.map(\.id))) {
            // More than one latest-page window may have arrived since the last
            // poll. Widen to the largest server window even if the conversation
            // had only loaded 50 rows, so an initial backlog is not skipped.
            limit = 200
            result = try await authorized(try chatPath(selected.id) + "/messages?limit=\(limit)")
            guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
                  selection == chatSelection, auth?.contentIdentity == identity else { return }
            guard validMessagePage(result, chatID: selected.id, limit: limit) else {
                throw APIError(status: 0, message: "消息列表无法确认，请刷新后重试。")
            }
            messageLimit = limit
            effectiveLatestOnly = false
        }
        if let first = result.messages.first.flatMap({ Int64($0.id) }) {
            // The fetched range is authoritative: edits replace old values and
            // deleted messages disappear. Older pages remain available in memory.
            // If even the widened 200-message page cannot meet the old window,
            // restart at the newest page so the missing middle can be paged back.
            let existingIDs = Set(messages.map(\.id))
            let connected = messages.isEmpty || !Set(result.messages.map(\.id)).isDisjoint(with: existingIDs)
            let older = connected ? messages.filter { (Int64($0.id) ?? 0) < first } : []
            messages = older + result.messages
            if older.isEmpty { hasMore = result.has_more }
        } else {
            messages = []; hasMore = false
        }
        if !effectiveLatestOnly { lastFullMessagesAt = ProcessInfo.processInfo.systemUptime }
        let currentIncoming = Set(messages.filter { !$0.outgoing }.map(\.id))
        let visible = visibleIDs.intersection(currentIncoming).subtracting(sentReadIDs)
        if !visible.isEmpty {
            let _: OKReply = try await authorized(try chatPath(selected.id) + "/read", method: "POST", body: ["message_ids": Array(visible)])
            guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
                  selection == chatSelection, auth?.contentIdentity == identity else { return }
            sentReadIDs.formUnion(visible)
        }
        } catch {
            guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
                  selection == chatSelection, auth?.contentIdentity == identity else { throw CancellationError() }
            throw error
        }
    }
    private func validMessagePage(_ page: MessagesReply, chatID: String, limit: Int,
                                  before: Int64? = nil) -> Bool {
        let ids = page.messages.compactMap { Int64($0.id) }
        return page.messages.count <= limit && ids.count == page.messages.count
            && ids.allSatisfy { id in id > 0 && (before.map { id < $0 } ?? true) }
            && page.messages.allSatisfy { $0.chat_id == chatID }
            && zip(ids, ids.dropFirst()).allSatisfy { $0.0 < $0.1 }
    }
    private func auditOlderPage() async throws {
        guard phase == .ready, auth?.canChat == true, let selected = chat,
              let oldest = messages.first.flatMap({ Int64($0.id) }),
              let newest = messages.last.flatMap({ Int64($0.id) }), oldest < newest,
              let identity = auth?.contentIdentity, !loadingMessages else { return }
        // One bounded request per audit. The cursor walks toward the oldest
        // loaded page, then wraps to the newest. This avoids monopolizing the
        // shared Telegram account while still revisiting every visible page.
        let upper = (olderAuditCursor ?? 0) > oldest && (olderAuditCursor ?? 0) <= newest
            ? olderAuditCursor! : newest
        let requestID = UUID(), requestEpoch = epoch, selection = chatSelection
        messageFetchRevision += 1
        messagesRequest = requestID; loadingMessages = true
        defer { finishMessageRequest(requestID) }
        let page: MessagesReply = try await authorized(try chatPath(selected.id)
            + "/messages?before=\(upper)&limit=200")
        guard chat?.id == selected.id, messagesRequest == requestID, requestEpoch == epoch,
              selection == chatSelection, auth?.contentIdentity == identity else { throw CancellationError() }
        guard validMessagePage(page, chatID: selected.id, limit: 200, before: upper) else {
            throw APIError(status: 0, message: "历史消息分页没有前进，请稍后重试。")
        }
        guard let first = page.messages.first.flatMap({ Int64($0.id) }) else {
            messages.removeAll { (Int64($0.id) ?? 0) < upper }
            hasMore = false; olderAuditCursor = nil
            lastOlderReconciliationAt = ProcessInfo.processInfo.systemUptime
            return
        }
        let lower = page.has_more ? max(oldest, first) : oldest
        let retained = messages.filter { item in
            let id = Int64(item.id) ?? 0
            return id < lower || id >= upper
        }
        let replacement = page.messages.filter { (Int64($0.id) ?? 0) >= oldest }
        messages = (retained + replacement).sorted { (Int64($0.id) ?? 0) < (Int64($1.id) ?? 0) }
        if first <= oldest || !page.has_more {
            hasMore = page.has_more || first < oldest
            olderAuditCursor = nil
        } else {
            olderAuditCursor = first
        }
        lastOlderReconciliationAt = ProcessInfo.processInfo.systemUptime
    }
    func setVisible(_ id: String, visible: Bool) {
        if visible { visibleIDs.insert(id) } else { visibleIDs.remove(id) }
    }
    func replaceVisible(_ ids: Set<String>) { visibleIDs = ids }
    private func finishMessageRequest(_ id: UUID, older: Bool = false) {
        guard messagesRequest == id else { return }
        messagesRequest = nil; loadingMessages = false
        if older { loadingOlderMessages = false }
        if queuedManualRefresh {
            queuedManualRefresh = false
            Task { await self.refreshCurrentChat() }
        } else if queuedOlderPage {
            queuedOlderPage = false
            Task { await self.loadMore() }
        }
    }
    func community(_ id: String) async throws -> Community {
        guard auth?.canUseCommunities == true, id.hasPrefix("-") else {
            throw APIError(status: 403, message: "此账号未开通群组或频道。")
        }
        let selection = chatSelection
        let info: Community = try await authorized("v1/chats/info", method: "POST", body: ["chat_id": id])
        guard info.chat.id == id, info.is_group || info.is_channel else { throw CancellationError() }
        if var selected = chat, selected.id == id, selection == chatSelection, selected.can_send != info.can_send {
            selected.can_send = info.can_send
            chat = selected
        }
        if chat?.id == id, selection == chatSelection { lastCommunityAt = ProcessInfo.processInfo.systemUptime }
        return info
    }
    func forumTopics(chatID: String, query: String = "", offset: ForumTopicOffset? = nil,
                     limit: Int = 30) async throws -> ForumTopicsReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canUseCommunities == true,
              chat?.id == chatID, chat?.isGroup == true, chatID.hasPrefix("-"),
              (1...50).contains(limit), query.utf16.count <= 100 else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "limit": limit]
        if !query.isEmpty { body["query"] = query }
        if let offset {
            body["offset_date"] = offset.offset_date
            body["offset_message_id"] = offset.offset_message_id
            body["offset_topic_id"] = offset.offset_topic_id
        }
        let reply: ForumTopicsReply = try await authorized("v1/chats/topics", method: "POST", body: body)
        try Task.checkCancellation()
        guard requestEpoch == epoch, selection == chatSelection, identity == auth?.contentIdentity,
              foreground, chat?.id == chatID, reply.topics.count <= limit,
              Set(reply.topics.map(\.id)).count == reply.topics.count,
              reply.topics.allSatisfy({ $0.id > 0 && $0.id <= Int(Int32.max) && !$0.name.isEmpty }) else {
            throw CancellationError()
        }
        return reply
    }
    func groupMembersPage(chatID: String, query: String = "", offset: Int? = nil,
                          limit: Int = 40) async throws -> GroupMemberPage {
        try await groupPage(path: "v1/chats/members/page", chatID: chatID, query: query,
                            offset: offset, limit: limit)
    }
    func groupBannedPage(chatID: String, query: String = "", offset: Int? = nil,
                         limit: Int = 40) async throws -> GroupMemberPage {
        guard auth?.licenseKind == .exclusive else { throw CancellationError() }
        return try await groupPage(path: "v1/chats/admin/banned", chatID: chatID, query: query,
                                   offset: offset, limit: limit)
    }
    private func groupPage(path: String, chatID: String, query: String,
                           offset: Int?, limit: Int) async throws -> GroupMemberPage {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canUseCommunities == true,
              chat?.id == chatID, chat?.isGroup == true,
              query.utf16.count <= 80, offset.map({ (0...10000).contains($0) }) ?? true,
              (1...50).contains(limit) else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "query": query, "limit": limit]
        if let offset { body["offset"] = offset }
        let reply: GroupMemberPage = try await authorized(path, method: "POST", body: body)
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              reply.members.count <= limit,
              Set(reply.members.map(\.id)).count == reply.members.count,
              reply.members.allSatisfy({ validContactID($0.id) && !$0.display_name.isEmpty }),
              !reply.has_more || reply.next_offset.map({ $0 > (offset ?? 0) && $0 <= 10000 }) == true else {
            throw CancellationError()
        }
        return reply
    }
    func groupAdminCapabilities(chatID: String) async throws -> GroupAdminCapabilities {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              chat?.id == chatID, chat?.isGroup == true else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: GroupAdminCapabilities = try await authorized("v1/chats/admin/capabilities", method: "POST",
            body: ["chat_id": chatID])
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              Set(reply.actions).isSubset(of: ["mute", "unmute", "ban", "unban"]) else {
            throw CancellationError()
        }
        return reply
    }
    func groupMemberStatus(chatID: String, userID: String, action: String,
                           expectedRole: String, requestID: String) async throws -> GroupMemberStatusReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              chat?.id == chatID, chat?.isGroup == true,
              validContactID(userID), ["mute", "unmute", "ban", "unban"].contains(action),
              ["member", "restricted", "banned"].contains(expectedRole),
              UUID(uuidString: requestID) != nil, requestID == requestID.lowercased() else {
            throw CancellationError()
        }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: GroupMemberStatusReply = try await authorized("v1/chats/admin/member-status", method: "POST",
            body: ["chat_id": chatID, "user_id": userID, "action": action,
                   "expected_role": expectedRole, "confirm": true, "request_id": requestID])
        try Task.checkCancellation()
        guard reply.ok, foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID else { throw CancellationError() }
        return reply
    }
    func telegramFolders() async throws -> TelegramFoldersReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive else { throw CancellationError() }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        let reply: TelegramFoldersReply = try await authorized("v1/folders", method: "POST", body: [:])
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, identity == auth?.contentIdentity,
              reply.folders.count <= 100, (0...reply.folders.count).contains(reply.main_position),
              Set(reply.folders.map(\.id)).count == reply.folders.count,
              reply.folders.allSatisfy({ $0.id > 0 && $0.id <= Int(Int32.max) &&
                                          !$0.name.isEmpty && $0.name.utf16.count <= 12 }) else {
            throw CancellationError()
        }
        return reply
    }
    func telegramFolderChats(folderID: Int) async throws -> TelegramFolderChatsReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              folderID > 0 && folderID <= Int(Int32.max) else { throw CancellationError() }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        let reply: TelegramFolderChatsReply = try await authorized("v1/folders/chats", method: "POST",
            body: ["folder_id": folderID])
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, identity == auth?.contentIdentity,
              reply.folder_id == folderID, reply.chats.count < 10000,
              Set(reply.chats.map(\.id)).count == reply.chats.count,
              reply.chats.allSatisfy({ (try? chatPath($0.id)) != nil }) else {
            throw CancellationError()
        }
        return reply
    }
    private func folderMutation(_ path: String, body: [String: Any]) async throws -> FolderMutationReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive else { throw CancellationError() }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        let reply: FolderMutationReply = try await authorized(path, method: "POST", body: body)
        try Task.checkCancellation()
        guard reply.ok, foreground, requestEpoch == epoch, identity == auth?.contentIdentity else {
            throw CancellationError()
        }
        return reply
    }
    func createTelegramFolder(draft: FolderCreateDraft, requestID: UUID) async throws -> FolderMutationReply {
        guard draft.canSubmit, draft.includedChatIDs.count <= 100,
              draft.includedChatIDs.isSubset(of: Set(chats.map(\.id))) else { throw CancellationError() }
        let body: [String: Any] = ["name": draft.name, "icon": draft.icon,
            "included_chat_ids": draft.includedChatIDs.sorted(),
            "include_contacts": draft.includeContacts, "include_non_contacts": draft.includeNonContacts,
            "include_bots": draft.includeBots, "include_groups": draft.includeGroups,
            "include_channels": draft.includeChannels, "exclude_muted": draft.excludeMuted,
            "exclude_read": draft.excludeRead, "exclude_archived": draft.excludeArchived,
            "request_id": requestID.uuidString.lowercased()]
        return try await folderMutation("v1/folders/create", body: body)
    }
    func renameTelegramFolder(folderID: Int, name: String, requestID: UUID) async throws -> FolderMutationReply {
        guard folderID > 0, folderID <= Int(Int32.max), name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, name.utf16.count <= 12 else { throw CancellationError() }
        return try await folderMutation("v1/folders/rename", body: ["folder_id": folderID,
            "name": name, "request_id": requestID.uuidString.lowercased()])
    }
    func deleteTelegramFolder(folderID: Int, requestID: UUID) async throws -> FolderMutationReply {
        guard folderID > 0, folderID <= Int(Int32.max) else { throw CancellationError() }
        return try await folderMutation("v1/folders/delete", body: ["folder_id": folderID,
            "confirm": true, "request_id": requestID.uuidString.lowercased()])
    }
    func reorderTelegramFolders(ids: [Int], mainPosition: Int,
                                requestID: UUID) async throws -> FolderMutationReply {
        guard ids.count <= 100, ids.allSatisfy({ $0 > 0 && $0 <= Int(Int32.max) }),
              Set(ids).count == ids.count, (0...ids.count).contains(mainPosition) else { throw CancellationError() }
        return try await folderMutation("v1/folders/reorder", body: ["folder_ids": ids,
            "main_position": mainPosition, "request_id": requestID.uuidString.lowercased()])
    }
    func forumMessages(chatID: String, topicID: Int, before: String? = nil,
                       limit: Int = 30) async throws -> MessagesReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canUseCommunities == true,
              chat?.id == chatID, chat?.isGroup == true, chatID.hasPrefix("-"),
              topicID > 0, topicID <= Int(Int32.max), (1...50).contains(limit),
              before.map({ validMessageID($0) }) ?? true else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "topic_id": topicID, "limit": limit]
        if let before { body["before"] = before }
        let reply: MessagesReply = try await authorized("v1/chats/topics/messages", method: "POST", body: body)
        try Task.checkCancellation()
        guard requestEpoch == epoch, selection == chatSelection, identity == auth?.contentIdentity,
              foreground, chat?.id == chatID, reply.messages.count <= limit,
              reply.messages.allSatisfy({ $0.chat_id == chatID && $0.topic_id == topicID && validMessageID($0.id) }),
              Set(reply.messages.map(\.id)).count == reply.messages.count else { throw CancellationError() }
        return reply
    }
    func sendForumText(chatID: String, topicID: Int, text: String,
                       requestID: UUID) async throws -> Message {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canUseCommunities == true,
              let selected = chat, selected.id == chatID, selected.isGroup && selected.canCompose,
              topicID > 0, topicID <= Int(Int32.max),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf16.count <= 4096 else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let result: Message = try await authorized(try chatPath(chatID) + "/messages", method: "POST",
            body: ["text": text, "topic_id": topicID,
                   "request_id": requestID.uuidString.lowercased()])
        try Task.checkCancellation()
        guard requestEpoch == epoch, selection == chatSelection, identity == auth?.contentIdentity,
              foreground, chat?.id == chatID, result.chat_id == chatID, result.outgoing,
              result.topic_id.map({ $0 == topicID }) ?? true else { throw CancellationError() }
        return result
    }
    func botCommands(chatID: String) async throws -> [BotCommand] {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true, chat?.id == chatID else {
            throw CancellationError()
        }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: BotCommandsReply = try await authorized("v1/bots/commands", method: "POST",
                                                            body: ["chat_id": chatID])
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              reply.commands.count <= 100,
              Set(reply.commands.map(\.command)).count == reply.commands.count,
              reply.commands.allSatisfy({ $0.command.hasPrefix("/") && $0.command.utf16.count <= 64 }) else {
            throw CancellationError()
        }
        return reply.commands
    }
    func botCallback(chatID: String, messageID: String, row: Int, column: Int,
                     requestID: UUID) async throws -> BotCallbackReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true, chat?.id == chatID,
              validMessageID(messageID), row >= 0, column >= 0,
              let message = messages.first(where: { $0.chat_id == chatID && $0.id == messageID }),
              message.bot_keyboard?.rows.joined().contains(where: {
                  $0.row == row && $0.column == column && $0.kind == "callback"
              }) == true else {
            throw CancellationError()
        }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: BotCallbackReply = try await authorized("v1/bots/callback", method: "POST",
            body: ["chat_id": chatID, "message_id": messageID, "row": row,
                   "column": column, "request_id": requestID.uuidString.lowercased()])
        try Task.checkCancellation()
        guard reply.ok, foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID else { throw CancellationError() }
        return reply
    }
    func inlineBotQuery(chatID: String, username: String, query: String,
                        offset: String = "", topicID: Int? = nil) async throws -> InlineBotReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true, chat?.id == chatID,
              username.range(of: "^[A-Za-z][A-Za-z0-9_]{4,31}$", options: .regularExpression) != nil,
              query.utf16.count <= 256, offset.utf16.count <= 128,
              topicID.map({ $0 > 0 && $0 <= Int(Int32.max) }) ?? true else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "bot_username": username, "query": query]
        if !offset.isEmpty { body["offset"] = offset }
        if let topicID { body["topic_id"] = topicID }
        let reply: InlineBotReply = try await authorized("v1/bots/inline/query", method: "POST", body: body)
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              reply.results.count <= 50,
              Set(reply.results.map(\.token)).count == reply.results.count,
              reply.results.allSatisfy({ $0.token.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil }) else {
            throw CancellationError()
        }
        return reply
    }
    func sendInlineBotResult(chatID: String, token: String, requestID: UUID,
                             topicID: Int? = nil) async throws -> Message {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              let selected = chat, selected.id == chatID, selected.canCompose,
              token.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil,
              topicID.map({ $0 > 0 && $0 <= Int(Int32.max) }) ?? true else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "token": token,
                                   "request_id": requestID.uuidString.lowercased()]
        if let topicID { body["topic_id"] = topicID }
        let result: Message = try await authorized("v1/bots/inline/send", method: "POST", body: body)
        try Task.checkCancellation()
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              result.chat_id == chatID, result.outgoing,
              topicID.map({ result.topic_id == $0 }) ?? true else { throw CancellationError() }
        await refreshCurrentChat()
        return result
    }
    func instantView(chatID: String, messageID: String) async throws -> InstantViewReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              chat?.id == chatID, validMessageID(messageID),
              messages.contains(where: { $0.id == messageID && $0.chat_id == chatID &&
                  $0.media?.kind == "link" && ($0.media?.instant_view_version ?? 0) > 0 }) else {
            throw CancellationError()
        }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: InstantViewReply = try await authorized("v1/instant-view", method: "POST",
            body: ["chat_id": chatID, "message_id": messageID])
        try Task.checkCancellation()
        let kinds: Set<String> = ["title", "subtitle", "header", "subheader", "kicker",
                                  "paragraph", "code", "footer", "quote", "list"]
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              messages.contains(where: { $0.id == messageID && $0.chat_id == chatID &&
                  $0.media?.kind == "link" && ($0.media?.instant_view_version ?? 0) > 0 }),
              !reply.blocks.isEmpty, reply.blocks.count <= 256,
              reply.blocks.allSatisfy({ kinds.contains($0.kind) && !$0.text.isEmpty && $0.text.utf16.count <= 8192 }),
              reply.blocks.reduce(0, { $0 + $1.text.utf16.count }) <= 131_072 else {
            throw CancellationError()
        }
        return reply
    }
    func sharedMediaPage(chatID: String, kind: String, before: String? = nil) async throws -> SharedMediaPage {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              chat?.id == chatID, ["visual", "files", "audio"].contains(kind),
              before.map(validMessageID) ?? true else { throw CancellationError() }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        var body: [String: Any] = ["chat_id": chatID, "kind": kind]
        if let before { body["before"] = before }
        let reply: SharedMediaPage = try await authorized("v1/chats/media", method: "POST", body: body)
        try Task.checkCancellation()
        let allowed: Set<String> = kind == "visual" ? ["photo", "video", "video_note", "animation"] :
            kind == "files" ? ["document"] : ["audio", "voice"]
        guard foreground, requestEpoch == epoch, selection == chatSelection,
              identity == auth?.contentIdentity, chat?.id == chatID,
              reply.messages.count <= 100,
              Set(reply.messages.map(\.id)).count == reply.messages.count,
              reply.messages.allSatisfy({ $0.chat_id == chatID && validMessageID($0.id) &&
                                          $0.media.map({ allowed.contains($0.kind) }) == true }),
              !reply.has_more || reply.next_before.map(validMessageID) == true else {
            throw CancellationError()
        }
        return reply
    }
    func groupMembers(_ id: String, query: String) async throws -> [Contact] {
        guard auth?.canUseCommunities == true, id.hasPrefix("-") else { throw CancellationError() }
        let result: GroupMembers = try await authorized("v1/chats/members", method: "POST",
                                                      body: ["chat_id": id, "query": query])
        try Task.checkCancellation()
        return uniqueSearchItems(result.members.filter { validContactID($0.id) })
    }
    func resolveLink(_ url: String) async throws -> TelegramDestination {
        try await authorized("v1/links/resolve", method: "POST", body: ["url": url])
    }
    func joinCommunity(title: String, url: String? = nil, chatID: String? = nil,
                       expectedChatID: String? = nil) async throws -> TelegramDestination {
        guard auth?.canUseCommunities == true, (url == nil) != (chatID == nil) else { throw CancellationError() }
        var body: [String: Any] = ["expected_title": title, "confirm": true]
        if let url = url { body["url"] = url }
        if let chatID = chatID { body["chat_id"] = chatID }
        if let expectedChatID = expectedChatID {
            guard url != nil, expectedChatID.range(of: "^-[1-9][0-9]{0,15}$", options: .regularExpression) != nil else {
                throw CancellationError()
            }
            body["expected_chat_id"] = expectedChatID
        }
        return try await authorized("v1/links/join", method: "POST", body: body)
    }
    func openDestination(_ result: TelegramDestination) throws {
        try Task.checkCancellation()
        guard foreground, !isExpired(), phase == .ready, auth?.canUseCommunities == true,
              let destination = result.chat, destination.id.hasPrefix("-"),
              (try? chatPath(destination.id)) != nil,
              result.message_id.map({ validMessageID($0) }) ?? true else {
            throw APIError(status: 0, message: "暂时无法打开这个群组或频道。")
        }
        if let current = chat, current.id != destination.id {
            previousChats = Array((previousChats + [current]).suffix(8))
        }
        if chat?.id != destination.id { open(destination) }
        else { chat = destination }
        jumpMessageID = result.message_id
    }
    func messageWindow(chatID: String, messageID: String) async throws -> SearchContextReply {
        guard validMessageID(messageID), (try? chatPath(chatID)) != nil else { throw CancellationError() }
        let response: SearchContextReply = try await authorized("v1/search/context", method: "POST",
                                         body: ["chat_id": chatID, "message_id": messageID])
        guard response.chat.id == chatID, response.message_id == messageID,
              response.messages.contains(where: { $0.id == messageID }),
              response.messages.allSatisfy({ $0.chat_id == chatID && validMessageID($0.id) }) else {
            throw APIError(status: 0, message: "原消息无法确认，可能已删除或不在当前范围内。")
        }
        return response
    }
    func loadMedia(_ message: Message, variant: String) async throws -> Data {
        let invalid = APIError(status: 0, message: "暂时无法读取附件，请刷新会话或稍后重试。")
        guard let media = message.media, media.protected != true,
              let identity = auth?.contentIdentity, foreground, phase == .ready,
              variant == "file" || (variant == "preview" && media.spoiler != true),
              let reference = (variant == "file" ? media.file : media.preview),
              reference.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil else { throw invalid }
        let generation = epoch
        let chunk = 320 * 1024, maximum = variant == "file" ? 20 * 1024 * 1024 : 320 * 1024
        var bytes = Data(), total: Int?
        try await beginImage()
        defer { activeImages -= 1 }
        repeat {
            try Task.checkCancellation()
            guard epoch == generation, foreground, phase == .ready, identity == auth?.contentIdentity,
                  !isExpired() else { throw CancellationError() }
            let arguments: [String: Any] = ["chat_id": message.chat_id, "message_id": message.id,
                "variant": variant, "offset": bytes.count, "token": reference]
            let part: MediaRangeReply = try await authorized("v1/media", method: "POST", body: arguments)
            try Task.checkCancellation()
            guard epoch == generation, foreground, phase == .ready, identity == auth?.contentIdentity,
                  !isExpired() else { throw CancellationError() }
            guard part.token == reference, part.offset == bytes.count, (1...maximum).contains(part.size),
                  total == nil || part.size == total, bytes.count < part.size, part.data.utf8.count <= 450_000,
                  let data = Data(base64Encoded: part.data), data.count == min(chunk, part.size - bytes.count)
            else { throw invalid }
            total = part.size
            bytes.append(data)
        } while total != bytes.count
        return bytes
    }


    func profile(_ source: ProfileSource) async throws -> ProfileReply {
        let result: ProfileReply = try await authorized("v1/profile", method: "POST", body: source.body)
        try Task.checkCancellation()
        guard source.accepts(result.user), validContactID(result.user.id) else {
            throw APIError(status: 0, message: "用户身份已变化，请刷新后重新查看。")
        }
        if let data = mediaData(result.avatar) { rememberAvatar(source, data) }
        return result
    }
    private func mediaData(_ encoded: String?) -> Data? {
        guard let encoded = encoded, !encoded.isEmpty, encoded.utf8.count <= 1_400_000,
              let data = Data(base64Encoded: encoded), !data.isEmpty else { return nil }
        return data
    }
    // Bound the number of concurrent downloads so a long list cannot starve chat requests.
    private func beginImage() async throws {
        let generation = epoch
        while activeImages >= 2 {
            try await Task.sleep(nanoseconds: 70_000_000)
        }
        try Task.checkCancellation()
        guard generation == epoch, foreground, phase == .ready, !isExpired() else { throw CancellationError() }
        activeImages += 1
    }
    private func rememberAvatar(_ source: ProfileSource, _ data: Data?) {
        if avatars.count >= 64 || avatars.values.reduce(0, { $0 + ($1.data?.count ?? 0) }) > 6_000_000 {
            avatars.removeAll()
        }
        avatars[source] = (data, ProcessInfo.processInfo.systemUptime + (data == nil ? 30 : 180))
    }
    func avatar(_ source: ProfileSource) async throws -> Data? {
        try await beginImage()
        defer { activeImages -= 1 }
        if let item = avatars[source], item.deadline > ProcessInfo.processInfo.systemUptime { return item.data }
        let reply: AvatarReply = try await authorized("v1/avatar", method: "POST", body: source.body)
        try Task.checkCancellation()
        let data = mediaData(reply.avatar)
        rememberAvatar(source, data)
        return data
    }
    func loadStickers(animated: Bool = false, source: String = "public") async throws -> [Sticker] {
        guard ["public", "installed", "recent", "favorite"].contains(source) else {
            throw APIError(status: 400, message: "贴纸来源无效。")
        }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        var body: [String: Any] = [:]
        if source != "public" { body["source"] = source }
        if animated { body["kind"] = "animated" }
        let result: StickerReply = try await authorized("v1/stickers", method: "POST", body: body)
        try Task.checkCancellation()
        guard requestEpoch == epoch, identity == auth?.contentIdentity, phase == .ready else {
            throw CancellationError()
        }
        if source == "public" {
            availableStickerSources = Set((result.sources ?? []).filter {
                ["installed", "recent", "favorite"].contains($0)
            }).union(["public"])
        }
        return uniqueSearchItems(result.stickers.filter { validSticker($0.id) })
    }
    private func validSticker(_ id: String) -> Bool {
        id.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil
    }
    func stickerSets(source: String, offset: Int? = nil, cursor: String? = nil,
                     query: String? = nil) async throws -> StickerSetsReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              ["installed", "archived", "search"].contains(source),
              offset.map({ (0...256).contains($0) }) ?? true,
              cursor.map(validSticker) ?? true,
              query.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf16.count <= 64 }) ?? true else {
            throw CancellationError()
        }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        var body: [String: Any] = ["source": source]
        if source == "installed", let offset { body["offset"] = offset }
        if source == "archived", let cursor { body["cursor"] = cursor }
        if source == "search", let query { body["query"] = query }
        let reply: StickerSetsReply = try await authorized("v1/sticker-sets", method: "POST", body: body)
        try Task.checkCancellation()
        guard requestEpoch == epoch, identity == auth?.contentIdentity, foreground,
              reply.source == source, reply.sets.count <= 24,
              Set(reply.sets.map(\.id)).count == reply.sets.count,
              reply.sets.allSatisfy({ validSticker($0.id) && !$0.title.isEmpty && (0...512).contains($0.size) }) else {
            throw CancellationError()
        }
        return reply
    }
    func stickerSetDetail(id: String, offset: Int = 0) async throws -> StickerSetDetailReply {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              validSticker(id), (0...512).contains(offset) else { throw CancellationError() }
        let requestEpoch = epoch, identity = auth?.contentIdentity
        let reply: StickerSetDetailReply = try await authorized("v1/sticker-sets/detail", method: "POST",
            body: ["id": id, "offset": offset])
        try Task.checkCancellation()
        guard requestEpoch == epoch, identity == auth?.contentIdentity, foreground,
              reply.stickers.count <= 24, reply.stickers.allSatisfy({ validSticker($0.id) }),
              Set(reply.stickers.map(\.id)).count == reply.stickers.count else { throw CancellationError() }
        return reply
    }
    func changeStickerSet(id: String, action: String) async throws {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              validSticker(id), ["install", "uninstall", "archive"].contains(action) else { throw CancellationError() }
        let identity = auth?.contentIdentity
        let reply: OKReply = try await authorized("v1/sticker-sets/change", method: "POST",
            body: ["id": id, "action": action])
        guard reply.ok == true, foreground, identity == auth?.contentIdentity else { throw CancellationError() }
    }
    func favoriteSticker(id: String, add: Bool) async throws {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              validSticker(id) else { throw CancellationError() }
        let identity = auth?.contentIdentity
        let reply: OKReply = try await authorized("v1/stickers/favorite", method: "POST",
            body: ["id": id, "add": add])
        guard reply.ok == true, foreground, identity == auth?.contentIdentity else { throw CancellationError() }
    }
    func removeRecentSticker(id: String) async throws {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              validSticker(id) else { throw CancellationError() }
        let identity = auth?.contentIdentity
        let reply: OKReply = try await authorized("v1/stickers/recent/remove", method: "POST", body: ["id": id])
        guard reply.ok == true, foreground, identity == auth?.contentIdentity else { throw CancellationError() }
    }
    func clearRecentStickers() async throws {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive else { throw CancellationError() }
        let identity = auth?.contentIdentity
        let reply: OKReply = try await authorized("v1/stickers/recent/clear", method: "POST", body: [:])
        guard reply.ok == true, foreground, identity == auth?.contentIdentity else { throw CancellationError() }
    }
    func availableReactions(chatID: String, messageID: String) async throws -> ReactionCatalog {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.licenseKind == .exclusive,
              chat?.id == chatID, validMessageID(messageID),
              messages.contains(where: { $0.id == messageID && $0.chat_id == chatID && $0.status == "sent" }) else {
            throw CancellationError()
        }
        let requestEpoch = epoch, selection = chatSelection, identity = auth?.contentIdentity
        let reply: ReactionCatalog = try await authorized("v1/reactions/available", method: "POST",
            body: ["chat_id": chatID, "message_id": messageID])
        try Task.checkCancellation()
        let all = reply.top_reactions + reply.recent_reactions + reply.popular_reactions
        guard requestEpoch == epoch, selection == chatSelection, identity == auth?.contentIdentity,
              foreground, chat?.id == chatID, all.count <= 240,
              all.allSatisfy({ $0.kind == "emoji" ? $0.emoji?.isEmpty == false :
                                  $0.kind == "custom" && $0.token.map(validSticker) == true }) else {
            throw CancellationError()
        }
        return reply
    }
    func stickerImage(_ id: String, animated: Bool = false) async throws -> Data? {
        guard validSticker(id) else { return nil }
        try await beginImage()
        defer { activeImages -= 1 }
        let cacheKey = (animated ? "motion:" : "") + id
        if let image = stickerImages[cacheKey] { return image }
        var params: [String: Any] = ["id": id]
        if animated { params["animated"] = true }
        let reply: StickerImageReply = try await authorized("v1/stickers/image", method: "POST", body: params)
        try Task.checkCancellation()
        guard let data = mediaData(reply.image) else { return nil }
        if stickerImages.count >= 48 || stickerImages.values.reduce(0, { $0 + $1.count }) > 8_000_000 {
            stickerImages.removeAll()
        }
        stickerImages[cacheKey] = data
        return data
    }
    func customEmojiArtwork(_ id: String) async throws -> CustomEmojiArtwork? {
        guard validSticker(id), let identity = auth?.contentIdentity else { return nil }
        let generation = epoch
        try await beginImage()
        defer { activeImages -= 1 }
        let reply: StickerImageReply = try await authorized("v1/stickers/image", method: "POST", body: ["id": id])
        try Task.checkCancellation()
        guard generation == epoch, foreground, phase == .ready,
              identity == auth?.contentIdentity, !isExpired(),
              let data = mediaData(reply.image),
              data.count <= (reply.animated == true ? 128 * 1024 : 512 * 1024)
        else { return nil }
        return CustomEmojiArtwork(data: data, animated: reply.animated == true,
                                  repaint: reply.repaint == true)
    }
    func sendSticker(chatID: String, sticker: Sticker, replyTo: String? = nil) async -> Bool {
        guard chat?.id == chatID, validSticker(sticker.id) else { return false }
        return await sendContent(sticker.id, isSticker: true, replyTo: replyTo, mentions: [])
    }
    func send(_ text: String, replyTo: String? = nil, mentions: [DraftMention] = []) async -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf16.count <= 4096 else { return false }
        guard mentions.count <= 32, mentions.allSatisfy({ $0.matches(text) && validContactID($0.userID) }),
              mentions.isEmpty || chat?.isGroup == true else {
            errorMessage = "提及的成员信息已变化，请重新选择。"; return false
        }
        return await sendContent(text, isSticker: false, replyTo: replyTo, mentions: mentions)
    }
    private func closeChannelComposer(_ error: Error, chatID: String, selection: UUID,
                                      identity: ContentIdentity?) {
        guard (error as? APIError)?.code == "READ_ONLY_CHANNEL", selection == chatSelection,
              identity == auth?.contentIdentity, var selected = chat,
              selected.id == chatID, selected.isChannel else { return }
        selected.can_send = false
        chat = selected
        lastCommunityAt = 0
    }
    private func sendContent(_ text: String, isSticker: Bool, replyTo: String?, mentions: [DraftMention]) async -> Bool {
        guard !busy, foreground, phase == .ready, auth?.canChat == true, let selected = chat, selected.canCompose else { return false }
        if let replyTo = replyTo, !validMessageID(replyTo) || !messages.contains(where: { $0.id == replyTo }) {
            errorMessage = "原消息已不可用，请取消引用后重试。"; return false
        }
        let operation = startBusy(); defer { finishBusy(operation) }
        let requestEpoch = epoch
        let selection = chatSelection, identity = auth?.contentIdentity
        let contextKey = (replyTo ?? "") + "|" + mentions.map { "\($0.userID):\($0.offset):\($0.length)" }.joined(separator: ",")
        if pendingText != text || pendingIsSticker != isSticker || pendingChatID != selected.id || pendingID == nil || pendingContext != contextKey {
            pendingContext = contextKey
            pendingIsSticker = isSticker
            pendingText = text; pendingChatID = selected.id; pendingID = UUID().uuidString.lowercased()
        }
        do {
            var body: [String: Any] = [(isSticker ? "sticker_id" : "text"): text, "request_id": pendingID!]
            if let replyTo = replyTo { body["reply_to"] = replyTo }
            if !mentions.isEmpty { body["mentions"] = mentions.map(\.body) }
            let result: Message = try await authorized(try chatPath(selected.id) + "/messages", method: "POST", body: body)
            guard chat?.id == selected.id, selection == chatSelection else { return false }
            guard result.chat_id == selected.id, result.outgoing else {
                errorMessage = "暂时无法确认发送结果，请刷新会话。"
                return false
            }
            if result.status == "failed" {
                // A definitive failure keeps the draft. A later explicit button press gets
                // a new UUID; uncertain network errors still reuse the previous UUID.
                pendingID = nil
                errorMessage = isSticker ? "贴纸发送失败，请检查会话权限或重试。" : "消息发送失败，草稿已保留。请检查会话权限或稍后主动重试。"
                return false
            }
            pendingText = nil; pendingID = nil; pendingChatID = nil; errorMessage = nil
            do { try await refreshMessages() }
            catch {
                guard requestEpoch == epoch, foreground, token != nil, chat?.id == selected.id, selection == chatSelection,
                      !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return false }
                errorMessage = "消息已提交，刷新暂未完成，请查看后续同步结果。"
            }
            guard requestEpoch == epoch, foreground, token != nil, chat?.id == selected.id, selection == chatSelection else { return false }
            return true
        } catch {
            if requestEpoch == epoch && selection == chatSelection {
                closeChannelComposer(error, chatID: selected.id, selection: selection, identity: identity)
                present(error)
            }
            return false
        }
    }
    func sendAttachment(_ file: OutgoingAttachment, chatID: String, caption: String, replyTo: String?,
                        progress: @escaping (Double) -> Void) async throws {
        guard !busy, foreground, phase == .ready, auth?.canChat == true,
              chat?.id == chatID, chat?.canCompose == true else { throw CancellationError() }
        let bad = APIError(status: 0, message: "上传结果无法确认，请刷新聊天后再试。")
        let size = file.data.count
        guard (1...20*1024*1024).contains(size), caption.utf16.count <= 1024,
              ["photo","video","voice","document"].contains(file.kind) else {
            throw APIError(status: 400, message: "请选择不超过 20 MiB 的文件，说明限 1024 个字符。")
        }
        let identity = auth?.contentIdentity, selection = chatSelection, current = epoch
        func check() throws {
            try Task.checkCancellation()
            guard foreground, phase == .ready, !isExpired(), epoch == current,
                  auth?.contentIdentity == identity, chat?.id == chatID, chatSelection == selection else {
                throw CancellationError()
            }
        }
        let operation = startBusy()
        defer { finishBusy(operation) }
        let key = file.id.uuidString.lowercased()
        let checksum = await Task.detached(priority: .userInitiated) {
            SHA256.hash(data: file.data).map { String(format: "%02x", $0) }.joined()
        }.value
        let step = 192 * 1024
        var committing = false
        do {
            for offset in stride(from: 0, to: size, by: step) {
                try check()
                let next = min(offset + step, size)
                let args: [String: Any] = [
                    "chat_id": chatID, "request_id": key, "size": size, "kind": file.kind,
                    "filename": file.filename, "width": file.width, "height": file.height,
                    "duration": file.duration, "offset": offset, "sha256": checksum,
                    "data": file.data.subdata(in: offset..<next).base64EncodedString()
                ]
                let part: ChunkResult = try await authorized("v1/uploads/chunk", method: "POST", body: args)
                try check()
                guard part.ok, part.next_offset == next else { throw bad }
                progress(0.96 * Double(next) / Double(size))
            }
            try check()
            var send: [String: Any] = ["chat_id": chatID, "request_id": key, "sha256": checksum, "caption": caption]
            if let replyTo = replyTo { send["reply_to"] = replyTo }
            committing = true
            let item: Message = try await authorized("v1/uploads/send", method: "POST", body: send)
            try check()
            guard item.chat_id == chatID, item.outgoing, item.status != "failed" else { throw bad }
            progress(1)
            await refreshCurrentChat()
        } catch {
            closeChannelComposer(error, chatID: chatID, selection: selection, identity: identity)
            if !committing, epoch == current, auth?.contentIdentity == identity {
                let original = current
                Task { @MainActor [weak self] in
                    guard let self = self, self.foreground, original == self.epoch else { return }
                    let _: OKReply? = try? await self.authorized("v1/uploads/cancel", method: "POST",
                                                                body: ["chat_id": chatID,"request_id": key])
                }
            }
            throw error
        }
    }

    func messageAction(_ name: String, chatID: String, messageID: String? = nil,
                       options: [String: Any] = [:], requestID: UUID = UUID()) async throws -> ActionResult {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true, chat?.id == chatID else { throw CancellationError() }
        let selection = chatSelection, identity = auth?.contentIdentity
        var params = options
        params["action"] = name
        if name != "saved_chat" { params["chat_id"] = chatID }
        if let id = messageID {
            guard validMessageID(id) else { throw APIError(status: 400, message: "消息无效。") }
            params["message_id"] = id
            params["request_id"] = requestID.uuidString.lowercased()
        }
        let response: ActionResult = try await authorized("v1/actions", method: "POST", body: params)
        try Task.checkCancellation()
        guard response.ok, chatSelection == selection, identity == auth?.contentIdentity, chat?.id == chatID else {
            throw CancellationError()
        }
        return response
    }

    func createPoll(chatID: String, question: String, options: [String],
                    anonymous: Bool, multiple: Bool, requestID: UUID) async throws -> ActionResult {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              let selected = chat, selected.id == chatID, selected.canCompose,
              selected.isGroup || selected.isChannel else { throw CancellationError() }
        let selection = chatSelection, identity = auth?.contentIdentity
        let body: [String: Any] = ["action": "create_poll", "chat_id": chatID,
                                   "request_id": requestID.uuidString.lowercased(),
                                   "question": question, "options": options,
                                   "anonymous": anonymous, "multiple": multiple]
        let response: ActionResult = try await authorized("v1/actions", method: "POST", body: body)
        try Task.checkCancellation()
        guard response.ok, foreground, phase == .ready, chatSelection == selection,
              identity == auth?.contentIdentity, chat?.id == chatID else { throw CancellationError() }
        await refreshCurrentChat()
        return response
    }

    func createQuiz(chatID: String, question: String, options: [String],
                    anonymous: Bool, correctOption: Int, explanation: String,
                    requestID: UUID) async throws -> ActionResult {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              let selected = chat, selected.id == chatID, selected.canCompose,
              selected.isGroup || selected.isChannel,
              options.indices.contains(correctOption) else { throw CancellationError() }
        let selection = chatSelection, identity = auth?.contentIdentity
        let body: [String: Any] = ["action": "create_quiz", "chat_id": chatID,
                                   "request_id": requestID.uuidString.lowercased(),
                                   "question": question, "options": options,
                                   "anonymous": anonymous,
                                   "correct_option_ids": [correctOption],
                                   "explanation": explanation]
        let response: ActionResult = try await authorized("v1/actions", method: "POST", body: body)
        try Task.checkCancellation()
        guard response.ok, foreground, phase == .ready, chatSelection == selection,
              identity == auth?.contentIdentity, chat?.id == chatID else { throw CancellationError() }
        await refreshCurrentChat()
        return response
    }

    private func sendStructuredMessage(chatID: String, action: String, fields: [String: Any],
                                       requestID: UUID) async throws -> ActionResult {
        try Task.checkCancellation()
        guard foreground, phase == .ready, auth?.canChat == true,
              let selected = chat, selected.id == chatID, selected.canCompose,
              action == "send_contact" || action == "send_location" else { throw CancellationError() }
        let selection = chatSelection, identity = auth?.contentIdentity
        var body = fields
        body["action"] = action
        body["chat_id"] = chatID
        body["request_id"] = requestID.uuidString.lowercased()
        let response: ActionResult = try await authorized("v1/actions", method: "POST", body: body)
        try Task.checkCancellation()
        guard response.ok, foreground, phase == .ready, chatSelection == selection,
              identity == auth?.contentIdentity, chat?.id == chatID else { throw CancellationError() }
        await refreshCurrentChat()
        return response
    }

    func sendContactCard(chatID: String, firstName: String, lastName: String,
                         phoneNumber: String, requestID: UUID) async throws -> ActionResult {
        try await sendStructuredMessage(chatID: chatID, action: "send_contact",
                                        fields: ["first_name": firstName, "last_name": lastName,
                                                 "phone_number": phoneNumber], requestID: requestID)
    }

    func sendStaticLocation(chatID: String, latitude: Double, longitude: Double,
                            requestID: UUID) async throws -> ActionResult {
        try await sendStructuredMessage(chatID: chatID, action: "send_location",
                                        fields: ["latitude": latitude, "longitude": longitude],
                                        requestID: requestID)
    }

    func openSavedMessages(from chatID: String) async throws {
        guard auth?.licenseKind == .exclusive else { throw CancellationError() }
        let result = try await messageAction("saved_chat", chatID: chatID)
        guard let target = result.chat, validContactID(target.id), let old = chat, old.id == chatID else {
            throw APIError(status: 0, message: "收藏夹暂时无法打开。")
        }
        if old.id != target.id {
            if previousChats.count >= 12 { previousChats.removeFirst() }
            previousChats.append(old)
            open(target)
        }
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
        cancelMessageWatch()
        cancelOpenChatListPoll()
        authorizationRevision += 1; expiryValidationRequest = nil; cancelLicenseRenewal()
        cancelChatAction()
        chatSelection = UUID(); busyOperation = nil; busy = false
        clearContactContent()
        expiryTask?.cancel(); expiryTask = nil
        deadline = nil; auth = nil; chats = []; messages = []; chat = nil
        lastFullMessagesAt = 0; lastCommunityAt = 0; lastOlderReconciliationAt = 0
        olderAuditCursor = nil
        visibleIDs = []; sentReadIDs = []; pendingID = nil; pendingText = nil; pendingChatID = nil
        resumeChatID = nil; chatsRequest = nil; messagesRequest = nil
        loadingChats = false; loadingMessages = false; hasMore = false
        loadingOlderMessages = false; queuedOlderPage = false; queuedManualRefresh = false
        availableStickerSources = ["public"]
        installURL = nil; updateDescription = ""; phase = .signedOut
    }
    func checkUpdate() async {
        let requestEpoch = epoch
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
        } catch { if requestEpoch == epoch { present(error) } }
    }
}
