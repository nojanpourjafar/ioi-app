import AppIntents

/// "Log an IOI" from Siri, Shortcuts, Spotlight, the Action button, the Lock Screen, Control Center and the
/// Home Screen widget, without opening the app.
///
/// Compiled into the app and its widget extension. `LiveActivityIntent` makes the system run `perform()` in the
/// app's process, also for a widget or control button, so only the app ever writes the app's files. No Live
/// Activity is started.
struct LogIOIIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log an IOI"
    /// Also from a locked iPhone: it only adds an entry and reads nothing out.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: await Self.run().dialog)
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
}
