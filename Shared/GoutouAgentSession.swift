import Foundation

// MARK: - 狗头军师 v5.0.3 键盘单目标跟进会话与跨进程有限信号契约（纯 Foundation）
//
// 设计原则：
// 1. 主 App 绝不接触键盘内私密目标，只通过 GTSignalBuilder.make 生成不含原文的有限信号 GTAgentSignal；
// 2. 重用现有 GoutouMultiScreenMerger（多屏重叠去重）、GoutouSemanticEvaluator（B1 语义与引用/停联判定）、
//    GoutouDelegation / GoutouDelegationStore / GoutouDelegationArbitrator（跨日单目标与 UUID 强隔离）；
// 3. 严格区分「用户私下交代的目标」「待确认临时预览」「有证据证实的微信进展」；
// 4. 所有持久化变更必须由用户显式 perform 触发；未受信事件绝不擅自改写持久化状态；
// 5. 明确停联立即抑制回复建议，且不因普通下一屏静默解禁；所有卡片字段仅供用户自己查看，永不自动发送。

// MARK: - 1. 兼容接口：信号与构建器

enum GTSignalKind: String, Codable, CaseIterable {
    case confirm
    case reschedule
    case changePlace
    case declinePlan
    case stop
    case unclear
    case none
}

struct GTAgentSignal: Codable, Equatable {
    let kind: GTSignalKind
    let token: String
    let previous: GTSignalKind?
    let reliable: Bool
    let repeated: Bool
    let score: Int?

    init(
        kind: GTSignalKind,
        token: String,
        previous: GTSignalKind?,
        reliable: Bool,
        repeated: Bool,
        score: Int?
    ) {
        self.kind = kind
        self.token = token
        self.previous = previous
        self.reliable = reliable
        self.repeated = repeated
        self.score = score
    }
}

enum GTSignalBuilder {

    // MARK: 兼容入口（严格遵守 v5.0.3 接口签名）

    static func make(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage],
        reliable: Bool,
        score: Int?
    ) -> GTAgentSignal {
        let analysis = analyzeMessages(previous: previous, current: current, reliable: reliable)
        let verifiedScore: Int? = (reliable && !analysis.repeated && !analysis.normalizedCurrent.isEmpty)
            ? score.map { min(100, max(0, $0)) }
            : nil

        let token = makeToken(
            deltaMessages: analysis.deltaMessages.isEmpty ? analysis.normalizedCurrent : analysis.deltaMessages,
            kind: analysis.kind,
            previous: analysis.previousKind,
            reliable: reliable,
            repeated: analysis.repeated
        )

        return GTAgentSignal(
            kind: analysis.kind,
            token: token,
            previous: analysis.previousKind,
            reliable: reliable,
            repeated: analysis.repeated,
            score: verifiedScore
        )
    }

    /// 供主 App 识屏接入大模型有限枚举建议时做本地来源、引用、停联与时序复核；
    /// 模型不可用或传 nil 时自动退回纯本地可证实语义判读。
    static func make(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage],
        reliable: Bool,
        score: Int?,
        modelSuggestedKind: GTSignalKind?
    ) -> GTAgentSignal {
        let analysis = analyzeMessages(previous: previous, current: current, reliable: reliable)
        let verifiedScore: Int? = (reliable && !analysis.repeated && !analysis.normalizedCurrent.isEmpty)
            ? score.map { min(100, max(0, $0)) }
            : nil

        var finalKind = analysis.kind
        if reliable,
           !analysis.repeated,
           analysis.hasUnquotedNewOtherMessage,
           let suggested = modelSuggestedKind {
            if analysis.kind == .stop {
                // 本地已核实明确停联，模型绝不可降级覆盖
                finalKind = .stop
            } else if suggested == .stop {
                // 仅在存在非引用对方新消息且文本含明确停联倾向时允许采纳停联，防止模型误判引用语
                if analysis.hasExplicitStopCue {
                    finalKind = .stop
                }
            } else if analysis.kind == .none || analysis.kind == .unclear {
                // 本地未命中固定词表时，可采纳模型有限枚举，但不能越过来源/重复/无对方新消息门禁
                finalKind = suggested
            }
        }

        let token = makeToken(
            deltaMessages: analysis.deltaMessages.isEmpty ? analysis.normalizedCurrent : analysis.deltaMessages,
            kind: finalKind,
            previous: analysis.previousKind,
            reliable: reliable,
            repeated: analysis.repeated
        )

        return GTAgentSignal(
            kind: finalKind,
            token: token,
            previous: analysis.previousKind,
            reliable: reliable,
            repeated: analysis.repeated,
            score: verifiedScore
        )
    }

    /// 生成稳定、跨进程可复现的 16 位小写十六进制匿名事件 ID（不使用进程随机 hashValue，不含原文摘要）。
    static func deterministicHexToken(for canonicalPayload: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x00000100000001b3
        for byte in canonicalPayload.utf8 {
            hash ^= UInt64(byte)
            hash &*= prime
        }
        // SplitMix64 终结扩散，保证微小变化在 64 位空间均匀雪崩
        var z = hash &+ 0x9e3779b97f4a7c15
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z = z ^ (z >> 31)
        return hex16(z)
    }

    // MARK: 内部消息去重与语义判读

    private struct MessageAnalysis {
        let normalizedPrevious: [GoutouChatClipboardMessage]
        let normalizedCurrent: [GoutouChatClipboardMessage]
        let deltaMessages: [GoutouChatClipboardMessage]
        let previousKind: GTSignalKind?
        let kind: GTSignalKind
        let repeated: Bool
        let hasUnquotedNewOtherMessage: Bool
        let hasExplicitStopCue: Bool
    }

    private static let quoteMarkers = [
        "对别人", "听说", "她说", "他说", "别人说", "转述", "截图里说"
    ]

    private static let stopExtraPhrases = [
        "不要联系", "别联系了", "以后别联系", "不用联系了", "别再来找我", "删了吧"
    ]

    private static let changePlaceDirectPhrases = [
        "换一家", "换个地方", "换家店", "换个店", "换别的店", "换别的地方", "不去这家", "不去那家", "这家太远", "那家太远", "这家不好吃", "那家不好吃"
    ]

    private static let rescheduleDirectPhrases = [
        "改天", "换个时间", "换一天", "改期", "改到", "往后推", "推迟", "改约", "下次再约"
    ]

    private static let declinePlanPhrases = [
        "这次先不去", "这次就不去", "这次不约", "这次先不约", "这次先取消", "这次算了不去",
        "就不去了", "先不去了", "先不约了", "就不约了", "这顿先不吃", "饭就不吃了",
        "先不一起吃", "这次没法去", "先取消吧", "取消这次", "这回不去", "不太想去"
    ]

    private static let explicitConfirmPhrases = [
        "那就这么定", "就这么定", "一言为定", "周六见", "周日见", "周五见", "明天见", "今晚见",
        "订好了叫我", "就这家吧", "没问题周六", "周六晚上可以", "周日下午可以", "可以呀到时候见",
        "到时候见", "说定了", "不见不散", "按这个时间"
    ]

    private static let unclearPlanPhrases = [
        "到时候再看", "再说吧", "看情况", "不好说", "回头再看", "不一定", "还不确定", "晚点再说", "看当天"
    ]

    private static let planQuestionHints = [
        "见", "点", "周", "明天", "今晚", "去", "吃", "看展", "喝", "南门", "咖啡", "地铁", "约", "晚饭", "午饭", "店", "火锅", "日料", "餐厅"
    ]

    private static func analyzeMessages(
        previous: [GoutouChatClipboardMessage],
        current: [GoutouChatClipboardMessage],
        reliable: Bool
    ) -> MessageAnalysis {
        let normPrev = normalizeMessages(previous)
        let normCurr = normalizeMessages(current)

        let prevKind: GTSignalKind? = normPrev.isEmpty
            ? nil
            : classifyMessageStream(messages: normPrev, priorContext: [], reliableSpeaker: true).kind

        guard !normCurr.isEmpty else {
            return MessageAnalysis(
                normalizedPrevious: normPrev,
                normalizedCurrent: normCurr,
                deltaMessages: [],
                previousKind: prevKind,
                kind: .none,
                repeated: false,
                hasUnquotedNewOtherMessage: false,
                hasExplicitStopCue: false
            )
        }

        // 复用 GoutouMultiScreenMerger 做跨屏尾首重叠消除
        let prevItems = normPrev.map {
            GoutouScreenMessageItem(
                role: $0.role == .me ? .me : .other,
                text: $0.text,
                reliableSpeaker: true
            )
        }
        let currItems = normCurr.map {
            GoutouScreenMessageItem(
                role: $0.role == .me ? .me : .other,
                text: $0.text,
                reliableSpeaker: reliable
            )
        }
        let mergeResult = GoutouMultiScreenMerger.merge(previous: prevItems, incoming: currItems)

        // 同屏重复 / 上滑回看旧片段：明确标为 repeated，不产生新增量
        if mergeResult.distinctTurn == .no || containsContiguousSubsequence(haystack: normPrev, needle: normCurr) {
            return MessageAnalysis(
                normalizedPrevious: normPrev,
                normalizedCurrent: normCurr,
                deltaMessages: [],
                previousKind: prevKind,
                kind: .none,
                repeated: true,
                hasUnquotedNewOtherMessage: false,
                hasExplicitStopCue: false
            )
        }

        let delta: [GoutouChatClipboardMessage]
        let priorContext: [GoutouChatClipboardMessage]
        switch mergeResult.distinctTurn {
        case .yes:
            delta = mergeResult.newlyAppended.map {
                GoutouChatClipboardMessage(role: $0.role == .me ? .me : .other, text: $0.text)
            }
            priorContext = normPrev
        case .unknown:
            // 无重叠的新一屏（例如跨天新对话）：不借用 normPrev 当上文，防止无锚点短词「好」误绑旧问题
            delta = normCurr
            priorContext = []
        case .no:
            delta = []
            priorContext = normPrev
        }

        guard !delta.isEmpty else {
            return MessageAnalysis(
                normalizedPrevious: normPrev,
                normalizedCurrent: normCurr,
                deltaMessages: [],
                previousKind: prevKind,
                kind: .none,
                repeated: true,
                hasUnquotedNewOtherMessage: false,
                hasExplicitStopCue: false
            )
        }

        // 不可信 OCR / 说话人归属未核实：不推断任何肯定/改期/停联，统一按 .unclear 保守处理
        if !reliable {
            let hasAnyOther = delta.contains { $0.role == .other }
            return MessageAnalysis(
                normalizedPrevious: normPrev,
                normalizedCurrent: normCurr,
                deltaMessages: delta,
                previousKind: prevKind,
                kind: hasAnyOther ? .unclear : .none,
                repeated: false,
                hasUnquotedNewOtherMessage: false,
                hasExplicitStopCue: false
            )
        }

        let streamResult = classifyMessageStream(messages: delta, priorContext: priorContext, reliableSpeaker: true)
        return MessageAnalysis(
            normalizedPrevious: normPrev,
            normalizedCurrent: normCurr,
            deltaMessages: delta,
            previousKind: prevKind,
            kind: streamResult.kind,
            repeated: false,
            hasUnquotedNewOtherMessage: streamResult.hasUnquotedOther,
            hasExplicitStopCue: streamResult.hasExplicitStopCue
        )
    }

    private struct StreamClassification {
        let kind: GTSignalKind
        let hasUnquotedOther: Bool
        let hasExplicitStopCue: Bool
    }

    private static func classifyMessageStream(
        messages: [GoutouChatClipboardMessage],
        priorContext: [GoutouChatClipboardMessage],
        reliableSpeaker: Bool
    ) -> StreamClassification {
        var lastPriorMessage: String? = priorContext.last?.text
        var perMessageKinds: [GTSignalKind] = []
        var hasUnquotedOther = false
        var hasExplicitStopCue = false

        for msg in messages {
            if msg.role == .me {
                lastPriorMessage = msg.text
                continue
            }

            let quoted = isQuotedSpeech(msg.text)
            if !quoted {
                hasUnquotedOther = true
            }

            let kind = classifyOtherMessage(
                text: msg.text,
                priorMessage: lastPriorMessage,
                isQuoted: quoted,
                reliableSpeaker: reliableSpeaker
            )
            if kind == .stop {
                hasExplicitStopCue = true
            }
            perMessageKinds.append(kind)
            lastPriorMessage = msg.text
        }

        // 1. 任何非引用对方新消息出现明确停联，最高优先级立即拦截
        if perMessageKinds.contains(.stop) {
            return StreamClassification(kind: .stop, hasUnquotedOther: hasUnquotedOther, hasExplicitStopCue: true)
        }

        // 2. 从最新一条往回找最具行动意义的计划变更信号
        for kind in perMessageKinds.reversed() {
            switch kind {
            case .changePlace, .reschedule, .declinePlan, .confirm:
                return StreamClassification(kind: kind, hasUnquotedOther: hasUnquotedOther, hasExplicitStopCue: hasExplicitStopCue)
            default:
                continue
            }
        }

        // 3. 若本轮有明确模糊/待澄清表达，返回 .unclear
        if perMessageKinds.contains(.unclear) {
            return StreamClassification(kind: .unclear, hasUnquotedOther: hasUnquotedOther, hasExplicitStopCue: hasExplicitStopCue)
        }

        return StreamClassification(kind: .none, hasUnquotedOther: hasUnquotedOther, hasExplicitStopCue: hasExplicitStopCue)
    }

    private static func classifyOtherMessage(
        text: String,
        priorMessage: String?,
        isQuoted: Bool,
        reliableSpeaker: Bool
    ) -> GTSignalKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        if isQuoted { return .none }

        // 先走现有 B1 语义内核 GoutouSemanticEvaluator
        let eval = GoutouSemanticEvaluator.evaluate(
            priorMessage: priorMessage,
            incomingMessage: trimmed,
            confirmedTimeAnchor: nil,
            isQuotedOverride: isQuoted,
            reliableSpeaker: reliableSpeaker
        )

        if eval.act == .stop && eval.scope == .contact {
            return .stop
        }
        if stopExtraPhrases.contains(where: { trimmed.contains($0) }) {
            return .stop
        }
        if eval.act == .decline && eval.scope == .place {
            return .changePlace
        }
        if changePlaceDirectPhrases.contains(where: { trimmed.contains($0) }) {
            return .changePlace
        }
        if eval.act == .reschedule {
            return .reschedule
        }
        if rescheduleDirectPhrases.contains(where: { trimmed.contains($0) }) {
            return .reschedule
        }
        if declinePlanPhrases.contains(where: { trimmed.contains($0) }) {
            return .declinePlan
        }
        if eval.act == .confirm && eval.scope == .plan {
            return .confirm
        }
        if explicitConfirmPhrases.contains(where: { trimmed.contains($0) }) {
            return .confirm
        }
        let negationOrPivot = [
            "不行", "不可以", "没空", "不方便", "不去", "算了", "换", "改",
            "但是", "不过", "可是", "别", "不约", "取消", "再看", "再说", "不确定", "不一定"
        ]
        let isQuestionEnding = trimmed.hasSuffix("?") || trimmed.hasSuffix("？") ||
            trimmed.hasSuffix("吗") || trimmed.hasSuffix("吗？") || trimmed.hasSuffix("吗?")
        let positiveConfirmCues = ["没问题", "可以", "好的", "好呀", "好啊", "好嘞", "行啊", "行呀", "定了", "说定了"]
        let meetupNouns = ["见", "吃", "晚饭", "午饭", "约", "咖啡", "看展", "电影", "那家", "这家", "店", "周六", "周日", "周五"]
        if !negationOrPivot.contains(where: { trimmed.contains($0) }),
           !isQuestionEnding,
           positiveConfirmCues.contains(where: { trimmed.contains($0) }) {
            let selfMentionsMeetup = meetupNouns.contains(where: { trimmed.contains($0) }) && !trimmed.contains("开会")
            let priorMentionsPlan = priorMessage.map { p in planQuestionHints.contains(where: { p.contains($0) }) } ?? false
            if selfMentionsMeetup || priorMentionsPlan {
                return .confirm
            }
        }
        if eval.decision == .clarify && eval.freezePlan {
            return .unclear
        }
        if unclearPlanPhrases.contains(where: { trimmed.contains($0) }) {
            return .unclear
        }

        // 若前一句是明确邀约/时间地点问题，而对方只回了含糊短词（如「嗯」「哦」），记为 .unclear 而不是乱判确认或冷淡
        let stripped = trimmed.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
        let ambiguousReplies: Set<String> = ["嗯", "嗯嗯", "哦", "哦哦", "噢", "啊"]
        if ambiguousReplies.contains(stripped),
           let prior = priorMessage,
           planQuestionHints.contains(where: { prior.contains($0) }) {
            return .unclear
        }

        return .none
    }

    private static func isQuotedSpeech(_ text: String) -> Bool {
        let hasQuoteVerb = quoteMarkers.contains(where: { text.contains($0) })
        let hasQuotePunct = text.contains("“") || text.contains("\"") || text.contains("「")
        return hasQuoteVerb && (hasQuotePunct || text.contains("说过") || text.contains("转述"))
    }

    private static func normalizeMessages(_ messages: [GoutouChatClipboardMessage]) -> [GoutouChatClipboardMessage] {
        messages.compactMap { msg in
            let clean = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            return GoutouChatClipboardMessage(role: msg.role, text: clean)
        }
    }

    private static func containsContiguousSubsequence(
        haystack: [GoutouChatClipboardMessage],
        needle: [GoutouChatClipboardMessage]
    ) -> Bool {
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        let limit = haystack.count - needle.count
        for start in 0...limit {
            var matched = true
            for offset in 0..<needle.count {
                if haystack[start + offset] != needle[offset] {
                    matched = false
                    break
                }
            }
            if matched { return true }
        }
        return false
    }

    private static func makeToken(
        deltaMessages: [GoutouChatClipboardMessage],
        kind: GTSignalKind,
        previous: GTSignalKind?,
        reliable: Bool,
        repeated: Bool
    ) -> String {
        var canonical = "gt503|k=\(kind.rawValue)|p=\(previous?.rawValue ?? "-")|r=\(reliable ? 1 : 0)|d=\(repeated ? 1 : 0)|n=\(deltaMessages.count)"
        for msg in deltaMessages {
            let role = msg.role.rawValue
            canonical += "|\(role.utf8.count):\(role):\(msg.text.utf8.count):\(msg.text)"
        }
        return deterministicHexToken(for: canonical)
    }

    private static func hex16(_ value: UInt64) -> String {
        let digits: [Character] = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"]
        var out = ""
        out.reserveCapacity(16)
        for shift in stride(from: 60, through: 0, by: -4) {
            let nibble = Int((value >> UInt64(shift)) & 0x0f)
            out.append(digits[nibble])
        }
        return out
    }
}

// MARK: - 2. 兼容接口：目标动作、展示卡片与按人会话状态机

enum GTGoalAction: String, Codable, Equatable, CaseIterable {
    case accept
    case undo
    case pause
    case resume
    case done
    case stop
    case forget
}

struct GTGoalCard: Equatable {
    let title: String
    let change: String
    let basis: String
    let next: String
    let actions: [GTGoalAction]
}

struct GTGoalSession {

    // MARK: 常量配置

    static let defaultGoalTTL: TimeInterval = 7 * 24 * 3600
    private static let storageKey = "goutou.agent.goal_session.v503"
    private static let maxHandledTokensPerPerson = 64
    private static let maxUndoDepth = 8

    // MARK: 持久化数据模型

    private enum PlanStage: String, Codable, Equatable {
        case tracking
        case confirmed
        case reschedulePending
        case venuePending
        case declined
        case paused
        case done
        case stopped
        case expired
    }

    private struct GoalSnapshot: Codable, Equatable {
        var existed: Bool
        var delegation: GoutouDelegation?
        var stage: PlanStage
        var pausedFromStage: PlanStage?
        var timeConfirmed: Bool
        var lastAcceptedKind: GTSignalKind?
        var lastAcceptedBasis: String
        var lastScore: Int?
    }

    private struct PersonGoalRecord: Codable, Equatable {
        var personID: UUID
        var delegation: GoutouDelegation?
        var stage: PlanStage
        var pausedFromStage: PlanStage?
        var timeConfirmed: Bool
        var lastAcceptedKind: GTSignalKind?
        var lastAcceptedBasis: String
        var lastScore: Int?
        var handledTokens: [String]
        var undoStack: [GoalSnapshot]

        var hasGoal: Bool {
            delegation != nil
        }

        func snapshot() -> GoalSnapshot {
            GoalSnapshot(
                existed: delegation != nil,
                delegation: delegation,
                stage: stage,
                pausedFromStage: pausedFromStage,
                timeConfirmed: timeConfirmed,
                lastAcceptedKind: lastAcceptedKind,
                lastAcceptedBasis: lastAcceptedBasis,
                lastScore: lastScore
            )
        }
    }

    private struct PersistenceEnvelope: Codable, Equatable {
        var schemaVersion: Int = 1
        var recordsByPersonID: [String: PersonGoalRecord] = [:]
        var delegationStore: GoutouDelegationStore = GoutouDelegationStore()
    }

    private struct PendingProposal: Equatable {
        let goal: String
        let replacesExisting: Bool
    }

    // MARK: 实例状态

    private let defaults: UserDefaults
    private let nowProvider: () -> Date
    private var envelope: PersistenceEnvelope
    private var activePersonID: UUID? = nil

    /// 仅保存在内存中的待确认预览与临时防护，未获显式确认前绝不落盘
    private var pendingProposal: PendingProposal? = nil
    private var pendingSignal: GTAgentSignal? = nil
    private var transientStopSignal: GTAgentSignal? = nil
    private var unboundStopSuppressed: Bool = false
    private var sessionDismissedTokens: [String: Set<String>] = [:]

    // MARK: 初始化（保留文档精确签名 + 确定性时钟重载用于过期测试）

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.nowProvider = Date.init
        self.envelope = Self.loadEnvelope(from: defaults)
    }

    init(defaults: UserDefaults, now: @escaping () -> Date) {
        self.defaults = defaults
        self.nowProvider = now
        self.envelope = Self.loadEnvelope(from: defaults)
    }

    // MARK: 绑定联系人（按 UUID 严格隔离；切人清空未确认临时态；空身份不泄旧档）

    mutating func bind(_ personID: UUID?) {
        if activePersonID == personID {
            // 同一人重复绑定时保留当前待确认预览，不丢失现场；仅在空身份下重新检查持久化无意义
            return
        }
        activePersonID = personID
        pendingProposal = nil
        pendingSignal = nil
        transientStopSignal = nil
        unboundStopSuppressed = false
        envelope = Self.loadEnvelope(from: defaults)
    }

    // MARK: 提出新目标（仅临时预览，必须经 perform(.accept) 显式确认才存）

    mutating func propose(_ goal: String) {
        let clean = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let pid = activePersonID else { return }

        // 已停联态下禁止静默新建跟进，需用户先显式撤销或忘记停联记录
        if isStopped(for: pid) {
            return
        }

        let currentRecord = effectiveRecord(for: pid, at: nowProvider())
        let hasLiveGoal: Bool
        if let rec = currentRecord, rec.hasGoal {
            switch rec.stage {
            case .tracking, .confirmed, .reschedulePending, .venuePending, .paused:
                hasLiveGoal = true
            case .declined, .done, .stopped, .expired:
                hasLiveGoal = false
            }
        } else {
            hasLiveGoal = false
        }

        pendingSignal = nil
        pendingProposal = PendingProposal(goal: clean, replacesExisting: hasLiveGoal)
    }

    // MARK: 接收本轮信号（仅做安全抑制与临时预览；绝不在此处擅自改写持久化状态）

    mutating func observe(_ signal: GTAgentSignal) {
        let now = nowProvider()

        // 1. 未绑定具体身份：绝不读/写任何联系人数据；若是明确停联仅做本轮内存静音保护
        guard let pid = activePersonID else {
            if signal.kind == .stop && !signal.repeated {
                unboundStopSuppressed = true
            }
            return
        }

        let key = pid.uuidString

        // 2. 同屏重复信号不推动状态
        if signal.repeated {
            return
        }

        // 3. 持久去重 + 本会话已撤销令牌去重（同事件不可重做）
        if !signal.token.isEmpty {
            if let persisted = envelope.recordsByPersonID[key],
               persisted.handledTokens.contains(signal.token) {
                return
            }
            if sessionDismissedTokens[key]?.contains(signal.token) == true {
                return
            }
            if pendingSignal?.token == signal.token || transientStopSignal?.token == signal.token {
                return
            }
        }

        // 4. 明确停联：最高优先级立即抑制回复建议，清掉待确认计划；未确认前绝不落盘
        if signal.kind == .stop {
            pendingProposal = nil
            pendingSignal = nil
            transientStopSignal = signal
            return
        }

        // 5. 若已处于停联状态（已落盘或本会话临时停联），普通下一屏绝不静默解禁
        if isStopped(for: pid) {
            return
        }

        // 6. 无意义或信息不明信号不乱判、不推动状态
        if signal.kind == .none || signal.kind == .unclear {
            return
        }

        // 7. 复用 GoutouDelegationArbitrator 核验当前 UUID 存在唯一有效活动委托（自动过滤暂停/终止/过期）
        guard let rec = effectiveRecord(for: pid, at: now), rec.hasGoal else { return }
        switch rec.stage {
        case .paused, .done, .declined, .stopped, .expired:
            return
        case .tracking, .confirmed, .reschedulePending, .venuePending:
            break
        }

        let picked = GoutouDelegationArbitrator.selectSingleRelevant(
            from: envelope.delegationStore.delegations,
            activePersonID: pid,
            now: now
        )
        guard picked.selected != nil else { return }

        // 8. 暂存为待确认预览（不论是否受信，都等用户显式 perform(.accept) 才持久化）
        pendingProposal = nil
        pendingSignal = signal
    }

    // MARK: 执行用户显式动作（唯一允许修改持久化状态的入口）

    mutating func perform(_ action: GTGoalAction) {
        guard let pid = activePersonID else { return }
        let key = pid.uuidString
        let now = nowProvider()

        switch action {
        case .accept:
            if let stopSig = transientStopSignal {
                commitStop(for: pid, signal: stopSig, now: now)
                return
            }
            if let proposal = pendingProposal {
                commitProposal(proposal, for: pid, now: now)
                return
            }
            if let sig = pendingSignal {
                commitSignal(sig, for: pid, now: now)
                return
            }

        case .undo:
            // 优先撤销尚未落盘的临时预览（零落盘副作用）
            if let stopSig = transientStopSignal {
                rememberSessionDismissedToken(stopSig.token, for: key)
                transientStopSignal = nil
                return
            }
            if let sig = pendingSignal {
                rememberSessionDismissedToken(sig.token, for: key)
                pendingSignal = nil
                return
            }
            if pendingProposal != nil {
                pendingProposal = nil
                return
            }
            // 撤销最近一次已接受的持久化变更
            undoPersistedChange(for: pid, now: now)

        case .pause:
            guard var rec = effectiveRecord(for: pid, at: now),
                  let del = rec.delegation,
                  isLiveActiveStage(rec.stage) else { return }
            pushSnapshot(rec.snapshot(), into: &rec)
            rec.pausedFromStage = rec.stage
            rec.stage = .paused
            envelope.delegationStore.setPaused(true, id: del.id, now: now)
            rec.delegation = latestDelegation(id: del.id) ?? del
            envelope.recordsByPersonID[key] = rec
            pendingProposal = nil
            pendingSignal = nil
            persistEnvelope()

        case .resume:
            guard var rec = effectiveRecord(for: pid, at: now),
                  let del = rec.delegation,
                  rec.stage == .paused else { return }
            pushSnapshot(rec.snapshot(), into: &rec)
            let targetStage = rec.pausedFromStage ?? (rec.timeConfirmed ? .confirmed : .tracking)
            rec.stage = targetStage
            rec.pausedFromStage = nil
            envelope.delegationStore.setPaused(false, id: del.id, now: now)
            if var updated = latestDelegation(id: del.id) {
                updated.status = delegationStatus(for: targetStage)
                updated.deadline = now.addingTimeInterval(Self.defaultGoalTTL)
                updated.updatedAt = now
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
            envelope.recordsByPersonID[key] = rec
            persistEnvelope()

        case .done:
            guard var rec = effectiveRecord(for: pid, at: now),
                  let del = rec.delegation,
                  isLiveActiveStage(rec.stage) || rec.stage == .paused else { return }
            pushSnapshot(rec.snapshot(), into: &rec)
            rec.stage = .done
            rec.pausedFromStage = nil
            rec.lastAcceptedBasis = "你已确认这件事办完，本机不再继续跟进"
            envelope.delegationStore.markCompleted(id: del.id, now: now)
            rec.delegation = latestDelegation(id: del.id) ?? del
            envelope.recordsByPersonID[key] = rec
            pendingProposal = nil
            pendingSignal = nil
            persistEnvelope()

        case .stop:
            if let stopSig = transientStopSignal {
                commitStop(for: pid, signal: stopSig, now: now)
                return
            }
            guard let rec = effectiveRecord(for: pid, at: now),
                  rec.hasGoal,
                  rec.stage != .stopped,
                  rec.stage != .expired else { return }
            commitManualStop(for: pid, now: now)

        case .forget:
            pendingProposal = nil
            pendingSignal = nil
            transientStopSignal = nil
            sessionDismissedTokens.removeValue(forKey: key)
            if envelope.recordsByPersonID.removeValue(forKey: key) != nil ||
                envelope.delegationStore.delegations.contains(where: { $0.personID == pid }) {
                envelope.delegationStore.delegations.removeAll { $0.personID == pid }
                persistEnvelope()
            }
        }
    }

    // MARK: 只读视图状态（绝不自动写入微信，卡片按钮严格限定在 actions 内）

    var suppressReplies: Bool {
        guard let pid = activePersonID else {
            return unboundStopSuppressed
        }
        return isStopped(for: pid)
    }

    var card: GTGoalCard? {
        guard let pid = activePersonID else { return nil }
        let now = nowProvider()
        let rec = effectiveRecord(for: pid, at: now)

        // 优先级 1：明确停联临时警告卡片
        if let stopSig = transientStopSignal {
            let basis: String
            if stopSig.reliable {
                basis = "本轮识屏核实到对方明确拒绝继续联系，已先收起建议，不因普通下一屏自动解禁"
            } else {
                basis = "剪贴板通道传来未受信停联信号，已先临时收起建议，确认前不会改写本地记录"
            }
            return GTGoalCard(
                title: "先停手 · 别再发",
                change: "对方明确说了不想再联系，回复建议已立刻收起",
                basis: basis,
                next: "点确认彻底停掉这条跟进；如果是转述别人或误判，点撤销恢复",
                actions: [.accept, .undo]
            )
        }

        // 优先级 2：新建 / 替换目标待确认卡片
        if let proposal = pendingProposal {
            let newShort = compactGoalTitle(proposal.goal)
            if proposal.replacesExisting, let oldGoal = rec?.delegation?.goal {
                let oldShort = compactGoalTitle(oldGoal)
                return GTGoalCard(
                    title: "要换成新目标吗",
                    change: "新目标「\(newShort)」会替换现在的「\(oldShort)」",
                    basis: "同一个人一次只跟一件最重要的事，避免两件事混在一起；点确认前原目标不变",
                    next: "真要换就点确认；想继续原来的点撤销",
                    actions: [.accept, .undo]
                )
            }
            return GTGoalCard(
                title: "确认一下这个目标",
                change: "准备跟进：\(compactSentence(proposal.goal, limit: 36))",
                basis: "这是你刚私下交代的想法，只保存在本机键盘，不等于微信里已经约好",
                next: "点确认我就专门盯着这件事；不想跟了点撤销",
                actions: [.accept, .undo]
            )
        }

        // 优先级 3：本轮识屏变化待确认卡片
        if let sig = pendingSignal, let currentRec = rec, let del = currentRec.delegation {
            return makePendingSignalCard(signal: sig, record: currentRec, delegation: del)
        }

        // 优先级 4：已落盘的当前人目标状态卡片
        guard let currentRec = rec else { return nil }
        return makeSettledCard(record: currentRec)
    }

    // MARK: 内部持久化变更实现

    private mutating func commitProposal(_ proposal: PendingProposal, for pid: UUID, now: Date) {
        let key = pid.uuidString
        var rec = effectiveRecord(for: pid, at: now) ?? PersonGoalRecord(
            personID: pid,
            delegation: nil,
            stage: .tracking,
            pausedFromStage: nil,
            timeConfirmed: false,
            lastAcceptedKind: nil,
            lastAcceptedBasis: "",
            lastScore: nil,
            handledTokens: [],
            undoStack: []
        )

        pushSnapshot(rec.snapshot(), into: &rec)

        // 严格保证按人仅保留一件正在处理的委托，替换时清理该人的旧委托记录
        envelope.delegationStore.delegations.removeAll { $0.personID == pid }

        let extractedAnchor = Self.extractTimeAnchor(from: proposal.goal)
        let newDelegation = GoutouDelegation(
            personID: pid,
            personName: "",
            goal: proposal.goal,
            owner: .me,
            status: .active,
            deadline: now.addingTimeInterval(Self.defaultGoalTTL),
            plannedTimeAnchor: extractedAnchor,
            plannedVenue: nil,
            nextStepSummary: "目标已在本机记下，待微信聊出新进展后主动识屏核实。",
            updatedAt: now,
            rev: 1
        )
        envelope.delegationStore.upsert(newDelegation)

        rec.delegation = newDelegation
        rec.stage = .tracking
        rec.pausedFromStage = nil
        rec.timeConfirmed = false
        rec.lastAcceptedKind = nil
        rec.lastAcceptedBasis = "这是你刚确认记下的个人目标，目前还没有微信记录证实已约好"
        rec.lastScore = nil

        envelope.recordsByPersonID[key] = rec
        pendingProposal = nil
        pendingSignal = nil
        persistEnvelope()
    }

    private mutating func commitSignal(_ signal: GTAgentSignal, for pid: UUID, now: Date) {
        let key = pid.uuidString
        guard var rec = effectiveRecord(for: pid, at: now),
              let del = rec.delegation else {
            pendingSignal = nil
            return
        }

        pushSnapshot(rec.snapshot(), into: &rec)
        appendHandledToken(signal.token, to: &rec)

        let existingAnchor = del.plannedTimeAnchor
        let scoreSuffix: String = (signal.reliable ? signal.score.map { "（本轮核实状态 \($0) 分）" } : nil) ?? ""
        let sourcePrefix = signal.reliable ? "本轮识屏核实" : "你已手动核对并确认本轮预览"

        switch signal.kind {
        case .confirm:
            let resolvedAnchor = existingAnchor ?? (rec.stage == .reschedulePending ? "新约定时间" : "原定时间")
            let eval = GoutouSemanticEvaluation(
                act: .confirm,
                scope: .plan,
                decision: .offer,
                keptTimeAnchor: resolvedAnchor
            )
            envelope.delegationStore.applySemanticUpdate(for: pid, evaluation: eval, now: now)
            if var updated = latestDelegation(id: del.id) {
                updated.plannedTimeAnchor = resolvedAnchor
                updated.deadline = now.addingTimeInterval(Self.defaultGoalTTL)
                updated.updatedAt = now
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
            rec.stage = .confirmed
            rec.timeConfirmed = true
            rec.lastAcceptedKind = .confirm
            rec.lastAcceptedBasis = "\(sourcePrefix)：对方已正面应约\(scoreSuffix)；仅代表聊天里点过头，不等同于已订位或已赴约"
            if signal.reliable, let s = signal.score {
                rec.lastScore = min(100, max(0, s))
            }

        case .reschedule:
            let eval = GoutouSemanticEvaluation(
                act: .reschedule,
                scope: .time,
                decision: .offer,
                confirmedNewTime: false
            )
            envelope.delegationStore.applySemanticUpdate(for: pid, evaluation: eval, now: now)
            if var updated = latestDelegation(id: del.id) {
                // 提出改期不等于已确定：清空旧时间锚点，进入等待新时间确认状态
                updated.plannedTimeAnchor = nil
                updated.status = .awaitingOther
                updated.deadline = now.addingTimeInterval(Self.defaultGoalTTL)
                updated.updatedAt = now
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
            rec.stage = .reschedulePending
            rec.timeConfirmed = false
            rec.lastAcceptedKind = .reschedule
            rec.lastAcceptedBasis = "\(sourcePrefix)：对方提议改期\(scoreSuffix)，目前只是提议，还不算已经重新敲定时间"
            if signal.reliable, let s = signal.score {
                rec.lastScore = min(100, max(0, s))
            }

        case .changePlace:
            let keptAnchor = existingAnchor ?? "原定时间"
            let eval = GoutouSemanticEvaluation(
                act: .decline,
                scope: .place,
                decision: .offer,
                keptTimeAnchor: keptAnchor,
                venueConfirmed: false
            )
            envelope.delegationStore.applySemanticUpdate(for: pid, evaluation: eval, now: now)
            if var updated = latestDelegation(id: del.id) {
                // 换店保留原时间依据，只清空地点重新选店
                updated.plannedTimeAnchor = keptAnchor
                updated.plannedVenue = nil
                updated.status = .preparing
                updated.deadline = now.addingTimeInterval(Self.defaultGoalTTL)
                updated.updatedAt = now
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
            rec.stage = .venuePending
            // 保留先前是否已确认时间的依据（若上轮是 confirm 则依然视为时间已定）
            if signal.previous == .confirm {
                rec.timeConfirmed = true
            }
            rec.lastAcceptedKind = .changePlace
            rec.lastAcceptedBasis = "\(sourcePrefix)：对方只是想换一家店\(scoreSuffix)，先前约好的「\(keptAnchor)」时间依据保留不变"
            if signal.reliable, let s = signal.score {
                rec.lastScore = min(100, max(0, s))
            }

        case .declinePlan:
            if var updated = latestDelegation(id: del.id) {
                updated.status = .retracted
                updated.nextStepSummary = "本次安排已婉拒，未停联。"
                updated.updatedAt = now
                updated.rev += 1
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
            rec.stage = .declined
            rec.timeConfirmed = false
            rec.lastAcceptedKind = .declinePlan
            rec.lastAcceptedBasis = "\(sourcePrefix)：对方婉拒了这次计划\(scoreSuffix)，但没有拒绝联系，可轻松聊回日常"
            if signal.reliable, let s = signal.score {
                rec.lastScore = min(100, max(0, s))
            }

        case .stop:
            commitStop(for: pid, signal: signal, now: now)
            return

        case .unclear, .none:
            pendingSignal = nil
            return
        }

        envelope.recordsByPersonID[key] = rec
        pendingSignal = nil
        persistEnvelope()
    }

    private mutating func commitStop(for pid: UUID, signal: GTAgentSignal, now: Date) {
        let key = pid.uuidString
        var rec = effectiveRecord(for: pid, at: now) ?? PersonGoalRecord(
            personID: pid,
            delegation: nil,
            stage: .stopped,
            pausedFromStage: nil,
            timeConfirmed: false,
            lastAcceptedKind: nil,
            lastAcceptedBasis: "",
            lastScore: nil,
            handledTokens: [],
            undoStack: []
        )

        pushSnapshot(rec.snapshot(), into: &rec)
        appendHandledToken(signal.token, to: &rec)

        let stopEval = GoutouSemanticEvaluation(
            act: .stop,
            scope: .contact,
            decision: .hold,
            blockContact: true,
            freezePlan: true,
            clearQueuedSegments: true
        )

        if let existing = rec.delegation {
            envelope.delegationStore.applySemanticUpdate(for: pid, evaluation: stopEval, now: now)
            if var updated = latestDelegation(id: existing.id) {
                updated.status = .stopped
                updated.updatedAt = now
                envelope.delegationStore.upsert(updated)
                rec.delegation = updated
            }
        } else {
            let stoppedDelegation = GoutouDelegation(
                personID: pid,
                personName: "",
                goal: "已停联保护",
                owner: .me,
                status: .stopped,
                deadline: nil,
                nextStepSummary: "对方明确拒绝联系，已停止所有跟进与建议。",
                updatedAt: now,
                rev: 1
            )
            envelope.delegationStore.upsert(stoppedDelegation)
            rec.delegation = stoppedDelegation
        }

        rec.stage = .stopped
        rec.pausedFromStage = nil
        rec.lastAcceptedKind = .stop
        rec.lastAcceptedBasis = signal.reliable
            ? "已核实并确认对方明确拒绝联系，回复建议保持关闭，不因普通下一屏静默解禁"
            : "你已确认停联保护，回复建议保持关闭，不因普通下一屏静默解禁"

        envelope.recordsByPersonID[key] = rec
        transientStopSignal = nil
        pendingProposal = nil
        pendingSignal = nil
        persistEnvelope()
    }

    private mutating func commitManualStop(for pid: UUID, now: Date) {
        let key = pid.uuidString
        guard var rec = effectiveRecord(for: pid, at: now), let existing = rec.delegation else { return }

        pushSnapshot(rec.snapshot(), into: &rec)
        let stopEval = GoutouSemanticEvaluation(
            act: .stop,
            scope: .contact,
            decision: .hold,
            blockContact: true,
            freezePlan: true,
            clearQueuedSegments: true
        )
        envelope.delegationStore.applySemanticUpdate(for: pid, evaluation: stopEval, now: now)
        if var updated = latestDelegation(id: existing.id) {
            updated.status = .stopped
            updated.updatedAt = now
            envelope.delegationStore.upsert(updated)
            rec.delegation = updated
        }
        rec.stage = .stopped
        rec.pausedFromStage = nil
        rec.lastAcceptedBasis = "你已主动停止对这位联系人的跟进，回复建议保持关闭"

        envelope.recordsByPersonID[key] = rec
        pendingProposal = nil
        pendingSignal = nil
        transientStopSignal = nil
        persistEnvelope()
    }

    private mutating func undoPersistedChange(for pid: UUID, now: Date) {
        let key = pid.uuidString
        guard var rec = envelope.recordsByPersonID[key],
              let previousSnapshot = rec.undoStack.popLast() else { return }

        if !previousSnapshot.existed {
            // 撤回到「尚未建立目标」：移除该人的委托，仅保留 handledTokens 防止同事件重复弹窗
            envelope.delegationStore.delegations.removeAll { $0.personID == pid }
            if rec.handledTokens.isEmpty {
                envelope.recordsByPersonID.removeValue(forKey: key)
            } else {
                rec.delegation = nil
                rec.stage = .tracking
                rec.pausedFromStage = nil
                rec.timeConfirmed = false
                rec.lastAcceptedKind = nil
                rec.lastAcceptedBasis = ""
                rec.lastScore = nil
                envelope.recordsByPersonID[key] = rec
            }
            persistEnvelope()
            return
        }

        rec.delegation = previousSnapshot.delegation
        rec.stage = previousSnapshot.stage
        rec.pausedFromStage = previousSnapshot.pausedFromStage
        rec.timeConfirmed = previousSnapshot.timeConfirmed
        rec.lastAcceptedKind = previousSnapshot.lastAcceptedKind
        rec.lastAcceptedBasis = previousSnapshot.lastAcceptedBasis
        rec.lastScore = previousSnapshot.lastScore

        envelope.delegationStore.delegations.removeAll { $0.personID == pid }
        if var restoredDel = previousSnapshot.delegation {
            restoredDel.updatedAt = now
            restoredDel.rev += 1
            envelope.delegationStore.upsert(restoredDel)
            rec.delegation = restoredDel
        }

        envelope.recordsByPersonID[key] = rec
        persistEnvelope()
    }

    // MARK: 卡片渲染（自然中文微信好友语气，信息清楚且克制）

    private func makePendingSignalCard(
        signal: GTAgentSignal,
        record: PersonGoalRecord,
        delegation: GoutouDelegation
    ) -> GTGoalCard {
        let shortGoal = compactGoalTitle(delegation.goal)
        let scoreSuffix: String = (signal.reliable ? signal.score.map { "（状态 \($0) 分）" } : nil) ?? ""

        switch signal.kind {
        case .confirm:
            let basis = signal.reliable
                ? "本轮识屏核实到对方正面应约\(scoreSuffix)；仅代表微信里应下，不等同于已订位或已赴约"
                : "来自未受信剪贴板的临时预览，确认前不会改写本地记录，请核对微信原文"
            return GTGoalCard(
                title: "对方应约了 · 待确认",
                change: "「\(shortGoal)」这轮看起来已经定下来了",
                basis: basis,
                next: "核对没错就点确认更新进度；觉得不对点撤销保持原样",
                actions: [.accept, .undo]
            )

        case .reschedule:
            let basis = signal.reliable
                ? "本轮识屏识别到改期提议\(scoreSuffix)，按规则提出改期不等于已经重新约好"
                : "来自未受信剪贴板的临时预览，确认前不会改写本地记录，先按未敲定处理"
            return GTGoalCard(
                title: "提议改期 · 还没敲定",
                change: "对方想换个时间，目前只是提议，还不算重新定好",
                basis: basis,
                next: "点确认把时间标成待重定；回两个你方便的时段等对方点头",
                actions: [.accept, .undo]
            )

        case .changePlace:
            let anchor = delegation.plannedTimeAnchor ?? "原定时间"
            let basis: String
            if signal.reliable {
                if signal.previous == .confirm || record.timeConfirmed {
                    basis = "本轮识屏核实对方只是想换店\(scoreSuffix)，上回约好的「\(anchor)」时间依据保留不变"
                } else {
                    basis = "本轮识屏核实对方只否了地点\(scoreSuffix)，保留原定「\(anchor)」时间线索"
                }
            } else {
                basis = "来自未受信剪贴板的临时预览，确认前不会改写本地记录；如属实只需换店，保留「\(anchor)」"
            }
            return GTGoalCard(
                title: "只换店 · 时间不变",
                change: "对方只否了这家店，「\(anchor)」先留着不动",
                basis: basis,
                next: "点确认记成待重选店；挑两家不用排队的备选店发过去就行",
                actions: [.accept, .undo]
            )

        case .declinePlan:
            let basis = signal.reliable
                ? "本轮识屏核实对方只婉拒了这次安排\(scoreSuffix)，并没有说不再联系"
                : "来自未受信剪贴板的临时预览，确认前不会改写本地记录"
            return GTGoalCard(
                title: "这次先不约 · 未停联",
                change: "对方婉拒了这次安排，但没拒绝继续聊天",
                basis: basis,
                next: "点确认收起这次计划，轻松转回日常就行；误判请点撤销",
                actions: [.accept, .undo]
            )

        case .stop:
            return GTGoalCard(
                title: "先停手 · 别再发",
                change: "对方明确提出别再联系，回复建议已立刻收起",
                basis: signal.reliable
                    ? "本轮识屏核实到明确停联，不因普通下一屏静默解禁"
                    : "来自未受信剪贴板的停联信号，已先临时静音，确认前不改写本地记录",
                next: "点确认彻底停掉这条跟进；误判点撤销",
                actions: [.accept, .undo]
            )

        case .unclear, .none:
            return makeSettledCard(record: record) ?? GTGoalCard(
                title: "先按原计划不动",
                change: "刚这屏信息不够明确，暂不改动跟进状态",
                basis: "不明或重复消息不推动进度",
                next: "等有明确新消息时再主动识屏",
                actions: [.pause, .done, .stop]
            )
        }
    }

    private func makeSettledCard(record: PersonGoalRecord) -> GTGoalCard? {
        guard let del = record.delegation else { return nil }
        let shortGoal = compactGoalTitle(del.goal)
        let canUndo = !record.undoStack.isEmpty
        let activeActions: [GTGoalAction] = canUndo
            ? [.undo, .pause, .done, .stop]
            : [.pause, .done, .stop]

        switch record.stage {
        case .tracking:
            return GTGoalCard(
                title: "正在跟进 · \(shortGoal)",
                change: "目标已在本机记下，暂未收到微信新进展",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "这是你的个人打算，目前还没有微信记录证实已约好"
                    : record.lastAcceptedBasis,
                next: "聊出新动向时主动识屏，我再把变化和下一步拆给你看",
                actions: activeActions
            )

        case .confirmed:
            let anchorHint = del.plannedTimeAnchor.map { "（\($0)）" } ?? ""
            return GTGoalCard(
                title: "已约好 · \(shortGoal)",
                change: "对方已应约\(anchorHint)，当前按约定准备即可",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "已核实对方应约，仅记录微信里的口头约定，不代表已订位或已赴约"
                    : record.lastAcceptedBasis,
                next: "有换店或改期再识屏；办完后点完成收口",
                actions: activeActions
            )

        case .reschedulePending:
            return GTGoalCard(
                title: "改期中 · 还没敲定",
                change: "「\(shortGoal)」正在重新商量时间，新时间尚未确定",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "对方仅提出了改期，按规则还不算已约好"
                    : record.lastAcceptedBasis,
                next: "给出一两个你方便的时段，等对方明确点头后再识屏确认",
                actions: activeActions
            )

        case .venuePending:
            let anchor = del.plannedTimeAnchor ?? "原定时间"
            return GTGoalCard(
                title: "待换店 · \(anchor)不变",
                change: "「\(shortGoal)」保留\(anchor)，只需另选一家店",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "对方仅否了原地点，先前时间依据保留，没取消整次见面"
                    : record.lastAcceptedBasis,
                next: "挑一两家合适的新店发过去，别顺手退掉原定时间",
                actions: activeActions
            )

        case .declined:
            return GTGoalCard(
                title: "本次计划已搁置",
                change: "「\(shortGoal)」这次先不约了，但没停联",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "仅本次安排未成，对方未拒绝正常聊天"
                    : record.lastAcceptedBasis,
                next: "不用追问这次计划，自然聊日常就行；想清理点忘记",
                actions: canUndo ? [.undo, .forget] : [.forget]
            )

        case .paused:
            return GTGoalCard(
                title: "已暂停 · \(shortGoal)",
                change: "这条跟进暂时按下了暂停，普通识屏不会乱改它",
                basis: "你主动暂停了跟进，原有进度和依据都完整留在本机",
                next: "想接着跟点恢复；已经结束就点完成或忘记",
                actions: canUndo ? [.resume, .undo, .done, .forget] : [.resume, .done, .forget]
            )

        case .done:
            return GTGoalCard(
                title: "已完成 · \(shortGoal)",
                change: "这件事已经收尾，不再继续追着跟进",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "你已确认完成，本机停止后续推进"
                    : record.lastAcceptedBasis,
                next: "可以点忘记清空记录，或者直接交代下一件新事",
                actions: canUndo ? [.undo, .forget] : [.forget]
            )

        case .stopped:
            return GTGoalCard(
                title: "已停联 · 不再打扰",
                change: "已停止对这位联系人的跟进，回复建议保持关闭",
                basis: record.lastAcceptedBasis.isEmpty
                    ? "已确认停联保护，不因普通下一屏静默解禁"
                    : record.lastAcceptedBasis,
                next: "尊重边界不再发消息；若是误操作点撤销，彻底清除点忘记",
                actions: canUndo ? [.undo, .forget] : [.forget]
            )

        case .expired:
            return GTGoalCard(
                title: "跟进已过期 · \(shortGoal)",
                change: "已经超过跟进期限，已停止拿旧计划硬套现在的新对话",
                basis: "原目标已过有效期，本机不再自动沿用过期约定",
                next: "点忘记清理掉，或者直接重新交代一个新目标",
                actions: [.forget]
            )
        }
    }

    // MARK: 辅助工具

    private func effectiveRecord(for pid: UUID, at now: Date) -> PersonGoalRecord? {
        guard var rec = envelope.recordsByPersonID[pid.uuidString] else { return nil }
        guard rec.hasGoal else { return rec }

        // 停联保护永不因超时自动解禁；完成/婉拒/已过期维持原样
        if isLiveActiveStage(rec.stage) || rec.stage == .paused {
            if let ddl = rec.delegation?.deadline, ddl <= now {
                rec.stage = .expired
                rec.delegation?.status = .expired
            }
        }
        return rec
    }

    private func isStopped(for pid: UUID) -> Bool {
        if transientStopSignal != nil {
            return true
        }
        return envelope.recordsByPersonID[pid.uuidString]?.stage == .stopped
    }

    private func isLiveActiveStage(_ stage: PlanStage) -> Bool {
        switch stage {
        case .tracking, .confirmed, .reschedulePending, .venuePending:
            return true
        case .declined, .paused, .done, .stopped, .expired:
            return false
        }
    }

    private func delegationStatus(for stage: PlanStage) -> GoutouDelegationStatus {
        switch stage {
        case .tracking, .confirmed: return .active
        case .reschedulePending: return .awaitingOther
        case .venuePending: return .preparing
        case .declined: return .retracted
        case .paused: return .paused
        case .done: return .completed
        case .stopped: return .stopped
        case .expired: return .expired
        }
    }

    private func latestDelegation(id: UUID) -> GoutouDelegation? {
        envelope.delegationStore.delegations.first { $0.id == id }
    }

    private func pushSnapshot(_ snapshot: GoalSnapshot, into record: inout PersonGoalRecord) {
        record.undoStack.append(snapshot)
        if record.undoStack.count > Self.maxUndoDepth {
            record.undoStack.removeFirst(record.undoStack.count - Self.maxUndoDepth)
        }
    }

    private func appendHandledToken(_ token: String, to record: inout PersonGoalRecord) {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !record.handledTokens.contains(clean) else { return }
        record.handledTokens.append(clean)
        if record.handledTokens.count > Self.maxHandledTokensPerPerson {
            record.handledTokens.removeFirst(record.handledTokens.count - Self.maxHandledTokensPerPerson)
        }
    }

    private mutating func rememberSessionDismissedToken(_ token: String, for personKey: String) {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var set = sessionDismissedTokens[personKey] ?? []
        set.insert(clean)
        sessionDismissedTokens[personKey] = set
    }

    private func compactGoalTitle(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadPrefixes = ["帮我跟进一下", "帮我跟进", "帮我盯着", "帮我记一下", "帮我记下", "帮我记住", "请帮我跟进"]
        for prefix in leadPrefixes where text.hasPrefix(prefix) {
            let rest = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty {
                text = rest
                break
            }
        }
        if let clause = text.components(separatedBy: CharacterSet(charactersIn: "，,。；;！!？?\n")).first,
           !clause.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return compactSentence(text, limit: 14)
    }

    private func compactSentence(_ raw: String, limit: Int) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > limit, limit > 1 else { return clean }
        return String(clean.prefix(limit - 1)) + "…"
    }

    private static func extractTimeAnchor(from text: String) -> String? {
        let patterns: [(String, String)] = [
            ("周六晚", "周六晚"), ("周六的晚饭", "周六晚"), ("周六下午", "周六下午"), ("周六中午", "周六中午"), ("周六", "周六"),
            ("周日晚", "周日晚"), ("周日的晚饭", "周日晚"), ("周日下午", "周日下午"), ("周日中午", "周日中午"), ("周日", "周日"),
            ("周五晚", "周五晚"), ("周五的晚饭", "周五晚"), ("周五下午", "周五下午"), ("周五", "周五"),
            ("明天晚", "明晚"), ("明晚", "明晚"), ("明天下午", "明天下午"), ("明天中午", "明天中午"), ("明天", "明天"),
            ("今晚", "今晚"), ("今天晚", "今晚"), ("后天", "后天"),
            ("本周末", "本周末"), ("周末", "周末"), ("下周", "下周")
        ]
        for (needle, label) in patterns where text.contains(needle) {
            return label
        }
        return nil
    }

    // MARK: 持久化读写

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

    private static func loadEnvelope(from defaults: UserDefaults) -> PersistenceEnvelope {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? decoder.decode(PersistenceEnvelope.self, from: data) else {
            return PersistenceEnvelope()
        }
        return decoded
    }

    private func persistEnvelope() {
        if let data = try? Self.encoder.encode(envelope) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
