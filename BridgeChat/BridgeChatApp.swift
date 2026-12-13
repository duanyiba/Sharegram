import SwiftUI
import UIKit

@main @MainActor struct BridgeChatApp: App {
    @StateObject private var store = SessionStore()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            ZStack {
                RootScreen().environmentObject(store)
                if scenePhase != .active {
                    ChatTheme.canvas.ignoresSafeArea()
                        .overlay(VStack(spacing: 16) { ChatMark(size: 66); Text("桥聊").font(.title2.bold()) })
                        .accessibilityHidden(true)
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
        AppNavigation {
            switch store.phase {
            case .signedOut: LoginScreen()
            case .validating: ValidatingScreen()
            case .waiting, .ready: MainScreen()
            }
        }.tint(ChatTheme.accent)
    }
}

private struct AppNavigation<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        if #available(iOS 16.0, *) { NavigationStack { content } }
        else { NavigationView { content }.navigationViewStyle(.stack) }
    }
}

private struct ValidatingScreen: View {
    @EnvironmentObject private var store: SessionStore
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            ChatMark(size: 72)
            ProgressView("正在恢复你的会话…").font(.subheadline)
            Text("确认登录状态与使用期限").font(.footnote).foregroundColor(.secondary)
            ErrorNotice()
            if store.errorMessage != nil {
                Button("重新连接") { Task { await store.refreshStatus() } }
                    .buttonStyle(ChatPrimaryButtonStyle()).disabled(store.busy)
            }
            Spacer()
            Button("退出登录") { Task { await store.logout() } }.padding(.bottom, 24)
        }
        .padding(.horizontal, 28).frame(maxWidth: 440).frame(maxWidth: .infinity)
        .background(ChatTheme.canvas.ignoresSafeArea()).navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}

struct ErrorNotice: View {
    @EnvironmentObject private var store: SessionStore
    var body: some View {
        if let message = store.errorMessage, !message.isEmpty {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.circle.fill").padding(.top, 1)
                Text(message).fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote).foregroundColor(.red).padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)
        }
    }
}

struct LoginScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var username = ""
    @State private var password = ""
    @State private var register = false
    @State private var consent = false
    @FocusState private var field: LoginField?
    private enum LoginField { case username, password }
    private var canSubmit: Bool { consent && !store.busy && !username.isEmpty && !password.isEmpty }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    ChatMark(size: 78).padding(.bottom, 5)
                    Text(register ? "创建桥聊账号" : "欢迎回来").font(.largeTitle.bold())
                    Text(register ? "注册后，可在设置中绑定卡密。" : "登录桥聊，继续你的会话。")
                        .font(.subheadline).foregroundColor(.secondary)
                }.padding(.top, 24)
                VStack(spacing: 20) {
                    Picker("登录方式", selection: $register) {
                        Text("登录").tag(false); Text("注册").tag(true)
                    }.pickerStyle(.segmented).disabled(store.busy)
                        .onChange(of: register) { _ in password = ""; store.errorMessage = nil }
                    VStack(alignment: .leading, spacing: 9) {
                        Text("用户名").font(.subheadline.weight(.semibold))
                        HStack(spacing: 12) {
                            Image(systemName: "person").foregroundColor(.secondary).frame(width: 20)
                            TextField("输入用户名", text: $username)
                                .textContentType(.username).textInputAutocapitalization(.never).disableAutocorrection(true)
                                .focused($field, equals: .username).submitLabel(.next)
                                .onSubmit { field = .password }.accessibilityIdentifier("login.username")
                        }.inputSurface()
                        Text("密码").font(.subheadline.weight(.semibold)).padding(.top, 7)
                        HStack(spacing: 12) {
                            Image(systemName: "lock").foregroundColor(.secondary).frame(width: 20)
                            SecureField("输入密码", text: $password)
                                .textContentType(register ? .newPassword : .password).focused($field, equals: .password)
                                .submitLabel(.go).onSubmit(submit).accessibilityIdentifier("login.password")
                        }.inputSurface()
                        if register {
                            Text("用户名为 3–32 位字母、数字或下划线，密码至少 12 位。")
                                .font(.caption).foregroundColor(.secondary).padding(.top, 3)
                        }
                    }
                    Toggle(isOn: $consent) {
                        Text("我了解账号会话由服务器托管，消息经服务器转发。")
                            .font(.footnote).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.toggleStyle(SwitchToggleStyle(tint: ChatTheme.accent))
                    ErrorNotice()
                    Button(action: submit) {
                        HStack(spacing: 10) {
                            if store.busy { ProgressView().tint(.white) }
                            Text(register ? "注册并登录" : "登录")
                            if !store.busy { Image(systemName: "arrow.right") }
                        }
                    }.buttonStyle(ChatPrimaryButtonStyle()).disabled(!canSubmit).accessibilityIdentifier("login.submit")
                }
                VStack(spacing: 8) {
                    Text("登录后进入主界面，卡密可在设置中绑定。")
                    Text("桥聊 · Telegram 第三方客户端").font(.caption2)
                }.font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth: 400).padding(.horizontal, 28).padding(.bottom, 32).frame(maxWidth: .infinity)
        }
        .dismissKeyboardOnScroll().background(ChatTheme.canvas.ignoresSafeArea())
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .onDisappear { password = ""; field = nil }
        .onChange(of: scenePhase) { if $0 != .active { password = ""; field = nil } }
    }
    private func submit() {
        guard canSubmit else { return }
        let submittedPassword = password
        password = ""; field = nil
        Task { await store.login(username: username, password: submittedPassword, register: register) }
    }
}

private enum MainTab { case chats, contacts, settings }

private struct MainScreen: View {
    @EnvironmentObject private var store: SessionStore
    @State private var tab: MainTab = .chats
    var body: some View {
        Group {
            if let chat = store.chat, store.auth?.canChat == true {
                ChatScreen(chat: chat, backTitle: tab == .contacts ? "好友" : "聊天").id(chat.id).id(store.auth?.contentIdentity)
            } else {
                Group {
                    if tab == .chats { ChatListScreen { tab = .settings } }
                    else if tab == .contacts { ContactsScreen { tab = .settings } }
                    else { AccountScreen() }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    FloatingTabs(selection: $tab).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
                }
            }
        }
    }
}

private struct FloatingTabs: View {
    @Binding var selection: MainTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 4) {
            tab("聊天", symbol: "bubble.left.and.bubble.right.fill", value: .chats)
            tab("好友", symbol: "person.2.fill", value: .contacts)
            tab("设置", symbol: "gearshape.fill", value: .settings)
        }
        .padding(6).frame(maxWidth: 430).modifier(GlassSurface(radius: 36))
        .shadow(color: Color.black.opacity(0.07), radius: 14, y: 5)
        .accessibilityElement(children: .contain).accessibilityLabel("主导航")
    }
    private func tab(_ title: String, symbol: String, value: MainTab) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { selection = value }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).accessibilityHidden(true)
                Text(title).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(selection == value ? ChatTheme.accent : .secondary)
            .padding(.vertical, 4).frame(maxWidth: .infinity).frame(minHeight: 56)
            .background(selection == value ? ChatTheme.accent.opacity(0.12) : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

struct ChatListScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    let openSettings: () -> Void
    @State private var showGlobalSearch = false
    @State private var unreadOnly = false
    @State private var pendingDeletion: Chat?
    @State private var confirmDeletion = false
    @State private var viewIsActive = false
    @State private var viewLifecycle = UUID()
    private var unreadChats: Int { store.chats.filter { $0.unread_count > 0 }.count }
    private var visibleChats: [Chat] {
        store.chats.filter { !unreadOnly || $0.unread_count > 0 }
    }

    var body: some View {
        Group {
            if store.auth?.canChat == true { chatList }
            else {
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: store.auth?.canActivate == true ? "bubble.left.and.bubble.right" : "hourglass")
                            .font(.system(size: 44, weight: .light)).foregroundColor(ChatTheme.accent)
                        Text(store.auth?.canActivate == true ? "还未开通聊天" : store.auth?.waitingTitle ?? "正在确认账号状态")
                            .font(.title2.bold())
                        Text(store.auth?.canActivate == true ? "在设置中绑定卡密，开通后按卡类型查看相应会话。" : store.auth?.waitingDetail ?? "请稍后刷新账号状态。")
                            .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                        Button("前往设置", action: openSettings).buttonStyle(ChatPrimaryButtonStyle())
                        ErrorNotice()
                    }.frame(maxWidth: 360).padding(.horizontal, 28).padding(.top, 90).padding(.bottom, 32).frame(maxWidth: .infinity)
                }.refreshable { await store.refreshStatus() }
            }
        }
        .background(ChatTheme.surface.ignoresSafeArea()).navigationTitle("聊天").navigationBarTitleDisplayMode(.large)
        .confirmationDialog("删除本期聊天记录？", isPresented: $confirmDeletion, titleVisibility: .visible) {
            Button("删除可确认归属的消息", role: .destructive) {
                if let selected = pendingDeletion { changeChat(selected, pinned: nil) }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text("仅删除本期能够确认归属自己的消息，旧记录和归属不明的消息会保留。服务器尽量双向删除，不允许时仅删除我方；此操作不可撤回，不会删除好友。")
        }
        .fullScreenCover(isPresented: $showGlobalSearch) {
            AppNavigation { GlobalSearchScreen().environmentObject(store) }
        }
        .onAppear { viewIsActive = true; viewLifecycle = UUID() }
        .onDisappear { viewIsActive = false; clearActions() }
        .onChange(of: store.auth?.contentIdentity) { _ in clearActions(); showGlobalSearch = false; store.clearSearch() }
        .onChange(of: scenePhase) { if $0 != .active { clearActions(); showGlobalSearch = false; store.clearSearch() } }
    }

    private var chatList: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Button { showGlobalSearch = true } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                        Text("搜索好友、会话和消息")
                        Spacer()
                    }.foregroundColor(.secondary).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain).accessibilityIdentifier("chats.search")
                HStack(spacing: 18) {
                    filter("全部", active: !unreadOnly) { unreadOnly = false }
                    filter(unreadChats > 0 ? "未读 \(unreadChats)" : "未读", active: unreadOnly) { unreadOnly = true }
                    Spacer()
                    if store.loadingChats { ProgressView().scaleEffect(0.8).accessibilityLabel("正在同步会话") }
                }
            }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 7)
            Divider()
            List {
                if store.errorMessage != nil { ErrorNotice().padding(16).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) }
                if visibleChats.isEmpty {
                    emptyState.padding(.horizontal, 28).padding(.vertical, 64).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                } else {
                    ForEach(visibleChats) { chat in
                        VStack(spacing: 0) {
                            Button { store.open(chat) } label: { ChatRow(chat: chat, changing: store.chatActionID == chat.id) }
                                .buttonStyle(ChatRowButtonStyle()).disabled(store.chatActionID != nil)
                            Divider().padding(.leading, 82)
                        }
                        .listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !chat.isGroup && !chat.isChannel {
                                Button { pendingDeletion = chat; confirmDeletion = true } label: {
                                    Label("删除", systemImage: "trash")
                                }.tint(.red).disabled(store.chatActionID != nil)
                            }
                            Button { changeChat(chat, pinned: !chat.isPinned) } label: {
                                Label(chat.isPinned ? "取消置顶" : "置顶", systemImage: chat.isPinned ? "pin.slash" : "pin")
                            }.tint(ChatTheme.actionFill).disabled(store.chatActionID != nil)
                        }
                    }
                }
            }
            .listStyle(.plain).refreshable { await store.refreshChats() }.dismissKeyboardOnScroll().accessibilityLabel("你的会话")
        }
    }
    private func clearActions() {
        viewLifecycle = UUID()
        pendingDeletion = nil; confirmDeletion = false
        store.cancelChatAction()
    }
    private func changeChat(_ chat: Chat, pinned: Bool?) {
        let lifecycle = viewLifecycle, identity = store.auth?.contentIdentity
        Task {
            guard viewIsActive, lifecycle == viewLifecycle, scenePhase == .active,
                  identity != nil, identity == store.auth?.contentIdentity else { return }
            if let pinned = pinned { await store.setPinned(chat, pinned: pinned) }
            else { await store.deleteChatMessages(chat) }
        }
    }
    @ViewBuilder private var emptyState: some View {
        if store.loadingChats && store.chats.isEmpty {
            VStack(spacing: 16) { ProgressView(); Text("正在获取会话…").font(.subheadline).foregroundColor(.secondary) }
                .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 12) {
                Image(systemName: store.errorMessage != nil && store.chats.isEmpty ? "wifi.exclamationmark" : "bubble.left.and.bubble.right")
                    .font(.system(size: 42, weight: .light)).foregroundColor(ChatTheme.accent)
                Text(emptyTitle).font(.title3.weight(.semibold))
                Text(emptyDetail).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                if unreadOnly {
                    Button("显示全部会话") { unreadOnly = false }.frame(minHeight: 44)
                } else {
                    Button("刷新会话") { Task { await store.refreshChats() } }.frame(minHeight: 44).disabled(store.loadingChats)
                }
            }.frame(maxWidth: .infinity)
        }
    }
    private var emptyTitle: String {
        if unreadOnly { return "没有未读会话" }
        return store.errorMessage != nil ? "暂时无法加载会话" : "还没有会话"
    }
    private var emptyDetail: String {
        if unreadOnly { return "当前会话没有未读消息。" }
        if store.errorMessage != nil { return "检查网络后重试，已有账号状态会保留。" }
        return store.auth?.licenseKind == .timed
            ? "先在好友中添加本期新好友，并主动发送首条消息。这里只显示你主动发起的本期私聊。"
            : "此专属账号原有的 Telegram 会话会显示在这里，下拉可以刷新。"
    }
    private func filter(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Text(title).font(.subheadline.weight(active ? .semibold : .medium)).foregroundColor(active ? ChatTheme.accent : .secondary)
                Capsule().fill(active ? ChatTheme.accent : Color.clear).frame(height: 3)
            }.padding(.top, 8).frame(minWidth: 44, minHeight: 44)
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct GlobalSearchScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var query = ""
    @State private var pendingPublicUser: Contact?
    @State private var viewedPerson: Contact?
    @State private var confirmAdd = false
    @State private var active = false
    @State private var lifecycle = UUID()
    @FocusState private var queryFocused: Bool
    private var hasResults: Bool {
        !store.searchContacts.isEmpty || !store.searchChats.isEmpty || !store.searchMessages.isEmpty || !store.searchPublicUsers.isEmpty
    }
    var body: some View {
        VStack(spacing: 0) {
            if store.selectedSearchMessage != nil {
                SearchContextScreen { if store.openSearchContextChat() { dismiss() } }
                    .telegramLinks { dismiss() }
            } else {
                searchField
                results
            }
        }
        .background(ChatTheme.surface.ignoresSafeArea())
        .navigationTitle(store.selectedSearchMessage == nil ? "搜索" : "消息上下文").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if store.selectedSearchMessage != nil {
                    Button { store.clearSearchContext() } label: { Label("搜索结果", systemImage: "chevron.left") }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { close() } }
        }
        .sheet(item: $viewedPerson) { person in
            if store.searchContacts.contains(where: { $0.id == person.id }) {
                PersonProfileScreen(source: .contact(person.id), name: person.display_name,
                                    openChat: { openFriend(person) })
            } else if let username = person.username {
                PersonProfileScreen(source: .username(username, person.id), name: person.display_name, openChat: nil)
            }
        }
        .confirmationDialog("添加这个 Telegram 好友？", isPresented: $confirmAdd, titleVisibility: .visible) {
            Button("确认添加好友") {
                guard let person = pendingPublicUser else { return }
                pendingPublicUser = nil
                perform { _ = await store.addSearchPublicContact(person) }
            }
            Button("取消", role: .cancel) { pendingPublicUser = nil }
        } message: {
            Text("将 \(pendingPublicUser?.display_name ?? "此用户")（@\(pendingPublicUser?.username ?? "")）添加到当前 Telegram 账号。不会自动发送消息或共享手机号。")
        }
        .onAppear { active = true; lifecycle = UUID(); query = store.searchQuery }
        .task {
            guard store.searchQuery.isEmpty else { return }
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            if active && query.isEmpty && scenePhase == .active && store.phase == .ready { queryFocused = true }
        }
        .onDisappear { active = false; lifecycle = UUID(); query = ""; queryFocused = false; store.clearSearch() }
        .onChange(of: query) { viewedPerson = nil; pendingPublicUser = nil; confirmAdd = false; store.updateSearchQuery($0) }
        .onChange(of: store.auth?.contentIdentity) { _ in close() }
        .onChange(of: store.phase) { if $0 != .ready { close() } }
        .onChange(of: scenePhase) { if $0 != .active { close() } }
    }
    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
            TextField("好友、会话、消息或公开用户名", text: $query)
                .textInputAutocapitalization(.never).disableAutocorrection(true).focused($queryFocused)
                .submitLabel(.search).onSubmit { queryFocused = false; perform { await store.retrySearch() } }
                .accessibilityIdentifier("search.query")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }
                    .frame(width: 44, height: 44).accessibilityLabel("清除搜索")
            }
        }.padding(.horizontal, 12).frame(minHeight: 44)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13))
            .padding(.horizontal, 16).padding(.vertical, 10)
    }
    private var results: some View {
        List {
            if let error = store.searchErrorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.circle").font(.subheadline).foregroundColor(.red)
                    Button("重试搜索") { perform { await store.retrySearch() } }.disabled(store.loadingSearch)
                }
            }
            if store.searchPartial {
                Section { Label("部分来源暂时不可用，结果可能不完整。可稍后重试或缩小搜索范围。", systemImage: "info.circle").font(.footnote).foregroundColor(.secondary) }
            }
            if let notice = store.searchNotice { Section { Text(notice).font(.footnote).foregroundColor(.secondary) } }
            if !store.searchContacts.isEmpty {
                Section {
                    ForEach(store.searchContacts) { person in
                        ContactRow(contact: person, opening: store.searchActionID == person.id,
                                   showProfile: { queryFocused = false; viewedPerson = person },
                                   openChat: { openFriend(person) })
                            .listRowInsets(EdgeInsets()).disabled(store.searchActionID != nil)
                    }
                } header: { Text("好友") }
            }
            if !store.searchPublicUsers.isEmpty {
                Section {
                    ForEach(store.searchPublicUsers) { person in
                        publicRow(person)
                    }
                } header: { Text("公开用户") }
            }
            if !store.searchChats.isEmpty {
                Section {
                    ForEach(store.searchChats) { chat in
                        Button { queryFocused = false; if store.openSearchChat(chat) { dismiss() } } label: { ChatRow(chat: chat) }
                            .buttonStyle(.plain).listRowInsets(EdgeInsets()).disabled(store.searchActionID != nil)
                    }
                } header: { Text("会话") }
            }
            if !store.searchMessages.isEmpty {
                Section {
                    ForEach(store.searchMessages) { hit in
                        Button { queryFocused = false; perform { await store.loadSearchContext(hit) } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(hit.chat.title).font(.subheadline.weight(.semibold)).foregroundColor(.primary).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(Date(timeIntervalSince1970: hit.message.date).formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Text(excerpt(hit.message.text)).font(.subheadline).foregroundColor(.primary).lineLimit(3)
                            }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain).accessibilityHint("查看这条消息的上下文")
                    }
                } header: { Text("历史消息") }
            }
            if store.loadingSearch {
                Section { HStack { Spacer(); ProgressView("正在搜索…"); Spacer() }.padding(.vertical, 16) }
            } else if !hasResults && store.searchErrorMessage == nil && !store.searchPartial {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .light)).foregroundColor(ChatTheme.accent)
                        Text(store.searchQuery.isEmpty ? "搜索好友、会话和消息" : store.searchHasMore ? "本页没有匹配" : "没有找到结果").font(.headline)
                        Text(store.searchQuery.isEmpty ? "输入关键词搜索，也可以用完整的 @用户名 精确查找新好友。" : store.searchHasMore ? "可继续搜索，查看更多结果。" : "试试其他关键词，或输入完整的 @用户名。")
                            .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).padding(.vertical, 44)
                }.listRowBackground(Color.clear)
            }
            if store.searchHasMore {
                Section { Button("查看更多结果") { perform { await store.loadMoreSearch() } }.frame(maxWidth: .infinity, minHeight: 44).disabled(store.loadingSearch) }
            }
        }.listStyle(.insetGrouped).dismissKeyboardOnScroll()
    }
    private func publicRow(_ person: Contact) -> some View {
        HStack(spacing: 12) {
            Button { queryFocused = false; viewedPerson = person } label: {
                HStack(spacing: 12) {
                    RemoteAvatar(name: person.display_name, size: 48, source: .username(person.username ?? "", person.id))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(person.display_name).font(.headline).lineLimit(1)
                        Text("@" + (person.username ?? "")).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("查看资料")
            if store.searchActionID == person.id { ProgressView() }
            else {
                Button { queryFocused = false; pendingPublicUser = person; confirmAdd = true } label: {
                    Text("添加").font(.subheadline.weight(.semibold)).fixedSize()
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(ChatTheme.accent.opacity(0.12), in: Capsule())
                        .frame(minHeight: 44)
                }.buttonStyle(.borderless)
            }
        }.disabled(store.searchActionID != nil)
    }
    private func openFriend(_ person: Contact) {
        queryFocused = false
        perform { if await store.openSearchContact(person) { dismiss() } }
    }
    private func perform(_ operation: @escaping @MainActor () async -> Void) {
        let current = lifecycle, identity = store.auth?.contentIdentity
        Task {
            guard active, current == lifecycle, scenePhase == .active, identity != nil,
                  identity == store.auth?.contentIdentity, store.phase == .ready else { return }
            await operation()
        }
    }
    private func excerpt(_ text: String) -> String {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let matches = terms.compactMap { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) }
        guard let match = matches.min(by: { $0.lowerBound < $1.lowerBound }) else {
            return String(text.prefix(180)) + (text.count > 180 ? "…" : "")
        }
        let start = text[..<match.lowerBound].suffix(28).startIndex
        let end = text.index(match.upperBound, offsetBy: 84, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + String(text[start..<end]) + (end < text.endIndex ? "…" : "")
    }
    private func close() {
        active = false; lifecycle = UUID(); query = ""; queryFocused = false
        viewedPerson = nil; pendingPublicUser = nil; confirmAdd = false; store.clearSearch(); dismiss()
    }
}

private struct SearchContextScreen: View {
    @EnvironmentObject private var store: SessionStore
    let enterChat: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            Text(store.selectedSearchMessage?.chat.title ?? "消息上下文").font(.headline).padding(12)
            if store.loadingSearchContext {
                Spacer(); ProgressView("正在加载上下文…"); Spacer()
            } else if let error = store.searchContextError {
                Spacer()
                Text(error).foregroundColor(.secondary).multilineTextAlignment(.center).padding()
                Button("重试") { if let hit = store.selectedSearchMessage { Task { await store.loadSearchContext(hit) } } }.frame(minHeight: 44)
                Spacer()
            } else if let context = store.searchContext {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(context.messages) { message in
                                VStack(alignment: .leading, spacing: 6) {
                                    if message.id == context.message_id {
                                        Label("搜索命中", systemImage: "magnifyingglass").font(.caption.weight(.semibold)).foregroundColor(ChatTheme.accent)
                                    }
                                    MessageBubble(message: message)
                                }.padding(8)
                                    .background(message.id == context.message_id ? ChatTheme.accent.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 20))
                                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(message.id == context.message_id ? ChatTheme.accent : Color.clear, lineWidth: 1.5))
                                    .id(message.id)
                            }
                        }.padding(12)
                    }.onAppear { proxy.scrollTo(context.message_id, anchor: .center) }
                }.background(ChatTheme.chatCanvas)
                Button("进入会话", action: enterChat).buttonStyle(ChatPrimaryButtonStyle()).padding(16)
            } else { Spacer() }
        }
    }
}

struct ContactsScreen: View {
    @EnvironmentObject private var store: SessionStore
    let openSettings: () -> Void
    @State private var search = ""
    @State private var viewIsActive = false
    @State private var viewLifecycle = UUID()
    @State private var showAddContact = false
    @State private var viewedFriend: Contact?
    @FocusState private var searching: Bool
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var visibleContacts: [Contact] {
        guard !query.isEmpty else { return store.contacts }
        let usernameQuery = query.hasPrefix("@") ? String(query.dropFirst()) : query
        return store.contacts.filter {
            $0.display_name.localizedCaseInsensitiveContains(query) ||
            ($0.username?.localizedCaseInsensitiveContains(usernameQuery) == true)
        }
    }
    private var contactError: String? {
        guard let message = store.contactsErrorMessage, !message.isEmpty else { return nil }
        return message
    }

    var body: some View {
        Group {
            if store.auth?.canChat == true { contactsList }
            else {
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: store.auth?.canActivate == true ? "person.2" : "hourglass")
                            .font(.system(size: 44, weight: .light)).foregroundColor(ChatTheme.accent)
                        Text(store.auth?.canActivate == true ? "还未开通好友" : store.auth?.waitingTitle ?? "正在确认账号状态")
                            .font(.title2.bold())
                        Text(store.auth?.canActivate == true ? "在设置中绑定卡密，开通后按卡类型查看相应好友。" : store.auth?.waitingDetail ?? "请稍后刷新账号状态。")
                            .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                        Button("前往设置", action: openSettings).buttonStyle(ChatPrimaryButtonStyle())
                        ErrorNotice()
                    }.frame(maxWidth: 360).padding(.horizontal, 28).padding(.top, 90).padding(.bottom, 32).frame(maxWidth: .infinity)
                }.refreshable { await store.refreshStatus() }
            }
        }
        .background(ChatTheme.surface.ignoresSafeArea()).navigationTitle("好友").navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if store.auth?.canChat == true {
                    Button { store.contactsErrorMessage = nil; showAddContact = true } label: {
                        Image(systemName: "person.badge.plus")
                    }.accessibilityLabel("添加好友").disabled(store.openingContactID != nil || store.addingContact)
                }
            }
        }
        .sheet(isPresented: $showAddContact) { AddContactScreen().environmentObject(store) }
        .sheet(item: $viewedFriend) { contact in
            PersonProfileScreen(source: .contact(contact.id), name: contact.display_name,
                                openChat: { openFriend(contact) })
        }
        .task(id: store.auth?.contentIdentity) {
            guard store.phase == .ready, store.auth?.canChat == true else { return }
            repeat {
                await store.refreshContacts()
                do { try await Task.sleep(nanoseconds: 45_000_000_000) } catch { return }
            } while !Task.isCancelled && store.phase == .ready
        }
        .onAppear { viewIsActive = true }
        .onDisappear {
            viewIsActive = false; viewLifecycle = UUID(); search = ""; searching = false
            viewedFriend = nil
            store.cancelContactOpening()
            showAddContact = false; store.cancelContactAdding()
        }
        .onChange(of: store.auth?.contentIdentity) { _ in
            viewLifecycle = UUID(); search = ""; searching = false
            viewedFriend = nil
            store.cancelContactOpening()
            showAddContact = false; store.cancelContactAdding()
        }
    }

    private func openFriend(_ contact: Contact) {
        guard store.openingContactID == nil, store.auth?.canChat == true else { return }
        searching = false
        let lifecycle = viewLifecycle
        Task {
            guard viewIsActive, lifecycle == viewLifecycle else { return }
            await store.openContact(contact)
        }
    }
    private var contactsList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("搜索姓名或用户名", text: $search).disableAutocorrection(true).textInputAutocapitalization(.never)
                    .focused($searching).submitLabel(.search).onSubmit { searching = false }
                    .accessibilityIdentifier("contacts.search")
                if store.loadingContacts { ProgressView().scaleEffect(0.8).accessibilityLabel("正在同步好友") }
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }
                        .frame(width: 44, height: 44).accessibilityLabel("清除好友搜索")
                }
            }.padding(.horizontal, 12).frame(minHeight: 44)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 13))
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 14)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if let message = contactError {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(message, systemImage: "exclamationmark.circle.fill")
                                .font(.footnote).foregroundColor(.red).fixedSize(horizontal: false, vertical: true)
                            Button("重新同步好友") { Task { await store.refreshContacts() } }
                                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                                .disabled(store.loadingContacts || store.openingContactID != nil)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 12)).padding(16)
                    }
                    if visibleContacts.isEmpty { emptyContacts.padding(.horizontal, 28).padding(.vertical, 64) }
                    else {
                        ForEach(visibleContacts) { contact in
                            ContactRow(contact: contact, opening: store.openingContactID == contact.id,
                                       showProfile: { searching = false; viewedFriend = contact },
                                       openChat: { openFriend(contact) })
                                .disabled(store.openingContactID != nil)
                            Divider().padding(.leading, 80)
                        }
                    }
                }.frame(maxWidth: .infinity).padding(.bottom, 24)
            }.refreshable { await store.refreshContacts() }.dismissKeyboardOnScroll().accessibilityLabel("Telegram 好友列表")
        }
    }

    @ViewBuilder private var emptyContacts: some View {
        if store.loadingContacts && store.contacts.isEmpty {
            VStack(spacing: 16) {
                ProgressView()
                Text("正在同步好友…").font(.subheadline).foregroundColor(.secondary)
            }.frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 12) {
                Image(systemName: contactError != nil && store.contacts.isEmpty ? "wifi.exclamationmark" : "person.2")
                    .font(.system(size: 42, weight: .light)).foregroundColor(ChatTheme.accent)
                Text(!query.isEmpty ? "没有找到好友" : contactError != nil ? "暂时无法加载好友" : "暂无好友")
                    .font(.title3.weight(.semibold))
                Text(!query.isEmpty ? "试试其他姓名或用户名。" : contactError != nil ? "检查网络后重新同步。" : "可以按用户名添加好友，点好友查看资料，点右侧气泡发送消息。")
                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                if !query.isEmpty {
                    Button("显示全部好友") { search = ""; searching = false }.frame(minHeight: 44)
                } else if contactError == nil {
                    Button("刷新好友") { Task { await store.refreshContacts() } }
                        .frame(minHeight: 44).disabled(store.loadingContacts || store.openingContactID != nil)
                }
            }.frame(maxWidth: .infinity)
        }
    }
}

private struct AddContactScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var username = ""
    @State private var viewIsActive = false
    @FocusState private var usernameFocused: Bool
    var body: some View {
        AppNavigation {
            Form {
                Section {
                    TextField("Telegram 用户名", text: $username)
                        .textInputAutocapitalization(.never).disableAutocorrection(true).focused($usernameFocused)
                        .submitLabel(.done).onSubmit(add).accessibilityIdentifier("contacts.add.username")
                    Text("可以输入 @ 开头的用户名。添加后，此人会成为当前 Telegram 账号的联系人；不会自动发送消息。")
                        .font(.footnote).foregroundColor(.secondary)
                } header: { Text("按用户名添加") }
                if let error = store.contactsErrorMessage {
                    Section { Text(error).font(.footnote).foregroundColor(.red) }
                }
                Section {
                    Button(action: add) {
                        HStack(spacing: 8) {
                            if store.addingContact { ProgressView() }
                            Text("添加好友")
                        }.frame(maxWidth: .infinity, minHeight: 44)
                    }.disabled(store.addingContact || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.auth?.canChat != true)
                }
            }.navigationTitle("添加好友").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } } }
        }.tint(ChatTheme.accent)
        .onAppear { viewIsActive = true }
        .onDisappear { clearInput() }
        .onChange(of: store.auth?.contentIdentity) { _ in clearInput(); dismiss() }
        .onChange(of: scenePhase) { if $0 != .active { clearInput(); dismiss() } }
    }
    private func add() {
        guard !store.addingContact, let identity = store.auth?.contentIdentity else { return }
        let submitted = username
        usernameFocused = false
        Task {
            guard viewIsActive, store.auth?.contentIdentity == identity else { return }
            if await store.addContact(submitted), viewIsActive, store.auth?.contentIdentity == identity {
                username = ""; dismiss()
            }
        }
    }
    private func clearInput() {
        viewIsActive = false; username = ""; usernameFocused = false
        store.cancelContactAdding()
    }
}

private struct ContactRow: View {
    let contact: Contact
    let opening: Bool
    let showProfile: () -> Void
    let openChat: () -> Void
    private var username: String? {
        guard let name = contact.username?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name.hasPrefix("@") ? name : "@" + name
    }
    private var name: String {
        let value = contact.display_name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? username ?? "未命名联系人" : value
    }
    var body: some View {
        HStack(spacing: 0) {
            Button(action: showProfile) {
                HStack(spacing: 12) {
                    RemoteAvatar(name: name, size: 52, source: .contact(contact.id))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(name).font(.body.weight(.semibold)).foregroundColor(.primary).lineLimit(1)
                        Text(contact.status ?? username ?? "Telegram 联系人").font(.subheadline)
                            .foregroundColor(contact.online == true ? ChatTheme.accent : .secondary).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.leading, 16).padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(ChatRowButtonStyle()).accessibilityHint("查看好友资料")
            Button(action: openChat) {
                Group {
                    if opening { ProgressView() }
                    else { Image(systemName: "bubble.left").font(.body).foregroundColor(ChatTheme.accent) }
                }.frame(width: 48, height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.trailing, 6)
                .accessibilityLabel(opening ? "正在打开会话" : "给\(name)发消息")
        }
    }
}

private struct ChatRow: View {
    let chat: Chat
    var changing = false
    var body: some View {
        HStack(spacing: 12) {
            RemoteAvatar(name: chat.title, size: 54, source: .chat(chat.id))
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if chat.isChannel || chat.isGroup {
                        Image(systemName: chat.isChannel ? "megaphone.fill" : "person.2.fill").font(.caption).foregroundColor(.secondary)
                    }
                    Text(chat.title).font(.body.weight(.semibold)).foregroundColor(.primary).lineLimit(1)
                }
                Text(chat.last_message.isEmpty ? "暂无文字消息" : chat.last_message)
                    .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if changing { ProgressView().accessibilityLabel("正在更新会话") }
            else if chat.unread_count > 0 {
                Text(chat.unread_count > 999 ? "999+" : String(chat.unread_count))
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundColor(.white)
                    .padding(.horizontal, 7).frame(minWidth: 23, minHeight: 23)
                    .background(ChatTheme.actionFill, in: Capsule())
                    .accessibilityLabel("\(chat.unread_count) 条未读消息")
            }
            if chat.isPinned { Image(systemName: "pin.fill").font(.caption).foregroundColor(.secondary).accessibilityLabel("已置顶") }
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct VisibleFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, last in last }) }
}
struct ChatScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    let backTitle: String
    @State private var text = ""
    @State private var composerFocused = false
    @State private var composerHeight: CGFloat = 42
    @State private var showingProfile = false
    @State private var groupProfile = false
    @State private var memberProfile: Contact?
    @State private var community: Community?
    @State private var replying: Message?
    @State private var quoteID: String?
    @State private var flashID: String?
    @State private var requestedCaret: Int?
    @State private var cursor = 0
    @State private var mentions: [DraftMention] = []
    @State private var suggestions: [Contact] = []
    @State private var memberNotice: String?
    @State private var showingStickers = false
    @State private var sendingStickerID: String?
    @State private var visibleIncoming = Set<String>()
    @State private var nearBottom = true
    @State private var didInitialScroll = false
    @State private var visibleLifecycle = UUID()
    @State private var viewIsActive = false
    @State private var firstVisibleID: String?
    private let bottomID = "message-list-bottom"
    private var canCompose: Bool {
        writable && !store.busy && sendingStickerID == nil && store.chat?.id == chat.id && store.auth?.canChat == true
    }
    private var writable: Bool { chat.canCompose && community?.can_send != false }
    private var canSend: Bool { canCompose && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.utf16.count <= 4096 }
    private var isPrivateChat: Bool { (Int64(chat.id) ?? 0) > 0 }

    init(chat: Chat, backTitle: String = "聊天") { self.chat = chat; self.backTitle = backTitle }

    private var timeline: some View {
        GeometryReader { viewport in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if store.hasMore {
                            Button { loadEarlier(reader) } label: {
                                HStack(spacing: 8) {
                                    if store.loadingMessages { ProgressView() }
                                    Text("加载更早消息")
                                }.font(.footnote).frame(minHeight: 44)
                            }.disabled(store.loadingMessages)
                        }
                        if store.messages.isEmpty { messagePlaceholder.padding(.vertical, 72).frame(maxWidth: .infinity) }
                        ForEach(Array(store.messages.enumerated()), id: \.element.id) { index, message in
                            if startsDay(at: index) { dayLabel(message.date) }
                            timelineRow(message)
                                .padding(.vertical, 2)
                                .background(flashID == message.id ? ChatTheme.accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 17))
                                .id(message.id)
                                .background(GeometryReader { geometry in
                                    Color.clear.preference(key: VisibleFrames.self,
                                        value: [message.id: geometry.frame(in: .named("messageViewport"))])
                                })
                        }
                        Color.clear.frame(height: 1).id(bottomID)
                    }.padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6)
                }
                .coordinateSpace(name: "messageViewport").dismissKeyboardOnScroll()
                .onPreferenceChange(VisibleFrames.self) { frames in
                    let visibleFrames = frames.filter { $0.value.maxY > 0 && $0.value.minY < viewport.size.height }
                    let firstID = visibleFrames.min { $0.value.minY < $1.value.minY }?.key
                    let incoming = Set(store.messages.filter { !$0.outgoing }.map(\.id))
                    let visible = Set(visibleFrames.keys).intersection(incoming)
                    let lastID = store.messages.last?.id
                    let latestIsNearBottom = lastID.map { id in
                        frames[id].map { $0.maxY > 0 && $0.maxY <= viewport.size.height + 72 } ?? false
                    } ?? true
                    let lifecycle = visibleLifecycle
                    Task { @MainActor in
                        guard viewIsActive, lifecycle == visibleLifecycle, scenePhase == .active,
                              store.chat?.id == chat.id, store.auth?.canChat == true,
                              store.messages.last?.id == lastID else { return }
                        nearBottom = latestIsNearBottom
                        firstVisibleID = firstID
                        visibleIncoming = visible
                        store.replaceVisible(showingProfile || groupProfile || memberProfile != nil || quoteID != nil ? [] : visible)
                    }
                }
                .onChange(of: store.messages.last?.id) { id in
                    guard id != nil else {
                        nearBottom = true; firstVisibleID = nil; didInitialScroll = false
                        return
                    }
                    if !didInitialScroll || nearBottom || store.messages.last?.outgoing == true {
                        scrollToBottom(reader, animated: didInitialScroll); didInitialScroll = true
                    }
                }
                .onChange(of: viewport.size.height) { _ in if nearBottom { scrollToBottom(reader, animated: false) } }
                .onChange(of: flashID) { id in
                    guard let id = id else { return }
                    withAnimation(.easeOut(duration: 0.18)) { reader.scrollTo(id, anchor: .center) }
                }
                .task(id: flashID) {
                    guard flashID != nil else { return }
                    do { try await Task.sleep(nanoseconds: 1_600_000_000) } catch { return }
                    flashID = nil
                }
                .overlay(alignment: .bottomTrailing) {
                    if !nearBottom && !store.messages.isEmpty {
                        Button { scrollToBottom(reader, animated: true) } label: {
                            Image(systemName: "arrow.down").font(.body.weight(.semibold)).foregroundColor(ChatTheme.accent)
                                .frame(width: 44, height: 44).modifier(GlassSurface(radius: 22))
                        }.padding(12).accessibilityLabel("滚动到最新消息")
                    }
                }
            }
        }
    }
    var body: some View {
        GeometryReader { available in
            // Give the timeline its actual visible height. Rows behind the keyboard
            // or sticker picker must never count as visible for read receipts.
            VStack(spacing: 0) {
                timeline
                if writable {
                    if let target = replying { replyBanner(target) }
                    if let token = activeMention { suggestionsList(token) }
                    composer
                } else {
                    Button { groupProfile = true } label: {
                        Label(chat.isChannel ? "频道资料" : "此群暂不可发言 · 查看资料",
                              systemImage: chat.isChannel ? "megaphone" : "person.2")
                            .frame(maxWidth: .infinity, minHeight: 46).modifier(GlassSurface(radius: 24))
                    }.padding(.horizontal, 14).padding(.vertical, 8)
                }
                if showingStickers && writable {
                    StickerPalette(sendingID: sendingStickerID, onSelect: sendSticker,
                                   onClose: { showingStickers = false })
                        .frame(height: min(320, max(140, available.size.height * 0.38)))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .background(ChatTheme.chatCanvas.ignoresSafeArea())
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { clearDraft(); store.back() } label: { Label(backTitle, systemImage: "chevron.left") }.accessibilityLabel("返回\(backTitle)列表")
            }
            ToolbarItem(placement: .principal) {
                if isPrivateChat {
                    Button {
                        composerFocused = false
                        showingStickers = false
                        store.replaceVisible([])
                        showingProfile = true
                    } label: { chatTitle }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看\(chat.title)的资料")
                    .accessibilityIdentifier("chat.profile")
                } else {
                    Button { composerFocused = false; showingStickers = false; store.replaceVisible([]); groupProfile = true } label: { chatTitle }
                        .buttonStyle(.plain).accessibilityLabel("查看\(chat.title)的资料")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if store.loadingMessages { ProgressView().scaleEffect(0.8).accessibilityLabel("正在同步消息") }
            }
        }
        .sheet(isPresented: $showingProfile, onDismiss: {
            guard viewIsActive, scenePhase == .active, store.chat?.id == chat.id, store.auth?.canChat == true else { return }
            store.replaceVisible(visibleIncoming)
        }) {
            PersonProfileScreen(source: .chat(chat.id), name: chat.title, openChat: nil)
        }
        .telegramLinks()
        .sheet(isPresented: $groupProfile, onDismiss: resumeReading) { CommunityScreen(chat: chat) }
        .sheet(item: $memberProfile, onDismiss: resumeReading) { person in
            PersonProfileScreen(source: .member(chat.id, person.id), name: person.display_name, openChat: nil)
        }
        .sheet(isPresented: Binding(get: { quoteID != nil }, set: { if !$0 { quoteID = nil } }), onDismiss: resumeReading) {
            if let id = quoteID { QuotedWindow(chatID: chat.id, messageID: id) }
        }
        .task(id: store.jumpMessageID) {
            guard let id = store.jumpMessageID, store.chat?.id == chat.id else { return }
            store.jumpMessageID = nil
            jump(id)
        }
        .task(id: chat.can_send) {
            guard !isPrivateChat else { return }
            if let info = try? await store.community(chat.id), !Task.isCancelled { community = info }
        }
        .onChange(of: composerFocused) { if $0 { showingStickers = false } }
        .onAppear { viewIsActive = true }
        .onDisappear {
            viewIsActive = false; visibleLifecycle = UUID(); store.replaceVisible([])
            if !showingProfile { clearDraft() }
        }
        .onChange(of: scenePhase) {
            if $0 != .active {
                viewIsActive = false; visibleLifecycle = UUID(); showingProfile = false
                clearDraft(); store.replaceVisible([])
            }
        }
    }
    private var chatTitle: some View {
        HStack(spacing: 8) {
            RemoteAvatar(name: chat.title, size: 32, source: .chat(chat.id))
            VStack(spacing: 1) {
                Text(chat.title).font(.headline).foregroundColor(.primary).lineLimit(1)
                if let n = community?.member_count {
                    Text(chat.isChannel ? "\(n) 位订阅者" : "\(n) 位成员").font(.caption2).foregroundColor(.secondary)
                }
            }
            if isPrivateChat {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
        }.frame(minHeight: 44).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    @ViewBuilder private var messagePlaceholder: some View {
        if store.loadingMessages { ProgressView("正在载入消息…").font(.subheadline) }
        else {
            VStack(spacing: 12) {
                Image(systemName: store.errorMessage == nil ? "bubble.left" : "wifi.exclamationmark").font(.system(size: 34, weight: .light)).foregroundColor(ChatTheme.accent)
                Text(store.errorMessage == nil ? "还没有消息" : "消息暂时无法加载").font(.headline)
                if store.errorMessage == nil && store.auth?.licenseKind == .timed {
                    Text("请主动发送首条消息开启本期私聊，不会导入此前旧内容。").font(.subheadline).foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                if store.errorMessage != nil { Button("重新加载") { Task { await store.refreshCurrentChat() } }.frame(minHeight: 44) }
            }
        }
    }
    private var composer: some View {
        VStack(spacing: 8) {
            ErrorNotice()
            HStack(alignment: .bottom, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("消息").font(.body).foregroundColor(.secondary).padding(.horizontal, 12).padding(.top, 10).allowsHitTesting(false)
                    }
                    ComposerTextView(text: $text, focused: $composerFocused, height: $composerHeight,
                                     cursor: $cursor, requestedCaret: $requestedCaret, mentions: $mentions)
                        .frame(height: composerHeight).accessibilityIdentifier("chat.composer")
                }.frame(maxWidth: .infinity)
                Button {
                    composerFocused = false
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { showingStickers.toggle() }
                } label: {
                    Image(systemName: showingStickers ? "face.smiling.fill" : "face.smiling")
                        .font(.system(size: 25, weight: .regular))
                        .foregroundColor(showingStickers ? ChatTheme.accent : .secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.auth?.canChat != true)
                .accessibilityLabel(showingStickers ? "收起贴纸" : "选择贴纸")
                .accessibilityIdentifier("chat.stickers")
                Button(action: send) {
                    Group {
                        if store.busy && sendingStickerID == nil { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold)) }
                    }.foregroundColor(.white).frame(width: 44, height: 44)
                        .background(canSend || (store.busy && sendingStickerID == nil) ? ChatTheme.actionFill : Color(.tertiaryLabel), in: Circle())
                }.buttonStyle(.plain).disabled(!canSend).accessibilityLabel("发送消息").accessibilityIdentifier("chat.send")
            }.padding(6).modifier(GlassSurface(radius: 28))
            if text.utf16.count > 3600 {
                Text("\(text.utf16.count) / 4096").font(.caption2).monospacedDigit()
                    .foregroundColor(text.utf16.count > 4096 ? .red : .secondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 8)
    }
    private func startsDay(at index: Int) -> Bool {
        index == 0 || !Calendar.current.isDate(Date(timeIntervalSince1970: store.messages[index - 1].date), inSameDayAs: Date(timeIntervalSince1970: store.messages[index].date))
    }
    private func dayLabel(_ timestamp: Double) -> some View {
        Text(Date(timeIntervalSince1970: timestamp).formatted(date: .abbreviated, time: .omitted))
            .font(.caption2.weight(.medium)).foregroundColor(.secondary).padding(.horizontal, 10).padding(.vertical, 5)
            .background(ChatTheme.surface.opacity(0.9), in: Capsule()).padding(.vertical, 9)
    }
    private func scrollToBottom(_ reader: ScrollViewProxy, animated: Bool) {
        withAnimation(animated && !reduceMotion ? .easeOut(duration: 0.2) : nil) { reader.scrollTo(bottomID, anchor: .bottom) }
    }
    private func loadEarlier(_ reader: ScrollViewProxy) {
        let anchor = firstVisibleID
        let previousFirst = store.messages.first?.id
        let lifecycle = visibleLifecycle
        Task {
            await store.loadMore()
            await Task.yield()
            guard viewIsActive, lifecycle == visibleLifecycle, store.chat?.id == chat.id,
                  store.messages.first?.id != previousFirst, let anchor = anchor,
                  store.messages.contains(where: { $0.id == anchor }) else { return }
            withAnimation(nil) { reader.scrollTo(anchor, anchor: .top) }
        }
    }
    private func send() {
        guard canSend else { return }
        let outgoing = text, references = mentions, quote = replying?.id
        Task {
            guard store.chat?.id == chat.id else { return }
            if await store.send(outgoing, replyTo: quote, mentions: references) {
                if text == outgoing { text = ""; mentions = []; cursor = 0; requestedCaret = nil }
                if replying?.id == quote { replying = nil }
            }
        }
    }
    private func sendSticker(_ sticker: Sticker) {
        guard canCompose, showingStickers, viewIsActive, scenePhase == .active else { return }
        let lifecycle = visibleLifecycle
        sendingStickerID = sticker.id
        let quote = replying?.id
        Task {
            defer { sendingStickerID = nil }
            guard viewIsActive, lifecycle == visibleLifecycle, scenePhase == .active,
                  store.chat?.id == chat.id else { return }
            if await store.sendSticker(chatID: chat.id, sticker: sticker, replyTo: quote),
               viewIsActive, lifecycle == visibleLifecycle, store.chat?.id == chat.id {
                if replying?.id == quote { replying = nil }
                // Sending a sticker leaves the user's text draft intact.
                showingStickers = false
            }
        }
    }
    private func clearDraft() {
        replying = nil; mentions = []; cursor = 0; requestedCaret = nil; suggestions = []
        memberProfile = nil; groupProfile = false; quoteID = nil
        text = ""; composerFocused = false; showingStickers = false; visibleIncoming = []
    }
}

private struct MessageBubble: View {
    let message: Message
    var showOriginal: ((String) -> Void)? = nil
    var showMember: ((Contact) -> Void)? = nil
    @ViewBuilder private var authorAndQuote: some View {
        if let person = message.sender, !message.outgoing {
            if let showMember = showMember, (Int64(person.id) ?? 0) > 0 {
                Button { showMember(person) } label: {
                    Text(person.display_name).font(.subheadline.bold()).lineLimit(1).foregroundColor(ChatTheme.accent)
                }.buttonStyle(.plain).accessibilityHint("查看群成员资料")
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(person.display_name).font(.subheadline.bold()).foregroundColor(ChatTheme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        if let quote = message.reply {
            Button { showOriginal?(quote.id) } label: {
                HStack(spacing: 8) {
                    Capsule().fill(ChatTheme.accent).frame(width: 3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(quote.sender_name ?? "引用消息").font(.caption.bold()).foregroundColor(ChatTheme.accent).lineLimit(1)
                        Text(quote.text).font(.subheadline).lineLimit(2).foregroundColor(.primary)
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.fixedSize(horizontal: false, vertical: true)
                    .padding(8).background(ChatTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(showOriginal == nil).accessibilityHint("定位原消息")
        }
    }
    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if message.outgoing { Spacer(minLength: 48) }
            if !message.outgoing, let person = message.sender, (Int64(person.id) ?? 0) > 0 {
                Button { showMember?(person) } label: {
                    RemoteAvatar(name: person.display_name, size: 32, source: .member(message.chat_id, person.id))
                }.buttonStyle(.plain).accessibilityLabel("查看\(person.display_name)的资料")
                    .disabled(showMember == nil).padding(.trailing, 7)
            }
            if let sticker = message.sticker {
                VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 4) {
                    authorAndQuote
                    StickerArtwork(sticker: sticker, sending: false, onSelect: nil)
                        .id(sticker.id).frame(width: 148, height: 148)
                    metadata.padding(.horizontal, 9).padding(.vertical, 4)
                        .background(ChatTheme.surface.opacity(0.9), in: Capsule())
                }
            } else {
                VStack(alignment: .trailing, spacing: 5) {
                    authorAndQuote
                    if message.media != nil { MessageMediaView(message: message) }
                    else { RichMessageText(message: message).frame(maxWidth: message.sender != nil || message.reply != nil ? .infinity : nil, alignment: .leading) }
                    metadata
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(message.outgoing ? ChatTheme.outgoing : ChatTheme.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.primary.opacity(0.025), lineWidth: 0.5))
                .accessibilityElement(children: .contain)
            }
            if !message.outgoing { Spacer(minLength: 48) }
        }
    }
    private var metadata: some View {
        HStack(spacing: 4) {
            Text(Date(timeIntervalSince1970: message.date).formatted(date: .omitted, time: .shortened))
            if message.outgoing {
                if message.status == "pending" {
                    Image(systemName: "clock").accessibilityHidden(true)
                    Text("发送中")
                } else if message.status == "failed" {
                    Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                    Text("发送失败")
                } else if let read = message.is_read {
                    HStack(spacing: 3) {
                        HStack(spacing: -6) {
                            Image(systemName: "checkmark")
                            if read { Image(systemName: "checkmark") }
                        }.font(.caption2.bold()).accessibilityHidden(true)
                        Text(read ? "已读" : "未读")
                    }.foregroundColor(read ? ChatTheme.accent : .secondary)
                } else if message.status == "sent" {
                    // An absent Telegram cursor does not imply an unread message.
                    Text("已发送")
                }
            }
        }
        .font(.caption2).foregroundColor(message.status == "failed" ? .red : .secondary)
        .accessibilityElement(children: .combine)
    }
}

private struct StickerPalette: View {
    @EnvironmentObject private var store: SessionStore
    let sendingID: String?
    let onSelect: (Sticker) -> Void
    let onClose: () -> Void
    @State private var stickers: [Sticker] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("贴纸").font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("收起贴纸")
            }.padding(.leading, 20).padding(.trailing, 8)
            if loading {
                ProgressView("正在加载贴纸…").font(.footnote).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if stickers.isEmpty {
                VStack(spacing: 4) {
                    Text(failed ? "贴纸暂时无法加载" : "暂无可用贴纸").font(.subheadline).foregroundColor(.secondary)
                    Button { attempt += 1 } label: { Label("重新加载", systemImage: "arrow.clockwise").frame(minHeight: 44) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 70, maximum: 100), spacing: 10)], spacing: 10) {
                        ForEach(stickers) { sticker in
                            StickerArtwork(sticker: sticker, sending: sendingID == sticker.id) {
                                onSelect(sticker)
                            }
                            .disabled(sendingID != nil || store.busy || store.auth?.canChat != true)
                        }
                    }.padding(.horizontal, 14).padding(.bottom, 14)
                }
            }
        }
        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 8)
        .task(id: attempt) {
            guard stickers.isEmpty else { return }
            loading = true; failed = false
            defer { if !Task.isCancelled { loading = false } }
            do {
                let result = try await store.loadStickers()
                guard !Task.isCancelled else { return }
                stickers = result
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }
}

private struct StickerArtwork: View {
    @EnvironmentObject private var store: SessionStore
    let sticker: Sticker
    let sending: Bool
    let onSelect: (() -> Void)?
    @State private var bitmap: UIImage?
    @State private var useEmoji = false
    @State private var loading = true
    @State private var attempt = 0

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if sending || loading {
                    ProgressView().accessibilityLabel(sending ? "正在发送贴纸" : "正在加载贴纸")
                } else if let bitmap = bitmap {
                    if let onSelect = onSelect {
                        Button(action: onSelect) {
                            Image(uiImage: bitmap).resizable().scaledToFit().padding(3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("发送贴纸 \(sticker.emoji)")
                    } else {
                        Image(uiImage: bitmap).resizable().scaledToFit().accessibilityLabel("贴纸 \(sticker.emoji)")
                    }
                } else if useEmoji {
                    // An incoming animated sticker can lack a static preview.
                    Text(sticker.emoji).font(.system(size: 88)).lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("贴纸 \(sticker.emoji)")
                } else {
                    // Do not send an image whose preview is unavailable.
                    Button { attempt += 1 } label: {
                        VStack(spacing: 5) {
                            if onSelect == nil && !sticker.emoji.isEmpty {
                                Text(sticker.emoji).font(.largeTitle)
                            } else {
                                Image(systemName: "arrow.clockwise").font(.title3)
                            }
                            Text("轻点重试").font(.caption2)
                        }
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ChatTheme.canvas, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain).accessibilityLabel("贴纸 \(sticker.emoji) 加载失败，轻点重试")
                }
            }
            .task(id: attempt) {
                guard bitmap == nil else { return }
                loading = true
                defer { if !Task.isCancelled { loading = false } }
                if attempt == 0, let encoded = sticker.image, let bytes = Data(base64Encoded: encoded),
                   let image = decode(bytes) {
                    bitmap = image
                    return
                }
                do {
                    try Task.checkCancellation()
                    let data = try await store.stickerImage(sticker.id)
                    guard !Task.isCancelled else { return }
                    if let data = data {
                        bitmap = decode(data)
                    } else {
                        useEmoji = onSelect == nil && !sticker.emoji.isEmpty
                    }
                } catch {
                    if !Task.isCancelled { useEmoji = false }
                }
            }
    }

    private func decode(_ data: Data) -> UIImage? {
        guard data.count <= 1_048_576, let image = UIImage(data: data),
              image.size.width > 0, image.size.height > 0,
              image.size.width <= 1024, image.size.height <= 1024 else { return nil }
        return image
    }
}

// UITextView preserves multiline editing and selection on the iOS 15 fallback as well.
private struct ComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    @Binding var height: CGFloat
    @Binding var cursor: Int
    @Binding var requestedCaret: Int?
    @Binding var mentions: [DraftMention]
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.tintColor = UIColor(ChatTheme.accent)
        view.textContainerInset = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 10)
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.accessibilityLabel = "消息"
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        if let next = requestedCaret {
            view.selectedRange = NSRange(location: min(next, view.text.utf16.count), length: 0)
            DispatchQueue.main.async {
                if requestedCaret == next { requestedCaret = nil }
            }
        }
        if focused && !view.isFirstResponder && view.window != nil { view.becomeFirstResponder() }
        if !focused && view.isFirstResponder { view.resignFirstResponder() }
        context.coordinator.resize(view)
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposerTextView
        init(_ parent: ComposerTextView) { self.parent = parent }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            parent.mentions = parent.mentions.compactMap { $0.edited(range: range, replacement: text) }
            return true
        }
        func textViewDidChangeSelection(_ view: UITextView) {
            guard view.isFirstResponder, view.markedTextRange == nil, view.selectedRange.location != NSNotFound else { return }
            let location = view.selectedRange.length == 0 ? view.selectedRange.location : -1
            if parent.cursor != location { DispatchQueue.main.async { [weak self] in self?.parent.cursor = location } }
        }
        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            parent.cursor = view.markedTextRange == nil ? view.selectedRange.location : -1
            parent.mentions = parent.mentions.filter { $0.matches(view.text) }
            resize(view)
        }
        func textViewDidBeginEditing(_ view: UITextView) { parent.focused = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.focused = false }
        func resize(_ view: UITextView) {
            let width = view.bounds.width > 0 ? view.bounds.width : 240
            let natural = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            let maximum = min(160, max(126, (view.font?.lineHeight ?? 22) * 5 + 20))
            let next = min(maximum, max(42, natural))
            view.isScrollEnabled = natural > maximum
            guard abs(parent.height - next) > 0.5 else { return }
            DispatchQueue.main.async { [weak self] in self?.parent.height = next }
        }
    }
}

struct AccountScreen: View {
    @State private var activationFailure: String?
    @State private var activationAttempt = UUID()
    @EnvironmentObject private var store: SessionStore
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmInstall = false
    @State private var pendingInstallURL: URL?
    @State private var confirmLogout = false
    @State private var checkingUpdate = false
    @State private var key = ""
    @State private var renewalKey = ""
    @FocusState private var keyFocused: Bool
    @FocusState private var renewalFocused: Bool
    private var expiry: Double? {
        guard store.auth?.user?.account_id != nil else { return nil }
        return store.auth?.expires_at ?? store.auth?.user?.license_expires_at
    }
    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Avatar(title: store.auth?.user?.username ?? "我", size: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(store.auth?.user?.username ?? "我的账号").font(.title3.bold())
                        Label("桥聊账号", systemImage: "person.crop.circle").font(.subheadline).foregroundColor(.secondary)
                    }
                }.padding(.vertical, 9)
                if let expiry = expiry {
                    settingsValue("有效期至", symbol: "clock", value: Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        settingsValue("剩余时间", symbol: "hourglass", value: remainingText(store.remainingLicenseSeconds ?? max(0, expiry - Date().timeIntervalSince1970)))
                    }
                }
                if let kind = store.auth?.licenseKind, store.auth?.user?.account_id != nil {
                    settingsValue("卡类型", symbol: "key", value: kind == .exclusive ? "专属卡" : "时长卡")
                    Text(store.auth?.contentDescription ?? "").font(.footnote).foregroundColor(.secondary)
                }
                if store.auth?.hasReservedAccount == true {
                    settingsValue("专属账号归属", symbol: "person.crop.circle.badge.checkmark", value: "已保留")
                    Text("到期后保留专属账号归属，绑定有效卡密可恢复使用；管理员显式转换账号成功后可解除该归属。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            } header: { Text("账号") }
            if store.auth?.canRenewTimedLicense == true {
                Section {
                    Text("输入一张未使用的时长卡，将时长累加到原到期时间；当前账号、好友和消息保持不变。")
                        .font(.subheadline).foregroundColor(.secondary)
                    SecureField("输入新的时长卡", text: $renewalKey)
                        .textInputAutocapitalization(.never).disableAutocorrection(true)
                        .focused($renewalFocused).submitLabel(.go).onSubmit(renew).frame(minHeight: 44)
                        .accessibilityIdentifier("settings.renewalCode")
                    Button(action: renew) {
                        HStack(spacing: 8) {
                            if store.renewingLicense { ProgressView() }
                            Text("累加时长并续期")
                        }.frame(maxWidth: .infinity, minHeight: 40)
                    }.disabled(renewalKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.renewingLicense || store.busy)
                        .accessibilityIdentifier("settings.renew")
                    if let notice = store.renewalMessage { Text(notice).font(.footnote).foregroundColor(.secondary) }
                    Button("刷新有效期") { renewalKey = ""; renewalFocused = false; Task { await store.refreshStatus() } }
                        .disabled(store.busy || store.renewingLicense).frame(minHeight: 36)
                } header: { Text("时长卡续期") }
                  footer: { Text("仅限有效期内续期。到期将退出并清除本机数据；服务器尽量删除双方的本期私聊消息，不允许双向删除时仅删除我方，并从我方账号移除本期新增好友。") }
            }
            if store.auth?.canActivate == true {
                Section {
                    Text(store.auth?.hasReservedAccount == true ? "绑定有效卡密，恢复保留账号的使用权。" : "绑定管理员提供的卡密后，按卡类型开通使用权限。")
                        .font(.subheadline).foregroundColor(.secondary)
                    SecureField("输入卡密", text: $key).textInputAutocapitalization(.never).disableAutocorrection(true)
                        .focused($keyFocused).submitLabel(.go).onSubmit(activate).frame(minHeight: 44)
                        .accessibilityIdentifier("settings.activationCode")
                    Button(action: activate) {
                        HStack(spacing: 8) {
                            if store.busy { ProgressView() }
                            Text("绑定并开通聊天")
                        }.frame(maxWidth: .infinity, minHeight: 40)
                    }.disabled(key.isEmpty || store.busy).accessibilityIdentifier("settings.activate")
                } header: { Text("绑定卡密") }
                  footer: { Text("绑定成功后开始计时。时长卡到期会退出并清除本机数据。服务器尽量删除双方的本期私聊消息，无法双向删除时仅删除我方记录，并从我方账号移除本期新增好友。") }
            } else if store.auth?.canChat != true {
                Section {
                    Label(store.auth?.waitingTitle ?? "正在确认账号状态", systemImage: "hourglass").font(.headline)
                    Text(store.auth?.waitingDetail ?? "请稍后刷新账号状态。").font(.subheadline).foregroundColor(.secondary)
                    Button("刷新账号状态") { key = ""; keyFocused = false; Task { await store.refreshStatus() } }
                        .disabled(store.busy).frame(minHeight: 36)
                } header: { Text("服务状态") }
            }
            Section {
                settingsValue("当前版本", symbol: "app.badge", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.4.4")
                Button {
                    checkingUpdate = true
                    Task { await store.checkUpdate(); checkingUpdate = false }
                } label: {
                    HStack {
                        SettingsIcon(symbol: "arrow.down.circle", color: ChatTheme.actionFill)
                        Text("检查安装包更新").foregroundColor(.primary)
                        Spacer()
                        if checkingUpdate { ProgressView() }
                        else { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(Color(.tertiaryLabel)) }
                    }.frame(minHeight: 36)
                }.disabled(checkingUpdate)
                if !store.updateDescription.isEmpty { Text(store.updateDescription).font(.footnote).foregroundColor(.secondary) }
                if store.installURL != nil {
                    Button { pendingInstallURL = store.installURL; confirmInstall = true } label: { Label("打开安装页面", systemImage: "safari") }.frame(minHeight: 36)
                }
            } header: { Text("版本与更新") }
            Section {
                Label("账号会话由服务器托管", systemImage: "server.rack").font(.subheadline)
                Text("消息经服务器转发。退出登录后，本机聊天内容与登录凭据会被清除。").font(.footnote).foregroundColor(.secondary)
            } header: { Text("隐私与会话") }
            if store.errorMessage != nil { Section { ErrorNotice().listRowInsets(EdgeInsets()) } }
            Section {
                Button("退出登录", role: .destructive) { confirmLogout = true }.frame(maxWidth: .infinity, minHeight: 36)
            } footer: {
                Text("桥聊 · 使用 Telegram API 的第三方客户端").frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .padding(.top, 12).padding(.bottom, 96)
            }
        }
        .listStyle(.insetGrouped).dismissKeyboardOnScroll().navigationTitle("设置").navigationBarTitleDisplayMode(.large)
        .alert("激活失败", isPresented: Binding(get: { activationFailure != nil }, set: { if !$0 { activationFailure = nil } })) {
            Button("知道了", role: .cancel) { activationFailure = nil }
        } message: { Text(activationFailure ?? "") }
        .alert("打开签名安装页面？", isPresented: $confirmInstall) {
            Button("取消", role: .cancel) { pendingInstallURL = nil }
            Button("继续") {
                if let url = pendingInstallURL, url == store.installURL { openURL(url) }
                pendingInstallURL = nil
            }
        } message: { Text("Safari 将打开你服务器上的安装页。是否安装仍由 iOS 系统确认。") }
        .confirmationDialog("退出当前账号？", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { key = ""; Task { await store.logout() } }
            Button("取消", role: .cancel) { }
        } message: { Text("本机聊天内容会被清除，下次需要重新登录。") }
        .onDisappear { clearPrivateInput() }
        .onChange(of: store.auth?.canActivate) { if $0 != true { key = ""; keyFocused = false } }
        .onChange(of: store.auth?.contentIdentity) { _ in clearPrivateInput() }
        .onChange(of: scenePhase) { if $0 != .active { clearPrivateInput() } }
    }
    private func activate() {
        guard store.auth?.canActivate == true, !key.isEmpty, !store.busy else { return }
        let submittedKey = key; key = ""; keyFocused = false
        let attempt = UUID()
        activationAttempt = attempt; activationFailure = nil
        Task {
            guard attempt == activationAttempt else { return }
            let failure = await store.activate(submittedKey)
            if attempt == activationAttempt && scenePhase == .active && store.auth?.canActivate == true {
                activationFailure = failure
            }
        }
    }
    private func renew() {
        guard store.auth?.canRenewTimedLicense == true, !renewalKey.isEmpty, !store.busy, !store.renewingLicense else { return }
        let submittedKey = renewalKey; renewalKey = ""; renewalFocused = false
        Task { await store.renewLicense(submittedKey) }
    }
    private func remainingText(_ seconds: TimeInterval) -> String {
        let total = Int(min(max(0, seconds.rounded(.up)), 315_360_000))
        let time = String(format: "%02d:%02d:%02d", (total % 86_400) / 3600, (total % 3600) / 60, total % 60)
        return total >= 86_400 ? "\(total / 86_400) 天 " + time : time
    }
    private func clearPrivateInput() {
        activationAttempt = UUID(); activationFailure = nil
        key = ""; keyFocused = false; renewalKey = ""; renewalFocused = false
        store.cancelLicenseRenewal()
        confirmInstall = false; pendingInstallURL = nil; confirmLogout = false
    }
    private func settingsValue(_ title: String, symbol: String, value: String) -> some View {
        HStack(spacing: 10) {
            SettingsIcon(symbol: symbol, color: ChatTheme.actionFill)
            Text(title).font(.body)
            Spacer(minLength: 12)
            Text(value).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.trailing)
        }.frame(minHeight: 36).accessibilityElement(children: .combine)
    }
}

private struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundColor(.white)
            .frame(width: 29, height: 29).background(color, in: RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
    }
}

private enum ChatTheme {
    static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red: 0.27, green: 0.65, blue: 1, alpha: 1) : UIColor(red: 0.03, green: 0.43, blue: 0.88, alpha: 1)
    })
    static let actionFill = Color(red: 0.03, green: 0.43, blue: 0.88)
    static let canvas = Color(.systemGroupedBackground)
    static let surface = Color(.systemBackground)
    static let chatCanvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red: 0.075, green: 0.09, blue: 0.12, alpha: 1) : UIColor(red: 0.94, green: 0.96, blue: 0.985, alpha: 1)
    })
    static let outgoing = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red: 0.08, green: 0.23, blue: 0.38, alpha: 1) : UIColor(red: 0.82, green: 0.91, blue: 1, alpha: 1)
    })
}

private struct RemoteAvatar: View {
    @EnvironmentObject private var store: SessionStore
    let name: String
    let size: CGFloat
    let source: ProfileSource
    @State private var photo: UIImage?

    var body: some View {
        Group {
            if let photo = photo {
                Image(uiImage: photo).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
            } else {
                Avatar(title: name, size: size)
            }
        }
        .task(id: source) {
            photo = nil
            guard let identity = store.auth?.contentIdentity,
                  let data = try? await store.avatar(source), !Task.isCancelled,
                  identity == store.auth?.contentIdentity else { return }
            photo = UIImage(data: data)
        }
        .onChange(of: store.auth?.contentIdentity) { _ in photo = nil }
    }
}

private struct PersonProfileScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let source: ProfileSource
    let name: String
    let openChat: (() -> Void)?
    @State private var profile: ProfileReply?
    @State private var photo: UIImage?
    @State private var error: String?
    @State private var attempt = UUID()
    @State private var confirmAdd = false
    private var title: String { profile?.user.display_name ?? name }

    var body: some View {
        AppNavigation {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 12) {
                        if let photo = photo {
                            Image(uiImage: photo).resizable().scaledToFill()
                                .frame(width: 112, height: 112).clipShape(Circle()).accessibilityLabel("头像")
                        } else { Avatar(title: title, size: 112) }
                        Text(title).font(.title2.bold()).multilineTextAlignment(.center).textSelection(.enabled)
                        if let status = profile?.user.status {
                            Text(status).font(.subheadline).foregroundColor(profile?.user.online == true ? ChatTheme.accent : .secondary)
                        }
                        if let name = profile?.user.username, !name.isEmpty {
                            Text("@" + name).font(.body).foregroundColor(ChatTheme.accent).textSelection(.enabled)
                        }
                    }.padding(.top, 20)
                    if let bio = profile?.bio, !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("个人简介").font(.footnote.weight(.medium)).foregroundColor(.secondary)
                            Text(RichContent.build(bio, profile?.bio_links)).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true).tint(ChatTheme.accent)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(18)
                            .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    }
                    if let error = error {
                        Text(error).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                        Button("重新加载") { attempt = UUID() }.frame(minHeight: 44)
                    } else if profile == nil {
                        ProgressView("正在加载资料…")
                    }
                    actions
                }.frame(maxWidth: 460).padding(24).frame(maxWidth: .infinity)
            }.background(ChatTheme.canvas.ignoresSafeArea())
                .navigationTitle("个人资料").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }.tint(ChatTheme.accent)
        .telegramLinks { dismiss() }
        .task(id: attempt) { await load() }
        .onChange(of: scenePhase) { if $0 != .active { close() } }
        .onChange(of: store.auth?.contentIdentity) { _ in close() }
        .onChange(of: store.phase) { if $0 != .ready { close() } }
    }
    @ViewBuilder private var actions: some View {
        if let openChat = openChat {
            Button { dismiss(); openChat() } label: { Label("发消息", systemImage: "bubble.left.fill") }
                .buttonStyle(ChatPrimaryButtonStyle())
        } else if case .username = source, let person = profile?.user {
            Button { confirmAdd = true } label: { Label("添加好友", systemImage: "person.badge.plus") }
                .buttonStyle(ChatPrimaryButtonStyle()).disabled(store.searchActionID != nil)
                .confirmationDialog("添加 @\(person.username ?? "") 为好友？", isPresented: $confirmAdd, titleVisibility: .visible) {
                    Button("确认添加好友") {
                        Task {
                            if await store.addSearchPublicContact(person) { dismiss() }
                        }
                    }
                    Button("取消", role: .cancel) { }
                }
            if let message = store.searchErrorMessage {
                Text(message).font(.footnote).foregroundColor(.red)
            }
        } else if case .chat = source {
            Button { dismiss() } label: { Label("返回聊天", systemImage: "bubble.left.fill") }
                .buttonStyle(ChatPrimaryButtonStyle())
        }
    }
    private func load() async {
        guard let identity = store.auth?.contentIdentity else { return }
        error = nil
        do {
            let result = try await store.profile(source)
            guard !Task.isCancelled, identity == store.auth?.contentIdentity else { return }
            profile = result
            photo = result.avatar.flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
        } catch {
            guard !Task.isCancelled, identity == store.auth?.contentIdentity else { return }
            self.error = error.localizedDescription
        }
    }
    private func close() {
        profile = nil; photo = nil; confirmAdd = false; error = nil
        dismiss()
    }
}

private struct Avatar: View {
    let title: String
    let size: CGFloat
    private var color: Color {
        let palette: [Color] = [ChatTheme.accent, Color(red: 0.45, green: 0.38, blue: 0.82), Color(red: 0.15, green: 0.59, blue: 0.66), Color(red: 0.84, green: 0.47, blue: 0.24), Color(red: 0.69, green: 0.34, blue: 0.55)]
        let value = title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % palette.count }
        return palette[value]
    }
    var body: some View {
        Text(String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased())
            .font(.system(size: size * 0.39, weight: .semibold)).foregroundColor(.white).frame(width: size, height: size)
            .background(LinearGradient(colors: [color.opacity(0.78), color], startPoint: .top, endPoint: .bottom), in: Circle()).accessibilityHidden(true)
    }
}

private extension ChatScreen {
    func resumeReading() {
        guard viewIsActive, scenePhase == .active, store.chat?.id == chat.id, store.auth?.canChat == true else { return }
        store.replaceVisible(visibleIncoming)
    }
    func jump(_ id: String) {
        if store.messages.contains(where: { $0.id == id }) {
            flashID = id
        } else {
            store.replaceVisible([])
            composerFocused = false
            quoteID = id
        }
    }
    func reply(_ message: Message) {
        guard writable else { return }
        replying = message
        showingStickers = false
        composerFocused = true
    }
    func timelineRow(_ message: Message) -> some View {
        MessageBubble(message: message, showOriginal: { jump($0) }, showMember: { user in
            guard chat.isGroup, (Int64(user.id) ?? 0) > 0 else { return }
            store.replaceVisible([]); composerFocused = false; showingStickers = false
            memberProfile = user
        })
        .contextMenu {
            if writable {
                Button { reply(message) } label: { Label("引用回复", systemImage: "arrowshape.turn.up.left") }
            }
            if chat.isGroup && writable, let person = message.sender, !message.outgoing,
               (Int64(person.id) ?? 0) > 0 {
                Button { insert(person, range: NSRange(location: text.utf16.count, length: 0)) } label: {
                    Label("提及 \(person.display_name)", systemImage: "at")
                }
            }
            if let original = message.reply {
                Button { jump(original.id) } label: { Label("查看原消息", systemImage: "text.magnifyingglass") }
            }
        }
        .accessibilityAction(named: Text("引用回复")) { reply(message) }
    }
    func replyBanner(_ target: Message) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrowshape.turn.up.left.fill").foregroundColor(ChatTheme.accent)
            Button { jump(target.id) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("回复 " + (target.outgoing ? "我" : (target.sender?.display_name ?? chat.title)))
                        .font(.subheadline.weight(.semibold)).foregroundColor(ChatTheme.accent).lineLimit(1)
                    Text(target.snippet).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button { replying = nil } label: {
                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary).frame(width: 44, height: 44)
            }.accessibilityLabel("取消引用")
        }.padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 5)
            .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 12)
    }
    var activeMention: String? {
        guard chat.isGroup, writable, !showingStickers, cursor >= 1, cursor <= text.utf16.count else { return nil }
        let range = NSRange(location: 0, length: cursor)
        guard let prefixRange = Range(range, in: text) else { return nil }
        let prefix = String(text[prefixRange].suffix(66))
        guard let start = prefix.lastIndex(of: "@") else { return nil }
        let token = String(prefix[start...])
        guard token.count <= 64, !token.contains(where: { $0.isWhitespace }),
              start == prefix.startIndex || !prefix[prefix.index(before: start)].isASCII ||
                prefix[prefix.index(before: start)].isWhitespace || prefix[prefix.index(before: start)].isPunctuation,
              !mentions.contains(where: { cursor > $0.offset && cursor <= $0.offset + $0.length }) else { return nil }
        return token
    }
    func suggestionsList(_ token: String) -> some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                if let notice = memberNotice {
                    Text(notice).font(.footnote).foregroundColor(.secondary).padding(12)
                } else if suggestions.isEmpty { ProgressView().padding(12) }
                ForEach(suggestions) { person in
                    Button {
                        guard activeMention == token else { return }
                        insert(person, range: NSRange(location: cursor - token.utf16.count, length: token.utf16.count))
                    } label: {
                        MemberLine(person: person, chatID: chat.id)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 12).padding(.vertical, 6)
        }.frame(height: CGFloat(min(3, max(1, suggestions.count))) * 50 + 12)
            .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal, 12)
            .task(id: token) {
                suggestions = []; memberNotice = nil
                do {
                    try await Task.sleep(nanoseconds: 270_000_000)
                    let list = try await store.groupMembers(chat.id, query: String(token.dropFirst()))
                    guard !Task.isCancelled, token == activeMention, store.chat?.id == chat.id else { return }
                    suggestions = list
                    if list.isEmpty { memberNotice = "没有匹配的群成员" }
                } catch {
                    if !Task.isCancelled && token == activeMention { memberNotice = error.localizedDescription }
                }
            }
    }
    func insert(_ person: Contact, range: NSRange) {
        guard let target = Range(range, in: text) else { return }
        let token = "@" + (person.username ?? person.display_name)
        let gap = range.length == 0 && !text.isEmpty && text.last?.isWhitespace != true ? " " : ""
        let replacement = gap + token + " "
        var updated = text
        updated.replaceSubrange(target, with: replacement)
        var next = mentions.compactMap { $0.edited(range: range, replacement: replacement) }
        next.append(DraftMention(offset: range.location + gap.utf16.count, token: token, userID: person.id))
        mentions = next.sorted { $0.offset < $1.offset }
        text = updated; cursor = range.location + replacement.utf16.count; requestedCaret = cursor
        suggestions = []; memberNotice = nil; showingStickers = false; composerFocused = true
    }
}

// Telegram entity ranges use UTF-16, including when emoji precede a link.
private enum RichContent {
    static let actionable = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://|tg://|(?<![\w.])(?:t\.me|telegram\.me)/)[^\s<>"，。！？、；：（）【】]+|(?<![\w.])@[a-z][a-z0-9_]{0,31}\b"#)
    static func build(_ text: String, _ entities: [RichEntity]?, chat: String? = nil) -> AttributedString {
        let styled = NSMutableAttributedString(string: text)
        let raw = text as NSString
        let full = NSRange(location: 0, length: raw.length)
        func link(_ target: String, _ range: NSRange) {
            var url = target.trimmingCharacters(in: .whitespacesAndNewlines)
            if url.hasPrefix("@") { url = "https://t.me/" + url.dropFirst() }
            if url.lowercased().hasPrefix("t.me/") || url.lowercased().hasPrefix("telegram.me/") {
                url = "https://" + url
            }
            guard let value = URL(string: url), ["https","http","tg"].contains(value.scheme?.lowercased() ?? ""),
                  value.user == nil, value.password == nil else { return }
            styled.addAttribute(.link, value: value, range: range)
        }
        for match in actionable.matches(in: text, range: full) {
            let token = raw.substring(with: match.range)
            var trimmed = token
            while let last = trimmed.last, ".,!?;:)]}’”".contains(last) { trimmed.removeLast() }
            if !trimmed.isEmpty { link(trimmed, NSRange(location: match.range.location, length: trimmed.utf16.count)) }
        }
        for e in entities ?? [] {
            guard e.offset >= 0, e.offset <= raw.length, e.length > 0, e.length <= raw.length - e.offset else { continue }
            let range = NSRange(location: e.offset, length: e.length)
            guard Range(range, in: text) != nil else { continue }
            let word = raw.substring(with: range)
            switch e.type ?? "text_url" {
            case "mention", "url", "text_url":
                styled.removeAttribute(.link, range: range)
                link(e.url ?? word, range)
            case "mention_name":
                if let cid = chat, cid.hasPrefix("-"), let id = e.user_id,
                   let uid = Int64(id), uid > 0, let target = URL(string: "bridgechat-member://user/\(cid)/\(uid)") {
                    styled.addAttribute(.link, value: target, range: range)
                }
            case "bold": styled.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize), range: range)
            case "italic": styled.addAttribute(.font, value: UIFont.italicSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize), range: range)
            case "code", "pre":
                styled.removeAttribute(.link, range: range)
                styled.addAttribute(.font, value: UIFont.monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular), range: range)
            case "underline": styled.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case "strikethrough": styled.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            default: break
            }
        }
        return (try? AttributedString(styled, including: \.uiKit)) ?? AttributedString(text)
    }
}

private struct RichMessageText: View {
    let message: Message
    var body: some View {
        Text(RichContent.build(message.text, message.entities, chat: message.chat_id))
            .font(.body).textSelection(.enabled).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).tint(ChatTheme.accent)
    }
}

private struct ProfileTarget: Identifiable {
    let source: ProfileSource
    let name: String
    var id: ProfileSource { source }
}

private struct TelegramRouter: ViewModifier {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var route: Task<Void, Never>?
    @State private var target: ProfileTarget?
    @State private var external: URL?
    @State private var prompt: TelegramInvite?
    @State private var invitationURL: String?
    @State private var notice: String?
    @State private var loading = false
    let opened: () -> Void

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                handle(url)
                return .handled
            })
            .overlay(alignment: .top) {
                if loading {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("正在打开…").font(.subheadline)
                        Button("取消") { clear() }
                    }.padding(14).modifier(GlassSurface(radius: 20)).padding(8)
                }
            }
            .sheet(item: $target) { person in
                PersonProfileScreen(source: person.source, name: person.name, openChat: nil)
            }
            .alert(prompt?.title ?? "邀请", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
                Button(prompt?.is_channel == true ? "加入频道" : "加入群组") {
                    if let invite = prompt, let url = invitationURL { resolve(url, joining: invite.title) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(invitationMessage)
            }
            .alert("打开外部链接？", isPresented: Binding(get: { external != nil }, set: { if !$0 { external = nil } })) {
                Button("打开") { if let url = external { UIApplication.shared.open(url) } }
                Button("取消", role: .cancel) {}
            } message: { Text(external?.absoluteString ?? "") }
            .alert("提示", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: { Text(notice ?? "") }
            .onDisappear { clear() }
            .onChange(of: store.auth?.contentIdentity) { _ in clear() }
            .onChange(of: scenePhase) { if $0 != .active { clear() } }
    }
    private var invitationMessage: String {
        var lines: [String] = []
        if let n = prompt?.member_count { lines.append("\(n) 人") }
        if let bio = prompt?.description { lines.append(String(bio.prefix(320))) }
        lines.append("确认后将使用当前 Telegram 账号加入或提交申请。")
        return lines.joined(separator: "\n")
    }
    private func clear() {
        route?.cancel(); route = nil; loading = false
        target = nil; prompt = nil; invitationURL = nil; notice = nil; external = nil
    }
    private func handle(_ url: URL) {
        guard !loading, store.phase == .ready, scenePhase == .active,
              url.user == nil, url.password == nil else { return }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "bridgechat-member", url.pathComponents.count == 3 {
            let parts = url.pathComponents
            target = ProfileTarget(source: .member(parts[1], parts[2]), name: "群成员")
        } else if scheme == "tg" || (["https","http"].contains(scheme) &&
            ["t.me","telegram.me","www.t.me","www.telegram.me"].contains(url.host?.lowercased() ?? "")) {
            resolve(url.absoluteString)
        } else if ["https","http"].contains(scheme), url.host != nil {
            external = url
        }
    }
    private func resolve(_ url: String, joining title: String? = nil) {
        route?.cancel()
        loading = true
        let identity = store.auth?.contentIdentity
        route = Task { @MainActor in
            defer { if !Task.isCancelled { loading = false } }
            do {
                let reply: TelegramDestination
                if let title = title { reply = try await store.joinCommunity(title: title, url: url) }
                else { reply = try await store.resolveLink(url) }
                guard !Task.isCancelled, identity == store.auth?.contentIdentity else { return }
                if let preview = reply.preview {
                    invitationURL = url; prompt = preview
                } else if reply.pending == true { notice = "申请已提交，请等待管理员审核。" }
                else { try store.openDestination(reply); opened() }
            } catch {
                guard !Task.isCancelled, identity == store.auth?.contentIdentity, !(error is CancellationError) else { return }
                if (error as? APIError)?.code == "LINK_IS_USER", let parts = URLComponents(string: url) {
                    let name = parts.queryItems?.first(where: { $0.name == "domain" })?.value
                        ?? parts.path.split(separator: "/").first.map(String.init) ?? ""
                    if name.range(of: "^[A-Za-z][A-Za-z0-9_]{0,31}$", options: .regularExpression) != nil {
                        target = ProfileTarget(source: .handle(name), name: "@" + name)
                        return
                    }
                }
                notice = error.localizedDescription
            }
        }
    }
}

private extension View {
    func telegramLinks(opened: @escaping () -> Void = {}) -> some View {
        modifier(TelegramRouter(opened: opened))
    }
}

private struct MemberLine: View {
    let person: Contact
    let chatID: String
    var body: some View {
        HStack(spacing: 12) {
            RemoteAvatar(name: person.display_name, size: 40, source: .member(chatID, person.id))
            VStack(alignment: .leading, spacing: 3) {
                Text(person.display_name).font(.body.weight(.medium)).foregroundColor(.primary).lineLimit(1)
                Text(person.status ?? person.handle).font(.caption)
                    .foregroundColor(person.online == true ? ChatTheme.accent : .secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if person.username != nil && person.status != nil {
                Text(person.handle).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }.contentShape(Rectangle()).frame(minHeight: 48)
    }
}

private struct CommunityScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    let chat: Chat
    @State private var info: Community?
    @State private var members: [Contact] = []
    @State private var query = ""
    @State private var member: Contact?
    @State private var notice: String?
    @State private var memberError: String?
    @State private var confirming = false
    @State private var joining = false
    @State private var searching = false
    @State private var refresh = UUID()
    var body: some View {
        AppNavigation {
            List {
                Section {
                    VStack(spacing: 12) {
                        RemoteAvatar(name: chat.title, size: 90, source: .chat(chat.id))
                        Text(info?.title ?? chat.title).font(.title2.bold()).multilineTextAlignment(.center)
                        if let name = info?.username { Text("@\(name)").foregroundColor(ChatTheme.accent).textSelection(.enabled) }
                        if let count = info?.member_count { Text(chat.isChannel ? "\(count) 位订阅者" : "\(count) 位成员").font(.subheadline).foregroundColor(.secondary) }
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                }.listRowBackground(Color.clear)
                if let info = info {
                    if let bio = info.description, !bio.isEmpty {
                        Section("简介") { Text(RichContent.build(bio, nil)).textSelection(.enabled) }
                    }
                    if info.can_join && !info.is_member {
                        Section {
                            Button(chat.isChannel ? "加入频道" : "加入群组") { confirming = true }
                                .disabled(joining).frame(maxWidth: .infinity)
                        }
                    }
                    if info.is_group { membersSection }
                } else if notice == nil { ProgressView("正在加载资料…") }
                if let notice = notice {
                    Section {
                        Text(notice).foregroundColor(.secondary)
                        Button("刷新") { refresh = UUID() }
                    }
                }
            }.navigationTitle(chat.isChannel ? "频道资料" : "群组资料").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
        .telegramLinks { dismiss() }
        .sheet(item: $member) { person in
            PersonProfileScreen(source: .member(chat.id, person.id), name: person.display_name, openChat: nil)
        }
        .confirmationDialog("确认使用当前账号加入「\(chat.title)」？", isPresented: $confirming, titleVisibility: .visible) {
            Button("确认加入") { join() }
            Button("取消", role: .cancel) {}
        }
        .task(id: refresh) {
            notice = nil
            do { info = try await store.community(chat.id) }
            catch { if !Task.isCancelled { notice = error.localizedDescription } }
        }
    }
    private var membersSection: some View {
        Section("群成员") {
            TextField("查找群成员", text: $query).disableAutocorrection(true).textInputAutocapitalization(.never)
            if searching { ProgressView() }
            if let error = memberError { Text(error).font(.footnote).foregroundColor(.secondary) }
            ForEach(members) { person in
                Button { member = person } label: { MemberLine(person: person, chatID: chat.id) }.buttonStyle(.plain)
            }
        }.task(id: query) {
            members = []; memberError = nil; searching = true
            defer { if !Task.isCancelled { searching = false } }
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
                let list = try await store.groupMembers(chat.id, query: query)
                guard !Task.isCancelled else { return }
                members = list
                if list.isEmpty { memberError = "没有可显示的成员。" }
            } catch { if !Task.isCancelled { memberError = error.localizedDescription } }
        }
    }
    private func join() {
        guard !joining else { return }
        joining = true
        Task {
            defer { joining = false }
            do {
                let result = try await store.joinCommunity(title: info?.title ?? chat.title, chatID: chat.id)
                guard store.chat?.id == chat.id else { return }
                if result.pending == true { notice = "申请已提交，请等待管理员审核。" }
                else { try store.openDestination(result); dismiss() }
            } catch { notice = error.localizedDescription }
        }
    }
}

private struct QuotedWindow: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    let chatID: String
    let messageID: String
    @State private var result: SearchContextReply?
    @State private var error: String?
    var body: some View {
        AppNavigation {
            Group {
                if let result = result {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 12) {
                                ForEach(result.messages) { item in
                                    MessageBubble(message: item).padding(8)
                                        .background(item.id == messageID ? ChatTheme.accent.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 16))
                                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(item.id == messageID ? ChatTheme.accent : .clear))
                                        .id(item.id)
                                }
                            }.padding(12)
                        }.background(ChatTheme.chatCanvas).onAppear { proxy.scrollTo(messageID, anchor: .center) }
                    }
                } else if let error = error { Text(error).foregroundColor(.secondary).padding() }
                else { ProgressView("正在定位原消息…") }
            }.navigationTitle("消息上下文").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("返回聊天") { dismiss() } } }
        }
        .telegramLinks { dismiss() }
        .task {
            do { result = try await store.messageWindow(chatID: chatID, messageID: messageID) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

import ImageIO
import QuickLook

private struct MessageMediaView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    let message: Message
    @State private var thumbnail: UIImage?
    @State private var placeholder = true
    @State private var opening = false
    @State private var opened: MediaPresentation?
    @State private var failure: String?
    @State private var loadTask: Task<Void, Never>?
    @State private var current = UUID()
    private var contentKey: String {
        message.chat_id + "/" + message.id + "/" + (message.media?.preview ?? "") + "/" + (message.media?.file ?? "")
    }

    var body: some View {
        Group {
            if let media = message.media {
                VStack(alignment: .leading, spacing: 8) {
                    if media.kind == "link", media.has_text == true { RichMessageText(message: message) }
                    if media.kind == "photo" {
                        photo(media)
                    } else {
                        card(media)
                    }
                    if media.kind != "link", media.has_text == true { RichMessageText(message: message) }
                    if let failure = failure {
                        Text(failure).font(.footnote).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: 288, alignment: .leading)
            }
        }
        .task(id: contentKey) {
            reset()
            let generation = current
            guard let media = message.media, media.preview != nil, media.spoiler != true else {
                placeholder = false
                return
            }
            placeholder = true
            defer { if generation == current && !Task.isCancelled { placeholder = false } }
            guard let data = try? await bytes("preview"), !Task.isCancelled,
                  generation == current else { return }
            thumbnail = decoded(data, maxSide: 840)
        }
        .sheet(item: $opened) { value in
            AttachmentSheet(value: value)
        }
        .onChange(of: store.auth?.contentIdentity) { _ in reset() }
        .onChange(of: scenePhase) { if $0 == .background { reset() } }
        .onDisappear { reset() }
    }

    private func bytes(_ variant: String) async throws -> Data {
        return try await store.loadMedia(message, variant: variant)
    }

    @ViewBuilder private func photo(_ media: MessageMedia) -> some View {
        if media.file != nil || thumbnail != nil {
            Button { open(media) } label: {
                ZStack {
                    if let thumbnail = thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFit().frame(maxHeight: 310)
                    } else {
                        VStack(spacing: 8) {
                            if placeholder { ProgressView() }
                            else { Label(media.spoiler == true ? "点按显示图片" : "打开图片", systemImage: "photo") }
                            if !summary(media).isEmpty { Text(summary(media)).font(.caption) }
                        }.foregroundColor(ChatTheme.accent).frame(maxWidth: .infinity, minHeight: 120)
                            .background(Color.primary.opacity(0.055))
                    }
                    if opening { ProgressView().padding().background(.regularMaterial, in: Circle()) }
                }.clipShape(RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("查看图片").disabled(opening)
        } else {
            Label(status(media), systemImage: "photo").font(.subheadline).foregroundColor(.secondary)
        }
    }

    private func card(_ media: MessageMedia) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let thumbnail = thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon(media)).font(.body.weight(.medium)).foregroundColor(ChatTheme.accent)
                    .frame(width: 34, height: 34).background(ChatTheme.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.title).font(.subheadline.weight(.semibold)).lineLimit(3).textSelection(.enabled)
                    if let detail = media.detail, !detail.isEmpty {
                        Text(detail).font(.footnote).foregroundColor(.secondary).lineLimit(5).textSelection(.enabled)
                    }
                    if !summary(media).isEmpty {
                        Text(summary(media)).font(.caption).foregroundColor(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(Array((media.options ?? []).enumerated()), id: \.offset) { _, option in
                Text(option).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8).background(ChatTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            if let text = media.url, let url = URL(string: text), let domain = url.host,
               ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil {
                Link(destination: url) {
                    Label(media.kind == "location" ? "在地图中查看" : domain, systemImage: "arrow.up.right")
                        .lineLimit(1).frame(minHeight: 44)
                }.font(.subheadline.weight(.medium)).foregroundColor(ChatTheme.accent)
            }
            if media.file != nil {
                Button { open(media) } label: {
                    HStack(spacing: 8) {
                        if opening { ProgressView() } else { Image(systemName: "arrow.down.circle") }
                        Text(opening ? "正在下载…" : "下载并查看")
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundColor(ChatTheme.accent)
                }.buttonStyle(.plain).disabled(opening)
            } else if ["audio", "voice", "video", "animation", "document"].contains(media.kind) {
                Text(status(media)).font(.footnote).foregroundColor(.secondary)
            }
        }.padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
    }
    private func icon(_ media: MessageMedia) -> String {
        switch media.kind {
        case "contact": return "person.crop.circle"
        case "poll": return "chart.bar.fill"
        case "location": return "mappin.and.ellipse"
        case "video", "animation": return "play.rectangle.fill"
        case "audio", "voice": return "waveform"
        case "link": return "link"
        default: return "doc.fill"
        }
    }
    private func status(_ media: MessageMedia) -> String {
        if media.protected == true { return "此内容受保护，无法下载" }
        if (media.size ?? 0) > 20 * 1024 * 1024 { return "附件超过 20 MB" }
        return "附件暂不可用"
    }
    private func summary(_ media: MessageMedia) -> String {
        var values: [String] = []
        if let seconds = media.duration, seconds > 0 {
            values.append(String(format: "%d:%02d", seconds / 60, seconds % 60))
        }
        if let size = media.size, size > 0 {
            values.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary))
        }
        return values.joined(separator: " · ")
    }
    private func decoded(_ data: Data, maxSide: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              ["public.jpeg", "public.png", "org.webmproject.webp", "public.heic"].contains(type)
        else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: bitmap)
    }
    private func open(_ media: MessageMedia) {
        guard !opening, let identity = store.auth?.contentIdentity, scenePhase == .active else { return }
        if media.file == nil, let thumbnail = thumbnail { opened = MediaPresentation(image: thumbnail); return }
        opening = true; failure = nil
        let generation = current
        loadTask = Task { @MainActor in
            defer { if generation == current { opening = false; loadTask = nil } }
            do {
                let data = try await bytes("file")
                guard !Task.isCancelled, generation == current, store.auth?.contentIdentity == identity,
                      scenePhase == .active else { return }
                if media.kind == "photo" {
                    guard let image = decoded(data, maxSide: 3072) else {
                        failure = "无法显示此图片，请重试。"
                        return
                    }
                    opened = MediaPresentation(image: image)
                } else {
                    opened = try MediaPresentation(file: data, media: media)
                }
            } catch {
                guard !Task.isCancelled, generation == current, store.auth?.contentIdentity == identity else { return }
                failure = (error as? APIError)?.message ?? "下载失败，请稍后重试。"
            }
        }
    }
    private func reset() {
        current = UUID(); loadTask?.cancel(); loadTask = nil
        opened?.clear(); opened = nil; opening = false; thumbnail = nil; failure = nil
    }
}

// Photos stay in memory. Explicitly opened files live in one protected, unique
// temporary directory until dismissal, a scope change or app backgrounding.
private final class MediaPresentation: Identifiable {
    let id = UUID()
    let image: UIImage?
    let local: URL?
    let directory: URL?
    init(image: UIImage) { self.image = image; local = nil; directory = nil }
    init(file: Data, media: MessageMedia) throws {
        let defaults = ["voice":"voice.ogg", "audio":"audio.mp3", "video":"video.mp4", "animation":"animation.mp4"]
        let original = (media.filename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = original.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet(charactersIn: "/\\:").contains($0)
        }
        var name = String(String.UnicodeScalarView(clean)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.isEmpty { name = defaults[media.kind] ?? "文件.bin" }
        if name.utf8.count > 180 {
            let suffix = (name as NSString).pathExtension
            name = suffix.count <= 12 && !suffix.isEmpty ? "文件." + suffix : "文件.bin"
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BridgeMedia-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
            attributes: [.protectionKey: FileProtectionType.complete])
        let url = folder.appendingPathComponent(name)
        do { try file.write(to: url, options: [.atomic, .completeFileProtection]) }
        catch { try? FileManager.default.removeItem(at: folder); throw error }
        directory = folder; local = url; image = nil
    }
    func clear() { if let url = directory { try? FileManager.default.removeItem(at: url) } }
    deinit { clear() }
}

private struct AttachmentSheet: View {
    let value: MediaPresentation
    @Environment(\.dismiss) private var dismiss
    @State private var exporting = false
    @State private var zoom: CGFloat = 1
    private let supported = Set(["pdf", "txt", "rtf", "jpg", "jpeg", "png", "webp", "heic", "gif",
        "mp4", "mov", "m4v", "mp3", "wav", "m4a", "aac", "caf", "ogg", "opus", "doc", "docx",
        "xls", "xlsx", "csv", "ppt", "pptx", "pages", "numbers", "key"])
    var body: some View {
        AppNavigation {
            Group {
                if let image = value.image {
                    GeometryReader { geo in
                        ScrollView([.vertical, .horizontal]) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
                                .onTapGesture(count: 2) { zoom = zoom > 1 ? 1 : 2 }
                        }.gesture(MagnificationGesture().onChanged { zoom = min(4, max(1, $0)) })
                    }.background(Color.black)
                } else if let url = value.local {
                    if supported.contains(url.pathExtension.lowercased()) && QLPreviewController.canPreview(url as NSURL) {
                        LocalMediaPreview(url: url)
                    } else {
                        VStack(spacing: 14) {
                            Image(systemName: "doc").font(.largeTitle)
                            Text(url.lastPathComponent).font(.headline)
                            Text("当前系统不支持预览此格式，可保存到“文件”。").font(.subheadline).foregroundColor(.secondary)
                            Button("保存到文件") { exporting = true }.frame(minHeight: 44)
                        }.multilineTextAlignment(.center).padding(24)
                    }
                }
            }
            .navigationTitle(value.local?.lastPathComponent ?? "图片").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if value.local != nil {
                        Button { exporting = true } label: { Label("保存到文件", systemImage: "square.and.arrow.down") }
                    }
                }
            }
        }
        .sheet(isPresented: $exporting) { if let url = value.local { MediaExporter(url: url) } }
    }
}

private struct LocalMediaPreview: UIViewControllerRepresentable {
    let url: URL
    final class Source: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
    func makeCoordinator() -> Source { Source(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
}

private struct MediaExporter: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}


private struct ChatMark: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "bubble.left.and.bubble.right.fill")
            .font(.system(size: size * 0.43, weight: .medium)).foregroundColor(.white).frame(width: size, height: size)
            .background(LinearGradient(colors: [Color(red: 0.21, green: 0.67, blue: 1), ChatTheme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)).accessibilityHidden(true)
    }
}

// Glass is reserved for navigation and controls; message content keeps a stable surface.
private struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let radius: CGFloat
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.primary.opacity(0.09), lineWidth: 0.5))
        } else {
            if #available(iOS 26.0, *) {
                content.glassEffect(reduceMotion ? Glass.regular : Glass.regular.interactive(), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
            }
        }
    }
}

private struct ChatPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).foregroundColor(.white).frame(maxWidth: .infinity).frame(minHeight: 52)
            .background(enabled ? ChatTheme.actionFill : ChatTheme.actionFill.opacity(0.4), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct ChatRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? Color(.secondarySystemBackground) : Color.clear)
    }
}

private extension View {
    func inputSurface() -> some View {
        padding(.horizontal, 14).frame(minHeight: 52).background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
    @ViewBuilder func dismissKeyboardOnScroll() -> some View {
        if #available(iOS 16.0, *) { scrollDismissesKeyboard(.interactively) }
        else { self }
    }
}

