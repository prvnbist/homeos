import Foundation
import UserNotifications

/// Which reminders one member gets on this phone, and when the evening nudge fires.
/// Stored on-device in UserDefaults, keyed by member id, so each member who signs in
/// here keeps their own choices.
nonisolated struct NotificationSettings: Codable, Equatable, Sendable {
    /// "Did milk come today?" in the evening, only if today isn't logged.
    var dailyNudge = true
    /// 3 days before each renewal, and on the day.
    var renewals = true
    /// On the 1st: last month's bill for each delivery and help.
    var monthEnd = true
    /// The nudge time, India time. Defaults to 8 PM.
    var nudgeHour = 20
    var nudgeMinute = 0

    static func key(for memberId: UUID) -> String {
        "reminders.\(memberId.uuidString.lowercased())"
    }

    static func load(for memberId: UUID, from defaults: UserDefaults = .standard) -> NotificationSettings {
        guard let data = defaults.data(forKey: key(for: memberId)),
              let settings = try? JSONDecoder().decode(NotificationSettings.self, from: data)
        else { return NotificationSettings() }
        return settings
    }

    func save(for memberId: UUID, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(for: memberId))
    }
}

/// Asking for notification permission, and what was answered.
enum NotificationPermission {
    enum Status: Equatable {
        case notAsked, allowed, denied
    }

    static func status() async -> Status {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        @unknown default: .denied
        }
    }

    /// Shows the system prompt once: only while the member hasn't answered it. Returns
    /// whether reminders may be shown.
    @discardableResult
    static func requestIfNotAsked() async -> Bool {
        switch await status() {
        case .allowed: return true
        case .denied: return false
        case .notAsked:
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            return granted
        }
    }
}
