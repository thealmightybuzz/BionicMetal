import Foundation

private func metalBionicCrashDirectory() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/BionicMetal", isDirectory: true)
}

private func metalBionicHandleUncaught(_ exception: NSException) {
    let dir = metalBionicCrashDirectory()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let stamp = Int(Date().timeIntervalSince1970)
    let url = dir.appendingPathComponent("crash-\(stamp).log")
    let text = """
    Uncaught exception: \(exception.name.rawValue)
    Reason: \(exception.reason ?? "unknown")
    Stack:
    \(exception.callStackSymbols.joined(separator: "\n"))
    """
    try? text.write(to: url, atomically: true, encoding: .utf8)
}

/// Uncaught exceptions are logged to
/// ~/Library/Logs/BionicMetal/crash-<timestamp>.log
enum CrashLogger {
    static let logDirectory: URL = metalBionicCrashDirectory()

    static func install() {
        try? FileManager.default.createDirectory(at: logDirectory,
                                                 withIntermediateDirectories: true)
        NSSetUncaughtExceptionHandler(metalBionicHandleUncaught)
    }
}
