import AppIntents
import WatchConnectivity

/// "Log an IOI" from Siri, Shortcuts, Spotlight and the Action button, without opening the app.
struct LogIOIIntent: AppIntent {
    static let title: LocalizedStringResource = "Log an IOI"
    /// Also from a locked iPhone: it only adds an entry and reads nothing out.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = await AppProcess.model()
        let reply = await IntentReply.log(into: model)
        if reply == .logged, WCSession.isSupported() {
            // A process started for this may be suspended before the watch link is up. Activation sends the count.
            for _ in 0..<20 where WCSession.default.activationState != .activated {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        return .result(dialog: reply.dialog)
    }
}

/// What is said and shown. It can be heard or read by others, so it never says who or how many.
enum IntentReply: Equatable {
    case logged, tooSoon, dayFull, notSignedIn, notSaved

    var dialog: IntentDialog {
        switch self {
        case .logged: "Logged."
        case .tooSoon: "Already logged."
        case .dayFull: "Not logged. That's plenty for today."
        case .notSignedIn: "Not logged. Open the app and check you're signed in."
        case .notSaved: "Not saved. Nothing was logged."
        }
    }

    @MainActor
    static func log(into model: AppModel) async -> IntentReply {
        await model.resume()
        guard case .ready = model.account else { return .notSignedIn }
        switch model.log() {
        case .logged(let entry):
            guard model.sync.saveFailed else { return .logged }
            // It is only in memory: take it back, so that "nothing was logged" stays true.
            model.delete(entry.id)
            return .notSaved
        // After a failed save, the entry it is too soon after may be only in memory.
        case .tooSoon: return model.sync.saveFailed ? .notSaved : .tooSoon
        case .dayFull: return .dayFull
        case .outOfRange, .unavailable: return .notSaved
        }
    }
}

struct AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogIOIIntent(),
                    phrases: ["Log an \(.applicationName)",
                              "Log \(.applicationName)",
                              "Add an \(.applicationName)"],
                    shortTitle: "Log an IOI",
                    systemImageName: "circle")
    }
}
