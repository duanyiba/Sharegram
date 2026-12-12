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
                        ProgressView("������֤��¼����Ч�ڡ�")
                        if let error = store.errorMessage { Text(error).foregroundColor(.red).font(.footnote) }
                        Button("�˳���¼") { Task { await store.logout() } }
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
                Text("�����Ϣ����������").font(.title.bold())
                Text("����ʹ�� Telegram API �ĵ������ͻ��ˡ�ʹ�ñ�ϵͳ�˺ŵ�¼��Telegram �˺��ɷ�����������").font(.subheadline).foregroundColor(.secondary)
                Picker("�˺Ų���", selection: $register) { Text("��¼").tag(false); Text("ע��").tag(true) }.pickerStyle(.segmented)
                TextField("�û�����3�C32 λ��ĸ�����֡��»��ߣ�", text: $username).textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabledCompat()
                SecureField("���루���� 12 λ��", text: $password).textContentType(register ? .newPassword : .password)
                Toggle("���˽�������ᱣ���˺ŻỰ������ת������Ϣ", isOn: $consent).font(.footnote)
                ErrorNotice()
                Button {
                    let submittedPassword = password
                    password = ""
                    Task { await store.login(username: username, password: submittedPassword, register: register) }
                } label: { HStack { Spacer(); if store.busy { ProgressView().tint(.white) }; Text(register ? "ע�Ტ��¼" : "��¼"); Spacer() }.padding(8) }
                    .buttonStyle(.borderedProminent).disabled(!consent || store.busy)
                Text("ע����������Ա�ṩ�ļ����롣����ɹ��Ż�����˺Ų���ʼ��ʱ��").font(.footnote).foregroundColor(.secondary)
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
            Text("�������ʹ��Ȩ��").font(.title2.bold())
            Text("\(store.auth?.user?.username ?? "")���������Ա�ṩ�ļ������ϵͳ���������˺Ų���ʼ��ʱ��").foregroundColor(.secondary)
            if let detail = store.auth?.detail { Text(detail).font(.footnote) }
            SecureField("������", text: $key).textFieldStyle(.roundedBorder)
            Button("����") { Task { await store.activate(key); if store.phase == .ready { key = "" } } }
                .buttonStyle(.borderedProminent).disabled(key.isEmpty || store.busy)
            ErrorNotice()
            Spacer()
            Button("�˳���¼") { key = ""; Task { await store.logout() } }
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
                    Label("��Ч���� \(Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))", systemImage: "clock").font(.footnote)
                }
                if store.auth?.mode == "demo" { Text("��ʾģʽ �� δ���� Telegram").font(.footnote).foregroundColor(.orange) }
            }
            Section("�Ự") {
                if store.chats.isEmpty { Text("���޻Ự�����ڵȴ�ͬ����").foregroundColor(.secondary) }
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
                            if store.hasMore { Button("���ظ�����Ϣ����� 200 ����") { Task { await store.loadMore() } }.font(.footnote) }
                            ForEach(store.messages) { message in
                                HStack {
                                    if message.outgoing { Spacer(minLength: 48) }
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(message.text).textSelection(.enabled)
                                        Text(Date(timeIntervalSince1970: message.date).formatted(date: .omitted, time: .shortened) + (message.status == "pending" ? " �� ������" : message.status == "failed" ? " �� ����ʧ��" : ""))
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
                TextField("����������Ϣ", text: $text).textFieldStyle(.roundedBorder)
                Button { let outgoing = text; Task { if await store.send(outgoing), text == outgoing { text = "" } } }
                    label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)) }
                    .disabled(store.busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(12).background(Color(.systemBackground))
        }
        .navigationTitle(chat.title)
        .toolbar { ToolbarItem(placement: .navigationBarLeading) { Button { text = ""; store.back() } label: { Label("�Ự", systemImage: "chevron.left") } } }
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
                Section("��ǰ�û�") { Text(store.auth?.user?.username ?? "") }
                Section("�汾�����") {
                    Text("BridgeChat \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.4")��\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "6")��")
                    Button("���ǩ����װ������") { Task { await store.checkUpdate() } }
                    if !store.updateDescription.isEmpty { Text(store.updateDescription).font(.footnote) }
                    if store.installURL != nil { Button("�򿪰�װҳ��") { confirmInstall = true } }
                    Text("iOS ��������Чǩ��֤���������ļ��ַ�����������ϵͳ��ȷ�ϰ�װ��").font(.footnote).foregroundColor(.secondary)
                }
                Section { ErrorNotice(); Button("�˳���¼", role: .destructive) { dismiss(); Task { await store.logout() } } }
            }.navigationTitle("�˺�").toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("���") { dismiss() } } }
                .alert("��ǩ����װҳ�棿", isPresented: $confirmInstall) {
                    Button("ȡ��", role: .cancel) { }
                    Button("����") { if let url = store.installURL { openURL(url) } }
                } message: { Text("Safari ������������ϵİ�װҳ���Ƿ�װ���� iOS ϵͳȷ�ϡ�") }
        }
    }
}

private extension View {
    // disableAutocorrection is available on the iOS 15 deployment target.
    func autocorrectionDisabledCompat() -> some View { disableAutocorrection(true) }
}
