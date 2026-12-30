import Foundation

// MARK: - 狗头军师 v5.0.7 · Goutou OS Ultra 自进化大脑核心（纯 Foundation，0 UIKit）
//
// 一次装齐超越传统聊天助手的 5 大前沿智能体支柱：
// 1. GoutouCausalPlaybookEngine — 因果闭环策略胜率自学习（从真实战果中学会对每个人什么招最管用/最容易翻车）
// 2. GoutouMemoryCompactor      — 记忆「睡眠压缩器（Dreaming）」（合并矛盾事实、去冗余、带时间溯源且支持一键撤回）
// 3. GoutouGoalPlaybookDAG      — 多阶段自主目标路线图 DAG（把大目标拆成阶段里程碑、自动推进/遇阻动态重规划）
// 4. GoutouSkillForger          — 自主技能锻造师（从高胜率实战经验自动提炼保存为可复用 Markdown Skill）
// 5. GoutouWarRoomRadar         — 跨全盘联系人主动优先级作战雷达（谁到黄金窗口/谁有逾期闭环/哪个里程碑可推进）

// MARK: - 1. 因果闭环策略胜率自学习（Causal Playbook Stats）

struct GoutouTacticOutcomeStat: Codable, Equatable, Identifiable {
    var id: String { tacticTag }
    let tacticTag: String
    var wins: Int
    var neutrals: Int
    var losses: Int
    var lastEvidence: String
    var updatedAt: Date

    var totalTrials: Int { wins + neutrals + losses }

    var winRatePercent: Int {
        guard totalTrials > 0 else { return 50 }
        return Int((Double(wins) / Double(totalTrials) * 100.0).rounded())
    }
}

struct GoutouCausalPlaybookLedger: Codable, Equatable {
    let personID: UUID
    var stats: [GoutouTacticOutcomeStat]
    var updatedAt: Date

    init(personID: UUID, stats: [GoutouTacticOutcomeStat] = [], updatedAt: Date = Date()) {
        self.personID = personID
        self.stats = stats
        self.updatedAt = updatedAt
    }

    var topWinningTactics: [GoutouTacticOutcomeStat] {
        stats
            .filter { $0.totalTrials >= 2 && $0.winRatePercent >= 65 }
            .sorted { ($0.winRatePercent, $0.wins) > ($1.winRatePercent, $1.wins) }
    }

    var lowPerformingTactics: [GoutouTacticOutcomeStat] {
        stats
            .filter { $0.totalTrials >= 2 && $0.winRatePercent <= 35 }
            .sorted { ($0.winRatePercent, -$0.losses) < ($1.winRatePercent, -$1.losses) }
    }
}

enum GoutouCausalPlaybookEngine {

    enum OutcomeSignal: String, Codable {
        case win
        case neutral
        case loss
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func ledgerURL(for personID: UUID, workspace: GoutouOSWorkspace) -> URL {
        workspace.personDirectory(for: personID).appendingPathComponent("CAUSAL_STATS.json")
    }

    /// 从一条真实发出的消息自动归类所用的策略标签（用于闭环因果归因）。
    static func inferTacticTag(fromSentText text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["两家", "二选一", "方案A", "方案B", "挑两个", "选一个"].contains(where: { clean.contains($0) }) {
            return "具体二选一"
        }
        if ["上次", "记得你", "之前说过", "那家"].contains(where: { clean.contains($0) }) {
            return "共享旧梗回调"
        }
        if ["怎么不回", "为什么不回", "在干嘛", "吃了吗", "睡了吗"].contains(where: { clean.contains($0) }) {
            return "查户口/追问"
        }
        if ["没事不急", "按你舒服", "空下来再说", "不着急"].contains(where: { clean.contains($0) }) {
            return "体面给台阶"
        }
        if clean.count >= 45 {
            return "长段解释"
        }
        if ["哈哈", "笑死", "居然", "离谱"].contains(where: { clean.contains($0) }) {
            return "轻松接梗幽默"
        }
        return "自然短句稳聊"
    }

    static func load(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> GoutouCausalPlaybookLedger {
        let url = ledgerURL(for: personID, workspace: workspace)
        if let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(GoutouCausalPlaybookLedger.self, from: data) {
            return decoded
        }
        return GoutouCausalPlaybookLedger(personID: personID)
    }

    @discardableResult
    static func recordOutcome(
        personID: UUID,
        tacticTag: String,
        outcome: OutcomeSignal,
        evidence: String,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouCausalPlaybookLedger {
        let cleanTag = GoutouOSWorkspace.sanitizeLine(tacticTag, maxLength: 20) ?? "自然短句稳聊"
        let cleanEv = GoutouOSWorkspace.sanitizeLine(evidence, maxLength: 60) ?? ""
        var ledger = load(for: personID, workspace: workspace)

        if let idx = ledger.stats.firstIndex(where: { $0.tacticTag == cleanTag }) {
            switch outcome {
            case .win: ledger.stats[idx].wins += 1
            case .neutral: ledger.stats[idx].neutrals += 1
            case .loss: ledger.stats[idx].losses += 1
            }
            if !cleanEv.isEmpty { ledger.stats[idx].lastEvidence = cleanEv }
            ledger.stats[idx].updatedAt = now
        } else {
            ledger.stats.append(GoutouTacticOutcomeStat(
                tacticTag: cleanTag,
                wins: outcome == .win ? 1 : 0,
                neutrals: outcome == .neutral ? 1 : 0,
                losses: outcome == .loss ? 1 : 0,
                lastEvidence: cleanEv,
                updatedAt: now
            ))
        }
        ledger.updatedAt = now
        let url = ledgerURL(for: personID, workspace: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(ledger) {
            try? data.write(to: url, options: .atomic)
        }
        return ledger
    }

    /// 自动生成针对该联系人的实证因果策略提示块（直接注入多专家/工具引擎 System Prompt）。
    static func promptDirectiveBlock(for personID: UUID?, workspace: GoutouOSWorkspace = .shared) -> String {
        guard let personID else { return "" }
        let ledger = load(for: personID, workspace: workspace)
        let winners = ledger.topWinningTactics.prefix(3)
        let losers = ledger.lowPerformingTactics.prefix(2)
        guard !winners.isEmpty || !losers.isEmpty else { return "" }

        var lines: [String] = ["【针对此人的实证因果胜率表（基于真实过往战果自学习）】"]
        if !winners.isEmpty {
            let wStr = winners.map { "\($0.tacticTag)（胜率 \($0.winRatePercent)%，\($0.wins)/\($0.totalTrials)）" }.joined(separator: "；")
            lines.append("- ✅ 优先采用：\(wStr)")
        }
        if !losers.isEmpty {
            let lStr = losers.map { "\($0.tacticTag)（胜率 \($0.winRatePercent)%，\($0.losses) 次偏冷）" }.joined(separator: "；")
            lines.append("- ⚠️ 尽量避开：\(lStr)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 2. 记忆「睡眠压缩器（Dreaming Compactor）」（自动消解新旧矛盾 + 去冗余 + 保留撤销快照）

struct GoutouCompactionReport: Equatable {
    let beforeFactCount: Int
    let afterFactCount: Int
    let resolvedContradictions: [String]
    let removedDuplicates: Int
    let compacted: Bool
}

enum GoutouMemoryCompactor {

    private struct ExclusiveCategory {
        let name: String
        let markers: [String]
    }

    /// 互斥属性类目：同一人通常只有最新一条生效（例如搬家/换工作/新城市）。
    private static let exclusiveCategories: [ExclusiveCategory] = [
        ExclusiveCategory(name: "居住地", markers: ["住在", "搬到", "搬去", "租在", "家在"]),
        ExclusiveCategory(name: "职业/公司", markers: ["跳槽到", "入职", "在公司", "目前做", "现在做"]),
    ]

    /// 对人物活体档案执行一次安全的「睡眠记忆压缩」：
    /// - 新事实在前（`facts[0]` 最新），自动去重/子串吸收；
    /// - 检测互斥类目矛盾（如先「住在浦东」后「刚搬到静安」），保留最新事实并附带溯源标记；
    /// - 压缩前自动存入 `snapshots` 栈，保证用户随时可一键撤回！
    @discardableResult
    static func compactDossier(
        personID: UUID,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date(),
        notify: Bool = true
    ) -> GoutouCompactionReport {
        var dossier = workspace.loadDossier(personID: personID)
        let beforeCount = dossier.facts.count
        guard beforeCount >= 2 else {
            return GoutouCompactionReport(
                beforeFactCount: beforeCount,
                afterFactCount: beforeCount,
                resolvedContradictions: [],
                removedDuplicates: 0,
                compacted: false
            )
        }

        var kept: [String] = []
        var removedDupes = 0
        var resolvedNotes: [String] = []
        var seenExclusive: [String: String] = [:] // category -> latest kept fact

        for fact in dossier.facts {
            let norm = fact.replacingOccurrences(of: " ", with: "")
            // 1. 精确重复或被更详细的新事实包含 → 吸收
            if kept.contains(where: { existing in
                let en = existing.replacingOccurrences(of: " ", with: "")
                return en == norm || (norm.count >= 4 && en.contains(norm))
            }) {
                removedDupes += 1
                continue
            }

            // 2. 互斥类目矛盾检测（因为 facts 按最新在前排序，较旧的互斥记录会被合并进溯源并退休）
            var superseded = false
            for cat in exclusiveCategories {
                if cat.markers.contains(where: { fact.contains($0) }) {
                    if let newerFact = seenExclusive[cat.name] {
                        resolvedNotes.append("\(cat.name)已更新：保留「\(newerFact)」，归档旧记录「\(fact)」")
                        superseded = true
                    } else {
                        seenExclusive[cat.name] = fact
                    }
                    break
                }
            }
            if superseded { continue }

            kept.append(fact)
        }

        let changed = (kept.count != dossier.facts.count)
        if changed {
            let snapshot = GoutouDossierSnapshot(
                savedAt: now,
                reason: "睡眠记忆压缩前备份",
                facts: dossier.facts,
                constraints: dossier.constraints,
                sharedMoments: dossier.sharedMoments,
                toneNotes: dossier.toneNotes,
                scene: dossier.scene
            )
            dossier.snapshots.insert(snapshot, at: 0)
            if dossier.snapshots.count > 8 {
                dossier.snapshots = Array(dossier.snapshots.prefix(8))
            }
            dossier.facts = kept
            dossier.updatedAt = now
            workspace.saveDossier(dossier, notify: notify)
        }

        return GoutouCompactionReport(
            beforeFactCount: beforeCount,
            afterFactCount: kept.count,
            resolvedContradictions: resolvedNotes,
            removedDuplicates: removedDupes,
            compacted: changed
        )
    }
}

// MARK: - 3. 多阶段自主目标路线图 DAG（Autonomous Goal Playbook DAG）

struct GoutouGoalStageNode: Codable, Equatable, Identifiable {
    enum Status: String, Codable, Equatable {
        case pending
        case active
        case completed
        case blocked

        var badge: String {
            switch self {
            case .pending: return "待解锁"
            case .active: return "进行中"
            case .completed: return "已达成"
            case .blocked: return "遇阻重规划"
            }
        }
    }

    let id: String
    let order: Int
    var title: String
    var doneCriteria: String
    var suggestedMove: String
    var status: Status
    var blockedReason: String?
    var dependsOn: [String]
}

struct GoutouGoalPlaybookDAG: Codable, Equatable, Identifiable {
    let id: UUID
    let personID: UUID
    var personName: String
    var missionTitle: String
    var domain: String
    var nodes: [GoutouGoalStageNode]
    var createdAt: Date
    var updatedAt: Date

    var activeNode: GoutouGoalStageNode? {
        nodes.first(where: { $0.status == .active || $0.status == .blocked })
    }

    var progressPercent: Int {
        guard !nodes.isEmpty else { return 0 }
        let done = nodes.filter { $0.status == .completed }.count
        return Int((Double(done) / Double(nodes.count) * 100.0).rounded())
    }

    var isCompleted: Bool {
        !nodes.isEmpty && nodes.allSatisfy { $0.status == .completed }
    }
}

enum GoutouGoalDAGStore {

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func fileURL(for personID: UUID, workspace: GoutouOSWorkspace) -> URL {
        workspace.personDirectory(for: personID).appendingPathComponent("GOAL_DAG.json")
    }

    static func load(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> GoutouGoalPlaybookDAG? {
        let url = fileURL(for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(GoutouGoalPlaybookDAG.self, from: data)
    }

    static func save(_ dag: GoutouGoalPlaybookDAG, workspace: GoutouOSWorkspace = .shared) {
        let url = fileURL(for: dag.personID, workspace: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(dag) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 自动把任意高层自然语言任务拆解为可执行的三阶段里程碑 DAG！
    @discardableResult
    static func createBlueprint(
        mission: String,
        personID: UUID,
        personName: String,
        domainHint: String? = nil,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouGoalPlaybookDAG {
        let cleanMission = GoutouOSWorkspace.sanitizeLine(mission, maxLength: 60) ?? "推进当前目标"
        let resolvedDomain: String = {
            if let d = domainHint, !d.isEmpty { return d }
            if ["谈薪", "报价", "合同", "甲方", "涨薪"].contains(where: { cleanMission.contains($0) }) { return "negotiation" }
            if ["汇报", "老板", "领导", "升职", "项目", "延期"].contains(where: { cleanMission.contains($0) }) { return "workplace" }
            return "dating"
        }()

        let nodes: [GoutouGoalStageNode]
        switch resolvedDomain {
        case "negotiation":
            nodes = [
                GoutouGoalStageNode(
                    id: "s1", order: 1, title: "锚定核心价值与交付基准",
                    doneCriteria: "对方认可你的核心贡献或标准交付价值",
                    suggestedMove: "先发 3 条量化成果或交付亮点，绝不先报底价",
                    status: .active, blockedReason: nil, dependsOn: []
                ),
                GoutouGoalStageNode(
                    id: "s2", order: 2, title: "提出期望区间并绑定对等条件",
                    doneCriteria: "对方进入实质还价而非直接拒绝",
                    suggestedMove: "给带锚点的目标区间，并明示让步需绑定的对等条件",
                    status: .pending, blockedReason: nil, dependsOn: ["s1"]
                ),
                GoutouGoalStageNode(
                    id: "s3", order: 3, title: "落定书面确认与时间节点",
                    doneCriteria: "双方确认最终数字与生效时间",
                    suggestedMove: "发一段简洁书面纪要确认条款并推进签约/审批",
                    status: .pending, blockedReason: nil, dependsOn: ["s2"]
                )
            ]
        case "workplace":
            nodes = [
                GoutouGoalStageNode(
                    id: "s1", order: 1, title: "同步现状结论与风险边界",
                    doneCriteria: "上级清晰知晓影响范围无误会",
                    suggestedMove: "第一句直接给当前状态和明确阻塞点",
                    status: .active, blockedReason: nil, dependsOn: []
                ),
                GoutouGoalStageNode(
                    id: "s2", order: 2, title: "递上 A/B 可执行选择题拍板",
                    doneCriteria: "上级选定其中一版优先级方案",
                    suggestedMove: "给出保时间减范围(A) vs 保完整顺延(B)两套选项",
                    status: .pending, blockedReason: nil, dependsOn: ["s1"]
                ),
                GoutouGoalStageNode(
                    id: "s3", order: 3, title: "闭环交付与关键节点回报",
                    doneCriteria: "按约定节点交付并获得正向反馈",
                    suggestedMove: "提前半天发进度快照，收尾附可复用沉淀",
                    status: .pending, blockedReason: nil, dependsOn: ["s2"]
                )
            ]
        default:
            nodes = [
                GoutouGoalStageNode(
                    id: "s1", order: 1, title: "低压探口风确认对方空档与氛围",
                    doneCriteria: "对方给出积极回应或透露可用时段",
                    suggestedMove: "借当前自然话题抛 1 个轻量钩子，绝不查户口",
                    status: .active, blockedReason: nil, dependsOn: []
                ),
                GoutouGoalStageNode(
                    id: "s2", order: 2, title: "给出避雷省心二选一敲定见面",
                    doneCriteria: "对方明确答应时间与地点",
                    suggestedMove: "严格守住饮食/作息硬约束，发两家清静不用排队的备选",
                    status: .pending, blockedReason: nil, dependsOn: ["s1"]
                ),
                GoutouGoalStageNode(
                    id: "s3", order: 3, title: "见面当天轻确认 + 顺手留转场/售后钩子",
                    doneCriteria: "顺利见面并自然延续下一次约定",
                    suggestedMove: "当天上午发 1 句轻松确认，结束后发带共同细节的短消息",
                    status: .pending, blockedReason: nil, dependsOn: ["s2"]
                )
            ]
        }

        let dag = GoutouGoalPlaybookDAG(
            id: UUID(),
            personID: personID,
            personName: personName,
            missionTitle: cleanMission,
            domain: resolvedDomain,
            nodes: nodes,
            createdAt: now,
            updatedAt: now
        )
        save(dag, workspace: workspace)
        return dag
    }

    /// 根据对方最新核实语义自动推进里程碑或标红遇阻重规划！
    @discardableResult
    static func advanceOrReplan(
        personID: UUID,
        semantic: GoutouSemanticEvaluation,
        latestOtherText: String,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouGoalPlaybookDAG? {
        guard var dag = load(for: personID, workspace: workspace) else { return nil }
        guard let activeIdx = dag.nodes.firstIndex(where: { $0.status == .active || $0.status == .blocked }) else {
            return dag
        }

        switch semantic.act {
        case .stop where semantic.scope == .contact:
            dag.nodes[activeIdx].status = .blocked
            dag.nodes[activeIdx].blockedReason = "对方明确要求停联，所有推进立即暂停"
        case .confirm:
            dag.nodes[activeIdx].status = .completed
            dag.nodes[activeIdx].blockedReason = nil
            // 解锁下一个依赖已全部满足的节点
            let completedIDs = Set(dag.nodes.filter { $0.status == .completed }.map(\.id))
            if let nextIdx = dag.nodes.firstIndex(where: { $0.status == .pending && $0.dependsOn.allSatisfy(completedIDs.contains) }) {
                dag.nodes[nextIdx].status = .active
            }
        case .decline, .reschedule:
            dag.nodes[activeIdx].status = .blocked
            dag.nodes[activeIdx].blockedReason = "本步遇到阻力（\(String(latestOtherText.prefix(20)))），建议走第三条路或体面留白"
        default:
            // 正向长回应也可在 s1 阶段解除阻塞态
            if dag.nodes[activeIdx].status == .blocked && latestOtherText.count >= 6 {
                dag.nodes[activeIdx].status = .active
                dag.nodes[activeIdx].blockedReason = nil
            }
        }
        dag.updatedAt = now
        save(dag, workspace: workspace)
        return dag
    }

    static func promptDirectiveBlock(for personID: UUID?, workspace: GoutouOSWorkspace = .shared) -> String {
        guard let personID, let dag = load(for: personID, workspace: workspace), let cur = dag.activeNode else {
            return ""
        }
        let blockNote = cur.blockedReason.map { "｜当前阻塞：\($0)" } ?? ""
        return """
        【当前多阶段目标路线图 DAG（进度 \(dag.progressPercent)%）】
        - 总目标：\(dag.missionTitle)
        - 当前阶段（第 \(cur.order) 步·\(cur.status.badge)）：\(cur.title)\(blockNote)
        - 本步推荐动作：\(cur.suggestedMove)
        """
    }
}

// MARK: - 4. 自主技能锻造师（Self-Evolving Skill Forger）

enum GoutouSkillForger {

    /// 从某联系人实证高胜率策略或用户自定义心得，自动锻造并落盘一份可复用的 Markdown Skill！
    @discardableResult
    static func forgeFromWinningStats(
        personID: UUID,
        personName: String,
        workspace: GoutouOSWorkspace = .shared
    ) -> GoutouWorkspaceSkill? {
        let ledger = GoutouCausalPlaybookEngine.load(for: personID, workspace: workspace)
        guard let best = ledger.topWinningTactics.first else { return nil }

        let slug = "forged.\(personID.uuidString.prefix(8)).\(abs(best.tacticTag.hashValue) % 10000)"
        let skill = GoutouWorkspaceSkill(
            id: slug,
            name: "\(personName)实证高胜率：\(best.tacticTag)",
            domain: workspace.loadDossier(personID: personID).scene,
            triggers: [personName, best.tacticTag, "怎么回", "约"],
            summary: "经 \(best.totalTrials) 轮实战验证胜率 \(best.winRatePercent)%（\(best.wins) 胜）。",
            markdownBody: """
            # \(personName) 实证高胜率打法：\(best.tacticTag)
            - 实证统计：\(best.wins)/\(best.totalTrials) 轮正向升温（胜率 \(best.winRatePercent)%）
            - 代表战果：\(best.lastEvidence.isEmpty ? "回复自然积极" : best.lastEvidence)
            - 执行要领：优先采用「\(best.tacticTag)」，严格守住对方 DOSSIER 全部硬约束，避免油腻套话。
            """,
            isBuiltIn: false,
            enabled: true
        )
        workspace.saveCustomSkill(skill)
        return skill
    }
}

// MARK: - 5. 跨全盘联系人主动优先级作战雷达（War-Room Radar）

struct GoutouWarRoomAlert: Codable, Equatable, Identifiable {
    enum Priority: Int, Codable, Comparable {
        case urgent = 3
        case high = 2
        case normal = 1

        static func < (lhs: Priority, rhs: Priority) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    let id: UUID
    let personID: UUID?
    let personName: String
    let priority: Priority
    let category: String
    let headline: String
    let actionHint: String

    init(
        id: UUID = UUID(),
        personID: UUID?,
        personName: String,
        priority: Priority,
        category: String,
        headline: String,
        actionHint: String
    ) {
        self.id = id
        self.personID = personID
        self.personName = personName
        self.priority = priority
        self.category = category
        self.headline = headline
        self.actionHint = actionHint
    }
}

enum GoutouWarRoomRadar {

    /// 扫描全盘 `GoutouOS/`（跨天闭环 + 全部联系人目标 DAG + 档案矛盾积压），按紧迫度排出今日作战清单。
    static func scan(workspace: GoutouOSWorkspace = .shared, now: Date = Date()) -> [GoutouWarRoomAlert] {
        var alerts: [GoutouWarRoomAlert] = []

        // 1. 到点/即将到期的跨天闭环
        let loops = workspace.loadOpenLoops()
        for loop in loops {
            if loop.isDue(at: now) {
                alerts.append(GoutouWarRoomAlert(
                    personID: loop.personID,
                    personName: loop.personName,
                    priority: .urgent,
                    category: "⏰ 到点闭环",
                    headline: "[\(loop.personName)] \(loop.title)（已到最佳发送窗口）",
                    actionHint: loop.suggestedLine.isEmpty ? "立即去微信自然跟进一句" : "建议发：「\(loop.suggestedLine)」"
                ))
            } else if loop.triggerAt.timeIntervalSince(now) <= 3600 {
                alerts.append(GoutouWarRoomAlert(
                    personID: loop.personID,
                    personName: loop.personName,
                    priority: .high,
                    category: "⏳ 即将到点",
                    headline: "[\(loop.personName)] \(loop.title)（\(loop.countdownLabel(now: now))）",
                    actionHint: loop.reason
                ))
            }
        }

        // 2. 扫描全盘联系人目标 DAG 与记忆压缩机会
        let dossiers = workspace.listAllDossiers()
        for dossier in dossiers {
            if let dag = GoutouGoalDAGStore.load(for: dossier.personID, workspace: workspace),
               let active = dag.activeNode {
                let isBlocked = (active.status == .blocked)
                alerts.append(GoutouWarRoomAlert(
                    personID: dossier.personID,
                    personName: dossier.name,
                    priority: isBlocked ? .high : .normal,
                    category: isBlocked ? "🧩 目标遇阻" : "🎯 推进中(\(dag.progressPercent)%)",
                    headline: "[\(dossier.name)] \(dag.missionTitle) → 第\(active.order)步：\(active.title)",
                    actionHint: active.blockedReason ?? active.suggestedMove
                ))
            }
            if dossier.facts.count >= 8 {
                alerts.append(GoutouWarRoomAlert(
                    personID: dossier.personID,
                    personName: dossier.name,
                    priority: .normal,
                    category: "🌙 记忆可压缩",
                    headline: "[\(dossier.name)] 已积累 \(dossier.facts.count) 条事实，建议执行一次睡眠记忆压缩",
                    actionHint: "合并冗余与过期搬家/工作信息（支持一键撤销）"
                ))
            }
        }

        return alerts.sorted { $0.priority > $1.priority }
    }
}
