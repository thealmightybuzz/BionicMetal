import Foundation

/// Migrates preferences written before the MetalBionic -> BionicMetal rename.
/// The bundle identifier changed, so old preferences live in a different
/// UserDefaults domain; without this, saved workspaces/selection disappear.
enum DefaultsMigration {
    private static let marker = "BionicMetalLegacyMigrationDone"

    private static let keyPairs: [(current: String, legacy: String)] = [
        ("BionicMetalBaseURL", "MetalBionicBaseURL"),
        ("BionicMetalCustomWorkspaces", "MetalBionicCustomWorkspaces"),
        ("BionicMetalActiveWorkspace", "MetalBionicActiveWorkspace"),
        ("BionicMetalSplit", "MetalBionicSplit"),
    ]

    /// Old domains: the pre-rename app bundle and the bare CLI binary.
    private static let legacyDomains = ["local.metalbionic.app", "MetalBionic"]

    static func run() {
        let current = UserDefaults.standard
        guard !current.bool(forKey: marker) else { return }

        var migrated = false
        for pair in keyPairs {
            if current.object(forKey: pair.current) == nil {
                for domain in legacyDomains {
                    guard let legacy = UserDefaults(suiteName: domain),
                          let value = legacy.object(forKey: pair.legacy) else { continue }
                    // Only migrate values with the expected type (older builds
                    // wrote a count into one of these keys).
                    if pair.current.hasSuffix("CustomWorkspaces"), !(value is Data) {
                        continue
                    }
                    current.set(value, forKey: pair.current)
                    migrated = true
                    break
                }
            }
        }

        // Special case: the rename defaulted the active workspace back to
        // "local" even though the user had selected a remote one.
        if let active = current.string(forKey: "BionicMetalActiveWorkspace"),
           active == "local" {
            for domain in legacyDomains {
                guard let legacy = UserDefaults(suiteName: domain),
                      let oldActive = legacy.string(forKey: "MetalBionicActiveWorkspace"),
                      !oldActive.isEmpty, oldActive != "local" else { continue }
                current.set(oldActive, forKey: "BionicMetalActiveWorkspace")
                migrated = true
                break
            }
        }

        current.set(true, forKey: marker)
        if migrated {
            FileHandle.standardError.write(
                Data("BionicMetal: migrated preferences from previous install\n".utf8))
        }
    }
}
