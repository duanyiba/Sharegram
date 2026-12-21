import SwiftUI
import UIKit
import MapKit

@main @MainActor struct BridgeChatApp: App {
    @StateObject private var store = SessionStore()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            ZStack {
                RootScreen().environmentObject(store)
                if scenePhase != .active {
                    ChatTheme.canvas.ignoresSafeArea()
                        .overlay(VStack(spacing: 16) { ChatMark(size: 66); Text("Bridgegram").font(.title2.bold()) })
                        .accessibilityHidden(true)
                }
            }
            .task { store.foregroundChanged(scenePhase == .active) }
            .onChange(of: scenePhase) { phase in
                if phase != .inactive { store.foregroundChanged(phase == .active) }
            }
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
                    Text(register ? "创建账号" : "欢迎回来").font(.largeTitle.bold())
                    Text(register ? "注册后，可在设置中绑定卡密。" : "登录 Bridgegram，继续你的会话。")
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
                    Text("Bridgegram · Telegram 第三方客户端").font(.caption2)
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
    private enum ListFilter: Hashable {
        case all, unread, people, groups, channels, archive

        func includes(_ chat: Chat) -> Bool {
            if self == .archive { return chat.isArchived }
            if chat.isArchived { return false }
            switch self {
            case .all: return true
            case .unread: return chat.unread_count > 0
            case .people: return !chat.isGroup && !chat.isChannel
            case .groups: return chat.isGroup
            case .channels: return chat.isChannel
            case .archive: return false
            }
        }
    }
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    let openSettings: () -> Void
    @State private var showGlobalSearch = false
    @State private var showFolderBrowser = false
    @State private var listFilter: ListFilter = .all
    @State private var pendingDeletion: Chat?
    @State private var confirmDeletion = false
    @State private var viewIsActive = false
    @State private var viewLifecycle = UUID()
    private var unreadChats: Int { store.chats.filter { !$0.isArchived && $0.unread_count > 0 }.count }
    private var archivedChats: Int { store.chats.filter(\.isArchived).count }
    private var visibleChats: [Chat] {
        store.chats.filter { listFilter.includes($0) }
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
        .confirmationDialog("", isPresented: $confirmDeletion, titleVisibility: .hidden) {
            Button("删除双方对话", role: .destructive) {
                if let selected = pendingDeletion { changeChat(selected, pinned: nil) }
                pendingDeletion = nil
            }
            Button("取消", role: .cancel) { pendingDeletion = nil }
        }
        .fullScreenCover(isPresented: $showGlobalSearch) {
            AppNavigation { GlobalSearchScreen().environmentObject(store) }
        }
        .sheet(isPresented: $showFolderBrowser) { FolderBrowserScreen().environmentObject(store) }
        .onAppear { viewIsActive = true; viewLifecycle = UUID() }
        .onDisappear { viewIsActive = false; clearActions() }
        .onChange(of: store.auth?.contentIdentity) { _ in
            clearActions(); listFilter = .all; showGlobalSearch = false; showFolderBrowser = false; store.clearSearch()
        }
        .onChange(of: scenePhase) {
            if $0 != .active { clearActions(); showGlobalSearch = false; showFolderBrowser = false; store.clearSearch() }
        }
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
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            filter("全部", active: listFilter == .all) { listFilter = .all }
                            filter(unreadChats > 0 ? "未读 \(unreadChats)" : "未读", active: listFilter == .unread) { listFilter = .unread }
                            filter("私聊", active: listFilter == .people) { listFilter = .people }
                            filter("群组", active: listFilter == .groups) { listFilter = .groups }
                            filter("频道", active: listFilter == .channels) { listFilter = .channels }
                            filter(archivedChats > 0 ? "归档 \(archivedChats)" : "归档", active: listFilter == .archive) { listFilter = .archive }
                        }
                    }
                    if store.loadingChats { ProgressView().scaleEffect(0.8).accessibilityLabel("正在同步会话") }
                    if store.auth?.licenseKind == .exclusive {
                        Button { showFolderBrowser = true } label: {
                            Label("文件夹", systemImage: "folder").font(.footnote)
                                .frame(minHeight: 36)
                        }.accessibilityIdentifier("chats.folders")
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 7)
            Divider()
            List {
                if store.errorMessage != nil { ErrorNotice().padding(16).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) }
                if listFilter == .all && archivedChats > 0 {
                    Button { listFilter = .archive } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "archivebox.fill").font(.title3)
                                .foregroundColor(ChatTheme.accent).frame(width: 54, height: 54)
                            Text("已归档会话").font(.body.weight(.semibold)).foregroundColor(.primary)
                            Spacer()
                            Text(String(archivedChats)).font(.subheadline).foregroundColor(.secondary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                        }.padding(.horizontal, 16).padding(.vertical, 5).contentShape(Rectangle())
                    }.buttonStyle(ChatRowButtonStyle()).accessibilityIdentifier("chats.archive")
                        .listRowInsets(EdgeInsets()).listRowSeparator(.visible)
                }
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
                            Button { changeArchive(chat, archived: !chat.isArchived) } label: {
                                Label(chat.isArchived ? "移出归档" : "归档", systemImage: chat.isArchived ? "archivebox.fill" : "archivebox")
                            }.tint(.gray).disabled(store.chatActionID != nil)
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
            if let pinned = pinned { _ = await store.setPinned(chat, pinned: pinned) }
            else { _ = await store.deleteChatMessages(chat) }
        }
    }
    private func changeArchive(_ chat: Chat, archived: Bool) {
        let lifecycle = viewLifecycle, identity = store.auth?.contentIdentity
        Task {
            guard viewIsActive, lifecycle == viewLifecycle, scenePhase == .active,
                  identity != nil, identity == store.auth?.contentIdentity else { return }
            _ = await store.setArchived(chat, archived: archived)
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
                if listFilter != .all {
                    Button("显示全部会话") { listFilter = .all }.frame(minHeight: 44)
                } else {
                    Button("刷新会话") { Task { await store.refreshChats() } }.frame(minHeight: 44).disabled(store.loadingChats)
                }
            }.frame(maxWidth: .infinity)
        }
    }
    private var emptyTitle: String {
        switch listFilter {
        case .unread: return "没有未读会话"
        case .people: return "没有私聊会话"
        case .groups: return "没有群组会话"
        case .channels: return "没有频道会话"
        case .archive: return "没有归档会话"
        case .all: break
        }
        return store.errorMessage != nil ? "暂时无法加载会话" : "还没有会话"
    }
    private var emptyDetail: String {
        if listFilter == .unread { return "当前会话没有未读消息。" }
        if listFilter == .archive { return "左滑会话即可归档，归档后仍可在这里查看。" }
        if listFilter != .all { return "当前没有这一类会话。" }
        if store.errorMessage != nil { return "检查网络后重试，已有账号状态会保留。" }
        if store.auth?.licenseKind == .timed {
            return store.auth?.content_policy == "since_activation_all_v1"
                ? "激活后新收到或发出的消息会显示在这里，下拉可以刷新。"
                : "先在好友中添加本期新好友，并主动发送首条消息。这里只显示你主动发起的本期私聊。"
        }
        return "此专属账号原有的 Telegram 会话会显示在这里，下拉可以刷新。"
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
        !store.searchContacts.isEmpty || !store.searchChats.isEmpty || !store.searchMessages.isEmpty ||
            !store.searchPublicUsers.isEmpty || !store.searchPublicChats.isEmpty
    }
    var body: some View {
        VStack(spacing: 0) {
            if store.selectedSearchMessage != nil {
                SearchContextScreen { if store.openSearchContextChat() { dismiss() } }
            } else {
                searchField
                results
            }
        }
        .background(ChatTheme.surface.ignoresSafeArea())
        .telegramLinks { dismiss() }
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
        .onChange(of: scenePhase) { if $0 == .background { close() } }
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
            if !store.searchPublicChats.isEmpty {
                Section {
                    ForEach(store.searchPublicChats) { community in
                        if let url = URL(string: "https://t.me/" + community.username) {
                            Link(destination: url) {
                                HStack(spacing: 12) {
                                    Avatar(title: community.title, size: 48)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(community.title).font(.headline).foregroundColor(.primary).lineLimit(1)
                                        Text("@" + community.username + " · " + (community.is_channel ? "频道" : "群组"))
                                            .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                                }.frame(minHeight: 54)
                            }.buttonStyle(.plain).accessibilityHint("查看公开资料，确认后加入")
                        }
                    }
                } header: { Text("公开群组与频道") }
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
                        Text(store.searchQuery.isEmpty ? "输入关键词，也可以用完整的 @用户名 查找公开用户、群组和频道。" : store.searchHasMore ? "可继续搜索，查看更多结果。" : "试试其他关键词，或输入完整的 @用户名。")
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
private struct ComposerDraft {
    let text: String
    let mentions: [DraftMention]
    let replying: Message?
    let cursor: Int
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
    @State private var attachment: AttachmentSource?
    @State private var showMedia = false
    @State private var pendingSharedMedia: Message?
    @State private var pendingSharedMediaIdentity: ContentIdentity?
    @State private var showPollComposer = false
    @State private var showForumTopics = false
    @State private var showGroupManagement = false
    @State private var showContactComposer = false
    @State private var showLocationComposer = false
    @State private var openedMedia: Message?
    @State private var plan: MessagePlan?
    @State private var editing: Message?
    @State private var previousDraft: ComposerDraft?
    @State private var actionBusy = false
    @State private var deleting: [Message] = []
    @State private var deletePrompt = false
    @State private var reacting: Message?
    @State private var reactionBusy = false
    @State private var translating: Message?
    @State private var translatingID: String?
    @State private var translatedMessages = [String: TranslationDisplay]()
    @State private var botCommands = [BotCommand]()
    @State private var botCallbackID: String?
    @State private var botCallbackRequests = [String: UUID]()
    @State private var botLinkPrompt: URL?
    @State private var inlineReply: InlineBotReply?
    @State private var inlineLoading = false
    @State private var inlineError: String?
    @State private var inlineGeneration = UUID()
    @State private var inlineSendToken: String?
    @State private var inlineSendRequests = [String: UUID]()
    @State private var operationNotice: String?
    @State private var selecting = false
    @State private var selectedIDs = Set<String>()
    @State private var bookmarkedJump: String?
    @State private var replying: Message?
    @State private var quoteID: String?
    @State private var flashID: String?
    @State private var requestedCaret: Int?
    @State private var cursor = 0
    @State private var composerSelection: NSRange?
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
        writable && !store.busy && !actionBusy && sendingStickerID == nil && store.chat?.id == chat.id && store.auth?.canChat == true
    }
    private var writable: Bool {
        guard let current = store.chat, current.id == chat.id else { return false }
        return current.canCompose && (chat.isChannel || community?.can_send != false)
    }
    private var composerLimit: Int { editing?.edit_kind == "caption" ? 1024 : 4096 }
    private var canSend: Bool {
        canCompose && (editing?.edit_kind == "caption" || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && text.utf16.count <= composerLimit
    }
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
                            actionRow(message, rowWidth: viewport.size.width - 24)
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
                        store.replaceVisible(coveringMessages ? [] : visible)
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
    var body: some View { overlays(chatBody) }
    private var chatBody: some View {
        GeometryReader { available in
            // Give the timeline its actual visible height. Rows behind the keyboard
            // or sticker picker must never count as visible for read receipts.
            VStack(spacing: 0) {
                timeline
                    .alert("", isPresented: $deletePrompt) {
                        Button("为我和\(chat.title)删除", role: .destructive) { performDelete() }
                        Button("取消", role: .cancel) { deleting = [] }
                    }
                if selecting { selectionBar } else if writable {
                    if let target = editing { editBanner(target) }
                    if let target = replying { replyBanner(target) }
                    if editing == nil, let token = activeMention { suggestionsList(token) }
                    if editing == nil, inlineReply != nil || inlineLoading || inlineError != nil {
                        inlineBotResults
                    }
                    composer
                } else {
                    Button { groupProfile = true } label: {
                        Label(chat.isChannel ? "频道资料" : "此群暂不可发言 · 查看资料",
                              systemImage: chat.isChannel ? "megaphone" : "person.2")
                            .frame(maxWidth: .infinity, minHeight: 46).modifier(GlassSurface(radius: 24))
                    }.padding(.horizontal, 14).padding(.vertical, 8)
                }
                if showingStickers && writable && editing == nil {
                    StickerPalette(sendingID: sendingStickerID, onSelect: sendSticker,
                                   onEmoji: insertEmoji,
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
                if selecting { Button("取消") { endSelection() } }
                else { chatOptions }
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
        .task(id: scenePhase) {
            guard !isPrivateChat, scenePhase == .active else { return }
            if let info = try? await store.community(chat.id), !Task.isCancelled { community = info }
        }
        .task(id: chat.id) {
            guard scenePhase == .active else { return }
            botCommands = (try? await store.botCommands(chatID: chat.id)) ?? []
        }
        .task(id: text) { await updateInlineQuery() }
        .onChange(of: composerFocused) { if $0 { showingStickers = false } }
        .onChange(of: store.auth?.contentIdentity) { _ in
            pendingSharedMedia = nil; pendingSharedMediaIdentity = nil; showMedia = false
        }
        .onAppear { viewIsActive = true }
        .onDisappear {
            viewIsActive = false; visibleLifecycle = UUID(); store.replaceVisible([])
            translatedMessages.removeAll(); translating = nil; translatingID = nil
            inlineGeneration = UUID(); inlineReply = nil; inlineLoading = false; inlineError = nil
            if !coveringMessages { clearDraft() }
        }
        .onChange(of: scenePhase) {
            if $0 == .background {
                viewIsActive = false; visibleLifecycle = UUID(); showingProfile = false
                endSelection(); plan = nil; deleting = []; deletePrompt = false
                attachment = nil; openedMedia = nil; showMedia = false; pendingSharedMedia = nil
                pendingSharedMediaIdentity = nil; showPollComposer = false
                showForumTopics = false; showGroupManagement = false
                showContactComposer = false; showLocationComposer = false
                translatedMessages.removeAll(); translating = nil; translatingID = nil
                inlineGeneration = UUID(); inlineReply = nil; inlineLoading = false; inlineError = nil
                clearDraft(); store.replaceVisible([])
            } else if $0 == .active {
                viewIsActive = true
                if !coveringMessages { resumeReading() }
            } else { store.replaceVisible([]) }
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
                    Text(store.auth?.content_policy == "since_activation_all_v1"
                         ? "激活后新收到或发出的消息会显示在这里。"
                         : "请主动发送首条消息开启本期私聊，不会导入此前旧内容。")
                        .font(.subheadline).foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                if store.errorMessage != nil { Button("重新加载") { Task { await store.refreshCurrentChat() } }.frame(minHeight: 44) }
            }
        }
    }
    private var composer: some View {
        VStack(spacing: 8) {
            ErrorNotice()
            HStack(alignment: .bottom, spacing: 3) {
                attachmentMenu.disabled(editing != nil)
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(editing == nil ? "消息" : (editing?.edit_kind == "caption" ? "编辑说明" : "编辑消息"))
                            .font(.body).foregroundColor(.secondary)
                            .padding(.horizontal, 12).padding(.top, 10).allowsHitTesting(false)
                    }
                    ComposerTextView(text: $text, focused: $composerFocused, height: $composerHeight,
                                     cursor: $cursor, selection: $composerSelection,
                                     requestedCaret: $requestedCaret, mentions: $mentions)
                        .frame(height: composerHeight).disabled(actionBusy).accessibilityIdentifier("chat.composer")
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
                .disabled(store.auth?.canChat != true || editing != nil)
                .accessibilityLabel(showingStickers ? "收起贴纸" : "选择贴纸")
                .accessibilityIdentifier("chat.stickers")
                if text.isEmpty && !showingStickers && editing == nil {
                    Button { attach(.voice) } label: {
                        Image(systemName: "mic.fill").font(.system(size: 20, weight: .medium))
                            .frame(width: 44, height: 44).foregroundColor(.white)
                            .background(ChatTheme.actionFill, in: Circle())
                    }.accessibilityLabel("录制语音消息").disabled(!canCompose)
                } else {
                Button(action: send) {
                    Group {
                        if (store.busy || actionBusy) && sendingStickerID == nil { ProgressView().tint(.white) }
                        else { Image(systemName: editing == nil ? "arrow.up" : "checkmark").font(.system(size: 19, weight: .bold)) }
                    }.foregroundColor(.white).frame(width: 44, height: 44)
                        .background(canSend || ((store.busy || actionBusy) && sendingStickerID == nil) ? ChatTheme.actionFill : Color(.tertiaryLabel), in: Circle())
                }.buttonStyle(.plain).disabled(!canSend)
                    .accessibilityLabel(editing == nil ? "发送消息" : "保存修改")
                    .accessibilityIdentifier(editing == nil ? "chat.send" : "chat.saveEdit")
                }
            }.padding(6).modifier(GlassSurface(radius: 28))
            if text.utf16.count > (editing == nil ? 3600 : 800) {
                Text("\(text.utf16.count) / \(composerLimit)").font(.caption2).monospacedDigit()
                    .foregroundColor(text.utf16.count > composerLimit ? .red : .secondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }.padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 8)
    }
    private var inlineBotResults: some View {
        VStack(alignment: .leading, spacing: 6) {
            if inlineLoading { ProgressView("正在搜索机器人结果…").font(.footnote) }
            if let inlineError {
                Button("内联搜索失败，点此重试：\(inlineError)") {
                    Task { await updateInlineQuery(immediate: true) }
                }.font(.footnote).lineLimit(2)
            }
            if let reply = inlineReply {
                if reply.results.isEmpty && !inlineLoading {
                    Text("没有内联结果").font(.footnote).foregroundColor(.secondary)
                }
                ScrollView(.vertical) {
                    LazyVStack(spacing: 4) {
                        ForEach(reply.results) { result in
                            Button { sendInlineResult(result) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "bolt.horizontal.circle").foregroundColor(ChatTheme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.title).font(.subheadline.weight(.medium)).lineLimit(1)
                                        if !result.description.isEmpty {
                                            Text(result.description).font(.caption).foregroundColor(.secondary).lineLimit(2)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if inlineSendToken == result.token { ProgressView() }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 9).padding(.vertical, 6)
                            }.buttonStyle(.plain).disabled(!canCompose || inlineSendToken != nil)
                        }
                        if !reply.next_offset.isEmpty {
                            Button("更多结果") { Task { await loadMoreInlineResults() } }
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .disabled(inlineLoading)
                        }
                    }
                }.frame(maxHeight: 180)
            }
        }.padding(8).modifier(GlassSurface(radius: 17)).padding(.horizontal, 12)
    }
    private var inlineQueryParts: (username: String, query: String)? {
        guard text.hasPrefix("@"), let space = text.firstIndex(of: " ") else { return nil }
        let username = String(text[text.index(after: text.startIndex)..<space])
        guard username.range(of: "^[A-Za-z][A-Za-z0-9_]{4,31}$", options: .regularExpression) != nil else { return nil }
        let query = String(text[text.index(after: space)...])
        guard query.utf16.count <= 256 else { return nil }
        return (username, query)
    }
    private func updateInlineQuery(immediate: Bool = false) async {
        inlineGeneration = UUID()
        let generation = inlineGeneration
        inlineReply = nil; inlineError = nil; inlineLoading = false
        guard let input = inlineQueryParts, editing == nil, writable,
              scenePhase == .active, store.chat?.id == chat.id else { return }
        if !immediate {
            do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
        }
        guard !Task.isCancelled, generation == inlineGeneration, inlineQueryParts != nil,
              scenePhase == .active, store.chat?.id == chat.id else { return }
        inlineLoading = true
        do {
            let reply = try await store.inlineBotQuery(chatID: chat.id, username: input.username,
                                                        query: input.query)
            guard !Task.isCancelled, generation == inlineGeneration, scenePhase == .active,
                  store.chat?.id == chat.id else { return }
            inlineReply = reply
        } catch {
            if !(error is CancellationError), generation == inlineGeneration { inlineError = error.localizedDescription }
        }
        if generation == inlineGeneration { inlineLoading = false }
    }
    private func loadMoreInlineResults() async {
        guard !inlineLoading, let reply = inlineReply, !reply.next_offset.isEmpty,
              let input = inlineQueryParts, scenePhase == .active else { return }
        let generation = inlineGeneration
        inlineLoading = true
        do {
            let next = try await store.inlineBotQuery(chatID: chat.id, username: input.username,
                                                       query: input.query, offset: reply.next_offset)
            guard !Task.isCancelled, generation == inlineGeneration, store.chat?.id == chat.id else { return }
            let existing = Set(reply.results.map(\.token))
            inlineReply = InlineBotReply(results: reply.results + next.results.filter { !existing.contains($0.token) },
                                         next_offset: next.next_offset)
        } catch {
            if !(error is CancellationError), generation == inlineGeneration { inlineError = error.localizedDescription }
        }
        if generation == inlineGeneration { inlineLoading = false }
    }
    private func sendInlineResult(_ result: InlineBotResult) {
        guard canCompose, inlineSendToken == nil, inlineReply?.results.contains(where: { $0.token == result.token }) == true,
              scenePhase == .active else { return }
        let requestID = inlineSendRequests[result.token] ?? UUID()
        inlineSendRequests[result.token] = requestID
        inlineSendToken = result.token
        let originalText = text, generation = inlineGeneration
        Task {
            defer { inlineSendToken = nil }
            do {
                _ = try await store.sendInlineBotResult(chatID: chat.id, token: result.token, requestID: requestID)
                inlineSendRequests.removeValue(forKey: result.token)
                if generation == inlineGeneration, text == originalText {
                    text = ""; composerFocused = false; inlineReply = nil
                }
            } catch { showError(error) }
        }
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
        if editing != nil { saveEdit(); return }
        let outgoing = text, references = mentions, quote = replying?.id
        Task {
            guard store.chat?.id == chat.id else { return }
            if await store.send(outgoing, replyTo: quote, mentions: references) {
                if text == outgoing { text = ""; mentions = []; cursor = 0; composerSelection = nil; requestedCaret = nil }
                if replying?.id == quote { replying = nil }
            }
        }
    }
    private func sendSticker(_ sticker: Sticker) {
        guard canCompose, editing == nil, showingStickers, viewIsActive, scenePhase == .active else { return }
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
        replying = nil; mentions = []; cursor = 0; composerSelection = nil; requestedCaret = nil; suggestions = []
        editing = nil; previousDraft = nil; deleting = []; deletePrompt = false
        memberProfile = nil; groupProfile = false; quoteID = nil
        text = ""; composerFocused = false; showingStickers = false; visibleIncoming = []
    }
}

private struct MessageBubble: View {
    let message: Message
    var showOriginal: ((String) -> Void)? = nil
    var showMember: ((Contact) -> Void)? = nil
    var availableWidth: CGFloat? = nil
    @ViewBuilder private var authorAndQuote: some View {
        if message.forwarded == true {
            Label("转发的消息", systemImage: "arrowshape.turn.up.right.fill").font(.caption).foregroundColor(ChatTheme.accent)
        }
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
            } else if message.emoji_only == true {
                VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 4) {
                    authorAndQuote
                    Text(message.text).font(.system(size: 76)).lineLimit(1)
                        .minimumScaleFactor(0.55).accessibilityLabel("表情 \(message.text)")
                    metadata.padding(.horizontal, 9).padding(.vertical, 4)
                        .background(ChatTheme.surface.opacity(0.9), in: Capsule())
                }
            } else if message.media?.kind == "photo" {
                VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 4) {
                    authorAndQuote
                    MessageMediaView(message: message, availableWidth: availableWidth)
                    metadata.padding(.horizontal, 9).padding(.vertical, 4)
                        .background(ChatTheme.surface.opacity(0.9), in: Capsule())
                }
            } else {
                VStack(alignment: .trailing, spacing: 5) {
                    authorAndQuote
                    if message.media != nil { MessageMediaView(message: message, availableWidth: availableWidth) }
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
            if message.edited == true { Text("已编辑") }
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

private struct BundledEmoji: Identifiable {
    let code: String
    let symbol: String
    var id: String { code }

    static let items: [BundledEmoji] = [
        .init(code: "1f600", symbol: "😀"), .init(code: "1f602", symbol: "😂"),
        .init(code: "1f60a", symbol: "😊"), .init(code: "1f60d", symbol: "😍"),
        .init(code: "1f970", symbol: "🥰"), .init(code: "1f618", symbol: "😘"),
        .init(code: "1f60e", symbol: "😎"), .init(code: "1f97a", symbol: "🥺"),
        .init(code: "1f62d", symbol: "😭"), .init(code: "1f622", symbol: "😢"),
        .init(code: "1f621", symbol: "😡"), .init(code: "1f914", symbol: "🤔"),
        .init(code: "1f44d", symbol: "👍"), .init(code: "1f44e", symbol: "👎"),
        .init(code: "1f44f", symbol: "👏"), .init(code: "1f64f", symbol: "🙏"),
        .init(code: "1f389", symbol: "🎉"), .init(code: "1f525", symbol: "🔥"),
        .init(code: "2764", symbol: "❤️"), .init(code: "1f339", symbol: "🌹"),
        .init(code: "1f44b", symbol: "👋"), .init(code: "1f431", symbol: "🐱"),
        .init(code: "1f43c", symbol: "🐼"), .init(code: "1f4a9", symbol: "💩")
    ]
}

private struct StickerPalette: View {
    @EnvironmentObject private var store: SessionStore
    let sendingID: String?
    let onSelect: (Sticker) -> Void
    let onEmoji: (String) -> Void
    let onClose: () -> Void
    @State private var stickers: [Sticker] = []
    @State private var choice = 0
    @State private var source = "public"
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0
    @State private var showLibrary = false
    @State private var clearRecentPrompt = false
    @State private var stickerNotice: String?
    private var canUsePersonalStickers: Bool {
        store.auth?.licenseKind == .exclusive && store.availableStickerSources.count > 1
    }
    private var currentSource: String {
        canUsePersonalStickers && store.availableStickerSources.contains(source) ? source : "public"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("贴纸").font(.headline)
                Spacer()
                Picker("类型", selection: $choice) {
                    Text("小表情").tag(0)
                    Text("静态").tag(1)
                    Text("动态").tag(2)
                }.pickerStyle(.segmented).frame(maxWidth: 210).disabled(sendingID != nil)
                .onChange(of: choice) { _ in stickers = []; loading = true; failed = false; attempt += 1 }
                Spacer()
                if canUsePersonalStickers {
                    Button { showLibrary = true } label: {
                        Image(systemName: "square.stack.3d.up").frame(width: 38, height: 44)
                    }.accessibilityLabel("管理贴纸包")
                }
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("收起贴纸")
            }.padding(.leading, 20).padding(.trailing, 8)
            if choice != 0 && canUsePersonalStickers {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        sourceButton("精选", value: "public")
                        if store.availableStickerSources.contains("installed") { sourceButton("我的", value: "installed") }
                        if store.availableStickerSources.contains("recent") { sourceButton("最近", value: "recent") }
                        if store.availableStickerSources.contains("favorite") { sourceButton("收藏", value: "favorite") }
                        if source == "recent" {
                            Button("清空最近") { clearRecentPrompt = true }
                                .font(.footnote).foregroundColor(.red)
                        }
                    }.padding(.horizontal, 14).padding(.vertical, 5)
                }
                .accessibilityLabel("贴纸来源")
            }
            if choice == 0 {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52, maximum: 72), spacing: 8)], spacing: 8) {
                        ForEach(BundledEmoji.items) { item in
                            Button { onEmoji(item.symbol) } label: {
                                Group {
                                    if let artwork = UIImage(named: "emoji-\(item.code)") {
                                        Image(uiImage: artwork).resizable().interpolation(.high).scaledToFit()
                                    } else {
                                        Text(item.symbol).font(.system(size: 39)).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                }
                                    .frame(width: 42, height: 42).frame(maxWidth: .infinity, minHeight: 54)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(store.busy || store.auth?.canChat != true)
                            .accessibilityLabel("输入表情 \(item.symbol)")
                        }
                    }.padding(.horizontal, 14).padding(.vertical, 10)
                    VStack(spacing: 2) {
                        Text("Twemoji v17.0.3 图案 © Twitter 与贡献者 · 原样使用")
                            .foregroundColor(.secondary)
                        HStack(spacing: 10) {
                            Link("来源", destination: URL(string: "https://github.com/jdecked/twemoji")!)
                            Link("CC BY 4.0 许可", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                        }
                    }.font(.caption2).padding(.bottom, 9)
                }
            } else if loading {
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
                            .contextMenu {
                                if canUsePersonalStickers {
                                    Button(source == "favorite" ? "取消收藏" : "收藏贴纸") {
                                        changeFavorite(sticker, add: source != "favorite")
                                    }
                                    if source == "recent" {
                                        Button("从最近使用移除", role: .destructive) {
                                            removeRecent(sticker)
                                        }
                                    }
                                }
                            }
                        }
                    }.padding(.horizontal, 14).padding(.bottom, 14)
                }
            }
        }
        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 8)
        .sheet(isPresented: $showLibrary) { StickerLibraryScreen(onSelect: onSelect) }
        .confirmationDialog("清空最近使用的贴纸？", isPresented: $clearRecentPrompt,
                            titleVisibility: .visible) {
            Button("清空最近", role: .destructive) {
                Task {
                    do { try await store.clearRecentStickers(); stickers = []; attempt += 1 }
                    catch { stickerNotice = error.localizedDescription }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("贴纸操作", isPresented: Binding(get: { stickerNotice != nil },
            set: { if !$0 { stickerNotice = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(stickerNotice ?? "") }
        .task(id: attempt) {
            guard choice != 0 else { return }
            guard stickers.isEmpty else { return }
            loading = true; failed = false
            defer { if !Task.isCancelled { loading = false } }
            do {
                let result = try await store.loadStickers(animated: choice == 2, source: currentSource)
                guard !Task.isCancelled else { return }
                stickers = result
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
    }
    private func sourceButton(_ label: String, value: String) -> some View {
        Button {
            guard source != value else { return }
            source = value; stickers = []; loading = true; failed = false; attempt += 1
        } label: {
            Text(label).font(.footnote.weight(source == value ? .semibold : .regular))
                .foregroundColor(source == value ? ChatTheme.accent : .secondary)
                .padding(.horizontal, 12).frame(minHeight: 30)
                .background(source == value ? ChatTheme.accent.opacity(0.12) : Color(.tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain).disabled(sendingID != nil)
        .accessibilityAddTraits(source == value ? .isSelected : [])
    }
    private func changeFavorite(_ sticker: Sticker, add: Bool) {
        Task {
            do { try await store.favoriteSticker(id: sticker.id, add: add); stickers = []; attempt += 1 }
            catch { stickerNotice = error.localizedDescription }
        }
    }
    private func removeRecent(_ sticker: Sticker) {
        Task {
            do { try await store.removeRecentSticker(id: sticker.id); stickers = []; attempt += 1 }
            catch { stickerNotice = error.localizedDescription }
        }
    }
}

private struct StickerSetChangePlan: Identifiable {
    let id = UUID()
    let set: StickerSetSummary
    let action: String
}

private struct StickerLibraryScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let onSelect: (Sticker) -> Void
    @State private var source = "installed"
    @State private var query = ""
    @State private var sets = [StickerSetSummary]()
    @State private var nextOffset: Int?
    @State private var nextCursor: String?
    @State private var hasMore = false
    @State private var loading = false
    @State private var notice: String?
    @State private var selected: StickerSetSummary?
    @State private var pendingChange: StickerSetChangePlan?
    @State private var generation = UUID()

    private var eligible: Bool {
        scenePhase == .active && store.phase == .ready && store.auth?.licenseKind == .exclusive
    }
    var body: some View {
        AppNavigation {
            List {
                Section {
                    Picker("贴纸包", selection: $source) {
                        Text("已安装").tag("installed")
                        Text("已归档").tag("archived")
                        Text("搜索").tag("search")
                    }.pickerStyle(.segmented)
                    if source == "search" {
                        TextField("搜索公开贴纸包", text: $query)
                            .textInputAutocapitalization(.never)
                    }
                }
                if let notice {
                    Section { Text(notice).font(.footnote).foregroundColor(.red) }
                }
                Section {
                    ForEach(sets) { item in
                        Button { selected = item } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "square.stack.3d.up.fill")
                                    .foregroundColor(ChatTheme.accent).frame(width: 32)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.headline).foregroundColor(.primary)
                                    Text("\(item.size) 张 · \(item.installed ? "已安装" : item.archived ? "已归档" : "未安装")")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                            }.padding(.vertical, 5)
                        }.buttonStyle(.plain)
                    }
                    if loading { ProgressView("正在加载贴纸包…").frame(maxWidth: .infinity) }
                    if !loading && sets.isEmpty && notice == nil && (source != "search" || !query.isEmpty) {
                        Text("没有贴纸包").foregroundColor(.secondary)
                    }
                    if hasMore && !loading {
                        Button("加载更多") { Task { await load(reset: false, ticket: generation) } }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("贴纸包").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
        .task(id: source + ":" + query) {
            let ticket = generation
            if source == "search" {
                do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
            }
            guard !Task.isCancelled, ticket == generation else { return }
            await load(reset: true, ticket: ticket)
        }
        .onChange(of: source) { _ in reset() }
        .onChange(of: query) { _ in reset() }
        .onChange(of: store.auth?.contentIdentity) { _ in reset(); dismiss() }
        .onChange(of: scenePhase) { if $0 == .background { reset(); dismiss() } }
        .sheet(item: $selected, onDismiss: { Task { await load(reset: true, ticket: generation) } }) { item in
            StickerSetDetailScreen(summary: item, onSelect: onSelect, onChangeSet: { action in
                pendingChange = StickerSetChangePlan(set: item, action: action)
                selected = nil
            })
        }
        .confirmationDialog("更改贴纸包？", isPresented: Binding(get: { pendingChange != nil },
            set: { if !$0 { pendingChange = nil } }), titleVisibility: .visible,
            presenting: pendingChange) { plan in
            Button(plan.action == "install" ? "安装" : plan.action == "archive" ? "归档" : "移除",
                   role: plan.action == "install" ? nil : .destructive) {
                Task { await change(plan) }
            }
            Button("取消", role: .cancel) {}
        } message: { plan in Text(plan.set.title) }
    }
    private func reset() {
        generation = UUID(); sets = []; nextOffset = nil; nextCursor = nil
        hasMore = false; notice = nil
    }
    private func load(reset: Bool, ticket: UUID) async {
        guard eligible, !loading, source != "search" || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let identity = store.auth?.contentIdentity
        loading = true; notice = nil
        defer { if ticket == generation { loading = false } }
        do {
            let reply = try await store.stickerSets(source: source,
                offset: reset ? nil : nextOffset, cursor: reset ? nil : nextCursor,
                query: source == "search" ? query : nil)
            guard ticket == generation, identity == store.auth?.contentIdentity, eligible else { return }
            if reset { sets = reply.sets }
            else {
                let seen = Set(sets.map(\.id))
                sets.append(contentsOf: reply.sets.filter { !seen.contains($0.id) })
            }
            nextOffset = reply.next_offset; nextCursor = reply.next_cursor
            hasMore = reply.has_more
        } catch {
            guard ticket == generation, identity == store.auth?.contentIdentity, eligible else { return }
            notice = error.localizedDescription
        }
    }
    private func change(_ plan: StickerSetChangePlan) async {
        guard eligible else { return }
        do {
            try await store.changeStickerSet(id: plan.set.id, action: plan.action)
            pendingChange = nil
            await load(reset: true, ticket: generation)
        } catch { notice = error.localizedDescription }
    }
}

private struct StickerSetDetailScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let summary: StickerSetSummary
    let onSelect: (Sticker) -> Void
    let onChangeSet: (String) -> Void
    @State private var stickers = [Sticker]()
    @State private var nextOffset: Int?
    @State private var loading = false
    @State private var notice: String?
    private var eligible: Bool {
        scenePhase == .active && store.phase == .ready && store.auth?.licenseKind == .exclusive
    }
    var body: some View {
        AppNavigation {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text(summary.title).font(.title2.bold())
                        Spacer()
                        if !summary.installed {
                            Button("安装") { onChangeSet("install"); dismiss() }
                        } else {
                            Menu("管理") {
                                Button("移除") { onChangeSet("uninstall"); dismiss() }
                                Button("归档") { onChangeSet("archive"); dismiss() }
                            }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74, maximum: 108), spacing: 8)]) {
                        ForEach(stickers) { sticker in
                            StickerArtwork(sticker: sticker, sending: false) { onSelect(sticker) }
                        }
                    }
                    if loading { ProgressView("正在载入贴纸…") }
                    if let notice { Text(notice).font(.footnote).foregroundColor(.red) }
                    if nextOffset != nil && !loading {
                        Button("加载更多") { Task { await load() } }.frame(minHeight: 44)
                    }
                }.padding(16)
            }.navigationTitle("贴纸包详情").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
        .task { await load() }
        .onChange(of: store.auth?.contentIdentity) { _ in stickers = []; dismiss() }
        .onChange(of: scenePhase) { if $0 == .background { stickers = []; dismiss() } }
    }
    private func load() async {
        guard eligible, !loading, stickers.isEmpty || nextOffset != nil else { return }
        let identity = store.auth?.contentIdentity
        let offset = nextOffset ?? 0
        loading = true; notice = nil
        defer { loading = false }
        do {
            let reply = try await store.stickerSetDetail(id: summary.id, offset: offset)
            guard eligible, identity == store.auth?.contentIdentity else { return }
            let seen = Set(stickers.map(\.id))
            stickers.append(contentsOf: reply.stickers.filter { !seen.contains($0.id) })
            nextOffset = reply.next_offset
        } catch {
            guard eligible, identity == store.auth?.contentIdentity else { return }
            notice = error.localizedDescription
        }
    }
}

private struct ReactionChooserScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let message: Message
    @State private var catalog: ReactionCatalog?
    @State private var loading = false
    @State private var working = false
    @State private var notice: String?
    private let quick = ["👍", "❤", "🔥", "👏", "😁", "🎉", "😍", "🤔", "😢", "👎"]
    private var choices: [ReactionChoice] {
        guard let catalog else { return [] }
        let all = catalog.top_reactions + catalog.recent_reactions + catalog.popular_reactions
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }
    private var eligible: Bool {
        scenePhase == .active && store.phase == .ready && store.chat?.id == message.chat_id &&
            store.messages.contains(where: { $0.id == message.id && $0.chat_id == message.chat_id })
    }
    var body: some View {
        AppNavigation {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if loading { ProgressView("正在读取可用表情…") }
                    if let notice {
                        Text(notice).font(.footnote).foregroundColor(.red)
                        Button("重试读取") { Task { await load() } }
                    }
                    if !choices.isEmpty {
                        Text("当前可用").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60, maximum: 80), spacing: 8)]) {
                            ForEach(choices) { choice in
                                Button { apply(choice) } label: {
                                    VStack(spacing: 3) {
                                        if choice.kind == "emoji" {
                                            Text(choice.emoji ?? "").font(.system(size: 30))
                                        } else {
                                            Image(systemName: "sparkles.square.filled.on.square")
                                                .font(.title2).foregroundColor(ChatTheme.accent)
                                        }
                                        if choice.kind == "custom" {
                                            Text(choice.needs_premium ? "自定义 · Premium" : "自定义")
                                                .font(.caption2).lineLimit(1)
                                        }
                                    }.frame(maxWidth: .infinity, minHeight: 58)
                                        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain).disabled(working || !eligible)
                            }
                        }
                    } else {
                        Text("常用表情").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60, maximum: 80), spacing: 8)]) {
                            ForEach(quick, id: \.self) { emoji in
                                Button { applyEmoji(emoji) } label: {
                                    Text(emoji).font(.system(size: 30))
                                        .frame(maxWidth: .infinity, minHeight: 58)
                                        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain).disabled(working || !eligible)
                            }
                        }
                    }
                }.padding(16)
            }
            .background(ChatTheme.canvas.ignoresSafeArea())
            .navigationTitle("表情回应").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
        .task { await load() }
        .onChange(of: store.auth?.contentIdentity) { _ in catalog = nil; dismiss() }
        .onChange(of: scenePhase) { if $0 == .background { catalog = nil; dismiss() } }
    }
    private func load() async {
        guard eligible, !loading, store.auth?.licenseKind == .exclusive else { return }
        let identity = store.auth?.contentIdentity
        loading = true; notice = nil
        defer { loading = false }
        do {
            let result = try await store.availableReactions(chatID: message.chat_id, messageID: message.id)
            guard eligible, identity == store.auth?.contentIdentity else { return }
            catalog = result
            if result.unavailable { notice = "这条消息暂不能添加表情。" }
        } catch {
            guard eligible, identity == store.auth?.contentIdentity else { return }
            notice = error.localizedDescription
        }
    }
    private func apply(_ choice: ReactionChoice) {
        if choice.kind == "emoji", let emoji = choice.emoji { applyEmoji(emoji) }
        else if choice.kind == "custom", let token = choice.token { perform("react_custom", options: ["token":token, "add":true]) }
    }
    private func applyEmoji(_ emoji: String) {
        let chosen = message.reactions?.contains(where: { $0.emoji == emoji && $0.chosen }) == true
        perform("react", options: ["emoji":emoji, "add":!chosen])
    }
    private func perform(_ action: String, options: [String: Any]) {
        guard eligible, !working, catalog?.unavailable != true else { return }
        let identity = store.auth?.contentIdentity
        working = true; notice = nil
        Task {
            defer { working = false }
            do {
                _ = try await store.messageAction(action, chatID: message.chat_id,
                                                  messageID: message.id, options: options)
                guard identity == store.auth?.contentIdentity else { return }
                await store.refreshCurrentChat()
                dismiss()
            } catch {
                guard identity == store.auth?.contentIdentity else { return }
                notice = error.localizedDescription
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
    @State private var motion: LottieAnimation?
    @State private var loading = true
    @State private var attempt = 0

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if sending {
                    ProgressView().accessibilityLabel("正在发送贴纸")
                } else if loading {
                    // The image request may wait behind other stickers. Show a
                    // meaningful symbol immediately instead of an empty cell.
                    if sticker.emoji.isEmpty {
                        ProgressView().accessibilityLabel("正在加载贴纸")
                    } else {
                        Text(sticker.emoji)
                            .font(.system(size: onSelect == nil ? 88 : 48))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .overlay(alignment: .bottomTrailing) { ProgressView().scaleEffect(0.55) }
                            .accessibilityLabel("正在加载贴纸 \(sticker.emoji)")
                    }
                } else if let motion = motion {
                    if let onSelect = onSelect {
                        Button(action: onSelect) { AnimatedArtwork(animation: motion).allowsHitTesting(false).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("发送动态贴纸 \(sticker.emoji)")
                    } else {
                        AnimatedArtwork(animation: motion).accessibilityLabel("动态贴纸 \(sticker.emoji)")
                    }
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
                            if !sticker.emoji.isEmpty {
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
                    if sticker.animated == true,
                       let bytes = try? await store.stickerImage(sticker.id, animated: true), bytes.count <= 1_048_576,
                       let anim = try? LottieAnimation.from(data: bytes) {
                        try Task.checkCancellation()
                        motion = anim
                        return
                    }
                    let data = try await store.stickerImage(sticker.id)
                    guard !Task.isCancelled else { return }
                    if let data = data {
                        bitmap = decode(data)
                    } else {
                        useEmoji = onSelect == nil && !sticker.emoji.isEmpty
                    }
                } catch {
                    if !Task.isCancelled { useEmoji = onSelect == nil && !sticker.emoji.isEmpty }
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
    @Binding var selection: NSRange?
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
            guard view.isFirstResponder else { return }
            let selected = view.selectedRange
            let length = view.text.utf16.count
            let valid = view.markedTextRange == nil && selected.location != NSNotFound &&
                selected.location <= length && selected.length <= length - selected.location
            let next: NSRange? = valid ? selected : nil
            let location = valid && selected.length == 0 ? selected.location : -1
            if parent.cursor != location || parent.selection != next {
                let observedText = view.text ?? ""
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.parent.text == observedText,
                          view.selectedRange == selected else { return }
                    self.parent.cursor = location
                    self.parent.selection = next
                }
            }
        }
        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            let selected = view.selectedRange
            let length = view.text.utf16.count
            let valid = view.markedTextRange == nil && selected.location != NSNotFound &&
                selected.location <= length && selected.length <= length - selected.location
            parent.selection = valid ? selected : nil
            parent.cursor = valid && selected.length == 0 ? selected.location : -1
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
    @State private var usernameSetupFailure = false
    @State private var activationAttempt = UUID()
    @State private var confirmUsername = false
    @State private var telegramUsernameInput = ""
    @State private var usernameAvailability: UsernameAvailability?
    @State private var checkedTelegramUsername = ""
    @State private var checkingTelegramUsername = false
    @State private var usernameCheckVersion = 0
    @EnvironmentObject private var store: SessionStore
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmInstall = false
    @State private var pendingInstallURL: URL?
    @State private var confirmLogout = false
    @State private var showBlockedContacts = false
    @State private var checkingUpdate = false
    @State private var key = ""
    @State private var renewalKey = ""
    @FocusState private var keyFocused: Bool
    @FocusState private var renewalFocused: Bool
    private var normalizedTelegramUsername: String {
        var value = telegramUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("@") { value.removeFirst() }
        return value
    }
    private var validTelegramUsername: Bool {
        normalizedTelegramUsername.range(of: "^[A-Za-z][A-Za-z0-9_]{4,31}$", options: .regularExpression) != nil
    }
    private var canSaveTelegramUsername: Bool {
        guard validTelegramUsername, !store.busy, store.auth?.needsTelegramUsername == true else { return false }
        if let pending = store.auth?.suggested_username {
            return pending.caseInsensitiveCompare(normalizedTelegramUsername) == .orderedSame
        }
        return !checkingTelegramUsername && checkedTelegramUsername == normalizedTelegramUsername
            && usernameAvailability == .available
    }
    private var expiry: Double? {
        guard store.auth?.user?.account_id != nil else { return nil }
        return store.auth?.expires_at ?? store.auth?.user?.license_expires_at
    }
    var body: some View {
        List {
            Section {
                if let username = store.auth?.user?.username, !username.isEmpty {
                    HStack(spacing: 16) {
                        Avatar(title: username, size: 64)
                        Text(username)
                            .font(.title3.bold())
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("settings.username")
                    }
                    .padding(.vertical, 9)
                }
                if let handle = store.auth?.telegram_username, !handle.isEmpty {
                    settingsValue("Telegram 用户名", symbol: "at", value: "@" + handle)
                        .accessibilityIdentifier("settings.telegramUsername")
                }
                if let expiry = expiry {
                    settingsValue("有效期至", symbol: "clock", value: Date(timeIntervalSince1970: expiry).formatted(date: .abbreviated, time: .shortened))
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        settingsValue("剩余时间", symbol: "hourglass", value: remainingText(store.remainingLicenseSeconds ?? max(0, expiry - Date().timeIntervalSince1970)))
                    }
                }
                if let kind = store.auth?.licenseKind, store.auth?.user?.account_id != nil {
                    settingsValue("卡类型", symbol: "key", value: kind == .exclusive ? "专属卡" : "时长卡")
                    if store.auth?.needsTelegramUsername != true {
                        Text(store.auth?.contentDescription ?? "").font(.footnote).foregroundColor(.secondary)
                    }
                }
                if store.auth?.hasReservedAccount == true {
                    settingsValue("专属账号归属", symbol: "person.crop.circle.badge.checkmark", value: "归你使用")
                    Text("到期后账号仍归你，绑定有效卡密可继续使用；管理员转换账号后归属会解除。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            if store.auth?.canRenewTimedLicense == true && store.auth?.needsTelegramUsername != true {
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
                  footer: { Text("仅限有效期内续期。到期将退出并清除本机数据；服务器将清理此 Telegram 账号可见的聊天与联系人。清理未完成时账号保持停用。") }
            }
            if store.auth?.needsTelegramUsername == true {
                Section {
                    Button("设置用户名") { openUsernameSheet() }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .disabled(store.busy)
                        .accessibilityIdentifier("settings.setTelegramUsername")
                }
            } else if store.auth?.canActivate == true {
                Section {
                    Text(store.auth?.hasReservedAccount == true ? "绑定有效卡密，继续使用你原有的专属账号。" : "绑定管理员提供的卡密后，按卡类型开通使用权限。")
                        .font(.subheadline).foregroundColor(.secondary)
                    SecureField("输入卡密", text: $key).textInputAutocapitalization(.never).disableAutocorrection(true)
                        .focused($keyFocused).submitLabel(.go).onSubmit(activate).frame(minHeight: 44)
                        .accessibilityIdentifier("settings.activationCode")
                    Button(action: activate) {
                        HStack(spacing: 8) {
                            if store.busy { ProgressView() }
                            Text(store.busy ? "正在检查账号…" : "检查卡密并激活")
                        }.frame(maxWidth: .infinity, minHeight: 40)
                    }.disabled(key.isEmpty || store.busy).accessibilityIdentifier("settings.activate")
                } header: { Text("绑定卡密") }
                  footer: { Text("系统先检查可用账号。分配成功后立即激活卡密并开始计时，再设置 Telegram 用户名；设置完成前不会同步聊天。") }
            } else if store.auth?.canChat != true {
                Section {
                    Label(store.auth?.waitingTitle ?? "正在确认账号状态", systemImage: "hourglass").font(.headline)
                    Text(store.auth?.waitingDetail ?? "请稍后刷新账号状态。").font(.subheadline).foregroundColor(.secondary)
                    Button("刷新账号状态") { key = ""; keyFocused = false; Task { await store.refreshStatus() } }
                        .disabled(store.busy).frame(minHeight: 36)
                } header: { Text("服务状态") }
            }
            Section {
                settingsValue("当前版本", symbol: "app.badge", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.10.3")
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
            if store.auth?.canChat == true && store.auth?.licenseKind == .exclusive {
                Section {
                    Button { showBlockedContacts = true } label: {
                        Label("黑名单", systemImage: "person.crop.circle.badge.xmark")
                            .frame(minHeight: 36)
                    }
                } header: { Text("联系人") }
            }
            if store.errorMessage != nil { Section { ErrorNotice().listRowInsets(EdgeInsets()) } }
            Section {
                Button("退出登录", role: .destructive) { confirmLogout = true }.frame(maxWidth: .infinity, minHeight: 36)
            } footer: {
                Text("Bridgegram · 使用 Telegram API 的第三方客户端").frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .padding(.top, 12).padding(.bottom, 96)
            }
        }
        .listStyle(.insetGrouped).dismissKeyboardOnScroll().navigationTitle("设置").navigationBarTitleDisplayMode(.large)
        .alert(usernameSetupFailure ? "用户名设置失败" : "激活失败", isPresented: Binding(get: { activationFailure != nil }, set: { if !$0 { activationFailure = nil } })) {
            Button("知道了", role: .cancel) { activationFailure = nil }
        } message: { Text(activationFailure ?? "") }
        .sheet(isPresented: $confirmUsername) {
            NavigationView {
                Form {
                    Section {
                        TextField("输入用户名", text: $telegramUsernameInput)
                            .textInputAutocapitalization(.never).disableAutocorrection(true)
                            .disabled(store.auth?.suggested_username != nil)
                            .submitLabel(.done).onSubmit {
                                if canSaveTelegramUsername { submitTelegramUsername() }
                            }
                            .accessibilityIdentifier("settings.telegramUsernameInput")
                        telegramUsernameStatus
                    }
                }
                .navigationTitle("设置用户名")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("稍后") { resetTelegramUsernameCheck(); telegramUsernameInput = ""; confirmUsername = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.auth?.suggested_username == nil ? "保存" : "继续确认") { submitTelegramUsername() }
                            .disabled(!canSaveTelegramUsername)
                    }
                }
            }
            .task(id: telegramUsernameInput + "#" + String(usernameCheckVersion)) {
                await checkTelegramUsernameInput()
            }
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showBlockedContacts) {
            BlockedContactsScreen().environmentObject(store)
        }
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
        .onChange(of: store.auth?.needsTelegramUsername) {
            if $0 != true {
                resetTelegramUsernameCheck()
                telegramUsernameInput = ""
                confirmUsername = false
            }
        }
        .onChange(of: scenePhase) { if $0 != .active { clearPrivateInput() } }
    }
    private func activate() {
        guard store.auth?.canActivate == true, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !store.busy else { return }
        let submittedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        keyFocused = false
        let attempt = UUID()
        activationAttempt = attempt; activationFailure = nil; usernameSetupFailure = false
        Task {
            let failure = await store.activate(submittedKey)
            guard attempt == activationAttempt, scenePhase == .active else { return }
            if store.auth?.needsTelegramUsername == true {
                key = ""; openUsernameSheet()
            } else if store.auth?.canChat == true {
                key = ""
            } else if store.auth?.canActivate == true {
                activationFailure = failure
            }
        }
    }
    private func openUsernameSheet() {
        guard store.auth?.needsTelegramUsername == true, !store.busy else { return }
        resetTelegramUsernameCheck()
        telegramUsernameInput = store.auth?.suggested_username ?? ""
        confirmUsername = true
    }
    private func submitTelegramUsername() {
        guard canSaveTelegramUsername else { return }
        let submittedUsername = normalizedTelegramUsername
        resetTelegramUsernameCheck()
        telegramUsernameInput = ""; confirmUsername = false
        let attempt = UUID()
        activationAttempt = attempt; activationFailure = nil; usernameSetupFailure = true
        Task {
            guard attempt == activationAttempt else { return }
            let failure = await store.setTelegramUsername(submittedUsername)
            if attempt == activationAttempt && scenePhase == .active && store.auth?.needsTelegramUsername == true {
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
        activationAttempt = UUID(); activationFailure = nil; usernameSetupFailure = false
        key = ""; keyFocused = false; renewalKey = ""; renewalFocused = false
        resetTelegramUsernameCheck()
        telegramUsernameInput = ""; confirmUsername = false
        store.cancelLicenseRenewal()
        confirmInstall = false; pendingInstallURL = nil; confirmLogout = false
    }
    @ViewBuilder private var telegramUsernameStatus: some View {
        if store.auth?.suggested_username != nil {
            Text("正在确认用户名，请继续")
                .font(.footnote).foregroundColor(.secondary)
        } else if !normalizedTelegramUsername.isEmpty {
            if !validTelegramUsername {
                Label("用户名需 5–32 位，以字母开头", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            } else if checkingTelegramUsername {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在检测用户名…")
                }.foregroundColor(.secondary)
            } else if checkedTelegramUsername == normalizedTelegramUsername,
                      let availability = usernameAvailability {
                switch availability {
                case .available:
                    Label("用户名可用", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                case .unavailable(let reason):
                    Label(reason.isEmpty ? "用户名不可用" : reason, systemImage: "xmark.circle.fill")
                        .foregroundColor(.red)
                case .unknown(let reason):
                    HStack {
                        Label(reason.isEmpty ? "暂时无法确认用户名" : reason, systemImage: "exclamationmark.circle")
                            .foregroundColor(.orange)
                        Spacer()
                        Button("重试") { usernameCheckVersion &+= 1 }
                    }
                }
            }
        }
    }
    private func resetTelegramUsernameCheck() {
        usernameCheckVersion &+= 1
        usernameAvailability = nil
        checkedTelegramUsername = ""
        checkingTelegramUsername = false
    }
    private func checkTelegramUsernameInput() async {
        usernameAvailability = nil
        checkedTelegramUsername = ""
        checkingTelegramUsername = false
        guard confirmUsername, scenePhase == .active,
              store.auth?.needsTelegramUsername == true,
              store.auth?.suggested_username == nil,
              validTelegramUsername,
              let accountID = store.auth?.user?.account_id else { return }
        let input = normalizedTelegramUsername
        checkingTelegramUsername = true
        do {
            try await Task.sleep(nanoseconds: 400_000_000)
        } catch { return }
        guard !Task.isCancelled, confirmUsername, scenePhase == .active,
              store.auth?.needsTelegramUsername == true,
              store.auth?.user?.account_id == accountID,
              normalizedTelegramUsername == input else { return }
        let result = await store.checkTelegramUsername(input)
        guard !Task.isCancelled, confirmUsername, scenePhase == .active,
              store.auth?.needsTelegramUsername == true,
              store.auth?.suggested_username == nil,
              store.auth?.user?.account_id == accountID,
              normalizedTelegramUsername == input else { return }
        checkedTelegramUsername = input
        usernameAvailability = result
        checkingTelegramUsername = false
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

private struct BlockedContactsScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var people: [Contact] = []
    @State private var nextOffset: Int? = 0
    @State private var loading = false
    @State private var error: String?
    @State private var loadRequest: UUID?
    @State private var selected: Contact?

    var body: some View {
        AppNavigation {
            List {
                if people.isEmpty && !loading && error == nil {
                    Text("黑名单为空").foregroundColor(.secondary)
                }
                ForEach(people) { person in
                    HStack(spacing: 12) {
                        Avatar(title: person.display_name, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(person.display_name).font(.body.weight(.medium))
                            if let name = person.username { Text("@" + name).font(.footnote).foregroundColor(.secondary) }
                        }
                        Spacer()
                        Button("解除拉黑") { selected = person }
                            .disabled(store.contactActionID != nil)
                    }.frame(minHeight: 50)
                }
                if nextOffset != nil {
                    Button(loading ? "正在加载…" : "加载更多") { Task { await loadPage() } }
                        .disabled(loading).frame(maxWidth: .infinity, minHeight: 44)
                }
                if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.footnote).foregroundColor(.red)
                        Button("重试") { Task { await loadPage() } }.disabled(loading)
                    }
                }
            }
            .navigationTitle("黑名单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } } }
        }
        .tint(ChatTheme.accent)
        .confirmationDialog("解除对「\(selected?.display_name ?? "")」的拉黑？",
                            isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                            titleVisibility: .visible) {
            Button("解除拉黑") { if let person = selected { unblock(person) }; selected = nil }
            Button("取消", role: .cancel) { selected = nil }
        }
        .task { await loadPage() }
        .onChange(of: store.auth?.contentIdentity) { _ in reset(); dismiss() }
        .onChange(of: scenePhase) { if $0 != .active { reset(); dismiss() } }
        .onDisappear { reset() }
    }

    private func loadPage() async {
        guard !loading, let offset = nextOffset,
              scenePhase == .active, store.auth?.licenseKind == .exclusive,
              let identity = store.auth?.contentIdentity else { return }
        let request = UUID(); loadRequest = request; loading = true; error = nil
        defer { if loadRequest == request { loading = false; loadRequest = nil } }
        do {
            let reply = try await store.blockedContactsPage(offset: offset)
            guard loadRequest == request, scenePhase == .active,
                  identity == store.auth?.contentIdentity else { return }
            let seen = Set(people.map(\.id))
            people.append(contentsOf: reply.contacts.filter { !seen.contains($0.id) })
            nextOffset = reply.next_offset
        } catch {
            guard loadRequest == request, scenePhase == .active,
                  identity == store.auth?.contentIdentity,
                  !(error is CancellationError) else { return }
            self.error = error.localizedDescription
        }
    }
    private func unblock(_ person: Contact) {
        guard let identity = store.auth?.contentIdentity,
              people.contains(where: { $0.id == person.id }) else { return }
        error = nil
        Task { @MainActor in
            do {
                try await store.setContactBlocked(person.id, blocked: false)
                guard identity == store.auth?.contentIdentity else { return }
                people.removeAll { $0.id == person.id }
            } catch {
                guard identity == store.auth?.contentIdentity,
                      !(error is CancellationError) else { return }
                self.error = error.localizedDescription
            }
        }
    }
    private func reset() {
        loadRequest = nil; loading = false; people = []
        nextOffset = 0; error = nil; selected = nil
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
    @State private var confirmRemove = false
    @State private var confirmBlock = false
    @State private var confirmUnblock = false
    @State private var contactOperationError: String?
    @State private var blockedOverride: Bool?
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
                    contactManagement
                }.frame(maxWidth: 460).padding(24).frame(maxWidth: .infinity)
            }.background(ChatTheme.canvas.ignoresSafeArea())
                .navigationTitle("个人资料").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.disabled(store.addingContact || store.contactActionID != nil)
                } }
        }.tint(ChatTheme.accent).interactiveDismissDisabled(store.addingContact || store.contactActionID != nil)
        .telegramLinks { dismiss() }
        .confirmationDialog("从好友中移除「\(title)」？", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("移除好友", role: .destructive) { removeFriend() }
            Button("取消", role: .cancel) { }
        }
        .confirmationDialog("拉黑「\(title)」？", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("拉黑用户", role: .destructive) { changeBlock(true) }
            Button("取消", role: .cancel) { }
        }
        .confirmationDialog("解除对「\(title)」的拉黑？", isPresented: $confirmUnblock, titleVisibility: .visible) {
            Button("解除拉黑") { changeBlock(false) }
            Button("取消", role: .cancel) { }
        }
        .task(id: attempt) { await load() }
        .onChange(of: scenePhase) { if $0 == .background { close() } }
        .onChange(of: store.auth?.contentIdentity) { _ in close() }
        .onChange(of: store.phase) { if $0 != .ready { close() } }
    }
    @ViewBuilder private var contactManagement: some View {
        if let person = profile?.user,
           let friend = store.contacts.first(where: { $0.id == person.id }) {
            VStack(spacing: 8) {
                if store.auth?.licenseKind == .exclusive, person.blocked != nil {
                    Button((blockedOverride ?? (person.blocked == true)) ? "解除拉黑" : "拉黑用户") {
                        if blockedOverride ?? (person.blocked == true) { confirmUnblock = true }
                        else { confirmBlock = true }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(store.contactActionID != nil)
                }
                Button("移除好友", role: .destructive) { confirmRemove = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(store.contactActionID != nil || friend.id != person.id)
                if store.contactActionID == person.id { ProgressView("正在更新 Telegram 联系人…") }
                if let contactOperationError {
                    Text(contactOperationError).font(.footnote).foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 18))
        }
    }
    private func removeFriend() {
        guard let person = profile?.user,
              let friend = store.contacts.first(where: { $0.id == person.id }),
              let identity = store.auth?.contentIdentity else { return }
        contactOperationError = nil
        Task { @MainActor in
            do {
                try await store.removeContact(friend)
                guard identity == store.auth?.contentIdentity else { return }
                dismiss()
            } catch {
                guard identity == store.auth?.contentIdentity,
                      !(error is CancellationError) else { return }
                contactOperationError = error.localizedDescription
            }
        }
    }
    private func changeBlock(_ blocked: Bool) {
        guard let person = profile?.user, store.auth?.licenseKind == .exclusive,
              let identity = store.auth?.contentIdentity else { return }
        contactOperationError = nil
        Task { @MainActor in
            do {
                try await store.setContactBlocked(person.id, blocked: blocked)
                guard identity == store.auth?.contentIdentity else { return }
                blockedOverride = blocked
            } catch {
                guard identity == store.auth?.contentIdentity,
                      !(error is CancellationError) else { return }
                contactOperationError = error.localizedDescription
            }
        }
    }
    @ViewBuilder private var actions: some View {
        if let openChat = openChat {
            Button { dismiss(); openChat() } label: { Label("发消息", systemImage: "bubble.left.fill") }
                .buttonStyle(ChatPrimaryButtonStyle())
        } else if case let .member(chatID, userID) = source, let person = profile?.user, person.id == userID {
            if let friend = store.contacts.first(where: { $0.id == userID }) {
                Button { Task { await store.openContact(friend) } } label: {
                    Label("发消息", systemImage: "bubble.left.fill")
                }.buttonStyle(ChatPrimaryButtonStyle()).disabled(store.openingContactID != nil)
            } else {
                Button { confirmAdd = true } label: {
                    Label("添加好友", systemImage: "person.badge.plus")
                }.buttonStyle(ChatPrimaryButtonStyle()).disabled(store.addingContact || store.loadingContacts)
                    .confirmationDialog("添加「\(person.display_name)」为好友？", isPresented: $confirmAdd, titleVisibility: .visible) {
                        Button("确认添加好友") {
                            Task { _ = await store.addMemberContact(chatID: chatID, userID: userID) }
                        }
                        Button("取消", role: .cancel) { }
                    } message: {
                        Text("使用当前 Telegram 账号添加这位群成员。不会共享手机号。")
                    }
            }
            if let message = store.contactsErrorMessage {
                Text(message).font(.footnote).foregroundColor(.red)
            }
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
        } else if case .handle = source, let person = profile?.user, let username = person.username {
            if let friend = store.contacts.first(where: { $0.id == person.id }) {
                Button { Task { await store.openContact(friend) } } label: {
                    Label("发消息", systemImage: "bubble.left.fill")
                }.buttonStyle(ChatPrimaryButtonStyle()).disabled(store.openingContactID != nil)
            } else {
                Button { confirmAdd = true } label: {
                    Label("添加好友", systemImage: "person.badge.plus")
                }.buttonStyle(ChatPrimaryButtonStyle()).disabled(store.addingContact || store.loadingContacts)
                    .confirmationDialog("添加 @\(username) 为好友？", isPresented: $confirmAdd, titleVisibility: .visible) {
                        Button("确认添加好友") {
                            Task { _ = await store.addContact(username, expectedUserID: person.id) }
                        }
                        Button("取消", role: .cancel) { }
                    }
            }
            if let message = store.contactsErrorMessage {
                Text(message).font(.footnote).foregroundColor(.red)
            }
        } else if case .chat = source {
            Button { dismiss() } label: { Label("返回聊天", systemImage: "bubble.left.fill") }
                .buttonStyle(ChatPrimaryButtonStyle())
        }
        if store.addingContact {
            ProgressView("正在向 Telegram 添加好友，已提交的操作不能撤销。")
                .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func load() async {
        guard let identity = store.auth?.contentIdentity else { return }
        error = nil
        do {
            let result = try await store.profile(source)
            guard !Task.isCancelled, identity == store.auth?.contentIdentity else { return }
            profile = result
            blockedOverride = nil
            photo = result.avatar.flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
            switch source {
            case .member, .handle: await store.refreshContacts()
            default: break
            }
        } catch {
            guard !Task.isCancelled, identity == store.auth?.contentIdentity else { return }
            self.error = error.localizedDescription
        }
    }
    private func close() {
        profile = nil; photo = nil; confirmAdd = false; confirmRemove = false
        confirmBlock = false; confirmUnblock = false; error = nil
        contactOperationError = nil; blockedOverride = nil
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
        guard writable, !actionBusy else { return }
        if editing != nil { finishEditing() }
        replying = message
        showingStickers = false
        composerFocused = true
    }
    func timelineRow(_ message: Message, rowWidth: CGFloat) -> some View {
        MessageBubble(message: message, showOriginal: { jump($0) }, showMember: { user in
            guard chat.isGroup, (Int64(user.id) ?? 0) > 0 else { return }
            store.replaceVisible([]); composerFocused = false; showingStickers = false
            memberProfile = user
        }, availableWidth: rowWidth)
        .simultaneousGesture(TapGesture(count: 2).onEnded { react(message, "👍") })
        .contextMenu {
            operationMenu(message)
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
    func editBanner(_ target: Message) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil").foregroundColor(ChatTheme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(target.edit_kind == "caption" ? "编辑说明" : "编辑消息")
                    .font(.subheadline.weight(.semibold)).foregroundColor(ChatTheme.accent)
                Text(target.snippet).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { finishEditing() } label: {
                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary).frame(width: 44, height: 44)
            }.disabled(actionBusy).accessibilityLabel("取消编辑")
        }.padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 5)
            .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 12)
    }
    var activeMention: String? {
        guard chat.isGroup, writable, editing == nil, !showingStickers, cursor >= 1, cursor <= text.utf16.count else { return nil }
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
        text = updated; cursor = range.location + replacement.utf16.count
        composerSelection = NSRange(location: cursor, length: 0); requestedCaret = cursor
        suggestions = []; memberNotice = nil; showingStickers = false; composerFocused = true
    }
    func insertEmoji(_ symbol: String) {
        guard canCompose, !symbol.isEmpty else { return }
        let length = text.utf16.count
        let range: NSRange
        if let selected = composerSelection,
           selected.location != NSNotFound, selected.location <= length,
           selected.length <= length - selected.location,
           Range(selected, in: text) != nil {
            range = selected
        } else if cursor >= 0, cursor <= length,
                  Range(NSRange(location: cursor, length: 0), in: text) != nil {
            range = NSRange(location: cursor, length: 0)
        } else {
            range = NSRange(location: length, length: 0)
        }
        guard length - range.length + symbol.utf16.count <= composerLimit else { return }
        guard let target = Range(range, in: text) else { return }
        var updated = text
        updated.replaceSubrange(target, with: symbol)
        mentions = mentions.compactMap { $0.edited(range: range, replacement: symbol) }
        text = updated
        cursor = range.location + symbol.utf16.count
        composerSelection = NSRange(location: cursor, length: 0)
        requestedCaret = cursor
        showingStickers = false
        composerFocused = true
    }
}

// Telegram entity ranges use UTF-16, including when emoji precede a link.
private enum RichContent {
    static let actionable = try! NSRegularExpression(
        pattern: #"(?i)(?:https?://|tg://|(?<![\w.])(?:t\.me|telegram\.me)/)[^\s<>"，。！？、；：（）【】]+|(?<![\w.])@[a-z][a-z0-9_]{0,31}\b"#)
    static func build(_ text: String, _ entities: [RichEntity]?, chat: String? = nil,
                      artwork: [String: UIImage] = [:]) -> AttributedString {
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
        // Replace from the end so Telegram's original UTF-16 entity offsets
        // remain valid for earlier custom emoji in the same message.
        let size = UIFont.preferredFont(forTextStyle: .body).pointSize * 1.16
        for entity in (entities ?? []).filter({ $0.type == "custom_emoji" })
                .sorted(by: { $0.offset > $1.offset }) {
            guard let id = entity.sticker_id, let image = artwork[id], entity.offset >= 0,
                  entity.length > 0, entity.offset <= raw.length,
                  entity.length <= raw.length - entity.offset else { continue }
            let range = NSRange(location: entity.offset, length: entity.length)
            guard Range(range, in: text) != nil else { continue }
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: -size * 0.16, width: size, height: size)
            styled.replaceCharacters(in: range, with: NSAttributedString(attachment: attachment))
        }
        return (try? AttributedString(styled, including: \.uiKit)) ?? AttributedString(text)
    }
}

private enum CustomEmojiFrame {
    // A TGS custom emoji cannot animate inside SwiftUI Text. Render one bounded
    // Lottie frame, and retain the Unicode character if decoding has no pixels.
    @MainActor static func image(from artwork: CustomEmojiArtwork) -> UIImage? {
        if !artwork.animated { return UIImage(data: artwork.data) }
        guard artwork.data.count <= 128 * 1024,
              let animation = try? LottieAnimation.from(data: artwork.data) else { return nil }
        let side: CGFloat = 64
        let view = LottieAnimationView(animation: animation,
                                       configuration: LottieConfiguration(renderingEngine: .mainThread))
        view.frame = CGRect(x: 0, y: 0, width: side, height: side)
        view.contentMode = .scaleAspectFit
        view.currentProgress = 0.5
        view.layoutIfNeeded()
        view.forceDisplayUpdate()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: view.bounds.size, format: format).image { context in
            view.layer.render(in: context.cgContext)
        }
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width, height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let hasArtwork = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                              CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return stride(from: 3, to: buffer.count, by: 4).contains { buffer[$0] > 8 }
        }
        return hasArtwork ? image : nil
    }
}

private struct RichMessageText: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    let message: Message
    @State private var artwork: [String: UIImage] = [:]
    private var customIDs: [String] {
        Array(Set((message.entities ?? []).filter { $0.type == "custom_emoji" }
            .compactMap(\.sticker_id))).sorted()
    }
    private var requestKey: String {
        (store.auth?.contentIdentity?.scope ?? "") + ":" + message.chat_id + ":" + message.id +
            ":" + String(describing: colorScheme) + ":" + String(describing: scenePhase) +
            ":" + customIDs.joined(separator: ",")
    }
    var body: some View {
        Text(RichContent.build(message.text, message.entities, chat: message.chat_id, artwork: artwork))
            .font(.body).textSelection(.enabled).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).tint(ChatTheme.accent)
            .task(id: requestKey) {
                artwork = [:]
                guard scenePhase == .active, let identity = store.auth?.contentIdentity,
                      store.phase == .ready, store.auth?.canChat == true else { return }
                for id in customIDs.prefix(8) {
                    guard !Task.isCancelled else { return }
                    do {
                        guard let result = try await store.customEmojiArtwork(id), !Task.isCancelled,
                              let image = CustomEmojiFrame.image(from: result), !Task.isCancelled,
                              scenePhase == .active, identity == store.auth?.contentIdentity else { continue }
                        artwork[id] = result.repaint
                            ? image.withTintColor(UIColor.label, renderingMode: .alwaysOriginal) : image
                    } catch { continue } // Keep the original Unicode emoji when artwork is unavailable.
                }
            }
            .onChange(of: scenePhase) { if $0 == .background { artwork = [:] } }
            .onChange(of: store.auth?.contentIdentity) { _ in artwork = [:] }
            .onDisappear { artwork = [:] }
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
                    if let invite = prompt, let url = invitationURL {
                        resolve(url, joining: invite.title, expectedChatID: invite.chat_id)
                    }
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
    private func resolve(_ url: String, joining title: String? = nil, expectedChatID: String? = nil) {
        route?.cancel()
        loading = true
        let identity = store.auth?.contentIdentity
        route = Task { @MainActor in
            defer { if !Task.isCancelled { loading = false } }
            do {
                let reply: TelegramDestination
                if let title = title {
                    reply = try await store.joinCommunity(title: title, url: url,
                                                          expectedChatID: expectedChatID)
                }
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





import AVFoundation
import AVKit
import PhotosUI
import UniformTypeIdentifiers
import Combine
import ImageIO
import QuickLook

private enum AttachmentSource: String, Identifiable {
    case library, camera, document, animation, voice
    var id: String { rawValue }

    var label: String {
        switch self {
        case .library: return "照片或视频"
        case .camera: return "拍照"
        case .document: return "文件"
        case .animation: return "GIF 动图"
        case .voice: return "语音消息"
        }
    }
}

private enum ComposerIssue: LocalizedError {
    case tooLarge, read, photo, photoLimits, movie, animation, voice, microphone, camera, noCamera, tooShort
    var errorDescription: String? {
        switch self {
        case .tooLarge: return "单个附件不能超过 20 MiB。请压缩或裁剪后重试。"
        case .read: return "无法读取这个文件。请确认文件已下载到本机，再重新选择。"
        case .photo: return "无法处理这张照片，试试从“文件”发送原件。"
        case .photoLimits: return "图片发送上限为 10 MiB，长宽比不能超过 20。请裁剪或从“文件”发送。"
        case .movie: return "无法读取视频，请选用可播放的 MP4 或 MOV 文件。"
        case .animation: return "无法读取 GIF 动图，请选择有效且不超过 20 MiB 的 GIF 文件。"
        case .voice: return "无法处理录音。请确认麦克风未被占用，再试一次。"
        case .microphone: return "请在系统设置中允许 Bridgegram 使用麦克风。"
        case .camera: return "请在系统设置中允许 Bridgegram 使用相机。"
        case .noCamera: return "这台设备当前无法使用相机。"
        case .tooShort: return "录音太短，请至少录制 1 秒。"
        }
    }
}

// Keep camera and microphone access independent. The system photo picker only
// grants access to the asset the user selects.
private enum ComposerInput {
    case photo(UIImage), asset(NSItemProvider), document(URL)
}

private struct AssetChooser: UIViewControllerRepresentable {
    let result: (ComposerInput?) -> Void
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let receive: (ComposerInput?) -> Void
        init(_ receive: @escaping (ComposerInput?) -> Void) { self.receive = receive }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            receive(results.first.map { .asset($0.itemProvider) })
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(result) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .any(of: [.images, .videos])
        config.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
}

private struct PhotoCamera: UIViewControllerRepresentable {
    let result: (ComposerInput?) -> Void
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let receive: (ComposerInput?) -> Void
        init(_ receive: @escaping (ComposerInput?) -> Void) { self.receive = receive }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { receive(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            receive((info[.originalImage] as? UIImage).map { .photo($0) })
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(result) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.mediaTypes = [UTType.image.identifier]
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
}

private struct DocumentChooser: UIViewControllerRepresentable {
    let source: AttachmentSource
    let result: (ComposerInput?) -> Void
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let receive: (ComposerInput?) -> Void
        init(_ receive: @escaping (ComposerInput?) -> Void) { self.receive = receive }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { receive(nil) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            receive(urls.first.map { .document($0) })
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(result) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: source == .animation ? [.gif] : [.data],
                                                     asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

// Only a video player, Quick Look file or active recording needs a local URL.
// Never write to, replace or delete a path received from the picker.
private final class ComposerTemporaryFile: Identifiable {
    let directory: URL
    let url: URL
    init(filename: String, bytes: Data? = nil) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("BridgeOutgoing-" + UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        do { try bytes?.write(to: file, options: [.atomic, .completeFileProtection]) }
        catch { try? FileManager.default.removeItem(at: folder); throw error }
        directory = folder
        url = file
    }
    func clear() { try? FileManager.default.removeItem(at: directory) }
    deinit { clear() }
}

private struct ComposerSelection {
    let file: OutgoingAttachment
    let image: UIImage?
    let video: ComposerTemporaryFile?
    init(_ file: OutgoingAttachment, image: UIImage? = nil, video: ComposerTemporaryFile? = nil) {
        self.file = file
        self.image = image
        self.video = video
    }
}

private enum ComposerReader {
    static let maximum = 20 * 1024 * 1024
    static let photoSide = 2560

    // Check size before allocating and impose the same bound on every read.
    // File-provider metadata may be stale while an iCloud download finishes.
    static func contents(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw ComposerIssue.read }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw ComposerIssue.read }
        guard (values.fileSize ?? 0) <= maximum else { throw ComposerIssue.tooLarge }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var bytes = Data()
        while let part = try input.read(upToCount: min(256 * 1024, maximum - bytes.count + 1)), !part.isEmpty {
            guard bytes.count + part.count <= maximum else { throw ComposerIssue.tooLarge }
            bytes.append(part)
        }
        guard !bytes.isEmpty else { throw ComposerIssue.read }
        return bytes
    }

    static func document(_ url: URL, coordinator: NSFileCoordinator) throws -> ComposerSelection {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { location in
            result = Result { try contents(location) }
        }
        guard error == nil, let read = result else { throw ComposerIssue.read }
        let bytes = try read.get()
        let raw = url.lastPathComponent.precomposedStringWithCanonicalMapping
        let ext = (raw as NSString).pathExtension.lowercased()
        let suffix = ext.range(of: "^[a-z0-9]{1,12}$", options: .regularExpression) != nil ? ext : "bin"
        let clean = raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet(charactersIn: "/\\:<>\"|?*").contains($0)
        }
        var name = String(String.UnicodeScalarView(clean)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let stem = name.components(separatedBy: ".").first?.trimmingCharacters(in: .whitespaces) ?? ""
        let reserved = stem.range(of: #"(?i)^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(COM|LPT)[0-9¹²³])$"#,
                                  options: .regularExpression) != nil
        if name.isEmpty || reserved || name.utf8.count > 160 { name = "文件." + suffix }
        let type = UTType(filenameExtension: suffix)?.preferredMIMEType ?? "application/octet-stream"
        return ComposerSelection(OutgoingAttachment(kind: "document", data: bytes, filename: name, mime: type))
    }

    static func photo(_ url: URL) throws -> ComposerSelection {
        let bytes = try contents(url)
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { throw ComposerIssue.photo }
        let settings: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: photoSide,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary) else {
            throw ComposerIssue.photo
        }
        return try photo(UIImage(cgImage: frame))
    }

    static func photo(_ original: UIImage) throws -> ComposerSelection {
        let size = original.size
        guard size.width > 0, size.height > 0 else { throw ComposerIssue.photo }
        let scale = min(original.scale, CGFloat(photoSide) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard width + height <= 10_000, max(width, height) <= 20 * min(width, height) else {
            throw ComposerIssue.photoLimits
        }
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        // Render only pixels. Do not forward the camera's GPS or EXIF metadata.
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            original.draw(in: bounds)
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.9), !jpeg.isEmpty else { throw ComposerIssue.photo }
        guard jpeg.count <= 10 * 1024 * 1024 else { throw ComposerIssue.photoLimits }
        let file = OutgoingAttachment(kind: "photo", data: jpeg, filename: "photo.jpg",
                                      mime: "image/jpeg", width: width, height: height)
        return ComposerSelection(file, image: image)
    }

    static func video(_ url: URL) throws -> ComposerSelection {
        let bytes = try contents(url)
        guard bytes.count >= 12, bytes[4..<8].elementsEqual("ftyp".utf8) else { throw ComposerIssue.movie }
        let mov = bytes[8..<12].elementsEqual("qt  ".utf8)
        let filename = mov ? "video.mov" : "video.mp4"
        let copy = try ComposerTemporaryFile(filename: filename, bytes: bytes)
        let asset = AVURLAsset(url: copy.url)
        guard asset.isPlayable, let track = asset.tracks(withMediaType: .video).first else { throw ComposerIssue.movie }
        let size = track.naturalSize.applying(track.preferredTransform)
        let width = abs(size.width.rounded())
        let height = abs(size.height.rounded())
        let seconds = asset.duration.seconds
        guard width > 0, height > 0, width <= 16384, height <= 16384,
              seconds.isFinite, seconds > 0, seconds <= 24 * 60 * 60 else { throw ComposerIssue.movie }
        let file = OutgoingAttachment(kind: "video", data: bytes, filename: filename,
                                      mime: mov ? "video/quicktime" : "video/mp4",
                                      width: Int(width), height: Int(height), duration: max(1, Int(ceil(seconds))))
        return ComposerSelection(file, video: copy)
    }
    static func animation(_ url: URL, coordinator: NSFileCoordinator) throws -> ComposerSelection {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { location in
            result = Result { try contents(location) }
        }
        guard error == nil, let read = result else { throw ComposerIssue.read }
        let bytes = try read.get()
        guard bytes.starts(with: "GIF8".utf8),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              (2...1000).contains(CGImageSourceGetCount(source)),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 16384, height <= 16384 else {
            throw ComposerIssue.animation
        }
        let thumbnailOptions: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 640,
            kCGImageSourceCreateThumbnailWithTransform: true]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(source, 0,
                                                               thumbnailOptions as CFDictionary) else {
            throw ComposerIssue.animation
        }
        var duration = 0.0
        for index in 0..<CGImageSourceGetCount(source) {
            let frameProps = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = frameProps?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ??
                (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            duration += max(0.02, delay)
            guard duration.isFinite && duration <= 24 * 60 * 60 else { throw ComposerIssue.animation }
        }
        let file = OutgoingAttachment(kind: "animation", data: bytes,
                                      filename: "animation.gif", mime: "image/gif",
                                      width: width, height: height,
                                      duration: max(1, Int(ceil(duration))))
        return ComposerSelection(file, image: UIImage(cgImage: frame))
    }
}

// Audio is recorded only after an explicit tap. The protected local recording
// is deleted as soon as its bytes have been read for review.
private final class ComposerMicrophone: ObservableObject {
    static let limit: TimeInterval = 600
    @Published private(set) var recording = false
    @Published private(set) var playing = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var playback: TimeInterval = 0
    @Published private(set) var levels = [CGFloat](repeating: 0.04, count: 39)
    private var recordingFile: ComposerTemporaryFile?
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var ownsAudio = false

    func record() throws {
        clear()
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            ownsAudio = true
            let copy = try ComposerTemporaryFile(filename: "voice.m4a")
            recordingFile = copy
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 48000.0,
                AVEncoderBitRateKey: 64000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let next = try AVAudioRecorder(url: copy.url, settings: settings)
            next.isMeteringEnabled = true
            guard next.prepareToRecord(), next.record(forDuration: Self.limit) else { throw ComposerIssue.voice }
            recorder = next
            recording = true
        } catch {
            clear()
            throw ComposerIssue.voice
        }
    }

    func finish() throws -> ComposerSelection {
        guard let current = recorder, let copy = recordingFile else { throw ComposerIssue.voice }
        defer { copy.clear(); recordingFile = nil }
        current.stop()
        recorder = nil
        recording = false
        releaseAudio()
        let bytes = try ComposerReader.contents(copy.url)
        let seconds = try AVAudioPlayer(data: bytes).duration
        guard seconds.isFinite, seconds >= 1 else { throw ComposerIssue.tooShort }
        elapsed = seconds
        let file = OutgoingAttachment(kind: "voice", data: bytes, filename: "voice.m4a",
                                      mime: "audio/mp4", duration: Int(ceil(seconds)))
        return ComposerSelection(file)
    }

    func update() -> Bool {
        if let current = recorder {
            guard current.isRecording else { return true }
            elapsed = current.currentTime
            current.updateMeters()
            let value = CGFloat(pow(10.0, Double(current.averagePower(forChannel: 0)) / 40.0))
            levels = Array(levels.dropFirst()) + [max(0.05, min(value, 1))]
        } else if playing, let current = player {
            if current.isPlaying { playback = current.currentTime }
            else { stopPlaying() }
        }
        return false
    }

    func listen(_ data: Data) throws {
        if playing { stopPlaying(); return }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .default)
            try audio.setActive(true)
            ownsAudio = true
            let next = try AVAudioPlayer(data: data)
            guard next.play() else { throw ComposerIssue.voice }
            player = next
            playing = true
        } catch {
            stopPlaying()
            throw ComposerIssue.voice
        }
    }

    func stopPlaying() {
        player?.stop()
        player = nil
        playback = 0
        playing = false
        releaseAudio()
    }

    private func releaseAudio() {
        if ownsAudio {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudio = false
        }
    }

    func clear() {
        recorder?.stop()
        recorder = nil
        recording = false
        recordingFile?.clear()
        recordingFile = nil
        stopPlaying()
        elapsed = 0
        levels = [CGFloat](repeating: 0.04, count: 39)
    }

    deinit {
        recorder?.stop()
        player?.stop()
        releaseAudio()
    }
}

private struct ComposerVoicePanel: View {
    @ObservedObject var sound: ComposerMicrophone
    let selected: Bool
    let locked: Bool
    let record: () -> Void
    let finish: () -> Void
    let listen: () -> Void
    let reset: () -> Void
    private var clock: String {
        let seconds = Int(sound.playing ? sound.playback : sound.elapsed)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    private var hint: String {
        if sound.recording { return "正在录音" }
        if sound.playing { return "正在试听" }
        if selected { return "录音已就绪" }
        return "点按开始录音"
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(hint).font(.headline)
            Text(clock).font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit()
            HStack(spacing: 3) {
                ForEach(sound.levels.indices, id: \.self) { index in
                    Capsule()
                        .fill(sound.recording ? Color.red : ChatTheme.accent)
                        .frame(maxWidth: 4)
                        .frame(height: max(4, sound.levels[index] * 52))
                }
            }
            .frame(height: 56).accessibilityHidden(true)
            if selected {
                HStack(spacing: 30) {
                    Button(action: listen) {
                        Label(sound.playing ? "停止" : "试听", systemImage: sound.playing ? "stop.fill" : "play.fill")
                            .font(.headline).frame(minHeight: 44)
                    }
                    Button(action: reset) {
                        Label("重录", systemImage: "arrow.counterclockwise").frame(minHeight: 44)
                    }
                }.disabled(locked)
            } else {
                Button(action: sound.recording ? finish : record) {
                    Image(systemName: sound.recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 29, weight: .medium))
                        .foregroundColor(.white).frame(width: 70, height: 70)
                        .background(Color.red, in: Circle())
                }
                .buttonStyle(.plain).disabled(locked)
                .accessibilityLabel(sound.recording ? "停止录音" : "开始录音")
                .accessibilityIdentifier("chat.record")
                Text("最长录制 10 分钟，停止后可试听")
                    .font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 24))
    }
}

private struct AttachmentComposer: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let source: AttachmentSource
    let chatID: String
    let destination: String
    let replyTo: String?
    let sent: () -> Void
    @StateObject private var sound = ComposerMicrophone()
    @State private var identity: ContentIdentity?
    @State private var launched = false
    @State private var disposed = false
    @State private var operation = UUID()
    @State private var picker = false
    @State private var camera = false
    @State private var cancelledPicker = false
    @State private var reading = false
    @State private var providerProgress: Progress?
    @State private var fileCoordinator: NSFileCoordinator?
    @State private var requestingAccess = false
    @State private var granted = false
    @State private var selection: ComposerSelection?
    @State private var video: AVPlayer?
    @State private var documentPreview: ComposerTemporaryFile?
    @State private var caption = ""
    @State private var notice: String?
    @State private var uploading = false
    @State private var attempted = false
    @State private var cancelUpload = false
    @State private var fraction = 0.0
    @State private var sendTask: Task<Void, Never>?
    @FocusState private var editingCaption: Bool
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(source: AttachmentSource, chatID: String, destination: String, replyTo: String?, sent: @escaping () -> Void) {
        self.source = source
        self.chatID = chatID
        self.destination = destination
        self.replyTo = replyTo
        self.sent = sent
    }

    private var authorized: Bool {
        !disposed && identity != nil && identity == store.auth?.contentIdentity &&
        store.phase == .ready && store.chat?.id == chatID && store.chat?.canCompose == true
    }

    var body: some View {
        AppNavigation {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    destinationRow
                    if let notice = notice {
                        Label(notice, systemImage: "exclamationmark.circle")
                            .font(.subheadline).foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    selectionView
                    if selection != nil { captionView }
                }.padding(16).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .dismissKeyboardOnScroll()
            .background(ChatTheme.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if selection != nil { submitBar }
            }
            .navigationTitle(selection == nil ? source.label : "发送预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        if uploading { cancelUpload = true }
                        else { close() }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if source != .voice && selection != nil && !attempted {
                        Button(source == .camera ? "重拍" : "重新选择") { choose() }
                            .disabled(reading || requestingAccess)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { editingCaption = false }
                }
            }
        }
        .tint(ChatTheme.accent)
        .interactiveDismissDisabled(uploading || sound.recording)
        .sheet(isPresented: $picker, onDismiss: pickerEnded) {
            if source == .library { AssetChooser(result: picked).ignoresSafeArea() }
            else { DocumentChooser(source: source, result: picked).ignoresSafeArea() }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: pickerEnded) {
            PhotoCamera(result: picked).ignoresSafeArea()
        }
        .sheet(item: $documentPreview) { file in
            AppNavigation {
                LocalMediaPreview(url: file.url)
                    .navigationTitle(file.url.lastPathComponent)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { documentPreview = nil }
                        }
                    }
            }
        }
        .alert("取消发送？", isPresented: $cancelUpload) {
            Button("继续发送", role: .cancel) {}
            Button("停止并关闭", role: .destructive) { close() }
        } message: {
            Text("如果消息已提交，仍可能发出。请先查看聊天记录，避免重复发送。")
        }
        .onAppear {
            guard !launched else { return }
            launched = true
            identity = store.auth?.contentIdentity
            if source != .voice && selection == nil { choose() }
        }
        .onDisappear {
            // A full-screen UIImagePickerController temporarily covers this view.
            if !camera && !picker && documentPreview == nil { clear() }
        }
        .onChange(of: store.auth?.contentIdentity) { if $0 != identity { close() } }
        .onChange(of: store.chat?.id) { if $0 != chatID { close() } }
        .onChange(of: scenePhase) { phase in
            if phase == .background { close() }
            else if phase == .active { usePermissionIfReady() }
            else {
                video?.pause()
                if sound.recording { finishRecording() }
                else if sound.playing { sound.stopPlaying() }
            }
        }
        .onReceive(timer) { _ in
            guard !disposed, sound.recording || sound.playing else { return }
            if sound.update() { finishRecording() }
        }
    }

    private var destinationRow: some View {
        HStack(spacing: 10) {
            Image(systemName: replyTo == nil ? "paperplane.fill" : "arrowshape.turn.up.left.fill")
                .foregroundColor(ChatTheme.accent).frame(width: 34, height: 34)
                .background(ChatTheme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(replyTo == nil ? "发送给" : "引用回复至").font(.caption).foregroundColor(.secondary)
                Text(destination).font(.headline).lineLimit(2)
            }
        }
    }

    @ViewBuilder private var selectionView: some View {
        if reading || requestingAccess {
            ProgressView(reading ? "正在读取附件…" : "正在请求权限…")
                .frame(maxWidth: .infinity, minHeight: 140)
        } else if source == .voice {
            ComposerVoicePanel(sound: sound, selected: selection != nil, locked: attempted,
                               record: choose, finish: finishRecording, listen: listen, reset: resetRecording)
        } else if let selected = selection {
            preview(selected)
        } else {
            VStack(spacing: 16) {
                Button(action: choose) {
                    Label(source.label, systemImage: source == .library ? "photo.on.rectangle" : source == .camera ? "camera" : "doc")
                        .font(.headline).frame(minHeight: 44)
                }
                Text("每次可发送一个附件，最大 20 MiB").font(.footnote).foregroundColor(.secondary)
            }.frame(maxWidth: .infinity).padding(.vertical, 38)
                .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func preview(_ item: ComposerSelection) -> some View {
        let file = item.file
        let size = ByteCountFormatter.string(fromByteCount: Int64(file.data.count), countStyle: .binary)
        return VStack(spacing: 12) {
            if let image = item.image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 310)
                    .clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityLabel("待发送图片")
            } else if let player = video {
                VideoPlayer(player: player).frame(height: 245).clipShape(RoundedRectangle(cornerRadius: 16))
                    .disabled(uploading)
                Text("推荐使用 H.264 编码的 MP4 视频。其他格式在部分设备上可能无法播放。")
                    .font(.footnote).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Image(systemName: "doc.fill").font(.system(size: 46)).foregroundColor(ChatTheme.accent)
                    .padding(.top, 14).accessibilityHidden(true)
                Text(file.filename).font(.headline).lineLimit(3).multilineTextAlignment(.center)
                Button("预览文件") { inspect(file) }.disabled(uploading).frame(minHeight: 44)
            }
            HStack(spacing: 8) {
                if file.width > 0 { Text("\(file.width) × \(file.height)") }
                if file.duration > 0 { Text(String(format: "%d:%02d", file.duration / 60, file.duration % 60)) }
                Text(size)
            }.font(.footnote).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(14)
        .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 22))
    }

    private var captionView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $caption).font(.body).frame(minHeight: 76, maxHeight: 116)
                    .focused($editingCaption).disabled(attempted)
                    .accessibilityLabel("附件说明")
                if caption.isEmpty {
                    Text("添加说明（可选）").foregroundColor(.secondary).padding(.top, 8)
                        .padding(.leading, 5).allowsHitTesting(false)
                }
            }
            Text("\(caption.utf16.count) / 1024").font(.caption).monospacedDigit()
                .foregroundColor(caption.utf16.count > 1024 ? .red : .secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12).background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 17))
    }

    private var submitBar: some View {
        VStack(spacing: 6) {
            if uploading {
                ProgressView(value: fraction).padding(.horizontal, 2)
                Text(fraction >= 1 ? "正在确认发送结果…" : "正在上传 \(Int(fraction * 100))%")
                    .font(.subheadline).monospacedDigit()
            } else {
                Button(action: submit) {
                    Label(attempted ? "重试发送" : "发送", systemImage: "paperplane.fill")
                        .font(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(ChatTheme.actionFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .opacity(caption.utf16.count > 1024 ? 0.5 : 1)
                .disabled(!authorized || store.busy || caption.utf16.count > 1024 || reading)
                .accessibilityIdentifier("chat.attachment.send")
            }
        }
        .frame(maxWidth: 580, minHeight: 50).padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity).background(.regularMaterial)
    }

    private func choose() {
        guard authorized, !reading, !requestingAccess, !attempted else { return }
        editingCaption = false
        notice = nil
        cancelledPicker = false
        video?.pause()
        switch source {
        case .document, .animation, .library: picker = true
        case .camera, .voice:
            if source == .camera && !UIImagePickerController.isSourceTypeAvailable(.camera) {
                notice = ComposerIssue.noCamera.errorDescription
                return
            }
            requestingAccess = true
            let ticket = operation
            let permission: (Bool) -> Void = { approved in
                DispatchQueue.main.async {
                    guard ticket == operation, authorized else { return }
                    requestingAccess = false
                    guard approved else {
                        notice = (source == .camera ? ComposerIssue.camera : .microphone).errorDescription
                        return
                    }
                    // The permission alert can return while the scene is inactive.
                    granted = true
                    usePermissionIfReady()
                }
            }
            if source == .camera { AVCaptureDevice.requestAccess(for: .video, completionHandler: permission) }
            else { AVAudioSession.sharedInstance().requestRecordPermission(permission) }
        }
    }

    private func usePermissionIfReady() {
        guard granted, authorized, UIApplication.shared.applicationState == .active else { return }
        granted = false
        if source == .camera { camera = true }
        else if source == .voice {
            do { try sound.record() }
            catch { notice = ComposerIssue.voice.errorDescription }
        }
    }

    private func pickerEnded() {
        if cancelledPicker && selection == nil { close() }
    }

    private func picked(_ input: ComposerInput?) {
        guard authorized, !reading else { return }
        cancelledPicker = input == nil
        picker = false
        camera = false
        guard let input = input else { return }
        video?.pause()
        video = nil
        selection?.video?.clear()
        selection = nil
        reading = true
        let ticket = UUID()
        operation = ticket
        let done: (Result<ComposerSelection, Error>) -> Void = { result in
            DispatchQueue.main.async {
                guard ticket == operation, authorized else { return }
                providerProgress = nil
                fileCoordinator = nil
                reading = false
                switch result {
                case .success(let ready):
                    selection = ready
                    if let url = ready.video?.url { video = AVPlayer(url: url) }
                case .failure(let error):
                    notice = (error as? ComposerIssue ?? .read).errorDescription
                }
            }
        }
        switch input {
        case .photo(let image):
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool { done(Result { try ComposerReader.photo(image) }) }
            }
        case .document(let url):
            let coordinator = NSFileCoordinator(filePresenter: nil)
            fileCoordinator = coordinator
            DispatchQueue.global(qos: .userInitiated).async {
                done(Result {
                    if source == .animation { return try ComposerReader.animation(url, coordinator: coordinator) }
                    return try ComposerReader.document(url, coordinator: coordinator)
                })
            }
        case .asset(let provider):
            let movie = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
            let type: UTType = movie ? .movie : .image
            let identifier = provider.registeredTypeIdentifiers.first {
                UTType($0)?.conforms(to: type) == true
            } ?? type.identifier
            // NSItemProvider owns this URL only until its completion handler returns.
            providerProgress = provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, _ in
                guard let url = url else { done(.failure(ComposerIssue.read)); return }
                autoreleasepool {
                    done(Result {
                        if movie { return try ComposerReader.video(url) }
                        return try ComposerReader.photo(url)
                    })
                }
            }
        }
    }

    private func finishRecording() {
        guard sound.recording else { return }
        do { selection = try sound.finish() }
        catch {
            sound.clear()
            notice = (error as? ComposerIssue ?? .voice).errorDescription
        }
    }

    private func listen() {
        guard authorized, let item = selection, item.file.kind == "voice" else { return }
        do { try sound.listen(item.file.data) }
        catch { notice = ComposerIssue.voice.errorDescription }
    }

    private func resetRecording() {
        guard !attempted else { return }
        sound.clear()
        selection = nil
        notice = nil
    }

    private func inspect(_ file: OutgoingAttachment) {
        guard authorized, !uploading, file.kind == "document" else { return }
        notice = nil
        editingCaption = false
        do {
            let copy = try ComposerTemporaryFile(filename: file.filename, bytes: file.data)
            guard QLPreviewController.canPreview(copy.url as NSURL) else {
                notice = "系统不支持预览此格式，仍可发送文件。"
                return
            }
            documentPreview = copy
        } catch { notice = "无法打开文件预览，请检查可用存储空间。" }
    }

    private func submit() {
        guard authorized, scenePhase == .active, !uploading, !store.busy,
              let item = selection, caption.utf16.count <= 1024 else { return }
        editingCaption = false
        video?.pause()
        sound.stopPlaying()
        let ticket = UUID()
        operation = ticket
        attempted = true
        uploading = true
        fraction = 0
        notice = nil
        let description = caption
        sendTask = Task { @MainActor in
            do {
                try await store.sendAttachment(item.file, chatID: chatID, caption: description, replyTo: replyTo) { value in
                    if operation == ticket, value.isFinite { fraction = min(1, max(0, value)) }
                }
                guard !Task.isCancelled, operation == ticket, authorized else { return }
                sendTask = nil
                sent()
                close()
            } catch {
                guard !Task.isCancelled, operation == ticket else { return }
                sendTask = nil
                uploading = false
                cancelUpload = false
                notice = (error as? APIError)?.message ?? "发送结果未确认。请检查网络，或稍后重试。"
            }
        }
    }

    private func close() {
        clear()
        dismiss()
    }

    private func clear() {
        guard !disposed else { return }
        disposed = true
        operation = UUID()
        granted = false
        providerProgress?.cancel()
        providerProgress = nil
        fileCoordinator?.cancel()
        fileCoordinator = nil
        sendTask?.cancel()
        sendTask = nil
        sound.clear()
        video?.pause()
        video = nil
        documentPreview?.clear()
        documentPreview = nil
        selection?.video?.clear()
        selection = nil
        caption = ""
        camera = false
        picker = false
    }
}


import Lottie

private struct AnimatedArtwork: UIViewRepresentable {
    let animation: LottieAnimation
    func makeUIView(context: Context) -> LottieAnimationView {
        let view = LottieAnimationView(animation: animation)
        view.contentMode = .scaleAspectFit
        view.loopMode = .loop
        view.backgroundBehavior = .pauseAndRestore
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }
    func updateUIView(_ view: LottieAnimationView, context: Context) {
        if UIAccessibility.isReduceMotionEnabled { view.currentProgress = 0.5 }
        else if !view.isAnimationPlaying { view.play() }
    }
    static func dismantleUIView(_ view: LottieAnimationView, coordinator: ()) { view.stop() }
}

private struct MessagePlan: Identifiable {
    enum Operation { case forward, save, bookmarks }
    let id = UUID()
    let operation: Operation
    let messages: [Message]
    init(_ operation: Operation, _ messages: [Message] = []) {
        self.operation = operation; self.messages = messages
    }
}

private struct TranslationDisplay {
    let source: String
    let language: String
    let text: String
}

private struct TranslationLanguage: Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

private extension ChatScreen {
    var coveringMessages: Bool {
        showingProfile || groupProfile || memberProfile != nil || quoteID != nil || showMedia ||
        pendingSharedMedia != nil ||
        openedMedia != nil || attachment != nil || showPollComposer || showForumTopics ||
        showGroupManagement || showContactComposer ||
        showLocationComposer || plan != nil || reacting != nil || deletePrompt
    }
    func pauseReading() {
        composerFocused = false; showingStickers = false
        visibleLifecycle = UUID(); store.replaceVisible([])
    }
    var attachmentMenu: some View {
        Menu {
            Button { attach(.library) } label: { Label("照片或视频", systemImage: "photo.on.rectangle") }
            Button { attach(.camera) } label: { Label("拍照", systemImage: "camera") }
            Button { attach(.document) } label: { Label("文件", systemImage: "doc") }
            Button { attach(.animation) } label: { Label("GIF 动图", systemImage: "photo.on.rectangle.angled") }
            Button { attach(.voice) } label: { Label("语音消息", systemImage: "mic") }
            Button { pauseReading(); showContactComposer = true } label: {
                Label("联系人名片", systemImage: "person.crop.rectangle")
            }
            Button { pauseReading(); showLocationComposer = true } label: {
                Label("位置", systemImage: "mappin.and.ellipse")
            }
            if !isPrivateChat {
                Button { pauseReading(); showPollComposer = true } label: {
                    Label("投票", systemImage: "chart.bar.xaxis")
                }
            }
        } label: {
            Image(systemName: "paperclip").font(.system(size: 22)).frame(width: 38, height: 44)
        }.accessibilityLabel("发送附件").disabled(!canCompose)
    }
    func attach(_ source: AttachmentSource) {
        guard canCompose, editing == nil else { return }
        pauseReading(); attachment = source
    }
    var chatOptions: some View {
        Menu {
            Button {
                Task { await store.refreshCurrentChat() }
            } label: { Label("刷新消息", systemImage: "arrow.clockwise") }
                .disabled(store.loadingMessages)
            Button { pauseReading(); showMedia = true } label: { Label("媒体与文件", systemImage: "photo.on.rectangle.angled") }
            if chat.isGroup && community?.is_forum == true {
                Button { pauseReading(); showForumTopics = true } label: {
                    Label("论坛话题", systemImage: "text.bubble")
                }
            }
            if chat.isGroup {
                Button { pauseReading(); showGroupManagement = true } label: {
                    Label("群成员", systemImage: "person.3")
                }
            }
            if !botCommands.isEmpty && writable {
                Menu("机器人命令") {
                    ForEach(botCommands) { command in
                        Button("\(command.command)  \(command.description)") {
                            text = command.command + " "
                            cursor = text.utf16.count
                            composerSelection = NSRange(location: cursor, length: 0)
                            requestedCaret = cursor
                            showingStickers = false
                            composerFocused = true
                        }
                    }
                }
            }
            if store.auth?.licenseKind == .timed {
                Button { presentPlan(.bookmarks) } label: { Label("本会话收藏", systemImage: "bookmark") }
            } else {
                Button { 
                    Task {
                        do { try await store.openSavedMessages(from: chat.id) }
                        catch { showError(error) }
                    }
                } label: { Label("收藏夹", systemImage: "bookmark") }
            }
            if !store.messages.isEmpty {
                Button { composerFocused = false; showingStickers = false; selecting = true } label: {
                    Label("选择消息", systemImage: "checkmark.circle")
                }
            }
        } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 33, minHeight: 38) }
        .accessibilityLabel("会话选项")
    }
    func showError(_ error: Error) {
        guard !(error is CancellationError), scenePhase == .active, store.chat?.id == chat.id else { return }
        operationNotice = error.localizedDescription
    }
    func presentPlan(_ action: MessagePlan.Operation, _ items: [Message] = []) {
        pauseReading(); plan = MessagePlan(action, items)
    }
    func toggle(_ message: Message) {
        if selectedIDs.contains(message.id) { selectedIDs.remove(message.id) }
        else if selectedIDs.count < 10 { selectedIDs.insert(message.id) }
        else { operationNotice = "每次最多选择 10 条消息。" }
    }
    func endSelection() { selecting = false; selectedIDs.removeAll() }
    func canDelete(_ message: Message) -> Bool {
        guard canCompose, message.status == "sent" else { return false }
        if chat.isChannel { return message.outgoing }
        return message.outgoing || isPrivateChat
    }
    var selectionBar: some View {
        let items = store.messages.filter { selectedIDs.contains($0.id) }
        return HStack(spacing: 0) {
            Button("取消") { endSelection() }.padding(.horizontal, 12)
            Text("已选 \(items.count)").font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button { presentPlan(.save, items) } label: { Image(systemName: "bookmark").frame(width: 44, height: 44) }
                .disabled(items.isEmpty).accessibilityLabel("收藏所选")
            Button { presentPlan(.forward, items) } label: { Image(systemName: "arrowshape.turn.up.right").frame(width: 44, height: 44) }
                .disabled(items.isEmpty).accessibilityLabel("转发所选")
            Button(role: .destructive) { requestDelete(items) } label: {
                Image(systemName: "trash").frame(width: 44, height: 44)
            }.disabled(items.isEmpty || !items.allSatisfy({ canDelete($0) }))
                .accessibilityLabel("删除所选消息")
        }.padding(5).modifier(GlassSurface(radius: 26)).padding(10)
    }
    @ViewBuilder func actionRow(_ message: Message, rowWidth: CGFloat) -> some View {
        if selecting {
            let checked = selectedIDs.contains(message.id)
            HStack(spacing: 6) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundColor(checked ? ChatTheme.accent : .secondary)
                MessageBubble(message: message, availableWidth: rowWidth - 30).allowsHitTesting(false)
            }
            .padding(.vertical, 3).background(checked ? ChatTheme.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle()).onTapGesture { toggle(message) }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .accessibilityValue(checked ? "已选" : "未选")
        } else {
            VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 3) {
                timelineRow(message, rowWidth: rowWidth)
                if let translation = translatedMessages[message.id],
                   translation.source == message.text {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("译文 · \(translation.language)")
                            .font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                        Text(translation.text).font(.subheadline).textSelection(.enabled)
                    }.padding(.horizontal, 11).padding(.vertical, 8)
                        .background(ChatTheme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 13))
                        .frame(maxWidth: rowWidth * 0.78, alignment: message.outgoing ? .trailing : .leading)
                } else if translatingID == message.id {
                    ProgressView("正在翻译…").font(.caption).padding(.horizontal, 11)
                }
                if let rows = message.reactions, !rows.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                                Button {
                                    if Self.quickEmoji.contains(row.emoji) { react(message, row.emoji) }
                                    else { showReactions(message) }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(row.emoji)
                                        Text("\(row.count)").font(.caption.weight(.semibold)).monospacedDigit()
                                    }.padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(row.chosen ? ChatTheme.accent.opacity(0.2) : ChatTheme.surface, in: Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding(.leading, message.outgoing ? 42 : (message.sender == nil ? 2 : 36))
                        .environment(\.layoutDirection, message.outgoing ? .rightToLeft : .leftToRight)
                }
                if let keyboard = message.bot_keyboard,
                   keyboard.kind == "inline" ||
                   (keyboard.kind == "reply" && message.id == store.messages.last(where: { $0.bot_keyboard?.kind == "reply" })?.id) {
                    botKeyboardView(keyboard, for: message, rowWidth: rowWidth)
                }
            }
        }
    }
    private func botKeyboardView(_ keyboard: BotKeyboard, for message: Message,
                                 rowWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            ForEach(Array(keyboard.rows.prefix(8).enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(Array(row.prefix(8))) { button in
                        Button { activateBotButton(button, in: message) } label: {
                            Text(button.text).font(.subheadline.weight(.medium)).lineLimit(2)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .padding(.horizontal, 5)
                                .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain)
                            .disabled(botCallbackID != nil || scenePhase != .active)
                    }
                }
            }
        }.frame(maxWidth: min(rowWidth * 0.83, 360))
            .padding(.leading, message.outgoing ? 0 : (message.sender == nil ? 2 : 36))
    }
    private func activateBotButton(_ button: BotKeyboardButton, in message: Message) {
        guard scenePhase == .active, store.chat?.id == chat.id,
              store.messages.contains(where: { $0.id == message.id && $0.chat_id == chat.id }) else { return }
        switch button.kind {
        case "text":
            guard canCompose, editing == nil, button.text.utf16.count <= 4096 else { return }
            text = button.text
            cursor = text.utf16.count
            composerSelection = NSRange(location: cursor, length: 0)
            requestedCaret = cursor
            showingStickers = false
            composerFocused = true
        case "copy":
            UIPasteboard.general.string = button.value ?? button.text
            operationNotice = "已复制"
        case "url":
            proposeBotLink(button.url)
        case "callback":
            let key = "\(message.id):\(button.row):\(button.column)"
            guard botCallbackID == nil else { return }
            let requestID = botCallbackRequests[key] ?? UUID()
            botCallbackRequests[key] = requestID
            botCallbackID = key
            Task {
                defer { botCallbackID = nil }
                do {
                    let reply = try await store.botCallback(chatID: chat.id, messageID: message.id,
                                                            row: button.row, column: button.column,
                                                            requestID: requestID)
                    botCallbackRequests.removeValue(forKey: key)
                    if !reply.text.isEmpty { operationNotice = reply.text }
                    if let raw = reply.url { proposeBotLink(raw) }
                    await store.refreshCurrentChat()
                } catch { showError(error) }
            }
        default: break
        }
    }
    private func proposeBotLink(_ raw: String?) {
        guard let raw, raw.utf16.count <= 2048, let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), ["https", "http", "tg"].contains(scheme) else { return }
        botLinkPrompt = url
    }
    static var quickEmoji: [String] { ["👍", "❤", "🔥", "👏", "😁", "🎉", "😍", "🤔", "😢", "👎"] }
    static var translationLanguages: [TranslationLanguage] {
        [TranslationLanguage(code: "zh", label: "中文"),
         TranslationLanguage(code: "en", label: "English"),
         TranslationLanguage(code: "ja", label: "日本語"),
         TranslationLanguage(code: "ko", label: "한국어"),
         TranslationLanguage(code: "es", label: "Español"),
         TranslationLanguage(code: "fr", label: "Français"),
         TranslationLanguage(code: "de", label: "Deutsch"),
         TranslationLanguage(code: "ru", label: "Русский"),
         TranslationLanguage(code: "ar", label: "العربية"),
         TranslationLanguage(code: "pt", label: "Português")]
    }
    func translate(_ message: Message, into language: TranslationLanguage) {
        guard translatingID == nil, message.status == "sent", !message.text.isEmpty,
              scenePhase == .active, store.chat?.id == chat.id,
              store.messages.contains(where: { $0.id == message.id && $0.text == message.text }) else { return }
        let identity = store.auth?.contentIdentity
        translatingID = message.id
        Task { @MainActor in
            defer { translatingID = nil }
            do {
                let response = try await store.messageAction("translate", chatID: chat.id,
                                                             messageID: message.id,
                                                             options: ["to_language_code": language.code])
                guard identity == store.auth?.contentIdentity, scenePhase == .active,
                      store.chat?.id == chat.id,
                      store.messages.contains(where: { $0.id == message.id && $0.text == message.text }),
                      let value = response.text, !value.isEmpty else { return }
                translatedMessages[message.id] = TranslationDisplay(source: message.text,
                                                                     language: language.label, text: value)
            } catch { showError(error) }
        }
    }
    func showReactions(_ message: Message) { pauseReading(); reacting = message }
    func react(_ message: Message, _ emoji: String) {
        guard !reactionBusy, message.status == "sent", store.chat?.id == chat.id else { return }
        let chosen = message.reactions?.first(where: { $0.emoji == emoji || (emoji == "❤" && $0.emoji == "❤️") })?.chosen == true
        reactionBusy = true
        Task {
            defer { reactionBusy = false }
            do {
                _ = try await store.messageAction("react", chatID: chat.id, messageID: message.id,
                                                  options: ["emoji": emoji, "add": !chosen])
                await store.refreshCurrentChat()
            } catch { showError(error) }
        }
    }
    func startEditing(_ message: Message) {
        guard canCompose, message.outgoing, message.status == "sent", message.edit_kind != nil,
              store.messages.contains(where: { $0.id == message.id && $0.text == message.text }) else { return }
        if editing == nil {
            previousDraft = ComposerDraft(text: text, mentions: mentions, replying: replying, cursor: cursor)
        }
        editing = message
        replying = nil; mentions = []; suggestions = []; showingStickers = false
        text = message.edit_kind == "caption" && message.media?.has_text != true ? "" : message.text
        cursor = text.utf16.count; composerSelection = NSRange(location: cursor, length: 0)
        requestedCaret = cursor
        composerFocused = true
    }
    func finishEditing() {
        guard !actionBusy else { return }
        editing = nil
        if let saved = previousDraft {
            text = saved.text; mentions = saved.mentions; replying = saved.replying
            cursor = (0...text.utf16.count).contains(saved.cursor) ? saved.cursor : text.utf16.count
            composerSelection = NSRange(location: cursor, length: 0); requestedCaret = cursor
        } else {
            text = ""; mentions = []; replying = nil; cursor = 0; composerSelection = nil; requestedCaret = nil
        }
        previousDraft = nil
        composerFocused = !text.isEmpty
    }
    func saveEdit() {
        guard let item = editing, canSend, !actionBusy else { return }
        let edited = text
        guard store.messages.contains(where: { $0.id == item.id && $0.chat_id == chat.id && $0.text == item.text }) else {
            operationNotice = "原消息已改变，请刷新会话后重试。"; return
        }
        actionBusy = true
        Task { @MainActor in
            do {
                let response = try await store.messageAction("edit", chatID: chat.id, messageID: item.id, options: ["text": edited])
                await store.refreshCurrentChat()
                actionBusy = false
                if editing?.id == item.id && text == edited { finishEditing() }
                if response.pending == true { operationNotice = "修改已提交，正在等待 Telegram 确认。" }
            } catch {
                actionBusy = false
                showError(error)
            }
        }
    }
    func requestDelete(_ items: [Message]) {
        guard !items.isEmpty, items.allSatisfy({ canDelete($0) }) else { return }
        if editing != nil { finishEditing() }
        pauseReading()
        deleting = items; deletePrompt = true
    }
    func performDelete() {
        let items = deleting
        guard !items.isEmpty, items.allSatisfy({ canDelete($0) }) else { return }
        deleting = []; actionBusy = true
        Task { @MainActor in
            var completed = 0
            var pending = false
            do {
                for item in items {
                    guard store.messages.contains(where: { $0.id == item.id && $0.chat_id == chat.id && $0.text == item.text && $0.status == "sent" }) else {
                        throw APIError(status: 409, message: "原消息已改变，请刷新会话后重试。")
                    }
                    let result = try await store.messageAction("delete", chatID: chat.id, messageID: item.id,
                                                               options: ["revoke": true])
                    pending = pending || result.pending == true
                    completed += 1
                }
                endSelection()
                if pending { operationNotice = "已提交 \(completed) 条，正在等待 Telegram 确认。" }
            } catch {
                if completed > 0 { endSelection() }
                showError(APIError(status: 409, message: "已确认 \(completed) / \(items.count) 条。\(error.localizedDescription) 请核对结果后再操作。"))
            }
            await store.refreshCurrentChat()
            actionBusy = false
        }
    }
    @ViewBuilder func operationMenu(_ message: Message) -> some View {
        if message.status == "sent" {
            if !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if translatedMessages[message.id]?.source == message.text {
                    Button { translatedMessages.removeValue(forKey: message.id) } label: {
                        Label("隐藏译文", systemImage: "character.book.closed")
                    }
                } else {
                    Button { translating = message } label: {
                        Label("翻译", systemImage: "character.book.closed")
                    }.disabled(translatingID != nil)
                }
            }
            Button { showReactions(message) } label: { Label("表情回应", systemImage: "face.smiling") }
            Button { presentPlan(.forward, [message]) } label: { Label("转发", systemImage: "arrowshape.turn.up.right") }
            Button { presentPlan(.save, [message]) } label: { Label("收藏", systemImage: "bookmark") }
            if canCompose && message.outgoing && message.edit_kind != nil {
                Button { startEditing(message) } label: { Label("编辑", systemImage: "pencil") }
            }
            Button {
                composerFocused = false; showingStickers = false; selectedIDs = [message.id]; selecting = true
            } label: { Label("多选", systemImage: "checkmark.circle") }
            if canDelete(message) {
                Button(role: .destructive) { requestDelete([message]) } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }
    func overlays<Content: View>(_ content: Content) -> some View {
        content
            .environment(\.onOpenChatMedia, { message in pauseReading(); openedMedia = message })
            .sheet(item: $openedMedia, onDismiss: resumeReading) { MediaFocusViewer(message: $0, inChat: true) }
            .sheet(isPresented: $showMedia, onDismiss: {
                resumeReading()
                if let pending = pendingSharedMedia {
                    pendingSharedMedia = nil
                    if scenePhase == .active, store.chat?.id == chat.id,
                       store.auth?.contentIdentity == pendingSharedMediaIdentity { openedMedia = pending }
                    pendingSharedMediaIdentity = nil
                }
            }) {
                if let identity = store.auth?.contentIdentity {
                    SharedMediaBrowserScreen(chatID: chat.id, contentIdentity: identity,
                        loadPage: { kind, before in
                            try await store.sharedMediaPage(chatID: chat.id, kind: kind, before: before)
                        }, openMessage: { message in
                            guard scenePhase == .active, store.chat?.id == chat.id,
                                  store.auth?.contentIdentity == identity,
                                  message.chat_id == chat.id, message.media?.protected != true,
                                  message.media?.file != nil || message.media?.preview != nil else { return }
                            pendingSharedMedia = message
                            pendingSharedMediaIdentity = identity
                            showMedia = false
                        })
                }
            }
            .sheet(item: $attachment, onDismiss: resumeReading) { source in
                AttachmentComposer(source: source, chatID: chat.id, destination: chat.title, replyTo: replying?.id) {
                    replying = nil
                }
            }
            .sheet(isPresented: $showPollComposer, onDismiss: resumeReading) {
                PollComposerScreen(chat: chat)
            }
            .sheet(isPresented: $showForumTopics, onDismiss: resumeReading) {
                ForumTopicsScreen(chat: chat)
            }
            .sheet(isPresented: $showGroupManagement, onDismiss: resumeReading) {
                GroupManagementScreen(chat: chat).environmentObject(store)
            }
            .sheet(isPresented: $showContactComposer, onDismiss: resumeReading) {
                ContactCardComposerScreen(chat: chat)
            }
            .sheet(isPresented: $showLocationComposer, onDismiss: resumeReading) {
                StaticLocationComposerScreen(chat: chat)
            }
            .sheet(item: $plan, onDismiss: {
                resumeReading()
                if let id = bookmarkedJump { bookmarkedJump = nil; jump(id) }
            }) { action in
                ActionSheetContent(plan: action, chat: chat) { id in
                    bookmarkedJump = id; endSelection()
                }
            }
            .sheet(item: $reacting, onDismiss: resumeReading) { item in
                ReactionChooserScreen(message: item)
            }
            .confirmationDialog("选择译文语言", isPresented: Binding(get: { translating != nil },
                set: { if !$0 { translating = nil } }), titleVisibility: .visible,
                presenting: translating) { item in
                ForEach(Self.translationLanguages) { language in
                    Button(language.label) { translate(item, into: language) }
                }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("打开机器人链接？", isPresented: Binding(get: { botLinkPrompt != nil },
                set: { if !$0 { botLinkPrompt = nil } }), titleVisibility: .visible) {
                Button("打开链接") {
                    if let url = botLinkPrompt { UIApplication.shared.open(url) }
                    botLinkPrompt = nil
                }
                Button("取消", role: .cancel) { botLinkPrompt = nil }
            } message: {
                Text(botLinkPrompt?.absoluteString ?? "")
            }
            .alert("提示", isPresented: Binding(get: { operationNotice != nil }, set: { if !$0 { operationNotice = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: { Text(operationNotice ?? "") }
            .onChange(of: reacting?.id) { if $0 == nil { resumeReading() } }
            .onChange(of: deletePrompt) { if !$0 { resumeReading() } }
    }
}

private struct PollDraftOption: Identifiable {
    let id = UUID()
    var text = ""
}

private struct PollComposerScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    @State private var question = ""
    @State private var options = [PollDraftOption(), PollDraftOption()]
    @State private var anonymous = true
    @State private var multiple = false
    @State private var quiz = false
    @State private var correctOptionID: UUID?
    @State private var explanation = ""
    @State private var sending = false
    @State private var notice: String?
    @State private var requestID = UUID()
    private var identity: ContentIdentity? { store.auth?.contentIdentity }
    private var preparedQuestion: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var preparedOptions: [String] {
        options.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    private var valid: Bool {
        let choices = preparedOptions
        return !preparedQuestion.isEmpty && preparedQuestion.utf16.count <= 255 &&
            (2...10).contains(choices.count) && choices.allSatisfy { !$0.isEmpty && $0.utf16.count <= 100 } &&
            Set(choices.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }).count == choices.count &&
            (!quiz || (correctOptionID.map { id in options.contains { $0.id == id } } == true &&
                       explanation.utf16.count <= 200 && explanation.filter { $0 == "\n" }.count <= 2))
    }
    var body: some View {
        AppNavigation {
            Form {
                Section("问题") {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $question).frame(minHeight: 80)
                            .accessibilityIdentifier("poll.question")
                        if question.isEmpty {
                            Text("输入投票问题").foregroundColor(.secondary)
                                .padding(.horizontal, 5).padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }
                    Text("\(question.utf16.count) / 255").font(.caption).foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Section("选项") {
                    ForEach($options) { $option in
                        HStack(spacing: 8) {
                            if quiz {
                                Button { correctOptionID = option.id } label: {
                                    Image(systemName: correctOptionID == option.id ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(ChatTheme.accent)
                                }.accessibilityLabel(correctOptionID == option.id ? "正确答案" : "设为正确答案")
                            }
                            TextField("投票选项", text: $option.text)
                                .accessibilityIdentifier("poll.option")
                            if options.count > 2 {
                                Button(role: .destructive) { options.removeAll { $0.id == option.id } } label: {
                                    Image(systemName: "minus.circle.fill")
                                }.accessibilityLabel("删除选项")
                            }
                        }
                    }
                    if options.count < 10 {
                        Button { options.append(PollDraftOption()) } label: {
                            Label("添加选项", systemImage: "plus.circle")
                        }
                    }
                }
                Section("设置") {
                    Toggle("匿名投票", isOn: $anonymous).disabled(chat.isChannel)
                    Toggle("测验模式", isOn: $quiz)
                    Toggle("允许多选", isOn: $multiple).disabled(quiz)
                    if chat.isChannel {
                        Text("频道投票须匿名。")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                    if quiz {
                        Text("点按选项左侧圆圈设置正确答案。")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                }
                if quiz {
                    Section("答案说明（可选）") {
                        TextEditor(text: $explanation).frame(minHeight: 65)
                        Text("\(explanation.utf16.count) / 200")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                if let notice {
                    Section { Text(notice).font(.footnote).foregroundColor(.red) }
                }
            }.disabled(sending)
            .navigationTitle("创建投票").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }.disabled(sending)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("发送") { submit() }.disabled(!valid || sending || !authorized)
                }
            }
        }
        .interactiveDismissDisabled(sending)
        .onChange(of: question) { _ in requestID = UUID(); notice = nil }
        .onChange(of: options.map { $0.text }) { _ in requestID = UUID(); notice = nil }
        .onChange(of: anonymous) { _ in requestID = UUID() }
        .onChange(of: multiple) { _ in requestID = UUID() }
        .onChange(of: quiz) { enabled in
            requestID = UUID(); notice = nil
            if enabled { multiple = false }
            else { correctOptionID = nil; explanation = "" }
        }
        .onChange(of: correctOptionID) { _ in requestID = UUID(); notice = nil }
        .onChange(of: explanation) { _ in requestID = UUID(); notice = nil }
        .onChange(of: scenePhase) { if $0 == .background { dismiss() } }
        .onChange(of: store.auth?.contentIdentity) { _ in dismiss() }
    }
    private var authorized: Bool {
        scenePhase == .active && store.phase == .ready && identity != nil &&
            store.chat?.id == chat.id && store.chat?.canCompose == true &&
            (chat.isGroup || chat.isChannel)
    }
    private func submit() {
        guard valid, authorized, !sending else { return }
        let originalIdentity = identity
        let pollQuestion = preparedQuestion
        let pollOptions = preparedOptions
        let pollAnonymous = chat.isChannel || anonymous
        let pollMultiple = multiple
        let pollQuiz = quiz
        let correctIndex = correctOptionID.flatMap { id in options.firstIndex(where: { $0.id == id }) }
        let quizExplanation = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        let pollRequestID = requestID
        sending = true; notice = nil
        Task { @MainActor in
            defer { sending = false }
            do {
                if pollQuiz, let correctIndex {
                    _ = try await store.createQuiz(chatID: chat.id, question: pollQuestion,
                                                   options: pollOptions, anonymous: pollAnonymous,
                                                   correctOption: correctIndex,
                                                   explanation: quizExplanation, requestID: pollRequestID)
                } else {
                    _ = try await store.createPoll(chatID: chat.id, question: pollQuestion,
                                                   options: pollOptions, anonymous: pollAnonymous,
                                                   multiple: pollMultiple, requestID: pollRequestID)
                }
                guard originalIdentity == identity else { return }
                dismiss()
            } catch {
                guard originalIdentity == identity else { return }
                notice = error.localizedDescription
            }
        }
    }
}

private struct ContactCardComposerScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var phoneNumber = ""
    @State private var sending = false
    @State private var notice: String?
    @State private var requestID = UUID()

    private var given: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var family: String { lastName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var phone: String { phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var identity: ContentIdentity? { store.auth?.contentIdentity }
    private var authorized: Bool {
        scenePhase == .active && store.phase == .ready && identity != nil &&
            store.chat?.id == chat.id && store.chat?.canCompose == true
    }
    private var valid: Bool {
        (1...64).contains(given.utf16.count) && family.utf16.count <= 64 &&
            !given.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) &&
            !family.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) &&
            phone.range(of: "^\\+?[1-9][0-9]{4,14}$", options: .regularExpression) != nil
    }

    var body: some View {
        AppNavigation {
            Form {
                Section {
                    TextField("名字", text: $firstName).textContentType(.givenName)
                        .accessibilityIdentifier("contactCard.firstName")
                    TextField("姓氏（可选）", text: $lastName).textContentType(.familyName)
                        .accessibilityIdentifier("contactCard.lastName")
                    TextField("手机号（含国家码）", text: $phoneNumber).keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .accessibilityIdentifier("contactCard.phone")
                } header: { Text("联系人") } footer: {
                    Text("仅发送你填写的姓名与号码，不读取手机通讯录。号码使用国家码和数字，例如 +8613800138000。")
                }
                if let notice {
                    Section { Text(notice).font(.footnote).foregroundColor(.red) }
                }
                if sending { Section { ProgressView("正在发送名片…") } }
            }.disabled(sending)
                .navigationTitle("发送联系人名片").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { dismiss() }.disabled(sending)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("发送") { submit() }.disabled(!valid || !authorized || sending)
                    }
                }
        }
        .interactiveDismissDisabled(sending)
        .onChange(of: firstName) { _ in requestID = UUID(); notice = nil }
        .onChange(of: lastName) { _ in requestID = UUID(); notice = nil }
        .onChange(of: phoneNumber) { _ in requestID = UUID(); notice = nil }
        .onChange(of: scenePhase) { if $0 == .background { dismiss() } }
        .onChange(of: store.auth?.contentIdentity) { _ in dismiss() }
    }

    private func submit() {
        guard valid, authorized, !sending else { return }
        let originalIdentity = identity
        let name = given, surname = family, number = phone, key = requestID
        sending = true; notice = nil
        Task { @MainActor in
            defer { sending = false }
            do {
                _ = try await store.sendContactCard(chatID: chat.id, firstName: name,
                                                     lastName: surname, phoneNumber: number,
                                                     requestID: key)
                guard originalIdentity == identity else { return }
                dismiss()
            } catch {
                guard originalIdentity == identity else { return }
                notice = error.localizedDescription
            }
        }
    }
}

private struct PickedMapLocation: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
}

private struct TappableLocationMap: UIViewRepresentable {
    @Binding var selected: PickedMapLocation?

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.showsCompass = true
        map.isRotateEnabled = false
        map.setVisibleMapRect(.world, animated: false)
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.didTap(_:)))
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)
        return map
    }
    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.shownID != selected?.id else { return }
        context.coordinator.shownID = selected?.id
        map.removeAnnotations(map.annotations)
        if let pin = selected {
            let marker = MKPointAnnotation()
            marker.coordinate = pin.coordinate
            marker.title = pin.name
            map.addAnnotation(marker)
            map.setRegion(MKCoordinateRegion(center: pin.coordinate,
                                             span: MKCoordinateSpan(latitudeDelta: 0.025,
                                                                    longitudeDelta: 0.025)), animated: true)
        }
    }
    final class Coordinator: NSObject {
        var parent: TappableLocationMap
        var shownID: UUID?
        init(_ parent: TappableLocationMap) { self.parent = parent }
        @objc func didTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let map = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: map)
            let coordinate = map.convert(point, toCoordinateFrom: map)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return }
            parent.selected = PickedMapLocation(name: "地图选点", coordinate: coordinate)
        }
    }
}

private struct StaticLocationComposerScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    @State private var searchText = ""
    @State private var results: [PickedMapLocation] = []
    @State private var selected: PickedMapLocation?
    @State private var sending = false
    @State private var searching = false
    @State private var notice: String?
    @State private var requestID = UUID()

    private var identity: ContentIdentity? { store.auth?.contentIdentity }
    private var authorized: Bool {
        scenePhase == .active && store.phase == .ready && identity != nil &&
            store.chat?.id == chat.id && store.chat?.canCompose == true
    }
    private var canSend: Bool {
        guard let coordinate = selected?.coordinate else { return false }
        return authorized && !sending && CLLocationCoordinate2DIsValid(coordinate) &&
            coordinate.latitude.isFinite && coordinate.longitude.isFinite
    }

    var body: some View {
        AppNavigation {
            Form {
                Section {
                    TextField("搜索城市、地址或地点", text: $searchText)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("location.search")
                    if searching { ProgressView("正在查找地点…") }
                    ForEach(results) { result in
                        Button {
                            selected = result
                            results = []
                        } label: {
                            Label(result.name, systemImage: "mappin")
                                .lineLimit(2)
                        }
                    }
                } header: { Text("查找地点") }
                Section {
                    TappableLocationMap(selected: $selected).frame(height: 290)
                        .accessibilityLabel("地图，点按选取位置")
                    if let pin = selected {
                        Label(pin.name, systemImage: "mappin.circle.fill")
                        Text(String(format: "%.6f, %.6f", pin.coordinate.latitude,
                                    pin.coordinate.longitude))
                            .font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    } else {
                        Text("搜索地点或在地图上点按选取要发送的位置。")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                } header: { Text("位置预览") }
                if let notice {
                    Section { Text(notice).font(.footnote).foregroundColor(.red) }
                }
                if sending { Section { ProgressView("正在发送位置…") } }
            }.disabled(sending)
                .navigationTitle("发送位置").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { dismiss() }.disabled(sending)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("发送") { submit() }.disabled(!canSend)
                    }
                }
        }
        .interactiveDismissDisabled(sending)
        .task(id: searchText) { await searchPlaces() }
        .onChange(of: selected?.id) { _ in requestID = UUID(); notice = nil }
        .onChange(of: scenePhase) { if $0 == .background { dismiss() } }
        .onChange(of: store.auth?.contentIdentity) { _ in dismiss() }
    }

    private func searchPlaces() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, query.count <= 100, authorized else {
            results = []; searching = false; return
        }
        do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
        guard !Task.isCancelled, searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query,
              authorized else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            Task { @MainActor in
                guard searchText.trimmingCharacters(in: .whitespacesAndNewlines) == query,
                      authorized else { return }
                results = (response?.mapItems ?? []).prefix(8).compactMap { item in
                    let coordinate = item.placemark.coordinate
                    guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
                    return PickedMapLocation(name: item.name ?? "位置", coordinate: coordinate)
                }
                searching = false
            }
        }
    }

    private func submit() {
        guard canSend, let pin = selected else { return }
        let originalIdentity = identity, key = requestID
        let coordinate = pin.coordinate
        sending = true; notice = nil
        Task { @MainActor in
            defer { sending = false }
            do {
                _ = try await store.sendStaticLocation(chatID: chat.id,
                                                       latitude: coordinate.latitude,
                                                       longitude: coordinate.longitude,
                                                       requestID: key)
                guard originalIdentity == identity else { return }
                dismiss()
            } catch {
                guard originalIdentity == identity else { return }
                notice = error.localizedDescription
            }
        }
    }
}

private struct ForumTopicsScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    @State private var query = ""
    @State private var topics: [ForumTopic] = []
    @State private var nextOffset: ForumTopicOffset?
    @State private var loading = false
    @State private var notice: String?
    @State private var generation = UUID()

    private var identity: ContentIdentity? { store.auth?.contentIdentity }
    private var authorized: Bool {
        scenePhase == .active && store.phase == .ready && identity != nil &&
            store.chat?.id == chat.id && chat.isGroup
    }
    var body: some View {
        AppNavigation {
            List {
                Section {
                    TextField("搜索话题", text: $query)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("forum.search")
                }
                if let notice { Section { Text(notice).font(.footnote).foregroundColor(.red) } }
                Section {
                    ForEach(topics) { topic in
                        NavigationLink {
                            ForumTopicMessagesScreen(chat: chat, topic: topic)
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: topic.is_general ? "bubble.left.and.bubble.right" : "text.bubble")
                                    .frame(width: 28).foregroundColor(ChatTheme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(topic.name).font(.headline).lineLimit(1)
                                        if topic.is_closed { Image(systemName: "lock.fill").font(.caption2) }
                                    }
                                    if !topic.last_message.isEmpty {
                                        Text(topic.last_message).font(.subheadline).foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if topic.unread_count > 0 {
                                    Text("\(topic.unread_count)").font(.caption.bold())
                                        .foregroundColor(.white).padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(ChatTheme.accent, in: Capsule())
                                }
                            }.padding(.vertical, 3)
                        }
                    }
                    if loading { ProgressView("正在载入话题…").frame(maxWidth: .infinity) }
                    if !loading && topics.isEmpty && notice == nil {
                        Text("暂无可查看的话题").foregroundColor(.secondary)
                    }
                    if nextOffset != nil && !loading {
                        Button("加载更多话题") { Task { await load(reset: false, generation: generation) } }
                            .frame(maxWidth: .infinity)
                    }
                }
            }.navigationTitle("论坛话题").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }}
        }
        .task(id: query) {
            let ticket = generation
            if !query.isEmpty {
                do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
            }
            guard !Task.isCancelled, ticket == generation else { return }
            await load(reset: true, generation: ticket)
        }
        .onChange(of: query) { _ in
            generation = UUID(); topics = []; nextOffset = nil; notice = nil
        }
        .onChange(of: scenePhase) { if $0 == .background { topics = []; dismiss() } }
        .onChange(of: store.auth?.contentIdentity) { _ in topics = []; dismiss() }
    }

    private func load(reset: Bool, generation ticket: UUID) async {
        guard authorized, query.utf16.count <= 100, reset || (!loading && nextOffset != nil) else { return }
        let originalIdentity = identity, search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let cursor = reset ? nil : nextOffset
        loading = true; notice = nil
        defer { if ticket == generation { loading = false } }
        do {
            let page = try await store.forumTopics(chatID: chat.id, query: search, offset: cursor)
            guard ticket == generation, originalIdentity == identity, authorized else { return }
            if reset { topics = page.topics }
            else {
                let seen = Set(topics.map(\.id))
                topics.append(contentsOf: page.topics.filter { !seen.contains($0.id) })
            }
            nextOffset = page.next_offset
        } catch {
            guard ticket == generation, originalIdentity == identity, authorized else { return }
            notice = error.localizedDescription
        }
    }
}

private struct ForumTopicMessagesScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chat: Chat
    let topic: ForumTopic
    @State private var messages: [Message] = []
    @State private var hasMore = false
    @State private var loading = false
    @State private var sending = false
    @State private var text = ""
    @State private var requestID = UUID()
    @State private var notice: String?
    @State private var focusedMedia: Message?

    private var identity: ContentIdentity? { store.auth?.contentIdentity }
    private var authorized: Bool {
        scenePhase == .active && store.phase == .ready && identity != nil &&
            store.chat?.id == chat.id && chat.isGroup
    }
    private var canCompose: Bool {
        authorized && !topic.is_closed && store.chat?.canCompose == true &&
            !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.utf16.count <= 4096
    }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    if hasMore {
                        Button("加载更早消息") { Task { await loadEarlier() } }
                            .disabled(loading).frame(minHeight: 44)
                    }
                    if loading && messages.isEmpty { ProgressView("正在载入话题…") }
                    if messages.isEmpty && !loading && notice == nil {
                        Text("这个话题还没有可查看的消息。")
                            .foregroundColor(.secondary).padding(.vertical, 50)
                    }
                    ForEach(messages) { message in
                        MessageBubble(message: message,
                                      availableWidth: min(UIScreen.main.bounds.width - 32, 620))
                            .environment(\.onOpenChatMedia, { focusedMedia = $0 })
                            .id(message.id)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 10)
            }
            if let notice {
                Text(notice).font(.footnote).foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            if topic.is_closed {
                Label("话题已关闭", systemImage: "lock.fill")
                    .font(.footnote).foregroundColor(.secondary).padding(12)
            } else if store.chat?.canCompose == true {
                HStack(spacing: 8) {
                    TextField("发送到话题", text: $text)
                        .submitLabel(.send).onSubmit(send)
                        .accessibilityIdentifier("forum.composer")
                    Button { send() } label: {
                        if sending { ProgressView() }
                        else { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    }.disabled(!canCompose).accessibilityLabel("发送到话题")
                }.padding(10).modifier(GlassSurface(radius: 20)).padding(9)
            }
        }.background(ChatTheme.chatCanvas.ignoresSafeArea())
            .navigationTitle(topic.name).navigationBarTitleDisplayMode(.inline)
            .task {
                await refresh()
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { break }
                    if authorized { await refresh() }
                }
            }
            .onChange(of: text) { _ in requestID = UUID() }
            .onChange(of: scenePhase) { if $0 == .background { messages = []; text = ""; dismiss() } }
            .onChange(of: store.auth?.contentIdentity) { _ in messages = []; text = ""; dismiss() }
            .sheet(item: $focusedMedia) { MediaFocusViewer(message: $0, inChat: false) }
    }

    private func refresh() async {
        guard authorized, !loading else { return }
        let originalIdentity = identity
        loading = true
        defer { loading = false }
        do {
            let page = try await store.forumMessages(chatID: chat.id, topicID: topic.id, limit: 30)
            guard originalIdentity == identity, authorized else { return }
            let latest = page.messages.sorted { (Int64($0.id) ?? 0) < (Int64($1.id) ?? 0) }
            if let first = latest.first, !messages.isEmpty {
                let lower = Int64(first.id) ?? 0
                let earlier = messages.filter { (Int64($0.id) ?? 0) < lower }
                messages = earlier + latest
            } else { messages = latest; hasMore = page.has_more }
            notice = nil
        } catch {
            guard originalIdentity == identity, authorized else { return }
            notice = error.localizedDescription
        }
    }
    private func loadEarlier() async {
        guard authorized, !loading, hasMore, let first = messages.first else { return }
        let originalIdentity = identity
        loading = true
        defer { loading = false }
        do {
            let page = try await store.forumMessages(chatID: chat.id, topicID: topic.id,
                                                     before: first.id, limit: 30)
            guard originalIdentity == identity, authorized else { return }
            let seen = Set(messages.map(\.id))
            messages = (page.messages.filter { !seen.contains($0.id) } + messages)
                .sorted { (Int64($0.id) ?? 0) < (Int64($1.id) ?? 0) }
            hasMore = page.has_more
            notice = nil
        } catch {
            guard originalIdentity == identity, authorized else { return }
            notice = error.localizedDescription
        }
    }
    private func send() {
        guard canCompose else { return }
        let originalIdentity = identity, outgoing = text, key = requestID
        sending = true; notice = nil
        Task { @MainActor in
            defer { sending = false }
            do {
                _ = try await store.sendForumText(chatID: chat.id, topicID: topic.id,
                                                  text: outgoing, requestID: key)
                guard originalIdentity == identity, authorized else { return }
                if text == outgoing { text = ""; requestID = UUID() }
                await refresh()
            } catch {
                guard originalIdentity == identity, authorized else { return }
                notice = error.localizedDescription
            }
        }
    }
}

private struct ActionSheetContent: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SessionStore
    let plan: MessagePlan
    let chat: Chat
    let done: (String?) -> Void
    @State private var query = ""
    @State private var destination: Chat?
    @State private var saved: [String] = []
    @State private var completed = 0
    @State private var notice: String?
    @State private var processing = false
    @State private var attempted = false
    @State private var pending = false
    private var title: String {
        switch plan.operation {
        case .save: return "收藏消息"
        case .forward: return "转发消息"
        case .bookmarks: return "本会话收藏"
        }
    }
    var body: some View {
        AppNavigation {
            List {
                if !plan.messages.isEmpty {
                    Section {
                        ForEach(plan.messages) { item in
                            Text(item.snippet).lineLimit(2).font(.subheadline)
                        }
                    } header: { Text("\(chat.title) · \(plan.messages.count) 条消息") }
                }
                if let note = notice {
                    Section { Text(note).foregroundColor(.secondary) }
                }
                if processing {
                    Section { ProgressView("正在处理 · 已完成 \(completed) 条") }
                } else if !attempted {
                    controls
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
                Button(attempted ? "完成" : "关闭") {
                    if attempted { done(nil) }
                    dismiss()
                }.disabled(processing)
            }}
        }.interactiveDismissDisabled(processing || attempted)
            .task {
                if plan.operation == .bookmarks { await reload() }
            }
    }
    @ViewBuilder private var controls: some View {
        switch plan.operation {
        case .forward:
            if let target = destination {
                Section {
                    Label(target.title, systemImage: target.isChannel ? "megaphone" : (target.isGroup ? "person.2" : "person"))
                    Button("确认转发") { submit("forward", ["destination": target.id, "expected_title": target.title]) }
                    Button("重新选择") { destination = nil }
                } header: { Text("接收会话") }
            } else {
                let possible = store.chats.filter { $0.canCompose && $0.id != chat.id && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }
                Section {
                    TextField("搜索现有会话", text: $query)
                    ForEach(possible) { target in
                        Button { destination = target } label: {
                            HStack { RemoteAvatar(name: target.title, size: 38, source: .chat(target.id)); Text(target.title).lineLimit(1) }
                        }
                    }
                    if possible.isEmpty { Text("没有可转发的会话").foregroundColor(.secondary) }
                } header: { Text("选择接收会话") }
            }
        case .save:
            Section {
                Button(store.auth?.licenseKind == .timed ? "加入本会话收藏" : "保存到 Telegram 收藏夹") { submit("save", [:]) }
            } footer: {
                Text(store.auth?.licenseKind == .timed ? "仅记录本期原消息的位置，到期后清除。原消息删除后将无法查看。" : "将所选消息转发到当前专属账号的收藏夹。")
            }
        case .bookmarks:
            Section {
                if saved.isEmpty { Text("暂时没有收藏").foregroundColor(.secondary) }
                ForEach(saved, id: \.self) { id in
                    let label = store.messages.first(where: { $0.id == id })?.snippet ?? "查看更早的收藏 · \(id.suffix(5))"
                    Button { done(id); dismiss() } label: { Text(label).lineLimit(2) }
                        .swipeActions { Button("移除", role: .destructive) { remove(id) } }
                }
            } footer: { Text("点按定位原消息，左滑可移除收藏。") }
        }
    }
    private func reload() async {
        do { saved = try await store.messageAction("bookmarks", chatID: chat.id).ids ?? [] }
        catch { notice = error.localizedDescription }
    }
    private func remove(_ id: String) {
        Task {
            do {
                _ = try await store.messageAction("unsave", chatID: chat.id, messageID: id)
                saved.removeAll { $0 == id }
            } catch { notice = error.localizedDescription }
        }
    }
    private func submit(_ name: String, _ options: [String: Any]) {
        guard !processing, !attempted else { return }
        processing = true; notice = nil
        Task { @MainActor in
            defer { processing = false }
            do {
                for item in plan.messages {
                    guard store.messages.contains(where: { $0.id == item.id && $0.chat_id == chat.id && $0.text == item.text }) else {
                        throw APIError(status: 409, message: "原消息已改变，请关闭并刷新。")
                    }
                    let response = try await store.messageAction(name, chatID: chat.id, messageID: item.id, options: options)
                    pending = pending || response.pending == true
                    completed += 1
                }
                if pending { notice = "已提交 \(completed) 条，正在等待 Telegram 确认。" }
                else { done(nil); dismiss() }
                attempted = true
            } catch {
                attempted = completed > 0 || name == "forward" || name == "save"
                notice = "已确认 \(completed) / \(plan.messages.count) 条。\(error.localizedDescription) 请核对结果后再操作。"
            }
            await store.refreshCurrentChat()
        }
    }
}


import AVFoundation
import Combine

private extension MessageMedia {
    var isPlayback: Bool { ["voice", "audio", "video", "animation", "video_note"].contains(kind) }
    var isVideo: Bool { kind == "video" || kind == "animation" || kind == "video_note" }
    var canOpen: Bool {
        protected != true && (file != nil || (kind == "photo" && preview != nil && spoiler != true))
    }
}

private extension Message {
    var mediaKey: String {
        chat_id + "/" + id + "/" + (media?.preview ?? "") + "/" + (media?.file ?? "") + "/"
            + String(media?.mini_preview?.hashValue ?? 0) + "/" + String(media?.mini_preview?.utf8.count ?? 0)
            + "/" + String(describing: media?.spoiler == true) + "/" + String(describing: media?.protected == true)
    }
}

// The visible conversation owns the sheet even when individual rows scroll
// out of view. Isolated search results only present the selected attachment.
private struct ChatMediaActionKey: EnvironmentKey {
    static let defaultValue: ((Message) -> Void)? = nil
}
private extension EnvironmentValues {
    var onOpenChatMedia: ((Message) -> Void)? {
        get { self[ChatMediaActionKey.self] }
        set { self[ChatMediaActionKey.self] = newValue }
    }
}

private enum MediaDisplay {
    @MainActor static func bytes(_ message: Message, _ variant: String, _ store: SessionStore) async throws -> Data {
        return try await store.loadMedia(message, variant: variant)
    }

    @MainActor static func preview(_ message: Message, store: SessionStore, maxSide: Int) async -> UIImage? {
        guard let media = message.media, media.preview != nil, media.spoiler != true,
              media.protected != true, let identity = store.auth?.contentIdentity,
              let data = try? await bytes(message, "preview", store), !Task.isCancelled,
              store.phase == .ready, identity == store.auth?.contentIdentity else { return nil }
        return decoded(data, maxSide: maxSide)
    }

    @MainActor static func mini(_ message: Message, store: SessionStore, maxSide: Int) -> UIImage? {
        guard let media = message.media, media.spoiler != true, media.protected != true,
              store.phase == .ready, store.auth?.canChat == true,
              let encoded = media.mini_preview, encoded.utf8.count <= 22_000,
              let data = Data(base64Encoded: encoded), (4...16_384).contains(data.count),
              data.starts(with: [0xFF, 0xD8]), data.suffix(2).elementsEqual([0xFF, 0xD9])
        else { return nil }
        return decoded(data, maxSide: maxSide)
    }

    static func duration(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func icon(_ media: MessageMedia) -> String {
        switch media.kind {
        case "contact": return "person.crop.circle"
        case "poll": return "chart.bar.fill"
        case "location": return "mappin.and.ellipse"
        case "video", "animation": return "play.rectangle.fill"
        case "video_note": return "play.circle.fill"
        case "audio", "voice": return "waveform"
        case "link": return "link"
        default: return "doc.fill"
        }
    }
    static func status(_ media: MessageMedia) -> String {
        if media.protected == true { return "此内容受保护，无法下载" }
        if (media.size ?? 0) > 20 * 1024 * 1024 { return "附件超过 20 MiB" }
        return "附件暂不可用"
    }
    static func summary(_ media: MessageMedia) -> String {
        var values: [String] = []
        if let seconds = media.duration, seconds > 0 {
            values.append(String(format: "%d:%02d", seconds / 60, seconds % 60))
        }
        if let size = media.size, size > 0 {
            values.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary))
        }
        return values.joined(separator: " · ")
    }
    static func decoded(_ data: Data, maxSide: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              ["public.jpeg", "public.png", "org.webmproject.webp", "public.heic"].contains(type)
        else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide, kCGImageSourceCreateThumbnailWithTransform: true]
        guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: bitmap)
    }
}

private struct MessageMediaView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.onOpenChatMedia) private var openInChat
    let message: Message
    let availableWidth: CGFloat?
    @State private var thumbnail: UIImage?
    @State private var thumbnailKey: String?
    @State private var thumbnailIdentity: ContentIdentity?
    @State private var placeholder = true
    @State private var focused: Message?
    @State private var selectedPollOptions: Set<Int> = []
    @State private var pollWorking = false
    @State private var pollError: String?
    @State private var closePollPrompt = false
    @State private var readingArticle = false
    private var chosenPollOptionIDs: [Int] {
        message.media?.poll_options?.filter { $0.is_chosen }.map { $0.id } ?? []
    }
    private var safeThumbnail: UIImage? {
        guard scenePhase == .active, store.phase == .ready, store.auth?.canChat == true,
              thumbnailIdentity != nil, message.media?.spoiler != true,
              message.media?.protected != true, thumbnailKey == message.mediaKey,
              thumbnailIdentity == store.auth?.contentIdentity else { return nil }
        return thumbnail
    }

    var body: some View {
        Group {
            if let media = message.media {
                VStack(alignment: .leading, spacing: 8) {
                    if media.kind == "link", media.has_text == true { RichMessageText(message: message) }
                    if media.kind == "photo" { photo(media) } else { card(media) }
                    if media.kind != "link", media.has_text == true {
                        RichMessageText(message: message)
                            .frame(width: media.kind == "photo" ? safeThumbnail.map(imageDisplaySize)?.width ?? 180 : nil,
                                   alignment: .leading)
                    }
                }
                .frame(maxWidth: media.kind == "photo" ? nil : 288,
                       alignment: .leading)
            }
        }
        .task(id: message.mediaKey) {
            let key = message.mediaKey, identity = store.auth?.contentIdentity
            thumbnailKey = key; thumbnailIdentity = identity
            thumbnail = scenePhase == .active ? MediaDisplay.mini(message, store: store, maxSide: 840) : nil
            placeholder = thumbnail == nil
            let image = await MediaDisplay.preview(message, store: store, maxSide: 840)
            guard !Task.isCancelled, key == message.mediaKey, identity == store.auth?.contentIdentity else { return }
            if let image = image { thumbnail = image }
            placeholder = false
        }
        .sheet(item: $focused) { MediaFocusViewer(message: $0, inChat: false) }
        .sheet(isPresented: $readingArticle) { InstantViewScreen(message: message) }
        .confirmationDialog("结束投票后将不能继续作答", isPresented: $closePollPrompt,
                            titleVisibility: .visible) {
            Button("结束投票", role: .destructive) { closePoll() }
            Button("取消", role: .cancel) {}
        }
        .onAppear { selectedPollOptions = Set(chosenPollOptionIDs) }
        .onChange(of: chosenPollOptionIDs) { selectedPollOptions = Set($0) }
        .onChange(of: message.id) { _ in selectedPollOptions = Set(chosenPollOptionIDs); pollError = nil }
        .onChange(of: store.auth?.contentIdentity) { _ in
            focused = nil; thumbnail = nil; thumbnailIdentity = nil
            selectedPollOptions = []; pollError = nil; closePollPrompt = false; readingArticle = false
        }
        .onChange(of: scenePhase) { if $0 == .background { focused = nil; thumbnail = nil; readingArticle = false } }
        .onDisappear { thumbnail = nil; thumbnailKey = nil; thumbnailIdentity = nil }
    }

    private func open() {
        guard message.media?.canOpen == true, scenePhase == .active, store.phase == .ready else { return }
        if let action = openInChat, store.chat?.id == message.chat_id,
           store.messages.contains(where: { $0.mediaKey == message.mediaKey }) {
            action(message)
        } else { focused = message }
    }

    @ViewBuilder private func photo(_ media: MessageMedia) -> some View {
        if media.file != nil || safeThumbnail != nil {
            Button { open() } label: {
                Group {
                    if let thumbnail = safeThumbnail {
                        let size = imageDisplaySize(thumbnail)
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                            .frame(width: size.width, height: size.height)
                    } else {
                        VStack(spacing: 8) {
                            if placeholder { ProgressView() }
                            else { Label(media.spoiler == true ? "点按显示图片" : "打开图片", systemImage: "photo") }
                            if !MediaDisplay.summary(media).isEmpty { Text(MediaDisplay.summary(media)).font(.caption) }
                        }.foregroundColor(ChatTheme.accent)
                            .frame(width: 180, height: 120)
                            .background(Color.primary.opacity(0.055))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.045), lineWidth: 0.5))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }.buttonStyle(.plain).disabled(!media.canOpen)
                .accessibilityLabel(media.canOpen ? "查看图片" : "图片预览")
        } else {
            Label(MediaDisplay.status(media), systemImage: "photo").font(.subheadline).foregroundColor(.secondary)
        }
    }

    private func imageDisplaySize(_ image: UIImage) -> CGSize {
        let width = max(1, image.size.width)
        let height = max(1, image.size.height)
        // The chat supplies its viewport width so split-window layouts remain within the row.
        // Other contexts use a conservative width until their own viewport is available.
        let hasAvatar = !message.outgoing && (Int64(message.sender?.id ?? "") ?? 0) > 0
        let reservedWidth: CGFloat = 48 + (hasAvatar ? 39 : 0) + 16
        let imageWidth = max(1, min(260, (availableWidth ?? 260) - reservedWidth))
        let scale = min(imageWidth / width, 310 / height)
        return CGSize(width: max(1, floor(width * scale)), height: max(1, floor(height * scale)))
    }

    private func card(_ media: MessageMedia) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let thumbnail = safeThumbnail {
                if media.isPlayback && media.file != nil {
                    Button { open() } label: {
                        Group {
                            if media.kind == "video_note" {
                                Image(uiImage: thumbnail).resizable().scaledToFill()
                                    .frame(width: 160, height: 160).clipShape(Circle())
                            } else {
                                Image(uiImage: thumbnail).resizable().scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: 170)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }.overlay(Image(systemName: "play.fill").foregroundColor(.white)
                            .padding(14).background(.black.opacity(0.58), in: Circle()))
                    }.buttonStyle(.plain).accessibilityLabel("播放")
                } else {
                    Image(uiImage: thumbnail).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: MediaDisplay.icon(media)).font(.body.weight(.medium)).foregroundColor(ChatTheme.accent)
                    .frame(width: 34, height: 34).background(ChatTheme.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.title).font(.subheadline.weight(.semibold)).lineLimit(3).textSelection(.enabled)
                    if let detail = media.detail, !detail.isEmpty {
                        Text(detail).font(.footnote).foregroundColor(.secondary).lineLimit(5).textSelection(.enabled)
                    }
                    if !MediaDisplay.summary(media).isEmpty {
                        Text(MediaDisplay.summary(media)).font(.caption).foregroundColor(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if media.kind == "poll", let choices = media.poll_options, !choices.isEmpty {
                pollChoices(media, choices)
            } else {
                ForEach(Array((media.options ?? []).enumerated()), id: \.offset) { _, option in
                    Text(option).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8).background(ChatTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            if let text = media.url, let url = URL(string: text), let domain = url.host,
               ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil {
                Link(destination: url) {
                    Label(media.kind == "location" ? "在地图中查看" : domain, systemImage: "arrow.up.right")
                        .lineLimit(1).frame(minHeight: 44)
                }.font(.subheadline.weight(.medium)).foregroundColor(ChatTheme.accent)
            }
            if media.kind == "link", (media.instant_view_version ?? 0) > 0,
               store.chat?.id == message.chat_id,
               store.messages.contains(where: { $0.id == message.id && $0.chat_id == message.chat_id }) {
                Button {
                    guard scenePhase == .active else { return }
                    readingArticle = true
                } label: {
                    Label("阅读文章", systemImage: "doc.text.magnifyingglass")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.buttonStyle(.plain).foregroundColor(ChatTheme.accent)
            }
            if media.file != nil && media.protected != true {
                Button { open() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: media.isPlayback ? "play.circle.fill" : "arrow.down.circle")
                        Text(media.isPlayback ? (media.spoiler == true ? "显示并播放" : "播放") : "下载并查看")
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundColor(ChatTheme.accent)
                }.buttonStyle(.plain)
            } else if ["audio", "voice", "video", "animation", "video_note", "document"].contains(media.kind) {
                Text(MediaDisplay.status(media)).font(.footnote).foregroundColor(.secondary)
            }
        }.padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
    }

    private var canVoteHere: Bool {
        scenePhase == .active && store.phase == .ready && store.auth?.canChat == true &&
            store.chat?.id == message.chat_id && store.messages.contains {
                $0.id == message.id && $0.media?.kind == "poll"
            }
    }

    @ViewBuilder private func pollChoices(_ media: MessageMedia, _ choices: [PollOption]) -> some View {
        ForEach(choices) { choice in
            Button {
                if media.poll_multiple == true {
                    if selectedPollOptions.contains(choice.id) { selectedPollOptions.remove(choice.id) }
                    else { selectedPollOptions.insert(choice.id) }
                } else {
                    selectedPollOptions = [choice.id]
                    submitVote([choice.id])
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: selectedPollOptions.contains(choice.id)
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(ChatTheme.accent)
                    Text(choice.text).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if let percent = choice.percentage {
                        Text("\(percent)%").foregroundColor(.secondary).monospacedDigit()
                    }
                }
                .font(.footnote)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 8)
                .background(ChatTheme.accent.opacity(choice.is_chosen ? 0.17 : 0.08),
                            in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(media.poll_closed == true || !canVoteHere || pollWorking)
            .accessibilityLabel("投票：\(choice.text)")
        }
        if media.poll_multiple == true && media.poll_closed != true && canVoteHere {
            Button("提交投票") { submitVote(selectedPollOptions.sorted()) }
                .disabled(selectedPollOptions.isEmpty || pollWorking)
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
        if media.poll_quiz != true && media.poll_closed != true &&
            !chosenPollOptionIDs.isEmpty && canVoteHere {
            Button("撤销投票") { submitVote([]) }
                .disabled(pollWorking)
                .font(.footnote)
                .frame(minHeight: 44)
        }
        if message.outgoing && media.poll_closed != true && canVoteHere {
            Button("结束投票") { closePollPrompt = true }
                .disabled(pollWorking).font(.footnote).foregroundColor(.red)
                .frame(minHeight: 44)
        }
        if let pollError {
            Text(pollError).font(.caption).foregroundColor(.red).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func submitVote(_ options: [Int]) {
        guard canVoteHere, !pollWorking, message.media?.poll_closed != true else { return }
        pollWorking = true; pollError = nil
        let identity = store.auth?.contentIdentity
        Task { @MainActor in
            defer { pollWorking = false }
            do {
                _ = try await store.messageAction("vote", chatID: message.chat_id, messageID: message.id,
                                                  options: ["option_ids": options])
                guard identity == store.auth?.contentIdentity else { return }
                await store.refreshCurrentChat()
            } catch {
                guard identity == store.auth?.contentIdentity else { return }
                pollError = error.localizedDescription
                await store.refreshCurrentChat()
            }
        }
    }
    private func closePoll() {
        guard canVoteHere, message.outgoing, !pollWorking,
              message.media?.poll_closed != true else { return }
        pollWorking = true; pollError = nil
        let identity = store.auth?.contentIdentity
        Task { @MainActor in
            defer { pollWorking = false }
            do {
                _ = try await store.messageAction("close_poll", chatID: message.chat_id,
                                                  messageID: message.id)
                guard identity == store.auth?.contentIdentity else { return }
                await store.refreshCurrentChat()
            } catch {
                guard identity == store.auth?.contentIdentity else { return }
                pollError = error.localizedDescription
                await store.refreshCurrentChat()
            }
        }
    }
}

private struct InstantViewScreen: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let message: Message
    @State private var article: InstantViewReply?
    @State private var loading = false
    @State private var notice: String?

    var body: some View {
        AppNavigation {
            ScrollView {
                if let article {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if !article.title.isEmpty {
                            Text(article.title).font(.title.bold())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in
                            blockView(block)
                        }
                        if article.truncated || !article.is_full {
                            Text("Telegram 只提供了部分可阅读内容。")
                                .font(.footnote).foregroundColor(.secondary)
                        }
                    }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
                } else if loading {
                    ProgressView("正在读取文章…").padding(30)
                } else {
                    VStack(spacing: 12) {
                        Text(notice ?? "文章暂时不可用").multilineTextAlignment(.center)
                        Button("重试") { Task { await load() } }
                    }.padding(30)
                }
            }
            .background(ChatTheme.canvas.ignoresSafeArea())
            .navigationTitle("阅读文章").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") { dismiss() }
            }}
        }
        .task { await load() }
        .onChange(of: scenePhase) { if $0 == .background { article = nil; dismiss() } }
        .onChange(of: store.auth?.contentIdentity) { _ in article = nil; dismiss() }
    }
    @ViewBuilder private func blockView(_ block: InstantViewBlock) -> some View {
        switch block.kind {
        case "title": Text(block.text).font(.title.bold()).textSelection(.enabled)
        case "subtitle": Text(block.text).font(.title3).foregroundColor(.secondary).textSelection(.enabled)
        case "header": Text(block.text).font(.title2.bold()).textSelection(.enabled)
        case "subheader": Text(block.text).font(.headline).textSelection(.enabled)
        case "kicker": Text(block.text).font(.caption.weight(.semibold)).foregroundColor(ChatTheme.accent).textSelection(.enabled)
        case "code": Text(block.text).font(.system(.body, design: .monospaced))
                .textSelection(.enabled).padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ChatTheme.surface, in: RoundedRectangle(cornerRadius: 10))
        case "quote": HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(ChatTheme.accent).frame(width: 3)
                Text(block.text).font(.body).italic().textSelection(.enabled)
            }.fixedSize(horizontal: false, vertical: true)
        case "footer": Text(block.text).font(.footnote).foregroundColor(.secondary).textSelection(.enabled)
        default: Text(block.text).font(.body).textSelection(.enabled)
        }
    }
    private func load() async {
        guard !loading, scenePhase == .active else { return }
        let identity = store.auth?.contentIdentity
        loading = true; notice = nil
        defer { loading = false }
        do {
            let result = try await store.instantView(chatID: message.chat_id, messageID: message.id)
            guard scenePhase == .active, identity == store.auth?.contentIdentity else { return }
            article = result
        } catch {
            guard scenePhase == .active, identity == store.auth?.contentIdentity else { return }
            notice = error.localizedDescription
        }
    }
}

// Recompute this index from the server's current, authoritative chat window.
// No second history store, file identifiers or cross-chat cache on the phone.
private struct ChatMediaBrowser: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let chatID: String
    @State private var section = MediaSection.visual
    @State private var focused: Message?
    @State private var loadingPage = false

    private enum MediaSection: String, CaseIterable {
        case visual = "照片与视频", audio = "音频", documents = "文件", links = "链接"
        var symbol: String {
            switch self {
            case .visual: return "photo.on.rectangle.angled"
            case .audio: return "waveform"
            case .documents: return "doc"
            case .links: return "link"
            }
        }
        func accepts(_ message: Message) -> Bool {
            let kind = message.media?.kind ?? ""
            switch self {
            case .visual: return kind == "photo" || kind == "video" || kind == "animation" || kind == "video_note"
            case .audio: return kind == "voice" || kind == "audio"
            case .documents: return kind == "document"
            case .links:
                return kind == "link" || message.entities?.contains(where: { $0.type == "url" || $0.type == "text_url" }) == true ||
                    message.text.range(of: #"(?i)(?:https?://|tg://|(?:t\.me|telegram\.me)/)\S+"#, options: .regularExpression) != nil
            }
        }
    }
    private var rows: [Message] {
        guard store.chat?.id == chatID, store.phase == .ready else { return [] }
        return store.messages.reversed().filter { $0.chat_id == chatID && section.accepts($0) }
    }

    var body: some View {
        AppNavigation {
            VStack(spacing: 0) {
                Picker("媒体类型", selection: $section) {
                    ForEach(MediaSection.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).padding(.horizontal, 14).padding(.bottom, 12)
                ScrollView {
                    let items = rows
                    if items.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: section.symbol).font(.system(size: 38)).foregroundColor(ChatTheme.accent)
                            Text("当前记录中暂无\(section.rawValue)").font(.headline)
                        }.frame(maxWidth: .infinity).padding(.vertical, 56)
                    } else if section == .visual {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 3)], spacing: 3) {
                            ForEach(items) { message in
                                Button { focused = message } label: { ChatMediaTile(message: message) }
                                    .buttonStyle(.plain).disabled(message.media?.canOpen != true)
                            }
                        }.padding(.horizontal, 3)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { message in
                                if section == .links {
                                    linkRow(message)
                                } else if let media = message.media {
                                    Button { focused = message } label: { row(message, media) }
                                        .buttonStyle(.plain).disabled(!media.canOpen)
                                }
                                Divider().padding(.leading, 16)
                            }
                        }.background(ChatTheme.surface)
                    }
                    more
                }.id(section)
            }
            .background(ChatTheme.canvas)
            .navigationTitle("共享媒体").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
        }
        .tint(ChatTheme.accent)
        .telegramLinks { dismiss() }
        .sheet(item: $focused) { MediaFocusViewer(message: $0, inChat: true) }
        .onChange(of: store.auth?.contentIdentity) { _ in close() }
        .onChange(of: store.chat?.id) { if $0 != chatID { close() } }
        .onChange(of: scenePhase) { if $0 == .background { close() } }
    }

    private func close() { focused = nil; dismiss() }

    private var more: some View {
        VStack(spacing: 6) {
            if let error = store.errorMessage { Text(error).font(.footnote).foregroundColor(.secondary) }
            if store.hasMore || loadingPage {
                Button {
                    loadingPage = true
                    Task { @MainActor in
                        defer { loadingPage = false }
                        guard store.chat?.id == chatID, scenePhase == .active else { return }
                        await store.loadMore()
                    }
                } label: {
                    HStack {
                        if loadingPage { ProgressView() } else { Image(systemName: "clock.arrow.circlepath") }
                        Text(loadingPage ? "正在加载…" : "加载更早的消息")
                    }.frame(minHeight: 44)
                }.disabled(loadingPage || store.loadingMessages)
            }
            Text("按当前会话已加载的消息筛选，最多 200 条。")
                .font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
        }.padding(16)
    }

    private func timestamp(_ message: Message) -> String {
        Date(timeIntervalSince1970: message.date).formatted(date: .abbreviated, time: .shortened)
    }
    private func row(_ message: Message, _ media: MessageMedia) -> some View {
        HStack(spacing: 12) {
            Image(systemName: MediaDisplay.icon(media)).font(.title3).foregroundColor(ChatTheme.accent)
                .frame(width: 44, height: 44).background(ChatTheme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(media.title).font(.body.weight(.medium)).lineLimit(2)
                if media.canOpen {
                    if !MediaDisplay.summary(media).isEmpty { Text(MediaDisplay.summary(media)).font(.subheadline).foregroundColor(.secondary) }
                } else { Text(MediaDisplay.status(media)).font(.footnote).foregroundColor(.secondary) }
                Text(timestamp(message)).font(.caption).foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            if media.canOpen {
                Image(systemName: media.isPlayback ? "play.circle" : "arrow.down.circle")
                    .font(.title2).foregroundColor(ChatTheme.accent)
            }
        }.padding(.vertical, 12).padding(.horizontal, 16).contentShape(Rectangle())
    }
    private func linkRow(_ message: Message) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let media = message.media, media.kind == "link",
               let target = media.url, let url = URL(string: target), url.host != nil,
               ["http","https"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil {
                Link(destination: url) {
                    Label(media.title, systemImage: "link").font(.headline).lineLimit(2)
                }
            }
            RichMessageText(message: message)
            Text(timestamp(message)).font(.caption).foregroundColor(.secondary)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ChatMediaTile: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    let message: Message
    @State private var thumbnail: UIImage?
    @State private var thumbnailKey: String?
    @State private var thumbnailIdentity: ContentIdentity?
    private var safeThumbnail: UIImage? {
        guard scenePhase == .active, store.phase == .ready, store.auth?.canChat == true,
              thumbnailIdentity != nil, message.media?.spoiler != true,
              message.media?.protected != true, thumbnailKey == message.mediaKey,
              thumbnailIdentity == store.auth?.contentIdentity else { return nil }
        return thumbnail
    }
    var body: some View {
        Color(.secondarySystemFill).aspectRatio(1, contentMode: .fit)
            .overlay(GeometryReader { proxy in
                ZStack {
                    if let image = safeThumbnail {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    } else if let media = message.media {
                        Image(systemName: media.spoiler == true ? "eye.slash" : MediaDisplay.icon(media))
                            .font(.title2).foregroundColor(.secondary)
                    }
                    if let media = message.media {
                        VStack {
                            Spacer()
                            HStack {
                                if !media.canOpen {
                                    Image(systemName: media.protected == true ? "lock.fill" : "exclamationmark.circle")
                                } else if media.isVideo {
                                    Image(systemName: "play.fill")
                                    if let seconds = media.duration { Text(MediaDisplay.duration(seconds)).monospacedDigit() }
                                }
                                Spacer()
                            }.font(.caption.weight(.medium)).padding(7).foregroundColor(.white)
                                .background(LinearGradient(colors: [.clear, Color.black.opacity(media.isVideo || !media.canOpen ? 0.7 : 0)],
                                                           startPoint: .top, endPoint: .bottom))
                        }
                    }
                }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
            })
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((message.media?.title ?? "媒体") + " " + Date(timeIntervalSince1970: message.date).formatted())
            .task(id: message.mediaKey) {
                let key = message.mediaKey, identity = store.auth?.contentIdentity
                thumbnailKey = key; thumbnailIdentity = identity
                thumbnail = MediaDisplay.mini(message, store: store, maxSide: 360)
                let result = await MediaDisplay.preview(message, store: store, maxSide: 360)
                if !Task.isCancelled, key == message.mediaKey, identity == store.auth?.contentIdentity,
                   let result = result { thumbnail = result }
            }
            .onChange(of: store.auth?.contentIdentity) { _ in thumbnail = nil; thumbnailIdentity = nil }
            .onDisappear { thumbnail = nil; thumbnailKey = nil; thumbnailIdentity = nil }
    }
}

private struct MediaFocusViewer: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private let initial: Message
    private let inChat: Bool
    @State private var selectedID: String
    @State private var retry = 0
    @State private var generation = UUID()
    @State private var loaded: MediaPresentation?
    @State private var failure: String?
    @State private var exporting: MediaPresentation?
    @State private var exportError = false

    init(message: Message, inChat: Bool) {
        initial = message
        self.inChat = inChat
        _selectedID = State(initialValue: message.id)
    }

    private var pages: [Message] {
        guard store.phase == .ready, store.auth?.canChat == true else { return [] }
        if !inChat { return [initial] }
        guard store.chat?.id == initial.chat_id else { return [] }
        return store.messages.filter { item in
            guard item.chat_id == initial.chat_id, let media = item.media, media.canOpen else { return false }
            if item.id == initial.id { return item.mediaKey == initial.mediaKey }
            // A swipe is not consent to reveal a different spoiler or play a video.
            return initial.media?.kind == "photo" && media.kind == "photo" && media.spoiler != true
        }
    }
    private var active: Message? { pages.first(where: { $0.id == selectedID }) }
    private var requestKey: String { (active?.mediaKey ?? "") + "/" + String(retry) }

    var body: some View {
        AppNavigation {
            Group {
                if let item = active, let media = item.media {
                    if media.kind == "photo" { photos }
                    else { detail(item) }
                } else {
                    Text("此附件已不可用。").foregroundColor(.secondary)
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if let selection = loaded, selection.key == active?.mediaKey {
                        Button { save(selection) } label: { Label("保存到文件", systemImage: "square.and.arrow.down") }
                    }
                }
            }
        }
        .task(id: requestKey) { await load() }
        .sheet(item: $exporting, onDismiss: { exporting = nil }) { selected in
            if let url = selected.local { MediaExporter(url: url) }
        }
        .alert("暂时无法导出此附件", isPresented: $exportError) { Button("知道了", role: .cancel) {} }
        .onChange(of: store.auth?.contentIdentity) { _ in close() }
        .onChange(of: scenePhase) { if $0 == .background { close() } }
        .onChange(of: active?.mediaKey) { if $0 == nil { close() } }
        .onDisappear { if exporting == nil { reset() } }
    }

    private var title: String {
        guard let item = active, let media = item.media else { return "附件" }
        if media.kind == "photo" {
            let position = (pages.firstIndex(where: { $0.id == item.id }) ?? 0) + 1
            return pages.count > 1 ? "\(position) / \(pages.count)" : "图片"
        }
        return media.title
    }

    private var photos: some View {
        TabView(selection: $selectedID) {
            ForEach(pages) { item in
                ZStack {
                    Color.black
                    if selectedID == item.id {
                        if let value = loaded, value.key == item.mediaKey, let image = value.image {
                            ZoomedPhoto(image: image).id(item.mediaKey)
                        } else { pending.environment(\.colorScheme, .dark) }
                    }
                }.tag(item.id)
            }
        }.tabViewStyle(.page(indexDisplayMode: .never)).background(Color.black)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let item = active {
                    VStack(spacing: 6) {
                        if item.media?.file == nil {
                            Text("仅提供预览图").font(.footnote).foregroundColor(.secondary)
                        }
                        if item.media?.has_text == true {
                            Text(item.text).font(.subheadline).lineLimit(3).textSelection(.enabled)
                        }
                        HStack {
                            if pages.count > 1 {
                                Button { advance(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                                    .accessibilityLabel("上一张").disabled(item.id == pages.first?.id)
                            }
                            Spacer()
                            Text(Date(timeIntervalSince1970: item.date).formatted(date: .abbreviated, time: .shortened))
                                .font(.footnote).foregroundColor(.secondary)
                            Spacer()
                            if pages.count > 1 {
                                Button { advance(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                                    .accessibilityLabel("下一张").disabled(item.id == pages.last?.id)
                            }
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 8).background(.regularMaterial)
                }
            }
    }
    private func advance(_ distance: Int) {
        let list = pages
        guard let index = list.firstIndex(where: { $0.id == selectedID }),
              list.indices.contains(index + distance) else { return }
        selectedID = list[index + distance].id
    }

    @ViewBuilder private func detail(_ item: Message) -> some View {
        if let value = loaded, value.key == item.mediaKey, let file = value.local, let media = item.media {
            if media.isPlayback, let playable = value.playback {
                MediaPlayback(url: playable, media: media, caption: media.has_text == true ? item.text : nil)
                    .id(value.id)
            } else if !media.isPlayback, MediaPresentation.previewable(file) {
                LocalMediaPreview(url: file).id(value.id)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "doc").font(.largeTitle).foregroundColor(ChatTheme.accent)
                    Text(file.lastPathComponent).font(.headline)
                    Text("当前系统不支持预览此格式，可保存到“文件”。").font(.subheadline).foregroundColor(.secondary)
                    Button("保存到文件") { save(value) }.frame(minHeight: 44)
                }.multilineTextAlignment(.center).padding(24)
            }
        } else { pending }
    }

    private var pending: some View {
        VStack(spacing: 14) {
            if let error = failure {
                Image(systemName: "exclamationmark.circle").font(.largeTitle).foregroundColor(.secondary)
                Text(error).multilineTextAlignment(.center)
                Button("重新下载") { retry += 1 }.frame(minHeight: 44)
            } else {
                ProgressView()
                Text("正在加载…").font(.subheadline).foregroundColor(.secondary)
                Button("取消") { close() }.frame(minHeight: 44)
            }
        }.padding()
    }

    @MainActor private func load() async {
        reset()
        guard let current = active, let media = current.media, media.canOpen,
              let identity = store.auth?.contentIdentity, scenePhase != .background else { return }
        let token = generation
        do {
            let kind = media.file == nil ? "preview" : "file"
            let data = try await MediaDisplay.bytes(current, kind, store)
            guard !Task.isCancelled, token == generation, active?.mediaKey == current.mediaKey,
                  identity == store.auth?.contentIdentity, scenePhase != .background else { return }
            let remuxed: Data?
            if media.isPlayback, data.starts(with: "OggS".utf8) {
                remuxed = await OpusVoice.caf(data)
            } else { remuxed = nil }
            guard !Task.isCancelled, token == generation, active?.mediaKey == current.mediaKey,
                  identity == store.auth?.contentIdentity, scenePhase != .background else { return }
            loaded = try MediaPresentation(data: data, media: media, key: current.mediaKey, remuxed: remuxed)
        } catch {
            guard !Task.isCancelled, token == generation else { return }
            failure = (error as? APIError)?.message ?? "无法打开此附件，请稍后重试。"
        }
    }
    private func save(_ item: MediaPresentation) {
        guard scenePhase == .active, store.phase == .ready, item.key == active?.mediaKey else { return }
        do { try item.prepareExport(); exporting = item } catch { exportError = true }
    }
    private func reset() {
        generation = UUID()
        exporting = nil
        loaded?.clear()
        loaded = nil
        failure = nil
    }
    private func close() { reset(); dismiss() }
}

private struct ZoomedPhoto: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> PhotoPanView { PhotoPanView(photo: image) }
    func updateUIView(_ view: PhotoPanView, context: Context) {}
}

private final class PhotoPanView: UIScrollView, UIScrollViewDelegate {
    private let picture: UIImageView
    private var lastSize: CGSize = .zero
    init(photo: UIImage) {
        picture = UIImageView(image: photo)
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .black
        contentInsetAdjustmentBehavior = .never
        minimumZoomScale = 1
        maximumZoomScale = 5
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        bounces = false
        picture.contentMode = .scaleAspectFit
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = "照片"
        addSubview(picture)
        let gesture = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        gesture.numberOfTapsRequired = 2
        addGestureRecognizer(gesture)
    }
    required init?(coder: NSCoder) { return nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize, bounds.width > 0, bounds.height > 0,
              let size = picture.image?.size, size.width > 0, size.height > 0 else { return }
        lastSize = bounds.size
        setZoomScale(1, animated: false)
        let ratio = min(bounds.width / size.width, bounds.height / size.height)
        picture.frame = CGRect(x: 0, y: 0, width: size.width * ratio, height: size.height * ratio)
        contentSize = picture.bounds.size
        recenter()
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { recenter() }
    private func recenter() {
        let dx = max(0, (bounds.width - picture.frame.width) / 2)
        let dy = max(0, (bounds.height - picture.frame.height) / 2)
        contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
    }
    @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScale > 1.01 { setZoomScale(1, animated: true); return }
        let location = gesture.location(in: picture)
        let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: location.x - size.width/2, y: location.y - size.height/2,
                        width: size.width, height: size.height), animated: true)
    }
}

// Original image bytes stay in memory until an explicit export. A document
// or playback copy lives only inside its own protected temporary directory.
private final class MediaPresentation: Identifiable {
    let id = UUID()
    let key: String
    let image: UIImage?
    private let original: Data?
    private let name: String
    private var directory: URL?
    private(set) var local: URL?
    private(set) var playback: URL?

    init(data: Data, media: MessageMedia, key: String, remuxed: Data?) throws {
        self.key = key
        name = Self.filename(data, media: media)
        if media.kind == "photo" {
            guard let bitmap = MediaDisplay.decoded(data, maxSide: 3072) else {
                throw APIError(status: 0, message: "无法显示此图片，请重试。")
            }
            image = bitmap
            original = data
        } else {
            image = nil
            original = nil
            do {
                local = try write(data, filename: name)
                if let playable = remuxed {
                    playback = try write(playable, filename: UUID().uuidString + ".caf")
                } else if media.isPlayback {
                    let ext = local?.pathExtension.lowercased() ?? ""
                    if !["mp4","m4v","mov","mp3","m4a","aac","wav","flac","caf","ogg","opus","aif","aiff"].contains(ext) ||
                        String(decoding: data.prefix(64), as: UTF8.self).uppercased().contains("#EXTM3U") {
                        playback = nil
                    } else { playback = local }
                }
            } catch { clear(); throw error }
        }
    }

    private static func filename(_ data: Data, media: MessageMedia) -> String {
        if media.kind == "photo" {
            if data.starts(with: [0x89, 0x50, 0x4e, 0x47]) { return "照片.png" }
            if data.starts(with: "RIFF".utf8) { return "照片.webp" }
            if data.dropFirst(4).starts(with: "ftyp".utf8) { return "照片.heic" }
            return "照片.jpg"
        }
        let ftyp = data.dropFirst(4).starts(with: "ftyp".utf8)
        if media.kind == "voice" {
            if ftyp { return "语音.m4a" }
            if data.starts(with: "OggS".utf8) { return "语音.ogg" }
            if data.starts(with: "caff".utf8) { return "语音.caf" }
            if data.starts(with: "RIFF".utf8) { return "语音.wav" }
            if data.starts(with: "ID3".utf8) { return "语音.mp3" }
            return "语音.aac"
        }
        let defaults = ["audio": ftyp ? "音频.m4a" : "音频.mp3", "video":"视频.mp4",
                        "animation":"动画.mp4", "video_note":"视频留言.mp4"]
        let original = (media.filename ?? "").precomposedStringWithCanonicalMapping
        let clean = original.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet(charactersIn: "/\\:").contains($0)
        }
        var name = String(String.UnicodeScalarView(clean)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.isEmpty { name = defaults[media.kind] ?? "文件.bin" }
        if name.utf8.count > 180 {
            let suffix = (name as NSString).pathExtension
            name = suffix.utf8.count <= 12 && !suffix.isEmpty ? "文件." + suffix : "文件.bin"
        }
        return name
    }
    private func write(_ data: Data, filename: String) throws -> URL {
        if directory == nil {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BridgeMedia-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                   attributes: [.protectionKey: FileProtectionType.complete])
            directory = dir
        }
        guard let dir = directory else { throw CocoaError(.fileNoSuchFile) }
        let url = dir.appendingPathComponent(filename)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
    @MainActor static func previewable(_ url: URL) -> Bool {
        let known = ["pdf", "txt", "rtf", "jpg", "jpeg", "png", "webp", "heic", "gif",
                     "mp4", "mov", "m4v", "mp3", "wav", "m4a", "aac", "caf", "ogg", "opus", "doc", "docx",
                     "xls", "xlsx", "csv", "ppt", "pptx", "pages", "numbers", "key"]
        return known.contains(url.pathExtension.lowercased()) && QLPreviewController.canPreview(url as NSURL)
    }
    func prepareExport() throws {
        if local == nil, let data = original { local = try write(data, filename: name) }
    }
    func clear() {
        if let url = directory { try? FileManager.default.removeItem(at: url) }
        directory = nil; local = nil; playback = nil
    }
    deinit { clear() }
}

private struct MediaVideoDisplay: UIViewRepresentable {
    let player: AVPlayer
    final class Screen: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Screen {
        let view = Screen()
        view.backgroundColor = .black
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: Screen, context: Context) { (view.layer as? AVPlayerLayer)?.player = player }
    static func dismantleUIView(_ view: Screen, coordinator: ()) { (view.layer as? AVPlayerLayer)?.player = nil }
}

private struct MediaPlayback: View {
    let url: URL
    let media: MessageMedia
    let caption: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var player = AVPlayer()
    @State private var progress = 0.0
    @State private var duration = 0.0
    @State private var speed: Float = 1
    @State private var playing = false
    @State private var seeking = false
    @State private var ready = false
    @State private var failed = false
    @State private var resumeAfterSeek = false
    @State private var activated = false
    @State private var started = Date()
    private let pulse = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            if failed {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle").font(.largeTitle)
                    Text("此文件无法播放，可用右上角按钮导出。").multilineTextAlignment(.center)
                }.foregroundColor(.secondary).padding()
                Spacer()
            } else {
                if media.isVideo {
                    if media.kind == "video_note" {
                        GeometryReader { geometry in
                            let side = max(100, min(400, min(geometry.size.width - 24,
                                                          geometry.size.height - 24)))
                            MediaVideoDisplay(player: player)
                                .frame(width: side, height: side)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Circle()).onTapGesture { togglePlayback() }
                        }
                    } else {
                        MediaVideoDisplay(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                            .onTapGesture { togglePlayback() }
                    }
                } else {
                    Spacer()
                    if verticalSizeClass != .compact {
                        Image(systemName: media.kind == "voice" ? "waveform" : "music.note")
                            .font(.system(size: 56, weight: .medium)).foregroundColor(ChatTheme.accent)
                            .frame(width: 138, height: 138).background(ChatTheme.accent.opacity(0.1), in: Circle())
                            .padding(.bottom, 20).accessibilityHidden(true)
                    }
                    Text(media.title).font(.title3.bold()).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal)
                    if let artist = media.detail, !artist.isEmpty {
                        Text(artist).foregroundColor(.secondary).lineLimit(1).padding(.top, 4)
                    }
                    Spacer()
                }
                if let label = caption, !label.isEmpty, verticalSizeClass != .compact {
                    Text(label).font(.subheadline).lineLimit(3).padding()
                }
                if ready { transport }
                else { ProgressView("正在准备播放…").padding(32) }
            }
        }
        .onAppear { start() }
        .onReceive(pulse) { _ in updateTime() }
        .onChange(of: scenePhase) { phase in
            if phase == .background { stop() }
            else if phase != .active { player.pause(); playing = false; resumeAfterSeek = false }
            else if player.currentItem == nil && !failed { start() }
        }
        .onDisappear { stop() }
    }
    private var transport: some View {
        VStack(spacing: 5) {
            Slider(value: $progress, in: 0...max(duration, 0.001), onEditingChanged: { active in
                if active {
                    seeking = true; resumeAfterSeek = player.rate > 0; player.pause()
                } else {
                    seek(progress)
                    seeking = false
                    if resumeAfterSeek { play() }
                }
            }).accessibilityLabel("播放进度").accessibilityValue(MediaDisplay.duration(Int(progress)))
            HStack {
                Text(MediaDisplay.duration(Int(progress)))
                Spacer()
                Text(MediaDisplay.duration(Int(duration)))
            }.font(.caption.monospacedDigit()).foregroundColor(.secondary)
            HStack(spacing: 5) {
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                Spacer(minLength: 0)
                Button { seek(progress - 10) } label: { Image(systemName: "gobackward.10").frame(width: 44, height: 44) }
                    .accessibilityLabel("后退十秒")
                Button { togglePlayback() } label: {
                    Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 54))
                }.accessibilityLabel(playing ? "暂停" : "播放")
                Button { seek(progress + 10) } label: { Image(systemName: "goforward.10").frame(width: 44, height: 44) }
                    .accessibilityLabel("前进十秒")
                Spacer(minLength: 0)
                Menu {
                    ForEach([Float(0.5), 1, 1.25, 1.5, 2], id: \.self) { rate in
                        Button {
                            speed = rate
                            if player.rate > 0 { player.rate = speed }
                        } label: {
                            if rate == speed { Label(speedName(rate), systemImage: "checkmark") }
                            else { Text(speedName(rate)) }
                        }
                    }
                } label: {
                    Text(speedName(speed)).font(.subheadline.bold().monospacedDigit()).frame(minWidth: 44, minHeight: 44)
                }.accessibilityLabel("播放速度").accessibilityValue(speedName(speed))
            }.font(.title2)
        }.padding(.horizontal, 12).padding(.vertical, 10).background(.regularMaterial).tint(ChatTheme.accent)
    }
    private func speedName(_ value: Float) -> String { String(format: "%g×", Double(value)) }
    private func start() {
        guard scenePhase == .active, player.currentItem == nil else { return }
        started = Date()
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        player.allowsExternalPlayback = false
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .pause
        play()
    }
    private func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        ready = false; playing = false; seeking = false; resumeAfterSeek = false
        if activated {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            activated = false
        }
    }
    private func updateTime() {
        guard let item = player.currentItem else { return }
        if item.status == .failed || player.status == .failed || (!ready && Date().timeIntervalSince(started) > 15) {
            failed = true; stop(); return
        }
        guard item.status == .readyToPlay else { return }
        let length = item.duration.seconds
        guard length.isFinite, length > 0, length < 86400 * 365 else { return }
        duration = length; ready = true
        if !seeking {
            let time = player.currentTime().seconds
            if time.isFinite { progress = min(length, max(0, time)) }
            playing = player.rate > 0
        }
    }
    private func seek(_ seconds: Double) {
        progress = max(0, min(seconds, duration))
        player.seek(to: CMTime(seconds: progress, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    private func play() {
        guard scenePhase == .active else { return }
        if !activated {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setCategory(.playback, mode: .default)
            try? audio.setActive(true)
            activated = true
        }
        player.playImmediately(atRate: speed)
        playing = true
    }
    private func togglePlayback() {
        guard ready else { return }
        if player.rate > 0 { player.pause(); playing = false }
        else {
            if progress >= duration - 0.08 { seek(0) }
            play()
        }
    }
}

// Telegram also delivers voice as Ogg Opus. Keep the original bytes for
// export. Rewrap mono/stereo packets for the system's CAF Opus decoder
// without transcoding, following RFC 7845 and Core Audio's packet table.
private enum OpusVoice {
    private static let crcTable: [UInt32] = (0..<256).map { n in
        var value = UInt32(n) << 24
        for _ in 0..<8 {
            let top = value & 0x80000000
            value = value << 1
            if top != 0 { value ^= 0x04c11db7 }
        }
        return value
    }
    private static func frames(_ packet: [UInt8]) -> Int {
        guard let toc = packet.first else { return 0 }
        let mode = Int(toc >> 3)
        let size: Int
        if mode < 12 { size = [480, 960, 1920, 2880][mode & 3] }
        else if mode < 16 { size = [480, 960][mode & 1] }
        else { size = [120, 240, 480, 960][mode & 3] }
        let count: Int
        switch toc & 3 {
        case 0: count = 1
        case 3: count = packet.count > 1 ? Int(packet[1] & 63) : 0
        default: count = 2
        }
        return count * size
    }

    static func caf(_ source: Data) async -> Data? {
        guard (47...20 * 1024 * 1024).contains(source.count) else { return nil }
        let input = Array(source)
        func read32(_ offset: Int) -> UInt32 {
            var value: UInt32 = 0
            for index in 0..<4 { value |= UInt32(input[offset + index]) << (index * 8) }
            return value
        }
        var page = 0, sequence: UInt32 = 0, serial: UInt32 = 0, packetNumber = 0
        var channels = 0, preSkip = 0, total = 0
        var last: UInt64?
        var packet = [UInt8]()
        var table: [(size: Int, frames: Int)] = []
        var payload = Data()
        while page < input.count {
            guard !Task.isCancelled, last == nil, input.count - page >= 27,
                  input[page..<(page+4)].elementsEqual("OggS".utf8), input[page+4] == 0 else { return nil }
            let flags = input[page+5]
            guard flags & 0xf8 == 0, (flags & 1 != 0) == !packet.isEmpty,
                  (flags & 2 != 0) == (page == 0), read32(page+18) == sequence else { return nil }
            if page == 0 { serial = read32(page+14) }
            guard read32(page+14) == serial else { return nil }
            sequence &+= 1
            let headerEnd = page + 27 + Int(input[page+26])
            guard headerEnd <= input.count else { return nil }
            let segments = input[(page+27)..<headerEnd]
            let end = headerEnd + segments.reduce(0) { $0 + Int($1) }
            guard end <= input.count else { return nil }
            var checksum: UInt32 = 0
            for index in page..<end {
                let byte = (index >= page + 22 && index < page + 26) ? 0 : input[index]
                checksum = (checksum << 8) ^ crcTable[Int(checksum >> 24) ^ Int(byte)]
            }
            guard checksum == read32(page+22) else { return nil }
            var position = headerEnd
            for segment in segments {
                let next = position + Int(segment)
                guard packet.count + Int(segment) <= (packetNumber == 1 ? 262144 : 65535) else { return nil }
                packet.append(contentsOf: input[position..<next])
                position = next
                if segment == 255 { continue }
                if packetNumber == 0 {
                    guard packet.count == 19, packet.starts(with: "OpusHead".utf8), packet[8] == 1,
                          (1...2).contains(packet[9]), packet[18] == 0 else { return nil }
                    channels = Int(packet[9])
                    preSkip = Int(packet[10]) | (Int(packet[11]) << 8)
                } else if packetNumber == 1 {
                    guard packet.starts(with: "OpusTags".utf8) else { return nil }
                } else {
                    let samples = frames(packet)
                    guard (120...5760).contains(samples), table.count < 750000 else { return nil }
                    total += samples
                    table.append((packet.count, samples))
                    payload.append(contentsOf: packet)
                }
                packet.removeAll(keepingCapacity: true)
                packetNumber += 1
            }
            if flags & 4 != 0 { last = UInt64(read32(page+6)) | (UInt64(read32(page+10)) << 32) }
            page = end
        }
        guard let end = last, end <= UInt64(total), end > UInt64(preSkip),
              packet.isEmpty, let first = table.first, total - Int(end) <= Int(Int32.max) else { return nil }
        let fixed = table.allSatisfy { $0.frames == first.frames } ? first.frames : 0
        var output = Data()
        func tag(_ value: String) { output.append(contentsOf: value.utf8) }
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.bigEndian) { output.append(contentsOf: $0) }
        }
        var lengths = Data()
        func variable(_ value: Int) {
            // Packet sizes are bounded above by 65535 and durations by 5760.
            if value >= 16384 { lengths.append(UInt8((value >> 14) | 128)) }
            if value >= 128 { lengths.append(UInt8(((value >> 7) & 127) | 128)) }
            lengths.append(UInt8(value & 127))
        }
        for record in table {
            variable(record.size)
            if fixed == 0 { variable(record.frames) }
        }
        guard !Task.isCancelled else { return nil }
        tag("caff"); put(UInt16(1)); put(UInt16(0))
        tag("desc"); put(UInt64(32)); put(Double(48000).bitPattern); tag("opus")
        put(UInt32(0)); put(UInt32(0)); put(UInt32(fixed)); put(UInt32(channels)); put(UInt32(0))
        tag("kuki"); put(UInt64(28))
        for word in [2048, 48000, first.frames, -1000, channels, 0, 0] { put(Int32(word)) }
        tag("pakt"); put(UInt64(24 + lengths.count)); put(UInt64(table.count))
        put(end - UInt64(preSkip)); put(Int32(preSkip)); put(Int32(total - Int(end)))
        output.append(lengths)
        tag("data"); put(UInt64(4 + payload.count)); put(UInt32(0)); output.append(payload)
        return output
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

