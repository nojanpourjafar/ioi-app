import SwiftUI

@main
struct MainWatchApp: App {
    var body: some Scene {
        WindowGroup {
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")
                .font(.headline)
                .accessibilityIdentifier("title")
        }
    }
}
