import Darwin
import Foundation

struct LANEndpoint: Sendable, Equatable {
    let baseURL: String
    let host: String
    let modelIDs: [String]
}

enum ResearchLANScanner {
    static func privateSubnets() -> [String] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var subnets = Set<String>()
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let item = pointer {
            defer { pointer = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var ip = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var addr = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                $0.pointee.sin_addr
            }
            guard inet_ntop(AF_INET, &addr, &ip, socklen_t(INET_ADDRSTRLEN)) != nil else {
                continue
            }
            let value = String(cString: ip)
            let parts = value.split(separator: ".")
            guard parts.count == 4 else { continue }
            let second = Int(parts[1]) ?? -1
            let isPrivate = parts[0] == "10"
                || (parts[0] == "192" && second == 168)
                || (parts[0] == "172" && (16...31).contains(second))
            if isPrivate {
                subnets.insert("\(parts[0]).\(parts[1]).\(parts[2])")
            }
        }
        return subnets.sorted()
    }

    static func scan(port: Int = 1234) async -> [LANEndpoint] {
        guard (ProcessInfo.processInfo.environment["COWCAT_AI_DISABLE_LAN_SCAN"]
            ?? ProcessInfo.processInfo.environment["BIONIC_METAL_DISABLE_LAN_SCAN"]) != "1" else {
            return []
        }
        let hosts = scanHosts()
        guard !hosts.isEmpty else { return [] }
        var config = URLSessionConfiguration.bionicSecure()
        config.timeoutIntervalForRequest = 0.8
        config.timeoutIntervalForResource = 0.8
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var found: [LANEndpoint] = []
        let chunkSize = 48
        var offset = 0
        while offset < hosts.count {
            if Task.isCancelled { break }
            let chunk = Array(hosts[offset..<min(offset + chunkSize, hosts.count)])
            offset += chunk.count
            let results = await withTaskGroup(of: LANEndpoint?.self) { group in
                for host in chunk {
                    group.addTask { await probe(host: host, port: port, session: session) }
                }
                var values: [LANEndpoint] = []
                for await value in group {
                    if let value { values.append(value) }
                }
                return values
            }
            found.append(contentsOf: results)
        }
        return found.sorted { $0.baseURL < $1.baseURL }
    }

    /// Expands every private IPv4 interface using its actual netmask. Very large
    /// networks are bounded to the local /24 to avoid an unbounded sweep.
    static func scanHosts() -> [String] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return [] }
        defer { freeifaddrs(interfaces) }
        var result = Set<String>()
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let item = pointer {
            defer { pointer = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr,
                  let netmask = item.pointee.ifa_netmask,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            guard mask != 0, mask != UInt32.max else { continue }
            guard Self.isPrivate(ip) else { continue }
            var network = ip & mask
            var broadcast = network | ~mask
            var count = Int(broadcast - network - 1)
            if count > 4_096 {
                network = ip & 0xffffff00
                broadcast = network | 0x000000ff
                count = Int(broadcast - network - 1)
            }
            guard count > 0 else { continue }
            for value in (network + 1)...(broadcast - 1) {
                guard value != ip else { continue }
                if let text = Self.string(value) { result.insert(text) }
            }
        }
        return result.sorted()
    }

    private static func isPrivate(_ value: UInt32) -> Bool {
        let a = (value >> 24) & 0xff
        let b = (value >> 16) & 0xff
        return a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31)
    }

    private static func string(_ value: UInt32) -> String? {
        var address = in_addr(s_addr: value.bigEndian)
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &buffer,
                        socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buffer)
    }

    private static func probe(host: String, port: Int,
                              session: URLSession) async -> LANEndpoint? {
        guard let url = URL(string: "http://\(host):\(port)/v1/models") else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = object["data"] as? [[String: Any]] else { return nil }
            let ids = rows.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
            guard !ids.isEmpty else { return nil }
            return LANEndpoint(baseURL: "http://\(host):\(port)/v1",
                               host: host, modelIDs: ids)
        } catch {
            return nil
        }
    }
}

@MainActor
final class ResearchModelDiscovery: ObservableObject {
    static let shared = ResearchModelDiscovery()
    @Published private(set) var candidates: [ResearchModelCandidate] = []
    @Published private(set) var scanning = false
    @Published private(set) var status = "Not scanned"
    @Published private(set) var lastScan: Date?

    func refresh(baseURL: String, workspaces: [Workspace]) async {
        scanning = true
        status = "Scanning local, LM Link, REST, and private LAN endpoints..."
        defer {
            scanning = false
            lastScan = Date()
        }
        var found: [ResearchModelCandidate] = []
        let localBase = WorkspaceStore.chatBase(for: baseURL)
            ?? AppSettings.defaultBaseURL
        if let inventory = await LMSInventory.load() {
            let sources = inventory.sources
            for model in inventory.models {
                let origin = sources.origin(forDeviceIdentifier: model.deviceIdentifier)
                let source: ResearchModelSource
                switch origin {
                case .local:
                    source = .local
                case .lmLink:
                    source = .lmLink
                case .remoteEndpoint:
                    source = .lanREST
                case .unknown:
                    source = .lmLink
                }
                found.append(ResearchModelCandidate(
                    id: "lmstudio:\(source.rawValue):\(model.deviceIdentifier ?? "local"):\(model.modelKey)",
                    label: "\(model.title) - \(origin.label)",
                    provider: .lmstudio, modelName: model.modelKey,
                    baseURL: localBase, source: source, isPaid: false,
                    contextLength: model.maxContextLength,
                    toolUse: model.trainedForToolUse ?? false,
                    vision: model.vision ?? false))
            }
        }
        let router = RouterClient()
        let routerStatus = try? await router?.status()
        let proDisabled = routerStatus?["gemini_pro_disabled"] as? Bool ?? false
        for model in await ModelCatalog.geminiCatalog(using: router,
                                                       includeBlacklisted: true) {
            let paid = !model.isFree
            if paid && proDisabled { continue }
            found.append(ResearchModelCandidate(
                id: "gemini:\(model.name)",
                label: "[cloud] \(model.name) - Gemini \(paid ? "paid" : "free")",
                provider: .gemini, modelName: model.name, baseURL: localBase,
                source: paid ? .geminiPaid : .geminiFree, isPaid: paid,
                contextLength: 1_048_576, toolUse: false, vision: true))
        }

        var endpoints: [String: [String]] = [:]
        for workspace in workspaces where workspace.kind == .remoteHTTP {
            guard let base = WorkspaceStore.chatBase(for: workspace.baseURL) else { continue }
            endpoints[base] = []
        }
        for base in endpoints.keys {
            if let ids = await Self.fetchModels(baseURL: base) {
                endpoints[base] = ids
            }
        }
        for endpoint in await ResearchLANScanner.scan() {
            endpoints[endpoint.baseURL] = endpoint.modelIDs
        }
        for (base, ids) in endpoints.sorted(by: { $0.key < $1.key }) {
            for id in ids {
                guard !id.localizedCaseInsensitiveContains("embedding") else { continue }
                let lower = id.lowercased()
                let likelyTools = lower.contains("qwen") || lower.contains("llama")
                    || lower.contains("deepseek") || lower.contains("mistral")
                found.append(ResearchModelCandidate(
                    id: "rest:\(base)#\(id)", label: "\(id) - LAN \(base)",
                    provider: .lmstudio, modelName: id,
                    baseURL: base, source: .lanREST, isPaid: false,
                    contextLength: 32_768, toolUse: likelyTools, vision: false))
            }
        }
        var seen = Set<String>()
        candidates = found.filter { seen.insert($0.id).inserted }
            .sorted {
                let l = $0.ability(for: .lead), r = $1.ability(for: .lead)
                if l != r { return l > r }
                return $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }
        status = "\(candidates.count) models across local, LM Link, REST, and LAN"
    }

    /// Usable candidates: filtered by paid policy and by LAN/REST trust.
    /// Untrusted endpoints stay visible in discovery but are never selectable
    /// for any research role (B5), so workspace content can't leak to them.
    func usableCandidates(paidAllowed: Bool) -> [ResearchModelCandidate] {
        candidates.filter { candidate in
            (paidAllowed || !candidate.isPaid)
                && ResearchModelDiscovery.isUsable(candidate)
        }
    }

    func allowedCandidates(paidAllowed: Bool) -> [ResearchModelCandidate] {
        usableCandidates(paidAllowed: paidAllowed)
    }

    func autoAssignments(paidAllowed: Bool)
        -> (lead: String, worker: String, verifier: String)? {
        ResearchModelSelector.autoAssign(candidates: usableCandidates(
            paidAllowed: paidAllowed), paidAllowed: paidAllowed)
    }

    /// Ask the router for a primary + fallback chain and map it onto discovered
    /// candidates. Returns nil when the router is unavailable or the mapped
    /// chain does not cover at least two roles, so callers can fall back to the
    /// local ability score.
    func routerAssignment(question: String, depth: ResearchDepth,
                          paidAllowed: Bool) async
        -> (lead: String, worker: String, verifier: String)? {
        guard let router = RouterClient() else { return nil }
        let complexity = depth == .quick ? "low" : (depth == .deep ? "high" : "medium")
        guard let result = try? await router.dispatch(
            task: question, complexity: complexity,
            policy: RouterControlSettings.shared.policy) else {
            return nil
        }
        var routerIDs: [String] = []
        if let primary = result["primary"] as? [String: Any],
           let model = primary["model"] as? String {
            routerIDs.append(model)
        }
        if let fallbacks = result["fallbacks"] as? [[String: Any]] {
            routerIDs += fallbacks.compactMap { $0["model"] as? String }
        }
        let allowed = usableCandidates(paidAllowed: paidAllowed)
        var mapped: [String] = []
        for routerID in routerIDs {
            if let candidate = Self.candidate(for: routerID, in: allowed),
               !mapped.contains(candidate.id) {
                mapped.append(candidate.id)
            }
        }
        guard mapped.count >= 2 else { return nil }
        let lead = mapped[0]
        let worker = mapped[1]
        let verifier = mapped.count > 2 ? mapped[2]
            : (mapped.first(where: { $0 != lead && $0 != worker }) ?? worker)
        return (lead, worker, verifier)
    }

    nonisolated static func candidate(for routerID: String,
                                      in candidates: [ResearchModelCandidate])
        -> ResearchModelCandidate? {
        let bare = routerID.replacingOccurrences(of: "models/", with: "")
        if bare.hasPrefix("gemini:") {
            let name = String(bare.dropFirst("gemini:".count))
            return candidates.first { $0.provider == .gemini && $0.modelName == name }
        }
        if bare.hasPrefix("gemini-") || bare.hasPrefix("gemma-") {
            return candidates.first { $0.provider == .gemini && $0.modelName == bare }
        }
        if bare.hasPrefix("cloud:") {
            return candidates.first {
                $0.source == .lmStudioCloud && (bare.hasSuffix($0.modelName)
                                                || bare == "cloud:" + $0.modelName)
            }
        }
        if bare.hasPrefix("local:") {
            return candidates.first { candidate in
                candidate.provider == .lmstudio
                    && (bare.hasSuffix(candidate.modelName)
                        || bare.hasSuffix(":" + candidate.modelName))
            }
        }
        return nil
    }

    /// A candidate is usable only if it isn't a LAN/REST endpoint or it has
    /// been explicitly trusted by the user. Non-isolated so it is safe to call
    /// from headless self-tests and CLI modes.
    nonisolated static func isUsable(_ candidate: ResearchModelCandidate) -> Bool {
        guard candidate.source == .lanREST else { return true }
        return TrustedResearchEndpoints.sharedEndpointIsTrusted(candidate.baseURL)
    }

    private static func fetchModels(baseURL: String) async -> [String]? {
        guard let chat = WorkspaceStore.chatBase(for: baseURL),
              let url = URL(string: chat + "/models") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = object["data"] as? [[String: Any]] else { return nil }
            return rows.compactMap { $0["id"] as? String }
        } catch {
            return nil
        }
    }
}

