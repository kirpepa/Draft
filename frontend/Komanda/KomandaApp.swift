import SwiftUI

@main @MainActor
struct KomandaApp: App {
    @State private var flow: AuthFlow

    init() {
        let process = ProcessInfo.processInfo
        let bundle = Bundle.main
        let service = bundle.bundleIdentifier ?? "Komanda"
        #if DEBUG
        if process.arguments.contains("--demo") {
            let namespace = process.environment["DEMO_TEST_NAMESPACE"] ?? "device"
            let prefix = service + ".demo." + namespace
            let api = DemoAuthAPI(vault: KeychainVault(service: prefix + ".accounts"))
            let tokens = KeychainTokenStore(vault: KeychainVault(service: prefix + ".client"))
            _flow = State(initialValue: AuthFlow(api: api, tokens: tokens))
            return
        }
        #endif

        let setting = process.environment["AUTH_API_BASE_URL"] ?? (bundle.object(forInfoDictionaryKey: "AuthAPIBaseURL") as? String)
        let url = HTTPAuthAPI.serverURL(setting)
        // Each API environment has its own token, including when a developer switches hosts.
        let vault = KeychainVault(service: service + ".api." + (url?.absoluteString ?? "unconfigured"))
        _flow = State(initialValue: AuthFlow(api: HTTPAuthAPI(baseURL: url), tokens: KeychainTokenStore(vault: vault)))
    }

    var body: some Scene {
        WindowGroup {
            AuthRoot(flow: flow)
                .preferredColorScheme(.light)
                .tint(Palette.blue)
        }
    }
}
