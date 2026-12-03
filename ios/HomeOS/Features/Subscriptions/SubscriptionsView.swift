import SwiftUI

/// Subscriptions and renewals. Built out in Phase 06.
struct SubscriptionsView: View {
    var body: some View {
        EntityListView(
            kind: .subscription,
            title: "Subscriptions",
            emptyMessage: "No subscriptions set up.",
            comingIn: "Renewals arrive in Phase 06."
        )
    }
}
