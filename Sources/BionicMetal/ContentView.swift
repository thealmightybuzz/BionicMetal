import SwiftUI
import AppKit
import MetalKit

/// MTKView subclass that forwards scroll-wheel events to the renderer.
final class ScrollableMTKView: MTKView {
    weak var renderer: MetalRenderer?

    override func scrollWheel(with event: NSEvent) {
        renderer?.scroll(deltaY: Float(event.scrollingDeltaY))
        needsDisplay = true   // on-demand mode: a scroll must repaint once
    }
}

struct MetalView: NSViewRepresentable {
    let transcript: NSAttributedString
    let isStreaming: Bool

    final class Coordinator {
        let renderer: MetalRenderer?
        init() { renderer = MetalRenderer() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ScrollableMTKView {
        let view = ScrollableMTKView(frame: .zero, device: context.coordinator.renderer?.device)
        view.colorPixelFormat = MetalRenderer.pixelFormat
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.preferredFramesPerSecond = 120
        view.framebufferOnly = true        // drawable is never read back
        view.autoResizeDrawable = true
        // Idle: redraw on demand only (battery). Streaming: continuous 120 fps.
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.needsDisplay = true
        view.delegate = context.coordinator.renderer
        view.renderer = context.coordinator.renderer
        return view
    }

    func updateNSView(_ nsView: ScrollableMTKView, context: Context) {
        context.coordinator.renderer?.setTranscript(transcript)
        nsView.isPaused = !isStreaming
        nsView.enableSetNeedsDisplay = !isStreaming
        if !isStreaming {
            nsView.needsDisplay = true
        }
    }
}

private final class UIState: ObservableObject {
    @Published var showSettings = false
    @Published var showMarkdown = false
    @Published var showRemoteFiles = false
    @Published var showSkills = false
    @Published var showModelServer = false
}

// MARK: - App shell

struct ContentView: View {
    @StateObject private var panes = PaneStore()
    @StateObject private var ui = UIState()
    @StateObject private var modelServer = LMSServerStore()

    var body: some View {
        VStack(spacing: 0) {
            appBar
            if let secondary = panes.secondary {
                HSplitView {
                    ChatPaneView(chat: panes.primary)
                    ChatPaneView(chat: secondary)
                }
            } else {
                ChatPaneView(chat: panes.primary)
            }
            statusStrip
        }
        .background(Color.black.ignoresSafeArea())
        .background(WindowTabbingAccessor())
        .tint(.cyan)
        .sheet(isPresented: $ui.showSettings) { SettingsView(panes: panes) }
        .sheet(isPresented: $ui.showMarkdown) {
            MarkdownViewerView(workspace: panes.primary.workspaceURL)
        }
        .sheet(isPresented: $ui.showSkills) {
            SkillsView(workspaceURL: panes.primary.workspaceURL)
        }
        .sheet(isPresented: $ui.showModelServer) {
            ModelServerView(chat: panes.primary, store: modelServer)
        }
        .sheet(isPresented: $ui.showRemoteFiles) {
            if let config = panes.primary.activeWorkspace.sshConfig {
                RemoteWorkspaceView(config: config)
            } else {
                Text("Select an SSH workspace first")
                    .padding(40)
            }
        }
        .task {
            panes.refreshBionicProjects()
            await modelServer.refreshRuntime()
            await panes.refreshAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showMarkdownViewer)) { _ in
            ui.showMarkdown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .showSkillsViewer)) { _ in
            ui.showSkills = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .showModelServer)) { _ in
            ui.showModelServer = true
        }
        .onAppear {
            NSApplication.shared.setActivationPolicy(.regular)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    private var statusStrip: some View {
        HStack {
            Spacer()
            MemoryStatusBadge()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color.black)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
    }

    private var appBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill").foregroundStyle(.yellow)
            Text("BionicMetal")
                .font(.system(size: 13, weight: .semibold))
            workspaceMenu
            Menu {
                Section("Bionic projects") {
                    if panes.bionicProjects.isEmpty {
                        Text("No Bionic projects found")
                    }
                    ForEach(panes.bionicProjects) { project in
                        Button {
                            panes.changeWorkspaceFolder(project.workingDirectory)
                        } label: {
                            Label(project.name
                                  + (project.workingDirectory.standardizedFileURL.path
                                     == panes.primary.workspaceURL.standardizedFileURL.path
                                     ? "  ✓" : ""),
                                  systemImage: "folder")
                        }
                    }
                }
                Divider()
                Button("Refresh project list") { panes.refreshBionicProjects() }
                Button("Choose another folder…") { ui.showSettings = true }
                Button("Reveal in Finder") {
                    NSWorkspace.shared.open(panes.primary.workspaceURL)
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "folder")
                    Text(panes.primary.workspaceName)
                }
                .font(.system(size: 10, design: .monospaced))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Workspace folder — open a Bionic project or another folder")
            Spacer()
            if panes.primary.activeWorkspace.sshConfig != nil {
                Button { ui.showRemoteFiles = true } label: {
                    Image(systemName: "folder.badge.gearshape")
                }
                .buttonStyle(.plain)
                .help("Remote workspace files")
            }
            Button { ui.showMarkdown = true } label: {
                Image(systemName: "doc.text.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help("Markdown viewer")
            Button { panes.toggleSplit() } label: {
                Image(systemName: panes.isSplit
                      ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
            }
            .buttonStyle(.plain)
            .help("Toggle side-by-side panes")
            Button { ui.showSkills = true } label: {
                Image(systemName: "wand.and.stars")
            }
            .buttonStyle(.plain)
            .help("Installed skills")
            Button { ui.showModelServer = true } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "server.rack")
                    Circle()
                        .fill(modelServer.server == nil
                              ? Color.gray
                              : (modelServer.isRunning ? Color.green : Color.red))
                        .frame(width: 5, height: 5)
                        .offset(x: 4, y: -2)
                }
            }
            .buttonStyle(.plain)
            .help("Local model server")
            Button { ui.showSettings = true } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.black)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
    }

    private var workspaceMenu: some View {
        Menu {
            ForEach(panes.primary.workspaces) { ws in
                Button {
                    panes.switchWorkspace(ws.id)
                } label: {
                    Label(ws.name + (ws.id == panes.primary.activeWorkspaceID ? "  ✓" : ""),
                          systemImage: workspaceIcon(ws))
                }
            }
            Divider()
            Button("Refresh devices") { Task { await panes.refreshAll() } }
            Button("Manage workspaces…") { ui.showSettings = true }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: workspaceIcon(panes.primary.activeWorkspace))
                Text(panes.primary.activeWorkspace.name)
            }
            .font(.system(size: 10, design: .monospaced))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.white.opacity(0.10), in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .frame(width: 150, alignment: .leading)
    }

    private func workspaceIcon(_ ws: Workspace) -> String {
        switch ws.kind {
        case .local: return "desktopcomputer"
        case .linkDevice: return "link"
        case .remoteHTTP: return "network"
        case .ssh: return "server.rack"
        }
    }
}

// MARK: - One chat pane

struct ChatPaneView: View {
    @ObservedObject var chat: ChatModel

    var body: some View {
        ZStack {
            MetalView(transcript: chat.transcript, isStreaming: chat.isStreaming)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                paneBar
                Spacer(minLength: 0)
                if chat.isStreaming && chat.pendingApproval == nil {
                    thinkingPill.padding(.bottom, 8)
                }
                if let pending = chat.pendingApproval {
                    approvalCard(pending).padding(.bottom, 10)
                }
                inputBar
            }
            .padding(12)
        }
        .background(Color.black)
    }

    private var paneBar: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(chat.sessions) { session in
                    Button(session.title) { chat.selectSession(session.id) }
                }
                Divider()
                Button("New Session") { chat.newSession() }
            } label: {
                Image(systemName: "rectangle.stack")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)

            Menu {
                let local = chat.models.filter { !$0.isCloud }
                let cloud = chat.models.filter { $0.isCloud }
                Section(chat.activeWorkspace.kind == .remoteHTTP
                        ? "LM Studio · remote endpoint"
                        : "LM Studio · local + LM Link") {
                    ForEach(local) { model in
                        Button(model.label) { chat.selectedModel = model.id }
                    }
                }
                if !cloud.isEmpty {
                    Section("Cloud · Gemini free tier") {
                        ForEach(cloud) { model in
                            Button(model.label) { chat.selectedModel = model.id }
                        }
                    }
                }
            } label: {
                Text(chat.models.first(where: { $0.id == chat.selectedModel })?.label
                     ?? "model")
            }
            .frame(maxWidth: 300, alignment: .leading)

            Menu {
                ForEach(["auto", "off", "low", "medium", "high"], id: \.self) { level in
                    Button(level) { chat.reasoning = level }
                }
            } label: {
                Image(systemName: "brain")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)

            if chat.isStreaming {
                ProgressView().controlSize(.small).tint(.cyan)
            }
            Text(chat.status)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(statusColor)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button { chat.regenerate() } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.plain)
            .disabled(chat.isStreaming)
            .help("Regenerate")
            if chat.isStreaming {
                Button { chat.stop() } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.plain)
                .help("Stop")
            }
        }
        .padding(8)
        .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(Color.white.opacity(0.28), lineWidth: 1))
    }

    private var statusColor: Color {
        if chat.status.hasPrefix("error") { return .red }
        if chat.isStreaming { return .cyan }
        return .white.opacity(0.9)
    }

    private var thinkingPill: some View {
        HStack(spacing: 8) {
            ThinkingDots()
            Text("thinking…")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.cyan)
            Text(chat.status)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.92), in: Capsule())
        .overlay(Capsule().stroke(Color.cyan.opacity(0.7), lineWidth: 1))
    }

    private func approvalCard(_ pending: ChatModel.PendingApproval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "lock.shield")
                Text("Approval required — \(pending.call.name)")
                    .font(.system(size: 13, weight: .semibold))
            }
            ScrollView {
                Text(pending.call.arguments)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 110)
            HStack {
                Spacer()
                Button("Deny") { chat.deny() }
                Button("Approve") { chat.approve() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.95), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(Color.yellow.opacity(0.85), lineWidth: 1))
        .frame(maxWidth: 560)
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Message…", text: $chat.input)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .onSubmit { chat.send() }
            Button("Send") { chat.send() }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(chat.isStreaming || chat.input.isEmpty)
        }
        .padding(12)
        .background(Color.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(Color.white.opacity(0.28), lineWidth: 1))
    }
}

// MARK: - Settings

private final class SettingsDraft: ObservableObject {
    @Published var url = ""
    @Published var wsName = ""
    @Published var wsURL = ""
    @Published var sshName = ""
    @Published var sshUser = ""
    @Published var sshHost = ""
    @Published var sshPort = "22"
    @Published var sshRoot = "~"
}

private struct SettingsView: View {
    @ObservedObject var panes: PaneStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft = SettingsDraft()

    private var chat: ChatModel { panes.primary }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("Workspace folder (sessions + agent sandbox)")
                    .font(.caption).opacity(0.7)
                HStack {
                    Text(chat.workspaceURL.path)
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose…") { chooseFolder() }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("LM Studio server (OpenAI-compatible base URL)")
                    .font(.caption).opacity(0.7)
                TextField("http://127.0.0.1:1234/v1", text: $draft.url)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 400)
            }
            HStack(spacing: 6) {
                Image(systemName: chat.geminiKeyAvailable
                      ? "checkmark.circle.fill" : "exclamationmark.triangle")
                Text(chat.geminiKeyAvailable
                     ? "Cloud provider: Gemini key detected"
                     : "Cloud provider: set GEMINI_API_KEY (or model-router config)")
            }
            .font(.caption)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Workspaces").font(.subheadline).bold()
                    Spacer()
                    Button("Refresh devices") { Task { await panes.refreshAll() } }
                }
                ForEach(chat.workspaces) { ws in
                    HStack(spacing: 8) {
                        Image(systemName: settingsIcon(ws))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ws.name + (ws.id == chat.activeWorkspaceID ? "  ✓" : ""))
                                .font(.system(size: 12, weight: .semibold))
                            Text(ws.subtitle)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if ws.id != chat.activeWorkspaceID {
                            Button("Use") { panes.switchWorkspace(ws.id) }
                        }
                        if ws.kind == .remoteHTTP || ws.kind == .ssh {
                            Button("Remove") {
                                chat.removeWorkspace(id: ws.id)
                                Task { await panes.refreshAll() }
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Name", text: $draft.wsName).frame(width: 110)
                    TextField("http://host:1234", text: $draft.wsURL).frame(width: 210)
                    Button("Add remote") {
                        if let id = chat.addRemoteWorkspace(name: draft.wsName,
                                                            url: draft.wsURL) {
                            Task {
                                await panes.refreshAll()
                                panes.switchWorkspace(id)
                            }
                        }
                        draft.wsName = ""
                        draft.wsURL = ""
                    }
                }
                HStack(spacing: 6) {
                    TextField("Name", text: $draft.sshName).frame(width: 90)
                    TextField("user", text: $draft.sshUser).frame(width: 80)
                    TextField("host", text: $draft.sshHost).frame(width: 130)
                    TextField("22", text: $draft.sshPort).frame(width: 42)
                    TextField("~/path", text: $draft.sshRoot).frame(width: 110)
                    Button("Add SSH") {
                        if let id = chat.addSSHWorkspace(
                            name: draft.sshName,
                            user: draft.sshUser,
                            host: draft.sshHost,
                            port: Int(draft.sshPort) ?? 22,
                            root: draft.sshRoot) {
                            Task {
                                await panes.refreshAll()
                                panes.switchWorkspace(id)
                            }
                        }
                        draft.sshName = ""
                        draft.sshUser = ""
                        draft.sshHost = ""
                        draft.sshRoot = "~"
                    }
                }
                Text("SSH: enable Remote Login on the other Mac, then user@host. "
                     + "Agent tools run remotely inside that path.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save & Reconnect") {
                    chat.saveServerURL(draft.url)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .onAppear { draft.url = chat.serverURLString }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = chat.workspaceURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        panes.changeWorkspaceFolder(url)
    }

    private func settingsIcon(_ ws: Workspace) -> String {
        switch ws.kind {
        case .local: return "desktopcomputer"
        case .linkDevice: return "link"
        case .remoteHTTP: return "network"
        case .ssh: return "server.rack"
        }
    }
}

// MARK: - Window tabbing / indicators

/// Configures the hosting window for native macOS window tabbing.
private struct WindowTabbingAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.tabbingMode = .preferred
            window.tabbingIdentifier = NSWindow.TabbingIdentifier("BionicMetal")
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Three-dot pulsing indicator for “thinking in progress”.
private struct ThinkingDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let phase = Int(context.date.timeIntervalSince1970 / 0.4) % 3
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.cyan)
                        .frame(width: 6, height: 6)
                        .opacity(index == phase ? 1.0 : 0.25)
                }
            }
        }
        .frame(width: 26, height: 10)
    }
}
