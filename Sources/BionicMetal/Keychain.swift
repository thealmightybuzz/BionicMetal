import Foundation
import Security

/// The Gemini API key lives in the user's login Keychain, never in a file the
/// dispatcher ships or commits. The Python dispatcher reads the same item via
/// `/usr/bin/security find-generic-password`.
enum Keychain {
    static let service = "BionicMetalGeminiKey"
    private static let account = "bionicmetal"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else { return nil }
        return value
    }

    @discardableResult
    static func save(_ value: String) -> Bool {
        delete()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Moves a key that an older build stored in dispatcher/config.json into
    /// the Keychain, then blanks it on disk.
    static func migrateLegacyConfigKey() {
        let config = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BionicMetal/dispatcher/config.json")
        guard let data = try? Data(contentsOf: config),
              var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let legacy = (object["api_key"] as? String)?.trimmingCharacters(in: .whitespaces),
              !legacy.isEmpty else { return }
        if read() == nil { save(legacy) }
        object["api_key"] = ""
        if let out = try? JSONSerialization.data(withJSONObject: object,
                                                 options: [.sortedKeys]) {
            try? secureWrite(String(decoding: out, as: UTF8.self), to: config)
        }
    }
}
