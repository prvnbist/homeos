import SwiftUI

/// The "Today" card. Phase 03 shows the container with loading, error and empty states;
/// Phase 04 fills it with today's deliveries and help.
struct TodayStripView: View {
    let session: HouseholdSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Today")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.bottom, 8)

            content
        }
        .card()
        .accessibilityIdentifier("home.today")
    }

    @ViewBuilder
    private var content: some View {
        let state = session.entities.state
        if state.isFirstLoad {
            HStack(spacing: 12) {
                ProgressView()
                Text("Loading today…").foregroundStyle(Theme.secondaryText)
            }
            .frame(minHeight: 56)
        } else if let active = state.value?.filter({ $0.status == .active }) {
            Divider()
            if active.isEmpty {
                Text("Nothing to log yet. Add a delivery or help to see it here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minHeight: 56, alignment: .leading)
            } else {
                Text("\(active.count) active \(active.count == 1 ? "item" : "items") in the household.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minHeight: 56, alignment: .leading)
            }
        } else if let error = state.error {
            Divider()
            Text(error.message)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .frame(minHeight: 56, alignment: .leading)
        }
    }
}
