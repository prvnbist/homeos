import HomeOSCore
import SwiftUI

/// Recurring help for a month: days present, days absent (with dates), extra visits and
/// the amount. Tap a scheduled day to mark it absent (or undo); tap an unscheduled day to
/// log an extra visit. Per-unit help (press-wala) logs a count per visit instead.
struct HelpMonthView: View {
    let entityId: UUID

    var body: some View {
        EntityMonthView(entityId: entityId) { entity, summary in
            if entity.billing == .perMonth || entity.billing == .perVisit {
                Section {
                    LabeledContent("Days present", value: "\(summary.presentDays.count)")
                    LabeledContent("Days absent") {
                        Text(summary.absentDays.isEmpty ? "None" : dates(summary.absentDays))
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Extra visits") {
                        Text(summary.extraVisits.isEmpty ? "None" : dates(summary.extraVisits))
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Attendance")
                } footer: {
                    Text("Present on every scheduled day unless marked absent. Tap a day below to change it, or an unscheduled day to log an extra visit.")
                }
            }
            Section {
                if entity.billing == .perMonth {
                    LabeledContent("Proration", value: entity.prorate ? "By days" : "Off")
                }
                LabeledContent("Deductions", value: "None")
            } header: {
                Text("Pay")
            } footer: {
                if entity.billing == .perMonth {
                    Text(entity.prorate
                         ? "A salary change, joining or leaving mid-month is split by days."
                         : "A salary change applies from the next month.")
                }
            }
        }
    }

    private func dates(_ days: [LocalDate]) -> String {
        days.map { String($0.day) }.joined(separator: ", ")
    }
}
