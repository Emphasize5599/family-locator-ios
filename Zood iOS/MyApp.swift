import SwiftUI
import BackgroundTasks
import UserNotifications

/// The largest Dynamic Type size the app follows. Sheets inherit it from the root view.
let maxTextSize = DynamicTypeSize.accessibility1

/// App entry point. Creates the single shared `AppModel` (all account state and syncing) and hands it to every screen.
@main struct MyApp: App {
    @AppStorage("amidstAppearance") private var appearance: AmidstAppearance = .system
    @UIApplicationDelegateAdaptor(RefreshDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RequiredUpdateView { ContentView() }
                .environmentObject(delegate.model)
                .tint(.zoodBlue)
                .preferredColorScheme(appearance.colorScheme)
                // Text grows with the person's setting up to the first accessibility size. The largest
                // accessibility sizes pushed the map's floating cards and buttons on top of each other, and
                // App Review doesn't require supporting every size; Larger Text up to here still applies.
                .dynamicTypeSize(...maxTextSize)
        }
    }
}

final class RefreshDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let identifier = "com.bensanzone.amidst.refresh"
    lazy var model = AppModel()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG
        if NotificationSelfTest.isRequested { NotificationSelfTest.run() }
        if StorageSelfTest.isRequested {
            StorageSelfTest.run()
            return true
        }
        #endif
        // Native alerts keep their platform layout and destructive roles, with Amidst's accent for other actions.
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Color.zoodBlue)
        if !ScreenshotTour.isEnabled {
            UNUserNotificationCenter.current().delegate = self
            BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { [weak self] task in
                MainActor.assumeIsolated {
                    guard let self, let refresh = task as? BGAppRefreshTask else {
                        task.setTaskCompleted(success: false)
                        return
                    }
                    self.run(refresh)
                }
            }
        }
        return true
    }

    // MARK: Push (see PushRelay.swift)

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        model.pushTokenChanged(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // No token (for example on a simulator without push, or no network): Amidst still catches up in the background.
    }

    /// A wake from the relay (background push, or the alert push's payload): fetch the inbox from Zood now.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard userInfo["amidst"] != nil else { return .noData }
        await model.answerLiveRequestPush(userInfo)
        return await model.backgroundCatchUp() ? .newData : .failed
    }

    /// While Amidst is open it refreshes itself, so the relay's generic "New activity" banner isn't needed.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Same as before this delegate method existed: nothing is shown while the app is in front.
        if notification.request.content.userInfo["amidst"] != nil {
            await MainActor.run { Task { await model.refresh() } }
        }
        return []
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        guard content.threadIdentifier == FriendNotificationText.Thread.requests.rawValue
                || response.notification.request.identifier == FriendNotificationText.Thread.requests.rawValue,
              response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run {
            if model.credentials != nil { model.openRequestsFromNotification = true }
        }
    }

    private func run(_ refresh: BGAppRefreshTask) {
        let work = Task {
            let success = await model.backgroundCatchUp()
            refresh.setTaskCompleted(success: success && !Task.isCancelled)
        }
        refresh.expirationHandler = { work.cancel() }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}
