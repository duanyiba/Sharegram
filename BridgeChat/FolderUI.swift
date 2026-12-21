import SwiftUI

/// The containing SessionStore supplies authenticated transport and opens a
/// chat only after rechecking its current content identity. The view retains
/// no credentials and no response across a content-identity change.
struct FolderAPI {
    let fetchFolders: () async throws -> FolderSnapshot
    let fetchChats: (Int) async throws -> FolderChatsReply
    let createFolder: (FolderCreateDraft, UUID) async throws -> FolderMutationReply
    let renameFolder: (Int, String, UUID) async throws -> FolderMutationReply
    let deleteFolder: (Int, UUID) async throws -> FolderMutationReply
    let reorderFolders: ([Int], Int, UUID) async throws -> FolderMutationReply
}

/// Entry point used by the chat screen. SessionStore keeps every request
/// bound to the current card identity; FolderCenter also clears its local
/// data whenever that identity changes.
struct FolderBrowserScreen: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        let currentIdentity = store.auth?.contentIdentity
        FolderCenter(
            identity: currentIdentity,
            enabled: store.auth?.licenseKind == .exclusive,
            availableChats: store.chats,
            api: FolderAPI(
                fetchFolders: { try await store.telegramFolders() },
                fetchChats: { try await store.telegramFolderChats(folderID: $0) },
                createFolder: { try await store.createTelegramFolder(draft: $0, requestID: $1) },
                renameFolder: { try await store.renameTelegramFolder(folderID: $0, name: $1, requestID: $2) },
                deleteFolder: { try await store.deleteTelegramFolder(folderID: $0, requestID: $1) },
                reorderFolders: { try await store.reorderTelegramFolders(ids: $0, mainPosition: $1, requestID: $2) }
            ),
            openChat: { chat in
                if currentIdentity != nil && store.auth?.contentIdentity == currentIdentity {
                    store.open(chat)
                }
            }
        )
    }
}

struct FolderCenter: View {
    let identity: ContentIdentity?
    let enabled: Bool
    let availableChats: [Chat]
    let api: FolderAPI
    let openChat: (Chat) -> Void

    @State private var snapshot: FolderSnapshot?
    @State private var order: [FolderEntry] = []
    @State private var loading = false
    @State private var working = false
    @State private var notice: String?
    @State private var showCreate = false
    @State private var renameTarget: FolderEntry?
    @State private var deleteTarget: FolderEntry?
    @State private var confirmDelete = false
    @State private var requestGeneration = UUID()
    @State private var listRequestID = UUID()

    var body: some View {
        NavigationView {
            Group {
                if !enabled || identity == nil {
                    unavailable
                } else {
                    folderList
                }
            }
            .navigationTitle("文件夹")
            .toolbar {
                if enabled && identity != nil {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showCreate = true } label: { Image(systemName: "plus") }
                            .disabled(working)
                            .accessibilityLabel("新建 Telegram 文件夹")
                    }
                    ToolbarItem(placement: .navigationBarLeading) {
                        EditButton().disabled(order.count < 2 || working)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .task(id: identity) { await reload() }
        .onChange(of: identity) { _ in
            requestGeneration = UUID()
            listRequestID = UUID()
            snapshot = nil; order = []; notice = nil
            loading = false; working = false
            renameTarget = nil; deleteTarget = nil
            showCreate = false; confirmDelete = false
        }
        .sheet(isPresented: $showCreate) {
            FolderCreateSheet(chats: availableChats) { draft, requestID in
                let expected = identity, generation = requestGeneration
                let result = try await api.createFolder(draft, requestID)
                guard result.ok, expected == identity, generation == requestGeneration
                    else { throw FolderUIError.changed }
                await reload()
            }
        }
        .sheet(item: $renameTarget) { entry in
            FolderRenameSheet(current: entry.name) { title, requestID in
                let expected = identity, generation = requestGeneration
                let result = try await api.renameFolder(entry.id, title, requestID)
                guard result.ok, expected == identity, generation == requestGeneration
                    else { throw FolderUIError.changed }
                await reload()
            }
        }
        .alert("删除文件夹", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) { deleteSelected() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("只删除 Telegram 文件夹，不退出其中的群组或频道。")
        }
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 38, weight: .light)).foregroundColor(.secondary)
            Text("此账号暂不能使用 Telegram 文件夹")
                .font(.headline)
            Text("文件夹属于 Telegram 账号的全局设置；仅可在符合条件的专属账号中使用。")
                .font(.subheadline).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var folderList: some View {
        List {
            if let notice {
                VStack(alignment: .leading, spacing: 8) {
                    Text(notice).font(.subheadline).foregroundColor(.secondary)
                    Button("重试") { Task { await reload() } }
                        .disabled(loading || working)
                }
                .padding(.vertical, 8)
            }
            if loading && order.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("正在同步文件夹…") }
                    .foregroundColor(.secondary)
            }
            if !loading && notice == nil && order.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("暂无文件夹").font(.headline)
                    Text("点击右上角加号创建 Telegram 文件夹。")
                        .font(.subheadline).foregroundColor(.secondary)
                }.padding(.vertical, 16)
            }
            ForEach(order) { entry in
                NavigationLink(destination: FolderChatList(
                    folder: entry, identity: identity, api: api, openChat: openChat)) {
                    HStack(spacing: 12) {
                        Image(systemName: entry.symbol)
                            .foregroundColor(.teal).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.name).font(.body.weight(.medium))
                            if entry.is_shareable {
                                Text("已分享").font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }.frame(minHeight: 44)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("改名") { renameTarget = entry }.tint(.teal).disabled(working)
                    Button("删除", role: .destructive) {
                        deleteTarget = entry; confirmDelete = true
                    }.disabled(working)
                }
            }
            .onMove(perform: move)
            if let snapshot, order.map(\.id) != snapshot.folders.map(\.id) {
                Button(working ? "正在保存排序…" : "保存排序") { saveOrder(snapshot) }
                    .disabled(working)
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await reload() }
    }

    @MainActor private func reload() async {
        guard enabled, let expected = identity else { return }
        let generation = requestGeneration
        let ticket = UUID()
        listRequestID = ticket
        loading = true
        do {
            let latest = try await api.fetchFolders()
            guard !Task.isCancelled, expected == identity, generation == requestGeneration,
                  ticket == listRequestID else { return }
            snapshot = latest; order = latest.folders; notice = nil
        } catch {
            guard !Task.isCancelled, expected == identity, generation == requestGeneration,
                  ticket == listRequestID else { return }
            notice = error.localizedDescription
        }
        if expected == identity, generation == requestGeneration,
           ticket == listRequestID { loading = false }
    }

    private func move(from source: IndexSet, to destination: Int) {
        guard !working else { return }
        order.move(fromOffsets: source, toOffset: destination)
    }

    private func saveOrder(_ current: FolderSnapshot) {
        guard !working, let expected = identity else { return }
        let generation = requestGeneration
        let ids = order.map(\.id)
        working = true
        Task { @MainActor in
            defer { working = false }
            do {
                let result = try await api.reorderFolders(ids, current.main_position, UUID())
                guard result.ok, expected == identity, generation == requestGeneration
                    else { throw FolderUIError.changed }
                await reload()
            } catch {
                if expected == identity, generation == requestGeneration {
                    notice = folderMutationError(error)
                }
            }
        }
    }

    private func deleteSelected() {
        guard !working, let target = deleteTarget, let expected = identity else { return }
        let generation = requestGeneration
        working = true
        Task { @MainActor in
            defer { working = false; deleteTarget = nil }
            do {
                let result = try await api.deleteFolder(target.id, UUID())
                guard result.ok, expected == identity, generation == requestGeneration
                    else { throw FolderUIError.changed }
                await reload()
            } catch {
                if expected == identity, generation == requestGeneration {
                    notice = folderMutationError(error)
                }
            }
        }
    }
}

private enum FolderUIError: LocalizedError {
    case changed
    var errorDescription: String? { "当前账号已变化，请重新打开文件夹。" }
}

private func folderMutationError(_ error: Error) -> String {
    if let api = error as? APIError, api.status >= 500 {
        return "操作结果待确认。请先关闭此页面并刷新文件夹，核对 Telegram 当前状态。"
    }
    return error.localizedDescription
}

private extension FolderEntry {
    var symbol: String {
        switch icon {
        case "Groups": return "person.2.fill"
        case "Channels": return "megaphone.fill"
        case "Bots": return "cpu.fill"
        case "Private": return "person.fill"
        case "Favorite": return "star.fill"
        case "Work": return "briefcase.fill"
        case "Home": return "house.fill"
        case "Travel": return "airplane"
        default: return "folder.fill"
        }
    }
}

private struct FolderChatList: View {
    let folder: FolderEntry
    let identity: ContentIdentity?
    let api: FolderAPI
    let openChat: (Chat) -> Void

    @State private var rows: [Chat] = []
    @State private var loading = false
    @State private var hasMore = false
    @State private var notice: String?
    @State private var generation = UUID()

    var body: some View {
        List {
            if let notice {
                VStack(alignment: .leading, spacing: 8) {
                    Text(notice).font(.subheadline).foregroundColor(.secondary)
                    Button("重试") { Task { await reload() } }
                }.padding(.vertical, 8)
            }
            if loading && rows.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("正在同步会话…") }
                    .foregroundColor(.secondary)
            }
            ForEach(rows) { chat in
                Button { if identity != nil { openChat(chat) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: chat.isChannel ? "megaphone" :
                                chat.isGroup ? "person.2" : "bubble.left")
                            .foregroundColor(.teal).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(chat.title).font(.body.weight(.medium)).foregroundColor(.primary)
                            if !chat.last_message.isEmpty {
                                Text(chat.last_message).font(.subheadline)
                                    .foregroundColor(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if chat.unread_count > 0 {
                            Text(String(chat.unread_count))
                                .font(.caption.weight(.bold)).foregroundColor(.white)
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(Capsule().fill(.teal))
                        }
                    }.frame(minHeight: 54).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if !loading && rows.isEmpty && notice == nil {
                Text("此文件夹暂无可显示的会话。")
                    .foregroundColor(.secondary).padding(.vertical, 16)
            }
            if hasMore {
                Button("继续加载") { Task { await reload() } }
                    .disabled(loading)
            }
        }
        .navigationTitle(folder.name)
        .listStyle(.plain)
        .refreshable { await reload() }
        .task(id: identity) { await reload() }
        .onChange(of: identity) { _ in
            generation = UUID(); rows = []; notice = nil; hasMore = false; loading = false
        }
    }

    @MainActor private func reload() async {
        guard let expected = identity, !loading else { return }
        let ticket = generation
        loading = true
        do {
            let reply = try await api.fetchChats(folder.id)
            guard !Task.isCancelled, expected == identity, ticket == generation,
                  reply.folder_id == folder.id else { return }
            rows = reply.chats; hasMore = reply.loading; notice = nil
        } catch {
            guard !Task.isCancelled, expected == identity, ticket == generation else { return }
            notice = error.localizedDescription
        }
        if expected == identity, ticket == generation { loading = false }
    }
}

private struct FolderCreateSheet: View {
    let chats: [Chat]
    let onSave: (FolderCreateDraft, UUID) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = FolderCreateDraft()
    @State private var working = false
    @State private var notice: String?
    @State private var requestID = UUID()
    @State private var chatSearch = ""

    private var filteredChats: [Chat] {
        let query = chatSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = query.isEmpty ? chats : chats.filter { $0.title.localizedStandardContains(query) }
        return Array(matching.prefix(100))
    }

    var body: some View {
        NavigationView {
            Form {
                if let notice { Text(notice).foregroundColor(.red).font(.subheadline) }
                Section("基本信息") {
                    TextField("文件夹名称", text: $draft.name)
                        .textInputAutocapitalization(.never)
                    Picker("图标", selection: $draft.icon) {
                        ForEach(["Custom", "Work", "Home", "Favorite", "Groups", "Channels",
                                 "Private", "Bots", "Travel"], id: \.self) { icon in
                            Text(icon).tag(icon)
                        }
                    }
                }
                Section("包含") {
                    Toggle("好友", isOn: $draft.includeContacts)
                    Toggle("其他私聊", isOn: $draft.includeNonContacts)
                    Toggle("机器人", isOn: $draft.includeBots)
                    Toggle("群组", isOn: $draft.includeGroups)
                    Toggle("频道", isOn: $draft.includeChannels)
                }
                Section("筛选") {
                    Toggle("排除已静音", isOn: $draft.excludeMuted)
                    Toggle("排除已读", isOn: $draft.excludeRead)
                    Toggle("排除已归档", isOn: $draft.excludeArchived)
                }
                if !chats.isEmpty {
                    Section("指定会话") {
                        TextField("搜索会话", text: $chatSearch)
                        if !draft.includedChatIDs.isEmpty {
                            Text("已选 \(draft.includedChatIDs.count) 个会话")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        ForEach(filteredChats) { chat in
                            Toggle(chat.title, isOn: Binding(
                                get: { draft.includedChatIDs.contains(chat.id) },
                                set: { selected in
                                    if selected { draft.includedChatIDs.insert(chat.id) }
                                    else { draft.includedChatIDs.remove(chat.id) }
                                }))
                        }
                    }
                }
            }
            .disabled(working)
            .navigationTitle("新建文件夹")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中…" : "创建") { save() }
                        .disabled(working || !draft.canSubmit)
                }
            }
            .onChange(of: draft) { _ in requestID = UUID() }
        }.navigationViewStyle(.stack)
    }

    private func save() {
        guard !working, draft.canSubmit else { return }
        working = true; notice = nil
        let submitted = draft, id = requestID
        Task { @MainActor in
            defer { working = false }
            do { try await onSave(submitted, id); dismiss() }
            catch { notice = folderMutationError(error) }
        }
    }
}

private struct FolderRenameSheet: View {
    let current: String
    let onSave: (String, UUID) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var working = false
    @State private var notice: String?
    @State private var requestID = UUID()

    private var validName: Bool {
        name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !name.isEmpty && name.utf16.count <= 12
    }

    init(current: String, onSave: @escaping (String, UUID) async throws -> Void) {
        self.current = current
        self.onSave = onSave
        _name = State(initialValue: current)
    }

    var body: some View {
        NavigationView {
            Form {
                if let notice { Text(notice).foregroundColor(.red).font(.subheadline) }
                TextField("文件夹名称", text: $name)
                    .textInputAutocapitalization(.never)
                    .onChange(of: name) { _ in requestID = UUID() }
            }
            .disabled(working)
            .navigationTitle("修改名称")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中…" : "保存") { save() }
                        .disabled(working || !validName)
                }
            }
        }.navigationViewStyle(.stack)
    }

    private func save() {
        guard !working, validName else { return }
        working = true; notice = nil
        let submitted = name, id = requestID
        Task { @MainActor in
            defer { working = false }
            do { try await onSave(submitted, id); dismiss() }
            catch { notice = folderMutationError(error) }
        }
    }
}
