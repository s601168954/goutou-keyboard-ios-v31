import Foundation

// MARK: - 狗头军师 v5.0.4 确定性合约校验（纯 Foundation，0 网络、0 UIKit）
// 覆盖：R01 白名单智囊洞察胶囊脱敏与 ≤8KiB 桥接往返 / R02 第三条路真实约束求解 /
//       R03 军师自省翻车撤回与分工失衡分析 / R04 共享梗严防跨人/私密/模拟/群聊 /
//       R05 键盘原生多步 ReAct 工具链规划与离线推理 / R06 在线返回硬约束与 AI 套话自动质检 /
//       R07 硬约束碰撞正反避让语义 / R08 旧版消息 JSON 向后兼容

private var passed = 0
private var failed = 0

private func check(_ cond: @autoclosure () -> Bool, _ name: String) {
    if cond() {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL: \(name)\n", stderr)
    }
}

private let now = Date(timeIntervalSince1970: 1_800_000_000)

// MARK: - R01: GTAgentInsightCapsule 白名单脱敏、停联清除与 GTB1 8KiB 往返

do {
    let dirty = GTAgentInsightCapsule(
        subtextIntent: GTSubtextIntent.parse("logistic_friction") ?? .neutral,
        subtextOneLiner: "包含密钥 sk-secret-123456 绝不放行",
        constraints: [
            GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
            GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true), // 重复去重
            GTPlanConstraintSummary(dimension: "invalid_dim", label: "非法维度", isHard: true),
            GTPlanConstraintSummary(dimension: "place", label: "https://evil.invalid", isHard: false),
            GTPlanConstraintSummary(dimension: "place", label: "避开排队店", isHard: false),
            GTPlanConstraintSummary(dimension: "time", label: "周六晚", isHard: true),
            GTPlanConstraintSummary(dimension: "energy", label: "低耗能轻松局", isHard: false),
            GTPlanConstraintSummary(dimension: "budget", label: "超出第4条截断", isHard: false),
        ],
        thirdWay: GTThirdWayCard(
            headline: "第三条路 · 松开「避开排队店」",
            keepHardSummary: "守住：不吃辣 / 周六晚",
            relaxSoftSummary: "只换一家不用排队的小馆子",
            singleQuestion: "时间照旧，我换一家清淡不用排队的店好吗？",
            stopAndHold: false
        ),
        selfReflection: GTSelfReflectionAlert(
            reason: "连续压低热情后对方疑心你冷淡，已收回旧降温建议",
            retractedCount: 2,
            divergenceKind: "adviceRetracted",
            adjustmentHint: "切回自然暖一点的真实口吻"
        ),
        sharedMemoryHook: "上次一起看的胶片展",
        generatedAt: now
    )

    let clean = dirty.sanitized()
    check(clean.subtextIntent == .logisticFriction, "R01.1 subtext_intent snake_case 解析正确")
    check(clean.subtextOneLiner == nil, "R01.2 含 sk- 密钥的潜台词摘要必须被直接丢弃")
    check(clean.constraints.count == 4, "R01.3 非法维度/URL/重复项被剥离且硬限 ≤4 条")
    check(!clean.constraints.contains(where: { $0.label.contains("http") || $0.dimension == "invalid_dim" }), "R01.4 约束清洗无 URL 与非法维度")
    check(clean.thirdWay?.headline.contains("第三条路") == true, "R01.5 合法第三条路卡片保留")
    check(clean.selfReflection?.retractedCount == 2, "R01.6 合法军师自省警报保留")
    check(clean.sharedMemoryHook == "上次一起看的胶片展", "R01.7 合法共享梗保留")

    let personID = UUID()
    let signal = GTAgentSignal(kind: .changePlace, token: "abcdef0123456789", previous: nil, reliable: true, repeated: false, score: 66)
    var payload = GoutouBridgePayload(
        updatedAt: now,
        smartReply: GoutouSmartReplyPacket(
            personName: "林夏", analysis: "换一家清静店", tone: "轻松", replies: ["时间照旧，我换两家清静不用排队的发你"],
            messages: [.init(role: .other, text: "RAW_PRIVATE_CHAT")],
            generatedAt: now, fingerprint: "fp504"
        ),
        prefs: nil,
        config: GoutouBridgeConfigSnapshot(baseURL: "https://secret.invalid", model: "m", apiKey: "sk-live-secret-key"),
        activePersonName: "林夏",
        activePersonMemories: ["PRIVATE_MEMORY_LINE"],
        activePersonID: personID,
        eventID: UUID(),
        issuedAt: now,
        expiresAt: now.addingTimeInterval(300),
        sessionRef: personID,
        revision: 4,
        decision: .offer,
        agentSignal: signal,
        agentInsight: dirty
    )

    let encoded = GoutouSmartBridge.encodeTextTransfer(payload, now: now)
    check(encoded != nil, "R01.8 含 agentInsight 的 GTB1 胶囊可正常编码")
    check((encoded?.utf8.count ?? 99999) <= GoutouSmartBridge.maxPasteboardCapsuleBytes, "R01.9 GTB1 胶囊严格 ≤ 8192 字节")
    if let text = encoded, let b64 = Data(base64Encoded: String(text.dropFirst(5))) {
        let jsonStr = String(decoding: b64, as: UTF8.self)
        check(!jsonStr.contains("sk-live-secret-key") && !jsonStr.contains("sk-secret-123456") && !jsonStr.contains("RAW_PRIVATE_CHAT") && !jsonStr.contains("PRIVATE_MEMORY_LINE"), "R01.10 GTB1 胶囊绝不泄露任何密钥/私密原文/记忆")
    }
    let decoded = encoded.flatMap { GoutouSmartBridge.decodeTextTransfer($0, now: now) }
    check(decoded?.agentInsight?.thirdWay?.headline.contains("第三条路") == true, "R01.11 GTB1 往返后完整还原第三条路")
    check(decoded?.agentInsight?.selfReflection?.retractedCount == 2, "R01.12 GTB1 往返后完整还原军师自省")

    // 停联信号必须强制剥离 agentInsight
    payload.agentSignal = GTAgentSignal(kind: .stop, token: "fedcba9876543210", previous: nil, reliable: true, repeated: false, score: nil)
    let stopEncoded = GoutouSmartBridge.encodeTextTransfer(payload, now: now)
    let stopDecoded = stopEncoded.flatMap { GoutouSmartBridge.decodeTextTransfer($0, now: now) }
    check(stopDecoded?.agentInsight == nil, "R01.13 停联信号下必须强制清除 agentInsight")
    check(stopDecoded?.smartReply?.replies.isEmpty == true, "R01.14 停联信号下必须强制清空 replies")
}

// MARK: - R02: GTInsightSynthesizer 第三条路真实约束求解（松软保硬 vs 全硬停手 vs 不可靠/重复阻断）

do {
    let pid = UUID()
    var history: [GoutouAdviceRecord] = []

    // 场景 A：硬条件（周六晚 + 不吃辣） + 软偏好（避开排队店），对方嫌这家店排队太久想换一家 → 松开 place 软约束，给出第三条路单问
    let msgsSoft: [GoutouChatClipboardMessage] = [
        .init(role: .me, text: "周六晚七点去那家川菜馆？"),
        .init(role: .other, text: "那家店排队太久人太多了，换一家吧")
    ]
    let capsuleA = GTInsightSynthesizer.synthesize(
        messages: msgsSoft,
        memories: ["对方不吃辣，喜欢清静环境"],
        adviceHistory: &history,
        activePersonID: pid,
        reliable: true,
        isRepeated: false,
        isStopped: false,
        now: now
    )
    check(capsuleA != nil, "R02.1 有效冲突对话应合成洞察胶囊")
    check(capsuleA?.subtextIntent == .logisticFriction, "R02.2 换店冲突正确识别为 logisticFriction")
    check(capsuleA?.constraints.contains(where: { $0.dimension == "diet" && $0.label == "不吃辣" && $0.isHard }) == true, "R02.3 准确提取饮食硬约束不吃辣")
    check(capsuleA?.constraints.contains(where: { $0.dimension == "place" && !$0.isHard }) == true, "R02.4 准确提取地点软约束")
    check(capsuleA?.thirdWay != nil && capsuleA?.thirdWay?.stopAndHold == false, "R02.5 有软偏好可松时求解器返回可执行的第三条路")
    check(capsuleA?.thirdWay?.keepHardSummary.contains("不吃辣") == true, "R02.6 第三条路明确声明守住硬条件")
    check(!(capsuleA?.thirdWay?.singleQuestion.isEmpty ?? true), "R02.7 第三条路生成单一破局问题")

    // 场景 B：全是硬约束且冲突（time 硬 + diet 硬），无软约束可松 → 诚实返回 stopAndHold = true
    var h2: [GoutouAdviceRecord] = []
    let allHardMsgs: [GoutouChatClipboardMessage] = [
        .init(role: .me, text: "周五晚七点一起吃川菜吧"),
        .init(role: .other, text: "周五加班不行，太赶了")
    ]
    let capsuleB = GTInsightSynthesizer.synthesize(
        messages: allHardMsgs,
        memories: ["周五加班不能出门", "不吃辣"],
        adviceHistory: &h2,
        activePersonID: pid,
        reliable: true,
        isRepeated: false,
        isStopped: false,
        now: now
    )
    check(capsuleB?.thirdWay?.stopAndHold == true, "R02.8 全硬约束撞车时求解器诚实返回 stopAndHold=true 不强推")

    // 场景 C：不可靠 / 重复截屏 / 停联 → 一律返回 nil
    var h3: [GoutouAdviceRecord] = []
    check(GTInsightSynthesizer.synthesize(messages: msgsSoft, memories: ["不吃辣"], adviceHistory: &h3, activePersonID: pid, reliable: false, isRepeated: false, isStopped: false, now: now) == nil, "R02.9 reliable=false 时禁止合成洞察")
    check(GTInsightSynthesizer.synthesize(messages: msgsSoft, memories: ["不吃辣"], adviceHistory: &h3, activePersonID: pid, reliable: true, isRepeated: true, isStopped: false, now: now) == nil, "R02.10 isRepeated=true 时禁止重复合成")
    check(GTInsightSynthesizer.synthesize(messages: msgsSoft, memories: ["不吃辣"], adviceHistory: &h3, activePersonID: pid, reliable: true, isRepeated: false, isStopped: true, now: now) == nil, "R02.11 isStopped=true 时强制返回 nil")
}

// MARK: - R03: 真实 GoutouAdviceAuditEngine 连续降温翻车自省 & 分工失衡分析

do {
    let pid = UUID()
    var adviceHistory: [GoutouAdviceRecord] = [
        GoutouAdviceRecord(personID: pid, goal: "稳住节奏", direction: "coolDown", invalidationCondition: "对方质疑冷淡"),
        GoutouAdviceRecord(personID: pid, goal: "稳住节奏", direction: "coolDown", invalidationCondition: "对方质疑冷淡"),
    ]
    let msgs: [GoutouChatClipboardMessage] = [
        .init(role: .other, text: "最近总觉得你太冷淡了，是不是不太想出来见我")
    ]
    let cap = GTInsightSynthesizer.synthesize(
        messages: msgs,
        memories: [],
        adviceHistory: &adviceHistory,
        activePersonID: pid,
        reliable: true,
        isRepeated: false,
        isStopped: false,
        daysSinceLastObservation: 1,
        hasSharedAnchor: true,
        now: now
    )
    check(cap?.selfReflection != nil, "R03.1 连续 2 次 coolDown 叠加对方冷淡质疑触发军师自省")
    check(cap?.selfReflection?.retractedCount == 2, "R03.2 自省记录准确撤回 2 条旧降温建议")
    check(cap?.selfReflection?.divergenceKind == "adviceRetracted", "R03.3 自省分类为 adviceRetracted")
    check(adviceHistory.allSatisfy { $0.retractedAt != nil }, "R03.4 原 adviceHistory 中两条降温建议已被标记 retractedAt")

    // 无连续降温但对方指出“每次都是我在操心安排”：跨天样本 <3 天不武断归因，≥3 天且我发起聊天多而对方操心多 → 触发 divisionOfWork 自省
    var emptyHistory: [GoutouAdviceRecord] = []
    let divMsgs: [GoutouChatClipboardMessage] = [
        .init(role: .me, text: "在干嘛呀今天"),
        .init(role: .me, text: "好呀听你的"),
        .init(role: .other, text: "每次出门怎么都是我一个人操心找店啊")
    ]
    let divCapTooShort = GTInsightSynthesizer.synthesize(
        messages: divMsgs,
        memories: [],
        adviceHistory: &emptyHistory,
        activePersonID: pid,
        reliable: true,
        isRepeated: false,
        isStopped: false,
        daysSinceLastObservation: 2,
        now: now
    )
    check(divCapTooShort?.selfReflection == nil, "R03.5a 样本跨度 <3 天不武断触发分工自省")
    let divCap = GTInsightSynthesizer.synthesize(
        messages: divMsgs,
        memories: [],
        adviceHistory: &emptyHistory,
        activePersonID: pid,
        reliable: true,
        isRepeated: false,
        isStopped: false,
        daysSinceLastObservation: 3,
        now: now
    )
    check(divCap?.selfReflection?.divergenceKind == "divisionOfWork", "R03.5b 跨天样本 ≥3 天且对方吐槽总是她在操心时触发 divisionOfWork 分工自省")
}

// MARK: - R04: GoutouSharedMemoryGuard 共享梗跨人 / 私密 / 模拟 / 群聊铁律隔离

do {
    let personA = UUID()
    let personB = UUID()
    let pool: [GoutouSharedExperienceCandidate] = [
        GoutouSharedExperienceCandidate(personID: personB, summary: "人B的共享梗", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: false),
        GoutouSharedExperienceCandidate(personID: personA, summary: "仅我私密笔记", participantActors: ["me", "other"], visibility: .userPrivate, isSimulation: false),
        GoutouSharedExperienceCandidate(personID: personA, summary: "模拟演练假记忆", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: true),
        GoutouSharedExperienceCandidate(personID: personA, summary: "单方经历非共享", participantActors: ["me"], visibility: .sharedVisible, isSimulation: false),
        GoutouSharedExperienceCandidate(personID: personA, summary: "西岸美术馆偶遇橘猫", participantActors: ["me", "other"], visibility: .sharedVisible, isSimulation: false),
    ]
    var h: [GoutouAdviceRecord] = []
    let msgs: [GoutouChatClipboardMessage] = [.init(role: .other, text: "好呀周末见")]
    let capA = GTInsightSynthesizer.synthesize(
        messages: msgs, memories: [], sharedExperiences: pool, adviceHistory: &h,
        activePersonID: personA, reliable: true, isRepeated: false, isStopped: false, isGroupChat: false, now: now
    )
    check(capA?.sharedMemoryHook == "西岸美术馆偶遇橘猫", "R04.1 仅放行同人+双方参与+公开可见+非模拟的唯一合法共享梗")

    let capGroup = GTInsightSynthesizer.synthesize(
        messages: msgs, memories: [], sharedExperiences: pool, adviceHistory: &h,
        activePersonID: personA, reliable: true, isRepeated: false, isStopped: false, isGroupChat: true, now: now
    )
    check(capGroup?.sharedMemoryHook == nil, "R04.2 群聊中绝对禁止回调私密/双人共享梗")
}

// MARK: - R05: 键盘原生多步 ReAct 工具规划与离线完整执行

do {
    let pid = UUID()
    let insight = GTAgentInsightCapsule(
        subtextIntent: .logisticFriction,
        subtextOneLiner: "她没否定见面，只是店排队太久",
        constraints: [
            GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
            GTPlanConstraintSummary(dimension: "place", label: "避开排队店", isHard: false)
        ],
        thirdWay: GTThirdWayCard(
            headline: "第三条路 · 松开「避开排队店」",
            keepHardSummary: "守住：不吃辣",
            relaxSoftSummary: "换个清静不用排队的馆子",
            singleQuestion: "时间照旧，我换一家清淡不用排队的店发你选？",
            stopAndHold: false
        ),
        selfReflection: nil,
        sharedMemoryHook: "上次一起看的胶片展",
        generatedAt: now
    )
    let input = GTKeyboardReActInput(
        query: "帮我找第三条路，推荐一家清静去处",
        personID: pid,
        personName: "林夏",
        isSuppressed: false,
        currentScore: 68,
        publicContext: "那家川菜馆排队太久了，换一家吧",
        memories: ["对方不吃辣"],
        insight: insight,
        activeSignal: GTAgentSignal(kind: .changePlace, token: "1122334455667788", previous: nil, reliable: true, repeated: false, score: 68),
        goalStageSummary: "有活跃跟进目标",
        city: "上海",
        enableWebSearch: true,
        now: now
    )
    let planned = GoutouKeyboardReActEngine.planTools(for: input)
    check(planned.contains(.inspectContext) && planned.contains(.recallMemory) && planned.contains(.solveConstraints) && planned.contains(.searchRealWorld) && planned.contains(.auditAndVetReply), "R05.1 完整 5 步 ReAct 工具链按需全部规划命中")

    let offlineOut = GoutouKeyboardReActEngine.runOffline(input: input)
    check(offlineOut.trace.count >= 4, "R05.2 离线执行产出 ≥4 步真实工具思考轨迹")
    check(offlineOut.answer.contains("第三条路"), "R05.3 离线执行直接围绕第三条路作答")
    check(offlineOut.suggestedLines.isEmpty && offlineOut.answer.contains("非 AI 生成"), "R05.4 没配模型时绝不编候选，只给标明来源的本地提示")
    check(offlineOut.sandboxBranches.isEmpty, "R05.5 没配模型时绝不编沙盘后手")
    check(offlineOut.suggestedGoal != nil, "R05.6 第三条路换方案建议可一键转跟进目标")

    // 停联态必须熔断所有工具、原话、沙盘与目标建议
    var stoppedInput = input
    stoppedInput.isSuppressed = true
    check(GoutouKeyboardReActEngine.planTools(for: stoppedInput) == [.inspectContext], "R05.7 停联态只执行 inspectContext，绝不触发联网/记忆/出句")
    let stoppedOut = GoutouKeyboardReActEngine.runOffline(input: stoppedInput)
    check(stoppedOut.suggestedLines.isEmpty && stoppedOut.sandboxBranches.isEmpty && stoppedOut.suggestedGoal == nil, "R05.8 停联态离线 ReAct 零出句零沙盘零建目标")
}

// MARK: - R06: 在线 LLM 返回自动硬约束 + AI 套话发前质检拦截

do {
    let input = GTKeyboardReActInput(
        query: "帮我出两句约饭原话",
        personName: "林夏",
        isSuppressed: false,
        memories: ["对方不吃辣", "周五晚加班不行"],
        insight: GTAgentInsightCapsule(constraints: [
            GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
            GTPlanConstraintSummary(dimension: "time", label: "周五晚不行", isHard: true),
        ]),
        now: now
    )
    let localExec = GoutouKeyboardReActEngine.executeLocalTools(input: input)
    let prompts = GoutouKeyboardReActEngine.buildSynthesisPrompts(input: input, localExecution: localExec)
    check(prompts.user.contains("不吃辣") && prompts.user.contains("周五晚不行"), "R06.1 在线综合 Prompt 显式注入硬约束清单")

    let mockLLM = """
    <think>先想一下</think>
    {
      "answer": "避开周五和辣口，周六晚挑一家清淡粤菜最稳。",
      "suggested_lines": [
        "今晚去吃重庆麻辣火锅吧",
        "周五晚七点一起吃饭呀",
        "我们要保持松弛感，哈哈确实",
        "周六晚去吃家不用排队的清淡粤菜吧，我先看好位置"
      ],
      "sandbox_branches": ["若她答应：简短应下直接订座", "若她犹豫：给台阶下周再看"],
      "suggested_goal": "敲定周六晚清淡餐厅"
    }
    """
    let parsed = GoutouKeyboardReActEngine.parseAndVetOnlineOutput(rawText: mockLLM, input: input, localExecution: localExec)
    check(parsed.filteredUnsafeCount == 3, "R06.2 发前自审自动拦截 3 条违规回复（辣火锅+周五晚+AI套话）")
    check(parsed.suggestedLines == ["周六晚去吃家不用排队的清淡粤菜吧，我先看好位置"], "R06.3 仅放行完全遵守硬约束的 1 条高质量原话")
    check(parsed.sandboxBranches.count == 2, "R06.4 准确解析两步沙盘后手")
    check(parsed.suggestedGoal == "敲定周六晚清淡餐厅", "R06.5 准确解析可转跨天跟进目标")
    check(parsed.trace.last?.tool == .auditAndVetReply && (parsed.trace.last?.summary.contains("拦截 3 条") == true), "R06.6 思考轨迹如实汇报拦截数量")
}

// MARK: - R07: detectHardConstraintConflict 精准正反校验（不误报主动避让句）

do {
    let constraints: [GTPlanConstraintSummary] = [
        GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
        GTPlanConstraintSummary(dimension: "diet", label: "不喝酒", isHard: true),
        GTPlanConstraintSummary(dimension: "time", label: "周五晚不行", isHard: true),
    ]
    check(GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "今晚带你去吃川菜麻辣火锅", constraints: constraints) != nil, "R07.1 命中不吃辣硬冲突")
    check(GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "我专门挑了家不辣的清汤锅", constraints: constraints) == nil, "R07.2 主动避开（不辣/清汤）绝不误报")
    check(GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "下班去清吧微醺一杯吗", constraints: constraints) != nil, "R07.3 命中不喝酒硬冲突")
    check(GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "周五晚七点老地方见吧", constraints: constraints) != nil, "R07.4 命中周五晚不行硬冲突")
    check(GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "避开周五，咱们周六下午喝茶吧", constraints: constraints) == nil, "R07.5 主动避开周五绝不误报")
}

// MARK: - R08: GoutouKeyboardAgentMessage 旧版 JSON 向后兼容

do {
    let legacyJSON = #"{"id":"00000000-0000-0000-0000-000000000504","isUser":false,"text":"旧版回复","suggestedLines":["你好"],"timestamp":0}"#
    let decoded = try? JSONDecoder().decode(GoutouKeyboardAgentMessage.self, from: Data(legacyJSON.utf8))
    check(decoded != nil && decoded?.text == "旧版回复" && decoded?.reasoningTrace == nil && decoded?.sandboxBranches == nil && decoded?.suggestedGoal == nil, "R08.1 旧版 GoutouKeyboardAgentMessage JSON 100% 向后兼容")

    let rich = GoutouKeyboardAgentMessage(
        isUser: false,
        text: "新版结论",
        suggestedLines: ["去吃清汤锅吧"],
        reasoningTrace: ["[查局势] 换店"],
        sandboxBranches: ["若积极：定时间"],
        suggestedGoal: "敲定周六清淡晚饭"
    )
    let roundTripped = (try? JSONEncoder().encode(rich)).flatMap { try? JSONDecoder().decode(GoutouKeyboardAgentMessage.self, from: $0) }
    check(roundTripped?.reasoningTrace == ["[查局势] 换店"] && roundTripped?.suggestedGoal == "敲定周六清淡晚饭", "R08.2 新版带轨迹/沙盘/目标消息编解码完整还原")
}

print("AgentReAct504Check: passed=\(passed), failed=\(failed)")
if failed > 0 {
    exit(1)
}
