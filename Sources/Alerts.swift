import Foundation
import UserNotifications

/// Every notification the app sends goes through here. All of them are made on the phone.
@MainActor enum Alerts {
    private static var center: UNUserNotificationCenter { .current() }

    static func ask() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }

    static func areAllowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    static func send(_ title: String, _ body: String, id: String = UUID().uuidString) {
        add(id, title, body, nil)
    }

    static func send(_ changes: [Change], _ times: Times) {
        if let alert = changes.alert(times) { send(alert.title, alert.body) }
    }

    static func clear(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    // MARK: The watch over the watch

    private static let watch = "watch-stopped"

    /// Pushed back at every look. If the app dies, nothing pushes it back any more and it goes off.
    static func expectNextLook(within minutes: Int) {
        add(watch, "Live watch stopped", "Open RAM Roster to start it again. Until then, changes can reach you late.", UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false))
    }

    static func watchEnded() { clear(watch) }

    // MARK: Reminders

    static func plan(_ reminders: [Reminder]) async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("wake-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for (n, reminder) in reminders.enumerated() {
            let parts = Calendar.gregorian(.gmt).dateComponents([.timeZone, .year, .month, .day, .hour, .minute], from: reminder.date)
            add("wake-\(n)", reminder.title, reminder.body, UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }

    private static func add(_ id: String, _ title: String, _ body: String, _ trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

/// Shows alerts while the app is open too.
final class AlertScreen: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertScreen()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}
