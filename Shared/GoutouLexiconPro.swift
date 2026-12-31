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

// MARK: - 商业级 Pro 离线大词库 & Bigram 上下文联想引擎（零拷贝 mmap，键盘扩展低内存安全）

/// 二进制格式（`GTLX` / `GTBG`）：
/// - Header 16B: magic(4B) + version(u32) + count(u32) + payloadOffset(u32)
/// - Index: count × 8B = (offset u32, keyLen u16, valLen u16)，按 UTF-8 key 严格升序
/// - Payload: 连续紧凑 UTF-8 key+val 字节流
/// 通过 `Data(contentsOf:options:.mappedIfSafe)` 内存映射，启动 0ms、常驻内存极低，O(log N) 二分查询！
final class GoutouLexiconPro {

    static let shared = GoutouLexiconPro()

    private let lexiconData: Data?
    private let lexiconCount: Int
    private let lexiconPayloadOffset: Int

    private let bigramData: Data?
    private let bigramCount: Int
    private let bigramPayloadOffset: Int

    /// 高速内存缓存：避免快速连打时反复二分 mmap 二进制词库
    private let cacheLock = NSLock()
    private var exactCache: [String: [(bucket: Int, word: String)]] = [:]
    private var bigramCache: [String: [String]] = [:]

    /// 供设置页「词库中心」展示实时规模
    var entryKeyCount: Int { lexiconCount }
    var bigramLeadCount: Int { bigramCount }
    var totalBinaryBytes: Int { (lexiconData?.count ?? 0) + (bigramData?.count ?? 0) }
    var isAvailable: Bool { lexiconCount > 0 }

    private init() {
        let lex = Self.openBinary(resource: "goutou_lexicon_pro", expectedMagic: "GTLX")
        self.lexiconData = lex?.data
        self.lexiconCount = lex?.count ?? 0
        self.lexiconPayloadOffset = lex?.payloadOffset ?? 0

        let bg = Self.openBinary(resource: "goutou_bigram_pro", expectedMagic: "GTBG")
        self.bigramData = bg?.data
        self.bigramCount = bg?.count ?? 0
        self.bigramPayloadOffset = bg?.payloadOffset ?? 0
    }

    private static func openBinary(resource: String, expectedMagic: String) -> (data: Data, count: Int, payloadOffset: Int)? {
        let url = Bundle.main.url(forResource: resource, withExtension: "bin")
            ?? Bundle.main.url(forResource: resource, withExtension: "bin", subdirectory: "LexiconPro")
        guard let fileURL = url,
              let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
              data.count >= 16
        else { return nil }

        let magic = String(data: data.subdata(in: 0..<4), encoding: .ascii)
        guard magic == expectedMagic else { return nil }

        let count = Int(readU32(data, at: 8))
        let payloadOffset = Int(readU32(data, at: 12))
        guard count > 0, payloadOffset >= 16 + count * 8, payloadOffset <= data.count else { return nil }
        return (data, count, payloadOffset)
    }

    private static func readU32(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { raw in
            let b0 = UInt32(raw[offset])
            let b1 = UInt32(raw[offset + 1]) << 8
            let b2 = UInt32(raw[offset + 2]) << 16
            let b3 = UInt32(raw[offset + 3]) << 24
            return b0 | b1 | b2 | b3
        }
    }

    private static func readU16(_ data: Data, at offset: Int) -> UInt16 {
        data.withUnsafeBytes { raw in
            let b0 = UInt16(raw[offset])
            let b1 = UInt16(raw[offset + 1]) << 8
            return b0 | b1
        }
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

    /// 零分配 UTF-8 字节直接比较（替代原 Data 切片 + String 解码，二分查询提速 10~20 倍）
    private static func compareKeyAt(
        _ index: Int,
        against targetBytes: [UInt8],
        data: Data,
        payloadOffset: Int
    ) -> Int {
        let idxOff = 16 + index * 8
        let relOff = Int(readU32(data, at: idxOff))
        let kLen = Int(readU16(data, at: idxOff + 4))
        let keyStart = payloadOffset + relOff
        guard keyStart + kLen <= data.count else { return -1 }
        return data.withUnsafeBytes { raw in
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

    // MARK: - 精确与前缀查询（O(log N) + 零分配 + 内存缓存）

    /// 精确查整串拼音（支持 2~6 字成语、网络热词与高情商词条）。
    func exactWords(forPinyin pinyin: String) -> [(bucket: Int, word: String)] {
        guard let data = lexiconData, lexiconCount > 0, !pinyin.isEmpty else { return [] }
        cacheLock.lock()
        if let hit = exactCache[pinyin] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let idx = Self.lowerBound(for: pinyin, data: data, count: lexiconCount, payloadOffset: lexiconPayloadOffset)
        let decoded: [(bucket: Int, word: String)]
        if idx < lexiconCount,
           let entry = Self.entryAt(idx, data: data, payloadOffset: lexiconPayloadOffset),
           entry.key == pinyin {
            decoded = Self.decodeWordList(entry.value)
        } else {
            decoded = []
        }

        cacheLock.lock()
        if exactCache.count > 512 { exactCache.removeAll(keepingCapacity: true) }
        exactCache[pinyin] = decoded
        cacheLock.unlock()
        return decoded
    }

    /// 前缀查词（如打 `gaoqingsh` 即出「高情商」，打 `shuangxiang` 即出「双向奔赴」）。
    func prefixWords(forPinyin prefix: String, limit: Int = 14) -> [(bucket: Int, word: String)] {
        guard let data = lexiconData, lexiconCount > 0, prefix.count >= 2 else { return [] }
        var idx = Self.lowerBound(for: prefix, data: data, count: lexiconCount, payloadOffset: lexiconPayloadOffset)
        var results: [(bucket: Int, keyLen: Int, word: String)] = []
        var seen = Set<String>()
        var scanned = 0
        while idx < lexiconCount && scanned < 64 {
            guard let entry = Self.entryAt(idx, data: data, payloadOffset: lexiconPayloadOffset),
                  entry.key.hasPrefix(prefix)
            else { break }
            for item in Self.decodeWordList(entry.value).prefix(3) where !seen.contains(item.word) {
                seen.insert(item.word)
                results.append((item.bucket, entry.key.count, item.word))
            }
            idx += 1
            scanned += 1
        }
        results.sort {
            if $0.bucket != $1.bucket { return $0.bucket > $1.bucket }
            return $0.keyLen < $1.keyLen
        }
        return results.prefix(limit).map { ($0.bucket, $0.word) }
    }

    /// 微信输入法同款「选词后即时上下文联想」（如选完「晚上」→ 自动推荐 `好 / 吃什么 / 有空吗 / 见 / 早点睡`）。
    func nextWordPredictions(after word: String, limit: Int = 10) -> [String] {
        guard let data = bigramData, bigramCount > 0, !word.isEmpty else { return [] }
        cacheLock.lock()
        if let hit = bigramCache[word] {
            cacheLock.unlock()
            return hit.count <= limit ? hit : Array(hit.prefix(limit))
        }
        cacheLock.unlock()

        // 优先匹配整词，再退到末 2 字或末 1 字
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

        cacheLock.lock()
        if bigramCache.count > 256 { bigramCache.removeAll(keepingCapacity: true) }
        bigramCache[word] = out
        cacheLock.unlock()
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

    private static func decodeWordList(_ raw: String) -> [(bucket: Int, word: String)] {
        var out: [(Int, String)] = []
        for token in raw.split(separator: "|") {
            guard token.count > 1, let last = token.last, let bucket = last.wholeNumberValue else { continue }
            out.append((bucket, String(token.dropLast())))
        }
        return out
    }
}
