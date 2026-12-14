import Foundation

/// Writes UTF-8 text to a file creating it with 0600 permissions from the
/// start (owner-only read/write), so research/session/crash artifacts are never
/// briefly world-readable. Uses FileHandle.createFile which honors the mode.
func secureWrite(_ text: String, to url: URL, atomically: Bool = true) throws {
    if atomically {
        // Atomic path: write to a temp sibling then rename, ensuring the final
        // file ends up 0600 while the rename is atomic.
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        let temp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(Int(Date().timeIntervalSince1970))")
        try createFile0600(text.data(using: .utf8) ?? Data(), at: temp)
        _ = try fm.replaceItemAt(url, withItemAt: temp)
    } else {
        try createFile0600(text.data(using: .utf8) ?? Data(), at: url)
    }
}

/// Creates (or overwrites) a file via FileHandle.createFile with 0600 mode.
private func createFile0600(_ data: Data, at url: URL) throws {
    let dir = url.deletingLastPathComponent()
    if !FileManager.default.fileExists(atPath: dir.path) {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    // createFile truncates to empty when the file exists, honoring owner-only
    // semantics on fresh creation via the 0o600 mode attribute.
    let created = FileManager.default.createFile(
        atPath: url.path, contents: nil,
        attributes: [.posixPermissions: 0o600])
    guard created else {
        throw NSError(domain: "BionicMetal", code: 96, userInfo: [
            NSLocalizedDescriptionKey: "could not create file at \(url.path)"])
    }
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.truncate(atOffset: 0)
    try handle.write(contentsOf: data)
    // Belt and suspenders: enforce the mode in case of a pre-existing file.
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o600], ofItemAtPath: url.path)
}
