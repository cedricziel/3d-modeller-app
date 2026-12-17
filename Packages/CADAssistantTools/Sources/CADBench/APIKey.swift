import Foundation
import SwiftUIAssistant

public enum APIKey {
    /// The app's bundle identifier: its keychain service and its preferences domain.
    static let appService = "com.example.3dmodeller"
    static let appAccount = "anthropic"
    /// Where app versions before the keychain kept the key.
    static let legacyDefaultsKey = "llmApiKey"

    public static func resolve(
        environment: [String: String], useAppKey: Bool, savedInApp: () throws(UsageError) -> String?
    ) throws(UsageError) -> String {
        if let key = environment["ANTHROPIC_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key
        }
        guard useAppKey else {
            throw UsageError("Set ANTHROPIC_API_KEY, or pass --app-key to use the key saved in the app's settings.")
        }
        guard let key = try savedInApp()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw UsageError("The app has no saved API key; add one in the app's Settings or set ANTHROPIC_API_KEY.")
        }
        return key
    }

    /// The key saved in the app's settings, from its login keychain item. macOS asks the user to allow `cadbench` to
    /// read the item, because the app created it. A key the app has not moved to the keychain yet is read from the
    /// sandboxed app's preferences.
    public static func savedInApp() throws(UsageError) -> String? {
        let preferences = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/\(appService)/Data/Library/Preferences/\(appService).plist")
        return try savedInApp(keychain: KeychainSecretStorage(service: appService), legacyPreferences: preferences)
    }

    static func savedInApp(keychain: any SecretStorage, legacyPreferences: URL) throws(UsageError) -> String? {
        do {
            if let key = try keychain.read(account: appAccount), !key.isEmpty { return key }
        } catch {
            throw UsageError("Could not read the app's API key from the keychain: \(error.localizedDescription)")
        }
        guard let data = try? Data(contentsOf: legacyPreferences),
            let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return values[legacyDefaultsKey] as? String
    }
}
