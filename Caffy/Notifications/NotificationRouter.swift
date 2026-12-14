import Foundation
import Observation
import UserNotifications

/// Receives taps on Caffy's notifications and says which era to open.
/// `ContentView` watches `pendingEraID` and opens that era's card.
///
/// Set as the notification centre's delegate as Caffy launches
/// (`CaffyApp.init`), so a tap that launches Caffy isn't missed.
@Observable
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    /// The `userInfo` key holding the era's id.
    nonisolated static let eraIDKey = "eraID"

    /// The era a tapped notification is about, until it's been opened.
    var pendingEraID: String?

    // The completion-handler forms, not the `async` ones: iOS requires the
    // handler on the main thread, and an `async` method's handler is called
    // from a background thread, which crashes ("Call must be made on main
    // thread").

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let eraID = response.notification.request.content.userInfo[Self.eraIDKey] as? String
        Self.onMain {
            self.pendingEraID = eraID
            completionHandler()
        }
    }

    /// While Caffy is open, its notifications stay quiet: the user is
    /// already here. DEBUG previews show anyway.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let options: UNNotificationPresentationOptions =
            EraNotifications.isPreview(notification.request.identifier) ? [.banner, .sound] : []
        Self.onMain { completionHandler(options) }
    }

    /// Runs `work` on the main thread: right away if already there (iOS
    /// calls the delegate there), otherwise as soon as it can.
    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
