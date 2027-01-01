import Foundation

/// 个人打字习惯自学习引擎：
/// 1. 记录每个拼音下你实际点选的字词；选 1 次只轻推，2～3 次才稳居前排，误选一次不顶掉首选；
/// 2. 你的词（含自动合成的新词、联系人名字、对方刚说过的词）通过 `lexicon` 参与整句解码；
/// 3. 选完马上删掉 = 降权；长按「不再出现」= 拉黑。
/// 纯 Foundation 零外部依赖，内存占用极小，100% 本地持久化。
final class GoutouUserFrequencyStore {

    static let shared = GoutouUserFrequencyStore()

    private struct UsageRecord: Codable {
        var count: Int
        var lastUsed: TimeInterval
    }

    private struct WordRecord: Codable {
        var syllables: [String]
        var count: Int
        var lastUsed: TimeInterval
        /// 一段段选出来拼成的新词：出现 2 次才算数
        var composed: Bool
    }

    private struct Snapshot: Codable {
        var byPinyin: [String: [String: UsageRecord]]
        var globalWord: [String: UsageRecord]
        var bigram: [String: [String: Int]]
        // 旧版本存档没有下面两项
        var words: [String: WordRecord]?
        var blocked: [String]?
    }

    private struct CommitTrace {
        let keys: [String]
        let word: String
        let at: TimeInterval
        var remaining: Int
    }

    private let storageKey = "goutou.user.freq.v408"
    private let defaults: UserDefaults

    private var byPinyin: [String: [String: UsageRecord]] = [:]
    private var globalWord: [String: UsageRecord] = [:]
    private var bigram: [String: [String: Int]] = [:]
    private var words: [String: WordRecord] = [:]
    private var blocked: Set<String> = []
    private var contactNames: [GoutouUserLexicon.Entry] = []
    private var contextText = ""
    private var lastCommit: CommitTrace?
    /// 解码缓存按版本号认词库，所以版本号在整个进程里不能重复（重建一份词库也要拿新号）。
    private static let revisionLock = NSLock()
    private static var lastRevision = 0
    private static func nextRevision() -> Int {
        revisionLock.lock()
        defer { revisionLock.unlock() }
        lastRevision += 1
        return lastRevision
    }
    private var lexiconRevision = GoutouUserFrequencyStore.nextRevision()
    private var cachedLexicon: GoutouUserLexicon?
    private var lastCommittedWord: String = ""
    private var dirtyWrites = 0
    private let now: () -> TimeInterval
    private let saveQueue = DispatchQueue(label: "goutou.userfreq.save", qos: .utility)

    init(defaults: UserDefaults = .standard, now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }) {
        self.defaults = defaults
        self.now = now
        load()
    }

    var currentPreviousWord: String { lastCommittedWord }

    // MARK: - 参与整句解码的词库快照

    /// 解码器每轮取一次；没变化就返回同一份，不重建。
    var lexicon: GoutouUserLexicon {
        if let cachedLexicon { return cachedLexicon }
        let t = now()
        var entries: [GoutouUserLexicon.Entry] = []
        for (word, rec) in words where !(rec.composed && rec.count < 2) {
            let bonus = GoutouUserLexicon.bonusQ16(count: rec.count, ageDays: (t - rec.lastUsed) / 86400)
            if bonus > 0 { entries.append(.init(word: word, syllables: rec.syllables, bonusQ16: bonus)) }
        }
        entries.append(contentsOf: contactNames)
        let built = GoutouUserLexicon(revision: lexiconRevision, entries: entries, blocked: blocked, contextText: contextText)
        cachedLexicon = built
        return built
    }

    private func lexiconChanged() {
        lexiconRevision = Self.nextRevision()
        cachedLexicon = nil
    }

    /// 对方刚说过的话：只在内存里用，不落盘、不上传。
    func setConversationContext(_ text: String) {
        guard text != contextText else { return }
        contextText = text
        lexiconChanged()
    }

    /// 联系人名字（2～4 个汉字）自动进词库；只放内存，名单本来就存在别处。
    func setContactNames(_ names: [String], readings: (String) -> [[String]]) {
        let entries = Set(names).sorted().flatMap { name -> [GoutouUserLexicon.Entry] in
            guard (2...4).contains(name.count), Self.isAllHan(name) else { return [] }
            return readings(name).map { .init(word: name, syllables: $0, bonusQ16: 1800) }
        }
        guard entries != contactNames else { return }
        contactNames = entries
        lexiconChanged()
    }

    /// 连续几段选出来的字词拼成一个新词（人名、店名），第 2 次出现才生效。
    func recordComposedWord(_ word: String, syllables: [String]) {
        guard (2...6).contains(word.count), syllables.count == word.count, Self.isAllHan(word) else { return }
        blocked.remove(word)
        learnWord(word, syllables: syllables, composed: true)
    }

    private func learnWord(_ word: String, syllables: [String], composed: Bool) {
        let t = now()
        var rec = words[word] ?? WordRecord(syllables: syllables, count: 0, lastUsed: t, composed: composed)
        rec.count = min(rec.count + 1, 999)
        rec.lastUsed = t
        if !syllables.isEmpty { rec.syllables = syllables }
        if !composed { rec.composed = false }
        words[word] = rec
        lexiconChanged()
    }

    /// 长按候选 →「不再出现」。以后你自己拼出来用它，会自动解除。
    func block(_ word: String) {
        blocked.insert(word)
        words[word] = nil
        globalWord[word] = nil
        for key in Array(byPinyin.keys) { byPinyin[key]?[word] = nil }
        lexiconChanged()
        flush()
    }

    func unblock(_ word: String) {
        guard blocked.remove(word) != nil else { return }
        lexiconChanged()
        flush()
    }

    /// 正文里每退一格调一次。刚上屏的词在 6 秒内被整个删掉：这次不但不算数，还要再降一格。
    func noteBackspace() {
        guard var last = lastCommit else { return }
        guard now() - last.at <= 6 else { lastCommit = nil; return }
        last.remaining -= 1
        lastCommit = last.remaining > 0 ? last : nil
        guard last.remaining <= 0 else { return }
        for key in last.keys {
            guard var rec = byPinyin[key]?[last.word] else { continue }
            rec.count -= 2
            byPinyin[key]?[last.word] = rec.count > 0 ? rec : nil
        }
        if var rec = words[last.word] {
            rec.count -= 2
            words[last.word] = rec.count > 0 ? rec : nil
        }
        if var rec = globalWord[last.word] {
            rec.count -= 1
            globalWord[last.word] = rec.count > 0 ? rec : nil
        }
        lastCommittedWord = ""
        lexiconChanged()
    }

    /// 又打了别的字：后面再退格删的就不是刚才那个词了。
    func noteOtherInput() {
        lastCommit = nil
    }

    /// 联想词最多 5 个：你自己常接的排前面，其次是聊天里刚提到的，再是词库给的。
    func associations(after word: String, base: [String]) -> [String] {
        let followers: [(key: String, value: Int)] = (bigram[word] ?? [:])
            .filter { $0.value >= 2 && !blocked.contains($0.key) }
            .sorted { (a, b) -> Bool in
                if a.value != b.value { return a.value > b.value }
                return a.key < b.key
            }
        let mine: [String] = followers.prefix(3).map { $0.key }
        let lex = lexicon
        let usable = base.filter { !blocked.contains($0) }
        let heard = usable.filter { lex.bonus(for: $0) > 0 }
        var out: [String] = []
        for w in mine + heard + usable where !out.contains(w) { out.append(w) }
        return Array(out.prefix(5))
    }

    /// 切换输入框：前一个聊天的最后一个词和聊天内容不能影响下一个。
    func resetContext() {
        lastCommittedWord = ""
        lastCommit = nil
        setConversationContext("")
    }

    /// 收键盘时立刻写盘，系统随时可能杀掉键盘进程。
    func flush() {
        dirtyWrites = 0
        pruneIfNeeded()
        saveQueue.sync {}
        writeSnapshot()
    }

    // MARK: - 随人物库一起备份 / 恢复

    static let backupKey = "goutou.user.freq.backup"
    static let restoreKey = "goutou.user.freq.restore"

    /// 键盘收起时往共享区留一份，主 App 导出备份时带上；主 App 恢复的那份在这里接回来。
    func syncBackup(with shared: UserDefaults?) {
        guard let shared else { return }
        if let data = shared.data(forKey: Self.restoreKey) {
            shared.removeObject(forKey: Self.restoreKey)
            if let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
                apply(snap)
                resetContext()
                lexiconChanged()
                flush()
            }
        }
        if let data = try? JSONEncoder().encode(snapshot) {
            shared.set(data, forKey: Self.backupKey)
        }
    }

    private static func isAllHan(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
    }

    /// 归一化个人习惯键（支持普通拼音 `xiang` 与九宫格数字键 `d:5426`）。
    private func normalizeHabitKey(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("d:") {
            let digits = lower.dropFirst(2).filter { $0 >= "2" && $0 <= "9" }
            return digits.isEmpty ? "" : "d:\(digits)"
        }
        return lower.filter { $0 >= "a" && $0 <= "z" }
    }

    /// 每选一次候选就记一笔。`syllables` 给出逐字读音时才会进整句词库；`passedOver` 是你跳过没要的那个首选。
    func recordCommit(pinyin: String, word: String, extraKey: String? = nil, syllables: [String] = [], passedOver: String? = nil) {
        let cleanWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanWord.isEmpty, cleanWord.count <= 16 else { return }
        let now = self.now()
        var usedKeys: [String] = []
        if blocked.remove(cleanWord) != nil { lexiconChanged() }
        if (2...6).contains(cleanWord.count), syllables.count == cleanWord.count, Self.isAllHan(cleanWord) {
            learnWord(cleanWord, syllables: syllables, composed: false)
        }

        // 1. 精确拼音 / 九宫格数字键 → 字词频次
        for rawKey in [pinyin, extraKey ?? ""] {
            let cleanPy = normalizeHabitKey(rawKey)
            guard !cleanPy.isEmpty else { continue }
            var map = byPinyin[cleanPy] ?? [:]
            var rec = map[cleanWord] ?? UsageRecord(count: 0, lastUsed: now)
            rec.count = min(rec.count + 1, 9999)
            rec.lastUsed = now
            map[cleanWord] = rec
            // 你特意绕开了原来的首选：它的老本打折，否则选三次也翻不了身
            if let passedOver, passedOver != cleanWord, var old = map[passedOver] {
                old.count = old.count / 2
                map[passedOver] = old.count > 0 ? old : nil
            }
            byPinyin[cleanPy] = map
            usedKeys.append(cleanPy)
        }
        lastCommit = CommitTrace(keys: usedKeys, word: cleanWord, at: now, remaining: cleanWord.count)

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
        let now = self.now()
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
        let now = self.now()
        let pyRecords = cleanPy.isEmpty ? nil : byPinyin[cleanPy]
        let bgRecords = lastCommittedWord.isEmpty ? nil : bigram[lastCommittedWord]

        // 收集候选池（现有候选 + 用户该拼音下高频自学习词：仅引入与候选首词长度相容或精确匹配的自学词，绝不拿单字反杀整句！）
        let leadWordLength = candidates.first?.count ?? 1
        var pool = candidates
        if let pyRecords {
            let learnedExtras = pyRecords
                .filter { rec in
                    guard rec.value.count >= 2 else { return false }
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
            if let rec = pyRecords?[word], rec.count >= 2, !isShorterHijack {
                s += score(rec, now: now) * 3.2
            }
            if let bgCount = bgRecords?[word], bgCount > 1, !isShorterHijack {
                s += Double(min(bgCount, 20)) * 28.0
            }
            // 全局字频只管单字输入；多字词的习惯已经在整句解码里加过分
            if leadWordLength == 1, word.count == 1, let gRec = globalWord[word], gRec.count >= 3 {
                s += score(gRec, now: now)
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

    private static func topKeys(_ scores: [String: Double], limit: Int) -> Set<String> {
        let ordered = scores.sorted { (a, b) -> Bool in
            if a.value != b.value { return a.value > b.value }
            return a.key < b.key
        }
        return Set(ordered.prefix(limit).map { $0.key })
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
            let keep = Self.topKeys(bigram.mapValues { Double($0.values.reduce(0, +)) }, limit: 240)
            bigram = bigram.filter { keep.contains($0.key) }
        }
        if words.count > 800 {
            // 留下最近、最常用的
            let t = now()
            let scores = words.mapValues { (rec: WordRecord) -> Double in
                let weeksIdle: Double = (t - rec.lastUsed) / 604_800
                return Double(min(rec.count, 30)) - weeksIdle
            }
            let keep = Self.topKeys(scores, limit: 640)
            words = words.filter { keep.contains($0.key) }
            lexiconChanged()
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        apply(snap)
    }

    private func apply(_ snap: Snapshot) {
        byPinyin = snap.byPinyin
        globalWord = snap.globalWord
        bigram = snap.bigram
        words = snap.words ?? [:]
        blocked = Set(snap.blocked ?? [])
    }

    private var snapshot: Snapshot {
        Snapshot(byPinyin: byPinyin, globalWord: globalWord, bigram: bigram, words: words, blocked: blocked.sorted())
    }

    private func writeSnapshot() {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// 后台串行队列异步落盘，彻底避免快速打字时在主线程同步 JSON 编码卡顿
    private func saveAsync() {
        let snap = snapshot
        let key = storageKey
        let targetDefaults = defaults
        saveQueue.async {
            if let data = try? JSONEncoder().encode(snap) {
                targetDefaults.set(data, forKey: key)
            }
        }
    }
}
