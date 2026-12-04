import Foundation

/// The words of every notification Amidst shows about a friend. Each one names the person (their nickname if we know
/// one, otherwise their @username) and says exactly what happened, never a generic "new activity".
///
/// Used by the app (local notifications) and by the Notification Service Extension, which rewrites the relay's
/// placeholder push after decrypting the friend's message on this iPhone. Keep it in step with the events AppModel
/// handles and with Android's FriendNotifications.java: see "Notifications" in AGENTS.md.
nonisolated struct FriendNotificationText: Equatable, Sendable {
    var title: String
    var body: String
    /// Groups notifications, and tells the app what tapping one should open.
    var thread: Thread

    enum Thread: String, Sendable {
        case requests = "amidst.friend-requests"
        case activity = "amidst.friend-activity"
        case battery = "amidst.low-battery"
    }

    /// What a friend's message means for this account, given who they are to us.
    /// - Parameters:
    ///   - name: their display name (nickname, contact name, shared nickname, else @username).
    ///   - isFriend: they're already a friend on this phone.
    /// - Returns: nil for messages that never notify (location fixes, avatars, device status and so on).
    static func forMessage(_ comm: UserComm, from name: String, isFriend: Bool, now: Date = .now) -> FriendNotificationText? {
        switch comm.type {
        case .friendRequest:
            if comm.inviteToken != nil { return inviteUsed(by: name) }
            return FriendNotificationText(title: name, body: String(localized: "Sent you a friend request."), thread: .requests)
        case .locationSharingGrant:
            if comm.inviteToken != nil { return inviteUsed(by: name) }
            if isFriend {
                return FriendNotificationText(title: name, body: String(localized: "Is now sharing their location with you."),
                                              thread: .activity)
            }
            return FriendNotificationText(title: name, body: String(localized: "Wants to connect and is sharing their location with you."),
                                          thread: .requests)
        case .inviteRedemption:
            switch comm.inviteAccepted {
            case nil: return inviteUsed(by: name)
            case true?: return FriendNotificationText(title: name, body: String(localized: "Confirmed your invite. You’re now connected."),
                                                      thread: .activity)
            case false?: return FriendNotificationText(title: name, body: String(localized: "This invite link can’t be used anymore. Ask for a new one."),
                                                       thread: .activity)
            }
        case .temporarySharingGrant:
            guard let end = comm.temporaryEndsAt else { return nil }
            let until = Date(timeIntervalSince1970: Double(end) / 1000).formatted(date: .omitted, time: .shortened)
            return FriendNotificationText(title: name, body: String(localized: "Is sharing their location with you until \(until)."),
                                          thread: .activity)
        case .temporarySharingStop:
            return FriendNotificationText(title: name, body: String(localized: "Stopped sharing their location early."), thread: .activity)
        default:
            return nil
        }
    }

    static func inviteUsed(by name: String) -> FriendNotificationText {
        FriendNotificationText(title: name, body: String(localized: "Accepted your invite. You’re now connected."), thread: .activity)
    }

    /// Several new requests at once, from the app's background catch-up.
    static func requests(from names: [String]) -> FriendNotificationText {
        guard let first = names.first else {
            return FriendNotificationText(title: "Amidst", body: String(localized: "You have a new friend request."), thread: .requests)
        }
        if names.count == 1 {
            return FriendNotificationText(title: first, body: String(localized: "Sent you a friend request."), thread: .requests)
        }
        return FriendNotificationText(title: String(localized: "Friend requests"),
                                      body: String(localized: "\(first) and \(names.count - 1) more sent you friend requests."),
                                      thread: .requests)
    }

    static func lowBattery(_ name: String, level: Int) -> FriendNotificationText {
        FriendNotificationText(title: String(localized: "Low battery"),
                               body: String(localized: "\(name)’s phone is at \(level)% and not charging."), thread: .battery)
    }

    /// When the message couldn't be read (too big for a push, or no network): still say who it's from.
    static func fallback(from name: String?) -> FriendNotificationText {
        FriendNotificationText(title: name ?? "Amidst",
                               body: name == nil ? String(localized: "A friend sent you something. Open Amidst to see it.")
                                                 : String(localized: "Sent you something. Open Amidst to see it."),
                               thread: .activity)
    }
}
