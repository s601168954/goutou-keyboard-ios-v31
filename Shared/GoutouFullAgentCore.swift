import Foundation

// MARK: - 狗头军师 v5.0.5 · 全面智能化核心持久化与上下文引擎（纯 Foundation，0 UIKit）
//
// 包含：
// 1. GTKeyboardConstraintLedger：按人隔离的持久硬/软约束账本（突破 300s 剪贴板 TTL，自动淘汰过期约束）；
// 2. GTKeyboardAgentChatStore：按人隔离的键盘原生 ReAct 私密对话持久化（每联系人最多 12 条，最多 10 人）；
// 3. GoutouKeyboardSyncDelta & GoutouAppGroupDeltaBridge：键盘 → 主 App 双向增量同步（App Group 文件 + URL Transfer，零密钥/零私密目标）；
// 4. GoutouContextLexiconBooster：System 0 实时上下文候选词轻提权引擎（<2ms，密码框/私密态自动静音，绝不劫持常用单字）；
// 5. GoutouAgentMetricsStore：纯本地匿名体验指标（零聊天原文/零草稿，仅计数与首字延迟 P50/P95）。

// MARK: - 1. 按人持久约束账本

struct GTKeyboardConstraintLedger {
    private struct Bucket: Codable {
        var constraints: [GTPlanConstraintSummary]
        var updatedAt: Date
    }

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxConstraintsPerPerson = 8
    private let maxPeople = 16

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "goutou.agent.constraint_ledger.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    private func loadBuckets() -> [String: Bucket] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: Bucket].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveBuckets(_ buckets: [String: Bucket]) {
        var trimmed = buckets
        if trimmed.count > maxPeople {
            let sortedKeys = trimmed.sorted { $0.value.updatedAt > $1.value.updatedAt }.map(\.key)
            for staleKey in sortedKeys.dropFirst(maxPeople) {
                trimmed.removeValue(forKey: staleKey)
            }
        }
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func activeConstraints(for personKey: String, now: Date = Date()) -> [GTPlanConstraintSummary] {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        let buckets = loadBuckets()
        guard let bucket = buckets[key] else { return [] }
        return bucket.constraints.filter { !$0.isExpired(at: now) }
    }

    @discardableResult
    func upsert(
        _ incoming: [GTPlanConstraintSummary],
        for personKey: String,
        now: Date = Date()
    ) -> [GTPlanConstraintSummary] {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }

        var buckets = loadBuckets()
        var existing = (buckets[key]?.constraints ?? []).filter { !$0.isExpired(at: now) }

        for item in incoming where !item.isExpired(at: now) {
            let cleanLabel = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanLabel.isEmpty else { continue }
            if let idx = existing.firstIndex(where: { $0.dimension == item.dimension && $0.label == cleanLabel }) {
                existing[idx] = item
            } else {
                existing.insert(item, at: 0)
            }
        }

        // 硬约束优先保留，总计不超过上限
        let hards = existing.filter(\.isHard)
        let softs = existing.filter { !$0.isHard }
        let merged = Array((hards + softs).prefix(maxConstraintsPerPerson))

        buckets[key] = Bucket(constraints: merged, updatedAt: now)
        saveBuckets(buckets)
        return merged
    }

    func remove(label: String, for personKey: String, now: Date = Date()) {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        var buckets = loadBuckets()
        guard var bucket = buckets[key] else { return }
        bucket.constraints.removeAll { $0.label == label }
        bucket.updatedAt = now
        buckets[key] = bucket
        saveBuckets(buckets)
    }

    func clear(for personKey: String) {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        var buckets = loadBuckets()
        buckets.removeValue(forKey: key)
        saveBuckets(buckets)
    }
}

// MARK: - 2. 按人持久键盘原生 ReAct 对话账本

struct GTKeyboardAgentChatStore {
    private struct Bucket: Codable {
        var messages: [GoutouKeyboardAgentMessage]
        var updatedAt: Date
    }

    private let defaults: UserDefaults
    private let storageKey: String
    private let maxMessagesPerPerson = 12
    private let maxPeople = 10

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "goutou.agent.chat_store.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    private func loadBuckets() -> [String: Bucket] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: Bucket].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveBuckets(_ buckets: [String: Bucket]) {
        var trimmed = buckets
        if trimmed.count > maxPeople {
            let sortedKeys = trimmed.sorted { $0.value.updatedAt > $1.value.updatedAt }.map(\.key)
            for staleKey in sortedKeys.dropFirst(maxPeople) {
                trimmed.removeValue(forKey: staleKey)
            }
        }
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func load(for personKey: String) -> [GoutouKeyboardAgentMessage] {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        return loadBuckets()[key]?.messages ?? []
    }

    func save(_ messages: [GoutouKeyboardAgentMessage], for personKey: String, now: Date = Date()) {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        var buckets = loadBuckets()
        let capped = Array(messages.suffix(maxMessagesPerPerson))
        if capped.isEmpty {
            buckets.removeValue(forKey: key)
        } else {
            buckets[key] = Bucket(messages: capped, updatedAt: now)
        }
        saveBuckets(buckets)
    }

    func clear(for personKey: String) {
        let key = personKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        var buckets = loadBuckets()
        buckets.removeValue(forKey: key)
        saveBuckets(buckets)
    }
}

// MARK: - 3. 键盘 → 主 App 双向增量回流桥（App Group 文件 + URL Scheme，严格零密钥零私密目标）

struct GoutouKeyboardSyncDelta: Codable, Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    let personID: UUID?
    let personName: String?
    let addedMemories: [String]
    let addedConstraints: [GTPlanConstraintSummary]
    let confirmedTasteRules: [String]
    /// 「记一条」拆好的记忆（带分类和到期日）；有它时 App 以它为准，不再看 `addedMemories`
    let memoryNotes: [GoutouMemoryNote]?
    /// 键盘里标的「TA 是你的谁」
    let relationship: String?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        personID: UUID? = nil,
        personName: String? = nil,
        addedMemories: [String] = [],
        addedConstraints: [GTPlanConstraintSummary] = [],
        confirmedTasteRules: [String] = [],
        memoryNotes: [GoutouMemoryNote]? = nil,
        relationship: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.personID = personID
        self.personName = personName
        self.addedMemories = addedMemories
        self.addedConstraints = addedConstraints
        self.confirmedTasteRules = confirmedTasteRules
        self.memoryNotes = memoryNotes
        self.relationship = relationship
    }

    var isEmpty: Bool {
        relationship == nil && (memoryNotes ?? []).isEmpty && addedMemories.isEmpty && addedConstraints.isEmpty && confirmedTasteRules.isEmpty
    }

    func sanitized(now: Date = Date()) -> GoutouKeyboardSyncDelta {
        func clean(_ raw: String, limit: Int) -> String? {
            let trimmed = raw
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let lower = trimmed.lowercased()
            let forbidden = [
                "sk-", "sk_", "bearer ", "gtb1:", "goutou-ai/1",
                "http://", "https://", "api_key", "apikey", "goal_marker", "secret_marker"
            ]
            if forbidden.contains(where: { lower.contains($0) }) { return nil }
            return String(trimmed.prefix(limit))
        }

        let safeName = personName.flatMap { clean($0, limit: 24) }
        let safeMemories = Array(addedMemories.compactMap { clean($0, limit: 48) }.prefix(6))
        let safeTaste = Array(confirmedTasteRules.compactMap { clean($0, limit: 36) }.prefix(6))
        let safeConstraints = Array(
            addedConstraints
                .filter { !$0.isExpired(at: now) }
                .compactMap { c -> GTPlanConstraintSummary? in
                    guard let label = clean(c.label, limit: 16) else { return nil }
                    let safeTriggers: [String]? = c.triggerTerms.flatMap { arr in
                        let filtered = Array(arr.compactMap { clean($0, limit: 8) }.prefix(4))
                        return filtered.isEmpty ? nil : filtered
                    }
                    let safeAvoids: [String]? = c.avoidTerms.flatMap { arr in
                        let filtered = Array(arr.compactMap { clean($0, limit: 8) }.prefix(3))
                        return filtered.isEmpty ? nil : filtered
                    }
                    return GTPlanConstraintSummary(
                        dimension: c.dimension,
                        label: label,
                        isHard: c.isHard,
                        triggerTerms: safeTriggers,
                        avoidTerms: safeAvoids,
                        expiresAt: c.expiresAt
                    )
                }
                .prefix(4)
        )

        return GoutouKeyboardSyncDelta(
            id: id,
            createdAt: createdAt,
            personID: personID,
            personName: safeName,
            addedMemories: safeMemories,
            addedConstraints: safeConstraints,
            confirmedTasteRules: safeTaste,
            memoryNotes: memoryNotes.map { notes in
                notes.prefix(GoutouMemoryNote.maxItems).compactMap { note in
                    clean(note.content, limit: 120).map {
                        GoutouMemoryNote(content: $0, isAboutMe: note.isAboutMe, category: note.category, expiresAt: note.expiresAt)
                    }
                }
            },
            relationship: relationship.flatMap { clean($0, limit: 8) }
        )
    }
}

enum GoutouAppGroupDeltaBridge {
    private static let maxPendingDeltas = 32
    private static let maxTransferURLBytes = 4096

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func deltaFileURL(containerURL: URL?) -> URL? {
        guard let root = containerURL else { return nil }
        return root
            .appendingPathComponent(SharedConstants.deltaDirectory, isDirectory: true)
            .appendingPathComponent(SharedConstants.keyboardDeltaFilename)
    }

    @discardableResult
    static func appendDelta(
        _ rawDelta: GoutouKeyboardSyncDelta,
        containerURL: URL? = SharedConstants.sharedContainerURL(),
        now: Date = Date()
    ) -> Bool {
        let delta = rawDelta.sanitized(now: now)
        guard !delta.isEmpty, let fileURL = deltaFileURL(containerURL: containerURL) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            var list: [GoutouKeyboardSyncDelta] = []
            if let existing = try? Data(contentsOf: fileURL),
               let decoded = try? decoder.decode([GoutouKeyboardSyncDelta].self, from: existing) {
                list = decoded
            }
            if !list.contains(where: { $0.id == delta.id }) {
                list.append(delta)
            }
            if list.count > maxPendingDeltas {
                list = Array(list.suffix(maxPendingDeltas))
            }
            let encoded = try encoder.encode(list)
            try encoded.write(to: fileURL, options: .atomic)
            GoutouDarwinIPC.post(.deltaChanged)
            return true
        } catch {
            return false
        }
    }

    static func consumeAll(
        containerURL: URL? = SharedConstants.sharedContainerURL()
    ) -> [GoutouKeyboardSyncDelta] {
        guard let fileURL = deltaFileURL(containerURL: containerURL),
              let data = try? Data(contentsOf: fileURL),
              let list = try? decoder.decode([GoutouKeyboardSyncDelta].self, from: data) else {
            return []
        }
        try? FileManager.default.removeItem(at: fileURL)
        return list.map { $0.sanitized() }.filter { !$0.isEmpty }
    }

    static func encodeURLTransfer(_ rawDelta: GoutouKeyboardSyncDelta, now: Date = Date()) -> String? {
        let delta = rawDelta.sanitized(now: now)
        guard !delta.isEmpty, let data = try? encoder.encode(delta) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let urlString = "goutouinput://sync-delta?d=\(b64)"
        guard urlString.utf8.count <= maxTransferURLBytes else { return nil }
        return urlString
    }

    static func decodeURLTransfer(_ url: URL) -> GoutouKeyboardSyncDelta? {
        guard url.scheme?.lowercased() == "goutouinput",
              url.host?.lowercased() == "sync-delta",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var b64 = components.queryItems?.first(where: { $0.name == "d" })?.value,
              !b64.isEmpty else {
            return nil
        }
        b64 = b64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let decoded = try? decoder.decode(GoutouKeyboardSyncDelta.self, from: data) else {
            return nil
        }
        let clean = decoded.sanitized()
        return clean.isEmpty ? nil : clean
    }
}

// MARK: - 4. System 0 实时上下文候选词提权器（<2ms，绝不劫持单字，私密/密码框自动静音）

final class GoutouContextLexiconBooster {
    private(set) var activeKeywords: [String] = []
    private let maxKeywords = 32

    private static let stopWords: Set<String> = [
        "对方", "喜欢", "讨厌", "不能", "不要", "可以", "因为", "所以", "但是", "还是",
        "最近", "今天", "明天", "昨天", "时候", "觉得", "知道", "没有", "不是", "已经",
        "一下", "一点", "什么", "怎么", "这个", "那个", "一起", "比较", "非常", "特别"
    ]

    func reset() {
        activeKeywords.removeAll()
    }

    func update(memories: [String], constraints: [GTPlanConstraintSummary], extraHooks: [String] = []) {
        var extracted: [String] = []
        var seen = Set<String>()

        func consider(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let runs = extractChineseRuns(from: trimmed)
            for run in runs {
                let chars = Array(run)
                if (2...4).contains(chars.count) {
                    let token = String(chars)
                    if !Self.stopWords.contains(token), seen.insert(token).inserted {
                        extracted.append(token)
                    }
                } else if chars.count > 4 {
                    // 优先抓取 2~3 字特征片段（如“乳糖不耐受”→“乳糖”、“燕麦奶”→“燕麦奶”）
                    for len in [3, 2] {
                        var i = 0
                        while i + len <= chars.count {
                            let token = String(chars[i..<(i + len)])
                            if !Self.stopWords.contains(token), seen.insert(token).inserted {
                                extracted.append(token)
                            }
                            if extracted.count >= maxKeywords { return }
                            i += 1
                        }
                    }
                }
                if extracted.count >= maxKeywords { return }
            }
        }

        // 硬约束触发词与标签权重最高
        for c in constraints {
            consider(c.label)
            for t in c.triggerTerms ?? [] { consider(t) }
            for a in c.avoidTerms ?? [] { consider(a) }
        }
        for hook in extraHooks {
            consider(hook)
        }
        for mem in memories.prefix(12) {
            consider(mem)
        }

        activeKeywords = Array(extracted.prefix(maxKeywords))
    }

    /// 温和上下文提权：
    /// - 仅在普通打字态（非密码框、非私密问军师态）且 `composingPinyin.count >= 2` 时生效；
    /// - 仅重排已有合法同音候选（绝不凭空造词或篡改拼音映射）；
    /// - 若首项为单字常用字，保护首项不动，把上下文命中词提到第 2 位，避免劫持日常高频单字。
    func boostCandidates(
        _ candidates: [String],
        composingPinyin: String,
        isSecure: Bool = false,
        isPrivate: Bool = false
    ) -> [String] {
        guard !isSecure, !isPrivate,
              composingPinyin.count >= 2,
              !activeKeywords.isEmpty,
              candidates.count >= 2 else {
            return candidates
        }

        let keywordSet = Set(activeKeywords)
        let searchLimit = min(candidates.count, 18)
        var matchedIndices: [Int] = []
        for idx in 0..<searchLimit {
            let cand = candidates[idx]
            if cand.count >= 2 && keywordSet.contains(cand) {
                matchedIndices.append(idx)
            }
        }
        guard !matchedIndices.isEmpty else { return candidates }
        if matchedIndices.first == 0 { return candidates }

        var reordered = candidates
        let matchedWords = matchedIndices.map { candidates[$0] }
        for idx in matchedIndices.reversed() {
            reordered.remove(at: idx)
        }

        let topIsSingleChar = (reordered.first?.count ?? 0) <= 1
        let insertIndex = topIsSingleChar ? min(1, reordered.count) : 0
        reordered.insert(contentsOf: matchedWords, at: insertIndex)
        return reordered
    }

    private func extractChineseRuns(from text: String) -> [String] {
        var runs: [String] = []
        var current = ""
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isCJK = (0x4E00...0x9FFF).contains(v)
            if isCJK {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                runs.append(current)
                current = ""
            }
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }
}

// MARK: - 5. 纯本地匿名智能体体验指标（零聊天原文 / 零草稿）

struct GoutouAgentMetricsSnapshot: Codable, Equatable {
    var proactiveShownCount: Int = 0
    var proactiveAcceptedCount: Int = 0
    var proactiveDismissedCount: Int = 0
    var hardConstraintBlockedCount: Int = 0
    var backCorrectionAppliedCount: Int = 0
    var backCorrectionUndoneCount: Int = 0
    var reactSelfHealAttemptCount: Int = 0
    var reactSelfHealSuccessCount: Int = 0
    var sseFirstTokenSamplesMs: [Int] = []
    var updatedAt: Date = Date()

    var sseFirstTokenP50Ms: Int? {
        percentile(0.50)
    }

    var sseFirstTokenP95Ms: Int? {
        percentile(0.95)
    }

    var proactiveAcceptRatePercent: Int? {
        guard proactiveShownCount > 0 else { return nil }
        return Int((Double(proactiveAcceptedCount) / Double(proactiveShownCount) * 100.0).rounded())
    }

    var backCorrectionRetentionPercent: Int? {
        guard backCorrectionAppliedCount > 0 else { return nil }
        let kept = max(0, backCorrectionAppliedCount - backCorrectionUndoneCount)
        return Int((Double(kept) / Double(backCorrectionAppliedCount) * 100.0).rounded())
    }

    private func percentile(_ q: Double) -> Int? {
        guard !sseFirstTokenSamplesMs.isEmpty else { return nil }
        let sorted = sseFirstTokenSamplesMs.sorted()
        let idx = min(sorted.count - 1, max(0, Int(Double(sorted.count - 1) * q)))
        return sorted[idx]
    }
}

final class GoutouAgentMetricsStore {
    static let shared = GoutouAgentMetricsStore()

    private let defaults: UserDefaults
    private let storageKey = "goutou.agent.metrics.v1"
    private let containerURLProvider: () -> URL?
    private let maxLatencySamples = 30

    init(
        defaults: UserDefaults = .standard,
        containerURLProvider: @escaping () -> URL? = { SharedConstants.sharedContainerURL() }
    ) {
        self.defaults = defaults
        self.containerURLProvider = containerURLProvider
    }

    private func fileURL() -> URL? {
        guard let root = containerURLProvider() else { return nil }
        return root
            .appendingPathComponent(SharedConstants.metricsDirectory, isDirectory: true)
            .appendingPathComponent(SharedConstants.metricsFilename)
    }

    func snapshot() -> GoutouAgentMetricsSnapshot {
        if let url = fileURL(),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(GoutouAgentMetricsSnapshot.self, from: data) {
            return decoded
        }
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(GoutouAgentMetricsSnapshot.self, from: data) {
            return decoded
        }
        return GoutouAgentMetricsSnapshot()
    }

    private func mutate(_ block: (inout GoutouAgentMetricsSnapshot) -> Void) {
        var current = snapshot()
        block(&current)
        current.updatedAt = Date()
        guard let data = try? JSONEncoder().encode(current) else { return }
        defaults.set(data, forKey: storageKey)
        if let url = fileURL() {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            } catch {
                // 静默降级至本地 UserDefaults，永不阻塞输入
            }
        }
    }

    func recordProactiveShown() { mutate { $0.proactiveShownCount += 1 } }
    func recordProactiveAccepted() { mutate { $0.proactiveAcceptedCount += 1 } }
    func recordProactiveDismissed() { mutate { $0.proactiveDismissedCount += 1 } }
    func recordHardConstraintBlocked(count: Int = 1) {
        guard count > 0 else { return }
        mutate { $0.hardConstraintBlockedCount += count }
    }
    func recordBackCorrectionApplied() { mutate { $0.backCorrectionAppliedCount += 1 } }
    func recordBackCorrectionUndone() { mutate { $0.backCorrectionUndoneCount += 1 } }
    func recordReactSelfHeal(succeeded: Bool) {
        mutate {
            $0.reactSelfHealAttemptCount += 1
            if succeeded { $0.reactSelfHealSuccessCount += 1 }
        }
    }
    func recordSSEFirstToken(ms: Int) {
        let clamped = max(1, min(60_000, ms))
        mutate {
            $0.sseFirstTokenSamplesMs.append(clamped)
            if $0.sseFirstTokenSamplesMs.count > self.maxLatencySamples {
                $0.sseFirstTokenSamplesMs.removeFirst($0.sseFirstTokenSamplesMs.count - self.maxLatencySamples)
            }
        }
    }

    func reset() {
        defaults.removeObject(forKey: storageKey)
        if let url = fileURL() {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
