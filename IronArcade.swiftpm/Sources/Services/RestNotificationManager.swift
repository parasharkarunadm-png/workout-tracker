import Combine
import Foundation
import UserNotifications

@MainActor
final class RestNotificationManager: ObservableObject {
    static let shared = RestNotificationManager()
    static let restIdentifier = "ironarcade.rest.timer"

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private let center = UNUserNotificationCenter.current()

    private init() {
        Task {
            await refreshAuthorizationStatus()
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    /// Requests alert + sound permission only if the user hasn't been asked yet.
    /// Safely returns false when denied or restricted without throwing.
    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                await refreshAuthorizationStatus()
                return granted
            } catch {
                await refreshAuthorizationStatus()
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    /// Schedules a local rest-complete notification after `afterSeconds`.
    /// Replaces any pending rest notification and silently no-ops if permissions are denied.
    func scheduleRestNotification(afterSeconds: Int, exerciseName: String?) async {
        cancelRestNotification()
        guard afterSeconds > 0 else { return }

        let allowed = await requestAuthorizationIfNeeded()
        guard allowed else { return }

        let content = UNMutableNotificationContent()
        content.title = "Rest Complete"
        if let exerciseName, !exerciseName.isEmpty {
            content.body = "Time for your next set of \(exerciseName)."
        } else {
            content.body = "Time for your next set."
        }
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(afterSeconds),
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: Self.restIdentifier,
            content: content,
            trigger: trigger
        )

        try? await center.add(request)
    }

    func cancelRestNotification() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.restIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.restIdentifier])
    }
}
