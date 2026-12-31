import SwiftUI

@main
struct GoutouInputApp: App {
    @StateObject private var vault = GoutouMemoryVault.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GoutouAIClient.outboundPrivacyMasker = { texts in
            var vault = GoutouPrivacyVault(customTerms: GoutouPrivacyTermsStore.load())
            let masked = texts.map { vault.mask($0) }
            return (masked, { vault.unmask($0) })
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vault)
                .onOpenURL { url in
                    if let delta = GoutouAppGroupDeltaBridge.decodeURLTransfer(url) {
                        _ = vault.absorbKeyboardDelta(delta)
                    }
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        _ = vault.absorbKeyboardDeltas()
                    }
                }
        }
    }
}
