import Foundation

func payload(mode: String?, state: String, assigned: Bool) -> [String: Any] {
    var user: [String: Any] = ["id": "fixture", "username": "fixture", "reserved_account_id": NSNull()]
    if assigned { user["account_id"] = "tg_fixture" }
    var value: [String: Any] = ["state": state, "user": user,
        "license_kind": assigned ? "exclusive" as Any : NSNull(),
        "content_policy": assigned ? "telegram_full" as Any : NSNull(),
        "content_scope": assigned ? "opaque/scope-a" as Any : NSNull()]
    if let mode = mode { value["mode"] = mode }
    return value
}
func decode(_ value: [String: Any]) throws -> AuthReply {
    try JSONDecoder().decode(AuthReply.self, from: JSONSerialization.data(withJSONObject: value))
}
var checked = 0
func check(_ condition: Bool, _ label: String) {
    precondition(condition, label); checked += 1
}
for mode in [nil, "", "demo", "unconfigured", "unknown"] as [String?] {
    for state in ["ready", "unassigned", "unsupported", "loading"] {
        let value = try decode(payload(mode: mode, state: state, assigned: true))
        check(!value.canChat && !value.canActivate && value.waitingTitle == "等待服务器配置", "non-Telegram responses stay blocked")
    }
}
let readyPayload = payload(mode: "telegram", state: "ready", assigned: true)
let ready = try decode(readyPayload)
check(ready.canChat && !ready.canActivate && ready.licenseKind == .exclusive, "exclusive full policy permits ready content")
check(ready.canUseCommunities, "exclusive card permits supported community routes")
let noAccount = try decode(payload(mode: "telegram", state: "ready", assigned: false))
check(!noAccount.canChat && !noAccount.canActivate, "ready without current use right denied")
let unassignedPayload = payload(mode: "telegram", state: "unassigned", assigned: false)
let unassigned = try decode(unassignedPayload)
check(!unassigned.canChat && unassigned.canActivate, "explicit null contract permits unassigned activation")
var usernameRequired = unassignedPayload
usernameRequired["state"] = "username_required"
usernameRequired["user"] = ["id": "fixture", "username": "fixture", "account_id": "tg_fixture", "license_expires_at": 2000.0]
usernameRequired["expires_at"] = 2000.0
usernameRequired["suggested_username"] = "bridgegram_user"
let pendingUsername = try decode(usernameRequired)
check(pendingUsername.needsTelegramUsername && !pendingUsername.canChat && !pendingUsername.canActivate,
      "bound card starts its term but blocks content until Telegram username is set")
check(pendingUsername.suggested_username == "bridgegram_user" && pendingUsername.waitingTitle == "设置 Telegram 用户名",
      "pending Telegram username survives an auth refresh")
for state in ["unsupported", "loading", "closed", "waiting_account", "unconfigured", "policy_pending"] {
    let value = try decode(payload(mode: "telegram", state: state, assigned: true))
    check(!value.canChat && !value.canActivate, "nonready state denied: " + state)
}
var timedPayload = readyPayload
timedPayload["license_kind"] = "timed"; timedPayload["content_policy"] = "explicit_contacts_v1"
let timed = try decode(timedPayload)
check(timed.canChat && timed.licenseKind == .timed, "timed isolated policy permits ready content")
check(!timed.canUseCommunities, "legacy timed card cannot enter out-of-scope communities")
check(timed.contentIdentity != ready.contentIdentity, "card kind and policy are part of content identity")
var allIncomingTimed = timedPayload
allIncomingTimed["content_policy"] = "since_activation_all_v1"
allIncomingTimed["telegram_username"] = "bridgegram_user"
let newTimed = try decode(allIncomingTimed)
check(newTimed.canChat && newTimed.licenseKind == .timed, "new timed policy permits current-period incoming messages")
check(newTimed.canUseCommunities, "new timed card can enter its scoped groups and channels")
check(newTimed.telegram_username == "bridgegram_user", "current Telegram handle decodes for settings")
check(newTimed.contentIdentity != timed.contentIdentity, "new timed policy replaces old isolated content identity")
var previousTimed = timedPayload; previousTimed["content_policy"] = "since_activation"
check(try !decode(previousTimed).canChat, "previous broad timed policy fails closed")
var renewableTimed = timedPayload; renewableTimed["expires_at"] = 2000; renewableTimed["server_time"] = 1000
check(try decode(renewableTimed).canRenewTimedLicense, "active timed card can renew")
check(!timed.canRenewTimedLicense, "missing expiry metadata cannot enable renewal")
var expiredTimed = renewableTimed; expiredTimed["expires_at"] = 1000
check(try !decode(expiredTimed).canRenewTimedLicense, "expired timed card cannot renew")
var renewableExclusive = readyPayload; renewableExclusive["expires_at"] = 2000; renewableExclusive["server_time"] = 1000
check(try !decode(renewableExclusive).canRenewTimedLicense, "exclusive card has no timed renewal entry")
check(!unassigned.canRenewTimedLicense, "unassigned user cannot renew a nonexistent lease")
var changedScope = readyPayload; changedScope["content_scope"] = "opaque/scope-b"
check(try decode(changedScope).contentIdentity != ready.contentIdentity, "scope change invalidates content identity")
for key in ["license_kind", "content_policy", "content_scope"] {
    var missing = readyPayload; missing.removeValue(forKey: key)
    let value = try decode(missing)
    check(!value.canChat && !value.canActivate && !value.hasContentContract, "missing contract field denied: " + key)
    var missingUnassigned = unassignedPayload; missingUnassigned.removeValue(forKey: key)
    check(try !decode(missingUnassigned).canActivate, "legacy activation contract denied: " + key)
    var malformed = readyPayload; malformed[key] = ["unexpected": true]
    let invalid = try decode(malformed)
    check(!invalid.canChat && !invalid.hasContentContract, "malformed metadata decodes into denial: " + key)
}
for (key, value) in [("license_kind", "unknown"), ("content_policy", "unknown"),
                     ("content_scope", ""), ("content_scope", " \n"),
                     ("content_policy", "explicit_contacts_v1")] {
    var invalid = readyPayload; invalid[key] = value
    check(try !decode(invalid).canChat, "unknown, blank or mismatched policy denied")
}
var mismatchedTimed = timedPayload; mismatchedTimed["content_policy"] = "telegram_full"
check(try !decode(mismatchedTimed).canChat, "timed card cannot request full Telegram history")
var oldReady = readyPayload
for key in ["license_kind", "content_policy", "content_scope"] { oldReady.removeValue(forKey: key) }
check(try !decode(oldReady).canChat, "old ready response fails closed")
var reserved = unassignedPayload
reserved["user"] = ["id": "fixture", "username": "fixture", "account_id": NSNull(), "reserved_account_id": "owned-account"]
let renewal = try decode(reserved)
check(renewal.canActivate && !renewal.canChat && renewal.hasReservedAccount, "reserved ownership permits renewal but grants no content access")
var pending = readyPayload
pending["state"] = "policy_pending"
pending["license_kind"] = NSNull(); pending["content_policy"] = NSNull(); pending["content_scope"] = NSNull()
let preparing = try decode(pending)
check(!preparing.canChat && !preparing.canActivate && preparing.waitingTitle == "正在准备数据范围", "baseline preparation remains waiting")
print("PASS: \(checked) decoded service and content-policy checks")

let legacyChat = try JSONDecoder().decode(Chat.self, from: Data(#"{"id":"10","title":"Chat","last_message":"","unread_count":0}"#.utf8))
precondition(!legacyChat.isPinned, "missing optional pin flag defaults to unpinned")
let pinnedChat = try JSONDecoder().decode(Chat.self, from: Data(#"{"id":"10","title":"Chat","last_message":"","unread_count":0,"is_pinned":true}"#.utf8))
precondition(pinnedChat.isPinned, "pin flag decodes from server response")
let unpinnedChat = try JSONDecoder().decode(Chat.self, from: Data(#"{"id":"10","title":"Chat","last_message":"","unread_count":0,"is_pinned":false}"#.utf8))
precondition(!unpinnedChat.isPinned, "false pin flag remains unpinned")
print("PASS: 3 decoded chat pin metadata checks")

let searchJSON = #"{"contacts":[{"id":"9007199254740991","display_name":"好友","username":null}],"chats":[],"messages":[],"has_more":true,"next_cursor":"opaque-cursor","partial":true}"#
let decodedSearch = try JSONDecoder().decode(SearchReply.self, from: Data(searchJSON.utf8))
precondition(decodedSearch.contacts[0].id == "9007199254740991", "search keeps precise numeric IDs as strings")
precondition(decodedSearch.public_user == nil && decodedSearch.partial && decodedSearch.next_cursor == "opaque-cursor", "optional public result and partial cursor decode")
let missingSearchContract = #"{"contacts":[],"chats":[],"messages":[]}"#
precondition((try? JSONDecoder().decode(SearchReply.self, from: Data(missingSearchContract.utf8))) == nil, "search paging contract must be explicit")
let searchChat = Chat(id: "10", title: "Fixture", last_message: "", unread_count: 0)
let otherSearchChat = Chat(id: "11", title: "Other", last_message: "", unread_count: 0)
let searchMessage = Message(id: "101", chat_id: "10", text: "Text", outgoing: false, date: 1, status: nil)
precondition(SearchMessage(chat: searchChat, message: searchMessage).id != SearchMessage(chat: otherSearchChat, message: searchMessage).id,
             "message hit identity includes chat to avoid cross-chat collisions")
print("PASS: 4 decoded search contract checks")
let receipt = try JSONDecoder().decode(Message.self, from: Data(#"{"id":"4","chat_id":"10","date":1,"text":"","outgoing":true,"status":"sent","is_read":false,"sticker":{"id":"sample","emoji":"🙂"}}"#.utf8))
precondition(receipt.is_read == false && receipt.sticker?.emoji == "🙂")
precondition(searchMessage.is_read == nil && searchMessage.sticker == nil)
print("PASS: 2 decoded receipt and sticker checks")
let exampleChannel = try JSONDecoder().decode(Chat.self, from: Data(#"{"id":"-501","title":"News","last_message":"","unread_count":2,"is_group":false,"is_channel":true,"can_send":false}"#.utf8))
precondition(exampleChannel.isChannel && !exampleChannel.canCompose && !exampleChannel.isGroup)
let rich = try JSONDecoder().decode(Message.self, from: Data(#"{"id":"100","chat_id":"-500","text":"🦊@abc","outgoing":false,"date":42,"sender":{"id":"8","display_name":"Chen"},"entities":[{"offset":2,"length":4,"type":"mention"}],"reply":{"id":"80","text":"原文"},"media":{"kind":"link","title":"News"}}"#.utf8))
precondition(rich.sender?.display_name == "Chen" && rich.reply?.id == "80" && rich.media?.kind == "link" && rich.entities?.first?.offset == 2)
let mark = DraftMention(offset:2,token:"@abc",userID:"7")
precondition(mark.matches("🦊@abc") && !mark.matches("@abc"))
precondition(mark.edited(range:NSRange(location:0,length:0),replacement:"🦊")?.matches("🦊🦊@abc") == true)
precondition(mark.edited(range:NSRange(location:3,length:1),replacement:"Z") == nil)
print("PASS: 5 decoded community, entity, media and UTF-16 mention checks")


let changed = try JSONDecoder().decode(Message.self, from: Data(#"{"id":"44","chat_id":"10","text":"hello","outgoing":true,"date":1,"edit_kind":"text","forwarded":true,"edited":true,"reactions":[{"emoji":"👍","count":2,"chosen":true}]}"#.utf8))
precondition(changed.edited == true && changed.forwarded == true && changed.edit_kind == "text")
precondition(changed.reactions?.first?.count == 2 && changed.reactions?.first?.chosen == true)
let animated = try JSONDecoder().decode(Sticker.self, from: Data(#"{"id":"sample","emoji":"👍","animated":true}"#.utf8))
precondition(animated.animated == true)
let part = try JSONDecoder().decode(ChunkResult.self, from: Data(#"{"ok":true,"next_offset":196608}"#.utf8))
precondition(part.ok && part.next_offset == 192 * 1024)
print("PASS: 4 decoded editing, reactions, motion stickers and upload checks")
