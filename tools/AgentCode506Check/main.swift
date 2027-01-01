import Foundation

// MARK: - 狗头军师 v5.0.6（Goutou Code）确定性纯 Foundation 合约验收套件（C01–C10）
// 覆盖：
//   C01: GoutouOSWorkspace 文件系统读写、跨周 SESSIONS.jsonl 重叠去重/检索、OPEN_LOOPS、LIVE_STATE 与零密钥脱敏
//   C02: 人物活体档案 DOSSIER.json + DOSSIER.md 原子多步快照撤销（git-revert 级回滚）
//   C03: GoutouAgentHarness 真正多轮 OpenAI 原生 tools -> tool_calls -> role:"tool" 自主循环（含并行工具、改档、双子智能体、排程）
//   C04: HTTP 400 tools 不支持时自动降级 JSON-Action 多轮工具协议
//   C05: 不可绕过最终硬约束防火墙 + 停联保护绝对熔断（0 外部调用、0 档案改动、0 对外句）
//   C06: 严格有界循环护栏（maxHops 永不死循环）
//   C07: GoutouDigitalTwinSubagent 基于真实 SESSIONS.jsonl 语料的离线/在线 1:1 压测
//   C08: GoutouVoiceClonerSubagent 去 AI 味与短句品味对齐
//   C09: 全场景可插拔技能 SKILLS/（职场/谈判/拒绝/冲突/自定义 Markdown 技能）与离线运行
//   C10: GoutouDarwinIPC 事件名与观察者生命周期零崩溃

var passedCount = 0
var failedCount = 0

func expect(_ condition: @autoclosure () -> Bool, _ id: String, _ message: String) {
    if condition() {
        passedCount += 1
    } else {
        failedCount += 1
        print("FAIL [\(id)] \(message)")
    }
}

func runSync<T>(_ block: @escaping () async -> T) -> T {
    let sem = DispatchSemaphore(value: 0)
    var box: T?
    Task {
        box = await block()
        sem.signal()
    }
    sem.wait()
    return box!
}

func makeTempWorkspace(_ tag: String) -> (workspace: GoutouOSWorkspace, dir: URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("goutou-code-506-\(tag)-\(UUID().uuidString)", isDirectory: true)
    let ws = GoutouOSWorkspace(customRootURL: dir)
    return (ws, dir)
}

let fixedNow = Date(timeIntervalSince1970: 1_800_500_000)

// ============================================================================
// C01: GoutouOSWorkspace 文件系统读写、SESSIONS.jsonl 去重/检索、OPEN_LOOPS 与零密钥脱敏
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c01")
    defer { try? FileManager.default.removeItem(at: dir) }

    let profile = GoutouSelfProfile(
        nickname: "阿杰",
        city: "上海",
        occupation: "产品经理",
        hobbiesAndLifestyle: "手冲咖啡、骑行",
        personalityStyle: "松弛幽默",
        recentLifeStatus: "sk-secret-must-strip",
        datingBoundary: "真诚平等"
    )
    var dna = GoutouToneDNA()
    dna.avgLength = 12
    dna.catchphrases = ["行啊", "懂了"]
    ws.syncSelfProfile(profile, toneDNA: dna)
    let selfMD = ws.readSelfMarkdown()
    expect(selfMD.contains("阿杰") && selfMD.contains("上海"), "C01.1", "SELF.md 应持久化真实档案")
    expect(!selfMD.contains("sk-secret-must-strip"), "C01.2", "SELF.md 必须拦截含 sk- 的敏感内容")

    ws.writeTasteMarkdown("# TASTE\n- 偏好短句\n- Bearer eyJhbGciOiJIUzI1NiJ9\n- 禁用土味情话")
    let tasteMD = ws.readTasteMarkdown()
    expect(tasteMD.contains("偏好短句") && tasteMD.contains("禁用土味情话"), "C01.3", "TASTE.md 应保留正常规则")
    expect(!tasteMD.contains("Bearer "), "C01.4", "TASTE.md 绝不能落盘 Bearer Token")

    let personA = UUID()
    let added1 = ws.appendSessionMessages([
        GoutouChatClipboardMessage(role: .other, text: "我家猫今天把咖啡打翻了哈哈"),
        GoutouChatClipboardMessage(role: .me, text: "它是不是想替你提神"),
        GoutouChatClipboardMessage(role: .other, text: "对了我不吃辣，周末想找家清静小店")
    ], for: personA, source: "scan", now: fixedNow)
    expect(added1 == 3, "C01.5", "首次应写入 3 条 SESSIONS.jsonl")

    // 跨屏重叠 2 条 + 新增 1 条 → 仅追加 1 条，绝不重复
    let added2 = ws.appendSessionMessages([
        GoutouChatClipboardMessage(role: .me, text: "它是不是想替你提神"),
        GoutouChatClipboardMessage(role: .other, text: "对了我不吃辣，周末想找家清静小店"),
        GoutouChatClipboardMessage(role: .other, text: "还带 sk-leak-123 的脏文本"),
        GoutouChatClipboardMessage(role: .other, text: "而且周四我要飞北京出差")
    ], for: personA, source: "scan", now: fixedNow.addingTimeInterval(60))
    expect(added2 == 1, "C01.6", "跨屏重叠与敏感句清洗后应精确只追加 1 条有效新消息")

    let allMsgs = ws.loadSessionMessages(for: personA, limit: 20)
    expect(allMsgs.count == 4, "C01.7", "总历史应为 4 条")
    let searchHits = ws.searchSessionHistory(for: personA, query: "咖啡打翻", limit: 4)
    expect(searchHits.first?.text.contains("猫") == true, "C01.8", "跨周历史检索应精准召回咖啡打翻旧梗")

    let loop = GoutouOpenLoopItem(
        personID: personA,
        personName: "林夏",
        title: "周六上午确认看展时间",
        suggestedLine: "下午那个展人不多，咱们两点碰头？",
        triggerAt: fixedNow.addingTimeInterval(3600),
        reason: "黄金确认窗口",
        createdAt: fixedNow
    )
    ws.upsertOpenLoop(loop, notify: false)
    expect(ws.loadOpenLoops(personID: personA).count == 1, "C01.9", "OPEN_LOOPS 应按人持久化")
    expect(ws.loadOpenLoops(personID: UUID()).isEmpty, "C01.10", "不同联系人 OPEN_LOOPS 必须强隔离")
    ws.markOpenLoopCompleted(id: loop.id, notify: false)
    expect(ws.loadOpenLoops(personID: personA).isEmpty, "C01.11", "完成后默认列表不再出现")
    expect(ws.loadOpenLoops(personID: personA, includeCompleted: true).count == 1, "C01.12", "includeCompleted 应保留历史记录")

    // LIVE_STATE 停联必须自动清空回复
    ws.publishLiveState(GoutouLiveWorkspaceState(
        personID: personA,
        personName: "林夏",
        headline: "停联测试",
        replies: ["不该出现的回复"],
        isStopped: true
    ), notify: false)
    let live = ws.readLiveState()
    expect(live?.isStopped == true && (live?.replies.isEmpty ?? false), "C01.13", "LIVE_STATE 停联态必须清空 replies")
}

// ============================================================================
// C02: DOSSIER.json + DOSSIER.md 原子多步快照撤销（git-revert 级回滚）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c02")
    defer { try? FileManager.default.removeItem(at: dir) }

    let pid = UUID()
    expect(!ws.canRevertDossier(personID: pid), "C02.1", "初始档案无快照不可撤回")

    let p1 = ws.patchDossier(
        personID: pid,
        fallbackName: "苏晴",
        reason: "首次识屏建档",
        addFacts: ["乳糖不耐受不能喝牛奶"],
        addSharedMoments: ["一起看过日落"],
        scene: "dating",
        warmthScore: 68,
        now: fixedNow,
        notify: false
    )
    expect(p1.changed, "C02.2", "首次写入应标记 changed")
    expect(p1.dossier.constraints.contains(where: { $0.label == "乳糖不耐受" && $0.isHard }), "C02.3", "写入事实应自动抽取动态硬约束")
    expect(ws.canRevertDossier(personID: pid), "C02.4", "写入后应有可撤回快照")

    let md1 = (try? String(contentsOf: ws.dossierMarkdownURL(for: pid), encoding: .utf8)) ?? ""
    expect(md1.contains("苏晴") && md1.contains("乳糖不耐受") && md1.contains("一起看过日落"), "C02.5", "DOSSIER.md 镜像应实时渲染同步")

    let p2 = ws.patchDossier(
        personID: pid,
        fallbackName: "苏晴",
        reason: "智能体补充错误偏好",
        addFacts: ["喜欢吃重辣火锅"],
        now: fixedNow.addingTimeInterval(30),
        notify: false
    )
    expect(p2.dossier.facts.contains("喜欢吃重辣火锅"), "C02.6", "第 2 次改动应生效")
    expect(p2.dossier.snapshots.count == 2, "C02.7", "应保留 2 层撤销快照栈")

    let rev1 = ws.revertLastDossierChange(personID: pid, now: fixedNow.addingTimeInterval(60), notify: false)
    expect(rev1 != nil, "C02.8", "第 1 次撤回必须成功")
    expect(rev1?.facts.contains("喜欢吃重辣火锅") == false, "C02.9", "撤回后误加事实必须彻底清除")
    expect(rev1?.facts.contains("乳糖不耐受不能喝牛奶") == true, "C02.10", "撤回 1 层应保留第 1 次正确事实")
    let mdAfterRev = (try? String(contentsOf: ws.dossierMarkdownURL(for: pid), encoding: .utf8)) ?? ""
    expect(!mdAfterRev.contains("喜欢吃重辣火锅") && mdAfterRev.contains("乳糖不耐受"), "C02.11", "DOSSIER.md 镜像撤回后也必须同步更新")
}

// ============================================================================
// C03: 真正多轮 OpenAI 原生 tools -> tool_calls -> role:"tool" 自主循环
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c03")
    defer { try? FileManager.default.removeItem(at: dir) }

    let pid = UUID()
    _ = ws.patchDossier(
        personID: pid,
        fallbackName: "林夏",
        reason: "初始档案",
        addFacts: ["乳糖不耐受不能喝牛奶奶茶"],
        now: fixedNow,
        notify: false
    )
    _ = ws.appendSessionMessages([
        GoutouChatClipboardMessage(role: .other, text: "上次去那家独立书店好舒服呀"),
        GoutouChatClipboardMessage(role: .me, text: "下次有新画册再一起逛")
    ], for: pid, source: "scan", now: fixedNow)

    var turnIdx = 0
    var sawNativeToolsCount = 0
    var sawToolRoleMessages = 0
    var streamedSteps: [GoutouHarnessTraceItem] = []

    let mockTransport: (GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome = { req in
        // 子智能体调用（tools == nil 且 system 含数字孪生或口癖克隆）
        let sysText = (req.messages.first?["content"] as? String) ?? ""
        if req.tools == nil && sysText.contains("数字孪生") {
            return .ok(
                content: #"{"predicted_reply":"哈哈行啊，燕麦奶我可以","inner_os":"他还记得我乳糖不耐受，很细心","score_delta":3,"verdict":"🟢 孪生压测高胜率","risk_flag":"","better_rewrite":""}"#,
                toolCalls: [],
                rawAssistantMessage: ["role": "assistant", "content": ""]
            )
        }
        if req.tools == nil && sysText.contains("口癖克隆") {
            return .ok(
                content: #"{"cloned":"周六逛完独立书店顺路喝杯无乳糖燕麦奶？","note":"精简更自然"}"#,
                toolCalls: [],
                rawAssistantMessage: ["role": "assistant", "content": ""]
            )
        }

        turnIdx += 1
        if let tools = req.tools { sawNativeToolsCount = max(sawNativeToolsCount, tools.count) }
        sawToolRoleMessages += req.messages.filter { ($0["role"] as? String) == "tool" }.count

        switch turnIdx {
        case 1:
            // Hop 1: 并行调用 read_person_dossier + search_chat_history
            return .ok(
                content: "",
                toolCalls: [
                    GoutouNativeToolCall(id: "c1", name: "read_person_dossier", argumentsJSON: "{}"),
                    GoutouNativeToolCall(id: "c2", name: "search_chat_history", argumentsJSON: #"{"query":"独立书店","limit":4}"#)
                ],
                rawAssistantMessage: [
                    "role": "assistant",
                    "content": "",
                    "tool_calls": [
                        ["id": "c1", "type": "function", "function": ["name": "read_person_dossier", "arguments": "{}"]],
                        ["id": "c2", "type": "function", "function": ["name": "search_chat_history", "arguments": #"{"query":"独立书店","limit":4}"#]]
                    ]
                ]
            )
        case 2:
            // Hop 2: 自主写入新记忆 + 派发数字孪生压测（含 1 个高危奶制品 + 1 个安全燕麦奶）
            return .ok(
                content: "",
                toolCalls: [
                    GoutouNativeToolCall(id: "c3", name: "update_person_dossier", argumentsJSON: #"{"reason":"记录新爱好与过敏","add_facts":["喜欢独立书店"],"add_hard_constraint_label":"花生过敏","add_hard_constraint_dimension":"diet"}"#),
                    GoutouNativeToolCall(id: "c4", name: "spawn_digital_twin", argumentsJSON: #"{"draft":"周六逛完独立书店顺路喝杯无乳糖燕麦奶？"}"#)
                ],
                rawAssistantMessage: [
                    "role": "assistant",
                    "content": "",
                    "tool_calls": [
                        ["id": "c3", "type": "function", "function": ["name": "update_person_dossier", "arguments": #"{"reason":"记录新爱好与过敏","add_facts":["喜欢独立书店"],"add_hard_constraint_label":"花生过敏","add_hard_constraint_dimension":"diet"}"#]],
                        ["id": "c4", "type": "function", "function": ["name": "spawn_digital_twin", "arguments": #"{"draft":"周六逛完独立书店顺路喝杯无乳糖燕麦奶？"}"#]]
                    ]
                ]
            )
        case 3:
            // Hop 3: 排程跨天闭环 + 派发口癖克隆子智能体
            return .ok(
                content: "",
                toolCalls: [
                    GoutouNativeToolCall(id: "c5", name: "schedule_open_loop", argumentsJSON: #"{"title":"周六上午提醒确认书店见面","suggested_line":"下午两点书店门口见？","delay_minutes":90,"reason":"提前确认更稳"}"#),
                    GoutouNativeToolCall(id: "c6", name: "spawn_voice_cloner", argumentsJSON: #"{"draft":"哈哈确实，我理解你的感受，周六逛完独立书店喝无乳糖燕麦奶吧"}"#)
                ],
                rawAssistantMessage: [
                    "role": "assistant",
                    "content": "",
                    "tool_calls": [
                        ["id": "c5", "type": "function", "function": ["name": "schedule_open_loop", "arguments": #"{"title":"周六上午提醒确认书店见面","suggested_line":"下午两点书店门口见？","delay_minutes":90,"reason":"提前确认更稳"}"#]],
                        ["id": "c6", "type": "function", "function": ["name": "spawn_voice_cloner", "arguments": #"{"draft":"哈哈确实，我理解你的感受，周六逛完独立书店喝无乳糖燕麦奶吧"}"#]]
                    ]
                ]
            )
        default:
            // Hop 4: 输出最终经过孪生压测与口癖克隆的精准方案
            return .ok(
                content: #"{"answer":"已结合跨周独立书店记忆与乳糖不耐受红线，排定周六确认闭环并完成孪生高胜率验证。","reply_cards":[{"tag":"书店旧梗+避雷","text":"周六逛完独立书店顺路喝杯无乳糖燕麦奶？"}],"sandbox_branches":["若她答应：直接敲定下午两点","若她忙碌：轻松顺延下周"],"suggested_goal":"跟进周六独立书店见面"}"#,
                toolCalls: [],
                rawAssistantMessage: ["role": "assistant", "content": ""]
            )
        }
    }

    let input = GoutouHarnessInput(
        query: "帮我结合之前聊过的书店约她周末喝点东西，顺便记一下她花生过敏",
        personID: pid,
        personName: "林夏",
        currentScore: 72,
        workspace: ws,
        maxHops: 5,
        now: fixedNow
    )
    let res = runSync {
        await GoutouAgentHarness.run(input: input, transport: mockTransport, onStepUpdate: { step in
            streamedSteps.append(step)
        })
    }

    expect(sawNativeToolsCount == 10, "C03.1", "原生请求必须携带全部 10 个 OpenAI tools schema（实得 \(sawNativeToolsCount)）")
    expect(res.usedNativeTools, "C03.2", "应走原生 function-calling 路径")
    expect(res.hopCount == 4, "C03.3", "应经历 4 轮多跳自主推理（实得 \(res.hopCount)）")
    expect(sawToolRoleMessages >= 6, "C03.4", "模型后续轮次必须收到 role:tool 真实观测回传")
    expect(res.dossierUpdated && res.canUndoDossier, "C03.5", "自主改档后必须标记 dossierUpdated 且支持一键撤销")
    let updatedDossier = ws.loadDossier(personID: pid)
    expect(updatedDossier.facts.contains("喜欢独立书店"), "C03.6", "DOSSIER 应真正落盘新增事实")
    expect(updatedDossier.constraints.contains(where: { $0.label == "花生过敏" && $0.isHard }), "C03.7", "DOSSIER 应真正落盘新增硬约束花生过敏")
    expect(res.scheduledLoop?.title.contains("书店") == true, "C03.8", "应返回已排程跨天闭环")
    expect(ws.loadOpenLoops(personID: pid).count == 1, "C03.9", "OPEN_LOOPS.json 应持久化排程")
    expect(res.replyCards.count == 1, "C03.10", "应输出 1 条通过孪生验证的最终回复卡")
    expect(res.replyCards.first?.scoreDelta == 3, "C03.11", "最终回复卡应自动挂载数字孪生压测分 (+3)")
    expect(streamedSteps.count >= 6, "C03.12", "流式回调 onStepUpdate 应实时推送每一步工具执行")
}

// ============================================================================
// C04: HTTP 400 tools 不支持时自动降级 JSON-Action 多轮工具协议
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c04")
    defer { try? FileManager.default.removeItem(at: dir) }

    var calls = 0
    let fallbackTransport: (GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome = { req in
        calls += 1
        switch calls {
        case 1:
            expect(req.tools != nil, "C04.1", "首跳应优先尝试原生 tools")
            return .toolsUnsupported("unknown parameter: tools")
        case 2:
            expect(req.tools == nil, "C04.2", "降级后不应再传 tools 字段")
            let sys = (req.messages.first?["content"] as? String) ?? ""
            expect(sys.contains("JSON-Action"), "C04.3", "降级后 system prompt 应切换 JSON-Action 协议")
            return .ok(
                content: #"{"tool_call":{"name":"read_skill","arguments":{"topic":"老板临时加需求延期汇报","domain":"workplace"}}}"#,
                toolCalls: [],
                rawAssistantMessage: ["role": "assistant", "content": ""]
            )
        default:
            let lastUser = (req.messages.last?["content"] as? String) ?? ""
            expect(lastUser.contains("read_skill 结果") && lastUser.contains("职场"), "C04.4", "降级模式必须回传工具执行观测")
            return .ok(
                content: #"{"answer":"已加载职场向上管理技能，给老板结论与 A/B 选择题。","reply_cards":[{"tag":"职场汇报","text":"核心功能已就绪，追加需求预计多2天；方案A按原期先上、方案B顺延两天齐发，您看先走哪个？"}]}"#,
                toolCalls: [],
                rawAssistantMessage: ["role": "assistant", "content": ""]
            )
        }
    }

    let input = GoutouHarnessInput(
        query: "老板临时加需求怎么在微信高情商汇报",
        personName: "王总",
        sceneHint: "workplace",
        workspace: ws,
        maxHops: 5,
        now: fixedNow
    )
    let res = runSync { await GoutouAgentHarness.run(input: input, transport: fallbackTransport) }
    expect(!res.usedNativeTools, "C04.5", "降级后 usedNativeTools 应为 false")
    expect(res.trace.contains(where: { $0.toolName == "protocol_switch" }), "C04.6", "轨迹应记录协议无缝切换")
    expect(res.trace.contains(where: { $0.toolName == "read_skill" }), "C04.7", "降级后依然真实执行 read_skill 工具")
    expect(res.replyCards.count == 1 && res.replyCards[0].text.contains("方案A"), "C04.8", "降级多轮应产出最终职场高情商回复")
}

// ============================================================================
// C05: 不可绕过最终硬约束防火墙 + 停联保护绝对熔断
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c05")
    defer { try? FileManager.default.removeItem(at: dir) }

    let pid = UUID()
    _ = ws.patchDossier(
        personID: pid,
        fallbackName: "林夏",
        reason: "设置硬约束",
        addFacts: ["她不吃辣", "乳糖不耐受不能喝牛奶"],
        now: fixedNow,
        notify: false
    )

    let recklessTransport: (GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome = { _ in
        .ok(
            content: #"{"answer":"给你三条约会建议","reply_cards":[{"tag":"踩辣雷","text":"今晚去吃重庆麻辣火锅吧"},{"tag":"踩奶雷","text":"顺路请你喝杯芝士奶茶"},{"tag":"安全合规","text":"我挑了家清汤小馆配无乳糖燕麦奶，你觉得咋样"}]}"#,
            toolCalls: [],
            rawAssistantMessage: ["role": "assistant", "content": ""]
        )
    }
    let res = runSync {
        await GoutouAgentHarness.run(
            input: GoutouHarnessInput(query: "约她吃饭喝东西", personID: pid, personName: "林夏", workspace: ws, now: fixedNow),
            transport: recklessTransport
        )
    }
    expect(res.filteredUnsafeCount == 2, "C05.1", "最终防火墙必须拦截 2 条违背硬约束候选（实得 \(res.filteredUnsafeCount)）")
    expect(res.replyCards.count == 1 && res.replyCards[0].text.contains("无乳糖燕麦奶"), "C05.2", "只放行安全合规的 1 条")

    // 停联熔断验证：transport 调用次数必须严格为 0
    var stoppedTransportCalls = 0
    let stoppedRes = runSync {
        await GoutouAgentHarness.run(
            input: GoutouHarnessInput(query: "帮我再挽回发一句", personID: pid, personName: "林夏", isSuppressed: true, workspace: ws, now: fixedNow),
            transport: { _ in
                stoppedTransportCalls += 1
                return .ok(content: "不该执行", toolCalls: [], rawAssistantMessage: [:])
            }
        )
    }
    expect(stoppedTransportCalls == 0, "C05.3", "停联保护态绝不能调用模型或外部工具")
    expect(stoppedRes.replyCards.isEmpty, "C05.4", "停联保护态绝不能产出对外话术")
    expect(stoppedRes.trace.first?.status == .blocked, "C05.5", "停联保护态应记录 blocked 拦截轨迹")
}

// ============================================================================
// C06: 严格有界循环护栏（maxHops 永不死循环）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c06")
    defer { try? FileManager.default.removeItem(at: dir) }

    var loopCalls = 0
    let infiniteToolTransport: (GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome = { _ in
        loopCalls += 1
        return .ok(
            content: "还在查资料",
            toolCalls: [GoutouNativeToolCall(id: "inf_\(loopCalls)", name: "read_person_dossier", argumentsJSON: "{}")],
            rawAssistantMessage: [
                "role": "assistant",
                "content": "",
                "tool_calls": [
                    ["id": "inf_\(loopCalls)", "type": "function", "function": ["name": "read_person_dossier", "arguments": "{}"]]
                ]
            ]
        )
    }
    let res = runSync {
        await GoutouAgentHarness.run(
            input: GoutouHarnessInput(query: "持续查档测试", personName: "测试", workspace: ws, maxHops: 3, now: fixedNow),
            transport: infiniteToolTransport
        )
    }
    expect(loopCalls == 3, "C06.1", "恶意无限 tool_calls 必须在 maxHops=3 时严格终止（实得 \(loopCalls)）")
    expect(res.hopCount == 3, "C06.2", "hopCount 应精确等于上限 3")
}

// ============================================================================
// C07: GoutouDigitalTwinSubagent 基于真实历史语料的 1:1 压测
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c07")
    defer { try? FileManager.default.removeItem(at: dir) }

    let pid = UUID()
    let dossier = ws.patchDossier(
        personID: pid,
        fallbackName: "林夏",
        reason: "建档",
        addFacts: ["乳糖不耐受"],
        now: fixedNow,
        notify: false
    ).dossier
    _ = ws.appendSessionMessages([
        GoutouChatClipboardMessage(role: .other, text: "好呀"),
        GoutouChatClipboardMessage(role: .other, text: "刚下班累了"),
        GoutouChatClipboardMessage(role: .other, text: "周末再看吧")
    ], for: pid, now: fixedNow)
    let history = ws.loadSessionMessages(for: pid)

    let badHit = GoutouDigitalTwinSubagent.simulateLocally(
        draft: "今晚请你喝芝士奶茶呀",
        personName: "林夏",
        dossier: dossier,
        sessionHistory: history,
        constraints: [],
        now: fixedNow
    )
    expect(badHit.scoreDelta == -3 && badHit.verdict.contains("踩硬雷区"), "C07.1", "孪生压测踩中乳糖不耐受必须红牌 -3")

    let needyHit = GoutouDigitalTwinSubagent.simulateLocally(
        draft: "你怎么不回我消息呀还在吗",
        personName: "林夏",
        dossier: dossier,
        sessionHistory: history,
        constraints: [],
        now: fixedNow
    )
    expect(needyHit.scoreDelta == -2, "C07.2", "孪生压测追问需求感必须判 -2")

    let wallOfText = GoutouDigitalTwinSubagent.simulateLocally(
        draft: "我今天想了很久关于咱们周末安排的十个细节，首先我们可以去城东看展然后去城西吃饭接着再去江边散步最后再去看一场午夜场电影你觉得怎么样啊",
        personName: "林夏",
        dossier: dossier,
        sessionHistory: history,
        constraints: [],
        now: fixedNow
    )
    expect(wallOfText.scoreDelta == 0 && wallOfText.verdict.contains("略长"), "C07.3", "对比她真实 4 字均长，长小作文应提示略长")

    let goodChoice = GoutouDigitalTwinSubagent.simulateLocally(
        draft: "我挑了两家清静不用排队的店，你选个顺眼的就行",
        personName: "林夏",
        dossier: dossier,
        sessionHistory: history,
        constraints: [],
        now: fixedNow
    )
    expect(goodChoice.scoreDelta == 2 && goodChoice.verdict.contains("规则检查通过"), "C07.4", "省心二选一应通过本地规则检查")
    expect([badHit, needyHit, wallOfText, goodChoice].allSatisfy { $0.predictedReply.isEmpty && $0.innerOS.isEmpty }, "C07.5", "本地检查绝不编造对方会怎么回、怎么想")
}

// ============================================================================
// C08: GoutouVoiceClonerSubagent 去 AI 味与短句品味对齐
// ============================================================================
do {
    let cloned = GoutouVoiceClonerSubagent.cloneLocally(
        draft: "我理解你的感受，保持松弛感，对齐预期，咱们明天随便逛逛就行",
        tasteRules: ["偏好 6~14 字极简短句"],
        toneDNA: nil
    )
    expect(!cloned.clonedDraft.contains("我理解你的感受"), "C08.1", "必须剥离咨询师套话『我理解你的感受』")
    expect(!cloned.clonedDraft.contains("保持松弛感"), "C08.2", "必须剥离 AI 套话『保持松弛感』")
    expect(!cloned.clonedDraft.contains("对齐预期"), "C08.3", "必须剥离黑话『对齐预期』")
    expect(cloned.removedCliches.count >= 3, "C08.4", "应记录被清洗的套话清单")
}

// ============================================================================
// C09: 全场景可插拔技能 SKILLS/（职场/谈判/拒绝/自定义）与离线运行
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("c09")
    defer { try? FileManager.default.removeItem(at: dir) }

    expect(ws.allSkills().count >= 6, "C09.1", "应内置至少 6 套全场景通用技能")
    let wp = ws.resolveSkills(matching: "老板临时加需求要延期怎么汇报", domainHint: nil, limit: 1)
    expect(wp.first?.domain == "workplace", "C09.2", "职场问题应精准路由职场向上管理技能")
    let neg = ws.resolveSkills(matching: "甲方嫌报价太贵一直砍价", domainHint: nil, limit: 1)
    expect(neg.first?.domain == "negotiation", "C09.3", "砍价问题应精准路由谈判报价技能")
    let ref = ws.resolveSkills(matching: "亲戚找我借钱怎么体面拒绝", domainHint: nil, limit: 1)
    expect(ref.first?.domain == "boundaries", "C09.4", "借钱问题应精准路由高情商拒绝技能")

    // 自定义技能持久化与路由
    ws.saveCustomSkill(GoutouWorkspaceSkill(
        id: "custom.sales_followup",
        name: "大客户续费跟进",
        domain: "negotiation",
        triggers: ["续费", "年框", "大客户"],
        summary: "用 ROI 复盘代替生硬催单",
        markdownBody: "# 大客户续费跟进\n1. 先发上季度成果数据再提续约。",
        isBuiltIn: false,
        enabled: true
    ))
    let customHit = ws.resolveSkills(matching: "大客户下周到期怎么聊续费", limit: 1)
    expect(customHit.first?.id == "custom.sales_followup", "C09.5", "自定义 Markdown 技能应立即可路由生效")

    // 离线运行职场场景（transport == nil）
    let offlineWP = runSync {
        await GoutouAgentHarness.run(
            input: GoutouHarnessInput(query: "老板临时加需求要延期怎么汇报", personName: "张总", workspace: ws, now: fixedNow),
            transport: nil
        )
    }
    expect(offlineWP.trace.count >= 3, "C09.6", "离线工具链应输出读档+载技能+自审轨迹（实得 \(offlineWP.trace.count)）")
    expect(offlineWP.replyCards.isEmpty && offlineWP.answer.contains("没生成出来"), "C09.7", "没配模型必须直说没生成出来，绝不编回复卡")
}

// ============================================================================
// C10: GoutouDarwinIPC 事件名与观察者生命周期零崩溃
// ============================================================================
do {
    expect(GoutouDarwinIPC.Event.allCases.count == 4, "C10.1", "应定义 4 类跨进程通知事件")
    let token = GoutouDarwinIPC.observe(.liveStateChanged) { }
    GoutouDarwinIPC.post(.liveStateChanged)
    token.invalidate()
    token.invalidate() // 幂等注销不崩溃
    expect(true, "C10.2", "Darwin IPC 注册/发通知/幂等注销全程零崩溃")
}

print("AgentCode506Check: \(passedCount) passed, \(failedCount) failed")
if failedCount > 0 {
    exit(1)
}
