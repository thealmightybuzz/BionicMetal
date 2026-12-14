import Foundation

enum Provider: String, Codable {
    case lmstudio   // local + LM Link remote models, served by LM Studio's API
    case gemini     // cloud (Gemini API, free-tier models)
}

struct AppModel: Identifiable, Hashable {
    let id: String          // provider-qualified: "lmstudio:<model>" | "gemini:<model>"
    let provider: Provider
    let name: String        // raw provider model id
    let label: String
    var origin: ModelOrigin = .unknown

    var isCloud: Bool { provider == .gemini }

    init(id: String, provider: Provider, name: String, label: String,
         origin: ModelOrigin = .unknown) {
        self.id = id
        self.provider = provider
        self.name = name
        self.label = label
        self.origin = origin
    }

    static func lmStudio(name: String, origin: ModelOrigin) -> AppModel {
        let marker: String
        switch origin {
        case .local: marker = "◉"
        case .lmLink: marker = "⛓"
        case .remoteEndpoint: marker = "↗"
        case .unknown: marker = "◇"
        }
        let label = "\(marker) \(origin.label) · \(name)"
        return AppModel(id: qualify(provider: .lmstudio, name: name),
                        provider: .lmstudio, name: name, label: label,
                        origin: origin)
    }

    static func parse(_ id: String) -> (Provider, String) {
        if id.hasPrefix("gemini:") { return (.gemini, String(id.dropFirst(7))) }
        if id.hasPrefix("lmstudio:") { return (.lmstudio, String(id.dropFirst(9))) }
        return (.lmstudio, id)   // legacy stored ids without a prefix
    }

    static func qualify(provider: Provider, name: String) -> String {
        provider.rawValue + ":" + name
    }
}

enum ModelCatalog {
    /// Free-tier chat models verified against the bundled Gemini key (2026-12).
    static let geminiFreeModels = [
        "gemini-flash-lite-latest",
        "gemini-3.1-flash-lite",
        "gemini-flash-latest",
    ]

    static func resolveGeminiKey() -> String? {
        if let key = ProcessInfo.processInfo.environment["GEMINI_API_KEY"],
           !key.isEmpty {
            return key
        }
        // Fallback: reuse the model-router skill's bundled key (read-only).
        let cfg = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".lmstudio/skills/model-router/config.json")
        guard let data = try? Data(contentsOf: cfg),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let key = obj["api_key"] as? String, !key.isEmpty else {
            return nil
        }
        return key
    }

    static func geminiModels() -> [AppModel] {
        guard resolveGeminiKey() != nil else { return [] }
        return geminiFreeModels.map {
            AppModel(id: AppModel.qualify(provider: .gemini, name: $0),
                     provider: .gemini, name: $0, label: "☁︎ " + $0)
        }
    }
}

enum AppSettings {
    static let baseURLKey = "BionicMetalBaseURL"
    static let legacyBaseURLKey = "MetalBionicBaseURL"
    static let defaultBaseURL = "http://127.0.0.1:1234/v1"

    static func serverURLString() -> String {
        if let stored = UserDefaults.standard.string(forKey: baseURLKey), !stored.isEmpty {
            return stored
        }
        // Migration: carry over the pre-rename preference once.
        if let legacy = UserDefaults.standard.string(forKey: legacyBaseURLKey),
           !legacy.isEmpty {
            UserDefaults.standard.set(legacy, forKey: baseURLKey)
            return legacy
        }
        if let env = ProcessInfo.processInfo.environment["BIONIC_METAL_BASE_URL"],
           !env.isEmpty {
            return env
        }
        if let legacyEnv = ProcessInfo.processInfo.environment["METAL_BIONIC_BASE_URL"],
           !legacyEnv.isEmpty {
            return legacyEnv
        }
        return defaultBaseURL
    }

    static func saveServerURL(_ value: String) {
        UserDefaults.standard.set(value, forKey: baseURLKey)
    }
}
