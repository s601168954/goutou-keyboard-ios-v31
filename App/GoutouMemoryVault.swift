import Foundation
import SwiftUI
import UIKit

// MARK: - 关系标签 & 语气偏好

enum RelationshipTag: String, Codable, CaseIterable, Identifiable {
    case crush = "暧昧"
    case partner = "恋爱"
    case friend = "朋友"
    case colleague = "同事"
    case boss = "老板"
    case client = "客户"
    case family = "家人"
    case other = "其他"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .crush: return "sparkles"
        case .partner: return "heart.fill"
        case .friend: return "face.smiling.fill"
        case .colleague: return "briefcase.fill"
        case .boss: return "crown.fill"
        case .client: return "bag.fill"
        case .family: return "house.fill"
        case .other: return "person.fill"
        }
    }

    var tintHex: UInt32 {
        switch self {
        case .crush: return 0xF59E0B
        case .partner: return 0xEC4899
        case .friend: return 0x10B981
        case .colleague: return 0x3B82F6
        case .boss: return 0x8B5CF6
        case .client: return 0x0EA5E9
        case .family: return 0xF97316
        case .other: return 0x6B7280
        }
    }
}

enum ReplyToneStyle: String, Codable, CaseIterable, Identifiable {
    case naturalEQ = "自然高情商"
    case humorous = "幽默风趣"
    case gentle = "温柔体贴"
    case workplace = "稳重职场"
    case cool = "克制高冷"
    case advance = "直接推进"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .naturalEQ: return "高情商"
        case .humorous: return "幽默"
        case .gentle: return "温柔"
        case .workplace: return "职场"
        case .cool: return "克制"
        case .advance: return "推进"
        }
    }

    var symbol: String {
        switch self {
        case .naturalEQ: return "wand.and.stars"
        case .humorous: return "face.smiling"
        case .gentle: return "heart.text.square"
        case .workplace: return "building.2"
        case .cool: return "snowflake"
        case .advance: return "flame.fill"
        }
    }

    var instruction: String {
        switch self {
        case .naturalEQ: return "自然松弛、有共情力、像真人微信聊天，不油腻不端着"
        case .humorous: return "轻松俏皮、带一点机智反差或轻幽默，不尬聊不低俗"
        case .gentle: return "细腻暖心、照顾对方情绪、给人安全感与被理解感"
        case .workplace: return "专业得体、礼貌有边界、条理清晰、留有余地"
        case .cool: return "言简意赅、情绪稳定、不过度讨好、保留神秘感与主动权"
        case .advance: return "顺着话题自然推进关系、埋钩子或落具体邀约，不急躁"
        }
    }
}

enum VaultMemoryCategory: String, Codable, CaseIterable, Identifiable {
    case fact = "事实"
    case preference = "偏好"
    case relationship = "关系"
    case style = "沟通"
    case event = "事件"
    case recent = "近况"
    case other = "其他"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .fact: return "doc.text.fill"
        case .preference: return "star.fill"
        case .relationship: return "heart.circle.fill"
        case .style: return "bubble.left.and.bubble.right.fill"
        case .event: return "calendar.badge.exclamationmark"
        case .recent: return "clock.fill"
        case .other: return "tag.fill"
        }
    }

    static func parse(_ raw: String) -> VaultMemoryCategory {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "事实", "stable_fact", "fact": return .fact
        case "偏好", "喜好", "preference": return .preference
        case "关系", "relationship": return .relationship
        case "沟通", "沟通习惯", "communication_style", "style": return .style
        case "事件", "重要事件", "important_event", "event": return .event
        case "近况", "近期状态", "recent_status", "recent": return .recent
        default: return .other
        }
    }
}

enum VaultMemorySource: String, Codable {
    case aiAuto = "AI 自动记忆"
    case manual = "手动记录"
}

// MARK: - 记忆条目 / 会话复盘 / 人物档案

struct VaultMemoryItem: Codable, Equatable, Identifiable {
    let id: UUID
    var content: String
    var category: VaultMemoryCategory
    var importance: Int
    var isPinned: Bool
    var isArchived: Bool
    var source: VaultMemorySource
    var createdAt: Date
    var updatedAt: Date
    /// v5.0.0：临时事件自动过期时间（例如“明天面试”7天后自动淘汰，永久事实为 nil）
    var expiresAt: Date? = nil

    init(
        id: UUID = UUID(),
        content: String,
        category: VaultMemoryCategory = .fact,
        importance: Int = 3,
        isPinned: Bool = false,
        isArchived: Bool = false,
        source: VaultMemorySource = .manual,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.content = content
        self.category = category
        self.importance = min(5, max(1, importance))
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        content = (try? c.decode(String.self, forKey: .content)) ?? ""
        category = (try? c.decode(VaultMemoryCategory.self, forKey: .category)) ?? .fact
        importance = min(5, max(1, (try? c.decode(Int.self, forKey: .importance)) ?? 3))
        isPinned = (try? c.decode(Bool.self, forKey: .isPinned)) ?? false
        isArchived = (try? c.decode(Bool.self, forKey: .isArchived)) ?? false
        source = (try? c.decode(VaultMemorySource.self, forKey: .source)) ?? .manual
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
        expiresAt = try? c.decodeIfPresent(Date.self, forKey: .expiresAt)
    }

    var isExpired: Bool {
        guard let exp = expiresAt, !isPinned else { return false }
        return Date() > exp
    }
}

struct SavedChatSession: Codable, Equatable, Identifiable {
    let id: UUID
    var createdAt: Date
    var messages: [GoutouChatClipboardMessage]
    var analysis: String
    var tone: String
    var replies: [String]
    var warmthScore: Int
    var addedMemoriesCount: Int

    var myRatio: Double {
        guard !messages.isEmpty else { return 0.5 }
        let mine = messages.filter { $0.role == .me }.count
        return Double(mine) / Double(messages.count)
    }
}

struct VaultPerson: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var relationship: RelationshipTag
    var toneStyle: ReplyToneStyle
    var avatarHex: UInt32
    var note: String
    var memories: [VaultMemoryItem]
    var sessions: [SavedChatSession]
    var lovePlaybook: GoutouLovePlaybook?
    /// v5.0.0：跨天连续剧情时间线与主线推进目标
    var storyline: GoutouRollingStoryline? = nil
    /// v5.0.0：最近一次跨屏自动差分得出的真实因果战果
    var lastTurnDiff: GoutouTurnDiffReport? = nil
    /// v5.0.2：按联系人独立的 DAG 证据与声明账本（支持撤回错图级联清理与私密可见性隔离）
    var factLedger: GoutouFactLedger? = nil
    /// v5.0.2 (5.0.10)：军师历史建议自省记录
    var adviceHistory: [GoutouAdviceRecord] = []
    /// v5.0.2 (5.0.5)：双方共同参与过的公开经历/共享梗候选池
    var sharedExperiences: [GoutouSharedExperienceCandidate] = []
    /// v5.0.2：最近一次识屏 ID（支持一键撤回错图）
    var lastShotID: UUID? = nil
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        relationship: RelationshipTag = .friend,
        toneStyle: ReplyToneStyle = .naturalEQ,
        avatarHex: UInt32 = 0xF58220,
        note: String = "",
        memories: [VaultMemoryItem] = [],
        sessions: [SavedChatSession] = [],
        lovePlaybook: GoutouLovePlaybook? = nil,
        storyline: GoutouRollingStoryline? = nil,
        lastTurnDiff: GoutouTurnDiffReport? = nil,
        factLedger: GoutouFactLedger? = nil,
        adviceHistory: [GoutouAdviceRecord] = [],
        sharedExperiences: [GoutouSharedExperienceCandidate] = [],
        lastShotID: UUID? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.relationship = relationship
        self.toneStyle = toneStyle
        self.avatarHex = avatarHex
        self.note = note
        self.memories = memories
        self.sessions = sessions
        self.lovePlaybook = lovePlaybook
        self.storyline = storyline
        self.lastTurnDiff = lastTurnDiff
        self.factLedger = factLedger
        self.adviceHistory = adviceHistory
        self.sharedExperiences = sharedExperiences
        self.lastShotID = lastShotID
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "联系人"
        relationship = (try? c.decode(RelationshipTag.self, forKey: .relationship)) ?? .friend
        toneStyle = (try? c.decode(ReplyToneStyle.self, forKey: .toneStyle)) ?? .naturalEQ
        avatarHex = (try? c.decode(UInt32.self, forKey: .avatarHex)) ?? 0xF58220
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        memories = (try? c.decode([VaultMemoryItem].self, forKey: .memories)) ?? []
        sessions = (try? c.decode([SavedChatSession].self, forKey: .sessions)) ?? []
        lovePlaybook = try? c.decodeIfPresent(GoutouLovePlaybook.self, forKey: .lovePlaybook)
        storyline = try? c.decodeIfPresent(GoutouRollingStoryline.self, forKey: .storyline)
        lastTurnDiff = try? c.decodeIfPresent(GoutouTurnDiffReport.self, forKey: .lastTurnDiff)
        factLedger = try? c.decodeIfPresent(GoutouFactLedger.self, forKey: .factLedger)
        adviceHistory = (try? c.decode([GoutouAdviceRecord].self, forKey: .adviceHistory)) ?? []
        sharedExperiences = (try? c.decode([GoutouSharedExperienceCandidate].self, forKey: .sharedExperiences)) ?? []
        lastShotID = try? c.decodeIfPresent(UUID.self, forKey: .lastShotID)
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }

    var activeMemories: [VaultMemoryItem] {
        memories.filter { !$0.isArchived && !$0.isExpired }
    }

    // 老版本允许在没有聊天记录时根据备注生成分数，这类结果不能作为起点。
    var latestChatSession: SavedChatSession? {
        sessions.first { session in
            session.messages.contains { $0.role == .other && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    var latestWarmthScore: Int {
        guard let session = latestChatSession else { return 0 }
        return min(100, max(0, lovePlaybook?.intimacyScore ?? session.warmthScore))
    }

    var avatarInitial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map(String.init) ?? "狗"
    }
}

struct VaultBackupSnapshot: Codable {
    var version: Int = 3
    var exportedAt: Date = Date()
    var people: [VaultPerson]
    var activePersonID: UUID?
    var totalAssistCount: Int
}

// MARK: - AI 分析返回结果

struct SmartAnalysisOutcome {
    let person: VaultPerson
    let analysis: String
    let tone: String
    let warmthScore: Int
    let replies: [String]
    let addedMemories: [VaultMemoryItem]
    let bridgeTransferString: String?
}

// MARK: - 本地记忆库 & AI 军师核心引擎

@MainActor
final class GoutouMemoryVault: ObservableObject {

    static let shared = GoutouMemoryVault()

    @Published private(set) var people: [VaultPerson] = []
    @Published var activePersonID: UUID?
    @Published private(set) var totalAssistCount: Int = 0
    @Published var keyboardPrefs: GoutouKeyboardPrefs = .load()
    @Published var toneDNA: GoutouToneDNA = GoutouToneDNA.load()
    @Published var customSkills: [GoutouCustomSkill] = GoutouSkillStudioStore.load()
    @Published var agentMissions: [GoutouAgentMission] = GoutouAgentMissionStore.load()
    @Published var selfProfile: GoutouSelfProfile = GoutouSelfProfile.load()
    @Published var tasteMemory: GoutouTasteMemory = GoutouTasteMemory.load()
    /// v5.0.2：跨天持久委托仓库、作用域偏好反馈与多模态统一接入器
    @Published var delegationStore: GoutouDelegationStore = GoutouDelegationStore.load()
    @Published var scopedFeedback: GoutouScopedFeedbackEngine = GoutouScopedFeedbackEngine.load()
    var multimodalIntake: GoutouMultimodalIntake = GoutouMultimodalIntake()
    /// 仅允许最新一次分析更新当前键盘，避免较慢的旧请求覆盖刚识别的聊天。
    private var latestAnalysisID: UUID?

    private static let palette: [UInt32] = [
        0xF58220, 0x007AFF, 0xAF52DE, 0xFF2D55, 0x34C759, 0x0EA5E9, 0x5856D6, 0xFF9500
    ]

    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("GoutouVault", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("memory_vault_v3.json")
        load()
    }

    var activePerson: VaultPerson? {
        if let id = activePersonID, let found = people.first(where: { $0.id == id }) {
            return found
        }
        return people.first
    }

    var totalMemoryCount: Int {
        people.reduce(0) { $0 + $1.activeMemories.count }
    }

    /// 扫描全部联系人记忆库中的日期/事件锚点与冷场提醒，让记忆库主动得分！
    var todayReminders: [GoutouMemoryReminder] {
        var all: [GoutouMemoryReminder] = []
        for p in people {
            let mems = p.activeMemories.map(\.content)
            all.append(contentsOf: GoutouMemoryRadar.scanReminders(
                personName: p.name,
                memories: mems,
                lastUpdated: p.updatedAt
            ))
        }
        return Array(all.prefix(6))
    }

    // MARK: - 持久化

    func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL),
           let snapshot = try? decoder.decode(VaultBackupSnapshot.self, from: data) {
            self.people = snapshot.people
            self.activePersonID = snapshot.activePersonID ?? snapshot.people.first?.id
            self.totalAssistCount = snapshot.totalAssistCount
        }
        if people.isEmpty {
            let starter = VaultPerson(
                name: "默认联系人",
                relationship: .friend,
                toneStyle: .naturalEQ,
                avatarHex: 0xF58220,
                note: "首次识屏会自动按聊天标题建档，也可以直接归入这里。"
            )
            people = [starter]
            activePersonID = starter.id
            save()
        } else if cleanAndMergeGhostProfiles() {
            save()
        }
    }

    /// 自动修复历史遗留的「某人 A」免打扰铃铛 OCR 幽灵档案：
    /// 若同名干净档案已存在，则无损合并其记忆、会话与较新的关系评估；否则直接原地改回干净姓名。
    @discardableResult
    private func cleanAndMergeGhostProfiles() -> Bool {
        var changed = false
        var merged: [VaultPerson] = []
        var remappedIDs: [UUID: UUID] = [:]

        for var person in people {
            let cleaned = GoutouContactNameSanitizer.clean(person.name)
            let finalName = cleaned.isEmpty ? person.name.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
            if finalName != person.name {
                person.name = finalName
                if var pb = person.lovePlaybook {
                    pb.personName = finalName
                    person.lovePlaybook = pb
                }
                changed = true
            }
            let key = finalName.lowercased()
            if let existingIdx = merged.firstIndex(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
                var target = merged[existingIdx]
                var seenMems = Set(target.memories.map { Self.normalizeMemory($0.content) })
                for mem in person.memories {
                    let norm = Self.normalizeMemory(mem.content)
                    if !norm.isEmpty && !seenMems.contains(norm) {
                        seenMems.insert(norm)
                        target.memories.append(mem)
                    }
                }
                var seenSessionFPs = Set(target.sessions.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) })
                for sess in person.sessions {
                    let fp = GoutouLovePlaybookEngine.chatFingerprint(messages: sess.messages)
                    if fp.isEmpty || !seenSessionFPs.contains(fp) {
                        if !fp.isEmpty { seenSessionFPs.insert(fp) }
                        target.sessions.append(sess)
                    }
                }
                target.sessions.sort { $0.createdAt > $1.createdAt }
                target.sessions = Array(target.sessions.prefix(20))
                if target.note.isEmpty && !person.note.isEmpty {
                    target.note = person.note
                }
                if let ghostPB = person.lovePlaybook {
                    if let curPB = target.lovePlaybook {
                        if ghostPB.isFromLLM && (!curPB.isFromLLM || ghostPB.updatedAt > curPB.updatedAt) {
                            var adopted = ghostPB
                            adopted.personName = target.name
                            target.lovePlaybook = adopted
                        }
                    } else {
                        var adopted = ghostPB
                        adopted.personName = target.name
                        target.lovePlaybook = adopted
                    }
                }
                if person.updatedAt > target.updatedAt {
                    target.updatedAt = person.updatedAt
                }
                merged[existingIdx] = target
                remappedIDs[person.id] = target.id
                changed = true
            } else {
                merged.append(person)
            }
        }

        if changed {
            people = merged
            if let cur = activePersonID, let dest = remappedIDs[cur] {
                activePersonID = dest
            }
        }
        return changed
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let snapshot = VaultBackupSnapshot(
            version: 3,
            exportedAt: Date(),
            people: people,
            activePersonID: activePersonID,
            totalAssistCount: totalAssistCount
        )
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - 人物 CRUD

    @discardableResult
    func addPerson(
        name: String,
        relationship: RelationshipTag = .friend,
        toneStyle: ReplyToneStyle = .naturalEQ,
        note: String = ""
    ) -> VaultPerson {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = clean.isEmpty ? "新联系人" : clean
        let color = Self.palette[abs(finalName.hashValue) % Self.palette.count]
        let person = VaultPerson(
            name: finalName,
            relationship: relationship,
            toneStyle: toneStyle,
            avatarHex: color,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        people.insert(person, at: 0)
        activePersonID = person.id
        save()
        return person
    }

    func updatePerson(_ person: VaultPerson) {
        guard let idx = people.firstIndex(where: { $0.id == person.id }) else { return }
        var copy = person
        copy.updatedAt = Date()
        people[idx] = copy
        save()
    }

    func deletePerson(id: UUID) {
        people.removeAll { $0.id == id }
        if activePersonID == id {
            activePersonID = people.first?.id
        }
        if people.isEmpty {
            load()
        } else {
            save()
        }
    }

    func findOrCreatePerson(named rawName: String?) -> VaultPerson {
        if let raw = rawName.map({ GoutouContactNameSanitizer.clean($0) }),
           !raw.isEmpty,
           raw.count <= 24 {
            let normalized = raw.lowercased()
            if let existing = people.first(where: { GoutouContactNameSanitizer.clean($0.name).lowercased() == normalized }) {
                activePersonID = existing.id
                return existing
            }
            return addPerson(name: raw, relationship: .friend, toneStyle: .naturalEQ)
        }
        if let active = activePerson {
            return active
        }
        return addPerson(name: "默认联系人")
    }

    // MARK: - 记忆 CRUD & 自动去重合并

    @discardableResult
    func addMemory(
        to personID: UUID,
        content: String,
        category: VaultMemoryCategory = .fact,
        importance: Int = 3,
        isPinned: Bool = false,
        source: VaultMemorySource = .manual
    ) -> VaultMemoryItem? {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let idx = people.firstIndex(where: { $0.id == personID })
        else { return nil }
        let item = VaultMemoryItem(
            content: clean,
            category: category,
            importance: importance,
            isPinned: isPinned,
            source: source
        )
        people[idx].memories.insert(item, at: 0)
        people[idx].updatedAt = Date()
        save()
        return item
    }

    func updateMemory(_ item: VaultMemoryItem, for personID: UUID) {
        guard let pIdx = people.firstIndex(where: { $0.id == personID }),
              let mIdx = people[pIdx].memories.firstIndex(where: { $0.id == item.id })
        else { return }
        var updated = item
        updated.updatedAt = Date()
        people[pIdx].memories[mIdx] = updated
        people[pIdx].updatedAt = Date()
        save()
    }

    func deleteMemory(id: UUID, for personID: UUID) {
        guard let pIdx = people.firstIndex(where: { $0.id == personID }) else { return }
        people[pIdx].memories.removeAll { $0.id == id }
        people[pIdx].updatedAt = Date()
        save()
    }

    func togglePinMemory(id: UUID, for personID: UUID) {
        guard let pIdx = people.firstIndex(where: { $0.id == personID }),
              let mIdx = people[pIdx].memories.firstIndex(where: { $0.id == id })
        else { return }
        people[pIdx].memories[mIdx].isPinned.toggle()
        people[pIdx].memories[mIdx].updatedAt = Date()
        save()
    }

    func toggleArchiveMemory(id: UUID, for personID: UUID) {
        guard let pIdx = people.firstIndex(where: { $0.id == personID }),
              let mIdx = people[pIdx].memories.firstIndex(where: { $0.id == id })
        else { return }
        people[pIdx].memories[mIdx].isArchived.toggle()
        people[pIdx].memories[mIdx].updatedAt = Date()
        save()
    }

    @discardableResult
    func mergeAutoMemories(
        _ candidates: [(content: String, category: VaultMemoryCategory, importance: Int, ttlDays: Int?)],
        for personID: UUID
    ) -> [VaultMemoryItem] {
        guard let pIdx = people.firstIndex(where: { $0.id == personID }) else { return [] }
        var existingNorms = Set(people[pIdx].memories.map { Self.normalizeMemory($0.content) })
        var added: [VaultMemoryItem] = []

        for entry in candidates {
            let clean = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 3, clean.count <= 80 else { continue }
            let norm = Self.normalizeMemory(clean)
            guard !norm.isEmpty else { continue }
            let isDuplicate = existingNorms.contains(norm) || existingNorms.contains(where: {
                $0.contains(norm) || norm.contains($0)
            })
            if isDuplicate { continue }
            existingNorms.insert(norm)
            let expiry: Date? = {
                if let days = entry.ttlDays, days > 0 {
                    return Date().addingTimeInterval(TimeInterval(days) * 86400)
                }
                if entry.category == .recent {
                    return Date().addingTimeInterval(14 * 86400)
                }
                return nil
            }()
            let item = VaultMemoryItem(
                content: clean,
                category: entry.category,
                importance: entry.importance,
                isPinned: false,
                source: .aiAuto,
                expiresAt: expiry
            )
            people[pIdx].memories.insert(item, at: 0)
            added.append(item)
        }

        if !added.isEmpty {
            people[pIdx].updatedAt = Date()
            save()
        }
        return added
    }

    @discardableResult
    func mergeAutoMemories(
        _ candidates: [(content: String, category: VaultMemoryCategory, importance: Int)],
        for personID: UUID
    ) -> [VaultMemoryItem] {
        mergeAutoMemories(candidates.map { ($0.content, $0.category, $0.importance, nil) }, for: personID)
    }

    private static func normalizeMemory(_ text: String) -> String {
        let stripped = text.lowercased().filter { $0.isLetter || $0.isNumber }
        return stripped
    }

    // MARK: - 同步到键盘（v5.0.2 安全加固：通用剪贴板严格仅发白名单零密钥胶囊 ≤8 KiB / 300s，绝不泄露 apiKey/档案/私密！）

    @discardableResult
    func syncPrefsAndPersonToKeyboard(
        person: VaultPerson? = nil,
        smartReply: GoutouSmartReplyPacket? = nil,
        decision: GoutouActionDecision? = nil
    ) -> String? {
        keyboardPrefs.save()
        let target = person ?? (smartReply == nil ? activePerson : nil)
        selfProfile.save()
        tasteMemory.save()
        delegationStore.save()
        scopedFeedback.save()

        let memStrings = target?.activeMemories
            .sorted { ($0.isPinned ? 1 : 0, $0.importance) > ($1.isPinned ? 1 : 0, $1.importance) }
            .prefix(24)
            .map { "[\($0.category.rawValue)] \($0.content)" }

        let reminders = target.map { p in
            GoutouMemoryRadar.scanReminders(
                personName: p.name, memories: p.activeMemories.map(\.content), lastUpdated: p.updatedAt
            )
        } ?? []
        let ecg = target.map { p in
            GoutouRelationshipECG.analyze(
                personName: p.name,
                sessions: p.sessions.map { ($0.createdAt, $0.warmthScore, $0.messages) }
            )
        }
        let resolvedPlaybook: GoutouLovePlaybook? = target.map { p in
            if p.latestChatSession != nil, var existing = p.lovePlaybook {
                existing.personName = p.name
                return existing
            }
            return GoutouLovePlaybookEngine.localBaseline(
                personName: p.name,
                memories: p.activeMemories.map(\.content),
                warmthScore: p.latestWarmthScore,
                myCharRatio: ecg?.myCharRatio ?? 0.5,
                lastIncoming: p.latestChatSession?.messages.last(where: { $0.role == .other })?.text ?? ""
            )
        }
        let activeMissions = Array(agentMissions.filter { !$0.isCompleted }.prefix(6))
        let publicSnap = target?.factLedger?.packPublicSnapshot(personID: target?.id).text
        let delegationSummary: String? = target.flatMap { p in
            GoutouDelegationArbitrator.selectSingleRelevant(
                from: delegationStore.delegations,
                activePersonID: p.id
            ).selected.map { "\($0.goal)：\($0.nextStepSummary.isEmpty ? $0.status.rawValue : $0.nextStepSummary)" }
        }
        let now = Date()
        let resolvedDecision: GoutouActionDecision = decision ?? ((smartReply?.replies.isEmpty == false) ? .offer : .hold)
        let currentRev = target?.factLedger?.rev ?? UInt64(max(1, totalAssistCount))

        // App Group（受保护共享容器）专用包：也不放明文 API Key！
        let payload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: smartReply,
            prefs: keyboardPrefs,
            config: nil, // v5.0.2 安全阻断项：绝对禁止经桥包自动传播 apiKey / baseURL！
            activePersonName: target?.name,
            activePersonMemories: memStrings,
            toneDNA: toneDNA,
            reminders: reminders,
            investmentCalibration: ecg?.calibrationInstruction,
            investmentBadge: ecg?.stageBadge,
            customSkills: customSkills,
            lovePlaybook: resolvedPlaybook,
            activePersonID: target?.id,
            agentMissions: activeMissions,
            selfProfile: selfProfile.isEmpty ? nil : selfProfile,
            tasteMemory: tasteMemory.rules.isEmpty ? nil : tasteMemory,
            storyline: target?.storyline,
            lastTurnDiff: target?.lastTurnDiff,
            version: 2,
            eventID: UUID(),
            issuedAt: now,
            expiresAt: now.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds),
            sessionRef: target?.id,
            revision: currentRev,
            decision: resolvedDecision,
            publicSnapshot: publicSnap,
            activeDelegationSummary: delegationSummary,
            fromUntrustedPasteboard: false
        )
        let isForeground = UIApplication.shared.applicationState == .active
        let allowPasteboard = keyboardPrefs.clipboardBridgeTransferEnabled
        GoutouSmartBridge.publish(payload, preservePlainText: isForeground, allowGeneralPasteboard: allowPasteboard)
        guard allowPasteboard else { return nil }
        return GoutouSmartBridge.encodeTextTransfer(payload, now: now)
    }

    /// v5.0.2：撤回某联系人最近一次误识屏，DAG 级联清理所有仅依赖该图的判断与待办，并递增版本后推送同步。
    @discardableResult
    func retractLastShot(for personID: UUID) -> Int {
        guard let idx = people.firstIndex(where: { $0.id == personID }),
              let shotID = people[idx].lastShotID else { return 0 }
        var ledger = people[idx].factLedger ?? GoutouFactLedger()
        let invalidated = ledger.retract(sourceID: shotID)
        people[idx].factLedger = ledger
        people[idx].lastShotID = nil
        people[idx].updatedAt = Date()
        save()
        _ = syncPrefsAndPersonToKeyboard(person: people[idx], smartReply: nil, decision: .hold)
        return invalidated.count
    }

    // MARK: - JSON 备份导出 / 恢复

    func exportBackupJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let snapshot = VaultBackupSnapshot(
            version: 3,
            exportedAt: Date(),
            people: people,
            activePersonID: activePersonID,
            totalAssistCount: totalAssistCount
        )
        guard let data = try? encoder.encode(snapshot) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func importBackupJSON(_ text: String) -> Int? {
        guard let data = text.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(VaultBackupSnapshot.self, from: data),
              !snapshot.people.isEmpty
        else { return nil }
        self.people = snapshot.people
        self.activePersonID = snapshot.activePersonID ?? snapshot.people.first?.id
        self.totalAssistCount = max(self.totalAssistCount, snapshot.totalAssistCount)
        save()
        return snapshot.people.count
    }

    // MARK: - 统一 AI 引擎：一键分析聊天 + 产出下一句 + 自动提炼本地记忆 + 推送键盘

    func analyzeChatAndAutoRemember(
        messages: [GoutouChatClipboardMessage],
        headerTitle: String? = nil,
        temporaryIfUnnamed: Bool = false,
        overridePersonID: UUID? = nil,
        toneOverride: ReplyToneStyle? = nil,
        visionJPEGData: Data? = nil,
        timelineTranscript: String? = nil,
        capturedTimestamps: [String] = [],
        sourceShotID: UUID = UUID(),
        hasReliableIncomingSpeaker: Bool = true
    ) async throws -> SmartAnalysisOutcome {
        let messages = messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !messages.isEmpty else {
            throw NSError(domain: "GoutouVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有识别到聊天内容"])
        }
        guard let config = GoutouConfig.load(), config.isReady, let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> 模型接口」配置 API 与模型"])
        }

        // v5.0.2 (G05-02)：同名联系人 ≥ 2 位或未识别标题时，归属未明禁止调用专属记忆、禁止持久化、对外返回 hold！
        let sanitizedHeader = headerTitle.map { GoutouContactNameSanitizer.clean($0) }
        let titleLength = sanitizedHeader?.count ?? 0
        let duplicateNameMatches = (sanitizedHeader.map { name in people.filter { $0.name == name }.count } ?? 0)
        let ambiguousIdentity = overridePersonID == nil && duplicateNameMatches >= 2
        let temporary = ambiguousIdentity || (temporaryIfUnnamed && overridePersonID == nil && !(1...24).contains(titleLength))
        if ambiguousIdentity {
            let holdPerson = VaultPerson(name: "待确认对象")
            let holdPacket = GoutouSmartReplyPacket(
                personName: holdPerson.name,
                analysis: "未确认当前联系人，已暂停调用专属记忆。",
                tone: "待确认",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages)
            )
            let transfer = syncPrefsAndPersonToKeyboard(person: nil, smartReply: holdPacket, decision: .hold)
            return SmartAnalysisOutcome(
                person: holdPerson,
                analysis: holdPacket.analysis,
                tone: holdPacket.tone,
                warmthScore: 0,
                replies: [],
                addedMemories: [],
                bridgeTransferString: transfer
            )
        }
        let person: VaultPerson
        if temporary {
            person = VaultPerson(name: "临时对话")
        } else if let oid = overridePersonID {
            guard let matched = people.first(where: { $0.id == oid }) else {
                throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "未找到该联系人档案"])
            }
            person = matched
            activePersonID = matched.id
        } else {
            person = findOrCreatePerson(named: sanitizedHeader)
        }

        // v5.0.2 (G01-03)：本地先行执行 B1 语义边界核验——对方明确要求停止联系时，立刻停手并下发 hold 清空旧候选与队列！
        let latestOtherText = messages.last(where: { $0.role == .other })?.text ?? ""
        let priorMeText = messages.last(where: { $0.role == .me })?.text
        let preSemantic = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMeText,
            incomingMessage: latestOtherText,
            reliableSpeaker: hasReliableIncomingSpeaker
        )
        if preSemantic.act == .stop && preSemantic.scope == .contact {
            if !temporary {
                delegationStore.applySemanticUpdate(for: person.id, evaluation: preSemantic)
                delegationStore.save()
            }
            let holdPacket = GoutouSmartReplyPacket(
                personName: person.name,
                analysis: preSemantic.shortWhisper ?? "对方已明确拒绝联系，建议停手别再发。",
                tone: "明确边界",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages),
                pitfallWarning: "对方已明确划出边界，停止继续发消息。"
            )
            let transfer = syncPrefsAndPersonToKeyboard(person: temporary ? nil : person, smartReply: holdPacket, decision: .hold)
            return SmartAnalysisOutcome(
                person: person,
                analysis: holdPacket.analysis,
                tone: holdPacket.tone,
                warmthScore: person.latestWarmthScore,
                replies: [],
                addedMemories: [],
                bridgeTransferString: transfer
            )
        }

        let toneStyle = toneOverride ?? person.toneStyle
        let recentSlice = Array(messages.suffix(24))
        // 严格区分「前情背景」与「屏幕最底端对方最后连续发来的必回消息块」，彻底杜绝 AI 还在回前几句已经翻篇的旧消息！
        var latestTailCount = 0
        if let lastRole = recentSlice.last?.role {
            for msg in recentSlice.reversed() {
                if msg.role == lastRole {
                    latestTailCount += 1
                } else {
                    break
                }
            }
        }
        let splitIndex = max(0, recentSlice.count - latestTailCount)
        let backgroundMsgs = Array(recentSlice[0..<splitIndex])
        let latestTurnMsgs = Array(recentSlice[splitIndex..<recentSlice.count])

        func formatLines(_ list: [GoutouChatClipboardMessage]) -> String {
            list.enumerated().map { idx, msg in
                let speaker = (msg.role == .me) ? "我" : "对方(\(person.name))"
                return "[\(idx + 1)] \(speaker): \(msg.text)"
            }.joined(separator: "\n")
        }

        let transcript = recentSlice.map { msg -> String in
            let speaker = (msg.role == .me) ? "我" : "对方(\(person.name))"
            return "\(speaker): \(msg.text)"
        }.joined(separator: "\n")
        let backgroundTranscript = formatLines(backgroundMsgs)
        let latestTurnTranscript = formatLines(latestTurnMsgs)
        let latestIsFromOther = latestTurnMsgs.last?.role == .other

        let chosenMemories: [VaultMemoryItem]
        if GoutouSemanticEngine.shared.isAvailable {
            chosenMemories = GoutouSemanticEngine.shared.rankMemories(person.activeMemories, forQuery: transcript, limit: 15)
        } else {
            chosenMemories = Array(
                person.activeMemories
                    .sorted { ($0.isPinned ? 1 : 0, $0.importance) > ($1.isPinned ? 1 : 0, $1.importance) }
                    .prefix(15)
            )
        }
        let topMemories = chosenMemories
            .map { "- [\($0.category.rawValue)] \($0.content)" }
            .joined(separator: "\n")
        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: latestTurnTranscript + "\n" + transcript, maxDocs: 2)
        // v5.0.2 (B4)：严格经过来源过滤器，原样照抄 AI 建议绝不喂回 Tone DNA 或实时口吻镜像！
        let priorSuggested = person.latestChatSession?.replies ?? []
        let myRecentTexts = recentSlice.filter { $0.role == .me }.map(\.text)
        let filteredOriginals = myRecentTexts.filter { sent in
            GoutouOriginFilter.assess(
                actualSent: sent,
                candidateSuggestions: priorSuggested,
                sourceKnown: !priorSuggested.isEmpty,
                autoLearnEnabled: toneDNA.autoLearnFromKeyboard
            ).allowToneDNASample
        }
        let filteredMirrorTexts = myRecentTexts.filter { sent in
            GoutouOriginFilter.assess(
                actualSent: sent,
                candidateSuggestions: priorSuggested,
                sourceKnown: !priorSuggested.isEmpty,
                autoLearnEnabled: toneDNA.autoLearnFromKeyboard
            ).allowLiveVoiceMirror
        }
        if !filteredOriginals.isEmpty && toneDNA.autoLearnFromKeyboard && !temporary {
            let myNewSamples = filteredOriginals.map {
                GoutouToneDNASample(scenario: "识屏聊天", incoming: "", userReply: $0, source: .ocrMine)
            }
            _ = toneDNA.ingest(myNewSamples)
            toneDNA.save()
        }
        let liveVoiceBlock = GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: filteredMirrorTexts)
        let dnaBlock = toneDNA.promptInjectionBlock(
            forContext: latestTurnTranscript,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled
        )
        let intimacyBlock = GoutouIntimacyScale.instruction(for: person.latestWarmthScore)
        let personaBlock = GoutouMicroPersonaCatalog.instruction(for: keyboardPrefs.activeMicroPersona)
        let mbtiBlock = GoutouMBTIGuide.strategy(for: keyboardPrefs.activeTargetMBTI)
        let ecg = GoutouRelationshipECG.analyze(
            personName: person.name,
            sessions: person.sessions.map { ($0.createdAt, $0.warmthScore, $0.messages) }
        )
        let priorSelfLearning = person.lovePlaybook?.agentPlan?.selfLearning
        let grandmasterSchema = GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
            personName: person.name,
            relationship: person.relationship.rawValue,
            memories: chosenMemories.map(\.content),
            ecgSummary: "\(ecg.stageBadge)（我方字数占比 \(Int((ecg.myCharRatio * 100).rounded()))%）",
            previousScore: person.latestWarmthScore,
            priorSelfLearning: priorSelfLearning
        )

        let anchorRule = latestIsFromOther
            ? "【绝对锚定最新消息红线】聊天按时间从上到下排列，最底端的【此刻必须直接回应的最新消息】才是对方刚刚发的话！严禁再去回复【前情背景】里早已聊完翻篇的旧句子！每一条 reply_options 都必须直接承接最底端那句最新消息！"
            : "【最新状态说明】最底端消息是「我」刚发出的，对方暂未回复：先在 timing 里判断此刻是否应该忍住别追发（避免暴露需求感），同时给出 5~6 条如果稍后要自然补句/换话题/轻松拉回时可以直接发的高质量备选。"

        let systemPrompt = """
        你是「狗头军师智能体（Goutou Autonomous Dating Agent）」——融合完整版 goutoujunshi 43 篇心理学与高情商实战知识库、实时本人原声镜像、以及顶级恋爱高手自主持续运营大脑。
        \(anchorRule)
        \(GoutouAgentCouncilProtocol.internalVettingInstruction)
        【当前亲密度与人设】\(intimacyBlock) 微人设：\(personaBlock)。\(mbtiBlock)
        \(liveVoiceBlock)
        \(dnaBlock)
        \(routed.promptBlock)
        \(grandmasterSchema)

        你的目标：基于全盘局势与对方最新一句话，一次性输出：
        1. `analysis`：一句直击要害的局势判断（≤24字）
        2. `tone`：对方当下表面情绪（≤14字）
        3. `subtext`：对方发最新这句话的真实潜台词（≤45字）
        4. `reply_options`：恰好 6 条角度完全拉开、零 AI 味、高度贴合本人原声口吻的「可直接发微信回复」，每条含 `tag`（策略定位如 推拉接梗/反客为主/松弛共情/埋钩引探/轻撩升温/冷静留白）、`text`（微信原话，不带序号）、`expected_reaction`（发完这句预期对方怎么回，≤20字）！同时把这 6 条纯文本同步放进 `replies` 数组。
        5. `follow_ups`：3 条发送后的分支应对预案（对方积极 / 对方含糊 / 对方冷淡）
        6. `new_memories`：本段聊天中值得长期记住的新事实/偏好/关系/事件/近况（最多 3 条；没有就返回 []）
        7. `playbook`：完整的狗头军师智能体全维度操盘对象（含 timing / subtext_xray / outcome_forecast / three_move_plan / moments_bait / date_blueprint / self_learning / missing_intel / stop_loss）

        必须只返回严格合法 JSON，不要输出任何额外解释或 Markdown 代码块：
        {
          "analysis": "一句话局势判断",
          "tone": "对方表面情绪",
          "subtext": "对方最新这句话背后的真实内心潜台词",
          "reply_options": [
            {"tag": "推拉接梗", "text": "可直接发的零AI味短句", "expected_reaction": "预期对方怎么回"},
            {"tag": "反客为主", "text": "...", "expected_reaction": "..."},
            {"tag": "松弛共情", "text": "...", "expected_reaction": "..."},
            {"tag": "埋钩引探", "text": "...", "expected_reaction": "..."},
            {"tag": "轻撩升温", "text": "...", "expected_reaction": "..."},
            {"tag": "冷静留白", "text": "...", "expected_reaction": "..."}
          ],
          "replies": ["回复1", "回复2", "回复3", "回复4", "回复5", "回复6"],
          "follow_ups": ["对方积极：...", "对方含糊：...", "对方冷淡：..."],
          "new_memories": [
            {"content": "记住的一句具体事实", "category": "偏好", "importance": 4}
          ],
          "playbook": { ...如上全维度智能体结构... }
        }
        category 只能取：事实 / 偏好 / 关系 / 沟通 / 事件 / 近况 / 其他。
        """

        let turnDiff = GoutouTurnDiffEngine.compute(
            previousMessages: person.latestChatSession?.messages ?? [],
            previousSuggestedReplies: person.latestChatSession?.replies ?? [],
            currentMessages: messages,
            timestamps: capturedTimestamps
        )
        let realTimeContext = GoutouAgentWebTools.currentRealTimeContext(city: selfProfile.city)
        var liveWorldNote: String? = nil
        if config.liveWebSearchEnabled,
           let query = GoutouAgentWebTools.extractSearchQuery(from: latestTurnTranscript, city: selfProfile.city) {
            liveWorldNote = await GoutouAgentWebTools.fetchLiveSnippet(query: query, timeoutSeconds: 2.0)
        }
        let visionInstruction = (config.visionEnabled && visionJPEGData != nil)
            ? "【👁️ 多模态视觉直读已开启】我同时附上了裁剪后的真实微信聊天截图！请直接看图识别她发的自拍/美食/宠物/表情包含义/语音条秒数/撤回与拍一拍，并写进 `visual_cue`。"
            : ""
        let userPrompt = """
        【联系人】\(person.name)（关系：\(person.relationship.rawValue)）
        【真实时间与环境】\(realTimeContext)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        \(person.storyline?.promptBlock() ?? "")
        \(turnDiff?.promptBlock() ?? "")
        \(liveWorldNote.map { "【🌐 现实世界实时检索情报（可直接自然融入回复细节，告别编空气！）】\n\($0)" } ?? "")
        \(visionInstruction)
        【期望回复风格】\(toneStyle.rawValue)：\(toneStyle.instruction)
        【已有本地记忆】
        \(topMemories.isEmpty ? "（暂无）" : topMemories)
        \(timelineTranscript.map { "【带微信时间戳完整对话流（注意回复间隔时长！）】\n\($0)" } ?? "")

        【前情背景（按时间从旧到新，已聊完仅作参考，禁止回这些旧句！）】
        \(backgroundTranscript.isEmpty ? "（无前情，下方即为开场消息）" : backgroundTranscript)

        【此刻必须直接回应的最新消息（时间最新，位于屏幕最底端！）】
        \(latestTurnTranscript)
        """

        let currentChatFP = GoutouLovePlaybookEngine.chatFingerprint(messages: messages)
        let prevScoreFP = person.lovePlaybook?.sourceFingerprint
            ?? person.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) }
        let hasPriorScore = (person.lovePlaybook?.isFromLLM == true) || (person.latestChatSession != nil && person.latestWarmthScore > 0)

        let requestID = UUID()
        latestAnalysisID = requestID
        let raw = try await sendChatCompletion(
            config: config,
            url: url,
            system: systemPrompt,
            user: userPrompt,
            temperature: 0.45,
            imageJPEGData: config.visionEnabled ? visionJPEGData : nil
        )
        guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
            throw CancellationError()
        }
        let parsed = try parseSmartJSON(
            raw,
            personName: person.name,
            existingMemories: chosenMemories.map(\.content),
            fallbackScore: person.latestWarmthScore,
            previousFingerprint: prevScoreFP,
            currentFingerprint: currentChatFP,
            hasPriorLLMScore: hasPriorScore,
            priorSelfLearning: priorSelfLearning,
            priorAgentPlan: person.lovePlaybook?.agentPlan,
            priorPlaybook: person.lovePlaybook
        )
        let hasIncoming = hasReliableIncomingSpeaker && messages.suffix(24).contains { $0.role == .other }
        let score = hasIncoming ? parsed.playbook.intimacyScore : person.latestWarmthScore

        // 1. 自动提炼并去重写入本地记忆
        let added = temporary || !hasIncoming ? [] : mergeAutoMemories(parsed.memories, for: person.id)

        // 2. 记录历史复盘会话（若同一张聊天截图重复测试未发送新消息，原地更新而非重复堆叠会话）+ 稳定更新亲密度
        let session = SavedChatSession(
            id: UUID(),
            createdAt: Date(),
            messages: messages,
            analysis: parsed.analysis,
            tone: parsed.tone,
            replies: parsed.replies,
            warmthScore: score,
            addedMemoriesCount: added.count
        )
        var updatedPerson = person
        if !temporary {
            guard let current = people.first(where: { $0.id == person.id }) else { throw CancellationError() }
            updatedPerson = current
            var ledger = updatedPerson.factLedger ?? GoutouFactLedger()
            let shotEv = GoutouEvidence(
                personID: updatedPerson.id,
                source: .shot,
                sourceShotID: sourceShotID,
                actor: hasIncoming ? .other : .unknown,
                observedAt: Date(),
                visibility: .sharedVisible,
                excerpt: String(latestOtherText.prefix(40))
            )
            ledger.addEvidence(shotEv)
            for m in added {
                ledger.addClaim(GoutouClaim(
                    personID: updatedPerson.id,
                    kind: .fact,
                    state: .verifiedSent,
                    origin: .unknown,
                    visibility: .sharedVisible,
                    sourceShotID: sourceShotID,
                    supportSets: [[shotEv.id]],
                    summary: String(m.content.prefix(22))
                ))
            }
            updatedPerson.factLedger = ledger
            updatedPerson.lastShotID = sourceShotID
            delegationStore.applySemanticUpdate(for: updatedPerson.id, evaluation: preSemantic)
            _ = GoutouAdviceAuditEngine.audit(adviceHistory: &updatedPerson.adviceHistory, latestOtherText: latestOtherText)
        }
        if let first = updatedPerson.sessions.first,
           !currentChatFP.isEmpty,
           GoutouLovePlaybookEngine.chatFingerprint(messages: first.messages) == currentChatFP {
            updatedPerson.sessions[0] = session
        } else {
            updatedPerson.sessions.insert(session, at: 0)
            updatedPerson.sessions = Array(updatedPerson.sessions.prefix(20))
        }
        if hasIncoming { updatedPerson.lovePlaybook = parsed.playbook }
        if let turnDiff { updatedPerson.lastTurnDiff = turnDiff }
        if let ep = parsed.storylineUpdate, !ep.isEmpty {
            var sl = updatedPerson.storyline ?? GoutouRollingStoryline()
            sl.appendEpisode(
                summary: ep,
                openHook: parsed.openHook ?? "",
                causalOutcome: turnDiff?.summaryLine ?? "",
                goal: parsed.activeGoal,
                progress: parsed.goalProgress
            )
            updatedPerson.storyline = sl
        }
        updatedPerson.updatedAt = Date()
        if !temporary, let idx = people.firstIndex(where: { $0.id == person.id }) {
            people[idx] = updatedPerson
        }
        totalAssistCount += 1
        save()

        // 3. 写入 SharedChatStore（如有 App Group）+ 发布 SmartReplyPacket 到键盘顶栏！
        let payloadForStore = GoutouChatClipboardPayload(messages: messages)
        _ = try? SharedChatStore().save(payloadForStore)

        let packet = GoutouSmartReplyPacket(
            personName: updatedPerson.name,
            analysis: parsed.analysis,
            tone: parsed.tone,
            replies: parsed.replies,
            messages: messages,
            generatedAt: Date(),
            fingerprint: SharedChatFingerprint.make(messages: messages),
            matchedGuides: routed.titles.isEmpty ? nil : routed.titles,
            subtext: parsed.subtext,
            followUps: parsed.followUps.isEmpty ? nil : parsed.followUps,
            replyOptions: parsed.replyOptions.isEmpty ? nil : parsed.replyOptions,
            visualCue: parsed.visualCue,
            pitfallWarning: parsed.pitfallWarning,
            worldContextNote: liveWorldNote
        )
        let transfer = syncPrefsAndPersonToKeyboard(person: updatedPerson, smartReply: packet)

        return SmartAnalysisOutcome(
            person: updatedPerson,
            analysis: parsed.analysis,
            tone: parsed.tone,
            warmthScore: score,
            replies: parsed.replies,
            addedMemories: added,
            bridgeTransferString: transfer
        )
    }

    // MARK: - v5.0.0 System 1 现场智能体极速脑（多模态视觉 + 时间戳 + 跨屏差分闭环 + 三层活记忆 + 真实世界联网 + 拒绝填表只出 4 条高杀伤精句）

    func analyzeChatFastLane(
        messages: [GoutouChatClipboardMessage],
        headerTitle: String? = nil,
        temporaryIfUnnamed: Bool = false,
        overridePersonID: UUID? = nil,
        toneOverride: ReplyToneStyle? = nil,
        visionJPEGData: Data? = nil,
        timelineTranscript: String? = nil,
        capturedTimestamps: [String] = [],
        sourceShotID: UUID = UUID(),
        hasReliableIncomingSpeaker: Bool = true
    ) async throws -> SmartAnalysisOutcome {
        let messages = messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !messages.isEmpty else {
            throw NSError(domain: "GoutouVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有识别到聊天内容"])
        }
        guard let config = GoutouConfig.load(), config.isReady, let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> 模型接口」配置 API 与模型"])
        }

        let sanitizedHeader = headerTitle.map { GoutouContactNameSanitizer.clean($0) }
        let titleLength = sanitizedHeader?.count ?? 0
        let duplicateNameMatches = (sanitizedHeader.map { name in people.filter { $0.name == name }.count } ?? 0)
        let ambiguousIdentity = overridePersonID == nil && duplicateNameMatches >= 2
        let temporary = ambiguousIdentity || (temporaryIfUnnamed && overridePersonID == nil && !(1...24).contains(titleLength))
        if ambiguousIdentity {
            let holdPerson = VaultPerson(name: "待确认对象")
            let holdPacket = GoutouSmartReplyPacket(
                personName: holdPerson.name,
                analysis: "未确认当前联系人，已暂停调用专属记忆。",
                tone: "待确认",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages)
            )
            let transfer = syncPrefsAndPersonToKeyboard(person: nil, smartReply: holdPacket, decision: .hold)
            return SmartAnalysisOutcome(
                person: holdPerson,
                analysis: holdPacket.analysis,
                tone: holdPacket.tone,
                warmthScore: 0,
                replies: [],
                addedMemories: [],
                bridgeTransferString: transfer
            )
        }
        let person: VaultPerson
        if temporary {
            person = VaultPerson(name: "临时对话")
        } else if let oid = overridePersonID {
            guard let matched = people.first(where: { $0.id == oid }) else {
                throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "未找到该联系人档案"])
            }
            person = matched
            activePersonID = matched.id
        } else {
            person = findOrCreatePerson(named: sanitizedHeader)
        }

        let latestOtherText = messages.last(where: { $0.role == .other })?.text ?? ""
        let priorMeText = messages.last(where: { $0.role == .me })?.text
        let preSemantic = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMeText,
            incomingMessage: latestOtherText,
            reliableSpeaker: hasReliableIncomingSpeaker
        )
        if preSemantic.act == .stop && preSemantic.scope == .contact {
            if !temporary {
                delegationStore.applySemanticUpdate(for: person.id, evaluation: preSemantic)
                delegationStore.save()
            }
            let holdPacket = GoutouSmartReplyPacket(
                personName: person.name,
                analysis: preSemantic.shortWhisper ?? "对方已明确拒绝联系，建议停手别再发。",
                tone: "明确边界",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages),
                pitfallWarning: "对方已明确划出边界，停止继续发消息。"
            )
            let transfer = syncPrefsAndPersonToKeyboard(person: temporary ? nil : person, smartReply: holdPacket, decision: .hold)
            return SmartAnalysisOutcome(
                person: person,
                analysis: holdPacket.analysis,
                tone: holdPacket.tone,
                warmthScore: person.latestWarmthScore,
                replies: [],
                addedMemories: [],
                bridgeTransferString: transfer
            )
        }

        let toneStyle = toneOverride ?? person.toneStyle
        let recentSlice = Array(messages.suffix(14))
        var latestTailCount = 0
        if let lastRole = recentSlice.last?.role {
            for msg in recentSlice.reversed() {
                if msg.role == lastRole { latestTailCount += 1 } else { break }
            }
        }
        let splitIndex = max(0, recentSlice.count - latestTailCount)
        let backgroundMsgs = Array(recentSlice[0..<splitIndex])
        let latestTurnMsgs = Array(recentSlice[splitIndex..<recentSlice.count])

        func formatCompact(_ list: [GoutouChatClipboardMessage]) -> String {
            list.map { msg in
                "\(msg.role == .me ? "我" : "TA"): \(msg.text)"
            }.joined(separator: "\n")
        }
        let backgroundTranscript = formatCompact(backgroundMsgs)
        let latestTurnTranscript = formatCompact(latestTurnMsgs)
        let latestIsFromOther = latestTurnMsgs.last?.role == .other

        // 1. 跨屏自动差分：还原用户上轮到底发了什么 & 她真实反应是升温还是变冷！
        let turnDiff = GoutouTurnDiffEngine.compute(
            previousMessages: person.latestChatSession?.messages ?? [],
            previousSuggestedReplies: person.latestChatSession?.replies ?? [],
            currentMessages: messages,
            timestamps: capturedTimestamps
        )

        // 2. 现实世界时间感 + 2s 极速联网检索（聊到吃/玩/电影/展/天气时直接查真实细节）
        let realTimeContext = GoutouAgentWebTools.currentRealTimeContext(city: selfProfile.city)
        var liveWorldNote: String? = nil
        if config.liveWebSearchEnabled,
           let query = GoutouAgentWebTools.extractSearchQuery(from: latestTurnTranscript, city: selfProfile.city) {
            liveWorldNote = await GoutouAgentWebTools.fetchLiveSnippet(query: query, timeoutSeconds: 1.8)
        }

        let chosenMemories: [VaultMemoryItem] = Array(
            person.activeMemories
                .sorted { ($0.isPinned ? 1 : 0, $0.importance) > ($1.isPinned ? 1 : 0, $1.importance) }
                .prefix(6)
        )
        let topMemories = chosenMemories.map { "- \($0.content)" }.joined(separator: "\n")

        // v5.0.2 (B4)：快速通道同样经过来源过滤器，阻断 AI 照抄自己形成回音室！
        let priorSuggested = person.latestChatSession?.replies ?? []
        let myRecentTexts = recentSlice.filter { $0.role == .me }.map(\.text)
        let filteredOriginals = myRecentTexts.filter { sent in
            GoutouOriginFilter.assess(
                actualSent: sent,
                candidateSuggestions: priorSuggested,
                sourceKnown: !priorSuggested.isEmpty,
                autoLearnEnabled: toneDNA.autoLearnFromKeyboard
            ).allowToneDNASample
        }
        let filteredMirrorTexts = myRecentTexts.filter { sent in
            GoutouOriginFilter.assess(
                actualSent: sent,
                candidateSuggestions: priorSuggested,
                sourceKnown: !priorSuggested.isEmpty,
                autoLearnEnabled: toneDNA.autoLearnFromKeyboard
            ).allowLiveVoiceMirror
        }
        if !filteredOriginals.isEmpty && toneDNA.autoLearnFromKeyboard && !temporary {
            let myNewSamples = filteredOriginals.map {
                GoutouToneDNASample(scenario: "识屏聊天", incoming: "", userReply: $0, source: .ocrMine)
            }
            _ = toneDNA.ingest(myNewSamples)
            toneDNA.save()
        }
        let liveVoiceBlock = GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: filteredMirrorTexts)
        let dnaBlock = toneDNA.promptInjectionBlock(
            forContext: latestTurnTranscript,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled
        )
        let anchorRule = latestIsFromOther
            ? "绝对锚定最底端【最新消息】：4 条回复必须直接承接最后一句（及最新图片/表情包），严禁回前情旧话！"
            : "最底端是「我」刚发的：先在 timing 判是否应该忍住别追发，同时给 4 条稍后自然补句/破冰备选。"

        let visionRule = (config.visionEnabled && visionJPEGData != nil)
            ? "我附上了真实微信截图：请直接看清图片/自拍/表情包/语音秒数/头像氛围，用一句话总结进 `visual_cue`。"
            : ""

        let systemPrompt = """
        你是「狗头军师 AI Agent」——情商 200 的实战私人军师，不是背心理学名词的填表机器！
        \(anchorRule)
        \(visionRule)
        硬规则：
        1. 彻底拒绝空话套话（禁用“保持松弛感/别暴露需求感/哈哈确实/理解你/抱抱/加油哦/辛苦了”）；
        2. 宁缺毋滥，只给 **4 条角度彻底拉开、6~22 字真正像真人随口发的微信原话**，不凑数；
        3. 如果你发现用户前面聊偏了或发错会翻车，必须在 `pitfall_warning` 一针见血拦住他；
        4. 若有真实世界情报或用户真实档案，自然融入细节，严禁编造用户不存在的生活！
        \(tasteMemory.promptBlock())
        \(liveVoiceBlock)
        \(dnaBlock)
        只返回严格合法 JSON（不要解释和 Markdown 代码块）：
        {"visual_cue":"≤28字看图+时间差洞察(无图则写时间差/情绪观察)","analysis":"≤28字一针见血局势真诊断(直指她真实水温与前句得失)","tone":"≤10字情绪","subtext":"≤34字她真实内心OS","pitfall_warning":"≤24字此刻最易踩的1个翻车雷区","intimacy_score":\(person.latestWarmthScore),"timing":{"action":"秒回|缓回|先不回","wait_window":"如3-8分钟或晾25分钟","should_reply_now":true,"reason":"≤20字"},"reply_options":[{"tag":"最稳杀招","text":"微信原话","expected_reaction":"≤16字预期她怎么回"},{"tag":"轻推拉","text":"...","expected_reaction":"..."},{"tag":"反客为主","text":"...","expected_reaction":"..."},{"tag":"进退留白","text":"...","expected_reaction":"..."}],"storyline_update":"≤26字本轮剧情进展摘要","open_hook":"≤16字可延续钩子","active_goal":"≤16字当前阶段推进目标","goal_progress":\(person.storyline?.goalProgress ?? 20),"new_memories":[{"content":"新事实(无则[])","category":"偏好","importance":4,"ttl_days":0}]}
        """

        let userPrompt = """
        对象：\(person.name)（\(person.relationship.rawValue)，当前\(person.latestWarmthScore)°，风格：\(toneStyle.rawValue)）
        \(realTimeContext)
        \(selfProfile.promptBlock())
        \(person.storyline?.promptBlock() ?? "")
        \(turnDiff?.promptBlock() ?? "")
        \(liveWorldNote.map { "【🌐 现实世界实时检索】\($0)" } ?? "")
        \(topMemories.isEmpty ? "" : "有效记忆：\n\(topMemories)")
        \(timelineTranscript.map { "带时间完整对话流：\n\($0)" } ?? "")
        \(backgroundTranscript.isEmpty ? "" : "前情（仅参考勿回）：\n\(backgroundTranscript)")
        最新消息（必回）：
        \(latestTurnTranscript)
        """

        let currentChatFP = GoutouLovePlaybookEngine.chatFingerprint(messages: messages)
        let prevScoreFP = person.lovePlaybook?.sourceFingerprint
            ?? person.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) }
        let hasPriorScore = (person.lovePlaybook?.isFromLLM == true) || (person.latestChatSession != nil && person.latestWarmthScore > 0)

        let requestID = UUID()
        latestAnalysisID = requestID
        let raw = try await sendChatCompletion(
            config: config,
            url: url,
            system: systemPrompt,
            user: userPrompt,
            temperature: 0.42,
            maxTokens: 1600,
            timeoutSeconds: 30,
            imageJPEGData: config.visionEnabled ? visionJPEGData : nil
        )
        guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
            throw CancellationError()
        }
        let parsed = try parseSmartJSON(
            raw,
            personName: person.name,
            existingMemories: chosenMemories.map(\.content),
            fallbackScore: person.latestWarmthScore,
            previousFingerprint: prevScoreFP,
            currentFingerprint: currentChatFP,
            hasPriorLLMScore: hasPriorScore,
            priorSelfLearning: person.lovePlaybook?.agentPlan?.selfLearning,
            priorAgentPlan: person.lovePlaybook?.agentPlan,
            priorPlaybook: person.lovePlaybook
        )
        let hasIncoming = hasReliableIncomingSpeaker && messages.suffix(14).contains { $0.role == .other }
        let score = hasIncoming ? parsed.playbook.intimacyScore : person.latestWarmthScore
        let added = temporary || !hasIncoming ? [] : mergeAutoMemories(Array(parsed.memories.prefix(2)), for: person.id)

        let session = SavedChatSession(
            id: UUID(),
            createdAt: Date(),
            messages: messages,
            analysis: parsed.analysis,
            tone: parsed.tone,
            replies: parsed.replies,
            warmthScore: score,
            addedMemoriesCount: added.count
        )
        var updatedPerson = person
        if !temporary {
            guard let current = people.first(where: { $0.id == person.id }) else { throw CancellationError() }
            updatedPerson = current
            var ledger = updatedPerson.factLedger ?? GoutouFactLedger()
            let shotEv = GoutouEvidence(
                personID: updatedPerson.id,
                source: .shot,
                sourceShotID: sourceShotID,
                actor: hasIncoming ? .other : .unknown,
                observedAt: Date(),
                visibility: .sharedVisible,
                excerpt: String(latestOtherText.prefix(40))
            )
            ledger.addEvidence(shotEv)
            for m in added {
                ledger.addClaim(GoutouClaim(
                    personID: updatedPerson.id,
                    kind: .fact,
                    state: .verifiedSent,
                    origin: .unknown,
                    visibility: .sharedVisible,
                    sourceShotID: sourceShotID,
                    supportSets: [[shotEv.id]],
                    summary: String(m.content.prefix(22))
                ))
            }
            updatedPerson.factLedger = ledger
            updatedPerson.lastShotID = sourceShotID
            delegationStore.applySemanticUpdate(for: updatedPerson.id, evaluation: preSemantic)
            _ = GoutouAdviceAuditEngine.audit(adviceHistory: &updatedPerson.adviceHistory, latestOtherText: latestOtherText)
        }
        if let first = updatedPerson.sessions.first,
           !currentChatFP.isEmpty,
           GoutouLovePlaybookEngine.chatFingerprint(messages: first.messages) == currentChatFP {
            updatedPerson.sessions[0] = session
        } else {
            updatedPerson.sessions.insert(session, at: 0)
            updatedPerson.sessions = Array(updatedPerson.sessions.prefix(20))
        }
        if hasIncoming { updatedPerson.lovePlaybook = parsed.playbook }
        if let turnDiff {
            updatedPerson.lastTurnDiff = turnDiff
            // v5.0.2 (B1)：不再仅凭单轮启发式信号向 selfLearning 写入成败经验，只保留中性事实摘要！
            if var pb = updatedPerson.lovePlaybook, var plan = pb.agentPlan {
                plan.selfLearning.lastTurnReview = turnDiff.summaryLine
                pb.agentPlan = plan
                updatedPerson.lovePlaybook = pb
            }
        }
        if let ep = parsed.storylineUpdate, !ep.isEmpty {
            var sl = updatedPerson.storyline ?? GoutouRollingStoryline()
            sl.appendEpisode(
                summary: ep,
                openHook: parsed.openHook ?? "",
                causalOutcome: turnDiff?.summaryLine ?? "",
                goal: parsed.activeGoal,
                progress: parsed.goalProgress
            )
            updatedPerson.storyline = sl
        }
        updatedPerson.updatedAt = Date()
        if !temporary, let idx = people.firstIndex(where: { $0.id == person.id }) {
            people[idx] = updatedPerson
        }
        totalAssistCount += 1
        save()

        let payloadForStore = GoutouChatClipboardPayload(messages: messages)
        _ = try? SharedChatStore().save(payloadForStore)

        let packet = GoutouSmartReplyPacket(
            personName: updatedPerson.name,
            analysis: parsed.analysis,
            tone: parsed.tone,
            replies: parsed.replies,
            messages: messages,
            generatedAt: Date(),
            fingerprint: SharedChatFingerprint.make(messages: messages),
            matchedGuides: nil,
            subtext: parsed.subtext,
            followUps: parsed.followUps.isEmpty ? nil : parsed.followUps,
            replyOptions: parsed.replyOptions.isEmpty ? nil : parsed.replyOptions,
            visualCue: parsed.visualCue,
            pitfallWarning: parsed.pitfallWarning,
            worldContextNote: liveWorldNote
        )
        let transfer = syncPrefsAndPersonToKeyboard(person: updatedPerson, smartReply: packet)

        return SmartAnalysisOutcome(
            person: updatedPerson,
            analysis: parsed.analysis,
            tone: parsed.tone,
            warmthScore: score,
            replies: parsed.replies,
            addedMemories: added,
            bridgeTransferString: transfer
        )
    }

    // MARK: - AI 实时语气改写 / 润色

    func rewriteMessage(
        input: String,
        isIncomingMessage: Bool,
        person: VaultPerson?,
        tone: ReplyToneStyle
    ) async throws -> [String] {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        guard let config = GoutouConfig.load(), config.isReady, let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> 模型接口」配置 API 与模型"])
        }

        let memoryHints = (person?.activeMemories.prefix(8).map { "- \($0.content)" } ?? []).joined(separator: "\n")
        let taskDesc = isIncomingMessage
            ? "对方刚发来了下面这句话，请帮我直接生成 3 条高情商回复。"
            : "我打算发下面这句大白话，请帮我润色改写成 3 条更高情商、更好听、像真人聊天的版本。"

        let systemPrompt = """
        你是「狗头军师」中文高情商表达专家。
        \(taskDesc)
        风格要求：\(tone.rawValue)（\(tone.instruction)）。
        只返回严格 JSON：{"replies": ["版本1", "版本2", "版本3"]}，不要任何多余说明或序号。
        """

        let userPrompt = """
        \(person.map { "对象：\($0.name)（\($0.relationship.rawValue)）" } ?? "")
        \(memoryHints.isEmpty ? "" : "已知记忆：\n\(memoryHints)")
        原文：
        \(clean)
        """

        let raw = try await sendChatCompletion(config: config, url: url, system: systemPrompt, user: userPrompt)
        let jsonString = extractJSONObject(from: raw)
        guard let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = dict["replies"] as? [String]
        else {
            throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "模型返回格式异常，请重试"])
        }
        let replies = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !replies.isEmpty else {
            throw NSError(domain: "GoutouVault", code: 4, userInfo: [NSLocalizedDescriptionKey: "模型未返回有效回复"])
        }
        totalAssistCount += 1
        save()
        return Array(replies.prefix(3))
    }

    // MARK: - 通用快捷对话（给 Tone DNA 对练、朋友圈破冰与超级智能体总参谋共用）

    func rawQuickChat(config: GoutouConfig, system: String, user: String, temperature: Double = 0.55, imageJPEGData: Data? = nil) async throws -> String {
        guard let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 10, userInfo: [NSLocalizedDescriptionKey: "Base URL 格式无效"])
        }
        return try await sendChatCompletion(
            config: config,
            url: url,
            system: system,
            user: user,
            temperature: temperature,
            imageJPEGData: config.visionEnabled ? imageJPEGData : nil
        )
    }

    func addAgentMission(_ mission: GoutouAgentMission) {
        agentMissions = GoutouAgentMissionStore.upsert(mission)
        syncPrefsAndPersonToKeyboard()
    }

    func completeAgentMission(id: UUID) {
        agentMissions = GoutouAgentMissionStore.markCompleted(id: id)
        syncPrefsAndPersonToKeyboard()
    }

    func deleteAgentMission(id: UUID) {
        agentMissions = GoutouAgentMissionStore.remove(id: id)
        syncPrefsAndPersonToKeyboard()
    }

    /// 主动调用大模型为指定联系人重算「实时 AI 亲密度 + S1~S6 恋爱推进框架 + 女生情报缺口 + 及时止损判决」，并同步到键盘！
    func recalculateLovePlaybook(for personID: UUID) async throws -> GoutouLovePlaybook {
        guard let cfg = GoutouConfig.load(), cfg.isReady, let url = cfg.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> AI 模型接口」配置模型"])
        }
        guard let p = people.first(where: { $0.id == personID }) else {
            throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "未找到该联系人档案"])
        }
        let mems = p.activeMemories.map(\.content)
        let ecg = GoutouRelationshipECG.analyze(
            personName: p.name,
            sessions: p.sessions.map { ($0.createdAt, $0.warmthScore, $0.messages) }
        )
        // 会话按新到旧保存，拼接时换成正序，确保截取的是最新 20 条。
        let recentMessages = p.sessions.prefix(3).reversed().flatMap(\.messages)
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard recentMessages.suffix(20).contains(where: { $0.role == .other }) else {
            throw NSError(domain: "GoutouVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "请先识屏或导入聊天记录"])
        }
        let recentChat = recentMessages.suffix(20).map { msg in
            "\(msg.role == .me ? "我" : "对方"): \(msg.text)"
        }.joined(separator: "\n")

        let priorOps = p.lovePlaybook?.agentPlan?.selfLearning
        let system = GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
            personName: p.name,
            relationship: p.relationship.rawValue,
            memories: mems,
            ecgSummary: "\(ecg.stageBadge)（我方字数占比 \(Int((ecg.myCharRatio * 100).rounded()))%，我提问\(ecg.myQuestionCount)次 vs TA提问\(ecg.otherQuestionCount)次）",
            previousScore: p.latestWarmthScore,
            priorSelfLearning: priorOps
        ) + "\n只返回严格 JSON 对象（含 `playbook` 字段），不要输出额外说明。"

        let recentFP = GoutouLovePlaybookEngine.chatFingerprint(messages: Array(recentMessages.suffix(20)))
        let prevScoreFP = p.lovePlaybook?.sourceFingerprint
            ?? p.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) }
        let hasPriorScore = (p.lovePlaybook?.isFromLLM == true) || (p.latestChatSession != nil && p.latestWarmthScore > 0)

        let user = "当前备注：\(p.note.isEmpty ? "无" : p.note)\n近期聊天摘录（按时间从旧到新，最底端为最新）：\n\(recentChat)"
        let requestID = UUID()
        let selectedID = activePersonID
        latestAnalysisID = requestID
        let raw = try await sendChatCompletion(config: cfg, url: url, system: system, user: user, temperature: 0.25)
        guard requestID == latestAnalysisID, selectedID == activePersonID,
              let idx = people.firstIndex(where: { $0.id == personID }) else {
            throw CancellationError()
        }
        let jsonText = extractJSONObject(from: raw)
        guard let data = jsonText.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "GoutouVault", code: 6, userInfo: [NSLocalizedDescriptionKey: "未能解析大模型战略 JSON"])
        }
        let pb = GoutouLovePlaybookEngine.parsePlaybook(
            from: dict,
            personName: p.name,
            memories: mems,
            fallbackScore: p.latestWarmthScore,
            previousFingerprint: prevScoreFP,
            currentFingerprint: recentFP,
            hasPriorLLMScore: hasPriorScore,
            priorSelfLearning: priorOps
        )
        people[idx].lovePlaybook = pb
        people[idx].updatedAt = Date()
        save()
        syncPrefsAndPersonToKeyboard(person: people[idx])
        return pb
    }

    // MARK: - 网络与 JSON 解析

    private func sendChatCompletion(
        config: GoutouConfig,
        url: URL,
        system: String,
        user: String,
        temperature: Double = 0.65,
        maxTokens: Int = 4096,
        timeoutSeconds: TimeInterval = 45,
        overrideReasoningEffort: GoutouReasoningEffort? = nil,
        imageJPEGData: Data? = nil
    ) async throws -> String {
        let userMessageObj: [String: Any]
        if let jpg = imageJPEGData, !jpg.isEmpty {
            let b64 = jpg.base64EncodedString()
            userMessageObj = [
                "role": "user",
                "content": [
                    ["type": "text", "text": user],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)", "detail": "low"]],
                ],
            ]
        } else {
            userMessageObj = ["role": "user", "content": user]
        }
        var body: [String: Any] = [
            "model": config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "messages": [
                ["role": "system", "content": system],
                userMessageObj,
            ],
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": false,
        ]
        let appliedReasoning = config.applyReasoningParameters(to: &body, overrideEffort: overrideReasoningEffort)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeoutSeconds
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = timeoutSeconds
        sessionCfg.timeoutIntervalForResource = timeoutSeconds + 10
        sessionCfg.allowsCellularAccess = true
        sessionCfg.allowsExpensiveNetworkAccess = true
        sessionCfg.allowsConstrainedNetworkAccess = true
        let session = URLSession(configuration: sessionCfg)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let bodyText = String(data: data, encoding: .utf8)?.prefix(160) ?? ""
            // v5.0.0：纯文本模型不支持 image_url 时自动无感降级回纯 OCR 文本重试（永不报错！）
            if (http.statusCode == 400 || http.statusCode == 415 || http.statusCode == 422), imageJPEGData != nil {
                return try await sendChatCompletion(
                    config: config,
                    url: url,
                    system: system,
                    user: user,
                    temperature: temperature,
                    maxTokens: maxTokens,
                    timeoutSeconds: timeoutSeconds,
                    overrideReasoningEffort: overrideReasoningEffort,
                    imageJPEGData: nil
                )
            }
            // v4.0.16：自定义思考强度被个别中转站/旧模型 400 拒绝时自动无感降级重试（绝不报错卡死！）
            if http.statusCode == 400 && appliedReasoning {
                let effectiveEffort = overrideReasoningEffort ?? config.reasoningEffort
                if effectiveEffort == .none && bodyText.lowercased().contains("none") {
                    return try await sendChatCompletion(
                        config: config,
                        url: url,
                        system: system,
                        user: user,
                        temperature: temperature,
                        maxTokens: maxTokens,
                        timeoutSeconds: timeoutSeconds,
                        overrideReasoningEffort: .low,
                        imageJPEGData: imageJPEGData
                    )
                }
                return try await sendChatCompletion(
                    config: config,
                    url: url,
                    system: system,
                    user: user,
                    temperature: temperature,
                    maxTokens: maxTokens,
                    timeoutSeconds: timeoutSeconds,
                    overrideReasoningEffort: .auto,
                    imageJPEGData: imageJPEGData
                )
            }
            throw NSError(domain: "GoutouVault", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "接口返回 HTTP \(http.statusCode)\(bodyText.isEmpty ? "" : "：\(bodyText)")"
            ])
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw NSError(domain: "GoutouVault", code: 5, userInfo: [NSLocalizedDescriptionKey: "模型返回了空内容"])
        }
        return content
    }

    private struct ParsedSmartPayload {
        let analysis: String
        let tone: String
        let subtext: String?
        let visualCue: String?
        let pitfallWarning: String?
        let storylineUpdate: String?
        let openHook: String?
        let activeGoal: String?
        let goalProgress: Int?
        let replies: [String]
        let replyOptions: [GoutouAgentReplyOption]
        let followUps: [String]
        let memories: [(content: String, category: VaultMemoryCategory, importance: Int, ttlDays: Int?)]
        let playbook: GoutouLovePlaybook
    }

    private func parseSmartJSON(
        _ raw: String,
        personName: String = "对方",
        existingMemories: [String] = [],
        fallbackScore: Int,
        previousFingerprint: String? = nil,
        currentFingerprint: String? = nil,
        hasPriorLLMScore: Bool = false,
        priorSelfLearning: GoutouAgentSelfLearning? = nil,
        priorAgentPlan: GoutouAgentOperationPlan? = nil,
        priorPlaybook: GoutouLovePlaybook? = nil
    ) throws -> ParsedSmartPayload {
        let jsonText = extractJSONObject(from: raw)
        guard let data = jsonText.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw NSError(domain: "GoutouVault", code: 6, userInfo: [NSLocalizedDescriptionKey: "无法解析军师返回的 JSON"])
        }
        func optStr(_ key: String) -> String? {
            let s = (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return s.isEmpty ? nil : s
        }
        let analysis = optStr("analysis") ?? "已分析当前上下文"
        let tone = optStr("tone") ?? "平稳自然"
        let subtext = optStr("subtext")
        let visualCue = optStr("visual_cue")
        let pitfallWarning = optStr("pitfall_warning")
        let storylineUpdate = optStr("storyline_update")
        let openHook = optStr("open_hook")
        let activeGoal = optStr("active_goal")
        let goalProgress: Int? = {
            if let i = dict["goal_progress"] as? Int { return min(100, max(0, i)) }
            if let s = dict["goal_progress"] as? String, let i = Int(s) { return min(100, max(0, i)) }
            return nil
        }()
        let rawReplies = ((dict["replies"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let replyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: dict, fallbackReplies: rawReplies)
        let replies = replyOptions.isEmpty ? rawReplies : replyOptions.map(\.text)
        let followUps = ((dict["follow_ups"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // v5.0.2：明确决定不建议回复（hold / REPLY_NONE）属于合法结果，不再强制抛错恢复旧候选！
        let isExplicitHold = (optStr("decision")?.lowercased() == "hold") ||
            (optStr("action")?.lowercased() == "hold")
        if replies.isEmpty && !isExplicitHold {
            throw NSError(domain: "GoutouVault", code: 7, userInfo: [NSLocalizedDescriptionKey: "未生成有效候选回复"])
        }

        var mems: [(String, VaultMemoryCategory, Int, Int?)] = []
        if let rawMems = dict["new_memories"] as? [[String: Any]] {
            for item in rawMems {
                if let content = item["content"] as? String, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let cat = VaultMemoryCategory.parse((item["category"] as? String) ?? "事实")
                    let imp = (item["importance"] as? Int) ?? 3
                    let ttl: Int? = {
                        if let d = item["ttl_days"] as? Int, d > 0 { return d }
                        return nil
                    }()
                    mems.append((content, cat, imp, ttl))
                }
            }
        }
        let combinedMems = existingMemories + mems.map(\.0)
        let playbook = GoutouLovePlaybookEngine.parsePlaybook(
            from: dict,
            personName: personName,
            memories: combinedMems,
            fallbackScore: fallbackScore,
            previousFingerprint: previousFingerprint,
            currentFingerprint: currentFingerprint,
            hasPriorLLMScore: hasPriorLLMScore,
            priorSelfLearning: priorSelfLearning,
            priorAgentPlan: priorAgentPlan,
            priorPlaybook: priorPlaybook
        )
        return ParsedSmartPayload(
            analysis: analysis,
            tone: tone,
            subtext: subtext,
            visualCue: visualCue,
            pitfallWarning: pitfallWarning,
            storylineUpdate: storylineUpdate,
            openHook: openHook,
            activeGoal: activeGoal,
            goalProgress: goalProgress,
            replies: Array(replies.prefix(6)),
            replyOptions: Array(replyOptions.prefix(6)),
            followUps: Array(followUps.prefix(3)),
            memories: mems,
            playbook: playbook
        )
    }

    private func extractJSONObject(from raw: String) -> String {
        var text = raw
        // 去掉推理模型的 <think>...</think>
        if let start = text.range(of: "<think>"), let end = text.range(of: "</think>") {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        if let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") {
            return String(text[first...last])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
