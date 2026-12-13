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
    @Published var loadingChats = false
    @Published var loadingMessages = false
    @Published var contacts: [Contact] = []
    @Published var loadingContacts = false
    @Published var contactsErrorMessage: String?
    @Published var openingContactID: String?
    @Published var addingContact = false
    @Published var renewingLicense = false
    @Published var renewalMessage: String?
    @Published var chatActionID: String?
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
    private var resumeChatID: String?
    private var chatsRequest: UUID?
    private var messagesRequest: UUID?
    private var chatSelection = UUID()
    private var contactsRequest: UUID?
    private var contactOpeningRequest: UUID?
    private var contactAddingRequest: UUID?
    private var busyOperation: UUID?
    private var renewalRequest: UUID?
    private var expiryValidationRequest: UUID?
    private var authorizationRevision = 0
    private var chatActionRequest: UUID?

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
        if !active {
            epoch += 1
            expiryTask?.cancel(); expiryTask = nil; expiryValidationRequest = nil
            cancelLicenseRenewal()
            cancelChatAction()
            chatSelection = UUID(); busyOperation = nil; busy = false
            pendingText = nil; pendingID = nil; pendingChatID = nil
            clearContactContent()
            if let selected = chat { resumeChatID = selected.id }
            // Remove private content before a background/app-switcher snapshot.
            chats = []; messages = []; chat = nil; visibleIDs = []; sentReadIDs = []
            chatsRequest = nil; messagesRequest = nil; loadingChats = false; loadingMessages = false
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
                        let reply: AuthReply = try await self.authorized("v1/auth")
                        self.applyAuth(reply)
                        if self.phase == .ready {
                            if self.chat != nil { try await self.refreshMessages() }
                            else { await self.refreshChats(clearError: false) }
                        }
                    } catch { if !Task.isCancelled { self.present(error) } }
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

    func activate(_ key: String) async {
        guard !busy, auth?.canActivate == true else { return }
        let operation = startBusy(); defer { finishBusy(operation) }
        let requestEpoch = epoch
        do {
            let reply: AuthReply = try await authorized("v1/licenses/activate", method: "POST", body: ["key": key.trimmingCharacters(in: .whitespacesAndNewlines)])
            applyAuth(reply); errorMessage = nil
            if phase == .ready { await refreshChats() }
        } catch { if requestEpoch == epoch { present(error) } }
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
            cancelLicenseRenewal(); expiryValidationRequest = nil
            cancelChatAction()
            chatSelection = UUID(); busyOperation = nil; busy = false
            clearContactContent()
            chats = []; messages = []; chat = nil; hasMore = false
            chatsRequest = nil; messagesRequest = nil; loadingChats = false; loadingMessages = false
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
            if phase == .ready { epoch += 1 }
            chatSelection = UUID(); busyOperation = nil; busy = false
            clearContactContent()
            cancelLicenseRenewal()
            cancelChatAction()
            chats = []; messages = []; chat = nil; hasMore = false
            visibleIDs = []; sentReadIDs = []
            pendingText = nil; pendingID = nil; pendingChatID = nil
            resumeChatID = nil; chatsRequest = nil; messagesRequest = nil
            loadingChats = false; loadingMessages = false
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
        chatSelection = UUID()
        resumeChatID = nil; messagesRequest = nil; loadingMessages = false; errorMessage = nil
        chat = selected; messages = []; messageLimit = 50; visibleIDs = []; sentReadIDs = []
        Task { await refreshCurrentChat() }
    }
    func back() {
        chatSelection = UUID()
        chat = nil; messages = []; visibleIDs = []; sentReadIDs = []; resumeChatID = nil
        messagesRequest = nil; loadingMessages = false; hasMore = false; errorMessage = nil
        Task { await refreshChats() }
    }
    func refreshChats(clearError: Bool = true) async {
        guard phase == .ready, auth?.canChat == true, !loadingChats else { return }
        if clearError { errorMessage = nil }
        let requestID = UUID(), requestEpoch = epoch
        chatsRequest = requestID; loadingChats = true
        defer { if chatsRequest == requestID { chatsRequest = nil; loadingChats = false } }
        do {
            let result: ChatsReply = try await authorized("v1/chats")
            guard chatsRequest == requestID else { return }
            chats = result.chats
            if let selectedID = resumeChatID {
                resumeChatID = nil
                if let selected = chats.first(where: { $0.id == selectedID }) { open(selected) }
            }
        } catch { if requestEpoch == epoch { present(error) } }
    }
    func refreshCurrentChat() async {
        let requestEpoch = epoch, selectedID = chat?.id
        do {
            try await refreshMessages()
            if requestEpoch == epoch && chat?.id == selectedID { errorMessage = nil }
        }
        catch { if requestEpoch == epoch && chat?.id == selectedID { present(error) } }
    }
    func setPinned(_ selected: Chat, pinned: Bool) async -> Bool {
        await changeChat(selected, pinned: pinned)
    }
    func deleteChatMessages(_ selected: Chat) async -> Bool {
        await changeChat(selected, pinned: nil)
    }
    func cancelChatAction() { chatActionRequest = nil; chatActionID = nil }
    private func changeChat(_ selected: Chat, pinned: Bool?) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity,
              chatActionID == nil, chats.contains(where: { $0.id == selected.id }) else { return false }
        let requestID = UUID(), requestEpoch = epoch
        chatActionRequest = requestID; chatActionID = selected.id; errorMessage = nil
        defer { if chatActionRequest == requestID { cancelChatAction() } }
        do {
            let suffix = pinned == nil ? "/delete" : "/pin"
            let body: [String: Any] = pinned.map { ["pinned": $0] } ?? ["confirm": true]
            let result: OKReply = try await authorized(try chatPath(selected.id) + suffix, method: "POST", body: body)
            guard chatActionRequest == requestID, requestEpoch == epoch, foreground,
                  auth?.contentIdentity == identity else { return false }
            guard result.ok == true else { throw APIError(status: 0, message: "会话操作未得到确认，请刷新后重试。") }
            // A list started before this mutation must not restore its old row state.
            chatsRequest = nil; loadingChats = false
            if let pinned = pinned {
                chats = chats.map { row in
                    row.id == selected.id ? Chat(id: row.id, title: row.title, last_message: row.last_message, unread_count: row.unread_count, is_pinned: pinned) : row
                }.enumerated().sorted { lhs, rhs in
                    lhs.element.isPinned == rhs.element.isPinned ? lhs.offset < rhs.offset : lhs.element.isPinned
                }.map { $0.element }
            } else {
                chats = chats.map { row in
                    row.id == selected.id ? Chat(id: row.id, title: row.title, last_message: "", unread_count: 0, is_pinned: row.is_pinned) : row
                }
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
    func refreshContacts() async {
        guard foreground, phase == .ready, auth?.canChat == true, !loadingContacts else { return }
        let requestID = UUID(), requestEpoch = epoch
        contactsRequest = requestID; loadingContacts = true; contactsErrorMessage = nil
        defer { if contactsRequest == requestID { contactsRequest = nil; loadingContacts = false } }
        do {
            let result: ContactsReply = try await authorized("v1/contacts")
            guard contactsRequest == requestID else { return }
            contacts = result.contacts
        } catch {
            guard requestEpoch == epoch, contactsRequest == requestID, foreground,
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
    func addContact(_ input: String) async -> Bool {
        guard foreground, phase == .ready, let identity = auth?.contentIdentity, !addingContact else { return false }
        var username = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if username.hasPrefix("@") { username.removeFirst() }
        guard username.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil else {
            contactsErrorMessage = "用户名须为 1–32 位英文字母、数字或下划线，并以字母开头。"
            return false
        }
        let requestID = UUID(), requestEpoch = epoch
        contactAddingRequest = requestID; addingContact = true; contactsErrorMessage = nil
        defer { if contactAddingRequest == requestID { cancelContactAdding() } }
        do {
            let result: ContactAddReply = try await authorized("v1/contacts", method: "POST", body: ["username": username])
            guard contactAddingRequest == requestID, requestEpoch == epoch, auth?.contentIdentity == identity else { return false }
            // Supersede an older list so it cannot erase the just-added contact.
            contactsRequest = nil; loadingContacts = false
            contacts.removeAll { $0.id == result.contact.id }; contacts.append(result.contact)
            await refreshContacts()
            return contactAddingRequest == requestID && requestEpoch == epoch && auth?.contentIdentity == identity && foreground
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
    private func clearContactContent() {
        contacts = []; loadingContacts = false; contactsRequest = nil; contactsErrorMessage = nil
        cancelContactOpening()
        cancelContactAdding()
    }
    private func present(_ error: Error) {
        guard foreground, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        errorMessage = error.localizedDescription
    }
    func loadMore() async {
        guard phase == .ready, auth?.canChat == true, !loadingMessages else { return }
        messageLimit = min(200, messageLimit + 50)
        await refreshCurrentChat()
    }
    private func chatPath(_ id: String) throws -> String {
        guard id.range(of: "^-?[0-9]{1,16}$", options: .regularExpression) != nil else { throw APIError(status: 0, message: "会话标识无效。") }
        return "v1/chats/" + id
    }
    private func refreshMessages() async throws {
        guard phase == .ready, auth?.canChat == true, let selected = chat, !loadingMessages else { return }
        let requestID = UUID()
        messagesRequest = requestID; loadingMessages = true
        defer { if messagesRequest == requestID { messagesRequest = nil; loadingMessages = false } }
        do {
        let result: MessagesReply = try await authorized(try chatPath(selected.id) + "/messages?limit=\(messageLimit)")
        guard chat?.id == selected.id, messagesRequest == requestID else { return }
        // Replace the authoritative window so edits/deletions cannot linger in an old page.
        messages = result.messages; hasMore = result.has_more && messageLimit < 200
        let visible = visibleIDs.subtracting(sentReadIDs)
        if !visible.isEmpty {
            let _: OKReply = try await authorized(try chatPath(selected.id) + "/read", method: "POST", body: ["message_ids": Array(visible)])
            guard chat?.id == selected.id, messagesRequest == requestID else { return }
            sentReadIDs.formUnion(visible)
        }
        } catch {
            guard chat?.id == selected.id, messagesRequest == requestID else { throw CancellationError() }
            throw error
        }
    }
    func setVisible(_ id: String, visible: Bool) {
        if visible { visibleIDs.insert(id) } else { visibleIDs.remove(id) }
    }
    func replaceVisible(_ ids: Set<String>) { visibleIDs = ids }
    func send(_ text: String) async -> Bool {
        guard !busy, phase == .ready, auth?.canChat == true, let selected = chat, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf16.count <= 4096 else { return false }
        let operation = startBusy(); defer { finishBusy(operation) }
        let requestEpoch = epoch
        let selection = chatSelection
        if pendingText != text || pendingChatID != selected.id || pendingID == nil {
            pendingText = text; pendingChatID = selected.id; pendingID = UUID().uuidString.lowercased()
        }
        do {
            let result: Message = try await authorized(try chatPath(selected.id) + "/messages", method: "POST", body: ["text": text, "request_id": pendingID!])
            guard chat?.id == selected.id, selection == chatSelection else { return false }
            if result.status == "failed" {
                // A definitive failure keeps the draft. A later explicit button press gets
                // a new UUID; uncertain network errors still reuse the previous UUID.
                pendingID = nil
                errorMessage = "消息发送失败，草稿已保留。请检查会话权限或稍后主动重试。"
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
        } catch { if requestEpoch == epoch && selection == chatSelection { present(error) }; return false }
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
        authorizationRevision += 1; expiryValidationRequest = nil; cancelLicenseRenewal()
        cancelChatAction()
        chatSelection = UUID(); busyOperation = nil; busy = false
        clearContactContent()
        expiryTask?.cancel(); expiryTask = nil
        deadline = nil; auth = nil; chats = []; messages = []; chat = nil
        visibleIDs = []; sentReadIDs = []; pendingID = nil; pendingText = nil; pendingChatID = nil
        resumeChatID = nil; chatsRequest = nil; messagesRequest = nil
        loadingChats = false; loadingMessages = false; hasMore = false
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
