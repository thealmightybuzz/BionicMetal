import Foundation

struct ToolCall: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var arguments: String  // raw JSON object
}

enum ToolResult {
    case ok(String)
    case error(String)

    var text: String {
        switch self {
        case .ok(let s): return s
        case .error(let s): return "ERROR: " + s
        }
    }
}

/// Workspace-sandboxed tool registry exposed to the model via native
/// OpenAI tool_calls. Tool execution approval is selected by ToolPreferences.
/// The backend decides whether operations run locally (sandbox) or on a remote
/// Bionic machine over SSH.
final class ToolRegistry: @unchecked Sendable {
    let backend: WorkspaceBackend

    init(backend: WorkspaceBackend) {
        self.backend = backend
    }

    convenience init(workspace: URL) {
        self.init(backend: LocalBackend(workspace: workspace))
    }

    convenience init(ssh config: SSHConfig) {
        self.init(backend: SSHBackend(config: config))
    }

    /// OpenAI `tools` array (JSON-serializable dictionaries).
    ///
    /// Dispatcher tools are appended when the dispatcher is installed: they are
    /// a property of the app, not of the workspace backend, so they stay
    /// available on remote workspaces too.
    static var specs: [[String: Any]] {
        specs(includeDispatcher: DispatcherTools.isAvailable)
    }

    static func specs(includeWorkspace: Bool = true,
                      includeDispatcher: Bool) -> [[String: Any]] {
        let workspaceTools: [[String: Any]] = [
            ["type": "function", "function": [
                "name": "list_dir",
                "description": "List a directory inside the workspace. Returns entries; directories end with /.",
                "parameters": ["type": "object",
                               "properties": ["path": ["type": "string",
                                                      "description": "relative path, default ."]],
                               "required": [] as [String]]]],
            ["type": "function", "function": [
                "name": "read_file",
                "description": "Read a UTF-8 text file inside the workspace (max 64 KB).",
                "parameters": ["type": "object",
                               "properties": ["path": ["type": "string"]],
                               "required": ["path"]]]],
            ["type": "function", "function": [
                "name": "write_file",
                "description": "Create or overwrite a text file inside the workspace. May require approval based on tool policy.",
                "parameters": ["type": "object",
                               "properties": ["path": ["type": "string"],
                                              "content": ["type": "string"]],
                               "required": ["path", "content"]]]],
            ["type": "function", "function": [
                "name": "run_shell",
                "description": "Run a shell command in the workspace (30 s timeout). May require approval based on tool policy.",
                "parameters": ["type": "object",
                               "properties": ["command": ["type": "string"]],
                               "required": ["command"]]]],
        ]
        let workspace = includeWorkspace ? workspaceTools : []
        return workspace + (includeDispatcher ? DispatcherTools.specs : [])
    }

    /// Unified entry point for the agent loop: routes dispatcher tools to the
    /// async broker and everything else to the synchronous sandbox executor.
    func executeAny(name: String, argumentsJSON: String) async -> ToolResult {
        if DispatcherTools.handles(name) {
            // Dispatcher tools exist only in Dispatch mode; in Single mode the
            // primary model executes everything itself.
            guard await RouterControlSettings.shared.enabled else {
                return .error("dispatcher tools are unavailable in Single mode")
            }
            return await DispatcherTools.execute(name: name,
                                                argumentsJSON: argumentsJSON)
        }
        return execute(name: name, argumentsJSON: argumentsJSON)
    }

    func execute(name: String, argumentsJSON: String) -> ToolResult {
        guard let data = argumentsJSON.data(using: .utf8),
              let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .error("arguments are not a JSON object")
        }
        switch name {
        case "list_dir":
            return backend.list(path: args["path"] as? String ?? ".")
        case "read_file":
            guard let path = args["path"] as? String else { return .error("missing path") }
            return backend.read(path: path)
        case "write_file":
            guard let path = args["path"] as? String,
                  let content = args["content"] as? String else {
                return .error("missing path/content")
            }
            return backend.write(path: path, content: content)
        case "run_shell":
            guard let command = args["command"] as? String else { return .error("missing command") }
            return backend.run(command: command)
        default:
            return .error("unknown tool: \(name)")
        }
    }
}
