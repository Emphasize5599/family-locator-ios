import CoreLocation
import CryptoKit
import Foundation
import os

private let log = Logger(subsystem: "com.bensanzone.amidst", category: "push")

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
    private var locationMonitoringAttempt = UUID()

    /// Starts location pushes, so the Location Push extension can answer Live Requests while Amidst is closed.
    /// `onToken` runs when iOS hands over a new token. Needs the Location Push entitlement; without it (or on
    /// a simulator) iOS returns an error and Live Requests fall back to an ordinary background push.
    func startLocationPushes(onToken: @escaping () -> Void) {
        guard !monitoringLocationPushes, locationManager.authorizationStatus == .authorizedAlways else { return }
        monitoringLocationPushes = true
        let attempt = UUID()
        locationMonitoringAttempt = attempt
        locationManager.startMonitoringLocationPushes { [weak self] token, error in
            DispatchQueue.main.async {
                guard let self, self.locationMonitoringAttempt == attempt else { return }
                guard let token else {
                    log.error("location push token unavailable: \(String(describing: error), privacy: .public)")
                    self.monitoringLocationPushes = false
                    return
                }
                guard token != self.locationToken else { return }
                self.locationToken = token
                onToken()
            }
        }
    }

    func stopLocationPushes() {
        locationMonitoringAttempt = UUID()
        guard monitoringLocationPushes || locationToken != nil else { return }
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

    private static let registeredDateKey = "pushRegistrationDate"
    /// The relay stores whatever the latest PUT says, so registration requests run one at a time, in order.
    private var registrationQueue: Task<Void, Never>?

    /// Runs `work` after every registration request queued before it has finished.
    private func enqueueRegistration(_ work: @escaping @MainActor () async -> Void) async {
        let previous = registrationQueue
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        registrationQueue = task
        await task.value
    }

    /// Registers this iPhone with the relay. Cheap to call often: it skips the network when nothing changed since
    /// the last successful registration (re-sent once a day anyway, so a stale row on the relay heals itself).
    /// Requests are serialized and the body is built only when its turn comes: two overlapping syncs (the APNs
    /// token and the location push token arrive together at launch) used to race, and the relay could keep the
    /// older body without the location token while the app recorded the newer one as registered.
    func sync(_ credentials: Credentials) async {
        await enqueueRegistration { [weak self] in await self?.performSync(credentials) }
    }

    private func performSync(_ credentials: Credentials) async {
        guard let token = apnsToken else { return }
        var body: [String: String] = ["service": "apns", "token": token.hexString, "environment": Self.environment]
        if let locationToken { body["locationToken"] = locationToken.hexString }
        let signature = "\(credentials.userID.hexString) \(Self.deviceID) \(body.sorted { $0.key < $1.key })"
        let defaults = UserDefaults.standard
        if defaults.string(forKey: Self.registeredKey) == signature,
           let date = defaults.object(forKey: Self.registeredDateKey) as? Date, date.timeIntervalSinceNow > -86400 {
            return
        }
        let path = "/v1/users/\(credentials.userID.hexString)/devices/\(Self.deviceID)"
        let status = try? await send("PUT", path, body: body, credentials: credentials)
        if status == 204 {
            defaults.set(signature, forKey: Self.registeredKey)
            defaults.set(Date(), forKey: Self.registeredDateKey)
        } else {
            log.error("relay registration failed: \(status ?? -1, privacy: .public)")
        }
    }

    /// Removes this iPhone from the relay (log out or account deletion).
    func unregister(_ credentials: Credentials) async {
        await enqueueRegistration { [weak self] in
            guard let self, UserDefaults.standard.string(forKey: Self.registeredKey) != nil else { return }
            let path = "/v1/users/\(credentials.userID.hexString)/devices/\(Self.deviceID)"
            if let status = try? await self.send("DELETE", path, body: nil as [String: String]?, credentials: credentials),
               status == 204 || status == 404 {
                UserDefaults.standard.removeObject(forKey: Self.registeredKey)
                UserDefaults.standard.removeObject(forKey: Self.registeredDateKey)
            }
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
    func wake(_ recipient: Data, kind: String, envelope: EncryptedData?, credentials: Credentials) async {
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
        // The relay's host only hands GET and POST to PHP, so PUT and DELETE travel as POST with an override header.
        // The proof still signs the real method, so the header can't turn one request into another.
        if method == "PUT" || method == "DELETE" {
            request.httpMethod = "POST"
            request.setValue(method, forHTTPHeaderField: "X-HTTP-Method-Override")
            request.httpBody = json
        } else {
            request.httpMethod = method
            request.httpBody = body == nil ? nil : json
        }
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
