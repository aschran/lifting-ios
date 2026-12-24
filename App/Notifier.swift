import Foundation
import UserNotifications
import WorkoutCore

@MainActor
final class Notifier {
    private let center = UNUserNotificationCenter.current()

    func ask() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    func isAllowed() async -> Bool { await center.notificationSettings().authorizationStatus == .authorized }

    /// "Rest over", when the Watch isn't there to buzz.
    func scheduleRest(_ rest: WorkoutState.Rest?, title: String, now: Date) {
        center.removePendingNotificationRequests(withIdentifiers: ["rest"])
        guard let rest, !rest.isQuiet, rest.end.timeIntervalSince(now) > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest over"
        content.body = title
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        center.add(UNNotificationRequest(identifier: "rest", content: content, trigger: UNTimeIntervalNotificationTrigger(
            timeInterval: rest.end.timeIntervalSince(now), repeats: false)))
    }

    /// At 10 in the morning on the day the photos are due.
    func schedulePhotos(_ day: CalendarDay?) {
        center.removePendingNotificationRequests(withIdentifiers: ["photos"])
        guard let day else { return }
        let parts = day.description.split(separator: "-").compactMap { Int($0) }
        let when = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 10)
        guard let date = Calendar.current.date(from: when), date > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = "Progress photos"
        content.body = "It's been 3 months. Take three: front, side and back."
        center.add(UNNotificationRequest(identifier: "photos", content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
}
