import AppIntents
import WatchConnectivity

extension LogIOIIntent {
    /// What `perform()` does. It runs in the app's process.
    @MainActor
    static func run() async -> IntentReply {
        let model = await AppProcess.model()
        let reply = await IntentReply.log(into: model)
        if reply == .logged, WCSession.isSupported() {
            // A process started for this may be suspended before the watch link is up. Activation sends the count.
            for _ in 0..<20 where WCSession.default.activationState != .activated {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        return reply
    }
}

extension IntentReply {
    @MainActor
    static func log(into model: AppModel) async -> IntentReply {
        await model.resume()
        // Before the first unlock nothing can be read, which says nothing about being signed in.
        guard model.load() else { return .notSaved }
        guard case .ready = model.account, !model.isAgeHeld else { return .notSignedIn }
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
