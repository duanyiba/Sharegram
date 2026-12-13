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
    static var reservedAccount: String? = nil
    static var includePolicy = true
    static var licenseKind = "exclusive"
    static var contentPolicy = "telegram_full"
    static var contentScope = "scope-initial"
    static var shortExpiry = false
    static var failChats = false
    static var holdNextChats = false
    static var heldChats: CheckedContinuation<Data, Error>?
    static var holdNextMessages = false
    static var heldMessages: CheckedContinuation<Data, Error>?
    static var holdNextSend = false
    static var heldSend: CheckedContinuation<Data, Error>?
    static var holdNextContacts = false
    static var heldContacts: CheckedContinuation<Data, Error>?
    static var holdNextContactOpen = false
    static var heldContactOpen: CheckedContinuation<Data, Error>?
    static var holdNextContactAdd = false
    static var heldContactAdd: CheckedContinuation<Data, Error>?
    static var failContactAdd = false
    static var addedUsernames: [String] = []
    static var sendRequestIDs: [String] = []
    static var addedContact: Data { json(["contact":["id":"7", "display_name":"Contact test", "username":"test_contact"]]) }
    static var contacts: Data { json(["contacts":[["id":"7", "display_name":"Contact test", "username":"test_contact"]]]) }
    static var contactChat: Data { json(["chat":["id":"10", "title":"Contact test", "last_message":"", "unread_count":0]]) }
    static func configured() throws -> APIClient { APIClient() }
    func cancel() {}
    func sameOriginInstallURL(_ raw: String) -> URL? { nil }
    static func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }
    static var messages: Data { json(["messages":[["id":"101", "chat_id":"10", "text":"Isolated test message", "outgoing":false, "date":1]], "has_more":false]) }
    static var chats: Data { json(["chats":[["id":"10", "title":"Isolated conversation", "last_message":"Test", "unread_count":1]]]) }
    static var sent: Data { json(["id":"102", "chat_id":"10", "text":"Test send", "outgoing":true, "date":2, "status":"sent"]) }
    static var authData: Data {
        let now = Date().timeIntervalSince1970
        let expiry: Any = account == nil ? NSNull() : now + (shortExpiry ? 0.1 : 3600)
        var value: [String: Any] = ["token":"isolated-session", "state":state, "mode":mode, "server_time":now, "expires_at":expiry,
                     "user":["id":"isolated-user", "username":"tester", "account_id":account.map { $0 as Any } ?? NSNull(), "license_expires_at":expiry,
                             "reserved_account_id":reservedAccount.map { $0 as Any } ?? NSNull()]]
        if includePolicy {
            let active = account != nil && state != "policy_pending"
            value["license_kind"] = active ? licenseKind as Any : NSNull()
            value["content_policy"] = active ? contentPolicy as Any : NSNull()
            value["content_scope"] = active ? contentScope as Any : NSNull()
        }
        return json(value)
    }
    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, token: String? = nil) async throws -> T {
        Self.paths.append(path)
        let data: Data
        if path == "v1/users/login" || path == "v1/auth" {
            data = Self.authData
        } else if path == "v1/licenses/activate" {
            Self.account = Self.reservedAccount ?? "test-account"; Self.state = "ready"
            data = Self.authData
        } else if path == "v1/chats" {
            if Self.failChats { throw URLError(.notConnectedToInternet) }
            if Self.holdNextChats {
                Self.holdNextChats = false
                data = try await withCheckedThrowingContinuation { Self.heldChats = $0 }
            } else { data = Self.chats }
        } else if path == "v1/contacts" && method == "POST" {
            precondition(body?.count == 1 && body?["username"] is String)
            Self.addedUsernames.append(body?["username"] as! String)
            if Self.failContactAdd { throw URLError(.notConnectedToInternet) }
            if Self.holdNextContactAdd {
                Self.holdNextContactAdd = false
                data = try await withCheckedThrowingContinuation { Self.heldContactAdd = $0 }
            } else { data = Self.addedContact }
        } else if path == "v1/contacts" {
            if Self.holdNextContacts {
                Self.holdNextContacts = false
                data = try await withCheckedThrowingContinuation { Self.heldContacts = $0 }
            } else { data = Self.contacts }
        } else if path == "v1/contacts/7/chat" {
            precondition(method == "POST" && body?.isEmpty == true)
            if Self.holdNextContactOpen {
                Self.holdNextContactOpen = false
                data = try await withCheckedThrowingContinuation { Self.heldContactOpen = $0 }
            } else { data = Self.contactChat }
        } else if path.hasSuffix("/messages") && method == "POST" {
            Self.sendRequestIDs.append(body?["request_id"] as? String ?? "")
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
        await store.refreshContacts()
        check(store.phase == .waiting && store.auth?.canActivate == true && !APIClient.paths.contains("v1/chats"), "unbound login is authenticated without requesting chats")
        check(!APIClient.paths.contains("v1/contacts"), "unbound login cannot fetch contacts")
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
        await store.refreshChats(); await store.refreshCurrentChat(); await store.refreshContacts(); store.open(chat)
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

        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("contact test login") { store.phase == .ready && !store.chats.isEmpty }
        APIClient.holdNextContacts = true
        let contactLoad = Task { await store.refreshContacts() }
        await eventually("held contact list") { APIClient.heldContacts != nil }
        let contactRequests = APIClient.paths.filter { $0 == "v1/contacts" }.count
        await store.refreshContacts()
        check(store.loadingContacts && APIClient.paths.filter { $0 == "v1/contacts" }.count == contactRequests, "contact refresh exposes loading and suppresses duplicates")
        APIClient.heldContacts?.resume(returning: APIClient.contacts); APIClient.heldContacts = nil
        await contactLoad.value
        check(store.contacts.first?.id == "7" && !store.loadingContacts, "real contact response populates friends list")
        let contact = store.contacts[0]
        await store.openContact(contact)
        await eventually("contact chat open") { store.chat?.id == "10" && !store.loadingMessages }
        check(store.chat?.title == "Contact test" && store.openingContactID == nil, "contact opens server-returned chat without sending a message")
        store.back()
        APIClient.holdNextContactOpen = true
        let abandonedContactOpen = Task { await store.openContact(contact) }
        await eventually("contact navigation request") { APIClient.heldContactOpen != nil }
        store.cancelContactOpening()
        APIClient.heldContactOpen?.resume(returning: APIClient.contactChat); APIClient.heldContactOpen = nil
        await abandonedContactOpen.value
        check(store.chat == nil && store.openingContactID == nil, "leaving friends ignores late chat navigation")
        APIClient.holdNextContacts = true
        let lateContacts = Task { await store.refreshContacts() }
        await eventually("background contact request") { APIClient.heldContacts != nil }
        store.foregroundChanged(false)
        APIClient.heldContacts?.resume(returning: APIClient.contacts); APIClient.heldContacts = nil
        await lateContacts.value
        check(store.contacts.isEmpty && !store.loadingContacts && store.contactsErrorMessage == nil, "background clears contacts and rejects late list")
        store.foregroundChanged(true)
        await eventually("contacts foreground auth") { store.phase == .ready }
        await store.refreshContacts()
        APIClient.account = "contacts-replacement"
        await store.refreshStatus()
        check(store.contacts.isEmpty, "account reassignment clears previous contacts")
        await store.refreshContacts()
        APIClient.holdNextContactOpen = true
        let lateContactOpen = Task { await store.openContact(contact) }
        await eventually("logout contact request") { APIClient.heldContactOpen != nil }
        await store.logout()
        APIClient.heldContactOpen?.resume(returning: APIClient.contactChat); APIClient.heldContactOpen = nil
        await lateContactOpen.value
        check(store.chat == nil && store.contacts.isEmpty && store.phase == .signedOut && store.openingContactID == nil,
              "logout rejects late contact navigation and clears friends")

        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("policy test login") { store.phase == .ready && !store.chats.isEmpty }
        await store.refreshContacts()
        store.open(chat)
        await eventually("policy message setup") { !store.loadingMessages && !store.messages.isEmpty }
        APIClient.holdNextMessages = true
        let priorMessages = Task { await store.refreshCurrentChat() }
        await eventually("scope pending messages") { APIClient.heldMessages != nil }
        APIClient.holdNextContacts = true
        let priorContacts = Task { await store.refreshContacts() }
        await eventually("scope pending contacts") { APIClient.heldContacts != nil }
        APIClient.holdNextSend = true
        let priorSend = Task { await store.send("scope-bound-text") }
        await eventually("scope pending send") { APIClient.heldSend != nil }
        let originalSendID = APIClient.sendRequestIDs.last
        APIClient.licenseKind = "timed"; APIClient.contentPolicy = "since_activation"; APIClient.contentScope = "timed-scope-1"
        store.foregroundChanged(true)
        await eventually("scope authorization change") { store.auth?.content_scope == "timed-scope-1" && store.phase == .ready }
        check(store.chat == nil && store.messages.isEmpty && store.contacts.isEmpty && !store.busy,
              "card and scope switch clears private content and active send operation")
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        APIClient.heldContacts?.resume(returning: APIClient.contacts); APIClient.heldContacts = nil
        APIClient.heldSend?.resume(returning: APIClient.sent); APIClient.heldSend = nil
        await priorMessages.value; await priorContacts.value
        let oldSendAccepted = await priorSend.value
        check(!oldSendAccepted && store.messages.isEmpty && store.contacts.isEmpty && store.errorMessage == nil,
              "old policy message contact and send responses cannot restore content")
        store.open(chat)
        await eventually("new scope conversation") { !store.loadingMessages && !store.messages.isEmpty }
        let newScopeSend = await store.send("scope-bound-text")
        check(newScopeSend && APIClient.sendRequestIDs.last != originalSendID, "scope switch clears pending send idempotency identity")
        store.back()
        await eventually("scope list settled") { !store.loadingChats }
        APIClient.holdNextChats = true
        let priorChats = Task { await store.refreshChats() }
        await eventually("scope pending list") { APIClient.heldChats != nil }
        APIClient.contentScope = "timed-scope-2"
        await store.refreshStatus()
        APIClient.heldChats?.resume(returning: APIClient.json(["chats":[["id":"10", "title":"stale old scope", "last_message":"old", "unread_count":0]]]))
        APIClient.heldChats = nil
        await priorChats.value
        check(store.chats.allSatisfy { $0.title != "stale old scope" } && store.auth?.content_scope == "timed-scope-2",
              "same-card scope rotation rejects previous list response")

        let invalidAddCount = APIClient.paths.count
        let invalidAdd = await store.addContact("bad/name")
        check(!invalidAdd && APIClient.paths.count == invalidAddCount, "invalid username never reaches contact API")
        let previousSends = APIClient.sendRequestIDs.count
        let added = await store.addContact(" @test_contact ")
        check(added && APIClient.addedUsernames.last == "test_contact" && !store.contacts.isEmpty && APIClient.sendRequestIDs.count == previousSends,
              "explicit username addition refreshes contacts without sending messages")
        APIClient.failContactAdd = true
        let failedAdd = await store.addContact("test_contact")
        check(!failedAdd && !store.addingContact && store.contactsErrorMessage != nil, "contact addition failure supports explicit retry")
        APIClient.failContactAdd = false
        APIClient.holdNextContactAdd = true
        let abandonedAdd = Task { await store.addContact("test_contact") }
        await eventually("cancel contact addition") { APIClient.heldContactAdd != nil }
        store.cancelContactAdding()
        let cancelledPathCount = APIClient.paths.filter { $0 == "v1/contacts" }.count
        APIClient.heldContactAdd?.resume(returning: APIClient.addedContact); APIClient.heldContactAdd = nil
        let cancelledAdd = await abandonedAdd.value
        check(!cancelledAdd && !store.addingContact && APIClient.paths.filter { $0 == "v1/contacts" }.count == cancelledPathCount,
              "leaving add sheet ignores late addition result and does not refresh")
        APIClient.holdNextContactAdd = true
        let priorScopeAdd = Task { await store.addContact("test_contact") }
        await eventually("scope contact addition") { APIClient.heldContactAdd != nil }
        APIClient.contentScope = "timed-scope-3"
        await store.refreshStatus()
        APIClient.heldContactAdd?.resume(returning: APIClient.addedContact); APIClient.heldContactAdd = nil
        let changedScopeAdd = await priorScopeAdd.value
        check(!changedScopeAdd && store.contacts.isEmpty && !store.addingContact && store.contactsErrorMessage == nil,
              "scope rotation discards late added-contact content")

        APIClient.holdNextContactAdd = true
        let backgroundAdd = Task { await store.addContact("test_contact") }
        await eventually("background contact addition") { APIClient.heldContactAdd != nil }
        store.foregroundChanged(false)
        APIClient.heldContactAdd?.resume(returning: APIClient.addedContact); APIClient.heldContactAdd = nil
        let backgroundAddAccepted = await backgroundAdd.value
        check(!backgroundAddAccepted && store.contacts.isEmpty && !store.addingContact && store.contactsErrorMessage == nil,
              "background clears addition state and rejects late contact result")
        store.foregroundChanged(true)
        await eventually("return from background addition") { store.phase == .ready }

        APIClient.contentPolicy = "telegram_full"
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.canChat == false && store.chats.isEmpty,
              "timed card with full-history policy fails closed")
        let deniedPolicyCount = APIClient.paths.count
        await store.refreshChats(); await store.refreshContacts()
        let deniedAdd = await store.addContact("test_contact")
        check(!deniedAdd && APIClient.paths.count == deniedPolicyCount, "invalid policy blocks all list and add requests")
        APIClient.includePolicy = false
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.hasContentContract == false && store.contacts.isEmpty,
              "legacy ready response cannot reopen content")
        APIClient.includePolicy = true; APIClient.contentPolicy = "since_activation"; APIClient.state = "policy_pending"
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.waitingTitle == "正在准备数据范围", "unprepared activation baseline remains waiting")
        APIClient.account = nil; APIClient.reservedAccount = "owned-account"; APIClient.state = "unassigned"
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.canActivate == true && store.auth?.hasReservedAccount == true && store.chats.isEmpty,
              "expired exclusive ownership permits renewal without content access")
        APIClient.licenseKind = "exclusive"; APIClient.contentPolicy = "telegram_full"; APIClient.contentScope = "renewed-exclusive"
        await store.activate("renewal-license")
        check(store.phase == .ready && store.auth?.licenseKind == .exclusive, "renewal establishes a newly verified content scope")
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
