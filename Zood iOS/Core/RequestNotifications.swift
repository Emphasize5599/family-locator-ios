import Foundation
import UserNotifications

/// Local notifications for friend requests the app finds while catching up in the background. A request the
/// notification extension already announced from its push isn't announced again.
@MainActor enum RequestNotifications {
    static let identifier = FriendNotificationText.Thread.requests.rawValue

    static func show(_ requests: [PendingRequest]) {
        let fresh = requests.filter { $0.notificationNonce.map { !SharedContainer.wasAnnounced($0) } ?? true }
        guard !fresh.isEmpty else { return }
        SharedContainer.recordAnnounced(fresh.compactMap(\.notificationNonce))
        let text = FriendNotificationText.requests(from: fresh.map(\.displayName))
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.threadIdentifier = text.thread.rawValue
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier + "." + UUID().uuidString,
                                                                     content: content, trigger: nil))
    }

    /// Nothing is pending any more: remove every request notification, including the ones from pushes.
    static func clear() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.getDeliveredNotifications { delivered in
            let ids = delivered.filter { $0.request.content.threadIdentifier == identifier || $0.request.identifier == identifier }
                .map(\.request.identifier)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
    }
}
