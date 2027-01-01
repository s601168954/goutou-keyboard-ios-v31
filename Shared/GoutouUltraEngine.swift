import Foundation

// MARK: - 狗头军师 v5.0.7 · Goutou OS Ultra 前端极速核心引擎（纯 Foundation，0 UIKit）
//
// 包含四大颠覆级核心引擎：
// 1. GoutouInlineDiffEngine         — Cursor Tab 级 44pt 顶栏原位外科手术 Diff（只替换踩雷词 + 1 键撤回）
// 2. GoutouParallelDebateEngine     — 真并发 3 专家对抗辩论（async let 并发：操盘手 + 共鸣师 + 孪生挑刺官 → 口癖合成）
// 3. GoutouSpeculativePrefetchStore — 0.12s 预推演分支缓存（提前算好对方 3 种走势的反手，命中零网络延迟）
// 4. GoutouBrainServerClient        — 端云协同可选个人私有后端（Goutou Brain Server）加密通信客户端（断连无感回退本地）

// MARK: - 1. Cursor Tab 级原位外科手术 Diff 引擎

struct GoutouInlineDiffProposal: Equatable {
    let reasonBadge: String
    let badSpan: String
    let replacementSpan: String
    /// 需要从光标前删除的字符数（覆盖 `badSpan` 及其后的短尾巴）
    let deleteBackwardCount: Int
    /// 替换后需要写回的文本（`replacementSpan + originalTail`）
    let insertText: String
    /// 撤销时删除的新文本长度
    let undoDeleteCount: Int
    /// 撤销时恢复的原文本（`badSpan + originalTail`）
    let undoRestoreText: String
    /// 触发时的草稿尾部快照，用于光标移动失效保护
    let expectedTailSnapshot: String
}

enum GoutouInlineDiffEngine {

    private struct StaticSwapRule {
        let trigger: String
        let replacement: String
        let badge: String
        let avoidIfContains: [String]
    }

    private static let highRiskPhraseRules: [StaticSwapRule] = [
        StaticSwapRule(trigger: "怎么不回", replacement: "忙完再回我就行", badge: "防追问掉价", avoidIfContains: ["忙完"]),
        StaticSwapRule(trigger: "为什么不回", replacement: "不急，忙完慢慢回", badge: "防追问掉价", avoidIfContains: ["不急"]),
        StaticSwapRule(trigger: "多喝热水", replacement: "记得早点缓口气歇会", badge: "去直男套话", avoidIfContains: []),
        StaticSwapRule(trigger: "在干嘛呢", replacement: "刚忙完，你今天顺不顺利", badge: "去查户口", avoidIfContains: []),
        StaticSwapRule(trigger: "我错了别生气", replacement: "刚那句没表达好，别往心里去", badge: "保框架不卑微", avoidIfContains: []),
        StaticSwapRule(trigger: "做不完", replacement: "拆了A/B两版排期方案发您定", badge: "职场向上管理", avoidIfContains: ["方案"]),
        StaticSwapRule(trigger: "搞不定", replacement: "有两个折中推进方案想跟您对齐", badge: "职场向上管理", avoidIfContains: ["方案"]),
        StaticSwapRule(trigger: "理解你的感受", replacement: "懂你意思", badge: "去 AI 味", avoidIfContains: []),
        StaticSwapRule(trigger: "保持松弛感", replacement: "轻松点来", badge: "去 AI 味", avoidIfContains: []),
    ]

    /// 针对用户正在微信输入框里打的字，计算是否可做「零抽屉、原位外科手术级局部替换」。
    static func propose(
        draft rawDraft: String,
        constraints: [GTPlanConstraintSummary],
        hasSelfReflection: Bool = false,
        now: Date = Date()
    ) -> GoutouInlineDiffProposal? {
        guard rawDraft.count >= 2 else { return nil }
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else { return nil }

        // 只在光标前最近 36 个字符内做外科手术替换，避免长距离删字误伤
        let window = String(rawDraft.suffix(36))
        let tailSnap = String(rawDraft.suffix(32))

        // 1. 最高优先级：命中人物硬约束（饮食/过敏/作息/话题）→ 直接原地替换踩雷词！
        if let conflict = GoutouKeyboardReActEngine.detectHardConstraintConflict(
            draft: trimmed,
            constraints: constraints,
            now: now
        ) {
            if let (bad, rep) = findHardConstraintReplacement(in: window, constraint: conflict.constraint) {
                return buildSurgicalDiff(
                    window: window,
                    badSpan: bad,
                    replacementSpan: rep,
                    reasonBadge: "避开「\(conflict.constraint.label)」",
                    expectedTailSnapshot: tailSnap
                )
            }
        }

        // 2. 自省态防二次冷淡敷衍
        if hasSelfReflection {
            for cold in ["随便", "行吧", "算了"] where window.hasSuffix(cold) {
                return buildSurgicalDiff(
                    window: window,
                    badSpan: cold,
                    replacementSpan: "按你舒服的来",
                    reasonBadge: "自省态防偏冷",
                    expectedTailSnapshot: tailSnap
                )
            }
        }

        // 3. 高危情绪 / 职场 / AI 味短语原位外科替换
        for rule in highRiskPhraseRules {
            if rule.avoidIfContains.contains(where: { trimmed.contains($0) }) { continue }
            if window.contains(rule.trigger) {
                return buildSurgicalDiff(
                    window: window,
                    badSpan: rule.trigger,
                    replacementSpan: rule.replacement,
                    reasonBadge: rule.badge,
                    expectedTailSnapshot: tailSnap
                )
            }
        }

        return nil
    }

    private static func findHardConstraintReplacement(
        in window: String,
        constraint: GTPlanConstraintSummary
    ) -> (bad: String, replacement: String)? {
        if constraint.label.contains("乳糖") {
            let triggers = ["芝士奶茶", "珍珠奶茶", "奶茶", "拿铁", "芝士", "牛奶", "冰淇淋", "奶油"]
            if let hit = triggers.first(where: { window.contains($0) }) {
                return (hit, "无乳糖燕麦奶")
            }
        }
        if constraint.label.contains("不吃辣") {
            let triggers = ["重庆火锅", "麻辣火锅", "辣火锅", "水煮鱼", "川菜", "湘菜", "麻辣", "红油", "冒菜"]
            if let hit = triggers.first(where: { window.contains($0) }) {
                return (hit, "清汤不辣小馆")
            }
        }
        if constraint.label.contains("海鲜") {
            let triggers = ["日料自助", "小龙虾", "大闸蟹", "海鲜", "刺身", "生蚝", "螃蟹"]
            if let hit = triggers.first(where: { window.contains($0) }) {
                return (hit, "清静特色小馆")
            }
        }
        if constraint.label.contains("不喝酒") {
            let triggers = ["酒吧", "清吧", "喝酒", "微醺", "小酌"]
            if let hit = triggers.first(where: { window.contains($0) }) {
                return (hit, "甜品茶饮店")
            }
        }
        if constraint.label.contains("不喝咖啡") {
            let triggers = ["咖啡", "拿铁", "美式", "手冲"]
            if let hit = triggers.first(where: { window.contains($0) }) {
                return (hit, "果茶甜品")
            }
        }
        if let triggers = constraint.triggerTerms {
            let sorted = triggers.sorted { $0.count > $1.count }
            if let hit = sorted.first(where: { !$0.isEmpty && window.contains($0) }) {
                let replacement: String
                if let avoid = constraint.avoidTerms?.first, !avoid.isEmpty, !avoid.hasPrefix("别提") {
                    replacement = avoid
                } else if constraint.dimension == "time" {
                    replacement = "改约你方便的时段"
                } else if constraint.dimension == "topic" {
                    replacement = "聊点轻松近况"
                } else {
                    replacement = "不含\(hit)的备选"
                }
                return (hit, replacement)
            }
        }
        return nil
    }

    private static func buildSurgicalDiff(
        window: String,
        badSpan: String,
        replacementSpan: String,
        reasonBadge: String,
        expectedTailSnapshot: String
    ) -> GoutouInlineDiffProposal? {
        guard let range = window.range(of: badSpan, options: .backwards) else { return nil }
        let tail = String(window[range.upperBound...])
        let deleteCount = badSpan.count + tail.count
        guard deleteCount > 0, deleteCount <= 36 else { return nil }
        let insertText = replacementSpan + tail
        let undoRestore = badSpan + tail
        return GoutouInlineDiffProposal(
            reasonBadge: reasonBadge,
            badSpan: badSpan,
            replacementSpan: replacementSpan,
            deleteBackwardCount: deleteCount,
            insertText: insertText,
            undoDeleteCount: insertText.count,
            undoRestoreText: undoRestore,
            expectedTailSnapshot: expectedTailSnapshot
        )
    }
}

// MARK: - 2. 真并发 3 专家对抗辩论引擎（async let 并发：操盘手 + 共鸣师 + 孪生挑刺官 → 口癖合成）

struct GoutouSpecialistVerdict: Codable, Equatable, Identifiable {
    enum Role: String, Codable, Equatable {
        case strategist
        case empathy
        case twinCritic
        case voiceSynthesizer

        var displayTitle: String {
            switch self {
            case .strategist: return "操盘手"
            case .empathy: return "共鸣师"
            case .twinCritic: return "孪生林夏"
            case .voiceSynthesizer: return "口癖合成"
            }
        }
    }

    let id: UUID
    let role: Role
    var badge: String
    var thesis: String
    var proposedLine: String
    var scoreDelta: Int?
    var finished: Bool

    init(
        id: UUID = UUID(),
        role: Role,
        badge: String,
        thesis: String,
        proposedLine: String = "",
        scoreDelta: Int? = nil,
        finished: Bool = true
    ) {
        self.id = id
        self.role = role
        self.badge = badge
        self.thesis = thesis
        self.proposedLine = proposedLine
        self.scoreDelta = scoreDelta
        self.finished = finished
    }
}

struct GoutouParallelDebateResult: Equatable {
    var specialists: [GoutouSpecialistVerdict]
    var synthesisAnswer: String
    var finalCards: [GoutouHarnessReplyCard]
    var sandboxBranches: [String]
    var usedParallelOnline: Bool
    var usedBrainServer: Bool
    var filteredUnsafeCount: Int
}

enum GoutouParallelDebateEngine {

    /// 并发调度 3 位专家（`async let` 真正同时起飞），总延迟约等于最慢单次请求而非三倍叠加！
    static func runDebate(
        input: GoutouHarnessInput,
        causalDirective: String = "",
        goalDirective: String = "",
        fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        onSpecialistUpdate: ((GoutouSpecialistVerdict) -> Void)? = nil
    ) async -> GoutouParallelDebateResult {
        if input.isSuppressed {
            return GoutouParallelDebateResult(
                specialists: [],
                synthesisAnswer: "当前对象处于停联保护态，已停止多专家对抗辩论与出句。",
                finalCards: [],
                sandboxBranches: [],
                usedParallelOnline: false,
                usedBrainServer: false,
                filteredUnsafeCount: 0
            )
        }

        let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
        let history = input.personID.map { input.workspace.loadSessionMessages(for: $0, limit: 40) } ?? []
        let allConstraints = GTInsightSynthesizer.extractVerifiableConstraints(
            messages: [],
            memories: input.memories + (dossier?.facts ?? []),
            modelConstraints: (dossier?.activeConstraints(at: input.now) ?? []) + input.constraints + (input.insight?.constraints ?? []),
            now: input.now
        )
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(allConstraints, now: input.now)
        let effectiveDeep = deepTransport ?? fastTransport
        let effectiveFast = fastTransport ?? deepTransport

        // 真正并发拉起 3 位专家！
        async let strategistTask = runStrategist(
            input: input,
            constraintBlock: constraintBlock,
            causalDirective: causalDirective,
            goalDirective: goalDirective,
            transport: effectiveDeep
        )
        // v5.0.21 (3.2)：没有可用模型时严禁输出写死句或假孪生分数，直接返回诚实失败提示
        if effectiveFast == nil && effectiveDeep == nil {
            return GoutouParallelDebateResult(
                specialists: [],
                synthesisAnswer: "没生成出来 · 点重试（没配模型）",
                finalCards: [],
                sandboxBranches: [],
                usedParallelOnline: false,
                usedBrainServer: false,
                filteredUnsafeCount: 0
            )
        }

        async let empathyTask = runEmpathySpecialist(
            input: input,
            constraintBlock: constraintBlock,
            dossier: dossier,
            transport: effectiveFast
        )
        async let skillCheckTask: GoutouWorkspaceSkill? = input.workspace.resolveSkills(
            matching: input.query + " " + input.publicContext,
            domainHint: input.sceneHint ?? dossier?.scene,
            limit: 1
        ).first

        let (strategist, empathy, activeSkill) = await (strategistTask, empathyTask, skillCheckTask)
        onSpecialistUpdate?(strategist)
        onSpecialistUpdate?(empathy)

        // 孪生挑刺官并发压测两位专家的草案！
        let draftA = strategist.proposedLine
        let draftB = empathy.proposedLine
        async let twinATask = GoutouDigitalTwinSubagent.simulate(
            draft: draftA,
            personName: input.personName,
            dossier: dossier,
            sessionHistory: history,
            constraints: allConstraints,
            transport: effectiveFast,
            now: input.now
        )
        async let twinBTask = GoutouDigitalTwinSubagent.simulate(
            draft: draftB,
            personName: input.personName,
            dossier: dossier,
            sessionHistory: history,
            constraints: allConstraints,
            transport: effectiveFast,
            now: input.now
        )
        let (twinA, twinB) = await (twinATask, twinBTask)

        let winnerTwin = twinA.scoreDelta >= twinB.scoreDelta ? twinA : twinB
        let deltaStr = winnerTwin.scoreDelta >= 0 ? "+\(winnerTwin.scoreDelta)" : "\(winnerTwin.scoreDelta)"
        let criticVerdict = GoutouSpecialistVerdict(
            role: .twinCritic,
            badge: winnerTwin.predictedReply.isEmpty ? "规则检查" : "预演\(String(input.personName.prefix(4))) \(deltaStr)",
            thesis: winnerTwin.predictedReply.isEmpty
                ? (winnerTwin.riskNote ?? "只做了本地规则检查，没有预演对方反应")
                : "预计回「\(winnerTwin.predictedReply)」",
            proposedLine: winnerTwin.betterRewrite ?? winnerTwin.draftTested,
            scoreDelta: winnerTwin.scoreDelta
        )
        onSpecialistUpdate?(criticVerdict)

        // 口癖合成官并发克隆两条候选 + 不可绕过硬约束防火墙
        let rawCandidates: [(tag: String, draft: String, twin: GoutouDigitalTwinReport)] = [
            ("理性视角", draftA, twinA),
            ("共情视角", draftB, twinB)
        ].sorted { $0.twin.scoreDelta > $1.twin.scoreDelta }

        var clonedPairs: [(tag: String, cloned: String, twin: GoutouDigitalTwinReport)] = []
        for item in rawCandidates where !item.draft.isEmpty {
            let cloned = await GoutouVoiceClonerSubagent.clone(
                draft: item.draft,
                selfProfile: input.selfProfile,
                tasteRules: input.tasteRules,
                toneDNA: input.toneDNA,
                transport: effectiveFast
            )
            clonedPairs.append((item.tag, cloned.clonedDraft, item.twin))
        }

        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            clonedPairs.map(\.cloned),
            constraints: allConstraints,
            memories: input.memories + (dossier?.facts ?? []),
            isSuppressed: false,
            now: input.now
        )
        let acceptedSet = Set(vet.accepted)
        var finalCards: [GoutouHarnessReplyCard] = []
        for pair in clonedPairs where acceptedSet.contains(pair.cloned) {
            finalCards.append(GoutouHarnessReplyCard(
                tag: pair.tag,
                text: pair.cloned,
                twinVerdict: pair.twin.verdict,
                twinPredictedReply: pair.twin.predictedReply.isEmpty ? nil : pair.twin.predictedReply,
                scoreDelta: pair.twin.predictedReply.isEmpty ? nil : pair.twin.scoreDelta
            ))
        }

        let voiceVerdict = GoutouSpecialistVerdict(
            role: .voiceSynthesizer,
            badge: vet.filteredCount > 0 ? "拦截\(vet.filteredCount)雷" : "口癖已对齐",
            thesis: finalCards.isEmpty ? "已拦下全部踩雷草案，建议换安全替代句" : "已按你的口癖与硬约束完成最终合成（\(finalCards.count) 条）",
            proposedLine: finalCards.first?.text ?? ""
        )
        onSpecialistUpdate?(voiceVerdict)

        let skillPrefix = activeSkill.map { "【\($0.name)】" } ?? ""
        let answer = finalCards.isEmpty
            ? "没生成出来 · 点重试（模型未返回合规候选）"
            : "⚡ 多视角推演完成\(skillPrefix)：\(String(strategist.thesis.prefix(24)))｜\(String(empathy.thesis.prefix(24)))。"

        return GoutouParallelDebateResult(
            specialists: [strategist, empathy, criticVerdict, voiceVerdict],
            synthesisAnswer: answer,
            finalCards: finalCards,
            sandboxBranches: [],
            usedParallelOnline: effectiveDeep != nil,
            usedBrainServer: false,
            filteredUnsafeCount: vet.filteredCount
        )
    }

    private static func runStrategist(
        input: GoutouHarnessInput,
        constraintBlock: String,
        causalDirective: String,
        goalDirective: String,
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)?
    ) async -> GoutouSpecialistVerdict {
        if let transport {
            let sys = """
            你是并发辩论中的「🎯 理性操盘手」。专注框架感、低需求感、推进核心目标与省心二选一。严禁编造未确认的时间、地点、金额或已做过的事。
            \(constraintBlock)
            \(causalDirective)
            \(goalDirective)
            只输出严格 JSON：{"thesis":"≤24字核心策略","line":"1条直接可发的零AI味微信原话"}
            """
            let req = GoutouHarnessTurnRequest(
                messages: [
                    ["role": "system", "content": sys],
                    ["role": "user", "content": "对象：\(input.personName)（\(input.currentScore)°）\n上下文：\(String(input.publicContext.suffix(600)))\n诉求：\(input.query)"]
                ],
                tools: nil,
                temperature: 0.45,
                maxTokens: 1024
            )
            if case .ok(let content, _, _) = await transport(req),
               let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content),
               let line = (dict["line"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !line.isEmpty {
                let thesis = (dict["thesis"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "低需求感推进核心目标"
                return GoutouSpecialistVerdict(role: .strategist, badge: "操盘手", thesis: thesis, proposedLine: line)
            }
        }
        return GoutouSpecialistVerdict(role: .strategist, badge: "操盘手", thesis: "模型未返回有效候选", proposedLine: "")
    }

    private static func runEmpathySpecialist(
        input: GoutouHarnessInput,
        constraintBlock: String,
        dossier: GoutouPersonDossier?,
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)?
    ) async -> GoutouSpecialistVerdict {
        if let transport {
            let sys = """
            你是并发辩论中的「🫀 情绪共鸣师」。专注读懂潜台词、减少对方心理压力、用温暖不讨好的口吻拉近信任。严禁编造未确认的时间、地点、金额或已做过的事。
            \(constraintBlock)
            只输出严格 JSON：{"thesis":"≤24字情绪切入点","line":"1条自然温暖零套话的微信原话"}
            """
            let req = GoutouHarnessTurnRequest(
                messages: [
                    ["role": "system", "content": sys],
                    ["role": "user", "content": "对象：\(input.personName)\n档案观察：\(dossier?.toneNotes ?? "")\n上下文：\(String(input.publicContext.suffix(600)))\n诉求：\(input.query)"]
                ],
                tools: nil,
                temperature: 0.5,
                maxTokens: 1024
            )
            if case .ok(let content, _, _) = await transport(req),
               let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content),
               let line = (dict["line"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !line.isEmpty {
                let thesis = (dict["thesis"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "零压力接住对方情绪"
                return GoutouSpecialistVerdict(role: .empathy, badge: "共鸣师", thesis: thesis, proposedLine: line)
            }
        }
        return GoutouSpecialistVerdict(role: .empathy, badge: "共鸣师", thesis: "模型未返回有效候选", proposedLine: "")
    }
}

// MARK: - 3. 0.12s 预推演分支缓存（Speculative Prefetch Store）

struct GoutouPrefetchBranch: Codable, Equatable, Identifiable {
    let id: UUID
    let triggerLabel: String
    let triggerKeywords: [String]
    let counterReply: String
    let strategyNote: String
    let twinVerdict: String

    init(
        id: UUID = UUID(),
        triggerLabel: String,
        triggerKeywords: [String],
        counterReply: String,
        strategyNote: String,
        twinVerdict: String = "🟢 预推演合规"
    ) {
        self.id = id
        self.triggerLabel = triggerLabel
        self.triggerKeywords = triggerKeywords
        self.counterReply = counterReply
        self.strategyNote = strategyNote
        self.twinVerdict = twinVerdict
    }
}

struct GoutouPrefetchBundle: Codable, Equatable {
    let personID: UUID
    let personName: String
    let generatedAt: Date
    let expiresAt: Date
    let branches: [GoutouPrefetchBranch]
}

struct GoutouPrefetchMatch: Equatable {
    let branch: GoutouPrefetchBranch
    let matchedKeyword: String
    let latencyMs: Int
}

enum GoutouSpeculativePrefetchStore {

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

    private static func fileURL(for personID: UUID, workspace: GoutouOSWorkspace) -> URL {
        workspace.rootURL
            .appendingPathComponent("PREFETCH", isDirectory: true)
            .appendingPathComponent("\(personID.uuidString).json")
    }

    /// v5.0.21 (3.2)：不再预埋写死的假回复与假胜率分；仅保存空分支，等待真实模型或用户操作。
    @discardableResult
    static func precomputeAndSave(
        personID: UUID,
        personName: String,
        constraints: [GTPlanConstraintSummary],
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouPrefetchBundle {
        let bundle = GoutouPrefetchBundle(
            personID: personID,
            personName: personName,
            generatedAt: now,
            expiresAt: now.addingTimeInterval(24 * 3600),
            branches: []
        )
        let url = fileURL(for: personID, workspace: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(bundle) {
            try? data.write(to: url, options: .atomic)
        }
        return bundle
    }

    static func load(for personID: UUID, workspace: GoutouOSWorkspace = .shared, now: Date = Date()) -> GoutouPrefetchBundle? {
        let url = fileURL(for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url),
              let bundle = try? decoder.decode(GoutouPrefetchBundle.self, from: data),
              bundle.expiresAt > now else {
            return nil
        }
        return bundle
    }

    /// `<1ms` 零网络命中预推演分支，键盘秒出经过孪生压测的反手句！
    static func matchIncoming(
        _ incomingText: String,
        for personID: UUID,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouPrefetchMatch? {
        let start = Date()
        let clean = incomingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2, let bundle = load(for: personID, workspace: workspace, now: now) else {
            return nil
        }
        for branch in bundle.branches {
            if let kw = branch.triggerKeywords.first(where: { clean.contains($0) }) {
                let elapsedMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
                return GoutouPrefetchMatch(branch: branch, matchedKeyword: kw, latencyMs: elapsedMs)
            }
        }
        return nil
    }
}

// MARK: - 4. 可选个人私有大脑后端客户端（Goutou Brain Server — 断连无感回退本地）

struct GoutouBrainHealthStatus: Codable, Equatable {
    let ok: Bool
    let version: String
    let mcpToolCount: Int
    let modelsConfigured: [String]
    /// 最近一次出句：第一条 / 全部用了多少毫秒，以及最近一次失败的原因
    var lastFirstMs: Int? = nil
    var lastTotalMs: Int? = nil
    var lastError: String = ""
}

enum GoutouBrainServerClient {

    @available(iOS 15.0, macOS 12.0, *)
    static func checkHealth(config: GoutouConfig, timeoutSeconds: TimeInterval = 4.0) async -> GoutouBrainHealthStatus? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let url = base.appendingPathComponent("v1/health")
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeoutSeconds
        let token = config.brainServerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeoutSeconds
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return GoutouBrainHealthStatus(
            ok: (dict["ok"] as? Bool) ?? true,
            version: (dict["version"] as? String) ?? "unknown",
            mcpToolCount: (dict["mcp_tool_count"] as? Int) ?? 0,
            modelsConfigured: (dict["models"] as? [String]) ?? [],
            lastFirstMs: (dict["last_timing_ms"] as? [String: Any])?["first"] as? Int,
            lastTotalMs: (dict["last_timing_ms"] as? [String: Any])?["total"] as? Int,
            lastError: (dict["last_error"] as? String) ?? ""
        )
    }

    /// 请求私有大脑后端并发多专家 + MCP 工具编排（等待时间 28s 长于服务端 20s 超时；若未配置或实验室未开则返回 nil）。
    @available(iOS 15.0, macOS 12.0, *)
    static func requestCloudDebate(
        config: GoutouConfig,
        input: GoutouHarnessInput,
        causalDirective: String,
        goalDirective: String,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> GoutouParallelDebateResult? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let url = base.appendingPathComponent("v1/agent/debate")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeoutSeconds
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = config.brainServerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
        let body: [String: Any] = [
            "query": input.query,
            "person_id": input.personID?.uuidString ?? "",
            "person_name": input.personName,
            "warmth_score": input.currentScore,
            "scene": input.sceneHint ?? dossier?.scene ?? "general",
            "relationship": dossier?.relationshipLabel ?? "普通熟人",
            "public_context": String(input.publicContext.suffix(600)),
            "facts": Array((input.memories + (dossier?.facts ?? [])).prefix(16)),
            "hard_constraints": (dossier?.activeConstraints(at: input.now) ?? input.constraints).filter(\.isHard).map(\.label),
            "causal_directive": causalDirective,
            "goal_directive": goalDirective,
            "city": input.selfProfile.city,
            "fast_model": config.routed(for: .fast).model,
            "deep_model": config.routed(for: .deep).model
        ]
        guard let encoded = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = encoded

        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = timeoutSeconds
        sessionCfg.timeoutIntervalForResource = timeoutSeconds + 2
        let session = URLSession(configuration: sessionCfg)
        defer { session.finishTasksAndInvalidate() }

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        let answer = (root["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawCards = (root["reply_cards"] as? [[String: Any]]) ?? []
        let parsedCards: [GoutouHarnessReplyCard] = rawCards.compactMap { c in
            guard let text = (c["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return GoutouHarnessReplyCard(
                tag: (c["tag"] as? String) ?? "云端大脑推荐",
                text: text,
                twinVerdict: c["twin_verdict"] as? String,
                twinPredictedReply: c["twin_predicted_reply"] as? String,
                scoreDelta: c["score_delta"] as? Int
            )
        }
        // 云端返回的任何候选同样必须过本机确定性硬约束防火墙！
        let allConstraints = (dossier?.activeConstraints(at: input.now) ?? []) + input.constraints
        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            parsedCards.map(\.text),
            constraints: allConstraints,
            memories: input.memories,
            isSuppressed: input.isSuppressed,
            now: input.now
        )
        let allowed = Set(vet.accepted)
        let safeCards = parsedCards.filter { allowed.contains($0.text) }
        guard !answer.isEmpty || !safeCards.isEmpty else { return nil }

        let specArr = (root["specialists"] as? [[String: Any]]) ?? []
        let specialists: [GoutouSpecialistVerdict] = specArr.compactMap { s in
            guard let roleRaw = s["role"] as? String,
                  let role = GoutouSpecialistVerdict.Role(rawValue: roleRaw) else { return nil }
            return GoutouSpecialistVerdict(
                role: role,
                badge: (s["badge"] as? String) ?? role.displayTitle,
                thesis: (s["thesis"] as? String) ?? "",
                proposedLine: (s["proposed_line"] as? String) ?? "",
                scoreDelta: s["score_delta"] as? Int
            )
        }
        let branches = (root["sandbox_branches"] as? [String]) ?? []

        return GoutouParallelDebateResult(
            specialists: specialists,
            synthesisAnswer: answer,
            finalCards: safeCards,
            sandboxBranches: branches,
            usedParallelOnline: true,
            usedBrainServer: true,
            filteredUnsafeCount: vet.filteredCount
        )
    }
}
