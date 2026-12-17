import CADAssistantTools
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
    /// The app's key store, with a key left in the defaults by an earlier version moved into the keychain.
    /// As the host of the unit tests, the app keeps keys in memory and leaves the user's key and defaults alone.
    static func forApp() -> APIKeyStore {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return APIKeyStore(storage: InMemorySecretStorage(), account: AppCredentials.account)
        }
        let store = APIKeyStore(
            storage: KeychainSecretStorage(service: AppCredentials.service), account: AppCredentials.account)
        try? store.migrateLegacyKey(from: .standard, key: AppCredentials.legacyDefaultsKey)
        return store
    }
}
