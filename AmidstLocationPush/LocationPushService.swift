import CoreLocation
import UIKit

/// Answers a friend's Live Request (the Refresh button) while Amidst is closed.
///
/// The relay asks Apple to deliver a location push; iOS wakes this extension on this iPhone, which does what the
/// app does for a Live Request: tell the friend it's starting, get one fix, encrypt it on the phone separately for
/// every friend we share with, drop the copies in their Zood boxes, and tell the friend it's finished. Nothing
/// leaves the phone unencrypted. It only answers friends we share with. An iPhone always leaves Live Requests on.
final class LocationPushService: NSObject, CLLocationPushServiceExtension, CLLocationManagerDelegate {
    private var completion: (() -> Void)?
    private var manager: CLLocationManager?
    private var request: LiveRequest?

    private struct LiveRequest {
        let requester: ZoodUser
        let credentials: Credentials
        let local: LocalData
        var api: OscarAPI { OscarAPI(accessToken: credentials.accessToken) }
    }

    func didReceiveLocationPushPayload(_ payload: [String: Any], completion: @escaping () -> Void) {
        self.completion = completion
        guard let request = Self.liveRequest(from: payload) else {
            finish()
            return
        }
        self.request = request
        Task {
            try? await respond(.starting, request)
            let manager = CLLocationManager()
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyBest
            self.manager = manager
            manager.requestLocation()
        }
    }

    func serviceExtensionWillTerminate() {
        finish() // out of time; the friend's card shows no answer, as when a phone is unreachable
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, let request else { return finish() }
        Task {
            if await upload(fix, request) { try? await respond(.finished, request) }
            finish()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish()
    }

    private func finish() {
        manager?.delegate = nil
        manager = nil
        let done = completion
        completion = nil
        done?()
    }

    // MARK: - Same rules as AppModel.answerLocationRequest

    /// Who asked, if we should answer: a friend we share with, signed in, with Live Requests on.
    private static func liveRequest(from payload: [String: Any]) -> LiveRequest? {
        guard let amidst = payload["amidst"] as? [String: Any], amidst["kind"] as? String == "live-request",
              let senderID = (amidst["senderId"] as? String).flatMap({ Data(base64Encoded: $0) }),
              SharedContainer.liveRequestsEnabled,
              let credentials = CredentialStore.load() else { return nil }
        let local = LocalDataStore.load()
        guard let friend = local.friends[senderID], friend.weShare else { return nil }
        return LiveRequest(requester: friend.user, credentials: credentials, local: local)
    }

    /// Tells the requester how their Refresh is going, like the app's sendRequestResponse.
    private func respond(_ action: UpdateRequestAction, _ request: LiveRequest) async throws {
        var comm = UserComm(type: .locationUpdateRequestReceived)
        comm.locationUpdateRequestAction = action
        comm.platform = .ios
        comm.liveRequests = true
        comm.nickname = request.local.myNickname ?? ""
        let encrypted = try Crypto.box(try comm.jsonData(), receiverPublicKey: request.requester.publicKey,
                                       senderSecretKey: request.credentials.keyPair.secretKey)
        try await request.api.sendMessage(to: request.requester.userID,
                                          OutboundMessage(cipherText: encrypted.cipherText, nonce: encrypted.nonce,
                                                          urgent: true, transient: true))
    }

    /// One encrypted copy per friend we share with, like the app's upload(location:requestedBy:).
    private func upload(_ loc: CLLocation, _ request: LiveRequest) async -> Bool {
        var comm = UserComm(type: .locationInfo)
        comm.latitude = loc.coordinate.latitude
        comm.longitude = loc.coordinate.longitude
        comm.time = Int64(loc.timestamp.timeIntervalSince1970 * 1000)
        if loc.horizontalAccuracy >= 0 { comm.accuracy = Float(loc.horizontalAccuracy) }
        if loc.speed >= 0 { comm.speed = Float(loc.speed) }
        if loc.course > 0 { comm.bearing = Float(loc.course) }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        if level >= 0 { comm.batteryLevel = Int((level * 100).rounded()) }
        switch UIDevice.current.batteryState {
        case .charging, .full: comm.batteryCharging = true
        case .unplugged: comm.batteryCharging = false
        default: break
        }
        comm.platform = .ios
        comm.liveRequests = true
        comm.nickname = request.local.myNickname ?? ""
        guard let json = try? comm.jsonData() else { return false }

        var packages: [Data: EncryptedData] = [:]
        for friend in request.local.friends.values {
            guard let box = friend.sendingBoxID,
                  let pkg = try? Crypto.box(json, receiverPublicKey: friend.user.publicKey,
                                            senderSecretKey: request.credentials.keyPair.secretKey) else { continue }
            packages[box] = pkg
        }
        guard let requesterBox = request.local.friends[request.requester.userID]?.sendingBoxID,
              packages[requesterBox] != nil else { return false }
        do {
            try await request.api.dropPackages(packages)
            return true
        } catch {
            return false
        }
    }
}
