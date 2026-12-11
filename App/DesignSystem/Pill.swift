import InboxCore
import SwiftUI

/// "Urgent" and "High" as a small pill with a glyph and the word; low priority is a quiet down-arrow. Never a full-colour card.
struct PriorityPill: View {
    let badge: PriorityBadge
    @Environment(\.theme) private var theme

    var body: some View {
        switch badge {
        case .urgent: pill("exclamationmark.2", badge.label, theme.dangerText, theme.dangerFill)
        case .high: pill("exclamationmark", badge.label, theme.warningText, theme.warningFill)
        case .low:
            Image(systemName: "arrow.down").font(.caption.weight(.semibold)).foregroundStyle(theme.ink3)
                .accessibilityLabel(badge.label)
        }
    }

    private func pill(_ symbol: String, _ word: String, _ text: Color, _ fill: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(word).font(.caption.weight(.semibold))
        }
        .foregroundStyle(text)
        .padding(.leading, 6).padding(.trailing, 8)
        .frame(minHeight: Size.pill)
        .background(fill, in: Capsule())
    }
}

/// The small count in the filter control and on channel rows.
struct CountBadge: View {
    let count: Int
    var prominent = false
    @Environment(\.theme) private var theme

    var body: some View {
        Text(count > 999 ? "999+" : "\(count)")
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(prominent ? theme.accentInk : theme.ink)
            .padding(.horizontal, 7)
            .frame(minWidth: Size.pill, minHeight: Size.pill)
            .background(prominent ? theme.accent : theme.controlFill, in: Capsule())
    }
}
