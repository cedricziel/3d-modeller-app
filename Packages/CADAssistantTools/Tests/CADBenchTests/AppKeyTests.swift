import Foundation
import SwiftUIAssistant
import Testing

@testable import CADBench

/// One fixed secret, or a failure, instead of the keychain.
private struct FixedSecretStorage: SecretStorage {
    var secrets: [String: String] = [:]
    var failure: (any Error)?

    func read(account: String) throws -> String? {
        if let failure { throw failure }
        return secrets[account]
    }

    func save(_ secret: String, account: String) throws {}
    func delete(account: String) throws {}
}

@Suite("App key")
struct AppKeyTests {
    /// A preferences file in a fresh temporary folder holding `values`.
    private func preferences(_ values: [String: String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "app-key-\(UUID().uuidString).plist")
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: url)
        return url
    }

    @Test("The key comes from the app's keychain item")
    func keychain() throws {
        let key = try APIKey.savedInApp(
            keychain: FixedSecretStorage(secrets: ["anthropic": "kc-key"]),
            legacyPreferences: preferences(["llmApiKey": "old-key"]))
        #expect(key == "kc-key")
    }

    @Test("Without a keychain item, a key the app has not migrated yet is read from its preferences")
    func legacyPreferences() throws {
        let key = try APIKey.savedInApp(
            keychain: FixedSecretStorage(), legacyPreferences: preferences(["llmApiKey": "old-key"]))
        #expect(key == "old-key")
        let missing = FileManager.default.temporaryDirectory.appending(path: "missing-\(UUID().uuidString).plist")
        #expect(try APIKey.savedInApp(keychain: FixedSecretStorage(), legacyPreferences: missing) == nil)
    }

    @Test("A keychain refusal is a usage error that names the keychain")
    func refused() throws {
        let error = #expect(throws: UsageError.self) {
            try APIKey.savedInApp(
                keychain: FixedSecretStorage(failure: CancellationError()),
                legacyPreferences: preferences([:]))
        }
        #expect(error?.description.contains("keychain") == true)
    }
}
