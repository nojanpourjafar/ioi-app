import SwiftUI

@main
struct MainApp: App {
    @State private var model: AppModel?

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
            // shortcut: the demo world is built asynchronously, so a notification tapped to launch
            // the app is missed; with a real backend build the model synchronously in init.
            .task { if model == nil { model = await makeModel() } }
        }
    }
}
