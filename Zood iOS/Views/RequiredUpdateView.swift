import SwiftUI

struct RequiredUpdateView<Content: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("minimumSupportedBuild") private var minimumBuild = 0
    @State private var checked = false
    @ViewBuilder var content: () -> Content

    private static var policyURL: URL {
        URL(string: "https://raw.githubusercontent.com/Emphasize5599/family-locator-ios/main/Docs/minimum-builds.json")!
    }

    private var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    var body: some View {
        Group {
            if minimumBuild > currentBuild {
                VStack(spacing: Spacing.large) {
                    Text("Update Required").font(.title2.bold())
                    Text("Install a compatible version of Amidst to continue.")
                        .multilineTextAlignment(.center)
                    Link("Get the Update", destination: URL(string: "https://emphasize5599.github.io/amidst/")!)
                        .prominentActionStyle(tint: .blue)
                    Button("Check Again") { Task { await refresh() } }
                }
                .padding(Spacing.xLarge)
            } else if checked {
                content()
            } else {
                ProgressView().accessibilityLabel("Checking for required updates")
            }
        }
        .task(id: scenePhase) {
            #if DEBUG
            if ScreenshotTour.isEnabled {
                checked = true
                return
            }
            #endif
            if scenePhase == .active { await refresh() }
        }
    }

    private func refresh() async {
        defer { if !Task.isCancelled { checked = true } }
        var request = URLRequest(url: Self.policyURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let policy = try? JSONDecoder().decode(Policy.self, from: data),
              policy.ios >= 0, !Task.isCancelled else { return }
        minimumBuild = policy.ios
    }

    private struct Policy: Decodable { let ios: Int }
}
