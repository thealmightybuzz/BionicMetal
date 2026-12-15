import BionicMetalDispatcherCore
import Foundation

/// Cached dispatcher capability prompt injected into model context whenever the
/// dispatcher protocol is selected instead of a single-model protocol.
@MainActor
final class RouterCapabilityContext {
    static let shared = RouterCapabilityContext()
    private var cachedPrompt = ""
    private var cachedAt: Date?
    private let ttl: TimeInterval = 300

    private init() {}

    func prompt(force: Bool = false) async -> String {
        if !force, let cachedAt, Date().timeIntervalSince(cachedAt) < ttl,
           !cachedPrompt.isEmpty {
            return cachedPrompt
        }
        guard let router = RouterClient() else { return cachedPrompt }
        do {
            let text = try await router.capabilitiesPrompt()
            if !text.isEmpty {
                cachedPrompt = text
                cachedAt = Date()
            }
        } catch {
            // Keep the last good prompt; a transient router failure must not
            // remove capability awareness from an active turn.
        }
        return cachedPrompt
    }

    func invalidate() {
        cachedAt = nil
    }
}
