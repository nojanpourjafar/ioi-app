import SwiftUI
import UIKit

/// The one model of this process: the screens and the intents share it, so nothing else writes its files.
@MainActor
enum AppProcess {
    static let live = liveServer.map { AppModel.live(backend: $0) }
    #if DEBUG || DEMO
    private static let demo = Task { await makeModel() }
    #endif

    static func model() async -> AppModel {
        if let live { return live }
        #if DEBUG || DEMO
        return await demo.value
        #else
        // Only reached by a build whose server settings the release checks would have refused.
        fatalError("built without the demo and without a usable server")
        #endif
    }
}

@main
struct MainApp: App {
    @State private var model = AppProcess.live

    init() { PrivacyCover.shared.start() }

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    RootView().environment(model)
                } else {
                    Color.base.ignoresSafeArea()
                }
            }
            .tint(.ink)
            // The demo world is built asynchronously, so a notification that launches the demo is missed.
            .task { if model == nil { model = await AppProcess.model() } }
        }
    }
}

/// The app switcher keeps a picture of the last screen, which can be a contact or a selfie. A window of
/// its own, because an overlay on the root view stays under sheets and full-screen covers.
@MainActor
final class PrivacyCover: NSObject {
    static let shared = PrivacyCover()
    private var window: Window?

    final class Window: UIWindow {}

    /// In the background only: a permission prompt or Control Center just makes the app inactive.
    /// Selectors, not tasks, so the cover is up before the picture is taken.
    func start() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(cover), name: UIScene.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(uncover), name: UIScene.willEnterForegroundNotification, object: nil)
    }

    @objc private func cover(_ note: Notification) {
        guard window == nil, let scene = note.object as? UIWindowScene else { return }
        let window = Window(windowScene: scene)
        window.windowLevel = .alert + 1
        let screen = UIHostingController(rootView: CoverScreen())
        screen.view.backgroundColor = UIColor(Color.base)
        window.rootViewController = screen
        window.accessibilityElementsHidden = true
        // Shown without becoming key, so the keyboard and focus stay where they were.
        window.isHidden = false
        window.layoutIfNeeded()
        self.window = window
    }

    @objc private func uncover() {
        window?.isHidden = true
        window = nil
    }
}

private struct CoverScreen: View {
    var body: some View {
        ZStack {
            Color.base.ignoresSafeArea()
            Text(appName).font(.head).foregroundStyle(Color.ink)
        }
    }
}
