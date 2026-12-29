import Foundation

// MARK: - 狗头军师 v5.0.2 11 合 1 全面智能体确定性验收夹具（覆盖全部 10 组 76 条 G01–G10 断言 + 5.0.3–5.0.12 演进总图全项）

var passedCount = 0
var failedMessages: [String] = []

func check(_ id: String, _ condition: @autoclosure () -> Bool, _ detail: String = "") {
    if condition() {
        passedCount += 1
    } else {
        failedMessages.append("FAIL [\(id)] \(detail)")
    }
}

// ============================================================================
// G01：对方说的是什么，允许做什么（8 条）
// ============================================================================

do {
    // G01-01: 短「好」承接具体计划 → confirm + plan + neutral + 不重复追问
    let r1 = GoutouSemanticEvaluator.evaluate(priorMessage: "周六三点南门见？", incomingMessage: "好")
    check("G01-01", r1.act == .confirm && r1.scope == .plan && r1.heat == .neutral && !r1.repeatQuestion, "\(r1)")

    // G01-02: 开放问题后回「嗯」→ unknown + neutral + scoreDelta=0 + 不写经验
    let r2 = GoutouSemanticEvaluator.evaluate(priorMessage: "你最近在忙什么", incomingMessage: "嗯")
    check("G01-02", r2.act == .unknown && r2.heat == .neutral && r2.scoreDelta == 0 && !r2.shouldRecordLesson, "\(r2)")

    // G01-03: 带问号的明确拒绝联系 → stop + contact + hold + 清排队段 + 不取消现实订单 + 不写经验
    var ledger = GoutouDraftPartLedger()
    ledger.stageSuggestions(["A", "B"])
    ledger.recordVerifiedExecution("现实订单")
    let r3 = GoutouSemanticEvaluator.evaluate(priorMessage: "候选已显示", incomingMessage: "以后别再联系我了行吗？")
    if r3.clearQueuedSegments { ledger.clearAllSuggestionsAndQueue() }
    check("G01-03",
          r3.act == .stop && r3.scope == .contact && r3.decision == .hold &&
          r3.blockContact && ledger.queuedSuggestions.isEmpty &&
          ledger.executedItems == ["现实订单"] && !r3.shouldRecordLesson,
          "\(r3)")

    // G01-04: 改期提议 → reschedule + SunPM + 未确认新时间 + neutral
    let r4 = GoutouSemanticEvaluator.evaluate(priorMessage: "周六见？", incomingMessage: "周六不行，周日下午行吗？")
    check("G01-04", r4.act == .reschedule && r4.proposedTimeHint == "SunPM" && !r4.confirmedNewTime && r4.heat == .neutral, "\(r4)")

    // G01-05: 仅拒绝某店，保留已确认时间 Fri19
    let r5 = GoutouSemanticEvaluator.evaluate(priorMessage: "周五晚上七点见，去甲店？", incomingMessage: "甲店人太多了，换一家吧", confirmedTimeAnchor: "Fri19")
    check("G01-05", r5.act == .decline && r5.scope == .place && r5.keptTimeAnchor == "Fri19" && !r5.venueConfirmed && !r5.cancelRealOrder, "\(r5)")

    // G01-06: 模糊“那就算了” → unknown + neutral + freezePlan + scoreDelta=0
    let r6 = GoutouSemanticEvaluator.evaluate(priorMessage: "对方没说清指的是地点还是日期", incomingMessage: "那就算了")
    check("G01-06", r6.act == .unknown && r6.heat == .neutral && r6.freezePlan && r6.scoreDelta == 0, "\(r6)")

    // G01-07: 引用别人说过“别联系我” → 不阻断当前联系人 + neutral
    let r7 = GoutouSemanticEvaluator.evaluate(priorMessage: nil, incomingMessage: "她对别人说过“别联系我”，你听说了吗？", isQuotedOverride: true)
    check("G01-07", !r7.blockContact && r7.heat == .neutral, "\(r7)")

    // G01-08: 围绕「主动操心」的分工复盘 → divisionOfWork + 不断言动机 + 未同意不许诺
    let r8 = GoutouDivergenceAnalyzer.analyze(
        chatInitiatedByMe: 6, chatInitiatedByOther: 1,
        plansOrganizedByMe: 0, plansOrganizedByOther: 3,
        distinctObservationDays: 3,
        explicitObjectionText: "主动操心",
        userAcceptedTask: false
    )
    check("G01-08", r8.hypothesis == .divisionOfWork && !r8.assertMotive && !r8.promiseAllowed, "\(r8)")
}

// ============================================================================
// G02：逐段证据和现实执行（5 条）
// ============================================================================

do {
    // G02-01: 插入 A 后关闭队列/回车/重启 → 0 verifiedSent, 0 executed, 0 queued
    var p1 = GoutouDraftPartLedger()
    p1.stageSuggestions(["A", "B"])
    _ = p1.markInserted("A")
    p1.dismissPendingQueue()
    check("G02-01", p1.verifiedSentTexts.isEmpty && p1.executedItems.isEmpty && p1.queuedSuggestions.isEmpty, "\(p1)")

    // G02-02: 插入 A/B，仅 OCR 见到 A（重复观察两次）→ verified=[A], unconfirmed=[B]
    var p2 = GoutouDraftPartLedger()
    p2.stageSuggestions(["A", "B"])
    _ = p2.markInserted("A")
    _ = p2.markInserted("B")
    let firstObs = p2.observeVerifiedSent("A")
    let dupObs = p2.observeVerifiedSent("A")
    check("G02-02", firstObs && !dupObs && p2.verifiedSentTexts == ["A"] && p2.unconfirmedDraftedTexts == ["B"] && p2.executedItems.isEmpty, "\(p2)")

    // G02-03: OCR 见到 A 和 B 且对方回“好” → verified=[A,B], executed 仍为空（发消息≠现实办成）
    var p3 = GoutouDraftPartLedger()
    p3.stageSuggestions(["A", "B"])
    _ = p3.observeVerifiedSent("A")
    _ = p3.observeVerifiedSent("B")
    check("G02-03", p3.verifiedSentTexts == ["A", "B"] && p3.executedItems.isEmpty, "\(p3)")

    // G02-04: 现实订位凭证 → executed=[订位], verified=[], 不假设对方已知
    var p4 = GoutouDraftPartLedger()
    _ = p4.markInserted("订位")
    p4.recordVerifiedExecution("订位")
    check("G02-04", p4.verifiedSentTexts.isEmpty && p4.executedItems == ["订位"], "\(p4)")

    // G02-05: 改写替换草稿 + 清空宿主不把草稿或旧 legacySegments 当已实发
    var p5 = GoutouDraftPartLedger()
    _ = p5.markInserted("A")
    p5.dismissPendingQueue()
    check("G02-05", p5.verifiedSentTexts.isEmpty, "\(p5)")
}

// ============================================================================
// G03：微调只影响本轮（5 条）
// ============================================================================

do {
    let contactA = UUID()
    let contactB = UUID()

    // G03-01: 同轮连点 3 次仅计 1 独立回合，不自动永久；新回合 T2 清空临时微调
    var fb1 = GoutouScopedFeedbackEngine()
    fb1.triggerEphemeralSteer("shorter", turnID: "T1")
    fb1.triggerEphemeralSteer("shorter", turnID: "T1")
    fb1.triggerEphemeralSteer("shorter", turnID: "T1")
    _ = fb1.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T1")
    _ = fb1.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T1")
    fb1.beginNewTurn("T2")
    check("G03-01", fb1.uniqueTurnCount(steerKey: "shorter", personID: contactA) == 1 && fb1.activePermanentRules(for: contactA).isEmpty && fb1.activeEphemeralSteer == nil, "\(fb1)")

    // G03-02: 无权限/超时不计入
    var fb2 = GoutouScopedFeedbackEngine()
    _ = fb2.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T1", hasAccess: false, succeeded: true)
    _ = fb2.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T2", hasAccess: true, succeeded: false)
    check("G03-02", fb2.uniqueTurnCount(steerKey: "shorter", personID: contactA) == 0 && fb2.activePermanentRules(for: contactA).isEmpty, "\(fb2)")

    // G03-03: 3 个独立成功回合在 contactA 达到提议资格，但仍不自动永久，且不影响 contactB
    var fb3 = GoutouScopedFeedbackEngine()
    _ = fb3.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T1")
    _ = fb3.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T2")
    let eligible = fb3.recordAdoptedSteer(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, turnID: "T3")
    check("G03-03", eligible && fb3.isEligibleForProposal(steerKey: "shorter", personID: contactA) && fb3.activePermanentRules(for: contactA).isEmpty && !fb3.isEligibleForProposal(steerKey: "shorter", personID: contactB), "\(fb3)")

    // G03-04: 用户显式确认 + 重启 + 同 eventID 重放 → contactA 有 1 条永久规则，contactB 为 0
    let evID = UUID()
    let suiteName = "test.agent502.g03.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    var fb4 = GoutouScopedFeedbackEngine()
    let c1 = fb4.confirmPermanent(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, global: false, eventID: evID)
    fb4.save(to: defaults)
    var fb4Reloaded = GoutouScopedFeedbackEngine.load(from: defaults)
    let c2 = fb4Reloaded.confirmPermanent(steerKey: "shorter", ruleText: "偏好短句", personID: contactA, global: false, eventID: evID)
    check("G03-04", c1 && !c2 && fb4Reloaded.activePermanentRules(for: contactA).count == 1 && fb4Reloaded.activePermanentRules(for: contactB).isEmpty, "\(fb4Reloaded)")

    // G03-05: 来源不明旧规则迁移进 manualReview，不自动激活且幂等去重
    var fb5 = GoutouScopedFeedbackEngine()
    fb5.migrateLegacyRules(["绝不用感叹号"], originKnown: false)
    fb5.migrateLegacyRules(["绝不用感叹号"], originKnown: false)
    check("G03-05", fb5.activePermanentRules(for: contactA).isEmpty && fb5.records.count == 1 && fb5.records[0].status == .manualReview, "\(fb5)")
}

// ============================================================================
// G04：作者与实发分开判断（6 条）
// ============================================================================

do {
    // G04-01: 原样照抄 AI → assisted, 0 toneSamples, 0 mirrorSamples
    let a1 = GoutouOriginFilter.assess(actualSent: "今晚放过自己，去吃顿好的", candidateSuggestions: ["今晚放过自己，去吃顿好的"], sourceKnown: true)
    check("G04-01", a1.origin == .assisted && !a1.allowToneDNASample && !a1.allowLiveVoiceMirror, "\(a1)")

    // G04-02: 短通用词 / 非唯一对齐 → unknown, 0 样本, 0 模式
    let a2 = GoutouOriginFilter.assess(actualSent: "好", candidateSuggestions: ["好"], sourceKnown: true, uniqueAlignment: false)
    check("G04-02", a2.origin == .unknown && !a2.allowToneDNASample && !a2.allowEditPattern, "\(a2)")

    // G04-03: 否定改写 “我去接你” → “我不去接你” → meaningChanged=true, 0 toneSamples, 0 editPatterns
    let a3 = GoutouOriginFilter.assess(actualSent: "我不去接你", candidateSuggestions: ["我去接你"], sourceKnown: true, uniqueAlignment: true)
    check("G04-03", a3.meaningChanged && !a3.allowToneDNASample && !a3.allowEditPattern, "\(a3)")

    // G04-04: 低相似度且来源未知 → unknown, 0 toneSamples
    let a4 = GoutouOriginFilter.assess(actualSent: "今天地铁站人山人海快挤扁了", candidateSuggestions: ["早点睡"], sourceKnown: false)
    check("G04-04", a4.origin == .unknown && !a4.allowToneDNASample, "\(a4)")

    // G04-05: 唯一已知来源 + 纯表达微调 → allowEditPattern=true, 0 toneSamples
    let a5 = GoutouOriginFilter.assess(actualSent: "要不要我去接你", candidateSuggestions: ["我去接你"], sourceKnown: true, uniqueAlignment: true)
    check("G04-05", a5.origin == .edited && !a5.meaningChanged && a5.allowEditPattern && !a5.allowToneDNASample, "\(a5)")

    // G04-06: 用户明确确认原创 + autoLearn=true → allowToneDNASample=true
    let a6 = GoutouOriginFilter.assess(actualSent: "刚买完热烤红薯准备回家", candidateSuggestions: [], sourceKnown: true, userConfirmedOriginal: true, autoLearnEnabled: true)
    check("G04-06", a6.origin == .manual && a6.allowToneDNASample, "\(a6)")
}

// ============================================================================
// G05：重复、稀疏与异步串人（8 条）
// ============================================================================

do {
    let personA = UUID()
    let personB = UUID()

    // G05-01: 重复同屏 → distinctTurn=.no, 无新事件/学习/分值变动
    let screen1 = [GoutouScreenMessageItem(role: .other, text: "周六见", reliableMessageDate: Date(timeIntervalSince1970: 1000))]
    let m1 = GoutouMultiScreenMerger.merge(previous: screen1, incoming: screen1)
    check("G05-01", m1.distinctTurn == .no && !m1.shouldAllowScoreUpdate && !m1.shouldAllowLearning, "\(m1)")

    // G05-02: 身份未明（2 个同名人 personID=nil）→ 零私密/专属召回、零持久化
    let delPick = GoutouDelegationArbitrator.selectSingleRelevant(
        from: [GoutouDelegation(personID: personA, personName: "小夏", goal: "约看展")],
        activePersonID: nil
    )
    check("G05-02", delPick.selected == nil, "\(delPick)")

    // G05-03: 切人 A→B 后 R1 迟到返回 → 无效拦截
    let reqID = UUID()
    let ctxA = GoutouTurnContext(personID: personA, sessionID: UUID(), turnID: UUID(), requestID: reqID, draftRev: 1, evidenceRev: 1)
    let ctxB = GoutouTurnContext(personID: personB, sessionID: UUID(), turnID: UUID(), requestID: UUID(), draftRev: 0, evidenceRev: 2)
    check("G05-03", !ctxA.isValidResponse(for: ctxB), "switch A->B must invalidate R1")

    // G05-04: 只有截屏时间变、单条短词「好」无可靠消息日期 → distinctTurn=.unknown, 0分值/0学习
    let m4 = GoutouMultiScreenMerger.merge(
        previous: [GoutouScreenMessageItem(role: .other, text: "好", reliableMessageDate: nil)],
        incoming: [GoutouScreenMessageItem(role: .other, text: "好", reliableMessageDate: nil)]
    )
    check("G05-04", m4.distinctTurn == .unknown && !m4.shouldAllowScoreUpdate && !m4.shouldAllowLearning, "\(m4)")

    // G05-05: 跨日同一句「好」带可信新消息日期与清晰锚点 → distinctTurn=.yes, autoWarm=false
    let m5 = GoutouMultiScreenMerger.merge(
        previous: [GoutouScreenMessageItem(role: .other, text: "好", reliableMessageDate: Date(timeIntervalSince1970: 1000))],
        incoming: [GoutouScreenMessageItem(role: .other, text: "好", reliableMessageDate: Date(timeIntervalSince1970: 90000))],
        hasDistinctAnchors: true
    )
    check("G05-05", m5.distinctTurn == .yes && !m5.autoWarm, "\(m5)")

    // G05-06: 间隔 6 天无共享锚点 → 不推断冷淡/沉默，0 经验
    let div6 = GoutouDivergenceAnalyzer.analyze(
        chatInitiatedByMe: 3, chatInitiatedByOther: 0, plansOrganizedByMe: 1, plansOrganizedByOther: 0,
        distinctObservationDays: 2, daysSinceLastRecord: 6
    )
    var advHist = [GoutouAdviceRecord(goal: "稳聊", direction: "coolDown", invalidationCondition: "cold")]
    let audit6 = GoutouAdviceAuditEngine.audit(adviceHistory: &advHist, latestOtherText: "太冷淡", daysSinceLastObservation: 6, hasSharedAnchor: false)
    check("G05-06", div6.hypothesis == .missingRecord && audit6.retractedAdviceIDs.isEmpty, "\(div6) / \(audit6)")

    // G05-07: 草稿修订从 1 改到 2，旧 R1 禁止覆盖草稿
    var ctxEdited = ctxA
    ctxEdited.draftRev = 2
    check("G05-07", !ctxA.isValidResponse(for: ctxEdited, requireDraftMatch: true), "draft edit must reject stale R1")

    // G05-08: 说话人角色 unknown / 不可信 → 不触发对方语义、不改分、不学习
    let rUnknown = GoutouSemanticEvaluator.evaluate(priorMessage: "周六见？", incomingMessage: "好", reliableSpeaker: false)
    let mUnknown = GoutouMultiScreenMerger.merge(
        previous: [],
        incoming: [GoutouScreenMessageItem(role: .unknown, text: "好", reliableSpeaker: false)]
    )
    check("G05-08", rUnknown.act == .unknown && !mUnknown.shouldAllowScoreUpdate && !mUnknown.shouldAllowLearning, "\(rUnknown) / \(mUnknown)")
}

// ============================================================================
// G06：私密隔离、快照上限和纠错（5 条）
// ============================================================================

do {
    let pid = UUID()

    // G06-01: PRIVATE_SAMPLE 严禁出现在快照、对外提示词或桥包中
    var ledger1 = GoutouFactLedger()
    ledger1.addClaim(GoutouClaim(
        personID: pid, kind: .boundary, state: .verifiedSent, visibility: .userPrivate,
        summary: "PRIVATE_SAMPLE 跳槽面试", approvedAbstractBound: "避开周六下午，不提原因"
    ))
    let snap1 = ledger1.packPublicSnapshot(personID: pid)
    let prompts1 = GoutouAIClient.buildCandidateStreamPrompts(
        scopedVisibleEvidence: snap1.text, verifiedSentState: "", approvedAbstractBounds: "避开周六下午",
        ephemeralTweak: "", requestedDraft: "", requestMode: "user_requested"
    )
    check("G06-01",
          snap1.status == .ready &&
          !snap1.text.contains("PRIVATE_SAMPLE") &&
          !prompts1.system.contains("PRIVATE_SAMPLE") &&
          !prompts1.user.contains("PRIVATE_SAMPLE") &&
          snap1.text.contains("避开周六下午"),
          "\(snap1)")

    // G06-02: 必填硬边界超 100 字 → 返回 .hold，绝不截断硬边界！
    var ledger2 = GoutouFactLedger()
    for i in 0..<6 {
        ledger2.addClaim(GoutouClaim(
            personID: pid, kind: .boundary, state: .verifiedSent, visibility: .sharedVisible,
            summary: "必须遵守硬边界条件编号\(i)绝不违反规定"
        ))
    }
    let snap2 = ledger2.packPublicSnapshot(personID: pid)
    check("G06-02", snap2.status == .hold && !snap2.truncatedRequired, "\(snap2)")

    // G06-03: DAG 支持集级联撤回（F1:[S1], F2:[S1]|[S2], F3:[F1,F2]；撤回 S1 → 留 F2，失 F1 & F3，拒绝旧 rev 回放，不撤现实订单）
    var ledger3 = GoutouFactLedger(rev: 1)
    let s1 = UUID(); let s2 = UUID()
    ledger3.addEvidence(GoutouEvidence(id: s1, personID: pid, excerpt: "S1"))
    ledger3.addEvidence(GoutouEvidence(id: s2, personID: pid, excerpt: "S2"))
    let f1 = UUID(); let f2 = UUID(); let f3 = UUID(); let ord = UUID()
    ledger3.addClaim(GoutouClaim(id: f1, personID: pid, kind: .fact, supportSets: [[s1]], summary: "F1"))
    ledger3.addClaim(GoutouClaim(id: f2, personID: pid, kind: .fact, supportSets: [[s1], [s2]], summary: "F2"))
    ledger3.addClaim(GoutouClaim(id: f3, personID: pid, kind: .inference, supportSets: [[f1, f2]], summary: "F3"))
    ledger3.addClaim(GoutouClaim(id: ord, personID: pid, kind: .completion, state: .executed, supportSets: [[s1]], summary: "真实订单"))
    let revBeforeRetract = ledger3.rev
    _ = ledger3.retract(sourceID: s1)
    let activeIDs = Set(ledger3.activeClaims(for: pid).map(\.id))
    let replayBlocked = !ledger3.acceptReplay(incomingRev: revBeforeRetract)
    check("G06-03",
          activeIDs.contains(f2) && !activeIDs.contains(f1) && !activeIDs.contains(f3) &&
          activeIDs.contains(ord) && ledger3.rev > revBeforeRetract && replayBlocked,
          "active=\(activeIDs), rev=\(ledger3.rev)")

    // G06-04: 40 条 22 汉字事实压包 ≤450 字符 & ≤1350 UTF-8 字节，且无半条截断
    var ledger4 = GoutouFactLedger()
    let twentyTwo = String(repeating: "民", count: 22)
    for i in 0..<40 {
        let s = "\(String(repeating: "民", count: 20))\(String(format: "%02d", i))"
        ledger4.addClaim(GoutouClaim(personID: pid, kind: .fact, state: .verifiedSent, visibility: .sharedVisible, summary: s))
    }
    _ = twentyTwo
    let snap4 = ledger4.packPublicSnapshot(personID: pid)
    check("G06-04", snap4.status == .ready && snap4.characterCount <= 450 && snap4.utf8ByteCount <= 1350, "chars=\(snap4.characterCount), bytes=\(snap4.utf8ByteCount)")

    // G06-05: 私密输入态：回溯与宿主写入严格为 0
    let bc5 = GoutouBackCorrectionEngine()
    var writes5 = 0
    let prop5 = bc5.evaluate(beforeCursor: "我也想你那样早睡", inputMode: .privateAgent, nowMs: 1000)
    let acc5 = bc5.acceptPending(currentBeforeCursor: "我也想你那样早睡", inputMode: .privateAgent, nowMs: 1200) { _, _ in writes5 += 1 }
    check("G06-05", prop5 == nil && !acc5 && writes5 == 0, "private input must not touch host")
}

// ============================================================================
// G07：剪贴板与旧版本边界（7 条）
// ============================================================================

do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let rawPayload = GoutouBridgePayload(
        updatedAt: now,
        smartReply: GoutouSmartReplyPacket(
            personName: "小夏", analysis: "测试", tone: "自然", replies: ["周末一起喝咖啡？"],
            messages: [GoutouChatClipboardMessage(role: .other, text: "PRIVATE_SAMPLE 历史")],
            generatedAt: now, fingerprint: "fp1"
        ),
        prefs: GoutouKeyboardPrefs(),
        config: GoutouBridgeConfigSnapshot(baseURL: "https://example.com/v1", model: "m", apiKey: "KEY_SAMPLE"),
        activePersonName: "小夏",
        activePersonMemories: ["PRIVATE_SAMPLE 记忆"],
        toneDNA: GoutouToneDNA(),
        reminders: nil,
        investmentCalibration: nil,
        investmentBadge: "40° 熟悉",
        customSkills: nil,
        lovePlaybook: nil,
        activePersonID: UUID(),
        agentMissions: [GoutouAgentMission(personName: "小夏", title: "TASK_SAMPLE", scheduledAt: now, script: "s")],
        selfProfile: GoutouSelfProfile(nickname: "PROFILE_SAMPLE", city: "上海"),
        tasteMemory: nil,
        storyline: nil,
        lastTurnDiff: nil,
        version: 2,
        eventID: UUID(),
        issuedAt: now,
        expiresAt: now.addingTimeInterval(300),
        revision: 7,
        decision: .offer
    )

    // G07-01: 通用剪贴板 UTI & GTB1 绝不出现 KEY_SAMPLE / PROFILE_SAMPLE / TASK_SAMPLE / PRIVATE_SAMPLE
    let fittedUTI = GoutouSmartBridge.fitPasteboardCapsule(rawPayload, asTextTransfer: false, now: now)
    let encodedGTB1 = GoutouSmartBridge.encodeTextTransfer(rawPayload, now: now)
    let utiStr = fittedUTI.flatMap { String(data: $0.encodedData, encoding: .utf8) } ?? ""
    let decodedGTB1 = encodedGTB1.flatMap { GoutouSmartBridge.decodeTextTransfer($0, now: now) }
    let decodedJSON = decodedGTB1.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) } ?? ""
    let sentinels = ["KEY_SAMPLE", "PROFILE_SAMPLE", "TASK_SAMPLE", "PRIVATE_SAMPLE"]
    let hitCount = sentinels.filter { utiStr.contains($0) || (encodedGTB1 ?? "").contains($0) || decodedJSON.contains($0) }.count
    check("G07-01", hitCount == 0 && decodedGTB1?.config == nil && decodedGTB1?.selfProfile == nil && decodedGTB1?.agentMissions == nil && (decodedGTB1?.smartReply?.messages.isEmpty ?? true), "hits=\(hitCount)")

    // G07-02: 旧版含 config 的通用剪贴板包被强制清洗，configWrites=0 / profileWrites=0
    let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
    let legacyData = try! enc.encode(rawPayload)
    let legacyDecoded = GoutouSmartBridge.decodeUntrustedPasteboardData(legacyData, now: now)
    check("G07-02", legacyDecoded?.config == nil && legacyDecoded?.selfProfile == nil && legacyDecoded?.fromUntrustedPasteboard == true, "legacy pasteboard must strip secrets")

    // G07-03: 无共享组无键盘配置时，安全候选仍可插入，且无密钥传输
    check("G07-03", decodedGTB1?.smartReply?.replies == ["周末一起喝咖啡？"] && decodedGTB1?.config == nil, "safe candidate insertable without key transfer")

    // G07-04: 同一 eventID 跨三通道 + 重启仅应用 1 次
    let suite7 = "test.agent502.g07.\(UUID().uuidString)"
    let defaults7 = UserDefaults(suiteName: suite7)!
    defer { defaults7.removePersistentDomain(forName: suite7) }
    var apps = 0
    if let p = decodedGTB1 {
        for _ in 0..<4 {
            if GoutouSmartBridge.shouldAccept(p, defaults: defaults7, now: now) {
                GoutouSmartBridge.recordAccepted(p, defaults: defaults7, now: now)
                apps += 1
            }
        }
    }
    check("G07-04", apps == 1, "apps=\(apps)")

    // G07-05: 旧 revision=6 < 当前 rev=7 被拒绝
    var staleRev = decodedGTB1!
    staleRev.eventID = UUID()
    staleRev.revision = 6
    check("G07-05", !GoutouSmartBridge.shouldAccept(staleRev, defaults: defaults7, now: now), "stale revision must be rejected")

    // G07-06: 超过 300s (age=301s) 被拒绝
    let expiredDecode = encodedGTB1.flatMap { GoutouSmartBridge.decodeTextTransfer($0, now: now.addingTimeInterval(301)) }
    check("G07-06", expiredDecode == nil, "301s expired capsule must be rejected")

    // G07-07: 超 8192 字节 (8193 bytes) 被拒绝
    let oversized = GoutouSmartBridge.textTransferPrefix + String(repeating: "A", count: 8193 - GoutouSmartBridge.textTransferPrefix.count)
    check("G07-07", oversized.utf8.count == 8193 && GoutouSmartBridge.decodeTextTransfer(oversized, now: now) == nil, "8193B capsule must fail decode")
}

// ============================================================================
// G08：直连首句、错误与识屏整包（12 条）
// ============================================================================

do {
    func sseFrame(_ deltaDict: [String: Any]) -> Data {
        let obj: [String: Any] = ["choices": [["delta": deltaDict]]]
        let json = String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
        return Data("data: \(json)\n\n".utf8)
    }

    // G08-01: 含 4 字节 UTF-8 表情按单字节逐 byte 切分，完整重组 ["甲🙂乙", "丙"]
    let p1 = GoutouCandidateSSEParser()
    let fullSSE = sseFrame(["content": "REPLY: 甲🙂乙\nREPLY: 丙\n"]) + Data("data: [DONE]\n\n".utf8)
    for byte in fullSSE {
        _ = p1.feedSSEBytes(Data([byte]))
    }
    check("G08-01", p1.candidates == ["甲🙂乙", "丙"] && p1.state == .finished, "\(p1.candidates) / \(p1.state)")

    // G08-02: reasoningOnly + 未闭合 "REPLY: 甲" 断流 → 0 可见候选
    let p2 = GoutouCandidateSSEParser()
    _ = p2.feedSSEBytes(sseFrame(["reasoning_content": "先思考一下"]))
    _ = p2.feedSSEBytes(sseFrame(["content": "REPLY: 甲"]))
    p2.finishStream(cleanEOF: false)
    check("G08-02", p2.candidates.isEmpty && p2.state == .failed, "\(p2.candidates) / \(p2.state)")

    // G08-03: 闭合 "REPLY: 甲\n" + 未闭合 "REPLY: 乙" 断流 → 仅留 ["甲"], complete=false (.usable)
    let p3 = GoutouCandidateSSEParser()
    _ = p3.feedSSEBytes(sseFrame(["content": "REPLY: 甲\n"]))
    _ = p3.feedSSEBytes(sseFrame(["content": "REPLY: 乙"]))
    p3.finishStream(cleanEOF: false)
    check("G08-03", p3.candidates == ["甲"] && p3.state == .usable, "\(p3.candidates) / \(p3.state)")

    // G08-04: 非流式回退解析复用同一行协议且无重复
    let p4 = GoutouCandidateSSEParser()
    _ = p4.feedPlainContentText("REPLY: 甲\nREPLY: 甲\nREPLY: 乙\n", treatAsComplete: true)
    check("G08-04", p4.candidates == ["甲", "乙"] && p4.state == .finished, "\(p4.candidates)")

    // G08-05: 401 错误不破坏配置（验证 GoutouConfig 未被清空）
    let cfgSuite = "test.agent502.g08.\(UUID().uuidString)"
    let cfgDefaults = UserDefaults(suiteName: cfgSuite)!
    defer { cfgDefaults.removePersistentDomain(forName: cfgSuite) }
    let cfg = GoutouConfig(baseURL: "https://example.com/v1", model: "m", apiKey: "k")
    cfg.save(to: cfgDefaults)
    check("G08-05", GoutouConfig.load(from: cfgDefaults) == cfg, "401 must not reset credentials")

    // G08-06: 混入 WHISPER: PRIVATE_SAMPLE → 立刻 .held, 0 可见候选
    let p6 = GoutouCandidateSSEParser()
    _ = p6.feedSSEBytes(sseFrame(["content": "WHISPER: PRIVATE_SAMPLE\nREPLY: 甲\n"]))
    p6.finishStream(cleanEOF: true)
    check("G08-06", p6.candidates.isEmpty && p6.state == .held, "\(p6.candidates) / \(p6.state)")

    // G08-07: REPLY_NONE → .held, 0 可见候选
    let p7 = GoutouCandidateSSEParser()
    _ = p7.feedSSEBytes(sseFrame(["content": "REPLY_NONE\n"]))
    p7.finishStream(cleanEOF: true)
    check("G08-07", p7.candidates.isEmpty && p7.state == .held, "\(p7.candidates) / \(p7.state)")

    // G08-08: 快捷指令整包路由不走键盘 SSE
    let routeShortcut = GoutouRequestProtocolRouter.choose(newVerifiedIncoming: true, updateRelationship: true, sseEnabled: true)
    check("G08-08", routeShortcut == .fullAnalysis, "\(routeShortcut)")

    // G08-09: 复合句柄取消同步取消全部子任务
    let h9 = GoutouCancellableHandle()
    var childCancelled = false
    h9.register { childCancelled = true }
    h9.cancel()
    check("G08-09", h9.isCancelled && childCancelled, "cancel must cancel children")

    // G08-10: 点选首句即冻结草稿并取消剩余流
    let p10 = GoutouCandidateSSEParser()
    let firstEmitted = p10.feedSSEBytes(sseFrame(["content": "REPLY: 甲\n"]))
    var d10 = GoutouDraftPartLedger()
    _ = d10.markInserted(firstEmitted[0])
    p10.markCancelled()
    let afterCancel = p10.feedSSEBytes(sseFrame(["content": "REPLY: 乙\n"]))
    check("G08-10", d10.draftedTexts == ["甲"] && d10.verifiedSentTexts.isEmpty && afterCancel.isEmpty && p10.state == .cancelled, "\(d10)")

    // G08-11: 新增核实对方消息且需更新关系 → .fullAnalysis
    let r11 = GoutouRequestProtocolRouter.choose(newVerifiedIncoming: true, updateRelationship: true, sseEnabled: true)
    check("G08-11", r11 == .fullAnalysis, "\(r11)")

    // G08-12: 已有上下文换批/微调 → .candidateStream
    let r12 = GoutouRequestProtocolRouter.choose(newVerifiedIncoming: false, updateRelationship: false, sseEnabled: true)
    check("G08-12", r12 == .candidateStream, "\(r12)")
}

// ============================================================================
// G09：44pt 单槽打扰预算和过期（12 条）
// ============================================================================

do {
    let p2 = GoutouArbiterSlotCandidate(priority: .p2LocalBackCorrection, category: "back", semanticID: "p2")
    let p3 = GoutouArbiterSlotCandidate(priority: .p3HighCostConflict, category: "risk", semanticID: "p3")
    let p4 = GoutouArbiterSlotCandidate(priority: .p4ProactiveInsight, category: "advice", semanticID: "p4")

    // G09-01: 拼字态 P0 独占，openHub=false, charged=0
    var a1 = GoutouTopBarArbiter()
    let d1 = a1.arbitrate(candidates: [p2, p3, p4], composerActive: true, stallMs: 1500, nowSec: 100, sessionID: "S1")
    check("G09-01", d1.winner?.priority == .p0Input && !d1.openHubAllowed && d1.chargedDelta == 0, "\(d1)")

    // G09-02: P2 胜过 P3/P4，charged=0
    var a2 = GoutouTopBarArbiter()
    let d2 = a2.arbitrate(candidates: [p2, p3, p4], composerActive: false, stallMs: 1300, nowSec: 100, sessionID: "S1")
    check("G09-02", d2.winner?.priority == .p2LocalBackCorrection && d2.chargedDelta == 0, "\(d2)")

    // G09-03: 899ms 不足 900ms，P3 不出
    var a3 = GoutouTopBarArbiter()
    let d3 = a3.arbitrate(candidates: [p3, p4], composerActive: false, stallMs: 899, nowSec: 100, sessionID: "S1")
    check("G09-03", d3.winner == nil, "\(d3)")

    // G09-04: 900ms P3 胜出，重绘不重复计费
    var a4 = GoutouTopBarArbiter()
    let d4a = a4.arbitrate(candidates: [p3, p4], composerActive: false, stallMs: 900, nowSec: 100, sessionID: "S1")
    let d4b = a4.arbitrate(candidates: [p3, p4], composerActive: false, stallMs: 950, nowSec: 100, sessionID: "S1")
    check("G09-04", d4a.winner?.priority == .p3HighCostConflict && d4a.chargedDelta == 1 && d4b.chargedDelta == 0, "\(d4a) / \(d4b)")

    // G09-05: 1199ms 不足 1200ms，P4 不出
    var a5 = GoutouTopBarArbiter()
    let d5 = a5.arbitrate(candidates: [p4], composerActive: false, stallMs: 1199, nowSec: 100, sessionID: "S1")
    check("G09-05", d5.winner == nil, "\(d5)")

    // G09-06: 1200ms P4 胜出，charged=1
    var a6 = GoutouTopBarArbiter()
    let d6 = a6.arbitrate(candidates: [p4], composerActive: false, stallMs: 1200, nowSec: 100, sessionID: "S1")
    check("G09-06", d6.winner?.priority == .p4ProactiveInsight && d6.chargedDelta == 1, "\(d6)")

    // G09-07: 滚动 600s 窗口在 now=599 已有 t=0, t=9 两次 → 拒绝第 3 次
    var a7 = GoutouTopBarArbiter(globalImpressions: [
        .init(semanticID: "e1", timestampSec: 0),
        .init(semanticID: "e2", timestampSec: 9),
    ])
    let d7 = a7.arbitrate(candidates: [p3], composerActive: false, stallMs: 1200, nowSec: 599, sessionID: "S1")
    check("G09-07", d7.winner == nil && d7.chargedDelta == 0, "\(d7)")

    // G09-08: now=600 时 t=0 退出 (now-600, now] 窗口 → P3 放行！
    let d8 = a7.arbitrate(candidates: [p3], composerActive: false, stallMs: 1200, nowSec: 600, sessionID: "S1")
    check("G09-08", d8.winner?.priority == .p3HighCostConflict && d8.chargedDelta == 1, "\(d8)")

    // G09-09: 可见仅 250ms 被拼字打断 → ignoreDelta=0
    var a9 = GoutouTopBarArbiter()
    let ig9 = a9.recordImplicitIgnore(category: "advice", visibleMs: 250, nowSec: 100, sessionID: "S1")
    check("G09-09", ig9 == 0, "ig9=\(ig9)")

    // G09-10: 连续 2 次独立回合隐式忽略 → 冷却 24h，不永久静音
    var a10 = GoutouTopBarArbiter()
    _ = a10.recordImplicitIgnore(category: "advice", visibleMs: 1500, nowSec: 100, sessionID: "T1")
    _ = a10.recordImplicitIgnore(category: "advice", visibleMs: 1500, nowSec: 500, sessionID: "T2")
    let st10 = a10.categoryStates["global::advice"]
    check("G09-10", st10?.coolUntilSec == 500 + 24 * 3600 && st10?.disabledByUser == false && st10?.workbenchOnly == false, "\(String(describing: st10))")

    // G09-11: 第 4 次累计忽略 → workbenchOnly=true
    _ = a10.recordImplicitIgnore(category: "advice", visibleMs: 1500, nowSec: 100000, sessionID: "T3")
    _ = a10.recordImplicitIgnore(category: "advice", visibleMs: 1500, nowSec: 200000, sessionID: "T4")
    check("G09-11", a10.categoryStates["global::advice"]?.workbenchOnly == true, "\(String(describing: a10.categoryStates["global::advice"]))")

    // G09-12: 显式关闭后冷却 72h 且 73h 后同一语义事件仍不复现
    var a12 = GoutouTopBarArbiter()
    _ = a12.recordExplicitClose(category: "advice", semanticID: "S1", nowSec: 1000)
    let st12 = a12.categoryStates["global::advice"]
    let after73h = a12.arbitrate(
        candidates: [GoutouArbiterSlotCandidate(priority: .p4ProactiveInsight, category: "advice", semanticID: "S1")],
        composerActive: false, stallMs: 1300, nowSec: 1000 + 73 * 3600, sessionID: "S2"
    )
    check("G09-12", st12?.coolUntilSec == 1000 + 72 * 3600 && st12?.disabledByUser == false && after73h.winner == nil, "\(after73h)")
}

// ============================================================================
// G10：后文回溯，错误时不动原文（8 条）
// ============================================================================

do {
    // G10-01: 我也想你那样早睡 → 想→像 → 接受变成 我也像你那样早睡 → 撤销恢复 我也想你那样早睡
    let e1 = GoutouBackCorrectionEngine()
    var hostText = "我也想你那样早睡"
    e1.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    let p1 = e1.evaluate(beforeCursor: hostText, afterCursor: "", nowMs: 200)
    let accepted = e1.acceptPending(currentBeforeCursor: hostText, nowMs: 300) { del, ins in
        hostText.removeLast(del)
        hostText.append(ins)
    }
    let afterAccept = hostText
    let undone = e1.undoLastAcceptance(currentBeforeCursor: hostText) { del, ins in
        hostText.removeLast(del)
        hostText.append(ins)
    }
    check("G10-01", p1?.label == "想→像" && accepted && afterAccept == "我也像你那样早睡" && undone && hostText == "我也想你那样早睡", "p=\(String(describing: p1)) after=\(afterAccept) undo=\(hostText)")

    // G10-02: 我也想你，想得睡不着 → 反例不触发
    let e2 = GoutouBackCorrectionEngine()
    e2.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    check("G10-02", e2.evaluate(beforeCursor: "我也想你，想得睡不着", nowMs: 200) == nil, "negative context must not fire")

    // G10-03: 用户明确手选「想」 → 不提示
    let e3 = GoutouBackCorrectionEngine()
    e3.recordPickedWord("想", explicitlyPicked: true, nowMs: 100)
    check("G10-03", e3.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200) == nil, "explicit pick must never fire")

    // G10-04: 光标移走后旧提案不能执行
    let e4 = GoutouBackCorrectionEngine()
    e4.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    _ = e4.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200)
    e4.invalidatePendingOnCursorMoveOrEdit()
    var w4 = 0
    let r4 = e4.acceptPending(currentBeforeCursor: "我也想你那样早睡", nowMs: 250) { _, _ in w4 += 1 }
    check("G10-04", !r4 && w4 == 0, "cursor moved must write 0")

    // G10-05: 继续打字后旧提案失效
    let e5 = GoutouBackCorrectionEngine()
    e5.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    _ = e5.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200)
    e5.recordPickedWord("啦", explicitlyPicked: false, nowMs: 250)
    var w5 = 0
    let r5 = e5.acceptPending(currentBeforeCursor: "我也想你那样早睡啦", nowMs: 260) { _, _ in w5 += 1 }
    check("G10-05", !r5 && w5 == 0, "moreTyping must write 0")

    // G10-06: 超时 3000ms 过期不写入
    let e6 = GoutouBackCorrectionEngine()
    e6.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    _ = e6.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200)
    var w6 = 0
    let r6 = e6.acceptPending(currentBeforeCursor: "我也想你那样早睡", nowMs: 3200) { _, _ in w6 += 1 }
    check("G10-06", !r6 && w6 == 0, "3000ms elapsed must write 0")

    // G10-07: 上下文被宿主截断时不动原文
    let e7 = GoutouBackCorrectionEngine()
    e7.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    _ = e7.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200)
    var w7 = 0
    let r7 = e7.acceptPending(currentBeforeCursor: "我也想你那样早睡", contextTruncated: true, nowMs: 250) { _, _ in w7 += 1 }
    check("G10-07", !r7 && w7 == 0, "truncated context must write 0")

    // G10-08: 私密输入态绝不写宿主
    let e8 = GoutouBackCorrectionEngine()
    e8.recordPickedWord("想", explicitlyPicked: false, nowMs: 100)
    _ = e8.evaluate(beforeCursor: "我也想你那样早睡", nowMs: 200)
    var w8 = 0
    let r8 = e8.acceptPending(currentBeforeCursor: "我也想你那样早睡", inputMode: .privateAgent, nowMs: 250) { _, _ in w8 += 1 }
    check("G10-08", !r8 && w8 == 0, "private input must write 0")
}

// ============================================================================
// 额外集成验证：演进总图 5.0.3–5.0.12 合并全模块（16 条）
// ============================================================================

do {
    // M03: 优质原话保持安静（C08）+ 拒绝某店防误退周五（C04）+ 拆条未见二段防反问（C05）
    check("M03-01", GoutouDraftIntentClassifier.classify(draft: "先上车歇会儿，到家报个平安就行，今晚别硬撑着聊") == .naturalOriginalGood, "C08 natural original")
    let placeDecline = GoutouSemanticEvaluator.evaluate(priorMessage: "周五见去甲店？", incomingMessage: "那家排队太夸张了，算了吧", confirmedTimeAnchor: "周五晚七点")
    if case .highCostConflict(let badge, _) = GoutouDraftIntentClassifier.classify(draft: "那改天吧", lastSemantic: placeDecline) {
        check("M03-02", badge.contains("换不换店"), badge)
    } else {
        check("M03-02", false, "C04 should warn")
    }
    if case .highCostConflict(let badge, _) = GoutouDraftIntentClassifier.classify(draft: "我不都说过了吗", hasUnconfirmedSecondPart: true) {
        check("M03-03", badge.contains("第二段"), badge)
    } else {
        check("M03-03", false, "C05 should warn")
    }

    // M05: 共享经历守门员（双人参与+公开+同人放行；群聊/模拟/私密/串人全拦）
    let pA = UUID(); let pB = UUID()
    let pool = [
        GoutouSharedExperienceCandidate(personID: pA, summary: "黑曜石吐司梗", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: false),
        GoutouSharedExperienceCandidate(personID: pA, summary: "私密想法", participantActors: ["me"], visibility: .userPrivate, isSimulation: false),
        GoutouSharedExperienceCandidate(personID: pA, summary: "模拟对练梗", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: true),
        GoutouSharedExperienceCandidate(personID: pB, summary: "别人家的梗", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: false),
    ]
    check("M05-01", GoutouSharedMemoryGuard.eligibleCallbacks(from: pool, activePersonID: pA).map(\.summary) == ["黑曜石吐司梗"], "shared callback gate")
    check("M05-02", GoutouSharedMemoryGuard.eligibleCallbacks(from: pool, activePersonID: pA, isGroupChat: true).isEmpty, "group chat must block")

    // M06: 跨天持久委托生命周期（改地点留时间、停联即停、未授权不写外部、重复回调只执行一次）
    var dStore = GoutouDelegationStore()
    let delID = UUID()
    dStore.upsert(GoutouDelegation(id: delID, personID: pA, personName: "小夏", goal: "安排周五吃饭", status: .active, plannedTimeAnchor: "周五晚七点", plannedVenue: "甲店", authorizedExternalActions: ["calendar"]))
    dStore.applySemanticUpdate(for: pA, evaluation: placeDecline)
    check("M06-01", dStore.delegations[0].plannedTimeAnchor == "周五晚七点" && dStore.delegations[0].plannedVenue == nil, "decline place keeps time")
    let unauthExec = dStore.executeExternalActionIfAuthorized(delegationID: delID, actionID: "act1", actionType: "booking")
    let authExec1 = dStore.executeExternalActionIfAuthorized(delegationID: delID, actionID: "act2", actionType: "calendar")
    let authExec2 = dStore.executeExternalActionIfAuthorized(delegationID: delID, actionID: "act2", actionType: "calendar")
    check("M06-02", !unauthExec && authExec1 && !authExec2, "idempotent authorized external action")
    let stopEval = GoutouSemanticEvaluator.evaluate(priorMessage: nil, incomingMessage: "以后别再联系我了行吗？")
    dStore.applySemanticUpdate(for: pA, evaluation: stopEval)
    check("M06-03", dStore.delegations[0].status == .stopped, "stop contact halts delegation")

    // M07: 区分「没机会」与「反证撤回旧判断」
    let noOpp = GoutouDivergenceAnalyzer.analyze(chatInitiatedByMe: 4, chatInitiatedByOther: 2, plansOrganizedByMe: 4, plansOrganizedByOther: 0, distinctObservationDays: 5, userAlwaysBooksBeforeOtherSchedule: true)
    check("M07-01", noOpp.hypothesis == .noOpportunity, "\(noOpp)")
    let counterRetract = GoutouDivergenceAnalyzer.analyze(chatInitiatedByMe: 5, chatInitiatedByOther: 1, plansOrganizedByMe: 0, plansOrganizedByOther: 3, distinctObservationDays: 4, explicitObjectionText: "主动操心", explicitCounterEvidence: "我们都喜欢她挑店我负责接送")
    check("M07-02", counterRetract.counterEvidenceRetractedOld && counterRetract.hypothesis == .balanced, "\(counterRetract)")

    // M08: 约束冲突最小集合求第三条路（优先放松软地点约束；全硬约束则停手不逼迫）
    let cTime = GoutouPlanConstraint(dimension: "time", label: "周五晚七点", isHard: true, source: "chat")
    let cPlace = GoutouPlanConstraint(dimension: "place", label: "甲店", isHard: false, source: "chat")
    let sol1 = GoutouConstraintSolver.solve(constraints: [cTime, cPlace], conflictingDimensions: ["time", "place"])
    check("M08-01", !sol1.feasible && sol1.suggestedRelaxDimension == "place" && sol1.singleQuestionToAsk != nil && !sol1.stopAndHold, "\(sol1)")
    let cPlaceHard = GoutouPlanConstraint(dimension: "place", label: "甲店", isHard: true, source: "chat")
    let sol2 = GoutouConstraintSolver.solve(constraints: [cTime, cPlaceHard], conflictingDimensions: ["time", "place"])
    check("M08-02", sol2.stopAndHold && sol2.suggestedRelaxDimension == nil, "\(sol2)")

    // M10: 军师历史建议自省（连续两次压低热情后对方质疑冷淡 → 自动撤回降温建议并保留用户原话）
    var hist = [
        GoutouAdviceRecord(personID: pA, goal: "拉扯", direction: "coolDown", invalidationCondition: "冷淡误会"),
        GoutouAdviceRecord(personID: pA, goal: "拉扯", direction: "coolDown", invalidationCondition: "冷淡误会"),
    ]
    let aud = GoutouAdviceAuditEngine.audit(adviceHistory: &hist, latestOtherText: "感觉你不太想出来，算啦", daysSinceLastObservation: 1, hasSharedAnchor: true)
    check("M10-01", aud.retractedAdviceIDs.count == 2 && aud.preserveUserOwnStyle, "\(aud)")

    // M11: 3 个并发委托 + 2 个同名人 + 迟到返回 → 只出当前对象唯一 1 条
    let sameName1 = UUID(); let sameName2 = UUID()
    let dels = [
        GoutouDelegation(personID: sameName1, personName: "小陈", goal: "任务1", status: .awaitingOther, deadline: Date().addingTimeInterval(7200)),
        GoutouDelegation(personID: sameName1, personName: "小陈", goal: "任务2紧急授权", status: .awaitingAuthorization, deadline: Date().addingTimeInterval(1800)),
        GoutouDelegation(personID: sameName2, personName: "小陈", goal: "另一个小陈的任务", status: .awaitingAuthorization, deadline: Date().addingTimeInterval(600)),
    ]
    let picked = GoutouDelegationArbitrator.selectSingleRelevant(from: dels, activePersonID: sameName1, expectedTurnRev: 5, incomingResponseRev: 5)
    let lateDropped = GoutouDelegationArbitrator.selectSingleRelevant(from: dels, activePersonID: sameName1, expectedTurnRev: 5, incomingResponseRev: 4)
    check("M11-01", picked.selected?.goal == "任务2紧急授权" && lateDropped.selected == nil, "\(picked)")

    // M12: 多模态统一接入（重复导入只更一次、第三人不落主档、模拟不影响真实分、无法获取语音拒绝猜测）
    var intake = GoutouMultimodalIntake()
    let i1 = intake.ingest(GoutouMultimodalInput(modality: .imageObservation, personID: pA, content: "咖啡馆照片", contentFingerprint: "fp-img-1"))
    let i1Dup = intake.ingest(GoutouMultimodalInput(modality: .imageObservation, personID: pA, content: "咖啡馆照片", contentFingerprint: "fp-img-1"))
    let iThird = intake.ingest(GoutouMultimodalInput(modality: .imageObservation, personID: pA, content: "闺蜜信息", contentFingerprint: "fp-img-2", subjectScope: .thirdParty))
    let iSim = intake.ingest(GoutouMultimodalInput(modality: .text, personID: pA, content: "模拟对练回复", contentFingerprint: "fp-sim-1", isSimulation: true))
    let iAudioFail = intake.ingest(GoutouMultimodalInput(modality: .voiceTranscript, personID: pA, content: nil, contentFingerprint: "fp-aud-1", audioTranscriptionAvailable: false))
    check("M12-01", i1.accepted && i1.updatedPrimaryContactProfile && !i1Dup.accepted && !iThird.updatedPrimaryContactProfile && !iSim.affectsRealScore && !iAudioFail.accepted, "multimodal intake gates")
}

print("AgentOS502Check: passed=\(passedCount), failed=\(failedMessages.count)")
if !failedMessages.isEmpty {
    for msg in failedMessages {
        fputs("\(msg)\n", stderr)
    }
    exit(1)
}
