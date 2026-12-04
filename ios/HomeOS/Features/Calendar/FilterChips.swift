import SwiftUI

/// A row of chips that show or hide whole types (Deliveries, Help, Subscriptions) and
/// single entities. A chip is filled while what it stands for is shown.
struct FilterChips: View {
    let entities: [EntityRecord]
    @Binding var filter: CalendarFilter

    /// Types in the order of the home screen, only those the household has.
    private var types: [EntityRecord.Kind] {
        EntityRecord.Kind.allCases.filter { kind in entities.contains { $0.type == kind } }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(types, id: \.self) { type in
                    chip(title(type), color: nil, on: !filter.hiddenTypes.contains(type)) {
                        filter.toggle(type)
                    }
                    .accessibilityIdentifier("calendar.chip.\(type.rawValue)")
                }
                if !types.isEmpty, !entities.isEmpty {
                    Divider().frame(height: 20)
                }
                ForEach(entities) { entity in
                    chip(entity.name, color: EntityColor.color(for: entity.id),
                         on: filter.shows(entity)) {
                        filter.toggle(entity.id)
                    }
                    .disabled(filter.hiddenTypes.contains(entity.type))
                    .accessibilityIdentifier("calendar.chip.\(entity.name)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }

    private func title(_ type: EntityRecord.Kind) -> String {
        switch type {
        case .delivery: "Deliveries"
        case .help: "Help"
        case .subscription: "Subscriptions"
        }
    }

    private func chip(_ title: String, color: Color?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(on ? Theme.accent : Theme.secondaryText)
            .background(on ? Theme.accentSoft : Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Shown. Tap to hide." : "Hidden. Tap to show.")
    }
}
