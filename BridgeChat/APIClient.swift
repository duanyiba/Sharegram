import Foundation

/// Deployment configuration is compiled into the app, never restored from user preferences.
enum AppEndpoint {
    static let address = "https://203.91.74.14:9979"

    static func url() throws -> URL {
        guard let parts = URLComponents(string: address),
              parts.scheme?.lowercased() == "https",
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
    let reserved_account_id: String?
}
struct UsernameCheckReply: Decodable {
    let username: String
    let status: String
    let can_submit: Bool
}
enum UsernameAvailability: Equatable {
    case available
    case unavailable(String)
    case unknown(String)
}
enum LicenseKind: String, Hashable { case exclusive, timed }
struct ContentIdentity: Hashable {
    let userID: String
    let accountID: String
    let kind: LicenseKind
    let policy: String
    let scope: String
}
struct AuthReply: Decodable {
    let token: String?
    let state: String
    let mode: String?
    let detail: String?
    let user: PlatformUser?
    let server_time: Double?
    let expires_at: Double?
    let license_kind: String?
    let content_policy: String?
    let content_scope: String?
    let telegram_username: String?
    let suggested_username: String?
    let hasContentContract: Bool

    private enum CodingKeys: String, CodingKey {
        case token, state, mode, detail, user, server_time, expires_at
        case license_kind, content_policy, content_scope, telegram_username
        case suggested_username
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        token = try values.decodeIfPresent(String.self, forKey: .token)
        state = try values.decode(String.self, forKey: .state)
        mode = try values.decodeIfPresent(String.self, forKey: .mode)
        detail = try values.decodeIfPresent(String.self, forKey: .detail)
        user = try values.decodeIfPresent(PlatformUser.self, forKey: .user)
        server_time = try values.decodeIfPresent(Double.self, forKey: .server_time)
        expires_at = try values.decodeIfPresent(Double.self, forKey: .expires_at)
        // Missing and malformed metadata must become a denied state, not an old ready state.
        func field(_ key: CodingKeys) -> (String?, Bool) {
            guard values.contains(key) else { return (nil, false) }
            if (try? values.decodeNil(forKey: key)) == true { return (nil, true) }
            guard let value = try? values.decode(String.self, forKey: key) else { return (nil, false) }
            return (value, true)
        }
        let kind = field(.license_kind), policy = field(.content_policy), scope = field(.content_scope)
        license_kind = kind.0; content_policy = policy.0; content_scope = scope.0
        telegram_username = try values.decodeIfPresent(String.self, forKey: .telegram_username)
        suggested_username = try values.decodeIfPresent(String.self, forKey: .suggested_username)
        hasContentContract = kind.1 && policy.1 && scope.1
    }

    var licenseKind: LicenseKind? {
        guard hasContentContract, let raw = license_kind, let kind = LicenseKind(rawValue: raw),
              (kind == .exclusive ? content_policy == "telegram_full" :
                ["explicit_contacts_v1", "since_activation_all_v1"].contains(content_policy ?? "")),
              let scope = content_scope, !scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return kind
    }
    var contentIdentity: ContentIdentity? {
        guard mode == "telegram", state == "ready", let user = user, !user.id.isEmpty,
              let account = user.account_id, !account.isEmpty, let kind = licenseKind,
              let policy = content_policy, let scope = content_scope else { return nil }
        return ContentIdentity(userID: user.id, accountID: account, kind: kind, policy: policy, scope: scope)
    }
    var hasReservedAccount: Bool {
        guard let account = user?.reserved_account_id else { return false }
        return !account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var contentDescription: String {
        switch licenseKind {
        case .exclusive: return "专属卡显示 Telegram 账号原有的好友和会话。"
        case .timed:
            return content_policy == "since_activation_all_v1"
                ? "时长卡可查看本期收到的新消息；到期后将清理此 Telegram 账号可见的聊天和联系人。"
                : "时长卡仅显示本人本期添加好友并主动发起的私聊，不显示此前旧内容或其他会话。"
        case nil: return "正在确认卡类型与数据范围。"
        }
    }

    var canChat: Bool { contentIdentity != nil }
    var needsTelegramUsername: Bool {
        mode == "telegram" && state == "username_required" && user?.account_id != nil && licenseExpiry != nil
    }
    var canUseCommunities: Bool {
        canChat && (licenseKind == .exclusive ||
                    (licenseKind == .timed && content_policy == "since_activation_all_v1"))
    }
    var licenseExpiry: Double? { expires_at ?? user?.license_expires_at }
    var canRenewTimedLicense: Bool {
        guard canChat, licenseKind == .timed, let expiry = licenseExpiry, let now = server_time,
              expiry.isFinite, now.isFinite else { return false }
        return expiry > now
    }
    var canActivate: Bool {
        mode == "telegram" && state == "unassigned" && user != nil && user?.account_id == nil &&
        hasContentContract && license_kind == nil && content_policy == nil && content_scope == nil
    }
    var waitingTitle: String {
        if mode != "telegram" || state == "unconfigured" { return "等待服务器配置" }
        if needsTelegramUsername { return "设置用户名" }
        if canActivate { return hasReservedAccount ? "专属账号待续期" : "激活使用权限" }
        if state == "policy_pending" { return "正在准备数据范围" }
        if !hasContentContract || (state == "ready" && !canChat) { return "等待账号确认" }
        return "等待账号就绪"
    }
    var waitingDetail: String {
        if mode != "telegram" || state == "unconfigured" {
            return "服务器尚未启用真实 Telegram 服务，请等待管理员完成后台配置后刷新。"
        }
        if needsTelegramUsername { return "请在设置中设置用户名。" }
        if canActivate { return hasReservedAccount ? "你的专属账号归属仍有效，请在设置中绑定新卡密继续使用。" : "请在设置中绑定卡密，开通后按卡类型使用相应的数据范围。" }
        if state == "policy_pending" { return "服务器正在准备当前卡密的数据范围，完成后即可使用，请稍后刷新。" }
        if !hasContentContract || (state == "ready" && !canChat) { return "服务器尚未确认当前卡密的数据范围，请联系管理员更新服务后刷新。" }
        return detail ?? "账号尚未准备完成，请等待管理员处理后刷新。"
    }
}
struct Chat: Decodable, Identifiable {
    let id: String
    let title: String
    let last_message: String
    let unread_count: Int
    var is_pinned: Bool?
    var is_archived: Bool? = nil
    var is_channel: Bool? = nil
    var is_group: Bool? = nil
    var can_send: Bool? = nil
    var isChannel: Bool { is_channel == true }
    var isGroup: Bool { !isChannel && (is_group ?? id.hasPrefix("-")) }
    // Channels require an explicit permission result from the community
    // details endpoint. A chat-list preview alone cannot grant posting.
    var canCompose: Bool { isChannel ? can_send == true : can_send != false }
    var isPinned: Bool { is_pinned == true }
    var isArchived: Bool { is_archived == true }
    init(id: String, title: String, last_message: String, unread_count: Int, is_pinned: Bool? = nil) {
        self.id = id; self.title = title; self.last_message = last_message
        self.unread_count = unread_count; self.is_pinned = is_pinned
    }
}
struct Message: Decodable, Identifiable {
    let id: String
    let chat_id: String
    let text: String
    let outgoing: Bool
    let date: Double
    let status: String?
    let is_read: Bool?
    let sticker: Sticker?
    let emoji_only: Bool?
    let sender: Contact?
    let reply: MessageQuote?
    let entities: [RichEntity]?
    let media: MessageMedia?
    var reactions: [MessageReaction]? = nil
    var edit_kind: String? = nil
    var edited: Bool? = nil
    var forwarded: Bool? = nil
    var topic_id: Int? = nil
    var bot_keyboard: BotKeyboard? = nil
    init(id: String, chat_id: String, text: String, outgoing: Bool, date: Double, status: String?,
         is_read: Bool? = nil, sticker: Sticker? = nil, emoji_only: Bool? = nil,
         sender: Contact? = nil, reply: MessageQuote? = nil,
         entities: [RichEntity]? = nil, media: MessageMedia? = nil) {
        self.id = id; self.chat_id = chat_id; self.text = text; self.outgoing = outgoing
        self.date = date; self.status = status; self.is_read = is_read; self.sticker = sticker
        self.emoji_only = emoji_only
        self.sender = sender; self.reply = reply; self.entities = entities; self.media = media
    }
    var snippet: String {
        if let label = media?.title, !label.isEmpty { return label }
        if let sticker = sticker { return sticker.emoji + " 贴纸" }
        return text.isEmpty ? "消息" : String(text.prefix(160))
    }
}
struct MessageQuote: Decodable {
    let id: String
    let text: String
    let sender_name: String?
}
struct RichEntity: Decodable {
    let offset: Int
    let length: Int
    var type: String? = nil
    var url: String? = nil
    var user_id: String? = nil
    var sticker_id: String? = nil
}
struct TelegramInvite: Decodable {
    let title: String
    let description: String?
    let member_count: Int?
    let is_channel: Bool
    let chat_id: String?
}
struct TelegramDestination: Decodable {
    let chat: Chat?
    let preview: TelegramInvite?
    let message_id: String?
    let pending: Bool?
}
struct Community: Decodable {
    let chat: Chat
    let title: String
    let description: String?
    let username: String?
    let member_count: Int?
    let online_count: Int?
    let is_channel: Bool
    let is_group: Bool
    let is_forum: Bool?
    let is_member: Bool
    let can_send: Bool
    let can_join: Bool
}
struct GroupMembers: Decodable { let members: [Contact] }
struct DraftMention: Equatable {
    let offset: Int
    let token: String
    let userID: String
    var length: Int { token.utf16.count }
    var body: [String: Any] { ["offset": offset, "length": length, "user_id": userID] }
    // Keep selected identities on edits outside the mention. Editing the mention
    // itself turns it into ordinary text and never transfers an ID to new text.
    func edited(range: NSRange, replacement: String) -> DraftMention? {
        if NSMaxRange(range) <= offset {
            return DraftMention(offset: offset + replacement.utf16.count - range.length, token: token, userID: userID)
        }
        return range.location >= offset + length ? self : nil
    }
    func matches(_ text: String) -> Bool {
        offset >= 0 && offset <= text.utf16.count && length <= text.utf16.count - offset &&
            (text as NSString).substring(with: NSRange(location: offset, length: length)) == token
    }
}
struct MessageMedia: Decodable {
    let kind: String
    let title: String
    let detail: String?
    let url: String?
    let size: Int?
    let filename: String?
    let duration: Int?
    let preview: String?
    var mini_preview: String? = nil
    let file: String?
    let options: [String]?
    let poll_options: [PollOption]?
    let poll_closed: Bool?
    let poll_multiple: Bool?
    let poll_quiz: Bool?
    let instant_view_version: Int?
    let protected: Bool?
    let spoiler: Bool?
    let has_text: Bool?

    init(kind: String, title: String = "", detail: String? = nil, url: String? = nil,
         size: Int? = nil, filename: String? = nil, duration: Int? = nil,
         preview: String? = nil, mini_preview: String? = nil, file: String? = nil, options: [String]? = nil,
         poll_options: [PollOption]? = nil, poll_closed: Bool? = nil,
         poll_multiple: Bool? = nil, poll_quiz: Bool? = nil,
         instant_view_version: Int? = nil,
         protected: Bool? = nil, spoiler: Bool? = nil, has_text: Bool? = nil) {
        self.kind = kind; self.title = title; self.detail = detail; self.url = url
        self.size = size; self.filename = filename; self.duration = duration
        self.preview = preview; self.mini_preview = mini_preview; self.file = file; self.options = options
        self.poll_options = poll_options; self.poll_closed = poll_closed
        self.poll_multiple = poll_multiple; self.poll_quiz = poll_quiz
        self.instant_view_version = instant_view_version
        self.protected = protected; self.spoiler = spoiler; self.has_text = has_text
    }
}
struct PollOption: Decodable, Identifiable {
    let id: Int
    let text: String
    let is_chosen: Bool
    let percentage: Int?
}
/// The id is stable across retries of this exact file, caption and reply.
struct OutgoingAttachment: Identifiable {
    let id = UUID()
    let kind: String
    let data: Data
    let filename: String
    let mime: String
    let width: Int
    let height: Int
    let duration: Int

    init(kind: String, data: Data, filename: String, mime: String,
         width: Int = 0, height: Int = 0, duration: Int = 0) {
        self.kind = kind
        self.data = data
        self.filename = filename
        self.mime = mime
        self.width = width
        self.height = height
        self.duration = duration
    }
}

struct MessageReaction: Decodable {
    let emoji: String
    let count: Int
    let chosen: Bool
}
struct ActionResult: Decodable {
    let ok: Bool
    let ids: [String]?
    let chat: Chat?
    let pending: Bool?
    let message_id: String?
    let text: String?
}
struct ChunkResult: Decodable { let ok: Bool; let next_offset: Int }
struct MediaRangeReply: Decodable {
    let token: String
    let size: Int
    let offset: Int
    let data: String
}


struct Sticker: Decodable, Identifiable {
    let id: String
    let emoji: String
    let image: String?
    var animated: Bool? = nil
}
struct StickerReply: Decodable {
    let stickers: [Sticker]
    let sources: [String]?
}
struct StickerSetSummary: Decodable, Identifiable {
    let id: String
    let title: String
    let name: String
    let size: Int
    let installed: Bool
    let archived: Bool
}
struct StickerSetsReply: Decodable {
    let source: String
    let sets: [StickerSetSummary]
    let has_more: Bool
    let next_offset: Int?
    let next_cursor: String?
    let truncated: Bool?
}
struct StickerSetDetailReply: Decodable {
    let `set`: StickerSetSummary
    let stickers: [Sticker]
    let has_more: Bool
    let next_offset: Int?
}
struct ReactionChoice: Decodable, Identifiable {
    let kind: String
    let emoji: String?
    let token: String?
    let needs_premium: Bool
    var id: String { kind + ":" + (emoji ?? token ?? "") }
    private enum CodingKeys: String, CodingKey {
        case kind, emoji, needs_premium
        case token = "id"
    }
}
struct ReactionCatalog: Decodable {
    let allow_custom_emoji: Bool
    let are_tags: Bool
    let unavailable: Bool
    let top_reactions: [ReactionChoice]
    let recent_reactions: [ReactionChoice]
    let popular_reactions: [ReactionChoice]
}
struct StickerImageReply: Decodable {
    let image: String?
    var animated: Bool? = nil
    var repaint: Bool? = nil
}
struct AvatarReply: Decodable { let avatar: String? }
struct ProfileReply: Decodable {
    let user: Contact
    let bio: String?
    let avatar: String?
    var bio_links: [RichEntity]? = nil
}
enum ProfileSource: Hashable {
    case contact(String)
    case chat(String)
    case username(String, String)
    case handle(String)
    case member(String, String)

    var body: [String: Any] {
        switch self {
        case .contact(let id): return ["user_id": id]
        case .chat(let id): return ["chat_id": id]
        case .username(let name, let id): return ["username": name, "expected_user_id": id]
        case .handle(let name): return ["username": name]
        case .member(let chat, let user): return ["chat_id": chat, "user_id": user]
        }
    }
    func accepts(_ user: Contact) -> Bool {
        switch self {
        case .contact(let id): return id == user.id
        case .chat: return true // The server resolves the private peer from the chat.
        case .username(let name, let id): return user.id == id && user.username?.lowercased() == name.lowercased()
        case .handle(let name): return user.username?.lowercased() == name.lowercased()
        case .member(_, let id): return user.id == id
        }
    }
}
struct ChatsReply: Decodable { let chats: [Chat] }
struct Contact: Decodable, Identifiable {
    let id: String
    let display_name: String
    let username: String?
    var status: String? = nil
    var online: Bool? = nil
    var blocked: Bool? = nil
    var handle: String { username.map { "@" + $0 } ?? display_name }
}
struct ContactsReply: Decodable { let contacts: [Contact] }
struct BlockedContactsReply: Decodable {
    let contacts: [Contact]
    let next_offset: Int?
}
struct ContactAddReply: Decodable { let contact: Contact }
struct ContactChatReply: Decodable { let chat: Chat }
struct MessagesReply: Decodable { let messages: [Message]; let has_more: Bool }
struct MessageWatchReply: Decodable {
    let changed: Bool
    let fingerprint: String
    let messages: [Message]?
    let has_more: Bool?
}
struct SharedMediaPage: Decodable {
    let messages: [Message]
    let has_more: Bool
    let next_before: String?
}
struct ForumTopicOffset: Decodable {
    let offset_date: Int
    let offset_message_id: String
    let offset_topic_id: Int
}
struct ForumTopic: Decodable, Identifiable {
    let id: Int
    let name: String
    let is_general: Bool
    let is_closed: Bool
    let unread_count: Int
    let last_message: String
}
struct ForumTopicsReply: Decodable {
    let topics: [ForumTopic]
    let next_offset: ForumTopicOffset?
}
struct BotKeyboardButton: Decodable, Identifiable {
    let text: String
    let kind: String
    let row: Int
    let column: Int
    let url: String?
    let value: String?
    var id: String { "\(row):\(column)" }
}
struct BotKeyboard: Decodable {
    let kind: String
    let rows: [[BotKeyboardButton]]
}
struct BotCommand: Decodable, Identifiable {
    let command: String
    let description: String
    var id: String { command }
}
struct BotCommandsReply: Decodable { let commands: [BotCommand] }
struct BotCallbackReply: Decodable {
    let ok: Bool
    let text: String
    let show_alert: Bool
    let url: String?
}
struct InlineBotResult: Decodable, Identifiable {
    let token: String
    let kind: String
    let title: String
    let description: String
    var id: String { token }
}
struct InlineBotReply: Decodable {
    let results: [InlineBotResult]
    let next_offset: String
}
struct InstantViewBlock: Decodable {
    let kind: String
    let text: String
}
struct InstantViewReply: Decodable {
    let url: String
    let title: String
    let blocks: [InstantViewBlock]
    let truncated: Bool
    let is_full: Bool
}
struct GroupMember: Decodable, Identifiable {
    let id: String
    let display_name: String
    let username: String?
    let role: String
    let status: String?
    let online: Bool?
    var handle: String? { username.map { "@" + $0 } }
    var roleTitle: String {
        switch role {
        case "owner": return "群主"
        case "admin": return "管理员"
        case "restricted": return "已禁言"
        case "banned": return "已移出"
        default: return "成员"
        }
    }
}
struct GroupMemberPage: Decodable {
    let members: [GroupMember]
    let next_offset: Int?
    let has_more: Bool
}
struct GroupAdminCapabilities: Decodable {
    let can_moderate: Bool
    let actions: [String]
}
struct GroupMemberStatusReply: Decodable {
    let ok: Bool
    let role: String
}
struct FolderSnapshot: Decodable {
    let folders: [FolderEntry]
    let main_position: Int
    let tags_enabled: Bool
}
struct FolderEntry: Decodable, Identifiable, Equatable {
    let id: Int
    let name: String
    let icon: String?
    let is_shareable: Bool
}
struct FolderChatsReply: Decodable {
    let folder_id: Int
    let chats: [Chat]
    let loading: Bool
}
typealias TelegramFoldersReply = FolderSnapshot
typealias TelegramFolderChatsReply = FolderChatsReply
struct FolderMutationReply: Decodable {
    let ok: Bool
    let folder_id: Int?
    let pending_refresh: Bool?
}
struct FolderCreateDraft: Equatable {
    var name = ""
    var icon = "Custom"
    var includeContacts = false
    var includeNonContacts = false
    var includeBots = false
    var includeGroups = false
    var includeChannels = false
    var excludeMuted = false
    var excludeRead = false
    var excludeArchived = false
    var includedChatIDs = Set<String>()
    var canSubmit: Bool {
        name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !name.isEmpty && name.utf16.count <= 12 &&
        (includeContacts || includeNonContacts || includeBots || includeGroups ||
         includeChannels || !includedChatIDs.isEmpty)
    }
}
struct SearchMessage: Decodable, Identifiable {
    let chat: Chat
    let message: Message
    var id: String { chat.id + ":" + message.id }
}
struct PublicChat: Decodable, Identifiable {
    let id: String
    let title: String
    let username: String
    let is_channel: Bool
    let is_group: Bool
}
struct SearchReply: Decodable {
    let contacts: [Contact]
    let chats: [Chat]
    let messages: [SearchMessage]
    let public_user: Contact?
    let public_users: [Contact]?
    let public_chats: [PublicChat]?
    let has_more: Bool
    let next_cursor: String?
    let partial: Bool
}
struct SearchContextReply: Decodable {
    let chat: Chat
    let messages: [Message]
    let message_id: String
}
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
    let code: String?
    init(status: Int, message: String, code: String? = nil) {
        self.status = status; self.message = message; self.code = code
    }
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
        if path.range(of: "^v1/chats/-?[0-9]{1,16}/messages/watch(\\?known=[0-9a-f]{64})?$",
                      options: .regularExpression) != nil {
            // Server waits at most 15 seconds; a stalled connection must
            // return control to the foreground refresh fallback.
            request.timeoutInterval = 25
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .withoutEscapingSlashes)
        }
        let session = try sessionForRequest()
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, message: "服务器响应无效。") }
        guard (200..<300).contains(http.statusCode) else {
            let detail = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw APIError(status: http.statusCode, message: detail?.error.message ?? "服务器请求失败（\(http.statusCode)）。", code: detail?.error.code)
        }
        // A loaded message page can exceed 2 MiB with long Telegram text even
        // after inline media previews are bounded. This also covers an older
        // page with a validated before cursor; other endpoints keep 2 MiB.
        let messagePage = method == "GET" && (path.range(
            of: "^v1/chats/-?[0-9]{1,16}/messages\\?(before=[1-9][0-9]{0,15}&)?limit=([1-9][0-9]{0,2})$",
            options: .regularExpression) != nil || path.range(
            of: "^v1/chats/-?[0-9]{1,16}/messages/watch(\\?known=[0-9a-f]{64})?$",
            options: .regularExpression) != nil)
        guard data.count <= (messagePage ? 8 : 2) * 1024 * 1024 else {
            throw APIError(status: 0, message: "服务器响应过大。")
        }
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
