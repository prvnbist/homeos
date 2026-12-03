import SwiftUI

/// Household help (maid, cook, …). Built out in Phase 04.
struct HelpView: View {
    var body: some View {
        EntityListView(
            kind: .help,
            title: "Help",
            emptyMessage: "No help set up.",
            comingIn: "Attendance arrives in Phase 04."
        )
    }
}
