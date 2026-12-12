import InboxCore
import InboxStore
import SwiftUI

/// One message in a sheet that opens tall (large; a message with a file can be pulled down to medium): Markdown text, tags, priority, link, file, actions.
struct MessageSheet: View {
    let model: AppModel
    let id: Int64

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var detail: MessageDetail?
    @State private var loaded = false
    @State private var preview: FileRef?
    @State private var saving: FileRef?
    @State private var viewing: FileRef?
    @State private var detent = PresentationDetent.large

    var body: some View {
        NavigationStack {
            ScrollView {
                if let detail {
                    content(detail)
                        .padding(.horizontal, Space.inset)
                        .padding(.bottom, Space.s5)
                } else if loaded {
                    EmptyState(title: "Message gone", message: "This message is no longer here.", systemImage: "tray", identifier: "message.gone")
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(Space.s8)
                }
            }
            .navigationTitle("Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("message.done") }
                if detail != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Mark unread", systemImage: "envelope.badge") { model.markUnread(id); dismiss() }
                            Button("Delete", systemImage: "trash", role: .destructive) { model.delete(id); dismiss() }
                        } label: { Image(systemName: "ellipsis").accessibilityLabel("More") }
                            .accessibilityIdentifier("message.menu")
                    }
                }
            }
            .task(id: id) {
                model.markRead(id)
                do {
                    for try await value in model.store.observeMessage(id: id) {
                        detail = value
                        loaded = true
                    }
                } catch {
                    detail = nil
                    loaded = true
                }
            }
            .sheet(item: $preview) { QuickLookView(url: $0.url) }
            .sheet(item: $saving) { SaveToFilesView(url: $0.url) }
            .fullScreenCover(item: $viewing) { ImageViewer(url: $0.url) }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("message.sheet")
    }

    @ViewBuilder
    private func content(_ detail: MessageDetail) -> some View {
        let row = detail.row
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s3) {
                IconTile(icon: ChannelIcon(raw: row.channelIcon, topic: row.topic), hue: row.hue, size: 36, radius: 11)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.channelName).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    Text(Date(timeIntervalSince1970: TimeInterval(row.time)).formatted(date: .abbreviated, time: .shortened))
                        .font(.footnote).foregroundStyle(theme.ink2)
                }
                Spacer(minLength: 0)
                if let badge = PriorityBadge(priority: Priority.normalised(row.priority)) { PriorityPill(badge: badge) }
            }
            if let title = row.title, !title.isEmpty {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(theme.ink)
            }
            if let text = MessageText.body(row.body, hasFile: row.attachment != nil).map(MessageText.clean), !text.isEmpty {
                MarkdownView(text: text)
            }
            if row.truncated {
                Text("This message was shortened.").font(.footnote).foregroundStyle(theme.ink2)
            }
            if !row.tags.isEmpty {
                ChipFlow(centred: false) { ForEach(row.tags, id: \.self) { StatusChip(text: $0) } }
            }
            if let click = detail.click, let url = URL(string: click) {
                Button { openURL(url) } label: {
                    Label(url.host() ?? click, systemImage: "link").lineLimit(1)
                }
                .buttonStyle(ActionButtonStyle())
                .accessibilityIdentifier("message.link")
            }
            if let file = row.attachment {
                AttachmentSection(model: model, messageId: row.id, file: file, preview: $preview, saving: $saving, viewing: $viewing)
            }
            actions(detail)
            HStack(spacing: Space.s2) {
                if let text = MessageText.body(row.body, hasFile: row.attachment != nil).map(MessageText.clean) ?? row.title, !text.isEmpty {
                    Button {
                        UIPasteboard.general.string = text
                        Haptics.success()
                        ToastCenter.shared.show("Copied")
                    } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .buttonStyle(ActionButtonStyle())
                    .accessibilityIdentifier("message.copy")
                }
            }
        }
    }

    @ViewBuilder
    private func actions(_ detail: MessageDetail) -> some View {
        let shown = detail.actions.filter { $0.isSupported && ($0.action == "view" || $0.action == "copy") }
        if !shown.isEmpty {
            VStack(spacing: Space.s2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { index, action in
                    Button {
                        if action.action == "view", let text = action.url, let url = URL(string: text) {
                            openURL(url)
                        } else {
                            UIPasteboard.general.string = action.url ?? action.label
                            Haptics.success()
                            ToastCenter.shared.show("Copied")
                        }
                    } label: { Text(action.label).frame(maxWidth: .infinity) }
                    .buttonStyle(ActionButtonStyle(primary: index == 0))
                }
            }
            .accessibilityIdentifier("message.actions")
        }
    }
}

/// The blocks of a Markdown body: headings, paragraphs, lists, quotes and code. Inline styling comes from the system parser.
struct MarkdownView: View {
    let text: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            ForEach(Array(MarkdownBlocks.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text):
                    Text(inline(text)).font(level == 1 ? .title3.weight(.bold) : .headline).foregroundStyle(theme.ink)
                case .paragraph(let text):
                    Text(inline(text)).font(.body).foregroundStyle(theme.ink)
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                        Text("•").foregroundStyle(theme.ink2)
                        Text(inline(text)).foregroundStyle(theme.ink)
                    }
                    .font(.body)
                case .numbered(let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                        Text("\(number).").foregroundStyle(theme.ink2).monospacedDigit()
                        Text(inline(text)).foregroundStyle(theme.ink)
                    }
                    .font(.body)
                case .quote(let text):
                    Text(inline(text)).font(.body).foregroundStyle(theme.ink2)
                        .padding(.leading, Space.s3)
                        .overlay(alignment: .leading) { Capsule().fill(theme.hairline).frame(width: 3) }
                case .code(let text):
                    Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(theme.ink)
                        .padding(Space.s3).frame(maxWidth: .infinity, alignment: .leading)
                        .wellSurface(radius: Radius.control)
                }
            }
        }
        .textSelection(.enabled)
        .accessibilityIdentifier("message.markdown")
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

/// The file's state in words (PLAN 5.8): every state says what happens next.
struct AttachmentSection: View {
    let model: AppModel
    let messageId: Int64
    let file: AttachmentInfo
    @Binding var preview: FileRef?
    @Binding var saving: FileRef?
    @Binding var viewing: FileRef?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            head
            switch file.state {
            case .ready:
                if let path = file.path, AppFiles.fileExists(path) {
                    let url = AppFiles.fileURL(path)
                    HStack(spacing: Space.s2) {
                        Button { open(url) } label: { Label("Open", systemImage: "eye") }
                            .buttonStyle(ActionButtonStyle(primary: true)).accessibilityIdentifier("file.open")
                        Button { saving = FileRef(url: url) } label: { Label("Save", systemImage: "square.and.arrow.down") }
                            .buttonStyle(ActionButtonStyle()).accessibilityIdentifier("file.save")
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                            .buttonStyle(ActionButtonStyle()).accessibilityIdentifier("file.share")
                    }
                } else {
                    note("The file is no longer on this phone.")
                    button("Download again", id: "file.download")
                }
            case .downloading:
                HStack(spacing: Space.s2) { ProgressView(); Text("Downloading…").font(.subheadline).foregroundStyle(theme.ink2) }
                Button("Stop") { model.cancelAttachment(messageId) }.buttonStyle(ActionButtonStyle())
            case .waitingForHome:
                note("Available at home. It downloads when the phone reaches the home server.")
                button("Try now", id: "file.try")
            case .notDownloaded:
                button("Download", id: "file.download")
            case .expired:
                note("The server has deleted this file.")
            case .failed:
                note(file.error ?? "The download failed.")
                button("Try again", id: "file.retry")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message.file")
    }

    @ViewBuilder
    private var head: some View {
        if file.kind.hasThumbnail, file.state == .ready, let path = file.path, AppFiles.fileExists(path) {
            let url = AppFiles.fileURL(path)
            Button { open(url) } label: {
                PictureView(request: .init(url: url, maxPixel: 900, video: file.kind == .video), fill: false, placeholder: true)
                    .frame(maxWidth: .infinity)
                    .frame(height: Size.preview)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(file.displayName)
            .accessibilityIdentifier("file.picture")
        }
        HStack(spacing: Space.s2) {
            Image(systemName: file.kind.symbol).foregroundStyle(theme.ink2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(file.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink).lineLimit(2)
                if let size = file.bytes ?? file.size { Text(SizeText.format(size)).font(.caption).foregroundStyle(theme.ink2) }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s3)
        .wellSurface(radius: Radius.control)
    }

    /// A still picture opens full screen; everything else in Quick Look.
    private func open(_ url: URL) {
        if file.kind == .image { viewing = FileRef(url: url) } else { preview = FileRef(url: url) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(theme.ink2)
    }

    private func button(_ title: String, id: String) -> some View {
        Button(title) { model.downloadAttachment(messageId) }
            .buttonStyle(ActionButtonStyle(primary: true)).accessibilityIdentifier(id)
    }
}
