import Foundation

/// Thin Swift bridge to the model-router skill (`router.py`).
///
/// The router owns the Gemini key, quota reservations, paid gate, usage ledger
/// and idempotency journal. BionicMetal must never call Gemini directly: it
/// runs `router.py call` / `router.py stream` and consumes the result.
struct RouterClient: Sendable {
    struct ModelInfo: Sendable, Identifiable {
        let name: String
        let tier: String
        let family: String
        var id: String { name }
        var isFree: Bool { tier == "free" }
    }

    struct Reply {
        let model: String
        let family: String
        let requestedFamily: String
        let text: String
        let usage: [String: Any]
        let costUSD: Double?
        let notionalUSD: Double?
        let reconciled: Bool
    }

    struct Failure: Error, LocalizedError, Sendable {
        let code: Int32
        let kind: String
        let detail: String
        var errorDescription: String? {
            "router \(kind) (exit \(code)): \(detail)"
        }
    }

    /// Stable workspace identity passed through MODEL_ROUTER_WORKSPACE.
    /// ChatModel updates this when the active workspace changes.
    nonisolated(unsafe) static var workspaceID = "BionicMetal"

    let scriptURL: URL
    let pythonURL: URL

    init?(scriptURL: URL? = nil,
          pythonURL: URL? = nil,
          environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let script = scriptURL ?? Self.locateScript(environment: environment) else {
            return nil
        }
        self.scriptURL = script
        if let pythonURL {
            self.pythonURL = pythonURL
        } else if let custom = environment["MODEL_ROUTER_PYTHON"], !custom.isEmpty {
            self.pythonURL = URL(fileURLWithPath: custom)
        } else {
            self.pythonURL = Self.locatePython()
        }
    }

    /// Finder-launched apps inherit a minimal PATH, so prefer an absolute
    /// interpreter. The router is stdlib-only; any Python 3.9+ works.
    static func locatePython() -> URL {
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3",
        ]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: "/usr/bin/env")
    }

    static func locateScript(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        if let explicit = environment["MODEL_ROUTER_SCRIPT"], !explicit.isEmpty {
            let url = URL(fileURLWithPath: explicit)
            if FileManager.default.isReadableFile(atPath: url.path) { return url }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidates = [
            home.appendingPathComponent(".lmstudio/skills/model-router/router.py"),
            cwd.appendingPathComponent("skills/model-router/router.py"),
            cwd.appendingPathComponent(".agents/skills/model-router/router.py"),
        ]
        return candidates.first {
            FileManager.default.isReadableFile(atPath: $0.path)
        }
    }

    static var isAvailable: Bool { locateScript() != nil }

    // MARK: - Public commands

    func listGeminiModels() async throws -> [ModelInfo] {
        let data = try await run(["list", "--provider", "gemini", "--json"])
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw Failure(code: 1, kind: "decode", detail: "list output is not a JSON array")
        }
        return rows.compactMap { row in
            guard let model = row["model"] as? [String: Any],
                  let name = (model["name"] as? String)?.replacingOccurrences(of: "models/", with: "") else {
                return nil
            }
            return ModelInfo(name: name,
                             tier: model["tier"] as? String ?? "gated",
                             family: model["family"] as? String ?? "gemini-other")
        }
    }

    func hasGeminiKey() async -> Bool {
        guard let data = try? await run(["status", "--json"]),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return obj["gemini_key_present"] as? Bool ?? false
    }

    func dispatch(task: String, complexity: String = "medium",
                  priority: String = "normal",
                  latencySensitive: Bool = false) async throws -> [String: Any] {
        var args = ["dispatch", "--task", task, "--complexity", complexity,
                    "--priority", priority, "--json"]
        if latencySensitive { args.append("--latency-sensitive") }
        let data = try await run(args)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(code: 1, kind: "decode", detail: "dispatch output is not an object")
        }
        return obj
    }

    func call(model: String, body: [String: Any],
              maxOutputTokens: Int? = nil,
              approvalTopic: String? = nil) async throws -> Reply {
        let bodyFile = try writeBody(body)
        defer { try? FileManager.default.removeItem(at: bodyFile) }
        var args = ["call", "--model", model, "--body-file", bodyFile.path, "--json"]
        if let maxOutputTokens { args += ["--max-output-tokens", String(maxOutputTokens)] }
        if let approvalTopic { args += ["--approval-topic", approvalTopic] }
        let data = try await run(args)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = obj["reply"] as? String else {
            throw Failure(code: 1, kind: "decode", detail: "call output missing reply")
        }
        return Reply(model: obj["model"] as? String ?? model,
                     family: obj["family"] as? String ?? "gemini-other",
                     requestedFamily: obj["requested_family"] as? String ?? model,
                     text: text,
                     usage: obj["usage"] as? [String: Any] ?? [:],
                     costUSD: obj["cost_usd"] as? Double,
                     notionalUSD: obj["notional_usd"] as? Double,
                     reconciled: obj["reconciled"] as? Bool ?? false)
    }

    /// Streams text deltas from `router.py stream` (Gemini SSE passthrough).
    func streamText(model: String, body: [String: Any],
                    maxOutputTokens: Int? = nil,
                    approvalTopic: String? = nil) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            guard let bodyFile = try? writeBody(body) else {
                continuation.finish(throwing: Failure(code: 1, kind: "io",
                                                      detail: "could not write request body"))
                return
            }
            let process = Process()
            process.executableURL = pythonURL
            var args = commandArguments(["stream", "--model", model,
                                         "--body-file", bodyFile.path])
            if let maxOutputTokens { args += ["--max-output-tokens", String(maxOutputTokens)] }
            if let approvalTopic { args += ["--approval-topic", approvalTopic] }
            process.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["MODEL_ROUTER_WORKSPACE"] = Self.workspaceID
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let state = StreamState()
            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { return }
                state.buffer.append(data)
                while let newline = state.buffer.firstIndex(of: 0x0A) {
                    let lineData = state.buffer[state.buffer.startIndex..<newline]
                    state.buffer.removeSubrange(state.buffer.startIndex...newline)
                    let line = String(decoding: lineData, as: UTF8.self)
                    guard let event = SSEParser.event(from: line) else { continue }
                    if let error = event.error {
                        continuation.finish(throwing: Failure(code: 1, kind: "stream", detail: error))
                        return
                    }
                    if let text = event.text, !text.isEmpty {
                        continuation.yield(text)
                    }
                }
            }

            process.terminationHandler = { finished in
                outPipe.fileHandleForReading.readabilityHandler = nil
                try? FileManager.default.removeItem(at: bodyFile)
                if finished.terminationStatus != 0 {
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    continuation.finish(throwing: Self.failure(from: errData,
                                                               code: finished.terminationStatus))
                } else {
                    continuation.finish()
                }
            }

            do {
                try process.run()
            } catch {
                try? FileManager.default.removeItem(at: bodyFile)
                continuation.finish(throwing: error)
            }

            continuation.onTermination = { _ in
                if process.isRunning { process.terminate() }
            }
        }
    }

    func logUsage(model: String, tokensIn: Int, tokensOut: Int,
                  duration: Double? = nil, family: String? = nil) async {
        _ = try? await run(Self.logArguments(model: model, tokensIn: tokensIn,
                                             tokensOut: tokensOut,
                                             duration: duration, family: family))
    }

    static func logArguments(model: String, tokensIn: Int, tokensOut: Int,
                             duration: Double?, family: String?) -> [String] {
        var args = ["log", "--model", model,
                    "--tokens-in", String(tokensIn),
                    "--tokens-out", String(tokensOut), "--json"]
        if let duration { args += ["--duration-s", String(duration)] }
        if let family { args += ["--family", family] }
        return args
    }

    func announce(event: String, task: String? = nil, model: String? = nil,
                  note: String? = nil, id: String? = nil) async throws -> [String: Any] {
        var args = ["announce", "--event", event, "--json"]
        if let task { args += ["--task", task] }
        if let model { args += ["--model", model] }
        if let note { args += ["--note", note] }
        if let id { args += ["--id", id] }
        let data = try await run(args)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func status() async throws -> [String: Any] {
        let data = try await run(["status", "--json"])
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(code: 1, kind: "decode", detail: "status output is not an object")
        }
        return obj
    }

    func cost(days: Int = 7) async throws -> [String: Any] {
        let data = try await run(["cost", "--days", String(days), "--json"])
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(code: 1, kind: "decode", detail: "cost output is not an object")
        }
        return obj
    }

    // MARK: - Process plumbing

    private func run(_ args: [String]) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            try self.runBlocking(args)
        }.value
    }

    private func runBlocking(_ args: [String]) throws -> Data {
        let process = Process()
        process.executableURL = pythonURL
        process.arguments = commandArguments(args)
        var env = ProcessInfo.processInfo.environment
        env["MODEL_ROUTER_WORKSPACE"] = Self.workspaceID
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()

        var stderrData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw Self.failure(from: stderrData, code: process.terminationStatus)
        }
        return stdout
    }

    /// Blocking variant used at the end of a stream so usage is never lost when
    /// the app is terminating or the streaming task is cancelled.
    func logUsageSync(model: String, tokensIn: Int, tokensOut: Int,
                      duration: Double? = nil, family: String? = nil) {
        _ = try? runBlocking(Self.logArguments(model: model, tokensIn: tokensIn,
                                               tokensOut: tokensOut,
                                               duration: duration, family: family))
    }

    private func commandArguments(_ args: [String]) -> [String] {
        Self.commandArguments(script: scriptURL, python: pythonURL, args: args)
    }

    private static func commandArguments(script: URL, python: URL,
                                         args: [String]) -> [String] {
        if python.path == "/usr/bin/env" {
            return ["python3", script.path] + args
        }
        return [script.path] + args
    }

    private static func readAll(_ handle: FileHandle) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: handle.readDataToEndOfFile())
            }
        }
    }

    private static func failure(from data: Data, code: Int32) -> Failure {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return Failure(code: code,
                           kind: obj["error"] as? String ?? "error",
                           detail: obj["detail"] as? String ?? "router failed")
        }
        let text = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Failure(code: code, kind: "error",
                       detail: text.isEmpty ? "router failed" : String(text.prefix(800)))
    }

    private func writeBody(_ body: [String: Any]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BionicMetalRouter", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(UUID().uuidString + ".json")
        let data = try JSONSerialization.data(withJSONObject: body)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Shared mutable buffer for the readability handler.
    private final class StreamState: @unchecked Sendable {
        var buffer = Data()
    }
}

extension RouterClient {
    /// Builds a Gemini generateContent/streamGenerateContent body from chat
    /// messages. Tool results are preserved as user-visible text rather than
    /// silently dropped.
    static func geminiBody(messages: [ChatMessage]) -> [String: Any] {
        let system = messages.filter { $0.role == "system" }
            .map(\.content).joined(separator: "\n")
        let contents: [[String: Any]] = messages
            .filter { $0.role != "system" }
            .map { message in
                var text = message.content
                if message.role == "tool" {
                    text = "Tool result:\n" + text
                }
                return ["role": message.role == "assistant" ? "model" : "user",
                        "parts": [["text": text]]]
            }
        var body: [String: Any] = ["contents": contents]
        if !system.isEmpty {
            body["systemInstruction"] = ["parts": [["text": system]]]
        }
        return body
    }
}
