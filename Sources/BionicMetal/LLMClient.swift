import Foundation

// MARK: - SSE parsing (pure, unit-testable)

enum SSEParser {
    static func payload(from line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let p = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        return p.isEmpty ? nil : p
    }

    static func isDone(_ line: String) -> Bool { payload(from: line) == "[DONE]" }

    static func jsonObject(from line: String) -> [String: Any]? {
        guard let p = payload(from: line), p != "[DONE]",
              let data = p.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    static func textDelta(from line: String) -> String? {
        guard let obj = jsonObject(from: line),
              let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String else { return nil }
        return content
    }

    struct ToolFragment {
        let index: Int
        let id: String?
        let name: String?
        let arguments: String?
    }

    static func toolFragments(from line: String) -> [ToolFragment] {
        guard let obj = jsonObject(from: line),
              let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let calls = delta["tool_calls"] as? [[String: Any]] else { return [] }
        return calls.map { tc in
            let fn = tc["function"] as? [String: Any]
            return ToolFragment(
                index: tc["index"] as? Int ?? 0,
                id: tc["id"] as? String,
                name: fn?["name"] as? String,
                arguments: fn?["arguments"] as? String)
        }
    }

    /// Gemini SSE chunks: data: {"candidates":[{"content":{"parts":[{"text":"…"}]}}]}
    static func geminiTextDelta(from line: String) -> String? {
        guard let p = payload(from: line),
              let data = p.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = obj["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { return nil }
        let texts = parts.compactMap { $0["text"] as? String }
        return texts.isEmpty ? nil : texts.joined()
    }

}

enum StreamEvent {
    case text(String)
    case toolCalls([ToolCall])
}

// MARK: - LM Studio client (OpenAI-compatible)

struct ChatMessage {
    let role: String
    let content: String
    var toolCallId: String? = nil
    var toolCalls: [ToolCall]? = nil

    func jsonObject() -> [String: Any] {
        var d: [String: Any] = ["role": role, "content": content]
        if let tci = toolCallId { d["tool_call_id"] = tci }
        if let tcs = toolCalls, !tcs.isEmpty {
            // OpenAI protocol: a tool-call turn carries tool_calls with an empty
            // content, never prose alongside it.
            d["content"] = ""
            d["tool_calls"] = tcs.map {
                ["id": $0.id, "type": "function",
                 "function": ["name": $0.name, "arguments": $0.arguments]]
            }
        }
        return d
    }
}

struct LLMClient {
    struct ModelList: Codable {
        struct Item: Codable { let id: String }
        let data: [Item]
    }

    enum ClientError: Error, LocalizedError {
        case http(Int)
        case badResponse
        case badRequestBody
        var errorDescription: String? {
            switch self {
            case .http(let code): return "LM Studio HTTP \(code)"
            case .badResponse: return "unexpected LM Studio response"
            case .badRequestBody: return "could not encode request body"
            }
        }
    }

    let baseURL: URL  // e.g. http://127.0.0.1:1234/v1

    func listModels() async throws -> [String] {
        var req = URLRequest(url: baseURL.appendingPathComponent("models"))
        req.timeoutInterval = 5
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw ClientError.http((resp as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(ModelList.self, from: data).data.map(\.id)
    }

    /// Streams assistant text and (optionally) tool calls from
    /// /v1/chat/completions. Tool-call argument fragments are accumulated
    /// across deltas and emitted once when the stream completes.
    func streamChat(model: String,
                    messages: [ChatMessage],
                    tools: [[String: Any]]? = nil,
                    reasoning: String? = nil) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = URLRequest(
                        url: baseURL.appendingPathComponent("chat/completions"))
                    req.httpMethod = "POST"
                    req.timeoutInterval = 600
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    var body: [String: Any] = [
                        "model": model,
                        "messages": messages.map { $0.jsonObject() },
                        "stream": true,
                    ]
                    if let tools, !tools.isEmpty {
                        body["tools"] = tools
                        body["tool_choice"] = "auto"
                    }
                    if let reasoning, reasoning != "auto" {
                        body["reasoning_effort"] = reasoning
                    }
                    guard JSONSerialization.isValidJSONObject(body) else {
                        throw ClientError.badRequestBody
                    }
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    guard let http = resp as? HTTPURLResponse else {
                        throw ClientError.badResponse
                    }
                    guard http.statusCode == 200 else { throw ClientError.http(http.statusCode) }

                    var acc: [Int: (id: String, name: String, args: String)] = [:]
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if let d = SSEParser.textDelta(from: line), !d.isEmpty {
                            continuation.yield(.text(d))
                        }
                        for frag in SSEParser.toolFragments(from: line) {
                            var cur = acc[frag.index] ?? (id: frag.id ?? UUID().uuidString,
                                                          name: "", args: "")
                            if let id = frag.id, !id.isEmpty { cur.id = id }
                            if let n = frag.name, !n.isEmpty { cur.name = n }
                            if let a = frag.arguments { cur.args += a }
                            acc[frag.index] = cur
                        }
                        if SSEParser.isDone(line) { break }
                    }
                    if !acc.isEmpty {
                        let calls = acc.sorted { $0.key < $1.key }.map {
                            ToolCall(id: $0.value.id, name: $0.value.name,
                                     arguments: $0.value.args.isEmpty ? "{}" : $0.value.args)
                        }
                        continuation.yield(.toolCalls(calls))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Streams text from Gemini's streamGenerateContent (SSE) endpoint.
    /// Cloud provider: no tool calls (agent tools stay local-only for now).
    func streamGemini(model: String,
                      messages: [ChatMessage],
                      apiKey: String) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let system = messages.filter { $0.role == "system" }
                        .map(\.content).joined(separator: "\n")
                    let contents: [[String: Any]] = messages
                        .filter { $0.role != "system" && $0.role != "tool" }
                        .map {
                            ["role": $0.role == "assistant" ? "model" : "user",
                             "parts": [["text": $0.content]]]
                        }
                    var body: [String: Any] = ["contents": contents]
                    if !system.isEmpty {
                        body["systemInstruction"] = ["parts": [["text": system]]]
                    }
                    var comps = URLComponents(
                        string: "https://generativelanguage.googleapis.com")!
                    comps.path = "/v1beta/models/\(model):streamGenerateContent"
                    comps.queryItems = [URLQueryItem(name: "alt", value: "sse")]
                    guard let url = comps.url else { throw ClientError.badResponse }
                    var req = URLRequest(url: url)
                    req.httpMethod = "POST"
                    req.timeoutInterval = 600
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    guard let http = resp as? HTTPURLResponse else {
                        throw ClientError.badResponse
                    }
                    guard http.statusCode == 200 else { throw ClientError.http(http.statusCode) }
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if let delta = SSEParser.geminiTextDelta(from: line), !delta.isEmpty {
                            continuation.yield(.text(delta))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
