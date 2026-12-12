import SwiftUI

@main @MainActor struct BridgeChatApp: App {
    @StateObject private var store = SessionStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootScreen().environmentObject(store)
                if scenePhase != .active {
                    Color(red: 0.06, green: 0.13, blue: 0.23).ignoresSafeArea()
                        .overlay(Text("BridgeChat").font(.largeTitle.bold()).foregroundColor(.white))
                }
            }
            .task { store.foregroundChanged(scenePhase == .active) }
            .onChange(of: scenePhase) { store.foregroundChanged($0 == .active) }
        }
    }
}

struct RootScreen: View {
    @EnvironmentObject private var store: SessionStore
    var body: some View {
        NavigationView {
            Group {
                switch store.phase {
                case .signedOut: LoginScreen()
                case .validating:
                    VStack(spacing: 20) {
                        ProgressView("正在验证登录及有效期…")
                        if let error = store.errorMessage { Text(error).foregroundColor(.red).font(.footnote) }
                        Button("退出登录") { Task { await store.logout() } }
                    }.padding()
                case .waiting: ActivationScreen()
                case .ready:
                    if let chat = store.chat { ChatScreen(chat: chat) }
                    else { ChatListScreen() }
                }
            }
            .navigationTitle(store.phase == .ready ? "消息" : "桥聊")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .tint(ChatTheme.accent)
    }
}

struct ErrorNotice: View {
    @EnvironmentObject private var store: SessionStore
    var body: some View {
        if let message = store.errorMessage, !message.isEmpty {
            Text(message).font(.footnote).foregroundColor(.red).padding(12)
                .frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.06)).cornerRadius(10)
        }
    }
}

struct LoginScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var username = ""
    @State private var password = ""
    @State private var register = false
    @State private var consent = false
    var body: some View {
        ZStack {
            ChatTheme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        ChatMark(size: 64)
                        Text(register ? "从这里，开始连接" : "欢迎回来").font(.system(size: 30, weight: .bold)).foregroundColor(ChatTheme.ink)
                        Text(register ? "创建桥聊账号，激活后即可开始聊天。" : "登录桥聊，继续你的会话。").font(.subheadline).foregroundColor(.secondary)
                    }.padding(.top, 18)
                    VStack(spacing: 22) {
                        HStack(spacing: 4) { modeButton("登录", value: false); modeButton("注册", value: true) }
                            .padding(4).background(ChatTheme.canvas).cornerRadius(13)
                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("用户名").font(.subheadline.weight(.semibold))
                                HStack(spacing: 10) {
                                    Image(systemName: "person").foregroundColor(ChatTheme.muted)
                                    TextField("输入用户名", text: $username).textContentType(.username)
                                        .textInputAutocapitalization(.never).autocorrectionDisabledCompat().accessibilityIdentifier("login.username")
                                }.inputSurface()
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text("密码").font(.subheadline.weight(.semibold))
                                HStack(spacing: 10) {
                                    Image(systemName: "lock").foregroundColor(ChatTheme.muted)
                                    SecureField("输入密码", text: $password).textContentType(register ? .newPassword : .password).accessibilityIdentifier("login.password")
                                }.inputSurface()
                            }
                            if register { Text("用户名为 3–32 位字母、数字或下划线，密码至少 12 位。").font(.caption).foregroundColor(.secondary) }
                        }
                        Toggle(isOn: $consent) {
                            Text("我了解账号会话由服务器托管，消息经服务器转发。").font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.toggleStyle(SwitchToggleStyle(tint: ChatTheme.accent))
                        ErrorNotice()
                        Button {
                            let submittedPassword = password
                            password = ""
                            Task { await store.login(username: username, password: submittedPassword, register: register) }
                        } label: {
                            HStack(spacing: 9) {
                                if store.busy { ProgressView().tint(.white) }
                                Text(register ? "创建账号" : "登录")
                                if !store.busy { Image(systemName: "arrow.right") }
                            }
                        }.buttonStyle(ChatPrimaryButtonStyle()).disabled(!consent || store.busy || username.isEmpty || password.isEmpty)
                            .accessibilityIdentifier("login.submit")
                    }.padding(22).cardSurface()
                    Label("新账号登录后，输入管理员提供的激活码。", systemImage: "key.fill")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("桥聊 · 使用 Telegram API 的第三方客户端").font(.caption2).foregroundColor(ChatTheme.muted).frame(maxWidth: .infinity)
                }.frame(maxWidth: 440).padding(.horizontal, 24).padding(.bottom, 30).frame(maxWidth: .infinity)
            }
        }.onDisappear { password = "" }
    }
    private func modeButton(_ title: String, value: Bool) -> some View {
        Button { register = value; password = "" } label: {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                .foregroundColor(register == value ? ChatTheme.ink : ChatTheme.muted)
                .background(register == value ? Color(.systemBackground) : Color.clear).cornerRadius(10)
        }.buttonStyle(.plain).disabled(store.busy)
    }
}

struct ActivationScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var key = ""
    var body: some View {
        ZStack {
            ChatTheme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ChatMark(size: 60)
                    Text(store.auth?.waitingTitle ?? "正在确认账号状态").font(.largeTitle.bold()).foregroundColor(ChatTheme.ink)
                    Text("你好，\(store.auth?.user?.username ?? "")。你的桥聊账号已登录。").font(.subheadline).foregroundColor(.secondary)
                    VStack(alignment: .leading, spacing: 18) {
                        Label(store.auth?.canActivate == true ? "激活使用权限" : "服务准备状态", systemImage: store.auth?.canActivate == true ? "key.fill" : "clock").font(.headline)
                        Text(store.auth?.waitingDetail ?? "正在等待服务器确认，请稍后刷新。").font(.subheadline).foregroundColor(.secondary)
                        if store.auth?.canActivate == true {
                            SecureField("输入管理员提供的激活码", text: $key).inputSurface()
                                .textInputAutocapitalization(.never).autocorrectionDisabledCompat()
                            Button { Task { await store.activate(key); if store.phase == .ready { key = "" } } } label: {
                                HStack { if store.busy { ProgressView().tint(.white) }; Text("激活并开始聊天") }
                            }.buttonStyle(ChatPrimaryButtonStyle()).disabled(key.isEmpty || store.busy)
                            Text("激活成功后开始计时；暂无可用账号时，激活码不会被消耗。").font(.caption).foregroundColor(.secondary)
                        }
                        ErrorNotice()
                        Button("刷新账号状态") { key = ""; Task { await store.refreshStatus() } }.disabled(store.busy)
                    }.padding(22).cardSurface()
                    Button("退出登录") { key = ""; Task { await store.logout() } }.font(.subheadline).frame(maxWidth: .infinity)
                }.frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity)
            }
        }.onDisappear { key = "" }.onChange(of: store.auth?.canActivate) { if $0 != true { key = "" } }
    }
}

struct ChatListScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var showSettings = false
    @State private var search = ""
    private var visibleChats: [Chat] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? store.chats : store.chats.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        ZStack {
            ChatTheme.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("你的会话").font(.system(size: 28, weight: .bold)).foregroundColor(ChatTheme.ink)
                            Text("让每一次连接，都更简单。").font(.subheadline).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button { showSettings = true } label: {
                            Text(String((store.auth?.user?.username ?? "我").prefix(1)).uppercased())
                                .font(.headline).foregroundColor(ChatTheme.accent).frame(width: 44, height: 44)
                                .background(ChatTheme.accent.opacity(0.1)).clipShape(Circle())
                        }.accessibilityLabel("我的账号")
                    }
                    HStack { Image(systemName: "magnifyingglass").foregroundColor(ChatTheme.muted); TextField("搜索会话", text: $search) }.inputSurface()
                    if let expiry = store.auth?.expires_at ?? store.auth?.user?.license_expires_at {
                        Label("有效期至 \(Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                            .font(.caption).foregroundColor(ChatTheme.muted)
                    }
                    if visibleChats.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 38)).foregroundColor(ChatTheme.accent.opacity(0.65))
                            Text(search.isEmpty ? "还没有会话" : "没有找到会话").font(.headline)
                            Text(search.isEmpty ? "同步完成后，你的聊天会出现在这里。" : "试试其他关键词。").font(.subheadline).foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity).padding(.vertical, 58).cardSurface()
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(visibleChats) { chat in
                                Button { store.open(chat) } label: {
                                    HStack(spacing: 14) {
                                        Text(String(chat.title.prefix(1))).font(.title3.bold()).foregroundColor(ChatTheme.accent)
                                            .frame(width: 48, height: 48).background(ChatTheme.accent.opacity(0.09)).clipShape(Circle())
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(chat.title).font(.headline).foregroundColor(.primary)
                                            Text(chat.last_message).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        if chat.unread_count > 0 { Text("\(chat.unread_count)").font(.caption2.bold()).foregroundColor(.white).padding(7).background(ChatTheme.accent).clipShape(Capsule()) }
                                    }.padding(16).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if chat.id != visibleChats.last?.id { Divider().padding(.leading, 78) }
                            }
                        }.cardSurface()
                    }
                    ErrorNotice()
                }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
        }.sheet(isPresented: $showSettings) { AccountScreen().environmentObject(store) }
    }
}


private struct VisibleFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, last in last }) }
}

struct ChatScreen: View {
    @EnvironmentObject private var store: SessionStore
    let chat: Chat
    @State private var text = ""
    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { viewport in
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if store.hasMore { Button("加载更早消息（最多 200 条）") { Task { await store.loadMore() } }.font(.footnote) }
                            ForEach(store.messages) { message in
                                HStack {
                                    if message.outgoing { Spacer(minLength: 48) }
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(message.text).textSelection(.enabled)
                                        Text(Date(timeIntervalSince1970: message.date).formatted(date: .omitted, time: .shortened) + (message.status == "pending" ? " · 发送中" : message.status == "failed" ? " · 发送失败" : ""))
                                            .font(.caption2).foregroundColor(.secondary)
                                    }.padding(14).background(message.outgoing ? ChatTheme.accent.opacity(0.13) : Color(.systemBackground)).cornerRadius(18)
                                    if !message.outgoing { Spacer(minLength: 48) }
                                }
                                .id(message.id)
                                .background(GeometryReader { geometry in
                                    Color.clear.preference(key: VisibleFrames.self, value: message.outgoing ? [:] : [message.id: geometry.frame(in: .named("messageViewport"))])
                                })
                            }
                        }.padding(16)
                    }
                    .coordinateSpace(name: "messageViewport")
                    .onPreferenceChange(VisibleFrames.self) { frames in
                        let visible = Set(frames.compactMap { entry -> String? in
                            entry.value.maxY > 0 && entry.value.minY < viewport.size.height ? entry.key : nil
                        })
                        Task { @MainActor in store.replaceVisible(visible) }
                    }
                    .onChange(of: store.messages.last?.id) { id in
                        if let id = id { withAnimation { reader.scrollTo(id, anchor: .bottom) } }
                    }
                }
            }
            ErrorNotice().padding(.horizontal)
            HStack(alignment: .bottom) {
                TextField("发送消息…", text: $text).inputSurface()
                Button { let outgoing = text; Task { if await store.send(outgoing), text == outgoing { text = "" } } }
                    label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 36)).foregroundColor(ChatTheme.accent) }
                    .disabled(store.busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(12).background(Color(.systemBackground))
        }
        .navigationTitle(chat.title)
        .toolbar { ToolbarItem(placement: .navigationBarLeading) { Button { text = ""; store.back() } label: { Label("会话", systemImage: "chevron.left") } } }
        .onDisappear { text = ""; store.replaceVisible([]) }
    }
}

struct AccountScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmInstall = false
    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 16) {
                        ChatMark(size: 52)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(store.auth?.user?.username ?? "我的账号").font(.title3.bold())
                            Text("桥聊账号").font(.caption).foregroundColor(.secondary)
                        }
                    }.padding(.vertical, 12)
                }
                Section("版本与更新") {
                    Text("BridgeChat \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.3.0")（\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "7")）")
                    Button("检查签名安装包更新") { Task { await store.checkUpdate() } }
                    if !store.updateDescription.isEmpty { Text(store.updateDescription).font(.footnote) }
                    if store.installURL != nil { Button("打开安装页面") { confirmInstall = true } }
                    Text("iOS 更新由有效签名证书与描述文件分发，需由你在系统中确认安装。").font(.footnote).foregroundColor(.secondary)
                }
                Section { ErrorNotice(); Button("退出登录", role: .destructive) { dismiss(); Task { await store.logout() } } }
            }.listStyle(.insetGrouped).navigationTitle("我的账号").toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
                .alert("打开签名安装页面？", isPresented: $confirmInstall) {
                    Button("取消", role: .cancel) { }
                    Button("继续") { if let url = store.installURL { openURL(url) } }
                } message: { Text("Safari 将打开你服务器上的安装页。是否安装仍由 iOS 系统确认。") }
        }
    }
}

private enum ChatTheme {
    static let accent = Color(red: 0.09, green: 0.55, blue: 0.55)
    static let canvas = Color(.systemGroupedBackground)
    static let ink = Color(.label)
    static let muted = Color(.secondaryLabel)
}

private struct ChatMark: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "bubble.left.and.bubble.right.fill")
            .font(.system(size: size * 0.42, weight: .semibold)).foregroundColor(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [ChatTheme.accent, Color(red: 0.13, green: 0.38, blue: 0.54)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

private struct ChatPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 15)
            .background(enabled ? ChatTheme.accent : ChatTheme.accent.opacity(0.42))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private extension View {
    func autocorrectionDisabledCompat() -> some View { disableAutocorrection(true) }
    func inputSurface() -> some View {
        padding(14).background(ChatTheme.canvas).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    func cardSurface() -> some View {
        background(Color(.systemBackground)).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(ChatTheme.muted.opacity(0.08), lineWidth: 1))
    }
}
