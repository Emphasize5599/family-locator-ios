#if DEBUG
import Foundation

/// Exercises notification classification and message deduplication with fictional data.
enum NotificationSelfTest {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["AMIDST_NOTIFICATION_SELFTEST"] == "1"
            && ScreenshotTour.isEnabled
    }

    static func run() {
        let name = "@tourfriend"
        var results: [String] = []
        func check(_ label: String, _ passed: Bool) {
            results.append("\(passed ? "ok" : "FAIL") \(label)")
        }
        func expect(_ message: UserComm, _ thread: FriendNotificationText.Thread?, friend: Bool = false) {
            let notification = FriendNotificationText.forMessage(message, from: name, isFriend: friend)
            check("\(message.type) friend=\(friend) thread=\(String(describing: thread))",
                  notification?.thread == thread && (thread == nil || notification?.title == name))
        }

        expect(UserComm(type: .friendRequest), .requests)
        expect(UserComm(type: .locationSharingGrant), .requests)
        expect(UserComm(type: .locationSharingGrant), .activity, friend: true)
        var invitation = UserComm(type: .inviteRedemption)
        expect(invitation, .activity)
        invitation.inviteAccepted = true
        expect(invitation, .activity)
        invitation.inviteAccepted = false
        expect(invitation, .activity)
        var temporaryShare = UserComm(type: .temporarySharingGrant)
        temporaryShare.temporaryEndsAt = 1_800_000_000_000
        expect(temporaryShare, .activity)
        expect(UserComm(type: .temporarySharingStop), .activity)
        let silentTypes: [CommType] = [.locationSharingRevocation, .locationInfo, .locationUpdateRequest, .locationUpdateRequestReceived, .avatarRequest]
        for type in silentTypes {
            expect(UserComm(type: type), nil, friend: true)
        }
        check("low battery names the friend", FriendNotificationText.lowBattery(name, level: 10).body.contains(name))

        let original = Crypto.randomBytes(24)
        let reAdd = Crypto.randomBytes(24)
        SharedContainer.recordAnnounced([original])
        check("same request is deduplicated", SharedContainer.wasAnnounced(original))
        check("new request from the same person can notify", !SharedContainer.wasAnnounced(reAdd))
        SharedContainer.recordAnnounced([reAdd])
        check("re-add has its own duplicate marker", SharedContainer.wasAnnounced(reAdd))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("notification-selftest.txt")
        try? (results.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
    }
}
#endif
