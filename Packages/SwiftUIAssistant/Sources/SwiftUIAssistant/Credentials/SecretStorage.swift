import Foundation
import Security
import Synchronization

/// Somewhere to keep small secrets, such as API keys, by account name.
public protocol SecretStorage: Sendable {
    func read(account: String) throws -> String?
    /// Stores `secret`, replacing any secret already kept for `account`.
    func save(_ secret: String, account: String) throws
    /// Removes the secret for `account`; succeeds when there is none.
    func delete(account: String) throws
}

/// Generic passwords in the user's login keychain under one service name.
///
/// Items go to the file-based login keychain, not the data protection keychain: there, another program signed by
/// someone else (such as a command-line tool) can still read an item once the user allows it in the keychain prompt.
public struct KeychainSecretStorage: SecretStorage {
    public let service: String

    public init(service: String) {
        self.service = service
    }

    private func query(account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    public func read(account: String) throws -> String? {
        var query = query(account: account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public func save(_ secret: String, account: String) throws {
        let data = Data(secret.utf8)
        let status = SecItemUpdate(query(account: account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(account: account)
            item[kSecValueData] = data
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainError(status: added) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }

    public func delete(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

/// A keychain call failed with `status`.
public struct KeychainError: LocalizedError, Equatable {
    public let status: OSStatus

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
        return "Keychain error \(status): \(message)"
    }
}

/// Secrets kept in memory for the life of the value, for tests and previews.
public final class InMemorySecretStorage: SecretStorage {
    private let secrets: Mutex<[String: String]>

    public init(_ secrets: [String: String] = [:]) {
        self.secrets = Mutex(secrets)
    }

    public func read(account: String) throws -> String? { secrets.withLock { $0[account] } }

    public func save(_ secret: String, account: String) throws { secrets.withLock { $0[account] = secret } }

    public func delete(account: String) throws { _ = secrets.withLock { $0.removeValue(forKey: account) } }
}
