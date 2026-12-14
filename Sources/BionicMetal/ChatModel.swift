import AppKit
import SwiftUI

struct StoredMessage: Codable {
    var role: String
    var text: String
    var toolCallId: String?
    var toolName: String?
    var toolCalls: [ToolCall]?
}

struct SessionIndexEntry: Codable, Identifiable {
    var id: String
    var title: String
    var updated: Date
}

struct StoredSession: Codable {
    var id: String
    var title: String
    var model: String
    var messages: [StoredMessage]
    var updated: Date
    var reasoning: String?
}

@MainActor
final class ChatModel: ObservableObject {
    enum Role: String { case user, assistant, system, tool }

    struct Message: Identifiable {
        let id = UUID()
        var role: Role
        var text: String
        var toolCallId: String? = nil
        var toolName: String? = nil
        var toolCalls: [ToolCall] = []
    }

    struct PendingApproval: Identifiable {
        let id = UUID()
        let call: ToolCall
    }

    @Published var messages: [Message] = []
    @Published var input: String = ""
    @Published var models: [AppModel] = []
    @Published var selectedModel: String = ""
    @Published var reasoning: String = "auto"
    @Published var serverURLString: String = AppSettings.serverURLString()
    @Published var isStreaming = false
    @Published var status = "connecting…"
    @Published var pendingApproval: PendingApproval?
    @Published var sessions: [SessionIndexEntry] = []
    @Published var currentSessionId: String = ""
    @Published var workspaceName = ""
    @Published var workspaces: [Workspace] = []
    @Published var activeWorkspaceID: String = WorkspaceStore.activeID()

    @Published var workspaceURL: URL
    private var client: LLMClient
    private var tools: ToolRegistry
    /// Shared across windows: all session writes serialize through one queue so
    /// multiple tabbed windows cannot interleave index/session files.
    private static let sessionIOQueue = DispatchQueue(label: "com.bionicmetal.session.io")
    /// Main-actor-only claim set: prevents two windows opening the same session.
    private static var claimedSessions = Set<String>()
    private var streamTask: Task<Void, Never>?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var approvalTimeoutTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?

    @Published private(set) var transcript: NSAttributedString = NSAttributedString()
    private var transcriptCache = NSMutableAttributedString()
    private var transcriptLastBlockRange: NSRange?
    private var renderedMessageCount = -1

    /// Token budget for the rendered transcript window (~heuristic estimate).
    /// Older messages are dropped whole (never split mid-message) past this.
    static let tokenBudget = 100_000

    // MARK: - Transcript cache (incremental assembly)

    private func refreshTranscript() {
        if messages.isEmpty {
            transcriptCache = NSMutableAttributedString(
                attributedString: TranscriptBuilder.welcome())
            transcriptLastBlockRange = nil
            renderedMessageCount = 0
            transcript = transcriptCache
            return
        }
        if renderedMessageCount != messages.count || transcriptLastBlockRange == nil {
            rebuildTranscriptCache()
        } else {
            updateLastTranscriptBlock()
        }
    }

    private func rebuildTranscriptCache() {
        let (window, dropped) = TranscriptBuilder.windowed(
            messages: messages, tokenBudget: Self.tokenBudget)
        let cache = NSMutableAttributedString()
        if dropped > 0 { cache.append(TranscriptBuilder.marker()) }
        var lastRange = NSRange(location: 0, length: 0)
        for message in window {
            let start = cache.length
            cache.append(TranscriptBuilder.block(for: message))
            lastRange = NSRange(location: start, length: cache.length - start)
        }
        transcriptCache = cache
        transcriptLastBlockRange = lastRange
        renderedMessageCount = messages.count
        transcript = transcriptCache
    }

    /// Only the last (streaming) message changed: re-render just that block.
    private func updateLastTranscriptBlock() {
        guard let last = messages.last, let range = transcriptLastBlockRange,
              range.location + range.length <= transcriptCache.length else {
            rebuildTranscriptCache()
            return
        }
        transcriptCache.deleteCharacters(in: range)
        let block = TranscriptBuilder.block(for: last)
        transcriptCache.append(block)
        transcriptLastBlockRange = NSRange(location: range.location, length: block.length)
        transcript = transcriptCache
    }

    init() {
        let resolvedWorkspace = WorkspaceLocation.resolve()
        workspaceURL = resolvedWorkspace
        workspaceName = resolvedWorkspace.lastPathComponent

        // Startup stays fast: only local + persisted custom workspaces here.
        // LM Link discovery spawns the `lms` CLI, so it runs asynchronously
        // (ContentView .task → refreshWorkspaces) and never blocks launch.
        var all = [WorkspaceStore.localWorkspace()]
        all += WorkspaceStore.customWorkspaces()
        all += WorkspaceStore.cachedLinkWorkspaces()
        workspaces = all
        let wanted = WorkspaceStore.activeID()
        let active = all.first(where: { $0.id == wanted }) ?? all[0]
        activeWorkspaceID = active.id
        let baseString: String
        switch active.kind {
        case .remoteHTTP:
            baseString = WorkspaceStore.chatBase(for: active.baseURL)
                ?? AppSettings.defaultBaseURL
        default:
            baseString = WorkspaceStore.chatBase(for: AppSettings.serverURLString())
                ?? AppSettings.defaultBaseURL
        }
        client = LLMClient(baseURL: URL(string: baseString)!)
        tools = ToolRegistry(workspace: resolvedWorkspace)
        if active.kind == .ssh, let config = active.sshConfig {
            tools = ToolRegistry(ssh: config)
        }
        migrateLegacyBaseDirectoryIfNeeded()
        migrateLegacySessionsIfNeeded()
        loadIndex()
        if let first = sessions.first, !Self.claimedSessions.contains(first.id) {
            loadSession(id: first.id)
        } else if activeWorkspaceID != "local" {
            // Selected remote workspace has no history here; prefer the local
            // workspace's existing sessions instead of showing an empty pane.
            let localEntries = sessionEntries(workspaceID: "local")
            if let firstLocal = localEntries.first,
               !Self.claimedSessions.contains(firstLocal.id) {
                activeWorkspaceID = "local"
                WorkspaceStore.setActiveID("local")
                sessions = localEntries
                loadSession(id: firstLocal.id)
            } else {
                // No history anywhere: start fresh under the LOCAL workspace so
                // the app never opens an empty remote pane.
                activeWorkspaceID = "local"
                WorkspaceStore.setActiveID("local")
                newSession()
            }
        } else {
            newSession()
        }
    }

    func changeWorkspaceFolder(_ url: URL) {
        let target = url.standardizedFileURL
        guard target.path != workspaceURL.path else { return }
        if isStreaming { stop() }
        saveCurrent()
        WorkspaceLocation.setPath(target)
        workspaceURL = target
        workspaceName = target.lastPathComponent
        tools = makeTools(for: activeWorkspace)
        sessions = []
        currentSessionId = ""
        messages = []
        migrateLegacyBaseDirectoryIfNeeded()
        migrateLegacySessionsIfNeeded()
        loadIndex()
        if let first = sessions.first, !Self.claimedSessions.contains(first.id) {
            loadSession(id: first.id)
        } else {
            newSession()
        }
        refreshTranscript()
        status = "workspace folder: \(target.path)"
    }

    private func sessionEntries(workspaceID: String) -> [SessionIndexEntry] {
        let idx = stateDir(workspaceID: workspaceID).appendingPathComponent("index.json")
        guard let data = try? Data(contentsOf: idx),
              let decoded = try? JSONDecoder().decode([SessionIndexEntry].self,
                                                      from: data) else { return [] }
        return decoded.sorted { $0.updated > $1.updated }
    }

    // MARK: - Workspaces

    var activeWorkspace: Workspace {
        workspaces.first(where: { $0.id == activeWorkspaceID })
            ?? WorkspaceStore.localWorkspace()
    }

    /// File/shell tools run in the active workspace backend: local sandbox for
    /// local/link workspaces, SSH for remote Bionic machines. HTTP-only remote
    /// workspaces are chat-only.
    var toolsEnabled: Bool {
        activeWorkspace.isLocal || activeWorkspace.kind == .ssh
    }

    private func makeTools(for workspace: Workspace) -> ToolRegistry {
        if workspace.kind == .ssh, let config = workspace.sshConfig {
            return ToolRegistry(ssh: config)
        }
        return ToolRegistry(workspace: workspaceURL)
    }

    func refreshWorkspaces() async {
        var all = [WorkspaceStore.localWorkspace()]
        all += WorkspaceStore.customWorkspaces()
        // Discovery off the main thread (spawns the lms CLI).
        let links = await Task.detached(priority: .utility) {
            WorkspaceStore.discoverLinkDevices()
        }.value
        if !links.isEmpty {
            WorkspaceStore.saveCachedLinkWorkspaces(links)
        }
        // Fall back to the last known LM Link devices if discovery is briefly
        // unavailable, so remote workspaces never vanish from the switcher.
        all += links.isEmpty ? WorkspaceStore.cachedLinkWorkspaces() : links
        // Probe remote endpoints in parallel, not serially.
        await withTaskGroup(of: (Int, Bool, Int).self) { group in
            for (index, ws) in all.enumerated() where ws.kind == .remoteHTTP {
                group.addTask {
                    let result = await WorkspaceStore.probe(base: ws.baseURL)
                    return (index, result.online, result.models)
                }
            }
            for await (index, online, models) in group {
                all[index].online = online
                all[index].modelCount = models
            }
        }
        workspaces = all
        let storedID = WorkspaceStore.activeID()
        if !all.contains(where: { $0.id == activeWorkspaceID }) {
            if all.contains(where: { $0.id == storedID }) {
                // The persisted link/remote workspace appeared after discovery.
                switchWorkspace(storedID)
            } else {
                activeWorkspaceID = "local"
                WorkspaceStore.setActiveID("local")
            }
        }
    }

    func switchWorkspace(_ id: String) {
        guard id != activeWorkspaceID,
              let ws = workspaces.first(where: { $0.id == id }) else { return }
        if isStreaming { stop() }   // never append a live stream to another workspace
        saveCurrent()
        activeWorkspaceID = id
        WorkspaceStore.setActiveID(id)
        sessions = []
        currentSessionId = ""
        selectedModel = ""
        messages = []
        loadIndex()
        if let first = sessions.first {
            loadSession(id: first.id)
        } else {
            newSession()
        }
        switch ws.kind {
        case .remoteHTTP:
            if let base = WorkspaceStore.chatBase(for: ws.baseURL),
               let url = URL(string: base) {
                client = LLMClient(baseURL: url)
                serverURLString = base
                status = "remote workspace: \(ws.name) · tools off"
            } else {
                status = "invalid remote workspace URL"
            }
        case .ssh:
            let local = WorkspaceStore.chatBase(for: AppSettings.serverURLString())
                ?? AppSettings.defaultBaseURL
            client = LLMClient(baseURL: URL(string: local)!)
            serverURLString = local
            if let cfg = ws.sshConfig {
                status = "ssh workspace: \(cfg.user)@\(cfg.host):\(cfg.root)"
            } else {
                status = "ssh workspace misconfigured"
            }
        default:
            let local = WorkspaceStore.chatBase(for: AppSettings.serverURLString())
                ?? AppSettings.defaultBaseURL
            client = LLMClient(baseURL: URL(string: local)!)
            serverURLString = local
            status = ws.kind == .linkDevice
                ? "linked workspace: \(ws.name) · models via LM Studio bridge"
                : "connected"
        }
        tools = makeTools(for: ws)
        Task { await refreshModels() }
    }

    @discardableResult
    func addSSHWorkspace(name: String, user: String, host: String,
                         port: Int, root: String) -> String? {
        let trimmedUser = user.trimmingCharacters(in: .whitespaces)
        let trimmedHost = host.trimmingCharacters(in: .whitespaces)
        guard !trimmedUser.isEmpty, !trimmedHost.isEmpty else {
            status = "ssh user and host are required"
            return nil
        }
        var custom = WorkspaceStore.customWorkspaces()
        let ws = Workspace(id: "ssh-" + String(UUID().uuidString.prefix(8)).lowercased(),
                           name: name.trimmingCharacters(in: .whitespaces).isEmpty
                               ? trimmedHost : name,
                           kind: .ssh, baseURL: "", deviceIdentifier: nil,
                           loadedModels: [], online: nil, modelCount: nil)
        var configured = ws
        configured.sshUser = trimmedUser
        configured.sshHost = trimmedHost
        configured.sshPort = port > 0 ? port : 22
        configured.sshRoot = root.trimmingCharacters(in: .whitespaces).isEmpty
            ? "~" : root
        custom.append(configured)
        WorkspaceStore.saveCustom(custom)
        Task {
            await refreshWorkspaces()
            switchWorkspace(configured.id)
        }
        return configured.id
    }

    @discardableResult
    func addRemoteWorkspace(name: String, url: String) -> String? {
        guard let base = WorkspaceStore.chatBase(for: url) else {
            status = "invalid remote URL (need http(s)://host:port)"
            return nil
        }
        var custom = WorkspaceStore.customWorkspaces()
        let ws = Workspace(id: "remote-" + String(UUID().uuidString.prefix(8)).lowercased(),
                           name: name.trimmingCharacters(in: .whitespaces).isEmpty
                               ? "Remote" : name,
                           kind: .remoteHTTP, baseURL: base,
                           deviceIdentifier: nil, loadedModels: [],
                           online: nil, modelCount: nil)
        custom.append(ws)
        WorkspaceStore.saveCustom(custom)
        Task {
            await refreshWorkspaces()
            switchWorkspace(ws.id)
        }
        return ws.id
    }

    func removeWorkspace(id: String) {
        guard id.hasPrefix("remote-") else { return }
        var custom = WorkspaceStore.customWorkspaces()
        custom.removeAll { $0.id == id }
        WorkspaceStore.saveCustom(custom)
        if activeWorkspaceID == id { switchWorkspace("local") }
        Task { await refreshWorkspaces() }
    }

    // MARK: - Models

    var geminiKeyAvailable: Bool { ModelCatalog.resolveGeminiKey() != nil }

    func refreshModels() async {
        var catalog: [AppModel] = []
        do {
            let ids = try await client.listModels()
            catalog = ids.filter { !$0.contains("embedding") }.map {
                AppModel(id: AppModel.qualify(provider: .lmstudio, name: $0),
                         provider: .lmstudio, name: $0, label: "◉ " + $0)
            }
            status = "connected"
        } catch {
            status = ModelCatalog.resolveGeminiKey() != nil
                ? "LM Studio offline — cloud models only"
                : "offline — start the LM Studio server"
        }
        catalog += ModelCatalog.geminiModels()
        models = catalog
        if selectedModel.isEmpty || !catalog.contains(where: { $0.id == selectedModel }) {
            selectedModel = catalog.first(where: { $0.id.hasPrefix("lmstudio:qwen3-14b") })?.id
                ?? catalog.first?.id ?? ""
        }
    }

    func saveServerURL(_ value: String) {
        // http(s) only, no embedded credentials.
        guard let base = WorkspaceStore.chatBase(for: value),
              let url = URL(string: base) else {
            status = "invalid server URL (use http(s)://host:port)"
            return
        }
        AppSettings.saveServerURL(base)
        serverURLString = base
        client = LLMClient(baseURL: url)
        Task { await refreshModels() }
    }

    // MARK: - Agent loop

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        guard !selectedModel.isEmpty else {
            status = "pick a model first"
            return
        }
        input = ""
        messages.append(Message(role: .user, text: text))
        refreshTranscript()
        runAgent()
    }

    func regenerate() {
        guard !isStreaming, messages.contains(where: { $0.role == .user }),
              !selectedModel.isEmpty else { return }
        while let last = messages.last, last.role == .assistant || last.role == .tool {
            messages.removeLast()
        }
        refreshTranscript()
        runAgent()
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        if approvalContinuation != nil {
            pendingApproval = nil
            approvalContinuation?.resume(returning: false)
            approvalContinuation = nil
            approvalTimeoutTask?.cancel()
            approvalTimeoutTask = nil
        }
        isStreaming = false
        status = "stopped"
        if let last = messages.last, last.role == .assistant,
           last.text.isEmpty, last.toolCalls.isEmpty {
            messages.removeLast()
        }
        refreshTranscript()
        saveCurrentDebounced()
    }

    func approve() { resolveApproval(true) }
    func deny() { resolveApproval(false) }

    private func resolveApproval(_ approved: Bool) {
        guard let cont = approvalContinuation else { return }  // no double-resume
        approvalTimeoutTask?.cancel()
        approvalTimeoutTask = nil
        approvalContinuation = nil
        pendingApproval = nil
        cont.resume(returning: approved)
    }

    private func runAgent() {
        let modelId = selectedModel
        let (provider, modelName) = AppModel.parse(modelId)
        isStreaming = true
        status = toolsEnabled
            ? "thinking via \(modelName) (\(provider.rawValue))"
            : "thinking via \(modelName) · tools off (remote workspace)"
        streamTask = Task { [weak self] in
            guard let self else { return }
            var rounds = 0
            while rounds < 8 && !Task.isCancelled {
                rounds += 1
                let calls = await self.streamOnce(modelId: modelId)
                if Task.isCancelled || calls.isEmpty { break }
                for call in calls {
                    if Task.isCancelled { break }
                    var approved = true
                    if ToolRegistry.needsApproval(call.name) {
                        approved = await self.requestApproval(call)
                    }
                    if Task.isCancelled { break }
                    let result: ToolResult
                    if approved {
                        self.status = "running \(call.name)…"
                        // Run tools off the main actor: shell calls can wait up to 30 s
                        // and must never freeze the MTKView or the Stop button.
                        let registry = self.tools
                        result = await Task.detached(priority: .userInitiated) {
                            registry.execute(name: call.name,
                                             argumentsJSON: call.arguments)
                        }.value
                    } else {
                        result = .error("User denied permission for \(call.name).")
                    }
                    self.messages.append(Message(role: .tool, text: result.text,
                                                 toolCallId: call.id,
                                                 toolName: call.name))
                    self.refreshTranscript()
                }
                self.saveCurrentDebounced()
            }
            self.isStreaming = false
            if !Task.isCancelled && !self.status.hasPrefix("error") {
                self.status = "connected"
            }
            self.saveCurrentDebounced()
        }
    }

    private func streamOnce(modelId: String) async -> [ToolCall] {
        let (provider, modelName) = AppModel.parse(modelId)
        messages.append(Message(role: .assistant, text: ""))
        refreshTranscript()
        var calls: [ToolCall] = []
        do {
            let history = messages.dropLast().map { chatMessage($0) }
            let stream: AsyncThrowingStream<StreamEvent, Error>
            switch provider {
            case .lmstudio:
                stream = client.streamChat(model: modelName, messages: history,
                                           tools: toolsEnabled ? ToolRegistry.specs : nil,
                                           reasoning: reasoning)
            case .gemini:
                guard let key = ModelCatalog.resolveGeminiKey() else {
                    throw NSError(domain: "BionicMetal", code: 3, userInfo:
                        [NSLocalizedDescriptionKey: "Gemini API key missing"])
                }
                stream = client.streamGemini(model: modelName, messages: history,
                                             apiKey: key)
            }
            // Coalesce streamed tokens: publish UI/transcript updates at ~20 Hz
            // instead of once per token (keeps long transcripts responsive).
            var pendingText = ""
            var lastFlush = Date.distantPast
            for try await event in stream {
                switch event {
                case .text(let delta):
                    pendingText += delta
                    let now = Date()
                    if now.timeIntervalSince(lastFlush) >= 0.05 {
                        if let i = messages.indices.last {
                            messages[i].text += pendingText
                        }
                        pendingText = ""
                        lastFlush = now
                        refreshTranscript()
                    }
                case .toolCalls(let c):
                    calls = c
                }
            }
            if !pendingText.isEmpty {
                if let i = messages.indices.last {
                    messages[i].text += pendingText
                }
                refreshTranscript()
            }
        } catch {
            status = "error: \(error.localizedDescription)"
            if let last = messages.last, last.role == .assistant, last.text.isEmpty {
                messages.removeLast()
            }
            return []
        }
        if let last = messages.indices.last {
            if calls.isEmpty && messages[last].text.isEmpty {
                messages.removeLast()
            } else if !calls.isEmpty {
                messages[last].toolCalls = calls
                if messages[last].text.isEmpty {
                    messages[last].text = "🔧 " + calls.map(\.name).joined(separator: ", ")
                }
            }
        }
        refreshTranscript()
        return calls
    }

    private func requestApproval(_ call: ToolCall) async -> Bool {
        await withCheckedContinuation { cont in
            pendingApproval = PendingApproval(call: call)
            approvalContinuation = cont
            status = "approval needed: \(call.name)"
            // Auto-deny after 120 s so the agent loop can never hang forever on
            // an approval the user never answers (backgrounded app, no focus).
            // Cancelled by resolveApproval/stop() so a stale fire can't hit a
            // newer approval prompt.
            let timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                if !Task.isCancelled { self?.resolveApproval(false) }
            }
            approvalTimeoutTask = timeout
        }
    }

    private func chatMessage(_ m: Message) -> ChatMessage {
        ChatMessage(role: m.role.rawValue, content: m.text,
                    toolCallId: m.toolCallId,
                    toolCalls: m.toolCalls.isEmpty ? nil : m.toolCalls)
    }

    // MARK: - Sessions (workspace-local persistence)

    private var baseStateDir: URL {
        workspaceURL.appendingPathComponent(".bionic-metal", isDirectory: true)
    }

    private func stateDir(workspaceID: String) -> URL {
        // Only [A-Za-z0-9._-] may reach the filesystem; everything else maps to _.
        let safe = String(workspaceID.map { ch -> Character in
            (ch.isLetter || ch.isNumber || "._-".contains(ch)) ? ch : "_"
        })
        return baseStateDir.appendingPathComponent("workspaces/\(safe)", isDirectory: true)
    }

    private var sessionsDir: URL {
        stateDir(workspaceID: activeWorkspaceID)
            .appendingPathComponent("sessions", isDirectory: true)
    }

    private var indexURL: URL {
        stateDir(workspaceID: activeWorkspaceID).appendingPathComponent("index.json")
    }

    /// One-time move of the pre-rename state directory (`.metal-bionic` →
    /// `.bionic-metal`) so existing sessions survive the rename.
    private func migrateLegacyBaseDirectoryIfNeeded() {
        let fm = FileManager.default
        let legacy = workspaceURL.appendingPathComponent(".metal-bionic", isDirectory: true)
        let current = baseStateDir
        guard fm.fileExists(atPath: legacy.path),
              !fm.fileExists(atPath: current.path) else { return }
        try? fm.moveItem(at: legacy, to: current)
    }

    /// One-time move of the pre-workspace session layout
    /// (`.bionic-metal/{index.json,sessions/}`) into the local workspace folder.
    private func migrateLegacySessionsIfNeeded() {
        let fm = FileManager.default
        let legacyIndex = baseStateDir.appendingPathComponent("index.json")
        let legacySessions = baseStateDir.appendingPathComponent("sessions", isDirectory: true)
        let newDir = stateDir(workspaceID: "local")
        let newIndex = newDir.appendingPathComponent("index.json")
        guard fm.fileExists(atPath: legacyIndex.path),
              !fm.fileExists(atPath: newIndex.path) else { return }
        do {
            try fm.createDirectory(at: newDir, withIntermediateDirectories: true)
            try fm.moveItem(at: legacyIndex, to: newIndex)
        } catch {
            print("BionicMetal migration: index move failed: \(error)")
            return
        }
        let newSessions = newDir.appendingPathComponent("sessions")
        if fm.fileExists(atPath: legacySessions.path) {
            do {
                try fm.moveItem(at: legacySessions, to: newSessions)
            } catch {
                print("BionicMetal migration: sessions move failed: \(error); copying")
                try? fm.copyItem(at: legacySessions, to: newSessions)
            }
        }
    }

    func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([SessionIndexEntry].self, from: data)
        else { sessions = []; return }
        sessions = decoded.sorted { $0.updated > $1.updated }
    }

    func newSession() {
        saveCurrent()
        currentSessionId = String(UUID().uuidString.prefix(8)).lowercased()
        Self.claimedSessions.insert(currentSessionId)
        messages = []
        refreshTranscript()
        status = status.isEmpty ? "new session" : status
        saveCurrent()
    }

    func selectSession(_ id: String) {
        guard let safe = safeSessionID(id), safe != currentSessionId else { return }
        saveCurrent()
        loadSession(id: safe)
    }

    /// Session ids come from an on-disk index; never let one reach the path
    /// unvalidated (defense-in-depth against a tampered index.json).
    private func safeSessionID(_ id: String) -> String? {
        guard !id.isEmpty, !id.contains(".."),
              id.allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) }) else {
            return nil
        }
        return id
    }

    private func loadSession(id: String) {
        guard let id = safeSessionID(id) else { messages = []; return }
        currentSessionId = id
        Self.claimedSessions.insert(id)
        let url = sessionsDir.appendingPathComponent(id + ".json")
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(StoredSession.self, from: data) else {
            messages = []
            return
        }
        messages = stored.messages.map {
            Message(role: Role(rawValue: $0.role) ?? .assistant, text: $0.text,
                    toolCallId: $0.toolCallId, toolName: $0.toolName,
                    toolCalls: $0.toolCalls ?? [])
        }
        if !stored.model.isEmpty {
            selectedModel = stored.model  // provider-qualified; legacy ids still work
        }
        reasoning = stored.reasoning ?? "auto"
        refreshTranscript()
    }

    func saveCurrentDebounced() {
        saveTask?.cancel()
        // Capture the identity + content at schedule time: a late fire must never
        // write one session's messages under a different (newly switched) id.
        let sessionId = currentSessionId
        let snapshot = messages
        let model = selectedModel
        let workspaceID = activeWorkspaceID
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled {
                self?.saveSession(workspaceID: workspaceID, id: sessionId,
                                  messages: snapshot, model: model)
            }
        }
    }

    func saveCurrent() {
        saveSession(workspaceID: activeWorkspaceID, id: currentSessionId,
                    messages: messages, model: selectedModel)
    }

    private func saveSession(workspaceID: String, id: String,
                             messages msgs: [Message], model: String) {
        guard !id.isEmpty else { return }
        let title = msgs.first(where: { $0.role == .user })?.text
            .prefix(60).description.replacingOccurrences(of: "\n", with: " ")
            ?? "New session"
        let stored = StoredSession(
            id: id,
            title: title.isEmpty ? "New session" : title,
            model: model,
            messages: msgs.map {
                StoredMessage(role: $0.role.rawValue, text: $0.text,
                              toolCallId: $0.toolCallId, toolName: $0.toolName,
                              toolCalls: $0.toolCalls.isEmpty ? nil : $0.toolCalls)
            },
            updated: Date(),
            reasoning: reasoning)
        var entries = sessions.filter { $0.id != id }
        entries.append(SessionIndexEntry(id: stored.id, title: stored.title,
                                         updated: stored.updated))
        entries.sort { $0.updated > $1.updated }
        sessions = entries

        let dir = stateDir(workspaceID: workspaceID)
            .appendingPathComponent("sessions", isDirectory: true)
        let idx = stateDir(workspaceID: workspaceID)
            .appendingPathComponent("index.json")
        // Serial background queue (shared process-wide): keeps disk I/O off the
        // main thread without letting out-of-order writes regress the index.
        Self.sessionIOQueue.async { [weak self] in
            do {
                try FileManager.default.createDirectory(at: dir,
                                                        withIntermediateDirectories: true)
                try? FileManager.default.setAttributes([.posixPermissions: 0o700],
                                                       ofItemAtPath: dir.path)
                let enc = JSONEncoder()
                enc.outputFormatting = [.sortedKeys]
                let sessionURL = dir.appendingPathComponent(id + ".json")
                try enc.encode(stored).write(to: sessionURL, options: .atomic)
                // Chat history is private: owner-only permissions.
                try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                       ofItemAtPath: sessionURL.path)
                // Merge with what is on disk so other windows' sessions survive.
                var merged = entries
                if let existingData = try? Data(contentsOf: idx),
                   let existing = try? JSONDecoder().decode(
                       [SessionIndexEntry].self, from: existingData) {
                    var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
                    for entry in entries { byID[entry.id] = entry }
                    merged = byID.values.sorted { $0.updated > $1.updated }
                }
                try enc.encode(merged).write(to: idx, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                       ofItemAtPath: idx.path)
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in
                    self?.status = "session save failed: \(message)"
                }
            }
        }
    }
}

/// Builds transcript attributed strings for the Metal texture path.
enum TranscriptBuilder {
    static let trimMarker = "… earlier context trimmed …\n\n"

    static func welcome() -> NSAttributedString {
        let out = NSMutableAttributedString()
        out.append(NSAttributedString(string: "BionicMetal\n", attributes: [
            .font: NSFont.boldSystemFont(ofSize: 28),
            .foregroundColor: NSColor.white,
        ]))
        out.append(NSAttributedString(
            string: "Agent mode · ask a question or request file/shell work. "
                + "Write and shell tools require approval.\n",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                .foregroundColor: NSColor(calibratedWhite: 0.80, alpha: 1.0),
            ]))
        return out
    }

    static func marker() -> NSAttributedString {
        NSAttributedString(string: trimMarker, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.70, alpha: 1.0),
        ])
    }

    /// One message rendered as label + body + spacer. Rendering a single block
    /// lets the streaming path re-render only the growing message.
    static func block(for m: ChatModel.Message) -> NSAttributedString {
        let out = NSMutableAttributedString()
        switch m.role {
        case .user:
            appendLabel("YOU", color: NSColor(calibratedRed: 0.30, green: 0.95,
                                              blue: 1.0, alpha: 1.0), to: out)
            out.append(MarkdownRenderer.attributed(from: m.text))
        case .assistant:
            if m.text.isEmpty && m.toolCalls.isEmpty { return out }
            appendLabel("ASSISTANT", color: NSColor(calibratedWhite: 0.95, alpha: 1.0),
                        to: out)
            if !m.text.isEmpty {
                out.append(MarkdownRenderer.attributed(from: m.text))
            }
        case .tool:
            appendLabel("TOOL · \(m.toolName ?? "?")",
                        color: NSColor(calibratedRed: 1.0, green: 0.88,
                                       blue: 0.20, alpha: 1.0), to: out)
            out.append(NSAttributedString(styledTool: m.text))
        case .system:
            return out
        }
        out.append(NSAttributedString(string: "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 6)]))
        return out
    }

    /// Heuristic token window: drops oldest messages (whole) until within budget.
    static func windowed(messages: [ChatModel.Message], tokenBudget: Int)
        -> (messages: ArraySlice<ChatModel.Message>, dropped: Int) {
        guard !messages.isEmpty else { return (messages[0...], 0) }
        var estimates = [Int]()
        estimates.reserveCapacity(messages.count)
        var total = 0
        for message in messages {
            let estimate = TokenEstimator.estimate(message.text) + 6  // label/spacing
            estimates.append(estimate)
            total += estimate
        }
        var drop = 0
        while drop < messages.count - 1 && total > tokenBudget {
            total -= estimates[drop]
            drop += 1
        }
        return (messages[drop...], drop)
    }

    static func build(messages: [ChatModel.Message], tokenBudget: Int = 100_000)
        -> (attr: NSAttributedString, dropped: Int) {
        let (window, dropped) = windowed(messages: messages, tokenBudget: tokenBudget)
        let out = NSMutableAttributedString()
        if dropped > 0 { out.append(marker()) }
        for message in window { out.append(block(for: message)) }
        return (out, dropped)
    }

    private static func appendLabel(_ text: String, color: NSColor,
                                    to out: NSMutableAttributedString) {
        out.append(NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: color,
        ]))
    }
}

// TokenEstimator lives in Tokenizer.swift (real BPE tokenizer + heuristic fallback).

private extension NSAttributedString {
    convenience init(styledTool text: String) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        style.headIndent = 12
        style.firstLineHeadIndent = 12
        self.init(string: String(text.prefix(4000)) + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.90, alpha: 1.0),
            .paragraphStyle: style,
        ])
    }
}
