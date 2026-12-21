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
    static var uploadParts = [Int]()
    static var paths: [String] = []
    static var state = "ready"
    static var mode = "telegram"
    static var account: String? = nil
    static var telegramHandle: String? = nil
    static var activationUsernames: [String] = []
    static var activationKeys: [String] = []
    static var usernameChecks: [String] = []
    static var usernameCheckStatus = "available"
    static var usernameCheckCanSubmit: Bool? = nil
    static var usernameCheckReplyUsername: String? = nil
    static var pendingUsername: String? = nil
    static var failActivationAfterBinding = false
    static var failUsernameAfterSetting = false
    static var reservedAccount: String? = nil
    static var includePolicy = true
    static var licenseKind = "exclusive"
    static var contentPolicy = "telegram_full"
    static var contentScope = "scope-initial"
    static var shortExpiry = false
    static var shortExpiryDeadline: Double?
    static var fixedExpiry: Double?
    static var sessionToken = "isolated-session"
    static var holdNextAuth = false
    static var heldAuth: CheckedContinuation<Data, Error>?
    static var heldAuthData: Data?
    static var holdNextRenewal = false
    static var heldRenewal: CheckedContinuation<Data, Error>?
    static var heldRenewalData: Data?
    static var failRenewal = false
    static var renewalFailureCode = "LICENSE_USED"
    static var renewalKeys: [String] = []
    static var renewalTokens: [String] = []
    static var renewReplyScope: String?
    static var chatPinned = false
    static var chatDeleted = false
    static var chatArchived = false
    static var otherChatUnread: Int?
    static var failChatAction = false
    static var holdNextChatAction = false
    static var heldChatAction: CheckedContinuation<Data, Error>?
    static var chatActions: [String] = []
    static var failChats = false
    static var messagePages: [Int: Data] = [:]
    static var historyIDs: [Int]?
    static var historyTexts: [Int: String] = [:]
    static var historyOverrides: [String: Data] = [:]
    static var stickerSources: [String] = []
    static var channelCanSend = false
    static var channelSendForbidden = false
    static var holdNextChats = false
    static var heldChats: CheckedContinuation<Data, Error>?
    static var holdNextMessages = false
    static var heldMessages: CheckedContinuation<Data, Error>?
    static var holdNextWatch = false
    static var heldWatch: CheckedContinuation<Data, Error>?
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
    static var memberAdds: [String] = []
    static var mismatchMemberAdd = false
    static var removedContactIDs: [String] = []
    static var blockedContactChanges: [(String, Bool)] = []
    static var holdNextContactMutation = false
    static var heldContactMutation: CheckedContinuation<Data, Error>?
    static var sendRequestIDs: [String] = []
    static let stickerID = String(repeating: "s", count: 32)
    static var stickerPosts: [String] = []
    static var searchRequests: [[String: String]] = []
    static var searchOverride: Data?
    static var contextOverride: Data?
    static var holdNextSearch = false
    static var heldSearch: CheckedContinuation<Data, Error>?
    static var heldSearchData: Data?
    static var holdNextContext = false
    static var heldContext: CheckedContinuation<Data, Error>?
    static var expectedAddedIDs: [String] = []
    static func searchData(_ query: String, cursor: String? = nil) -> Data {
        let person: [String: Any] = ["id":"7", "display_name":"Contact " + query, "username":"test_contact"]
        let chat: [String: Any] = ["id":"10", "title":"Search " + query, "last_message":"Found", "unread_count":0]
        var result: [String: Any] = ["contacts":[person], "chats":[chat],
            "messages":[["chat":chat,"message":["id":cursor == nil ? "101" : "102", "chat_id":"10", "text":query, "outgoing":false, "date":1]]],
            "has_more":cursor == nil, "next_cursor":cursor == nil ? "page-2" : NSNull(), "partial":false, "public_user":NSNull()]
        if cursor != nil { result["contacts"] = [person,["id":"8","display_name":"Second contact","username":"second_contact"]] }
        if query == "@new_friend" { result["public_user"] = ["id":"9", "display_name":"New friend", "username":"new_friend"] }
        return json(result)
    }
    static var context: Data { json(["chat":["id":"10","title":"Context","last_message":"","unread_count":0],
        "messages":[["id":"100","chat_id":"10","text":"Before","outgoing":true,"date":0],
                    ["id":"101","chat_id":"10","text":"Target","outgoing":false,"date":1]],"message_id":"101"]) }
    static var addedContact: Data { json(["contact":["id":"7", "display_name":"Contact test", "username":"test_contact"]]) }
    static var contacts: Data { json(["contacts":[["id":"7", "display_name":"Contact test", "username":"test_contact"]]]) }
    static var contactChat: Data { json(["chat":["id":"10", "title":"Contact test", "last_message":"", "unread_count":0]]) }
    static func configured() throws -> APIClient { APIClient() }
    func cancel() {}
    func sameOriginInstallURL(_ raw: String) -> URL? { nil }
    static func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }
    static var messages: Data { json(["messages":[["id":"101", "chat_id":"10", "text":"Isolated test message",
        "outgoing":false, "date":1, "bot_keyboard":["kind":"inline", "rows":[[["text":"确定", "kind":"callback", "row":0, "column":2]]]]]],
        "has_more":false]) }
    static func page(_ ids: [Int]) -> Data {
        json(["messages":ids.map { number -> [String: Any] in
            ["id":String(number), "chat_id":"10", "text":"Message \(number)",
             "outgoing":false, "date":Double(number)]
        }, "has_more":false])
    }
    static func historyPage(before: Int?, limit: Int) -> Data {
        let candidates = (historyIDs ?? []).filter { id in before.map { id < $0 } ?? true }
        let selected = Array(candidates.suffix(limit))
        return json(["messages": selected.map { number -> [String: Any] in
            ["id": String(number), "chat_id": "10",
             "text": historyTexts[number] ?? "Message \(number)",
             "outgoing": false, "date": Double(number)]
        }, "has_more": candidates.count > selected.count])
    }
    static var chats: Data {
        var rows: [[String: Any]] = [["id":"10", "title":"Isolated conversation",
                                    "last_message":chatDeleted ? "" : "Test",
                                    "unread_count":1, "is_pinned":chatPinned,
                                    "is_archived":chatArchived]]
        if let unread = otherChatUnread {
            rows.append(["id":"11", "title":"Another conversation", "last_message":"New message",
                         "unread_count":unread])
        }
        return json(["chats":rows])
    }
    static var sent: Data { json(["id":"102", "chat_id":"10", "text":"Test send", "outgoing":true, "date":2, "status":"sent"]) }
    static var authData: Data {
        let now = Date().timeIntervalSince1970
        if shortExpiry && shortExpiryDeadline == nil { shortExpiryDeadline = now + 0.1 }
        let expiry: Any = account == nil ? NSNull() : fixedExpiry ?? (shortExpiry ? shortExpiryDeadline! : now + 3600)
        var value: [String: Any] = ["token":sessionToken, "state":state, "mode":mode, "server_time":now, "expires_at":expiry,
                     "user":["id":"isolated-user", "username":"tester", "account_id":account.map { $0 as Any } ?? NSNull(), "license_expires_at":expiry,
                             "reserved_account_id":reservedAccount.map { $0 as Any } ?? NSNull()]]
        if includePolicy {
            let active = account != nil && state == "ready"
            value["license_kind"] = active ? licenseKind as Any : NSNull()
            value["content_policy"] = active ? contentPolicy as Any : NSNull()
            value["content_scope"] = active ? contentScope as Any : NSNull()
        }
        if let handle = telegramHandle, account != nil { value["telegram_username"] = handle }
        if let pending = pendingUsername, state == "username_required" { value["suggested_username"] = pending }
        return json(value)
    }
    func request<T: Decodable>(_ path: String, method: String = "GET", body: [String: Any]? = nil, token: String? = nil) async throws -> T {
        Self.paths.append(path)
        let data: Data
        if path == "v1/auth" && Self.holdNextAuth {
            Self.holdNextAuth = false; Self.heldAuthData = Self.authData
            data = try await withCheckedThrowingContinuation { Self.heldAuth = $0 }
        } else if path == "v1/users/login" || path == "v1/auth" {
            data = Self.authData
        } else if path == "v1/licenses/activate" {
            precondition(method == "POST" && body?.count == 1 && body?["key"] is String)
            let key = body!["key"] as! String
            Self.activationKeys.append(key)
            if key == "no-free-account" {
                throw APIError(status: 409, message: "unavailable", code: "NO_ACCOUNT_AVAILABLE")
            }
            Self.account = Self.reservedAccount ?? "test-account"; Self.state = "username_required"
            Self.pendingUsername = nil
            if Self.failActivationAfterBinding {
                Self.failActivationAfterBinding = false
                throw URLError(.networkConnectionLost)
            }
            data = Self.authData
        } else if path == "v1/licenses/username/check" {
            precondition(method == "POST" && body?.count == 1 && body?["telegram_username"] is String)
            let requested = body!["telegram_username"] as! String
            Self.usernameChecks.append(requested)
            data = Self.json(["username":Self.usernameCheckReplyUsername ?? requested,
                              "status":Self.usernameCheckStatus,
                              "can_submit":Self.usernameCheckCanSubmit ?? (Self.usernameCheckStatus == "available")])
        } else if path == "v1/licenses/username" {
            precondition(method == "POST" && body?.count == 1 && body?["telegram_username"] is String)
            Self.activationUsernames.append(body!["telegram_username"] as! String)
            Self.state = "ready"
            Self.telegramHandle = body?["telegram_username"] as? String
            Self.pendingUsername = nil
            if Self.failUsernameAfterSetting {
                Self.failUsernameAfterSetting = false
                throw URLError(.networkConnectionLost)
            }
            data = Self.authData
        } else if path == "v1/uploads/chunk" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10")
            let offset = body!["offset"] as! Int
            let size = Data(base64Encoded: body!["data"] as! String)!.count
            Self.uploadParts.append(size)
            data = Self.json(["ok":true, "next_offset":offset+size])
        } else if path == "v1/uploads/send" {
            precondition(body?["caption"] as? String == "附件" && body?["chat_id"] as? String == "10")
            data = Self.json(["id":"111","chat_id":"10","text":"附件","outgoing":true,"date":5,"status":"sent"])
        } else if path == "v1/bots/commands" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10")
            data = Self.json(["commands":[["command":"/start", "description":"开始"]]])
        } else if path == "v1/bots/callback" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10"
                         && body?["message_id"] as? String == "101"
                         && body?["row"] as? Int == 0 && body?["column"] as? Int == 2
                         && UUID(uuidString: body?["request_id"] as? String ?? "") != nil)
            data = Self.json(["ok":true, "text":"已确认", "show_alert":true, "url":NSNull()])
        } else if path == "v1/bots/inline/query" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10"
                         && body?["bot_username"] as? String == "samplebot"
                         && body?["query"] as? String == "hello")
            data = Self.json(["results":[["token":String(repeating:"A", count:32),
                "kind":"article", "title":"结果", "description":"内联消息"]], "next_offset":""])
        } else if path == "v1/bots/inline/send" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10"
                         && body?["token"] as? String == String(repeating:"A", count:32)
                         && UUID(uuidString: body?["request_id"] as? String ?? "") != nil)
            data = Self.json(["id":"206", "chat_id":"10", "text":"内联消息", "outgoing":true,
                              "date":7, "status":"sent"])
        } else if path == "v1/instant-view" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10"
                         && body?["message_id"] as? String == "101" && body?.count == 2)
            data = Self.json(["url":"https://example.com/article", "title":"文章",
                "blocks":[["kind":"paragraph", "text":"纯文本段落"]],
                "truncated":false, "is_full":true])
        } else if path == "v1/chats/members/page" || path == "v1/chats/admin/banned" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-500"
                         && body?["limit"] as? Int == 40)
            data = Self.json(["members":[["id":"7", "display_name":"群成员", "username":"member",
                "role":path.hasSuffix("banned") ? "banned" : "member"]],
                "next_offset":NSNull(), "has_more":false])
        } else if path == "v1/chats/admin/capabilities" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-500")
            data = Self.json(["can_moderate":true, "actions":["mute","unmute","ban","unban"]])
        } else if path == "v1/chats/admin/member-status" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-500"
                         && body?["user_id"] as? String == "7"
                         && body?["action"] as? String == "mute"
                         && body?["expected_role"] as? String == "member"
                         && body?["confirm"] as? Bool == true)
            data = Self.json(["ok":true, "role":"restricted"])
        } else if path == "v1/folders" {
            precondition(method == "POST" && body?.isEmpty == true)
            data = Self.json(["folders":[["id":5,"name":"常用","icon":"Custom",
                "is_shareable":false]], "main_position":0, "tags_enabled":true])
        } else if path == "v1/folders/chats" {
            precondition(method == "POST" && body?["folder_id"] as? Int == 5)
            data = Self.json(["folder_id":5, "chats":[["id":"10", "title":"会话",
                "last_message":"", "unread_count":0]], "loading":false])
        } else if path == "v1/folders/create" {
            precondition(method == "POST" && body?["name"] as? String == "新文件夹"
                         && body?["included_chat_ids"] as? [String] == ["10"]
                         && body?["include_groups"] as? Bool == true
                         && body?["icon"] as? String == "Custom")
            data = Self.json(["ok":true, "folder_id":6, "pending_refresh":true])
        } else if path == "v1/chats/media" {
            precondition(method == "POST" && body?["chat_id"] as? String == "10"
                         && body?["kind"] as? String == "visual")
            data = Self.json(["messages":[["id":"250", "chat_id":"10", "text":"",
                "outgoing":false, "date":5, "media":["kind":"photo", "title":"照片"]]],
                "has_more":true, "next_before":"249"])
        } else if path == "v1/actions" {
            precondition(method == "POST" && body?["request_id"] is String)
            switch body?["action"] as? String {
            case "react":
                precondition(body?["chat_id"] as? String == "10" && body?["message_id"] as? String == "101")
                data = Self.json(["ok":true])
            case "vote":
                precondition(body?["chat_id"] as? String == "10" && body?["message_id"] as? String == "101"
                             && body?["option_ids"] as? [Int] == [0])
                data = Self.json(["ok":true])
            case "create_poll":
                precondition(body?["chat_id"] as? String == "-500" && body?["question"] as? String == "选哪一个？"
                             && body?["options"] as? [String] == ["一", "二"]
                             && body?["anonymous"] as? Bool == true && body?["multiple"] as? Bool == false)
                data = Self.json(["ok":true, "pending":false, "message_id":"200"])
            case "create_quiz":
                precondition(body?["chat_id"] as? String == "-500" && body?["question"] as? String == "哪项正确？"
                             && body?["options"] as? [String] == ["甲", "乙"]
                             && body?["correct_option_ids"] as? [Int] == [1]
                             && body?["explanation"] as? String == "乙正确")
                data = Self.json(["ok":true, "pending":false, "message_id":"205"])
            case "close_poll":
                precondition(body?["chat_id"] as? String == "10" && body?["message_id"] as? String == "101")
                data = Self.json(["ok":true])
            case "send_contact":
                precondition(body?["chat_id"] as? String == "10" && body?["first_name"] as? String == "小明"
                             && body?["last_name"] as? String == "林"
                             && body?["phone_number"] as? String == "+8613800138000")
                data = Self.json(["ok":true, "pending":false, "message_id":"201"])
            case "send_location":
                precondition(body?["chat_id"] as? String == "10"
                             && body?["latitude"] as? Double == 31.2304
                             && body?["longitude"] as? Double == 121.4737)
                data = Self.json(["ok":true, "pending":false, "message_id":"202"])
            case "translate":
                precondition(body?["chat_id"] as? String == "10" && body?["message_id"] as? String == "101"
                             && body?["to_language_code"] as? String == "zh")
                data = Self.json(["ok":true, "text":"译文", "language":"zh"])
            default: fatalError("Unexpected message action")
            }
        } else if path == "v1/profile" {
            precondition(method == "POST")
            data = Self.json(["user":["id":"7","display_name":"林晓","username":"lin_xiao", "blocked":false],"bio":"简介","avatar":"AQID"])
        } else if path == "v1/media" {
            precondition(method == "POST" && body?["message_id"] as? String == "103")
            data = Self.json(["offset":0, "size":3, "token":body?["variant"] as? String == "file" ? "swapped" : String(repeating:"p", count:32), "data":"AQID"])
        } else if path == "v1/chats/info" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-10020")
            data = Self.json(["chat":["id":"-10020", "title":"Channel", "last_message":"",
                                      "unread_count":0, "is_channel":true, "can_send":Self.channelCanSend],
                              "title":"Channel", "is_channel":true, "is_group":false,
                              "is_member":true, "can_send":Self.channelCanSend, "can_join":false])
        } else if path == "v1/chats/topics" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-500"
                         && body?["limit"] as? Int == 30)
            data = Self.json(["topics":[["id":42, "name":"开发", "is_general":false,
                                          "is_closed":false, "unread_count":1,
                                          "last_message":"话题消息"]], "next_offset":NSNull()])
        } else if path == "v1/chats/topics/messages" {
            precondition(method == "POST" && body?["chat_id"] as? String == "-500"
                         && body?["topic_id"] as? Int == 42 && body?["limit"] as? Int == 30)
            data = Self.json(["messages":[["id":"203", "chat_id":"-500", "topic_id":42,
                                            "text":"话题消息", "outgoing":false, "date":5]],
                              "has_more":false])
        } else if path == "v1/links/resolve" {
            precondition(method == "POST" && body?["url"] as? String == "https://t.me/club")
            data = Self.json(["chat":["id":"-500","title":"Club","last_message":"","unread_count":0,"is_group":true,"can_send":true]])
        } else if path == "v1/links/join" {
            precondition(method == "POST" && body?["url"] as? String == "https://t.me/club"
                         && body?["expected_title"] as? String == "Club"
                         && body?["expected_chat_id"] as? String == "-500"
                         && body?["confirm"] as? Bool == true)
            data = Self.json(["chat":["id":"-500","title":"Club","last_message":"","unread_count":0,"is_group":true]])
        } else if path == "v1/chats/members" {
            precondition(method == "POST" && body?["query"] as? String == "lin")
            data = Self.json(["members":[["id":"7","display_name":"林晓","username":"lin","status":"在线","online":true]]])
        } else if path == "v1/avatar" {
            precondition(method == "POST" && body?["user_id"] as? String == "7")
            data = Self.json(["avatar":"BAUG"])
        } else if path == "v1/stickers" {
            precondition(method == "POST" && [nil, "installed", "recent", "favorite"]
                .contains(body?["source"] as? String))
            data = Self.json(["sources": Self.stickerSources,
                              "stickers":[["id":Self.stickerID,"emoji":"🙂"],["id":"bad","emoji":"🙂"]]])
        } else if path == "v1/stickers/image" {
            precondition(method == "POST" && body?["id"] as? String == Self.stickerID)
            data = Self.json(["image":"AQID"])
        } else if path == "v1/licenses/renew" {
            precondition(method == "POST" && body?.count == 1 && body?["key"] is String)
            Self.renewalKeys.append(body?["key"] as! String); Self.renewalTokens.append(token ?? "")
            if Self.failRenewal { throw APIError(status: 400, message: "续期卡密或当前授权不可用。", code: Self.renewalFailureCode) }
            Self.fixedExpiry = (Self.fixedExpiry ?? Date().timeIntervalSince1970 + 3600) + 600
            var reply = try JSONSerialization.jsonObject(with: Self.authData) as! [String: Any]
            reply.removeValue(forKey: "token")
            if let scope = Self.renewReplyScope { reply["content_scope"] = scope }
            let renewal = Self.json(reply)
            if Self.holdNextRenewal {
                Self.holdNextRenewal = false; Self.heldRenewalData = renewal
                data = try await withCheckedThrowingContinuation { Self.heldRenewal = $0 }
            } else { data = renewal }
        } else if path == "v1/chats/10/pin" || path == "v1/chats/10/delete"
                    || path == "v1/chats/10/archive" {
            precondition(method == "POST" && body?.count == 1)
            Self.chatActions.append(path)
            if Self.failChatAction { throw APIError(status: 409, message: "无法确认这些消息归属于当前用户。") }
            if path.hasSuffix("/pin") { precondition(body?["pinned"] is Bool); Self.chatPinned = body?["pinned"] as! Bool }
            else if path.hasSuffix("/archive") {
                precondition(body?["archived"] is Bool)
                Self.chatArchived = body?["archived"] as! Bool
            }
            else { precondition(body?["confirm"] as? Bool == true); Self.chatDeleted = true }
            if Self.holdNextChatAction {
                Self.holdNextChatAction = false
                data = try await withCheckedThrowingContinuation { Self.heldChatAction = $0 }
            } else { data = Self.json(["ok":true]) }
        } else if path == "v1/chats" {
            if Self.failChats { throw URLError(.notConnectedToInternet) }
            if Self.holdNextChats {
                Self.holdNextChats = false
                data = try await withCheckedThrowingContinuation { Self.heldChats = $0 }
            } else { data = Self.chats }
        } else if path == "v1/search" {
            precondition(method == "POST" && body?["query"] is String && (1...2).contains(body?.count ?? 0))
            let query = body?["query"] as! String, cursor = body?["cursor"] as? String
            Self.searchRequests.append(["query":query,"cursor":cursor ?? ""])
            let reply = Self.searchOverride ?? Self.searchData(query, cursor: cursor)
            if Self.holdNextSearch {
                Self.holdNextSearch = false; Self.heldSearchData = reply
                data = try await withCheckedThrowingContinuation { Self.heldSearch = $0 }
            } else { data = reply }
        } else if path == "v1/search/context" {
            precondition(method == "POST" && body?.count == 2 && body?["chat_id"] as? String == "10" && body?["message_id"] as? String == "101")
            if Self.holdNextContext {
                Self.holdNextContext = false
                data = try await withCheckedThrowingContinuation { Self.heldContext = $0 }
            } else { data = Self.contextOverride ?? Self.context }
        } else if path == "v1/contacts/member" {
            precondition(method == "POST" && body?.count == 2
                         && body?["chat_id"] as? String == "-500"
                         && body?["user_id"] as? String == "7")
            Self.memberAdds.append("7")
            data = Self.json(["contact":["id":Self.mismatchMemberAdd ? "8" : "7",
                                         "display_name":"群成员", "username":NSNull()]])
        } else if path == "v1/contacts" && method == "POST" {
            precondition((1...2).contains(body?.count ?? 0) && body?["username"] is String)
            Self.addedUsernames.append(body?["username"] as! String)
            if let expected = body?["expected_user_id"] as? String { Self.expectedAddedIDs.append(expected) }
            if Self.failContactAdd { throw URLError(.notConnectedToInternet) }
            if Self.holdNextContactAdd {
                Self.holdNextContactAdd = false
                data = try await withCheckedThrowingContinuation { Self.heldContactAdd = $0 }
            } else if let expected = body?["expected_user_id"] as? String {
                data = Self.json(["contact":["id":expected,"display_name":"New friend","username":"new_friend"]])
            } else { data = Self.addedContact }
        } else if path == "v1/contacts" {
            if Self.holdNextContacts {
                Self.holdNextContacts = false
                data = try await withCheckedThrowingContinuation { Self.heldContacts = $0 }
            } else { data = Self.contacts }
        } else if path == "v1/contacts/blocked?offset=0&limit=50" {
            precondition(method == "GET")
            data = Self.json(["contacts":[["id":"7", "display_name":"Blocked person",
                                           "username":"blocked_person", "blocked":true]],
                              "next_offset":NSNull()])
        } else if path == "v1/contacts/7/remove" {
            precondition(method == "POST" && body?.isEmpty == true)
            Self.removedContactIDs.append("7")
            if Self.holdNextContactMutation {
                Self.holdNextContactMutation = false
                data = try await withCheckedThrowingContinuation { Self.heldContactMutation = $0 }
            } else { data = Self.json(["ok":true]) }
        } else if path == "v1/contacts/7/block" {
            precondition(method == "POST" && body?.count == 1 && body?["blocked"] is Bool)
            Self.blockedContactChanges.append(("7", body?["blocked"] as! Bool))
            data = Self.json(["ok":true])
        } else if ["v1/contacts/7/chat", "v1/contacts/8/chat", "v1/contacts/9/chat"].contains(path) {
            precondition(method == "POST" && body?.isEmpty == true)
            if Self.holdNextContactOpen {
                Self.holdNextContactOpen = false
                data = try await withCheckedThrowingContinuation { Self.heldContactOpen = $0 }
            } else { data = Self.contactChat }
        } else if path == "v1/chats/-10020/messages" && method == "POST" {
            precondition(Self.channelSendForbidden)
            throw APIError(status:403, message:"No posting permission", code:"READ_ONLY_CHANNEL")
        } else if path == "v1/chats/-500/messages" && method == "POST" {
            precondition(body?["topic_id"] as? Int == 42 && body?["text"] as? String == "主题回复"
                         && body?["request_id"] is String)
            data = Self.json(["id":"204", "chat_id":"-500", "topic_id":42,
                              "text":"主题回复", "outgoing":true, "date":6, "status":"sent"])
        } else if path.hasSuffix("/messages") && method == "POST" {
            Self.sendRequestIDs.append(body?["request_id"] as? String ?? "")
            if let sticker = body?["sticker_id"] as? String {
                precondition(body?.count == 2 && body?["text"] == nil)
                Self.stickerPosts.append(sticker)
            }
            if Self.holdNextSend {
                Self.holdNextSend = false
                data = try await withCheckedThrowingContinuation { Self.heldSend = $0 }
            } else { data = Self.sent }
        } else if path.contains("/messages/watch") {
            if Self.holdNextWatch {
                Self.holdNextWatch = false
                data = try await withCheckedThrowingContinuation { Self.heldWatch = $0 }
            } else {
                // Ordinary lifecycle tests keep using the existing foreground
                // refresh. Cancellation of this wait ends with the chat scope.
                try await Task.sleep(nanoseconds: 30_000_000_000)
                throw CancellationError()
            }
        } else if path.contains("/messages?") {
            let query = URLComponents(string: "https://isolated.invalid/" + path)?.queryItems ?? []
            let limit = Int(query.first(where: { $0.name == "limit" })?.value ?? "") ?? 50
            let before = Int(query.first(where: { $0.name == "before" })?.value ?? "")
            let page = path.hasPrefix("v1/chats/-10020/") || path.hasPrefix("v1/chats/-500/")
                ? Self.json(["messages":[], "has_more":false])
                : (Self.historyOverrides[path] ?? (Self.historyIDs == nil
                    ? Self.messagePages[limit] ?? Self.messages
                    : Self.historyPage(before: before, limit: limit)))
            if Self.holdNextMessages {
                Self.holdNextMessages = false
                data = try await withCheckedThrowingContinuation { Self.heldMessages = $0 }
            } else { data = page }
        } else { data = Self.json(["ok":true]) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

@main struct SessionChecks {
    @MainActor static func eventually(_ label: String, attempts: Int = 300, _ condition: () -> Bool) async {
        for _ in 0..<attempts {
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
        let channelPreview = try! JSONDecoder().decode(Chat.self, from: APIClient.json([
            "id":"-10020", "title":"Channel", "last_message":"", "unread_count":0,
            "is_channel":true, "can_send":false
        ]))
        let channelWithRights = try! JSONDecoder().decode(Chat.self, from: APIClient.json([
            "id":"-10020", "title":"Channel", "last_message":"", "unread_count":0,
            "is_channel":true, "can_send":true
        ]))
        check(!channelPreview.canCompose && channelWithRights.canCompose,
              "channel composer stays closed until verified posting permission")
        let store = SessionStore()
        APIClient.state = "unassigned"
        store.foregroundChanged(true)
        await store.login(username: "tester", password: "isolated-password", register: false)
        await store.refreshContacts()
        check(store.phase == .waiting && store.auth?.canActivate == true && !APIClient.paths.contains("v1/chats"), "unbound login is authenticated without requesting chats")
        check(!APIClient.paths.contains("v1/contacts"), "unbound login cannot fetch contacts")
        let noAccount = await store.activate("no-free-account")
        check(noAccount?.contains("暂无可用的已授权账号") == true && store.errorMessage == nil &&
              store.contactsErrorMessage == nil && store.auth?.canActivate == true,
              "account availability failure is returned to settings before username input")
        check(APIClient.activationUsernames.isEmpty, "no account does not submit a Telegram username or consume a card")
        let blocked = try? await store.profile(.contact("7"))
        check(blocked == nil && !APIClient.paths.contains("v1/profile"), "profile is not requested before activation")
        APIClient.failActivationAfterBinding = true
        let recoveredActivation = await store.activate("isolated-license")
        check(recoveredActivation == nil && APIClient.paths.last == "v1/auth",
              "lost activation response recovers committed card from authoritative status")
        check(APIClient.activationKeys.last == "isolated-license" && store.auth?.needsTelegramUsername == true &&
              store.auth?.licenseExpiry != nil && store.chats.isEmpty,
              "available account is assigned and timed before the username prompt, while content stays closed")
        let blockedPendingCount = APIClient.paths.count
        await store.refreshChats(); await store.refreshContacts()
        let blockedPendingProfile = try? await store.profile(.contact("7"))
        check(blockedPendingProfile == nil && APIClient.paths.count == blockedPendingCount,
              "username-required account cannot load chats, contacts or profiles")
        let beforeInvalidCheck = APIClient.usernameChecks.count
        check(await store.checkTelegramUsername("a") == .unavailable("用户名需 5–32 位，以字母开头，只能包含字母、数字和下划线") &&
              APIClient.usernameChecks.count == beforeInvalidCheck,
              "invalid username is rejected locally without an upstream check")
        check(await store.checkTelegramUsername("@fresh_name") == .available &&
              APIClient.usernameChecks.last == "fresh_name",
              "pending account checks the normalized public username without setting it")
        APIClient.usernameCheckStatus = "occupied"
        check(await store.checkTelegramUsername("fresh_name") == .unavailable("用户名不可用") &&
              APIClient.activationUsernames.isEmpty,
              "occupied username cannot be submitted and preview does not mutate Telegram")
        APIClient.usernameCheckStatus = "unknown"
        check(await store.checkTelegramUsername("fresh_name") == .unknown("暂时无法确认用户名，请稍后重试"),
              "uncertain Telegram result is not reported as available")
        APIClient.usernameCheckStatus = "available"; APIClient.usernameCheckCanSubmit = false
        check(await store.checkTelegramUsername("fresh_name") == .unknown("暂时无法确认用户名"),
              "server refusal overrides an available preview status")
        APIClient.usernameCheckCanSubmit = nil; APIClient.usernameCheckReplyUsername = "other_name"
        check(await store.checkTelegramUsername("fresh_name") == .unknown(""),
              "username preview rejects a response for a different input")
        APIClient.usernameCheckReplyUsername = nil
        APIClient.pendingUsername = "bridgegram_user"
        await store.refreshStatus()
        check(store.auth?.suggested_username == "bridgegram_user" && store.auth?.waitingTitle == "设置用户名",
              "foreground status restores the pending username setup")
        let beforePendingCheck = APIClient.usernameChecks.count
        check(await store.checkTelegramUsername("bridgegram_user") == .unknown("请刷新账号状态后重试") &&
              APIClient.usernameChecks.count == beforePendingCheck,
              "uncertain prior save does not start a new username preview")
        let pendingAgain: AuthReply = try! JSONDecoder().decode(AuthReply.self, from: APIClient.authData)
        check(pendingAgain.needsTelegramUsername && !pendingAgain.canChat,
              "login and foreground status can recover the username-required step")
        let beforeInvalid = APIClient.activationUsernames.count
        let invalidHandle = await store.setTelegramUsername("a")
        check(invalidHandle != nil && APIClient.activationUsernames.count == beforeInvalid && store.auth?.needsTelegramUsername == true,
              "invalid Telegram handle is rejected while the assigned account remains blocked")
        let wrongPending = await store.setTelegramUsername("@another_name")
        check(wrongPending?.contains("bridgegram_user") == true && APIClient.activationUsernames.count == beforeInvalid,
              "uncertain Telegram username must be retried with the original name")
        APIClient.failUsernameAfterSetting = true
        let beforeUsernameRecovery = APIClient.paths.count
        let recoveredUsername = await store.setTelegramUsername("@bridgegram_user")
        check(recoveredUsername == nil && APIClient.paths.dropFirst(beforeUsernameRecovery).contains("v1/auth"),
              "lost username response reconciles ready state before asking for another retry")
        check(APIClient.activationUsernames.last == "bridgegram_user" && store.auth?.telegram_username == "bridgegram_user",
              "activation sets and displays the validated Telegram handle")
        check(store.auth?.expires_at != nil && store.auth?.user?.license_expires_at != nil, "binding exposes expiry and opens real service")
        await eventually("initial list") { store.chats.count == 1 && !store.loadingChats }
        check(store.phase == .ready && store.auth?.canChat == true, "real ready state loads conversations")
        let photo = try? await store.avatar(.contact("7"))
        check(photo == Data([4,5,6]), "avatar decodes only inside active content scope")
        let person = try? await store.profile(.contact("7"))
        check(person?.bio == "简介" && store.chat == nil, "viewing a profile does not open a chat")
        let wrongPerson = try? await store.profile(.username("lin_xiao", "9"))
        check(wrongPerson == nil, "profile rejects a different public user")
        APIClient.stickerSources = ["installed", "favorite", "unexpected"]
        let stickers = try! await store.loadStickers()
        check(stickers.count == 1 && stickers[0].id == APIClient.stickerID, "sticker picker excludes invalid sticker IDs")
        check(store.availableStickerSources == Set(["public", "installed", "favorite"]),
              "sticker sources come only from the current server contract")
        let installedStickers = try! await store.loadStickers(source: "installed")
        check(installedStickers.count == 1, "installed stickers use the selected source")
        let bitmap = try? await store.stickerImage(stickers[0].id)
        check(bitmap == Data([1,2,3]), "sticker image uses authorized transport")
        let custom = try? await store.customEmojiArtwork(stickers[0].id)
        check(custom?.data == Data([1,2,3]) && custom?.animated == false,
              "custom emoji artwork uses the authorized short-lived image reference")
        let customEntity = try! JSONDecoder().decode(RichEntity.self, from: APIClient.json([
            "offset":0, "length":2, "type":"custom_emoji", "sticker_id":APIClient.stickerID]))
        check(customEntity.sticker_id == APIClient.stickerID,
              "custom emoji entity keeps its scoped image token and UTF-16 position")
        let chat = store.chats[0]

        let pic = Message(id:"103",chat_id:"10",text:"",outgoing:false,date:1,status:"sent",
                          media:MessageMedia(kind:"photo",preview:String(repeating:"p",count:32),file:String(repeating:"f",count:32)))
        let data = try? await store.loadMedia(pic, variant:"preview")
        check(data == Data([1,2,3]), "media preview can be decoded in an active scope")
        let invalidFile = try? await store.loadMedia(pic, variant:"file")
        check(invalidFile == nil, "media download rejects swapped references")
        let dest = try! await store.resolveLink("https://t.me/club")
        check(dest.chat?.isGroup == true && store.chat == nil, "resolving a group does not join it or move the conversation")
        let joined = try! await store.joinCommunity(title:"Club",url:"https://t.me/club",expectedChatID:"-500")
        check(joined.chat?.id == "-500" && store.chat == nil,
              "public group confirmation submits the verified chat identity without navigating early")
        let unsafeJoin = try? await store.joinCommunity(title:"Club",url:"https://t.me/club",expectedChatID:"other")
        check(unsafeJoin == nil, "invalid public group identity is rejected before transport")
        if store.auth?.licenseKind == .exclusive {
            let list = try! await store.groupMembers("-500",query:"lin")
            check(list.first?.online == true && list.first?.status == "在线", "group members include permitted presence")
        } else {
            let list = try? await store.groupMembers("-500",query:"lin")
            check(list == nil, "timed membership lookup is rejected")
        }
        APIClient.holdNextMessages = true
        store.open(chat)
        await eventually("pending initial messages") { APIClient.heldMessages != nil }
        check(store.loadingMessages && store.messages.isEmpty, "initial messages expose loading state")
        let requestCount = APIClient.paths.count
        await store.refreshCurrentChat()
        check(APIClient.paths.count == requestCount, "overlapping refresh does not duplicate request")
        APIClient.heldMessages?.resume(returning: APIClient.messages); APIClient.heldMessages = nil
        await eventually("initial message completion") { !store.loadingMessages && store.messages.count == 1 }
        APIClient.otherChatUnread = 2
        await eventually("another conversation refreshes while a chat is open", attempts: 1200) {
            store.chat?.id == "10" && store.chats.contains(where: { $0.id == "11" && $0.unread_count == 2 })
        }
        check(store.chat?.id == "10" && store.chats.contains(where: { $0.id == "11" && $0.unread_count == 2 }),
              "foreground polling refreshes another chat without leaving the open conversation")
        APIClient.otherChatUnread = nil
        await eventually("background list refresh settles") { !store.loadingChats }
        await store.refreshChats(clearError: false)
        check(!store.chats.contains(where: { $0.id == "11" }),
              "restoring the list removes the isolated other-chat test row")
        let rejectedSticker = await store.sendSticker(chatID: "11", sticker: stickers[0])
        check(!rejectedSticker && APIClient.stickerPosts.isEmpty, "sticker from another chat is not sent")
        let acceptedSticker = await store.sendSticker(chatID: "10", sticker: stickers[0])
        check(acceptedSticker && APIClient.stickerPosts == [APIClient.stickerID], "sticker submission uses a separate request field")
        check(store.messages[0].id == "101", "messages populate after successful load")

        APIClient.holdNextWatch = true
        store.open(chat)
        await eventually("scoped watch starts") {
            APIClient.heldWatch != nil && !store.loadingMessages && store.messages.first?.id == "101"
        }
        let watchFingerprint = String(repeating: "a", count: 64)
        APIClient.holdNextWatch = true
        APIClient.heldWatch?.resume(returning: APIClient.json([
            "changed": true, "fingerprint": watchFingerprint,
            "messages": [
                ["id":"101", "chat_id":"10", "text":"Edited by watch", "outgoing":false, "date":1],
                ["id":"102", "chat_id":"10", "text":"New by watch", "outgoing":false, "date":2]
            ], "has_more": false
        ]))
        APIClient.heldWatch = nil
        await eventually("watch applies scoped change and waits again") {
            store.messages.last?.id == "102" && APIClient.heldWatch != nil
        }
        check(store.messages.first?.text == "Edited by watch" &&
              APIClient.paths.contains("v1/chats/10/messages/watch?known=" + watchFingerprint),
              "watch replaces edits and receives new messages with a scoped cursor")
        APIClient.holdNextWatch = true
        APIClient.heldWatch?.resume(returning: APIClient.json([
            "changed": false, "fingerprint": watchFingerprint
        ]))
        APIClient.heldWatch = nil
        await eventually("unchanged watch keeps waiting") { APIClient.heldWatch != nil }
        check(store.messages.map(\.id) == ["101", "102"],
              "an unchanged watch never clears the visible conversation")
        await store.refreshCurrentChat()
        check(store.messages.map(\.id) == ["101"],
              "authoritative refresh can replace a watched page")
        let watchRetryStart = APIClient.paths.count
        APIClient.holdNextWatch = true
        APIClient.heldWatch?.resume(returning: APIClient.json([
            "changed": false, "fingerprint": watchFingerprint
        ]))
        APIClient.heldWatch = nil
        await eventually("stale unchanged watch retries without cursor") {
            APIClient.heldWatch != nil && APIClient.paths.dropFirst(watchRetryStart)
                .contains("v1/chats/10/messages/watch")
        }
        check(store.messages.map(\.id) == ["101"],
              "a changed local page invalidates an unchanged long-poll cursor")
        APIClient.contentScope = "scope-after-watch"
        await store.refreshStatus()
        APIClient.heldWatch?.resume(returning: APIClient.json([
            "changed": true, "fingerprint": String(repeating: "b", count: 64),
            "messages": [["id":"103", "chat_id":"10", "text":"Stale watch", "outgoing":false, "date":3]],
            "has_more": false
        ]))
        APIClient.heldWatch = nil
        check(store.chat == nil && store.messages.isEmpty,
              "a watch from the previous card scope cannot restore private messages")
        APIClient.contentScope = "scope-initial"
        await store.refreshStatus()

        APIClient.historyIDs = Array(1...320)
        APIClient.holdNextWatch = true
        store.open(chat)
        await eventually("newest page before history pagination") {
            !store.loadingMessages && store.messages.first?.id == "271" && APIClient.heldWatch != nil
        }
        check(store.hasMore && store.messages.count == 50,
              "initial history page advertises older rows")
        for _ in 0..<6 { await store.loadMore() }
        check(store.messages.count == 320 && store.messages.first?.id == "1"
              && store.messages.last?.id == "320" && !store.hasMore,
              "older pages merge beyond 200 messages without duplicates")
        check(APIClient.paths.contains("v1/chats/10/messages?before=271&limit=50")
              && APIClient.paths.contains("v1/chats/10/messages?before=21&limit=50"),
              "history requests advance the exclusive before cursor")

        APIClient.historyTexts[300] = "Edited 300"
        APIClient.historyIDs?.removeAll { $0 == 299 }
        try? await store.pollCurrentChat()
        check(store.messages.count == 319 && store.messages.first?.id == "1"
              && !store.messages.contains(where: { $0.id == "299" })
              && store.messages.first(where: { $0.id == "300" })?.text == "Edited 300",
              "latest poll keeps old pages while applying a remote edit and deletion")
        APIClient.historyIDs?.append(321)
        try? await store.pollCurrentChat()
        check(store.messages.first?.id == "1" && store.messages.last?.id == "321",
              "new arrivals do not discard previously paged history")

        APIClient.historyIDs?.removeAll { $0 == 20 }
        APIClient.historyTexts[100] = "Older edit"
        let auditStart = APIClient.paths.count
        await store.refreshCurrentChat()
        check(APIClient.paths.count - auditStart <= 2,
              "manual refresh audits at most one older page plus the newest window")
        await store.refreshCurrentChat()
        check(!store.messages.contains(where: { $0.id == "20" })
              && store.messages.first(where: { $0.id == "100" })?.text == "Older edit",
              "rotating older-page audit applies remote edits and deletions")

        let auditWatchStart = APIClient.paths.count
        let staleWatchRows: [[String: Any]] = Array((APIClient.historyIDs ?? []).suffix(50)).map { id in
            ["id":String(id), "chat_id":"10", "text":id == 300 ? "Stale edit" : "Message \(id)",
             "outgoing":false, "date":Double(id)]
        }
        APIClient.holdNextWatch = true
        APIClient.heldWatch?.resume(returning: APIClient.json([
            "changed":true, "fingerprint":String(repeating:"c", count:64),
            "messages":staleWatchRows, "has_more":true
        ]))
        APIClient.heldWatch = nil
        await eventually("older audit invalidates pending watch") {
            APIClient.heldWatch != nil && APIClient.paths.dropFirst(auditWatchStart)
                .contains("v1/chats/10/messages/watch")
        }
        check(store.messages.first(where: { $0.id == "300" })?.text == "Edited 300"
              && !store.messages.contains(where: { $0.id == "20" }),
              "a watch captured before older-page reconciliation cannot undo it")
        APIClient.heldWatch?.resume(throwing: CancellationError()); APIClient.heldWatch = nil

        store.open(chat)
        await eventually("fresh history cursor for duplicate test") {
            !store.loadingMessages && store.messages.first?.id == "271"
        }
        let duplicatePath = "v1/chats/10/messages?before=271&limit=50"
        APIClient.historyOverrides[duplicatePath] = APIClient.json([
            "messages": [["id": "271", "chat_id": "10", "text": "duplicate", "outgoing": false, "date": 271]],
            "has_more": true])
        await store.loadMore()
        check(!store.hasMore && store.messages.count == 50 && store.errorMessage != nil,
              "duplicate cursor stops automatic history pagination")
        APIClient.historyOverrides = [:]

        store.open(chat)
        await eventually("fresh history cursor for backpressure test") {
            !store.loadingMessages && store.messages.first?.id == "271"
        }
        APIClient.holdNextMessages = true
        let heldOlder = Task { await store.loadMore() }
        await eventually("held older-page request") { APIClient.heldMessages != nil }
        let requestsWhileHeld = APIClient.paths.count
        await store.loadMore()
        check(APIClient.paths.count == requestsWhileHeld && store.loadingOlderMessages,
              "overlapping history requests are coalesced")
        await store.refreshCurrentChat()
        check(APIClient.paths.count == requestsWhileHeld,
              "manual refresh waits behind an in-flight older page")
        APIClient.heldMessages?.resume(returning: APIClient.historyPage(before: 271, limit: 50))
        APIClient.heldMessages = nil
        await heldOlder.value
        await eventually("queued manual history refresh") {
            !store.loadingMessages && APIClient.paths.dropFirst(requestsWhileHeld)
                .contains("v1/chats/10/messages?limit=50")
        }
        check(store.messages.count == 100 && store.messages.first?.id == "221",
              "held history request commits one older page")

        APIClient.holdNextMessages = true
        let staleOlder = Task { await store.loadMore() }
        await eventually("held old-scope page") { APIClient.heldMessages != nil }
        APIClient.contentScope = "scope-after-history"
        await store.refreshStatus()
        APIClient.heldMessages?.resume(returning: APIClient.historyPage(before: 221, limit: 50))
        APIClient.heldMessages = nil
        await staleOlder.value
        check(store.messages.isEmpty && store.chat == nil && !store.loadingOlderMessages,
              "old-scope history response cannot restore private content")
        APIClient.contentScope = "scope-initial"
        await store.refreshStatus()
        APIClient.historyIDs = nil; APIClient.historyTexts = [:]
        store.open(chat)
        await eventually("original conversation after backlog tests") {
            !store.loadingMessages && store.messages.first?.id == "101"
        }

        let channel = try! JSONDecoder().decode(Chat.self, from: APIClient.json([
            "id":"-10020", "title":"Channel", "last_message":"", "unread_count":0,
            "is_channel":true, "can_send":true
        ]))
        store.open(channel)
        check(store.chat?.canCompose == false, "channel list preview cannot grant posting without a fresh role check")
        await eventually("channel initial history") {
            APIClient.paths.contains("v1/chats/-10020/messages?limit=50") && !store.loadingMessages
        }
        APIClient.channelCanSend = true
        _ = try! await store.community(channel.id)
        check(store.chat?.canCompose == true, "verified channel administrator can compose")
        APIClient.channelSendForbidden = true
        let deniedChannelSend = await store.send("channel post")
        check(!deniedChannelSend && store.chat?.canCompose == false,
              "revoked channel posting right closes the composer immediately")
        APIClient.channelSendForbidden = false
        try? await store.pollCurrentChat()
        check(store.chat?.canCompose == true,
              "next channel status check restores posting only after explicit permission proof")
        APIClient.channelCanSend = false
        _ = try! await store.community(channel.id)
        check(store.chat?.canCompose == false, "channel detail revocation closes composer")
        store.back(); store.open(chat)
        await eventually("original conversation restored") { !store.loadingMessages && store.messages.first?.id == "101" }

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
        do {
            let file = OutgoingAttachment(kind:"document", data:Data(repeating:255,count:192*1024+3), filename:"文档.dat", mime:"application/octet-stream")
            var progress: [Double] = []
            try await store.sendAttachment(file, chatID:"10", caption:"附件", replyTo:nil) { progress.append($0) }
            check(APIClient.uploadParts == [192*1024, 3], "attachment exact bytes across two bounded chunks")
            check(progress.count == 3 && progress.last == 1 && !store.busy, "upload progress completes only after message acknowledgement")
            let reaction = try await store.messageAction("react", chatID:"10", messageID:"101", options:["emoji":"👍", "add":true])
            check(reaction.ok, "reaction request carries message and chat")
            let vote = try await store.messageAction("vote", chatID:"10", messageID:"101",
                                                     options:["option_ids":[0]])
            check(vote.ok, "poll voting keeps the selected message and option within the active chat")
            let closed = try await store.messageAction("close_poll", chatID:"10", messageID:"101")
            check(closed.ok, "poll closure carries the selected message and request ID")
            let card = try await store.sendContactCard(chatID:"10", firstName:"小明", lastName:"林",
                                                       phoneNumber:"+8613800138000", requestID:UUID())
            check(card.ok && card.message_id == "201", "manual contact card sends only chosen fields")
            let location = try await store.sendStaticLocation(chatID:"10", latitude:31.2304,
                                                               longitude:121.4737, requestID:UUID())
            check(location.ok && location.message_id == "202", "static location sends selected coordinates")
            let translated = try await store.messageAction("translate", chatID:"10", messageID:"101",
                                                           options:["to_language_code":"zh"])
            check(translated.text == "译文", "message translation stays within the active chat")
            let commands = try await store.botCommands(chatID:"10")
            check(commands.first?.command == "/start", "bot commands remain scoped to the current chat")
            let callback = try await store.botCallback(chatID:"10", messageID:"101",
                                                        row:0, column:2, requestID:UUID())
            check(callback.ok && callback.text == "已确认", "bot callback uses visible keyboard coordinates")
            let inline = try await store.inlineBotQuery(chatID:"10", username:"samplebot", query:"hello")
            check(inline.results.count == 1, "inline results are scoped and expose opaque tokens")
            let inlineMessage = try await store.sendInlineBotResult(chatID:"10", token:inline.results[0].token,
                                                                     requestID:UUID())
            check(inlineMessage.outgoing && inlineMessage.chat_id == "10", "inline send stays in the current chat")
            store.messages = [Message(id:"101", chat_id:"10", text:"阅读文章", outgoing:false,
                date:1, status:"sent", media:MessageMedia(kind:"link", title:"文章",
                    instant_view_version:1))]
            let article = try await store.instantView(chatID:"10", messageID:"101")
            check(article.blocks.first?.text == "纯文本段落", "instant view loads only from a visible Telegram preview")
            let group = Chat(id:"-500", title:"Group", last_message:"", unread_count:0)
            store.chat = group
            let topics = try await store.forumTopics(chatID:"-500")
            check(topics.topics.first?.id == 42, "forum list stays in the current group")
            let members = try await store.groupMembersPage(chatID:"-500")
            check(members.members.first?.role == "member", "group member page keeps current role")
            let capabilities = try await store.groupAdminCapabilities(chatID:"-500")
            check(capabilities.can_moderate, "group management requires current capabilities")
            let restricted = try await store.groupMemberStatus(chatID:"-500", userID:"7",
                action:"mute", expectedRole:"member", requestID:UUID().uuidString.lowercased())
            check(restricted.role == "restricted", "group mutation sends explicit expected role and confirmation")
            let thread = try await store.forumMessages(chatID:"-500", topicID:42)
            check(thread.messages.first?.topic_id == 42, "forum history stays in its topic")
            let topicPost = try await store.sendForumText(chatID:"-500", topicID:42,
                                                          text:"主题回复", requestID:UUID())
            check(topicPost.topic_id == 42 && topicPost.outgoing,
                  "forum reply includes topic identity and current group")
            let poll = try await store.createPoll(chatID:"-500", question:"选哪一个？",
                                                  options:["一", "二"], anonymous:true,
                                                  multiple:false, requestID:UUID())
            check(poll.ok && poll.message_id == "200", "poll creation sends the current group and returns its message")
            let quiz = try await store.createQuiz(chatID:"-500", question:"哪项正确？",
                                                  options:["甲", "乙"], anonymous:true,
                                                  correctOption:1, explanation:"乙正确", requestID:UUID())
            check(quiz.ok && quiz.message_id == "205", "quiz creation carries the correct choice")
            store.chat = chat
            let folders = try await store.telegramFolders()
            check(folders.folders.first?.id == 5, "exclusive folder snapshot remains scoped")
            let folderChats = try await store.telegramFolderChats(folderID:5)
            check(folderChats.chats.first?.id == "10", "folder list resolves current chat summaries")
            var draft = FolderCreateDraft()
            draft.name = "新文件夹"; draft.includeGroups = true; draft.includedChatIDs = ["10"]
            let createdFolder = try await store.createTelegramFolder(draft:draft, requestID:UUID())
            check(createdFolder.folder_id == 6, "folder creation carries selected chats and filters")
            let mediaPage = try await store.sharedMediaPage(chatID:"10", kind:"visual")
            check(mediaPage.messages.first?.media?.kind == "photo" && mediaPage.next_before == "249",
                  "shared media page carries a bounded next cursor")
            do {
                try await store.sendAttachment(file, chatID:"20", caption:"", replyTo:nil) { _ in }
                fatalError("cross-chat attachment")
            } catch { check(APIClient.uploadParts.count == 2, "wrong conversation never uploads") }
        } catch { fatalError("isolated attachment check failed: \(error)") }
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
        APIClient.licenseKind = "timed"; APIClient.contentPolicy = "explicit_contacts_v1"; APIClient.contentScope = "timed-scope-1"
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
        APIClient.holdNextContacts = true
        let quickAdd = await store.addContact("fresh_user", expectedUserID: "8")
        await eventually("post-add contact refresh held") { APIClient.heldContacts != nil }
        check(quickAdd && !store.addingContact && store.contacts.contains(where: { $0.id == "8" }),
              "confirmed contact addition returns before the slower list refresh")
        APIClient.heldContacts?.resume(returning: APIClient.contacts); APIClient.heldContacts = nil
        await eventually("post-add contact refresh finished") { !store.loadingContacts }
        check(store.contacts.contains(where: { $0.id == "8" }),
              "stale contact list response cannot erase a newly confirmed friend")
        let previousSends = APIClient.sendRequestIDs.count
        let added = await store.addContact(" @test_contact ")
        check(added && APIClient.addedUsernames.last == "test_contact" && !store.contacts.isEmpty && APIClient.sendRequestIDs.count == previousSends,
              "explicit username addition shows the confirmed contact without sending messages")
        let memberAdded = await store.addMemberContact(chatID: "-500", userID: "7")
        check(memberAdded && APIClient.memberAdds == ["7"],
              "group member addition pins the selected chat and user without requiring a public username")
        let beforeInvalidMember = APIClient.paths.count
        let invalidMember = await store.addMemberContact(chatID: "500", userID: "7")
        check(!invalidMember && APIClient.paths.count == beforeInvalidMember,
              "invalid group identity is rejected before transport")
        APIClient.mismatchMemberAdd = true
        let mismatchedMember = await store.addMemberContact(chatID: "-500", userID: "7")
        check(!mismatchedMember && store.contactsErrorMessage != nil,
              "group member addition rejects a different user returned by the server")
        APIClient.mismatchMemberAdd = false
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

        await store.refreshContacts()
        let removable = store.contacts.first { $0.id == "7" }!
        try! await store.removeContact(removable)
        check(APIClient.removedContactIDs.last == "7" && !store.contacts.contains(where: { $0.id == "7" })
              && store.contactActionID == nil,
              "timed contact removal updates only the selected current-scope contact")
        let priorBlockRequests = APIClient.paths.filter { $0.hasSuffix("/block") }.count
        do { try await store.setContactBlocked("7", blocked: true) }
        catch { }
        check(APIClient.paths.filter { $0.hasSuffix("/block") }.count == priorBlockRequests,
              "timed card never sends account-wide block requests")
        await store.refreshContacts()
        APIClient.holdNextContactMutation = true
        let lateRemove = Task { try? await store.removeContact(removable) }
        await eventually("held contact removal") { APIClient.heldContactMutation != nil }
        APIClient.contentScope = "timed-scope-4"
        await store.refreshStatus()
        APIClient.heldContactMutation?.resume(returning: APIClient.json(["ok":true]))
        APIClient.heldContactMutation = nil
        await lateRemove.value
        check(store.contacts.isEmpty && store.contactActionID == nil,
              "scope rotation discards late contact mutation response")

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
        APIClient.includePolicy = true; APIClient.contentPolicy = "explicit_contacts_v1"; APIClient.state = "policy_pending"
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.waitingTitle == "正在准备数据范围", "unprepared activation baseline remains waiting")
        APIClient.account = nil; APIClient.reservedAccount = "owned-account"; APIClient.state = "unassigned"
        await store.refreshStatus()
        check(store.phase == .waiting && store.auth?.canActivate == true && store.auth?.hasReservedAccount == true && store.chats.isEmpty,
              "expired exclusive ownership permits renewal without content access")
        APIClient.licenseKind = "exclusive"; APIClient.contentPolicy = "telegram_full"; APIClient.contentScope = "renewed-exclusive"
        await store.activate("renewal-license")
        check(store.phase == .waiting && store.auth?.needsTelegramUsername == true,
              "reactivated exclusive account waits for a Telegram username")
        await store.setTelegramUsername("@renewed_owner")
        check(store.phase == .ready && store.auth?.licenseKind == .exclusive, "renewal establishes a newly verified content scope")
        await store.refreshContacts()
        let blockedPage = try! await store.blockedContactsPage()
        check(blockedPage.contacts.first?.blocked == true && blockedPage.next_offset == nil,
              "exclusive card loads bounded server black list")
        try! await store.setContactBlocked("7", blocked: true)
        check(APIClient.blockedContactChanges.last?.0 == "7" &&
              APIClient.blockedContactChanges.last?.1 == true && store.contactActionID == nil,
              "exclusive card can block its selected Telegram contact")
        try! await store.setContactBlocked("7", blocked: false)
        check(APIClient.blockedContactChanges.last?.1 == false,
              "exclusive card can unblock a verified Telegram contact")
        APIClient.licenseKind = "timed"; APIClient.contentPolicy = "explicit_contacts_v1"; APIClient.contentScope = "renewal-scope"
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 120
        await store.refreshStatus(); await store.refreshContacts()
        store.open(chat)
        await eventually("renewal message setup") { !store.loadingMessages && !store.messages.isEmpty }
        let renewalIdentity = store.auth?.contentIdentity
        let firstExpiry = store.auth!.licenseExpiry!
        let firstRemaining = store.remainingLicenseSeconds!
        let firstToken = TokenVault.value
        check(store.auth?.canRenewTimedLicense == true, "active explicit-contact timed lease exposes renewal")
        let renewed = await store.renewLicense("  unused-timed-key  ")
        check(renewed && store.auth?.licenseExpiry == firstExpiry + 600 && APIClient.renewalKeys.last == "unused-timed-key" && APIClient.renewalTokens.last == firstToken,
              "renewal submits one trimmed key with current token and adds to original expiry")
        check(store.auth?.contentIdentity == renewalIdentity && store.chat?.id == "10" && store.messages.count == 1 && store.contacts.count == 1 && TokenVault.value == firstToken,
              "successful renewal preserves account scope token friends and open history")
        check((store.remainingLicenseSeconds ?? 0) > firstRemaining + 590 && store.renewalMessage != nil,
              "renewal resets monotonic countdown and reports confirmation")
        APIClient.failRenewal = true
        let rejectedExpiry = store.auth?.licenseExpiry
        let rejectedRenewal = await store.renewLicense("used-key")
        check(!rejectedRenewal && store.auth?.licenseExpiry == rejectedExpiry && store.chat?.id == "10" && store.errorMessage != nil,
              "rejected card preserves current lease and visible content")
        APIClient.failRenewal = false

        APIClient.holdNextRenewal = true
        let duplicateRenewal = Task { await store.renewLicense("single-submit") }
        await eventually("held renewal") { APIClient.heldRenewal != nil }
        let submittedCount = APIClient.renewalKeys.count
        let duplicateAccepted = await store.renewLicense("duplicate-must-not-submit")
        check(!duplicateAccepted && APIClient.renewalKeys.count == submittedCount && store.renewingLicense,
              "pending renewal prevents duplicate card submission")
        APIClient.heldRenewal?.resume(returning: APIClient.heldRenewalData!); APIClient.heldRenewal = nil
        let singleAccepted = await duplicateRenewal.value
        check(singleAccepted && !store.renewingLicense, "completed renewal clears only its own operation state")

        APIClient.holdNextAuth = true
        store.foregroundChanged(true)
        await eventually("pre-renewal old auth") { APIClient.heldAuth != nil }
        let oldAuthData = APIClient.heldAuthData!
        let newerRenewal = await store.renewLicense("newer-than-auth")
        let newerExpiry = store.auth?.licenseExpiry
        APIClient.heldAuth?.resume(returning: oldAuthData); APIClient.heldAuth = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check(newerRenewal && store.auth?.licenseExpiry == newerExpiry && store.phase == .ready,
              "late pre-renewal auth cannot roll expiry backward")
        APIClient.holdNextAuth = true
        store.foregroundChanged(true)
        await eventually("pre-renewal old unauthorized") { APIClient.heldAuth != nil }
        let renewalBeforeOld401 = await store.renewLicense("renew-before-old-401")
        APIClient.heldAuth?.resume(throwing: APIError(status: 401, message: "old expired response")); APIClient.heldAuth = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check(renewalBeforeOld401 && store.phase == .ready && TokenVault.value == firstToken && store.errorMessage == nil,
              "stale unauthorized response cannot undo a newer verified renewal")

        APIClient.holdNextAuth = true
        store.foregroundChanged(true)
        await eventually("delayed unchanged expiry sample") { APIClient.heldAuth != nil }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let remainingBeforeOldSample = store.remainingLicenseSeconds!
        APIClient.heldAuth?.resume(returning: APIClient.heldAuthData!); APIClient.heldAuth = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check((store.remainingLicenseSeconds ?? 0) <= remainingBeforeOldSample,
              "delayed same-expiry status does not restart the countdown")

        APIClient.holdNextRenewal = true
        let dismissedRenewal = Task { await store.renewLicense("dismissed-renewal") }
        await eventually("dismissed renewal request") { APIClient.heldRenewal != nil }
        store.cancelLicenseRenewal()
        APIClient.heldRenewal?.resume(returning: APIClient.heldRenewalData!); APIClient.heldRenewal = nil
        let dismissedAccepted = await dismissedRenewal.value
        check(!dismissedAccepted && !store.renewingLicense && store.renewalMessage == nil,
              "leaving renewal UI ignores late confirmation")
        await store.refreshStatus()
        check(store.auth?.licenseExpiry == APIClient.fixedExpiry && store.chat?.id == "10",
              "status refresh recovers server-confirmed renewal without resetting current chat")

        APIClient.holdNextRenewal = true
        let backgroundRenewal = Task { await store.renewLicense("background-renewal") }
        await eventually("background renewal request") { APIClient.heldRenewal != nil }
        store.foregroundChanged(false)
        APIClient.heldRenewal?.resume(returning: APIClient.heldRenewalData!); APIClient.heldRenewal = nil
        let backgroundRenewalAccepted = await backgroundRenewal.value
        check(!backgroundRenewalAccepted && store.chat == nil && store.messages.isEmpty && store.contacts.isEmpty && !store.renewingLicense,
              "background clears private data and ignores late renewal response")
        store.foregroundChanged(true)
        await eventually("renewal foreground recovery") { store.phase == .ready && store.auth?.licenseExpiry == APIClient.fixedExpiry }
        check(store.auth?.contentIdentity == renewalIdentity && TokenVault.value == firstToken,
              "foreground validates renewed expiry using the retained session")

        APIClient.holdNextRenewal = true
        let oldTokenRenewal = Task { await store.renewLicense("old-token-renewal") }
        await eventually("old token renewal request") { APIClient.heldRenewal != nil }
        await store.logout()
        APIClient.sessionToken = "replacement-session"
        await store.login(username: "tester", password: "isolated-password", register: false)
        APIClient.heldRenewal?.resume(throwing: APIError(status: 401, message: "old token rejected")); APIClient.heldRenewal = nil
        let oldTokenAccepted = await oldTokenRenewal.value
        check(!oldTokenAccepted && store.phase == .ready && TokenVault.value == "replacement-session" && store.renewalMessage == nil,
              "old-token renewal failure cannot log out a replacement login")

        APIClient.holdNextRenewal = true
        let changedScopeRenewal = Task { await store.renewLicense("scope-renewal") }
        await eventually("scope renewal request") { APIClient.heldRenewal != nil }
        APIClient.contentScope = "replacement-renewal-scope"
        await store.refreshStatus()
        APIClient.heldRenewal?.resume(returning: APIClient.heldRenewalData!); APIClient.heldRenewal = nil
        let changedScopeAccepted = await changedScopeRenewal.value
        check(!changedScopeAccepted && store.auth?.content_scope == "replacement-renewal-scope" && store.chat == nil && store.messages.isEmpty,
              "scope change rejects delayed renewal and clears prior private data")
        APIClient.renewReplyScope = "unexpected-renewal-scope"
        let malformedRenewal = await store.renewLicense("invalid-renewal-response")
        check(!malformedRenewal && store.phase == .signedOut && store.auth == nil && TokenVault.value == nil,
              "renewal changing scope fails closed and clears credentials")
        APIClient.renewReplyScope = nil

        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 0.35
        await store.login(username: "tester", password: "isolated-password", register: false)
        try? await Task.sleep(nanoseconds: 30_000_000)
        APIClient.holdNextRenewal = true
        let nearDeadlineRenewal = Task { await store.renewLicense("renewal-near-deadline") }
        await eventually("near deadline renewal request") { APIClient.heldRenewal != nil }
        APIClient.holdNextAuth = true
        await eventually("deadline status request") { APIClient.heldAuth != nil }
        check(store.phase == .validating, "elapsed cached deadline hides content during authoritative renewal check")
        APIClient.heldRenewal?.resume(returning: APIClient.heldRenewalData!); APIClient.heldRenewal = nil
        let delayedRenewalAccepted = await nearDeadlineRenewal.value
        APIClient.heldAuth?.resume(throwing: APIError(status: 401, message: "stale deadline response")); APIClient.heldAuth = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check(delayedRenewalAccepted && store.phase == .ready && (store.remainingLicenseSeconds ?? 0) > 590,
              "server-confirmed delayed renewal supersedes a stale deadline rejection")
        await store.logout()

        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 0.15
        await store.login(username: "tester", password: "isolated-password", register: false)
        store.foregroundChanged(false)
        APIClient.fixedExpiry! += 600
        try? await Task.sleep(nanoseconds: 200_000_000)
        store.foregroundChanged(true)
        await eventually("other device background renewal") { store.phase == .ready && (store.remainingLicenseSeconds ?? 0) > 590 }
        check(TokenVault.value == "replacement-session", "foreground accepts another device renewal past cached deadline only after server validation")
        await store.logout()
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 0.3
        APIClient.holdNextAuth = true
        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("old foreground status waiting") { APIClient.heldAuth != nil }
        APIClient.fixedExpiry! += 600
        await eventually("other device foreground renewal") { (store.remainingLicenseSeconds ?? 0) > 590 }
        APIClient.heldAuth?.resume(returning: APIClient.heldAuthData!); APIClient.heldAuth = nil
        try? await Task.sleep(nanoseconds: 30_000_000)
        check(store.phase == .ready && store.auth?.canRenewTimedLicense == true && (store.remainingLicenseSeconds ?? 0) > 590,
              "deadline verification detects another device renewal and rejects old status afterward")
        await store.logout()
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 0.1
        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("timed real expiry") { store.phase == .signedOut }
        check(TokenVault.value == nil && store.chats.isEmpty && store.contacts.isEmpty && store.messages.isEmpty && !store.renewingLicense,
              "confirmed timed expiry logs out and clears all local private data")
        let expiredRenewalCount = APIClient.renewalKeys.count
        let expiredRenewal = await store.renewLicense("expired-must-not-submit")
        check(!expiredRenewal && APIClient.renewalKeys.count == expiredRenewalCount, "expired lease cannot submit a renewal card")
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 60
        await store.login(username: "tester", password: "isolated-password", register: false)
        APIClient.failRenewal = true; APIClient.renewalFailureCode = "RENEWAL_NOT_ACTIVE"
        let serverRejectedLease = await store.renewLicense("server-expired-lease")
        check(!serverRejectedLease && store.phase == .signedOut && TokenVault.value == nil && store.contacts.isEmpty && store.messages.isEmpty,
              "server-confirmed inactive renewal immediately clears the local session")
        APIClient.failRenewal = false; APIClient.renewalFailureCode = "LICENSE_USED"
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 600
        await store.login(username: "tester", password: "isolated-password", register: false)
        await store.refreshChats(); await store.refreshContacts()
        let pinned = await store.setPinned(chat, pinned: true)
        check(pinned && store.chats.first?.isPinned == true && store.contacts.count == 1 && store.chatActionID == nil,
              "pin operation updates server-backed list without changing friends")
        let unpinned = await store.setPinned(chat, pinned: false)
        check(unpinned && store.chats.first?.isPinned == false, "unpin submits false and refreshes authoritative state")
        let archived = await store.setArchived(chat, archived: true)
        check(archived && store.chats.first?.isArchived == true && APIClient.chatActions.last == "v1/chats/10/archive",
              "archive action follows the server result and keeps the chat available")
        let restored = await store.setArchived(chat, archived: false)
        check(restored && store.chats.first?.isArchived == false,
              "restoring an archived conversation submits the opposite state")
        APIClient.failChatAction = true
        let originalPreview = store.chats.first?.last_message
        let rejectedDeletion = await store.deleteChatMessages(chat)
        check(!rejectedDeletion && store.chats.first?.last_message == originalPreview && store.contacts.count == 1 && store.errorMessage != nil,
              "unproven message deletion reports server rejection and keeps content")
        APIClient.failChatAction = false
        let deleted = await store.deleteChatMessages(chat)
        check(deleted && store.chats.first?.last_message == "" && store.contacts.count == 1 && APIClient.chatActions.last == "v1/chats/10/delete",
              "confirmed message deletion refreshes preview and never removes friends")

        APIClient.holdNextChatAction = true
        let pendingPin = Task { await store.setPinned(chat, pinned: true) }
        await eventually("pending chat action") { APIClient.heldChatAction != nil }
        let actionCount = APIClient.chatActions.count
        let duplicateDelete = await store.deleteChatMessages(chat)
        check(!duplicateDelete && APIClient.chatActions.count == actionCount, "chat mutation prevents duplicate pin or delete requests")
        APIClient.heldChatAction?.resume(returning: APIClient.json(["ok":true])); APIClient.heldChatAction = nil
        let pendingPinAccepted = await pendingPin.value
        check(pendingPinAccepted && store.chatActionID == nil, "chat action completion clears its operation identity")

        APIClient.holdNextChats = true
        let oldChatListData = APIClient.chats
        let staleActionList = Task { await store.refreshChats() }
        await eventually("old chat list before pin") { APIClient.heldChats != nil }
        let unpinnedAfterList = await store.setPinned(chat, pinned: false)
        APIClient.heldChats?.resume(returning: oldChatListData); APIClient.heldChats = nil
        await staleActionList.value
        check(unpinnedAfterList && store.chats.first?.isPinned == false,
              "list requested before mutation cannot restore an old pinned state")

        APIClient.holdNextChatAction = true
        let departedAction = Task { await store.setPinned(chat, pinned: true) }
        await eventually("departed chat action") { APIClient.heldChatAction != nil }
        store.cancelChatAction()
        APIClient.heldChatAction?.resume(returning: APIClient.json(["ok":true])); APIClient.heldChatAction = nil
        let departedAccepted = await departedAction.value
        check(!departedAccepted && store.chatActionID == nil && store.chats.first?.isPinned == false,
              "leaving chat list ignores delayed mutation result")

        APIClient.holdNextChatAction = true
        let scopeAction = Task { await store.deleteChatMessages(chat) }
        await eventually("scope chat action") { APIClient.heldChatAction != nil }
        APIClient.contentScope = "post-action-scope"
        await store.refreshStatus()
        APIClient.heldChatAction?.resume(throwing: APIError(status: 409, message: "old scope failure")); APIClient.heldChatAction = nil
        let scopeActionAccepted = await scopeAction.value
        check(!scopeActionAccepted && store.auth?.content_scope == "post-action-scope" && store.chatActionID == nil && store.errorMessage == nil,
              "scope change ignores old chat-action errors and clears action state")
        await store.refreshChats()
        APIClient.holdNextChatAction = true
        let backgroundAction = Task { await store.setPinned(chat, pinned: false) }
        await eventually("background chat action") { APIClient.heldChatAction != nil }
        store.foregroundChanged(false)
        APIClient.heldChatAction?.resume(returning: APIClient.json(["ok":true])); APIClient.heldChatAction = nil
        let backgroundActionAccepted = await backgroundAction.value
        check(!backgroundActionAccepted && store.chats.isEmpty && store.messages.isEmpty && store.chatActionID == nil,
              "background clears list and rejects delayed mutation result")
        store.foregroundChanged(true)
        await eventually("post-action foreground list") { store.phase == .ready && !store.chats.isEmpty }
        APIClient.holdNextChatAction = true
        let replacedAction = Task { await store.setPinned(chat, pinned: true) }
        await eventually("old token chat action") { APIClient.heldChatAction != nil }
        await store.logout()
        APIClient.sessionToken = "after-chat-action-session"
        await store.login(username: "tester", password: "isolated-password", register: false)
        APIClient.heldChatAction?.resume(throwing: APIError(status: 401, message: "old chat token")); APIClient.heldChatAction = nil
        let replacedActionAccepted = await replacedAction.value
        check(!replacedActionAccepted && store.phase == .ready && TokenVault.value == "after-chat-action-session",
              "old chat-action unauthorized response cannot end replacement login")
        await store.logout()
        let deniedActionCount = APIClient.chatActions.count
        let deniedAction = await store.deleteChatMessages(chat)
        check(!deniedAction && APIClient.chatActions.count == deniedActionCount,
              "signed-out user cannot submit message deletion")
        APIClient.fixedExpiry = nil; APIClient.shortExpiryDeadline = nil
        APIClient.licenseKind = "exclusive"; APIClient.contentPolicy = "telegram_full"

        await searchChecks(store)
        APIClient.shortExpiry = true
        await store.login(username: "tester", password: "isolated-password", register: false)
        await eventually("automatic expiry") { store.phase == .signedOut }
        check(store.messages.isEmpty && store.auth == nil && store.errorMessage?.contains("有效期") == true, "bound expiry still signs out automatically")
        store.foregroundChanged(false)
        check(TokenVault.value == nil && !store.loadingChats && !store.loadingMessages, "logout clears token and loading state")
        print("Session lifecycle checks passed; isolated transport only; no network or real keychain.")
    }
}
