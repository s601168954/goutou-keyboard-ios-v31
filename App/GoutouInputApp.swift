import SwiftUI

@main
struct GoutouInputApp: App {
    @StateObject private var vault = GoutouMemoryVault.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GoutouAIClient.outboundPrivacyMasker = { texts in
            let terms = GoutouPrivacyTermsStore.load()
            var session: GoutouPrivacyMaskSession?
            let masked = texts.map { text -> String in
                let res = GoutouPrivacyVault.mask(text, customTerms: terms, reusing: session)
                session = res.session
                return res.masked
            }
            let finalSession = session
            return (masked, { raw in
                guard let finalSession else { return raw }
                return GoutouPrivacyVault.unmask(raw, session: finalSession)
            })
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
