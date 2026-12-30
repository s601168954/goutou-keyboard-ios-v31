import Foundation

// MARK: - 狗头军师 AI Agent OS 5.0 核心运行时（纯 Foundation，App / AppIntent / 键盘 / 测试全端共享）
//
// 1. GoutouSelfProfile        — 用户本人真实档案（Self OS），杜绝 AI 胡编你的城市/爱好/生活
// 2. GoutouTasteMemory        — 键盘 1 秒调教永久品味自学习（点一次「别油/更短/更撩」永久记住）
// 3. GoutouRollingStoryline   — 跨天连续剧情时间线 + 阶段推进目标 + 记忆有效期
// 4. GoutouTurnDiffEngine     — 跨屏自动差分真因果闭环（无需 App Group，对比绿/白气泡验证真实战果）
// 5. GoutouLiveCopilotGuard   — 微信打字零延迟活体副驾驶（平时安静，踩坑/大白话想法/卡壳秒级耳语）
// 6. GoutouAgentWebTools      — 现实世界联网检索（真实城市/店名/热映电影/天气/热梗，2s 强超时不阻塞）
// 7. GoutouPendingDraftCapsule / GoutouTwoStepPreview / GoutouKeyboardAgentMessage / GoutouVibeSteer / GoutouGoalMode

// MARK: - 1. 用户真实档案（Self OS）

struct GoutouSelfProfile: Codable, Equatable {
    var nickname: String
    var city: String
    var occupation: String
    var hobbiesAndLifestyle: String
    var personalityStyle: String
    var recentLifeStatus: String
    var datingBoundary: String
    var updatedAt: Date

    static let storageKey = "goutou.agent.self_profile.v1"

    init(
        nickname: String = "",
        city: String = "",
        occupation: String = "",
        hobbiesAndLifestyle: String = "",
        personalityStyle: String = "",
        recentLifeStatus: String = "",
        datingBoundary: String = "",
        updatedAt: Date = Date()
    ) {
        self.nickname = nickname
        self.city = city
        self.occupation = occupation
        self.hobbiesAndLifestyle = hobbiesAndLifestyle
        self.personalityStyle = personalityStyle
        self.recentLifeStatus = recentLifeStatus
        self.datingBoundary = datingBoundary
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nickname = (try? c.decode(String.self, forKey: .nickname)) ?? ""
        city = (try? c.decode(String.self, forKey: .city)) ?? ""
        occupation = (try? c.decode(String.self, forKey: .occupation)) ?? ""
        hobbiesAndLifestyle = (try? c.decode(String.self, forKey: .hobbiesAndLifestyle)) ?? ""
        personalityStyle = (try? c.decode(String.self, forKey: .personalityStyle)) ?? ""
        recentLifeStatus = (try? c.decode(String.self, forKey: .recentLifeStatus)) ?? ""
        datingBoundary = (try? c.decode(String.self, forKey: .datingBoundary)) ?? ""
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }

    var isEmpty: Bool {
        [nickname, city, occupation, hobbiesAndLifestyle, personalityStyle, recentLifeStatus, datingBoundary]
            .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var completionSummary: String {
        var parts: [String] = []
        if !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(city.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if !occupation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(occupation.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if !hobbiesAndLifestyle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(hobbiesAndLifestyle.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return parts.isEmpty ? "未填写（填 30 秒让智能体基于你的真实生活出招）" : parts.joined(separator: " · ")
    }

    func promptBlock() -> String {
        guard !isEmpty else {
            return "【用户本人档案】暂未填写（请勿替用户虚构养宠物、特定职业、特定城市或不存在的生活细节）。"
        }
        var lines: [String] = []
        let fields: [(String, String)] = [
            ("称呼", nickname),
            ("所在城市", city),
            ("职业与作息", occupation),
            ("真实爱好与生活", hobbiesAndLifestyle),
            ("性格底色", personalityStyle),
            ("近期状态", recentLifeStatus),
            ("原则与底线", datingBoundary),
        ]
        for (label, raw) in fields {
            let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { lines.append("- \(label)：\(v)") }
        }
        return """
        【用户本人真实档案（所有日常话术、约会提议与朋友圈必须贴合以下真实生活，严禁胡编不存在的宠物/习惯）】
        \(lines.joined(separator: "\n"))
        """
    }

    static func load(from defaults: UserDefaults = .standard) -> GoutouSelfProfile {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouSelfProfile.self, from: data)
        else { return GoutouSelfProfile() }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 2. 键盘 1 秒调教飞轮 + 永久品味自学习记忆（TasteMemory）

enum GoutouVibeSteer: String, Codable, CaseIterable, Identifiable {
    case shorter
    case flirtier
    case cooler
    case playful
    case inviteDate
    case lessCheesy

    var id: String { rawValue }

    var chipTitle: String {
        switch self {
        case .shorter: return "✂️更短"
        case .flirtier: return "🔥更撩"
        case .cooler: return "🧊更冷"
        case .playful: return "😂更皮"
        case .inviteDate: return "🎯约她"
        case .lessCheesy: return "🚫别油"
        }
    }

    var steeringDirective: String {
        switch self {
        case .shorter:
            return "立刻把所有回复压缩成 5~13 字的极简微信大白话，彻底删掉废话、铺垫和长句。"
        case .flirtier:
            return "拉高暧昧张力与轻推拉感，带点若有若无的坏笑和专属感，但保持松弛绝不油腻低俗。"
        case .cooler:
            return "立刻降温回撤、收回需求感：少字、淡定、把主导权和留白拉回来，绝不讨好或连环提问。"
        case .playful:
            return "更皮、更有生活化接梗与轻度反差调侃，让她忍不住笑着反驳你，别一本正经回答问题。"
        case .inviteDate:
            return "自然借当前话题埋下零压力、具体的线下见面/一起去某地钩子，给足台阶不显急切。"
        case .lessCheesy:
            return "刚才的版本太油/太装/太像网恋套路！彻底去掉土味情话、刻意反问和用力过猛的撩，改成完全像真实高质男生随口发出的干净人话。"
        }
    }

    var permanentTasteRule: String {
        switch self {
        case .shorter: return "偏好 6~14 字极简短句，严禁长篇大论"
        case .flirtier: return "适当保留轻推拉与暧昧张力，避免太平淡像普通同事"
        case .cooler: return "保持克制与低需求感，宁可留白绝不讨好追问"
        case .playful: return "优先轻松接梗与轻度幽默调侃，拒绝一本正经说教"
        case .inviteDate: return "窗口合适时积极埋下具体、低压力的线下见面钩子"
        case .lessCheesy: return "绝对禁止油腻土味情话、刻意装酷、用力过猛的反问"
        }
    }
}

enum GoutouGoalMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case warmUp
    case inviteDate
    case pullBack
    case steadyChat
    case gracefulExit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .warmUp: return "🔥升温"
        case .inviteDate: return "📅约出"
        case .pullBack: return "🧊拉扯"
        case .steadyChat: return "🤝稳聊"
        case .gracefulExit: return "🛡️收尾"
        }
    }

    var instruction: String {
        switch self {
        case .auto:
            return "根据当前截图氛围、时间差和剧情自动判断最优打法。"
        case .warmUp:
            return "明确目标【制造情绪波动与暧昧升温】：通过轻推拉、角色扮演或专属调侃打破平淡舒适区。"
        case .inviteDate:
            return "明确目标【自然推进线下见面】：顺着当前聊到的吃喝玩乐给出具体、低压力的模糊或精准邀约。"
        case .pullBack:
            return "明确目标【战略回撤拉回框架】：减少投入字数，不顺着她的话接到底，制造好奇与轻微可得性回撤。"
        case .steadyChat:
            return "明确目标【轻松稳聊建立信任】：低压力接住对方话题并自然延展，绝不查户口、不冒进。"
        case .gracefulExit:
            return "明确目标【体面收尾或亮明边界】：高价值结束当前回合，留好下次自然开场的余韵，不粘人。"
        }
    }
}

struct GoutouTasteMemory: Codable, Equatable {
    var rules: [String]
    var steerCounts: [String: Int]
    var updatedAt: Date

    static let storageKey = "goutou.agent.taste_memory.v1"

    init(rules: [String] = [], steerCounts: [String: Int] = [:], updatedAt: Date = Date()) {
        self.rules = rules
        self.steerCounts = steerCounts
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = (try? c.decode([String].self, forKey: .rules)) ?? []
        steerCounts = (try? c.decode([String: Int].self, forKey: .steerCounts)) ?? [:]
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }

    /// v5.0.2 (B3)：单次点按调教默认仅记临时微调次数，绝不直接锁死为永久铁律！
    /// 需显式调用 `addRule`（用户手动设定或跨 3 独立回合确认）才晋升长期规则。
    mutating func recordFeedback(_ steer: GoutouVibeSteer, promoteImmediately: Bool = false) {
        steerCounts[steer.rawValue, default: 0] += 1
        if promoteImmediately {
            addRule(steer.permanentTasteRule)
        }
        updatedAt = Date()
    }

    mutating func addRule(_ rawRule: String) {
        let clean = rawRule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return }
        rules.removeAll { $0 == clean }
        rules.insert(clean, at: 0)
        if rules.count > 10 {
            rules = Array(rules.prefix(10))
        }
        updatedAt = Date()
    }

    mutating func removeRule(_ rule: String) {
        rules.removeAll { $0 == rule }
        updatedAt = Date()
    }

    mutating func merge(with other: GoutouTasteMemory) {
        for r in other.rules.reversed() {
            addRule(r)
        }
        for (k, v) in other.steerCounts {
            steerCounts[k] = max(steerCounts[k] ?? 0, v)
        }
    }

    func promptBlock() -> String {
        guard !rules.isEmpty else { return "" }
        let body = rules.prefix(6).map { "- \($0)" }.joined(separator: "\n")
        return """
        【用户亲手调教出的铁律品味（最高优先级，违背必被打回！）】
        \(body)
        """
    }

    static func load(from defaults: UserDefaults = .standard) -> GoutouTasteMemory {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouTasteMemory.self, from: data)
        else { return GoutouTasteMemory() }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 3. 跨天连续剧情时间线（Rolling Storyline）

struct GoutouStorylineEpisode: Codable, Equatable, Identifiable {
    let id: UUID
    var dateLabel: String
    var summary: String
    var openHook: String
    var causalOutcome: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        dateLabel: String,
        summary: String,
        openHook: String = "",
        causalOutcome: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.dateLabel = dateLabel
        self.summary = summary
        self.openHook = openHook
        self.causalOutcome = causalOutcome
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        dateLabel = (try? c.decode(String.self, forKey: .dateLabel)) ?? ""
        summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        openHook = (try? c.decode(String.self, forKey: .openHook)) ?? ""
        causalOutcome = (try? c.decode(String.self, forKey: .causalOutcome)) ?? ""
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

struct GoutouRollingStoryline: Codable, Equatable {
    var activeGoal: String
    var goalProgress: Int // 0...100
    var episodes: [GoutouStorylineEpisode]
    var updatedAt: Date

    init(
        activeGoal: String = "",
        goalProgress: Int = 0,
        episodes: [GoutouStorylineEpisode] = [],
        updatedAt: Date = Date()
    ) {
        self.activeGoal = activeGoal
        self.goalProgress = min(100, max(0, goalProgress))
        self.episodes = episodes
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activeGoal = (try? c.decode(String.self, forKey: .activeGoal)) ?? ""
        goalProgress = min(100, max(0, (try? c.decode(Int.self, forKey: .goalProgress)) ?? 0))
        episodes = (try? c.decode([GoutouStorylineEpisode].self, forKey: .episodes)) ?? []
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
    }

    mutating func appendEpisode(summary: String, openHook: String = "", causalOutcome: String = "", goal: String? = nil, progress: Int? = nil) {
        let cleanSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanSummary.count >= 4 else { return }
        if let g = goal?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty {
            activeGoal = g
        }
        if let p = progress {
            goalProgress = min(100, max(0, p))
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "MM/dd HH:mm"
        let ep = GoutouStorylineEpisode(
            dateLabel: fmt.string(from: Date()),
            summary: cleanSummary,
            openHook: openHook.trimmingCharacters(in: .whitespacesAndNewlines),
            causalOutcome: causalOutcome.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if let first = episodes.first, first.summary == cleanSummary {
            episodes[0] = ep
        } else {
            episodes.insert(ep, at: 0)
            if episodes.count > 8 {
                episodes = Array(episodes.prefix(8))
            }
        }
        updatedAt = Date()
    }

    func promptBlock() -> String {
        guard !episodes.isEmpty || !activeGoal.isEmpty else { return "" }
        var lines: [String] = []
        if !activeGoal.isEmpty {
            lines.append("- 当前主线目标：\(activeGoal)（推进度约 \(goalProgress)%）")
        }
        for ep in episodes.prefix(4).reversed() {
            var row = "- [\(ep.dateLabel)] \(ep.summary)"
            if !ep.openHook.isEmpty { row += "｜未完钩子：\(ep.openHook)" }
            if !ep.causalOutcome.isEmpty { row += "｜战果：\(ep.causalOutcome)" }
            lines.append(row)
        }
        return """
        【跨天连续剧情时间线（切忌失忆重复聊旧话题，要顺着主线推进！）】
        \(lines.joined(separator: "\n"))
        """
    }
}

// MARK: - 4. 跨屏自动差分 · 真因果复盘引擎（TurnDiffEngine，零 App Group 实现真闭环）

struct GoutouTurnDiffReport: Codable, Equatable {
    enum ReactionSignal: String, Codable {
        case warmedUp = "升温积极"
        case neutral = "平稳接话"
        case cooledDown = "偏冷敷衍"
        case awaitingReply = "对方暂未回"
    }

    var userActualSent: [String]
    var matchedPreviousSuggestion: String?
    var userEditedOrImprovised: Bool
    var otherActualReplies: [String]
    var timeGapHint: String?
    var signal: ReactionSignal
    var summaryLine: String
    /// v5.0.2 (B1)：附带独立语义言语行为评估，彻底取代字数/问号启发式升温/偏冷误判！
    var semanticEvaluation: GoutouSemanticEvaluation? = nil

    func promptBlock() -> String {
        guard !userActualSent.isEmpty else { return "" }
        let sentStr = userActualSent.joined(separator: " / ")
        let adoptNote: String
        if let matched = matchedPreviousSuggestion {
            adoptNote = "（用户采纳了上次军师推荐「\(matched)」）"
        } else if userEditedOrImprovised {
            adoptNote = "（用户未原样采用推荐，注意核实是否仅做表达调整）"
        } else {
            adoptNote = ""
        }
        let replyStr = otherActualReplies.isEmpty ? "（对方暂未回复）" : otherActualReplies.joined(separator: " / ")
        let gapStr = (timeGapHint?.isEmpty == false) ? "（时间间隔提示：\(timeGapHint!)）" : ""
        let actNote: String
        if let sem = semanticEvaluation, sem.act != .unknown {
            actNote = "（语义动作：\(sem.act.rawValue) / 作用域：\(sem.scope.rawValue)）"
        } else {
            actNote = ""
        }
        return """
        【上一轮事实差分（跨屏对齐，语义与温度分开记录）】
        - 用户实际发出：\(sentStr)\(adoptNote)
        - 对方回应\(gapStr)：\(replyStr)
        - 语义判读\(actNote)：\(signal.rawValue) — \(summaryLine)
        """
    }
}

enum GoutouTurnDiffEngine {

    private static func norm(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// 对比「上一屏消息」与「本屏新消息」+「上一轮推荐回复」+「本屏捕获的时间戳」，自动还原用户实际发出与对方真实反应。
    static func compute(
        previousMessages: [GoutouChatClipboardMessage],
        previousSuggestedReplies: [String],
        currentMessages: [GoutouChatClipboardMessage],
        timestamps: [String] = []
    ) -> GoutouTurnDiffReport? {
        guard !previousMessages.isEmpty, !currentMessages.isEmpty else { return nil }
        let prevNorm = previousMessages.map { ($0.role, norm($0.text)) }.filter { !$0.1.isEmpty }
        let curNorm = currentMessages.map { ($0.role, norm($0.text), $0.text) }.filter { !$0.1.isEmpty }
        guard !prevNorm.isEmpty, !curNorm.isEmpty else { return nil }

        // 找到上一屏最底端锚点消息在本屏中的最新出现位置
        var anchorIndex: Int? = nil
        let tailAnchors = Array(prevNorm.suffix(3)).reversed()
        for anchor in tailAnchors {
            if let idx = curNorm.lastIndex(where: { $0.0 == anchor.0 && ($0.1 == anchor.1 || ($0.1.count >= 4 && anchor.1.count >= 4 && ($0.1.contains(anchor.1) || anchor.1.contains($0.1)))) }) {
                anchorIndex = idx
                break
            }
        }
        guard let anchorIdx = anchorIndex, anchorIdx + 1 < curNorm.count else { return nil }

        let newlyAdded = Array(curNorm[(anchorIdx + 1)...])
        // 抽取紧跟锚点之后用户发出的消息，以及用户发完后对方的真实回应
        var userSent: [String] = []
        var otherAfterUser: [String] = []
        var seenUser = false
        for item in newlyAdded {
            if item.0 == .me {
                if otherAfterUser.isEmpty {
                    seenUser = true
                    userSent.append(item.2)
                }
            } else if seenUser {
                otherAfterUser.append(item.2)
            }
        }
        guard !userSent.isEmpty else { return nil }

        // 比对用户实际发出的话是否命中上一轮推荐
        let normSuggestions = previousSuggestedReplies.map { ($0, norm($0)) }.filter { !$0.1.isEmpty }
        let sentJoinedNorm = norm(userSent.joined())
        let matched = normSuggestions.first { sug in
            sug.1 == sentJoinedNorm ||
            (sug.1.count >= 4 && sentJoinedNorm.count >= 4 && (sug.1.contains(sentJoinedNorm) || sentJoinedNorm.contains(sug.1)))
        }?.0

        let gapHint = summarizeTimeGap(from: timestamps)
        let signal: GoutouTurnDiffReport.ReactionSignal
        let summaryLine: String
        var semEval: GoutouSemanticEvaluation? = nil
        if otherAfterUser.isEmpty {
            signal = .awaitingReply
            summaryLine = "对方暂未回复，先保持克制不要连环追发。"
        } else {
            // v5.0.2 (B1)：彻底废除字数 >= 14 / 问号 = 升温、短「好」= 偏冷的弱智启发式！
            // 语义言语行为与温度严格分离，默认保持 .neutral，交由语义规则与后续上下文核实。
            let combinedReply = otherAfterUser.joined(separator: " ")
            let priorLine = userSent.last
            let evaluated = GoutouSemanticEvaluator.evaluate(priorMessage: priorLine, incomingMessage: combinedReply)
            semEval = evaluated
            signal = .neutral
            switch evaluated.act {
            case .stop where evaluated.scope == .contact:
                summaryLine = "对方已明确要求停止联系（不计升温/偏冷，优先执行停手边界）。"
            case .confirm where evaluated.scope == .plan:
                summaryLine = "对方已明确确认该约定（不凭字数判冷淡，简短收口即可）。"
            case .decline where evaluated.scope == .place:
                summaryLine = "对方仅拒绝该地点，原定时间证据仍保留。"
            case .reschedule:
                let hint = evaluated.proposedTimeHint ?? "其他时间"
                summaryLine = "对方提出改期至\(hint)（尚未最终确认，保持中性）。"
            default:
                summaryLine = "对方已回复 \(otherAfterUser.count) 条（保持中性语义记录，不凭字数/问号硬判升降温）。"
            }
        }

        return GoutouTurnDiffReport(
            userActualSent: userSent,
            matchedPreviousSuggestion: matched,
            userEditedOrImprovised: matched == nil && !previousSuggestedReplies.isEmpty,
            otherActualReplies: otherAfterUser,
            timeGapHint: gapHint,
            signal: signal,
            summaryLine: summaryLine,
            semanticEvaluation: semEval
        )
    }

    static func summarizeTimeGap(from timestamps: [String]) -> String? {
        let clean = timestamps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard let last = clean.last else { return nil }
        if clean.count >= 2 {
            let prev = clean[clean.count - 2]
            if prev != last {
                return "出现时间跨度：\(prev) → \(last)"
            }
        }
        return "最新时间戳：\(last)"
    }
}

// MARK: - 5. 微信键盘实时活体副驾驶（Live Copilot Guard，<0.5ms 零延迟耳语哨兵）

enum GoutouWhisperCue: Equatable {
    case silent
    case riskAlert(badge: String, reason: String, rewriteHint: String)
    case intentTransform(badge: String, rawIntent: String)
    case ghostContinue(badge: String, partialDraft: String)
    case pendingCapsule(badge: String, capsule: GoutouPendingDraftCapsule)
}

enum GoutouLiveCopilotGuard {

    private static let highRiskPatterns: [(keywords: [String], badge: String, reason: String, hint: String)] = [
        (["怎么不回", "为什么不回", "咋不回", "回我一下", "还在吗", "人呢？", "人呢?"], "⚠️ 追问掉价 · 点此秒改", "连环追问极易暴露低价值与需求感", "把追问改成轻松不粘人的高价值幽默拉回句"),
        (["在干嘛", "干嘛呢", "忙什么呢", "睡了吗", "吃了吗"], "💡 查户口易冷场 · 点此升级", "干巴巴查户口容易让女生懒得接", "改成带画面感或轻推拉的自然开场句"),
        (["好吧", "那你早点睡", "晚安吧", "早点休息吧", "打扰了", "不打扰你"], "⚠️ 聊天终结者 · 点此加钩子", "委屈/敷衍收尾直接把天聊死", "改成体面松弛且留有下次悬念的收尾句"),
        (["多喝热水", "辛苦了", "注意休息", "加油哦", "抱抱"], "⚠️ 像直男/AI · 点此去套话", "空洞安慰毫无情绪价值", "改成真正走心或带一点俏皮调侃的共情句"),
        (["我错了别生气", "你别生气", "对不起我错了", "求你了", "我真的好喜欢你"], "🛑 过度卑微 · 点此保框架", "无底线滑跪讨好会迅速消耗吸引力", "改成情绪稳定、不卑不亢且高情商的表达"),
    ]

    private static let intentPrefixes: [String] = [
        "想约她", "怎么约", "想拒绝", "不想借", "怎么拒绝", "怎么回", "帮我回", "帮我问",
        "怎么哄", "怎么夸", "怎么撩", "想问她", "不知道怎么", "不知怎么", "帮我编", "想推掉",
        "怎么冷", "想冷她", "帮我写", "怎么破冰", "怎么开场",
    ]

    /// 实时检测用户正在微信输入框里敲的字：平时 100% 保持安静，只在踩坑/写心里话想法/卡壳时轻声提示！
    static func inspect(
        draft rawDraft: String,
        intimacyScore: Int = 20,
        lastOtherReplyLength: Int = 20,
        pendingCapsule: GoutouPendingDraftCapsule? = nil
    ) -> GoutouWhisperCue {
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.isEmpty {
            if let cap = pendingCapsule {
                return .pendingCapsule(badge: cap.topBarLabel(), capsule: cap)
            }
            return .silent
        }
        // 已输入 // 或 / 短令时交由专门指令路由，不重复干扰
        if draft.hasPrefix("//") || draft.hasPrefix("／／") || draft.hasPrefix("/") {
            return .silent
        }

        // 1. 识别大白话内心意图（不用记任何 // 语法！）
        if draft.count >= 4 && draft.count <= 48 {
            if intentPrefixes.contains(where: { draft.hasPrefix($0) || draft.contains($0) }) {
                return .intentTransform(badge: "🧠 想法变原话 · 点此生成", rawIntent: draft)
            }
        }

        // 2. 低亲密度表白/施压拦截
        if intimacyScore < 65 && (draft.contains("做我女朋友") || draft.contains("在一起吧") || draft.contains("你喜欢我吗")) {
            return .riskAlert(
                badge: "🛑 窗口未开忌表白 · 点此救场",
                reason: "当前亲密度 \(intimacyScore)° 强行表白极易逼退对方",
                rewriteHint: "把强行表白改成不施压的暧昧试探或轻松夸奖"
            )
        }

        // 3. 高危踩坑句实时预警
        for rule in highRiskPatterns {
            if rule.keywords.contains(where: { draft.contains($0) }) {
                return .riskAlert(badge: rule.badge, reason: rule.reason, rewriteHint: rule.hint)
            }
        }

        // 4. 投入失衡小作文拦截（对方很短但你打了 42 字以上）
        if draft.count >= 42 && lastOtherReplyLength > 0 && lastOtherReplyLength <= 12 {
            return .riskAlert(
                badge: "⚠️ 字数过多显讨好 · 点此精简",
                reason: "对方仅回 \(lastOtherReplyLength) 字，你已写 \(draft.count) 字易失衡",
                rewriteHint: "保留核心意思，精简压成 15 字以内松弛短句"
            )
        }

        // 5. 半句卡壳续写（8~26字且未以句末标点结束，轻提示不抢焦）
        if draft.count >= 8 && draft.count <= 26 {
            let endChars = CharacterSet(charactersIn: "。！？!?~～")
            if let lastScalar = draft.unicodeScalars.last, !endChars.contains(lastScalar) {
                return .ghostContinue(badge: "✨ 顺着续写钩子", partialDraft: draft)
            }
        }

        return .silent
    }
}

// MARK: - 6. 键盘内待发胶囊 + 两步自博弈预演 + 键盘内原生对话消息

struct GoutouPendingDraftCapsule: Codable, Equatable, Identifiable {
    let id: UUID
    var personName: String
    var text: String
    var reason: String
    var readyAt: Date

    static let storageKey = "goutou.agent.pending_capsule.v1"

    init(id: UUID = UUID(), personName: String, text: String, reason: String = "", readyAt: Date) {
        self.id = id
        self.personName = personName
        self.text = text
        self.reason = reason
        self.readyAt = readyAt
    }

    var isReadyNow: Bool { Date() >= readyAt }

    func topBarLabel(now: Date = Date()) -> String {
        let diff = Int(readyAt.timeIntervalSince(now))
        if diff <= 0 {
            return "📌 到点可发 · 点此填入"
        }
        let mins = max(1, (diff + 59) / 60)
        return "📌 晾\(mins)m后发 · 点此填入"
    }

    static func load(from defaults: UserDefaults = .standard) -> GoutouPendingDraftCapsule? {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouPendingDraftCapsule.self, from: data)
        else { return nil }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
    }
}

/// 单句「⚔️ 两步自博弈预演」结果：看清发出后她会怎么回 + 她真实OS + 下一句你怎么接 + 精修版
struct GoutouTwoStepPreview: Codable, Equatable {
    var candidateText: String
    var herPredictedReply: String
    var herInnerOS: String
    var attractionDelta: Int
    var verdict: String
    var yourNextMove: String
    var upgradedCandidate: String

    static func parse(from dict: [String: Any], candidate: String) -> GoutouTwoStepPreview? {
        func s(_ k: String) -> String {
            (dict[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let her = s("predicted_reply").isEmpty ? s("her_reply") : s("predicted_reply")
        let os = s("inner_monologue").isEmpty ? s("her_os") : s("inner_monologue")
        let next = s("your_next_move").isEmpty ? s("next_move") : s("your_next_move")
        guard !her.isEmpty || !os.isEmpty else { return nil }
        let delta: Int = {
            if let i = dict["attraction_delta"] as? Int { return max(-5, min(5, i)) }
            if let str = dict["attraction_delta"] as? String, let i = Int(str) { return max(-5, min(5, i)) }
            return 1
        }()
        return GoutouTwoStepPreview(
            candidateText: candidate,
            herPredictedReply: her,
            herInnerOS: os,
            attractionDelta: delta,
            verdict: s("verdict").isEmpty ? (delta >= 2 ? "🟢 高胜率推荐" : (delta <= -1 ? "🔴 易掉价建议换精修版" : "🟡 稳健可用")) : s("verdict"),
            yourNextMove: next,
            upgradedCandidate: s("upgraded_reply")
        )
    }
}

struct GoutouKeyboardAgentMessage: Codable, Equatable, Identifiable {
    let id: UUID
    var isUser: Bool
    var text: String
    var suggestedLines: [String]
    var worldContextNote: String?
    var timestamp: Date
    /// v5.0.4：键盘多步 ReAct 思考轨迹、沙盘两步分支、第三条路与一键转目标建议（均带默认值保持旧版 JSON 100% 兼容）
    var reasoningTrace: [String]? = nil
    var sandboxBranches: [String]? = nil
    var suggestedGoal: String? = nil
    /// v5.0.6：Goutou Code 自主多轮工具调用结果（孪生压测结论 / 档案变动可撤回标记 / 已排程跨天闭环）
    var twinVerdict: String? = nil
    var dossierUpdated: Bool? = nil
    var scheduledLoopTitle: String? = nil

    init(
        id: UUID = UUID(),
        isUser: Bool,
        text: String,
        suggestedLines: [String] = [],
        worldContextNote: String? = nil,
        timestamp: Date = Date(),
        reasoningTrace: [String]? = nil,
        sandboxBranches: [String]? = nil,
        suggestedGoal: String? = nil,
        twinVerdict: String? = nil,
        dossierUpdated: Bool? = nil,
        scheduledLoopTitle: String? = nil
    ) {
        self.id = id
        self.isUser = isUser
        self.text = text
        self.suggestedLines = suggestedLines
        self.worldContextNote = worldContextNote
        self.timestamp = timestamp
        self.reasoningTrace = reasoningTrace
        self.sandboxBranches = sandboxBranches
        self.suggestedGoal = suggestedGoal
        self.twinVerdict = twinVerdict
        self.dossierUpdated = dossierUpdated
        self.scheduledLoopTitle = scheduledLoopTitle
    }
}

// MARK: - 7. 现实世界联网检索与真实时间上下文工具（GoutouAgentWebTools，2s 强超时永不阻塞）

enum GoutouAgentWebTools {

    /// 当前真实日期、星期与时段描述（杜绝 AI 不知道现在是周五晚还是周一早！）
    static func currentRealTimeContext(city: String = "", now: Date = Date()) -> String {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let weekdayIdx = cal.component(.weekday, from: now)
        let weekdays = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekday = (1...7).contains(weekdayIdx) ? weekdays[weekdayIdx] : ""
        let period: String
        switch hour {
        case 0..<5: period = "凌晨深夜（注意克制，除非双方都在夜聊否则慎发）"
        case 5..<9: period = "早晨"
        case 9..<12: period = "上午"
        case 12..<14: period = "午休时段"
        case 14..<18: period = "下午"
        case 18..<22: period = "晚间黄金聊天时段"
        default: period = "睡前暧昧/放松时段"
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy年MM月dd日 HH:mm"
        let cityPart = city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "，用户所在城市：\(city.trimmingCharacters(in: .whitespacesAndNewlines))"
        return "当前真实时间：\(fmt.string(from: now))（\(weekday)·\(period)\(cityPart)）"
    }

    private static let worldTriggerKeywords: [String] = [
        "吃", "餐厅", "火锅", "日料", "烧烤", "咖啡", "奶茶", "酒吧", "探店", "甜品",
        "电影", "看片", "剧", "综艺", "演唱会", "音乐节", "看展", "展览", "博物馆",
        "周末去哪", "去哪玩", "旅游", "天气", "下雨", "降温", "梗", "什么意思", "搜一下", "推荐",
    ]

    /// 判断聊天内容或问题是否触发现实世界联网检索（提取精简检索词）。
    static func extractSearchQuery(from text: String, city: String = "") -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return nil }
        guard worldTriggerKeywords.contains(where: { clean.contains($0) }) else { return nil }
        let cityClean = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let snippet = String(clean.prefix(36))
        if !cityClean.isEmpty && !snippet.contains(cityClean) {
            return "\(cityClean) \(snippet)"
        }
        return snippet
    }

    private static let chinaCityCoords: [(name: String, lat: Double, lon: Double)] = [
        ("北京", 39.9042, 116.4074), ("上海", 31.2304, 121.4737), ("广州", 23.1291, 113.2644),
        ("深圳", 22.5431, 114.0579), ("杭州", 30.2741, 120.1551), ("成都", 30.5728, 104.0668),
        ("南京", 32.0603, 118.7969), ("武汉", 30.5928, 114.3055), ("西安", 34.3416, 108.9398),
        ("重庆", 29.4316, 106.9123), ("苏州", 31.2989, 120.5853), ("天津", 39.3434, 117.3616),
        ("长沙", 28.2282, 112.9388), ("青岛", 36.0671, 120.3826), ("厦门", 24.4798, 118.0894),
        ("郑州", 34.7466, 113.6253), ("大连", 38.9140, 121.6147), ("沈阳", 41.8057, 123.4315),
        ("哈尔滨", 45.8038, 126.5350), ("昆明", 24.8801, 102.8329), ("合肥", 31.8206, 117.2272),
        ("福州", 26.0745, 119.2965), ("济南", 36.6512, 117.1201), ("宁波", 29.8683, 121.5440),
        ("无锡", 31.4912, 120.3119), ("珠海", 22.2707, 113.5767), ("三亚", 18.2528, 109.5120),
        ("香港", 22.3193, 114.1694),
    ]

    static func resolveCityCoordinates(in text: String) -> (city: String, lat: Double, lon: Double)? {
        for item in chinaCityCoords where text.contains(item.name) {
            return (item.name, item.lat, item.lon)
        }
        return nil
    }

    static func weatherCodeDescription(_ code: Int) -> String {
        switch code {
        case 0: return "晴"
        case 1, 2: return "少云/多云"
        case 3: return "阴"
        case 45, 48: return "有雾"
        case 51, 53, 55: return "毛毛雨"
        case 61, 63, 65: return "降雨"
        case 71, 73, 75: return "降雪"
        case 80, 81, 82: return "阵雨"
        case 95, 96, 99: return "雷阵雨"
        default: return "多云"
        }
    }

    /// 极速轻量联网检索（v5.0.5：支持博查/Tavily/高德 POI 可选密钥源 + 国内直连 Open-Meteo 实时天气 & 百度百科免 Key 源 + DuckDuckGo/Wiki 兜底；严格 ≤2.2s 超时绝不阻塞）。
    static func fetchLiveSnippet(
        query: String,
        provider: String = "auto",
        apiKey: String = "",
        timeoutSeconds: TimeInterval = 2.2
    ) async -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else { return nil }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeoutSeconds
        cfg.timeoutIntervalForResource = timeoutSeconds + 0.5
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        let cleanProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        // 0A. 可选增强源：博查 Bocha AI 中文搜索（国内直连）
        if cleanProvider == "bocha", !cleanKey.isEmpty,
           let url = URL(string: "https://api.bochaai.com/v1/web-search") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = timeoutSeconds
            req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["query": trimmed, "count": 3, "summary": true])
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let dataObj = root["data"] as? [String: Any],
               let webPages = dataObj["webPages"] as? [String: Any],
               let values = webPages["value"] as? [[String: Any]] {
                let items = values.prefix(3).compactMap { v -> String? in
                    let name = (v["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let snip = ((v["summary"] as? String) ?? (v["snippet"] as? String) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if name.isEmpty && snip.isEmpty { return nil }
                    return name.isEmpty ? String(snip.prefix(80)) : "\(String(name.prefix(24)))：\(String(snip.prefix(64)))"
                }
                if !items.isEmpty { return items.joined(separator: "；") }
            }
        }

        // 0B. 可选增强源：Tavily Search
        if cleanProvider == "tavily", !cleanKey.isEmpty,
           let url = URL(string: "https://api.tavily.com/search") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = timeoutSeconds
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "api_key": cleanKey, "query": trimmed, "max_results": 3, "include_answer": true
            ])
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let ans = (root["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !ans.isEmpty {
                    return String(ans.prefix(180))
                }
                if let results = root["results"] as? [[String: Any]] {
                    let items = results.prefix(3).compactMap { r -> String? in
                        let title = (r["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let content = (r["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        guard !title.isEmpty || !content.isEmpty else { return nil }
                        return "\(String(title.prefix(24)))：\(String(content.prefix(64)))"
                    }
                    if !items.isEmpty { return items.joined(separator: "；") }
                }
            }
        }

        // 0C. 可选增强源：高德地图 POI 检索（国内真实餐厅/看展/咖啡馆地址）
        if cleanProvider == "amap", !cleanKey.isEmpty,
           let keyEnc = cleanKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://restapi.amap.com/v3/place/text?key=\(keyEnc)&keywords=\(encoded)&offset=3&extensions=base") {
            var req = URLRequest(url: url)
            req.timeoutInterval = timeoutSeconds
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let pois = root["pois"] as? [[String: Any]] {
                let items = pois.prefix(3).compactMap { p -> String? in
                    guard let name = (p["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
                    let addr = (p["address"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return addr.isEmpty ? name : "\(name)(\(String(addr.prefix(24))))"
                }
                if !items.isEmpty { return "真实地点：\(items.joined(separator: "；"))" }
            }
        }

        // 1. 国内免 Key 实时天气（Open-Meteo，直连极快）
        let weatherTriggers = ["天气", "下雨", "气温", "降温", "穿什么", "带伞", "冷不冷", "热不热"]
        if weatherTriggers.contains(where: { trimmed.contains($0) }),
           let loc = resolveCityCoordinates(in: trimmed),
           let weatherURL = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(loc.lat)&longitude=\(loc.lon)&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=2&timezone=Asia%2FShanghai") {
            var req = URLRequest(url: weatherURL)
            req.timeoutInterval = timeoutSeconds
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let current = root["current"] as? [String: Any],
               let temp = current["temperature_2m"] as? Double {
                let code = (current["weather_code"] as? Int) ?? 0
                let desc = weatherCodeDescription(code)
                var line = "\(loc.city)实时天气：\(desc) \(Int(temp.rounded()))°C"
                if let daily = root["daily"] as? [String: Any],
                   let tmax = (daily["temperature_2m_max"] as? [Double])?.first,
                   let tmin = (daily["temperature_2m_min"] as? [Double])?.first {
                    line += "（今日 \(Int(tmin.rounded()))~\(Int(tmax.rounded()))°C"
                    if let pop = (daily["precipitation_probability_max"] as? [Int])?.first, pop >= 30 {
                        line += "，降水概率 \(pop)%"
                    }
                    line += "）"
                }
                return line
            }
        }

        // 2. 国内免 Key 词条摘要（百度百科公开接口，适合电影/剧集/景点/热词）
        let baikeKeyword = trimmed.split(separator: " ").last.map(String.init) ?? trimmed
        if let bkEncoded = baikeKeyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let baikeURL = URL(string: "https://baike.baidu.com/api/openapi/BaikeLemmaCardApi?scope=103&format=json&appid=379020&bk_key=\(bkEncoded)&bk_length=120") {
            var req = URLRequest(url: baikeURL)
            req.timeoutInterval = timeoutSeconds
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let abstract = (root["abstract"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !abstract.isEmpty {
                let title = (root["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? baikeKeyword
                return "\(title)：\(String(abstract.prefix(140)))"
            }
        }

        // 3. 尝试 DuckDuckGo Instant Answer
        if let url = URL(string: "https://api.duckduckgo.com/?q=\(encoded)&format=json&no_html=1&skip_disambig=1") {
            var req = URLRequest(url: url)
            req.timeoutInterval = timeoutSeconds
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var snippets: [String] = []
                if let abstract = (obj["AbstractText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !abstract.isEmpty {
                    snippets.append(String(abstract.prefix(160)))
                }
                if let related = obj["RelatedTopics"] as? [[String: Any]] {
                    for item in related.prefix(3) {
                        if let t = (item["Text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                            snippets.append(String(t.prefix(90)))
                        }
                    }
                }
                if !snippets.isEmpty {
                    return snippets.joined(separator: "；")
                }
            }
        }

        // 4. 尝试中文维基百科摘要检索（适合剧集/电影/地点/热点名词）
        if let wikiURL = URL(string: "https://zh.wikipedia.org/w/api.php?action=query&list=search&srsearch=\(encoded)&srlimit=2&format=json&utf8=1") {
            var req = URLRequest(url: wikiURL)
            req.timeoutInterval = timeoutSeconds
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let q = root["query"] as? [String: Any],
               let arr = q["search"] as? [[String: Any]] {
                let texts = arr.compactMap { item -> String? in
                    guard let title = item["title"] as? String else { return nil }
                    let rawSnip = (item["snippet"] as? String) ?? ""
                    let cleanSnip = rawSnip.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    return cleanSnip.isEmpty ? title : "\(title)：\(String(cleanSnip.prefix(80)))"
                }
                if !texts.isEmpty {
                    return texts.joined(separator: "；")
                }
            }
        }

        return nil
    }
}
