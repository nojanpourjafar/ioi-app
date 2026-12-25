import SwiftUI
import WatchKit

@main
struct MainWatchApp: App {
    #if HEART_CATCH
    @WKApplicationDelegateAdaptor private var recovery: WorkoutRecovery
    #endif
    @State private var model = WatchModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                // The watch face widget: whatever was left open, land on the log button.
                .onOpenURL { _ in model.home() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.refresh() }
                }
        }
    }
}
