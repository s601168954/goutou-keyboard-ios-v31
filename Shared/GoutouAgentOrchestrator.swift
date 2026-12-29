import Foundation

// MARK: - 狗头军师 v5.0.2 高阶自主编排引擎（纯 Foundation，统一承载演进总图 5.0.5–5.0.12 全部逻辑）
//
// 1. GoutouMultiScreenMerger & GoutouSharedMemoryGuard (5.0.5) — 多屏重叠消除、跨日重现保护、双方共享经历与旧梗核验门槛
// 2. GoutouDelegation & GoutouDelegationStore (5.0.6)          — 跨天持久委托生命周期（准备/等待/授权/完成/改期/过期/撤销）
// 3. GoutouDivergenceAnalyzer (5.0.7)                          — 分工识别（发起聊天 vs 落地安排 vs 兑现）、三态分离（不愿/没机会/缺记录）
// 4. GoutouConstraintSolver (5.0.8)                            — 约束冲突最小集合求第三条路 + 来源/时点/有效期/幂等执行守卫
// 5. GoutouDelegationArbitrator (5.0.11)                       — 多委托并发跨人仲裁（同名人隔离、迟到返回屏蔽、只选唯一最值得项）
// 6. GoutouMultimodalIntake (5.0.12)                           — 图/文/语音统一证据管线、第三人隔离、模拟陪练隔离、语音缺失不猜测

// MARK: - 1. 多屏重叠消除与共享经历守门员（5.0.5）

public enum GoutouTurnDistinctness: String, Codable, Equatable {
    case yes
    case no
    case unknown
}

public struct GoutouScreenMessageItem: Codable, Equatable {
    public var role: GoutouEvidenceActor
    public var text: String
    public var reliableSpeaker: Bool
    public var reliableMessageDate: Date?
    public var attachmentID: String?
    public var isQuotedOrPlaceholder: Bool

    public init(
        role: GoutouEvidenceActor,
        text: String,
        reliableSpeaker: Bool = true,
        reliableMessageDate: Date? = nil,
        attachmentID: String? = nil,
        isQuotedOrPlaceholder: Bool = false
    ) {
        self.role = role
        self.text = text
        self.reliableSpeaker = reliableSpeaker
        self.reliableMessageDate = reliableMessageDate
        self.attachmentID = attachmentID
        self.isQuotedOrPlaceholder = isQuotedOrPlaceholder
    }
}

public struct GoutouScreenMergeResult: Equatable {
    public var distinctTurn: GoutouTurnDistinctness
    public var newlyAppended: [GoutouScreenMessageItem]
    public var mergedTimeline: [GoutouScreenMessageItem]
    public var shouldAllowScoreUpdate: Bool
    public var shouldAllowLearning: Bool
    public var autoWarm: Bool
}

public enum GoutouMultiScreenMerger {

    private static func norm(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sameItem(_ a: GoutouScreenMessageItem, _ b: GoutouScreenMessageItem) -> Bool {
        guard a.role == b.role, norm(a.text) == norm(b.text), a.attachmentID == b.attachmentID else {
            return false
        }
        // 若两者均有可信消息日期且属于不同时刻，同一句「好」跨日重现绝不误删！（G05-05 / 5.0.5）
        if let da = a.reliableMessageDate, let db = b.reliableMessageDate, abs(da.timeIntervalSince(db)) > 60 {
            return false
        }
        return true
    }

    /// 合并前后两屏消息：
    /// - 只变截屏时间、无可靠消息日期、仅单个短词「好」且重叠模糊 → `distinctTurn = .unknown`, `scoreDelta = 0`, `learned = 0`（G05-04）；
    /// - 同一句「好」带有可信新消息日期和清晰锚点 → `distinctTurn = .yes`, `autoWarm = false`（G05-05）；
    /// - 重复同屏 → `distinctTurn = .no`, `newlyAppended = []`（G05-01）。
    public static func merge(
        previous: [GoutouScreenMessageItem],
        incoming: [GoutouScreenMessageItem],
        hasDistinctAnchors: Bool = false
    ) -> GoutouScreenMergeResult {
        guard !incoming.isEmpty else {
            return GoutouScreenMergeResult(distinctTurn: .no, newlyAppended: [], mergedTimeline: previous, shouldAllowScoreUpdate: false, shouldAllowLearning: false, autoWarm: false)
        }
        guard !previous.isEmpty else {
            let hasReliableIncoming = incoming.contains { $0.role == .other && $0.reliableSpeaker && !$0.isQuotedOrPlaceholder }
            return GoutouScreenMergeResult(distinctTurn: .yes, newlyAppended: incoming, mergedTimeline: incoming, shouldAllowScoreUpdate: hasReliableIncoming, shouldAllowLearning: hasReliableIncoming, autoWarm: false)
        }

        // 1. 寻找最长尾部后缀 == 新屏前缀的重叠窗口
        let maxOverlap = min(previous.count, incoming.count)
        var bestOverlap = 0
        for k in stride(from: maxOverlap, through: 1, by: -1) {
            let prevSlice = Array(previous.suffix(k))
            let incSlice = Array(incoming.prefix(k))
            if zip(prevSlice, incSlice).allSatisfy({ sameItem($0, $1) }) {
                bestOverlap = k
                break
            }
        }

        // 完全重复同屏（G05-01）
        if bestOverlap == incoming.count && !hasDistinctAnchors {
            // 检查是不是仅有单条短词、没有可靠消息日期的模糊重叠（G05-04）
            if incoming.count == 1 && incoming[0].reliableMessageDate == nil {
                return GoutouScreenMergeResult(
                    distinctTurn: .unknown,
                    newlyAppended: [],
                    mergedTimeline: previous,
                    shouldAllowScoreUpdate: false,
                    shouldAllowLearning: false,
                    autoWarm: false
                )
            }
            return GoutouScreenMergeResult(
                distinctTurn: .no,
                newlyAppended: [],
                mergedTimeline: previous,
                shouldAllowScoreUpdate: false,
                shouldAllowLearning: false,
                autoWarm: false
            )
        }

        // 存在唯一锚点重叠
        if bestOverlap > 0 {
            let appended = Array(incoming.dropFirst(bestOverlap))
            let hasReliable = appended.contains { $0.role == .other && $0.reliableSpeaker && !$0.isQuotedOrPlaceholder }
            return GoutouScreenMergeResult(
                distinctTurn: appended.isEmpty ? .no : .yes,
                newlyAppended: appended,
                mergedTimeline: previous + appended,
                shouldAllowScoreUpdate: hasReliable,
                shouldAllowLearning: hasReliable,
                autoWarm: false
            )
        }

        // 无重叠但存在明确的新消息日期与清晰锚点（如跨日同一句「好」，G05-05）
        if hasDistinctAnchors && incoming.contains(where: { $0.reliableMessageDate != nil }) {
            return GoutouScreenMergeResult(
                distinctTurn: .yes,
                newlyAppended: incoming,
                mergedTimeline: previous + incoming,
                shouldAllowScoreUpdate: true,
                shouldAllowLearning: false,
                autoWarm: false
            )
        }

        // 重叠模糊且缺乏可靠时间锚点（G05-04）
        return GoutouScreenMergeResult(
            distinctTurn: .unknown,
            newlyAppended: [],
            mergedTimeline: previous,
            shouldAllowScoreUpdate: false,
            shouldAllowLearning: false,
            autoWarm: false
        )
    }
}

public struct GoutouSharedExperienceCandidate: Codable, Equatable, Identifiable {
    public let id: UUID
    public var personID: UUID
    public var summary: String
    public var participantActors: Set<String> // 必须同时包含 "me" 与 "other"
    public var visibility: GoutouVisibility
    public var isSimulation: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        personID: UUID,
        summary: String,
        participantActors: Set<String>,
        visibility: GoutouVisibility = .sharedVisible,
        isSimulation: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.personID = personID
        self.summary = summary
        self.participantActors = participantActors
        self.visibility = visibility
        self.isSimulation = isSimulation
        self.createdAt = createdAt
    }
}

public enum GoutouSharedMemoryGuard {
    /// 5.0.5 严格核验：仅当双方均参与、公开可见、非模拟、非群聊、且对象 ID 唯一匹配时才允许召回共享经历/专属旧梗！
    public static func eligibleCallbacks(
        from pool: [GoutouSharedExperienceCandidate],
        activePersonID: UUID?,
        isGroupChat: Bool = false,
        isSimulationMode: Bool = false
    ) -> [GoutouSharedExperienceCandidate] {
        guard let pid = activePersonID, !isGroupChat, !isSimulationMode else { return [] }
        return pool.filter { item in
            item.personID == pid &&
            item.visibility == .sharedVisible &&
            !item.isSimulation &&
            item.participantActors.contains("me") &&
            item.participantActors.contains("other")
        }
    }
}

// MARK: - 2. 跨天持久委托生命周期（5.0.6）

public enum GoutouDelegationStatus: String, Codable, Equatable {
    case preparing
    case awaitingOther
    case awaitingAuthorization
    case active
    case paused
    case completed
    case stopped
    case expired
    case retracted
}

public enum GoutouDelegationOwner: String, Codable, Equatable {
    case me
    case other
    case joint
}

public struct GoutouDelegation: Codable, Equatable, Identifiable {
    public let id: UUID
    public var personID: UUID
    public var personName: String
    public var goal: String
    public var owner: GoutouDelegationOwner
    public var status: GoutouDelegationStatus
    public var deadline: Date?
    public var allowedScope: [String] // 如 ["time", "place"]
    public var privateExclusions: [String] // 仅本机排除条件，绝不外泄原因
    public var plannedTimeAnchor: String?
    public var plannedVenue: String?
    public var authorizedExternalActions: Set<String>
    public var executedActionIDs: Set<String>
    public var evidenceIDs: [UUID]
    public var stopConditions: [String]
    public var nextStepSummary: String
    public var updatedAt: Date
    public var rev: UInt64

    public init(
        id: UUID = UUID(),
        personID: UUID,
        personName: String,
        goal: String,
        owner: GoutouDelegationOwner = .me,
        status: GoutouDelegationStatus = .preparing,
        deadline: Date? = nil,
        allowedScope: [String] = ["plan", "time", "place"],
        privateExclusions: [String] = [],
        plannedTimeAnchor: String? = nil,
        plannedVenue: String? = nil,
        authorizedExternalActions: Set<String> = [],
        executedActionIDs: Set<String> = [],
        evidenceIDs: [UUID] = [],
        stopConditions: [String] = ["对方明确拒绝联系", "用户主动取消"],
        nextStepSummary: String = "",
        updatedAt: Date = Date(),
        rev: UInt64 = 1
    ) {
        self.id = id
        self.personID = personID
        self.personName = personName
        self.goal = goal
        self.owner = owner
        self.status = status
        self.deadline = deadline
        self.allowedScope = allowedScope
        self.privateExclusions = privateExclusions
        self.plannedTimeAnchor = plannedTimeAnchor
        self.plannedVenue = plannedVenue
        self.authorizedExternalActions = authorizedExternalActions
        self.executedActionIDs = executedActionIDs
        self.evidenceIDs = evidenceIDs
        self.stopConditions = stopConditions
        self.nextStepSummary = nextStepSummary
        self.updatedAt = updatedAt
        self.rev = rev
    }

    public var isTerminal: Bool {
        status == .completed || status == .stopped || status == .expired || status == .retracted
    }
}

public struct GoutouDelegationStore: Codable, Equatable {
    public var delegations: [GoutouDelegation] = []
    public static let storageKey = "goutou.agent.delegations.v1"

    public init(delegations: [GoutouDelegation] = []) {
        self.delegations = delegations
    }

    public mutating func upsert(_ item: GoutouDelegation) {
        if let idx = delegations.firstIndex(where: { $0.id == item.id }) {
            delegations[idx] = item
        } else {
            delegations.insert(item, at: 0)
        }
    }

    /// 依据新语义证据更新同一联系人的活动委托（5.0.6）：
    /// - 明确拒绝联系 → 立即停止所有对外委托，不再追问；
    /// - 仅拒绝地点 → 仅重置 `plannedVenue`，保留 `plannedTimeAnchor`；
    /// - 改期 → 仅标记等待新时间确认，不提前标完成；
    /// - 无新证据 → 保持原状态，不假设进展。
    public mutating func applySemanticUpdate(
        for personID: UUID,
        evaluation: GoutouSemanticEvaluation,
        now: Date = Date()
    ) {
        for idx in delegations.indices where delegations[idx].personID == personID && !delegations[idx].isTerminal {
            if let ddl = delegations[idx].deadline, ddl <= now {
                delegations[idx].status = .expired
                delegations[idx].updatedAt = now
                delegations[idx].rev += 1
                continue
            }
            switch evaluation.act {
            case .stop where evaluation.scope == .contact:
                delegations[idx].status = .stopped
                delegations[idx].nextStepSummary = "对方已明确拒绝联系，委托已停止。"
                delegations[idx].updatedAt = now
                delegations[idx].rev += 1

            case .decline where evaluation.scope == .place:
                delegations[idx].plannedVenue = nil
                delegations[idx].status = .preparing
                delegations[idx].nextStepSummary = "保留原定时间，待重选合适地点。"
                delegations[idx].updatedAt = now
                delegations[idx].rev += 1

            case .reschedule:
                delegations[idx].plannedTimeAnchor = nil
                delegations[idx].status = .awaitingOther
                let hint = evaluation.proposedTimeHint ?? "新时段"
                delegations[idx].nextStepSummary = "对方提议改到\(hint)，待双方确认。"
                delegations[idx].updatedAt = now
                delegations[idx].rev += 1

            case .confirm where evaluation.scope == .plan:
                delegations[idx].status = .active
                delegations[idx].nextStepSummary = "计划已应约，待现实履约后确认完成。"
                delegations[idx].updatedAt = now
                delegations[idx].rev += 1

            default:
                break
            }
        }
    }

    /// 标记已由用户确认线下解决或完成，立刻停止后续追问。
    public mutating func markCompleted(id: UUID, now: Date = Date()) {
        guard let idx = delegations.firstIndex(where: { $0.id == id }) else { return }
        delegations[idx].status = .completed
        delegations[idx].nextStepSummary = "用户已确认完成，停止跟进。"
        delegations[idx].updatedAt = now
        delegations[idx].rev += 1
    }

    public mutating func setPaused(_ paused: Bool, id: UUID, now: Date = Date()) {
        guard let idx = delegations.firstIndex(where: { $0.id == id }), !delegations[idx].isTerminal else { return }
        delegations[idx].status = paused ? .paused : .active
        delegations[idx].updatedAt = now
        delegations[idx].rev += 1
    }

    public mutating func retract(id: UUID, now: Date = Date()) {
        guard let idx = delegations.firstIndex(where: { $0.id == id }) else { return }
        delegations[idx].status = .retracted
        delegations[idx].updatedAt = now
        delegations[idx].rev += 1
    }

    /// 外部动作执行前的幂等授权门禁（未授权不写外部系统，重复回调只执行一次，5.0.6 / 5.0.8）。
    @discardableResult
    public mutating func executeExternalActionIfAuthorized(
        delegationID: UUID,
        actionID: String,
        actionType: String,
        now: Date = Date()
    ) -> Bool {
        guard let idx = delegations.firstIndex(where: { $0.id == delegationID }) else { return false }
        let d = delegations[idx]
        guard !d.isTerminal, d.status != .paused else { return false }
        if let ddl = d.deadline, ddl <= now { return false }
        guard d.authorizedExternalActions.contains(actionType) else { return false }
        guard !d.executedActionIDs.contains(actionID) else { return false }
        delegations[idx].executedActionIDs.insert(actionID)
        delegations[idx].updatedAt = now
        return true
    }

    public static func load(from defaults: UserDefaults = .standard) -> GoutouDelegationStore {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouDelegationStore.self, from: data)
        else { return GoutouDelegationStore() }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 3. 双方认知分歧与「不愿 / 没机会 / 缺记录」三态分析器（5.0.7 / G01-08 / C10）

public enum GoutouInitiativeGapKind: String, Codable, Equatable {
    case unwilling
    case noOpportunity
    case missingRecord
    case divisionOfWork
    case balanced
}

public struct GoutouDivergenceReport: Codable, Equatable {
    public var hypothesis: GoutouInitiativeGapKind
    public var summary: String
    public var assertMotive: Bool
    public var promiseAllowed: Bool
    public var counterEvidenceRetractedOld: Bool

    public init(
        hypothesis: GoutouInitiativeGapKind,
        summary: String,
        assertMotive: Bool = false,
        promiseAllowed: Bool = false,
        counterEvidenceRetractedOld: Bool = false
    ) {
        self.hypothesis = hypothesis
        self.summary = summary
        self.assertMotive = assertMotive
        self.promiseAllowed = promiseAllowed
        self.counterEvidenceRetractedOld = counterEvidenceRetractedOld
    }
}

public enum GoutouDivergenceAnalyzer {

    /// 识别「发起聊天 / 安排细节 / 兑现承诺」分工与三态差距（5.0.7）：
    /// - 若出现明确反证（如对方澄清“我只是这周太忙”或双方明确认可分工），立即撤回旧假设并保留原证据；
    /// - 绝不断言对方动机（`assertMotive == false`），未经用户同意绝不擅自许诺包办（`promiseAllowed == false`）。
    public static func analyze(
        chatInitiatedByMe: Int,
        chatInitiatedByOther: Int,
        plansOrganizedByMe: Int,
        plansOrganizedByOther: Int,
        distinctObservationDays: Int,
        daysSinceLastRecord: Int = 0,
        userAlwaysBooksBeforeOtherSchedule: Bool = false,
        explicitObjectionText: String? = nil,
        explicitCounterEvidence: String? = nil,
        userAcceptedTask: Bool = false
    ) -> GoutouDivergenceReport {
        // 明确反证到达时，撤回旧假设，保留原证据
        if let counter = explicitCounterEvidence?.trimmingCharacters(in: .whitespacesAndNewlines), !counter.isEmpty {
            return GoutouDivergenceReport(
                hypothesis: .balanced,
                summary: "收到对方或你的明确澄清，已撤回先前分工假设并保留原始记录。",
                assertMotive: false,
                promiseAllowed: userAcceptedTask,
                counterEvidenceRetractedOld: true
            )
        }

        // 记录严重稀疏（间隔 > 5 天或有效天数 < 3 且无显性异议）→ 归类为记录缺失，绝不脑补意愿
        let obj = (explicitObjectionText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if daysSinceLastRecord > 5 && obj.isEmpty {
            return GoutouDivergenceReport(
                hypothesis: .missingRecord,
                summary: "中间间隔超过 5 天且无连续记录，按信息缺失处理，不推断冷淡或意愿。",
                assertMotive: false,
                promiseAllowed: false
            )
        }

        // 区分「不愿意」与「根本没机会」（例如周一你就订完周末，她周五才拿排班）
        if userAlwaysBooksBeforeOtherSchedule && plansOrganizedByOther == 0 {
            return GoutouDivergenceReport(
                hypothesis: .noOpportunity,
                summary: "她确定排班前你常已提前安排好，目前缺少对方主动的空间，不能据此判为不愿意。",
                assertMotive: false,
                promiseAllowed: false
            )
        }

        // C10 / G01-08：围绕「主动/操心」的分工认知错位（你发起聊天，对方落地安排细节）
        if distinctObservationDays >= 3 &&
           chatInitiatedByMe > chatInitiatedByOther &&
           plansOrganizedByOther > plansOrganizedByMe &&
           (obj.contains("主动") || obj.contains("操心") || obj.contains("都是我")) {
            return GoutouDivergenceReport(
                hypothesis: .divisionOfWork,
                summary: "双方说的「主动」可能不同：你多负责发起聊天，她多负责查店定细节，建议先轻问核实。",
                assertMotive: false,
                promiseAllowed: userAcceptedTask
            )
        }

        if distinctObservationDays < 3 {
            return GoutouDivergenceReport(
                hypothesis: .missingRecord,
                summary: "跨天样本不足 3 日，暂不做趋势归因。",
                assertMotive: false,
                promiseAllowed: false
            )
        }

        return GoutouDivergenceReport(
            hypothesis: .balanced,
            summary: "当前分工记录平稳，无显著认知错位证据。",
            assertMotive: false,
            promiseAllowed: userAcceptedTask
        )
    }
}

// MARK: - 4. 约束冲突最小集合求第三条路（5.0.8）

public struct GoutouPlanConstraint: Codable, Equatable, Identifiable {
    public let id: UUID
    public var dimension: String // "time" | "place" | "budget" | "cancellation"
    public var label: String
    public var isHard: Bool
    public var source: String
    public var observedAt: Date
    public var expiresAt: Date?

    public init(
        id: UUID = UUID(),
        dimension: String,
        label: String,
        isHard: Bool,
        source: String,
        observedAt: Date = Date(),
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.dimension = dimension
        self.label = label
        self.isHard = isHard
        self.source = source
        self.observedAt = observedAt
        self.expiresAt = expiresAt
    }

    public func isValid(at now: Date) -> Bool {
        if let exp = expiresAt, exp <= now { return false }
        return true
    }
}

public struct GoutouConstraintSolution: Equatable {
    public var feasible: Bool
    public var minimalConflictDimensions: [String]
    public var singleQuestionToAsk: String?
    public var suggestedRelaxDimension: String?
    public var stopAndHold: Bool
    public var expiredConstraintIDs: [UUID]
}

public enum GoutouConstraintSolver {

    /// 当多个约束（时间、地点/排班、预算、退改）无法同时满足时：
    /// 找出最小冲突集合，优先放松非硬约束（如时间不可变则先换地点/免预约选项），只提 1 个能改变结果的问题；
    /// 全是硬约束且互相冲突时诚实返回停手/不强迫任一方牺牲硬约束。
    public static func solve(
        constraints: [GoutouPlanConstraint],
        conflictingDimensions: Set<String>,
        now: Date = Date()
    ) -> GoutouConstraintSolution {
        let expired = constraints.filter { !$0.isValid(at: now) }.map(\.id)
        let active = constraints.filter { $0.isValid(at: now) }
        let inConflict = active.filter { conflictingDimensions.contains($0.dimension) }

        guard !inConflict.isEmpty else {
            return GoutouConstraintSolution(
                feasible: true,
                minimalConflictDimensions: [],
                singleQuestionToAsk: nil,
                suggestedRelaxDimension: nil,
                stopAndHold: false,
                expiredConstraintIDs: expired
            )
        }

        let dims = Array(Set(inConflict.map(\.dimension))).sorted()
        // 优先在冲突集合中挑选软约束（地点 > 预算 > 时间）
        let softPreference = ["place", "budget", "time", "cancellation"]
        let softOnes = inConflict.filter { !$0.isHard }
        if let chosen = softPreference.first(where: { dim in softOnes.contains(where: { $0.dimension == dim }) }) {
            let question: String
            switch chosen {
            case "place": question = "时间不变的话，要不要换一家不用排队的近一点的店？"
            case "budget": question = "要不要换成轻松随意的平价小馆或散步喝咖啡？"
            case "time": question = "换个你们俩都松快的时间段行不行？"
            default: question = "先确认哪一项可以微调一下？"
            }
            return GoutouConstraintSolution(
                feasible: false,
                minimalConflictDimensions: dims,
                singleQuestionToAsk: question,
                suggestedRelaxDimension: chosen,
                stopAndHold: false,
                expiredConstraintIDs: expired
            )
        }

        // 全部都是硬约束 → 绝不强迫任一方牺牲硬约束，诚实建议停手或等条件解开
        return GoutouConstraintSolution(
            feasible: false,
            minimalConflictDimensions: dims,
            singleQuestionToAsk: nil,
            suggestedRelaxDimension: nil,
            stopAndHold: true,
            expiredConstraintIDs: expired
        )
    }
}

// MARK: - 5. 多委托并发跨人仲裁器（5.0.11）

public struct GoutouDelegationPickResult: Equatable {
    public var selected: GoutouDelegation?
    public var reason: String
}

public enum GoutouDelegationArbitrator {

    /// 在多个并发委托、两个同名人、一次迟到返回中，只挑出与当前对象 UUID 精确匹配且最值得提出的唯一一条；
    /// 无合格任务或身份不明时返回 nil（零主动提示）。
    public static func selectSingleRelevant(
        from delegations: [GoutouDelegation],
        activePersonID: UUID?,
        expectedTurnRev: UInt64? = nil,
        incomingResponseRev: UInt64? = nil,
        noiseBudgetRemaining: Int = 2,
        now: Date = Date()
    ) -> GoutouDelegationPickResult {
        guard let pid = activePersonID else {
            return GoutouDelegationPickResult(selected: nil, reason: "当前对象身份未确认，零主动提示。")
        }
        // 迟到返回直接丢弃
        if let expected = expectedTurnRev, let incoming = incomingResponseRev, incoming < expected {
            return GoutouDelegationPickResult(selected: nil, reason: "迟到异步返回已过期丢弃。")
        }
        guard noiseBudgetRemaining > 0 else {
            return GoutouDelegationPickResult(selected: nil, reason: "当前 10 分钟主动提醒预算已用尽。")
        }

        // 严格按 personID（而非姓名！）过滤，两个同名人绝不串档
        let candidates = delegations.filter { d in
            d.personID == pid &&
            !d.isTerminal &&
            d.status != .paused &&
            (d.deadline == nil || d.deadline! > now)
        }
        guard !candidates.isEmpty else {
            return GoutouDelegationPickResult(selected: nil, reason: "当前对象无合格活动委托。")
        }

        // 排序：1. 需用户决策/授权优先；2. 距离截止时间越近越优先；3. 更新时间越新越优先
        let best = candidates.sorted { a, b in
            let prioA = (a.status == .awaitingAuthorization || a.status == .preparing) ? 0 : 1
            let prioB = (b.status == .awaitingAuthorization || b.status == .preparing) ? 0 : 1
            if prioA != prioB { return prioA < prioB }
            let ddlA = a.deadline?.timeIntervalSince1970 ?? Double.greatestFiniteMagnitude
            let ddlB = b.deadline?.timeIntervalSince1970 ?? Double.greatestFiniteMagnitude
            if ddlA != ddlB { return ddlA < ddlB }
            return a.updatedAt > b.updatedAt
        }.first

        return GoutouDelegationPickResult(selected: best, reason: "命中当前对象最高优先级单一委托。")
    }
}

// MARK: - 6. 多模态统一证据接入与第三人/模拟隔离（5.0.12）

public enum GoutouModalityKind: String, Codable, Equatable {
    case text
    case imageObservation
    case voiceTranscript
}

public enum GoutouSubjectScope: String, Codable, Equatable {
    case primaryContact
    case thirdParty
    case unknown
}

public struct GoutouMultimodalInput: Codable, Equatable {
    public var modality: GoutouModalityKind
    public var personID: UUID?
    public var content: String?
    public var contentFingerprint: String
    public var subjectScope: GoutouSubjectScope
    public var isSimulation: Bool
    public var audioTranscriptionAvailable: Bool

    public init(
        modality: GoutouModalityKind,
        personID: UUID?,
        content: String?,
        contentFingerprint: String,
        subjectScope: GoutouSubjectScope = .primaryContact,
        isSimulation: Bool = false,
        audioTranscriptionAvailable: Bool = true
    ) {
        self.modality = modality
        self.personID = personID
        self.content = content
        self.contentFingerprint = contentFingerprint
        self.subjectScope = subjectScope
        self.isSimulation = isSimulation
        self.audioTranscriptionAvailable = audioTranscriptionAvailable
    }
}

public struct GoutouMultimodalIntakeResult: Equatable {
    public var accepted: Bool
    public var updatedPrimaryContactProfile: Bool
    public var affectsRealScore: Bool
    public var evidence: GoutouEvidence?
    public var rejectionReason: String?
}

public struct GoutouMultimodalIntake: Codable, Equatable {
    public var importedFingerprints: Set<String> = []

    public init(importedFingerprints: Set<String> = []) {
        self.importedFingerprints = importedFingerprints
    }

    /// 统一接入文本、图像观察或用户授权提供的语音转写（5.0.12）：
    /// - 重复导入只更新一次；
    /// - 照片中第三人的信息绝不落入主联系人档案；
    /// - 模拟陪练绝不影响真实分数与真实档案；
    /// - 无法获取转写的语音绝不猜内容。
    public mutating func ingest(_ input: GoutouMultimodalInput, now: Date = Date()) -> GoutouMultimodalIntakeResult {
        if input.modality == .voiceTranscript && (!input.audioTranscriptionAvailable || (input.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            return GoutouMultimodalIntakeResult(
                accepted: false,
                updatedPrimaryContactProfile: false,
                affectsRealScore: false,
                evidence: nil,
                rejectionReason: "无法获取语音转写内容，已拒绝猜测。"
            )
        }

        let clean = (input.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return GoutouMultimodalIntakeResult(accepted: false, updatedPrimaryContactProfile: false, affectsRealScore: false, evidence: nil, rejectionReason: "空输入")
        }

        // 重复导入幂等去重
        guard importedFingerprints.insert(input.contentFingerprint).inserted else {
            return GoutouMultimodalIntakeResult(accepted: false, updatedPrimaryContactProfile: false, affectsRealScore: false, evidence: nil, rejectionReason: "重复导入已跳过")
        }

        // 第三人信息隔离，不落主联系人
        if input.subjectScope == .thirdParty {
            return GoutouMultimodalIntakeResult(
                accepted: true,
                updatedPrimaryContactProfile: false,
                affectsRealScore: false,
                evidence: nil,
                rejectionReason: "图中第三人信息已隔离，未写入主联系人档案。"
            )
        }

        let src: GoutouEvidenceSource = {
            switch input.modality {
            case .text: return .manual
            case .imageObservation: return .shot
            case .voiceTranscript: return .voiceTranscript
            }
        }()

        let ev = GoutouEvidence(
            personID: input.personID,
            source: src,
            actor: .other,
            observedAt: now,
            visibility: input.isSimulation ? .userPrivate : .sharedVisible,
            excerpt: clean,
            isSimulation: input.isSimulation
        )

        // 模拟陪练结果严格隔离，绝不影响真实分数与主档案
        if input.isSimulation {
            return GoutouMultimodalIntakeResult(
                accepted: true,
                updatedPrimaryContactProfile: false,
                affectsRealScore: false,
                evidence: ev,
                rejectionReason: "模拟陪练记录已隔离，不影响真实档案与分值。"
            )
        }

        return GoutouMultimodalIntakeResult(
            accepted: true,
            updatedPrimaryContactProfile: input.personID != nil,
            affectsRealScore: input.personID != nil,
            evidence: ev,
            rejectionReason: nil
        )
    }
}
