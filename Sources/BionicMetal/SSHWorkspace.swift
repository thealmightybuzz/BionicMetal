import Foundation

struct SSHConfig: Codable, Hashable {
    var user: String
    var host: String
    var port: Int = 22
    var identity: String = ""
    var root: String = "~"

    var label: String { "\(user)@\(host)" }
}

struct RemoteEntry: Identifiable, Hashable {
    let name: String
    let path: String      // absolute remote path
    let isDir: Bool
    var id: String { path }
}

enum SSHError: Error, LocalizedError {
    case commandFailed(String)
    case unsafePath(String)
    case tooLarge
    case unavailable

    var errorDescription: String? {
        switch self {
        case .commandFailed(let message): return message
        case .unsafePath(let path): return "path escapes the workspace root: \(path)"
        case .tooLarge: return "file is too large to open here"
        case .unavailable: return "ssh is not available"
        }
    }
}

/// Minimal, dependency-free SSH transport for remote Bionic workspaces.
/// Uses the system OpenSSH client in BatchMode with connection multiplexing.
final class SSHClient {
    let config: SSHConfig
    private var rootCache: String?

    init(config: SSHConfig) { self.config = config }

    private static func sq(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func hostArguments() -> [String] {
        var args = [
            "-o", "BatchMode=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=6",
            "-o", "ControlMaster=auto",
            "-o", "ControlPath=\(NSHomeDirectory())/.ssh/bionic-metal-%C",
            "-o", "ControlPersist=60",
            "-p", String(config.port),
        ]
        if !config.identity.isEmpty {
            args += ["-i", (config.identity as NSString).expandingTildeInPath]
        }
        args.append("\(config.user)@\(config.host)")
        return args
    }

    @discardableResult
    func run(_ script: String, timeout: TimeInterval = 20,
             stdin: Data? = nil) throws -> (status: Int32, output: String, error: String) {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/ssh") else {
            throw SSHError.unavailable
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        // ssh joins argv with spaces; pass the script as ONE command string so
        // remote quoting survives.
        process.arguments = hostArguments() + [script]
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = stdin == nil ? FileHandle.nullDevice : inPipe

        final class Buffer: @unchecked Sendable {
            var out = Data()
            var err = Data()
            let group = DispatchGroup()
        }
        let buffer = Buffer()
        buffer.group.enter()
        DispatchQueue.global(qos: .utility).async {
            buffer.out = outPipe.fileHandleForReading.readDataToEndOfFile()
            buffer.group.leave()
        }
        let errGroup = DispatchGroup()
        errGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            buffer.err = errPipe.fileHandleForReading.readDataToEndOfFile()
            errGroup.leave()
        }

        do { try process.run() } catch {
            try? inPipe.fileHandleForWriting.close()
            throw SSHError.commandFailed("ssh failed to launch: \(error.localizedDescription)")
        }
        if let stdin {
            DispatchQueue.global(qos: .utility).async {
                try? inPipe.fileHandleForWriting.write(contentsOf: stdin)
                try? inPipe.fileHandleForWriting.close()
            }
        } else {
            try? inPipe.fileHandleForWriting.close()
        }

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { usleep(50_000) }
        if process.isRunning {
            process.terminate()
            usleep(200_000)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        buffer.group.wait()
        errGroup.wait()
        return (process.terminationStatus,
                String(decoding: buffer.out, as: UTF8.self),
                String(decoding: buffer.err, as: UTF8.self))
    }

    func check() throws -> String {
        let result = try run("pwd -P && uname -srm")
        guard result.status == 0 else {
            throw SSHError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func resolvedRoot() throws -> String {
        if let rootCache { return rootCache }
        let result = try run("cd \(Self.sq(config.root)) && pwd -P")
        guard result.status == 0 else {
            throw SSHError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        let root = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        rootCache = root
        return root
    }

    private func absolutePath(_ input: String) throws -> String {
        let root = try resolvedRoot()
        let path: String
        if input.hasPrefix("/") {
            path = input
        } else {
            let components = input
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .split(separator: "/").map(String.init)
            path = ([root] + components).joined(separator: "/")
        }
        guard !path.split(separator: "/").contains("..") else {
            throw SSHError.unsafePath(input)
        }
        guard path == root || path.hasPrefix(root + "/") else {
            throw SSHError.unsafePath(input)
        }
        return path
    }

    /// Resolve symlinks of the target's parent and verify containment.
    private func assertContained(_ path: String) throws {
        let root = try resolvedRoot()
        if path == root { return }   // the workspace root itself is always valid
        let parent = (path as NSString).deletingLastPathComponent
        let result = try run("cd \(Self.sq(parent)) && pwd -P")
        guard result.status == 0 else {
            throw SSHError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        let realParent = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard realParent == root || realParent.hasPrefix(root + "/") else {
            throw SSHError.unsafePath(path)
        }
    }

    func list(_ relative: String) throws -> [RemoteEntry] {
        let path = try absolutePath(relative)
        try assertContained(path)
        let result = try run("cd \(Self.sq(path)) && pwd -P && LC_ALL=C ls -1Ap")
        guard result.status == 0 else {
            throw SSHError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        var lines = result.output.split(whereSeparator: \.isNewline).map(String.init)
        guard !lines.isEmpty else { return [] }
        let base = lines.removeFirst().trimmingCharacters(in: .whitespaces)
        let entries: [RemoteEntry] = lines.compactMap { line in
            guard line != "./" && line != "../" && !line.isEmpty else { return nil }
            let isDir = line.hasSuffix("/")
            let name = isDir ? String(line.dropLast()) : line
            return RemoteEntry(name: name, path: base + "/" + name, isDir: isDir)
        }
        return entries.sorted { lhs, rhs in
            if lhs.isDir != rhs.isDir { return lhs.isDir }
            return lhs.name.lowercased() < rhs.name.lowercased()
        }
    }

    func read(_ relative: String, maxBytes: Int = 2_000_000) throws -> String {
        let path = try absolutePath(relative)
        try assertContained(path)
        let size = try run("wc -c < \(Self.sq(path))")
        if let value = Int(size.output.trimmingCharacters(in: .whitespacesAndNewlines)),
           value > maxBytes {
            throw SSHError.tooLarge
        }
        let result = try run("cat \(Self.sq(path))")
        guard result.status == 0 else {
            throw SSHError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return result.output
    }

    func write(_ relative: String, content: String) throws {
        let path = try absolutePath(relative)
        let parent = (path as NSString).deletingLastPathComponent
        let mk = try run("mkdir -p \(Self.sq(parent))")
        guard mk.status == 0 else {
            throw SSHError.commandFailed(mk.error.isEmpty ? mk.output : mk.error)
        }
        try assertContained(path)
        let payload = Data(content.utf8).base64EncodedString() + "\n"
        let script = "base64 -D > \(Self.sq(path)).mb.tmp 2>/dev/null || base64 -d > \(Self.sq(path)).mb.tmp; " +
            "mv -f \(Self.sq(path)).mb.tmp \(Self.sq(path)) && chmod 600 \(Self.sq(path))"
        let result = try run(script, stdin: Data(payload.utf8))
        guard result.status == 0 else {
            let message = result.error.isEmpty ? result.output : result.error
            throw SSHError.commandFailed(message.isEmpty ? "remote write failed" : message)
        }
    }

    func runCommand(_ command: String, timeout: TimeInterval = 30) throws -> (Int32, String) {
        let root = try resolvedRoot()
        let result = try run("cd \(Self.sq(root)) && \(command)", timeout: timeout)
        return (result.status, result.output + result.error)
    }
}
