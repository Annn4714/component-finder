import SwiftUI

@main
struct ComponentFinderApp: App {
    @StateObject private var store = PartStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
