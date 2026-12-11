import SwiftUI

/// A solid status chip (never glass): symbol and text on the control fill.
struct StatusChip: View {
    let text: String
    var symbol: String?
    var tone: Tone = .neutral
    enum Tone { case neutral, warning, danger }

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption.weight(.semibold)).accessibilityHidden(true) }
            Text(text).font(.footnote.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, Space.s3)
        .frame(minHeight: 30)
        .background(fill, in: Capsule())
        .overlay { Capsule().strokeBorder(theme.hairline, lineWidth: 1) }
    }

    private var color: Color {
        switch tone {
        case .neutral: theme.ink
        case .warning: theme.warningText
        case .danger: theme.dangerText
        }
    }

    private var fill: Color {
        switch tone {
        case .neutral: theme.controlFill
        case .warning: theme.warningFill
        case .danger: theme.dangerFill
        }
    }
}

/// Wraps children onto lines, centred.
struct ChipFlow: Layout {
    var spacing: CGFloat = Space.s2
    var centred = true

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: lines.map(\.width).max() ?? 0, height: lines.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, lines.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(bounds.width, subviews) {
            var x = bounds.minX + (centred ? (bounds.width - line.width) / 2 : 0)
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ available: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let add = (lines[lines.count - 1].indices.isEmpty ? 0 : spacing) + size.width
            if lines[lines.count - 1].width + add > available, !lines[lines.count - 1].indices.isEmpty { lines.append(Line()) }
            var line = lines[lines.count - 1]
            line.width += (line.indices.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            lines[lines.count - 1] = line
        }
        return lines
    }
}

/// Small uppercase label above a group of cards.
struct SectionLabel: View {
    let title: String
    var trailing: String?
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s2)
            if let trailing { Text(trailing) }
        }
        .font(.footnote.weight(.semibold))
        .tracking(0.3)
        .foregroundStyle(theme.ink2)
        .padding(.horizontal, Space.s1)
    }
}

/// All / Unread / Important with a count on each; the chosen one is raised with an accent count.
struct SegmentedFilter<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var count: Int?
        var id: Value { value }
    }

    let options: [Option]
    @Binding var selection: Value
    var identifier = "filter"

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            ForEach(options) { option in
                let on = option.value == selection
                Button {
                    guard !on else { return }
                    Haptics.selection()
                    selection = option.value
                } label: {
                    HStack(spacing: 7) {
                        Text(option.title).font(.subheadline.weight(.semibold))
                        if let count = option.count { CountBadge(count: count, prominent: on) }
                    }
                    .foregroundStyle(on ? theme.ink : theme.ink2)
                    .frame(maxWidth: .infinity, minHeight: Size.action)
                    .background { if on { Capsule().fill(theme.glassRaisedFill) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(identifier).\(option.title.lowercased())")
            }
        }
        .padding(4)
        .wellSurface(radius: 22)
    }
}

extension Theme {
    /// The raised segment: the control fill over the well.
    var glassRaisedFill: Color { glassRaised }
}
