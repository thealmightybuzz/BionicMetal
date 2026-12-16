import Foundation

/// Real byte-level BPE tokenizer loaded from an LM Studio model's HF
/// `tokenizer.json` (merges + pre-tokenizer regex). Used for the transcript's
/// token budget; `TokenEstimator` falls back to a heuristic until it loads or
/// when no tokenizer file is available.
final class BPETokenizer {
    private struct MergeKey: Hashable {
        let left: String
        let right: String
    }

    private let mergeRanks: [MergeKey: Int]
    private let splitRegex: NSRegularExpression?
    private let byteToChar: [String]
    private let countCache = NSCache<NSString, NSNumber>()

    static func loadDefault() -> BPETokenizer? {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".lmstudio/models", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in enumerator where url.lastPathComponent == "tokenizer.json" {
            if let tokenizer = BPETokenizer(url: url) { return tokenizer }
        }
        return nil
    }

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url),
              let rootObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let model = rootObject["model"] as? [String: Any],
              let rawMerges = model["merges"] as? [Any] else { return nil }

        var ranks = [MergeKey: Int]()
        ranks.reserveCapacity(rawMerges.count)
        for (index, raw) in rawMerges.enumerated() {
            if let pair = raw as? [String], pair.count == 2 {
                ranks[MergeKey(left: pair[0], right: pair[1])] = index
            } else if let text = raw as? String {
                let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    ranks[MergeKey(left: parts[0], right: parts[1])] = index
                }
            }
        }
        guard !ranks.isEmpty else { return nil }
        mergeRanks = ranks

        splitRegex = BPETokenizer.findSplitPattern(rootObject["pre_tokenizer"])
            .flatMap { try? NSRegularExpression(pattern: $0) }

        // GPT-2 bytes_to_unicode(): every byte maps to a printable scalar.
        var bytes = Array(33...126) + Array(161...172) + Array(174...255)
        var scalars = bytes
        var extra = 0
        for byte in 0..<256 where !bytes.contains(byte) {
            bytes.append(byte)
            scalars.append(256 + extra)
            extra += 1
        }
        var map = [String](repeating: "", count: 256)
        for (byte, scalarValue) in zip(bytes, scalars) {
            if let scalar = UnicodeScalar(UInt32(scalarValue)) {
                map[byte] = String(scalar)
            }
        }
        byteToChar = map
        countCache.countLimit = 512
    }

    private static func findSplitPattern(_ node: Any?) -> String? {
        if let dict = node as? [String: Any] {
            if dict["type"] as? String == "Split",
               let pattern = dict["pattern"] as? [String: Any],
               let regex = pattern["Regex"] as? String {
                return regex
            }
            for value in dict.values {
                if let found = findSplitPattern(value) { return found }
            }
        } else if let array = node as? [Any] {
            for value in array {
                if let found = findSplitPattern(value) { return found }
            }
        }
        return nil
    }

    /// Counts BPE tokens for `text` (cached).
    func count(_ text: String) -> Int {
        let key = text as NSString
        if let cached = countCache.object(forKey: key) { return cached.intValue }

        var total = 0
        if let regex = splitRegex {
            let ns = text as NSString
            var last = 0
            regex.enumerateMatches(in: text,
                                   range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                guard let range = match?.range else { return }
                if range.location > last {
                    total += encodeChunk(ns.substring(
                        with: NSRange(location: last, length: range.location - last)))
                }
                total += encodeChunk(ns.substring(with: range))
                last = range.location + range.length
            }
            if last < ns.length {
                total += encodeChunk(ns.substring(from: last))
            }
        } else {
            total = encodeChunk(text)
        }
        countCache.setObject(NSNumber(value: total), forKey: key)
        return total
    }

    /// Byte-level BPE: map bytes to GPT-2 chars, then repeatedly merge the
    /// adjacent pair with the lowest merge rank (standard BPE order).
    private func encodeChunk(_ chunk: String) -> Int {
        guard !chunk.isEmpty else { return 0 }
        var symbols = [String]()
        symbols.reserveCapacity(chunk.utf8.count)
        for byte in chunk.utf8 { symbols.append(byteToChar[Int(byte)]) }

        while symbols.count > 1 {
            var bestRank = Int.max
            var bestPair: MergeKey?
            var index = 0
            while index < symbols.count - 1 {
                let key = MergeKey(left: symbols[index], right: symbols[index + 1])
                if let rank = mergeRanks[key], rank < bestRank {
                    bestRank = rank
                    bestPair = key
                }
                index += 1
            }
            guard let pair = bestPair else { break }
            var merged = [String]()
            merged.reserveCapacity(symbols.count)
            index = 0
            while index < symbols.count {
                if index < symbols.count - 1,
                   symbols[index] == pair.left, symbols[index + 1] == pair.right {
                    merged.append(pair.left + pair.right)
                    index += 2
                } else {
                    merged.append(symbols[index])
                    index += 1
                }
            }
            symbols = merged
        }
        return symbols.count
    }
}

/// Token budget source: the model's BPE tokenizer when loaded, else heuristic.
enum TokenEstimator {
    private static let lock = NSLock()
    private static var tokenizer: BPETokenizer?
    /// Small memo of recent estimates: the transcript re-asks for unchanged
    /// messages on every rebuild, and BPE counting is the expensive part.
    private static var memo: [String: Int] = [:]
    private static var memoOrder: [String] = []
    private static let memoLimit = 64

    /// Load the tokenizer off the main thread at app startup.
    static func prewarm() {
        let loaded = BPETokenizer.loadDefault()
        lock.lock()
        tokenizer = loaded
        lock.unlock()
    }

    static var isTokenizerLoaded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tokenizer != nil
    }

    static func estimate(_ text: String) -> Int {
        lock.lock()
        if let hit = memo[text] { lock.unlock(); return hit }
        let current = tokenizer
        lock.unlock()

        let value = current.map { $0.count(text) } ?? heuristic(text)

        lock.lock()
        memo[text] = value
        memoOrder.append(text)
        while memoOrder.count > memoLimit {
            memo.removeValue(forKey: memoOrder.removeFirst())
        }
        lock.unlock()
        return value
    }

    /// Fallback until the tokenizer loads (or when tokenizer.json is absent).
    static func heuristic(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if !inWord { count += 1; inWord = true }
            } else {
                inWord = false
                if !CharacterSet.whitespacesAndNewlines.contains(scalar) { count += 1 }
            }
        }
        return count
    }
}
