import SwiftUI

/// Deliveries (milk, newspaper, …). Built out in Phase 04.
struct DeliveryView: View {
    var body: some View {
        EntityListView(
            kind: .delivery,
            title: "Deliveries",
            emptyMessage: "No deliveries set up.",
            comingIn: "Logging deliveries arrives in Phase 04."
        )
    }
}
