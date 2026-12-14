import Foundation
import AppKit
import Metal

/// Headless verification modes:
///   --selftest     render + chat core + tools checks (offline)
///   --perf         render budget harness (120 frames @ 1024x768)
///   --chat-ping    live SSE text round-trip against LM Studio
///   --agent-ping   live tool-calling agent loop against LM Studio
enum SelfTest {
    static func run() -> Never {
        let t0 = CFAbsoluteTimeGetCurrent()

        // ---- pure logic checks ----
        let sseLines = [
            "data: {\"choices\":[{\"delta\":{\"content\":\"Hello \"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"world\"}}]}",
            "data: [DONE]",
        ]
        let sseText = sseLines.compactMap { SSEParser.textDelta(from: $0) }.joined()
        let sseOK = sseText == "Hello world" && SSEParser.isDone(sseLines[2])

        // Cloud provider chunk parsing (Gemini SSE shape).
        let gemLine = "data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"Hi\"}]}}]}"
        let geminiOK = SSEParser.geminiTextDelta(from: gemLine) == "Hi"
            && AppModel.parse("gemini:gemini-flash-lite-latest").0 == .gemini
            && AppModel.parse("qwen3-14b-mlx").0 == .lmstudio

        // Workspace discovery + URL normalization checks.
        let linkFixture = """
        {"peers":[
          {"deviceIdentifier":"aaa","deviceName":"DeviceA","status":"connected","loadedModels":["m1"]},
          {"deviceIdentifier":"bbb","deviceName":"DeviceB","status":"connected","loadedModels":["x"]},
          {"deviceIdentifier":"ccc","deviceName":"OfflineBox","status":"disconnected","loadedModels":[]}
        ]}
        """
        setenv("BIONIC_METAL_EXCLUDE_DEVICES", "deviceb", 1)
        let parsedWS = WorkspaceStore.workspaces(fromLinkStatusJSON: Data(linkFixture.utf8))
        unsetenv("BIONIC_METAL_EXCLUDE_DEVICES")
        let workspacesOK = parsedWS.count == 1
            && parsedWS[0].name == "DeviceA"
            && parsedWS[0].kind == .linkDevice
            && parsedWS[0].loadedModels == ["m1"]
        let urlOK = WorkspaceStore.modelsURL(for: "http://h:1")?.absoluteString
                == "http://h:1/v1/models"
            && WorkspaceStore.modelsURL(for: "https://box/v1/")?.absoluteString
                == "https://box/v1/models"
            && WorkspaceStore.chatBase(for: "ftp://bad") == nil

        // Token budget: real BPE tokenizer (loaded from the model's
        // tokenizer.json) + message-level windowing.
        TokenEstimator.prewarm()
        let tokenizerLoaded = TokenEstimator.isTokenizerLoaded
        let sampleTokens = TokenEstimator.estimate("hello world, this is a tokenizer check.")
        // Works on machines without a local tokenizer file (heuristic fallback).
        let tokenizerOK = sampleTokens > 2 && sampleTokens < 40
        let tokenOK = TokenEstimator.estimate("hello world!") >= 2
        let bulk = (0..<200).map { _ in
            ChatModel.Message(role: .user, text: String(repeating: "word ", count: 40))
        }
        let windowed = TranscriptBuilder.build(messages: bulk, tokenBudget: 200)
        let windowingOK = windowed.dropped > 0
            && windowed.attr.string.contains("earlier context trimmed")
        // The character ceiling keeps every kept message inside the 4096 px text
        // texture, so nothing rendered is silently invisible.
        let charBulk = (0..<50).map { _ in
            ChatModel.Message(role: .user, text: String(repeating: "x", count: 1_000))
        }
        let charWindowed = TranscriptBuilder.windowed(
            messages: charBulk, tokenBudget: 10_000_000, characterBudget: 5_000)
        let charBudgetOK = charWindowed.dropped > 0
            && charWindowed.messages.reduce(0) { $0 + $1.text.count } <= 5_000

        // Built-in markdown viewer: workspace scan + render.
        let mdDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-md-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: mdDir, withIntermediateDirectories: true)
        try? "## Viewer Test\n- item one\n".write(
            to: mdDir.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        let scanned = MarkdownLibrary.scanFiles(workspace: mdDir)
        let renderedMD = scanned.first
            .flatMap { try? String(contentsOf: $0.url, encoding: .utf8) }
            .map { MarkdownRenderer.attributed(from: $0).string } ?? ""
        let markdownViewerOK = scanned.count == 1 && renderedMD.contains("Viewer Test")
            && renderedMD.contains("item one")
        try? FileManager.default.removeItem(at: mdDir)

        // Memory readout backing the bottom-right badge.
        let footprintBytes = MemoryFootprint.currentBytes()
        let memoryOK = footprintBytes > 1_000_000 && footprintBytes < 16_000_000_000

        let md = MarkdownRenderer.attributed(
            from: "# Title\n- bullet one\n```\nlet x = 1\n```\nbody text")
        let mdText = md.string
        let mdOK = mdText.contains("Title") && mdText.contains("bullet one")
            && mdText.contains("let x = 1") && mdText.contains("body text")

        let modelsJSON = "{\"data\":[{\"id\":\"qwen3-14b-mlx\"},{\"id\":\"text-embedding-x\"}]}"
        let modelsOK = (try? JSONDecoder().decode(
            LLMClient.ModelList.self, from: Data(modelsJSON.utf8)))?
            .data.first?.id == "qwen3-14b-mlx"

        // Tool-call argument fragment accumulation (fixture built via JSONSerialization).
        func sseLine(_ obj: [String: Any]) -> String {
            let data = try! JSONSerialization.data(withJSONObject: obj)
            return "data: " + String(data: data, encoding: .utf8)!
        }
        let l1 = sseLine(["choices": [["delta": ["tool_calls": [[
            "index": 0, "id": "call_1",
            "function": ["name": "list_dir", "arguments": "{\"path\":"]]]]]]])
        let l2 = sseLine(["choices": [["delta": ["tool_calls": [[
            "index": 0, "function": ["arguments": "\".\"}"]]]]]]])
        var acc: [Int: (String, String)] = [:]
        for line in [l1, l2] {
            for frag in SSEParser.toolFragments(from: line) {
                var cur = acc[frag.index] ?? ("", "")
                if let n = frag.name { cur.0 = n }
                if let a = frag.arguments { cur.1 += a }
                acc[frag.index] = cur
            }
        }
        let toolParseOK = acc[0]?.0 == "list_dir" && acc[0]?.1 == "{\"path\":\".\"}"

        // A single SSE parse must expose text, tool, error and done forms.
        let errEvent = SSEParser.event(from: sseLine(["error": ["message": "quota exceeded"]]))
        let doneEvent = SSEParser.event(from: "data: [DONE]")
        let textEvent = SSEParser.event(from: sseLine(["choices": [["delta": ["content": "hi"]]]]))
        let sseEventOK = errEvent?.error == "quota exceeded"
            && doneEvent?.isDone == true && textEvent?.text == "hi"

        // Tool sandbox checks (temp workspace).
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-selftest-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        let tools = ToolRegistry(workspace: sandbox)
        let wrote = tools.execute(name: "write_file",
                                  argumentsJSON: "{\"path\":\"a.txt\",\"content\":\"hello\"}")
        let read = tools.execute(name: "read_file", argumentsJSON: "{\"path\":\"a.txt\"}")
        let listed = tools.execute(name: "list_dir", argumentsJSON: "{}")
        let escape = tools.execute(name: "read_file", argumentsJSON: "{\"path\":\"../evil.txt\"}")
        // Reads are bounded: a 70 KB file must not be buffered whole.
        try? String(repeating: "a", count: 70_000)
            .write(to: sandbox.appendingPathComponent("big.txt"), atomically: true,
                   encoding: .utf8)
        let bigRead = tools.execute(name: "read_file", argumentsJSON: "{\"path\":\"big.txt\"}")
        let boundedReadOK: Bool
        if case .ok(let text) = bigRead {
            boundedReadOK = text.contains("(truncated)") && text.count < 70_000
        } else {
            boundedReadOK = false
        }
        let shell = tools.execute(name: "run_shell",
                                  argumentsJSON: "{\"command\":\"echo shell-ok\"}")
        // Regression: >64KB output must not deadlock the timeout loop.
        let bigShell = tools.execute(name: "run_shell", argumentsJSON:
            "{\"command\":\"head -c 200000 /dev/zero | tr -c 'a' 'a'\"}")
        // Regression: a symlink inside the workspace must not escape it.
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-outside-\(UUID().uuidString.prefix(4)).txt")
        try? "secret".write(to: outside, atomically: true, encoding: .utf8)
        let link = sandbox.appendingPathComponent("link")
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let sym = tools.execute(name: "read_file", argumentsJSON: "{\"path\":\"link\"}")

        var toolsOK = false
        var escapeBlocked = false
        var shellOK = false
        var shellPipeOK = false
        var symlinkBlocked = false
        if case .ok(let s) = read { toolsOK = (s == "hello") }
        if case .ok(let s) = listed { toolsOK = toolsOK && s.contains("a.txt") }
        if case .ok(let s) = wrote { toolsOK = toolsOK && s.contains("wrote") }
        if case .error = escape { escapeBlocked = true }
        if case .ok(let s) = shell { shellOK = s.contains("shell-ok") && s.contains("exit 0") }
        if case .ok(let s) = bigShell { shellPipeOK = s.count > 60_000 && s.contains("exit 0") }
        if case .error = sym { symlinkBlocked = true }
        try? FileManager.default.removeItem(at: outside)
        try? FileManager.default.removeItem(at: sandbox)

        // ---- GPU checks ----
        var report: [String: Any] = ["status": "error"]
        var transcriptTextOK = false
        var transcriptRenderOK = false

        if let device = MTLCreateSystemDefaultDevice(),
           let renderer = MetalRenderer(device: device) {

            let sample = TranscriptBuilder.build(messages: [
                ChatModel.Message(role: .user, text: "# Hello\n- a\n- b"),
                ChatModel.Message(role: .tool, text: "exit 0\nok",
                                  toolCallId: "c1", toolName: "run_shell"),
                ChatModel.Message(role: .assistant,
                                  text: "```swift\nlet ok = true\n```\nDone."),
            ]).attr
            let sampleText = sample.string
            transcriptTextOK = sampleText.contains("YOU") && sampleText.contains("ASSISTANT")
                && sampleText.contains("TOOL") && sampleText.contains("let ok = true")

            renderer.setTranscript(MarkdownRenderer.attributed(
                from: "# Metal Bionic\n- alpha\n- beta\nbody text", baseSize: 64))

            if let frame = renderer.renderOffscreen(width: 256, height: 256) {
                let n = frame.width * frame.height
                var sum = 0.0
                var sumSq = 0.0
                var blackPixels = 0
                var brightPixels = 0
                var inkTop = frame.height
                var inkBottom = -1
                for i in 0..<n {
                    let o = i * 4
                    let b = Double(frame.pixels[o])
                    let g = Double(frame.pixels[o + 1])
                    let r = Double(frame.pixels[o + 2])
                    let a = Double(frame.pixels[o + 3])
                    let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    sum += lum
                    sumSq += lum * lum
                    if a > 200, lum < 10 { blackPixels += 1 }
                    if lum > 140 {
                        brightPixels += 1
                        let y = i / frame.width
                        inkTop = min(inkTop, y)
                        inkBottom = max(inkBottom, y)
                    }
                }
                let inkOK = inkBottom >= 0 && inkTop >= 12 && inkBottom <= frame.height - 12
                let mean = sum / Double(n)
                let variance = max(0.0, sumSq / Double(n) - mean * mean)
                let blackFraction = Double(blackPixels) / Double(n)
                transcriptRenderOK = brightPixels > 100

                // Scroll regression: tall content must anchor at the TOP at offset 0
                // (auto-scroll normally follows the bottom; force top for the test).
                renderer.setTranscript(MarkdownRenderer.attributed(
                    from: String(repeating: "# Head\nline alpha beta gamma\n", count: 24),
                    baseSize: 48))
                renderer.scrollToTop()
                var scrollAnchorOK = false
                if let tall = renderer.renderOffscreen(width: 256, height: 256) {
                    var topBright = 0
                    for y in 0..<(tall.height / 2) {
                        for x in 0..<tall.width {
                            let o = (y * tall.width + x) * 4
                            let lum = 0.2126 * Double(tall.pixels[o + 2])
                                + 0.7152 * Double(tall.pixels[o + 1])
                                + 0.0722 * Double(tall.pixels[o])
                            if lum > 120 { topBright += 1 }
                        }
                    }
                    scrollAnchorOK = topBright > 200
                }
                // Orientation + placement: a red line above a blue line must render
                // upright, centred, and inside the frame margins.
                let probe = NSMutableAttributedString(
                    string: "AAAA\n",
                    attributes: [.font: NSFont.monospacedSystemFont(ofSize: 72, weight: .bold),
                                 .foregroundColor: NSColor.red])
                probe.append(NSAttributedString(
                    string: "BBBB\n",
                    attributes: [.font: NSFont.monospacedSystemFont(ofSize: 72, weight: .bold),
                                 .foregroundColor: NSColor.blue]))
                renderer.setTranscript(probe)
                renderer.scrollToTop()
                var orientationOK = false
                var probeCentered = false
                if let p = renderer.renderOffscreen(width: 256, height: 256) {
                    func inkRow(_ y: Int) -> (r: Double, b: Double, count: Int) {
                        var r = 0.0, b = 0.0, c = 0
                        for x in 0..<p.width {
                            let o = (y * p.width + x) * 4
                            let rr = Double(p.pixels[o + 2])
                            let bb = Double(p.pixels[o])
                            if max(rr, bb) > 60 { r += rr; b += bb; c += 1 }
                        }
                        return (r, b, c)
                    }
                    let rows = (0..<p.height).filter { inkRow($0).count > 0 }
                    if let topRow = rows.first, let bottomRow = rows.last {
                        let top = inkRow(topRow)
                        let bottom = inkRow(bottomRow)
                        orientationOK = top.r > top.b && bottom.b > top.r
                        let center = Double(topRow + bottomRow) / 2
                        probeCentered = topRow >= 12 && bottomRow <= p.height - 12
                            && abs(center - Double(p.height) / 2) <= 16
                    }
                }
                renderer.scrollToTop()  // leave global state deterministic for later checks

                let ok = variance > 1.0 && blackFraction > 0.50
                    && orientationOK && probeCentered
                    && transcriptRenderOK && transcriptTextOK
                    && sseOK && mdOK && modelsOK
                    && toolsOK && escapeBlocked && toolParseOK && scrollAnchorOK
                    && shellOK && shellPipeOK && symlinkBlocked && geminiOK
                    && workspacesOK && urlOK && tokenOK && windowingOK && tokenizerOK
                    && charBudgetOK && sseEventOK && boundedReadOK
                    && markdownViewerOK && memoryOK
                report = [
                    "status": ok ? "ok" : "error",
                    "gpu": device.name,
                    "render_ms": round(frame.renderMS * 100) / 100,
                    "total_ms": round((CFAbsoluteTimeGetCurrent() - t0) * 1000 * 100) / 100,
                    "pixels": n,
                    "luminance_mean": round(mean * 100) / 100,
                    "luminance_variance": round(variance * 100) / 100,
                    "black_fraction": round(blackFraction * 1000) / 1000,
                    "bright_pixels": brightPixels,
                    "pipelines": ["solid_black", "coretext_quad"],
                    "shader_library": MetalPipelineCache.lastLibrarySource,
                    "chat_core": ["sse_parser": sseOK, "sse_event": sseEventOK,
                                  "markdown": mdOK,
                                  "models_parse": modelsOK,
                                  "gemini_parse": geminiOK,
                                  "transcript_text": transcriptTextOK,
                                  "transcript_render": transcriptRenderOK],
                    "tools": ["sandbox_io": toolsOK, "escape_blocked": escapeBlocked,
                              "tool_stream_parse": toolParseOK,
                              "run_shell": shellOK, "shell_pipe_overflow": shellPipeOK,
                              "bounded_read": boundedReadOK,
                              "symlink_escape_blocked": symlinkBlocked],
                    "render_checks": ["scroll_anchor": scrollAnchorOK,
                                      "ink_inside_margins": inkOK,
                                      "orientation": orientationOK,
                                      "probe_centered": probeCentered],
                    "ink_bbox": ["top": inkTop, "bottom": inkBottom,
                                 "canvas": frame.height],
                    "workspaces": ["link_parse": workspacesOK,
                                   "url_normalize": urlOK],
                    "token_budget": ["estimator": tokenOK,
                                     "windowing": windowingOK,
                                     "character_budget": charBudgetOK,
                                     "tokenizer_loaded": tokenizerLoaded,
                                     "sample_tokens": sampleTokens],
                    "markdown_viewer": ["scan_and_render": markdownViewerOK],
                    "memory_footprint_mb": Int(footprintBytes / 1_048_576),
                ]
            } else {
                report["stage"] = "offscreen_render"
            }
        } else {
            report["stage"] = "device_or_pipeline_creation"
        }

        emit(report)
        exit((report["status"] as? String) == "ok" ? 0 : 1)
    }

    // MARK: - Perf harness

    static func perf() -> Never {
        var report: [String: Any] = ["status": "error"]
        if let device = MTLCreateSystemDefaultDevice(),
           let renderer = MetalRenderer(device: device) {
            let block = "# Transcript sample\n- alpha\n- beta\n```swift\nlet x = 42\n```\n"
            let big = String(repeating: block, count: 40)
            renderer.setTranscript(MarkdownRenderer.attributed(from: big))
            let (avg, p95) = renderer.runPerf(frames: 120, width: 1024, height: 768)
            report = [
                "status": avg < 8.0 ? "ok" : "error",
                "frames": 120,
                "size": "1024x768",
                "avg_ms": round(avg * 100) / 100,
                "p95_ms": round(p95 * 100) / 100,
                "budget_note": "Target < 4 ms GPU/frame on Apple Silicon",
                "gpu": device.name,
            ]
        }
        emit(report)
        exit((report["status"] as? String) == "ok" ? 0 : 1)
    }

    // MARK: - UI state

    /// `--ui-test`: pure checks for split geometry and status classification.
    static func uiTest() -> Never {
        var checks: [String: Bool] = [:]
        checks["split_center"] = abs(SplitGeometry.fraction(
            starting: 0.5, translation: 100, totalWidth: 1_000) - 0.6) < 0.0001
        checks["split_clamp_low"] = SplitGeometry.fraction(
            starting: 0.5, translation: -10_000, totalWidth: 1_000) == 0.25
        checks["split_clamp_high"] = SplitGeometry.fraction(
            starting: 0.5, translation: 10_000, totalWidth: 1_000) == 0.75
        checks["split_zero_width"] = SplitGeometry.fraction(
            starting: 0.5, translation: 100, totalWidth: 0) == 0.5
        checks["status_ready"] = ChatStatusClassifier.activity(
            isStreaming: false, hasApproval: false, status: "connected") == .ready
        checks["status_connecting"] = ChatStatusClassifier.activity(
            isStreaming: false, hasApproval: false, status: "connecting…") == .connecting
        checks["status_thinking"] = ChatStatusClassifier.activity(
            isStreaming: true, hasApproval: false, status: "thinking…") == .thinking
        checks["status_approval"] = ChatStatusClassifier.activity(
            isStreaming: true, hasApproval: true, status: "waiting") == .approval
        checks["status_error"] = ChatStatusClassifier.activity(
            isStreaming: false, hasApproval: false, status: "error: unavailable") == .error
        checks["status_offline"] = ChatStatusClassifier.activity(
            isStreaming: false, hasApproval: false,
            status: "LM Studio offline — cloud models only") == .offline
        let ok = checks.values.allSatisfy { $0 }
        emit(["status": ok ? "ok" : "error", "checks": checks])
        exit(ok ? 0 : 1)
    }

    // MARK: - Local model server

    /// `--model-server-test`: offline checks for lms parsing, source identity,
    /// command construction, and local-only mutation policy.
    static func modelServerTest() -> Never {
        var checks: [String: Bool] = [:]

        let offline = "{\"running\":false,\"port\":1234}"
        let online = "{\"running\":true,\"port\":4321,\"host\":\"127.0.0.1\"}"
        checks["status_offline"] = LMSServerStatus.parse(Data(offline.utf8))
            == LMSServerStatus(running: false, port: 1234)
        checks["status_online"] = LMSServerStatus.parse(Data(online.utf8))
            == LMSServerStatus(running: true, port: 4321)
        checks["status_malformed"] = LMSServerStatus.parse(Data("not json".utf8)) == nil

        let linkJSON = """
        {"status":"online","deviceIdentifier":"self-id","deviceName":"ThisMac",
         "peers":[
           {"deviceIdentifier":"peer-a","deviceName":"Studio","status":"connected","loadedModels":[]},
           {"deviceIdentifier":"peer-b","deviceName":"Laptop","status":"disconnected","loadedModels":[]}
         ]}
        """
        let link = LMSLinkStatus.parse(Data(linkJSON.utf8))
        checks["link_parse"] = link?.deviceIdentifier == "self-id"
            && link?.peers.count == 2
        let sources = LMSModelSources(link: link)
        checks["origin_local_null"] = sources.origin(forDeviceIdentifier: nil) == .local
        checks["origin_local_self"] = sources.origin(forDeviceIdentifier: "self-id") == .local
        checks["origin_peer"] = sources.origin(forDeviceIdentifier: "peer-a")
            == .lmLink(deviceName: "Studio")
        checks["origin_unknown"] = sources.origin(forDeviceIdentifier: "unknown-id") == .unknown

        let modelJSON = """
        [{"type":"llm","modelKey":"local-model","displayName":"Local Model",
          "publisher":"tester","sizeBytes":1234,"maxContextLength":4096,
          "deviceIdentifier":null},
         {"type":"llm","modelKey":"peer-model","displayName":"Peer Model",
          "deviceIdentifier":"peer-a"}]
        """
        let models = LMSModelInfo.parseList(Data(modelJSON.utf8))
        checks["models_parse"] = models?.count == 2
            && models?[0].modelKey == "local-model"
            && models?.map { sources.origin(forDeviceIdentifier: $0.deviceIdentifier) }
                == [.local, .lmLink(deviceName: "Studio")]
        checks["models_malformed"] = LMSModelInfo.parseList(Data("{}".utf8)) == nil

        let runningJSON = """
        [{"identifier":"local-model","modelKey":"local-model","displayName":"Local Model",
          "status":"idle","contextLength":4096,"deviceIdentifier":"self-id"}]
        """
        checks["running_parse"] = LMSRunningModel.parseList(Data(runningJSON.utf8))?.first?
            .identifier == "local-model"
        checks["running_malformed"] = LMSRunningModel.parseList(Data("null".utf8)) == nil

        checks["command_status"] = LMSCommand.serverStatus.arguments
            == ["server", "status", "--json"]
        checks["command_start"] = LMSCommand.serverStart.arguments == ["server", "start"]
        checks["command_stop"] = LMSCommand.serverStop.arguments == ["server", "stop"]
        checks["command_models"] = LMSCommand.listModels.arguments
            == ["ls", "--json", "--llm"]
        checks["command_running"] = LMSCommand.listRunning.arguments == ["ps", "--json"]
        checks["command_link"] = LMSCommand.linkStatus.arguments
            == ["link", "status", "--json"]
        checks["command_load"] = LMSCommand.load(modelKey: "qwen3-14b-mlx").arguments
            == ["load", "--yes", "qwen3-14b-mlx"]
        checks["command_unload"] = LMSCommand.unload(identifier: "qwen3-14b-mlx").arguments
            == ["unload", "qwen3-14b-mlx"]

        checks["mutate_local"] = ModelOrigin.local.canManageLocally
        checks["mutate_link_blocked"] = !ModelOrigin.lmLink(deviceName: "Studio")
            .canManageLocally
        checks["mutate_remote_blocked"] = !ModelOrigin.remoteEndpoint(name: "Remote")
            .canManageLocally
        checks["mutate_unknown_blocked"] = !ModelOrigin.unknown.canManageLocally

        let customEnvironment = ["LMS_BIN": "/custom/lms", "PATH": "/unused"]
        checks["executable_env_first"] = LMSExecutable.locate(
            environment: customEnvironment,
            homeDirectory: URL(fileURLWithPath: "/tmp/tester"),
            isExecutable: { $0 == "/custom/lms" })?.path == "/custom/lms"
        checks["executable_home_fallback"] = LMSExecutable.locate(
            environment: ["PATH": "/unused"],
            homeDirectory: URL(fileURLWithPath: "/tmp/tester"),
            isExecutable: { $0 == "/tmp/tester/.lmstudio/bin/lms" })?.path
            == "/tmp/tester/.lmstudio/bin/lms"
        checks["executable_path_fallback"] = LMSExecutable.locate(
            environment: ["PATH": "/one:/two"],
            homeDirectory: URL(fileURLWithPath: "/tmp/tester"),
            isExecutable: { $0 == "/two/lms" })?.path == "/two/lms"
        checks["executable_missing"] = LMSExecutable.locate(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/tmp/tester"),
            isExecutable: { _ in false }) == nil

        let failure = LMSProcessError.failed(
            arguments: ["server", "stop"], status: 1, output: "not running")
        checks["failure_message"] = failure.localizedDescription
            .contains("lms server stop failed (exit 1)")
            && failure.localizedDescription.contains("not running")
        checks["timeout_message"] = LMSProcessError.timedOut(seconds: 3)
            .localizedDescription.contains("timed out after 3s")

        let localWorkspace = WorkspaceStore.localWorkspace()
        let remoteWorkspace = Workspace(
            id: "remote-test", name: "Studio Mac", kind: .remoteHTTP,
            baseURL: "http://studio:1234/v1", deviceIdentifier: nil,
            loadedModels: [], online: true, modelCount: 2)
        let localIDs = ["local-model", "peer-model", "unknown-model"]
        let localOrigins = ChatModel.originsForModels(
            ids: localIDs, inventory: models ?? [], sources: sources,
            workspace: localWorkspace)
        checks["catalog_local_origin"] = localOrigins["local-model"] == .local
        checks["catalog_link_origin"] = localOrigins["peer-model"]
            == .lmLink(deviceName: "Studio")
        checks["catalog_unknown_origin"] = localOrigins["unknown-model"] == .unknown
        let remoteOrigins = ChatModel.originsForModels(
            ids: localIDs, inventory: models ?? [], sources: sources,
            workspace: remoteWorkspace)
        checks["catalog_remote_origin"] = remoteOrigins.values.allSatisfy {
            $0 == .remoteEndpoint(name: "Studio Mac")
        }
        let duplicateInventory = [
            LMSModelInfo(type: "llm", modelKey: "same-key", displayName: "Local",
                         publisher: nil, format: nil, sizeBytes: nil, paramsString: nil,
                         maxContextLength: nil, deviceIdentifier: nil,
                         trainedForToolUse: nil, vision: nil),
            LMSModelInfo(type: "llm", modelKey: "same-key", displayName: "Remote",
                         publisher: nil, format: nil, sizeBytes: nil, paramsString: nil,
                         maxContextLength: nil, deviceIdentifier: "peer-a",
                         trainedForToolUse: nil, vision: nil),
        ]
        checks["catalog_ambiguous_unknown"] = ChatModel.originsForModels(
            ids: ["same-key"], inventory: duplicateInventory, sources: sources,
            workspace: localWorkspace)["same-key"] == .unknown
        let localLabel = AppModel.lmStudio(name: "local-model", origin: .local).label
        let linkLabel = AppModel.lmStudio(name: "peer-model",
                                          origin: .lmLink(deviceName: "Studio")).label
        let remoteLabel = AppModel.lmStudio(name: "remote-model",
                                            origin: .remoteEndpoint(name: "Mac")).label
        let unknownLabel = AppModel.lmStudio(name: "mystery", origin: .unknown).label
        checks["model_labels"] = localLabel.contains("This Mac")
            && linkLabel.contains("LM Link · Studio")
            && remoteLabel.contains("Remote endpoint · Mac")
            && !unknownLabel.contains("This Mac")
        checks["port_format"] = TechnicalFormat.port(1234) == "1234"
            && !TechnicalFormat.port(1234).contains(",")
        checks["count_format"] = TechnicalFormat.count(1234) == "1234"

        let ok = !checks.isEmpty && checks.values.allSatisfy { $0 }
        emit(["status": ok ? "ok" : "error", "checks": checks])
        exit(ok ? 0 : 1)
    }

    // MARK: - Live checks

    /// `--skills`: lists installed Bionic skills with editable settings.
    static func skillsReport() -> Never {
        let skills = SkillStore.discover()
        emit(["status": "ok", "count": skills.count,
              "skills": skills.map {
                  ["name": $0.name, "display": $0.displayName,
                   "source": $0.source,
                   "auto_invocation": !$0.disableModelInvocation,
                   "user_invocable": $0.userInvocable,
                   "config_files": $0.configFiles.map(\.name),
                   "path": $0.id]
              }])
        exit(0)
    }

    /// `--skills-test`: front-matter toggle round-trip on a temp skill.
    static func skillsTest() -> Never {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bm-skill-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Discovery must find project skills in the workspace folder (Bionic uses
        // <workspace>/skills) and never depend on the process working directory.
        let projectRoot = dir.appendingPathComponent("project/skills/demo-skill",
                                                    isDirectory: true)
        try? FileManager.default.createDirectory(at: projectRoot,
                                                 withIntermediateDirectories: true)
        try? "---\nname: demo-skill\ndescription: fixture\n---\n".write(
            to: projectRoot.appendingPathComponent("SKILL.md"),
            atomically: true, encoding: .utf8)
        let discovered = SkillStore.discover(workspaceURL: dir.appendingPathComponent("project"))
        let discoveryOK = discovered.contains {
            $0.source == "project" && $0.name == "demo-skill"
        }
        let file = dir.appendingPathComponent("SKILL.md")
        let original = "---\nname: demo\ndescription: \"demo skill\"\n---\n\n# Demo\nBody text.\n"
        try? original.write(to: file, atomically: true, encoding: .utf8)
        var ok = true
        do {
            var text = try String(contentsOf: file, encoding: .utf8)
            text = SkillFrontMatter.set(text, key: "disable-model-invocation", value: "true")
            text = SkillFrontMatter.set(text, key: "user-invocable", value: "false")
            try text.write(to: file, atomically: true, encoding: .utf8)
            let parsed = SkillFrontMatter.parse(text)
            ok = SkillFrontMatter.bool(parsed.fields["disable-model-invocation"])
                && parsed.fields["user-invocable"] == "false"
                && parsed.fields["name"] == "demo"
                && parsed.body.contains("Body text.")
        } catch { ok = false }
        try? FileManager.default.removeItem(at: dir)
        emit(["status": (ok && discoveryOK) ? "ok" : "error",
              "front_matter_edits": ok, "project_discovery": discoveryOK])
        exit((ok && discoveryOK) ? 0 : 1)
    }

    /// `--bionic-projects`: lists Bionic projects discovered on this machine.
    static func bionicProjectsReport() -> Never {
        let projects = BionicProjects.discover()
        emit(["status": projects.isEmpty ? "empty" : "ok",
              "count": projects.count,
              "projects": projects.map {
                  ["id": $0.id, "name": $0.name, "path": $0.workingDirectory.path]
              }])
        exit(0)
    }

    /// `--workspaces`: print the live workspace registry (local, custom remote,
    /// LM Link devices; exclusions come from BIONIC_METAL_EXCLUDE_DEVICES).
    static func listWorkspaces() -> Never {
        final class Box { var items: [[String: Any]] = [] }
        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        Task {
            let local = WorkspaceStore.localWorkspace()
            let localProbe = await WorkspaceStore.probe(base: local.baseURL)
            var items: [[String: Any]] = [["id": local.id, "name": local.name,
                                           "kind": local.kind.rawValue,
                                           "online": localProbe.online,
                                           "models": localProbe.models]]
            for ws in WorkspaceStore.customWorkspaces() {
                let r = await WorkspaceStore.probe(base: ws.baseURL)
                items.append(["id": ws.id, "name": ws.name, "kind": ws.kind.rawValue,
                              "online": r.online, "models": r.models])
            }
            for ws in WorkspaceStore.discoverLinkDevices() {
                items.append(["id": ws.id, "name": ws.name, "kind": ws.kind.rawValue,
                              "online": true, "loaded": ws.loadedModels])
            }
            box.items = items
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 20)
        emit(["status": "ok", "workspaces": box.items])
        exit(0)
    }

    /// `--ws-state`: prints the workspace registry exactly as the running app
    /// builds it from this machine's preferences.
    static func workspaceState() -> Never {
        final class Box: @unchecked Sendable {
            var done = false
            var payload: [String: Any] = [:]
        }
        let box = Box()
        Task { @MainActor in
            let model = ChatModel()
            await model.refreshWorkspaces()
            box.payload["workspaces"] = model.workspaces.map {
                ["id": $0.id, "name": $0.name, "kind": $0.kind.rawValue,
                 "subtitle": $0.subtitle]
            }
            box.payload["active"] = model.activeWorkspaceID
            box.payload["active_name"] = model.activeWorkspace.name
            box.payload["tools_enabled"] = model.toolsEnabled
            box.payload["session"] = model.currentSessionId
            box.payload["stored"] = WorkspaceStore.activeID()
            box.payload["custom_count"] = WorkspaceStore.customWorkspaces().count
            box.done = true
        }
        let deadline = Date().addingTimeInterval(20)
        while !box.done, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        emit(box.payload.merging(["status": box.done ? "ok" : "timeout"]) { $1 })
        exit(0)
    }

    /// `--ws-switch-test`: switches a live chat model between a linked device
    /// and This Mac, including two panes sharing one workspace.
    static func workspaceSwitchTest() -> Never {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-ws-switch-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        setenv("BIONIC_METAL_WORKSPACE", temp.path, 1)

        let link = Workspace(id: "link-testdevice", name: "TestDevice", kind: .linkDevice,
                             baseURL: "", deviceIdentifier: "testdevice",
                             loadedModels: ["m"], online: true, modelCount: nil)
        let previousLinks = WorkspaceStore.cachedLinkWorkspaces()
        let previousActive = WorkspaceStore.activeID()
        WorkspaceStore.saveCachedLinkWorkspaces([link])
        WorkspaceStore.setActiveID("link-testdevice")

        final class Box: @unchecked Sendable {
            var done = false
            var checks: [String: Bool] = [:]
            var detail: [String: Any] = [:]
        }
        let box = Box()

        Task { @MainActor in
            var c: [String: Bool] = [:]
            let paneA = ChatModel()
            let paneB = ChatModel()

            paneA.switchWorkspace("link-testdevice")
            c["switch_to_link"] = paneA.activeWorkspaceID == "link-testdevice"
            c["link_tools_off"] = !paneA.toolsEnabled

            paneA.switchWorkspace("local")
            c["switch_to_this_mac"] = paneA.activeWorkspaceID == "local"
            c["chip_this_mac"] = paneA.activeWorkspace.name == "This Mac"
            c["persisted_this_mac"] = WorkspaceStore.activeID() == "local"
            c["tools_on_for_local"] = paneA.toolsEnabled
            c["local_has_session"] = !paneA.currentSessionId.isEmpty
            c["local_has_transcript"] = paneA.transcript.length > 0
            box.detail["paneA"] = ["id": paneA.activeWorkspaceID,
                                   "name": paneA.activeWorkspace.name,
                                   "session": paneA.currentSessionId,
                                   "status": paneA.status]

            // Second pane (split view) returns from the link device to This Mac
            // while the first pane holds a local session open.
            paneB.switchWorkspace("link-testdevice")
            paneB.switchWorkspace("local")
            c["paneB_switched"] = paneB.activeWorkspaceID == "local"
            c["paneB_has_session"] = !paneB.currentSessionId.isEmpty
            c["paneB_has_transcript"] = paneB.transcript.length > 0
            c["paneB_not_blank"] = paneB.messages.count > 0 || paneB.transcript.length > 0
            box.detail["paneB"] = ["id": paneB.activeWorkspaceID,
                                   "session": paneB.currentSessionId,
                                   "status": paneB.status,
                                   "messages": paneB.messages.count]

            // And back again, in the same pane.
            paneA.switchWorkspace("link-testdevice")
            paneA.switchWorkspace("local")
            c["roundtrip"] = paneA.activeWorkspaceID == "local"
                && !paneA.currentSessionId.isEmpty

            // A single pane must survive repeated remote → This Mac round trips.
            var repeats = true
            for _ in 0..<3 {
                paneA.switchWorkspace("link-testdevice")
                paneA.switchWorkspace("local")
                if paneA.activeWorkspaceID != "local" || paneA.currentSessionId.isEmpty {
                    repeats = false
                }
            }
            c["repeated_roundtrips"] = repeats

            // Two windows trading places: whoever returns second must still get
            // a usable session instead of an empty pane.
            paneA.switchWorkspace("link-testdevice")
            paneB.switchWorkspace("local")
            paneA.switchWorkspace("local")
            c["traded_back_has_session"] = !paneA.currentSessionId.isEmpty
            c["traded_back_has_transcript"] = paneA.transcript.length > 0
            c["traded_back_not_blank"] = paneA.messages.count > 0
                || paneA.transcript.length > 0
            box.detail["traded"] = ["id": paneA.activeWorkspaceID,
                                    "session": paneA.currentSessionId,
                                    "status": paneA.status,
                                    "transcript": paneA.transcript.length]

            box.checks = c
            box.done = true
        }

        let deadline = Date().addingTimeInterval(30)
        while !box.done, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }

        WorkspaceStore.saveCachedLinkWorkspaces(previousLinks)
        WorkspaceStore.setActiveID(previousActive)
        try? FileManager.default.removeItem(at: temp)

        let ok = box.done && box.checks.values.allSatisfy { $0 }
        emit(["status": ok ? "ok" : "error", "checks": box.checks,
              "detail": box.detail, "finished": box.done])
        exit(ok ? 0 : 1)
    }

    /// `--ssh-test`: exercises the SSH workspace backend against localhost
    /// (requires key-based login to localhost).
    static func sshTest() -> Never {
        // Exclusive per-run root: never reuse or remove a directory this test
        // did not create itself.
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("mb-ssh-test-\(UUID().uuidString.prefix(8))".lowercased())
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        } catch {
            emit(["status": "error", "stage": "create_root",
                  "detail": error.localizedDescription])
            exit(1)
        }
        let config = SSHConfig(user: NSUserName(), host: "localhost", port: 22,
                               identity: "", root: root.path)
        let client = SSHClient(config: config)
        var checks: [String: Bool] = [:]
        do {
            try client.write("hello.txt", content: "hi from ssh")
            checks["write"] = true
            let text = try client.read("hello.txt")
            checks["read"] = (text == "hi from ssh")
            let list = try client.list("")
            checks["list"] = list.contains { $0.name == "hello.txt" && !$0.isDir }
            let run = try client.runCommand("echo remote-ok")
            checks["run"] = run.1.contains("remote-ok")
            checks["escape_blocked"] = (try? client.read("../outside.txt")) == nil
            let nested = try client.list("")
            checks["root_resolved"] = !nested.isEmpty

            // The default root "~" must expand, not become a literal directory.
            let tilde = SSHClient(config: SSHConfig(
                user: NSUserName(), host: "localhost", port: 22,
                identity: "", root: "~"))
            if let expanded = try? tilde.resolvedRoot() {
                checks["tilde_root"] = expanded ==
                    FileManager.default.homeDirectoryForCurrentUser
                        .resolvingSymlinksInPath().path
            } else {
                checks["tilde_root"] = false
            }

            // A final-component symlink must not expose files outside the root.
            let outside = FileManager.default.temporaryDirectory
                .appendingPathComponent("mb-ssh-outside-\(UUID().uuidString.prefix(8))".lowercased())
            try? Data("secret".utf8).write(to: outside)
            try? FileManager.default.createSymbolicLink(
                at: root.appendingPathComponent("escape.txt"), withDestinationURL: outside)
            checks["symlink_read_blocked"] = (try? client.read("escape.txt")) == nil
            try? FileManager.default.createSymbolicLink(
                at: root.appendingPathComponent("escape-dir"),
                withDestinationURL: FileManager.default.temporaryDirectory)
            checks["symlink_list_blocked"] = (try? client.list("escape-dir")) == nil

            // Writing through a symlink that leaves the root must be refused and
            // must leave the outside file untouched.
            let writeTarget = FileManager.default.temporaryDirectory
                .appendingPathComponent("mb-ssh-target-\(UUID().uuidString.prefix(8))".lowercased())
            try? Data("original".utf8).write(to: writeTarget)
            try? FileManager.default.createSymbolicLink(
                at: root.appendingPathComponent("write-escape.txt"),
                withDestinationURL: writeTarget)
            checks["symlink_write_blocked"] =
                (try? client.write("write-escape.txt", content: "hacked")) == nil
            checks["symlink_write_preserved"] =
                (try? String(contentsOf: writeTarget, encoding: .utf8)) == "original"
            try? FileManager.default.removeItem(at: writeTarget)
            try? FileManager.default.removeItem(at: outside)
        } catch {
            checks["error"] = false
            FileHandle.standardError.write(
                Data("ssh error: \(error.localizedDescription)\n".utf8))
        }
        try? FileManager.default.removeItem(at: root)
        let ok = !checks.isEmpty && checks.values.allSatisfy { $0 }
        emit(["status": ok ? "ok" : "error", "checks": checks])
        exit(ok ? 0 : 1)
    }

    /// `--shelltimeout`: verifies a timed-out shell command (and its
    /// grandchildren) do not survive.
    static func shellTimeout() -> Never {
        setenv("BIONIC_METAL_SHELL_TIMEOUT", "1", 1)
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-shell-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: sandbox,
                                                 withIntermediateDirectories: true)
        let tools = ToolRegistry(workspace: sandbox)
        let result = tools.execute(
            name: "run_shell",
            argumentsJSON: "{\"command\":\"sleep 60.123 & sleep 60.123\"}")
        var timedOut = false
        if case .error(let message) = result { timedOut = message.contains("timed out") }

        // Any surviving `sleep 60.123` grandchild would match this pattern.
        let pgrep = Process()
        pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        pgrep.arguments = ["-f", "sleep 60.123"]
        let pipe = Pipe()
        pgrep.standardOutput = pipe
        pgrep.standardError = FileHandle.nullDevice
        var survivors = -1
        if (try? pgrep.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            pgrep.waitUntilExit()
            survivors = String(decoding: data, as: UTF8.self)
                .split(whereSeparator: \.isNewline).count
        }
        try? FileManager.default.removeItem(at: sandbox)
        let ok = timedOut && survivors == 0
        emit(["status": ok ? "ok" : "error",
              "timed_out": timedOut, "survivors": survivors])
        exit(ok ? 0 : 1)
    }

    static func chatPing() -> Never {
        // Accepts provider-qualified ids: "gemini:gemini-flash-lite-latest" or
        // plain/legacy LM Studio ids like "qwen3-14b-mlx".
        let raw = argValue(after: "--chat-ping") ?? "lmstudio:qwen3-14b-mlx"
        let (provider, modelName) = AppModel.parse(raw)
        let client = LLMClient(baseURL: URL(string: AppSettings.serverURLString())!)
        final class Box { var text = ""; var error: String? }
        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        Task {
            do {
                let stream: AsyncThrowingStream<StreamEvent, Error>
                if provider == .gemini {
                    guard let key = ModelCatalog.resolveGeminiKey() else {
                        throw NSError(domain: "BionicMetal", code: 3, userInfo:
                            [NSLocalizedDescriptionKey: "Gemini API key missing"])
                    }
                    stream = client.streamGemini(
                        model: modelName,
                        messages: [.init(role: "user", content: "Reply with exactly: OK")],
                        apiKey: key)
                } else {
                    stream = client.streamChat(
                        model: modelName,
                        messages: [.init(role: "user", content: "Reply with exactly: OK")])
                }
                for try await event in stream {
                    if case .text(let d) = event {
                        box.text += d
                        if box.text.count > 200 { break }
                    }
                }
            } catch { box.error = error.localizedDescription }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 120)
        var report: [String: Any] = ["provider": provider.rawValue,
                                     "model": modelName, "chars": box.text.count]
        if let e = box.error { report["status"] = "error"; report["error"] = e }
        else if box.text.isEmpty { report["status"] = "error"; report["error"] = "empty stream" }
        else { report["status"] = "ok"; report["reply"] = String(box.text.prefix(200)) }
        emit(report)
        exit((report["status"] as? String) == "ok" ? 0 : 1)
    }

    static func agentPing() -> Never {
        let model = argValue(after: "--agent-ping") ?? "qwen3-14b-mlx"
        let client = LLMClient(baseURL: URL(string: "http://127.0.0.1:1234/v1")!)
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-agent-\(UUID().uuidString.prefix(6))")
        try? FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        try? "banana".write(to: sandbox.appendingPathComponent("note.txt"),
                            atomically: true, encoding: .utf8)
        let tools = ToolRegistry(workspace: sandbox)

        final class Box {
            var toolNames: [String] = []
            var finalText = ""
            var error: String?
        }
        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        Task {
            do {
                var history: [ChatMessage] = [
                    .init(role: "system",
                          content: "You are a coding agent. Use the provided tools when "
                              + "needed. The workspace root is '.'. Answer briefly."),
                    .init(role: "user",
                          content: "Use read_file to read note.txt, then reply with exactly "
                              + "the file content."),
                ]
                for _ in 0..<3 {
                    var text = ""
                    var calls: [ToolCall] = []
                    for try await event in client.streamChat(
                        model: model, messages: history, tools: ToolRegistry.specs) {
                        switch event {
                        case .text(let d): text += d
                        case .toolCalls(let c): calls = c
                        }
                    }
                    if calls.isEmpty {
                        box.finalText = text
                        break
                    }
                    history.append(ChatMessage(role: "assistant", content: text,
                                               toolCalls: calls))
                    for c in calls {
                        box.toolNames.append(c.name)
                        let res = tools.execute(name: c.name,
                                                argumentsJSON: c.arguments)
                        history.append(ChatMessage(role: "tool", content: res.text,
                                                   toolCallId: c.id))
                    }
                }
            } catch { box.error = error.localizedDescription }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 240)
        try? FileManager.default.removeItem(at: sandbox)

        var report: [String: Any] = [
            "model": model,
            "tool_calls": box.toolNames,
            "final_chars": box.finalText.count,
        ]
        if let e = box.error {
            report["status"] = "error"
            report["error"] = e
        } else if box.toolNames.contains("read_file") && box.finalText.contains("banana") {
            report["status"] = "ok"
            report["final"] = String(box.finalText.prefix(300))
        } else {
            report["status"] = "error"
            report["final"] = String(box.finalText.prefix(300))
        }
        emit(report)
        exit((report["status"] as? String) == "ok" ? 0 : 1)
    }

    private static func argValue(after flag: String) -> String? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: flag), i + 1 < args.count,
           !args[i + 1].hasPrefix("--") {
            return args[i + 1]
        }
        return nil
    }

    private static func emit(_ report: [String: Any]) {
        if let data = try? JSONSerialization.data(
            withJSONObject: report, options: [.sortedKeys, .prettyPrinted]),
           let text = String(data: data, encoding: .utf8) {
            print(text)
        } else {
            print("{\"status\":\"error\",\"stage\":\"report_serialization\"}")
        }
    }
}
