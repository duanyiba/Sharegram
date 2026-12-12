import Foundation

func reply(mode: String?, state: String, assigned: Bool) throws -> AuthReply {
    var user: [String: Any] = ["id": "fixture", "username": "fixture"]
    if assigned { user["account_id"] = "tg_fixture" }
    var value: [String: Any] = ["state": state, "user": user]
    if let mode = mode { value["mode"] = mode }
    return try JSONDecoder().decode(AuthReply.self, from: JSONSerialization.data(withJSONObject: value))
}

var checked = 0
for mode in [nil, "", "demo", "unconfigured", "unknown"] as [String?] {
    for state in ["ready", "unassigned", "unsupported", "loading"] {
        let value = try reply(mode: mode, state: state, assigned: true)
        precondition(!value.canChat && !value.canActivate)
        precondition(value.waitingTitle == "等待服务器配置")
        checked += 1
    }
}
let ready = try reply(mode: "telegram", state: "ready", assigned: true)
precondition(ready.canChat && !ready.canActivate)
let noAccount = try reply(mode: "telegram", state: "ready", assigned: false)
precondition(!noAccount.canChat && !noAccount.canActivate)
let unassigned = try reply(mode: "telegram", state: "unassigned", assigned: false)
precondition(!unassigned.canChat && unassigned.canActivate)
for state in ["unsupported", "loading", "closed", "waiting_account", "unconfigured"] {
    let value = try reply(mode: "telegram", state: state, assigned: true)
    precondition(!value.canChat && !value.canActivate)
    checked += 1
}
print("PASS: \(checked + 3) service state fixtures; non-Telegram responses cannot enable chat or activation")
