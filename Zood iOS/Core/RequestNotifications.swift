import Foundation
import UserNotifications

/// One generic notification represents the pending inbox, with no names or locations on the lock screen.
@MainActor enum RequestNotifications {
    static let identifier = "amidst.friend-requests"

    static func show() {
        let content = UNMutableNotificationContent()
        content.title = "Amidst"
        content.body = String(localized: "You have a new friend request.")
        content.threadIdentifier = identifier
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
