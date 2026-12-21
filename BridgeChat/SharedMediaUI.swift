import SwiftUI
import UIKit

/// A bounded page request supplied by SessionStore. The response type lives in
/// APIClient.swift so transport and decoding stay with the authenticated API.
/// This view keeps only current-card message summaries, never attachment bytes.
struct SharedMediaBrowserScreen: View {
    let chatID: String
    let contentIdentity: ContentIdentity
    let loadPage: (String, String?) async throws -> SharedMediaPage
    let openMessage: (Message) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var category = Category.visual
    @State private var messages: [Message] = []
    @State private var seenIDs: Set<String> = []
    @State private var nextBefore: String?
    @State private var hasMore = true
    @State private var loadedOnce = false
    @State private var loading = false
    @State private var errorText: String?
    @State private var generation = UUID()
    @State private var request: Task<Void, Never>?

    private enum Category: String, CaseIterable, Hashable {
        case visual = "照片视频"
        case files = "文件"
        case audio = "音频"

        var apiKind: String {
            switch self {
            case .visual: return "visual"
            case .files: return "files"
            case .audio: return "audio"
            }
        }

        var symbol: String {
            switch self {
            case .visual: return "photo.on.rectangle.angled"
            case .files: return "doc"
            case .audio: return "waveform"
            }
        }

        func accepts(_ message: Message) -> Bool {
            guard let kind = message.media?.kind else { return false }
            switch self {
            case .visual: return ["photo", "video", "video_note", "animation"].contains(kind)
            case .files: return kind == "document"
            case .audio: return kind == "audio" || kind == "voice"
            }
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("媒体类型", selection: $category) {
                    ForEach(Category.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                ScrollView {
                    VStack(spacing: 0) {
                        if category == .visual {
                            visualGrid
                        } else {
                            detailRows
                        }
                        if messages.isEmpty && loadedOnce && !loading {
                            emptyState
                        }
                        if let errorText {
                            Text(errorText)
                                .font(.footnote)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                                .padding(.top, 16)
                        }
                        if loading {
                            ProgressView("正在查找…")
                                .padding(.vertical, 22)
                        } else if hasMore {
                            Button(action: loadNext) {
                                Label("继续加载更早记录", systemImage: "clock.arrow.circlepath")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                }
            }
            .navigationTitle("共享媒体")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("刷新") { resetAndLoad() }
                        .disabled(loading || scenePhase != .active)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear { resetAndLoad() }
        .onChange(of: category) { _ in resetAndLoad() }
        .onChange(of: contentIdentity) { _ in
            clear()
            dismiss()
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { clear() }
            else if !loadedOnce { resetAndLoad() }
        }
        .onDisappear { clear() }
    }

    private var visualGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 4)], spacing: 4) {
            ForEach(messages) { message in
                if let media = message.media {
                    Button { open(message) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            visualThumbnail(media)
                            Text(media.title.isEmpty ? title(media.kind) : media.title)
                                .font(.caption)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(date(message))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canOpen(media))
                    .accessibilityLabel("\(title(media.kind))，\(date(message))")
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private var detailRows: some View {
        LazyVStack(spacing: 0) {
            ForEach(messages) { message in
                if let media = message.media {
                    Button { open(message) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: icon(media.kind))
                                .font(.title3)
                                .foregroundColor(.accentColor)
                                .frame(width: 44, height: 44)
                                .background(Color.accentColor.opacity(0.12), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(media.title.isEmpty ? title(media.kind) : media.title)
                                    .font(.body.weight(.medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                HStack(spacing: 8) {
                                    Text(date(message))
                                    if let size = media.size, size > 0 {
                                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                                    }
                                }
                                .font(.caption)
                                .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 4)
                            if canOpen(media) {
                                Image(systemName: "arrow.up.right")
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canOpen(media))
                    Divider().padding(.leading, 72)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: category.symbol)
                .font(.system(size: 36))
                .foregroundColor(.accentColor)
            Text(hasMore ? "当前范围暂未找到这类媒体" : "没有更多这类媒体")
                .font(.headline)
            if hasMore {
                Text("可继续查找更早的消息。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func title(_ kind: String) -> String {
        switch kind {
        case "photo": return "图片"
        case "video": return "视频"
        case "video_note": return "视频留言"
        case "animation": return "动画"
        case "document": return "文件"
        case "voice": return "语音"
        case "audio": return "音频"
        default: return "媒体"
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "photo": return "photo"
        case "video": return "play.rectangle"
        case "video_note": return "video.circle"
        case "animation": return "play.rectangle"
        case "document": return "doc"
        case "voice": return "waveform"
        case "audio": return "music.note"
        default: return "square.stack"
        }
    }

    @ViewBuilder
    private func visualThumbnail(_ media: MessageMedia) -> some View {
        if media.protected != true, let encoded = media.mini_preview,
           encoded.utf8.count <= 2800, let data = Data(base64Encoded: encoded),
           data.count <= 2048, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: 84)
                .clipped()
        } else {
            Image(systemName: icon(media.kind))
                .font(.system(size: 30))
                .frame(maxWidth: .infinity, minHeight: 84)
                .background(Color.accentColor.opacity(0.12))
        }
    }

    private func canOpen(_ media: MessageMedia) -> Bool {
        media.protected != true &&
        (media.file != nil || (media.kind == "photo" && media.preview != nil && media.spoiler != true))
    }

    private func date(_ message: Message) -> String {
        Date(timeIntervalSince1970: message.date).formatted(date: .abbreviated, time: .shortened)
    }

    private func open(_ message: Message) {
        guard scenePhase == .active, message.chat_id == chatID,
              let media = message.media, canOpen(media) else { return }
        // The caller must recheck SessionStore's current identity and chat
        // immediately before opening the existing media viewer.
        openMessage(message)
    }

    private func clear() {
        request?.cancel()
        request = nil
        generation = UUID()
        messages.removeAll(keepingCapacity: false)
        seenIDs.removeAll(keepingCapacity: false)
        nextBefore = nil
        hasMore = true
        loadedOnce = false
        loading = false
        errorText = nil
    }

    private func resetAndLoad() {
        clear()
        guard scenePhase == .active else { return }
        loadNext()
    }

    private func loadNext() {
        guard scenePhase == .active, !loading, hasMore else { return }
        let selected = category
        let identity = contentIdentity
        let cursor = nextBefore
        let ticket = generation
        loading = true
        errorText = nil
        request = Task { @MainActor in
            defer {
                if generation == ticket {
                    loading = false
                    request = nil
                }
            }
            do {
                let page = try await loadPage(selected.apiKind, cursor)
                guard !Task.isCancelled, generation == ticket, contentIdentity == identity,
                      selected == category, scenePhase == .active else { return }
                if page.has_more && (page.next_before == nil || page.next_before == cursor) {
                    hasMore = false
                    errorText = "分页位置未前进，请刷新后重试。"
                    return
                }
                for item in page.messages where item.chat_id == chatID && selected.accepts(item) {
                    let key = item.chat_id + "/" + item.id
                    if seenIDs.insert(key).inserted { messages.append(item) }
                }
                nextBefore = page.next_before
                hasMore = page.has_more
                loadedOnce = true
            } catch {
                guard !Task.isCancelled, generation == ticket,
                      contentIdentity == identity, selected == category,
                      scenePhase == .active else { return }
                errorText = error.localizedDescription
            }
        }
    }
}
