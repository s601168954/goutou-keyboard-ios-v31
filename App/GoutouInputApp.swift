import SwiftUI

@main
struct GoutouInputApp: App {
    @StateObject private var vault = GoutouMemoryVault.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vault)
        }
    }
}
