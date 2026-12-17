import SwiftUI
import SwiftUIAssistant

@main
struct ModellerApp: App {
    @State private var apiKeys = APIKeyStore.forApp()

    var body: some Scene {
        DocumentGroup { document in
            ContentView(document: document)
                .environment(apiKeys)
        } makeDocument: { _, _ in
            CADModelDocument()
        }
        .defaultSize(width: 1440, height: 860)
        .commands {
            ImportExportCommands()
            SidebarCommands()
            InspectorCommands()
            ViewCommands()
        }

        #if os(macOS)
            Settings {
                SettingsView()
                    .environment(apiKeys)
            }
        #endif
    }
}

extension APIKeyStore {
    /// The keychain service of the app's Anthropic key; `cadbench --app-key` reads the same item.
    static let appService = "com.example.3dmodeller"
    /// Where the app kept the key before the keychain, in its standard defaults.
    static let legacyDefaultsKey = "llmApiKey"

    /// The app's key store, with a key left in the defaults by an earlier version moved into the keychain.
    /// As the host of the unit tests, the app uses an empty service and leaves the user's key and defaults alone.
    static func forApp() -> APIKeyStore {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return APIKeyStore(storage: KeychainSecretStorage(service: "\(appService).tests"))
        }
        let store = APIKeyStore(storage: KeychainSecretStorage(service: appService))
        try? store.migrateLegacyKey(from: .standard, key: legacyDefaultsKey)
        return store
    }
}
