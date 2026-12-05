import BackgroundTasks
import Foundation
import HomeOSCore
import UserNotifications

/// One local notification to schedule.
nonisolated struct Reminder: Equatable, Sendable {
    enum Kind: String, Sendable {
        case dailyNudge, renewal, monthEnd
    }

    /// The notification's identifier: `nudge|<date>`, `renewal|<entity>|<date>|before`
    /// or `|day`, `monthEnd|<yyyy-mm>`.
    let id: String
    let kind: Kind
    let fireAt: Date
    let title: String
    let body: String
}

/// Everything the reminders are worked out from: the latest fetched data, this member's
/// settings, and the time now.
nonisolated struct ReminderInput: Sendable {
    var entities: [EntityRecord]
    var schedules: [EntityScheduleRecord]
    var rates: [EntityRateRecord]
    /// The fetched months' entries (this month, and last month on the 1st).
    var entries: [EntryRecord]
    var settlements: [SettlementRecord]
    var settings: NotificationSettings
    var now: Date
}

/// Works out which local notifications should be pending. A pure function of the data,
/// rebuilt in full whenever the data, the settings or the day changes.
///
/// - Daily nudge, at the member's time: the per-unit deliveries and help scheduled that
///   day and not logged yet. Today's is left out once anyone has logged everything.
/// - Renewals, at 9 AM: 3 days before each renewal, and on the day, with the charge.
/// - Month-end, at 9 AM on the 1st: the month's bill for each delivery and help.
///
/// iOS keeps at most 64 pending notifications, so only the next `windowDays` are
/// scheduled and the earliest `maxPending` are kept.
nonisolated enum ReminderScheduler {
    static let windowDays = 30
    static let maxPending = 64
    /// Renewal and month-end reminders fire at 9:00 India time.
    static let morningHour = 9

    static func reminders(_ input: ReminderInput) -> [Reminder] {
        let today = LocalDate(input.now)
        let windowEnd = input.now.addingTimeInterval(TimeInterval(windowDays * 86_400))
        var result: [Reminder] = []
        if input.settings.dailyNudge { result += nudges(input, today: today) }
        if input.settings.renewals { result += renewals(input, today: today) }
        if input.settings.monthEnd { result += monthEnds(input, today: today) }
        return Array(
            result
                .filter { $0.fireAt > input.now && $0.fireAt <= windowEnd }
                .sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
                .prefix(maxPending)
        )
    }

    /// An India-time moment on a day.
    static func moment(_ day: LocalDate, hour: Int, minute: Int = 0) -> Date {
        LocalDate.calendar.date(from: DateComponents(
            year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
    }

    // MARK: Daily nudge

    /// Per-unit items are the ones that need a log: presence items count as present
    /// unless someone marks them otherwise.
    static func unlogged(_ input: ReminderInput, on day: LocalDate) -> [EntityRecord] {
        TodayModel.items(entities: input.entities, schedules: input.schedules,
                         entries: input.entries, today: day)
            .filter { $0.mode != .presence && $0.scheduled && $0.entry == nil }
            .map(\.entity)
    }

    private static func nudges(_ input: ReminderInput, today: LocalDate) -> [Reminder] {
        (0...windowDays).compactMap { offset in
            let day = today.adding(days: offset)
            let names = unlogged(input, on: day).map(\.name)
            guard !names.isEmpty else { return nil }
            return Reminder(
                id: "nudge|\(day)", kind: .dailyNudge,
                fireAt: moment(day, hour: input.settings.nudgeHour, minute: input.settings.nudgeMinute),
                title: "Log today",
                body: "Did \(listed(names)) come today?"
            )
        }
    }

    // MARK: Renewals

    private static func renewals(_ input: ReminderInput, today: LocalDate) -> [Reminder] {
        let last = today.adding(days: windowDays + 3)
        return input.entities.flatMap { entity -> [Reminder] in
            // The server's rule: no last day and not active means it never renews.
            guard entity.type == .subscription, entity.deletedAt == nil,
                  entity.endsOn != nil || entity.status == .active
            else { return [] }
            let bill = billInput(for: entity, input)
            return Renewals.upcoming(bill, from: today, count: 40)
                .filter { $0.date <= last }
                .flatMap { renewal -> [Reminder] in
                    let price = renewal.charge.map { " · \(RupeeFormatter.string(paise: $0.amountPaise, dropZeroPaise: true))" } ?? ""
                    let key = "renewal|\(entity.id.uuidString.lowercased())|\(renewal.date)"
                    return [
                        Reminder(id: "\(key)|before", kind: .renewal,
                                 fireAt: moment(renewal.date.adding(days: -3), hour: morningHour),
                                 title: "Renewal coming up",
                                 body: "\(entity.name) renews in 3 days\(price)"),
                        Reminder(id: "\(key)|day", kind: .renewal,
                                 fireAt: moment(renewal.date, hour: morningHour),
                                 title: "Renews today",
                                 body: "\(entity.name) renews today\(price)"),
                    ]
                }
        }
    }

    // MARK: Month-end

    /// This month's summary (sent on the 1st of next month), and last month's while it is
    /// still the 1st before 9 AM.
    private static func monthEnds(_ input: ReminderInput, today: LocalDate) -> [Reminder] {
        var months = [today.firstOfMonth]
        if today.day == 1 { months.insert(today.previousMonth, at: 0) }
        return months.compactMap { monthEnd(input, month: $0) }
    }

    static func monthEnd(_ input: ReminderInput, month: LocalDate) -> Reminder? {
        let lines: [String] = input.entities
            .filter { $0.type != .subscription && $0.deletedAt == nil && SettleModel.hasMonthlyBill($0.billing) }
            .sorted { ($0.type == .delivery ? 0 : 1, $0.name) < ($1.type == .delivery ? 0 : 1, $1.name) }
            .compactMap { entity in
                let settlement = input.settlements.first {
                    $0.entityId == entity.id && $0.month == month && $0.isSettled
                }
                let due = settlement?.amountDuePaise
                    ?? BillCalculator.bill(for: billInput(for: entity, input), month: month).amountPaise
                guard due > 0 else { return nil }
                return "\(entity.name) \(RupeeFormatter.string(paise: due, dropZeroPaise: true))"
            }
        guard !lines.isEmpty else { return nil }
        return Reminder(
            id: "monthEnd|\(month.description.prefix(7))", kind: .monthEnd,
            fireAt: moment(month.nextMonth, hour: morningHour),
            title: "Month-end bills",
            body: "\(month.monthName): \(lines.joined(separator: ", "))"
        )
    }

    // MARK: Helpers

    static func billInput(for entity: EntityRecord, _ input: ReminderInput) -> BillInput {
        BillInput(
            billing: entity.billing,
            unitScale: entity.unitScale,
            prorate: entity.prorate,
            endsOn: entity.endsOn,
            rates: input.rates.filter { $0.entityId == entity.id }.map(\.version),
            schedules: input.schedules.filter { $0.entityId == entity.id }.compactMap(\.version),
            entries: input.entries.filter { $0.entityId == entity.id }.map(\.core)
        )
    }

    /// "Milk", "Milk and Water can", "Milk, Bread and Water can".
    static func listed(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}

private extension LocalDate {
    /// "November".
    nonisolated var monthName: String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_IN"), calendar: LocalDate.calendar)
        style.timeZone = LocalDate.calendar.timeZone
        return date.formatted(style.month(.wide))
    }
}

// MARK: - Scheduling

/// Hands reminders to `UNUserNotificationCenter`, and schedules background app refresh.
enum ReminderCenter {
    /// The background app refresh task, listed in Info.plist.
    static let refreshTaskId = "com.homeos.app.refresh"

    /// The last replace, so replaces run one after another and the newest data is applied
    /// last (two interleaved ones could otherwise bring back a reminder just taken away).
    private static var latest: Task<Void, Never>?

    /// Replaces every pending reminder with `reminders`. With notifications not allowed,
    /// only clears them.
    static func replace(with reminders: [Reminder]) async {
        let previous = latest
        let task = Task {
            await previous?.value
            await apply(reminders)
        }
        latest = task
        await task.value
    }

    private static func apply(_ reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard await NotificationPermission.status() == .allowed else { return }
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = reminder.kind.rawValue
            var when = LocalDate.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireAt)
            when.calendar = LocalDate.calendar
            when.timeZone = LocalDate.calendar.timeZone
            let request = UNNotificationRequest(
                identifier: reminder.id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            try? await center.add(request)
        }
    }

    /// Signing out: nothing of this member's stays scheduled on the phone.
    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Asks iOS for a background refresh in about an hour; iOS picks the actual time.
    static func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        request.earliestBeginDate = .now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

extension HouseholdSession {
    /// The data the reminders read, fetched: entities and this month, plus last month on
    /// the 1st (for its month-end summary).
    func refreshForReminders() async {
        let today = LocalDate.today()
        async let entities: Void = entities.refresh()
        async let month: Void = entries.refresh(today)
        _ = await (entities, month)
        if today.day == 1 { await entries.refresh(today.previousMonth) }
    }

    /// The reminders' input from what is fetched now.
    func reminderInput(now: Date = .now) -> ReminderInput {
        let today = LocalDate.today(now: now)
        let months = [today.previousMonth, today.firstOfMonth].compactMap { entries.state(for: $0).value }
        return ReminderInput(
            entities: entities.state.value ?? [],
            schedules: entities.schedules,
            rates: entities.rates,
            entries: months.flatMap(\.entries),
            settlements: months.flatMap(\.settlements),
            settings: NotificationSettings.load(for: member.id),
            now: now
        )
    }

    /// Rebuilds the pending reminders from the latest fetched data. Skipped until the
    /// entities have loaded, so a failed fetch never clears good reminders.
    func rebuildReminders() async {
        guard entities.state.value != nil else { return }
        // On the 1st, last month's summary needs last month's entries.
        let today = LocalDate.today()
        if today.day == 1, entries.state(for: today.previousMonth).value == nil {
            await entries.refresh(today.previousMonth)
        }
        await ReminderCenter.replace(with: ReminderScheduler.reminders(reminderInput()))
    }
}
