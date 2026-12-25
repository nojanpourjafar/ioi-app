import SwiftUI

@main
struct MainApp: App {
    @State private var model = liveServer.map { AppModel.live(backend: $0) }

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
            .task { if model == nil { model = await makeModel() } }
        }
    }
}
