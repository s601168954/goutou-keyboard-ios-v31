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

    /// 没手动选过的，由军师从聊天里自己看
    var title: String { self == .other ? "自动判断" : rawValue }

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
        relationship: RelationshipTag = .other,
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
        relationship = (try? c.decode(RelationshipTag.self, forKey: .relationship)) ?? .other
        toneStyle = (try? c.decode(ReplyToneStyle.self, forKey: .toneStyle)) ?? .naturalEQ
        avatarHex = (try? c.decode(UInt32.self, forKey: .avatarHex)) ?? 0xF58220
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        memories = c.goutouLossyList(VaultMemoryItem.self, forKey: .memories)
        sessions = c.goutouLossyList(SavedChatSession.self, forKey: .sessions)
        lovePlaybook = c.goutouOptional(GoutouLovePlaybook.self, forKey: .lovePlaybook)
        storyline = c.goutouOptional(GoutouRollingStoryline.self, forKey: .storyline)
        lastTurnDiff = c.goutouOptional(GoutouTurnDiffReport.self, forKey: .lastTurnDiff)
        factLedger = c.goutouOptional(GoutouFactLedger.self, forKey: .factLedger)
        adviceHistory = c.goutouLossyList(GoutouAdviceRecord.self, forKey: .adviceHistory)
        sharedExperiences = c.goutouLossyList(GoutouSharedExperienceCandidate.self, forKey: .sharedExperiences)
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
    var version: Int = 4
    var exportedAt: Date = Date()
    var people: [VaultPerson]
    var activePersonID: UUID?
    var totalAssistCount: Int
    var selfProfile: GoutouSelfProfile? = nil
    var tasteMemory: GoutouTasteMemory? = nil
    var toneDNA: GoutouToneDNA? = nil
    var customSkills: [GoutouCustomSkill]? = nil
    var privacyTerms: [String]? = nil
    var delegations: GoutouDelegationStore? = nil
    var scopedFeedback: GoutouScopedFeedbackEngine? = nil
    var agentMissions: [GoutouAgentMission]? = nil
    var keyboardPrefs: GoutouKeyboardPrefs? = nil
    /// 键盘学到的打字习惯（JSON 原文）
    var typingHabits: Data? = nil
}

/// 人物库文件现在能不能放心写。
enum VaultStorageState: Equatable {
    case ok
    /// 能用，但出过问题，告诉你一声
    case notice(String)
    /// 文件坏了、也没有可用副本：只读，绝不覆盖
    case damaged
    /// 文件在但暂时读不到：只读，回到前台再试
    case unreadable

    var blocksSaving: Bool { self == .damaged || self == .unreadable }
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
    @Published private(set) var storageState: VaultStorageState = .ok
    @Published var keyboardPrefs: GoutouKeyboardPrefs = .load() {
        didSet {
            guard keyboardPrefs != oldValue else { return }
            keyboardPrefs.save()
        }
    }
    @Published var toneDNA: GoutouToneDNA = GoutouToneDNA.load()
    @Published var customSkills: [GoutouCustomSkill] = GoutouSkillStudioStore.load()
    @Published var agentMissions: [GoutouAgentMission] = GoutouAgentMissionStore.load()
    @Published var selfProfile: GoutouSelfProfile = GoutouSelfProfile.load()
    private var lastPushedSelf: [String: String] = [:]
    @Published var tasteMemory: GoutouTasteMemory = GoutouTasteMemory.load()
    /// v5.0.2：跨天持久委托仓库、作用域偏好反馈与多模态统一接入器
    @Published var delegationStore: GoutouDelegationStore = GoutouDelegationStore.load()
    @Published var scopedFeedback: GoutouScopedFeedbackEngine = GoutouScopedFeedbackEngine.load()
    var multimodalIntake: GoutouMultimodalIntake = GoutouMultimodalIntake()
    /// 仅允许最新一次分析更新当前键盘，避免较慢的旧请求覆盖刚识别的聊天。
    private var latestAnalysisID: UUID?
    /// v5.0.9：进程级复用 HTTP/2 长连接会话，消除每次调用 300~1200ms 冷 TLS 握手。
    private static let sharedAPISession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 45
        cfg.timeoutIntervalForResource = 60
        cfg.allowsCellularAccess = true
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()
    /// v5.0.9：模型能力负缓存（记住不支持视觉/思考参数的 baseURL+model，避免每轮白撞 400 浪费 1~2.5s）。
    private static var unsupportedVisionModels: Set<String> = []
    private static var unsupportedReasoningModels: Set<String> = []
    /// v5.0.9：闭环因果/DAG/改写差分事件去重表，防止非聊轮同步重复刷爆胜率统计与 DAG 进度。
    private var lastRecordedCausalTurnKeyByPerson: [UUID: String] = [:]
    private var lastRecordedEditDiffKeyByPerson: [UUID: String] = [:]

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
        _ = absorbKeyboardDeltas()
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
        GoutouDecodeIssues.count = 0
        let outcome = GoutouSafeFile.load(fileURL) { try? decoder.decode(VaultBackupSnapshot.self, from: $0) }
        switch outcome {
        case .missing:
            storageState = .ok
        case .loaded(let snapshot):
            adopt(snapshot)
            if GoutouDecodeIssues.count > 0 {
                GoutouSafeFile.backup(fileURL, tag: "partial")
                storageState = .notice("人物库里有 \(GoutouDecodeIssues.count) 处读不出来，其余都在；原文件已另存一份。")
            } else {
                GoutouSafeFile.markGood(fileURL)
                storageState = .ok
            }
        case .recovered(let snapshot, _):
            adopt(snapshot)
            storageState = .notice("人物库文件损坏，已恢复到上次正常打开时的内容；坏文件也留了一份。")
            save()
        case .damaged:
            storageState = .damaged
        case .unreadable:
            storageState = .unreadable
        }
    }

    private func adopt(_ snapshot: VaultBackupSnapshot) {
        people = snapshot.people
        activePersonID = snapshot.activePersonID ?? snapshot.people.first?.id
        totalAssistCount = snapshot.totalAssistCount
    }

    /// 回到前台时：上次没读到的再读一次；键盘里改过的设置拿过来。
    func refreshFromDisk() {
        if storageState == .unreadable { load() }
        let latest = GoutouKeyboardPrefs.load()
        if latest != keyboardPrefs { keyboardPrefs = latest }
        _ = absorbKeyboardDeltas()
        flushPendingPCForget()
    }

    func dismissStorageNotice() {
        if case .notice = storageState { storageState = .ok }
    }

    /// 坏文件已经另存，你确认后从空白开始。
    func startOverAfterDamage() {
        guard storageState == .damaged else { return }
        storageState = .ok
        save()
    }

    /// 名字相同的档案有几组。只提示，不自动合并：同名可能真是两个人。
    var duplicateNameGroups: [[VaultPerson]] {
        Dictionary(grouping: people) { GoutouContactNameSanitizer.clean($0.name).lowercased() }
            .filter { !$0.key.isEmpty && $0.value.count > 1 }
            .values.sorted { $0[0].name < $1[0].name }
    }

    /// 你确认后才合并同名档案：记忆、聊天、关系评估都并到一起；合并前先备份。
    func mergeDuplicateNames() {
        guard !storageState.blocksSaving else { return }
        GoutouSafeFile.backup(fileURL, tag: "before-merge")
        if mergeSameNameProfiles() {
            save()
            syncPrefsAndPersonToKeyboard()
        }
    }

    /// 你在微信里改了 TA 的备注，档案跟着改名。新名字已经有一份档案的，就是同一个人，并到一起。
    func followNewRemarks(_ renamed: [String: String]) {
        guard !renamed.isEmpty, !storageState.blocksSaving else { return }
        func key(_ name: String) -> String { GoutouContactNameSanitizer.clean(name).lowercased() }
        let count = Dictionary(grouping: people) { key($0.name) }.mapValues(\.count)
        var merging = Set<String>()
        var changed = false
        for i in people.indices {
            let old = key(people[i].name)
            // 手机上有两个同名的，分不清改的是哪个，不动
            guard count[old] == 1, let now = renamed[old].map(GoutouContactNameSanitizer.clean), !now.isEmpty, key(now) != old else { continue }
            if count[key(now)] == 1 { merging.insert(key(now)) }
            people[i].name = now
            people[i].lovePlaybook?.personName = now
            changed = true
        }
        guard changed else { return }
        if !merging.isEmpty {
            GoutouSafeFile.backup(fileURL, tag: "before-merge")
            _ = mergeSameNameProfiles(only: merging)
        }
        save()
        syncPrefsAndPersonToKeyboard()
    }

    private func mergeSameNameProfiles(only names: Set<String>? = nil) -> Bool {
        var changed = false
        var merged: [VaultPerson] = []
        var remappedIDs: [UUID: UUID] = [:]

        for var person in people {
            let cleaned = GoutouContactNameSanitizer.clean(person.name)
            if let names, !names.contains(cleaned.lowercased()) {
                merged.append(person)
                continue
            }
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
                target.adviceHistory.append(contentsOf: person.adviceHistory)
                for item in person.sharedExperiences where !target.sharedExperiences.contains(where: { $0.id == item.id }) {
                    target.sharedExperiences.append(item)
                }
                if target.storyline == nil { target.storyline = person.storyline }
                if target.factLedger == nil { target.factLedger = person.factLedger }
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
        // 读坏 / 没读到的时候绝不写：空数据会盖掉原来的人物和记忆
        guard !storageState.blocksSaving else { return }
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
        relationship: RelationshipTag = .other,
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
        let name = people.first { $0.id == id }?.name ?? ""
        people.removeAll { $0.id == id }
        if activePersonID == id {
            activePersonID = people.first?.id
        }
        // 同步清理 GoutouOSWorkspace 中对应人物目录，杜绝 IDE 残留幽灵档案
        let dir = GoutouOSWorkspace.shared.personDirectory(for: id)
        try? FileManager.default.removeItem(at: dir)
        save()
        GoutouProfileMirror.publish(selfProfile: selfProfile, tasteMemory: tasteMemory, toneDNA: toneDNA, deletedPersonID: id)
        syncPrefsAndPersonToKeyboard()
        GoutouDarwinIPC.post(.dossierChanged)
        if !name.isEmpty {
            var queue = pendingPCForget
            queue.append(["person_id": id.uuidString, "contact_name": name])
            pendingPCForget = queue
            flushPendingPCForget()
        }
    }

    // MARK: - 删人同步到电脑（电脑没开就先记着，下次连上再删）

    private var pendingPCForget: [[String: String]] {
        get { (UserDefaults.standard.array(forKey: "goutou.vault.pendingPCForget") as? [[String: String]]) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(50)), forKey: "goutou.vault.pendingPCForget") }
    }

    func flushPendingPCForget() {
        guard !pendingPCForget.isEmpty, let cfg = GoutouConfig.load(), cfg.hasBrainServer else { return }
        let batch = pendingPCForget
        Task { @MainActor in
            for item in batch {
                guard await GoutouSovereignBrainClient.forgetOnPC(
                    config: cfg, contactName: item["contact_name"] ?? "", personID: item["person_id"] ?? ""
                ) != nil else { return }
                pendingPCForget = pendingPCForget.filter { $0 != item }
            }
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
            return addPerson(name: raw, relationship: .other, toneStyle: .naturalEQ)  // 没说过是谁就不替你定成「朋友」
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
        let removed = people[pIdx].memories.filter { $0.id == id }.map(\.content)
        people[pIdx].memories.removeAll { $0.id == id }
        people[pIdx].updatedAt = Date()
        save()
        // 键盘和电脑里那份也去掉
        let workspace = GoutouOSWorkspace.shared
        var dossier = workspace.loadDossier(personID: personID, fallbackName: people[pIdx].name)
        let before = dossier.facts.count
        dossier.facts.removeAll { fact in removed.contains { $0 == fact || $0.hasPrefix(fact) } }
        if dossier.facts.count != before { workspace.saveDossier(dossier) }
        if activePersonID == personID { syncPrefsAndPersonToKeyboard(person: people[pIdx]) }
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

    // MARK: - 同步到键盘（v5.0.3 安全加固：按联系人隔离 revision、区分设置更新 .keep / 普通 .hold / 明确 .stop、通用剪贴板严格白名单零密钥胶囊）

    private static let personSyncRevisionsKey = "goutou.vault.personSyncRevisions.v1"

    private func nextBridgeRevision(for personID: UUID, ledgerRev: UInt64?, bump: Bool) -> UInt64 {
        var map = (UserDefaults.standard.dictionary(forKey: Self.personSyncRevisionsKey) as? [String: String]) ?? [:]
        let key = personID.uuidString
        let stored = map[key].flatMap(UInt64.init) ?? 0
        let floor = max(stored, ledgerRev ?? 0)
        let next = bump ? (floor + 1) : max(1, floor)
        if next != stored {
            map[key] = String(next)
            UserDefaults.standard.set(map, forKey: Self.personSyncRevisionsKey)
        }
        return next
    }

    /// 「我是谁」改过就告诉电脑端，不用等下一次同步某个人
    private func pushSelfProfileIfChanged() {
        let fields = selfProfile.syncFields
        guard !fields.isEmpty, fields != lastPushedSelf, let cfg = GoutouConfig.load(), cfg.resolvedBrainServerBaseURL != nil else { return }
        lastPushedSelf = fields
        Task.detached(priority: .utility) {
            _ = await GoutouSovereignBrainClient.pushSelfProfile(config: cfg, fields: fields)
        }
    }

    @discardableResult
    func syncPrefsAndPersonToKeyboard(
        person: VaultPerson? = nil,
        smartReply: GoutouSmartReplyPacket? = nil,
        decision: GoutouActionDecision? = nil,
        agentSignal: GTAgentSignal? = nil,
        agentInsight: GTAgentInsightCapsule? = nil,
        allowActivePersonFallback: Bool = true
    ) -> String? {
        GoutouProfileMirror.publish(selfProfile: selfProfile, tasteMemory: tasteMemory, toneDNA: toneDNA)
        // ID 不明或本次为识屏/信号下发时，绝不拿上一位 activePerson 补全！
        let target: VaultPerson? = person ?? ((smartReply == nil && agentSignal == nil && allowActivePersonFallback) ? activePerson : nil)
        selfProfile.save()
        pushSelfProfileIfChanged()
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
        let safeSignal = GoutouSmartBridge.sanitizeAgentSignal(agentSignal)
        // 对外决策严格区分：明确 stop -> .hold + agentSignal.kind == .stop；普通 hold -> .hold；设置更新/被动同步 -> .keep
        let resolvedDecision: GoutouActionDecision = {
            if safeSignal?.kind == .stop { return .hold }
            if let explicit = decision { return explicit }
            if let sr = smartReply {
                return sr.replies.isEmpty ? .hold : .offer
            }
            return .keep
        }()
        let finalSmartReply: GoutouSmartReplyPacket? = smartReply.map { sr in
            guard safeSignal?.kind == .stop || resolvedDecision == .hold else { return sr }
            var copy = sr
            copy.replies = []
            copy.replyOptions = []
            return copy
        }
        let shouldBumpRevision = (finalSmartReply != nil || safeSignal != nil || resolvedDecision == .hold)
        let currentRev: UInt64? = target.map { p in
            nextBridgeRevision(for: p.id, ledgerRev: p.factLedger?.rev, bump: shouldBumpRevision)
        }

        let safeInsight: GTAgentInsightCapsule? = (safeSignal?.kind == .stop) ? nil : agentInsight?.sanitized(now: now)
        // App Group（受保护共享容器）专用包：也不放明文 API Key！
        let payload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: finalSmartReply,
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
            tasteMemory: (tasteMemory.rules.isEmpty && tasteMemory.steerCounts.isEmpty) ? nil : tasteMemory,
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
            fromUntrustedPasteboard: false,
            agentSignal: safeSignal,
            agentInsight: safeInsight,
            customPrivacyTerms: GoutouPrivacyTermsStore.load(),
            activePersonRelationship: target.map { $0.relationship == .other ? "普通熟人" : $0.relationship.rawValue }
        )
        let isForeground = UIApplication.shared.applicationState == .active
        let allowPasteboard = keyboardPrefs.clipboardBridgeTransferEnabled
        let hasPasteboardPayload = (finalSmartReply != nil || safeSignal != nil || safeInsight != nil || resolvedDecision == .hold)

        let workspace = GoutouOSWorkspace.shared
        workspace.syncSelfProfile(selfProfile, toneDNA: toneDNA)
        workspace.syncTasteMemory(tasteMemory)
        if let target {
            let inferredScene: String = {
                switch target.relationship {
                case .crush, .partner: return "dating"
                case .boss, .colleague: return "workplace"
                case .client: return "negotiation"
                case .friend: return "friendship"
                case .family: return "family"
                case .other: return "general"
                }
            }()
            let effectiveRelLabel = (target.relationship == .other) ? "普通熟人" : target.relationship.rawValue
            let existingDossier = workspace.loadDossier(personID: target.id, fallbackName: target.name)
            // v5.0.9：仅向 workspace 增量同步新增事实，避免重新复活已在深度做梦/撤回里被清理的旧事实
            let newFactsOnly = target.activeMemories.map(\.content).filter { fact in
                !existingDossier.facts.contains(fact)
            }
            _ = workspace.patchDossier(
                personID: target.id,
                fallbackName: target.name,
                reason: "主 App 识屏/关系同步",
                addFacts: newFactsOnly,
                addConstraints: safeInsight?.constraints ?? [],
                addSharedMoments: target.sharedExperiences.map(\.summary),
                scene: inferredScene,
                relationshipLabel: effectiveRelLabel,
                warmthScore: target.latestWarmthScore,
                now: now,
                notify: false
            )
            if let msgs = finalSmartReply?.messages, !msgs.isEmpty {
                _ = workspace.appendSessionMessages(msgs, for: target.id, source: "scan", now: now)
            }
            // v5.0.9：闭环因果胜率 + 目标 DAG 自动推进 + 真实改写差分自学习（严格按唯一轮次指纹去重，杜绝设置页同步重复刷分！）
            if let diff = target.lastTurnDiff, let sentLine = diff.userActualSent.last {
                let turnKey = "\(target.id.uuidString)::\(sentLine)::\(diff.otherActualReplies.last ?? "")::\(diff.summaryLine)"
                if lastRecordedCausalTurnKeyByPerson[target.id] != turnKey {
                    lastRecordedCausalTurnKeyByPerson[target.id] = turnKey
                    let tactic = GoutouCausalPlaybookEngine.inferTacticTag(fromSentText: sentLine)
                    let outcome: GoutouCausalPlaybookEngine.OutcomeSignal = {
                        switch diff.signal {
                        case .warmedUp: return .win
                        case .cooledDown: return .loss
                        default:
                            if let sem = diff.semanticEvaluation, sem.act == .confirm { return .win }
                            if let sem = diff.semanticEvaluation, sem.act == .stop || sem.act == .decline { return .loss }
                            return .neutral
                        }
                    }()
                    _ = GoutouCausalPlaybookEngine.recordOutcome(
                        personID: target.id,
                        tacticTag: tactic,
                        outcome: outcome,
                        evidence: diff.otherActualReplies.first ?? diff.summaryLine,
                        workspace: workspace,
                        now: now
                    )
                    if let sem = diff.semanticEvaluation {
                        _ = GoutouGoalDAGStore.advanceOrReplan(
                            personID: target.id,
                            semantic: sem,
                            latestOtherText: diff.otherActualReplies.last ?? "",
                            workspace: workspace,
                            now: now
                        )
                    }
                }
                // 激活沉睡的改写差分自学习（用户改写了 AI 建议后自动记录，≥2 次一致才提炼习惯）
                if diff.userEditedOrImprovised,
                   let priorSuggested = target.sessions.dropFirst().first?.replies.first,
                   !priorSuggested.isEmpty {
                    let editKey = "\(priorSuggested)=>\(sentLine)"
                    if lastRecordedEditDiffKeyByPerson[target.id] != editKey {
                        lastRecordedEditDiffKeyByPerson[target.id] = editKey
                        GoutouTrueDreamEngine.recordEditDiff(
                            personID: target.id,
                            aiSuggested: priorSuggested,
                            userSent: sentLine,
                            workspace: workspace,
                            now: now
                        )
                    }
                }
            }
            _ = GoutouSpeculativePrefetchStore.precomputeAndSave(
                personID: target.id,
                personName: target.name,
                constraints: safeInsight?.constraints ?? workspace.loadDossier(personID: target.id).activeConstraints(at: now),
                workspace: workspace,
                now: now
            )
            // 先写 LIVE_STATE（不提前发 Darwin 通知），待下方 smart_bridge_v3.json 原子落盘后再统一触发单次通知！
            workspace.publishLiveState(GoutouLiveWorkspaceState(
                updatedAt: now,
                eventID: payload.eventID ?? UUID(),
                personID: target.id,
                personName: target.name,
                warmthScore: target.latestWarmthScore,
                scene: inferredScene,
                headline: finalSmartReply?.analysis ?? "",
                replies: finalSmartReply?.replies ?? [],
                replyOptions: finalSmartReply?.replyOptions ?? [],
                recentMessages: finalSmartReply?.messages ?? [],
                isStopped: safeSignal?.kind == .stop,
                agentSignal: safeSignal,
                agentInsight: safeInsight,
                source: "vault"
            ), notify: false)

            // v5.0.9：若用户启用了 PC 私有大脑，后台静默推送最新档案，彻底消灭服务端空库问题
            if let cfg = GoutouConfig.load(), cfg.resolvedBrainServerBaseURL != nil {
                let syncID = target.id
                let syncName = target.name
                let syncScene = inferredScene
                let syncRel = effectiveRelLabel
                let syncFacts = target.activeMemories.map(\.content)
                let syncHard = (safeInsight?.constraints ?? workspace.loadDossier(personID: target.id).activeConstraints(at: now))
                    .filter(\.isHard).map(\.label)
                Task.detached(priority: .utility) {
                    _ = await GoutouSovereignBrainClient.pushWorkspaceSync(
                        config: cfg,
                        personID: syncID,
                        personName: syncName,
                        scene: syncScene,
                        relationship: syncRel,
                        facts: syncFacts,
                        hardConstraints: syncHard
                    )
                }
            }
        }

        GoutouSmartBridge.publish(payload, preservePlainText: isForeground, allowGeneralPasteboard: allowPasteboard)
        guard allowPasteboard, hasPasteboardPayload else { return nil }
        return GoutouSmartBridge.encodeTextTransfer(payload, now: now)
    }

    /// v5.0.3：模型不可用（离线/未配置密钥/接口超时）时，按本地可证实文字与语义规则生成有限信号并回传键盘。
    @discardableResult
    func publishLocalDegradedScan(
        messages: [GoutouChatClipboardMessage],
        headerTitle: String? = nil,
        temporaryIfUnnamed: Bool = true,
        overridePersonID: UUID? = nil,
        hasReliableIncomingSpeaker: Bool = true,
        isPlaceholderInput: Bool = false
    ) -> (personName: String, transferString: String?, signal: GTAgentSignal) {
        let filtered = messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let currentForSignal = isPlaceholderInput ? [] : filtered
        let resolution = resolveScanIdentity(
            headerTitle: headerTitle,
            temporaryIfUnnamed: temporaryIfUnnamed,
            overridePersonID: overridePersonID,
            createIfMissing: false
        )
        let requestID = UUID()
        latestAnalysisID = requestID

        if resolution.ambiguousIdentity {
            let signal = GTSignalBuilder.makeFused(
                previous: [],
                current: currentForSignal,
                reliable: false,
                repeatedOverride: false,
                score: nil,
                modelKind: nil
            )
            let packet = GoutouSmartReplyPacket(
                personName: "待确认对象",
                analysis: "未确认当前联系人，已暂停调用专属记忆。",
                tone: "待确认",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: filtered)
            )
            let transfer = syncPrefsAndPersonToKeyboard(
                person: nil,
                smartReply: packet,
                decision: .hold,
                agentSignal: signal,
                allowActivePersonFallback: false
            )
            return ("待确认对象", transfer, signal)
        }

        let targetPerson = resolution.person
        let isTemporary = resolution.temporary || targetPerson == nil
        let previousValidMessages = isTemporary ? [] : (targetPerson?.latestChatSession?.messages ?? [])
        let isRepeated = isDuplicateScreenFingerprint(
            messages: filtered,
            person: targetPerson,
            temporary: isTemporary,
            isPlaceholderInput: isPlaceholderInput
        )
        let reliableForContact = !isTemporary && !isPlaceholderInput && hasReliableIncomingSpeaker &&
            currentForSignal.contains(where: { $0.role == .other })
        let signal = GTSignalBuilder.makeFused(
            previous: previousValidMessages,
            current: currentForSignal,
            reliable: reliableForContact,
            speakerReliableForStop: !isPlaceholderInput && hasReliableIncomingSpeaker,
            repeatedOverride: isRepeated,
            score: nil,
            modelKind: nil
        )
        if signal.kind == .stop, let p = targetPerson, !isTemporary, !isRepeated {
            let stopEval = GoutouSemanticEvaluation(act: .stop, scope: .contact, decision: .hold, blockContact: true)
            delegationStore.applySemanticUpdate(for: p.id, evaluation: stopEval)
            delegationStore.save()
        }
        var degradedInsight: GTAgentInsightCapsule? = nil
        if let p = targetPerson, !isTemporary {
            var adviceCopy = p.adviceHistory
            let daysGap = max(0, Calendar.current.dateComponents([.day], from: p.updatedAt, to: Date()).day ?? 0)
            let stats = GoutouInitiativeStats.compute(
                fromSessionBatches: p.sessions.map { (date: $0.createdAt, messages: $0.messages) }
            )
            let eligibleHooks = GoutouSharedMemoryGuard.eligibleCallbacks(
                from: p.sharedExperiences,
                activePersonID: p.id,
                isGroupChat: false
            )
            let queryText = currentForSignal.suffix(4).map(\.text).joined(separator: " ")
            let semanticHook = GoutouSemanticEngine.shared.bestSharedCallback(
                from: eligibleHooks,
                forQuery: queryText
            )?.summary
            degradedInsight = GTInsightSynthesizer.synthesize(
                messages: currentForSignal,
                memories: p.activeMemories.map(\.content),
                sharedExperiences: p.sharedExperiences,
                adviceHistory: &adviceCopy,
                activePersonID: p.id,
                reliable: reliableForContact,
                isRepeated: isRepeated,
                isStopped: signal.kind == .stop,
                modelSubtextIntent: nil,
                modelSubtextLine: nil,
                modelConstraints: [],
                daysSinceLastObservation: daysGap,
                hasSharedAnchor: true,
                initiativeStats: p.sessions.isEmpty ? nil : stats,
                preferredSharedHook: semanticHook
            )
            if !isRepeated, adviceCopy != p.adviceHistory,
               let idx = people.firstIndex(where: { $0.id == p.id }) {
                people[idx].adviceHistory = adviceCopy
                save()
            }
        }
        let displayName = targetPerson?.name ?? (resolution.sanitizedHeader?.isEmpty == false ? resolution.sanitizedHeader! : "临时对话")
        let summaryText: String = {
            switch signal.kind {
            case .stop: return "对方已明确拒绝联系，建议停手别再发。"
            case .reschedule: return "本地识别到对方提议改期，已同步信号。"
            case .changePlace: return "本地识别到对方提议换地点，已同步信号。"
            case .declinePlan: return "本地识别到对方取消本次约定，已同步信号。"
            case .confirm: return "本地识别到对方应约确认，已同步信号。"
            case .unclear: return "本地语义暂不明确，已保持暂缓状态。"
            case .none: return "模型暂不可用，已按本地规则同步状态。"
            }
        }()
        let packet = GoutouSmartReplyPacket(
            personName: displayName,
            analysis: summaryText,
            tone: signal.kind == .stop ? "明确边界" : "本地降级",
            replies: [],
            messages: [],
            generatedAt: Date(),
            fingerprint: SharedChatFingerprint.make(messages: filtered),
            pitfallWarning: signal.kind == .stop ? "对方已明确划出边界，停止继续发消息。" : nil
        )
        let transfer = syncPrefsAndPersonToKeyboard(
            person: isTemporary ? nil : targetPerson,
            smartReply: packet,
            decision: .hold,
            agentSignal: signal,
            agentInsight: degradedInsight,
            allowActivePersonFallback: false
        )
        return (displayName, transfer, signal)
    }

    private struct ScanIdentityResolution {
        let sanitizedHeader: String?
        let ambiguousIdentity: Bool
        let temporary: Bool
        let person: VaultPerson?
    }

    private func resolveScanIdentity(
        headerTitle: String?,
        temporaryIfUnnamed: Bool,
        overridePersonID: UUID?,
        createIfMissing: Bool
    ) -> ScanIdentityResolution {
        let sanitizedHeader = headerTitle.map { GoutouContactNameSanitizer.clean($0) }
        let titleLength = sanitizedHeader?.count ?? 0
        let duplicateNameMatches: Int = {
            guard let name = sanitizedHeader, !name.isEmpty else { return 0 }
            let norm = name.lowercased()
            return people.filter { GoutouContactNameSanitizer.clean($0.name).lowercased() == norm }.count
        }()
        let ambiguousIdentity = (overridePersonID == nil && duplicateNameMatches >= 2)
        let temporary = ambiguousIdentity || (temporaryIfUnnamed && overridePersonID == nil && !(1...24).contains(titleLength))
        if ambiguousIdentity || temporary {
            return ScanIdentityResolution(
                sanitizedHeader: sanitizedHeader,
                ambiguousIdentity: ambiguousIdentity,
                temporary: true,
                person: nil
            )
        }
        if let oid = overridePersonID {
            let matched = people.first(where: { $0.id == oid })
            if let matched { activePersonID = matched.id }
            return ScanIdentityResolution(
                sanitizedHeader: sanitizedHeader,
                ambiguousIdentity: false,
                temporary: matched == nil,
                person: matched
            )
        }
        if let name = sanitizedHeader, !name.isEmpty, name.count <= 24 {
            let norm = name.lowercased()
            if let existing = people.first(where: { GoutouContactNameSanitizer.clean($0.name).lowercased() == norm }) {
                activePersonID = existing.id
                return ScanIdentityResolution(
                    sanitizedHeader: sanitizedHeader,
                    ambiguousIdentity: false,
                    temporary: false,
                    person: existing
                )
            }
            if createIfMissing {
                let created = addPerson(name: name, relationship: .other, toneStyle: .naturalEQ)
                return ScanIdentityResolution(
                    sanitizedHeader: sanitizedHeader,
                    ambiguousIdentity: false,
                    temporary: false,
                    person: created
                )
            }
            return ScanIdentityResolution(
                sanitizedHeader: sanitizedHeader,
                ambiguousIdentity: false,
                temporary: true,
                person: nil
            )
        }
        if !temporaryIfUnnamed, let active = activePerson {
            return ScanIdentityResolution(
                sanitizedHeader: sanitizedHeader,
                ambiguousIdentity: false,
                temporary: false,
                person: active
            )
        }
        return ScanIdentityResolution(
            sanitizedHeader: sanitizedHeader,
            ambiguousIdentity: false,
            temporary: true,
            person: nil
        )
    }

    private func isDuplicateScreenFingerprint(
        messages: [GoutouChatClipboardMessage],
        person: VaultPerson?,
        temporary: Bool,
        isPlaceholderInput: Bool
    ) -> Bool {
        guard !temporary, !isPlaceholderInput, let person else { return false }
        let currentChatFP = GoutouLovePlaybookEngine.chatFingerprint(messages: messages)
        guard !currentChatFP.isEmpty else { return false }
        let prevScoreFP = person.lovePlaybook?.sourceFingerprint
            ?? person.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) }
        let latestSessionFP = person.sessions.first.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) }
        if currentChatFP == prevScoreFP || currentChatFP == latestSessionFP {
            return true
        }
        if let prevMsgs = person.latestChatSession?.messages, !prevMsgs.isEmpty,
           SharedChatFingerprint.make(messages: prevMsgs) == SharedChatFingerprint.make(messages: messages) {
            return true
        }
        return false
    }

    /// v5.0.9：真撤回最近一次误识屏——不仅撤回 factLedger 声明，同时回滚当轮误录会话、自动记忆、lastTurnDiff 与工作区快照！
    @discardableResult
    func retractLastShot(for personID: UUID) -> Int {
        guard let idx = people.firstIndex(where: { $0.id == personID }),
              let shotID = people[idx].lastShotID else { return 0 }
        var ledger = people[idx].factLedger ?? GoutouFactLedger()
        let invalidatedIDs = Set(ledger.retract(sourceID: shotID))
        let retractedSummaries = Set(
            ledger.claims
                .filter { invalidatedIDs.contains($0.id) }
                .map { String($0.summary.prefix(22)) }
        )
        people[idx].factLedger = ledger
        people[idx].lastShotID = nil
        if let latest = people[idx].sessions.first {
            let memCount = latest.addedMemoriesCount
            people[idx].sessions.removeFirst()
            if memCount > 0 && !retractedSummaries.isEmpty {
                people[idx].memories.removeAll { item in
                    retractedSummaries.contains(String(item.content.prefix(22)))
                }
            }
        }
        people[idx].lastTurnDiff = nil
        people[idx].updatedAt = Date()
        _ = GoutouOSWorkspace.shared.revertLastDossierChange(personID: personID, notify: false)
        save()
        _ = syncPrefsAndPersonToKeyboard(
            person: people[idx],
            smartReply: nil,
            decision: .hold,
            agentSignal: nil,
            allowActivePersonFallback: false
        )
        return max(1, invalidatedIDs.count)
    }

    /// v5.0.5：删除单条双方共享经历记录。
    func removeSharedExperience(id: UUID, for personID: UUID) {
        guard let idx = people.firstIndex(where: { $0.id == personID }) else { return }
        people[idx].sharedExperiences.removeAll { $0.id == id }
        people[idx].updatedAt = Date()
        save()
        syncPrefsAndPersonToKeyboard(person: people[idx])
    }

    /// v5.0.5：吸收键盘回流增量（用户在微信内「记住…」的新记忆、确认的长期品味规则、动态约束），实现 App ↔ 键盘真正双向闭环。
    @discardableResult
    func absorbKeyboardDeltas() -> Int {
        // 人物库没读出来时先不取，取了又存不下就丢了
        guard !storageState.blocksSaving else { return 0 }
        let deltas = GoutouAppGroupDeltaBridge.consumeAll()
        guard !deltas.isEmpty else { return 0 }
        var totalApplied = 0
        for delta in deltas {
            totalApplied += absorbKeyboardDelta(delta)
        }
        return totalApplied
    }

    @discardableResult
    func absorbKeyboardDelta(_ rawDelta: GoutouKeyboardSyncDelta) -> Int {
        let delta = rawDelta.sanitized()
        guard !delta.isEmpty else { return 0 }
        var applied = 0

        if !delta.confirmedTasteRules.isEmpty {
            for rule in delta.confirmedTasteRules {
                tasteMemory.addRule(rule)
                applied += 1
            }
            tasteMemory.save()
        }

        let notes = (delta.memoryNotes ?? []).filter { !$0.isAboutMe }
        var targetIdx: Int? = {
            if let pid = delta.personID, let idx = people.firstIndex(where: { $0.id == pid }) {
                return idx
            }
            if let name = delta.personName, !name.isEmpty {
                let norm = GoutouContactNameSanitizer.clean(name).lowercased()
                if let idx = people.firstIndex(where: { GoutouContactNameSanitizer.clean($0.name).lowercased() == norm }) {
                    return idx
                }
            }
            return nil
        }()

        let relation = delta.relationship.flatMap(RelationshipTag.init(rawValue:))
        // 键盘里主动「记一条」或标了关系的人还没建档：顺手建上，不然没地方放
        if targetIdx == nil, !notes.isEmpty || relation != nil, let name = delta.personName, !name.isEmpty {
            let previousActive = activePersonID
            let created = addPerson(name: name)
            activePersonID = previousActive ?? created.id
            targetIdx = people.firstIndex { $0.id == created.id }
        }

        if let idx = targetIdx, let relation, people[idx].relationship != relation {
            people[idx].relationship = relation
            people[idx].updatedAt = Date()
            applied += 1
        }

        if let idx = targetIdx, !notes.isEmpty || !delta.addedMemories.isEmpty {
            let pid = people[idx].id
            let candidates = notes.isEmpty
                ? delta.addedMemories.map { (content: $0, category: VaultMemoryCategory.preference, importance: 4, ttlDays: Optional<Int>.none) }
                : notes.map(Self.memoryCandidate)
            let added = mergeAutoMemories(candidates, for: pid)
            applied += added.count
        }
        if let idx = targetIdx, !delta.addedConstraints.isEmpty {
            let pid = people[idx].id
            _ = GoutouOSWorkspace.shared.patchDossier(
                personID: pid,
                fallbackName: people[idx].name,
                reason: "键盘回流硬/软约束",
                addConstraints: delta.addedConstraints,
                notify: false
            )
            applied += delta.addedConstraints.count
        }

        if applied > 0 {
            save()
        }
        // v5.0.6：顺带为键盘通过 schedule_open_loop 排定的即将到期闭环补挂系统级 Time-Sensitive 通知
        let upcomingLoops = GoutouOSWorkspace.shared.loadOpenLoops().filter { $0.timeSensitive && $0.triggerAt > Date() }
        for loop in upcomingLoops.prefix(3) {
            GoutouTimeSensitiveNotifier.schedule(loop: loop)
        }
        return applied
    }

    private static func memoryCandidate(_ note: GoutouMemoryNote) -> (content: String, category: VaultMemoryCategory, importance: Int, ttlDays: Int?) {
        (
            content: note.content,
            category: VaultMemoryCategory(rawValue: note.category) ?? .fact,
            importance: 4,
            ttlDays: note.expiresAt.map { max(1, Int(($0.timeIntervalSinceNow / 86400).rounded(.up))) }
        )
    }

    /// 你看过、点了保存的几条：原样存，不再做近似去重
    func saveNotes(_ notes: [GoutouMemoryNote], for personID: UUID) {
        guard let idx = people.firstIndex(where: { $0.id == personID }) else { return }
        for note in notes.reversed() {
            let entry = Self.memoryCandidate(note)
            people[idx].memories.insert(VaultMemoryItem(
                content: note.isAboutMe ? "（我自己）\(note.content)" : note.content,
                category: entry.category,
                importance: entry.importance,
                source: .manual,
                expiresAt: note.expiresAt
            ), at: 0)
        }
        people[idx].updatedAt = Date()
        save()
    }

    /// 把一段大白话拆成几条。先问电脑，电脑不在再用手机自己配的模型；都不行返回空。
    func splitIntoNotes(_ text: String, personName: String) async -> [GoutouMemoryNote] {
        guard let cfg = GoutouConfig.load() else { return [] }
        if cfg.hasBrainServer {
            let notes = await GoutouSovereignBrainClient.parseMemoryNotes(config: cfg, text: text, person: personName, save: false)
            if !notes.isEmpty { return notes }
        }
        guard cfg.isReady else { return [] }
        let ask = GoutouMemoryNote.prompt(text: text, person: personName)
        guard let raw = try? await rawQuickChat(config: cfg, system: ask.system, user: ask.user, temperature: 0.2),
              let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"), a < b,
              let dict = (try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8))) as? [String: Any] else { return [] }
        return GoutouMemoryNote.parse(dict["items"], source: text, person: personName)
    }

    // MARK: - JSON 备份导出 / 恢复

    func exportBackupJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let snapshot = VaultBackupSnapshot(
            version: 4,
            exportedAt: Date(),
            people: people,
            activePersonID: activePersonID,
            totalAssistCount: totalAssistCount,
            selfProfile: selfProfile,
            tasteMemory: tasteMemory,
            toneDNA: toneDNA,
            customSkills: customSkills,
            privacyTerms: GoutouPrivacyTermsStore.load(),
            delegations: delegationStore,
            scopedFeedback: scopedFeedback,
            agentMissions: agentMissions,
            keyboardPrefs: keyboardPrefs,
            typingHabits: SharedConstants.sharedDefaults?.data(forKey: GoutouUserFrequencyStore.backupKey)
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
        GoutouSafeFile.backup(fileURL, tag: "before-restore")
        storageState = .ok
        self.people = snapshot.people
        self.activePersonID = snapshot.activePersonID ?? snapshot.people.first?.id
        self.totalAssistCount = max(self.totalAssistCount, snapshot.totalAssistCount)
        if let sp = snapshot.selfProfile {
            self.selfProfile = sp
            sp.save()
        }
        if let tm = snapshot.tasteMemory {
            self.tasteMemory = tm
            tm.save()
        }
        if let dna = snapshot.toneDNA {
            self.toneDNA = dna
            dna.save()
        }
        if let skills = snapshot.customSkills {
            self.customSkills = skills
            GoutouSkillStudioStore.save(skills)
        }
        if let terms = snapshot.privacyTerms {
            GoutouPrivacyTermsStore.save(terms)
        }
        if let store = snapshot.delegations {
            delegationStore = store
            store.save()
        }
        if let feedback = snapshot.scopedFeedback {
            scopedFeedback = feedback
            feedback.save()
        }
        if let missions = snapshot.agentMissions {
            agentMissions = missions
            GoutouAgentMissionStore.save(missions)
        }
        if let prefs = snapshot.keyboardPrefs { keyboardPrefs = prefs }
        if let habits = snapshot.typingHabits {
            SharedConstants.sharedDefaults?.set(habits, forKey: GoutouUserFrequencyStore.restoreKey)
        }
        save()
        GoutouProfileMirror.publish(selfProfile: selfProfile, tasteMemory: tasteMemory, toneDNA: toneDNA, resetTaste: true, resetTone: true)
        syncPrefsAndPersonToKeyboard()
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
        hasReliableIncomingSpeaker: Bool = true,
        isPlaceholderInput: Bool = false
    ) async throws -> SmartAnalysisOutcome {
        let messages = messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !messages.isEmpty else {
            throw NSError(domain: "GoutouVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有识别到聊天内容"])
        }

        // 入口即抢占请求序号，避免早退（身份未明/明确停联）或联网等待期间被更早发起的旧请求覆盖！
        let requestID = UUID()
        latestAnalysisID = requestID

        // v5.0.2 (G05-02)：同名联系人 ≥ 2 位或未识别标题时，归属未明禁止调用专属记忆、禁止持久化、对外返回 hold！
        let resolution = resolveScanIdentity(
            headerTitle: headerTitle,
            temporaryIfUnnamed: temporaryIfUnnamed,
            overridePersonID: overridePersonID,
            createIfMissing: true
        )
        let ambiguousIdentity = resolution.ambiguousIdentity
        let temporary = resolution.temporary
        let currentMessagesForSignal = isPlaceholderInput ? [] : messages

        if ambiguousIdentity {
            let holdPerson = VaultPerson(name: "待确认对象")
            let ambiguousSignal = GTSignalBuilder.makeFused(
                previous: [],
                current: currentMessagesForSignal,
                reliable: false,
                repeatedOverride: false,
                score: nil,
                modelKind: nil
            )
            let holdPacket = GoutouSmartReplyPacket(
                personName: holdPerson.name,
                analysis: "未确认当前联系人，已暂停调用专属记忆。",
                tone: "待确认",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages)
            )
            let transfer = syncPrefsAndPersonToKeyboard(
                person: nil,
                smartReply: holdPacket,
                decision: .hold,
                agentSignal: ambiguousSignal,
                allowActivePersonFallback: false
            )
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
        } else if let resolvedPerson = resolution.person {
            person = resolvedPerson
        } else if overridePersonID != nil {
            throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "未找到该联系人档案"])
        } else {
            person = findOrCreatePerson(named: resolution.sanitizedHeader)
        }

        let previousValidMessages = temporary ? [] : (person.latestChatSession?.messages ?? [])
        let isDuplicateFingerprint = isDuplicateScreenFingerprint(
            messages: messages,
            person: temporary ? nil : person,
            temporary: temporary,
            isPlaceholderInput: isPlaceholderInput
        )
        let speakerReliableForContact = !temporary && !isPlaceholderInput && hasReliableIncomingSpeaker &&
            currentMessagesForSignal.contains(where: { $0.role == .other })

        // v5.0.2 (G01-03)：本地先行执行 B1 语义边界核验——对方明确要求停止联系时，立刻停手并下发 hold + stop 信号清空旧候选与队列！
        let latestOtherText = isPlaceholderInput ? "" : (messages.last(where: { $0.role == .other })?.text ?? "")
        let priorMeText = isPlaceholderInput ? nil : messages.last(where: { $0.role == .me })?.text
        let preSemantic = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMeText,
            incomingMessage: latestOtherText,
            reliableSpeaker: hasReliableIncomingSpeaker && !isPlaceholderInput
        )
        if preSemantic.act == .stop && preSemantic.scope == .contact {
            if !temporary && !isDuplicateFingerprint {
                delegationStore.applySemanticUpdate(for: person.id, evaluation: preSemantic)
                delegationStore.save()
            }
            let stopSignal = GTSignalBuilder.makeFused(
                previous: previousValidMessages,
                current: currentMessagesForSignal,
                reliable: speakerReliableForContact,
                speakerReliableForStop: hasReliableIncomingSpeaker && !isPlaceholderInput,
                repeatedOverride: isDuplicateFingerprint,
                score: nil,
                modelKind: .stop
            )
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
            let transfer = syncPrefsAndPersonToKeyboard(
                person: temporary ? nil : person,
                smartReply: holdPacket,
                decision: .hold,
                agentSignal: stopSignal,
                allowActivePersonFallback: false
            )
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

        guard let config = GoutouConfig.load(), config.isReady, let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> 模型接口」配置 API 与模型"])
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
        let routed = GoutouSkillRouter.shared.routedPromptSupplement(
            for: transcript,
            warmthScore: person.latestWarmthScore,
            relationship: person.relationship == .other ? "普通熟人" : person.relationship.rawValue,
            maxDocs: 2
        )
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
        if !filteredOriginals.isEmpty && toneDNA.autoLearnFromKeyboard && !temporary && !isDuplicateFingerprint && !isPlaceholderInput {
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
        let isRomanticRelationship = (person.relationship == .crush || person.relationship == .partner)
        let displayRelationship = (person.relationship == .other) ? "普通熟人" : person.relationship.rawValue
        let grandmasterSchema: String = isRomanticRelationship
            ? GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
                personName: person.name,
                relationship: displayRelationship,
                memories: chosenMemories.map(\.content),
                ecgSummary: "\(ecg.stageBadge)（我方字数占比 \(Int((ecg.myCharRatio * 100).rounded()))%）",
                previousScore: person.latestWarmthScore,
                priorSelfLearning: priorSelfLearning
            )
            : "【当前为非恋爱关系（\(displayRelationship)）】请保持克制专业、自然清晰的人际沟通分寸，严禁使用恋爱撩人、暧昧或推拉腔，聚焦实际诉求与边界。"

        let anchorRule = latestIsFromOther
            ? "【绝对锚定最新消息红线】聊天按时间从上到下排列，最底端的【此刻必须直接回应的最新消息】才是对方刚刚发的话！严禁再去回复【前情背景】里早已聊完翻篇的旧句子！每一条 reply_options 都必须直接承接最底端那句最新消息！"
            : "【最新状态说明】最底端消息是「我」刚发出的，对方暂未回复：先在 timing 里判断此刻是否应该忍住别追发，同时给出几条如果稍后要自然补句/换话题时可以直接发的备选。"

        let roleIntro = isRomanticRelationship
            ? "你是「狗头军师」中文高情商恋爱与沟通助手，结合实时本人原声镜像与档案记忆给出自然真人回复。"
            : "你是「狗头军师」中文高情商沟通助手，当前对象关系为「\(displayRelationship)」，请保持得体自然分寸，严禁暧昧撩人。"

        let systemPrompt = """
        \(roleIntro)
        【严禁编造事实红线】用户没给过的时间（如具体几点前）、地点、金额、折扣、已做过的事（如已订座/已发完），一律不得断言；可以反问，或说「我看下再回你」「核对完发你」。
        \(anchorRule)
        \(GoutouAgentCouncilProtocol.internalVettingInstruction)
        \(isRomanticRelationship ? "【当前亲密度与人设】\(intimacyBlock) 微人设：\(personaBlock)。\(mbtiBlock)" : "【当前关系】\(displayRelationship)")
        \(liveVoiceBlock)
        \(dnaBlock)
        \(routed.promptBlock)
        \(grandmasterSchema)
        \(GoutouVoice.examplesBlock(relationship: displayRelationship, romantic: isRomanticRelationship))

        你的目标：基于全盘局势与对方最新一句话，一次性输出：
        1. `analysis`：一句直击要害的局势判断（≤24字）
        2. `tone`：对方当下表面情绪（≤14字）
        3. `subtext`：对方发最新这句话的真实潜台词（≤45字）
        4. `reply_options`：恰好 6 条角度完全拉开、零 AI 味、高度贴合本人原声口吻的「可直接发微信回复」，每条含 `tag`（由你按当前场景起的 2~4 字意图标签，如 答应/改时间/婉拒/先核对/接情绪/留余地，禁止套用固定恋爱套路标签）、`text`（微信原话，不带序号）、`expected_reaction`（发完这句预期对方怎么回，≤20字）！同时把这 6 条纯文本同步放进 `replies` 数组。
        5. `follow_ups`：3 条发送后的分支应对预案（对方积极 / 对方含糊 / 对方冷淡）
        6. `new_memories`：本段聊天中值得长期记住的新事实/偏好/关系/事件/近况（最多 3 条；没有就返回 []）
        7. `playbook`：完整的狗头军师智能体全维度操盘对象（含 timing / subtext_xray / outcome_forecast / three_move_plan / moments_bait / date_blueprint / self_learning / missing_intel / stop_loss）
        8. `signal_intent`（可选受限枚举）：结合本轮与上轮对话，只填以下 7 个值之一，绝不填自由文本、绝不把聊天当成现实任务已完成：
           - `confirm`：对方本轮明确答应具体约定（单独“嗯/哦/哈哈/再看”等稀疏含糊回复绝不填 confirm，须填 `unclear`）
           - `reschedule`：对方提议改期/换时间
           - `changePlace`：对方只否定了具体店/地点，未取消整体约会
           - `declinePlan`：对方取消或拒绝本次具体约定，但未要求停止联系
           - `stop`：对方本人明确要求停止联系/别再找我（转述别人说过的不算 stop）
           - `unclear`：对话稀疏、含糊或反问（如“那就算了/嗯/再说”）
           - `none`：普通闲聊，与约定/边界无关
        9. `subtext_intent`（可选受限枚举，只能取 `genuineInterest|playfulTest|politeBuffer|boundaryWarning|busyNotCold|hiddenComplaint|logisticFriction|neutral`）、`constraints`（最多 4 条对方明确提过的硬/软条件，支持泛化任意忌口/过敏/日程/话题禁忌，格式 `[{"dimension":"diet|time|place|budget|energy|topic","label":"乳糖不耐受","hard":true,"trigger_terms":["牛奶","奶茶"],"avoid_terms":["无乳糖","燕麦奶"],"ttl_days":0}]`，无则 `[]`）及 `shared_moments`（仅当聊天中双方共同参与过的公开具体经历，如 `[{"summary":"上次一起逛胶片展","both_participated":true}]`，最多 2 条，无则 `[]`）。

        必须只返回严格合法 JSON，不要输出任何额外解释或 Markdown 代码块：
        {
          "analysis": "一句话局势判断",
          "tone": "对方表面情绪",
          "subtext": "对方最新这句话背后的真实内心潜台词",
          "signal_intent": "confirm|reschedule|changePlace|declinePlan|stop|unclear|none",
          "subtext_intent": "genuineInterest|playfulTest|politeBuffer|boundaryWarning|busyNotCold|hiddenComplaint|logisticFriction|neutral",
          "constraints": [{"dimension":"diet","label":"不吃辣","hard":true,"trigger_terms":[],"avoid_terms":[],"ttl_days":0}],
          "shared_moments": [],
          "reply_options": [
            {"tag": "2~4字场景意图", "text": "可直接发的零AI味短句", "expected_reaction": "预期对方怎么回"},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."}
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

        _ = absorbKeyboardDeltas()
        let prevScreenItems = previousValidMessages.map {
            GoutouScreenMessageItem(role: $0.role == .me ? .me : .other, text: $0.text)
        }
        let curScreenItems = messages.map {
            GoutouScreenMessageItem(
                role: $0.role == .me ? .me : .other,
                text: $0.text,
                isQuotedOrPlaceholder: $0.text.contains("[语音") || $0.text.contains("语音条")
            )
        }
        let multiScreenMerge = GoutouMultiScreenMerger.merge(
            previous: prevScreenItems,
            incoming: curScreenItems,
            hasDistinctAnchors: !capturedTimestamps.isEmpty
        )
        if let jpg = visionJPEGData, !jpg.isEmpty {
            let intake = multimodalIntake.ingest(GoutouMultimodalInput(
                modality: .imageObservation,
                personID: temporary ? nil : person.id,
                content: latestTurnTranscript,
                contentFingerprint: "img-\(jpg.count)-\(SharedChatFingerprint.make(messages: messages))"
            ))
            _ = intake
        }
        let hasUnverifiedVoiceOnly = latestTurnMsgs.allSatisfy { $0.text.contains("[语音") || $0.text.contains("语音条") }
        if hasUnverifiedVoiceOnly {
            _ = multimodalIntake.ingest(GoutouMultimodalInput(
                modality: .voiceTranscript,
                personID: temporary ? nil : person.id,
                content: nil,
                contentFingerprint: "voice-\(sourceShotID.uuidString)",
                audioTranscriptionAvailable: false
            ))
        }
        let turnDiff = GoutouTurnDiffEngine.compute(
            previousMessages: previousValidMessages,
            previousSuggestedReplies: temporary ? [] : (person.latestChatSession?.replies ?? []),
            currentMessages: messages,
            timestamps: capturedTimestamps
        )
        let previousReferenceBlock: String = {
            guard turnDiff == nil, !previousValidMessages.isEmpty else { return "" }
            let tail = previousValidMessages.suffix(4).map { "\($0.role == .me ? "我" : "对方"): \($0.text)" }.joined(separator: "\n")
            return "【上轮已记录对话尾部（仅供对比是否变化，勿回复旧句）】\n\(tail)"
        }()
        let realTimeContext = GoutouAgentWebTools.currentRealTimeContext(city: selfProfile.city)
        var liveWorldNote: String? = nil
        if config.liveWebSearchEnabled,
           let query = GoutouAgentWebTools.extractSearchQuery(from: latestTurnTranscript, city: selfProfile.city) {
            liveWorldNote = await GoutouAgentWebTools.fetchLiveSnippet(
                query: query,
                provider: config.webSearchProvider,
                apiKey: config.webSearchAPIKey,
                timeoutSeconds: 2.0
            )
            guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
                throw CancellationError()
            }
        }
        let multiScreenNote = (multiScreenMerge.distinctTurn == .yes && !multiScreenMerge.newlyAppended.isEmpty && !previousValidMessages.isEmpty)
            ? "【跨屏去重确认】本屏新增 \(multiScreenMerge.newlyAppended.count) 条新消息。"
            : ""
        let visionInstruction = (config.visionEnabled && visionJPEGData != nil)
            ? "【👁️ 多模态视觉直读已开启】我同时附上了裁剪后的真实微信聊天截图！请直接看图识别她发的自拍/美食/宠物/表情包含义/语音条秒数/撤回与拍一拍，并写进 `visual_cue`。"
            : ""
        let conversationContextBlock: String = {
            if let tl = timelineTranscript, !tl.isEmpty {
                return """
                【带微信时间戳完整对话流（注意回复间隔，最底端为此刻必回的最新消息！）】
                \(tl)
                >>> 此刻必须直接回应的最新消息（屏幕最底端） <<<
                \(latestTurnTranscript)
                """
            }
            return """
            【前情背景（已聊完仅作参考，禁止回旧句！）】
            \(backgroundTranscript.isEmpty ? "（无前情，下方即为开场消息）" : backgroundTranscript)
            【此刻必须直接回应的最新消息（屏幕最底端！）】
            \(latestTurnTranscript)
            """
        }()
        let userPrompt = """
        【联系人】\(person.name)（关系：\(person.relationship.rawValue)）
        【真实时间与环境】\(realTimeContext)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        \(person.storyline?.promptBlock() ?? "")
        \(turnDiff?.promptBlock() ?? previousReferenceBlock)
        \(multiScreenNote)
        \(liveWorldNote.map { "【🌐 现实世界实时检索情报（可直接自然融入回复细节，告别编空气！）】\n\($0)" } ?? "")
        \(visionInstruction)
        【期望回复风格】\(toneStyle.rawValue)：\(toneStyle.instruction)
        【已有本地记忆】
        \(topMemories.isEmpty ? "（暂无）" : topMemories)
        \(conversationContextBlock)
        """

        let currentChatFP = isPlaceholderInput ? "" : GoutouLovePlaybookEngine.chatFingerprint(messages: messages)
        let prevScoreFP = temporary ? nil : (person.lovePlaybook?.sourceFingerprint
            ?? person.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) })
        let hasPriorScore = !temporary && ((person.lovePlaybook?.isFromLLM == true) || (person.latestChatSession != nil && person.latestWarmthScore > 0))

        let hasImage = (config.visionEnabled && visionJPEGData != nil)
        let routedConfig = config.routed(for: hasImage ? .vision : .deep)
        let routedURL = routedConfig.chatCompletionsURL ?? url

        let raw: String
        do {
            raw = try await sendChatCompletion(
                config: routedConfig,
                url: routedURL,
                system: systemPrompt,
                user: userPrompt,
                temperature: 0.45,
                imageJPEGData: hasImage ? visionJPEGData : nil
            )
        } catch {
            guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
                throw CancellationError()
            }
            throw error
        }
        guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
            throw CancellationError()
        }
        let parsed = try parseSmartJSON(
            raw,
            personName: person.name,
            relationship: person.relationship.rawValue,
            existingMemories: chosenMemories.map(\.content),
            fallbackScore: person.latestWarmthScore,
            previousFingerprint: prevScoreFP,
            currentFingerprint: currentChatFP,
            hasPriorLLMScore: hasPriorScore,
            priorSelfLearning: priorSelfLearning,
            priorAgentPlan: person.lovePlaybook?.agentPlan,
            priorPlaybook: person.lovePlaybook
        )

        var updatedPerson = person
        let previousMessagesBeforeReplace: [GoutouChatClipboardMessage]
        if !temporary {
            guard let current = people.first(where: { $0.id == person.id }) else { throw CancellationError() }
            updatedPerson = current
            previousMessagesBeforeReplace = current.latestChatSession?.messages ?? []
        } else {
            previousMessagesBeforeReplace = []
        }
        let isDuplicateNow = isDuplicateFingerprint || isDuplicateScreenFingerprint(
            messages: messages,
            person: temporary ? nil : updatedPerson,
            temporary: temporary,
            isPlaceholderInput: isPlaceholderInput
        )
        let hasNewIncomingNow = GTSignalBuilder.hasNewIncomingOtherMessage(
            previous: previousMessagesBeforeReplace,
            current: currentMessagesForSignal,
            isRepeated: isDuplicateNow
        )

        // 在替换历史之前，唯一一次融合本地证据与同轮模型受限枚举意图！
        let allowScoreAndLearning = !temporary && !isDuplicateNow && !isPlaceholderInput &&
            hasReliableIncomingSpeaker && hasNewIncomingNow && parsed.signalIntent != .stop
        let verifiedTurnScore: Int? = allowScoreAndLearning ? parsed.playbook.intimacyScore : nil
        let fusedSignal = GTSignalBuilder.makeFused(
            previous: previousMessagesBeforeReplace,
            current: currentMessagesForSignal,
            reliable: speakerReliableForContact,
            speakerReliableForStop: hasReliableIncomingSpeaker && !isPlaceholderInput,
            repeatedOverride: isDuplicateNow,
            score: verifiedTurnScore,
            modelKind: parsed.signalIntent
        )
        let isStopped = (fusedSignal.kind == .stop)
        let effectiveAllowLearning = allowScoreAndLearning && !isStopped
        let score = effectiveAllowLearning ? parsed.playbook.intimacyScore : updatedPerson.latestWarmthScore
        let finalReplies = isStopped ? [] : parsed.replies
        let finalReplyOptions = isStopped ? [] : parsed.replyOptions

        // 1. 自动提炼并去重写入本地记忆（v5.0.9 P0 修复：立刻同步回 updatedPerson.memories，防止末尾 struct 覆盖抹除刚学到的记忆！）
        let added = effectiveAllowLearning ? mergeAutoMemories(parsed.memories, for: updatedPerson.id) : []
        if !temporary, !added.isEmpty, let latestIdx = people.firstIndex(where: { $0.id == updatedPerson.id }) {
            updatedPerson.memories = people[latestIdx].memories
        }
        // v5.0.9：深度复盘同样启用微指纹异常雷达，把反常冷淡预警自然融入 pitfallWarning
        var anomalyHint: String? = nil
        if !temporary && !isPlaceholderInput && !isDuplicateNow && !isStopped,
           let latestOther = currentMessagesForSignal.last(where: { $0.role == .other })?.text,
           let fp = GoutouTrueDreamEngine.loadFingerprint(for: updatedPerson.id),
           fp.sampleCount >= 5 {
            let prevMe = currentMessagesForSignal.last(where: { $0.role == .me })?.text ?? ""
            if let anomaly = GoutouTrueDreamEngine.detectAnomaly(latestOther: latestOther, baseline: fp, previousMe: prevMe) {
                anomalyHint = "微指纹异常：\(anomaly.reason)"
            }
        }

        // 2. 记录历史复盘会话（同屏重复不加分、不堆叠新证据；不把未确认任务写进旧委托）
        let session = SavedChatSession(
            id: UUID(),
            createdAt: Date(),
            messages: messages,
            analysis: isStopped ? "对方已明确拒绝联系，建议停手别再发。" : parsed.analysis,
            tone: isStopped ? "明确边界" : parsed.tone,
            replies: finalReplies,
            warmthScore: score,
            addedMemoriesCount: added.count
        )
        var synthesizedInsight: GTAgentInsightCapsule? = nil
        if !temporary {
            if isStopped && !isDuplicateNow {
                let stopEval = GoutouSemanticEvaluation(act: .stop, scope: .contact, decision: .hold, blockContact: true)
                delegationStore.applySemanticUpdate(for: updatedPerson.id, evaluation: stopEval)
                delegationStore.save()
            }
            if !isDuplicateNow && !isPlaceholderInput {
                var ledger = updatedPerson.factLedger ?? GoutouFactLedger()
                let shotEv = GoutouEvidence(
                    personID: updatedPerson.id,
                    source: .shot,
                    sourceShotID: sourceShotID,
                    actor: (hasReliableIncomingSpeaker && hasNewIncomingNow) ? .other : .unknown,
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
                // v5.0.5：核验并写入真实双方共享经历（必须双方都在当前有效对话里出现 + 非重复/停联/模拟）
                let hasBothParticipants = currentMessagesForSignal.contains(where: { $0.role == .me }) &&
                    currentMessagesForSignal.contains(where: { $0.role == .other })
                if effectiveAllowLearning && hasBothParticipants && !parsed.sharedMoments.isEmpty {
                    var seenSummaries = Set(updatedPerson.sharedExperiences.map { Self.normalizeMemory($0.summary) })
                    for moment in parsed.sharedMoments where moment.bothParticipated {
                        let cleanSum = moment.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normSum = Self.normalizeMemory(cleanSum)
                        guard cleanSum.count >= 4, cleanSum.count <= 24, !normSum.isEmpty, !seenSummaries.contains(normSum) else { continue }
                        seenSummaries.insert(normSum)
                        updatedPerson.sharedExperiences.insert(GoutouSharedExperienceCandidate(
                            personID: updatedPerson.id,
                            summary: cleanSum,
                            participantActors: ["me", "other"],
                            visibility: .sharedVisible,
                            isSimulation: false
                        ), at: 0)
                    }
                    updatedPerson.sharedExperiences = Array(updatedPerson.sharedExperiences.prefix(20))
                }

                let daysGap = max(0, Calendar.current.dateComponents([.day], from: updatedPerson.updatedAt, to: Date()).day ?? 0)
                let realStats = GoutouInitiativeStats.compute(
                    fromSessionBatches: updatedPerson.sessions.map { (date: $0.createdAt, messages: $0.messages) } + [(date: Date(), messages: currentMessagesForSignal)]
                )
                let eligibleCallbacks = GoutouSharedMemoryGuard.eligibleCallbacks(
                    from: updatedPerson.sharedExperiences,
                    activePersonID: updatedPerson.id,
                    isGroupChat: false
                )
                let semanticPreferredHook = GoutouSemanticEngine.shared.bestSharedCallback(
                    from: eligibleCallbacks,
                    forQuery: latestTurnTranscript
                )?.summary
                synthesizedInsight = GTInsightSynthesizer.synthesize(
                    messages: currentMessagesForSignal,
                    memories: updatedPerson.activeMemories.map(\.content) + added.map(\.content),
                    sharedExperiences: updatedPerson.sharedExperiences,
                    adviceHistory: &updatedPerson.adviceHistory,
                    activePersonID: updatedPerson.id,
                    reliable: speakerReliableForContact,
                    isRepeated: isDuplicateNow,
                    isStopped: isStopped,
                    modelSubtextIntent: parsed.subtextIntent,
                    modelSubtextLine: parsed.subtext,
                    modelConstraints: parsed.constraints,
                    daysSinceLastObservation: daysGap,
                    hasSharedAnchor: true,
                    initiativeStats: realStats,
                    preferredSharedHook: semanticPreferredHook
                )
                if effectiveAllowLearning,
                   let timing = parsed.playbook.agentPlan?.timing,
                   (!timing.shouldReplyNow || timing.action.contains("缓") || timing.action.contains("延迟") || timing.action.contains("晾") || timing.action.contains("不回")) {
                    updatedPerson.adviceHistory.append(GoutouAdviceRecord(
                        personID: updatedPerson.id,
                        goal: parsed.activeGoal ?? "稳住节奏",
                        direction: "coolDown",
                        invalidationCondition: "对方质疑冷淡或不想见"
                    ))
                    updatedPerson.adviceHistory = Array(updatedPerson.adviceHistory.suffix(8))
                }
            }
        }
        if !temporary && !isPlaceholderInput && !isDuplicateNow {
            if let first = updatedPerson.sessions.first,
               !currentChatFP.isEmpty,
               GoutouLovePlaybookEngine.chatFingerprint(messages: first.messages) == currentChatFP {
                updatedPerson.sessions[0] = session
            } else {
                updatedPerson.sessions.insert(session, at: 0)
                updatedPerson.sessions = Array(updatedPerson.sessions.prefix(20))
            }
        }
        if effectiveAllowLearning {
            updatedPerson.lovePlaybook = parsed.playbook
        }
        if let turnDiff, !isDuplicateNow {
            updatedPerson.lastTurnDiff = turnDiff
        }
        if effectiveAllowLearning, let ep = parsed.storylineUpdate, !ep.isEmpty {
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
        if !temporary, let idx = people.firstIndex(where: { $0.id == updatedPerson.id }) {
            people[idx] = updatedPerson
        }
        if !isDuplicateNow {
            totalAssistCount += 1
        }
        save()

        // 3. 写入 SharedChatStore（如有 App Group）+ 发布 SmartReplyPacket 与融合后的 GTAgentSignal 到键盘！
        if !isPlaceholderInput {
            let payloadForStore = GoutouChatClipboardPayload(messages: messages)
            _ = try? SharedChatStore().save(payloadForStore)
        }

        let finalDecision: GoutouActionDecision = {
            if isStopped { return .hold }
            if parsed.isExplicitHold || finalReplies.isEmpty { return .hold }
            return .offer
        }()

        let packet = GoutouSmartReplyPacket(
            personName: updatedPerson.name,
            analysis: session.analysis,
            tone: session.tone,
            replies: finalReplies,
            messages: isPlaceholderInput ? [] : messages,
            generatedAt: Date(),
            fingerprint: SharedChatFingerprint.make(messages: messages),
            matchedGuides: routed.titles.isEmpty ? nil : routed.titles,
            subtext: parsed.subtext,
            followUps: isStopped ? nil : (parsed.followUps.isEmpty ? nil : parsed.followUps),
            replyOptions: finalReplyOptions.isEmpty ? nil : finalReplyOptions,
            visualCue: parsed.visualCue,
            pitfallWarning: isStopped ? "对方已明确划出边界，停止继续发消息。" : (parsed.pitfallWarning ?? anomalyHint),
            worldContextNote: liveWorldNote
        )
        let transfer = syncPrefsAndPersonToKeyboard(
            person: temporary ? nil : updatedPerson,
            smartReply: packet,
            decision: finalDecision,
            agentSignal: fusedSignal,
            agentInsight: synthesizedInsight,
            allowActivePersonFallback: false
        )

        return SmartAnalysisOutcome(
            person: updatedPerson,
            analysis: session.analysis,
            tone: session.tone,
            warmthScore: score,
            replies: finalReplies,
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
        hasReliableIncomingSpeaker: Bool = true,
        isPlaceholderInput: Bool = false
    ) async throws -> SmartAnalysisOutcome {
        let messages = messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !messages.isEmpty else {
            throw NSError(domain: "GoutouVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有识别到聊天内容"])
        }

        // 入口即抢占请求序号，杜绝旧请求在联网或推理完成后异步覆盖新请求！
        let requestID = UUID()
        latestAnalysisID = requestID

        let resolution = resolveScanIdentity(
            headerTitle: headerTitle,
            temporaryIfUnnamed: temporaryIfUnnamed,
            overridePersonID: overridePersonID,
            createIfMissing: true
        )
        let ambiguousIdentity = resolution.ambiguousIdentity
        let temporary = resolution.temporary
        let currentMessagesForSignal = isPlaceholderInput ? [] : messages

        if ambiguousIdentity {
            let holdPerson = VaultPerson(name: "待确认对象")
            let ambiguousSignal = GTSignalBuilder.makeFused(
                previous: [],
                current: currentMessagesForSignal,
                reliable: false,
                repeatedOverride: false,
                score: nil,
                modelKind: nil
            )
            let holdPacket = GoutouSmartReplyPacket(
                personName: holdPerson.name,
                analysis: "未确认当前联系人，已暂停调用专属记忆。",
                tone: "待确认",
                replies: [],
                messages: [],
                generatedAt: Date(),
                fingerprint: SharedChatFingerprint.make(messages: messages)
            )
            let transfer = syncPrefsAndPersonToKeyboard(
                person: nil,
                smartReply: holdPacket,
                decision: .hold,
                agentSignal: ambiguousSignal,
                allowActivePersonFallback: false
            )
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
        } else if let resolvedPerson = resolution.person {
            person = resolvedPerson
        } else if overridePersonID != nil {
            throw NSError(domain: "GoutouVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "未找到该联系人档案"])
        } else {
            person = findOrCreatePerson(named: resolution.sanitizedHeader)
        }

        let previousValidMessages = temporary ? [] : (person.latestChatSession?.messages ?? [])
        let isDuplicateFingerprint = isDuplicateScreenFingerprint(
            messages: messages,
            person: temporary ? nil : person,
            temporary: temporary,
            isPlaceholderInput: isPlaceholderInput
        )
        let speakerReliableForContact = !temporary && !isPlaceholderInput && hasReliableIncomingSpeaker &&
            currentMessagesForSignal.contains(where: { $0.role == .other })

        let latestOtherText = isPlaceholderInput ? "" : (messages.last(where: { $0.role == .other })?.text ?? "")
        let priorMeText = isPlaceholderInput ? nil : messages.last(where: { $0.role == .me })?.text
        let preSemantic = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMeText,
            incomingMessage: latestOtherText,
            reliableSpeaker: hasReliableIncomingSpeaker && !isPlaceholderInput
        )
        if preSemantic.act == .stop && preSemantic.scope == .contact {
            if !temporary && !isDuplicateFingerprint {
                delegationStore.applySemanticUpdate(for: person.id, evaluation: preSemantic)
                delegationStore.save()
            }
            let stopSignal = GTSignalBuilder.makeFused(
                previous: previousValidMessages,
                current: currentMessagesForSignal,
                reliable: speakerReliableForContact,
                speakerReliableForStop: hasReliableIncomingSpeaker && !isPlaceholderInput,
                repeatedOverride: isDuplicateFingerprint,
                score: nil,
                modelKind: .stop
            )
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
            let transfer = syncPrefsAndPersonToKeyboard(
                person: temporary ? nil : person,
                smartReply: holdPacket,
                decision: .hold,
                agentSignal: stopSignal,
                allowActivePersonFallback: false
            )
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

        guard let config = GoutouConfig.load(), config.isReady, let url = config.chatCompletionsURL else {
            throw NSError(domain: "GoutouVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先在「设置 -> 模型接口」配置 API 与模型"])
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

        _ = absorbKeyboardDeltas()
        if let jpg = visionJPEGData, !jpg.isEmpty {
            _ = multimodalIntake.ingest(GoutouMultimodalInput(
                modality: .imageObservation,
                personID: temporary ? nil : person.id,
                content: latestTurnTranscript,
                contentFingerprint: "fast-img-\(jpg.count)-\(SharedChatFingerprint.make(messages: messages))"
            ))
        }
        let fastPrevItems = previousValidMessages.map {
            GoutouScreenMessageItem(role: $0.role == .me ? .me : .other, text: $0.text)
        }
        let fastCurItems = messages.map {
            GoutouScreenMessageItem(
                role: $0.role == .me ? .me : .other,
                text: $0.text,
                isQuotedOrPlaceholder: $0.text.contains("[语音") || $0.text.contains("语音条")
            )
        }
        _ = GoutouMultiScreenMerger.merge(
            previous: fastPrevItems,
            incoming: fastCurItems,
            hasDistinctAnchors: !capturedTimestamps.isEmpty
        )
        // 1. 跨屏自动差分：还原用户上轮到底发了什么 & 她真实反应是升温还是变冷！
        let turnDiff = GoutouTurnDiffEngine.compute(
            previousMessages: previousValidMessages,
            previousSuggestedReplies: temporary ? [] : (person.latestChatSession?.replies ?? []),
            currentMessages: messages,
            timestamps: capturedTimestamps
        )
        let previousReferenceBlock: String = {
            guard turnDiff == nil, !previousValidMessages.isEmpty else { return "" }
            let tail = previousValidMessages.suffix(4).map { "\($0.role == .me ? "我" : "TA"): \($0.text)" }.joined(separator: "\n")
            return "上轮参考（勿回旧句）：\n\(tail)"
        }()

        // 2. 现实世界时间感 + 极速通道仅在显式配置极速付费源（bocha/tavily/amap）时才联网，默认 auto 模式绝不阻塞极速识屏！
        let realTimeContext = GoutouAgentWebTools.currentRealTimeContext(city: selfProfile.city)
        var liveWorldNote: String? = nil
        let fastProvider = config.webSearchProvider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasPaidFastSearch = ["bocha", "tavily", "amap"].contains(fastProvider) && !config.webSearchAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if config.liveWebSearchEnabled, hasPaidFastSearch,
           let query = GoutouAgentWebTools.extractSearchQuery(from: latestTurnTranscript, city: selfProfile.city) {
            liveWorldNote = await GoutouAgentWebTools.fetchLiveSnippet(
                query: query,
                provider: config.webSearchProvider,
                apiKey: config.webSearchAPIKey,
                timeoutSeconds: 1.2
            )
            guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
                throw CancellationError()
            }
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
        if !filteredOriginals.isEmpty && toneDNA.autoLearnFromKeyboard && !temporary && !isDuplicateFingerprint && !isPlaceholderInput {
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
        2. 宁缺毋滥，只给 **4 条角度彻底拉开、真正像真人随口发的微信原话**，不凑数；
        \(GoutouVoice.examplesBlock(relationship: person.relationship.rawValue, romantic: GoutouSkillRouter.isRomanticRelationship(person.relationship.rawValue)))
        3. 如果你发现用户前面聊偏了或发错会翻车，必须在 `pitfall_warning` 一针见血拦住他；
        4. 若有真实世界情报或用户真实档案，自然融入细节，严禁编造用户不存在的生活！
        5. `signal_intent`（可选受限枚举）只能取 `confirm|reschedule|changePlace|declinePlan|stop|unclear|none`，严格区分改期(`reschedule`)、换地点(`changePlace`)、取消本次(`declinePlan`)与拒绝联系(`stop`)；对话稀疏/含糊(如“嗯/哦/哈哈/那就算了/再看”)必须填 `unclear`，严禁把对话当成现实任务已完成或填自由文本！
        6. `subtext_intent` 只能取 `genuineInterest|playfulTest|politeBuffer|boundaryWarning|busyNotCold|hiddenComplaint|logisticFriction|neutral`；`constraints` 提取对方明确硬/软限制(如忌口/某天不行/怕排队，最多4条，无则[])。
        \(tasteMemory.promptBlock())
        \(liveVoiceBlock)
        \(dnaBlock)
        只返回严格合法 JSON（不要解释和 Markdown 代码块）：
        {"visual_cue":"≤28字看图+时间差洞察(无图则写时间差/情绪观察)","analysis":"≤28字一针见血局势真诊断(直指真实水温与前句得失)","tone":"≤10字情绪","subtext":"≤34字真实内心OS","pitfall_warning":"≤24字此刻最易踩的1个翻车雷区","signal_intent":"confirm|reschedule|changePlace|declinePlan|stop|unclear|none","subtext_intent":"genuineInterest|playfulTest|politeBuffer|boundaryWarning|busyNotCold|hiddenComplaint|logisticFriction|neutral","constraints":[{"dimension":"diet|time|place|budget|energy|topic","label":"≤12字","hard":true,"trigger_terms":[],"avoid_terms":[],"ttl_days":0}],"shared_moments":[{"summary":"≤18字双方共同经历(无则[])","both_participated":true}],"intimacy_score":<0-100整数>,"timing":{"action":"秒回|缓回|先不回","wait_window":"如3-8分钟或晾25分钟","should_reply_now":true,"reason":"≤20字"},"reply_options":[{"tag":"最稳接住","text":"微信原话","expected_reaction":"≤16字预期对方怎么回"},{"tag":"轻松幽默","text":"...","expected_reaction":"..."},{"tag":"自然推进","text":"...","expected_reaction":"..."},{"tag":"进退留白","text":"...","expected_reaction":"..."}],"storyline_update":"≤26字本轮进展摘要","open_hook":"≤16字可延续钩子","active_goal":"≤16字当前阶段目标","goal_progress":<0-100整数>,"new_memories":[{"content":"新事实(无则[])","category":"偏好","importance":4,"ttl_days":0}]}
        """

        let fastConversationBlock: String = {
            if let tl = timelineTranscript, !tl.isEmpty {
                return "带时间完整对话流：\n\(tl)\n>>> 此刻必回的最新消息（最底端） <<<\n\(latestTurnTranscript)"
            }
            return "\(backgroundTranscript.isEmpty ? "" : "前情（仅参考勿回）：\n\(backgroundTranscript)\n")最新消息（必回）：\n\(latestTurnTranscript)"
        }()
        let userPrompt = """
        对象：\(person.name)（\(person.relationship.rawValue)，当前\(person.latestWarmthScore)°，风格：\(toneStyle.rawValue)）
        \(realTimeContext)
        \(selfProfile.promptBlock())
        \(person.storyline?.promptBlock() ?? "")
        \(turnDiff?.promptBlock() ?? previousReferenceBlock)
        \(liveWorldNote.map { "【🌐 现实世界实时检索】\($0)" } ?? "")
        \(topMemories.isEmpty ? "" : "有效记忆：\n\(topMemories)")
        \(fastConversationBlock)
        """

        let currentChatFP = isPlaceholderInput ? "" : GoutouLovePlaybookEngine.chatFingerprint(messages: messages)
        let prevScoreFP = temporary ? nil : (person.lovePlaybook?.sourceFingerprint
            ?? person.latestChatSession.map { GoutouLovePlaybookEngine.chatFingerprint(messages: $0.messages) })
        let hasPriorScore = !temporary && ((person.lovePlaybook?.isFromLLM == true) || (person.latestChatSession != nil && person.latestWarmthScore > 0))

        let fastHasImage = (config.visionEnabled && visionJPEGData != nil)
        let fastRoutedConfig = config.routed(for: fastHasImage ? .vision : .fast)
        let fastRoutedURL = fastRoutedConfig.chatCompletionsURL ?? url

        let raw: String
        do {
            raw = try await sendChatCompletion(
                config: fastRoutedConfig,
                url: fastRoutedURL,
                system: systemPrompt,
                user: userPrompt,
                temperature: 0.42,
                maxTokens: 3072,
                timeoutSeconds: 30,
                imageJPEGData: fastHasImage ? visionJPEGData : nil
            )
        } catch {
            guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
                throw CancellationError()
            }
            throw error
        }
        guard requestID == latestAnalysisID, temporary || activePersonID == person.id else {
            throw CancellationError()
        }
        let parsed = try parseSmartJSON(
            raw,
            personName: person.name,
            relationship: person.relationship.rawValue,
            existingMemories: chosenMemories.map(\.content),
            fallbackScore: person.latestWarmthScore,
            previousFingerprint: prevScoreFP,
            currentFingerprint: currentChatFP,
            hasPriorLLMScore: hasPriorScore,
            priorSelfLearning: person.lovePlaybook?.agentPlan?.selfLearning,
            priorAgentPlan: person.lovePlaybook?.agentPlan,
            priorPlaybook: person.lovePlaybook
        )

        var updatedPerson = person
        let previousMessagesBeforeReplace: [GoutouChatClipboardMessage]
        if !temporary {
            guard let current = people.first(where: { $0.id == person.id }) else { throw CancellationError() }
            updatedPerson = current
            previousMessagesBeforeReplace = current.latestChatSession?.messages ?? []
        } else {
            previousMessagesBeforeReplace = []
        }
        let isDuplicateNow = isDuplicateFingerprint || isDuplicateScreenFingerprint(
            messages: messages,
            person: temporary ? nil : updatedPerson,
            temporary: temporary,
            isPlaceholderInput: isPlaceholderInput
        )
        let hasNewIncomingNow = GTSignalBuilder.hasNewIncomingOtherMessage(
            previous: previousMessagesBeforeReplace,
            current: currentMessagesForSignal,
            isRepeated: isDuplicateNow
        )

        // 在替换历史之前，唯一一次融合本地证据与同轮模型受限枚举意图！
        let allowScoreAndLearning = !temporary && !isDuplicateNow && !isPlaceholderInput &&
            hasReliableIncomingSpeaker && hasNewIncomingNow && parsed.signalIntent != .stop
        let verifiedTurnScore: Int? = allowScoreAndLearning ? parsed.playbook.intimacyScore : nil
        let fusedSignal = GTSignalBuilder.makeFused(
            previous: previousMessagesBeforeReplace,
            current: currentMessagesForSignal,
            reliable: speakerReliableForContact,
            speakerReliableForStop: hasReliableIncomingSpeaker && !isPlaceholderInput,
            repeatedOverride: isDuplicateNow,
            score: verifiedTurnScore,
            modelKind: parsed.signalIntent
        )
        let isStopped = (fusedSignal.kind == .stop)
        let effectiveAllowLearning = allowScoreAndLearning && !isStopped
        let score = effectiveAllowLearning ? parsed.playbook.intimacyScore : updatedPerson.latestWarmthScore
        let finalReplies = isStopped ? [] : parsed.replies
        let finalReplyOptions = isStopped ? [] : parsed.replyOptions
        let added = effectiveAllowLearning ? mergeAutoMemories(Array(parsed.memories.prefix(2)), for: updatedPerson.id) : []
        // v5.0.9 P0 修复：同步刚合并的新记忆回 updatedPerson，彻底根治末尾 people[idx] = updatedPerson 静默抹除新记忆！
        if !temporary, !added.isEmpty, let latestIdx = people.firstIndex(where: { $0.id == updatedPerson.id }) {
            updatedPerson.memories = people[latestIdx].memories
        }
        // v5.0.9：每次新对方发言自动用微指纹雷达探测反常冷淡，并把高危预警自然融入 pitfallWarning
        var anomalyHint: String? = nil
        if !temporary && !isPlaceholderInput && !isDuplicateNow && !isStopped,
           let latestOther = currentMessagesForSignal.last(where: { $0.role == .other })?.text,
           let fp = GoutouTrueDreamEngine.loadFingerprint(for: updatedPerson.id),
           fp.sampleCount >= 5 {
            let prevMe = currentMessagesForSignal.last(where: { $0.role == .me })?.text ?? ""
            if let anomaly = GoutouTrueDreamEngine.detectAnomaly(latestOther: latestOther, baseline: fp, previousMe: prevMe) {
                anomalyHint = "微指纹异常：\(anomaly.reason)"
            }
        }

        let session = SavedChatSession(
            id: UUID(),
            createdAt: Date(),
            messages: messages,
            analysis: isStopped ? "对方已明确拒绝联系，建议停手别再发。" : parsed.analysis,
            tone: isStopped ? "明确边界" : parsed.tone,
            replies: finalReplies,
            warmthScore: score,
            addedMemoriesCount: added.count
        )
        var fastSynthesizedInsight: GTAgentInsightCapsule? = nil
        if !temporary {
            if isStopped && !isDuplicateNow {
                let stopEval = GoutouSemanticEvaluation(act: .stop, scope: .contact, decision: .hold, blockContact: true)
                delegationStore.applySemanticUpdate(for: updatedPerson.id, evaluation: stopEval)
                delegationStore.save()
            }
            if !isDuplicateNow && !isPlaceholderInput {
                var ledger = updatedPerson.factLedger ?? GoutouFactLedger()
                let shotEv = GoutouEvidence(
                    personID: updatedPerson.id,
                    source: .shot,
                    sourceShotID: sourceShotID,
                    actor: (hasReliableIncomingSpeaker && hasNewIncomingNow) ? .other : .unknown,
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
                let fastBothParticipants = currentMessagesForSignal.contains(where: { $0.role == .me }) &&
                    currentMessagesForSignal.contains(where: { $0.role == .other })
                if effectiveAllowLearning && fastBothParticipants && !parsed.sharedMoments.isEmpty {
                    var seenSummaries = Set(updatedPerson.sharedExperiences.map { Self.normalizeMemory($0.summary) })
                    for moment in parsed.sharedMoments where moment.bothParticipated {
                        let cleanSum = moment.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normSum = Self.normalizeMemory(cleanSum)
                        guard cleanSum.count >= 4, cleanSum.count <= 24, !normSum.isEmpty, !seenSummaries.contains(normSum) else { continue }
                        seenSummaries.insert(normSum)
                        updatedPerson.sharedExperiences.insert(GoutouSharedExperienceCandidate(
                            personID: updatedPerson.id,
                            summary: cleanSum,
                            participantActors: ["me", "other"],
                            visibility: .sharedVisible,
                            isSimulation: false
                        ), at: 0)
                    }
                    updatedPerson.sharedExperiences = Array(updatedPerson.sharedExperiences.prefix(20))
                }
                let daysGap = max(0, Calendar.current.dateComponents([.day], from: updatedPerson.updatedAt, to: Date()).day ?? 0)
                let fastStats = GoutouInitiativeStats.compute(
                    fromSessionBatches: updatedPerson.sessions.map { (date: $0.createdAt, messages: $0.messages) } + [(date: Date(), messages: currentMessagesForSignal)]
                )
                let fastEligible = GoutouSharedMemoryGuard.eligibleCallbacks(
                    from: updatedPerson.sharedExperiences,
                    activePersonID: updatedPerson.id,
                    isGroupChat: false
                )
                let fastPreferredHook = GoutouSemanticEngine.shared.bestSharedCallback(
                    from: fastEligible,
                    forQuery: latestTurnTranscript
                )?.summary
                fastSynthesizedInsight = GTInsightSynthesizer.synthesize(
                    messages: currentMessagesForSignal,
                    memories: updatedPerson.activeMemories.map(\.content) + added.map(\.content),
                    sharedExperiences: updatedPerson.sharedExperiences,
                    adviceHistory: &updatedPerson.adviceHistory,
                    activePersonID: updatedPerson.id,
                    reliable: speakerReliableForContact,
                    isRepeated: isDuplicateNow,
                    isStopped: isStopped,
                    modelSubtextIntent: parsed.subtextIntent,
                    modelSubtextLine: parsed.subtext,
                    modelConstraints: parsed.constraints,
                    daysSinceLastObservation: daysGap,
                    hasSharedAnchor: true,
                    initiativeStats: fastStats,
                    preferredSharedHook: fastPreferredHook
                )
                if effectiveAllowLearning,
                   let timing = parsed.playbook.agentPlan?.timing,
                   (!timing.shouldReplyNow || timing.action.contains("缓") || timing.action.contains("延迟") || timing.action.contains("晾") || timing.action.contains("不回")) {
                    updatedPerson.adviceHistory.append(GoutouAdviceRecord(
                        personID: updatedPerson.id,
                        goal: parsed.activeGoal ?? "稳住节奏",
                        direction: "coolDown",
                        invalidationCondition: "对方质疑冷淡或不想见"
                    ))
                    updatedPerson.adviceHistory = Array(updatedPerson.adviceHistory.suffix(8))
                }
            }
        }
        if !temporary && !isPlaceholderInput && !isDuplicateNow {
            if let first = updatedPerson.sessions.first,
               !currentChatFP.isEmpty,
               GoutouLovePlaybookEngine.chatFingerprint(messages: first.messages) == currentChatFP {
                updatedPerson.sessions[0] = session
            } else {
                updatedPerson.sessions.insert(session, at: 0)
                updatedPerson.sessions = Array(updatedPerson.sessions.prefix(20))
            }
        }
        if effectiveAllowLearning {
            updatedPerson.lovePlaybook = parsed.playbook
        }
        if let turnDiff, !isDuplicateNow {
            updatedPerson.lastTurnDiff = turnDiff
            // v5.0.2 (B1)：不再仅凭单轮启发式信号向 selfLearning 写入成败经验，只保留中性事实摘要！
            if var pb = updatedPerson.lovePlaybook, var plan = pb.agentPlan {
                plan.selfLearning.lastTurnReview = turnDiff.summaryLine
                pb.agentPlan = plan
                updatedPerson.lovePlaybook = pb
            }
        }
        if effectiveAllowLearning, let ep = parsed.storylineUpdate, !ep.isEmpty {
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
        if !temporary, let idx = people.firstIndex(where: { $0.id == updatedPerson.id }) {
            people[idx] = updatedPerson
        }
        if !isDuplicateNow {
            totalAssistCount += 1
        }
        save()

        if !isPlaceholderInput {
            let payloadForStore = GoutouChatClipboardPayload(messages: messages)
            _ = try? SharedChatStore().save(payloadForStore)
        }

        let finalDecision: GoutouActionDecision = {
            if isStopped { return .hold }
            if parsed.isExplicitHold || finalReplies.isEmpty { return .hold }
            return .offer
        }()

        let packet = GoutouSmartReplyPacket(
            personName: updatedPerson.name,
            analysis: session.analysis,
            tone: session.tone,
            replies: finalReplies,
            messages: isPlaceholderInput ? [] : messages,
            generatedAt: Date(),
            fingerprint: SharedChatFingerprint.make(messages: messages),
            matchedGuides: nil,
            subtext: parsed.subtext,
            followUps: isStopped ? nil : (parsed.followUps.isEmpty ? nil : parsed.followUps),
            replyOptions: finalReplyOptions.isEmpty ? nil : finalReplyOptions,
            visualCue: parsed.visualCue,
            pitfallWarning: isStopped ? "对方已明确划出边界，停止继续发消息。" : (parsed.pitfallWarning ?? anomalyHint),
            worldContextNote: liveWorldNote
        )
        let transfer = syncPrefsAndPersonToKeyboard(
            person: temporary ? nil : updatedPerson,
            smartReply: packet,
            decision: finalDecision,
            agentSignal: fusedSignal,
            agentInsight: fastSynthesizedInsight,
            allowActivePersonFallback: false
        )

        return SmartAnalysisOutcome(
            person: updatedPerson,
            analysis: session.analysis,
            tone: session.tone,
            warmthScore: score,
            replies: finalReplies,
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
        \(GoutouVoice.examplesBlock(relationship: person?.relationship.rawValue ?? "", romantic: GoutouSkillRouter.isRomanticRelationship(person?.relationship.rawValue ?? "")))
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
        return Array(GoutouVoice.tidy(replies, last: isIncomingMessage ? clean : "").prefix(3))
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
        imageJPEGData: Data? = nil,
        transientRetryCount: Int = 0
    ) async throws -> String {
        let modelName = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelKey = "\(url.absoluteString.lowercased())::\(modelName.lowercased())"

        // v5.0.9：全量外发文本统一过本地双射 PII 隐私保险箱，回包无痕还原！
        let customTerms = GoutouPrivacyTermsStore.load()
        let maskedSystemRes = GoutouPrivacyVault.mask(system, customTerms: customTerms)
        let piiSession = maskedSystemRes.session
        var maskedUser = GoutouPrivacyVault.mask(user, customTerms: customTerms, reusing: piiSession).masked

        let effectiveImage: Data? = Self.unsupportedVisionModels.contains(modelKey) ? nil : imageJPEGData
        if effectiveImage == nil {
            // 纯文本路径剔除误导模型的“已附真实截图”声明
            maskedUser = maskedUser
                .replacingOccurrences(of: "【👁️ 多模态视觉直读已开启】我同时附上了裁剪后的真实微信聊天截图！请直接看图识别她发的自拍/美食/宠物/表情包含义/语音条秒数/撤回与拍一拍，并写进 `visual_cue`。", with: "")
        }

        let userMessageObj: [String: Any]
        if let jpg = effectiveImage, !jpg.isEmpty {
            let b64 = jpg.base64EncodedString()
            userMessageObj = [
                "role": "user",
                "content": [
                    ["type": "text", "text": maskedUser],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)", "detail": "low"]],
                ],
            ]
        } else {
            userMessageObj = ["role": "user", "content": maskedUser]
        }
        var body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": maskedSystemRes.masked],
                userMessageObj,
            ],
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": false,
        ]
        let effectiveReasoningOverride: GoutouReasoningEffort? = Self.unsupportedReasoningModels.contains(modelKey)
            ? .auto
            : overrideReasoningEffort
        let appliedReasoning = config.applyReasoningParameters(to: &body, overrideEffort: effectiveReasoningOverride)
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

        let (data, response) = try await Self.sharedAPISession.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let bodyText = String(data: data, encoding: .utf8)?.prefix(240) ?? ""
            let lowerBody = bodyText.lowercased()

            // 瞬态 502/503/504 自动做 1 次快速重试
            if [502, 503, 504].contains(http.statusCode), transientRetryCount == 0 {
                try? await Task.sleep(nanoseconds: 350_000_000)
                return try await sendChatCompletion(
                    config: config,
                    url: url,
                    system: system,
                    user: user,
                    temperature: temperature,
                    maxTokens: maxTokens,
                    timeoutSeconds: timeoutSeconds,
                    overrideReasoningEffort: overrideReasoningEffort,
                    imageJPEGData: effectiveImage,
                    transientRetryCount: 1
                )
            }

            // v5.0.9：优先辨别报错正文是 reasoning 参数被拒还是 image_url 被拒，绝不把视觉模型误降级为盲人！
            let looksLikeReasoningError = lowerBody.contains("reason") || lowerBody.contains("think") || lowerBody.contains("effort")
            let looksLikeVisionError = lowerBody.contains("image") || lowerBody.contains("vision") || lowerBody.contains("multimodal") || lowerBody.contains("content")

            if http.statusCode == 400 && appliedReasoning && (looksLikeReasoningError || effectiveImage == nil) {
                let effectiveEffort = effectiveReasoningOverride ?? config.reasoningEffort
                if effectiveEffort == .none && lowerBody.contains("none") {
                    return try await sendChatCompletion(
                        config: config,
                        url: url,
                        system: system,
                        user: user,
                        temperature: temperature,
                        maxTokens: maxTokens,
                        timeoutSeconds: timeoutSeconds,
                        overrideReasoningEffort: .low,
                        imageJPEGData: effectiveImage
                    )
                }
                Self.unsupportedReasoningModels.insert(modelKey)
                return try await sendChatCompletion(
                    config: config,
                    url: url,
                    system: system,
                    user: user,
                    temperature: temperature,
                    maxTokens: maxTokens,
                    timeoutSeconds: timeoutSeconds,
                    overrideReasoningEffort: .auto,
                    imageJPEGData: effectiveImage
                )
            }

            if (http.statusCode == 400 || http.statusCode == 415 || http.statusCode == 422), effectiveImage != nil {
                if looksLikeVisionError || !appliedReasoning {
                    Self.unsupportedVisionModels.insert(modelKey)
                }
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
            throw NSError(domain: "GoutouVault", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "接口返回 HTTP \(http.statusCode)\(bodyText.isEmpty ? "" : "：\(bodyText)")"
            ])
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any]
        else {
            throw NSError(domain: "GoutouVault", code: 5, userInfo: [NSLocalizedDescriptionKey: "模型返回了空内容"])
        }
        // 兼容纯 String 与 OpenAI/Anthropic 数组分块 [{"type":"text","text":"..."}]
        let rawContent: String = {
            if let s = message["content"] as? String {
                return s
            }
            if let parts = message["content"] as? [[String: Any]] {
                return parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            }
            return ""
        }()
        let restored = GoutouPrivacyVault.unmask(rawContent, session: piiSession)
        guard !restored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "GoutouVault", code: 5, userInfo: [NSLocalizedDescriptionKey: "模型返回了空内容"])
        }
        return restored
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
        let signalIntent: GTSignalKind?
        let isExplicitHold: Bool
        let subtextIntent: GTSubtextIntent?
        let constraints: [GTPlanConstraintSummary]
        let sharedMoments: [(summary: String, bothParticipated: Bool)]
    }

    private func parseSmartJSON(
        _ raw: String,
        personName: String = "对方",
        relationship: String = "",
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
        let signalIntent = GTSignalBuilder.parseModelSignalKind(
            dict["signal_intent"] ?? dict["turn_intent"] ?? dict["agent_signal_intent"]
        )
        let subtextIntent = GTSubtextIntent.parse(dict["subtext_intent"])
        var parsedConstraints: [GTPlanConstraintSummary] = []
        if let rawConstraints = dict["constraints"] as? [[String: Any]] {
            for item in rawConstraints {
                guard let dim = (item["dimension"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      let label = (item["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !dim.isEmpty, !label.isEmpty else { continue }
                let isHard: Bool = {
                    if let b = item["hard"] as? Bool { return b }
                    if let b = item["is_hard"] as? Bool { return b }
                    return true
                }()
                let rawTriggers = (item["trigger_terms"] as? [String])?
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let rawAvoids = (item["avoid_terms"] as? [String])?
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let ttlExp: Date? = {
                    if let d = item["ttl_days"] as? Int, d > 0 {
                        return Date().addingTimeInterval(TimeInterval(d) * 86400)
                    }
                    return nil
                }()
                parsedConstraints.append(GTPlanConstraintSummary(
                    dimension: dim,
                    label: String(label.prefix(16)),
                    isHard: isHard,
                    triggerTerms: (rawTriggers?.isEmpty == false) ? Array(rawTriggers!.prefix(4)) : nil,
                    avoidTerms: (rawAvoids?.isEmpty == false) ? Array(rawAvoids!.prefix(3)) : nil,
                    expiresAt: ttlExp
                ))
            }
        }
        var parsedSharedMoments: [(summary: String, bothParticipated: Bool)] = []
        if let rawMoments = dict["shared_moments"] as? [[String: Any]] {
            for item in rawMoments {
                guard let sum = (item["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !sum.isEmpty else { continue }
                let both = (item["both_participated"] as? Bool) ?? false
                parsedSharedMoments.append((summary: String(sum.prefix(24)), bothParticipated: both))
            }
        }
        let rawReplies = ((dict["replies"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let group = GoutouVoice.groupFor(relationship: relationship, romantic: GoutouSkillRouter.isRomanticRelationship(relationship))
        let human = GoutouLovePlaybookEngine.parseReplyOptions(from: dict, fallbackReplies: rawReplies).map {
            GoutouAgentReplyOption(tag: $0.tag, text: GoutouVoice.polish($0.text), expectedReaction: $0.expectedReaction)
        }
        let keep = Set(GoutouVoice.tidy(human.map(\.text), group: group))
        let replyOptions = human.filter { keep.contains($0.text) }
        let replies = replyOptions.isEmpty ? GoutouVoice.tidy(rawReplies, group: group) : replyOptions.map(\.text)
        let followUps = ((dict["follow_ups"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // v5.0.2/5.0.3：明确决定不建议回复（hold / REPLY_NONE / stop）属于合法结果，不再强制抛错恢复旧候选！
        let isExplicitHold = (optStr("decision")?.lowercased() == "hold") ||
            (optStr("action")?.lowercased() == "hold") ||
            (signalIntent == .stop)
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
            playbook: playbook,
            signalIntent: signalIntent,
            isExplicitHold: isExplicitHold,
            subtextIntent: subtextIntent,
            constraints: Array(parsedConstraints.prefix(6)),
            sharedMoments: Array(parsedSharedMoments.prefix(2))
        )
    }

    private func extractJSONObject(from raw: String) -> String {
        var text = raw
        // v5.0.9：剥离所有 <think>/<thinking>/<reasoning> 块并容错尾随逗号，兼容各类深度思考模型
        for tag in ["think", "thinking", "reasoning"] {
            text = text.replacingOccurrences(
                of: "<\(tag)>[\\s\\S]*?</\(tag)>",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        if let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") {
            text = String(text[first...last])
        } else {
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = text.replacingOccurrences(of: #",\s*([\}\]])"#, with: "$1", options: .regularExpression)
        return text
    }
}

// MARK: - v5.0.3 本地证据与同轮大模型受限枚举意图融合（绝不把模型原文带进信号！）

extension GTSignalBuilder {

    /// 严格解析大模型返回的受限枚举值；任何非枚举值或假冒任务完成状态（如 done/completed/booked）一律拒收返回 nil。
    static func parseModelSignalKind(_ raw: Any?) -> GTSignalKind? {
        guard let str = raw as? String else { return nil }
        let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = GTSignalKind(rawValue: cleaned) {
            return exact
        }
        switch cleaned.lowercased() {
        case "confirm": return .confirm
        case "reschedule": return .reschedule
        case "changeplace", "change_place": return .changePlace
        case "declineplan", "decline_plan": return .declinePlan
        case "stop": return .stop
        case "unclear": return .unclear
        case "none": return GTSignalKind.none
        default: return nil
        }
    }

    /// 计算本轮相对上轮新增的消息列表（按最长后缀=前缀重叠剥离已见消息）。
    static func newlyAppendedMessages(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage]
    ) -> [GoutouChatClipboardMessage] {
        guard !previous.isEmpty else { return current }
        guard !current.isEmpty else { return [] }
        let maxOverlap = min(previous.count, current.count)
        for k in stride(from: maxOverlap, through: 1, by: -1) {
            let prevSlice = previous.suffix(k)
            let currSlice = current.prefix(k)
            let matched = zip(prevSlice, currSlice).allSatisfy { lhs, rhs in
                lhs.role == rhs.role &&
                lhs.text.trimmingCharacters(in: .whitespacesAndNewlines) == rhs.text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if matched {
                return Array(current.dropFirst(k))
            }
        }
        return current
    }

    static func hasNewIncomingOtherMessage(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage],
        isRepeated: Bool
    ) -> Bool {
        guard !isRepeated, !current.isEmpty else { return false }
        let appended = newlyAppendedMessages(previous: previous, current: current)
        return appended.contains(where: { $0.role == .other })
    }

    /// 融合本地 `GTSignalBuilder.make` 结果与同轮大模型受限枚举 `modelKind`：
    /// 1. 严禁把任何模型原文带进信号（`token` 恒为 16 位小写十六进制确定性标识）；
    /// 2. 模型仅能填补本地语义为 `.unclear` / `.none` 的空白；
    /// 3. 绝不允许放松停止联系(`.stop`)、取消本次(`.declinePlan`)、改期(`.reschedule`)、换地点(`.changePlace`)、身份/说话人不可靠或同屏重复限制；
    /// 4. 对话输入稀疏/含糊/引用他人话语时保持不确定，绝不产生虚假肯定或假冒任务完成！
    static func makeFused(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage],
        reliable: Bool,
        speakerReliableForStop: Bool? = nil,
        repeatedOverride: Bool = false,
        score: Int?,
        modelKind: GTSignalKind?
    ) -> GTAgentSignal {
        let clampedScore: Int? = (reliable && !repeatedOverride)
            ? score.flatMap { (0...100).contains($0) ? $0 : nil }
            : nil
        let local = GTSignalBuilder.make(
            previous: previous,
            current: current,
            reliable: reliable,
            score: clampedScore
        )
        let token = GoutouSmartBridge.isValidAgentSignalToken(local.token)
            ? local.token
            : fallbackHexToken(for: current, kind: local.kind, previous: local.previous, reliable: reliable, repeated: repeatedOverride)
        let isRepeated = local.repeated || repeatedOverride
        let isReliable = local.reliable && reliable
        let canVerifyStopSpeaker = speakerReliableForStop ?? isReliable

        let appended = newlyAppendedMessages(previous: previous, current: current)
        let hasNewIncoming = hasNewIncomingOtherMessage(previous: previous, current: current, isRepeated: isRepeated)
        let incomingSource = previous.isEmpty ? current : appended
        let latestOther = (incomingSource.last(where: { $0.role == .other }) ?? current.last(where: { $0.role == .other }))?
            .text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let priorMe = current.last(where: { $0.role == .me })?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let localEval = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMe,
            incomingMessage: latestOther,
            reliableSpeaker: canVerifyStopSpeaker
        )
        let quotedThirdParty = isQuotedThirdPartySpeech(latestOther)

        // 最高优先级 1：明确停止联系（只要说话人可靠且非引用转述，即使身份临时也必须传递可靠 .stop 立即清场！）
        if !quotedThirdParty && canVerifyStopSpeaker &&
            (local.kind == .stop || (localEval.act == .stop && localEval.scope == .contact)) {
            let stopToken = (local.kind == .stop && local.reliable == canVerifyStopSpeaker && local.repeated == isRepeated)
                ? token
                : fallbackHexToken(for: current, kind: .stop, previous: local.previous, reliable: canVerifyStopSpeaker, repeated: isRepeated)
            return GTAgentSignal(
                kind: .stop,
                token: stopToken,
                previous: local.previous,
                reliable: canVerifyStopSpeaker,
                repeated: isRepeated,
                score: (isReliable && !isRepeated) ? clampedScore : nil
            )
        }

        // 最高优先级 2：身份歧义或说话人不可靠 → 绝不采信模型，绝不产生肯定信号，分数留空！
        if !isReliable {
            let safeUnreliableKind: GTSignalKind = (local.kind == .none) ? .none : .unclear
            return GTAgentSignal(
                kind: safeUnreliableKind,
                token: token,
                previous: local.previous,
                reliable: false,
                repeated: isRepeated,
                score: nil
            )
        }

        // 最高优先级 3：相同指纹重复图 → 绝不触发新任务、绝不加分、绝不由模型升级状态！
        if isRepeated {
            let keptKind: GTSignalKind = (local.kind == .stop) ? .stop : local.kind
            return GTAgentSignal(
                kind: keptKind,
                token: token,
                previous: local.previous,
                reliable: true,
                repeated: true,
                score: nil
            )
        }

        // 最高优先级 4：本轮并无对方新消息（例如仅补发了我方气泡）→ 不触发新肯定/改期/取消，分数留空！
        if !hasNewIncoming {
            let safeIdleKind: GTSignalKind = (local.kind == .confirm) ? .none : local.kind
            return GTAgentSignal(
                kind: safeIdleKind,
                token: token,
                previous: local.previous,
                reliable: true,
                repeated: false,
                score: nil
            )
        }

        // 明确本地语义护栏（区分 取消本次 / 改期 / 换地点 / 应约确认）
        let localKind: GTSignalKind = {
            if local.kind != .unclear && local.kind != .none {
                return local.kind
            }
            if localEval.act == .decline && localEval.scope == .place { return .changePlace }
            if localEval.act == .reschedule { return .reschedule }
            if !quotedThirdParty && isExplicitDeclinePlan(latestOther, localEval: localEval) { return .declinePlan }
            if localEval.act == .confirm && localEval.scope == .plan { return .confirm }
            if localEval.freezePlan { return .unclear }
            return local.kind
        }()

        let fusedKind: GTSignalKind = {
            switch localKind {
            case .stop:
                return .stop

            case .declinePlan:
                // 本地已确认取消本次约定：只允许升级为更严格的 .stop（非引用），绝不放松！
                if modelKind == .stop && !quotedThirdParty { return .stop }
                return .declinePlan

            case .reschedule:
                // 本地已确认改期：只允许升级为更严格的 .stop / .declinePlan，绝不放松为 .confirm！
                if modelKind == .stop && !quotedThirdParty { return .stop }
                if modelKind == .declinePlan { return .declinePlan }
                return .reschedule

            case .changePlace:
                // 本地已确认换地点（保留原时间）：只允许升级为更严格的 .stop / .declinePlan，绝不放松为 .confirm！
                if modelKind == .stop && !quotedThirdParty { return .stop }
                if modelKind == .declinePlan { return .declinePlan }
                return .changePlace

            case .confirm:
                // 本地已确认应约：模型若发现反讽/附加否定/边界可向更保守方向收紧，绝不伪造完成
                if let m = modelKind {
                    switch m {
                    case .stop where !quotedThirdParty: return .stop
                    case .declinePlan, .reschedule, .changePlace, .unclear: return m
                    default: break
                    }
                }
                return .confirm

            case .unclear, .none:
                // 仅当本地语义不确定/空白时，允许同轮模型受限枚举补位（仍受稀疏/模糊/引用守卫约束！）
                guard let m = modelKind else {
                    return localEval.freezePlan ? .unclear : localKind
                }
                switch m {
                case .stop:
                    return quotedThirdParty ? (localEval.freezePlan ? .unclear : localKind) : .stop
                case .declinePlan, .reschedule, .changePlace:
                    // 模糊“那就算了”保持 freeze/unclear，不盲猜地点或整约取消（G01-06）
                    return localEval.freezePlan ? .unclear : m
                case .confirm:
                    if localEval.freezePlan || quotedThirdParty || isSparseOrUncertainIncoming(latestOther, current: current) {
                        return .unclear
                    }
                    return .confirm
                case .unclear:
                    return .unclear
                case .none:
                    return (localEval.freezePlan || localKind == .unclear) ? .unclear : .none
                }
            }
        }()

        let finalToken = (fusedKind == local.kind)
            ? token
            : fallbackHexToken(
                for: appended.isEmpty ? current : appended,
                kind: fusedKind,
                previous: local.previous,
                reliable: true,
                repeated: false
            )

        return GTAgentSignal(
            kind: fusedKind,
            token: finalToken,
            previous: local.previous,
            reliable: true,
            repeated: false,
            score: clampedScore
        )
    }

    private static func isQuotedThirdPartySpeech(_ text: String) -> Bool {
        let reportMarkers = ["对别人说", "对别人", "听说", "她说", "他说", "别人说", "转述", "截图里说"]
        let quoteChars = ["“", "\"", "「", "『"]
        let hasReport = reportMarkers.contains(where: { text.contains($0) })
        let hasQuote = quoteChars.contains(where: { text.contains($0) })
        return hasReport && (hasQuote || text.contains("别联系") || text.contains("别找我"))
    }

    private static func isExplicitDeclinePlan(_ text: String, localEval: GoutouSemanticEvaluation) -> Bool {
        guard localEval.act != .stop,
              localEval.act != .reschedule,
              !(localEval.act == .decline && localEval.scope == .place),
              !localEval.freezePlan else { return false }
        let cancelPlanPhrases = [
            "这次不去", "这次先不去", "这次不约", "这次先不约", "这次取消", "取消这次",
            "今天不去", "今晚不去", "明天不去", "周六不去", "周日不去", "周五不去",
            "这周不约", "周末不约", "这顿先取消", "先取消吧", "这回先不去", "先不去了",
            "不约了", "去不了了"
        ]
        // 若句子同时提出了具体新改期时间（如“改到周日/下周”），归入改期而非取消本次
        let rescheduleCues = ["周日下午", "周日上午", "周日", "下周", "改到", "换一天", "改天再补", "补上"]
        if rescheduleCues.contains(where: { text.contains($0) }) { return false }
        return cancelPlanPhrases.contains(where: { text.contains($0) })
    }

    private static func isSparseOrUncertainIncoming(
        _ latestOther: String,
        current: [GoutouChatClipboardMessage]
    ) -> Bool {
        let stripped = latestOther.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        guard !stripped.isEmpty else { return true }
        let sparseAmbiguous: Set<String> = [
            "嗯", "嗯嗯", "哦", "哦哦", "噢", "啊", "哈哈", "哈哈哈", "呵呵", "额", "呃",
            "再看", "再说", "看情况", "不好说", "待定", "先看看", "再想想", "我想想",
            "看吧", "也许吧", "可能吧", "不一定", "到时候看", "到时候再说", "到时看", "那就算了", "算了吧", "先算了", "那算了"
        ]
        if sparseAmbiguous.contains(stripped) { return true }
        let hesitationPhrases = [
            "再看吧", "再说吧", "看情况", "待定", "再想想", "不一定", "不好说",
            "到时候再说", "到时候看", "还不确定", "说不准", "先不急", "考虑一下"
        ]
        if hesitationPhrases.contains(where: { latestOther.contains($0) }) { return true }
        // 纯单字或纯反问句（无明确应约前文）→ 稀疏不确定，绝不硬判 confirm
        if stripped.count <= 1 { return true }
        if latestOther.hasSuffix("?") || latestOther.hasSuffix("？") { return true }
        if current.count == 1 && stripped.count <= 3 { return true }
        return false
    }

    private static func fallbackHexToken(
        for messages: [GoutouChatClipboardMessage],
        kind: GTSignalKind,
        previous: GTSignalKind?,
        reliable: Bool,
        repeated: Bool
    ) -> String {
        var canonical = "gt503f|k=\(kind.rawValue)|p=\(previous?.rawValue ?? "-")|r=\(reliable ? 1 : 0)|d=\(repeated ? 1 : 0)|n=\(messages.count)"
        for msg in messages.suffix(24) {
            let role = msg.role.rawValue
            let text = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            canonical += "|\(role.utf8.count):\(role):\(text.utf8.count):\(text)"
        }
        var hash: UInt64 = 14695981039346656037
        for byte in canonical.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        var z = hash &+ 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z = z ^ (z >> 31)
        return String(format: "%016llx", z)
    }
}
