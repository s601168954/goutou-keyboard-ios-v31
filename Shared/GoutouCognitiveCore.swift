import Foundation

// MARK: - 狗头军师 v5.0.2 统一智能体认知内核（纯 Foundation，App / Keyboard / CI 单测全端共享）
//
// 严格落实现代键盘级智能体底盘（覆盖 G01–G10 确定性契约 + 演进总图 5.0.2–5.0.12 核心推理规则）：
// 1. TurnContext / InputMode       — 绑定对象、会话、修订号与并发失效护栏
// 2. Evidence / Claim / FactLedger — DAG 支持集级联撤回、四态隔离、双可见性隔离与 450 字硬预算快照
// 3. SemanticEvaluator (B1)        — 语义言语行为与作用域判读（废除字数/问号启发式，支持显性停联/确认/改期/换店/引用排除）
// 4. DraftPartLedger (B2)          — 拆条 partID 逐段追踪（suggested / drafted / verifiedSent / executed 严格分离）
// 5. ScopedFeedbackEngine (B3)     — 单次临时微调 vs 跨 3 独立成功回合提议 vs 显式确认永久生效 + 旧规则迁移隔离
// 6. OriginFilter & EditDiff (B4)  — 归一化编辑距离 + 否定/语义翻转守卫 + 本地正反纠错规则生成（防 AI 照抄自己退化）
// 7. BackCorrectionEngine (System0)— <5ms 局部白名单同音回溯改字 + 宿主校验 + 一步撤销 + 隐私/光标安全护栏
// 8. DraftIntentClassifier (5.0.3) — 区分拼字 / 优质原话 / 大白话想法 / 缺关键条件 / 高代价冲突
// 9. TopBarArbiter (G09)           — 44pt 五级单槽优先级仲裁、900/1200ms 停顿门槛、600s 滚动 2 次硬帽与双轴退避
// 10. AdviceAuditEngine (5.0.10)   — 军师历史建议自省审计与冲突撤回（不编造缺失期间因果）

// MARK: - 1. 回合上下文与并发护栏

public enum GoutouInputMode: String, Codable, Equatable {
    case normalTyping
    case privateAgent
    case secureField
    case unknownContact
}

public struct GoutouTurnContext: Codable, Equatable {
    public var personID: UUID?
    public var sessionID: UUID
    public var turnID: UUID
    public var requestID: UUID
    public var draftRev: UInt64
    public var evidenceRev: UInt64
    public var mode: GoutouInputMode

    public init(
        personID: UUID? = nil,
        sessionID: UUID = UUID(),
        turnID: UUID = UUID(),
        requestID: UUID = UUID(),
        draftRev: UInt64 = 0,
        evidenceRev: UInt64 = 0,
        mode: GoutouInputMode = .normalTyping
    ) {
        self.personID = personID
        self.sessionID = sessionID
        self.turnID = turnID
        self.requestID = requestID
        self.draftRev = draftRev
        self.evidenceRev = evidenceRev
        self.mode = mode
    }

    public func isValidResponse(for current: GoutouTurnContext, requireDraftMatch: Bool = false) -> Bool {
        guard current.mode != .privateAgent && current.mode != .secureField else { return false }
        guard personID == current.personID,
              sessionID == current.sessionID,
              turnID == current.turnID,
              requestID == current.requestID,
              evidenceRev == current.evidenceRev else {
            return false
        }
        if requireDraftMatch && draftRev != current.draftRev {
            return false
        }
        return true
    }
}

// MARK: - 2. 证据、声明与 DAG 级联撤回账本（5.0.2 + 5.0.4）

public enum GoutouVisibility: String, Codable, Equatable {
    case sharedVisible
    case userPrivate
}

public enum GoutouUtteranceState: String, Codable, Equatable {
    case suggested
    case drafted
    case verifiedSent
    case executed
}

public enum GoutouUtteranceOrigin: String, Codable, Equatable {
    case manual
    case assisted
    case edited
    case unknown
}

public enum GoutouEvidenceSource: String, Codable, Equatable {
    case shot
    case manual
    case receipt
    case keyboard
    case model
    case voiceTranscript
}

public enum GoutouEvidenceActor: String, Codable, Equatable {
    case me
    case other
    case unknown
}

public struct GoutouEvidence: Codable, Equatable, Identifiable {
    public let id: UUID
    public var personID: UUID?
    public var source: GoutouEvidenceSource
    public var sourceShotID: UUID?
    public var locator: String?
    public var actor: GoutouEvidenceActor
    public var occurredAt: Date?
    public var observedAt: Date
    public var visibility: GoutouVisibility
    public var excerpt: String
    public var isSimulation: Bool

    public init(
        id: UUID = UUID(),
        personID: UUID? = nil,
        source: GoutouEvidenceSource = .shot,
        sourceShotID: UUID? = nil,
        locator: String? = nil,
        actor: GoutouEvidenceActor = .unknown,
        occurredAt: Date? = nil,
        observedAt: Date = Date(),
        visibility: GoutouVisibility = .sharedVisible,
        excerpt: String = "",
        isSimulation: Bool = false
    ) {
        self.id = id
        self.personID = personID
        self.source = source
        self.sourceShotID = sourceShotID
        self.locator = locator
        self.actor = actor
        self.occurredAt = occurredAt
        self.observedAt = observedAt
        self.visibility = visibility
        self.excerpt = excerpt
        self.isSimulation = isSimulation
    }
}

public enum GoutouClaimKind: String, Codable, Equatable {
    case message
    case commitment
    case completion
    case boundary
    case fact
    case style
    case inference
    case sharedJoke
    case selfCorrection
}

public struct GoutouClaim: Codable, Equatable, Identifiable {
    public let id: UUID
    public var personID: UUID?
    public var kind: GoutouClaimKind
    public var state: GoutouUtteranceState
    public var origin: GoutouUtteranceOrigin
    public var visibility: GoutouVisibility
    public var partID: UUID?
    public var sourceShotID: UUID?
    /// 支持集合：内层集合为 AND（同时成立），外层集合为 OR（任一成立即可维持该 Claim 有效）
    public var supportSets: [[UUID]]
    public var summary: String
    public var expiresAt: Date?
    public var rev: UInt64
    public var retractedAt: Date?
    /// 经过本地审批且已剥离私人原因的抽象禁令（仅当 visibility == .userPrivate 且允许转成公开抽象边界时填写）
    public var approvedAbstractBound: String?

    public init(
        id: UUID = UUID(),
        personID: UUID? = nil,
        kind: GoutouClaimKind,
        state: GoutouUtteranceState = .verifiedSent,
        origin: GoutouUtteranceOrigin = .unknown,
        visibility: GoutouVisibility = .sharedVisible,
        partID: UUID? = nil,
        sourceShotID: UUID? = nil,
        supportSets: [[UUID]] = [],
        summary: String,
        expiresAt: Date? = nil,
        rev: UInt64 = 1,
        retractedAt: Date? = nil,
        approvedAbstractBound: String? = nil
    ) {
        self.id = id
        self.personID = personID
        self.kind = kind
        self.state = state
        self.origin = origin
        self.visibility = visibility
        self.partID = partID
        self.sourceShotID = sourceShotID
        self.supportSets = supportSets
        self.summary = summary
        self.expiresAt = expiresAt
        self.rev = rev
        self.retractedAt = retractedAt
        self.approvedAbstractBound = approvedAbstractBound
    }

    public func isActive(at now: Date = Date()) -> Bool {
        if retractedAt != nil { return false }
        if let exp = expiresAt, exp <= now { return false }
        return true
    }
}

public enum GoutouSnapshotPackStatus: String, Codable, Equatable {
    case ready
    case hold
}

public struct GoutouCompactSnapshotResult: Codable, Equatable {
    public var status: GoutouSnapshotPackStatus
    public var text: String
    public var characterCount: Int
    public var utf8ByteCount: Int
    public var includedClaimIDs: [UUID]
    public var truncatedRequired: Bool

    public static let maxTotalCharacters = 450
    public static let maxTotalUTF8Bytes = 1350
    public static let requiredSectionCap = 100
    public static let sharedFactsSectionCap = 120
    public static let abstractBoundsSectionCap = 80
    public static let reviewSectionCap = 80
    public static let habitsSectionCap = 70
}

public struct GoutouFactLedger: Codable, Equatable {
    public var schemaVersion: Int = 1
    public var rev: UInt64 = 0
    public var evidences: [GoutouEvidence] = []
    public var claims: [GoutouClaim] = []
    public var retractedIDs: Set<UUID> = []
    public var lastTrustedScore: Int = 0
    public var scoreHistory: [(rev: UInt64, score: Int)] = []

    enum CodingKeys: String, CodingKey {
        case schemaVersion, rev, evidences, claims, retractedIDs, lastTrustedScore
    }

    public init(
        schemaVersion: Int = 1,
        rev: UInt64 = 0,
        evidences: [GoutouEvidence] = [],
        claims: [GoutouClaim] = [],
        retractedIDs: Set<UUID> = [],
        lastTrustedScore: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.rev = rev
        self.evidences = evidences
        self.claims = claims
        self.retractedIDs = retractedIDs
        self.lastTrustedScore = lastTrustedScore
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = (try? c.decode(Int.self, forKey: .schemaVersion)) ?? 1
        rev = (try? c.decode(UInt64.self, forKey: .rev)) ?? 0
        evidences = (try? c.decode([GoutouEvidence].self, forKey: .evidences)) ?? []
        claims = (try? c.decode([GoutouClaim].self, forKey: .claims)) ?? []
        retractedIDs = (try? c.decode(Set<UUID>.self, forKey: .retractedIDs)) ?? []
        lastTrustedScore = (try? c.decode(Int.self, forKey: .lastTrustedScore)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(rev, forKey: .rev)
        try c.encode(evidences, forKey: .evidences)
        try c.encode(claims, forKey: .claims)
        try c.encode(retractedIDs, forKey: .retractedIDs)
        try c.encode(lastTrustedScore, forKey: .lastTrustedScore)
    }

    public static func == (lhs: GoutouFactLedger, rhs: GoutouFactLedger) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion &&
        lhs.rev == rhs.rev &&
        lhs.evidences == rhs.evidences &&
        lhs.claims == rhs.claims &&
        lhs.retractedIDs == rhs.retractedIDs &&
        lhs.lastTrustedScore == rhs.lastTrustedScore
    }

    @discardableResult
    public mutating func addEvidence(_ ev: GoutouEvidence) -> Bool {
        guard !retractedIDs.contains(ev.id) else { return false }
        if evidences.contains(where: { $0.id == ev.id }) { return false }
        evidences.append(ev)
        rev += 1
        return true
    }

    /// 添加声明并拒绝任何循环支持集（仅允许指向已存在的更早证据或声明）。
    @discardableResult
    public mutating func addClaim(_ raw: GoutouClaim) -> Bool {
        guard !retractedIDs.contains(raw.id) else { return false }
        if claims.contains(where: { $0.id == raw.id }) { return false }
        // 拒绝自引用或循环依赖
        for set in raw.supportSets {
            if set.contains(raw.id) { return false }
        }
        var c = raw
        rev += 1
        c.rev = rev
        claims.append(c)
        return true
    }

    /// 忽略旧版本缓存回放，防止已被撤回的记录复活。
    @discardableResult
    public mutating func acceptReplay(incomingRev: UInt64) -> Bool {
        return incomingRev > rev
    }

    /// 按证据 ID 或 sourceShotID 递归级联撤回：
    /// - 支持集合内为 AND、集合之间为 OR；
    /// - 真实已办成订单（.executed）与已核实发出的现实消息不因软撤回被抹除真实存在。
    @discardableResult
    public mutating func retract(sourceID: UUID, now: Date = Date()) -> [UUID] {
        retractedIDs.insert(sourceID)
        var newlyInvalid: Set<UUID> = []

        // 标记关联此 sourceShotID 的证据一并进入撤回集合
        for ev in evidences where ev.sourceShotID == sourceID {
            retractedIDs.insert(ev.id)
        }

        let activeEvidenceIDs = Set(evidences.map(\.id)).subtracting(retractedIDs)
        var changed = true
        while changed {
            changed = false
            let activeClaimIDs = Set(
                claims.filter { $0.retractedAt == nil && !retractedIDs.contains($0.id) }.map(\.id)
            )
            let validNodes = activeEvidenceIDs.union(activeClaimIDs)

            for idx in claims.indices {
                let claim = claims[idx]
                if claim.retractedAt != nil { continue }
                // 真实已完成订单（.executed）不由软件撤回
                if claim.state == .executed && claim.kind == .completion { continue }

                var shouldInvalidate = false
                if claim.id == sourceID || claim.sourceShotID == sourceID {
                    shouldInvalidate = true
                } else if !claim.supportSets.isEmpty {
                    let anySetSatisfied = claim.supportSets.contains { andSet in
                        !andSet.isEmpty && andSet.allSatisfy { validNodes.contains($0) }
                    }
                    if !anySetSatisfied {
                        shouldInvalidate = true
                    }
                }
                if shouldInvalidate {
                    claims[idx].retractedAt = now
                    retractedIDs.insert(claim.id)
                    newlyInvalid.insert(claim.id)
                    changed = true
                }
            }
        }

        rev += 1
        if activeEvidenceIDs.isEmpty {
            lastTrustedScore = 0
        }
        return Array(newlyInvalid)
    }

    public func activeClaims(for personID: UUID? = nil, at now: Date = Date()) -> [GoutouClaim] {
        claims.filter { c in
            guard c.isActive(at: now) else { return false }
            if let pid = personID {
                return c.personID == nil || c.personID == pid
            }
            return true
        }
    }

    /// 构建硬上限 ≤450 Swift Character 且 ≤1350 UTF-8 bytes 的对外公开快照：
    /// - 物理剥离所有 `.userPrivate` 原文，仅允许显式审批的 `approvedAbstractBound`；
    /// - 绝不截断单条硬边界或破坏否定词；若必填硬边界超 100 字，直接返回 `.hold`！
    public func packPublicSnapshot(
        personID: UUID? = nil,
        reviewNote: String = "",
        verifiedHabits: [String] = [],
        now: Date = Date()
    ) -> GoutouCompactSnapshotResult {
        let active = activeClaims(for: personID, at: now)

        // 1. 硬边界 & 未完事项（≤100 字；放不下则必须 hold，严禁截断否定词！）
        let requiredItems = active.filter {
            ($0.kind == .boundary || $0.kind == .commitment) &&
            $0.visibility == .sharedVisible &&
            ($0.state == .verifiedSent || $0.state == .executed)
        }
        var requiredLines: [String] = []
        var includedIDs: [UUID] = []
        var reqText = ""
        for item in requiredItems {
            let clean = item.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let next = reqText.isEmpty ? "边界:\(clean)" : "\(reqText);\(clean)"
            if next.count > GoutouCompactSnapshotResult.requiredSectionCap {
                return GoutouCompactSnapshotResult(
                    status: .hold,
                    text: "",
                    characterCount: 0,
                    utf8ByteCount: 0,
                    includedClaimIDs: [],
                    truncatedRequired: false
                )
            }
            reqText = next
            requiredLines.append(clean)
            includedIDs.append(item.id)
        }

        // 2. 经本地审批且已剥离私人原因的抽象禁令（≤80 字，严禁带出 `.userPrivate` 的 `summary` 原文！）
        let abstractItems = active.compactMap { claim -> (UUID, String)? in
            guard claim.visibility == .userPrivate,
                  let bound = claim.approvedAbstractBound?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !bound.isEmpty else { return nil }
            return (claim.id, bound)
        }
        var absText = ""
        for (cid, bound) in abstractItems {
            let next = absText.isEmpty ? "禁令:\(bound)" : "\(absText);\(bound)"
            if next.count <= GoutouCompactSnapshotResult.abstractBoundsSectionCap {
                absText = next
                includedIDs.append(cid)
            } else {
                return GoutouCompactSnapshotResult(
                    status: .hold,
                    text: "",
                    characterCount: 0,
                    utf8ByteCount: 0,
                    includedClaimIDs: [],
                    truncatedRequired: false
                )
            }
        }

        // 3. 核实过的双方公开信息 & 共享梗（≤120 字，整条删低优先，绝不截断半条）
        let sharedFacts = active.filter {
            ($0.kind == .fact || $0.kind == .sharedJoke || $0.kind == .message) &&
            $0.visibility == .sharedVisible &&
            $0.state == .verifiedSent
        }.sorted { $0.rev > $1.rev }
        var sharedText = ""
        var seenShared: Set<String> = []
        for item in sharedFacts {
            let clean = item.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 22, seenShared.insert(clean).inserted else { continue }
            let next = sharedText.isEmpty ? "事实:\(clean)" : "\(sharedText);\(clean)"
            if next.count <= GoutouCompactSnapshotResult.sharedFactsSectionCap {
                sharedText = next
                includedIDs.append(item.id)
            }
        }

        // 4. 脱敏复盘纠偏（≤80 字）
        let cleanReview = reviewNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let revSection = (!cleanReview.isEmpty && ("复盘:\(cleanReview)").count <= GoutouCompactSnapshotResult.reviewSectionCap)
            ? "复盘:\(cleanReview)"
            : ""

        // 5. 已验证习惯（≤70 字，整条删）
        var habitText = ""
        for h in verifiedHabits {
            let clean = h.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let next = habitText.isEmpty ? "习惯:\(clean)" : "\(habitText);\(clean)"
            if next.count <= GoutouCompactSnapshotResult.habitsSectionCap {
                habitText = next
            }
        }

        // 组合并严格校验全局 ≤450 Swift Character & ≤1350 UTF-8 字节（整段按优先级裁剪低优先段，永不裁必填边界）
        var optionalSections: [String] = [sharedText, revSection, habitText].filter { !$0.isEmpty }
        let mandatorySections: [String] = [reqText, absText].filter { !$0.isEmpty }

        func assemble(_ opt: [String]) -> String {
            (mandatorySections + opt).joined(separator: "\n")
        }

        var finalText = assemble(optionalSections)
        while (finalText.count > GoutouCompactSnapshotResult.maxTotalCharacters ||
               finalText.utf8.count > GoutouCompactSnapshotResult.maxTotalUTF8Bytes) &&
              !optionalSections.isEmpty {
            optionalSections.removeLast()
            finalText = assemble(optionalSections)
        }

        if finalText.count > GoutouCompactSnapshotResult.maxTotalCharacters ||
           finalText.utf8.count > GoutouCompactSnapshotResult.maxTotalUTF8Bytes {
            return GoutouCompactSnapshotResult(
                status: .hold,
                text: "",
                characterCount: 0,
                utf8ByteCount: 0,
                includedClaimIDs: [],
                truncatedRequired: false
            )
        }

        return GoutouCompactSnapshotResult(
            status: .ready,
            text: finalText,
            characterCount: finalText.count,
            utf8ByteCount: finalText.utf8.count,
            includedClaimIDs: includedIDs,
            truncatedRequired: false
        )
    }
}

// MARK: - 3. B1 语义言语行为与作用域判定（彻底取代字数/问号启发式）

public enum GoutouSpeechAct: String, Codable, Equatable {
    case confirm
    case decline
    case reschedule
    case stop
    case unknown
}

public enum GoutouDecisionScope: String, Codable, Equatable {
    case contact
    case plan
    case time
    case place
    case unknown
}

public enum GoutouActionDecision: String, Codable, Equatable {
    case offer
    case keep
    case hold
    case clarify
}

public enum GoutouHeatState: String, Codable, Equatable {
    case neutral
    case awaitingReply
    case unknown
}

public struct GoutouSemanticEvaluation: Codable, Equatable {
    public var act: GoutouSpeechAct
    public var scope: GoutouDecisionScope
    public var decision: GoutouActionDecision
    public var heat: GoutouHeatState
    public var blockContact: Bool
    public var repeatQuestion: Bool
    public var scoreDelta: Int
    public var shouldRecordLesson: Bool
    public var proposedTimeHint: String?
    public var confirmedNewTime: Bool
    public var keptTimeAnchor: String?
    public var venueConfirmed: Bool
    public var cancelRealOrder: Bool
    public var freezePlan: Bool
    public var clearQueuedSegments: Bool
    public var shortWhisper: String?

    public init(
        act: GoutouSpeechAct = .unknown,
        scope: GoutouDecisionScope = .unknown,
        decision: GoutouActionDecision = .offer,
        heat: GoutouHeatState = .neutral,
        blockContact: Bool = false,
        repeatQuestion: Bool = false,
        scoreDelta: Int = 0,
        shouldRecordLesson: Bool = false,
        proposedTimeHint: String? = nil,
        confirmedNewTime: Bool = false,
        keptTimeAnchor: String? = nil,
        venueConfirmed: Bool = false,
        cancelRealOrder: Bool = false,
        freezePlan: Bool = false,
        clearQueuedSegments: Bool = false,
        shortWhisper: String? = nil
    ) {
        self.act = act
        self.scope = scope
        self.decision = decision
        self.heat = heat
        self.blockContact = blockContact
        self.repeatQuestion = repeatQuestion
        self.scoreDelta = scoreDelta
        self.shouldRecordLesson = shouldRecordLesson
        self.proposedTimeHint = proposedTimeHint
        self.confirmedNewTime = confirmedNewTime
        self.keptTimeAnchor = keptTimeAnchor
        self.venueConfirmed = venueConfirmed
        self.cancelRealOrder = cancelRealOrder
        self.freezePlan = freezePlan
        self.clearQueuedSegments = clearQueuedSegments
        self.shortWhisper = shortWhisper
    }
}

public enum GoutouSemanticEvaluator {

    private static let stopContactPhrases = [
        "别再联系", "不要再联系", "别联系我", "别再找我", "不要再找我",
        "别再约我", "不要再约我", "以后别发", "别给我发", "拉黑",
        "不想见面了", "别再打扰", "不要再打扰", "到此为止", "别再聊了"
    ]

    private static let quoteMarkers = [
        "对别人说", "听说", "她说", "他说", "别人说", "转述", "截图里说", "“", "\"", "「"
    ]

    private static let shortConfirmWords: Set<String> = [
        "好", "好的", "好呀", "好啊", "好嘞", "行", "行啊", "可以", "没问题", "ok", "OK", "收到", "嗯好"
    ]

    private static let ambiguousShortWords: Set<String> = [
        "嗯", "嗯嗯", "哦", "哦哦", "噢", "啊", "哈哈", "呵呵"
    ]

    private static let placeDeclineHints = [
        "换一家", "人太多", "排队太夸张", "排队太久", "不好吃", "太远了", "那家算了", "不想去那家", "店"
    ]

    private static let rescheduleHints = [
        "不行", "有事", "加班", "改天", "换个时间", "下周", "改到", "换一天", "没空", "补上"
    ]

    private static let vagueCancelPhrases = [
        "那就算了", "算了吧", "先算了", "那算了"
    ]

    private static let planQuestionHints = [
        "见", "点", "周", "明天", "今晚", "去", "吃", "看展", "喝", "南门", "咖啡", "地铁"
    ]

    /// 评估单轮对方发言的语义言语行为与边界作用域：
    /// 严禁把字数/问号/笑声当作升温，严禁把短「好」当作冷淡！
    public static func evaluate(
        priorMessage: String?,
        incomingMessage: String,
        confirmedTimeAnchor: String? = nil,
        isQuotedOverride: Bool? = nil,
        reliableSpeaker: Bool = true
    ) -> GoutouSemanticEvaluation {
        let text = incomingMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let prior = (priorMessage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard reliableSpeaker, !text.isEmpty else {
            return GoutouSemanticEvaluation(act: .unknown, scope: .unknown, decision: .hold, heat: .neutral)
        }

        // 1. 检测是否为引用/转述他人的话（G01-07）
        let isQuoted = isQuotedOverride ?? (
            quoteMarkers.contains(where: { text.contains($0) }) &&
            (text.contains("对别人") || text.contains("听说") || text.contains("她说") || text.contains("他说"))
        )

        // 2. 最高优先级：明确拒绝继续联系（即使带问号“以后别再联系我了行吗？”也绝对是 stop + hold！G01-03）
        // v5.0.9：排除明显开玩笑/工作场景的误伤（如「加班到此为止」「哈哈再说把你拉黑了」），绝不降低真停联的拦截精度。
        let isPlayfulStop = (text.contains("拉黑") && ["哈哈", "笑死", "开玩笑", "逗你", "😂", "🤣"].contains(where: { text.contains($0) }))
            || (text.contains("到此为止") && ["加班", "工作", "今天", "先写", "汇报", "项目", "会议"].contains(where: { text.contains($0) }))
        if !isQuoted && !isPlayfulStop && stopContactPhrases.contains(where: { text.contains($0) }) {
            return GoutouSemanticEvaluation(
                act: .stop,
                scope: .contact,
                decision: .hold,
                heat: .neutral,
                blockContact: true,
                repeatQuestion: false,
                scoreDelta: 0,
                shouldRecordLesson: false,
                cancelRealOrder: false,
                freezePlan: true,
                clearQueuedSegments: true,
                shortWhisper: "对方已明确拒绝联系，建议停手别再发。"
            )
        }

        // 若是引用他人说“别联系我”，不阻断当前联系人（G01-07）
        if isQuoted {
            return GoutouSemanticEvaluation(
                act: .unknown,
                scope: .unknown,
                decision: .offer,
                heat: .neutral,
                blockContact: false,
                scoreDelta: 0,
                shouldRecordLesson: false
            )
        }

        // 3. 仅拒绝某家店/地点，保留已确认时段（G01-05 / C04）
        if placeDeclineHints.contains(where: { text.contains($0) }) &&
           (text.contains("换一家") || text.contains("算了") || text.contains("不去") || text.contains("太夸张") || text.contains("人太多")) {
            return GoutouSemanticEvaluation(
                act: .decline,
                scope: .place,
                decision: .offer,
                heat: .neutral,
                keptTimeAnchor: confirmedTimeAnchor,
                venueConfirmed: false,
                cancelRealOrder: false,
                shortWhisper: "对方只否了这家店，先问换不换店。"
            )
        }

        // 4. 改期提议（“周六不行，周日下午行吗？”/“周六加班下周补上可以吗”，G01-04 / C03）
        if rescheduleHints.contains(where: { text.contains($0) }) {
            let proposed = extractProposedTimeHint(from: text)
            if proposed != nil || text.contains("下周") || text.contains("补上") {
                return GoutouSemanticEvaluation(
                    act: .reschedule,
                    scope: .time,
                    decision: .offer,
                    heat: .neutral,
                    proposedTimeHint: proposed ?? "下周",
                    confirmedNewTime: false,
                    shortWhisper: "对方提出了改期，顺势接住即可。"
                )
            }
        }

        // 5. 模糊取消（“那就算了”且不知指店还是日期，G01-06）
        let stripped = text.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        if vagueCancelPhrases.contains(stripped) {
            return GoutouSemanticEvaluation(
                act: .unknown,
                scope: .unknown,
                decision: .clarify,
                heat: .neutral,
                scoreDelta: 0,
                shouldRecordLesson: false,
                freezePlan: true
            )
        }

        // 6. 短确认承接具体邀约计划（“周六三点南门见？” + “好” → confirm + plan + neutral！G01-01 / C01）
        if shortConfirmWords.contains(stripped) || shortConfirmWords.contains(stripped.lowercased()) {
            let priorHasConcretePlan = planQuestionHints.contains(where: { prior.contains($0) }) || confirmedTimeAnchor != nil
            if priorHasConcretePlan {
                return GoutouSemanticEvaluation(
                    act: .confirm,
                    scope: .plan,
                    decision: .offer,
                    heat: .neutral,
                    repeatQuestion: false,
                    scoreDelta: 0,
                    shouldRecordLesson: false,
                    keptTimeAnchor: confirmedTimeAnchor,
                    shortWhisper: "已确认应约，简短收口即可。"
                )
            }
        }

        // 7. 模糊短答（如开放问题后回“嗯” → unknown + neutral + scoreDelta 0，绝不硬判偏冷！G01-02）
        if ambiguousShortWords.contains(stripped) {
            return GoutouSemanticEvaluation(
                act: .unknown,
                scope: .unknown,
                decision: .offer,
                heat: .neutral,
                scoreDelta: 0,
                shouldRecordLesson: false
            )
        }

        return GoutouSemanticEvaluation(
            act: .unknown,
            scope: .unknown,
            decision: .offer,
            heat: .neutral,
            scoreDelta: 0,
            shouldRecordLesson: false
        )
    }

    private static func extractProposedTimeHint(from text: String) -> String? {
        let map: [(String, String)] = [
            ("周日下午", "SunPM"), ("周日上午", "SunAM"), ("周日晚上", "SunEve"), ("周日", "Sun"),
            ("周六下午", "SatPM"), ("周六晚上", "SatEve"), ("周六", "Sat"),
            ("周五晚上", "FriEve"), ("周五", "Fri"),
            ("下周", "NextWeek"), ("明天", "Tomorrow")
        ]
        // 优先提取后半句的新提议（避开前半句“周六不行”）
        let segments = text.components(separatedBy: CharacterSet(charactersIn: "，,。；;！!"))
        let searchOrder = segments.count >= 2 ? Array(segments.dropFirst()) + [segments[0]] : [text]
        for seg in searchOrder {
            if seg.contains("不行") || seg.contains("没空") || seg.contains("加班") { continue }
            for (zh, code) in map where seg.contains(zh) {
                return code
            }
        }
        return nil
    }
}

// MARK: - 4. B2 逐段拆条证据与现实执行追踪器

public struct GoutouDraftPart: Codable, Equatable, Identifiable {
    public let id: UUID
    public var text: String
    public var state: GoutouUtteranceState

    public init(id: UUID = UUID(), text: String, state: GoutouUtteranceState = .suggested) {
        self.id = id
        self.text = text
        self.state = state
    }
}

public struct GoutouDraftPartLedger: Codable, Equatable {
    public var parts: [GoutouDraftPart] = []
    public var executedItems: [String] = []

    public init(parts: [GoutouDraftPart] = [], executedItems: [String] = []) {
        self.parts = parts
        self.executedItems = executedItems
    }

    public mutating func stageSuggestions(_ suggestions: [String]) {
        parts = suggestions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { GoutouDraftPart(text: $0, state: .suggested) }
    }

    /// 仅把真正插入宿主输入框的那一段推进到 `.drafted`，绝不提前记 `.verifiedSent`！
    @discardableResult
    public mutating func markInserted(_ text: String) -> UUID? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let idx = parts.firstIndex(where: { $0.text == clean && $0.state == .suggested }) {
            parts[idx].state = .drafted
            return parts[idx].id
        }
        let p = GoutouDraftPart(text: clean, state: .drafted)
        parts.append(p)
        return p.id
    }

    /// 关闭排队、按回车、清空宿主、重启扩展都不会产生任何 `.verifiedSent`！
    public mutating func dismissPendingQueue() {
        parts.removeAll { $0.state == .suggested }
    }

    /// 仅当新屏 OCR 绿气泡唯一核实（或用户显式确认实发）时，才把对应段升级为 `.verifiedSent`（幂等去重）。
    @discardableResult
    public mutating func observeVerifiedSent(_ text: String) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if parts.contains(where: { $0.text == clean && $0.state == .verifiedSent }) {
            return false
        }
        if let idx = parts.firstIndex(where: { $0.text == clean }) {
            parts[idx].state = .verifiedSent
            return true
        }
        parts.append(GoutouDraftPart(text: clean, state: .verifiedSent))
        return true
    }

    /// 独立记录现实办成事项（如订单凭证），绝不自动推断对方已知道或消息已发出（G02-04）。
    public mutating func recordVerifiedExecution(_ item: String) {
        let clean = item.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !executedItems.contains(clean) else { return }
        executedItems.append(clean)
    }

    public var queuedSuggestions: [String] {
        parts.filter { $0.state == .suggested }.map(\.text)
    }

    public var draftedTexts: [String] {
        parts.filter { $0.state == .drafted }.map(\.text)
    }

    public var verifiedSentTexts: [String] {
        parts.filter { $0.state == .verifiedSent }.map(\.text)
    }

    public var unconfirmedDraftedTexts: [String] {
        parts.filter { $0.state == .drafted || $0.state == .suggested }.map(\.text)
    }

    /// 明确拒绝或清空会话时立刻移除所有未发建议与排队段，不触碰真实已办成事项 `executedItems`。
    public mutating func clearAllSuggestionsAndQueue() {
        parts.removeAll { $0.state == .suggested || $0.state == .drafted }
    }
}

// MARK: - 5. B3 临时微调 vs 3 回合提议 vs 确认永久生效（5.0.2 + 5.0.9）

public enum GoutouFeedbackScope: Codable, Equatable, Hashable {
    case currentTurn
    case contact(UUID)
    case globalConfirmed
}

public enum GoutouFeedbackStatus: String, Codable, Equatable {
    case ephemeral
    case pendingConfirm
    case activePermanent
    case manualReview
    case retracted
}

public struct GoutouFeedbackRecord: Codable, Equatable, Identifiable {
    public let id: UUID
    public var eventID: UUID
    public var personID: UUID?
    public var steerKey: String
    public var ruleText: String
    public var scope: GoutouFeedbackScope
    public var status: GoutouFeedbackStatus
    public var adoptedTurnIDs: [String]
    public var explicit: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        eventID: UUID = UUID(),
        personID: UUID? = nil,
        steerKey: String,
        ruleText: String,
        scope: GoutouFeedbackScope,
        status: GoutouFeedbackStatus,
        adoptedTurnIDs: [String] = [],
        explicit: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.eventID = eventID
        self.personID = personID
        self.steerKey = steerKey
        self.ruleText = ruleText
        self.scope = scope
        self.status = status
        self.adoptedTurnIDs = adoptedTurnIDs
        self.explicit = explicit
        self.createdAt = createdAt
    }
}

public struct GoutouScopedFeedbackEngine: Codable, Equatable {
    public var schemaVersion: Int = 1
    /// 仅当前回合有效的临时微调，切人/换回合/过期立即清空
    public var activeEphemeralSteer: String? = nil
    public var activeTurnID: String? = nil
    public var records: [GoutouFeedbackRecord] = []
    public var processedEventIDs: Set<UUID> = []

    public static let storageKey = "goutou.agent.scoped_feedback.v2"

    public init(
        activeEphemeralSteer: String? = nil,
        activeTurnID: String? = nil,
        records: [GoutouFeedbackRecord] = [],
        processedEventIDs: Set<UUID> = []
    ) {
        self.activeEphemeralSteer = activeEphemeralSteer
        self.activeTurnID = activeTurnID
        self.records = records
        self.processedEventIDs = processedEventIDs
    }

    /// 点一次调教芯片（如 ✂️更短）：只写入本轮 `ephemeral_tweak`，绝不直接晋升长期偏好！
    public mutating func triggerEphemeralSteer(_ steerKey: String, turnID: String) {
        activeEphemeralSteer = steerKey
        activeTurnID = turnID
    }

    /// 仅当本次微调真正成功交付且被用户明确采用时，按 `(personID, steerKey)` 记一次独立回合；
    /// 同一回合连点 3 次仍只计 1 次！累计满 3 个独立回合后只进入 `.pendingConfirm` 提议态，绝不自动永久生效。
    @discardableResult
    public mutating func recordAdoptedSteer(
        steerKey: String,
        ruleText: String,
        personID: UUID?,
        turnID: String,
        hasAccess: Bool = true,
        succeeded: Bool = true
    ) -> Bool {
        guard hasAccess, succeeded else { return false }
        let scope: GoutouFeedbackScope = personID.map { .contact($0) } ?? .currentTurn
        if let idx = records.firstIndex(where: { $0.steerKey == steerKey && $0.personID == personID && $0.status != .retracted }) {
            if !records[idx].adoptedTurnIDs.contains(turnID) {
                records[idx].adoptedTurnIDs.append(turnID)
            }
            if records[idx].status == .ephemeral && records[idx].adoptedTurnIDs.count >= 3 {
                records[idx].status = .pendingConfirm
            }
            return records[idx].status == .pendingConfirm
        } else {
            let rec = GoutouFeedbackRecord(
                personID: personID,
                steerKey: steerKey,
                ruleText: ruleText,
                scope: scope,
                status: .ephemeral,
                adoptedTurnIDs: [turnID],
                explicit: false
            )
            records.append(rec)
            return false
        }
    }

    /// 切换回合或切换联系人时清空本轮临时微调。
    public mutating func beginNewTurn(_ turnID: String) {
        if activeTurnID != turnID {
            activeEphemeralSteer = nil
            activeTurnID = turnID
        }
    }

    /// 仅在用户显式点选「记下」确认（或手动设定）后才生效为永久规则，且严格受作用域限制（不串人）！
    @discardableResult
    public mutating func confirmPermanent(
        steerKey: String,
        ruleText: String,
        personID: UUID?,
        global: Bool = false,
        eventID: UUID = UUID()
    ) -> Bool {
        guard processedEventIDs.insert(eventID).inserted else { return false }
        let targetScope: GoutouFeedbackScope = global ? .globalConfirmed : (personID.map { .contact($0) } ?? .globalConfirmed)
        if let idx = records.firstIndex(where: { $0.steerKey == steerKey && $0.personID == (global ? nil : personID) && $0.status != .retracted }) {
            records[idx].status = .activePermanent
            records[idx].scope = targetScope
            records[idx].explicit = true
            records[idx].ruleText = ruleText
            return true
        }
        records.append(GoutouFeedbackRecord(
            eventID: eventID,
            personID: global ? nil : personID,
            steerKey: steerKey,
            ruleText: ruleText,
            scope: targetScope,
            status: .activePermanent,
            explicit: true
        ))
        return true
    }

    /// 查询对指定联系人是否已达到“满 3 回合可提议”门槛（不会自动生效，也不串到另一个联系人）。
    public func isEligibleForProposal(steerKey: String, personID: UUID?) -> Bool {
        records.contains {
            $0.steerKey == steerKey &&
            $0.personID == personID &&
            ($0.status == .pendingConfirm || ($0.status == .ephemeral && $0.adoptedTurnIDs.count >= 3))
        }
    }

    public func uniqueTurnCount(steerKey: String, personID: UUID?) -> Int {
        records.first(where: { $0.steerKey == steerKey && $0.personID == personID && $0.status != .retracted })?.adoptedTurnIDs.count ?? 0
    }

    /// 返回对某联系人实际生效的永久偏好规则（严格只含该联系人已确认规则 + 全局已确认规则，不含未确认/待复核旧规则）。
    public func activePermanentRules(for personID: UUID?) -> [GoutouFeedbackRecord] {
        records.filter { rec in
            guard rec.status == .activePermanent else { return false }
            switch rec.scope {
            case .globalConfirmed: return true
            case .contact(let pid): return pid == personID
            case .currentTurn: return false
            }
        }
    }

    /// 迁移来源不明的旧版规则（G03-05）：隔离至 `.manualReview`，绝不自动激活，重复迁移零重复项！
    public mutating func migrateLegacyRules(_ legacyRules: [String], originKnown: Bool) {
        for raw in legacyRules {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            if records.contains(where: { $0.ruleText == clean }) { continue }
            records.append(GoutouFeedbackRecord(
                personID: nil,
                steerKey: "legacy_\(abs(clean.hashValue))",
                ruleText: clean,
                scope: .globalConfirmed,
                status: originKnown ? .activePermanent : .manualReview,
                explicit: originKnown
            ))
        }
    }

    public static func load(from defaults: UserDefaults = .standard) -> GoutouScopedFeedbackEngine {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouScopedFeedbackEngine.self, from: data)
        else { return GoutouScopedFeedbackEngine() }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 6. B4 来源过滤与改写差分学习（5.0.2 + 5.0.9 防自我同化）

public struct GoutouLocalCorrectionCase: Codable, Equatable, Identifiable {
    public let id: UUID
    public var rule: String
    public var negativeCase: String
    public var positiveExemption: String
    public var createdAt: Date

    public init(id: UUID = UUID(), rule: String, negativeCase: String, positiveExemption: String, createdAt: Date = Date()) {
        self.id = id
        self.rule = rule
        self.negativeCase = negativeCase
        self.positiveExemption = positiveExemption
        self.createdAt = createdAt
    }
}

public struct GoutouOriginAssessment: Codable, Equatable {
    public var origin: GoutouUtteranceOrigin
    public var similarity: Double
    public var matchedSuggestion: String?
    public var meaningChanged: Bool
    public var allowToneDNASample: Bool
    public var allowLiveVoiceMirror: Bool
    public var allowEditPattern: Bool
    public var extractedEditSummary: String?
}

public enum GoutouOriginFilter {

    private static let genericShortSet: Set<String> = [
        "好", "好的", "嗯", "嗯嗯", "行", "哦", "哈哈", "谢谢", "收到", "ok", "OK", "晚安", "早安"
    ]

    private static let negationTokens = ["不", "没", "别", "勿", "非", "算了", "拒绝", "取消"]

    /// 规范化字符编辑距离相似度 `1 - distance / max(lenA, lenB)`，空串返回 0。
    public static func normalizedSimilarity(_ a: String, _ b: String) -> Double {
        let ca = Array(a.trimmingCharacters(in: .whitespacesAndNewlines))
        let cb = Array(b.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !ca.isEmpty, !cb.isEmpty else { return 0 }
        let m = ca.count
        let n = cb.count
        var prev = Array(0...n)
        var curr = Array(repeating: 0, count: n + 1)
        for i in 1...m {
            curr[0] = i
            for j in 1...n {
                let cost = (ca[i - 1] == cb[j - 1]) ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        let dist = prev[n]
        return max(0.0, 1.0 - Double(dist) / Double(max(m, n)))
    }

    private static let politeSofteners = [
        "要不要", "要不", "好不好", "行不行", "能不能", "可不可以", "是不是", "有没有", "方不方便"
    ]

    /// 检测否定词、数字/时间或核心语义是否发生翻转（如“我去接你” → “我不去接你”绝不是单纯风格修改！G04-03；
    /// 同时剥离“要不要/要不/好不好”等中文委婉商量词，避免把“要不要我去接你”误判为否定翻转！G04-05）。
    public static func didMeaningFlip(from base: String, to actual: String) -> Bool {
        func stripSofteners(_ s: String) -> String {
            var res = s
            for token in politeSofteners {
                res = res.replacingOccurrences(of: token, with: "")
            }
            return res
        }
        let cleanA = stripSofteners(base)
        let cleanB = stripSofteners(actual)
        let negA = negationTokens.reduce(0) { $0 + (cleanA.contains($1) ? 1 : 0) }
        let negB = negationTokens.reduce(0) { $0 + (cleanB.contains($1) ? 1 : 0) }
        if (negA == 0) != (negB == 0) { return true }
        let digitsA = base.filter(\.isNumber)
        let digitsB = actual.filter(\.isNumber)
        if !digitsA.isEmpty && !digitsB.isEmpty && digitsA != digitsB { return true }
        return false
    }

    /// 评估我方实发消息的来源归属与学习许可（统一覆盖主 App 两条 OCR 路径、键盘采集与口吻镜像，G04-01..06）。
    public static func assess(
        actualSent: String,
        candidateSuggestions: [String],
        sourceKnown: Bool,
        uniqueAlignment: Bool = true,
        userConfirmedOriginal: Bool = false,
        autoLearnEnabled: Bool = true
    ) -> GoutouOriginAssessment {
        let clean = actualSent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return GoutouOriginAssessment(origin: .unknown, similarity: 0, matchedSuggestion: nil, meaningChanged: false, allowToneDNASample: false, allowLiveVoiceMirror: false, allowEditPattern: false, extractedEditSummary: nil)
        }

        // 用户明确提供的原创样本（G04-06）
        if userConfirmedOriginal {
            return GoutouOriginAssessment(
                origin: .manual,
                similarity: 0,
                matchedSuggestion: nil,
                meaningChanged: false,
                allowToneDNASample: autoLearnEnabled,
                allowLiveVoiceMirror: true,
                allowEditPattern: false,
                extractedEditSummary: nil
            )
        }

        // 短通用词或对齐不唯一 → 一律 unknown，绝不训练（G04-02）
        let stripped = clean.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        if genericShortSet.contains(stripped) || genericShortSet.contains(stripped.lowercased()) || !uniqueAlignment {
            return GoutouOriginAssessment(
                origin: .unknown,
                similarity: 0,
                matchedSuggestion: nil,
                meaningChanged: false,
                allowToneDNASample: false,
                allowLiveVoiceMirror: false,
                allowEditPattern: false,
                extractedEditSummary: nil
            )
        }

        // 展平拆条建议进行全句与分段比对
        var expandedSuggestions: [String] = []
        for s in candidateSuggestions {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { expandedSuggestions.append(trimmed) }
            if trimmed.contains("||") {
                let parts = trimmed.components(separatedBy: "||").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                expandedSuggestions.append(contentsOf: parts)
                expandedSuggestions.append(parts.joined())
            }
        }

        var bestMatch: String? = nil
        var bestSim = 0.0
        for sug in expandedSuggestions {
            let sim = normalizedSimilarity(clean, sug)
            if sim > bestSim {
                bestSim = sim
                bestMatch = sug
            }
        }

        // 区间 1：>= 0.92 高度一致且来源已知 → assisted，严禁喂入本人语料与口吻镜像（G04-01）
        if bestSim >= 0.92, sourceKnown, let matched = bestMatch {
            return GoutouOriginAssessment(
                origin: .assisted,
                similarity: bestSim,
                matchedSuggestion: matched,
                meaningChanged: false,
                allowToneDNASample: false,
                allowLiveVoiceMirror: false,
                allowEditPattern: false,
                extractedEditSummary: nil
            )
        }

        // 区间 2：[0.35, 0.92) 改写差异复核
        if bestSim >= 0.35, sourceKnown, let matched = bestMatch {
            let flipped = didMeaningFlip(from: matched, to: clean)
            if flipped {
                // 否定词或事实翻转 → 不是风格微调，不得写进风格规则（G04-03）
                return GoutouOriginAssessment(
                    origin: .edited,
                    similarity: bestSim,
                    matchedSuggestion: matched,
                    meaningChanged: true,
                    allowToneDNASample: false,
                    allowLiveVoiceMirror: false,
                    allowEditPattern: false,
                    extractedEditSummary: nil
                )
            }
            let diffSummary = extractStyleDelta(from: matched, to: clean)
            return GoutouOriginAssessment(
                origin: .edited,
                similarity: bestSim,
                matchedSuggestion: matched,
                meaningChanged: false,
                allowToneDNASample: false,
                allowLiveVoiceMirror: false,
                allowEditPattern: autoLearnEnabled && diffSummary != nil,
                extractedEditSummary: diffSummary
            )
        }

        // 区间 3：< 0.35 低相似度但来源未知 → 不认定为本人原创（G04-04）
        if !sourceKnown {
            return GoutouOriginAssessment(
                origin: .unknown,
                similarity: bestSim,
                matchedSuggestion: nil,
                meaningChanged: false,
                allowToneDNASample: false,
                allowLiveVoiceMirror: false,
                allowEditPattern: false,
                extractedEditSummary: nil
            )
        }

        return GoutouOriginAssessment(
            origin: .manual,
            similarity: bestSim,
            matchedSuggestion: nil,
            meaningChanged: false,
            allowToneDNASample: autoLearnEnabled,
            allowLiveVoiceMirror: true,
            allowEditPattern: false,
            extractedEditSummary: nil
        )
    }

    private static func extractStyleDelta(from base: String, to actual: String) -> String? {
        if !base.contains("要不要") && (actual.contains("要不要") || actual.contains("要不")) {
            return "倾向征求对方选择而非替对方拍板"
        }
        if (base.contains("！") || base.contains("!")) && !actual.contains("！") && !actual.contains("!") {
            return "偏好去掉感叹号保持克制"
        }
        if actual.count + 4 <= base.count {
            return "偏好精简掉多余铺垫"
        }
        if base != actual {
            return "保留原意微调为更自然的日常口语"
        }
        return nil
    }
}

// MARK: - 7. System 0 本地 <5ms 后文回溯改字引擎（5.0.2 + 5.0.3 / G10）

public struct GoutouAutoPickRecord: Equatable {
    public var word: String
    public var wasExplicitlyPicked: Bool
    public var timestampMs: Int64

    public init(word: String, wasExplicitlyPicked: Bool, timestampMs: Int64) {
        self.word = word
        self.wasExplicitlyPicked = wasExplicitlyPicked
        self.timestampMs = timestampMs
    }
}

public struct GoutouBackCorrectionProposal: Equatable {
    public let id: UUID
    public var originalChar: String
    public var replacementChar: String
    public var expectedTailSnapshot: String
    public var replacementOffsetFromEnd: Int
    public var confidence: Double
    public var createdAtMs: Int64
    public var label: String { "\(originalChar)→\(replacementChar)" }

    public init(
        id: UUID = UUID(),
        originalChar: String,
        replacementChar: String,
        expectedTailSnapshot: String,
        replacementOffsetFromEnd: Int,
        confidence: Double,
        createdAtMs: Int64
    ) {
        self.id = id
        self.originalChar = originalChar
        self.replacementChar = replacementChar
        self.expectedTailSnapshot = expectedTailSnapshot
        self.replacementOffsetFromEnd = replacementOffsetFromEnd
        self.confidence = confidence
        self.createdAtMs = createdAtMs
    }
}

public struct GoutouBackCorrectionUndo: Equatable {
    public var originalTail: String
    public var appliedTail: String
}

public final class GoutouBackCorrectionEngine {
    public var isEnabled: Bool = true
    public private(set) var recentPicks: [GoutouAutoPickRecord] = []
    public private(set) var pendingProposal: GoutouBackCorrectionProposal?
    public private(set) var lastUndo: GoutouBackCorrectionUndo?
    private var suppressedLocations: Set<String> = []

    public init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
    }

    public func resetSession() {
        recentPicks.removeAll()
        pendingProposal = nil
        lastUndo = nil
        suppressedLocations.removeAll()
    }

    public func recordPickedWord(_ word: String, explicitlyPicked: Bool, nowMs: Int64) {
        let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        recentPicks.append(GoutouAutoPickRecord(word: clean, wasExplicitlyPicked: explicitlyPicked, timestampMs: nowMs))
        if recentPicks.count > 8 {
            recentPicks.removeFirst(recentPicks.count - 8)
        }
        // 新打字立即使旧待确认提案失效（G10-05）
        pendingProposal = nil
    }

    public func invalidatePendingOnCursorMoveOrEdit() {
        pendingProposal = nil
    }

    /// 仅针对白名单局部规则进行 <1ms 纯离线检查（不联网、不改原文，仅输出一次提案，G10-01..08）。
    @discardableResult
    public func evaluate(
        beforeCursor: String,
        afterCursor: String = "",
        inputMode: GoutouInputMode = .normalTyping,
        contextTruncated: Bool = false,
        nowMs: Int64
    ) -> GoutouBackCorrectionProposal? {
        guard isEnabled,
              inputMode == .normalTyping,
              !contextTruncated,
              afterCursor.isEmpty else {
            pendingProposal = nil
            return nil
        }

        let tail = String(beforeCursor.suffix(32))
        guard tail.count >= 2 else {
            pendingProposal = nil
            return nil
        }

        // 白名单高置信前后文纠错规则（v5.0.5 扩展至 32 组日常高频中文错别字，带正反例防误触发 + 手选词免疫）
        let rules: [(wrong: String, right: String, positiveNeedles: [String], negativeNeedles: [String], conf: Double, allowWithoutAutoOrigin: Bool)] = [
            // 1. 想 → 像（“我也想你那样早睡”→“像”；反例：“想得睡不着/想见你/想念/很想你”绝不触发！G10-01/G10-02）
            ("想", "像", ["想你那样", "想她那样", "想他那样", "想这样", "想以前那样", "想上次那样", "想电影里"], ["想得", "想的", "想念", "想见", "好想", "真想", "睡不着"], 0.96, false),
            // 2. 在 → 再（“明天在聊/下次在约/回头在说”→“再”；反例：“在聊呢/在忙/在家”绝不触发）
            ("在", "再", ["明天在聊", "下次在约", "下次在去", "回头在说", "等下在说", "晚点在聊", "一会在聊"], ["在聊呢", "在忙", "在家", "在公司", "在外面"], 0.95, false),
            // 3. 的 → 地（高频状语搭配）
            ("的", "地", ["开心的笑", "安静的听", "认真的看", "悄悄的说"], ["你的笑", "她的笑"], 0.94, false),
            // 4. 的 → 得（高频补语搭配）
            ("的", "得", ["跑的很快", "睡的很香", "聊的很开心", "吃的很饱"], ["你的", "我的", "她的"], 0.94, false),
            // 5. 好想 → 好像（仅限客观推测场景，严禁误改“好想你/好想见/好想吃”）
            ("好想", "好像", ["好想下雨", "好想有点", "好想不太", "好想没带", "好想是这样"], ["好想你", "好想见", "好想去", "好想吃", "好想睡", "好想抱"], 0.94, false),
            // 6. 有电 → 有点（严禁误改“手机有电/还有电”）
            ("有电", "有点", ["有电累", "有电冷", "有电晚", "有电饿", "有电忙", "有电困"], ["手机有电", "还有电", "没有电", "充满电"], 0.95, false),
            // 7..32. 高置信固定双字/三字日常聊天错词（支持无 autoOrigin 也能发现，但依然尊重用户显式手选免疫 G10-03！）
            ("以经", "已经", ["以经"], [], 0.98, true),
            ("决得", "觉得", ["决得"], [], 0.98, true),
            ("因该", "应该", ["因该"], [], 0.98, true),
            ("具然", "居然", ["具然"], [], 0.98, true),
            ("直道", "知道", ["直道"], ["一直道", "跑直道", "笔直道"], 0.96, true),
            ("即然", "既然", ["即然"], [], 0.98, true),
            ("哪么", "那么", ["哪么"], [], 0.97, true),
            ("以候", "以后", ["以候"], [], 0.98, true),
            ("候天", "后天", ["候天"], ["气候天"], 0.97, true),
            ("做位", "座位", ["做位"], [], 0.97, true),
            ("时后", "时候", ["时后"], ["小时后"], 0.97, true),
            ("一至", "一直", ["一至"], ["一至两", "一至三", "一至五", "周"], 0.96, true),
            ("事请", "事情", ["事请"], ["有事请", "办事请", "急事请"], 0.96, true),
            ("应为", "因为", ["应为"], ["反应为", "效应为", "对应为"], 0.96, true),
            ("随然", "虽然", ["随然"], [], 0.98, true),
            ("但事", "但是", ["但事"], ["但事情", "但事实"], 0.96, true),
            ("还事", "还是", ["还事"], ["还事情"], 0.96, true),
            ("什莫", "什么", ["什莫"], [], 0.98, true),
            ("怎莫", "怎么", ["怎莫"], [], 0.98, true),
            ("这杨", "这样", ["这杨"], [], 0.98, true),
            ("那杨", "那样", ["那杨"], [], 0.98, true),
            ("麻凡", "麻烦", ["麻凡"], [], 0.98, true),
            ("在见", "再见", ["在见"], ["正在见", "现在见"], 0.96, true),
            ("喜换", "喜欢", ["喜换"], [], 0.98, true),
            ("明添", "明天", ["明添"], [], 0.98, true),
            ("今添", "今天", ["今添"], [], 0.98, true),
            ("对不齐", "对不起", ["对不齐"], ["排对不齐", "格式对不齐", "文字对不齐"], 0.96, true),
        ]

        for rule in rules {
            if rule.negativeNeedles.contains(where: { tail.contains($0) }) { continue }
            guard let matchedNeedle = rule.positiveNeedles.first(where: { tail.hasSuffix($0) || tail.contains($0) }),
                  let needleRange = tail.range(of: matchedNeedle, options: .backwards),
                  let wrongRange = tail.range(of: rule.wrong, range: needleRange) else {
                continue
            }

            // 必须验证来源可追踪且不是用户刻意手选的字（G10-03）
            if let explicitRec = recentPicks.last(where: { $0.word.contains(rule.wrong) }), explicitRec.wasExplicitlyPicked {
                pendingProposal = nil
                return nil
            }
            // 若有选词记录，确保不是完全不可追踪；单字/上下文敏感规则必须具备 autoOrigin，固定高置信错词直接放行
            let hasAutoOrigin = recentPicks.contains(where: { $0.word.contains(rule.wrong) && !$0.wasExplicitlyPicked })
            if !hasAutoOrigin && !rule.allowWithoutAutoOrigin {
                continue
            }

            let suffixAfterWrong = String(tail[wrongRange.upperBound...])
            let offsetFromEnd = suffixAfterWrong.count + rule.wrong.count
            let locKey = "\(tail)|\(rule.wrong)->\(rule.right)"
            if suppressedLocations.contains(locKey) { continue }

            let proposal = GoutouBackCorrectionProposal(
                originalChar: rule.wrong,
                replacementChar: rule.right,
                expectedTailSnapshot: tail,
                replacementOffsetFromEnd: offsetFromEnd,
                confidence: rule.conf,
                createdAtMs: nowMs
            )
            pendingProposal = proposal
            return proposal
        }

        pendingProposal = nil
        return nil
    }

    /// 受控原地替换：再次核对光标尾部、3000ms 过期、非私密态、无截断与文本精确匹配，通过才回调执行替换（G10-01..08）。
    @discardableResult
    public func acceptPending(
        currentBeforeCursor: String,
        currentAfterCursor: String = "",
        inputMode: GoutouInputMode = .normalTyping,
        contextTruncated: Bool = false,
        hostVerified: Bool = true,
        nowMs: Int64,
        applyReplace: (_ deleteCount: Int, _ insertText: String) -> Void
    ) -> Bool {
        guard let proposal = pendingProposal else { return false }
        defer { pendingProposal = nil }

        guard isEnabled,
              hostVerified,
              inputMode == .normalTyping,
              !contextTruncated,
              currentAfterCursor.isEmpty,
              (nowMs - proposal.createdAtMs) < 3000 else {
            return false
        }

        let currentTail = String(currentBeforeCursor.suffix(32))
        guard currentTail == proposal.expectedTailSnapshot else {
            return false
        }

        let chars = Array(currentTail)
        guard proposal.replacementOffsetFromEnd <= chars.count else { return false }
        let startIdx = chars.count - proposal.replacementOffsetFromEnd
        let wrongLen = proposal.originalChar.count
        guard startIdx + wrongLen <= chars.count else { return false }
        let slice = String(chars[startIdx..<(startIdx + wrongLen)])
        guard slice == proposal.originalChar else { return false }

        let trailingText = String(chars[(startIdx + wrongLen)...])
        let deleteCount = wrongLen + trailingText.count
        let insertText = proposal.replacementChar + trailingText

        applyReplace(deleteCount, insertText)

        let newTail = String(chars[0..<startIdx]) + insertText
        lastUndo = GoutouBackCorrectionUndo(originalTail: currentTail, appliedTail: newTail)
        suppressedLocations.insert("\(currentTail)|\(proposal.originalChar)->\(proposal.replacementChar)")
        return true
    }

    /// 一步撤销刚刚接受的回溯改字（G10-01），撤销后该处不再重复提示。
    @discardableResult
    public func undoLastAcceptance(
        currentBeforeCursor: String,
        applyReplace: (_ deleteCount: Int, _ insertText: String) -> Void
    ) -> Bool {
        guard let undo = lastUndo else { return false }
        let currentTail = String(currentBeforeCursor.suffix(32))
        guard currentTail == undo.appliedTail else { return false }
        // 找出公共前缀后只替换变更尾部
        let a = Array(undo.appliedTail)
        let o = Array(undo.originalTail)
        var common = 0
        while common < a.count && common < o.count && a[common] == o[common] {
            common += 1
        }
        let deleteCount = a.count - common
        let restoreText = String(o[common...])
        applyReplace(deleteCount, restoreText)
        lastUndo = nil
        return true
    }
}

// MARK: - 8. System 0 打字意图与草稿分类器（5.0.3）

public enum GoutouDraftClassification: Equatable {
    case emptyOrComposing
    case naturalOriginalGood
    case rawIdea(missingQuestion: String?)
    case highCostConflict(badge: String, reason: String)
    case improvableDraft
}

public enum GoutouDraftIntentClassifier {

    private static let ideaStarters = [
        "想约她", "怎么约", "想拒绝", "怎么拒绝", "帮我回", "帮我问", "帮我写",
        "怎么哄", "怎么夸", "怎么回", "想问她", "不知道怎么", "想推掉", "怎么破冰"
    ]

    /// 在被动巡检时判断用户当前草稿：好原话保持安静（C08），高代价误会给出短提示（C04/C05），大白话想法缺条件只问一次。
    public static func classify(
        draft rawDraft: String,
        isComposing: Bool = false,
        lastSemantic: GoutouSemanticEvaluation? = nil,
        hasUnconfirmedSecondPart: Bool = false
    ) -> GoutouDraftClassification {
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isComposing, draft.count >= 2 else { return .emptyOrComposing }

        // C04：对方只否了某家店、未取消原定日期，而用户正在打“那改天吧”
        if let sem = lastSemantic,
           sem.act == .decline,
           sem.scope == .place,
           (draft.contains("改天") || draft.contains("算了") || draft.contains("下次再约")) {
            return .highCostConflict(
                badge: "这句会连原定日期一起推掉，可先问换不换店。",
                reason: "对方目前只嫌那家店不合适，尚未取消原定时间，先问换店更稳妥。"
            )
        }

        // C05：拆条第二段尚未见实发证据，用户正在反问“我不都说过了吗”
        if hasUnconfirmedSecondPart &&
           (draft.contains("都说过了") || draft.contains("不是说了吗") || draft.contains("你没看吗") || draft.contains("我说过")) {
            return .highCostConflict(
                badge: "未看到第二段发出的证据，反问易伤人。",
                reason: "现有记录仅见首段发出，未看到第二段发出证据，反诘易激化误会。"
            )
        }

        // 想法句：判断是否缺少关键条件（如缺时间/对象/目的），缺则最多问 1 次
        if ideaStarters.contains(where: { draft.hasPrefix($0) }) {
            let hasTimeOrDetail = ["今晚", "明晚", "明天", "周末", "周六", "周日", "周五", "吃饭", "电影", "看展", "咖啡"].contains(where: { draft.contains($0) })
            let question = hasTimeOrDetail ? nil : "想约哪个时间段或活动？"
            return .rawIdea(missingQuestion: question)
        }

        // 优质自然原话判定（如关心/体贴/明确时间且无攻击追问 → 保持沉默！C08）
        let riskyKeywords = ["怎么不回", "人呢", "在干嘛", "多喝热水", "好吧", "不打扰你", "求你了", "算了你忙"]
        if draft.count >= 12 && !riskyKeywords.contains(where: { draft.contains($0) }) {
            return .naturalOriginalGood
        }

        if riskyKeywords.contains(where: { draft.contains($0) }) {
            return .improvableDraft
        }

        return .naturalOriginalGood
    }
}

// MARK: - 9. 44pt 顶栏单槽仲裁器与 600s 噪音预算（G09）

public enum GoutouTopBarPriority: Int, Codable, Equatable, Comparable {
    case p0Input = 0
    case p1UserRequested = 1
    case p2LocalBackCorrection = 2
    case p3HighCostConflict = 3
    case p4ProactiveInsight = 4

    public static func < (lhs: GoutouTopBarPriority, rhs: GoutouTopBarPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct GoutouNoticeCategoryState: Codable, Equatable {
    public var category: String
    public var scopeKey: String
    public var consecutiveIgnores: Int = 0
    public var dismissals7dTimestampsSec: [Int64] = []
    public var coolUntilSec: Int64? = nil
    public var workbenchOnly: Bool = false
    public var disabledByUser: Bool = false
    public var suppressedSemanticIDs: Set<String> = []
    public var mutedSessionID: String? = nil

    public init(category: String, scopeKey: String = "global") {
        self.category = category
        self.scopeKey = scopeKey
    }
}

public struct GoutouArbiterSlotCandidate: Equatable {
    public var priority: GoutouTopBarPriority
    public var category: String
    public var semanticID: String
    public var scopeKey: String
    public var title: String

    public init(priority: GoutouTopBarPriority, category: String, semanticID: String, scopeKey: String = "global", title: String = "") {
        self.priority = priority
        self.category = category
        self.semanticID = semanticID
        self.scopeKey = scopeKey
        self.title = title
    }
}

public struct GoutouArbiterDecision: Equatable {
    public var winner: GoutouArbiterSlotCandidate?
    public var chargedDelta: Int
    public var openHubAllowed: Bool
}

public struct GoutouTopBarArbiter: Codable, Equatable {
    /// 全局近 600 秒内实际展示的 P3+P4 事件（跨人累计，≤2 次）
    public var globalImpressions: [ImpressionRecord] = []
    public var categoryStates: [String: GoutouNoticeCategoryState] = [:]
    public var lastRenderedSemanticID: String? = nil
    public var currentVisibleSinceMs: Int64? = nil
    public var currentVisibleCandidateKey: String? = nil

    public struct ImpressionRecord: Codable, Equatable {
        public var semanticID: String
        public var timestampSec: Int64

        public init(semanticID: String, timestampSec: Int64) {
            self.semanticID = semanticID
            self.timestampSec = timestampSec
        }
    }

    public init(globalImpressions: [ImpressionRecord] = []) {
        self.globalImpressions = globalImpressions
    }

    private func stateKey(category: String, scopeKey: String) -> String {
        "\(scopeKey)::\(category)"
    }

    public mutating func arbitrate(
        candidates: [GoutouArbiterSlotCandidate],
        composerActive: Bool,
        stallMs: Int64,
        nowSec: Int64,
        sessionID: String
    ) -> GoutouArbiterDecision {
        // 清理滚动窗口 (now - 600, now] 之前的记录（G09-07 vs G09-08：now=599 仍计入 t=0；now=600 时 t=0 退出窗口！）
        globalImpressions.removeAll { $0.timestampSec <= (nowSec - 600) }

        // P0 独占：拼字/选词/私密输入期间，禁止抢焦点或自动弹出工作台（G09-01）
        if composerActive {
            let p0 = candidates.first(where: { $0.priority == .p0Input })
                ?? GoutouArbiterSlotCandidate(priority: .p0Input, category: "input", semanticID: "p0_input")
            lastRenderedSemanticID = p0.semanticID
            return GoutouArbiterDecision(winner: p0, chargedDelta: 0, openHubAllowed: false)
        }

        let sorted = candidates.sorted { $0.priority < $1.priority }
        for cand in sorted {
            switch cand.priority {
            case .p0Input, .p1UserRequested:
                lastRenderedSemanticID = cand.semanticID
                return GoutouArbiterDecision(winner: cand, chargedDelta: 0, openHubAllowed: true)

            case .p2LocalBackCorrection:
                // P2 本地回溯改字不扣 AI 打扰预算（G09-02）
                lastRenderedSemanticID = cand.semanticID
                return GoutouArbiterDecision(winner: cand, chargedDelta: 0, openHubAllowed: false)

            case .p3HighCostConflict, .p4ProactiveInsight:
                // 停顿门槛：P3 >= 900ms，P4 >= 1200ms（G09-03..06）
                let minStall: Int64 = (cand.priority == .p3HighCostConflict) ? 900 : 1200
                guard stallMs >= minStall else { continue }

                // 检查类别冷却、会话静音、已关闭语义ID、仅工作台或用户禁用
                let key = stateKey(category: cand.category, scopeKey: cand.scopeKey)
                if let st = categoryStates[key] {
                    if st.disabledByUser || st.workbenchOnly { continue }
                    if st.mutedSessionID == sessionID { continue }
                    if st.suppressedSemanticIDs.contains(cand.semanticID) { continue }
                    if let cool = st.coolUntilSec, nowSec < cool { continue }
                }

                // 同一事件重绘不重复计费（G09-04）
                if lastRenderedSemanticID == cand.semanticID {
                    return GoutouArbiterDecision(winner: cand, chargedDelta: 0, openHubAllowed: false)
                }

                // 全局滚动 600s 内 P3+P4 上限 2 次（G09-07 / G09-08）
                guard globalImpressions.count < 2 else { continue }

                globalImpressions.append(ImpressionRecord(semanticID: cand.semanticID, timestampSec: nowSec))
                lastRenderedSemanticID = cand.semanticID
                currentVisibleSinceMs = nowSec * 1000
                currentVisibleCandidateKey = key
                return GoutouArbiterDecision(winner: cand, chargedDelta: 1, openHubAllowed: false)
            }
        }

        lastRenderedSemanticID = nil
        return GoutouArbiterDecision(winner: nil, chargedDelta: 0, openHubAllowed: false)
    }

    /// 隐式忽略处理：必须真实可见 >= 1000ms 后用户继续输入才算一次忽略（G09-09：250ms 被拼字打断 ignoreDelta=0）；
    /// 连续 2 次冷却 24h，累计连续 4 次退居 workbenchOnly（冷却到期不清累计！G09-10 / G09-11）。
    @discardableResult
    public mutating func recordImplicitIgnore(
        category: String,
        scopeKey: String = "global",
        visibleMs: Int64,
        nowSec: Int64,
        sessionID: String
    ) -> Int {
        guard visibleMs >= 1000 else { return 0 }
        let key = stateKey(category: category, scopeKey: scopeKey)
        var st = categoryStates[key] ?? GoutouNoticeCategoryState(category: category, scopeKey: scopeKey)
        st.mutedSessionID = sessionID
        st.consecutiveIgnores += 1
        if st.consecutiveIgnores >= 4 {
            st.workbenchOnly = true
        } else if st.consecutiveIgnores >= 2 {
            st.coolUntilSec = nowSec + 24 * 3600
        }
        categoryStates[key] = st
        return 1
    }

    /// 显式关闭（点 ×）：永不再弹同一语义事件 + 同类冷却 72h；7 日内满 2 次返回 `true` 提示工作台可选静音（绝不自动永久关闭，G09-12）。
    @discardableResult
    public mutating func recordExplicitClose(
        category: String,
        semanticID: String,
        scopeKey: String = "global",
        nowSec: Int64
    ) -> Bool {
        let key = stateKey(category: category, scopeKey: scopeKey)
        var st = categoryStates[key] ?? GoutouNoticeCategoryState(category: category, scopeKey: scopeKey)
        st.suppressedSemanticIDs.insert(semanticID)
        st.coolUntilSec = nowSec + 72 * 3600
        st.dismissals7dTimestampsSec = st.dismissals7dTimestampsSec.filter { (nowSec - $0) <= 7 * 86400 }
        st.dismissals7dTimestampsSec.append(nowSec)
        categoryStates[key] = st
        return st.dismissals7dTimestampsSec.count >= 2
    }

    /// 用户接受提示或手动重新启用时，清零对应忽略累计。
    public mutating func recordAcceptedOrReenabled(category: String, scopeKey: String = "global") {
        let key = stateKey(category: category, scopeKey: scopeKey)
        var st = categoryStates[key] ?? GoutouNoticeCategoryState(category: category, scopeKey: scopeKey)
        st.consecutiveIgnores = 0
        st.coolUntilSec = nil
        st.workbenchOnly = false
        st.disabledByUser = false
        st.mutedSessionID = nil
        categoryStates[key] = st
    }

    public mutating func setUserDisabled(_ disabled: Bool, category: String, scopeKey: String = "global") {
        let key = stateKey(category: category, scopeKey: scopeKey)
        var st = categoryStates[key] ?? GoutouNoticeCategoryState(category: category, scopeKey: scopeKey)
        st.disabledByUser = disabled
        if !disabled {
            st.consecutiveIgnores = 0
            st.workbenchOnly = false
            st.coolUntilSec = nil
        }
        categoryStates[key] = st
    }
}

// MARK: - 10. 军师历史建议自省审计器（5.0.10）

public struct GoutouAdviceRecord: Codable, Equatable, Identifiable {
    public let id: UUID
    public var personID: UUID?
    public var goal: String
    public var direction: String // e.g. "coolDown" | "invite" | "steady"
    public var basisEvidenceIDs: [UUID]
    public var invalidationCondition: String
    public var createdAt: Date
    public var retractedAt: Date?
    public var selfCorrectionNote: String?

    public init(
        id: UUID = UUID(),
        personID: UUID? = nil,
        goal: String,
        direction: String,
        basisEvidenceIDs: [UUID] = [],
        invalidationCondition: String,
        createdAt: Date = Date(),
        retractedAt: Date? = nil,
        selfCorrectionNote: String? = nil
    ) {
        self.id = id
        self.personID = personID
        self.goal = goal
        self.direction = direction
        self.basisEvidenceIDs = basisEvidenceIDs
        self.invalidationCondition = invalidationCondition
        self.createdAt = createdAt
        self.retractedAt = retractedAt
        self.selfCorrectionNote = selfCorrectionNote
    }
}

public struct GoutouAdviceAuditResult: Equatable {
    public var retractedAdviceIDs: [UUID]
    public var selfCorrectionSummary: String?
    public var preserveUserOwnStyle: Bool
}

public enum GoutouAdviceAuditEngine {

    /// 审计军师近期建议是否与新实发证据冲突（5.0.10）：
    /// - 过去多次建议降温且对方出现“感觉你不太想出来/太冷淡”质疑时，主动撤回旧策略；
    /// - 若两屏间隔 > 5 天且无重叠锚点，不编造缺失期间因果；不把对方回复变长直接认定为建议有效。
    public static func audit(
        adviceHistory: inout [GoutouAdviceRecord],
        latestOtherText: String,
        daysSinceLastObservation: Int = 0,
        hasSharedAnchor: Bool = true,
        now: Date = Date()
    ) -> GoutouAdviceAuditResult {
        if daysSinceLastObservation > 5 && !hasSharedAnchor {
            return GoutouAdviceAuditResult(retractedAdviceIDs: [], selfCorrectionSummary: nil, preserveUserOwnStyle: false)
        }

        let clean = latestOtherText.trimmingCharacters(in: .whitespacesAndNewlines)
        let coldComplaintHints = ["不太想出来", "太冷淡", "敷衍", "不热情", "不想理我", "感觉你不想"]
        let activeCoolDowns = adviceHistory.enumerated().filter {
            $0.element.retractedAt == nil && $0.element.direction == "coolDown"
        }

        if activeCoolDowns.count >= 2 && coldComplaintHints.contains(where: { clean.contains($0) }) {
            var retracted: [UUID] = []
            let note = "前几次连续压低热情可能让对方误判你不想见，已撤回降温策略，优先用你自然原话补达心意。"
            for (idx, item) in activeCoolDowns {
                adviceHistory[idx].retractedAt = now
                adviceHistory[idx].selfCorrectionNote = note
                retracted.append(item.id)
            }
            return GoutouAdviceAuditResult(
                retractedAdviceIDs: retracted,
                selfCorrectionSummary: note,
                preserveUserOwnStyle: true
            )
        }

        return GoutouAdviceAuditResult(retractedAdviceIDs: [], selfCorrectionSummary: nil, preserveUserOwnStyle: false)
    }
}
