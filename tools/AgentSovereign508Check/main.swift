import Foundation

// MARK: - 狗头军师 v5.0.8（Goutou Sovereign Agent OS）确定性纯 Foundation 合约验收套件（S01–S10）
// 覆盖：
//   S01: GoutouPrivacyVault 双射 PII 脱敏与无痕还原（手机号/18位身份证/银行卡/邮箱/API密钥/自定义词 + 保留普通数字年份价格）
//   S02: GoutouSuperTerminalParser 全 App 穿透 `/超级终端` 解析（9 类指令 + 中文别名 + 全角斜杠）
//   S03: GoutouTrueDreamEngine 微指纹基线 + 反常读心雷达（确认问句「周六七点见？→好」严禁误报，非问句「嗯。」精准预警）
//   S04: GoutouTrueDreamEngine 共享伏笔库严格认知隔离（仅 shared_visible 入库，私密内容绝不混入）
//   S05: GoutouTrueDreamEngine 改写差分真自学习（单次改写不升级，≥2 次独立一致改写才提议长期偏好）
//   S06: GoutouTrueDreamEngine 三视角盲区审讯（军师过度降温自省 + 双方主动定义错位 + 持久化 BLIND_SPOTS.md）
//   S07: GoutouSemanticTabEngine Cursor-Tab 本地+在线语义外科 Diff 与共享旧梗幽灵补全（含 PII 脱敏与硬约束拦截）
//   S08: GoutouSpokenIntentEngine 大白话口语意图识别与高情商原话直转（离线 + 在线 PII 脱敏与硬约束守护）
//   S09: GoutouDynamicDAGPlanner 动态活体目标 DAG（实体参数化 + 在线 LLM 动态生成 + 遇阻 Plan B 动态插枝重规划）
//   S10: GoutouDynamicSwarmEngine 2 轮动态多智能体蜂群（多模式路由 + PII 脱敏还原 + 交叉质询 + 硬约束防火墙 + 停联熔断）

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
        .appendingPathComponent("goutou-sovereign-508-\(tag)-\(UUID().uuidString)", isDirectory: true)
    let ws = GoutouOSWorkspace(customRootURL: dir)
    return (ws, dir)
}

let fixedNow = Date(timeIntervalSince1970: 1_800_700_000)

// ============================================================================
// S01: 本地双射 PII 脱敏与无痕还原（保留正常年份/金额/时间）
// ============================================================================
do {
    let raw = "2026年12月31日预算600元，我电话13812345678（重复13812345678），身份证11010519900101123X，卡号6222 0210 0111 2222 333，邮箱alice@demo.cn，密钥sk-live-secret99887766，项目星辰计划找陈总监"
    let (masked, session) = GoutouPrivacyVault.mask(raw, customTerms: ["星辰计划", "陈总监"])

    expect(!masked.contains("13812345678"), "S01.1", "手机号必须完全遮蔽")
    expect(!masked.contains("11010519900101123X"), "S01.2", "18位身份证号必须完全遮蔽")
    expect(!masked.contains("6222 0210 0111 2222 333"), "S01.3", "银行卡号必须完全遮蔽")
    expect(!masked.contains("alice@demo.cn"), "S01.4", "邮箱必须完全遮蔽")
    expect(!masked.contains("sk-live-secret99887766"), "S01.5", "API 密钥必须完全遮蔽")
    expect(!masked.contains("星辰计划") && !masked.contains("陈总监"), "S01.6", "自定义敏感词必须完全遮蔽")
    expect(masked.contains("2026年12月31日") && masked.contains("600元"), "S01.7", "普通年份日期与金额绝不能误伤")
    expect(masked.components(separatedBy: "⟪PHONE_1⟫").count == 3, "S01.8", "同一手机号多次出现应复用同一占位符保持共指")
    expect(session.redactedCount == 7, "S01.9", "应精确统计 7 项去重敏感实体，实得 \(session.redactedCount)")

    let restored = GoutouPrivacyVault.unmask(masked, session: session)
    expect(restored == raw, "S01.10", "本地无痕还原必须与原始明文 100% 字节一致")
}

// ============================================================================
// S02: 全 App 穿透 `/超级终端` 解析器
// ============================================================================
do {
    let c1 = GoutouSuperTerminalParser.parse("/code 算一下贷款100万月供")
    expect(c1?.kind == .code && c1?.argument == "算一下贷款100万月供", "S02.1", "应解析 /code 指令")

    let c2 = GoutouSuperTerminalParser.parse("／造工具：房贷对比图")
    expect(c2?.kind == .forge && c2?.argument == "房贷对比图", "S02.2", "应支持全角斜杠与中文别名／造工具")

    let c3 = GoutouSuperTerminalParser.parse("/research 对比两款相机")
    expect(c3?.kind == .research && c3?.argument == "对比两款相机", "S02.3", "应解析 /research")

    let c4 = GoutouSuperTerminalParser.parse("/audit 帮我审这份合同条款")
    expect(c4?.kind == .audit, "S02.4", "应解析 /audit")

    let c5 = GoutouSuperTerminalParser.parse("/plan 周六静安看展预算600")
    expect(c5?.kind == .plan, "S02.5", "应解析 /plan")

    let c6 = GoutouSuperTerminalParser.parse("/swarm 复杂谈判局面")
    let c7 = GoutouSuperTerminalParser.parse("/dag 两周内约出看展")
    let c8 = GoutouSuperTerminalParser.parse("/dream")
    let c9 = GoutouSuperTerminalParser.parse("/嘴替 哎呀不想排队")
    expect(c6?.kind == .swarm && c7?.kind == .dag && c8?.kind == .dream && c9?.kind == .voice, "S02.6", "其余 4 类超级指令及中文别名均应精确命中")
    expect(GoutouSuperTerminalParser.parse("普通聊天不是指令") == nil, "S02.7", "非斜杠文本不可误触发超级终端")
}

// ============================================================================
// S03 & S04 & S05 & S06: True Deep Dreaming 全栈合约（防误报 + 隐私隔离 + 改写差分 + 盲区）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("dream")
    defer { try? FileManager.default.removeItem(at: dir) }
    let pid = UUID()
    ws.patchDossier(personID: pid, fallbackName: "林夏", reason: "seed", addFacts: ["刚搬到静安区", "之前住在浦东张江", "喜欢胶片展", "喜欢胶片展"], notify: false)

    let warmBase: [GoutouChatClipboardMessage] = [
        .init(role: .other, text: "哈哈哈今天去静安看了一个胶片展超有意思呀~"),
        .init(role: .me, text: "我也想去看看"),
        .init(role: .other, text: "最近老加班真的好想吃热乎乎的寿喜烧呀"),
        .init(role: .other, text: "上次你烤糊的吐司像黑曜石一样笑死我了"),
        .init(role: .other, text: "我订了上周的餐厅，还买了这周的展票，改到了周三晚上"),
        .init(role: .other, text: "我选了静安那家安静的小馆子哦"),
        .init(role: .me, text: "私密：我其实很紧张千万别漏嘴她想吃甜品"),
    ]

    // S03.1: 确认问句后的「好」绝不能误报冷淡反常！
    let reportOK = GoutouTrueDreamEngine.runDeepDream(
        personID: pid,
        personName: "林夏",
        messages: warmBase + [.init(role: .me, text: "周六晚上七点见？"), .init(role: .other, text: "好")],
        pastSteers: ["cooler", "cooler"],
        extraEditPairs: [
            GoutouEditDiffPair(aiSuggested: "我去接你吧！准时到！", userSent: "要不要我去接你"),
            GoutouEditDiffPair(aiSuggested: "我来订位置吧！马上弄！", userSent: "方不方便我来订位")
        ],
        workspace: ws,
        now: fixedNow
    )
    expect(reportOK.fingerprint.sampleCount >= 5, "S03.1", "应累计真实对方消息样本")
    expect(reportOK.anomaly == nil, "S03.2", "「周六晚上七点见？→ 好」严禁误报为微指纹反常")
    expect(reportOK.compaction.compacted && reportOK.compaction.resolvedContradictions.count == 1, "S03.3", "深度做梦应同时完成记忆去重与居住地矛盾消解")

    // S03.4: 平时热情话多，突然非确认场景回「嗯。」必须触发反常预警！
    let coldAnomaly = GoutouTrueDreamEngine.detectAnomaly(
        latestOther: "嗯。",
        baseline: reportOK.fingerprint,
        previousMe: "今天忙完感觉怎么样"
    )
    expect(coldAnomaly != nil && coldAnomaly?.severity == "high", "S03.4", "偏离常态基线的带句号骤降「嗯。」应触发微指纹反常预警")

    // S04: 共享伏笔库严格隔离私密备注
    expect(reportOK.callbacks.count >= 2, "S04.1", "应抽取寿喜烧/黑曜石等共享伏笔")
    expect(reportOK.callbacks.allSatisfy { $0.visibility == "shared_visible" }, "S04.2", "全部伏笔必须显式标记 shared_visible")
    expect(!reportOK.callbacks.contains { $0.quote.contains("私密") }, "S04.3", "私密内容绝不可进入共享伏笔库")
    expect(GoutouTrueDreamEngine.loadCallbacks(for: pid, workspace: ws).count == reportOK.callbacks.count, "S04.4", "共享伏笔库应持久化并可被键盘读取")

    // S05: 改写差分自学习门槛（1次不晋升，≥2次才晋升）
    let singleDiff = GoutouTrueDreamEngine.extractEditDiffRules(from: [
        GoutouEditDiffPair(aiSuggested: "我去接你吧！", userSent: "要不要我去接你")
    ])
    expect(singleDiff.isEmpty, "S05.1", "单次改写绝不可直接升级为长期规则")
    expect(reportOK.editDiffRules.count >= 2, "S05.2", "≥2 次独立一致改写应提炼为候选长期偏好规则")

    // S06: 三视角盲区（军师克制自省 + 主动定义错位）及 BLIND_SPOTS.md 落盘
    expect(reportOK.blindSpots.contains { $0.type == "self_reflection" }, "S06.1", "连续降温后应触发军师自省盲区")
    expect(reportOK.blindSpots.contains { $0.type == "initiative_asymmetry" }, "S06.2", "对方包揽订位买票时应提示主动定义错位")
    let mdPath = ws.personDirectory(for: pid).appendingPathComponent("BLIND_SPOTS.md")
    expect(FileManager.default.fileExists(atPath: mdPath.path), "S06.3", "应落盘人类可读 BLIND_SPOTS.md")
}

// ============================================================================
// S07: Cursor-Tab 语义外科 Diff + 共享旧梗幽灵补全 + 在线 PII 脱敏与硬约束拦截
// ============================================================================
do {
    let constraints = [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)]
    let callbacks = [
        GoutouSharedCallbackItem(category: "心愿/想吃", quote: "最近老加班好想吃寿喜烧", speaker: "other", keywords: ["寿喜烧"], visibility: "shared_visible"),
        GoutouSharedCallbackItem(category: "私密", quote: "绝密备注火锅", speaker: "me", keywords: ["火锅"], visibility: "private_only"),
    ]

    // 1. 隐性委屈局部外科手术 Diff
    let d1 = GoutouSemanticTabEngine.proposeLocally(draft: "没事你先忙，我再等等就行", constraints: constraints, callbacks: callbacks, now: fixedNow)
    if case .diff(let diff) = d1 {
        expect(diff.badSpan == "我再等等就行" && diff.replacementSpan.contains("忙完喊我"), "S07.1", "应命中隐性委屈短语局部外科替换")
    } else {
        expect(false, "S07.1", "隐性委屈应返回 .diff")
    }

    // 2. 命中共享旧梗触发幽灵补全
    let d2 = GoutouSemanticTabEngine.proposeLocally(draft: "周五下班去吃寿喜烧", constraints: constraints, callbacks: callbacks, now: fixedNow)
    if case .ghost(let ghost) = d2 {
        expect(ghost.appendText.contains("寿喜烧") && ghost.undoDeleteCount == ghost.appendText.count, "S07.2", "命中共享旧梗应返回 .ghost 补全且撤销字数精确")
    } else {
        expect(false, "S07.2", "共享旧梗应返回 .ghost")
    }

    // 3. 非 shared_visible 的私密条目绝不可触发幽灵补全
    let dPriv = GoutouSemanticTabEngine.proposeLocally(draft: "今晚去吃火锅", constraints: [], callbacks: [callbacks[1]], now: fixedNow)
    if case .ghost = dPriv {
        expect(false, "S07.3", "private_only 伏笔绝不可触发对外幽灵补全")
    } else {
        expect(true, "S07.3", "已阻断非共享伏笔")
    }

    // 4. 在线语义 Tab：验证外发前脱敏手机号、回传无痕还原且过滤踩硬约束建议
    var seenOutbound = ""
    let onlineRes = runSync {
        await GoutouSemanticTabEngine.proposeOnline(
            draft: "你打13812345678给我说一下时间",
            personName: "林夏",
            publicContext: "周六见面",
            constraints: constraints,
            callbacks: [],
            fastTransport: { req in
                seenOutbound = req.messages.compactMap { $0["content"] as? String }.joined(separator: "\n")
                return .ok(
                    content: #"{"mode":"ghost","badge":"⇥ 顺手补充","append_text":"，或者微信留13812345678同步也行"}"#.replacingOccurrences(of: "13812345678", with: "⟪PHONE_1⟫"),
                    toolCalls: [],
                    rawAssistantMessage: [:]
                )
            },
            now: fixedNow
        )
    }
    expect(!seenOutbound.contains("13812345678") && seenOutbound.contains("⟪PHONE_1⟫"), "S07.4", "在线语义 Tab 发往模型前必须完成 PII 脱敏")
    if case .ghost(let g) = onlineRes {
        expect(g.appendText.contains("13812345678"), "S07.5", "返回结果应在本地无痕还原原始手机号")
    } else {
        expect(false, "S07.5", "在线语义 Tab 应成功解析 .ghost")
    }

    // 5. 若模型返回踩硬约束的幽灵补全，必须被确定性防火墙拦截回落为 .keep
    let blockedOnline = runSync {
        await GoutouSemanticTabEngine.proposeOnline(
            draft: "周六晚上咱们去吃",
            personName: "林夏",
            publicContext: "约饭",
            constraints: constraints,
            callbacks: [],
            fastTransport: { _ in
                .ok(content: #"{"mode":"ghost","badge":"推荐","append_text":"重庆麻辣火锅吧"}"#, toolCalls: [], rawAssistantMessage: [:])
            },
            now: fixedNow
        )
    }
    expect(blockedOnline == .keep, "S07.6", "踩硬约束（不吃辣）的在线幽灵补全必须被防火墙强制拦截")
}

// ============================================================================
// S08: 语音大白话意图识别与高情商直转
// ============================================================================
do {
    expect(GoutouSpokenIntentEngine.looksLikeSpokenIntent("哎呀我不想去排队两小时的网红店但又不想扫兴"), "S08.1", "应识别口语化大白话想法")
    expect(!GoutouSpokenIntentEngine.looksLikeSpokenIntent("周六七点见"), "S08.2", "正常简短微信句不应误判为口语想法")

    let offlineRes = runSync {
        await GoutouSpokenIntentEngine.transform(
            spokenIntent: "哎呀我不想去排队两小时那家火锅店但别扫兴",
            personName: "林夏",
            constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
            now: fixedNow
        )
    }
    expect(offlineRes.replies.count == 3, "S08.3", "离线嘴替应输出 3 条高情商原话")
    expect(offlineRes.replies.allSatisfy { !$0.contains("麻辣") }, "S08.4", "嘴替输出必须全部避开硬约束")
}

// ============================================================================
// S09: 动态活体目标 DAG 规划与遇阻动态 Plan B 插枝重规划
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("dag")
    defer { try? FileManager.default.removeItem(at: dir) }
    let pid = UUID()
    let dag = runSync {
        await GoutouDynamicDAGPlanner.planLiveDAG(
            mission: "周六约她静安看展并吃晚饭，预算600",
            personID: pid,
            personName: "林夏",
            constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
            facts: ["喜欢胶片展"],
            workspace: ws,
            now: fixedNow
        )
    }
    expect(dag.nodes.count == 3, "S09.1", "动态离线规划器应生成 3 阶段实体参数化 DAG")
    let joined = dag.nodes.map { $0.title + $0.suggestedMove }.joined(separator: " ")
    expect(joined.contains("周六") && joined.contains("600") && joined.contains("不吃辣"), "S09.2", "动态 DAG 必须吸收真实时间/预算/硬约束而非死板模板")

    // 模拟 s1 遇阻 → 动态插枝 Plan B 节点并自动激活！
    _ = GoutouGoalDAGStore.advanceOrReplan(
        personID: pid,
        semantic: GoutouSemanticEvaluation(act: .reschedule, scope: .place),
        latestOtherText: "那家店排队太久了",
        workspace: ws,
        now: fixedNow
    )
    let replanned = GoutouDynamicDAGPlanner.replanBlockedDetour(
        personID: pid,
        detourMove: "保住周六时间，换两家不辣不用排队备选",
        workspace: ws,
        now: fixedNow
    )
    expect(replanned?.nodes.count == 4, "S09.3", "遇阻重规划应动态插入 1 个 Plan B 绕行分支节点")
    expect(replanned?.activeNode?.id.hasSuffix("_planb") == true, "S09.4", "新插入的 Plan B 节点应立即成为当前 active 推进节点")
}

// ============================================================================
// S10: 动态 2 轮多智能体蜂群（多模式路由 + PII 脱敏还原 + 交叉质询 + 硬约束防火墙 + 停联熔断）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("swarm")
    defer { try? FileManager.default.removeItem(at: dir) }
    let pid = UUID()
    ws.patchDossier(personID: pid, fallbackName: "林夏", reason: "seed", addFacts: ["不吃辣"], notify: false)

    expect(GoutouDynamicSwarmEngine.classifyMode(query: "/code 算房贷月供") == "code", "S10.1", "应路由至 code 模式")
    expect(GoutouDynamicSwarmEngine.classifyMode(query: "/audit 审一下这份合同风险") == "audit", "S10.2", "应路由至 audit 模式")
    expect(GoutouDynamicSwarmEngine.classifyMode(query: "老板让我周末加班怎么汇报") == "workplace", "S10.3", "应路由至 workplace 模式")

    // 验证停联保护态熔断
    let suppressed = runSync {
        await GoutouDynamicSwarmEngine.runSwarm(
            input: GoutouHarnessInput(query: "继续约她", personID: pid, personName: "林夏", isSuppressed: true, workspace: ws, now: fixedNow)
        )
    }
    expect(suppressed.replyCards.isEmpty && suppressed.mode == "suppressed", "S10.4", "停联态必须熔断蜂群严禁出句")

    // 验证正常 2 轮交叉质询 + PII 脱敏计数 + 硬约束防火墙
    var outboundPayloads: [String] = []
    let outcome = runSync {
        await GoutouDynamicSwarmEngine.runSwarm(
            input: GoutouHarnessInput(
                query: "告诉她我手机号13987654321，顺便周六约她吃饭",
                personID: pid,
                personName: "林夏",
                constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
                workspace: ws,
                now: fixedNow
            ),
            fastTransport: { req in
                outboundPayloads.append(req.messages.compactMap { $0["content"] as? String }.joined())
                return .ok(content: #"{"thesis":"零压力推进","line":"周六清静不辣小馆见，有事打⟪PHONE_1⟫找我"}"#, toolCalls: [], rawAssistantMessage: [:])
            },
            deepTransport: { req in
                outboundPayloads.append(req.messages.compactMap { $0["content"] as? String }.joined())
                return .ok(content: #"{"thesis":"踩雷测试","line":"周六一起去吃重庆麻辣火锅吧"}"#, toolCalls: [], rawAssistantMessage: [:])
            }
        )
    }
    expect(outcome.privacyRedactedCount == 1, "S10.5", "蜂群外发前应精确遮蔽 1 项手机号 PII")
    expect(outboundPayloads.allSatisfy { !$0.contains("13987654321") }, "S10.6", "发往模型的任何请求体都严禁包含明文手机号")
    expect(outcome.rebuttals.count == 2, "S10.7", "应产出 2 条第 2 轮交叉质询记录")
    expect(outcome.filteredUnsafeCount >= 1, "S10.8", "操盘手产出的「重庆麻辣火锅」必须被硬约束防火墙拦截")
    expect(outcome.replyCards.contains { $0.text.contains("13987654321") }, "S10.9", "安全合规的候选应在本地无痕还原原始手机号")
    expect(outcome.replyCards.allSatisfy { !$0.text.contains("麻辣火锅") }, "S10.10", "最终卡片绝不可放行违规句")
}

// ============================================================================
// S11: v5.0.9 速度/隐私/断流/桥接升级/联网降噪核心合约验收
// ============================================================================
do {
    // S11.1: GoutouPrivacyVault 容忍模型在占位符内部插入空格（⟪ PHONE_1 ⟫）仍可无痕还原
    let (_, piiSess) = GoutouPrivacyVault.mask("联系我 13800138000", customTerms: ["星辰项目"])
    let spacedReply = "好的，我打 ⟪ PHONE_1 ⟫ 联系你"
    let restoredSpaced = GoutouPrivacyVault.unmask(spacedReply, session: piiSess)
    expect(restoredSpaced.contains("13800138000") && !restoredSpaced.contains("PHONE_1"), "S11.1", "模型在占位符内部加空格时仍应准确还原明文")

    // S11.2: SSE cleanEOF == true 挽救末尾漏换行的 REPLY:，而 cleanEOF == false 仍严格丢弃未闭合半句
    func sseChunk(_ content: String) -> Data {
        let obj: [String: Any] = ["choices": [["delta": ["content": content]]]]
        let json = String(data: try! JSONSerialization.data(withJSONObject: obj), encoding: .utf8)!
        return Data("data: \(json)\n\n".utf8)
    }
    let cleanParser = GoutouCandidateSSEParser()
    _ = cleanParser.feedSSEBytes(sseChunk("REPLY: 第一句\nREPLY: 第二句漏了换行"))
    let flushed = cleanParser.finishStream(cleanEOF: true)
    expect(flushed == ["第二句漏了换行"] && cleanParser.candidates == ["第一句", "第二句漏了换行"] && cleanParser.state == .finished, "S11.2", "cleanEOF=true 应挽救末尾漏换行的完整 REPLY，实得 \(cleanParser.candidates)")

    let brokenParser = GoutouCandidateSSEParser()
    _ = brokenParser.feedSSEBytes(sseChunk("REPLY: 第一句\nREPLY: 断流半"))
    let brokenFlushed = brokenParser.finishStream(cleanEOF: false)
    expect(brokenFlushed.isEmpty && brokenParser.candidates == ["第一句"] && brokenParser.state == .usable, "S11.3", "cleanEOF=false 断流半句绝不可落盘")

    // S11.4: fitPasteboardCapsule 优先裁掉冗余分析元数据，保留候选回复
    let bigReply = GoutouSmartReplyPacket(
        personName: "林夏",
        analysis: "分析",
        tone: "自然",
        replies: ["候选一", "候选二", "候选三"],
        messages: [],
        generatedAt: fixedNow,
        fingerprint: "fp-509",
        subtext: String(repeating: "潜", count: 55),
        replyOptions: (1...3).map { GoutouAgentReplyOption(tag: "方案\($0)", text: "候选\($0)", expectedReaction: String(repeating: "预", count: 400)) },
        visualCue: String(repeating: "画", count: 55),
        pitfallWarning: String(repeating: "雷", count: 55)
    )
    let rawCap = GoutouBridgePayload(
        updatedAt: fixedNow,
        smartReply: bigReply,
        activePersonName: "林夏",
        eventID: UUID(),
        issuedAt: fixedNow,
        revision: 1,
        customPrivacyTerms: ["内部绝密项目"]
    )
    let fitted = GoutouSmartBridge.fitPasteboardCapsule(rawCap, asTextTransfer: true, now: fixedNow)
    expect(fitted != nil && fitted?.capsule.customPrivacyTerms == nil, "S11.4", "不可信剪贴板胶囊严禁泄漏 customPrivacyTerms")
    expect(fitted?.capsule.smartReply?.replies == ["候选一", "候选二", "候选三"], "S11.5", "裁剪体积时应优先剥离元数据而非删光候选句")

    // S11.6: 同一 eventID 不可信 GTB1 先到后，可信 App Group 包允许升级一次，随后双通道同时锁死绝不重放
    let suite9 = "test.sovereign509.upgrade.\(UUID().uuidString)"
    let defaults9 = UserDefaults(suiteName: suite9)!
    defer { defaults9.removePersistentDomain(forName: suite9) }
    let sharedEv = UUID()
    let untrustedPkt = GoutouBridgePayload(updatedAt: fixedNow, activePersonName: "林夏", eventID: sharedEv, issuedAt: fixedNow, revision: 2, fromUntrustedPasteboard: true)
    let trustedPkt = GoutouBridgePayload(updatedAt: fixedNow, activePersonName: "林夏", eventID: sharedEv, issuedAt: fixedNow, revision: 2, fromUntrustedPasteboard: false)
    let accept1 = GoutouSmartBridge.shouldAccept(untrustedPkt, defaults: defaults9, now: fixedNow)
    GoutouSmartBridge.recordAccepted(untrustedPkt, defaults: defaults9, now: fixedNow)
    let accept1Replay = GoutouSmartBridge.shouldAccept(untrustedPkt, defaults: defaults9, now: fixedNow)
    let acceptTrustedUpgrade = GoutouSmartBridge.shouldAccept(trustedPkt, defaults: defaults9, now: fixedNow)
    GoutouSmartBridge.recordAccepted(trustedPkt, defaults: defaults9, now: fixedNow)
    let acceptTrustedReplay = GoutouSmartBridge.shouldAccept(trustedPkt, defaults: defaults9, now: fixedNow)
    expect(accept1 && !accept1Replay && acceptTrustedUpgrade && !acceptTrustedReplay, "S11.6", "可信 App Group 包应允许单次升级同 eventID 的不可信胶囊且双通道不可重放")

    // S11.7: 联网检索去单字误触（普通闲聊“吃了吗/追剧/啥梗”不再白等联网，明确实体词仍命中）且脱敏手机号
    expect(GoutouAgentWebTools.extractSearchQuery(from: "TA: 你吃了吗，今晚打算追剧吗") == nil, "S11.7", "普通闲聊含单字吃/剧绝不应误触联网检索")
    let qWeather = GoutouAgentWebTools.extractSearchQuery(from: "TA: 周末上海天气怎么样，联系13800138000", city: "上海")
    expect(qWeather != nil && !(qWeather?.contains("13800138000") ?? true) && !(qWeather?.contains("TA:") ?? true), "S11.8", "明确天气意图应触发检索并剥离说话人前缀与明文手机号")

    // S11.9: 玩笑/工作语境下的“拉黑/到此为止”不再误触 .stop 停联保护
    let workLine = GoutouSemanticEvaluator.evaluate(priorMessage: nil, incomingMessage: "今晚加班到此为止，明天继续")
    let jokeLine = GoutouSemanticEvaluator.evaluate(priorMessage: nil, incomingMessage: "哈哈哈笑死再这样我要拉黑你了")
    let realStop = GoutouSemanticEvaluator.evaluate(priorMessage: nil, incomingMessage: "以后别再联系我了")
    expect(workLine.act != .stop && jokeLine.act != .stop && realStop.act == .stop, "S11.9", "工作/玩笑语境不可误触发 .stop，真实绝交必须严格命中 .stop")
}

// ============================================================================
// S12: v5.0.10 PC 微信无感伴侣实时收件箱解析与多联系人自动切换合约
// ============================================================================
do {
    let rawInbox: [String: Any] = [
        "ok": true,
        "unchanged": false,
        "revision": 7,
        "active_contact": "林夏",
        "companion_status": ["state": "ok", "detail": "监听 2 位联系人"],
        "active_contacts": [
            ["contact_name": "林夏", "person_id": "", "unread_count": 2, "latest_preview": "周末去静安看展呀", "latest_role": "other", "has_replies": true, "revision": 7],
            ["contact_name": "王总", "person_id": "", "unread_count": 0, "latest_preview": "方案已发您", "latest_role": "me", "has_replies": false, "revision": 5]
        ],
        "active_thread": [
            "contact_name": "林夏",
            "person_id": "",
            "messages": [
                ["role": "other", "text": "周末去静安看展呀"],
                ["role": "me", "text": "好呀，周六下午两点？"]
            ],
            "replies": ["我提前买好票，看完顺便去旁边吃寿喜烧？"],
            "analysis": "对方主动约展，顺势敲定细节",
            "replies_fingerprint": "fp-live-07"
        ]
    ]
    let parsed = GoutouLiveInboxSnapshot.parse(from: rawInbox)
    expect(parsed != nil && parsed?.revision == 7 && parsed?.activeContact == "林夏", "S12.1", "应准确解析实时收件箱焦点联系人与版本号")
    expect(parsed?.activeContacts.count == 2 && parsed?.activeContacts.first?.unreadCount == 2, "S12.2", "应保留全部活跃联系人列表与未读计数供秒切")
    expect(parsed?.activeThread?.messages.count == 2 && parsed?.activeThread?.replies.count == 1, "S12.3", "应解析完整多轮消息与预生成候选回复")

    let unchangedSnap = GoutouLiveInboxSnapshot.parse(from: ["ok": true, "unchanged": true, "revision": 7, "active_contact": "林夏"])
    expect(unchangedSnap?.unchanged == true && unchangedSnap?.activeThread == nil, "S12.4", "增量无变更回包应解析为 unchanged=true 且零冗余负载")
}

print("AgentSovereign508Check: \(passedCount) passed, \(failedCount) failed")
if failedCount > 0 {
    exit(1)
}
