import SwiftUI

@main
struct WristLogApp: App {
    @StateObject private var store = PhoneStore()

    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environmentObject(store)
        }
    }
}
