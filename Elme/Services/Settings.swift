import Foundation
import UserNotifications

enum SettingsKey {
    static let dailyMinutes = "dailyMinutes"
    static let reminderEnabled = "reminderEnabled"
    static let reminderTime = "reminderTime"
    static let claudeModel = "claudeModel"
    static let geminiModel = "geminiModel"
    static let aiProvider = "aiProvider"
    static let lastWordGeneration = "lastWordGeneration"
    static let geminiModelList = "geminiModelList"
    static let seeded = "seededV1"
}

enum DailyBudget {
    static let options = [5, 10, 15]
    static let defaultMinutes = 10
}

/// Napi emlékeztető helyi értesítéssel.
enum Reminder {
    private static let identifier = "daily-training"

    /// Alapértelmezett időpont: 8:00, a mai napon (csak az óra és a perc számít).
    static var defaultTime: Double {
        let date = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
        return date.timeIntervalSinceReferenceDate
    }

    static func schedule(at time: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }

        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "Napi tréning"
        content.body = "Pár perc, és a mai szavak a helyükre kerülnek."
        content.sound = .default

        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
