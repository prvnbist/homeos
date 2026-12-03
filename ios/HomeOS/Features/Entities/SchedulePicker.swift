import HomeOSCore
import SwiftUI

/// Picks a schedule: none, daily, chosen weekdays, monthly, every N months or yearly,
/// plus the date it starts on (or next renews on).
struct SchedulePicker: View {
    @Binding var schedule: ScheduleTemplate
    @Binding var start: LocalDate
    var allowsNone = true
    /// "Starts on" for deliveries and help; "Next renewal" for subscriptions.
    var startLabel = "Starts on"

    private enum Kind: String, CaseIterable, Identifiable {
        case none, daily, weekdays, monthly, everyMonths, yearly
        var id: Self { self }

        var title: String {
            switch self {
            case .none: "No schedule"
            case .daily: "Daily"
            case .weekdays: "Chosen days"
            case .monthly: "Monthly"
            case .everyMonths: "Every few months"
            case .yearly: "Yearly"
            }
        }
    }

    private var kind: Binding<Kind> {
        Binding {
            switch schedule {
            case .none, .custom: .none
            case .daily: .daily
            case .weekdays: .weekdays
            case .monthly: .monthly
            case .everyMonths: .everyMonths
            case .yearly: .yearly
            }
        } set: { kind in
            switch kind {
            case .none: schedule = .none
            case .daily: schedule = .daily
            case .weekdays: schedule = .weekdays(ScheduleTemplate.mondayToSaturday)
            case .monthly: schedule = .monthly
            case .everyMonths: schedule = .everyMonths(3)
            case .yearly: schedule = .yearly
            }
        }
    }

    var body: some View {
        if case .custom = schedule {
            LabeledContent("Schedule", value: "Custom rule (kept as it is)")
        } else {
            Picker("Repeats", selection: kind) {
                ForEach(Kind.allCases.filter { allowsNone || $0 != .none }) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .accessibilityIdentifier("entity.schedule")
        }

        if case .weekdays(let days) = schedule {
            WeekdayChips(selection: Binding(
                get: { days },
                set: { schedule = .weekdays($0) }
            ))
        }

        if case .everyMonths(let n) = schedule {
            Stepper("Every \(n) months", value: Binding(
                get: { n },
                set: { schedule = .everyMonths($0) }
            ), in: 2...24)
        }

        if schedule != .none {
            LocalDatePicker(title: startLabel, date: $start)
        }
    }
}

/// Seven toggles, Monday first.
struct WeekdayChips: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Weekday.allCases, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(String(day.shortName.prefix(2)))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? Color.white : Theme.accent)
                        .background(on ? Theme.accent : Theme.accentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.shortName)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// A date picker that works in household dates.
struct LocalDatePicker: View {
    let title: String
    @Binding var date: LocalDate
    var range: ClosedRange<LocalDate>?

    var body: some View {
        let binding = Binding<Date>(get: { date.date }, set: { date = LocalDate($0) })
        Group {
            if let range {
                DatePicker(title, selection: binding, in: range.lowerBound.date...range.upperBound.date,
                           displayedComponents: .date)
            } else {
                DatePicker(title, selection: binding, displayedComponents: .date)
            }
        }
        .environment(\.timeZone, LocalDate.calendar.timeZone)
    }
}
