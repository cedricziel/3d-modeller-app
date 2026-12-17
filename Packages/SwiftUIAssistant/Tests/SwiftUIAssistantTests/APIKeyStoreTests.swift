import Foundation
@testable import SwiftUIAssistant
import Testing

/// Memory storage that throws `failure` on every write.
struct FailingSecretStorage: SecretStorage {
    let secrets: InMemorySecretStorage
    let failure: any Error

    init(_ secrets: [String: String] = [:], failure: any Error) {
        self.secrets = InMemorySecretStorage(secrets)
        self.failure = failure
    }

    func read(account: String) throws -> String? { try secrets.read(account: account) }
    func save(_ secret: String, account: String) throws { throw failure }
    func delete(account: String) throws { throw failure }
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
        #expect(APIKeyStore(storage: InMemorySecretStorage(["anthropic": "k1"])).key == "k1")
        #expect(APIKeyStore(storage: InMemorySecretStorage()).key == "")
    }

    @Test("Saving trims the key and stores it; saving an empty key deletes it")
    func save() throws {
        let storage = InMemorySecretStorage()
        let store = APIKeyStore(storage: storage)
        try store.save("  k2\n")
        #expect(store.key == "k2")
        #expect(try storage.read(account: "anthropic") == "k2")
        try store.save(" ")
        #expect(store.key == "")
        #expect(try storage.read(account: "anthropic") == nil)
    }

    @Test("Delete removes the key")
    func delete() throws {
        let storage = InMemorySecretStorage(["anthropic": "k1"])
        let store = APIKeyStore(storage: storage)
        try store.delete()
        #expect(store.key == "")
        #expect(try storage.read(account: "anthropic") == nil)
    }

    @Test("A failed save keeps the previous key")
    func failedSave() {
        let store = APIKeyStore(storage: FailingSecretStorage(["anthropic": "k1"], failure: StorageFailure()))
        #expect(throws: StorageFailure.self) { try store.save("k2") }
        #expect(store.key == "k1")
    }

    @Test("Migration moves a key from the defaults into the storage and removes it from the defaults")
    func migration() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let storage = InMemorySecretStorage()
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "legacy")
            #expect(try storage.read(account: "anthropic") == "legacy")
            #expect(defaults.object(forKey: "llmApiKey") == nil)
        }
    }

    @Test("Migration keeps a key already in the storage and still removes the old one")
    func migrationKeepsStoredKey() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let storage = InMemorySecretStorage(["anthropic": "current"])
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "current")
            #expect(try storage.read(account: "anthropic") == "current")
            #expect(defaults.object(forKey: "llmApiKey") == nil)
        }
    }

    @Test("Migration leaves the defaults alone when the storage refuses the key")
    func failedMigration() throws {
        try withDefaults { defaults in
            defaults.set("legacy", forKey: "llmApiKey")
            let store = APIKeyStore(storage: FailingSecretStorage(failure: StorageFailure()))
            #expect(throws: StorageFailure.self) { try store.migrateLegacyKey(from: defaults, key: "llmApiKey") }
            #expect(store.key == "")
            #expect(defaults.string(forKey: "llmApiKey") == "legacy")
        }
    }

    @Test("Migration without an old key changes nothing")
    func nothingToMigrate() throws {
        try withDefaults { defaults in
            let storage = InMemorySecretStorage()
            let store = APIKeyStore(storage: storage)
            try store.migrateLegacyKey(from: defaults, key: "llmApiKey")
            #expect(store.key == "")
            #expect(try storage.read(account: "anthropic") == nil)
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
