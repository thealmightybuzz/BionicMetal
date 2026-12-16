import Foundation

/// Resolves the agent/session workspace folder.
///
/// Launching a `.app` from Finder gives the process a working directory of `/`,
/// which is not a usable workspace. Priority:
///   1. `COWCAT_AI_WORKSPACE` env (explicit override; legacy BIONIC_METAL_WORKSPACE and METAL_BIONIC_WORKSPACE still accepted)
///   2. persisted folder chosen in Settings
///   3. current directory, if writable (CLI launches)
///   4. a single existing `.bionic-metal`/`.metal-bionic` project under ~/Documents
///   5. `~/Documents/cowcat.ai` (created)
enum WorkspaceLocation {
    static let pathKey = "BionicMetalWorkspacePath"

    static func resolve() -> URL {
        let fm = FileManager.default
        if let env = ProcessInfo.processInfo.environment["COWCAT_AI_WORKSPACE"]
            ?? ProcessInfo.processInfo.environment["BIONIC_METAL_WORKSPACE"]
            ?? ProcessInfo.processInfo.environment["METAL_BIONIC_WORKSPACE"],
           !env.isEmpty {
            return URL(fileURLWithPath: env).standardizedFileURL
        }
        if let stored = UserDefaults.standard.string(forKey: pathKey), !stored.isEmpty {
            let url = URL(fileURLWithPath: stored).standardizedFileURL
            if isUsableDirectory(url) { return url }
        }
        // A stale stored path (for example after the workspace folder was
        // renamed) used to fall through to "any project with .bionic-metal",
        // which could silently adopt an unrelated folder. Prefer the app-named
        // project directory when it exists.
        let named = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/cowcat.ai", isDirectory: true)
        if isUsableDirectory(named) {
            setPath(named)
            return named
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath).standardizedFileURL
        if isUsableDirectory(cwd) {
            // Remember GUI-less project launches, but never let a flag-only run
            // (selftests, --ws-state, diagnostics) overwrite the folder the
            // user chose in the app.
            let hasFlags = CommandLine.arguments.dropFirst()
                .contains { $0.hasPrefix("-") }
            if !hasFlags { setPath(cwd) }
            return cwd
        }
        if let detected = detectExistingWorkspace() {
            setPath(detected)
            return detected
        }
        let fallback = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/cowcat.ai", isDirectory: true)
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        setPath(fallback)
        return fallback
    }

    static func setPath(_ url: URL) {
        UserDefaults.standard.set(url.standardizedFileURL.path, forKey: pathKey)
    }

    static func persistedPath() -> String? {
        UserDefaults.standard.string(forKey: pathKey)
    }

    private static func isUsableDirectory(_ url: URL) -> Bool {
        guard url.path != "/" else { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              isDir.boolValue else { return false }
        return FileManager.default.isWritableFile(atPath: url.path)
    }

    /// Finds a project folder that already contains MetalBionic/cowcat.ai
    /// session state, so a Finder launch re-attaches to existing history.
    private static func detectExistingWorkspace() -> URL? {
        let docs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: docs, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return nil }
        var found: [URL] = []
        for dir in items {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            else { continue }
            let candidates = [".bionic-metal", ".metal-bionic"]
            if candidates.contains(where: {
                FileManager.default.fileExists(
                    atPath: dir.appendingPathComponent($0).path)
            }) {
                found.append(dir)
            }
        }
        return found.count == 1 ? found[0] : nil
    }
}
