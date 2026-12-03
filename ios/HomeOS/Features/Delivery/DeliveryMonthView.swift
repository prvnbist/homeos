import SwiftUI

/// "Delivery · Milk": quantity per day, total quantity and amount, and the rates used.
struct DeliveryMonthView: View {
    let entityId: UUID

    var body: some View {
        EntityMonthView(entityId: entityId)
    }
}
