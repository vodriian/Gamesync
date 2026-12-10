import Foundation
import Security

public enum SecretKey: Hashable, Sendable {
    case steamAPIKey
    case psnNpsso
    case rawgAPIKey
    case igdbClientID
    case igdbClientSecret
    case aiProviderKey(String)

    public var accountName: String {
        switch self {
        case .steamAPIKey: "steam_api_key"
        case .psnNpsso: "psn_npsso"
        case .rawgAPIKey: "rawg_api_key"
        case .igdbClientID: "igdb_client_id"
        case .igdbClientSecret: "igdb_client_secret"
        case .aiProviderKey(let id): "ai_key_\(id)"
        }
    }
}

public enum KeychainError: Error, LocalizedError, Sendable {
    case status(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .status(let code):
            let message = SecCopyErrorMessageString(code, nil) as String? ?? "OSStatus \(code)"
            return "Keychain error: \(message)"
        }
    }
}

/// Thin Apple Keychain wrapper for API keys. Never writes secrets to SQLite or UserDefaults.
/// Ready to enable `synchronizable: true` for iCloud Keychain when Batch 5 adds signed entitlements.
public enum KeychainStore {
    private static let service = "dev.gamesync.secrets"

    public static func read(_ key: SecretKey, synchronizable: Bool = false) throws -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if synchronizable {
            query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        }

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.status(status)
        }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    public static func save(_ value: String, for key: SecretKey, synchronizable: Bool = false) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try delete(key, synchronizable: synchronizable)
            return
        }

        let data = Data(trimmed.utf8)
        try? delete(key, synchronizable: synchronizable)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        if synchronizable {
            query[kSecAttrSynchronizable as String] = kCFBooleanTrue!
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.status(status)
        }
    }

    public static func delete(_ key: SecretKey, synchronizable: Bool = false) throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.accountName
        ]
        if synchronizable {
            query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        }

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }
}
