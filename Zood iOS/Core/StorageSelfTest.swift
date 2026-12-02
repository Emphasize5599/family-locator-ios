#if DEBUG
import Foundation
import Security

/// Debug-only check of the move into the shared container (App Group file + shared Keychain group).
/// Runs only when launched with AMIDST_STORAGE_SELFTEST=1 (simulator: SIMCTL_CHILD_AMIDST_STORAGE_SELFTEST=1),
/// replaces whatever account is on the device with fictional data, and writes results to tmp/storage-selftest.txt.
enum StorageSelfTest {
    static var isRequested: Bool { ProcessInfo.processInfo.environment["AMIDST_STORAGE_SELFTEST"] == "1" }

    static func run() {
        var lines: [String] = []
        func check(_ name: String, _ ok: Bool) { lines.append("\(ok ? "ok  " : "FAIL") \(name)") }

        // 1. Set up what an older build left behind.
        CredentialStore.delete()
        LocalDataStore.delete()
        let fake = Credentials(username: "selftest", userID: Crypto.randomBytes(16), accessToken: "test-token",
                               keyPair: KeyPair(publicKey: Crypto.randomBytes(32), secretKey: Crypto.randomBytes(32)),
                               symmetricKey: Crypto.randomBytes(32), passwordSalt: Crypto.randomBytes(16))
        let legacyGroup = "ZQ357M85HS.com.bensanzone.amidst"
        let added = SecItemAdd([kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.bensanzone.amidst.credentials",
                                kSecAttrAccount as String: "current",
                                kSecAttrAccessGroup as String: legacyGroup,
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                kSecValueData as String: try! JSONEncoder().encode(fake)] as CFDictionary, nil)
        check("legacy Keychain entry created (status \(added))", added == errSecSuccess)
        var local = LocalData()
        local.myNickname = "Self Test"
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let legacyFile = support.appendingPathComponent("amidst-data.json")
        try! JSONEncoder().encode(local).write(to: legacyFile)
        check("legacy data file created", FileManager.default.fileExists(atPath: legacyFile.path))

        // 2. Load with the new code.
        let loaded = CredentialStore.load()
        let loadedLocal = LocalDataStore.load()
        check("credentials survive the move", loaded?.userID == fake.userID && loaded?.keyPair.secretKey == fake.keyPair.secretKey)
        check("local data survives the move", loadedLocal.myNickname == "Self Test")

        // 3. Where everything ended up.
        func present(_ group: String) -> Bool {
            SecItemCopyMatching([kSecClass as String: kSecClassGenericPassword,
                                 kSecAttrService as String: "com.bensanzone.amidst.credentials",
                                 kSecAttrAccount as String: "current", kSecAttrAccessGroup as String: group] as CFDictionary, nil) == errSecSuccess
        }
        check("credentials now in the shared Keychain group", present(SharedContainer.keychainGroup))
        check("old app-only Keychain entry removed", !present(legacyGroup))
        let sharedFile = SharedContainer.directory?.appendingPathComponent("Library/Application Support/amidst-data.json")
        check("data file now in the App Group container", sharedFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        check("old data file removed", !FileManager.default.fileExists(atPath: legacyFile.path))
        check("loading again still works", CredentialStore.load()?.userID == fake.userID && LocalDataStore.load().myNickname == "Self Test")

        // 4. Log out removes everything, from both places.
        CredentialStore.delete()
        LocalDataStore.delete()
        check("log out leaves no credentials", CredentialStore.load() == nil && !present(SharedContainer.keychainGroup))
        check("log out leaves no data file", !(sharedFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false))

        let report = lines.joined(separator: "\n") + "\n" + (lines.allSatisfy { $0.hasPrefix("ok") } ? "PASSED" : "FAILED") + "\n"
        try? report.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("storage-selftest.txt"),
                          atomically: true, encoding: .utf8)
    }
}
#endif
