import SwiftUI

/// Only Debug builds accept tour launch flags. No live credentials or backend session is used.
enum ScreenshotTour {
    #if DEBUG
    static var sceneOverride: String?
    #endif
    static var scene: String? {
        #if DEBUG
        sceneOverride ?? ProcessInfo.processInfo.environment["ZOOD_SCREENSHOT_TOUR"]
        #else
        nil
        #endif
    }
    static var isEnabled: Bool { scene != nil }
    static var isStoreScene: Bool {
        #if DEBUG
        scene.flatMap(StoreTourScene.init(scene:)) != nil
        #else
        false
        #endif
    }

    #if DEBUG
    static let friend = Friend(
        user: ZoodUser(userID: Data(repeating: 2, count: 16), username: "alexdemo", publicKey: Data(repeating: 2, count: 32)),
        sendingBoxID: Data(repeating: 3, count: 16), receivingBoxID: Data(repeating: 4, count: 16),
        location: FriendLocation(latitude: 37.8199, longitude: -122.4783, time: Date(), accuracy: 25,
                                 movement: "stationary", batteryLevel: 82, batteryCharging: false),
        device: FriendDevice(platform: .android, liveRequests: true, reportedAt: Date()))
    static let requester = ZoodUser(userID: Data(repeating: 5, count: 16), username: "taylordemo", publicKey: Data(repeating: 5, count: 32))
    static let blocked = ZoodUser(userID: Data(repeating: 6, count: 16), username: "blockeddemo", publicKey: Data(repeating: 6, count: 32))
    static let credentials = Credentials(username: "familydemo", userID: Data(repeating: 1, count: 16), accessToken: "offline-demo",
        keyPair: KeyPair(publicKey: Data(repeating: 1, count: 32), secretKey: Data(repeating: 0, count: 32)),
        symmetricKey: Data(repeating: 0, count: 32), passwordSalt: Data(repeating: 0, count: 16))

    static func storePortrait(_ name: String) -> Data? {
        switch name {
            case "Amelia": return Data(base64Encoded: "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")
            case "Jonah": return Data(base64Encoded: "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")
            case "Sam": return Data(base64Encoded: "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")
            case "Lucia Ortiz": return Data(base64Encoded: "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")
            default: return nil
        }
    }

    /// A deliberately non-square test photo: a blue square with a yellow circle, plus red/green bands outside
    /// it (above and below when tall, left and right when wide). Framed correctly, only the square shows.
    static func framingTestPhoto(tall: Bool) -> Data? {
        let square: CGFloat = 120, band: CGFloat = 90
        let size = tall ? CGSize(width: square, height: square + 2 * band) : CGSize(width: square + 2 * band, height: square)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemRed.setFill()
            context.fill(tall ? CGRect(x: 0, y: 0, width: square, height: band) : CGRect(x: 0, y: 0, width: band, height: square))
            UIColor.systemGreen.setFill()
            context.fill(tall ? CGRect(x: 0, y: band + square, width: square, height: band) : CGRect(x: band + square, y: 0, width: band, height: square))
            let middle = tall ? CGRect(x: 0, y: band, width: square, height: square) : CGRect(x: band, y: 0, width: square, height: square)
            UIColor.systemBlue.setFill()
            context.fill(middle)
            UIColor.systemYellow.setFill()
            UIBezierPath(ovalIn: middle.insetBy(dx: 15, dy: 15)).fill()
        }
        return image.pngData()
    }
    #endif
}

#if DEBUG
enum StoreTourScene: String {
    case bridgeSouth = "store-bridge-south"
    case bridgeMidspan = "store-bridge-midspan"
    case bridgeNorth = "store-bridge-north"
    case centralPark = "store-central-park"
    case westminster = "store-westminster"
    case griffithPark = "store-griffith-park"
    case requests = "store-requests"

    init?(scene: String) {
        if let existing = Self(rawValue: scene) {
            self = existing
        } else if scene.hasPrefix("store-central-park-") {
            self = .centralPark
        } else if scene.hasPrefix("store-highway-") {
            self = .bridgeNorth
        } else {
            return nil
        }
    }

    var bridgeProgress: Double? {
        switch self {
        case .bridgeSouth: 0.10
        case .bridgeMidspan: 0.49
        case .bridgeNorth: 0.86
        default: nil
        }
    }

    var opensFriend: Bool { bridgeProgress != nil || self == .griffithPark }

    func friends() -> [Friend] {
        switch self {
        case .bridgeSouth, .bridgeMidspan, .bridgeNorth:
            var maya = Self.person(40, "Maya", "mayarivera", 37.8079, -122.4755, "vehicle", 71)
            maya.location = bridgeLocation(elapsed: 0, now: .now)
            return [maya,
                    Self.person(41, "Nina", "ninareed", 37.8078, -122.4771, "walking", 84),
                    Self.person(42, "Sam", "samlee", 37.8310, -122.4811, "stationary", 56)]
        case .centralPark, .requests:
            return [Self.person(40, "Amelia", "ameliachen", 40.7735, -73.9706, "walking", 83),
                    Self.person(41, "Jonah", "jonahlee", 40.7750, -73.9725, "running", 62),
                    Self.person(42, "Sam", "samreed", 40.7714, -73.9748, "stationary", 47)]
        case .westminster:
            return [Self.person(40, "Ellie", "ellieshah", 51.5008, -0.1227, "walking", 72),
                    Self.person(41, "Jamie", "jamiepark", 51.5032, -0.1197, "stationary", 65),
                    Self.person(42, "Robin", "robinchen", 51.5017, -0.1255, "cycling", 91)]
        case .griffithPark:
            return [Self.person(40, "Avery", "averynavarro", 34.1183, -118.3003, "walking", 78),
                    Self.person(41, "Jordan", "jordanlee", 34.1197, -118.3016, "stationary", 55),
                    Self.person(42, "Riley", "rileypark", 34.1176, -118.2981, "walking", 92)]
        }
    }

    func bridgeLocation(elapsed: TimeInterval, now: Date) -> FriendLocation? {
        guard let bridgeProgress else { return nil }
        let progress = min(1, bridgeProgress + elapsed / 100)
        return FriendLocation(latitude: 37.8120 + 0.0152 * progress,
                              longitude: -122.47803 - 0.00132 * progress,
                              time: now, accuracy: 8, speed: 17, bearing: 356,
                              movement: "vehicle", batteryLevel: 71, batteryCharging: false)
    }

    private static func person(_ seed: UInt8, _ name: String, _ username: String,
                               _ latitude: Double, _ longitude: Double, _ movement: String, _ battery: Int) -> Friend {
        var friend = ScreenshotTour.friend
        friend.user = ZoodUser(userID: Data(repeating: seed, count: 16), username: username,
                               publicKey: Data(repeating: seed, count: 32))
        friend.nickname = name
        friend.avatar = ScreenshotTour.storePortrait(name)
        friend.sendingBoxID = seed == 42 ? nil : Data(repeating: seed + 10, count: 16)
        friend.receivingBoxID = Data(repeating: seed + 20, count: 16)
        friend.location = FriendLocation(latitude: latitude, longitude: longitude,
                                         time: .now.addingTimeInterval(-Double((seed - 40) * 25)),
                                         accuracy: 12, movement: movement, batteryLevel: battery, batteryCharging: false)
        friend.device?.platform = seed == 41 ? .android : .ios
        return friend
    }
}

struct TourCaptureRequest: Codable, Equatable {
    var scene: String
    var token: String
    var largeText: Bool
}

struct ScreenshotTourView: View {
    @EnvironmentObject private var model: AppModel
    @State private var request = TourCaptureRequest(scene: ScreenshotTour.scene ?? "map", token: "startup", largeText: false)

    var body: some View {
        ScreenshotTourSceneView(request: request)
            .id(request.token)
            .dynamicTypeSize(request.largeText ? maxTextSize : .large)
            .allowsHitTesting(ProcessInfo.processInfo.environment["ZOOD_TOUR_INTERACTIVE"] == "1")
            .task {
                let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour-request.json")
                while !Task.isCancelled {
                    if let data = try? Data(contentsOf: file),
                       let next = try? JSONDecoder().decode(TourCaptureRequest.self, from: data), next != request {
                        ScreenshotTour.sceneOverride = next.scene
                        model.configureTourScene(next.scene)
                        request = next
                    }
                    do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
                }
            }
    }
}

private struct ScreenshotTourSceneView: View {
    @EnvironmentObject private var model: AppModel
    let request: TourCaptureRequest
    @State private var showingSheet = false
    @State private var sheetAppeared = false
    private var scene: String { request.scene }
    private var showcaseStep: String { String(scene.split(separator: "-").last ?? "") }

    var body: some View {
        ZStack {
            if scene == "onboarding" { WelcomeTourView() }
            else if scene == "permissions" { PermissionSetupView(onBack: {}, onContinue: {}) }
            else if scene == "sharing-overview" { CompatNavigationStack { SharingOverview() } }
            else if scene == StoreSearchArtwork.scene { StoreSearchArtwork().id(request.token) }
            else if let gallery = StoreGalleryView(scene: scene) { gallery.id(request.token) }
            else { MainView().id(request.token) }
        }
        .sheet(isPresented: $showingSheet) {
            sheetContent
                .dynamicTypeSize(request.largeText ? maxTextSize : .large)
                .id(request.token)
                .onAppear { sheetAppeared = true }
        }
        .task(id: request.token) {
            showingSheet = false
            sheetAppeared = false
            do { try await Task.sleep(nanoseconds: 450_000_000) } catch { return }
            let needsSheet = StoreTourScene(scene: scene).map { $0 == .requests || ["requests", "invite", "timed", "wheel", "duration"].contains(showcaseStep) } ??
                !["map", "map-many-friends", "map-folders", "map-folders-open", "map-folders-open-long", "map-folders-open-medium", "map-folders-open-rename", "friend-overlap", "friend", "friend-status", "friend-temporary-active", "sharing-overview", "friend-short-name", "friend-two-line-name", "friend-long-name", "friend-updated", "friend-unsupported", "friend-contact-photo", "friend-nickname", "friend-nickname-scroll", "onboarding", "permissions"].contains(scene)
            showingSheet = needsSheet
            if needsSheet {
                for _ in 0..<50 {
                    if sheetAppeared { break }
                    do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
                }
                guard sheetAppeared else { return }
            }
            // The cover embeds a live map, so give its tiles longer to load.
            let delay: UInt64 = (scene == StoreSearchArtwork.scene || StoreGalleryView(scene: scene)?.panel == 1) ? 12_000_000_000
                : ScreenshotTour.isStoreScene ? 4_000_000_000 : 1_500_000_000
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            let ready = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour-ready.txt")
            try? request.token.write(to: ready, atomically: true, encoding: .utf8)
        }
        .task(id: request.token) {
            if let scenario = StoreTourScene(scene: scene) {
                await model.simulateBridgeDrive(scenario, scene: scene)
            }
        }
    }

    @ViewBuilder private var sheetContent: some View {
        if ScreenshotTour.isStoreScene && showcaseStep == "requests" {
            RequestsView()
        } else if ScreenshotTour.isStoreScene && ["timed", "wheel", "duration"].contains(showcaseStep) {
            TimedShareView(showsPicker: showcaseStep != "timed",
                           pickerMode: showcaseStep == "duration" ? .duration : .endTime)
        } else if ScreenshotTour.isStoreScene && showcaseStep == "invite" {
            AddFriendView(preview: ZoodUser(userID: Data(repeating: 46, count: 16), username: "marisolchen",
                                          publicKey: Data(repeating: 46, count: 32)))
        } else {
            switch scene {
            case "friend-temporary-share", "friend-temporary-share-selected":
                if let friend = model.friends.first {
                    TemporaryFriendShareEditor(friend: friend, initialEnd: scene.hasSuffix("-selected")
                                               ? Date().addingTimeInterval(1800) : nil)
                }
            case "add-friend": AddFriendView()
            case "add-friend-share": AddFriendView(preview: ScreenshotTour.requester)
            case "account", "profile-nickname": CompatNavigationStack { AccountView(onLogOut: {}) }
            case "requests", "requests-empty", "store-requests": RequestsView()
            case "safety-number": SafetyNumberView(friend: ScreenshotTour.friend)
            case "timed-share": TimedShareView()
            case "timed-share-end-time", "timed-share-duration":
                TimedShareView(showsPicker: true, pickerMode: scene.hasSuffix("duration") ? .duration : .endTime)
            case "invite-modes": InviteModeView()
            case "linked-contact":
                if let friend = model.friends.first { ContactLinkView(friendID: friend.id) }
            case "friend-photo":
                if let friend = model.friends.first { FriendPhotoView(friendID: friend.id) }
            case "settings", "settings-support", "settings-nickname", "settings-permissions": SettingsView()
            case "notices": CompatNavigationStack { NoticesView() }
            case "avatar-crop":
                if let data = ScreenshotTour.framingTestPhoto(tall: true), let image = UIImage(data: data) {
                    AvatarCropView(image: image, onChoose: { _ in }, onCancel: {})
                }
            case "blocked-users", "blocked-empty": CompatNavigationStack { BlockedUsersView() }
            case "delete-account": CompatNavigationStack { DeleteAccountView() }
            default: EmptyView()
            }
        }
    }
}
#endif
