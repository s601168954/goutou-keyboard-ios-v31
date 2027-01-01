import Foundation

// MARK: - 自定义快捷短语（App 管理，桥接同步到键盘）

struct GoutouCustomPhrase: Codable, Equatable, Identifiable {
    let id: UUID
    var shortcut: String
    var text: String
    /// v5.0.12：显式区分内置模板与用户自建快捷短语；旧配置 JSON 无此字段时按 `(shortcut, text)` 兼容识别。
    var isBuiltIn: Bool? = nil

    private enum CodingKeys: String, CodingKey {
        case id
        case shortcut
        case text
        case isBuiltIn
    }

    init(id: UUID = UUID(), shortcut: String, text: String, isBuiltIn: Bool? = false) {
        self.id = id
        self.shortcut = shortcut.lowercased().filter { $0 >= "a" && $0 <= "z" }
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isBuiltIn = isBuiltIn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        let rawShortcut = (try? c.decode(String.self, forKey: .shortcut)) ?? ""
        self.shortcut = rawShortcut.lowercased().filter { $0 >= "a" && $0 <= "z" }
        let rawText = (try? c.decode(String.self, forKey: .text)) ?? ""
        self.text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isBuiltIn = try? c.decodeIfPresent(Bool.self, forKey: .isBuiltIn)
    }

    private static let builtInSignatureSet: Set<String> = [
        "gt\u{0}狗头军师已上线，这局稳了",
        "wa\u{0}晚安好梦，明天见呀",
        "zm\u{0}周末有空吗，一起出来喝杯东西呀",
        "sd\u{0}收到啦，辛苦你了！",
    ]

    /// 是否为内置默认模板（旧配置未携带 `isBuiltIn` 字段时，仅匹配默认模板条目；用户新增条目默认为 `false`）。
    var isBuiltInTemplate: Bool {
        if let explicit = isBuiltIn { return explicit }
        return Self.builtInSignatureSet.contains("\(shortcut)\u{0}\(text)")
    }

    static let defaults: [GoutouCustomPhrase] = [
        GoutouCustomPhrase(shortcut: "gt", text: "狗头军师已上线，这局稳了", isBuiltIn: true),
        GoutouCustomPhrase(shortcut: "wa", text: "晚安好梦，明天见呀", isBuiltIn: true),
        GoutouCustomPhrase(shortcut: "zm", text: "周末有空吗，一起出来喝杯东西呀", isBuiltIn: true),
        GoutouCustomPhrase(shortcut: "sd", text: "收到啦，辛苦你了！", isBuiltIn: true),
    ]
}

// MARK: - 线程安全有界 LRU 缓存（满容只淘汰最久未用条目，绝不整表清空）

final class GoutouBoundedLRUCache<Key: Hashable, Value> {
    private final class Node {
        let key: Key
        var value: Value
        var prev: Node?
        var next: Node?
        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }
    }

    let capacity: Int
    private let lock = NSLock()
    private var map: [Key: Node] = [:]
    private var head: Node? // most recently used
    private var tail: Node? // least recently used

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.map.reserveCapacity(self.capacity)
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return map.count
    }

    func get(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let node = map[key] else { return nil }
        moveToHead(node)
        return node.value
    }

    func set(_ key: Key, value: Value) {
        lock.lock()
        defer { lock.unlock() }
        if let existing = map[key] {
            existing.value = value
            moveToHead(existing)
            return
        }
        let node = Node(key: key, value: value)
        map[key] = node
        insertAtHead(node)
        if map.count > capacity, let lru = tail {
            removeNode(lru)
            map.removeValue(forKey: lru.key)
        }
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        map.removeAll(keepingCapacity: false)
        head = nil
        tail = nil
    }

    private func insertAtHead(_ node: Node) {
        node.prev = nil
        node.next = head
        head?.prev = node
        head = node
        if tail == nil {
            tail = node
        }
    }

    private func removeNode(_ node: Node) {
        let p = node.prev
        let n = node.next
        if let p { p.next = n } else { head = n }
        if let n { n.prev = p } else { tail = p }
        node.prev = nil
        node.next = nil
    }

    private func moveToHead(_ node: Node) {
        if head === node { return }
        removeNode(node)
        insertAtHead(node)
    }
}

// MARK: - 商业级 Pro 离线大词库 & 2/3-Gram 量化对数概率语言模型（零拷贝 mmap，键盘扩展低内存安全）

/// 二进制格式：
/// - `GTLX` v1/v2 / `GTD9` v1/v2 / `GTBG` v1：16B header + count×8B 有序索引 + 紧凑 UTF-8 payload
///   - v2 使用 16 位量化对数概率 `q16`（0..30000，对应 `log10(P) = (q16 - 30000) / 2000`）替代粗粒度 1..9 档
/// - `GTLM` v2（64B header + 词 ID 打包零拷贝 1/2/3-gram + ARPA 回退平滑）：
///   - 启动 0ms、纯只读 mmap、Viterbi 内循环零字符串分配、O(log deg) 二分查 2/3-gram！
final class GoutouLexiconPro {

    static let shared = GoutouLexiconPro()

    static let bosWordId: UInt32 = 0
    static let eosWordId: UInt32 = 1
    static let oovWordId: UInt32 = 0xFFFF_FFFF
    static let q16Offset: Int = 30000
    static let defaultQuantScale: Int = 2000

    private let lexiconData: Data?
    private let lexiconVersion: Int
    private let lexiconCount: Int
    private let lexiconPayloadOffset: Int

    private let bigramData: Data?
    private let bigramCount: Int
    private let bigramPayloadOffset: Int

    private let t9Data: Data?
    private let t9Version: Int
    private let t9Count: Int
    private let t9PayloadOffset: Int

    // GTLM v1 (legacy string table) or v2 (Word-ID packed 1/2/3-gram)
    private let lmData: Data?
    private let lmVersion: Int
    private let lmCount: Int
    private let lmPayloadOffset: Int

    // GTLM v2 section offsets & counts
    private let lmVocabCount: Int
    private let lmBigramCount: Int
    private let lmTrigramGroupCount: Int
    private let lmTrigramCount: Int
    private let lmQuantScaleValue: Int
    private let lmVocabOffsetsStart: Int
    private let lmVocabStringsStart: Int
    private let lmUnigramStart: Int
    private let lmBigramRowPtrStart: Int
    private let lmBigramsStart: Int
    private let lmTrigramGroupStart: Int
    private let lmTrigramsStart: Int

    /// 线程安全有界 LRU 缓存（满容淘汰最旧条目，绝不整表清空）
    private let exactLogProbCache = GoutouBoundedLRUCache<String, [(logProbQ16: Int, word: String)]>(capacity: 1024)
    private let bigramCache = GoutouBoundedLRUCache<String, [String]>(capacity: 512)
    private let t9LogProbCache = GoutouBoundedLRUCache<String, [(logProbQ16: Int, word: String, syllables: [String])]>(capacity: 2048)
    private let wordIdCache = GoutouBoundedLRUCache<String, UInt32>(capacity: 4096)
    private let legacyLmRowCache = GoutouBoundedLRUCache<String, [String: Int]>(capacity: 1024)

    /// 供设置页「词库中心」与测试展示实时规模
    var entryKeyCount: Int { lexiconCount }
    var bigramLeadCount: Int { bigramCount }
    var t9KeyCount: Int { t9Count }
    var lmLeadCount: Int { lmCount }
    var lmVocabSize: Int { lmVocabCount }
    var lmBigramTotal: Int { lmBigramCount }
    var lmTrigramTotal: Int { lmTrigramCount }
    var lmQuantScale: Int { lmQuantScaleValue }
    var hasV2LanguageModel: Bool { lmVersion == 2 && lmData != nil && lmVocabCount > 2 }
    var totalBinaryBytes: Int {
        (lexiconData?.count ?? 0) + (bigramData?.count ?? 0) + (t9Data?.count ?? 0) + (lmData?.count ?? 0)
    }
    var isAvailable: Bool { lexiconCount > 0 }

    /// 供单测检验 LRU 有界淘汰行为
    var debugCacheCounts: (exact: Int, t9: Int, wordId: Int, bigram: Int) {
        (exactLogProbCache.count, t9LogProbCache.count, wordIdCache.count, bigramCache.count)
    }

    private convenience init() {
        self.init(directoryURL: nil)
    }

    /// 供 macOS/Ubuntu CI 基准测试与离线工具直接从指定目录加载生产级零拷贝二进制词库与语言模型。
    static func loadFromDirectory(_ directoryURL: URL) -> GoutouLexiconPro {
        GoutouLexiconPro(directoryURL: directoryURL)
    }

    private init(directoryURL: URL?) {
        let lex = Self.openSortedBinary(resource: "goutou_lexicon_pro", expectedMagic: "GTLX", directoryURL: directoryURL)
        self.lexiconData = lex?.data
        self.lexiconVersion = lex?.version ?? 1
        self.lexiconCount = lex?.count ?? 0
        self.lexiconPayloadOffset = lex?.payloadOffset ?? 0

        let bg = Self.openSortedBinary(resource: "goutou_bigram_pro", expectedMagic: "GTBG", directoryURL: directoryURL)
        self.bigramData = bg?.data
        self.bigramCount = bg?.count ?? 0
        self.bigramPayloadOffset = bg?.payloadOffset ?? 0

        let t9 = Self.openSortedBinary(resource: "goutou_t9_pro", expectedMagic: "GTD9", directoryURL: directoryURL)
        self.t9Data = t9?.data
        self.t9Version = t9?.version ?? 1
        self.t9Count = t9?.count ?? 0
        self.t9PayloadOffset = t9?.payloadOffset ?? 0

        if let lmV2 = Self.openGTLMv2(directoryURL: directoryURL) {
            self.lmData = lmV2.data
            self.lmVersion = 2
            self.lmCount = lmV2.leadCount
            self.lmPayloadOffset = 0
            self.lmVocabCount = lmV2.vocabCount
            self.lmBigramCount = lmV2.bigramCount
            self.lmTrigramGroupCount = lmV2.trigramGroupCount
            self.lmTrigramCount = lmV2.trigramCount
            self.lmQuantScaleValue = lmV2.quantScale
            self.lmVocabOffsetsStart = lmV2.vocabOffsetsStart
            self.lmVocabStringsStart = lmV2.vocabStringsStart
            self.lmUnigramStart = lmV2.unigramStart
            self.lmBigramRowPtrStart = lmV2.bigramRowPtrStart
            self.lmBigramsStart = lmV2.bigramsStart
            self.lmTrigramGroupStart = lmV2.trigramGroupStart
            self.lmTrigramsStart = lmV2.trigramsStart
        } else if let lmV1 = Self.openSortedBinary(resource: "goutou_lm_pro", expectedMagic: "GTLM", directoryURL: directoryURL) {
            self.lmData = lmV1.data
            self.lmVersion = lmV1.version
            self.lmCount = lmV1.count
            self.lmPayloadOffset = lmV1.payloadOffset
            self.lmVocabCount = 0
            self.lmBigramCount = 0
            self.lmTrigramGroupCount = 0
            self.lmTrigramCount = 0
            self.lmQuantScaleValue = Self.defaultQuantScale
            self.lmVocabOffsetsStart = 0
            self.lmVocabStringsStart = 0
            self.lmUnigramStart = 0
            self.lmBigramRowPtrStart = 0
            self.lmBigramsStart = 0
            self.lmTrigramGroupStart = 0
            self.lmTrigramsStart = 0
        } else {
            self.lmData = nil
            self.lmVersion = 0
            self.lmCount = 0
            self.lmPayloadOffset = 0
            self.lmVocabCount = 0
            self.lmBigramCount = 0
            self.lmTrigramGroupCount = 0
            self.lmTrigramCount = 0
            self.lmQuantScaleValue = Self.defaultQuantScale
            self.lmVocabOffsetsStart = 0
            self.lmVocabStringsStart = 0
            self.lmUnigramStart = 0
            self.lmBigramRowPtrStart = 0
            self.lmBigramsStart = 0
            self.lmTrigramGroupStart = 0
            self.lmTrigramsStart = 0
        }
    }

    private struct GTLMv2Header {
        let data: Data
        let vocabCount: Int
        let leadCount: Int
        let bigramCount: Int
        let trigramGroupCount: Int
        let trigramCount: Int
        let quantScale: Int
        let vocabOffsetsStart: Int
        let vocabStringsStart: Int
        let unigramStart: Int
        let bigramRowPtrStart: Int
        let bigramsStart: Int
        let trigramGroupStart: Int
        let trigramsStart: Int
    }

    private static func resolveResourceURL(_ resource: String, directoryURL: URL?) -> URL? {
        if let dir = directoryURL {
            return dir.appendingPathComponent("\(resource).bin")
        }
        return Bundle.main.url(forResource: resource, withExtension: "bin")
            ?? Bundle.main.url(forResource: resource, withExtension: "bin", subdirectory: "LexiconPro")
    }

    private static func openGTLMv2(directoryURL: URL?) -> GTLMv2Header? {
        guard let fileURL = resolveResourceURL("goutou_lm_pro", directoryURL: directoryURL),
              let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
              data.count >= 64
        else { return nil }
        guard String(data: data.subdata(in: 0..<4), encoding: .ascii) == "GTLM" else { return nil }
        let version = Int(readU32(data, at: 4))
        guard version == 2 else { return nil }
        let vocabCount = Int(readU32(data, at: 8))
        let leadCount = Int(readU32(data, at: 12))
        let bigramCount = Int(readU32(data, at: 16))
        let trigramGroupCount = Int(readU32(data, at: 20))
        let trigramCount = Int(readU32(data, at: 24))
        let quantScale = max(1, Int(readU32(data, at: 28)))
        let vocabOffsetsStart = Int(readU32(data, at: 32))
        let vocabStringsStart = Int(readU32(data, at: 36))
        let unigramStart = Int(readU32(data, at: 40))
        let bigramRowPtrStart = Int(readU32(data, at: 44))
        let bigramsStart = Int(readU32(data, at: 48))
        let trigramGroupStart = Int(readU32(data, at: 52))
        let trigramsStart = Int(readU32(data, at: 56))

        guard vocabCount > 2,
              vocabOffsetsStart >= 64,
              vocabOffsetsStart + (vocabCount + 1) * 4 <= data.count,
              vocabStringsStart <= data.count,
              unigramStart + vocabCount * 4 <= data.count,
              bigramRowPtrStart + (vocabCount + 1) * 4 <= data.count,
              bigramsStart + bigramCount * 8 <= data.count,
              trigramGroupStart + (trigramGroupCount + 1) * 8 <= data.count,
              trigramsStart + trigramCount * 6 <= data.count
        else { return nil }

        return GTLMv2Header(
            data: data,
            vocabCount: vocabCount,
            leadCount: leadCount,
            bigramCount: bigramCount,
            trigramGroupCount: trigramGroupCount,
            trigramCount: trigramCount,
            quantScale: quantScale,
            vocabOffsetsStart: vocabOffsetsStart,
            vocabStringsStart: vocabStringsStart,
            unigramStart: unigramStart,
            bigramRowPtrStart: bigramRowPtrStart,
            bigramsStart: bigramsStart,
            trigramGroupStart: trigramGroupStart,
            trigramsStart: trigramsStart
        )
    }

    private static func openSortedBinary(
        resource: String,
        expectedMagic: String,
        directoryURL: URL? = nil
    ) -> (data: Data, version: Int, count: Int, payloadOffset: Int)? {
        guard let fileURL = resolveResourceURL(resource, directoryURL: directoryURL),
              let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
              data.count >= 16
        else { return nil }

        let magic = String(data: data.subdata(in: 0..<4), encoding: .ascii)
        guard magic == expectedMagic else { return nil }

        let version = Int(readU32(data, at: 4))
        let count = Int(readU32(data, at: 8))
        let payloadOffset = Int(readU32(data, at: 12))
        guard count > 0, payloadOffset >= 16 + count * 8, payloadOffset <= data.count else { return nil }
        return (data, version, count, payloadOffset)
    }

    @inline(__always)
    private static func readU32(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
        let b0 = UInt32(raw[offset])
        let b1 = UInt32(raw[offset + 1]) << 8
        let b2 = UInt32(raw[offset + 2]) << 16
        let b3 = UInt32(raw[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    @inline(__always)
    private static func readU16(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt16 {
        let b0 = UInt16(raw[offset])
        let b1 = UInt16(raw[offset + 1]) << 8
        return b0 | b1
    }

    @inline(__always)
    private static func readI16(_ raw: UnsafeRawBufferPointer, at offset: Int) -> Int16 {
        Int16(bitPattern: readU16(raw, at: offset))
    }

    private static func readU32(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { readU32($0, at: offset) }
    }

    private static func readU16(_ data: Data, at offset: Int) -> UInt16 {
        data.withUnsafeBytes { readU16($0, at: offset) }
    }

    private static func entryAt(
        _ index: Int,
        data: Data,
        payloadOffset: Int
    ) -> (key: String, value: String)? {
        let idxOff = 16 + index * 8
        let relOff = Int(readU32(data, at: idxOff))
        let kLen = Int(readU16(data, at: idxOff + 4))
        let vLen = Int(readU16(data, at: idxOff + 6))
        let keyStart = payloadOffset + relOff
        let valStart = keyStart + kLen
        let valEnd = valStart + vLen
        guard valEnd <= data.count else { return nil }
        guard let k = String(data: data[keyStart..<valStart], encoding: .utf8),
              let v = String(data: data[valStart..<valEnd], encoding: .utf8)
        else { return nil }
        return (k, v)
    }

    private static func compareKeyAt(
        _ index: Int,
        against targetBytes: [UInt8],
        data: Data,
        payloadOffset: Int
    ) -> Int {
        data.withUnsafeBytes { raw in
            let idxOff = 16 + index * 8
            let relOff = Int(readU32(raw, at: idxOff))
            let kLen = Int(readU16(raw, at: idxOff + 4))
            let keyStart = payloadOffset + relOff
            guard keyStart + kLen <= raw.count else { return -1 }
            let minLen = min(kLen, targetBytes.count)
            for i in 0..<minLen {
                let a = raw[keyStart + i]
                let b = targetBytes[i]
                if a != b { return a < b ? -1 : 1 }
            }
            if kLen == targetBytes.count { return 0 }
            return kLen < targetBytes.count ? -1 : 1
        }
    }

    private static func lowerBound(
        for target: String,
        data: Data,
        count: Int,
        payloadOffset: Int
    ) -> Int {
        let targetBytes = Array(target.utf8)
        var lo = 0
        var hi = count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if compareKeyAt(mid, against: targetBytes, data: data, payloadOffset: payloadOffset) < 0 {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo
    }

    // MARK: - 16 位量化对数概率 ↔ 兼容 1..9 档映射

    /// 将 16 位量化对数概率（-30000..0，即 log10(P)*2000）映射为兼容旧接口的 1..9 档位。
    static func logProbQ16ToBucket(_ logProbQ16: Int) -> Int {
        // log10P >= -2.5 -> 9, -3.2 -> 8, -3.9 -> 7, -4.6 -> 6, -5.3 -> 5, -6.0 -> 4, -6.8 -> 3, -7.8 -> 2, else 1
        if logProbQ16 >= -5000 { return 9 }
        if logProbQ16 >= -6400 { return 8 }
        if logProbQ16 >= -7800 { return 7 }
        if logProbQ16 >= -9200 { return 6 }
        if logProbQ16 >= -10600 { return 5 }
        if logProbQ16 >= -12000 { return 4 }
        if logProbQ16 >= -13600 { return 3 }
        if logProbQ16 >= -15600 { return 2 }
        return 1
    }

    /// 将旧版 1..9 档映射为近似的 16 位量化对数概率（仅用于 v1 兼容或单测模拟数据）。
    static func bucketToLogProbQ16(_ bucket: Int) -> Int {
        switch bucket {
        case 10...: return -5200
        case 9: return -5800
        case 8: return -6800
        case 7: return -7800
        case 6: return -8800
        case 5: return -9800
        case 4: return -11000
        case 3: return -12400
        case 2: return -14000
        default: return -16000
        }
    }

    // MARK: - 精确与前缀查询（O(log N) + 有界 LRU 缓存 + 16 位量化对数概率）

    /// 精确查整串拼音（返回 16 位量化对数概率 `-30000...0`）。
    func exactWordsWithLogProb(forPinyin pinyin: String) -> [(logProbQ16: Int, word: String)] {
        guard let data = lexiconData, lexiconCount > 0, !pinyin.isEmpty else { return [] }
        if let hit = exactLogProbCache.get(pinyin) {
            return hit
        }
        let idx = Self.lowerBound(for: pinyin, data: data, count: lexiconCount, payloadOffset: lexiconPayloadOffset)
        let decoded: [(logProbQ16: Int, word: String)]
        if idx < lexiconCount,
           let entry = Self.entryAt(idx, data: data, payloadOffset: lexiconPayloadOffset),
           entry.key == pinyin {
            decoded = Self.decodeWordListWithLogProb(entry.value, version: lexiconVersion)
        } else {
            decoded = []
        }
        exactLogProbCache.set(pinyin, value: decoded)
        return decoded
    }

    /// 兼容旧接口：精确查整串拼音（返回 1..9 档位）。
    func exactWords(forPinyin pinyin: String) -> [(bucket: Int, word: String)] {
        exactWordsWithLogProb(forPinyin: pinyin).map { (Self.logProbQ16ToBucket($0.logProbQ16), $0.word) }
    }

    /// 前缀查词（按 16 位对数概率降序）。
    func prefixWords(forPinyin prefix: String, limit: Int = 14) -> [(bucket: Int, word: String)] {
        guard let data = lexiconData, lexiconCount > 0, prefix.count >= 2 else { return [] }
        var idx = Self.lowerBound(for: prefix, data: data, count: lexiconCount, payloadOffset: lexiconPayloadOffset)
        var results: [(logProbQ16: Int, keyLen: Int, word: String)] = []
        var seen = Set<String>()
        var scanned = 0
        while idx < lexiconCount && scanned < 64 {
            guard let entry = Self.entryAt(idx, data: data, payloadOffset: lexiconPayloadOffset),
                  entry.key.hasPrefix(prefix)
            else { break }
            for item in Self.decodeWordListWithLogProb(entry.value, version: lexiconVersion).prefix(3) where !seen.contains(item.word) {
                seen.insert(item.word)
                results.append((item.logProbQ16, entry.key.count, item.word))
            }
            idx += 1
            scanned += 1
        }
        results.sort {
            if $0.logProbQ16 != $1.logProbQ16 { return $0.logProbQ16 > $1.logProbQ16 }
            return $0.keyLen < $1.keyLen
        }
        return results.prefix(limit).map { (Self.logProbQ16ToBucket($0.logProbQ16), $0.word) }
    }

    /// 选词后即时上下文联想（使用有界 LRU 缓存）。
    func nextWordPredictions(after word: String, limit: Int = 10) -> [String] {
        guard let data = bigramData, bigramCount > 0, !word.isEmpty else { return [] }
        if let hit = bigramCache.get(word) {
            return hit.count <= limit ? hit : Array(hit.prefix(limit))
        }

        var probes: [String] = [word]
        if word.count > 2 { probes.append(String(word.suffix(2))) }
        if word.count > 1 { probes.append(String(word.suffix(1))) }

        var out: [String] = []
        var seen = Set<String>()
        for probe in probes {
            let idx = Self.lowerBound(for: probe, data: data, count: bigramCount, payloadOffset: bigramPayloadOffset)
            if idx < bigramCount,
               let entry = Self.entryAt(idx, data: data, payloadOffset: bigramPayloadOffset),
               entry.key == probe {
                for cand in entry.value.split(separator: "|").map(String.init) where !cand.isEmpty && !seen.contains(cand) {
                    seen.insert(cand)
                    out.append(cand)
                    if out.count >= 12 { break }
                }
            }
            if out.count >= 12 { break }
        }

        bigramCache.set(word, value: out)
        return out.count <= limit ? out : Array(out.prefix(limit))
    }

    // MARK: - 模糊音展开（z/zh, c/ch, s/sh, n/l, an/ang, en/eng, in/ing）

    static func fuzzyVariants(of pinyin: String, maxVariants: Int = 6) -> [String] {
        guard pinyin.count >= 2, pinyin.count <= 20 else { return [] }
        let rules: [(String, String)] = [
            ("zh", "z"), ("z", "zh"),
            ("ch", "c"), ("c", "ch"),
            ("sh", "s"), ("s", "sh"),
            ("ang", "an"), ("an", "ang"),
            ("eng", "en"), ("en", "eng"),
            ("ing", "in"), ("in", "ing"),
            ("l", "n"), ("n", "l"),
        ]
        var variants: [String] = []
        var seen: Set<String> = [pinyin]
        for (src, dst) in rules {
            if let range = pinyin.range(of: src) {
                var copy = pinyin
                copy.replaceSubrange(range, with: dst)
                if !seen.contains(copy) {
                    seen.insert(copy)
                    variants.append(copy)
                    if variants.count >= maxVariants { break }
                }
            }
        }
        return variants
    }

    /// 原生 T9 九键 2..5 字整词 O(log N) 零拷贝查询（携带 16 位量化对数概率与精确音节边界）。
    func t9WordsWithLogProb(forDigits digits: String) -> [(logProbQ16: Int, word: String, syllables: [String])] {
        guard let data = t9Data, t9Count > 0, digits.count >= 4, digits.count <= 24 else { return [] }
        if let hit = t9LogProbCache.get(digits) {
            return hit
        }

        let idx = Self.lowerBound(for: digits, data: data, count: t9Count, payloadOffset: t9PayloadOffset)
        let decoded: [(logProbQ16: Int, word: String, syllables: [String])]
        if idx < t9Count,
           let entry = Self.entryAt(idx, data: data, payloadOffset: t9PayloadOffset),
           entry.key == digits {
            decoded = Self.decodeT9WordListWithLogProb(entry.value, version: t9Version)
        } else {
            decoded = []
        }

        t9LogProbCache.set(digits, value: decoded)
        return decoded
    }

    /// 兼容旧接口：原生 T9 九键查询（返回 1..9 档位）。
    func t9Words(forDigits digits: String) -> [(bucket: Int, word: String, syllables: [String])] {
        t9WordsWithLogProb(forDigits: digits).map { (Self.logProbQ16ToBucket($0.logProbQ16), $0.word, $0.syllables) }
    }

    // MARK: - GTLM v2 零拷贝 Word-ID 1/2/3-Gram 对数概率查询（内循环 0 堆分配）

    /// O(log V) UTF-8 字节二分查找词 ID（`2 ..< lmVocabCount`；未命中返回 `oovWordId`）。
    func wordId(for word: String) -> UInt32 {
        guard hasV2LanguageModel, let data = lmData, !word.isEmpty else { return Self.oovWordId }
        if let hit = wordIdCache.get(word) {
            return hit
        }
        let targetBytes = Array(word.utf8)
        let found: UInt32 = data.withUnsafeBytes { raw in
            var lo = 2
            var hi = lmVocabCount
            while lo < hi {
                let mid = (lo + hi) >> 1
                let sOff = Int(Self.readU32(raw, at: lmVocabOffsetsStart + mid * 4))
                let eOff = Int(Self.readU32(raw, at: lmVocabOffsetsStart + (mid + 1) * 4))
                let len = eOff - sOff
                let base = lmVocabStringsStart + sOff
                let minLen = min(len, targetBytes.count)
                var cmp = 0
                for i in 0..<minLen {
                    let a = raw[base + i]
                    let b = targetBytes[i]
                    if a != b {
                        cmp = a < b ? -1 : 1
                        break
                    }
                }
                if cmp == 0 {
                    if len == targetBytes.count { return UInt32(mid) }
                    cmp = len < targetBytes.count ? -1 : 1
                }
                if cmp < 0 {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            return Self.oovWordId
        }
        wordIdCache.set(word, value: found)
        return found
    }

    /// O(1) 读取词的 16 位量化一元对数概率（`log10(P1) * quantScale`）。
    func unigramLogProbQ16(wordId: UInt32) -> Int {
        guard hasV2LanguageModel, let data = lmData, wordId < UInt32(lmVocabCount) else { return -15000 }
        return data.withUnsafeBytes { raw in
            Int(Self.readI16(raw, at: lmUnigramStart + Int(wordId) * 4))
        }
    }

    /// O(1) 读取词的 16 位量化一元回退权重（`log10(alpha1) * quantScale`）。
    func unigramBackoffQ16(wordId: UInt32) -> Int {
        guard hasV2LanguageModel, let data = lmData, wordId < UInt32(lmVocabCount) else { return 0 }
        return data.withUnsafeBytes { raw in
            Int(Self.readI16(raw, at: lmUnigramStart + Int(wordId) * 4 + 2))
        }
    }

    /// 零分配 2-gram 查表 + ARPA 回退：返回 `(logProbQ16, bgIdx, bgBowQ16)`。
    func bigramStep(
        from w1: UInt32,
        to w2: UInt32,
        fallbackUniLogProb: Int
    ) -> (logProbQ16: Int, bgIdx: Int32, bgBowQ16: Int) {
        guard hasV2LanguageModel, let data = lmData else {
            return (fallbackUniLogProb, -1, 0)
        }
        return data.withUnsafeBytes { raw in
            bigramStepRaw(raw, from: w1, to: w2, fallbackUniLogProb: fallbackUniLogProb)
        }
    }

    /// 零分配 3-gram 查表 + ARPA 回退至 2-gram/1-gram：返回 `(logProbQ16, nextBgIdx, nextBgBowQ16)`。
    func trigramStep(
        prevBgIdx: Int32,
        prevBgBowQ16: Int,
        prevWordId: UInt32,
        nextWordId: UInt32,
        fallbackUniLogProb: Int
    ) -> (logProbQ16: Int, nextBgIdx: Int32, nextBgBowQ16: Int) {
        guard hasV2LanguageModel, let data = lmData else {
            return (fallbackUniLogProb, -1, 0)
        }
        return data.withUnsafeBytes { raw in
            let bi = bigramStepRaw(raw, from: prevWordId, to: nextWordId, fallbackUniLogProb: fallbackUniLogProb)
            if prevBgIdx >= 0 && nextWordId != Self.oovWordId && lmTrigramGroupCount > 0 {
                if let triLP = findTrigramRaw(raw, bgIdx: UInt32(prevBgIdx), w3: nextWordId) {
                    return (triLP, bi.bgIdx, bi.bgBowQ16)
                }
                return (prevBgBowQ16 + bi.logProbQ16, bi.bgIdx, bi.bgBowQ16)
            }
            return (bi.logProbQ16, bi.bgIdx, bi.bgBowQ16)
        }
    }

    /// 句尾 `</s>` 转移对数概率（仅在提取完整句最终排序时调用，绝不污染增量 DP 状态）。
    func eosLogProbQ16(prevBgIdx: Int32, prevBgBowQ16: Int, prevWordId: UInt32) -> Int {
        guard hasV2LanguageModel else { return 0 }
        let eosUni = unigramLogProbQ16(wordId: Self.eosWordId)
        return trigramStep(
            prevBgIdx: prevBgIdx,
            prevBgBowQ16: prevBgBowQ16,
            prevWordId: prevWordId,
            nextWordId: Self.eosWordId,
            fallbackUniLogProb: eosUni
        ).logProbQ16
    }

    // MARK: - 真人会不会这么说（算法和电脑端 `server/spoken_lm.py` 一致，用同一份模型文件）

    /// 平均每个字的 log10 概率：-1 左右是常说的话，低于 -2 就少有人这么说。没有语言模型返回 nil
    func spokenScore(_ text: String) -> Double? {
        guard hasV2LanguageModel else { return nil }
        var total = 0, chars = 0, clauses = 0
        // 只看汉字；标点、英文、数字当停顿
        for clause in text.unicodeScalars.split(whereSeparator: { !(0x4E00...0x9FFF).contains($0.value) }) {
            total += clauseLogProbQ16(clause.map { String($0) })
            chars += clause.count
            clauses += 1
        }
        return clauses == 0 ? 0 : Double(total) / Double(lmQuantScaleValue) / Double(chars + clauses)
    }

    /// 最顺的断词下，整个分句的概率
    private func clauseLogProbQ16(_ units: [String]) -> Int {
        struct State {
            let word: UInt32
            var score: Int
            var bgIdx: Int32
            var bgBowQ16: Int
        }
        let unknown = -12000
        var best = [[State]](repeating: [], count: units.count + 1)
        best[0] = [State(word: Self.bosWordId, score: 0, bgIdx: -1, bgBowQ16: 0)]
        for start in units.indices where !best[start].isEmpty {
            var word = ""
            for end in start..<min(units.count, start + 6) {
                word += units[end]
                let id = wordId(for: word)
                if id == Self.oovWordId && end > start { continue }
                for state in best[start] {
                    let step = trigramStep(
                        prevBgIdx: state.bgIdx, prevBgBowQ16: state.bgBowQ16, prevWordId: state.word, nextWordId: id, fallbackUniLogProb: unknown
                    )
                    let score = state.score + step.logProbQ16
                    let next = State(word: id, score: score, bgIdx: step.nextBgIdx, bgBowQ16: step.nextBgBowQ16)
                    if let old = best[end + 1].firstIndex(where: { $0.word == id }) {
                        if score > best[end + 1][old].score { best[end + 1][old] = next }
                    } else {
                        best[end + 1].append(next)
                    }
                }
            }
        }
        return best[units.count].map {
            $0.score + eosLogProbQ16(prevBgIdx: $0.bgIdx, prevBgBowQ16: $0.bgBowQ16, prevWordId: $0.word)
        }.max() ?? unknown
    }

    @inline(__always)
    private func bigramStepRaw(
        _ raw: UnsafeRawBufferPointer,
        from w1: UInt32,
        to w2: UInt32,
        fallbackUniLogProb: Int
    ) -> (logProbQ16: Int, bgIdx: Int32, bgBowQ16: Int) {
        let vLimit = UInt32(lmVocabCount)
        if w1 < vLimit && w2 < vLimit {
            let rowStart = Int(Self.readU32(raw, at: lmBigramRowPtrStart + Int(w1) * 4))
            let rowEnd = Int(Self.readU32(raw, at: lmBigramRowPtrStart + (Int(w1) + 1) * 4))
            var lo = rowStart
            var hi = rowEnd
            while lo < hi {
                let mid = (lo + hi) >> 1
                let entryOff = lmBigramsStart + mid * 8
                let curW2 = Self.readU32(raw, at: entryOff)
                if curW2 == w2 {
                    let lp = Int(Self.readI16(raw, at: entryOff + 4))
                    let bow = Int(Self.readI16(raw, at: entryOff + 6))
                    return (lp, Int32(mid), bow)
                } else if curW2 < w2 {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            // Backoff: bow1(w1) + logP1(w2)
            let bow1 = Int(Self.readI16(raw, at: lmUnigramStart + Int(w1) * 4 + 2))
            let uni2 = Int(Self.readI16(raw, at: lmUnigramStart + Int(w2) * 4))
            return (bow1 + uni2, -1, 0)
        }
        if w2 < vLimit {
            let uni2 = Int(Self.readI16(raw, at: lmUnigramStart + Int(w2) * 4))
            return (uni2, -1, 0)
        }
        let bow1 = (w1 < vLimit) ? Int(Self.readI16(raw, at: lmUnigramStart + Int(w1) * 4 + 2)) : 0
        return (bow1 + fallbackUniLogProb, -1, 0)
    }

    @inline(__always)
    private func findTrigramRaw(_ raw: UnsafeRawBufferPointer, bgIdx: UInt32, w3: UInt32) -> Int? {
        var lo = 0
        var hi = lmTrigramGroupCount
        while lo < hi {
            let mid = (lo + hi) >> 1
            let gOff = lmTrigramGroupStart + mid * 8
            let curBg = Self.readU32(raw, at: gOff)
            if curBg == bgIdx {
                let triStart = Int(Self.readU32(raw, at: gOff + 4))
                let triEnd = Int(Self.readU32(raw, at: gOff + 12))
                var tLo = triStart
                var tHi = triEnd
                while tLo < tHi {
                    let tMid = (tLo + tHi) >> 1
                    let tOff = lmTrigramsStart + tMid * 6
                    let curW3 = Self.readU32(raw, at: tOff)
                    if curW3 == w3 {
                        return Int(Self.readI16(raw, at: tOff + 4))
                    } else if curW3 < w3 {
                        tLo = tMid + 1
                    } else {
                        tHi = tMid
                    }
                }
                return nil
            } else if curBg < bgIdx {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return nil
    }

    /// 兼容旧接口：2-gram 统计语言模型转移分（0..94）。
    /// - GTLM v2：查真实 16 位量化 2-gram 条件对数概率并映射至 0..94；
    /// - GTLM v1：沿用旧表查询并使用有界 LRU 缓存。
    func lmTransitionScore(from previous: String, to next: String) -> Int {
        guard let data = lmData, !previous.isEmpty, !next.isEmpty else { return 0 }
        if lmVersion == 2 && lmVocabCount > 2 {
            var best = 0
            func scorePair(_ a: String, _ b: String, scale: Double) {
                let w1 = wordId(for: a)
                let w2 = wordId(for: b)
                guard w1 != Self.oovWordId, w2 != Self.oovWordId else { return }
                let step = bigramStep(from: w1, to: w2, fallbackUniLogProb: -15000)
                guard step.bgIdx >= 0 else { return }
                let log10P = Double(step.logProbQ16) / Double(lmQuantScaleValue)
                let mapped = Int(round((94.0 + 18.0 * log10P) * scale))
                if mapped > best { best = min(94, mapped) }
            }
            scorePair(previous, next, scale: 1.0)
            if next.count > 1, let firstCh = next.first {
                scorePair(previous, String(firstCh), scale: 0.72)
            }
            if previous.count > 1, let prevLast = previous.last {
                scorePair(String(prevLast), next, scale: 0.90)
                if let nextFirst = next.first {
                    scorePair(String(prevLast), String(nextFirst), scale: 0.68)
                }
            }
            return best
        }

        guard lmCount > 0 else { return 0 }
        var best = 0
        func row(for key: String) -> [String: Int] {
            if let hit = legacyLmRowCache.get(key) {
                return hit
            }
            let idx = Self.lowerBound(for: key, data: data, count: lmCount, payloadOffset: lmPayloadOffset)
            var parsed: [String: Int] = [:]
            if idx < lmCount,
               let entry = Self.entryAt(idx, data: data, payloadOffset: lmPayloadOffset),
               entry.key == key {
                for token in entry.value.split(separator: "|") {
                    let parts = token.split(separator: "~", maxSplits: 1)
                    if parts.count == 2, let sc = Int(parts[1]) {
                        parsed[String(parts[0])] = sc
                    }
                }
            }
            legacyLmRowCache.set(key, value: parsed)
            return parsed
        }

        let wordRow = row(for: previous)
        if let sc = wordRow[next] { best = max(best, sc) }
        if next.count > 1, let firstCh = next.first, let sc = wordRow[String(firstCh)] {
            best = max(best, Int(Double(sc) * 0.72))
        }
        if previous.count > 1, let prevLast = previous.last {
            let charRow = row(for: String(prevLast))
            if let sc = charRow[next] { best = max(best, Int(Double(sc) * 0.90)) }
            if let nextFirst = next.first, let sc = charRow[String(nextFirst)] {
                best = max(best, Int(Double(sc) * 0.68))
            }
        }
        return best
    }

    // MARK: - Payload 解码（兼容 v1 1..9 档与 v2 16 位对数概率）

    private static func decodeT9WordListWithLogProb(
        _ raw: String,
        version: Int
    ) -> [(logProbQ16: Int, word: String, syllables: [String])] {
        var out: [(logProbQ16: Int, word: String, syllables: [String])] = []
        for token in raw.split(separator: "|") {
            let parts = token.split(separator: "~")
            guard parts.count == 3, let num = Int(parts[2]) else { continue }
            let word = String(parts[0])
            let syls = parts[1].split(separator: "'").map(String.init)
            guard !word.isEmpty, syls.count == word.count else { continue }
            let lpQ16 = (version >= 2) ? (num - q16Offset) : bucketToLogProbQ16(num)
            out.append((lpQ16, word, syls))
        }
        return out
    }

    private static func decodeWordListWithLogProb(
        _ raw: String,
        version: Int
    ) -> [(logProbQ16: Int, word: String)] {
        var out: [(Int, String)] = []
        for token in raw.split(separator: "|") {
            if version >= 2 {
                // Trailing ASCII digits are unsigned q16 (0..30000)
                var digitStart = token.endIndex
                while digitStart > token.startIndex {
                    let prev = token.index(before: digitStart)
                    let ch = token[prev]
                    if ch >= "0" && ch <= "9" {
                        digitStart = prev
                    } else {
                        break
                    }
                }
                guard digitStart > token.startIndex, digitStart < token.endIndex,
                      let q16 = Int(token[digitStart..<token.endIndex]) else { continue }
                let word = String(token[token.startIndex..<digitStart])
                out.append((q16 - q16Offset, word))
            } else {
                guard token.count > 1, let last = token.last, let bucket = last.wholeNumberValue else { continue }
                out.append((bucketToLogProbQ16(bucket), String(token.dropLast())))
            }
        }
        return out
    }
}
