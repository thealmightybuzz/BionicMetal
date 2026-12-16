import Foundation
import Combine

/// Global control switch: when enabled, the dispatcher overrides model choice
/// in chat and research and owns task routing/leases.
@MainActor
final class RouterControlSettings: ObservableObject {
    static let shared = RouterControlSettings()
    private static let key = "BionicMetalDispatcherControlsRouting"
    private static let policyKey = "BionicMetalDispatcherPolicy"

    static let policies = ["balanced", "fastest", "cheapest",
                           "best_quality", "private", "high_stakes"]

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }

    @Published var policy: String {
        didSet { UserDefaults.standard.set(policy, forKey: Self.policyKey) }
    }

    private init(defaults: UserDefaults = .standard) {
        enabled = defaults.bool(forKey: Self.key)
        let stored = defaults.string(forKey: Self.policyKey) ?? "balanced"
        policy = Self.policies.contains(stored) ? stored : "balanced"
    }
}
