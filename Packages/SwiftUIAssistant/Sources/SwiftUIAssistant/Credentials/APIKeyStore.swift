import Foundation
import Observation

/// The API key the user saved, kept in a `SecretStorage` and observable so views follow changes.
@MainActor
@Observable
public final class APIKeyStore {
    /// The saved key, or an empty string when there is none.
    public private(set) var key: String

    private let storage: any SecretStorage
    private let account: String

    /// Reads the saved key; a key that cannot be read counts as none.
    public init(storage: any SecretStorage, account: String = "anthropic") {
        self.storage = storage
        self.account = account
        key = (try? storage.read(account: account)) ?? ""
    }

    /// Stores `newKey` without surrounding whitespace; an empty key deletes the saved one.
    public func save(_ newKey: String) throws {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return try delete() }
        try storage.save(trimmed, account: account)
        key = trimmed
    }

    public func delete() throws {
        try storage.delete(account: account)
        key = ""
    }

    /// Moves a key kept in `defaults` under `legacyKey` into the storage, then removes it from `defaults`.
    /// A key already in the storage wins. The defaults keep the key when the storage refuses it.
    public func migrateLegacyKey(from defaults: UserDefaults, key legacyKey: String) throws {
        guard let legacy = defaults.string(forKey: legacyKey) else { return }
        if key.isEmpty { try save(legacy) }
        defaults.removeObject(forKey: legacyKey)
    }
}
