import SwiftUI

@main
struct PurpleRadioApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-testFollowedStreams") {
                ListeningTestView()
            } else {
                RootView(model: model)
            }
            #else
            RootView(model: model)
            #endif
        }
    }
}
