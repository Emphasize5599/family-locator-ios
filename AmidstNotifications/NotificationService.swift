import UserNotifications

/// Turns the relay's placeholder push ("New activity in Amidst") into a specific notification that names the friend.
///
/// The push carries the friend's message exactly as they put it in this account's Zood inbox: end-to-end encrypted.
/// This extension opens it on this iPhone with the account's secret key (shared with the app through the Keychain),
/// then words it with FriendNotificationText, the same text the app uses. Nothing readable passes through the
/// relay or Apple. If the message can't be read, the notification still says who it's from when that's known.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var best: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return contentHandler(request.content)
        }
        best = content
        Task {
            await Self.rewrite(content)
            self.finish()
        }
    }

    override func serviceExtensionTimeWillExpire() {
        finish() // whatever we have by now; at worst the relay's placeholder
    }

    private func finish() {
        guard let handler = contentHandler, let best else { return }
        contentHandler = nil
        handler(best)
    }

    private static func rewrite(_ content: UNMutableNotificationContent) async {
        guard let amidst = content.userInfo["amidst"] as? [String: Any],
              let sender = (amidst["senderId"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let credentials = CredentialStore.load() else { return }
        if SharedContainer.blockedUserIDs.contains(sender) {
            // Can't drop a push without Apple's filtering entitlement; an empty, silent one isn't shown.
            content.title = ""
            content.body = ""
            content.sound = nil
            return
        }
        let local = LocalDataStore.load()
        let friend = local.friends[sender]
        var user = friend?.user ?? local.users[sender]
        if user == nil, let info = try? await OscarAPI(accessToken: credentials.accessToken).user(id: sender) {
            user = ZoodUser(userID: sender, username: info.username, publicKey: info.publicKey)
        }
        guard let user else { return apply(.fallback(from: nil), to: content) }

        var comm: UserComm?
        var messageNonce: Data?
        if let envelope = amidst["envelope"] as? [String: Any],
           let cipher = (envelope["cipherText"] as? String).flatMap({ Data(base64Encoded: $0) }),
           let nonce = (envelope["nonce"] as? String).flatMap({ Data(base64Encoded: $0) }),
           let plain = try? Crypto.boxOpen(cipher, nonce: nonce, senderPublicKey: user.publicKey,
                                           receiverSecretKey: credentials.keyPair.secretKey),
           let decoded = try? ZoodJSON.decoder.decode(UserComm.self, from: plain), decoded.isValid {
            comm = decoded
            messageNonce = nonce
        }
        // Friends go by the name this phone shows; strangers by the nickname they sent, else @username.
        let name = friend?.displayName ?? Nickname.normalized(comm?.nickname) ?? "@\(user.username)"
        guard let comm else { return apply(.fallback(from: name), to: content) }
        guard let text = FriendNotificationText.forMessage(comm, from: name, isFriend: friend != nil) else {
            return apply(.fallback(from: name), to: content)
        }
        if text.thread == .requests, let messageNonce { SharedContainer.recordAnnounced([messageNonce]) }
        apply(text, to: content)
    }

    private static func apply(_ text: FriendNotificationText, to content: UNMutableNotificationContent) {
        content.title = text.title
        content.body = text.body
        content.threadIdentifier = text.thread.rawValue
    }
}
