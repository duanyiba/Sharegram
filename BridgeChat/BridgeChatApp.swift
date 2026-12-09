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
            .navigationTitle("BridgeChat")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .tint(Color(red: 0.1, green: 0.39, blue: 0.83))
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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 50)).foregroundColor(.blue)
                Text("你的消息，随身连接").font(.title.bold())
                Text("这是使用 Telegram API 的第三方客户端。使用本系统账号登录；Telegram 账号由服务器管理。").font(.subheadline).foregroundColor(.secondary)
                Picker("账号操作", selection: $register) { Text("登录").tag(false); Text("注册").tag(true) }.pickerStyle(.segmented)
                TextField("HTTPS 服务器地址", text: $store.serverAddress).textContentType(.URL).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabledCompat()
                TextField("用户名（3–32 位字母、数字、下划线）", text: $username).textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabledCompat()
                SecureField("密码（至少 12 位）", text: $password).textContentType(register ? .newPassword : .password)
                Toggle("我了解服务器会保管账号会话并处理转发的消息", isOn: $consent).font(.footnote)
                ErrorNotice()
                Button {
                    let submittedPassword = password
                    password = ""
                    Task { await store.login(username: username, password: submittedPassword, register: register) }
                } label: { HStack { Spacer(); if store.busy { ProgressView().tint(.white) }; Text(register ? "注册并登录" : "登录"); Spacer() }.padding(8) }
                    .buttonStyle(.borderedProminent).disabled(!consent || store.busy)
                Text("注册后输入管理员提供的激活码。激活成功才会分配账号并开始计时。").font(.footnote).foregroundColor(.secondary)
            }.textFieldStyle(.roundedBorder).padding(24)
        }.onDisappear { password = "" }
    }
}

struct ActivationScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var key = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "key.fill").font(.system(size: 44)).foregroundColor(.blue)
            Text("激活你的使用权限").font(.title2.bold())
            Text("\(store.auth?.user?.username ?? "")，输入管理员提供的激活码后，系统会分配空闲账号并开始计时。").foregroundColor(.secondary)
            if let detail = store.auth?.detail { Text(detail).font(.footnote) }
            SecureField("激活码", text: $key).textFieldStyle(.roundedBorder)
            Button("激活") { Task { await store.activate(key); if store.phase == .ready { key = "" } } }
                .buttonStyle(.borderedProminent).disabled(key.isEmpty || store.busy)
            ErrorNotice()
            Spacer()
            Button("退出登录") { key = ""; Task { await store.logout() } }
        }.padding(24).onDisappear { key = "" }
    }
}

struct ChatListScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var showSettings = false
    var body: some View {
        List {
            Section {
                if let expiry = store.auth?.expires_at ?? store.auth?.user?.license_expires_at {
                    Label("有效期至 \(Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))", systemImage: "clock").font(.footnote)
                }
                if store.auth?.mode == "demo" { Text("演示模式 · 未连接 Telegram").font(.footnote).foregroundColor(.orange) }
            }
            Section("会话") {
                if store.chats.isEmpty { Text("暂无会话，正在等待同步。").foregroundColor(.secondary) }
                ForEach(store.chats) { chat in
                    Button { store.open(chat) } label: {
                        HStack(spacing: 14) {
                            Text(String(chat.title.prefix(1))).font(.title3.bold()).foregroundColor(.blue)
                                .frame(width: 46, height: 46).background(Color.blue.opacity(0.1)).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 5) { Text(chat.title).font(.headline).foregroundColor(.primary); Text(chat.last_message).font(.subheadline).foregroundColor(.secondary).lineLimit(1) }
                            Spacer()
                            if chat.unread_count > 0 { Text("\(chat.unread_count)").font(.caption.bold()).foregroundColor(.white).padding(7).background(Color.blue).clipShape(Circle()) }
                        }.padding(.vertical, 5)
                    }
                }
            }
            Section { ErrorNotice() }
        }
        .listStyle(.insetGrouped)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { showSettings = true } label: { Image(systemName: "person.crop.circle") } } }
        .sheet(isPresented: $showSettings) { AccountScreen().environmentObject(store) }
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
                                    }.padding(12).background(message.outgoing ? Color.blue.opacity(0.14) : Color(.secondarySystemBackground)).cornerRadius(14)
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
                TextField("输入文字消息", text: $text).textFieldStyle(.roundedBorder)
                Button { let outgoing = text; Task { if await store.send(outgoing), text == outgoing { text = "" } } }
                    label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)) }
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
                Section("当前用户") { Text(store.auth?.user?.username ?? ""); Text(store.serverAddress).font(.footnote) }
                Section("版本与更新") {
                    Text("BridgeChat 0.2.0（2）")
                    Button("检查签名安装包更新") { Task { await store.checkUpdate() } }
                    if !store.updateDescription.isEmpty { Text(store.updateDescription).font(.footnote) }
                    if store.installURL != nil { Button("打开安装页面") { confirmInstall = true } }
                    Text("iOS 更新由有效签名证书与描述文件分发，需由你在系统中确认安装。").font(.footnote).foregroundColor(.secondary)
                }
                Section { ErrorNotice(); Button("退出登录", role: .destructive) { dismiss(); Task { await store.logout() } } }
            }.navigationTitle("账号").toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
                .alert("打开签名安装页面？", isPresented: $confirmInstall) {
                    Button("取消", role: .cancel) { }
                    Button("继续") { if let url = store.installURL { openURL(url) } }
                } message: { Text("Safari 将打开你服务器上的安装页。是否安装仍由 iOS 系统确认。") }
        }
    }
}

private extension View {
    // disableAutocorrection is available on the iOS 15 deployment target.
    func autocorrectionDisabledCompat() -> some View { disableAutocorrection(true) }
}
