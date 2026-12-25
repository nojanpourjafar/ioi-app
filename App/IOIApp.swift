import SwiftUI

/// The one model of this process: the screens and the intents share it, so nothing else writes its files.
@MainActor
enum AppProcess {
    static let live = liveServer.map { AppModel.live(backend: $0) }
    private static let demo = Task { await makeModel() }

    static func model() async -> AppModel {
        if let live { return live }
        return await demo.value
    }
}

@main
struct MainApp: App {
    @State private var model = AppProcess.live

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
