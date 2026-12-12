import InboxCore
import InboxStore
import PhotosUI
import SwiftUI

/// Customise a channel: name, symbol / emoji / picture, one of 12 colours, and whether its icon shows on alerts.
struct CustomiseSheet: View {
    let model: AppModel
    let id: Int64

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var loaded = false
    @State private var topic = ""
    @State private var name = ""
    @State private var icon = ChannelIcon.fallback
    @State private var hue = 0
    @State private var showOnAlerts = true
    @State private var picture: UIImage?
    @State private var chosen: PhotosPickerItem?
    @State private var emoji = ""

    private static let symbols = [
        "bell.fill", "server.rack", "externaldrive.fill", "play.rectangle.fill", "film", "house.fill", "lock.fill",
        "bolt.fill", "cloud.fill", "chart.line.uptrend.xyaxis", "wifi", "cpu", "camera.fill", "envelope.fill",
        "cart.fill", "car.fill", "leaf.fill", "flame.fill", "shield.fill", "clock.fill", "star.fill",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s2) {
                    preview
                    SectionLabel(title: "Name").padding(.top, Space.s3)
                    HStack(spacing: Space.s2) {
                        TextField(topic, text: $name)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("customise.name")
                        Text(topic).font(.system(.footnote, design: .monospaced)).foregroundStyle(theme.ink3).lineLimit(1)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: 50)
                    .wellSurface(radius: 16)
                    SectionLabel(title: "Icon").padding(.top, Space.s3)
                    iconGrid
                    HStack(spacing: Space.s2) {
                        PhotosPicker(selection: $chosen, matching: .images) {
                            Label("Picture", systemImage: "photo").font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(ActionButtonStyle())
                        .accessibilityIdentifier("customise.picture")
                        TextField("Emoji", text: $emoji)
                            .multilineTextAlignment(.center)
                            .frame(width: 84, height: Size.action)
                            .wellSurface(radius: Size.action / 2)
                            .onChange(of: emoji) { _, text in
                                guard let first = text.first else { return }
                                emoji = String(first)
                                icon = .emoji(String(first))
                                picture = nil
                            }
                            .accessibilityIdentifier("customise.emoji")
                    }
                    .padding(.top, Space.s1)
                    SectionLabel(title: "Colour").padding(.top, Space.s3)
                    swatches
                    SectionLabel(title: "Notifications").padding(.top, Space.s3)
                    Toggle("Show this icon on alerts", isOn: $showOnAlerts)
                        .padding(.horizontal, Space.s4)
                        .frame(minHeight: Size.rowMin)
                        .wellSurface(radius: 16)
                        .accessibilityIdentifier("customise.alerts")
                }
                .padding(.horizontal, Space.inset)
                .padding(.bottom, Space.s5)
            }
            .themedBackdrop()
            .navigationTitle("Customise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: save).buttonStyle(.glassProminent).accessibilityIdentifier("customise.done") }
            }
            .onAppear(perform: load)
            .onChange(of: chosen) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        picture = image
                        emoji = ""
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: pieces

    private var preview: some View {
        HStack(alignment: .top, spacing: Space.s3) {
            previewTile
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name.isEmpty ? topic : name).font(.footnote.weight(.semibold)).foregroundStyle(theme.ink2).lineLimit(1)
                    Text("·").font(.footnote).foregroundStyle(theme.ink3).accessibilityHidden(true)
                    Text("now").font(.footnote).foregroundStyle(theme.ink2)
                    Spacer(minLength: 0)
                    PriorityPill(badge: .urgent)
                }
                Text("Plex is down").font(.callout.weight(.semibold)).foregroundStyle(theme.ink)
                Text("This is how messages from this channel look.").font(.subheadline).foregroundStyle(theme.ink2).padding(.top, 2)
            }
        }
        .padding(Space.s3 + 2)
        .cardSurface(tint: theme.tint(hue), lit: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("customise.preview")
    }

    @ViewBuilder
    private var previewTile: some View {
        if let picture {
            Image(uiImage: picture).resizable().scaledToFill().frame(width: Size.tile, height: Size.tile)
                .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        } else {
            IconTile(icon: icon, hue: hue, unreadDot: true)
        }
    }

    /// The offered symbols, with the channel's current one first when it is not among them.
    private var shownSymbols: [String] {
        if case .symbol(let current) = icon, picture == nil, !Self.symbols.contains(current) { return [current] + Self.symbols.dropLast() }
        return Self.symbols
    }

    private var iconGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s2), count: 7), spacing: Space.s2) {
            ForEach(shownSymbols, id: \.self) { symbol in
                let on = picture == nil && icon == .symbol(symbol)
                Button {
                    Haptics.selection()
                    icon = .symbol(symbol)
                    picture = nil
                    emoji = ""
                } label: {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay { Image(systemName: symbol).font(.body).foregroundStyle(on ? theme.tint(hue).colour : theme.ink2) }
                        .background(on ? theme.tint(hue).tile : theme.well, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.tint(hue).colour, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var swatches: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s2), count: 6), spacing: Space.s3) {
            ForEach(0..<Hue.count, id: \.self) { index in
                let on = index == hue
                Button {
                    Haptics.selection()
                    hue = index
                } label: {
                    Circle().fill(theme.tint(index).colour).frame(width: 34, height: 34)
                        .padding(5)
                        .overlay { if on { Circle().strokeBorder(theme.tint(index).colour, lineWidth: 2.5) } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Hue.names[index])
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("customise.hue.\(index)")
            }
        }
    }

    // MARK: data

    private func load() {
        guard !loaded, let record = model.channels.first(where: { $0.id == id })?.channel else { return }
        loaded = true
        topic = record.topic
        name = record.name ?? ""
        icon = ChannelIcon(raw: record.icon, topic: record.topic)
        hue = record.hue
        showOnAlerts = record.showIconOnAlerts
        if case .emoji(let text) = icon { emoji = text }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var edit = ChannelEdit(name: .some(trimmed.isEmpty ? nil : trimmed), hue: hue, showIconOnAlerts: showOnAlerts)
        if picture == nil { edit.icon = icon.raw }
        // The picture is written first, so the icon change that follows finds it in place.
        if let picture { model.setPicture(id, picture) }
        model.updateChannel(id, edit)
        dismiss()
    }
}
