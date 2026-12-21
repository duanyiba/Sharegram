import SwiftUI

struct GroupManagementScreen: View {
    let chat: Chat
    var onOpenProfile: ((GroupMember) -> Void)? = nil

    @EnvironmentObject private var store: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var identity: ContentIdentity?
    @State private var tab: MemberTab = .members
    @State private var query = ""
    @State private var rows: [GroupMember] = []
    @State private var nextOffset: Int?
    @State private var capabilities: GroupAdminCapabilities?
    @State private var loading = false
    @State private var workingID: String?
    @State private var errorText: String?
    @State private var operationText: String?
    @State private var pending: MemberOperation?
    @State private var detail: GroupMember?
    @State private var generation = UUID()
    @State private var searchTask: Task<Void, Never>?

    private enum MemberTab: String, CaseIterable, Hashable {
        case members = "成员"
        case banned = "已移出"
    }

    private enum MemberAction: String, Hashable {
        case mute, unmute, ban, unban

        var title: String {
            switch self {
            case .mute: return "禁言"
            case .unmute: return "解除禁言"
            case .ban: return "移出并禁止加入"
            case .unban: return "恢复加入资格"
            }
        }

        var detail: String {
            switch self {
            case .mute: return "此成员将无法在当前群发送消息。"
            case .unmute: return "此成员将恢复普通成员的发送权限。"
            case .ban: return "此成员将被移出群组。此操作可能影响对方。"
            case .unban: return "此成员可以再次加入群组，但不会自动重新入群。"
            }
        }
    }

    private struct MemberOperation: Identifiable {
        let id = UUID()
        let member: GroupMember
        let action: MemberAction
    }

    private var validScope: Bool {
        scenePhase == .active && store.auth?.canChat == true && chat.isGroup &&
        store.chat?.id == chat.id && identity != nil && identity == store.auth?.contentIdentity
    }

    private var canModerate: Bool {
        validScope && capabilities?.can_moderate == true &&
        store.auth?.licenseKind == .exclusive
    }

    var body: some View {
        NavigationView {
            List {
                if !validScope {
                    Text("当前群组权限已变化，请返回聊天后重新打开。")
                        .foregroundColor(.secondary)
                } else {
                    if canModerate {
                        Picker("成员范围", selection: $tab) {
                            ForEach(MemberTab.allCases, id: \.self) { value in
                                Text(value.rawValue).tag(value)
                            }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                    }

                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("搜索成员", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .accessibilityIdentifier("group.members.search")
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索")
                        }
                    }

                    if let operationText {
                        Label(operationText, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    if let errorText {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(errorText).font(.footnote).foregroundColor(.red)
                            Button("刷新核对") { Task { @MainActor in await reload() } }
                                .font(.footnote.weight(.semibold))
                        }
                    }

                    if rows.isEmpty && !loading && errorText == nil {
                        Text(query.isEmpty ? (tab == .members ? "暂无可显示的成员" : "没有已移出的成员") : "没有找到匹配的成员")
                            .foregroundColor(.secondary)
                    }

                    ForEach(rows) { member in
                        memberRow(member)
                    }

                    if loading {
                        HStack { Spacer(); ProgressView("正在加载成员…"); Spacer() }
                    } else if nextOffset != nil {
                        Button("加载更多成员") { Task { @MainActor in await loadPage(reset: false) } }
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("group.members.more")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(chat.title)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await reload() }
        }
        .navigationViewStyle(.stack)
        .sheet(item: $detail) { member in
            GroupMemberDetailSheet(member: member)
        }
        .confirmationDialog(pending.map { "对 \($0.member.display_name) 执行\($0.action.title)？" } ?? "确认群管理操作",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            if let pending {
                Button(pending.action.title, role: pending.action == .ban ? .destructive : nil) {
                    let selected = pending
                    self.pending = nil
                    Task { @MainActor in await perform(selected) }
                }
            }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            if let pending { Text(pending.action.detail) }
        }
        .task(id: chat.id) {
            identity = store.auth?.contentIdentity
            await reload()
        }
        .onChange(of: query) { value in
            if value.utf16.count > 80 {
                query = String(value.prefix(80))
                return
            }
            searchTask?.cancel()
            let captured = value
            searchTask = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: 350_000_000) } catch { return }
                guard captured == query, !Task.isCancelled else { return }
                await loadPage(reset: true)
            }
        }
        .onChange(of: tab) { _ in
            query = ""
            Task { @MainActor in await loadPage(reset: true) }
        }
        .onChange(of: store.auth?.contentIdentity) { latest in
            if latest != identity { clearPrivateState() }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { clearPrivateState() }
            else {
                identity = store.auth?.contentIdentity
                Task { @MainActor in await reload() }
            }
        }
        .onDisappear { searchTask?.cancel(); pending = nil; detail = nil }
    }

    @ViewBuilder private func memberRow(_ member: GroupMember) -> some View {
        HStack(spacing: 12) {
            Button {
                if let onOpenProfile { onOpenProfile(member) }
                else { detail = member }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 34)).foregroundColor(.teal)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(member.display_name).font(.body.weight(.medium)).foregroundColor(.primary)
                            .lineLimit(1)
                        Text(member.handle ?? member.roleTitle).font(.caption).foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if member.online == true {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                            .accessibilityLabel("在线")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看\(member.display_name)的资料")

            if workingID == member.id {
                ProgressView().frame(width: 32)
            } else if canModerate, !actions(for: member).isEmpty {
                Menu {
                    ForEach(actions(for: member), id: \.rawValue) { action in
                        Button(action.title, role: action == .ban ? .destructive : nil) {
                            pending = MemberOperation(member: member, action: action)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 22)).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("管理\(member.display_name)")
            }
        }
        .frame(minHeight: 48)
    }

    private func actions(for member: GroupMember) -> [MemberAction] {
        guard canModerate else { return [] }
        let offered: [MemberAction]
        switch member.role {
        case "member": offered = [.mute, .ban]
        case "restricted": offered = [.unmute, .ban]
        case "banned": offered = [.unban]
        default: offered = []
        }
        return offered.filter { capabilities?.actions.contains($0.rawValue) == true }
    }

    @MainActor private func clearPrivateState() {
        generation = UUID()
        searchTask?.cancel(); searchTask = nil
        rows = []; nextOffset = nil; loading = false
        capabilities = nil; pending = nil; detail = nil
        errorText = nil; operationText = nil; workingID = nil
        identity = nil
    }

    @MainActor private func reload() async {
        guard validScope else { return }
        operationText = nil
        if store.auth?.licenseKind == .exclusive {
            capabilities = try? await store.groupAdminCapabilities(chatID: chat.id)
            guard validScope else { clearPrivateState(); return }
        } else { capabilities = nil }
        if !canModerate && tab == .banned { tab = .members }
        await loadPage(reset: true)
    }

    @MainActor private func loadPage(reset: Bool) async {
        guard validScope else { return }
        if loading && !reset { return }
        let ticket: UUID
        if reset {
            ticket = UUID(); generation = ticket
            rows = []; nextOffset = nil; errorText = nil
        } else {
            ticket = generation
            guard nextOffset != nil else { return }
        }
        let offset = reset ? nil : nextOffset
        let selectedTab = tab
        let searched = query.trimmingCharacters(in: .whitespacesAndNewlines)
        loading = true
        defer { if generation == ticket { loading = false } }
        do {
            let page: GroupMemberPage
            if selectedTab == .banned {
                guard canModerate else { return }
                page = try await store.groupBannedPage(chatID: chat.id, query: searched,
                                                       offset: offset, limit: 40)
            } else {
                page = try await store.groupMembersPage(chatID: chat.id, query: searched,
                                                        offset: offset, limit: 40)
            }
            guard !Task.isCancelled, validScope, generation == ticket,
                  selectedTab == tab, searched == query.trimmingCharacters(in: .whitespacesAndNewlines) else {
                return
            }
            if (page.members.count > 40 ||
                (page.has_more && (page.next_offset == nil || page.next_offset! <= (offset ?? -1)))) {
                errorText = "成员列表已变化，请刷新后重试。"
                return
            }
            let prior = reset ? [] : rows
            var seen = Set(prior.map(\.id))
            rows = prior + page.members.filter { seen.insert($0.id).inserted }
            nextOffset = page.has_more ? page.next_offset : nil
            errorText = nil
        } catch {
            guard !Task.isCancelled, validScope, generation == ticket else { return }
            errorText = error.localizedDescription
        }
    }

    @MainActor private func perform(_ operation: MemberOperation) async {
        guard validScope, canModerate, workingID == nil,
              actions(for: operation.member).contains(where: { $0 == operation.action }),
              rows.contains(where: { $0.id == operation.member.id && $0.role == operation.member.role }) else {
            return
        }
        workingID = operation.member.id
        errorText = nil; operationText = nil
        let requestID = UUID().uuidString.lowercased()
        defer { workingID = nil }
        do {
            let reply = try await store.groupMemberStatus(chatID: chat.id,
                userID: operation.member.id, action: operation.action.rawValue,
                expectedRole: operation.member.role, requestID: requestID)
            guard validScope else { clearPrivateState(); return }
            if !reply.ok { throw GroupManagementError.unconfirmed }
            await reload()
            if validScope { operationText = "成员状态已更新。" }
        } catch {
            guard validScope else { clearPrivateState(); return }
            // A lost reply can follow a successful Telegram mutation. Refresh
            // current state; do not automatically send another request ID.
            let reason = error.localizedDescription
            await reload()
            if validScope { errorText = "操作结果待核对：\(reason)" }
        }
    }
}

private enum GroupManagementError: LocalizedError {
    case unconfirmed
    var errorDescription: String? { "Telegram 未确认成员状态。" }
}

private struct GroupMemberDetailSheet: View {
    let member: GroupMember
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 72)).foregroundColor(.teal)
                Text(member.display_name).font(.title2.weight(.semibold))
                if let handle = member.handle { Text(handle).foregroundColor(.secondary) }
                Text(member.roleTitle).font(.subheadline).foregroundColor(.secondary)
                if let status = member.status { Text(status).font(.footnote).foregroundColor(.secondary) }
                Spacer()
            }
            .padding(.top, 30)
            .navigationTitle("成员资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
