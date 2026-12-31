import Foundation

/// 个人打字习惯自学习引擎（v4.0.8）：
/// 1. 记录每个拼音/前缀下用户实际点选的字词频次与最近使用时间（LRU + 词频加权）；
/// 2. 记录全局常用字词与个人上下文 Bigram（上一个词 → 下一个词）；
/// 3. 实时把用户最常打、最常选的字词自动置顶到候选栏第 1、第 2 位！
/// 纯 Foundation 零外部依赖，内存占用极小，100% 本地持久化。
final class GoutouUserFrequencyStore {

    static let shared = GoutouUserFrequencyStore()

    private struct UsageRecord: Codable {
        var count: Int
        var lastUsed: TimeInterval
    }

    private struct Snapshot: Codable {
        var byPinyin: [String: [String: UsageRecord]]
        var globalWord: [String: UsageRecord]
        var bigram: [String: [String: Int]]
    }

    private let storageKey = "goutou.user.freq.v408"
    private let defaults: UserDefaults

    private var byPinyin: [String: [String: UsageRecord]] = [:]
    private var globalWord: [String: UsageRecord] = [:]
    private var bigram: [String: [String: Int]] = [:]
    private var lastCommittedWord: String = ""
    private var dirtyWrites = 0
    private let saveQueue = DispatchQueue(label: "goutou.userfreq.save", qos: .utility)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    var currentPreviousWord: String { lastCommittedWord }

    /// 归一化个人习惯键（支持普通拼音 `xiang` 与九宫格数字键 `d:5426`）。
    private func normalizeHabitKey(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("d:") {
            let digits = lower.dropFirst(2).filter { $0 >= "2" && $0 <= "9" }
            return digits.isEmpty ? "" : "d:\(digits)"
        }
        return lower.filter { $0 >= "a" && $0 <= "z" }
    }

    /// 用户每选一次候选词/字时调用，实时学习个人用字习惯（点选 1 次即生效，越打越懂你）。
    func recordCommit(pinyin: String, word: String, extraKey: String? = nil) {
        let cleanWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanWord.isEmpty, cleanWord.count <= 16 else { return }
        let now = Date().timeIntervalSince1970

        // 1. 精确拼音 / 九宫格数字键 → 字词频次
        for rawKey in [pinyin, extraKey ?? ""] {
            let cleanPy = normalizeHabitKey(rawKey)
            guard !cleanPy.isEmpty else { continue }
            var map = byPinyin[cleanPy] ?? [:]
            var rec = map[cleanWord] ?? UsageRecord(count: 0, lastUsed: now)
            rec.count = min(rec.count + 1, 9999)
            rec.lastUsed = now
            map[cleanWord] = rec
            byPinyin[cleanPy] = map
        }

        // 2. 全局字词频次（含单字拆解，确保常打单字在单音节和连打中都自动靠前）
        var gRec = globalWord[cleanWord] ?? UsageRecord(count: 0, lastUsed: now)
        gRec.count = min(gRec.count + 1, 9999)
        gRec.lastUsed = now
        globalWord[cleanWord] = gRec

        if cleanWord.count >= 2 && cleanWord.count <= 4 {
            for ch in cleanWord {
                let s = String(ch)
                var cRec = globalWord[s] ?? UsageRecord(count: 0, lastUsed: now)
                cRec.count = min(cRec.count + 1, 9999)
                cRec.lastUsed = now
                globalWord[s] = cRec
            }
        }

        // 3. 个人上下文 Bigram（上次选的词 → 这次选的词）
        if !lastCommittedWord.isEmpty && lastCommittedWord.count <= 6 {
            var bMap = bigram[lastCommittedWord] ?? [:]
            bMap[cleanWord] = min((bMap[cleanWord] ?? 0) + 1, 999)
            bigram[lastCommittedWord] = bMap
        }
        lastCommittedWord = cleanWord

        dirtyWrites += 1
        if dirtyWrites >= 6 {
            dirtyWrites = 0
            pruneIfNeeded()
            saveAsync()
        }
    }

    /// 每次发完一句完整消息时也记录其中的高频短字习惯。
    func recordSentText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 40 else { return }
        let now = Date().timeIntervalSince1970
        for ch in trimmed {
            if let scalar = ch.unicodeScalars.first, scalar.value >= 0x4E00 && scalar.value <= 0x9FFF {
                let s = String(ch)
                var rec = globalWord[s] ?? UsageRecord(count: 0, lastUsed: now)
                rec.count = min(rec.count + 1, 9999)
                rec.lastUsed = now
                globalWord[s] = rec
            }
        }
        pruneIfNeeded()
        saveAsync()
    }

    /// 根据个人打字习惯重排候选列表：把该拼音/九键/语境下最常打、最近选过的 Top 2 字词稳定置顶到第 1、第 2 位！
    func boostCandidates(forPinyin rawPinyin: String, candidates: [String]) -> [String] {
        guard !candidates.isEmpty else { return candidates }
        let cleanPy = normalizeHabitKey(rawPinyin)
        let now = Date().timeIntervalSince1970
        let pyRecords = cleanPy.isEmpty ? nil : byPinyin[cleanPy]
        let bgRecords = lastCommittedWord.isEmpty ? nil : bigram[lastCommittedWord]

        // 收集候选池（现有候选 + 用户该拼音下高频自学习词：仅引入与候选首词长度相容或精确匹配的自学词，绝不拿单字反杀整句！）
        let leadWordLength = candidates.first?.count ?? 1
        var pool = candidates
        if let pyRecords {
            let learnedExtras = pyRecords
                .filter { rec in
                    guard rec.value.count >= 1 else { return false }
                    // 多字输入时，绝不把更短的单字/残词插队到更长整句前面
                    if leadWordLength >= 2 && rec.key.count < leadWordLength { return false }
                    return true
                }
                .sorted { score($0.value, now: now) > score($1.value, now: now) }
                .prefix(2)
                .map(\.key)
            for word in learnedExtras where !pool.contains(word) {
                pool.insert(word, at: 0)
            }
        }

        // 计算每个候选词的「个人习惯分」（v5.0.9 严格长度分层保护：短字/2字残词绝不劫持 3+ 字完整长句！）
        var scored: [(idx: Int, word: String, habitScore: Double)] = []
        for (idx, word) in pool.enumerated() {
            let isShorterHijack = (leadWordLength >= 2 && word.count < leadWordLength)
            var s: Double = 0
            if let rec = pyRecords?[word], !isShorterHijack {
                s += score(rec, now: now) * 3.2
            }
            if let bgCount = bgRecords?[word], bgCount > 0, !isShorterHijack {
                s += Double(min(bgCount, 20)) * 28.0
            }
            if let gRec = globalWord[word], gRec.count >= 2 {
                // 全局字词频次：仅在长度 >= 主候选长度（或本身就是单字输入）时才参与提权，杜绝打久了「我/的/你/我想」反杀「我想去/你的」
                if word.count >= leadWordLength {
                    let globalWeight: Double = (word.count == 1) ? 1.0 : 1.35
                    s += score(gRec, now: now) * globalWeight
                }
            }
            if s > 0 {
                scored.append((idx, word, s))
            }
        }

        guard !scored.isEmpty else { return pool }

        // 只把得分最高的前 2 个同阶习惯词稳定置顶到候选第 1、第 2 位，其余保持词库原有精准排序
        scored.sort {
            if abs($0.habitScore - $1.habitScore) > 0.01 { return $0.habitScore > $1.habitScore }
            return $0.idx < $1.idx
        }
        let promoted = Array(scored.prefix(2).map(\.word))
        let promotedSet = Set(promoted)
        var result = promoted
        for word in pool where !promotedSet.contains(word) {
            result.append(word)
        }
        return result
    }

    private func score(_ rec: UsageRecord, now: TimeInterval) -> Double {
        let ageHours = max(0, (now - rec.lastUsed) / 3600.0)
        // 最近 24 小时内的习惯获得额外时效加权，同时长期高频永远保持优势
        let recencyBoost = 45.0 / (1.0 + ageHours / 18.0)
        return Double(min(rec.count, 80)) * 24.0 + recencyBoost
    }

    private func pruneIfNeeded() {
        if byPinyin.count > 600 {
            let sortedKeys = byPinyin.keys.sorted { k1, k2 in
                let t1 = byPinyin[k1]?.values.map(\.lastUsed).max() ?? 0
                let t2 = byPinyin[k2]?.values.map(\.lastUsed).max() ?? 0
                return t1 > t2
            }
            let keep = Set(sortedKeys.prefix(480))
            byPinyin = byPinyin.filter { keep.contains($0.key) }
        }
        if globalWord.count > 900 {
            let keep = Set(globalWord.sorted { $0.value.count > $1.value.count }.prefix(700).map(\.key))
            globalWord = globalWord.filter { keep.contains($0.key) }
        }
        if bigram.count > 300 {
            let keep = Set(Array(bigram.keys.prefix(240)))
            bigram = bigram.filter { keep.contains($0.key) }
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        byPinyin = snap.byPinyin
        globalWord = snap.globalWord
        bigram = snap.bigram
    }

    /// 后台串行队列异步落盘，彻底避免快速打字时在主线程同步 JSON 编码卡顿
    private func saveAsync() {
        let snap = Snapshot(byPinyin: byPinyin, globalWord: globalWord, bigram: bigram)
        let key = storageKey
        let targetDefaults = defaults
        saveQueue.async {
            if let data = try? JSONEncoder().encode(snap) {
                targetDefaults.set(data, forKey: key)
            }
        }
    }
}
