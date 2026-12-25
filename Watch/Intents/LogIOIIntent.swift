import AppIntents
import WatchConnectivity

extension WatchModel {
    /// The one model of this process: the screens and the intent share it, so nothing else writes its file.
    static let shared = WatchModel()
}

/// "Log an IOI" on the watch, through the same path as the Log button.
struct LogIOIIntent: AppIntent {
    static let title: LocalizedStringResource = "Log an IOI"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = WatchModel.shared
        model.record()
        // What is said can be heard by others, so it never says how many.
        let dialog: IntentDialog
        switch model.screen {
        case .logged:
            dialog = "Logged."
            // It is saved. Stay until the phone link is up, so it is also queued for the phone.
            for _ in 0..<20 where WCSession.default.activationState != .activated {
                try? await Task.sleep(for: .milliseconds(100))
            }
            model.refresh()
        case .notice("Already logged"):
            dialog = "Already logged."
        case .notice:
            dialog = "Not logged. No more for today."
        case .failed, .home:
            dialog = "Not saved. Nothing was logged."
        }
        return .result(dialog: dialog)
    }
}

struct AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogIOIIntent(),
                    phrases: ["Log an IOI in \(.applicationName)",
                              "Log an IOI with \(.applicationName)",
                              "\(.applicationName) log an IOI"],
                    shortTitle: "Log IOI",
                    systemImageName: "circle")
    }
}
