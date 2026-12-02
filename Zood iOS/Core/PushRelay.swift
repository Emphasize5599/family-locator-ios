import CoreLocation
import CryptoKit
import Foundation

/// How this iPhone hears about new activity while Amidst isn't open. Chosen per device in Settings.
enum NotificationDelivery: String, CaseIterable, Identifiable, Sendable {
    /// Apple Push through the Amidst notification relay: instant.
    case fast
    /// Never contacts the relay; Amidst catches up when iOS gives it background time.
    case `private`

    var id: String { rawValue }
    var title: String {
        switch self {
        case .fast: return String(localized: "Fast")
        case .private: return String(localized: "Private")
        }
    }

    static let storageKey = "notificationDelivery"
    static var current: NotificationDelivery {
        get { UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .fast }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: storageKey) }
    }
}

/// Client for the Amidst push relay (Docs/PUSH_RELAY.md). The relay only rings the doorbell: Zood still stores and
/// delivers every message. Each request is proven with this account's Zood key (a `crypto_box` to the relay's
/// published key), so no password or Zood access token ever reaches the relay.
@MainActor final class PushRelay {
    static let baseURL = URL(string: "https://amidst.sanzone.net")!
    private static let relayKeyKey = "pushRelayPublicKey"
    private static let relayKeyDateKey = "pushRelayPublicKeyDate"
    private static let deviceIDKey = "pushDeviceID"
    private static let registeredKey = "pushRegistration"

    /// The latest APNs token from iOS (set by the app delegate).
    var apnsToken: Data?
    /// The location push token, while Live Requests is on (see AmidstLocationPush).
    private(set) var locationToken: Data?
    private let locationManager = CLLocationManager()
    private var monitoringLocationPushes = false

    /// Starts location pushes, so the Location Push extension can answer Live Requests while Amidst is closed.
    /// `onToken` runs when iOS hands over a new token. Needs the Location Push entitlement; without it (or on
    /// a simulator) iOS returns an error and Live Requests fall back to an ordinary background push.
    func startLocationPushes(onToken: @escaping () -> Void) {
        guard !monitoringLocationPushes else { return }
        monitoringLocationPushes = true
        locationManager.startMonitoringLocationPushes { [weak self] token, _ in
            DispatchQueue.main.async {
                guard let self, let token, token != self.locationToken else { return }
                self.locationToken = token
                onToken()
            }
        }
    }

    func stopLocationPushes() {
        guard monitoringLocationPushes else { return }
        monitoringLocationPushes = false
        locationManager.stopMonitoringLocationPushes()
        locationToken = nil
    }

    /// Debug builds from Xcode use Apple's sandbox; TestFlight and the App Store use production.
    static var environment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    /// A random ID for this installation, so one account can have several phones registered.
    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceIDKey) { return id }
        let id = Crypto.randomBytes(16).hexString
        UserDefaults.standard.set(id, forKey: deviceIDKey)
        return id
    }

    // MARK: Registration

    /// Registers (Fast) or removes (Private) this iPhone with the relay. Cheap to call often: it skips the network
    /// when nothing changed since the last successful registration.
    func sync(_ credentials: Credentials) async {
        if NotificationDelivery.current == .private {
            await unregister(credentials)
            return
        }
        guard let token = apnsToken else { return }
        var body: [String: String] = ["service": "apns", "token": token.hexString, "environment": Self.environment]
        if let locationToken { body["locationToken"] = locationToken.hexString }
        let signature = "\(credentials.userID.hexString) \(Self.deviceID) \(body.sorted { $0.key < $1.key })"
        guard UserDefaults.standard.string(forKey: Self.registeredKey) != signature else { return }
        let path = "/v1/users/\(credentials.userID.hexString)/devices/\(Self.deviceID)"
        if (try? await send("PUT", path, body: body, credentials: credentials)) == 204 {
            UserDefaults.standard.set(signature, forKey: Self.registeredKey)
        }
    }

    /// Removes this iPhone from the relay (Private mode, log out, account deletion).
    func unregister(_ credentials: Credentials) async {
        guard UserDefaults.standard.string(forKey: Self.registeredKey) != nil else { return }
        let path = "/v1/users/\(credentials.userID.hexString)/devices/\(Self.deviceID)"
        if let status = try? await send("DELETE", path, body: nil as [String: String]?, credentials: credentials),
           status == 204 || status == 404 {
            UserDefaults.standard.removeObject(forKey: Self.registeredKey)
        }
    }

    // MARK: Waking friends

    /// Which outgoing messages should wake the recipient's phone, and how.
    static func wakeKind(for type: CommType) -> String? {
        switch type {
        case .locationUpdateRequest: return "live-request"
        case .friendRequest, .locationSharingGrant, .inviteRedemption, .temporarySharingGrant, .temporarySharingStop: return "message"
        default: return nil
        }
    }

    /// Asks the relay to wake a friend's phones after a message was delivered to their Zood inbox. Best effort:
    /// the message is already safely in Zood, so a failure here only means the friend hears about it later.
    /// In Private mode this iPhone never contacts the relay, so it doesn't wake others either.
    func wake(_ recipient: Data, kind: String, envelope: EncryptedData?, credentials: Credentials) async {
        guard NotificationDelivery.current == .fast else { return }
        struct Envelope: Encodable { var cipherText: Data; var nonce: Data; var sentDate: Int64 }
        struct Wake: Encodable { var kind: String; var envelope: Envelope? }
        let body = Wake(kind: kind, envelope: envelope.map {
            Envelope(cipherText: $0.cipherText, nonce: $0.nonce, sentDate: Int64(Date().timeIntervalSince1970))
        })
        _ = try? await send("POST", "/v1/users/\(recipient.hexString)/wake", body: body, credentials: credentials)
    }

    // MARK: Signed requests

    private func relayPublicKey() async throws -> Data {
        let defaults = UserDefaults.standard
        if let key = defaults.data(forKey: Self.relayKeyKey),
           let date = defaults.object(forKey: Self.relayKeyDateKey) as? Date, date.timeIntervalSinceNow > -7 * 86400 {
            return key
        }
        struct Info: Decodable { var publicKey: Data }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: Self.baseURL.appendingPathComponent("v1/relay"),
                                                                                timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let key = try JSONDecoder().decode(Info.self, from: data).publicKey
        guard key.count == 32 else { throw URLError(.cannotParseResponse) }
        defaults.set(key, forKey: Self.relayKeyKey)
        defaults.set(Date(), forKey: Self.relayKeyDateKey)
        return key
    }

    /// Sends one request with an `X-Amidst-Proof` and returns the HTTP status.
    private func send<Body: Encodable>(_ method: String, _ path: String, body: Body?, credentials: Credentials) async throws -> Int {
        let json = try body.map { try JSONEncoder().encode($0) } ?? Data()
        var request = URLRequest(url: URL(string: path, relativeTo: Self.baseURL)!, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body == nil ? nil : json
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(credentials.userID.hexString, forHTTPHeaderField: "X-Amidst-User")
        request.setValue(try await proof(method, path, json, credentials), forHTTPHeaderField: "X-Amidst-Proof")
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { // the relay may have rotated its key; fetch it again next time
            UserDefaults.standard.removeObject(forKey: Self.relayKeyDateKey)
        }
        return status
    }

    /// `crypto_box` of "<METHOD> <path> <unix seconds> <base64 sha256(body)> <base64 random id>" to the relay's key.
    private func proof(_ method: String, _ path: String, _ body: Data, _ credentials: Credentials) async throws -> String {
        let statement = [method, path, String(Int(Date().timeIntervalSince1970)),
                         Data(SHA256.hash(data: body)).base64EncodedString(), Crypto.randomBytes(16).base64EncodedString()]
            .joined(separator: " ")
        let boxed = try Crypto.box(Data(statement.utf8), receiverPublicKey: try await relayPublicKey(),
                                   senderSecretKey: credentials.keyPair.secretKey)
        return boxed.nonce.base64EncodedString() + "." + boxed.cipherText.base64EncodedString()
    }
}
