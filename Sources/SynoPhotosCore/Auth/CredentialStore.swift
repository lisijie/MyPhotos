import Foundation
import Security

/// Passwords are kept in the login keychain; only non-secret connection
/// settings live in UserDefaults.
public enum CredentialStore {
    private static let service = "com.synophotos.mac.password"

    public static func save(password: String, account: String) {
        guard let data = password.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func password(for account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public struct SavedAccount: Codable, Hashable, Sendable {
    public var server: String
    public var username: String
    public var allowSelfSigned: Bool
    public var rememberPassword: Bool
    public var lastConnected: Date?

    public init(server: String, username: String, allowSelfSigned: Bool,
                rememberPassword: Bool, lastConnected: Date? = nil) {
        self.server = server
        self.username = username
        self.allowSelfSigned = allowSelfSigned
        self.rememberPassword = rememberPassword
        self.lastConnected = lastConnected
    }

    public var credentialKey: String {
        "\(server)|\(username)"
    }
}

public final class AccountStore: @unchecked Sendable {
    public static let shared = AccountStore()
    private let defaultsKey = "synophotos.savedAccount.v1"
    private let defaults = UserDefaults.standard

    public func load() -> SavedAccount? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(SavedAccount.self, from: data)
    }

    public func save(_ account: SavedAccount) {
        if let data = try? JSONEncoder().encode(account) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    public func clear() {
        defaults.removeObject(forKey: defaultsKey)
    }
}
