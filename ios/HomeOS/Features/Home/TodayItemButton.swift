import HomeOSCore
import SwiftUI

/// One Today button: tap logs today with the usual values, long-press opens the editor.
/// A logged item shows a tick and who logged it.
struct TodayItemButton: View {
    let item: TodayItem
    /// "You" or the other member's display name, when logged.
    let loggedBy: String?
    let isBusy: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void

    @Environment(NetworkMonitor.self) private var network

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(item.happened ? Theme.accent : Theme.accentSoft)
                if isBusy {
                    ProgressView().controlSize(.small).tint(item.happened ? .white : Theme.accent)
                } else {
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(item.happened ? Color.white : Theme.accent)
                }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.entity.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(item.detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                if let loggedBy {
                    Label(loggedBy, systemImage: "checkmark")
                        .labelStyle(.titleAndIcon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        // Tall enough for name, detail and the "logged by" line, so tiles in a row match.
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.fieldRadius))
        .contentShape(RoundedRectangle(cornerRadius: Theme.fieldRadius))
        .opacity(network.isOnline ? 1 : 0.6)
        .gesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in if network.isOnline, !isBusy { onLongPress() } }
                .exclusively(before: TapGesture().onEnded { if network.isOnline, !isBusy { onTap() } })
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Logs today. Use the Edit action to change quantity or add a note.")
        .accessibilityAction { if network.isOnline { onTap() } }
        .accessibilityAction(named: "Edit") { if network.isOnline { onLongPress() } }
        .accessibilityIdentifier("today.item.\(item.entity.name)")
    }

    private var symbol: String {
        switch item.entry?.status {
        case .done?, .extraVisit?: "checkmark"
        case .skipped?, .absent?: "xmark"
        default: item.happened ? "checkmark" : "plus"
        }
    }
}
