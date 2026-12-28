import Foundation

/// 键盘只按档案 ID 缓存上次分数与对应聊天指纹，不把聊天内容写进键盘偏好。
enum GoutouContactScores {
    static func read(for id: UUID, defaults: UserDefaults = .standard) -> Int? {
        defaults.object(forKey: "goutou.contact.score.\(id.uuidString)") as? Int
    }

    static func save(_ score: Int, for id: UUID, defaults: UserDefaults = .standard) {
        defaults.set(min(100, max(0, score)), forKey: "goutou.contact.score.\(id.uuidString)")
    }

    static func readFingerprint(for id: UUID, defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: "goutou.contact.fp.\(id.uuidString)")
    }

    static func save(_ score: Int, fingerprint: String?, for id: UUID, defaults: UserDefaults = .standard) {
        save(score, for: id, defaults: defaults)
        if let fp = fingerprint, !fp.isEmpty {
            defaults.set(fp, forKey: "goutou.contact.fp.\(id.uuidString)")
        }
    }
}

/// 微信顶部标题 OCR 清洗器：专门剔除免打扰铃铛（🔕）被 Vision 误识别成尾随 "A" / "Δ" / "4" 等噪点，
/// 彻底杜绝本地记忆库生成「某人 A」幽灵重复档案。
enum GoutouContactNameSanitizer {
    private static let trailingIconScalars: Set<Unicode.Scalar> = Set(
        "🔕🔇🔔🔈🔉🔊🔒🎧📱☎️✓✔✕✖△▲ΔΛ◬▽▼ÅÄÂ•·|/\\<>".unicodeScalars
    )
    private static let singleCharBellNoise: Set<String> = [
        "A", "a", "4", "Δ", "△", "▲", "Λ", "◬", "Q", "V", "O", "0", "Å", "Ä", "Â"
    ]

    static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }

        // 1. 去掉末尾的免打扰/图标符号（使用 Set<Unicode.Scalar> 避免 CharacterSet 对 🔕 等非 BMP 标量匹配失效）
        while let last = s.unicodeScalars.last, trailingIconScalars.contains(last) {
            s.unicodeScalars.removeLast()
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 2. 去掉中文昵称后因免打扰铃铛（🔕）产生的空格 + 单字符 OCR 噪点（如「林知夏 A」「林知夏 Δ」「林知夏 4」）
        if let range = s.range(of: #"[ \t\u{3000}]+([^\s]{1,2})$"#, options: .regularExpression) {
            let base = String(s[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(s[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if containsCJK(base) && isBellNoiseToken(suffix) {
                s = base
            }
        }

        // 3. 二次清理可能残留的尾随图标符
        while let last = s.unicodeScalars.last, trailingIconScalars.contains(last) {
            s.unicodeScalars.removeLast()
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return s
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) ||
            (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func isBellNoiseToken(_ token: String) -> Bool {
        if singleCharBellNoise.contains(token) { return true }
        if token.count == 2 && (token == "/\\" || token == "A/" || token == "A\\" || token == "Δ/" || token == "4/") {
            return true
        }
        return token.unicodeScalars.allSatisfy { trailingIconScalars.contains($0) }
    }
}

// MARK: - 顶级恋爱高手「全周期关系推进框架 + 女生 12 维深度情报 + 及时止损判决」引擎（v4.0.8）

/// 恋爱全周期 6 阶段推进框架（从初识破冰 → 熟悉舒适 → 价值吸引 → 暧昧拉扯 → 窗口锁定 → 确认关系）
enum GoutouLoveStage: String, Codable, CaseIterable, Identifiable {
    case s1Icebreak = "S1 破冰"
    case s2Comfort = "S2 熟悉"
    case s3Attraction = "S3 吸引"
    case s4Ambiguity = "S4 暧昧"
    case s5Locking = "S5 锁定"
    case s6Confess = "S6 确认"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .s1Icebreak: return "破冰"
        case .s2Comfort: return "熟悉"
        case .s3Attraction: return "吸引"
        case .s4Ambiguity: return "暧昧"
        case .s5Locking: return "锁定"
        case .s6Confess: return "确认"
        }
    }

    var emoji: String {
        switch self {
        case .s1Icebreak: return "🧊"
        case .s2Comfort: return "🌱"
        case .s3Attraction: return "✨"
        case .s4Ambiguity: return "🔥"
        case .s5Locking: return "💘"
        case .s6Confess: return "💍"
        }
    }

    var stepIndex: Int {
        switch self {
        case .s1Icebreak: return 1
        case .s2Comfort: return 2
        case .s3Attraction: return 3
        case .s4Ambiguity: return 4
        case .s5Locking: return 5
        case .s6Confess: return 6
        }
    }

    var defaultGoal: String {
        switch self {
        case .s1Icebreak: return "消除陌生防备、找共同话题，零需求感展示松弛有趣"
        case .s2Comfort: return "摸清作息/兴趣/约会偏好与雷区，建立轻松日常聊天惯性"
        case .s3Attraction: return "制造情绪起伏与轻度推拉，让 TA 觉得和你聊与众不同"
        case .s4Ambiguity: return "轻度偏爱试探，顺理成章推进低压力高质感线下约会"
        case .s5Locking: return "线下升温 + 专属感双向验证，等待最佳确认关系窗口"
        case .s6Confess: return "水到渠成自然确立关系（禁止线上小作文表白，优选线下自然牵手官宣）"
        }
    }

    var defaultMilestone: String {
        switch self {
        case .s1Icebreak: return "让 TA 连续主动接话 3 轮以上并开始分享自己"
        case .s2Comfort: return "补齐作息/兴趣/美食偏好，出现固定时段互动"
        case .s3Attraction: return "出现互相调侃、主动报备或主动发照片"
        case .s4Ambiguity: return "成功约出第一次轻松无压力的线下见面"
        case .s5Locking: return "完成 2 次以上高质量约会并确认双向偏爱"
        case .s6Confess: return "选在约会气氛高点自然确认「做我女朋友吧」"
        }
    }

    static func stage(forIntimacy score: Int) -> GoutouLoveStage {
        switch score {
        case ..<26: return .s1Icebreak
        case 26..<46: return .s2Comfort
        case 46..<66: return .s3Attraction
        case 66..<81: return .s4Ambiguity
        case 81..<93: return .s5Locking
        default: return .s6Confess
        }
    }

    static func parse(_ raw: String, fallbackScore: Int) -> GoutouLoveStage {
        let lower = raw.lowercased()
        if lower.contains("s6") || lower.contains("确认") || lower.contains("表白") { return .s6Confess }
        if lower.contains("s5") || lower.contains("锁定") || lower.contains("窗口") { return .s5Locking }
        if lower.contains("s4") || lower.contains("暧昧") || lower.contains("拉扯") { return .s4Ambiguity }
        if lower.contains("s3") || lower.contains("吸引") || lower.contains("价值") { return .s3Attraction }
        if lower.contains("s2") || lower.contains("熟悉") || lower.contains("舒适") { return .s2Comfort }
        if lower.contains("s1") || lower.contains("破冰") || lower.contains("初识") { return .s1Icebreak }
        return stage(forIntimacy: fallbackScore)
    }
}

/// AI 需要补充了解的女生深度情报缺口 + 顺嘴自然套话（绝不生硬查户口！）
struct GoutouIntelGap: Codable, Equatable, Identifiable {
    var id: String { dimension + naturalProbe }
    var dimension: String     // 如「作息与下班空闲」「线下约会偏好」「理想型与雷区」
    var whyNeeded: String     // 为什么恋爱高手需要这项信息
    var naturalProbe: String  // 顺嘴聊出来的自然问法，点一下直接上屏！
}

/// AI 及时止损专业判决（绝不盲目鼓励当舔狗）
struct GoutouStopLossVerdict: Codable, Equatable {
    /// 0 = 正常推进, 1 = 🟡 黄牌降频保框架, 2 = 🟠 橙牌冷冻回撤, 3 = 🔴 红牌建议果断止损
    var level: Int
    var badge: String
    var reason: String
    var evidence: String
    var action: String
    var gracefulExitLine: String

    static let healthy = GoutouStopLossVerdict(
        level: 0,
        badge: "🟢 推进健康",
        reason: "双方互动节奏基本平衡，暂未发现明显敷衍或情感消耗红旗。",
        evidence: "对话回应自然，可持续按当前阶段框架推进。",
        action: "保持松弛节奏，稳步收集关键偏好并制造升温契机。",
        gracefulExitLine: ""
    )
}

// MARK: - 狗头军师自主智能体（Goutou Autonomous Dating Agent）操盘大脑数据结构（v4.0.14）

/// 1. 节奏控场判决：什么时候该回、要不要延迟回、什么时候干脆晾着不回
struct GoutouAgentTimingVerdict: Codable, Equatable {
    var action: String          // "立刻回" | "延迟回" | "先晾着不回" | "战略收尾"
    var waitWindow: String      // 如 "晾 15-25 分钟再回" / "2 分钟内趁热接" / "今晚不回·明晚朋友圈重启"
    var shouldReplyNow: Bool
    var reason: String

    init(action: String = "稳步回复", waitWindow: String = "3-10 分钟内自然回", shouldReplyNow: Bool = true, reason: String = "") {
        self.action = action
        self.waitWindow = waitWindow
        self.shouldReplyNow = shouldReplyNow
        self.reason = reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        action = (try? c.decode(String.self, forKey: .action)) ?? "稳步回复"
        waitWindow = (try? c.decode(String.self, forKey: .waitWindow)) ?? "自然节奏回复"
        shouldReplyNow = (try? c.decode(Bool.self, forKey: .shouldReplyNow)) ?? true
        reason = (try? c.decode(String.self, forKey: .reason)) ?? ""
    }
}

/// 2. 实时内心潜台词 X 光：表面情绪 vs 第一人称真实内心独白 vs 试探类型
struct GoutouAgentSubtextRead: Codable, Equatable {
    var surfaceMood: String
    var hiddenThought: String
    var signalType: String

    init(surfaceMood: String = "", hiddenThought: String = "", signalType: String = "") {
        self.surfaceMood = surfaceMood
        self.hiddenThought = hiddenThought
        self.signalType = signalType
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        surfaceMood = (try? c.decode(String.self, forKey: .surfaceMood)) ?? ""
        hiddenThought = (try? c.decode(String.self, forKey: .hiddenThought)) ?? ""
        signalType = (try? c.decode(String.self, forKey: .signalType)) ?? ""
    }
}

/// 3. 双路径预期推演沙盘：按方案做预期结果 + 对方两种可能反应预案 vs 直男误区后果
struct GoutouAgentOutcomeForecast: Codable, Equatable {
    var ifFollowPlan: String
    var likelyReactionA: String
    var likelyReactionB: String
    var ifCommonMistake: String

    init(ifFollowPlan: String = "", likelyReactionA: String = "", likelyReactionB: String = "", ifCommonMistake: String = "") {
        self.ifFollowPlan = ifFollowPlan
        self.likelyReactionA = likelyReactionA
        self.likelyReactionB = likelyReactionB
        self.ifCommonMistake = ifCommonMistake
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ifFollowPlan = (try? c.decode(String.self, forKey: .ifFollowPlan)) ?? ""
        likelyReactionA = (try? c.decode(String.self, forKey: .likelyReactionA)) ?? ""
        likelyReactionB = (try? c.decode(String.self, forKey: .likelyReactionB)) ?? ""
        ifCommonMistake = (try? c.decode(String.self, forKey: .ifCommonMistake)) ?? ""
    }
}

/// 4. 三步牵引路线图（把人物牵着鼻子走：此刻定调 → 今明拉升 → 本周落地）
struct GoutouAgentThreeMovePlan: Codable, Equatable {
    var move1Now: String
    var move2Next: String
    var move3Target: String

    init(move1Now: String = "", move2Next: String = "", move3Target: String = "") {
        self.move1Now = move1Now
        self.move2Next = move2Next
        self.move3Target = move3Target
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        move1Now = (try? c.decode(String.self, forKey: .move1Now)) ?? ""
        move2Next = (try? c.decode(String.self, forKey: .move2Next)) ?? ""
        move3Target = (try? c.decode(String.self, forKey: .move3Target)) ?? ""
    }
}

/// 5. 场外朋友圈狙击策划（反向吸引她主动点赞/评论找你，跳出你一句我一句！）
struct GoutouAgentMomentsBait: Codable, Equatable {
    var visualIdea: String
    var caption: String
    var bestTime: String
    var expectedEffect: String

    init(visualIdea: String = "", caption: String = "", bestTime: String = "", expectedEffect: String = "") {
        self.visualIdea = visualIdea
        self.caption = caption
        self.bestTime = bestTime
        self.expectedEffect = expectedEffect
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visualIdea = (try? c.decode(String.self, forKey: .visualIdea)) ?? ""
        caption = (try? c.decode(String.self, forKey: .caption)) ?? ""
        bestTime = (try? c.decode(String.self, forKey: .bestTime)) ?? ""
        expectedEffect = (try? c.decode(String.self, forKey: .expectedEffect)) ?? ""
    }
}

/// 6. 邀约窗口 & 推辞反杀 Plan B
struct GoutouAgentDateBlueprint: Codable, Equatable {
    var readiness: String
    var inviteLine: String
    var planBIfDeclined: String

    init(readiness: String = "", inviteLine: String = "", planBIfDeclined: String = "") {
        self.readiness = readiness
        self.inviteLine = inviteLine
        self.planBIfDeclined = planBIfDeclined
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        readiness = (try? c.decode(String.self, forKey: .readiness)) ?? ""
        inviteLine = (try? c.decode(String.self, forKey: .inviteLine)) ?? ""
        planBIfDeclined = (try? c.decode(String.self, forKey: .planBIfDeclined)) ?? ""
    }
}

/// 7. 智能体跨回合自主学习运营记忆（自动沉淀：她吃哪一套 / 雷区打法 / 情绪钩子 / 框架主导权 / 上轮复盘）
struct GoutouAgentSelfLearning: Codable, Equatable {
    var frameStatus: String         // "我方主导牵引" | "势均力敌拉扯" | "我方追赶失衡·需回撤"
    var operatingThesis: String     // 持续运营该人物的长期核心操盘总方针
    var lastTurnReview: String      // 跨回合因果复盘
    var effectiveTactics: [String]  // 已验证对她好使的招数
    var failedTactics: [String]     // 已验证踩雷/会让她变冷的打法（自动避坑）
    var emotionalHooks: [String]    // 她的情绪钩子与兴趣开关

    init(
        frameStatus: String = "势均力敌拉扯",
        operatingThesis: String = "",
        lastTurnReview: String = "",
        effectiveTactics: [String] = [],
        failedTactics: [String] = [],
        emotionalHooks: [String] = []
    ) {
        self.frameStatus = frameStatus
        self.operatingThesis = operatingThesis
        self.lastTurnReview = lastTurnReview
        self.effectiveTactics = effectiveTactics
        self.failedTactics = failedTactics
        self.emotionalHooks = emotionalHooks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        frameStatus = (try? c.decode(String.self, forKey: .frameStatus)) ?? "势均力敌拉扯"
        operatingThesis = (try? c.decode(String.self, forKey: .operatingThesis)) ?? ""
        lastTurnReview = (try? c.decode(String.self, forKey: .lastTurnReview)) ?? ""
        effectiveTactics = (try? c.decode([String].self, forKey: .effectiveTactics)) ?? []
        failedTactics = (try? c.decode([String].self, forKey: .failedTactics)) ?? []
        emotionalHooks = (try? c.decode([String].self, forKey: .emotionalHooks)) ?? []
    }

    /// 跨回合自主学习合并：把本轮大模型新复盘出的有效招数/雷区/钩子去重追加进长期运营档案，越聊越懂她！
    func merged(with newer: GoutouAgentSelfLearning) -> GoutouAgentSelfLearning {
        func mergeList(_ old: [String], _ add: [String], cap: Int = 8) -> [String] {
            var out: [String] = []
            var seen = Set<String>()
            for raw in (add + old) {
                let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = s.lowercased()
                guard s.count >= 2, !seen.contains(key) else { continue }
                seen.insert(key)
                out.append(s)
                if out.count >= cap { break }
            }
            return out
        }
        return GoutouAgentSelfLearning(
            frameStatus: newer.frameStatus.isEmpty ? frameStatus : newer.frameStatus,
            operatingThesis: newer.operatingThesis.isEmpty ? operatingThesis : newer.operatingThesis,
            lastTurnReview: newer.lastTurnReview.isEmpty ? lastTurnReview : newer.lastTurnReview,
            effectiveTactics: mergeList(effectiveTactics, newer.effectiveTactics),
            failedTactics: mergeList(failedTactics, newer.failedTactics),
            emotionalHooks: mergeList(emotionalHooks, newer.emotionalHooks)
        )
    }
}

/// 8. 结构化逐行回复卡片（自带策略定位 + 真人原话 + 发出后预期反应）
struct GoutouAgentReplyOption: Codable, Equatable, Identifiable {
    var id: String { "\(tag)|\(text)" }
    var tag: String
    var text: String
    var expectedReaction: String

    init(tag: String, text: String, expectedReaction: String = "") {
        self.tag = tag
        self.text = text
        self.expectedReaction = expectedReaction
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tag = (try? c.decode(String.self, forKey: .tag)) ?? "推荐"
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        expectedReaction = (try? c.decode(String.self, forKey: .expectedReaction)) ?? ""
    }
}

/// 狗头军师智能体完整操盘全案（100% 大模型实时思考推演）
struct GoutouAgentOperationPlan: Codable, Equatable {
    var timing: GoutouAgentTimingVerdict
    var subtextRead: GoutouAgentSubtextRead
    var forecast: GoutouAgentOutcomeForecast
    var threeMoves: GoutouAgentThreeMovePlan
    var momentsBait: GoutouAgentMomentsBait
    var dateBlueprint: GoutouAgentDateBlueprint
    var selfLearning: GoutouAgentSelfLearning

    init(
        timing: GoutouAgentTimingVerdict = GoutouAgentTimingVerdict(),
        subtextRead: GoutouAgentSubtextRead = GoutouAgentSubtextRead(),
        forecast: GoutouAgentOutcomeForecast = GoutouAgentOutcomeForecast(),
        threeMoves: GoutouAgentThreeMovePlan = GoutouAgentThreeMovePlan(),
        momentsBait: GoutouAgentMomentsBait = GoutouAgentMomentsBait(),
        dateBlueprint: GoutouAgentDateBlueprint = GoutouAgentDateBlueprint(),
        selfLearning: GoutouAgentSelfLearning = GoutouAgentSelfLearning()
    ) {
        self.timing = timing
        self.subtextRead = subtextRead
        self.forecast = forecast
        self.threeMoves = threeMoves
        self.momentsBait = momentsBait
        self.dateBlueprint = dateBlueprint
        self.selfLearning = selfLearning
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timing = (try? c.decode(GoutouAgentTimingVerdict.self, forKey: .timing)) ?? GoutouAgentTimingVerdict()
        subtextRead = (try? c.decode(GoutouAgentSubtextRead.self, forKey: .subtextRead)) ?? GoutouAgentSubtextRead()
        forecast = (try? c.decode(GoutouAgentOutcomeForecast.self, forKey: .forecast)) ?? GoutouAgentOutcomeForecast()
        threeMoves = (try? c.decode(GoutouAgentThreeMovePlan.self, forKey: .threeMoves)) ?? GoutouAgentThreeMovePlan()
        momentsBait = (try? c.decode(GoutouAgentMomentsBait.self, forKey: .momentsBait)) ?? GoutouAgentMomentsBait()
        dateBlueprint = (try? c.decode(GoutouAgentDateBlueprint.self, forKey: .dateBlueprint)) ?? GoutouAgentDateBlueprint()
        selfLearning = (try? c.decode(GoutouAgentSelfLearning.self, forKey: .selfLearning)) ?? GoutouAgentSelfLearning()
    }
}

/// 顶级恋爱高手实时战略简报（App 与键盘实时同步，直接在键盘中呈现！）
struct GoutouLovePlaybook: Codable, Equatable {
    var personName: String
    var intimacyScore: Int                  // 0~100 AI 综合推算亲密度
    var stage: GoutouLoveStage              // S1~S6 当前所处恋爱推进阶段
    var stageGoal: String                   // 本阶段唯一核心目标
    var nextMilestone: String               // 晋级下一阶段的关键里程碑
    var strategyBrief: String               // 本轮恋爱高手整体打法思路（不是一句台词，而是为什么这么聊）
    var mustDo: [String]                    // 本轮必做动作
    var mustAvoid: [String]                 // 本轮绝对禁忌
    var missingIntel: [GoutouIntelGap]      // AI 当前最想了解女生的详细情报 + 自然套话
    var knownIntelTags: [String]            // 已掌握的女生情报维度标签
    var confessionReadiness: String         // 确认关系窗口评估（离确认关系还差什么）
    var stopLoss: GoutouStopLossVerdict     // AI 及时止损判决
    var updatedAt: Date
    var isFromLLM: Bool
    /// 本次推演对应的归一化聊天内容指纹：同一张截图/未发新消息时严格锁定亲密度，绝不随机抖动！
    var sourceFingerprint: String? = nil
    /// v4.0.14：狗头军师智能体全维度操盘大脑（节奏控场/潜台词X光/预期沙盘/三步牵引/朋友圈狙击/邀约PlanB/跨回合自学）
    var agentPlan: GoutouAgentOperationPlan? = nil

    /// 键盘顶栏超精简亲密度微胶囊文案（严控字数防 iOS 26 越界！）
    var topBarBadgeText: String {
        if stopLoss.level >= 3 {
            return "🛑止损 \(intimacyScore)°"
        }
        if stopLoss.level == 2 {
            return "🟠冷冻 \(intimacyScore)°"
        }
        return "\(stage.emoji)\(intimacyScore)° \(stage.shortName)"
    }
}

enum GoutouLovePlaybookEngine {
    static let scoringRule = """
    亲密度从 0 开始，只依据这个人的真实对话重新估算。参考双方主动联系、相互回应、分享细节、约定是否兑现及明确表达的边界。
    没有对方的消息或只有我的草稿时保持上次分数，首次为 0。礼貌寒暄不等于亲密，重复分析相同聊天不要累加。
    新消息可以让分数升高、持平或降低。不要根据称呼、意向、档案标签或模型生成的候选回复猜测亲密度。
    """

    /// 接受模型的数字或整数字符串。无有效结果时由调用方沿用同一联系人的历史值。
    static func score(in response: [String: Any]) -> Int? {
        let nested = response["playbook"] as? [String: Any]
        for raw in [nested?["intimacy_score"], response["intimacy_score"], response["warmth"]] {
            guard let raw, let score = Int(String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines)),
                  (0...100).contains(score) else { continue }
            return score
        }
        return nil
    }

    /// 归一化聊天指纹（忽略微小标点/空格抖动，确保同一张微信截图在 App 与键盘两侧产生完全一致的指纹）。
    static func chatFingerprint(messages: [GoutouChatClipboardMessage]) -> String {
        let normalized = messages.suffix(24).compactMap { msg -> String? in
            let body = normalizedBody(msg.text)
            guard !body.isEmpty else { return nil }
            let roleTag = (msg.role == .me) ? "m" : "o"
            return "\(roleTag):\(body)"
        }.joined(separator: "|")
        return fnv1a64Hex(normalized)
    }

    static func chatFingerprint(rawText: String) -> String {
        let lines = rawText
            .components(separatedBy: .newlines)
            .compactMap { rawLine -> String? in
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                var roleTag = "o"
                var content = trimmed
                if let r = trimmed.range(of: #"^(?:我|me)\s*[:：]\s*"#, options: [.regularExpression, .caseInsensitive]) {
                    roleTag = "m"
                    content = String(trimmed[r.upperBound...])
                } else if let r = trimmed.range(of: #"^(?:对方(?:\([^)]*\)|（[^）]*）)?|other|对方刚发来)\s*[:：]\s*"#, options: [.regularExpression, .caseInsensitive]) {
                    roleTag = "o"
                    content = String(trimmed[r.upperBound...])
                }
                let body = normalizedBody(content)
                guard !body.isEmpty else { return nil }
                return "\(roleTag):\(body)"
            }
            .suffix(24)
            .joined(separator: "|")
        return fnv1a64Hex(lines)
    }

    /// 亲密度防抖稳定器：
    /// 1. 同一段聊天（指纹未变，用户未发送/未收到新消息）：严格锁定上次分数，绝不因模型采样随机上下跳动！
    /// 2. 首次基于真实对话从 0° 起评：直接采用客观初评（0...100）；
    /// 3. 确有新消息互动时：平滑阻尼（单轮正常最多变化 ±8°；若触发高危红牌止损则允许立即下调）。
    static func stabilizeScore(
        proposed: Int,
        previousScore: Int,
        previousFingerprint: String?,
        currentFingerprint: String?,
        hasPriorLLMScore: Bool,
        stopLossLevel: Int = 0
    ) -> (score: Int, lockedUnchanged: Bool) {
        let clampedProposed = min(100, max(0, proposed))
        let clampedPrev = min(100, max(0, previousScore))

        if hasPriorLLMScore,
           let prevFP = previousFingerprint, !prevFP.isEmpty,
           let curFP = currentFingerprint, !curFP.isEmpty,
           prevFP == curFP {
            return (clampedPrev, true)
        }

        if hasPriorLLMScore && clampedPrev > 0 {
            if stopLossLevel >= 3 {
                return (min(clampedPrev, clampedProposed), false)
            }
            let maxStep = 8
            let bounded = min(clampedPrev + maxStep, max(clampedPrev - maxStep, clampedProposed))
            return (min(100, max(0, bounded)), false)
        }

        return (clampedProposed, false)
    }

    private static func normalizedBody(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func fnv1a64Hex(_ string: String) -> String {
        guard !string.isEmpty else { return "" }
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(format: "%016llx", hash)
    }


    /// 顶级恋爱高手 12 维女生情报清单（用于引导 AI 主动侦测情报盲区）
    static let twelveIntelDimensions: [(dim: String, keywords: [String], why: String, probe: String)] = [
        ("作息与空闲窗口", ["下班", "睡觉", "熬夜", "早起", "加班", "午休", "几点"], "知道她什么时候最闲，找她聊回复率直接翻倍", "你平时晚上一般几点才算彻底下班解放呀，感觉你这周忙飞了"),
        ("美食口味与忌口", ["辣", "火锅", "咖啡", "奶茶", "日料", "甜品", "过敏", "忌口", "吃"], "精准锁定第一次约会餐厅，避免踩雷且显你极细心", "突然好奇你属于无辣不欢派，还是偏爱清淡精致小馆子呀？"),
        ("核心兴趣与周末习惯", ["猫", "狗", "电影", "剧", "游戏", "露营", "健身", "旅行", "音乐", "展"], "找到她的多巴胺开关，彻底摆脱无话可说的干聊", "周末难得不用上班，你一般最享受宅家充电还是出门探店瞎逛？"),
        ("线下约会偏好", ["约", "见面", "散步", "清吧", "喝咖啡", "逛街", "看展", "电影院"], "摸清她最容易答应的线下场景，做到邀约零压力高通过", "要是下班后突然多出两小时空闲，你更想去安静小店喝一杯还是压马路吹风？"),
        ("情绪雷区与禁忌", ["讨厌", "反感", "雷区", "别", "不喜欢", "前任", "烦"], "提前避开所有扣分红线，防止一句无心话直接翻车", "其实每个人聊天都有小雷区，你平时最受不了别人聊什么话题哈哈？"),
        ("情感现状与慢热程度", ["单身", "前任", "恋爱", "慢热", "直球", "暧昧", "脱单"], "判断是该乘胜追击还是细水长流，防止节奏错位", "感觉你性格里既有随和也有自己原则，平时熟起来属于慢热型还是投缘就很快熟？"),
        ("理想型与看重特质", ["理想型", "喜欢", "安全感", "幽默", "细节", "上进", "情绪价值"], "精准展示她最吃的核心吸引力，不做无用功", "认真好奇一下，相处里哪种小细节最容易让你瞬间对一个人加分？"),
        ("当下压力源与情绪缺口", ["累", "烦", "焦虑", "考试", "老板", "项目", "压力", "委屈"], "在她最需要懂她的时候给稀缺情绪价值，建立强情感锚点", "最近手头最让你头疼的一件事是什么呀，我当一回免费树洞听你吐槽"),
    ]

    /// 构建发给大模型的「狗头军师自主智能体 · 全维度操盘与持续自学」Prompt 片段（供主 App 与键盘共用）。
    static func buildGrandmasterJSONSchemaPrompt(
        personName: String,
        relationship: String,
        memories: [String],
        ecgSummary: String,
        previousScore: Int,
        priorSelfLearning: GoutouAgentSelfLearning? = nil
    ) -> String {
        let memText = memories.isEmpty ? "（当前情报极少，急需温和自然收集对方关键画像！）" : memories.prefix(16).joined(separator: "；")
        var opsLines: [String] = []
        if let ops = priorSelfLearning {
            if !ops.operatingThesis.isEmpty { opsLines.append("- 此前总结的长期运营总方针：\(ops.operatingThesis)") }
            if !ops.frameStatus.isEmpty { opsLines.append("- 上轮框架主导权：\(ops.frameStatus)") }
            if !ops.effectiveTactics.isEmpty { opsLines.append("- 已验证对 TA 有效的招数：\(ops.effectiveTactics.joined(separator: "、"))") }
            if !ops.failedTactics.isEmpty { opsLines.append("- 已验证对 TA 失效/踩雷的打法（本轮严禁再犯！）：\(ops.failedTactics.joined(separator: "、"))") }
            if !ops.emotionalHooks.isEmpty { opsLines.append("- 已掌握的情绪开关与兴趣钩子：\(ops.emotionalHooks.joined(separator: "、"))") }
            if !ops.lastTurnReview.isEmpty { opsLines.append("- 上轮复盘记录：\(ops.lastTurnReview)") }
        }
        let opsBlock = opsLines.isEmpty
            ? "（首次建立该人物智能体运营档案：请从本段聊天提炼 TA 的沟通性格、有效打法、踩雷点与长期运营总方针）"
            : opsLines.joined(separator: "\n")

        return """
        【狗头军师 · 自主恋爱智能体（Autonomous Relationship Agent）操盘引擎】
        你不是传统的“你一句我一句”机械回复工具，而是具备自主观察、跨回合自学复盘、心理透视、节奏控场与长期全局规划能力的「顶级恋爱操盘智能体」。
        你的使命：全方位持续运营「\(personName)」这段关系，帮用户牢牢掌握聊天框架与情绪节奏（让对方被你的节奏牵引、越聊越上头，绝不卑微跪舔），稳步推进「S1破冰(0-25°) → S2熟悉(26-45°) → S3吸引(46-65°) → S4暧昧(66-80°) → S5锁定(81-92°) → S6确认关系(93-100°)」；一旦检测到敷衍养鱼、单向内耗或恶意消耗，立即亮出止损/回撤策略保护用户尊严。

        当前运营对象：\(personName)（关系：\(relationship)，上次亲密度参考：\(previousScore)°）
        \(scoringRule)
        投入天平与互动心电：\(ecgSummary)
        已沉淀长期记忆：\(memText)
        【智能体已自主学习的人物运营档案（请结合本轮最新对话做因果复盘并迭代升级！）】
        \(opsBlock)

        请用大模型深度推理，在 JSON 中务必完整输出以下 `playbook` 全维度智能体操盘对象（所有字段必须贴合当前真实聊天内容动态生成，严禁套模板空话）：
        "playbook": {
          "intimacy_score": 0到100的整数(严格基于真实聊天互动客观打分，绝不虚高),
          "stage": "S1 破冰|S2 熟悉|S3 吸引|S4 暧昧|S5 锁定|S6 确认",
          "stage_goal": "本阶段唯一核心目标(<=28字)",
          "next_milestone": "晋级下一阶段的具体里程碑(<=30字)",
          "strategy_brief": "顶级操盘手本轮全局战略思路：怎么把控节奏、掌控主动权、引导对方往我方预设方向走(40~90字)",
          "must_do": ["下一步必做立体动作1(<=26字)", "下一步必做立体动作2(<=26字)"],
          "must_avoid": ["下一步绝对禁做动作1(<=26字)", "下一步绝对禁做动作2(<=26字)"],
          "timing": {
            "action": "立刻回|延迟回|先晾着不回|战略收尾",
            "wait_window": "具体时间窗，如「晾 15-25 分钟再回」「2 分钟内趁热接」「今晚先不回·明晚朋友圈重启」",
            "should_reply_now": true或false,
            "reason": "为什么现在回/延迟回/不回？背后节奏与需求感博弈逻辑(<=45字)"
          },
          "subtext_xray": {
            "surface_mood": "表面情绪状态(<=14字)",
            "hidden_thought": "用第一人称「我…」还原她发最新这句话时内心真正的潜台词与真实动机(<=55字)",
            "signal_type": "如：抛球试探|废物测试|情绪缺口窗口|敷衍冷处理|主动升温|邀约绿灯"
          },
          "outcome_forecast": {
            "if_follow_plan": "如果按本轮操盘方案执行，预计能达到什么心理效果与关系推进(<=45字)",
            "likely_reaction_a": "对方大概率反应A + 我方对应下一招(<=45字)",
            "likely_reaction_b": "对方备选反应B（如冷淡/转移）+ 我方优雅反制预案(<=45字)",
            "if_common_mistake": "如果按普通直男本能回复会造成什么掉价后果(<=40字)"
          },
          "three_move_plan": {
            "move_1_now": "第1步(此刻)：这轮回复要拿下的即时微目标(<=32字)",
            "move_2_next": "第2步(今明)：承接后如何拉升情绪/埋钩子/切语音或日常惯性(<=34字)",
            "move_3_target": "第3步(本周)：怎么把线上拉扯自然落地到线下见面或关系跃迁(<=34字)"
          },
          "moments_bait": {
            "visual_idea": "针对她近期状态与偏好，今天/明天最能勾起她主动互动的朋友圈配图创意(<=36字)",
            "caption": "极简有格调可直接复制的朋友圈文案(<=20字)",
            "best_time": "最佳发布时段(<=16字)",
            "expected_effect": "能触发她什么心理反应并诱导她点赞/评论找你(<=32字)"
          },
          "date_blueprint": {
            "readiness": "暂缓蓄力|可抛模糊试探|黄金邀约窗",
            "invite_line": "贴合当前语境的低压力高通过率邀约/铺垫原话(<=34字)",
            "plan_b_if_declined": "若她推辞或说再看，如何松弛撤回不掉价反而拉高价值(<=36字)"
          },
          "self_learning": {
            "frame_status": "我方主导牵引|势均力敌拉扯|我方追赶失衡·需回撤",
            "operating_thesis": "持续运营这个人的长期操盘总方针(<=50字)",
            "last_turn_review": "结合本屏聊天，复盘上一轮互动的成败因果（什么有效/什么显得查户口或掉价，<=48字）",
            "effective_tactics": ["从聊天中总结出她吃哪一套1(<=16字)", "有效招数2(<=16字)"],
            "failed_tactics": ["她会变冷/敷衍的踩雷打法(<=16字)"],
            "emotional_hooks": ["她的情绪开关或高回应话题锚点(<=14字)"]
          },
          "missing_intel": [
            {"dimension": "最急需摸清的维度(如作息/口味/约会偏好/感情观)", "why_needed": "操盘价值(<=22字)", "natural_probe": "极自然绝不查户口的顺嘴问法"}
          ],
          "confession_readiness": "确认关系窗口评估(<=42字)",
          "stop_loss": {
            "level": 0正常推进/1黄牌降频保框架/2橙牌冷冻回撤/3红牌建议及时止损,
            "badge": "🟢 推进健康|🟡 降频保框架|🟠 冷冻回撤|🔴 建议及时止损",
            "reason": "客观犀利的止损或健康判断(<=45字)",
            "evidence": "从聊天观察到的具体证据(<=36字)",
            "action": "此刻立刻执行的行动指令(<=36字)",
            "graceful_exit_line": "若level>=1给一句体面抽离原话，否则留空"
          }
        }
        """
    }

    /// 解析大模型返回的结构化回复列表 `reply_options`（每条含策略标签 + 零AI味原话 + 发出后预期反应）。
    static func parseReplyOptions(from dict: [String: Any], fallbackReplies: [String] = []) -> [GoutouAgentReplyOption] {
        let defaultTags = ["推拉接梗", "反客为主", "松弛共情", "埋钩引探", "轻撩升温", "冷静留白"]
        var parsed: [GoutouAgentReplyOption] = []
        var seen = Set<String>()
        if let rawList = dict["reply_options"] as? [[String: Any]] {
            for (idx, item) in rawList.prefix(6).enumerated() {
                let text = ((item["text"] as? String) ?? (item["reply"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, !seen.contains(text) else { continue }
                seen.insert(text)
                let tag = ((item["tag"] as? String) ?? (item["style"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let expected = ((item["expected_reaction"] as? String) ?? (item["expected"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                parsed.append(GoutouAgentReplyOption(
                    tag: tag.isEmpty ? defaultTags[idx % defaultTags.count] : tag,
                    text: text,
                    expectedReaction: expected
                ))
            }
        }
        if parsed.isEmpty && !fallbackReplies.isEmpty {
            for (idx, line) in fallbackReplies.prefix(6).enumerated() {
                let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, !seen.contains(clean) else { continue }
                seen.insert(clean)
                parsed.append(GoutouAgentReplyOption(
                    tag: defaultTags[idx % defaultTags.count],
                    text: clean,
                    expectedReaction: ""
                ))
            }
        }
        return parsed
    }

    /// 宽容解析大模型返回的 `playbook` JSON 对象（含完整智能体操盘大脑与跨回合自学合并）。
    static func parsePlaybook(
        from dict: [String: Any],
        personName: String,
        memories: [String],
        fallbackScore: Int,
        previousFingerprint: String? = nil,
        currentFingerprint: String? = nil,
        hasPriorLLMScore: Bool = false,
        priorSelfLearning: GoutouAgentSelfLearning? = nil,
        priorAgentPlan: GoutouAgentOperationPlan? = nil,
        priorPlaybook: GoutouLovePlaybook? = nil
    ) -> GoutouLovePlaybook {
        let pb = (dict["playbook"] as? [String: Any]) ?? dict
        let stopLossRawLevel = min(3, max(0, ((pb["stop_loss"] as? [String: Any])?["level"] as? Int) ?? 0))
        let estimated = Self.score(in: dict)
        let score: Int
        if let estimated {
            let stabilized = stabilizeScore(
                proposed: estimated,
                previousScore: fallbackScore,
                previousFingerprint: previousFingerprint,
                currentFingerprint: currentFingerprint,
                hasPriorLLMScore: hasPriorLLMScore,
                stopLossLevel: stopLossRawLevel
            )
            score = stabilized.score
        } else {
            score = min(100, max(0, fallbackScore))
        }
        let stage = GoutouLoveStage.stage(forIntimacy: score)

        func cleanStr(_ v: Any?) -> String {
            (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        func cleanArr(_ v: Any?) -> [String] {
            ((v as? [String]) ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }

        let stageGoal = cleanStr(pb["stage_goal"]).isEmpty ? stage.defaultGoal : cleanStr(pb["stage_goal"])
        let nextMilestone = cleanStr(pb["next_milestone"]).isEmpty ? stage.defaultMilestone : cleanStr(pb["next_milestone"])
        let rawStrategyBrief = cleanStr(pb["strategy_brief"])
        let strategyBrief: String = {
            if !rawStrategyBrief.isEmpty { return rawStrategyBrief }
            if let prior = priorPlaybook, prior.isFromLLM, !prior.strategyBrief.isEmpty { return prior.strategyBrief }
            let topAnalysis = cleanStr(dict["analysis"])
            if !topAnalysis.isEmpty { return topAnalysis }
            return "当前处于\(stage.rawValue)（\(score)°），保持情绪稳定与松弛感，顺着对方情绪切入并稳步推进至「\(nextMilestone)」。"
        }()

        let rawMustDo = cleanArr(pb["must_do"])
        let rawMustAvoid = cleanArr(pb["must_avoid"])
        let mustDo = rawMustDo.isEmpty ? (priorPlaybook?.isFromLLM == true ? (priorPlaybook?.mustDo ?? []) : []) : rawMustDo
        let mustAvoid = rawMustAvoid.isEmpty ? (priorPlaybook?.isFromLLM == true ? (priorPlaybook?.mustAvoid ?? []) : []) : rawMustAvoid

        var missingIntel: [GoutouIntelGap] = []
        if let rawIntel = pb["missing_intel"] as? [[String: Any]] {
            for item in rawIntel.prefix(3) {
                let dim = cleanStr(item["dimension"])
                let why = cleanStr(item["why_needed"])
                let probe = cleanStr(item["natural_probe"])
                if !dim.isEmpty && !probe.isEmpty {
                    missingIntel.append(GoutouIntelGap(dimension: dim, whyNeeded: why, naturalProbe: probe))
                }
            }
        }
        if missingIntel.isEmpty {
            missingIntel = detectMissingIntelLocally(memories: memories, limit: 2)
        }

        let confessionRaw = cleanStr(pb["confession_readiness"])
        let confession = confessionRaw.isEmpty ? defaultConfessionReadiness(score: score, stage: stage) : confessionRaw

        let stopLoss: GoutouStopLossVerdict
        if let sl = pb["stop_loss"] as? [String: Any] {
            let lvl = min(3, max(0, (sl["level"] as? Int) ?? 0))
            let badgeRaw = cleanStr(sl["badge"])
            let reasonRaw = cleanStr(sl["reason"])
            stopLoss = GoutouStopLossVerdict(
                level: lvl,
                badge: badgeRaw.isEmpty ? stopLossBadge(for: lvl) : badgeRaw,
                reason: reasonRaw.isEmpty ? GoutouStopLossVerdict.healthy.reason : reasonRaw,
                evidence: cleanStr(sl["evidence"]),
                action: cleanStr(sl["action"]),
                gracefulExitLine: cleanStr(sl["graceful_exit_line"])
            )
        } else if let priorSL = priorPlaybook?.stopLoss, priorPlaybook?.isFromLLM == true {
            stopLoss = priorSL
        } else {
            stopLoss = .healthy
        }

        // 解析狗头军师智能体全维度操盘对象（极速 2 秒通道省略深层字段时自动继承同一联系人的已有深层操盘与自学记忆！）
        let tDict = (pb["timing"] as? [String: Any]) ?? (dict["timing"] as? [String: Any])
        let sDict = (pb["subtext_xray"] as? [String: Any]) ?? (dict["subtext_xray"] as? [String: Any])
        let fDict = (pb["outcome_forecast"] as? [String: Any]) ?? (dict["outcome_forecast"] as? [String: Any])
        let mDict = (pb["three_move_plan"] as? [String: Any]) ?? (dict["three_move_plan"] as? [String: Any])
        let bDict = (pb["moments_bait"] as? [String: Any]) ?? (dict["moments_bait"] as? [String: Any])
        let dDict = (pb["date_blueprint"] as? [String: Any]) ?? (dict["date_blueprint"] as? [String: Any])
        let lDict = (pb["self_learning"] as? [String: Any]) ?? (dict["self_learning"] as? [String: Any])
        let resolvedPriorLearning = priorSelfLearning ?? priorAgentPlan?.selfLearning

        let agentPlan: GoutouAgentOperationPlan?
        if tDict != nil || sDict != nil || fDict != nil || mDict != nil || bDict != nil || dDict != nil || lDict != nil {
            let timing: GoutouAgentTimingVerdict = {
                guard let tDict else { return priorAgentPlan?.timing ?? GoutouAgentTimingVerdict() }
                return GoutouAgentTimingVerdict(
                    action: cleanStr(tDict["action"]).isEmpty ? "稳步回复" : cleanStr(tDict["action"]),
                    waitWindow: cleanStr(tDict["wait_window"]).isEmpty ? "3-12 分钟内自然回" : cleanStr(tDict["wait_window"]),
                    shouldReplyNow: (tDict["should_reply_now"] as? Bool) ?? !cleanStr(tDict["action"]).contains("不回"),
                    reason: cleanStr(tDict["reason"])
                )
            }()
            let topLevelSubtext = cleanStr(dict["subtext"])
            let subtextRead: GoutouAgentSubtextRead = {
                if let sDict {
                    return GoutouAgentSubtextRead(
                        surfaceMood: cleanStr(sDict["surface_mood"]).isEmpty ? cleanStr(dict["tone"]) : cleanStr(sDict["surface_mood"]),
                        hiddenThought: cleanStr(sDict["hidden_thought"]).isEmpty ? topLevelSubtext : cleanStr(sDict["hidden_thought"]),
                        signalType: cleanStr(sDict["signal_type"])
                    )
                }
                if !topLevelSubtext.isEmpty {
                    return GoutouAgentSubtextRead(
                        surfaceMood: cleanStr(dict["tone"]),
                        hiddenThought: topLevelSubtext,
                        signalType: priorAgentPlan?.subtextRead.signalType ?? ""
                    )
                }
                return priorAgentPlan?.subtextRead ?? GoutouAgentSubtextRead()
            }()
            let forecast: GoutouAgentOutcomeForecast = {
                guard let fDict else { return priorAgentPlan?.forecast ?? GoutouAgentOutcomeForecast() }
                return GoutouAgentOutcomeForecast(
                    ifFollowPlan: cleanStr(fDict["if_follow_plan"]),
                    likelyReactionA: cleanStr(fDict["likely_reaction_a"]),
                    likelyReactionB: cleanStr(fDict["likely_reaction_b"]),
                    ifCommonMistake: cleanStr(fDict["if_common_mistake"])
                )
            }()
            let threeMoves: GoutouAgentThreeMovePlan = {
                guard let mDict else { return priorAgentPlan?.threeMoves ?? GoutouAgentThreeMovePlan() }
                return GoutouAgentThreeMovePlan(
                    move1Now: cleanStr(mDict["move_1_now"]),
                    move2Next: cleanStr(mDict["move_2_next"]),
                    move3Target: cleanStr(mDict["move_3_target"])
                )
            }()
            let momentsBait: GoutouAgentMomentsBait = {
                guard let bDict else { return priorAgentPlan?.momentsBait ?? GoutouAgentMomentsBait() }
                return GoutouAgentMomentsBait(
                    visualIdea: cleanStr(bDict["visual_idea"]),
                    caption: cleanStr(bDict["caption"]),
                    bestTime: cleanStr(bDict["best_time"]),
                    expectedEffect: cleanStr(bDict["expected_effect"])
                )
            }()
            let dateBlueprint: GoutouAgentDateBlueprint = {
                guard let dDict else { return priorAgentPlan?.dateBlueprint ?? GoutouAgentDateBlueprint() }
                return GoutouAgentDateBlueprint(
                    readiness: cleanStr(dDict["readiness"]),
                    inviteLine: cleanStr(dDict["invite_line"]),
                    planBIfDeclined: cleanStr(dDict["plan_b_if_declined"])
                )
            }()
            let parsedLearning: GoutouAgentSelfLearning = {
                guard let lDict else { return GoutouAgentSelfLearning(frameStatus: "") }
                return GoutouAgentSelfLearning(
                    frameStatus: cleanStr(lDict["frame_status"]),
                    operatingThesis: cleanStr(lDict["operating_thesis"]),
                    lastTurnReview: cleanStr(lDict["last_turn_review"]),
                    effectiveTactics: cleanArr(lDict["effective_tactics"]),
                    failedTactics: cleanArr(lDict["failed_tactics"]),
                    emotionalHooks: cleanArr(lDict["emotional_hooks"])
                )
            }()
            let mergedLearning = resolvedPriorLearning?.merged(with: parsedLearning) ?? (
                parsedLearning.frameStatus.isEmpty
                    ? GoutouAgentSelfLearning(
                        frameStatus: "势均力敌拉扯",
                        operatingThesis: parsedLearning.operatingThesis,
                        lastTurnReview: parsedLearning.lastTurnReview,
                        effectiveTactics: parsedLearning.effectiveTactics,
                        failedTactics: parsedLearning.failedTactics,
                        emotionalHooks: parsedLearning.emotionalHooks
                    )
                    : parsedLearning
            )
            agentPlan = GoutouAgentOperationPlan(
                timing: timing,
                subtextRead: subtextRead,
                forecast: forecast,
                threeMoves: threeMoves,
                momentsBait: momentsBait,
                dateBlueprint: dateBlueprint,
                selfLearning: mergedLearning
            )
        } else if let priorPlan = priorAgentPlan {
            agentPlan = priorPlan
        } else if let prior = resolvedPriorLearning {
            agentPlan = GoutouAgentOperationPlan(selfLearning: prior)
        } else {
            agentPlan = nil
        }

        let knownTags = detectKnownIntelTags(memories: memories)
        return GoutouLovePlaybook(
            personName: personName,
            intimacyScore: score,
            stage: stage,
            stageGoal: stageGoal,
            nextMilestone: nextMilestone,
            strategyBrief: strategyBrief,
            mustDo: mustDo.isEmpty ? ["接住对方情绪再抛轻松钩子", "控制字数与对方保持舒适匹配"] : Array(mustDo.prefix(3)),
            mustAvoid: mustAvoid.isEmpty ? ["禁止连环查户口式提问", "禁止暴露过度需求感或急于表白"] : Array(mustAvoid.prefix(3)),
            missingIntel: missingIntel,
            knownIntelTags: knownTags,
            confessionReadiness: confession,
            stopLoss: stopLoss,
            updatedAt: Date(),
            isFromLLM: estimated != nil,
            sourceFingerprint: (currentFingerprint?.isEmpty == false) ? currentFingerprint : previousFingerprint,
            agentPlan: agentPlan
        )
    }

    /// 本地实时初始态 / 断网兜底战略推演（确保键盘打开 0 毫秒就有完整推进框架与情报探测）。
    static func localBaseline(
        personName: String,
        memories: [String],
        warmthScore: Int,
        myCharRatio: Double = 0.5,
        lastIncoming: String = ""
    ) -> GoutouLovePlaybook {
        let clamped = min(100, max(0, warmthScore))
        let stage = GoutouLoveStage.stage(forIntimacy: clamped)
        let missing = detectMissingIntelLocally(memories: memories, limit: 3)
        let known = detectKnownIntelTags(memories: memories)

        // 本地及时止损初筛（真正深度判决优先由大模型覆盖）
        var stopLoss = GoutouStopLossVerdict.healthy
        let xray = GoutouSubtextXRay.inspect(lastIncoming)
        if xray.riskLevel >= 3 {
            stopLoss = GoutouStopLossVerdict(
                level: 3,
                badge: "🔴 触发红牌止损预警",
                reason: "检测到高危套路/情感消耗信号（\(xray.tacticName)），切忌继续盲目投入。",
                evidence: xray.realSubtext,
                action: "立刻停止讨好与解释，亮出边界并冷静观察对方诚意。",
                gracefulExitLine: xray.counterReplies.first ?? "感觉咱们节奏不太一致，先各自忙吧"
            )
        } else if myCharRatio >= 0.72 || xray.riskLevel == 2 {
            stopLoss = GoutouStopLossVerdict(
                level: 1,
                badge: "🟡 黄牌 · 降频保框架",
                reason: "你方投入明显高于对方或对方有敷衍推拉迹象，继续追发只会掉价。",
                evidence: "我方输出偏高，建议同步减字回撤，测试对方是否主动回流。",
                action: "接下来 24 小时减半回复字数，把精力拉回自己的生活。",
                gracefulExitLine: "看你最近挺忙的，那先不打扰你节奏，忙完有空再聊哈"
            )
        }

        return GoutouLovePlaybook(
            personName: personName,
            intimacyScore: clamped,
            stage: stage,
            stageGoal: stage.defaultGoal,
            nextMilestone: stage.defaultMilestone,
            strategyBrief: "当前阶段「\(stage.rawValue)」，优先围绕「\(stage.defaultGoal)」展开聊天；点上方「🧠 AI 推演关系战略」可结合完整聊天记录让大模型做深度推进与止损判决。",
            mustDo: ["先接情绪再自然延展话题", "顺手自然收集下方缺口情报"],
            mustAvoid: ["不要连续发问像审讯查户口", "不要在窗口未到时提前表白施压"],
            missingIntel: missing,
            knownIntelTags: known,
            confessionReadiness: defaultConfessionReadiness(score: clamped, stage: stage),
            stopLoss: stopLoss,
            updatedAt: Date(),
            isFromLLM: false
        )
    }

    static func detectKnownIntelTags(memories: [String]) -> [String] {
        let joined = memories.joined(separator: " ")
        var tags: [String] = []
        for item in twelveIntelDimensions {
            if item.keywords.contains(where: { joined.contains($0) }) {
                tags.append(item.dim)
            }
        }
        return tags
    }

    static func detectMissingIntelLocally(memories: [String], limit: Int = 3) -> [GoutouIntelGap] {
        let joined = memories.joined(separator: " ")
        var gaps: [GoutouIntelGap] = []
        for item in twelveIntelDimensions {
            let hasIt = item.keywords.contains(where: { joined.contains($0) })
            if !hasIt {
                gaps.append(GoutouIntelGap(dimension: item.dim, whyNeeded: item.why, naturalProbe: item.probe))
                if gaps.count >= limit { break }
            }
        }
        return gaps
    }

    private static func stopLossBadge(for level: Int) -> String {
        switch level {
        case 0: return "🟢 推进健康"
        case 1: return "🟡 降频保框架"
        case 2: return "🟠 冷冻回撤"
        default: return "🔴 建议及时止损"
        }
    }

    private static func defaultConfessionReadiness(score: Int, stage: GoutouLoveStage) -> String {
        switch stage {
        case .s1Icebreak, .s2Comfort:
            return "窗口未开（\(score)°）：严禁表白！先建立轻松高频聊天与共同兴趣锚点。"
        case .s3Attraction:
            return "升温蓄力中（\(score)°）：还差「轻度暧昧回馈 + 首次线下约会」，暂不挑明。"
        case .s4Ambiguity:
            return "已到约会黄金窗（\(score)°）：优先把线上暧昧转化为线下见面，见面后再看确认时机。"
        case .s5Locking:
            return "接近确立窗口（\(score)°）：再完成 1 次高氛围线下约会并验证专属感即可自然确认！"
        case .s6Confess:
            return "🔥 确认关系窗口已开（\(score)°）！挑下一次线下约会收尾或散步氛围高点自然牵手确立关系！"
        }
    }
}
