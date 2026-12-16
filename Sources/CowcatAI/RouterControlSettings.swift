import Foundation
import Combine

/// Global control switch: when enabled, the dispatcher overrides model choice
/// in chat and research and owns task routing/leases.
@MainActor
final class RouterControlSettings: ObservableObject {
    static let shared = RouterControlSettings()
    private static let key = "BionicMetalDispatcherControlsRouting"
    private static let policyKey = "BionicMetalDispatcherPolicy"
    nonisolated static let wakeLocalKey = "BionicMetalWakeLocalModels"

    static let policies = ["balanced", "fastest", "cheapest",
                           "best_quality", "private", "high_stakes"]

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }

    @Published var policy: String {
        didSet { UserDefaults.standard.set(policy, forKey: Self.policyKey) }
    }

    /// Wake the LM Studio server (and JIT-load local/LM Link models) before the
    /// dispatcher acts. On unless the user turns it off.
    @Published var wakeLocalModels: Bool {
        didSet { UserDefaults.standard.set(wakeLocalModels, forKey: Self.wakeLocalKey) }
    }

    /// Non-isolated read for the dispatcher bridge (child process environment).
    nonisolated static func wakeLocalModelsEnabled(
        defaults: UserDefaults = .standard
    ) -> Bool {
        guard defaults.object(forKey: wakeLocalKey) != nil else { return true }
        return defaults.bool(forKey: wakeLocalKey)
    }

    private init(defaults: UserDefaults = .standard) {
        enabled = defaults.bool(forKey: Self.key)
        let stored = defaults.string(forKey: Self.policyKey) ?? "balanced"
        policy = Self.policies.contains(stored) ? stored : "balanced"
        wakeLocalModels = Self.wakeLocalModelsEnabled(defaults: defaults)
    }
}
