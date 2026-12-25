import SwiftUI

struct RootView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")
                .font(.largeTitle.bold())
                .accessibilityIdentifier("title")
            Text("Nothing yet. Noticing counts when it happens.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }
}
