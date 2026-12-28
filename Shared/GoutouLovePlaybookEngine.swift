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

/// 顶级恋爱高手实时战略简报（App 与键盘实时同步，直接在键盘中呈现！）
struct GoutouLovePlaybook: Codable, Equatable {
    var personName: String
    var intimacyScore: Int                  // 0~100 AI 综合推算亲密度
    var stage: GoutouLoveStage              // S1~S6 当前所处恋爱推进阶段
    var stageGoal: String                   // 本阶段唯一核心目标
    var nextMilestone: String               // 晋级下一阶段的关键里程碑
    var strategyBrief: String               // 本轮恋爱高手整体打法思路（不是一句台词，而是为什么这么聊）
    var mustDo: [String]                    // 本轮必做 2 件事
    var mustAvoid: [String]                 // 本轮绝对禁忌 2 件事
    var missingIntel: [GoutouIntelGap]      // AI 当前最想了解女生的详细情报 + 自然套话
    var knownIntelTags: [String]            // 已掌握的女生情报维度标签
    var confessionReadiness: String         // 确认关系窗口评估（离确认关系还差什么）
    var stopLoss: GoutouStopLossVerdict     // AI 及时止损判决
    var updatedAt: Date
    var isFromLLM: Bool
    /// 本次推演对应的归一化聊天内容指纹：同一张截图/未发新消息时严格锁定亲密度，绝不随机抖动！
    var sourceFingerprint: String? = nil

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

    /// 构建发给大模型的「顶级恋爱高手全周期战略推演」Prompt 片段（供主 App 与键盘共用）。
    static func buildGrandmasterJSONSchemaPrompt(
        personName: String,
        relationship: String,
        memories: [String],
        ecgSummary: String,
        previousScore: Int
    ) -> String {
        let memText = memories.isEmpty ? "（当前情报极少，急需温和自然收集女生关键画像！）" : memories.prefix(16).joined(separator: "；")
        return """
        【顶级恋爱高手全周期战略引擎任务】
        你不仅是回消息助手，更是精通两性心理学、关系推进框架与风险控制的顶级恋爱军师。你的终极目标是：在尊重对方与保护用户尊严的前提下，帮用户通过「S1破冰(0-25°) → S2熟悉(26-45°) → S3吸引(46-65°) → S4暧昧(66-80°) → S5锁定(81-92°) → S6确认关系(93-100°)」一步一步推进并最终自然确认关系；若检测到持续冷暴力/画饼养鱼/严重单向内耗/情感操控，必须果断亮出「及时止损」判决，绝不让用户卑微内耗！

        当前对象：\(personName)（标签：\(relationship)，上次亲密度参考：\(previousScore)°）
        \(scoringRule)
        投入与心电参考：\(ecgSummary)
        已掌握女生档案情报：\(memText)

        请结合最新聊天记录深度推算，并在 JSON 中务必完整输出以下 `playbook` 对象：
        "playbook": {
          "intimacy_score": 0到100的整数(严格基于双方真实互动热度、主动度、情绪反馈与推进进度客观打分，绝不虚高),
          "stage": "S1 破冰|S2 熟悉|S3 吸引|S4 暧昧|S5 锁定|S6 确认",
          "stage_goal": "本阶段唯一核心目标(<=28字)",
          "next_milestone": "晋级下一阶段的具体里程碑事件(<=30字)",
          "strategy_brief": "顶级恋爱高手本轮整体打法思路：告诉用户此刻为什么要这样聊、怎么控节奏与拉升价值(40~90字)",
          "must_do": ["本轮必做动作1(<=22字)", "本轮必做动作2(<=22字)"],
          "must_avoid": ["本轮绝对禁忌1(<=22字)", "本轮绝对禁忌2(<=22字)"],
          "missing_intel": [
            {"dimension": "最急需了解的女生详细维度(如作息/约会偏好/感情观/雷区)", "why_needed": "为什么需要这项情报(<=24字)", "natural_probe": "一句极自然、绝不查户口的顺嘴微信问法"}
          ],
          "confession_readiness": "确认关系窗口评估：离确立关系还差哪1~2个关键验证信号，若已到窗口则给出自然确立策略(<=45字)",
          "stop_loss": {
            "level": 0正常推进/1黄牌降频保框架/2橙牌冷冻回撤/3红牌建议及时止损,
            "badge": "🟢 推进健康|🟡 降频保框架|🟠 冷冻回撤|🔴 建议及时止损",
            "reason": "客观犀利的止损或健康判断(<=45字)",
            "evidence": "从聊天中观察到的具体行为证据(<=36字)",
            "action": "此刻立刻执行的行动指令(<=36字)",
            "graceful_exit_line": "若level>=1给一句不卑微、体面亮底线或抽离的微信原话，否则留空"
          }
        }
        """
    }

    /// 宽容解析大模型返回的 `playbook` JSON 对象，缺省字段用智能本地框架补齐。
    static func parsePlaybook(
        from dict: [String: Any],
        personName: String,
        memories: [String],
        fallbackScore: Int,
        previousFingerprint: String? = nil,
        currentFingerprint: String? = nil,
        hasPriorLLMScore: Bool = false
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

        let stageGoal = ((pb["stage_goal"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? stage.defaultGoal
        let nextMilestone = ((pb["next_milestone"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? stage.defaultMilestone
        let strategyBrief = ((pb["strategy_brief"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "当前处于\(stage.rawValue)（\(score)°），保持情绪稳定与松弛感，顺着对方情绪切入并稳步推进至「\(nextMilestone)」。"

        let mustDo = ((pb["must_do"] as? [String]) ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let mustAvoid = ((pb["must_avoid"] as? [String]) ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var missingIntel: [GoutouIntelGap] = []
        if let rawIntel = pb["missing_intel"] as? [[String: Any]] {
            for item in rawIntel.prefix(3) {
                let dim = (item["dimension"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let why = (item["why_needed"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let probe = (item["natural_probe"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !dim.isEmpty && !probe.isEmpty {
                    missingIntel.append(GoutouIntelGap(dimension: dim, whyNeeded: why, naturalProbe: probe))
                }
            }
        }
        if missingIntel.isEmpty {
            missingIntel = detectMissingIntelLocally(memories: memories, limit: 2)
        }

        let confession = ((pb["confession_readiness"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? defaultConfessionReadiness(score: score, stage: stage)

        let stopLoss: GoutouStopLossVerdict
        if let sl = pb["stop_loss"] as? [String: Any] {
            let lvl = min(3, max(0, (sl["level"] as? Int) ?? 0))
            let badge = ((sl["badge"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? stopLossBadge(for: lvl)
            let reason = ((sl["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? GoutouStopLossVerdict.healthy.reason
            let evidence = (sl["evidence"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let action = (sl["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let exitLine = (sl["graceful_exit_line"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            stopLoss = GoutouStopLossVerdict(level: lvl, badge: badge, reason: reason, evidence: evidence, action: action, gracefulExitLine: exitLine)
        } else {
            stopLoss = .healthy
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
            sourceFingerprint: (currentFingerprint?.isEmpty == false) ? currentFingerprint : previousFingerprint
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
