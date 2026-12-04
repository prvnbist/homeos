import HomeOSCore
import SwiftUI

/// The colour of an entity's dot, stable per entity (see `CalendarModel.colorIndex`).
enum EntityColor {
    static let palette: [Color] = [.blue, .orange, .purple, .pink, .teal, .indigo, .brown, .red, .mint, .cyan]

    static func color(for id: UUID) -> Color {
        palette[CalendarModel.colorIndex(for: id, count: palette.count)]
    }
}

/// A month of days, Monday first, with a dot per entity on each day. Tapping a day calls
/// `onSelect`.
struct MonthGrid: View {
    let month: LocalDate
    let marks: [LocalDate: [CalendarMark]]
    let entityNames: [UUID: String]
    let today: LocalDate
    let onSelect: (LocalDate) -> Void

    /// More dots than this show as "+N".
    private let maxDots = 4
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(Weekday.allCases, id: \.self) { day in
                    Text(day.shortName.prefix(1))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(CalendarModel.gridDays(month).enumerated()), id: \.offset) { _, day in
                    if let day {
                        cell(day)
                    } else {
                        Color.clear.frame(height: 52)
                    }
                }
            }
        }
    }

    private func cell(_ day: LocalDate) -> some View {
        let dayMarks = marks[day] ?? []
        let isToday = day == today
        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 4) {
                Text("\(day.day)")
                    .font(.callout.monospacedDigit().weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? Color.white : (day > today ? Theme.secondaryText : Color.primary))
                    .frame(width: 30, height: 30)
                    .background {
                        if isToday { Circle().fill(Theme.accent) }
                    }
                dots(dayMarks)
                    .frame(height: 8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText(day, dayMarks))
        .accessibilityIdentifier("calendar.day.\(day)")
    }

    private func dots(_ dayMarks: [CalendarMark]) -> some View {
        HStack(spacing: 3) {
            ForEach(dayMarks.prefix(maxDots)) { mark in
                let color = EntityColor.color(for: mark.entityId)
                Group {
                    if mark.projected {
                        Circle().strokeBorder(color, lineWidth: 1.5)
                    } else {
                        Circle().fill(color)
                    }
                }
                .frame(width: 6, height: 6)
            }
            if dayMarks.count > maxDots {
                Text("+\(dayMarks.count - maxDots)")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func accessibilityText(_ day: LocalDate, _ dayMarks: [CalendarMark]) -> String {
        var text = day.shortText(today: today)
        if day == today { text += ", today" }
        let names = dayMarks.map { mark in
            let name = entityNames[mark.entityId] ?? ""
            return mark.projected ? "\(name) due" : name
        }
        if !names.isEmpty { text += ", " + names.joined(separator: ", ") }
        return text
    }
}
