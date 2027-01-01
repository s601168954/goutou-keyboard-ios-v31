import SwiftUI

@main
struct GoutouInputApp: App {
    @StateObject private var vault = GoutouMemoryVault.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var pairLink: GoutouPairLink?
    @State private var showsFirstRun = FirstRunView.shouldShow

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vault)
                .onOpenURL { url in
                    if let link = GoutouPairLink(url) {
                        pairLink = link
                    } else if let delta = GoutouAppGroupDeltaBridge.decodeURLTransfer(url) {
                        _ = vault.absorbKeyboardDelta(delta)
                    }
                }
                .fullScreenCover(isPresented: $showsFirstRun) {
                    FirstRunView().modifier(PairingModifier(link: $pairLink))
                }
                .modifier(PairingModifier(link: Binding(get: { showsFirstRun ? nil : pairLink }, set: { pairLink = $0 })))
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        vault.refreshFromDisk()
                    }
                }
        }
    }
}
