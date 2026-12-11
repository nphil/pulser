import SwiftUI

/// A screen with nothing to show: a symbol, a title, one short line and at most one action. Without a symbol it shows a spinner.
struct EmptyState: View {
    struct Action {
        let title: String
        let systemImage: String
        let perform: @MainActor () -> Void
    }

    let title: String
    let message: String
    let systemImage: String?
    var action: Action?
    var identifier = "state.empty"

    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 44

    var body: some View {
        VStack(spacing: Space.s3) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: iconSize)).foregroundStyle(theme.ink2)
                } else {
                    ProgressView().controlSize(.large)
                }
            }
            .padding(.bottom, Space.s1)
            .accessibilityHidden(true)
            Text(title).textRole(.title).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(message).font(.body).foregroundStyle(theme.ink2)
            if let action {
                Button(action: action.perform) { Label(action.title, systemImage: action.systemImage) }
                    .buttonStyle(.pill)
                    .padding(.top, Space.s3)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Space.s7)
        .padding(.vertical, Space.s8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// The inbox while its first page loads: card-shaped blocks in the track colour. Static, no shimmer.
struct SkeletonList: View {
    var rows = 4
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.s3) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(alignment: .top, spacing: Space.s3) {
                    RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).fill(theme.trackOff).frame(width: Size.tile, height: Size.tile)
                    VStack(alignment: .leading, spacing: Space.s2) {
                        Capsule().fill(theme.trackOff).frame(width: 120, height: 10)
                        Capsule().fill(theme.trackOff).frame(height: 14)
                        Capsule().fill(theme.trackOff).frame(width: 200, height: 12)
                    }
                }
                .padding(Space.s3 + 2)
                .cardSurface()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .accessibilityIdentifier("state.loading")
    }
}

/// A banner above content: offline with the age of what is shown, a delivery problem, a missing permission, history gaps.
struct NoticeBanner: View {
    enum Tone { case neutral, warning, danger }
    let symbol: String
    let title: String
    var message: String?
    var tone: Tone = .neutral
    var actionTitle: String?
    var action: (@MainActor () -> Void)?
    var identifier = "state.notice"

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s2) {
                Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.ink)
                    if let message { Text(message).font(.footnote).foregroundStyle(theme.ink2) }
                }
                Spacer(minLength: 0)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(ActionButtonStyle(primary: tone == .neutral))
            }
        }
        .padding(Space.s3 + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private var color: Color {
        switch tone {
        case .neutral: theme.ink2
        case .warning: theme.warningText
        case .danger: theme.dangerText
        }
    }
}
