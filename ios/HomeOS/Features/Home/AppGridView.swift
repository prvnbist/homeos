import SwiftUI

/// The mini-apps on the home screen.
enum MiniApp: String, CaseIterable, Hashable, Identifiable {
    case deliveries, help, subscriptions, ledger, calendar, accounts

    var id: Self { self }

    var title: String {
        switch self {
        case .deliveries: "Deliveries"
        case .help: "Help"
        case .subscriptions: "Subscriptions"
        case .ledger: "Ledger"
        case .calendar: "Calendar"
        case .accounts: "Accounts"
        }
    }

    var systemImage: String {
        switch self {
        case .deliveries: "waterbottle"
        case .help: "person"
        case .subscriptions: "arrow.2.squarepath"
        case .ledger: "list.bullet.rectangle"
        case .calendar: "calendar"
        case .accounts: "creditcard"
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .deliveries: DeliveryListView()
        case .help: HelpListView()
        case .subscriptions: SubscriptionListView()
        case .ledger: LedgerView()
        case .calendar: CalendarView()
        case .accounts: AccountsView()
        }
    }
}

/// Three tiles per row; wraps to fewer columns at large Dynamic Type sizes.
struct AppGridView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var iconHeight: CGFloat = 32

    private var columns: [GridItem] {
        let count = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : 3)
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(MiniApp.allCases) { app in
                NavigationLink(value: app) {
                    VStack(spacing: 8) {
                        // Fixed-height icon slot so every tile is the same height.
                        Image(systemName: app.systemImage)
                            .font(.title2)
                            .foregroundStyle(Theme.accent)
                            .frame(height: iconHeight)
                            .accessibilityHidden(true)
                        Text(app.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.app.\(app.rawValue)")
            }
        }
    }
}
