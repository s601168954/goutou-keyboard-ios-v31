import Foundation

// MARK: - 1. 狗头超级智能体 · 定时战术任务（精准控节奏，到点提醒出手！）

struct GoutouAgentMission: Codable, Equatable, Identifiable {
    let id: UUID
    var personName: String
    var title: String
    var actionType: String      // "延迟回复" | "朋友圈狙击" | "黄金破冰" | "邀约落地" | "战略冷冻"
    var scheduledAt: Date
    var script: String          // 到点可直接发送的微信话术或朋友圈文案
    var reason: String          // 为什么选这个时间点出手
    var isCompleted: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        personName: String,
        title: String,
        actionType: String = "延迟回复",
        scheduledAt: Date,
        script: String,
        reason: String = "",
        isCompleted: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.personName = personName
        self.title = title
        self.actionType = actionType
        self.scheduledAt = scheduledAt
        self.script = script
        self.reason = reason
        self.isCompleted = isCompleted
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        personName = (try? c.decode(String.self, forKey: .personName)) ?? "对方"
        title = (try? c.decode(String.self, forKey: .title)) ?? "节奏跟进"
        actionType = (try? c.decode(String.self, forKey: .actionType)) ?? "延迟回复"
        scheduledAt = (try? c.decode(Date.self, forKey: .scheduledAt)) ?? Date()
        script = (try? c.decode(String.self, forKey: .script)) ?? ""
        reason = (try? c.decode(String.self, forKey: .reason)) ?? ""
        isCompleted = (try? c.decode(Bool.self, forKey: .isCompleted)) ?? false
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }

    func countdownText(now: Date = Date()) -> String {
        if isCompleted { return "✅ 已执行" }
        let secs = Int(scheduledAt.timeIntervalSince(now))
        if secs <= 0 {
            return "🔥 已到最佳出手窗口"
        }
        if secs < 3600 {
            let mins = max(1, (secs + 59) / 60)
            return "⏳ 建议 \(mins) 分钟后出手"
        }
        let hours = secs / 3600
        let remMins = (secs % 3600) / 60
        return remMins > 0 ? "⏳ \(hours)小时\(remMins)分后出手" : "⏳ \(hours)小时后出手"
    }

    var isDue: Bool {
        !isCompleted && scheduledAt <= Date()
    }
}

enum GoutouAgentMissionStore {
    static let storageKey = "goutou.agent.missions.v1"
    private static let maxStored = 24

    static func load(from defaults: UserDefaults = .standard) -> [GoutouAgentMission] {
        guard let data = defaults.data(forKey: storageKey) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([GoutouAgentMission].self, from: data)) ?? []
    }

    static func save(_ missions: [GoutouAgentMission], to defaults: UserDefaults = .standard) {
        let trimmed = Array(missions.sorted { $0.scheduledAt < $1.scheduledAt }.prefix(maxStored))
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(trimmed) {
            defaults.set(data, forKey: storageKey)
        }
    }

    @discardableResult
    static func upsert(_ mission: GoutouAgentMission, in defaults: UserDefaults = .standard) -> [GoutouAgentMission] {
        var list = load(from: defaults)
        if let idx = list.firstIndex(where: { $0.id == mission.id }) {
            list[idx] = mission
        } else {
            list.insert(mission, at: 0)
        }
        save(list, to: defaults)
        return list
    }

    @discardableResult
    static func markCompleted(id: UUID, in defaults: UserDefaults = .standard) -> [GoutouAgentMission] {
        var list = load(from: defaults)
        if let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx].isCompleted = true
        }
        save(list, to: defaults)
        return list
    }

    @discardableResult
    static func remove(id: UUID, in defaults: UserDefaults = .standard) -> [GoutouAgentMission] {
        var list = load(from: defaults)
        list.removeAll { $0.id == id }
        save(list, to: defaults)
        return list
    }
}

// MARK: - 2. 对抗预演引擎（发前克隆 TA 模拟真实反应 + 心动/防备双指标 + 一键精修必杀版）

struct GoutouAdversarialSimulation: Codable, Equatable {
    var draftText: String
    var predictedReply: String      // 模拟对方大概率发给你的微信原话
    var innerMonologue: String      // 对方看到这句时的真实内心 OS（第一人称）
    var attractionDelta: Int        // -10 ... +10 心动度变化
    var defenseDelta: Int           // -10 ... +10 防备/反感度变化（负值表示降低防备）
    var verdictBadge: String        // "🟢 高胜率·可直接发" | "🟡 有优化空间" | "🔴 易掉价·建议换精修版"
    var critique: String            // 犀利一针见血的问题诊断
    var upgradedReply: String       // 消除防备、拉满吸引力的零 AI 味精修升级版

    static func buildPrompt(
        personName: String,
        relationship: String,
        memories: [String],
        recentChat: String,
        selfLearning: GoutouAgentSelfLearning?,
        voiceMirror: String,
        dnaBlock: String,
        draft: String
    ) -> (system: String, user: String) {
        let memLines = memories.isEmpty ? "（暂无）" : memories.prefix(12).map { "- \($0)" }.joined(separator: "\n")
        var opsNote = ""
        if let sl = selfLearning {
            var parts: [String] = []
            if !sl.operatingThesis.isEmpty { parts.append("总方针：\(sl.operatingThesis)") }
            if !sl.effectiveTactics.isEmpty { parts.append("吃这一套：\(sl.effectiveTactics.joined(separator: "、"))") }
            if !sl.failedTactics.isEmpty { parts.append("雷区打法：\(sl.failedTactics.joined(separator: "、"))") }
            opsNote = parts.joined(separator: "；")
        }

        let system = """
        你是「狗头军师 · 双核对抗预演智能体」。请同时扮演两个角色完成一次极其真实的发前压力测试：
        【角色 1：1:1 克隆「\(personName)」本人】结合 TA 的历史聊天语气、真实记忆、防备心理与雷区，毫不留情地推演 TA 看到用户这句草稿后的「真实第一反应微信回复」与「脑海里的真实潜台词 OS」，严禁盲目夸赞！如果草稿有查户口、讨好、油腻、AI 味或聊死风险，必须如实模拟 TA 的敷衍或冷淡！
        【角色 2：顶级恋爱操盘精修官】基于模拟结果，给出客观打分（attraction_delta: -10到+10；defense_delta: -10到+10，正数代表防备/反感上升），并把原草稿改写为一句**胜率显著更高、零 AI 味、高度贴合用户本人原声**的「必杀精修版」！
        \(voiceMirror)
        \(dnaBlock)

        只输出严格合法 JSON（不要 Markdown 围栏）：
        {
          "predicted_reply": "模拟对方大概率发来的真实微信原话(<=36字)",
          "inner_monologue": "第一人称还原她看到这句草稿时心里的真实OS(<=48字)",
          "attraction_delta": 整数(-10到10),
          "defense_delta": 整数(-10到10),
          "verdict_badge": "🟢 高胜率·可直接发|🟡 有优化空间|🔴 易掉价·建议换精修版",
          "critique": "一针见血的毒舌质检点评(<=42字)",
          "upgraded_reply": "消除隐患并拉升张力的零AI味必杀精修版微信原话(不带序号)"
        }
        """

        let user = """
        【模拟对象】\(personName)（关系：\(relationship)）
        【已知记忆】
        \(memLines)
        \(opsNote.isEmpty ? "" : "【智能体历史复盘经验】\(opsNote)\n")【近期真实聊天记录（最底端最新）】
        \(recentChat.isEmpty ? "（无近期记录）" : recentChat)

        【用户准备发出的草稿（请对其进行对抗模拟与精修）】
        \(draft)
        """
        return (system, user)
    }

    static func parse(from dict: [String: Any], draft: String) -> GoutouAdversarialSimulation? {
        func str(_ k: String) -> String {
            (dict[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        func intVal(_ k: String) -> Int {
            if let v = dict[k] as? Int { return min(10, max(-10, v)) }
            if let s = dict[k] as? String, let v = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return min(10, max(-10, v))
            }
            return 0
        }
        let predicted = str("predicted_reply")
        let inner = str("inner_monologue")
        let upgraded = str("upgraded_reply")
        guard !predicted.isEmpty || !upgraded.isEmpty else { return nil }
        let att = intVal("attraction_delta")
        let def = intVal("defense_delta")
        var badge = str("verdict_badge")
        if badge.isEmpty {
            if def >= 3 || att <= -2 {
                badge = "🔴 易掉价·建议换精修版"
            } else if att >= 4 && def <= 0 {
                badge = "🟢 高胜率·可直接发"
            } else {
                badge = "🟡 有优化空间"
            }
        }
        return GoutouAdversarialSimulation(
            draftText: draft,
            predictedReply: predicted.isEmpty ? "（可能简短敷衍或暂时不回）" : predicted,
            innerMonologue: inner,
            attractionDelta: att,
            defenseDelta: def,
            verdictBadge: badge,
            critique: str("critique"),
            upgradedReply: upgraded.isEmpty ? draft : upgraded
        )
    }
}

// MARK: - 3. 微信输入框「//自由指令」直达超级智能体解析器

struct GoutouFreeformDirective: Equatable {
    let rawDraftLength: Int
    let directive: String

    /// 在微信输入框直接输入 `//帮我自然把她约到明晚吃火锅` 或 `／／冷她一下拉回框架`，
    /// 点键盘 ⚡ 或 ✨ 自动删掉指令文本并直达狗头超级智能体定制 6 行方案！
    static func parse(_ rawDraft: String) -> GoutouFreeformDirective? {
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix: String
        if trimmed.hasPrefix("//") {
            prefix = "//"
        } else if trimmed.hasPrefix("／／") {
            prefix = "／／"
        } else {
            return nil
        }
        let body = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.count >= 2, body.count <= 120 else { return nil }
        return GoutouFreeformDirective(rawDraftLength: rawDraft.count, directive: body)
    }
}

// MARK: - 4. 三角议会内部对抗自检协议（强制大模型发前自检去 AI 味、反讨好、锁最新句）

enum GoutouAgentCouncilProtocol {
    static let internalVettingInstruction = """
    【超级智能体内部三角议会自检协议（输出 JSON 前必须在脑内完成以下 3 步博弈淘汰）】
    1. [心理侧写师]：先彻底读懂最底端最新一句话的真实潜台词与对方的防备/试探边界，确认绝没有错回前几句旧话题；
    2. [反 AI 质检官]：逐条审查拟生成的 6 条回复——凡是出现客服腔、鸡汤说教、查户口连环追问、暴露需求感讨好、满屏「！/～/哈哈哈哈」、或与用户本人右侧绿色气泡风格割裂的草稿，**全部就地枪毙重写**！
    3. [恋爱操盘总控]：只保留胜率最高、情绪张力最自然、能把节奏和主导权牢牢抓在我方手里的 6 条成品，同时精准校准回复等待时机、三步牵引路线、朋友圈诱饵与跨回合自学复盘！
    """
}
