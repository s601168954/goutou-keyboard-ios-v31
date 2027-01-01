import Foundation
#if canImport(Dispatch)
import Dispatch
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// Usage: typingbench <repoDir> <evalTsv> <mode>
// Modes: t9 | py | latT9 | latPY | selfcheck | learn
guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: typingbench <repoDir> <evalTsv> <t9|py|latT9|latPY|selfcheck>\n", stderr)
    exit(2)
}

let repo = URL(fileURLWithPath: CommandLine.arguments[1])
let evalPath = CommandLine.arguments[2]
let mode = CommandLine.arguments[3]

func currentRSSMB() -> Double {
    #if os(Linux)
    if let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) {
        for line in status.split(separator: "\n") where line.hasPrefix("VmRSS:") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, let kb = Double(parts[1]) {
                return kb / 1024.0
            }
        }
    }
    return 0
    #elseif canImport(Darwin)
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
    let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    if kerr == KERN_SUCCESS {
        return Double(info.resident_size) / (1024.0 * 1024.0)
    }
    return 0
    #else
    return 0
    #endif
}

func text(_ n: String) -> String {
    try! String(contentsOf: repo.appendingPathComponent("Keyboard/\(n).tsv"), encoding: .utf8)
}

let rssBefore = currentRSSMB()
let pro = GoutouLexiconPro.loadFromDirectory(repo.appendingPathComponent("Keyboard/Resources/LexiconPro"))
let t0 = Date()
/// 与真机一致的完整接线；自检的对照表也必须用它，否则比的是「接线差异」而不是「增量 vs 全量」。
func makeTable() -> GoutouPinyinTable {
    let t = GoutouPinyinTable()
    t.load(charsText: text("pinyin-chars"), wordsText: text("pinyin-words"))
    t.externalLexiconPro = pro
    t.externalExactLookup = { pro.exactWords(forPinyin: $0) }
    t.externalPrefixLookup = { pro.prefixWords(forPinyin: $0, limit: $1) }
    t.externalNextWordLookup = { pro.nextWordPredictions(after: $0, limit: $1) }
    t.externalT9Lookup = { pro.t9Words(forDigits: $0) }
    t.externalLMTransitionScore = { pro.lmTransitionScore(from: $0, to: $1) }
    return t
}
let table = makeTable()

// Optional env overrides for dev-set hyperparameter sweeps & grammar-rule ablation
let env = ProcessInfo.processInfo.environment
if let v = env["GOUTOU_LM_WP"].flatMap(Int.init) { table.lmDecodingParams.wordStepPenaltyQ16 = v }
if let v = env["GOUTOU_LM_EOS"].flatMap(Double.init) { table.lmDecodingParams.eosWeight = v }
if let v = env["GOUTOU_LM_SINGLE_PEN"].flatMap(Int.init) { table.lmDecodingParams.singleLetterMidPenaltyQ16 = v }
if let v = env["GOUTOU_LM_GRAMMAR"].flatMap(Int.init) { table.lmDecodingParams.grammarBonusScale = v }
if let v = env["GOUTOU_LM_BEAM_T9"].flatMap(Int.init) { table.lmDecodingParams.nineKeyBeamWidth = v }
if let v = env["GOUTOU_LM_BEAM_PY"].flatMap(Int.init) { table.lmDecodingParams.fullPinyinBeamWidth = v }

let prov = GoutouStatisticalIMEProvider(table: table)
print("load_ms \(Int(Date().timeIntervalSince(t0) * 1000))")
print(String(format: "rss_mb before=%.2f after_load=%.2f lm_v2=%d vocab=%d bi=%d tri=%d bin_mb=%.2f",
             rssBefore, currentRSSMB(), pro.hasV2LanguageModel ? 1 : 0,
             pro.lmVocabSize, pro.lmBigramTotal, pro.lmTrigramTotal,
             Double(pro.totalBinaryBytes) / (1024.0 * 1024.0)))

func runSelfCheck() {
    var checks = 0
    var fails = 0
    func assertCheck(_ cond: Bool, _ msg: String) {
        checks += 1
        if !cond {
            fails += 1
            print("FAIL: \(msg)")
        }
    }

    // 1. GTLM v2 & 16-bit log-prob sanity
    assertCheck(pro.hasV2LanguageModel, "GTLM v2 must be loaded")
    assertCheck(pro.lmVocabSize >= 50_000, "GTLM v2 vocab >= 50k (got \(pro.lmVocabSize))")
    assertCheck(pro.lmBigramTotal >= 500_000, "GTLM v2 bigrams >= 500k (got \(pro.lmBigramTotal))")
    assertCheck(pro.lmTrigramTotal >= 400_000, "GTLM v2 trigrams >= 400k (got \(pro.lmTrigramTotal))")
    assertCheck(pro.entryKeyCount > 150_000, "GTLX keys > 150k (got \(pro.entryKeyCount))")
    assertCheck(pro.t9KeyCount > 100_000, "GTD9 keys > 100k (got \(pro.t9KeyCount))")
    assertCheck(pro.lmLeadCount > 20_000, "GTLM leads > 20k (got \(pro.lmLeadCount))")

    // 2. 26-key lv/nv/lve/nve truncation bug fix
    let lvSent = prov.decodeFullPinyin(rawPinyin: "wokaolvyixiazaigaosuni", precedingContext: "", limit: 12)
    assertCheck(lvSent.candidates.first == "我考虑一下再告诉你", "26-key lv sentence (got \(lvSent.candidates.prefix(3)))")
    assertCheck(lvSent.pinyinDisplay.contains("lv"), "lv preserved in display (got \(lvSent.pinyinDisplay))")
    let nvWord = prov.decodeFullPinyin(rawPinyin: "nvpengyou", precedingContext: "", limit: 8)
    assertCheck(nvWord.candidates.first == "女朋友", "26-key nv word (got \(nvWord.candidates.prefix(3)))")
    let lvWord = prov.decodeFullPinyin(rawPinyin: "lvyou", precedingContext: "", limit: 8)
    assertCheck(lvWord.candidates.first == "旅游", "26-key lvyou (got \(lvWord.candidates.prefix(3)))")
    let lveWord = prov.decodeFullPinyin(rawPinyin: "lvewei", precedingContext: "", limit: 8)
    assertCheck(lveWord.candidates.prefix(3).contains("略微"), "26-key lvewei (got \(lveWord.candidates.prefix(3)))")

    // 3. Preceding context read-once invariant
    var ctxReads = 0
    table.externalPrecedingContextProvider = {
        ctxReads += 1
        return "今天"
    }
    ctxReads = 0
    _ = table.weTypeNineKeyState(digits: "92674264", lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
    assertCheck(ctxReads == 1, "T9 precedingContext must be read once (got \(ctxReads))")
    ctxReads = 0
    _ = table.weTypeFullPinyinState(rawPinyin: "wanshang", limit: 12)
    assertCheck(ctxReads == 1, "PY precedingContext must be read once (got \(ctxReads))")
    table.externalPrecedingContextProvider = nil

    // 4. Bounded LRU eviction (evicts oldest, never wipes whole cache)
    let lru = GoutouBoundedLRUCache<Int, String>(capacity: 3)
    lru.set(1, value: "a"); lru.set(2, value: "b"); lru.set(3, value: "c")
    _ = lru.get(1) // touch 1 -> 2 becomes oldest
    lru.set(4, value: "d")
    assertCheck(lru.count == 3, "LRU count remains at capacity 3 (got \(lru.count))")
    assertCheck(lru.get(2) == nil, "LRU evicted oldest key 2")
    assertCheck(lru.get(1) == "a" && lru.get(3) == "c" && lru.get(4) == "d", "LRU kept recent keys")

    // 5. Incremental DP exact parity (append, backspace rollback, mid-edit, lock, boundary)
    let t9Cases = [
        "969426478244326", "546842692674264968566462", "6494482643743663",
        "9869266347484426", "742694546462442653", "983966498374867468",
    ]
    var parityOps = 0
    var parityMismatches = 0
    func noteMismatch(_ label: String, _ inc: [String], _ ref: [String]) {
        parityMismatches += 1
        if parityMismatches <= 6 {
            print("FAIL: parity \(label): inc=\(inc.prefix(4)) ref=\(ref.prefix(4))")
        }
    }
    // Full comprehensive parity test using one refTable (fast!)
    let refTable = makeTable()
    refTable.lmDecodingParams = table.lmDecodingParams

    for seq in t9Cases {
        let chars = Array(seq)
        table.clearIncrementalDecodeCache()
        // Forward append
        for i in 1...chars.count {
            let sub = String(chars[0..<i])
            let inc = table.weTypeNineKeyState(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
            refTable.clearIncrementalDecodeCache()
            let ref = refTable.weTypeNineKeyState(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
            parityOps += 1
            if inc.candidates != ref.candidates || inc.pinyinDisplay != ref.pinyinDisplay || inc.bestSegments != ref.bestSegments {
                noteMismatch(sub, inc.candidates, ref.candidates)
            }
        }
        // Backspace rollback
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let sub = String(chars[0..<i])
            let inc = table.weTypeNineKeyState(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
            refTable.clearIncrementalDecodeCache()
            let ref = refTable.weTypeNineKeyState(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
            parityOps += 1
            if inc.candidates != ref.candidates || inc.pinyinDisplay != ref.pinyinDisplay || inc.bestSegments != ref.bestSegments {
                noteMismatch(sub, inc.candidates, ref.candidates)
            }
        }
        // Divergent edit after rollback
        let mid = max(2, chars.count / 2)
        let alt = String(chars[0..<mid]) + "426"
        let incAlt = table.weTypeNineKeyState(digits: alt, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
        refTable.clearIncrementalDecodeCache()
        let refAlt = refTable.weTypeNineKeyState(digits: alt, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
        parityOps += 1
        if incAlt.candidates != refAlt.candidates || incAlt.pinyinDisplay != refAlt.pinyinDisplay {
            noteMismatch("T9 alt \(alt)", incAlt.candidates, refAlt.candidates)
        }
    }

    let pyCases = [
        "woxiangquchifan", "wokaolvyixiazaigaosuni", "jintianwanshangyoukongma",
        "nixihuanheshenme", "zuowanmeishuihao", "xi'anzhenhaowan",
    ]
    for seq in pyCases {
        let chars = Array(seq)
        table.clearIncrementalDecodeCache()
        for i in 1...chars.count {
            let sub = String(chars[0..<i])
            let inc = table.weTypeFullPinyinState(rawPinyin: sub, limit: 12)
            refTable.clearIncrementalDecodeCache()
            let ref = refTable.weTypeFullPinyinState(rawPinyin: sub, limit: 12)
            parityOps += 1
            if inc.candidates != ref.candidates || inc.pinyinDisplay != ref.pinyinDisplay || inc.bestSegments != ref.bestSegments {
                noteMismatch(sub, inc.candidates, ref.candidates)
            }
        }
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let sub = String(chars[0..<i])
            let inc = table.weTypeFullPinyinState(rawPinyin: sub, limit: 12)
            refTable.clearIncrementalDecodeCache()
            let ref = refTable.weTypeFullPinyinState(rawPinyin: sub, limit: 12)
            parityOps += 1
            if inc.candidates != ref.candidates || inc.pinyinDisplay != ref.pinyinDisplay || inc.bestSegments != ref.bestSegments {
                noteMismatch(sub, inc.candidates, ref.candidates)
            }
        }
    }
    assertCheck(parityMismatches == 0 && parityOps > 250, "Incremental DP parity 100% exact across \(parityOps) ops (mismatches=\(parityMismatches))")

    // 6. Nine-key neighbor typo correction (6.5): appears on typo, NEVER rank 1!
    let t9Good = table.weTypeNineKeyState(digits: "64426", lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
    assertCheck(t9Good.candidateItems.first?.text == "你好" && t9Good.candidateItems.first?.source != .typoCorrection, "Good T9 input has no typo at #1")
    // 64429 = 64426 (nihao) with last key 6 mispressed as neighbor 9
    let t9Typo = table.weTypeNineKeyState(digits: "64429", lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12)
    assertCheck(t9Typo.candidateItems.first?.source != .typoCorrection, "T9 typo correction MUST NEVER be rank 1 (got \(t9Typo.candidateItems.prefix(3).map { "\($0.text):\($0.source)" }))")
    assertCheck(t9Typo.candidateItems.dropFirst().contains { $0.text == "你好" && $0.source == .typoCorrection }, "T9 neighbor typo 64429 should offer 你好 after rank 1 (got \(t9Typo.candidateItems.prefix(5).map(\.text)))")

    // 7. Thread safety stress test (8 concurrent threads × 50 decodes)
    let expectedA = prov.decodeNineKey(digits: "546842692674264", lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 10).candidates
    let expectedB = prov.decodeFullPinyin(rawPinyin: "wokaolvyixiazaigaosuni", precedingContext: "", limit: 10).candidates
    let lock = NSLock()
    var threadErrors = 0
    DispatchQueue.concurrentPerform(iterations: 8) { tid in
        for k in 0..<40 {
            if (tid + k) % 2 == 0 {
                let got = prov.decodeNineKey(digits: "546842692674264", lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 10).candidates
                if got != expectedA { lock.lock(); threadErrors += 1; lock.unlock() }
            } else {
                let got = prov.decodeFullPinyin(rawPinyin: "wokaolvyixiazaigaosuni", precedingContext: "", limit: 10).candidates
                if got != expectedB { lock.lock(); threadErrors += 1; lock.unlock() }
            }
        }
    }
    assertCheck(threadErrors == 0, "Concurrent multi-thread decode 100% deterministic (errors=\(threadErrors))")

    // 8. 个人词库参与整句解码
    var clock: TimeInterval = 1_800_000_000
    func freshStore() -> GoutouUserFrequencyStore {
        let suite = "goutou.bench.\(UUID().uuidString)"
        return GoutouUserFrequencyStore(defaults: UserDefaults(suiteName: suite)!, now: { clock })
    }
    func t9First(_ digits: String) -> [String] {
        table.weTypeNineKeyState(digits: digits, lockedSyllables: [], lockedPrefix: nil, boundaries: [], limit: 12).candidates
    }
    // wo gen lin zhi xia chi fan
    let nameSent = "我跟林知夏吃饭"
    var store = freshStore()
    table.externalUserLexicon = { store.lexicon }
    table.externalUserBoostLookup = { store.boostCandidates(forPinyin: $0, candidates: $1) }
    let nameKey = "96436546944942244326"
    assertCheck(t9First(nameKey).first != nameSent, "name sentence must not be solvable before learning")
    store.recordComposedWord("林知夏", syllables: ["lin", "zhi", "xia"])
    assertCheck(t9First(nameKey).first != nameSent, "a composed word seen once must not take effect")
    store.recordComposedWord("林知夏", syllables: ["lin", "zhi", "xia"])
    store.recordComposedWord("林知夏", syllables: ["lin", "zhi", "xia"])
    assertCheck(t9First(nameKey).first == nameSent, "learned name must appear inside a whole sentence (got \(t9First(nameKey).prefix(3)))")
    // wo pei lin zhi xia qu yi yuan / jiao lin zhi xia yi qi lai
    for (key, want) in [("967345469449427894" + "9826", "我陪林知夏去医院"), ("5426546944942" + "94" + "74" + "524", "叫林知夏一起来")] {
        assertCheck(t9First(key).prefix(3).contains(want), "learned name must fit other sentences (got \(t9First(key).prefix(3)))")
    }
    assertCheck(prov.decodeFullPinyin(rawPinyin: "wogenlinzhixiachifan", precedingContext: "", limit: 12).candidates.first == nameSent, "26-key must use the same learned name")
    store.block("林知夏")
    assertCheck(!t9First(nameKey).contains(nameSent), "blocked word must disappear")

    // 误选一次不改变首选；选完马上删掉等于没选
    store = freshStore()
    let wordKeys = ["94269", "546842", "94664", "74436", "59464", "43542"]
    for key in wordKeys {
        let before = t9First(key)
        guard before.count >= 2, let wrong = before.dropFirst().first(where: { $0.count == before[0].count }) else { continue }
        store.recordCommit(pinyin: "", word: wrong, extraKey: "d:\(key)", passedOver: before[0])
        assertCheck(t9First(key).first == before[0], "one wrong pick must not change rank 1 for \(key) (got \(t9First(key).prefix(3)))")
        for _ in wrong { store.noteBackspace() }
        store.recordCommit(pinyin: "", word: wrong, extraKey: "d:\(key)", passedOver: before[0])
        assertCheck(t9First(key).first == before[0], "a pick that was deleted must not count for \(key)")
        store.recordCommit(pinyin: "", word: wrong, extraKey: "d:\(key)", passedOver: before[0])
        store.recordCommit(pinyin: "", word: wrong, extraKey: "d:\(key)", passedOver: before[0])
        assertCheck(t9First(key).first == wrong, "three deliberate picks must win for \(key) (got \(t9First(key).prefix(3)))")
    }

    // 切换输入框后，上一个聊天的词和内容不再影响
    store = freshStore()
    let plain = t9First(nameKey)
    store.setConversationContext("林知夏说周末去爬山")
    store.recordCommit(pinyin: "", word: "爬山")
    store.resetContext()
    assertCheck(store.currentPreviousWord.isEmpty && t9First(nameKey) == plain, "context must be cleared on field switch")

    // 联系人名字、落盘再读
    let suite = "goutou.bench.persist.\(UUID().uuidString)"
    let shared = UserDefaults(suiteName: suite)!
    store = GoutouUserFrequencyStore(defaults: shared, now: { clock })
    store.setContactNames(["沈见微"], readings: { table.readings(of: $0) })
    let weiKey = "74365426934" // shen jian wei
    assertCheck(t9First(weiKey).contains("沈见微"), "contact name must be offered (readings=\(table.readings(of: "沈见微")), got \(t9First(weiKey).prefix(4)))")
    for _ in 0..<3 { store.recordCommit(pinyin: "linzhixia", word: "林知夏", syllables: ["lin", "zhi", "xia"]) }
    store.flush()
    store = GoutouUserFrequencyStore(defaults: shared, now: { clock })
    assertCheck(t9First(nameKey).first == nameSent, "learned words must survive a restart")
    clock += 86400 * 60
    shared.removePersistentDomain(forName: suite)
    table.externalUserLexicon = nil
    table.externalUserBoostLookup = nil

    print(String(format: "selfcheck passed=%d/%d rss_after=%.2f MB", checks - fails, checks, currentRSSMB()))
    if fails > 0 { exit(1) }
}

if mode == "selfcheck" {
    runSelfCheck()
    exit(0)
}

let rawEval = try String(contentsOfFile: evalPath, encoding: .utf8)
let rows: [[String]] = rawEval
    .replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\r", with: "\n")
    .split(separator: "\n", omittingEmptySubsequences: true)
    .compactMap { line -> [String]? in
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        let cols = trimmed.split(separator: "\t", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard cols.count >= 3, !cols[0].isEmpty, !cols[1].isEmpty, !cols[2].isEmpty else { return nil }
        return cols
    }

guard !rows.isEmpty else {
    fputs("Error: eval TSV has 0 valid rows: \(evalPath)\n", stderr)
    exit(2)
}

func pct(_ a: [Double], _ p: Double) -> Double {
    let s = a.sorted()
    guard !s.isEmpty else { return 0 }
    return s[min(s.count - 1, Int(Double(s.count) * p))]
}

func formatPct(_ hit: Int, _ total: Int) -> String {
    guard total > 0 else { return "0.0%" }
    return String(format: "%.1f%%", Double(hit) * 100.0 / Double(total))
}

func run(_ name: String, _ f: (String, String, [String]) -> [String]) {
    var t1 = 0, t3 = 0, cOK = 0, cAll = 0
    var misses: [String] = []
    var byLen: [String: (Int, Int)] = [:]
    for r in rows {
        let c = f(
            r[1].replacingOccurrences(of: " ", with: ""),
            r[2],
            r[1].split(separator: " ").map(String.init)
        )
        let first = c.first ?? ""
        let ok = first == r[0]
        if ok { t1 += 1 } else { misses.append("\(r[0]) -> \(first)") }
        if c.prefix(3).contains(r[0]) { t3 += 1 }
        cAll += r[0].count
        cOK += zip(first, r[0]).filter { $0 == $1 }.count
        let k = r[0].count <= 4 ? "<=4" : (r[0].count <= 7 ? "5-7" : ">=8")
        var b = byLen[k] ?? (0, 0)
        b.1 += 1
        if ok { b.0 += 1 }
        byLen[k] = b
    }
    let orderedLens = ["<=4", "5-7", ">=8"].map { key -> String in
        let b = byLen[key] ?? (0, 0)
        return "\(key)=\(b.0)/\(b.1)(\(formatPct(b.0, b.1)))"
    }.joined(separator: " ")
    print("\(name) top1 \(t1)/\(rows.count) (\(formatPct(t1, rows.count))) top3 \(t3)/\(rows.count) (\(formatPct(t3, rows.count))) charAcc \(formatPct(cOK, cAll)) (\(cOK)/\(cAll)) byLen \(orderedLens)")
    print(String(format: "rss_mb after_%@=%.2f", name, currentRSSMB()))
    for m in misses {
        print("   miss \(name) \(m)")
    }
}

switch mode {
case "t9":
    run("T9") { _, d, _ in
        prov.decodeNineKey(digits: d, lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 12).candidates
    }
case "py":
    run("PY") { p, _, _ in
        prov.decodeFullPinyin(rawPinyin: p, precedingContext: "", limit: 12).candidates
    }
case "latT9", "latPY":
    let nm = mode == "latT9" ? "T9" : "PY"
    let idx = mode == "latT9" ? 2 : 1
    var all: [Double] = []
    var long: [Double] = []
    for r in rows.enumerated().filter({ $0.offset % 4 == 0 }).map(\.element) {
        let s = Array(r[idx].replacingOccurrences(of: " ", with: ""))
        guard !s.isEmpty else { continue }
        table.clearIncrementalDecodeCache()
        for i in 1...s.count {
            let sub = String(s[0..<i])
            let t = Date()
            if idx == 2 {
                _ = prov.decodeNineKey(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 24)
            } else {
                _ = prov.decodeFullPinyin(rawPinyin: sub, precedingContext: "", limit: 24)
            }
            let ms = Date().timeIntervalSince(t) * 1000.0
            all.append(ms)
            if i >= 15 { long.append(ms) }
        }
    }
    print(String(
        format: "lat %@ keys=%d p50 %.2f ms p95 %.2f ms max %.2f ms | >=15keys(%d) p50 %.2f ms p95 %.2f ms",
        nm, all.count, pct(all, 0.5), pct(all, 0.95), all.max() ?? 0,
        long.count, pct(long, 0.5), pct(long, 0.95)
    ))
    print(String(format: "rss_mb after_lat%@=%.2f", nm, currentRSSMB()))
case "learn":
    // 虚构用户连续打 200 句：数按键（数字键 + 选词点击 + 每翻 6 个候选多划一下），学习开/关各跑一遍
    func simulate(learning: Bool) -> [Int] {
        let suite = "goutou.bench.learn.\(UUID().uuidString)"
        let store = GoutouUserFrequencyStore(defaults: UserDefaults(suiteName: suite)!)
        table.externalUserLexicon = nil
        table.externalUserBoostLookup = nil
        if learning {
            table.externalUserLexicon = { store.lexicon }
            table.externalUserBoostLookup = { store.boostCandidates(forPinyin: $0, candidates: $1) }
        }
        table.clearIncrementalDecodeCache()
        return rows.map { (r: [String]) -> Int in
            var syls = r[1].split(separator: " ").map(String.init)
            var rest = r[0]
            let engine = NineKeyInputEngine(table: table)
            for d in r[2] { engine.appendDigit(d) }
            var presses = r[2].count
            var run: [(String, [String])] = []
            while !rest.isEmpty {
                let items = engine.weTypeState(limit: 120).candidateItems
                var best: (idx: Int, item: GoutouCandidateItem)?
                for (idx, item) in items.enumerated() where rest.hasPrefix(item.text) {
                    let need = syls.prefix(item.text.count).reduce(0) { $0 + $1.count }
                    guard item.consumedInputCount == need || (item.consumesAllInput && item.text == rest) else { continue }
                    if best == nil || item.text.count > best!.item.text.count { best = (idx, item) }
                }
                guard let pick = best else { presses += 2 * rest.count; engine.clear(); run = []; break }
                presses += 1 + pick.idx / 6
                let used = Array(syls.prefix(pick.item.text.count))
                let consumed = engine.commitCandidateItem(pick.item)
                if consumed.shouldLearn {
                    let top = items[0]
                    store.recordCommit(
                        pinyin: consumed.pinyinKey, word: pick.item.text, extraKey: consumed.digitKey, syllables: used,
                        passedOver: pick.idx > 0 && top.text.count == pick.item.text.count ? top.text : nil
                    )
                }
                run.append((pick.item.text, used))
                syls.removeFirst(min(syls.count, pick.item.text.count))
                rest.removeFirst(pick.item.text.count)
            }
            if run.count >= 2 { store.recordComposedWord(run.map { $0.0 }.joined(), syllables: run.flatMap { $0.1 }) }
            return presses
        }
    }
    let on = simulate(learning: true), off = simulate(learning: false)
    let half = rows.count / 2
    func mean(_ a: ArraySlice<Int>) -> Double { Double(a.reduce(0, +)) / Double(max(1, a.count)) }
    let onFirst: Double = mean(on[..<half]), onLater: Double = mean(on[half...])
    let offFirst: Double = mean(off[..<half]), offLater: Double = mean(off[half...])
    let selfGain: Double = (onLater / onFirst - 1) * 100
    let vsOff: Double = (onLater / offLater - 1) * 100
    print(String(format: "learn first100 %.2f later100 %.2f (%.1f%%) | no-learning first100 %.2f later100 %.2f | later100 on-vs-off %.1f%%",
                 onFirst, onLater, selfGain, offFirst, offLater, vsOff))
default:
    fputs("Unknown mode: \(mode) (expected t9|py|latT9|latPY|selfcheck|learn)\n", stderr)
    exit(2)
}
