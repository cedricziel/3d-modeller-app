import Foundation
import Synchronization
@testable import SwiftUIAssistant
import Testing

/// Secrets kept in memory, so these tests never touch a keychain.
final class MemorySecretStorage: SecretStorage {
    private let secrets = Mutex<[String: String]>([:])
    private let failure: (any Error)?

    init(_ secrets: [String: String] = [:], failing failure: (any Error)? = nil) {
        self.secrets.withLock { $0 = secrets }
        self.failure = failure
    }

    var all: [String: String] { secrets.withLock { $0 } }

    func read(account: String) throws -> String? { secrets.withLock { $0[account] } }

    func save(_ secret: String, account: String) throws {
        if let failure { throw failure }
        secrets.withLock { $0[account] = secret }
    }

    func delete(account: String) throws {
        if let failure { throw failure }
        _ = secrets.withLock { $0.removeValue(forKey: account) }
    }
}

struct StorageFailure: Error {}

@Suite("API key store")
@MainActor
struct APIKeyStoreTests {
    /// A throwaway defaults domain, removed after `body`.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "APIKeyStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test("The store starts with the saved key, or an empty one")
    func initialKey() {
        #expect(APIKeyStore(storage: MemorySecretStorage(["anthropic": "k1"])).key == "k1")
        #expect(APIKeyStore(storage: MemorySecretStorage()).key == "")
    }

    @Test("Saving trims the key and stores it; saving an empty key deletes it")
    func save() throws {
        let storage = MemorySecretStorage()
        let store = APIKeyStore(storage: storage)
        try store.save("  k2\n")
        #expect(store.key == "k2")
        #expect(storage.all == ["anthropic": "k2"])
        try store.save(" ")
        #expect(store.key == "")
        #expect(storage.all.isEmpty)
    }

    @Test("Delete removes the key")
    func delete() throws {
        let storage = MemorySecretStorage(["anthropic": "k1"])
        let store = APIKeyStore(storage: storage)
        try store.delete()
        #expect(store.key == "")
        #expect(storage.all.isEmpty)
    }

    @Test("A failed save keeps the previous key")
    func failedSave() {
        let store = APIKeyStore(storage: MemorySecretStorage(["anthropic": "k1"], failing: StorageFailure()))
        #expect(throws: StorageFailure.self) { try store.save("k2") }
        #expect(store.key == "k1")
    }

    @Test("Migration moves a key from the defaults into the storage and removes it from the defaults")
    func migration() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let storage = MemorySecretStorage()
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "legacy")
            #expect(storage.all == ["anthropic": "legacy"])
            #expect(defaults.object(forKey: "llmApiKey") == nil)
        }
    }

    @Test("Migration keeps a key already in the storage and still removes the old one")
    func migrationKeepsStoredKey() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let storage = MemorySecretStorage(["anthropic": "current"])
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "current")
            #expect(storage.all == ["anthropic": "current"])
            #expect(defaults.object(forKey: "llmApiKey") == nil)
        }
    }

    @Test("Migration leaves the defaults alone when the storage refuses the key")
    func failedMigration() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let store = APIKeyStore(storage: MemorySecretStorage(failing: StorageFailure()))
            #expect(throws: StorageFailure.self) { try store.migrateLegacyKey(from: defaults, key: "llmApiKey") }
            #expect(store.key == "")
            #expect(defaults.string(forKey: "llmApiKey") == "legacy")
        }
    }

    @Test("Migration without an old key changes nothing")
    func nothingToMigrate() throws {
        try withDefaults { defaults in
            let storage = MemorySecretStorage()
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "")
            #expect(storage.all.isEmpty)
        }
    }
}

@Suite("Keychain secret storage")
struct KeychainSecretStorageTests {
    @Test("Saves, replaces, reads and deletes a generic password")
    func roundTrip() throws {
        let storage = KeychainSecretStorage(service: "com.example.SwiftUIAssistantTests.\(UUID().uuidString)")
        defer { try? storage.delete(account: "test") }
        #expect(try storage.read(account: "test") == nil)
        try storage.save("first", account: "test")
        try storage.save("second", account: "test")
        #expect(try storage.read(account: "test") == "second")
        try storage.delete(account: "test")
        #expect(try storage.read(account: "test") == nil)
        try storage.delete(account: "test")
    }
}
