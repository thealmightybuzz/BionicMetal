import Foundation
import Security

/// The Gemini API key lives in the user's login Keychain, never in a file the
/// dispatcher ships or commits. The Python dispatcher reads the same item via
/// `/usr/bin/security find-generic-password`.
enum Keychain {
    static let service = "BionicMetalGeminiKey"
    private static let account = "bionicmetal"

    /// Cached for the lifetime of the process: the Keychain prompts once per
    /// launch at most, never once per dispatcher call.
    private static var cached: String??

    static func read() -> String? {
        if let cached { return cached }
        let value = readUncached()
        cached = value
        return value
    }

    private static func readUncached() -> String? {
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

    /// Writes through `security add-generic-password -A`, which grants access
    /// to all applications. A SecItemAdd from an ad-hoc signed build would tie
    /// the item to that build's hash, so every rebuild - and every helper
    /// process - would prompt again.
    @discardableResult
    static func save(_ value: String) -> Bool {
        delete()
        cached = nil
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["add-generic-password", "-U", "-A",
                             "-a", account, "-s", service, "-w", value]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            cached = value
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func delete() {
        cached = nil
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
        if read() == nil { save(legacy) } else { save(legacy) }  // re-write with -A ACL
        object["api_key"] = ""
        if let out = try? JSONSerialization.data(withJSONObject: object,
                                                 options: [.sortedKeys]) {
            try? secureWrite(String(decoding: out, as: UTF8.self), to: config)
        }
    }
}
