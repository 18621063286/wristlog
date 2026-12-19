import SwiftUI

@main
struct WristLogWatchApp: App {
    @StateObject private var controller = WatchController()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(controller)
        }
    }
}
