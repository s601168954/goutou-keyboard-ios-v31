import Foundation

// MARK: - 狗头军师 v5.0.4 · 键盘原生多步 ReAct 智能体、第三条路约束求解与军师自省引擎（纯 Foundation，0 UIKit）
//
// 核心能力：
// 1. GTAgentInsightCapsule：严格白名单、零私密原文的跨进程智囊洞察胶囊（潜台词枚举 + 结构化约束 + 第三条路 + 军师翻车自省 + 安全共享梗）；
// 2. GTInsightSynthesizer：主 App 识屏同轮零额外请求融合 GoutouConstraintSolver + GoutouAdviceAuditEngine + GoutouDivergenceAnalyzer + GoutouSharedMemoryGuard；
// 3. GoutouKeyboardReActEngine：键盘内多步自主工具调用（inspectContext / recallMemory / searchRealWorld / solveConstraints / auditAndVetReply），
//    支持实时思考轨迹展示、发前硬约束自动质检、离线全本地执行与在线多步综合，严格服从停联熔断与私密隔离红线。

// MARK: - 1. 跨进程白名单智囊洞察胶囊

enum GTSubtextIntent: String, Codable, Equatable, CaseIterable {
    case genuineInterest
    case playfulTest
    case politeBuffer
    case boundaryWarning
    case busyNotCold
    case hiddenComplaint
    case logisticFriction
    case neutral

    var badgeTitle: String {
        switch self {
        case .genuineInterest: return "真心有兴致"
        case .playfulTest: return "轻推拉试探"
        case .politeBuffer: return "礼貌留缓冲"
        case .boundaryWarning: return "边界预警"
        case .busyNotCold: return "真忙非冷淡"
        case .hiddenComplaint: return "藏着小委屈"
        case .logisticFriction: return "时间地点撞车"
        case .neutral: return "常态平稳"
        }
    }

    static func parse(_ raw: Any?) -> GTSubtextIntent? {
        guard let str = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else {
            return nil
        }
        if let exact = GTSubtextIntent(rawValue: str) { return exact }
        switch str.lowercased() {
        case "genuine_interest", "genuineinterest", "interest": return .genuineInterest
        case "playful_test", "playfultest", "test": return .playfulTest
        case "polite_buffer", "politebuffer", "buffer": return .politeBuffer
        case "boundary_warning", "boundarywarning", "boundary": return .boundaryWarning
        case "busy_not_cold", "busynotcold", "busy": return .busyNotCold
        case "hidden_complaint", "hiddencomplaint", "complaint": return .hiddenComplaint
        case "logistic_friction", "logisticfriction", "friction": return .logisticFriction
        case "neutral": return .neutral
        default: return nil
        }
    }
}

struct GTPlanConstraintSummary: Codable, Equatable {
    let dimension: String // "time" | "place" | "diet" | "budget" | "energy" | "topic"
    let label: String
    let isHard: Bool
    /// v5.0.5：泛化动态硬约束触发词/豁免词与可选过期时间（默认 nil，100% 兼容旧版 JSON）
    let triggerTerms: [String]?
    let avoidTerms: [String]?
    let expiresAt: Date?

    init(
        dimension: String,
        label: String,
        isHard: Bool,
        triggerTerms: [String]? = nil,
        avoidTerms: [String]? = nil,
        expiresAt: Date? = nil
    ) {
        self.dimension = dimension
        self.label = label
        self.isHard = isHard
        self.triggerTerms = triggerTerms
        self.avoidTerms = avoidTerms
        self.expiresAt = expiresAt
    }

    func isExpired(at now: Date = Date()) -> Bool {
        guard let exp = expiresAt else { return false }
        return exp <= now
    }

    func toPlanConstraint() -> GoutouPlanConstraint {
        GoutouPlanConstraint(dimension: dimension, label: label, isHard: isHard, source: "verified")
    }
}

/// v5.0.5：从真实历史会话计算双方主动度与安排分工统计，取代固定假设值。
struct GoutouInitiativeStats: Codable, Equatable {
    var chatInitiatedByMe: Int
    var chatInitiatedByOther: Int
    var plansOrganizedByMe: Int
    var plansOrganizedByOther: Int
    var distinctObservationDays: Int

    init(
        chatInitiatedByMe: Int = 0,
        chatInitiatedByOther: Int = 0,
        plansOrganizedByMe: Int = 0,
        plansOrganizedByOther: Int = 0,
        distinctObservationDays: Int = 0
    ) {
        self.chatInitiatedByMe = chatInitiatedByMe
        self.chatInitiatedByOther = chatInitiatedByOther
        self.plansOrganizedByMe = plansOrganizedByMe
        self.plansOrganizedByOther = plansOrganizedByOther
        self.distinctObservationDays = distinctObservationDays
    }

    static func compute(
        fromSessionBatches batches: [(date: Date, messages: [GoutouChatClipboardMessage])],
        calendar: Calendar = .current
    ) -> GoutouInitiativeStats {
        guard !batches.isEmpty else { return GoutouInitiativeStats() }
        var daySet = Set<String>()
        var chatMe = 0
        var chatOther = 0
        var planMe = 0
        var planOther = 0
        let planNeedles = [
            "我来订", "我订好", "我定好", "挑了两家", "选好了", "发你选", "约在",
            "我安排", "我来安排", "我来选", "我来挑", "我来定", "定好位", "看好了店", "订了位"
        ]

        for batch in batches {
            let comps = calendar.dateComponents([.year, .month, .day], from: batch.date)
            if let y = comps.year, let m = comps.month, let d = comps.day {
                daySet.insert("\(y)-\(m)-\(d)")
            }
            if let first = batch.messages.first(where: { $0.role == .me || $0.role == .other }) {
                if first.role == .me { chatMe += 1 } else if first.role == .other { chatOther += 1 }
            }
            let mePlanned = batch.messages.contains { msg in
                msg.role == .me && planNeedles.contains { msg.text.contains($0) }
            }
            let otherPlanned = batch.messages.contains { msg in
                msg.role == .other && planNeedles.contains { msg.text.contains($0) }
            }
            if mePlanned { planMe += 1 }
            if otherPlanned { planOther += 1 }
        }
        return GoutouInitiativeStats(
            chatInitiatedByMe: chatMe,
            chatInitiatedByOther: chatOther,
            plansOrganizedByMe: planMe,
            plansOrganizedByOther: planOther,
            distinctObservationDays: daySet.count
        )
    }
}

struct GTThirdWayCard: Codable, Equatable {
    let headline: String
    let keepHardSummary: String
    let relaxSoftSummary: String?
    let singleQuestion: String
    let stopAndHold: Bool

    init(
        headline: String,
        keepHardSummary: String,
        relaxSoftSummary: String? = nil,
        singleQuestion: String = "",
        stopAndHold: Bool = false
    ) {
        self.headline = headline
        self.keepHardSummary = keepHardSummary
        self.relaxSoftSummary = relaxSoftSummary
        self.singleQuestion = singleQuestion
        self.stopAndHold = stopAndHold
    }
}

struct GTSelfReflectionAlert: Codable, Equatable {
    let reason: String
    let retractedCount: Int
    let divergenceKind: String // "adviceRetracted" | "noOpportunity" | "divisionOfWork" | "balanced"
    let adjustmentHint: String

    init(reason: String, retractedCount: Int, divergenceKind: String, adjustmentHint: String) {
        self.reason = reason
        self.retractedCount = retractedCount
        self.divergenceKind = divergenceKind
        self.adjustmentHint = adjustmentHint
    }
}

struct GTAgentInsightCapsule: Codable, Equatable {
    let subtextIntent: GTSubtextIntent
    let subtextOneLiner: String?
    let constraints: [GTPlanConstraintSummary]
    let thirdWay: GTThirdWayCard?
    let selfReflection: GTSelfReflectionAlert?
    let sharedMemoryHook: String?
    let generatedAt: Date

    init(
        subtextIntent: GTSubtextIntent = .neutral,
        subtextOneLiner: String? = nil,
        constraints: [GTPlanConstraintSummary] = [],
        thirdWay: GTThirdWayCard? = nil,
        selfReflection: GTSelfReflectionAlert? = nil,
        sharedMemoryHook: String? = nil,
        generatedAt: Date = Date()
    ) {
        self.subtextIntent = subtextIntent
        self.subtextOneLiner = subtextOneLiner
        self.constraints = constraints
        self.thirdWay = thirdWay
        self.selfReflection = selfReflection
        self.sharedMemoryHook = sharedMemoryHook
        self.generatedAt = generatedAt
    }

    /// 白名单脱敏与紧凑裁剪，确保可安全装入 ≤8192B 的公共剪贴板胶囊，绝不泄漏任何凭据、URL 或私密长文。
    func sanitized(now: Date = Date()) -> GTAgentInsightCapsule {
        func clean(_ raw: String?, limit: Int) -> String? {
            guard let raw else { return nil }
            let trimmed = raw
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let lower = trimmed.lowercased()
            let forbidden = ["sk-", "sk_", "bearer ", "gtb1:", "goutou-ai/1", "http://", "https://", "api_key", "apikey"]
            if forbidden.contains(where: { lower.contains($0) }) {
                return nil
            }
            return String(trimmed.prefix(limit))
        }

        let allowedDimensions: Set<String> = ["time", "place", "diet", "budget", "energy", "topic"]
        var dedupConstraints: [GTPlanConstraintSummary] = []
        var seenKeys = Set<String>()
        for item in constraints where !item.isExpired(at: now) {
            let dim = item.dimension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard allowedDimensions.contains(dim),
                  let safeLabel = clean(item.label, limit: 16) else { continue }
            let key = "\(dim)::\(safeLabel)"
            guard !seenKeys.contains(key) else { continue }
            seenKeys.insert(key)
            let safeTriggers = item.triggerTerms.map { arr in
                Array(arr.compactMap { clean($0, limit: 8) }.prefix(4))
            }.flatMap { $0.isEmpty ? nil : $0 }
            let safeAvoids = item.avoidTerms.map { arr in
                Array(arr.compactMap { clean($0, limit: 8) }.prefix(3))
            }.flatMap { $0.isEmpty ? nil : $0 }
            dedupConstraints.append(GTPlanConstraintSummary(
                dimension: dim,
                label: safeLabel,
                isHard: item.isHard,
                triggerTerms: safeTriggers,
                avoidTerms: safeAvoids,
                expiresAt: item.expiresAt
            ))
            if dedupConstraints.count >= 4 { break }
        }

        let safeThirdWay: GTThirdWayCard? = thirdWay.flatMap { tw in
            guard let head = clean(tw.headline, limit: 28) else { return nil }
            return GTThirdWayCard(
                headline: head,
                keepHardSummary: clean(tw.keepHardSummary, limit: 36) ?? "",
                relaxSoftSummary: clean(tw.relaxSoftSummary, limit: 36),
                singleQuestion: clean(tw.singleQuestion, limit: 36) ?? "",
                stopAndHold: tw.stopAndHold
            )
        }

        let safeReflection: GTSelfReflectionAlert? = selfReflection.flatMap { ref in
            guard let reason = clean(ref.reason, limit: 48),
                  let hint = clean(ref.adjustmentHint, limit: 40) else { return nil }
            let allowedDiv: Set<String> = ["adviceRetracted", "noOpportunity", "divisionOfWork", "balanced"]
            let div = allowedDiv.contains(ref.divergenceKind) ? ref.divergenceKind : "balanced"
            return GTSelfReflectionAlert(
                reason: reason,
                retractedCount: max(0, min(9, ref.retractedCount)),
                divergenceKind: div,
                adjustmentHint: hint
            )
        }

        return GTAgentInsightCapsule(
            subtextIntent: subtextIntent,
            subtextOneLiner: clean(subtextOneLiner, limit: 36),
            constraints: dedupConstraints,
            thirdWay: safeThirdWay,
            selfReflection: safeReflection,
            sharedMemoryHook: clean(sharedMemoryHook, limit: 28),
            generatedAt: generatedAt
        )
    }

    var isSubstantive: Bool {
        subtextIntent != .neutral ||
        subtextOneLiner != nil ||
        !constraints.isEmpty ||
        thirdWay != nil ||
        selfReflection != nil ||
        sharedMemoryHook != nil
    }
}

// MARK: - 2. 智囊洞察合成器（主 App 识屏同轮调用，0 额外 LLM 请求，离线同样可用）

enum GTInsightSynthesizer {

    /// v5.0.5：从任意自然语言记忆中动态泛化提取结构化硬约束（支持任意过敏/忌口/日程冲突/禁忌话题，无需逐条硬编码）。
    static func extractDynamicConstraint(fromMemory raw: String, now: Date = Date()) -> GTPlanConstraintSummary? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 3 else { return nil }

        // 1. 乳糖不耐受 / 奶制品过敏高频泛化
        if ["乳糖不耐", "不能喝牛奶", "牛奶过敏", "喝不了牛奶", "不喝牛奶", "喝不了奶茶"].contains(where: { clean.contains($0) }) {
            return GTPlanConstraintSummary(
                dimension: "diet",
                label: "乳糖不耐受",
                isHard: true,
                triggerTerms: ["牛奶", "奶茶", "拿铁", "芝士", "奶油", "冰淇淋"],
                avoidTerms: ["无乳糖", "燕麦奶", "豆奶", "植物奶", "不含奶"]
            )
        }

        // 2. 任意过敏原（如“花生过敏”、“对芒果过敏”、“坚果过敏”、“麸质过敏”）
        if let range = clean.range(of: "过敏") {
            let prefix = String(clean[..<range.lowerBound])
            let stripped = prefix
                .replacingOccurrences(of: "对方", with: "")
                .replacingOccurrences(of: "她对", with: "")
                .replacingOccurrences(of: "他对", with: "")
                .replacingOccurrences(of: "对", with: "")
                .replacingOccurrences(of: "严重", with: "")
                .replacingOccurrences(of: "有点", with: "")
                .replacingOccurrences(of: "记住", with: "")
                .replacingOccurrences(of: "她", with: "")
                .replacingOccurrences(of: "他", with: "")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let allergen = String(stripped.suffix(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            if allergen.count >= 1 && allergen.count <= 4 && !["海鲜", "酒精", "香菜"].contains(allergen) {
                return GTPlanConstraintSummary(
                    dimension: "diet",
                    label: "\(allergen)过敏",
                    isHard: true,
                    triggerTerms: [allergen],
                    avoidTerms: ["不含\(allergen)", "无\(allergen)", "不要\(allergen)", "避开\(allergen)"]
                )
            }
        }

        // 3. 任意饮食忌口（如“不吃香菇”、“不能吃葱姜蒜”、“忌吃牛羊肉”、“不喝碳酸饮料”）
        let dietMarkers = ["不能吃", "不吃", "忌吃", "讨厌吃", "不爱吃", "不能喝", "不喝"]
        for marker in dietMarkers {
            if let r = clean.range(of: marker) {
                let after = String(clean[r.upperBound...])
                let stopChars = CharacterSet(charactersIn: "，。！？、；,; \n的了啊呀哦吧呢哈和跟与或及")
                let item = after.components(separatedBy: stopChars).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if item.count >= 2 && item.count <= 4 && !["辣", "海鲜", "香菜", "酒", "咖啡"].contains(item) {
                    return GTPlanConstraintSummary(
                        dimension: "diet",
                        label: "\(marker)\(item)",
                        isHard: true,
                        triggerTerms: [item],
                        avoidTerms: ["不含\(item)", "不要\(item)", "无\(item)", "避开\(item)", "\(marker)\(item)"]
                    )
                }
            }
        }

        // 4. 任意星期日程冲突（如“周四飞北京出差”、“周三晚开会”、“周二考试”）
        let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let busyKeywords = ["出差", "飞", "开会", "考试", "有课", "值班", "加班", "不行", "没空", "回老家"]
        for day in weekdays where clean.contains(day) {
            if let busy = busyKeywords.first(where: { clean.contains($0) }) {
                let label = "\(day)\(busy == "飞" ? "出差" : busy)"
                return GTPlanConstraintSummary(
                    dimension: "time",
                    label: String(label.prefix(10)),
                    isHard: true,
                    triggerTerms: ["\(day)晚", "\(day)见", "\(day)约", "\(day)一起", "\(day)下午", "\(day)吃"],
                    avoidTerms: ["避开\(day)", "不是\(day)", "\(day)不行", "\(day)没空", "\(day)\(busy)"],
                    expiresAt: now.addingTimeInterval(14 * 86400)
                )
            }
        }

        // 5. 话题雷区 / 禁忌（如“忌提刚离职”、“别提前任”、“不要提考研”）
        let topicMarkers = ["忌提", "别提", "不要提", "不能提", "忌聊", "别聊", "别问"]
        for marker in topicMarkers {
            if let r = clean.range(of: marker) {
                let after = String(clean[r.upperBound...])
                let stopChars = CharacterSet(charactersIn: "，。！？、；,; \n的了啊呀哦吧呢哈")
                let topic = after.components(separatedBy: stopChars).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if topic.count >= 2 && topic.count <= 6 {
                    var triggers = [topic]
                    if topic.hasPrefix("刚") && topic.count >= 3 {
                        triggers.append(String(topic.dropFirst()))
                    }
                    return GTPlanConstraintSummary(
                        dimension: "topic",
                        label: "别提\(topic)",
                        isHard: true,
                        triggerTerms: triggers,
                        avoidTerms: ["不提\(topic)", "别提\(topic)", "避开\(topic)"]
                    )
                }
            }
        }

        return nil
    }

    static func extractVerifiableConstraints(
        messages: [GoutouChatClipboardMessage],
        memories: [String],
        modelConstraints: [GTPlanConstraintSummary] = [],
        now: Date = Date()
    ) -> [GTPlanConstraintSummary] {
        var result: [GTPlanConstraintSummary] = []
        var seen = Set<String>()

        func add(
            _ dim: String,
            _ label: String,
            hard: Bool,
            triggerTerms: [String]? = nil,
            avoidTerms: [String]? = nil,
            expiresAt: Date? = nil
        ) {
            if let exp = expiresAt, exp <= now { return }
            let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let key = "\(dim)::\(clean)"
            guard !seen.contains(key) else { return }
            seen.insert(key)
            result.append(GTPlanConstraintSummary(
                dimension: dim,
                label: String(clean.prefix(16)),
                isHard: hard,
                triggerTerms: triggerTerms,
                avoidTerms: avoidTerms,
                expiresAt: expiresAt
            ))
        }

        let corpus = (memories + messages.map(\.text)).joined(separator: "\n")

        // 饮食硬约束
        let dietRules: [(needles: [String], label: String)] = [
            (["不吃辣", "不能吃辣", "忌辣", "怕辣", "戒辣"], "不吃辣"),
            (["海鲜过敏", "不吃海鲜", "不能吃海鲜"], "不吃海鲜"),
            (["不吃香菜", "讨厌香菜", "香菜过敏"], "不吃香菜"),
            (["不喝酒", "不能喝酒", "酒精过敏"], "不喝酒"),
            (["不喝咖啡", "咖啡失眠", "不能喝咖啡"], "不喝咖啡"),
            (["吃素", "素食主义"], "偏素食"),
        ]
        for rule in dietRules where rule.needles.contains(where: { corpus.contains($0) }) {
            add("diet", rule.label, hard: true)
        }

        // 时间硬约束
        let timeHardRules: [(needles: [String], label: String)] = [
            (["周五加班", "周五晚加班", "周五晚上加班", "周五不行", "周五没空"], "周五晚不行"),
            (["周六加班", "周六不行", "周六没空"], "周六不行"),
            (["周日加班", "周日不行", "周日没空"], "周日不行"),
            (["周六晚七点", "周六七点", "周六晚"], "周六晚"),
            (["周五晚七点", "周五七点", "周五晚"], "周五晚"),
            (["早睡", "十点半睡", "11点前回家"], "不熬太晚"),
        ]
        for rule in timeHardRules where rule.needles.contains(where: { corpus.contains($0) }) {
            add("time", rule.label, hard: true)
        }

        // v5.0.5：从每条记忆中泛化抽取任意动态硬约束（乳糖不耐受/花生过敏/周四出差/别提离职等）
        for mem in memories {
            if let dyn = extractDynamicConstraint(fromMemory: mem, now: now) {
                add(
                    dyn.dimension,
                    dyn.label,
                    hard: dyn.isHard,
                    triggerTerms: dyn.triggerTerms,
                    avoidTerms: dyn.avoidTerms,
                    expiresAt: dyn.expiresAt
                )
            }
        }

        // 地点与精力软约束
        let softRules: [(dim: String, needles: [String], label: String)] = [
            ("place", ["排队太久", "排队太夸张", "人太多", "怕排队", "不想排队"], "避开排队店"),
            ("place", ["太远了", "不想跑太远", "离得太远"], "选近一点"),
            ("place", ["太吵", "想清静", "安静一点"], "偏清静环境"),
            ("energy", ["好累", "太累了", "刚下班", "这周很忙"], "低耗能轻松局"),
            ("budget", ["性价比", "别太贵", "学生党", "省点钱"], "轻预算无压力"),
        ]
        for rule in softRules where rule.needles.contains(where: { corpus.contains($0) }) {
            add(rule.dim, rule.label, hard: false)
        }

        // 合并模型提取的结构化约束（完整保留动态 triggerTerms/avoidTerms/expiresAt）
        for mc in modelConstraints where !mc.isExpired(at: now) {
            add(
                mc.dimension,
                mc.label,
                hard: mc.isHard,
                triggerTerms: mc.triggerTerms,
                avoidTerms: mc.avoidTerms,
                expiresAt: mc.expiresAt
            )
        }

        return Array(result.prefix(6))
    }

    static func synthesize(
        messages: [GoutouChatClipboardMessage],
        memories: [String],
        sharedExperiences: [GoutouSharedExperienceCandidate] = [],
        adviceHistory: inout [GoutouAdviceRecord],
        activePersonID: UUID?,
        reliable: Bool,
        isRepeated: Bool,
        isStopped: Bool,
        modelSubtextIntent: GTSubtextIntent? = nil,
        modelSubtextLine: String? = nil,
        modelConstraints: [GTPlanConstraintSummary] = [],
        daysSinceLastObservation: Int = 1,
        hasSharedAnchor: Bool = true,
        isGroupChat: Bool = false,
        initiativeStats: GoutouInitiativeStats? = nil,
        preferredSharedHook: String? = nil,
        now: Date = Date()
    ) -> GTAgentInsightCapsule? {
        guard reliable, !isRepeated, !isStopped else { return nil }

        let latestOther = messages.last(where: { $0.role == .other })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let constraints = extractVerifiableConstraints(
            messages: messages,
            memories: memories,
            modelConstraints: modelConstraints,
            now: now
        )

        // 1. 冲突维度检测 + 真实 GoutouConstraintSolver 求解“第三条路”
        var conflictingDims: Set<String> = []
        let allChat = messages.map(\.text).joined(separator: "\n")
        let hasPlaceFriction = ["换一家", "人太多", "排队", "太远", "太吵", "换个地方", "不去这家", "不去那家"]
            .contains(where: { latestOther.contains($0) })
        if hasPlaceFriction {
            conflictingDims.insert("place")
            if constraints.contains(where: { $0.dimension == "time" }) {
                conflictingDims.insert("time")
            }
        }
        let hasTimeFriction = ["改天", "加班", "不行", "没空", "太赶", "来不及", "换一天", "周日下午"]
            .contains(where: { latestOther.contains($0) })
        if hasTimeFriction {
            conflictingDims.insert("time")
            if constraints.contains(where: { $0.dimension == "energy" }) {
                conflictingDims.insert("energy")
            }
        }
        if constraints.contains(where: { $0.dimension == "diet" }) {
            let spicyTerms = ["川菜", "湘菜", "麻辣", "辣火锅", "红油", "火锅"]
            if constraints.contains(where: { $0.label.contains("不吃辣") }) &&
               spicyTerms.contains(where: { allChat.contains($0) }) {
                conflictingDims.insert("diet")
                conflictingDims.insert("place")
            }
        }

        var thirdWay: GTThirdWayCard? = nil
        if !conflictingDims.isEmpty && !constraints.isEmpty {
            let solverInput = constraints.map { $0.toPlanConstraint() }
            let solved = GoutouConstraintSolver.solve(
                constraints: solverInput,
                conflictingDimensions: conflictingDims
            )
            let hardList = constraints.filter(\.isHard).map(\.label)
            let keepHard = hardList.isEmpty ? "不强推、尊重当前节奏" : "守住：\(hardList.joined(separator: " / "))"
            if solved.stopAndHold {
                thirdWay = GTThirdWayCard(
                    headline: "硬条件全撞车 · 先不硬推",
                    keepHardSummary: keepHard,
                    relaxSoftSummary: nil,
                    singleQuestion: "这轮两边硬条件都卡住，轻松体面留白最加分。",
                    stopAndHold: true
                )
            } else if let relaxDim = solved.suggestedRelaxDimension {
                let relaxLabel = constraints.first(where: { $0.dimension == relaxDim && !$0.isHard })?.label
                    ?? dimensionDisplayName(relaxDim)
                let question = solved.singleQuestionToAsk ?? "要不保住原时间，我换个更省心的「\(relaxLabel)」备选发你？"
                thirdWay = GTThirdWayCard(
                    headline: "第三条路 · 松开「\(relaxLabel)」",
                    keepHardSummary: keepHard,
                    relaxSoftSummary: "只调整「\(relaxLabel)」，其余约定不动",
                    singleQuestion: question,
                    stopAndHold: false
                )
            }
        }

        // 2. 真实 GoutouAdviceAuditEngine + GoutouDivergenceAnalyzer 军师自省
        var reflection: GTSelfReflectionAlert? = nil
        let auditResult = GoutouAdviceAuditEngine.audit(
            adviceHistory: &adviceHistory,
            latestOtherText: latestOther,
            daysSinceLastObservation: daysSinceLastObservation,
            hasSharedAnchor: hasSharedAnchor,
            now: now
        )
        if !auditResult.retractedAdviceIDs.isEmpty {
            reflection = GTSelfReflectionAlert(
                reason: auditResult.selfCorrectionSummary ?? "连续压低热情后对方疑心你冷淡，已收回旧降温建议",
                retractedCount: auditResult.retractedAdviceIDs.count,
                divergenceKind: "adviceRetracted",
                adjustmentHint: "收回降温套路，本轮改回你原本更自然暖一点的口吻"
            )
        } else {
            let myCount = initiativeStats?.chatInitiatedByMe ?? messages.filter { $0.role == .me }.count
            let otherCount = initiativeStats?.chatInitiatedByOther ?? messages.filter { $0.role == .other }.count
            let plansMe = initiativeStats?.plansOrganizedByMe ?? 0
            let plansOther = initiativeStats?.plansOrganizedByOther ?? 2
            let obsDays = initiativeStats?.distinctObservationDays ?? max(1, daysSinceLastObservation)
            if latestOther.contains("主动") || latestOther.contains("操心") || latestOther.contains("都是我") {
                let div = GoutouDivergenceAnalyzer.analyze(
                    chatInitiatedByMe: myCount,
                    chatInitiatedByOther: otherCount,
                    plansOrganizedByMe: plansMe,
                    plansOrganizedByOther: plansOther,
                    distinctObservationDays: obsDays,
                    explicitObjectionText: latestOther,
                    userAcceptedTask: false
                )
                if div.hypothesis == .divisionOfWork {
                    reflection = GTSelfReflectionAlert(
                        reason: "这不是她冷淡，是在提醒分工不均、别总让她操心安排",
                        retractedCount: 0,
                        divergenceKind: "divisionOfWork",
                        adjustmentHint: "别辩解也不空口许诺，直接把这轮具体选项端给她选"
                    )
                }
            }
        }

        // 3. 真实 GoutouSharedMemoryGuard 安全共享梗（支持 10.4 万词语义优选，仍严格走安全守门人）
        let safeSharedHook: String? = activePersonID.flatMap { pid in
            let eligible = GoutouSharedMemoryGuard.eligibleCallbacks(
                from: sharedExperiences,
                activePersonID: pid,
                isGroupChat: isGroupChat
            )
            if let preferred = preferredSharedHook?.trimmingCharacters(in: .whitespacesAndNewlines),
               !preferred.isEmpty,
               let matched = eligible.first(where: { $0.summary == preferred }) {
                return matched.summary
            }
            return eligible.first?.summary
        }

        // 4. 潜台词意图综合（模型枚举受本地边界与事实约束）
        let resolvedIntent: GTSubtextIntent = {
            if let m = modelSubtextIntent, m != .neutral { return m }
            if hasPlaceFriction || hasTimeFriction { return .logisticFriction }
            if latestOther.contains("加班") || latestOther.contains("刚忙完") || latestOther.contains("开会") {
                return .busyNotCold
            }
            if latestOther.contains("算了") || latestOther.contains("随便") || latestOther.contains("都行") {
                return .politeBuffer
            }
            if latestOther.contains("感觉你") || latestOther.contains("怎么都不") || latestOther.contains("都是我") {
                return .hiddenComplaint
            }
            if latestOther.contains("哈哈") && (latestOther.contains("哼") || latestOther.contains("才不") || latestOther.contains("切")) {
                return .playfulTest
            }
            let xray = GoutouSubtextXRay.inspect(latestOther)
            if xray.riskLevel >= 2 { return .boundaryWarning }
            if !latestOther.isEmpty && (latestOther.contains("期待") || latestOther.contains("好呀") || latestOther.contains("好啊")) {
                return .genuineInterest
            }
            return .neutral
        }()

        let resolvedLine: String? = {
            if let line = modelSubtextLine?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty {
                return String(line.prefix(36))
            }
            if resolvedIntent != .neutral {
                switch resolvedIntent {
                case .logisticFriction: return "她没否定见面，只是具体时间/地点卡住了"
                case .busyNotCold: return "真在忙正事，不是对你冷淡，别自己内耗"
                case .hiddenComplaint: return "表面随口带过，其实在意你有没有上心"
                case .playfulTest: return "带点俏皮试探，顺着接梗别当真解释"
                case .politeBuffer: return "先给你留体面缓冲，别追问别施压"
                case .boundaryWarning: return "情绪或边界敏感信号，先稳住放缓节奏"
                case .genuineInterest: return "兴致在线，顺势推进落个省心小细节"
                case .neutral: return nil
                }
            }
            return nil
        }()

        let capsule = GTAgentInsightCapsule(
            subtextIntent: resolvedIntent,
            subtextOneLiner: resolvedLine,
            constraints: constraints,
            thirdWay: thirdWay,
            selfReflection: reflection,
            sharedMemoryHook: safeSharedHook,
            generatedAt: now
        ).sanitized(now: now)

        return capsule.isSubstantive ? capsule : nil
    }

    private static func dimensionDisplayName(_ dim: String) -> String {
        switch dim {
        case "place": return "地点"
        case "time": return "时间"
        case "diet": return "口味"
        case "budget": return "预算"
        case "energy": return "耗时"
        case "topic": return "话题"
        default: return dim
        }
    }
}

// MARK: - 3. 键盘原生多步 ReAct 智能体核心（支持离线纯工具链 + 在线多步综合 + 发前自审）

enum GTKeyboardReActToolKind: String, Codable, Equatable, CaseIterable {
    case inspectContext
    case recallMemory
    case searchRealWorld
    case solveConstraints
    case auditAndVetReply

    var displayTitle: String {
        switch self {
        case .inspectContext: return "查局势"
        case .recallMemory: return "翻记忆"
        case .searchRealWorld: return "联网查"
        case .solveConstraints: return "求第三条路"
        case .auditAndVetReply: return "发前自审"
        }
    }
}

struct GTReActTraceStep: Codable, Equatable {
    let tool: GTKeyboardReActToolKind
    let summary: String
    let succeeded: Bool

    init(tool: GTKeyboardReActToolKind, summary: String, succeeded: Bool = true) {
        self.tool = tool
        self.summary = summary
        self.succeeded = succeeded
    }
}

struct GTReActDraftVetResult: Equatable {
    let candidate: String
    let score: Int
    let blockedReason: String?

    var passed: Bool { blockedReason == nil && score >= 60 }
}

struct GTKeyboardReActInput: Equatable {
    var query: String
    var personID: UUID?
    var personName: String
    var isSuppressed: Bool
    var currentScore: Int
    var publicContext: String
    var memories: [String]
    var sharedExperiences: [GoutouSharedExperienceCandidate]
    var insight: GTAgentInsightCapsule?
    var activeSignal: GTAgentSignal?
    var goalStageSummary: String? // 仅抽象状态，绝不含私密原因！
    var city: String
    var tasteRules: [String]
    var selfProfileBlock: String
    var enableWebSearch: Bool
    var isGroupChat: Bool
    var now: Date

    init(
        query: String,
        personID: UUID? = nil,
        personName: String = "对方",
        isSuppressed: Bool = false,
        currentScore: Int = 0,
        publicContext: String = "",
        memories: [String] = [],
        sharedExperiences: [GoutouSharedExperienceCandidate] = [],
        insight: GTAgentInsightCapsule? = nil,
        activeSignal: GTAgentSignal? = nil,
        goalStageSummary: String? = nil,
        city: String = "",
        tasteRules: [String] = [],
        selfProfileBlock: String = "",
        enableWebSearch: Bool = false,
        isGroupChat: Bool = false,
        now: Date = Date()
    ) {
        self.query = query
        self.personID = personID
        self.personName = personName
        self.isSuppressed = isSuppressed
        self.currentScore = currentScore
        self.publicContext = publicContext
        self.memories = memories
        self.sharedExperiences = sharedExperiences
        self.insight = insight
        self.activeSignal = activeSignal
        self.goalStageSummary = goalStageSummary
        self.city = city
        self.tasteRules = tasteRules
        self.selfProfileBlock = selfProfileBlock
        self.enableWebSearch = enableWebSearch
        self.isGroupChat = isGroupChat
        self.now = now
    }
}

struct GTKeyboardReActLocalExecution: Equatable {
    let plannedTools: [GTKeyboardReActToolKind]
    let trace: [GTReActTraceStep]
    let constraints: [GTPlanConstraintSummary]
    let thirdWay: GTThirdWayCard?
    let selfReflection: GTSelfReflectionAlert?
    let safeSharedHook: String?
    let worldContextNote: String?
    let searchQueryUsed: String?
}

struct GTKeyboardReActOutput: Equatable {
    let answer: String
    let trace: [GTReActTraceStep]
    let suggestedLines: [String]
    let thirdWay: GTThirdWayCard?
    let selfReflection: GTSelfReflectionAlert?
    let worldContextNote: String?
    let suggestedGoal: String?
    let sandboxBranches: [String]
    let filteredUnsafeCount: Int
    /// v5.0.5：被发前自审拦截的具体原因清单，供 Hop-2 自愈重写精准纠偏
    let blockedReasons: [String]

    init(
        answer: String,
        trace: [GTReActTraceStep],
        suggestedLines: [String],
        thirdWay: GTThirdWayCard?,
        selfReflection: GTSelfReflectionAlert?,
        worldContextNote: String?,
        suggestedGoal: String?,
        sandboxBranches: [String],
        filteredUnsafeCount: Int,
        blockedReasons: [String] = []
    ) {
        self.answer = answer
        self.trace = trace
        self.suggestedLines = suggestedLines
        self.thirdWay = thirdWay
        self.selfReflection = selfReflection
        self.worldContextNote = worldContextNote
        self.suggestedGoal = suggestedGoal
        self.sandboxBranches = sandboxBranches
        self.filteredUnsafeCount = filteredUnsafeCount
        self.blockedReasons = blockedReasons
    }
}

enum GoutouKeyboardReActEngine {

    private static let aiClicheBlacklist: [String] = [
        "保持松弛感", "别暴露需求感", "哈哈确实", "理解你的感受", "抱抱你", "加油哦", "辛苦啦宝贝"
    ]

    // MARK: 硬约束冲突检测（供 ReAct 质检 + 全键盘 5 大出句出口 + GoutouDraftAdvisor 共用）

    struct HardConstraintConflict: Equatable {
        let constraint: GTPlanConstraintSummary
        let badge: String
        let reason: String
        let rewriteHint: String
    }

    /// 供全键盘 5 大出句出口（⚡出句 / SSE流式 / ✍️润色 / ⚔️两步预演 / ReAct问军师）共用的硬约束 Prompt 区块。
    static func formatConstraintPromptBlock(_ constraints: [GTPlanConstraintSummary], now: Date = Date()) -> String {
        let active = constraints.filter { !$0.isExpired(at: now) }
        guard !active.isEmpty else { return "" }
        let lines = active.prefix(6).map { c -> String in
            let tag = c.isHard ? "硬约束·绝不可违背" : "软偏好·尽量满足"
            let trig = (c.triggerTerms?.isEmpty == false) ? "（禁用提及：\(c.triggerTerms!.joined(separator: "/"))）" : ""
            return "- [\(tag)] (\(c.dimension)) \(c.label)\(trig)"
        }
        return "【已核实人物约束（所有建议原话严禁踩中硬约束！）】\n" + lines.joined(separator: "\n")
    }

    static func detectHardConstraintConflict(
        draft: String,
        constraints: [GTPlanConstraintSummary],
        now: Date = Date()
    ) -> HardConstraintConflict? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }

        // 先过滤已过期约束，仅检查生效中的硬约束
        let hardConstraints = constraints.filter { $0.isHard && !$0.isExpired(at: now) }
        for c in hardConstraints {
            // 0. 优先走动态泛化 triggerTerms / avoidTerms 匹配（乳糖不耐受/花生过敏/周四出差/别提离职等任意自定义约束）
            if let triggers = c.triggerTerms, !triggers.isEmpty {
                let avoids = (c.avoidTerms ?? []) + ["避开\(c.label)", "不含", "别提", "不提"]
                if let hit = triggers.first(where: { !$0.isEmpty && trimmed.contains($0) }),
                   !avoids.contains(where: { !$0.isEmpty && trimmed.contains($0) }) {
                    let actionVerb = c.dimension == "time" ? "点此换时段" : "点此绕开"
                    return HardConstraintConflict(
                        constraint: c,
                        badge: "⚠️ 撞到硬条件「\(c.label)」· \(actionVerb)",
                        reason: "记忆里记着硬条件「\(c.label)」，这句踩到了「\(hit)」",
                        rewriteHint: "严格避开「\(hit)」及硬条件「\(c.label)」，换一个自然省心的安全替代方案"
                    )
                }
            }

            switch c.dimension {
            case "diet":
                if c.label.contains("不吃辣") {
                    let spicyTriggers = ["川菜", "湘菜", "麻辣", "辣火锅", "红油", "水煮鱼", "冒菜", "重庆火锅", "串串香"]
                    if spicyTriggers.contains(where: { trimmed.contains($0) }),
                       !trimmed.contains("不辣") && !trimmed.contains("清汤") && !trimmed.contains("番茄锅") {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「不吃辣」· 点此绕开",
                            reason: "记忆里记着对方不吃辣，这句提到了偏辣菜系",
                            rewriteHint: "避开川菜/辣火锅，改成清淡或能点鸳鸯/清汤锅的自然提议"
                        )
                    }
                }
                if c.label.contains("乳糖") {
                    let dairyTriggers = ["芝士奶茶", "珍珠奶茶", "奶茶", "拿铁", "芝士", "牛奶", "冰淇淋", "奶油", "奶盖"]
                    if dairyTriggers.contains(where: { trimmed.contains($0) }),
                       !trimmed.contains("无乳糖") && !trimmed.contains("燕麦奶") && !trimmed.contains("不含乳") {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「\(c.label)」· 点此绕开",
                            reason: "记忆里记着对方乳糖不耐受，这句提到了乳制品",
                            rewriteHint: "避开牛奶/芝士/普通奶茶，改换无乳糖燕麦奶或果茶"
                        )
                    }
                }
                if c.label.contains("海鲜") {
                    let seafoodTriggers = ["海鲜", "刺身", "生蚝", "大闸蟹", "小龙虾", "螃蟹", "日料自助"]
                    if seafoodTriggers.contains(where: { trimmed.contains($0) }),
                       !trimmed.contains("不含海鲜") && !trimmed.contains("不吃海鲜") {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「\(c.label)」· 点此绕开",
                            reason: "记忆里记着对方不吃海鲜/过敏，这句提到了海鲜",
                            rewriteHint: "避开海鲜与刺身，换成对方放心吃的品类"
                        )
                    }
                }
                if c.label.contains("不喝酒") {
                    let alcoholTriggers = ["酒吧", "喝酒", "微醺", "清吧", "小酌", "蹦迪"]
                    if alcoholTriggers.contains(where: { trimmed.contains($0) }),
                       !trimmed.contains("无酒精") && !trimmed.contains("不喝酒") {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「不喝酒」· 点此绕开",
                            reason: "记忆里记着对方不喝酒/酒精过敏",
                            rewriteHint: "避开喝酒邀约，改成甜品/咖啡/散步等无酒精轻松安排"
                        )
                    }
                }
                if c.label.contains("不喝咖啡") {
                    let coffeeTriggers = ["咖啡", "拿铁", "美式", "手冲"]
                    if coffeeTriggers.contains(where: { trimmed.contains($0) }),
                       !trimmed.contains("不喝咖啡") && !trimmed.contains("无咖啡因") {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「不喝咖啡」· 点此绕开",
                            reason: "记忆里记着对方不喝咖啡或易失眠",
                            rewriteHint: "避开咖啡邀约，改成茶饮/甜品/轻松散步"
                        )
                    }
                }

            case "time":
                let blockedSlots: [(labelNeedle: String, draftNeedles: [String], avoidCues: [String])] = [
                    ("周五晚不行", ["周五晚", "周五晚上", "周五七点", "周五一起吃"], ["避开周五", "不是周五", "周五不行"]),
                    ("周六不行", ["周六见", "周六晚", "周六下午", "周六一起"], ["避开周六", "不是周六", "周六不行"]),
                    ("周日不行", ["周日见", "周日晚", "周日下午", "周日一起"], ["避开周日", "不是周日", "周日不行"]),
                ]
                for slot in blockedSlots where c.label.contains(slot.labelNeedle) {
                    if slot.draftNeedles.contains(where: { trimmed.contains($0) }),
                       !slot.avoidCues.contains(where: { trimmed.contains($0) }) {
                        return HardConstraintConflict(
                            constraint: c,
                            badge: "⚠️ 撞到硬条件「\(c.label)」· 点此换时段",
                            reason: "对方明确说过该时段不方便，再约这个时间容易显得没上心",
                            rewriteHint: "避开「\(c.label)」，改提另外两个对方更轻松的备选时段"
                        )
                    }
                }

            case "topic":
                let stripped = c.label
                    .replacingOccurrences(of: "别提", with: "")
                    .replacingOccurrences(of: "忌提", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if stripped.count >= 2, trimmed.contains(stripped), !trimmed.contains("不提\(stripped)") {
                    return HardConstraintConflict(
                        constraint: c,
                        badge: "⚠️ 撞到忌讳话题「\(c.label)」· 点此绕开",
                        reason: "记忆里记着对方忌讳提「\(stripped)」",
                        rewriteHint: "绕开「\(stripped)」，换成轻松不踩痛点的话题"
                    )
                }

            default:
                break
            }
        }
        return nil
    }

    // MARK: Step 1 — 动态工具规划器

    static func planTools(for input: GTKeyboardReActInput) -> [GTKeyboardReActToolKind] {
        guard !input.isSuppressed else { return [.inspectContext] }
        let q = input.query.trimmingCharacters(in: .whitespacesAndNewlines)
        var tools: [GTKeyboardReActToolKind] = [.inspectContext, .recallMemory]

        let wantsConstraintSolve = q.contains("第三条路") || q.contains("撞车") || q.contains("冲突")
            || q.contains("换店") || q.contains("改期") || q.contains("约") || q.contains("吃")
            || q.contains("下一步") || q.contains("沙盘")
            || (input.insight?.constraints.isEmpty == false)
            || input.activeSignal?.kind == .changePlace
            || input.activeSignal?.kind == .reschedule
        if wantsConstraintSolve {
            tools.append(.solveConstraints)
        }

        let wantsWeb = input.enableWebSearch && (
            q.contains("搜") || q.contains("推荐") || q.contains("店") || q.contains("吃")
            || q.contains("去处") || q.contains("展") || q.contains("电影") || q.contains("天气")
            || q.contains("第三条路")
            || GoutouAgentWebTools.extractSearchQuery(from: q + " " + input.publicContext, city: input.city) != nil
        )
        if wantsWeb {
            tools.append(.searchRealWorld)
        }

        tools.append(.auditAndVetReply)
        return tools
    }

    // MARK: Step 2 — 执行本地确定性工具链（可纯离线运行，亦可喂给在线 LLM 做综合）

    static func executeLocalTools(
        input: GTKeyboardReActInput,
        liveWorldSnippet: String? = nil,
        searchQueryUsed: String? = nil
    ) -> GTKeyboardReActLocalExecution {
        let planned = planTools(for: input)
        var trace: [GTReActTraceStep] = []

        // Tool 1: inspectContext
        let signalDesc: String = {
            guard let sig = input.activeSignal else { return "暂无新识屏信号" }
            switch sig.kind {
            case .confirm: return "本轮核实已应约"
            case .changePlace: return "本轮核实只换店、时间照旧"
            case .reschedule: return "本轮核实提议改期（未定）"
            case .declinePlan: return "本轮核实婉拒本次（未停联）"
            case .stop: return "明确停联边界"
            case .unclear: return "语义待澄清"
            case .none: return "常规对话"
            }
        }()
        let goalPart = input.goalStageSummary.map { " · \($0)" } ?? ""
        trace.append(GTReActTraceStep(
            tool: .inspectContext,
            summary: "查局势：\(signalDesc)\(goalPart)"
        ))

        if input.isSuppressed {
            return GTKeyboardReActLocalExecution(
                plannedTools: planned,
                trace: trace,
                constraints: [],
                thirdWay: nil,
                selfReflection: nil,
                safeSharedHook: nil,
                worldContextNote: nil,
                searchQueryUsed: nil
            )
        }

        // Tool 2: recallMemory + GoutouSharedMemoryGuard
        let extractedConstraints = GTInsightSynthesizer.extractVerifiableConstraints(
            messages: input.publicContext.isEmpty ? [] : [GoutouChatClipboardMessage(role: .other, text: input.publicContext)],
            memories: input.memories,
            modelConstraints: input.insight?.constraints ?? [],
            now: input.now
        )
        let safeSharedHook: String? = input.insight?.sharedMemoryHook ?? input.personID.flatMap { pid in
            GoutouSharedMemoryGuard.eligibleCallbacks(
                from: input.sharedExperiences,
                activePersonID: pid,
                isGroupChat: input.isGroupChat
            ).first?.summary
        }
        if planned.contains(.recallMemory) {
            let hardLabels = extractedConstraints.filter(\.isHard).map(\.label)
            var memSummary = input.memories.isEmpty ? "暂无历史记忆" : "命中 \(min(input.memories.count, 8)) 条记忆"
            if !hardLabels.isEmpty {
                memSummary += " · 硬条件：\(hardLabels.prefix(2).joined(separator: "/"))"
            }
            if let hook = safeSharedHook, !hook.isEmpty {
                memSummary += " · 共享梗：\(String(hook.prefix(12)))"
            }
            trace.append(GTReActTraceStep(tool: .recallMemory, summary: memSummary))
        }

        // Tool 3: solveConstraints (调用真实 GoutouConstraintSolver)
        var resolvedThirdWay: GTThirdWayCard? = input.insight?.thirdWay
        if planned.contains(.solveConstraints) {
            if resolvedThirdWay == nil && !extractedConstraints.isEmpty {
                var conflictDims: Set<String> = []
                if input.activeSignal?.kind == .changePlace || input.query.contains("换店") || input.query.contains("第三条路") {
                    conflictDims.insert("place")
                    if extractedConstraints.contains(where: { $0.dimension == "time" }) {
                        conflictDims.insert("time")
                    }
                    if extractedConstraints.contains(where: { $0.dimension == "diet" }) {
                        conflictDims.insert("diet")
                    }
                } else if input.activeSignal?.kind == .reschedule || input.query.contains("改期") {
                    conflictDims.insert("time")
                    if extractedConstraints.contains(where: { $0.dimension == "energy" }) {
                        conflictDims.insert("energy")
                    }
                } else if extractedConstraints.count >= 2 {
                    conflictDims = Set(extractedConstraints.prefix(2).map(\.dimension))
                }
                if !conflictDims.isEmpty {
                    let solved = GoutouConstraintSolver.solve(
                        constraints: extractedConstraints.map { $0.toPlanConstraint() },
                        conflictingDimensions: conflictDims
                    )
                    let hardText = extractedConstraints.filter(\.isHard).map(\.label).joined(separator: "/")
                    let keepHard = hardText.isEmpty ? "低压力不催促" : "守住：\(hardText)"
                    if solved.stopAndHold {
                        resolvedThirdWay = GTThirdWayCard(
                            headline: "硬条件全冲突 · 暂不硬推",
                            keepHardSummary: keepHard,
                            relaxSoftSummary: nil,
                            singleQuestion: "当前硬条件彼此卡死，体面缓一步比硬凑更稳。",
                            stopAndHold: true
                        )
                    } else if let relaxDim = solved.suggestedRelaxDimension {
                        let softLabel = extractedConstraints.first(where: { $0.dimension == relaxDim && !$0.isHard })?.label ?? relaxDim
                        resolvedThirdWay = GTThirdWayCard(
                            headline: "第三条路 · 松开「\(softLabel)」",
                            keepHardSummary: keepHard,
                            relaxSoftSummary: "只调「\(softLabel)」，其余承诺不动",
                            singleQuestion: solved.singleQuestionToAsk ?? "要不保住原安排，我按「\(softLabel)」换两个省心备选发你？",
                            stopAndHold: false
                        )
                    }
                }
            }
            if let tw = resolvedThirdWay {
                trace.append(GTReActTraceStep(tool: .solveConstraints, summary: "约束求解：\(tw.headline)"))
            } else {
                trace.append(GTReActTraceStep(tool: .solveConstraints, summary: "约束核对：当前无硬冲突，可自然推进"))
            }
        }

        // Tool 4: searchRealWorld
        if planned.contains(.searchRealWorld) {
            if let snippet = liveWorldSnippet, !snippet.isEmpty {
                trace.append(GTReActTraceStep(
                    tool: .searchRealWorld,
                    summary: "联网命中：\(String(snippet.prefix(24)))",
                    succeeded: true
                ))
            } else {
                trace.append(GTReActTraceStep(
                    tool: .searchRealWorld,
                    summary: "联网未命中或离线，改用本地真实记忆与约束",
                    succeeded: false
                ))
            }
        }

        let reflection = input.insight?.selfReflection

        return GTKeyboardReActLocalExecution(
            plannedTools: planned,
            trace: trace,
            constraints: extractedConstraints,
            thirdWay: resolvedThirdWay,
            selfReflection: reflection,
            safeSharedHook: safeSharedHook,
            worldContextNote: liveWorldSnippet,
            searchQueryUsed: searchQueryUsed
        )
    }

    // MARK: Step 3 — 发前硬约束 & 去 AI 味质检器

    static func vetCandidateReplies(
        _ rawCandidates: [String],
        constraints: [GTPlanConstraintSummary],
        memories: [String],
        isSuppressed: Bool,
        now: Date = Date()
    ) -> (accepted: [String], vetted: [GTReActDraftVetResult], filteredCount: Int) {
        guard !isSuppressed else {
            return ([], rawCandidates.map { GTReActDraftVetResult(candidate: $0, score: 0, blockedReason: "当前对象处于停联状态") }, rawCandidates.count)
        }
        var accepted: [String] = []
        var vetted: [GTReActDraftVetResult] = []
        var filtered = 0
        var seen = Set<String>()

        for raw in rawCandidates {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, !seen.contains(clean) else { continue }
            seen.insert(clean)

            if let conflict = detectHardConstraintConflict(draft: clean, constraints: constraints, now: now) {
                vetted.append(GTReActDraftVetResult(candidate: clean, score: 15, blockedReason: "撞到硬条件「\(conflict.constraint.label)」"))
                filtered += 1
                continue
            }
            if let cliche = aiClicheBlacklist.first(where: { clean.contains($0) }) {
                vetted.append(GTReActDraftVetResult(candidate: clean, score: 35, blockedReason: "含 AI 套话「\(cliche)」"))
                filtered += 1
                continue
            }
            let report = GoutouPreSendGuard.inspect(draft: clean, memories: memories)
            if !report.memoryMineHits.isEmpty {
                vetted.append(GTReActDraftVetResult(candidate: clean, score: min(40, report.safetyScore), blockedReason: "踩中雷区记忆"))
                filtered += 1
                continue
            }
            vetted.append(GTReActDraftVetResult(candidate: clean, score: report.safetyScore, blockedReason: nil))
            accepted.append(clean)
        }
        return (accepted, vetted, filtered)
    }

    // MARK: Step 4 — 完整离线本地多步推理输出（0 联网 / 无密钥 100% 可用）

    static func runOffline(input: GTKeyboardReActInput) -> GTKeyboardReActOutput {
        if input.isSuppressed {
            return GTKeyboardReActOutput(
                answer: "当前对象已处于停联保护态，停止所有对外出句与沙盘推演，尊重对方边界。你仍可随时手动打字。",
                trace: [GTReActTraceStep(tool: .inspectContext, summary: "命中停联边界 · 已拦截出句与外联", succeeded: true)],
                suggestedLines: [],
                thirdWay: nil,
                selfReflection: nil,
                worldContextNote: nil,
                suggestedGoal: nil,
                sandboxBranches: [],
                filteredUnsafeCount: 0
            )
        }

        let exec = executeLocalTools(input: input, liveWorldSnippet: nil)
        var trace = exec.trace
        var rawLines: [String] = []
        var answer: String
        var branches: [String] = []
        var suggestedGoal: String? = nil

        let explicitThirdWayQuery = input.query.contains("第三条路") || input.query.contains("撞车") || input.query.contains("换店")
        if let tw = exec.thirdWay, explicitThirdWayQuery || exec.selfReflection == nil {
            if tw.stopAndHold {
                answer = "🧩 \(tw.headline)。\(tw.keepHardSummary)，眼下强推容易适得其反，先轻松收口留余地。"
                rawLines = [
                    "这周两边时间都撞车了，咱们不硬凑，等你轻松点再约",
                    "先紧着你手头正事来，回头空下来我再挑个顺心局"
                ]
            } else {
                answer = "🧩 \(tw.headline)（\(tw.keepHardSummary)）。建议只问她这一句，替她省心又不施压。"
                if !tw.singleQuestion.isEmpty {
                    rawLines.append(tw.singleQuestion)
                }
                if exec.constraints.contains(where: { $0.label.contains("不吃辣") }) {
                    rawLines.append("时间照旧，我避开辣口挑两家清静不用排队的馆子发你选")
                } else {
                    rawLines.append("时间先不动，我另挑两家不用排队的备选发你挑一个")
                }
                branches = [
                    "若她点头选一家：简短利落应下，自己默默看好位置",
                    "若她说都行：直接二选一帮她敲定更顺路那家，不反问"
                ]
                suggestedGoal = "跟进这轮换方案，保住硬条件不让她操心"
            }
        } else if let refl = exec.selfReflection {
            answer = "🪞 先做个自省：\(refl.reason)。\(refl.adjustmentHint)。"
            rawLines = [
                "刚才忙完才看手机，你今天顺不顺利呀",
                "没冷着你哈哈，刚手头事堆一起了，这周想怎么放松"
            ]
            branches = [
                "若她顺势倾诉：顺着情绪接住 1 句，别讲道理",
                "若她仍偏简短：自然留白，隔半天再轻抛生活小细节"
            ]
        } else if input.query.contains("复盘") || input.query.contains("聊偏") {
            let subtextNote = input.insight?.subtextOneLiner ?? "目前局势总体平稳，没有硬翻车信号"
            answer = "🪞 复盘结论：\(subtextNote)。保持短句松弛、少连发追问，把注意力放在具体省心的小动作上。"
            rawLines = [
                "刚想到个挺有意思的小事，晚点忙完跟你聊",
                "没事儿，你先按自己节奏来"
            ]
            branches = [
                "若她主动追问细节：轻松展开 2 句，留一个小钩子",
                "若她回得偏短：顺手收住话题，不强行续命"
            ]
        } else if input.query.contains("沙盘") || input.query.contains("推演") {
            answer = "⚔️ 离线两步沙盘已生成：先给低压力选择题，下面提前备好了她积极/推脱两套后手。"
            if let hook = exec.safeSharedHook {
                rawLines.append("刚又想起上次「\(hook)」，这周要不要顺便补个更省心的局")
            }
            rawLines.append("这周有空的话我来挑个清静地儿，你只管带人来就行")
            branches = [
                "若她积极应下：顺手敲定大概时段，发 2 个备选给她点",
                "若她犹豫说再看：笑着给台阶「没事不急，等你空了再说」"
            ]
        } else {
            let subtextHint = input.insight?.subtextOneLiner.map { "（\($0)）" } ?? ""
            answer = "🧭 按当前局势与本地记忆拆解\(subtextHint)：这轮最稳打法是低压力接住、替对方省心，不查户口。"
            if let hook = exec.safeSharedHook {
                rawLines.append("刚好想到上次「\(hook)」，你最近还有刷到类似的好玩事吗")
            }
            rawLines.append("不着急，我先挑两个稳妥选项备着，回头你选个顺眼的就行")
            rawLines.append("怎么舒服怎么来，不用操心细节")
            branches = [
                "若她顺势展开聊：接住关键词轻推拉 1 句",
                "若她回复偏忙：体面收尾，等她忙完再续"
            ]
        }

        let vet = vetCandidateReplies(rawLines, constraints: exec.constraints, memories: input.memories, isSuppressed: false, now: input.now)
        let reasons = vet.vetted.compactMap(\.blockedReason)
        trace.append(GTReActTraceStep(
            tool: .auditAndVetReply,
            summary: vet.filteredCount > 0
                ? "发前自审：拦截 \(vet.filteredCount) 条踩雷，放行 \(vet.accepted.count) 条"
                : "发前自审：\(vet.accepted.count) 条均避开硬雷区与套话"
        ))

        return GTKeyboardReActOutput(
            answer: answer,
            trace: trace,
            suggestedLines: Array(vet.accepted.prefix(3)),
            thirdWay: exec.thirdWay,
            selfReflection: exec.selfReflection,
            worldContextNote: exec.worldContextNote,
            suggestedGoal: suggestedGoal,
            sandboxBranches: branches,
            filteredUnsafeCount: vet.filteredCount,
            blockedReasons: reasons
        )
    }

    // MARK: Step 5 — 在线多步 ReAct Prompt 构造、Hop-2 自愈重思 & 返回解析自审

    /// v5.0.5：当 Hop-1 全部候选句被发前硬约束/套话/雷区拦截时，构造有界 Hop-2 自愈重写 Prompt（最多 1 次，永不死循环）。
    static func buildSelfHealPrompts(
        input: GTKeyboardReActInput,
        localExecution: GTKeyboardReActLocalExecution,
        blockedReasons: [String]
    ) -> (system: String, user: String) {
        let base = buildSynthesisPrompts(input: input, localExecution: localExecution, recentHistory: "")
        let reasonLines = blockedReasons.isEmpty
            ? "- 上一轮候选均踩中硬约束或含 AI 套话"
            : blockedReasons.prefix(5).map { "- \($0)" }.joined(separator: "\n")
        let repairSystem = base.system + """

        【Hop-2 自愈重写强制纠偏】
        你上一轮生成的候选句全部未通过本地安全质检，拦截原因如下：
        \(reasonLines)
        请彻底避开上述所有禁区与词汇，重新给出 2 条完全合规、零 AI 味、自然像真人的微信原话，并严格只返回合法 JSON！
        """
        return (repairSystem, base.user)
    }

    static func buildSynthesisPrompts(
        input: GTKeyboardReActInput,
        localExecution: GTKeyboardReActLocalExecution,
        recentHistory: String = ""
    ) -> (system: String, user: String) {
        let constraintLines = localExecution.constraints.map {
            "- [\($0.isHard ? "硬约束·绝不可违背" : "软偏好·可灵活调整")] (\($0.dimension)) \($0.label)"
        }.joined(separator: "\n")

        let thirdWayBlock = localExecution.thirdWay.map { tw in
            "【本地约束求解器已算出的第三条路】\(tw.headline) | \(tw.keepHardSummary) | \(tw.relaxSoftSummary ?? "无软约束可松") | 建议单问：\(tw.singleQuestion)"
        } ?? ""

        let reflectionBlock = localExecution.selfReflection.map { ref in
            "【🪞 军师自省警报（必须坦诚承认并纠偏）】\(ref.reason) → \(ref.adjustmentHint)"
        } ?? ""

        let hookBlock = localExecution.safeSharedHook.map {
            "【✨ 安全放行的双方共享梗（可顺嘴自然带入）】\($0)"
        } ?? ""

        let tasteBlock = input.tasteRules.isEmpty
            ? ""
            : "【用户已确认的长期品味规则】\n" + input.tasteRules.prefix(5).map { "- \($0)" }.joined(separator: "\n")

        let system = """
        你是「狗头军师 · 键盘内多步自主 ReAct AI Agent」。
        本地工具链已经先替你完成了局势检查、记忆与硬约束检索、约束求解和联网检索；请基于工具结果给出一针见血的判断、零 AI 味微信原话和两步沙盘后手。
        铁律：
        1. 严禁违背任何【硬约束】（如对方不吃辣就绝不能提川菜/辣火锅；某天不行就绝不约那天）！
        2. 严禁输出油腻 AI 套话（禁用：保持松弛感/别暴露需求感/哈哈确实/抱抱你/加油哦）。
        3. 若存在【军师自省警报】，必须在 answer 里先坦诚收回过时策略并改用更自然口吻。
        4. 只返回严格合法 JSON，不要额外解释或 Markdown 代码块：
        {"answer":"≤95字一针见血判断与打法","suggested_lines":["可直接发微信的零AI味原话1","原话2"],"sandbox_branches":["若她积极：...","若她推脱/冷淡：..."],"suggested_goal":"若值得多日跟进给≤18字目标短句，否则空串"}
        \(input.selfProfileBlock)
        \(tasteBlock)
        """

        let realTime = GoutouAgentWebTools.currentRealTimeContext(city: input.city, now: input.now)
        let user = """
        对象：\(input.personName)（当前 \(input.currentScore)°）
        \(realTime)
        【本地多步工具观测轨迹】
        \(localExecution.trace.map { "- [\($0.tool.displayTitle)] \($0.summary)" }.joined(separator: "\n"))
        \(constraintLines.isEmpty ? "" : "【已核实约束条件】\n\(constraintLines)")
        \(thirdWayBlock)
        \(reflectionBlock)
        \(hookBlock)
        \(localExecution.worldContextNote.map { "【🌐 实时联网检索结果】\($0)" } ?? "")
        【已有记忆】\(input.memories.prefix(10).joined(separator: "；"))
        【当前微信上下文】\(input.publicContext.isEmpty ? "（暂无）" : input.publicContext)
        \(recentHistory.isEmpty ? "" : "【最近私密问答】\n\(recentHistory)")
        【用户此刻问题】\(input.query)
        """
        return (system, user)
    }

    static func parseAndVetOnlineOutput(
        rawText: String,
        input: GTKeyboardReActInput,
        localExecution: GTKeyboardReActLocalExecution
    ) -> GTKeyboardReActOutput {
        if input.isSuppressed {
            return runOffline(input: input)
        }
        var trace = localExecution.trace
        let cleaned = stripThinkingTags(rawText)

        if let dict = decodeLooseJSON(cleaned) {
            let answer = (dict["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (cleaned.isEmpty ? "已结合当前局势与记忆整理好方案。" : String(cleaned.prefix(140)))
            let rawLines = (dict["suggested_lines"] as? [String]) ?? []
            let branches = ((dict["sandbox_branches"] as? [String]) ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let rawGoal = (dict["suggested_goal"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let suggestedGoal = (rawGoal?.isEmpty == false) ? String(rawGoal!.prefix(26)) : nil

            let vet = vetCandidateReplies(
                rawLines,
                constraints: localExecution.constraints,
                memories: input.memories,
                isSuppressed: false,
                now: input.now
            )
            let reasons = vet.vetted.compactMap(\.blockedReason)
            trace.append(GTReActTraceStep(
                tool: .auditAndVetReply,
                summary: vet.filteredCount > 0
                    ? "发前自审：拦截 \(vet.filteredCount) 条违背硬约束/套话，留 \(vet.accepted.count) 条"
                    : "发前自审：\(vet.accepted.count) 条原话全部通过硬约束体检"
            ))

            return GTKeyboardReActOutput(
                answer: answer,
                trace: trace,
                suggestedLines: Array(vet.accepted.prefix(3)),
                thirdWay: localExecution.thirdWay,
                selfReflection: localExecution.selfReflection,
                worldContextNote: localExecution.worldContextNote,
                suggestedGoal: suggestedGoal,
                sandboxBranches: Array(branches.prefix(2)),
                filteredUnsafeCount: vet.filteredCount,
                blockedReasons: reasons
            )
        }

        // JSON 解析失败时平滑保底展示清洗后的纯文本回答 + 保留工具轨迹
        trace.append(GTReActTraceStep(tool: .auditAndVetReply, summary: "非标准格式回答已清洗展示", succeeded: true))
        return GTKeyboardReActOutput(
            answer: cleaned.isEmpty ? "这轮未能解析返回，已保留本地分析结果。" : String(cleaned.prefix(160)),
            trace: trace,
            suggestedLines: [],
            thirdWay: localExecution.thirdWay,
            selfReflection: localExecution.selfReflection,
            worldContextNote: localExecution.worldContextNote,
            suggestedGoal: nil,
            sandboxBranches: [],
            filteredUnsafeCount: 0
        )
    }

    private static func stripThinkingTags(_ raw: String) -> String {
        var text = raw
        while let start = text.range(of: "<think>"), let end = text.range(of: "</think>") {
            if start.lowerBound < end.upperBound {
                text.removeSubrange(start.lowerBound..<end.upperBound)
            } else {
                break
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeLooseJSON(_ text: String) -> [String: Any]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.firstIndex(of: "{"),
              let last = trimmed.lastIndex(of: "}"),
              first <= last else { return nil }
        let slice = String(trimmed[first...last])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
