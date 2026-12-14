#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
artifact_dir="$1"
build_root="$2"
device="$(python3 - "$build_root/simulator-selection.json" <<'PY'
import json, sys
selection = json.load(open(sys.argv[1]))
assert selection['standard']['udid'] == selection['compact']['udid']
assert selection['compact_device_tested'] is False
print(selection['standard']['udid'])
PY
)"
simctl_bounded() {
  python3 - "$@" <<'PY'
import subprocess, sys
args = sys.argv[1:]
limit = 90 if args[0] in ('bootstatus', 'install') else 45
try:
    result = subprocess.run(['xcrun', 'simctl', *args], timeout=limit)
except subprocess.TimeoutExpired:
    print(f'simctl {args[0]} exceeded {limit} seconds', file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode)
PY
}
cleanup() {
  python3 - "$device" "$artifact_dir" <<'PY'
from pathlib import Path
import json, subprocess, sys
device, artifacts = sys.argv[1:]
results = []
for action in ('shutdown', 'delete'):
    try:
        result = subprocess.run(['xcrun', 'simctl', action, device], capture_output=True, text=True, timeout=45)
        results.append({'device': device, 'action': action, 'returncode': result.returncode,
                        'stderr': result.stderr[-500:]})
    except subprocess.TimeoutExpired:
        results.append({'device': device, 'action': action, 'timeout_seconds': 45})
(Path(artifacts)/'fixture-cleanup.json').write_text(json.dumps(results, indent=2), encoding='utf-8')
PY
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
simctl_bounded help io > "$artifact_dir/fixture-simctl-io-help.txt" 2>&1

# This separate simulator-only host renders the real views with isolated data.
# It never modifies the production target, calls login, or saves a real token.
python3 - "$PWD" "$build_root" <<'PY'
from pathlib import Path
import hashlib, shutil, sys
source, build = map(Path, sys.argv[1:])
target = build/'FixtureProject'
target.mkdir(exist_ok=False)
for name in ('BridgeChat','BridgeChat.xcodeproj'):
    shutil.copytree(source/name, target/name)
original = (source/'BridgeChat/BridgeChatApp.swift').read_text('utf-8')
prefix, views = original.split('struct RootScreen: View {', 1)
assert '@main @MainActor struct BridgeChatApp' in prefix
marker = '@State private var tab: MainTab = .chats'
assert views.count(marker) == 1
chat_appearance = '.onAppear { viewIsActive = true }\n        .onDisappear {\n            viewIsActive = false; visibleLifecycle = UUID(); store.replaceVisible([])'
assert views.count(chat_appearance) == 1
assert views.count('let result = try await store.loadStickers(animated: choice == 2)') == 1
assert views.count('@State private var choice = 0') == 1
views = views.replace(marker, '@State private var tab: MainTab = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN", default: ""].contains("settings") ? .settings : ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN", default: ""].contains("contacts") ? .contacts : .chats')
# Override only the fixture target. The shipping app has no fixture hooks.
views = views.replace('@State private var showingStickers = false', '@State private var showingStickers = ["chat-stickers", "chat-emoji"].contains(ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] ?? "")')
views = views.replace('@State private var choice = 0', '@State private var choice = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-stickers" ? 1 : 0')
views = views.replace('let result = try await store.loadStickers(animated: choice == 2)', 'let result = try FixtureApp.samples()')
views = views.replace('let result = try await store.profile(source)', 'let result = try FixtureApp.person()')
views = views.replace('let data = try? await store.avatar(source)', 'let data = FixtureApp.photo(source)')
views = views.replace('return try await store.loadMedia(message, variant: variant)', 'return FixtureApp.previewPhoto()')
views = views.replace('try await store.community(chat.id)', 'try FixtureApp.group()')
views = views.replace('try? await store.community(chat.id)', 'try? FixtureApp.group()')
views = views.replace('try await store.groupMembers(chat.id, query: query)', 'try FixtureApp.members()')
views = views.replace('try await store.groupMembers(chat.id, query: String(token.dropFirst()))', 'try FixtureApp.members()')
views = views.replace('@State private var text = ""\n    @State private var composerFocused', '@State private var text = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-mentions" ? "收到 @" : ""\n    @State private var composerFocused')
views = views.replace('@State private var cursor = 0', '@State private var cursor = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-mentions" ? 4 : 0')
views = views.replace('@State private var activationFailure: String?', '@State private var activationFailure: String? = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "settings-unbound-failed" ? "暂无可用的已授权账号，卡密未消耗。请稍后重试或联系管理员。" : nil')
views = views.replace('@State private var selection: ComposerSelection?', '@State private var selection: ComposerSelection? = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-compose" ? (try? ComposerReader.photo(UIImage(data: FixtureApp.picture("🌅"))!)) : nil')
views = views.replace('@State private var selecting = false', '@State private var selecting = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-multi"')
views = views.replace('@State private var selectedIDs = Set<String>()', '@State private var selectedIDs = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-multi" ? Set(["2","4"]) : Set<String>()')
views = views.replace(chat_appearance, '''.onAppear {
            viewIsActive = true
            let screen = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] ?? ""
            if screen == "chat-edit" { DispatchQueue.main.async { startEditing(store.messages[1]) } }
            if screen == "chat-delete-confirm" { DispatchQueue.main.async { requestDelete([store.messages[1]]) } }
        }
        .onDisappear {
            viewIsActive = false; visibleLifecycle = UUID(); store.replaceVisible([])''')
host = r'''import SwiftUI
import UIKit
@main @MainActor struct FixtureApp: App {
    @StateObject private var store: SessionStore
    static func picture(_ text: String) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 96, height: 96)).pngData { _ in
            (text as NSString).draw(at: CGPoint(x: 5, y: 2), withAttributes: [.font: UIFont.systemFont(ofSize: 76)])
        }
    }
    static func previewPhoto() -> Data {
        let screen = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] ?? ""
        let size = screen == "chat-photo-portrait" ? CGSize(width: 80, height: 180) :
            screen == "chat-photo-landscape" ? CGSize(width: 180, height: 80) : CGSize(width: 96, height: 96)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            context.cgContext.setFillColor(UIColor.systemOrange.cgColor)
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            ("🌅" as NSString).draw(at: CGPoint(x: 3, y: 2),
                                    withAttributes: [.font: UIFont.systemFont(ofSize: min(size.width, size.height) * 0.8)])
        }
    }
    static func photo(_ source: ProfileSource) -> Data? {
        if case .username = source { return picture("🌅") }
        return nil
    }
    static func person() throws -> ProfileReply {
        ProfileReply(user: Contact(id:"7", display_name:"林晓", username:"lin_xiao",status:"在线",online:true),
                     bio:"喜欢看展、旅行和摄影。\n周末看展群 https://t.me/weekend_gallery\n摄影频道 @photo_daily", avatar:picture("🌅").base64EncodedString())
    }
    static func members() throws -> [Contact] {
        [Contact(id:"7",display_name:"林晓",username:"lin_xiao",status:"在线",online:true),
         Contact(id:"8",display_name:"陈晨",username:nil,status:"今天 10:18 上线",online:false),
         Contact(id:"9",display_name:"Alex",username:"alex_example",status:"最近上线",online:false)]
    }
    static func group() throws -> Community {
        var chat = Chat(id:"-500",title:"周末看展群",last_message:"展览手册",unread_count:0)
        let channel = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-channel"
        chat.is_channel = channel; chat.is_group = !channel; chat.can_send = !channel
        return Community(chat:chat,title:chat.title,description:"分享本周展览与活动信息。",username:"weekend_gallery",
                         member_count:128,online_count:nil,is_channel:channel,is_group:!channel,is_member:true,can_send:!channel,can_join:false)
    }
    static func samples() throws -> [Sticker] {
        ["🐳","🦊","🐱","🐼","🪼","🦁","🦄","🐸","🐙","🐯","🐣","🐨"].enumerated().map { index, symbol in
            Sticker(id:String(index), emoji:symbol, image:picture(symbol).base64EncodedString())
        }
    }
    init() {
        let fixture = SessionStore()
        let screen = ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN", default: "chats-light"]
        let unbound = screen.contains("unbound") || screen.contains("reserved")
        let timed = screen.contains("timed")
        let now = Date().timeIntervalSince1970
        let expiry: Any = unbound ? NSNull() : now + 30 * 86400
        let reserved: Any = screen.contains("reserved") || (!unbound && !timed) ? "fixture-account" : NSNull()
        let user: [String: Any] = ["id":"visual-fixture", "username":"界面验收", "account_id":unbound ? NSNull() : "fixture-account", "license_expires_at":expiry, "reserved_account_id":reserved]
        let auth: [String: Any] = ["state":unbound ? "unassigned" : "ready", "mode":"telegram", "user":user, "server_time":now, "expires_at":expiry,
            "license_kind":unbound ? NSNull() : (timed ? "timed" : "exclusive"),
            "content_policy":unbound ? NSNull() : (timed ? "explicit_contacts_v1" : "telegram_full"),
            "content_scope":unbound ? NSNull() : (timed ? "fixture-timed" : "fixture-exclusive")]
        fixture.auth = try! JSONDecoder().decode(AuthReply.self, from: JSONSerialization.data(withJSONObject: auth))
        fixture.phase = unbound ? .waiting : .ready
        let titles = ["产品交流", "周末计划", "设计笔记", "读书小组", "旅行清单", "工作备忘"]
        let previews = ["新界面已经整理好了，一起看看。", "周六下午见，地点稍后确认。", "留白和阅读体验都很重要。", "这周分享一本喜欢的书。", "把想去的地方慢慢记录下来。", "今天的事情已经处理完成。"]
        if !unbound {
            fixture.chats = titles.enumerated().map { index, title in
                Chat(id:String(10+index), title:title, last_message:previews[index], unread_count:index == 0 ? 3 : index == 3 ? 1 : 0, is_pinned:index == 0)
            }
            fixture.contacts = [
                Contact(id:"7", display_name:"林晓", username:"lin_xiao"),
                Contact(id:"8", display_name:"陈晨", username:nil),
                Contact(id:"9", display_name:"Alex", username:"alex_example")
            ]
        }
        if !unbound { fixture.contacts = try! Self.members() }
        if screen.hasPrefix("chat-") {
            fixture.chat = fixture.chats[0]
            fixture.messages = [
                Message(id:"1",chat_id:"10",text:"这次把会话列表和聊天页面都重新整理了。",outgoing:false,date:now-600,status:nil),
                Message(id:"2",chat_id:"10",text:"看到了，导航更轻，消息也更好读。",outgoing:true,date:now-550,status:"sent",is_read:true),
                Message(id:"3",chat_id:"10",text:"卡密绑定放在设置里，绑定后能直接看到到期时间。",outgoing:false,date:now-400,status:nil),
                Message(id:"4",chat_id:"10",text:"好的，我再试试多行输入和历史消息。",outgoing:true,date:now-300,status:"sent",is_read:false)
            ]
        }
        if screen == "chat-edit" { fixture.messages[1].edit_kind = "text" }
        if screen == "chat-photo-portrait" || screen == "chat-photo-landscape" {
            fixture.messages = [Message(id:"3",chat_id:"10",text:"",outgoing:false,date:now-420,status:"sent",
                                        media:MessageMedia(kind:"photo",title:"图片",preview:"fixture",file:"fixture"))]
        }
        if ["chat-mentions","chat-cards","chat-channel","chat-gallery"].contains(screen) {
            fixture.chat = try! Self.group().chat
            let person = fixture.contacts[0]
            let first = Message(id:"1",chat_id:"-500",text:"周末去看展吗？",outgoing:false,date:now-600,status:"sent",sender:person)
            let second = Message(id:"2",chat_id:"-500",text:"@lin_xiao 好的，周六见！",outgoing:true,date:now-550,status:"sent",is_read:true,
                                 reply:MessageQuote(id:"1",text:first.text,sender_name:"林晓"),entities:[RichEntity(offset:0,length:9,type:"mention_name",user_id:"7")])
            let photo = Message(id:"3",chat_id:"-500",text:"展厅入口",outgoing:false,date:now-420,status:"sent",
                                media:MessageMedia(kind:"photo",title:"图片",preview:"fixture",file:"fixture",has_text:true))
            let link = Message(id:"4",chat_id:"-500",text:"活动介绍",outgoing:false,date:now-340,status:"sent",
                              media:MessageMedia(kind:"link",title:"周末展览",detail:"一起看看新展览",url:"https://t.me/weekend_gallery",has_text:true))
            let doc = Message(id:"5",chat_id:"-500",text:"",outgoing:false,date:now-300,status:"sent",
                              media:MessageMedia(kind:"document",title:"展览手册.pdf",size:105490,file:"fixture"))
            fixture.messages = screen == "chat-mentions" ? [first,second] : screen == "chat-channel" ? [link,doc] : [photo,link,doc]
        }
        if screen == "chat-multi" || screen == "chat-light" {
            fixture.messages[1].edited = true
            fixture.messages[1].reactions = [MessageReaction(emoji:"👍",count:1,chosen:false)]
            fixture.messages[2].reactions = [MessageReaction(emoji:"❤",count:1,chosen:true)]
        }
        if screen.hasPrefix("search-") {
            fixture.searchQuery = screen == "search-empty" ? "没有匹配的关键词" : screen == "search-dark" ? "@new_friend" : "周末"
            if screen != "search-empty" {
                let searchChat = Chat(id:"10",title:"林晓",last_message:"周末一起看展。",unread_count:0)
                let target = Message(id:"101",chat_id:"10",text:"周末下午一起看展吧，我把地址发给你。",outgoing:false,date:now-3600,status:nil)
                let hit = SearchMessage(chat:searchChat,message:target)
                fixture.searchContacts = [fixture.contacts[0]]
                fixture.searchChats = [searchChat]
                fixture.searchMessages = [hit]
                fixture.searchHasMore = true
                if screen == "search-dark" {
                    fixture.searchQuery = "new_friend"
                    fixture.searchPublicUsers = [Contact(id:"12",display_name:"新朋友",username:"new_friend")]
                    fixture.searchMessages = []; fixture.searchContacts = []; fixture.searchChats = []; fixture.searchHasMore = false
                }
                if screen == "search-context" {
                    fixture.selectedSearchMessage = hit
                    fixture.searchContext = SearchContextReply(chat:searchChat,messages:[
                        Message(id:"100",chat_id:"10",text:"这周有什么安排？",outgoing:true,date:now-3700,status:"sent"),target,
                        Message(id:"102",chat_id:"10",text:"好的，周末见。",outgoing:true,date:now-3500,status:"sent")
                    ],message_id:"101")
                }
            }
        }
        _store = StateObject(wrappedValue: fixture)
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN", default: ""].hasPrefix("search-") {
                    AppNavigation { GlobalSearchScreen() }
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "profile" {
                    PersonProfileScreen(source: .contact("7"), name: "林晓", openChat: {})
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "community" {
                    CommunityScreen(chat: try! FixtureApp.group().chat)
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-compose" {
                    AttachmentComposer(source: .library, chatID: "10", destination: "产品交流", replyTo: nil) {}
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-voice" {
                    AttachmentComposer(source: .voice, chatID: "10", destination: "产品交流", replyTo: nil) {}
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-gallery" {
                    ChatMediaBrowser(chatID: "-500")
                } else if ProcessInfo.processInfo.environment["BRIDGECHAT_FIXTURE_SCREEN"] == "chat-forward", let chat = store.chat {
                    ActionSheetContent(plan: MessagePlan(.forward, [store.messages[1]]), chat: chat) { _ in }
                } else { RootScreen() }
            }.environmentObject(store).tint(ChatTheme.accent)
        }
    }
}
'''
(target/'BridgeChat/BridgeChatApp.swift').write_text(host+'\nstruct RootScreen: View {'+views, encoding='utf-8')
(build/'fixture-production-ui.sha256').write_text(hashlib.sha256(original.encode()).hexdigest(), encoding='ascii')
PY

xcodebuild build -project "$build_root/FixtureProject/BridgeChat.xcodeproj" -scheme BridgeChat -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build_root/FixtureData" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  PRODUCT_BUNDLE_IDENTIFIER=app.bridgechat.ios.preview ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  > "$build_root/fixture-build.log" 2>&1

# simctl launch can return before the first rendered SwiftUI frame. Ignore
# the status bar and home indicator and require real high-contrast content.
xcrun swiftc verify-frame.swift -o "$build_root/frame-check"
prepare_preview() {
  simctl_bounded bootstatus "$device" -b || return 1
  simctl_bounded status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100 || return 1
  simctl_bounded install "$device" "$build_root/FixtureData/Build/Products/Debug-iphonesimulator/BridgeChat.app" || return 1
}
capture_fixture() {
  local screen="$1" appearance="$2"
  simctl_bounded ui "$device" appearance "$appearance" || return 1
  simctl_bounded terminate "$device" app.bridgechat.ios.preview >/dev/null 2>&1 || true
  SIMCTL_CHILD_BRIDGECHAT_FIXTURE_SCREEN="$screen" simctl_bounded launch "$device" app.bridgechat.ios.preview -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN || return 1
  sleep 3
  local attempt first=0
  for attempt in 1 2 3 4 5 6 7 8; do
    simctl_bounded io "$device" screenshot --display=1 "$build_root/fixture-$screen.png" || return 1
    if "$build_root/frame-check" "$build_root/fixture-$screen.png"; then
      if [[ "$first" == 1 ]]; then
        cp "$build_root/fixture-$screen.png" "$artifact_dir/ios-fixture-$screen.png" || return 1
        return 0
      fi
      first=1
    else
      first=0
    fi
    sleep 1
  done
  echo "No stable frame for $screen" >&2
  return 1
}
prepare_preview
recoveries=0
for screen in chat-compose chat-voice chat-multi chat-forward chat-gallery chat-mentions chat-cards chat-photo-portrait chat-photo-landscape chat-edit chat-delete-confirm community chat-channel profile contacts-light chats-light chats-dark chats-unbound settings-unbound settings-bound chat-light chat-dark contacts-dark contacts-unbound chats-timed contacts-timed settings-timed settings-reserved search-light search-dark search-empty search-context chat-stickers chat-emoji settings-unbound-failed; do
  appearance=light
  [[ "$screen" != *dark ]] || appearance=dark
  until capture_fixture "$screen" "$appearance"; do
    recoveries=$((recoveries + 1))
    if (( recoveries > 3 )); then echo "Failed to capture $screen after simulator recovery" >&2; exit 1; fi
    echo "Simulator interrupted during $screen, restarting the preserved fixture device ($recoveries/3)"
    simctl_bounded shutdown "$device" || true
    simctl_bounded boot "$device" || true
    prepare_preview
  done
done
python3 - "$PWD" "$build_root" "$artifact_dir" <<'PY'
from pathlib import Path
import hashlib, json, sys
source, build, artifacts = map(Path, sys.argv[1:])
digest = hashlib.sha256((source/'BridgeChat/BridgeChatApp.swift').read_text('utf-8').encode()).hexdigest()
assert digest == (build/'fixture-production-ui.sha256').read_text('ascii')
files = sorted(artifacts.glob('ios-fixture-*.png'))
assert len(files) == 35 and all(p.stat().st_size > 10000 for p in files)
report = {'ok':True, 'production_source_unchanged':True, 'production_ui_sha256':digest,
          'screenshot_display':1,
          'scope':'Separate simulator-only fixture host. Real UI views, synthetic visual data. Not real account authorization; fixture host is excluded from the delivered IPA.',
          'screenshots':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in files}}
(artifacts/'fixture-preview-validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
PY
