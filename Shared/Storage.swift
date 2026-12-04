import Foundation
import Security

/// Everything needed to act as a logged-in user. Lives in the Keychain, never on disk in the clear.
nonisolated struct Credentials: Codable, Sendable {
    var username: String
    var userID: Data
    var accessToken: String
    var keyPair: KeyPair
    var symmetricKey: Data
    var passwordSalt: Data
}

/// Saves and loads the signed-in account's credentials in the Keychain (the system's encrypted store),
/// so the secret key never sits in a plain file or in an iCloud/iTunes backup (`ThisDeviceOnly`).
/// Storage shared by the app and its Location Push Service Extension, which answers Live Requests while Amidst is
/// closed. Both live in Amidst's own sandbox on this iPhone; no other app can open either.
nonisolated enum SharedContainer {
    static let appGroup = "group.com.bensanzone.amidst"
    static let keychainGroup = "ZQ357M85HS.com.bensanzone.amidst.shared"

    /// Nil when the build has no App Group entitlement (for example some sideloaded installs).
    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static let liveRequestsKey = "liveRequestsEnabled"

    /// Copied here so the extension can answer a Refresh. An iPhone always sets this on. Missing means "don't answer".
    static var liveRequestsEnabled: Bool {
        get { UserDefaults(suiteName: appGroup)?.object(forKey: liveRequestsKey) as? Bool ?? false }
        set { UserDefaults(suiteName: appGroup)?.set(newValue, forKey: liveRequestsKey) }
    }

    private static let blockedKey = "blockedUserIDs"
    private static let announcedKey = "announcedRequestMessages"

    /// Who this account has blocked, copied from SafetyStore (which only the app can read) so the notification
    /// extension never names a blocked person.
    static var blockedUserIDs: Set<Data> {
        get { Set((UserDefaults(suiteName: appGroup)?.array(forKey: blockedKey) as? [Data]) ?? []) }
        set { UserDefaults(suiteName: appGroup)?.set(Array(newValue), forKey: blockedKey) }
    }

    /// Request messages a notification already named (by the extension or the app), with when, so a request isn't
    /// announced twice when the app catches up later. Entries older than a week are dropped.
    static func wasAnnounced(_ nonce: Data) -> Bool {
        let all = UserDefaults(suiteName: appGroup)?.dictionary(forKey: announcedKey) as? [String: Date] ?? [:]
        return all[nonce.base64EncodedString()].map { $0.timeIntervalSinceNow > -7 * 86400 } ?? false
    }

    static func recordAnnounced(_ nonces: [Data]) {
        guard let defaults = UserDefaults(suiteName: appGroup) else { return }
        var all = (defaults.dictionary(forKey: announcedKey) as? [String: Date] ?? [:]).filter { $0.value.timeIntervalSinceNow > -7 * 86400 }
        for nonce in nonces { all[nonce.base64EncodedString()] = Date() }
        defaults.set(all, forKey: announcedKey)
    }

    static func clearSettings() {
        for key in [liveRequestsKey, blockedKey, announcedKey] {
            UserDefaults(suiteName: appGroup)?.removeObject(forKey: key)
        }
    }
}

nonisolated enum CredentialStore {
    private static let service = "com.bensanzone.amidst.credentials"
    private static let account = "current"

    /// The saved credentials, or nil when nobody is signed in (or the Keychain item can't be read).
    /// Credentials saved by an older build (app-only Keychain group) are moved into the shared group the first
    /// time they're read, so the Location Push extension can use them too.
    static func load() -> Credentials? {
        if let data = read(group: SharedContainer.keychainGroup) {
            return try? JSONDecoder().decode(Credentials.self, from: data)
        }
        guard let data = read(group: nil),
              let credentials = try? JSONDecoder().decode(Credentials.self, from: data) else { return nil }
        try? save(credentials) // keeps the old entry if the shared group isn't available
        return credentials
    }

    private static func read(group: String?) -> Data? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    /// Replaces any saved credentials with these, in the shared Keychain group when this build has it.
    static func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        // AfterFirstUnlock so background location wakes can still read the keys while the phone is locked.
        var attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrAccessGroup as String: SharedContainer.keychainGroup,
            kSecValueData as String: data,
        ]
        // Add the new entry before removing the old one, so a failure never leaves this iPhone signed out.
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                       kSecAttrAccount as String: account,
                       kSecAttrAccessGroup as String: SharedContainer.keychainGroup] as CFDictionary)
        var status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecSuccess {
            deleteLegacy()
            return
        }
        guard status == errSecMissingEntitlement else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        // No shared Keychain group in this build: keep the app-only entry, as before.
        attributes.removeValue(forKey: kSecAttrAccessGroup as String)
        delete()
        status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    /// Removes the pre-sharing entry from the app's own Keychain group, leaving the shared one.
    private static func deleteLegacy() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                       kSecAttrAccount as String: account,
                       kSecAttrAccessGroup as String: "ZQ357M85HS.com.bensanzone.amidst"] as CFDictionary)
    }

    /// Removes the credentials from every Keychain group this build can reach (shared and app-only).
    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        while SecItemDelete(query as CFDictionary) == errSecSuccess {}
    }
}

// MARK: - Local data

nonisolated struct ZoodUser: Codable, Hashable, Sendable, Identifiable {
    var userID: Data
    var username: String
    var publicKey: Data
    var id: Data { userID }
}

nonisolated struct FriendLocation: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var time: Date
    var accuracy: Double?
    var speed: Double?
    var bearing: Double?
    var movement: String?
    var batteryLevel: Int?
    var batteryCharging: Bool?

    var isLowBattery: Bool {
        guard let batteryLevel else { return false }
        return (0...20).contains(batteryLevel) && batteryCharging == false
    }

    func isRecent(at now: Date = .now) -> Bool {
        (-60...1800).contains(now.timeIntervalSince(time))
    }
}

/// What we know about the device a friend is using. `nil` fields = never reported (stock Zood).
nonisolated struct FriendDevice: Codable, Hashable, Sendable {
    var platform: Platform?
    var liveRequests: Bool?
    var reportedAt: Date
    var locationEnabled: Bool?
}

/// A temporary share uses a separate drop box from an ongoing friend share.
nonisolated struct TemporaryFriendShare: Codable, Hashable, Sendable {
    var box: Data
    var startsAt: Date
    var endsAt: Date
    var visibleUntil: Date
    var stopped: Bool = false

    func isLive(at now: Date = .now) -> Bool { !stopped && now < endsAt }
    func canShow(at now: Date = .now) -> Bool { !stopped && now < visibleUntil }
}

nonisolated struct Friend: Codable, Hashable, Sendable, Identifiable {
    var user: ZoodUser
    /// Box we drop our location into (i.e. we share with them).
    var sendingBoxID: Data?
    /// Box they drop their location into (i.e. they share with us).
    var receivingBoxID: Data?
    var location: FriendLocation?
    var device: FriendDevice?
    var avatar: Data?
    /// A private name chosen on this account; always wins over the name the friend shares.
    var nickname: String?
    /// Their latest name received inside encrypted messages, never used as an account identifier.
    var sharedNickname: String?
    var linkedContact: LinkedContact?
    var avatarOverride: Data?
    /// Older links used their contact photo automatically.
    var useLinkedContactPhoto: Bool?
    var establishedWithoutLocation: Bool? = false
    var outgoingTemporaryShare: TemporaryFriendShare?
    var incomingTemporaryShare: TemporaryFriendShare?
    var temporaryLocation: FriendLocation?

    func forDisplay(at now: Date = .now) -> Friend {
        guard let share = incomingTemporaryShare, share.canShow(at: now),
              let temporaryLocation, location.map({ $0.time < temporaryLocation.time }) ?? true else { return self }
        var friend = self
        friend.location = temporaryLocation
        return friend
    }

    private var resolvedName: String? { nickname ?? linkedContact?.name ?? sharedNickname }
    var displaysUsername: Bool { resolvedName == nil }
    var displayName: String { resolvedName ?? "@\(user.username)" }
    var avatarName: String { resolvedName ?? user.username }
    var displayAvatar: Data? {
        avatarOverride ?? (useLinkedContactPhoto == false ? nil : linkedContact?.photo) ?? avatar
    }

    var id: Data { user.userID }
    var weShare: Bool { sendingBoxID != nil }
    var theyShare: Bool { receivingBoxID != nil }
    var theyShareLiveLocation: Bool { theyShare || incomingTemporaryShare?.isLive() == true }
    var reportsLocationDisabled: Bool { theyShare && device?.locationEnabled == false }
    var reportsLowBattery: Bool { theyShare && location?.isLowBattery == true }
    var acceptsLocationWithoutNewRequest: Bool {
        // Earlier builds saved request-only friendships as friend records with neither box.
        establishedWithoutLocation ?? (sendingBoxID == nil && receivingBoxID == nil)
    }
}

nonisolated struct LocalData: Codable, Sendable {
    var users: [Data: ZoodUser] = [:]
    var friends: [Data: Friend] = [:]
    var myNickname: String?
    var myAvatar: Data?
    var lastLocationUpload: Date?
}

/// Small JSON file, protected until first unlock. Family-sized data, so no database. It lives in the App Group
/// container shared with the Location Push extension, or in Application Support when this build has no App Group.
nonisolated enum LocalDataStore {
    private static let fileName = "amidst-data.json"

    /// Where older builds kept the file (the app's own Application Support folder).
    private static var legacyURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(fileName)
    }

    private static var url: URL {
        guard let shared = SharedContainer.directory else { return legacyURL }
        let dir = shared.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(fileName)
    }

    /// Friends, profile and cached locations from disk. A missing or unreadable file starts fresh: everything
    /// important can be restored from the encrypted backup.
    static func load() -> LocalData {
        migrateToSharedContainer()
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(LocalData.self, from: data) else { return LocalData() }
        return decoded
    }

    /// One-time move from Application Support into the shared container. The old file is removed only after the
    /// copy has been written and decoded successfully, so an interrupted move can't lose anything.
    private static func migrateToSharedContainer() {
        let fm = FileManager.default
        let target = url
        let legacy = legacyURL
        guard target != legacy, fm.fileExists(atPath: legacy.path) else { return }
        if !fm.fileExists(atPath: target.path) {
            guard let data = try? Data(contentsOf: legacy),
                  (try? JSONDecoder().decode(LocalData.self, from: data)) != nil,
                  (try? data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil,
                  let check = try? Data(contentsOf: target), check == data else { return }
        }
        try? fm.removeItem(at: legacy)
    }

    /// Writes atomically (no half-written file after a crash) and encrypted while the phone is locked until first unlock.
    static func save(_ local: LocalData) {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["ZOOD_SCREENSHOT_TOUR"] == nil else { return }
        #endif
        guard let data = try? JSONEncoder().encode(local) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func delete() {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: legacyURL)
    }
}

// Pending offers stay on this device. Blocks also travel in the encrypted account backup.
nonisolated struct PendingRequest: Codable, Identifiable, Sendable {
    var user: ZoodUser
    var boxID: Data
    var nickname: String?
    var avatar: Data?
    var requiresFreshOffer: Bool?
    var freshOfferAfter: Int64?
    var notificationNonce: Data?
    var approved: Bool?
    var id: Data { user.userID }
    var includesLocation: Bool { boxID.count == ZoodConstants.dropBoxIDLength && requiresFreshOffer != true }
    /// Their shared nickname if they sent one, otherwise "@username".
    var displayName: String { nickname ?? "@\(user.username)" }
}

nonisolated struct SafetyState: Codable, Sendable {
    var pending: [Data: PendingRequest] = [:]
    var blocked: [Data: ZoodUser] = [:]
    /// A false entry awaits delivery. Existing blocks without an entry are repaired on unblock.
    var sentBlockRemovals: [Data: Bool]?
    /// Invite links this phone has issued. Also copied into the encrypted backup so a reinstall cannot revive a used link.
    var invites: [InviteRecord]?

    var visibleRequests: [PendingRequest] {
        pending.values.filter { blocked[$0.id] == nil && $0.approved != true }
    }
}

nonisolated enum SafetyStore {
    private static let service = "com.bensanzone.amidst.safety"

    /// Pending requests and blocks for this account, kept in the Keychain so they survive reinstalls and can't
    /// be edited by other apps.
    static func load(for userID: Data) -> SafetyState {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: userID.base64EncodedString(),
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let state = try? JSONDecoder().decode(SafetyState.self, from: data) else { return SafetyState() }
        return state
    }

    /// Updates the saved safety state, creating the Keychain item the first time. Throws so a failed save of a
    /// block is reported instead of silently letting that person back in.
    static func save(_ state: SafetyState, for userID: Data) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: userID.base64EncodedString()]
        let data = try JSONEncoder().encode(state)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(attributes as CFDictionary, nil)
            guard added == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(added)) }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func delete(for userID: Data) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: userID.base64EncodedString()] as CFDictionary)
    }
}

/// Names are presentation only; account lookup and safety numbers always use the immutable username.
nonisolated enum Nickname {
    /// Cleans a display name: strips control characters (which could break layouts or hide text) and blank space,
    /// caps it at 64 characters, and treats empty as "no nickname".
    static func normalized(_ value: String?) -> String? {
        guard let value else { return nil }
        let clean = String(value.unicodeScalars.filter { $0.properties.generalCategory != .control })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : String(clean.prefix(64))
    }
}

/// Displayed @handles must paste back into account lookup without changing the server's account identity.
nonisolated enum Username {
    /// Turns what someone typed or pasted ("@Alex ") into the exact username the server expects ("alex").
    static func forLookup(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed).lowercased()
    }
}

/// Only the selected contact's name, identifier and thumbnail are retained for this account.
nonisolated struct LinkedContact: Codable, Hashable, Sendable {
    var identifier: String
    /// First and last name from the contact card (company name for business cards).
    var name: String
    /// The selected contact's framed thumbnail. Stored in the encrypted backup and never sent to the friend.
    var photo: Data?
}

/// Which friend is linked to which Contacts card, per signed-in account, so switching accounts never shows
/// another person's contact links.
nonisolated enum ContactLinkStore {
    private static func key(for account: Data) -> String {
        "linked-contacts." + account.base64EncodedString()
    }

    static func load(for account: Data) -> [Data: LinkedContact] {
        guard let data = UserDefaults.standard.data(forKey: key(for: account)) else { return [:] }
        return (try? JSONDecoder().decode([Data: LinkedContact].self, from: data)) ?? [:]
    }

    static func save(_ links: [Data: LinkedContact], for account: Data) {
        guard let data = try? JSONEncoder().encode(links) else { return }
        UserDefaults.standard.set(data, forKey: key(for: account))
    }

    static func delete(for account: Data) {
        UserDefaults.standard.removeObject(forKey: key(for: account))
    }
}
