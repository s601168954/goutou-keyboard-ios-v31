import Foundation

// MARK: - 狗头军师 v5.0.7（Goutou OS Ultra）确定性纯 Foundation 合约验收套件（U01–U10）
// 覆盖：
//   U01: GoutouConfig 三脑模型路由（Fast/Deep/Vision）+ Brain Server 地址解析 + Keychain 隔离（零明文 UserDefaults）
//   U02: GoutouInlineDiffEngine Cursor-Tab 级原位外科手术 Diff（硬约束/动态过敏源/自省态/职场/去AI味 + 精确删除与撤销）
//   U03: GoutouParallelDebateEngine 真并发 async let 3 专家在线对抗辩论 + 孪生优胜排序 + 不可绕过硬约束防火墙 & 停联熔断
//   U04: GoutouParallelDebateEngine 全场景离线确定性辩论（约会/职场/谈判）
//   U05: GoutouSpeculativePrefetchStore 预推演 3 分支缓存（硬约束体检 + <120ms 零网络命中 + 24h TTL 过期）
//   U06: GoutouCausalPlaybookEngine 因果策略标签归因、胜率自学习与 Prompt 策略块生成
//   U07: GoutouMemoryCompactor 睡眠记忆压缩器（去重吸收 + 搬家/换工作矛盾消解 + 压缩前快照可一键撤回）
//   U08: GoutouGoalDAGStore 多阶段目标路线图 DAG 拆解（约会/职场/谈判）+ 自动推进/遇阻重规划/停联冻结
//   U09: GoutouSkillForger 从高胜率实证战果自动锻造持久化 Markdown Skill 并可被 Workspace 路由
//   U10: GoutouWarRoomRadar 全盘联系人主动优先级作战雷达排序（逾期闭环 > 遇阻 DAG > 推进中/可压缩）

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
        .appendingPathComponent("goutou-ultra-507-\(tag)-\(UUID().uuidString)", isDirectory: true)
    let ws = GoutouOSWorkspace(customRootURL: dir)
    return (ws, dir)
}

let fixedNow = Date(timeIntervalSince1970: 1_800_600_000)

// ============================================================================
// U01: 三脑模型路由 + Brain Server URL 解析 + brainServerToken Keychain 隔离
// ============================================================================
do {
    let cfg = GoutouConfig(
        baseURL: "https://api.example.invalid/v1",
        model: "main-balanced",
        apiKey: "sk-main-test-key",
        reasoningEffort: .high,
        fastModel: "fast-flash-model",
        deepModel: "deep-pro-reasoner",
        visionModel: "vision-vl-model",
        brainServerURL: "http://127.0.0.1:8765/",
        brainServerToken: "brain-secret-token-507"
    )
    let fastCfg = cfg.routed(for: .fast)
    let deepCfg = cfg.routed(for: .deep)
    let visionCfg = cfg.routed(for: .vision)

    expect(fastCfg.model == "fast-flash-model", "U01.1", "Fast 槽位应路由至 fastModel")
    expect(fastCfg.reasoningEffort == .none, "U01.2", "Fast 槽位遇 high/medium 应自动压低思考为 .none")
    expect(deepCfg.model == "deep-pro-reasoner", "U01.3", "Deep 槽位应路由至 deepModel")
    expect(deepCfg.reasoningEffort == .high, "U01.4", "Deep 槽位应保留深度思考档位")
    expect(visionCfg.model == "vision-vl-model", "U01.5", "Vision 槽位应路由至 visionModel")
    expect(cfg.hasBrainServer && cfg.resolvedBrainServerBaseURL?.absoluteString == "http://127.0.0.1:8765", "U01.6", "应归一化合法私有大脑地址并去尾斜杠")

    let fallbackCfg = GoutouConfig(baseURL: "https://api.example.invalid/v1", model: "only-main", apiKey: "", brainServerURL: "not-a-url")
    expect(fallbackCfg.routed(for: .fast).model == "only-main", "U01.7", "未填专用模型时 Fast 应回落主 model")
    expect(!fallbackCfg.hasBrainServer && fallbackCfg.resolvedBrainServerBaseURL == nil, "U01.8", "非法 Brain Server URL 必须返回 nil")

    // 验证 brainServerToken 存入标准配置时仅入 Keychain，绝不落明文 UserDefaults.standard
    let savedRaw = UserDefaults.standard.data(forKey: GoutouConfig.storageKey)
    let savedKeyBackend = GoutouConfig.keychainBackend
    let savedSearchBackend = GoutouConfig.webSearchKeychainBackend
    let savedBrainBackend = GoutouConfig.brainTokenKeychainBackend
    defer {
        GoutouConfig.keychainBackend = savedKeyBackend
        GoutouConfig.webSearchKeychainBackend = savedSearchBackend
        GoutouConfig.brainTokenKeychainBackend = savedBrainBackend
        if let savedRaw {
            UserDefaults.standard.set(savedRaw, forKey: GoutouConfig.storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: GoutouConfig.storageKey)
        }
    }
    var memApiKey: String? = nil
    var memSearchKey: String? = nil
    var memBrainToken: String? = nil
    GoutouConfig.keychainBackend = .init(write: { memApiKey = $0; return true }, read: { memApiKey }, delete: { memApiKey = nil; return true })
    GoutouConfig.webSearchKeychainBackend = .init(write: { memSearchKey = $0; return true }, read: { memSearchKey }, delete: { memSearchKey = nil; return true })
    GoutouConfig.brainTokenKeychainBackend = .init(write: { memBrainToken = $0; return true }, read: { memBrainToken }, delete: { memBrainToken = nil; return true })

    expect(cfg.save(to: .standard), "U01.9", "带 brainServerToken 的配置应保存成功")
    let rawStored = String(decoding: UserDefaults.standard.data(forKey: GoutouConfig.storageKey) ?? Data(), as: UTF8.self)
    expect(!rawStored.contains("brain-secret-token-507") && !rawStored.contains("sk-main-test-key"), "U01.10", "UserDefaults.standard 绝不可含任何明文密钥或私有大脑令牌")
    let reloaded = GoutouConfig.load(from: .standard)
    expect(reloaded?.brainServerToken == "brain-secret-token-507", "U01.11", "重载时应从 Keychain 恢复 brainServerToken")
    expect(reloaded?.fastModel == "fast-flash-model" && reloaded?.deepModel == "deep-pro-reasoner", "U01.12", "重载时应保留三脑模型槽位")
}

// ============================================================================
// U02: GoutouInlineDiffEngine 原位外科手术 Diff 与精确撤销
// ============================================================================
do {
    func applySurgical(_ draft: String, _ diff: GoutouInlineDiffProposal) -> String {
        let head = String(draft.dropLast(diff.deleteBackwardCount))
        return head + diff.insertText
    }
    func undoSurgical(_ replaced: String, _ diff: GoutouInlineDiffProposal) -> String {
        let head = String(replaced.dropLast(diff.undoDeleteCount))
        return head + diff.undoRestoreText
    }

    // 1. 乳糖不耐受硬约束精确局部替换 + 完美撤销
    let dairyConstraint = GTPlanConstraintSummary(dimension: "diet", label: "乳糖不耐受", isHard: true)
    let draft1 = "今晚请你喝芝士奶茶呀"
    let diff1 = GoutouInlineDiffEngine.propose(draft: draft1, constraints: [dairyConstraint], now: fixedNow)
    expect(diff1 != nil, "U02.1", "应命中乳糖不耐受外科 Diff")
    if let diff1 {
        expect(diff1.badSpan == "芝士奶茶" && diff1.replacementSpan == "无乳糖燕麦奶", "U02.2", "应只替换踩雷词「芝士奶茶」")
        expect(diff1.deleteBackwardCount == 5, "U02.3", "只需删掉「芝士奶茶呀」5 字符")
        let applied = applySurgical(draft1, diff1)
        expect(applied == "今晚请你喝无乳糖燕麦奶呀", "U02.4", "局部替换后应无缝保留前文与尾缀呀")
        expect(undoSurgical(applied, diff1) == draft1, "U02.5", "一键撤销必须 100% 还原原始草稿")
    }

    // 2. 不吃辣硬约束
    let spicyConstraint = GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)
    let draft2 = "周六去吃重庆火锅吗"
    let diff2 = GoutouInlineDiffEngine.propose(draft: draft2, constraints: [spicyConstraint], now: fixedNow)
    expect(diff2 != nil && diff2?.badSpan == "重庆火锅", "U02.6", "应精准识别重庆火锅踩雷词")
    if let diff2 {
        expect(applySurgical(draft2, diff2) == "周六去吃清汤不辣小馆吗", "U02.7", "替换后应为清汤不辣小馆")
    }

    // 3. 动态泛化过敏源（花生过敏）
    let peanut = GTPlanConstraintSummary(
        dimension: "diet",
        label: "对花生过敏",
        isHard: true,
        triggerTerms: ["花生酱", "花生"],
        avoidTerms: nil
    )
    let draft3 = "给你带了花生酱吐司"
    let diff3 = GoutouInlineDiffEngine.propose(draft: draft3, constraints: [peanut], now: fixedNow)
    expect(diff3 != nil && diff3?.badSpan == "花生酱", "U02.8", "动态过敏源应优先匹配最长触发词花生酱")

    // 4. 自省态防偏冷敷衍
    let diff4 = GoutouInlineDiffEngine.propose(draft: "行吧", constraints: [], hasSelfReflection: true, now: fixedNow)
    expect(diff4?.replacementSpan == "按你舒服的来", "U02.9", "自省态下「行吧」应触发防偏冷替换")

    // 5. 职场高危词 + 去 AI 味 + 斜杠指令放行
    let diff5 = GoutouInlineDiffEngine.propose(draft: "老板这周真做不完", constraints: [], now: fixedNow)
    expect(diff5?.reasonBadge == "职场向上管理" && diff5?.badSpan == "做不完", "U02.10", "职场「做不完」应提供向上管理原位升级")
    let diff6 = GoutouInlineDiffEngine.propose(draft: "我很理解你的感受", constraints: [], now: fixedNow)
    expect(diff6?.reasonBadge == "去 AI 味" && diff6?.replacementSpan == "懂你意思", "U02.11", "应原地去除 AI 腔")
    expect(GoutouInlineDiffEngine.propose(draft: "/约 周末", constraints: [spicyConstraint], now: fixedNow) == nil, "U02.12", "斜杠指令不触发内联 Diff")
}

// ============================================================================
// U03: GoutouParallelDebateEngine 真并发 async let 在线对抗 + 硬约束防火墙 + 停联熔断
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u03")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personA = UUID()
    ws.patchDossier(personID: personA, fallbackName: "林夏", reason: "init", addFacts: ["不吃辣"], notify: false)

    // 1. 停联熔断：绝不发请求、0 专家、0 卡片
    var onlineCallCount = 0
    let stopInput = GoutouHarnessInput(
        query: "帮我劝她见面",
        personID: personA,
        personName: "林夏",
        isSuppressed: true,
        currentScore: 10,
        publicContext: "别再联系我了",
        memories: ["不吃辣"],
        constraints: [],
        insight: nil,
        selfProfile: GoutouSelfProfile(),
        tasteRules: [],
        toneDNA: GoutouToneDNA(),
        workspace: ws,
        now: fixedNow
    )
    let stopRes = runSync {
        await GoutouParallelDebateEngine.runDebate(
            input: stopInput,
            fastTransport: { _ in onlineCallCount += 1; return .failure("should not call") },
            deepTransport: { _ in onlineCallCount += 1; return .failure("should not call") }
        )
    }
    expect(onlineCallCount == 0 && stopRes.finalCards.isEmpty && stopRes.specialists.isEmpty, "U03.1", "停联保护态必须 0 网络调用、0 专家、0 对外句")

    // 2. 在线真并发辩论：操盘手踩辣雷被防火墙拦下，共鸣师合规高分胜出！
    let lock = NSLock()
    var deepCalls = 0
    var fastCalls = 0
    var streamedRoles: [GoutouSpecialistVerdict.Role] = []

    let onlineInput = GoutouHarnessInput(
        query: "她说那家店排队太久，帮我给换店回法",
        personID: personA,
        personName: "林夏",
        isSuppressed: false,
        currentScore: 76,
        publicContext: "人太多不想排队",
        memories: ["不吃辣"],
        constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
        insight: nil,
        selfProfile: GoutouSelfProfile(),
        tasteRules: ["自然短句"],
        toneDNA: GoutouToneDNA(),
        workspace: ws,
        now: fixedNow
    )

    let debateRes = runSync {
        await GoutouParallelDebateEngine.runDebate(
            input: onlineInput,
            causalDirective: "优先采用具体二选一",
            goalDirective: "当前阶段：省心二选一",
            fastTransport: { req in
                lock.lock(); fastCalls += 1; lock.unlock()
                let sys = (req.messages.first?["content"] as? String) ?? ""
                if sys.contains("情绪共鸣师") {
                    return .ok(content: "{\"thesis\":\"换清静不辣小馆降压\",\"line\":\"别排队啦，我挑两家清淡不辣的安静小馆发你选\"}", toolCalls: [], rawAssistantMessage: [:])
                }
                if sys.contains("数字孪生") {
                    let usr = (req.messages.last?["content"] as? String) ?? ""
                    if usr.contains("川菜") {
                        return .ok(content: "{\"predicted_reply\":\"我不吃辣呀\",\"inner_os\":\"没记住我忌口\",\"score_delta\":-4,\"verdict\":\"🔴 踩辣雷\"}", toolCalls: [], rawAssistantMessage: [:])
                    }
                    return .ok(content: "{\"predicted_reply\":\"好呀发我看看\",\"inner_os\":\"很贴心\",\"score_delta\":3,\"verdict\":\"🟢 高胜率\"}", toolCalls: [], rawAssistantMessage: [:])
                }
                // VoiceCloner 原样保留对应草案（让踩辣雷的操盘手草案走到最终硬约束防火墙被拦截！）
                let usr = (req.messages.last?["content"] as? String) ?? ""
                if usr.contains("川菜") {
                    return .ok(content: "{\"cloned\":\"那咱换家重庆麻辣川菜馆吧\"}", toolCalls: [], rawAssistantMessage: [:])
                }
                return .ok(content: "{\"cloned\":\"别排队啦，我挑两家清淡不辣的安静小馆发你选\"}", toolCalls: [], rawAssistantMessage: [:])
            },
            deepTransport: { _ in
                lock.lock(); deepCalls += 1; lock.unlock()
                // 故意让操盘手产出踩辣雷的草案，测试确定性防火墙必须强制拦截！
                return .ok(content: "{\"thesis\":\"直接换川菜馆\",\"line\":\"那咱换家重庆麻辣川菜馆吧\"}", toolCalls: [], rawAssistantMessage: [:])
            },
            onSpecialistUpdate: { v in
                lock.lock(); streamedRoles.append(v.role); lock.unlock()
            }
        )
    }

    expect(debateRes.usedParallelOnline && !debateRes.usedBrainServer, "U03.2", "应标记为本地在线真并发")
    expect(deepCalls == 1 && fastCalls >= 3, "U03.3", "Deep 与 Fast 三脑分流应各自命中预期通道")
    expect(debateRes.specialists.count == 4 && streamedRoles.count == 4, "U03.4", "应实时流式产出 4 路专家结论")
    expect(debateRes.filteredUnsafeCount >= 1, "U03.5", "确定性防火墙必须拦截踩辣雷的操盘手草案")
    expect(debateRes.finalCards.count == 1, "U03.6", "仅保留合规的共鸣师卡片")
    expect(debateRes.finalCards.first?.text.contains("清淡不辣") == true, "U03.7", "最终成品必须是安全合规句")
    expect(debateRes.finalCards.allSatisfy { !$0.text.contains("麻辣") }, "U03.8", "最终结果严禁泄漏任何辣雷词")
}

// ============================================================================
// U04: GoutouParallelDebateEngine 全场景离线确定性辩论
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u04")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personW = UUID()

    let workplaceInput = GoutouHarnessInput(
        query: "老板临时加需求要延期怎么汇报",
        personID: personW,
        personName: "王总",
        isSuppressed: false,
        currentScore: 60,
        sceneHint: "workplace",
        publicContext: "周五大版本临时加新模块",
        memories: [],
        constraints: [],
        insight: nil,
        selfProfile: GoutouSelfProfile(),
        tasteRules: [],
        toneDNA: GoutouToneDNA(),
        workspace: ws,
        now: fixedNow
    )
    let workRes = runSync { await GoutouParallelDebateEngine.runDebate(input: workplaceInput) }
    expect(!workRes.usedParallelOnline && workRes.specialists.count == 4, "U04.1", "离线职场并发辩论应完整产出 4 路结论")
    expect(workRes.finalCards.contains(where: { $0.text.contains("方案A") }), "U04.2", "离线职场操盘手应给出 A/B 拍板方案")

    let negInput = GoutouHarnessInput(
        query: "客户压价让我降报价怎么谈",
        personID: personW,
        personName: "甲方李总",
        isSuppressed: false,
        currentScore: 55,
        sceneHint: "negotiation",
        publicContext: "预算有点紧能不能便宜点",
        memories: [],
        constraints: [],
        insight: nil,
        selfProfile: GoutouSelfProfile(),
        tasteRules: [],
        toneDNA: GoutouToneDNA(),
        workspace: ws,
        now: fixedNow
    )
    let negRes = runSync { await GoutouParallelDebateEngine.runDebate(input: negInput) }
    expect(negRes.finalCards.contains(where: { $0.text.contains("报价") || $0.text.contains("交付") }), "U04.3", "离线商务谈判应锚定交付价值")
}

// ============================================================================
// U05: GoutouSpeculativePrefetchStore 0.12s 预推演分支缓存与 TTL 失效
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u05")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personP = UUID()

    let bundle = GoutouSpeculativePrefetchStore.precomputeAndSave(
        personID: personP,
        personName: "林夏",
        constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
        workspace: ws,
        now: fixedNow
    )
    expect(bundle.branches.count == 3, "U05.1", "应预埋 3 条反手分支")
    expect(bundle.branches.last?.counterReply.contains("不辣") == true, "U05.2", "换地点预埋分支应自动避开不吃辣硬约束")

    let hitBusy = GoutouSpeculativePrefetchStore.matchIncoming("今晚临时加班可能没空", for: personP, workspace: ws, now: fixedNow.addingTimeInterval(30))
    expect(hitBusy != nil && hitBusy?.matchedKeyword == "加班", "U05.3", "应零延迟命中忙碌/改期分支")
    expect((hitBusy?.latencyMs ?? 999) < 120, "U05.4", "本地预推演匹配耗时必须 < 120ms")

    let hitPlace = GoutouSpeculativePrefetchStore.matchIncoming("那家店排队人太多了", for: personP, workspace: ws, now: fixedNow.addingTimeInterval(40))
    expect(hitPlace?.branch.counterReply.contains("不辣") == true, "U05.5", "换地点命中句必须合规")

    let miss = GoutouSpeculativePrefetchStore.matchIncoming("今天猫抓了沙发", for: personP, workspace: ws, now: fixedNow.addingTimeInterval(50))
    expect(miss == nil, "U05.6", "未匹配关键词时应安静返回 nil")

    let expired = GoutouSpeculativePrefetchStore.matchIncoming("好呀可以", for: personP, workspace: ws, now: fixedNow.addingTimeInterval(25 * 3600))
    expect(expired == nil, "U05.7", "超过 24h TTL 的预推演缓存必须自动失效")
}

// ============================================================================
// U06: GoutouCausalPlaybookEngine 因果闭环策略胜率自学习
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u06")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personC = UUID()

    expect(GoutouCausalPlaybookEngine.inferTacticTag(fromSentText: "我挑两家清静小馆发你选一个") == "具体二选一", "U06.1", "应识别具体二选一策略")
    expect(GoutouCausalPlaybookEngine.inferTacticTag(fromSentText: "怎么不回我消息呀") == "查户口/追问", "U06.2", "应识别查户口/追问策略")
    expect(GoutouCausalPlaybookEngine.inferTacticTag(fromSentText: "没事不急，空下来再说") == "体面给台阶", "U06.3", "应识别体面给台阶策略")

    GoutouCausalPlaybookEngine.recordOutcome(personID: personC, tacticTag: "具体二选一", outcome: .win, evidence: "秒选了A家", workspace: ws, now: fixedNow)
    GoutouCausalPlaybookEngine.recordOutcome(personID: personC, tacticTag: "具体二选一", outcome: .win, evidence: "爽快答应周六", workspace: ws, now: fixedNow)
    GoutouCausalPlaybookEngine.recordOutcome(personID: personC, tacticTag: "具体二选一", outcome: .win, evidence: "主动问几点见", workspace: ws, now: fixedNow)
    GoutouCausalPlaybookEngine.recordOutcome(personID: personC, tacticTag: "长段解释", outcome: .loss, evidence: "只回了个嗯", workspace: ws, now: fixedNow)
    GoutouCausalPlaybookEngine.recordOutcome(personID: personC, tacticTag: "长段解释", outcome: .loss, evidence: "隔天回哈哈", workspace: ws, now: fixedNow)

    let ledger = GoutouCausalPlaybookEngine.load(for: personC, workspace: ws)
    expect(ledger.topWinningTactics.first?.tacticTag == "具体二选一", "U06.4", "3/3 胜率应排进高胜率榜首")
    expect(ledger.topWinningTactics.first?.winRatePercent == 100, "U06.5", "胜率计算应为 100%")
    expect(ledger.lowPerformingTactics.first?.tacticTag == "长段解释", "U06.6", "0/2 应归入避雷低胜率策略")

    let prompt = GoutouCausalPlaybookEngine.promptDirectiveBlock(for: personC, workspace: ws)
    expect(prompt.contains("优先采用：具体二选一") && prompt.contains("尽量避开：长段解释"), "U06.7", "应生成直接可注入 System Prompt 的因果策略指令块")
}

// ============================================================================
// U07: GoutouMemoryCompactor 睡眠记忆压缩器（去重 + 矛盾消解 + 快照撤回）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u07")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personM = UUID()

    var d = ws.loadDossier(personID: personM, fallbackName: "林夏")
    // facts 按最新在前顺序排列：刚搬到静安 应淘汰旧记录 住在浦东，并吸收重复/子串
    d.facts = [
        "刚搬到静安寺附近上班更近",
        "周末喜欢逛胶片摄影展",
        "逛胶片摄影展",
        "以前住在浦东张江",
        "最近跳槽到新互联网公司做设计",
        "之前入职某外企做运营"
    ]
    ws.saveDossier(d, notify: false)

    let report = GoutouMemoryCompactor.compactDossier(personID: personM, workspace: ws, now: fixedNow, notify: false)
    expect(report.compacted, "U07.1", "存在重复与矛盾事实应触发压缩")
    expect(report.removedDuplicates == 1, "U07.2", "应吸收 1 条被包含的重复子串")
    expect(report.resolvedContradictions.count == 2, "U07.3", "应消解居住地与职业 2 组互斥矛盾")
    expect(report.afterFactCount == 3, "U07.4", "压缩后应精简为 3 条最新事实")

    let after = ws.loadDossier(personID: personM)
    expect(after.facts.contains("刚搬到静安寺附近上班更近") && !after.facts.contains("以前住在浦东张江"), "U07.5", "必须保留新居住地并归档旧居住地")
    expect(ws.canRevertDossier(personID: personM), "U07.6", "压缩前必须保存可撤回快照")

    let reverted = ws.revertLastDossierChange(personID: personM, notify: false)
    expect(reverted?.facts.count == 6 && reverted?.facts.contains("以前住在浦东张江") == true, "U07.7", "一键撤回必须 100% 恢复压缩前全部 6 条原始事实")
}

// ============================================================================
// U08: GoutouGoalDAGStore 多阶段自主目标路线图 DAG 拆解、推进与遇阻重规划
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u08")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personG = UUID()

    let dag = GoutouGoalDAGStore.createBlueprint(
        mission: "本周顺利约林夏周六看展吃晚饭",
        personID: personG,
        personName: "林夏",
        workspace: ws,
        now: fixedNow
    )
    expect(dag.domain == "dating" && dag.nodes.count == 3, "U08.1", "约会目标应拆解为 3 阶段 DAG")
    expect(dag.activeNode?.id == "s1" && dag.progressPercent == 0, "U08.2", "初始第 1 步应为 active，进度 0%")

    // 第 1 步获得确认 → 自动完成 s1 并解锁 s2
    let step2 = GoutouGoalDAGStore.advanceOrReplan(
        personID: personG,
        semantic: GoutouSemanticEvaluation(act: .confirm, scope: .plan),
        latestOtherText: "周六下午我有空呀",
        workspace: ws,
        now: fixedNow.addingTimeInterval(100)
    )
    expect(step2?.activeNode?.id == "s2" && step2?.progressPercent == 33, "U08.3", "confirm 信号应自动推进到第 2 步（33%）")

    // 第 2 步遇到改期阻力 → 标红 blocked 并附带阻塞原因
    let blocked = GoutouGoalDAGStore.advanceOrReplan(
        personID: personG,
        semantic: GoutouSemanticEvaluation(act: .reschedule, scope: .time),
        latestOtherText: "这周六突然要加班可能不行",
        workspace: ws,
        now: fixedNow.addingTimeInterval(200)
    )
    expect(blocked?.activeNode?.status == .blocked && blocked?.activeNode?.blockedReason?.contains("加班") == true, "U08.4", "改期阻力应自动标记 blocked 并记录原因")

    let dirBlock = GoutouGoalDAGStore.promptDirectiveBlock(for: personG, workspace: ws)
    expect(dirBlock.contains("目标路线图 DAG") && dirBlock.contains("当前阻塞"), "U08.5", "DAG 提示词块应反映进度与阻塞信息")

    // 停联信号 → 立即冻结当前节点
    let stopped = GoutouGoalDAGStore.advanceOrReplan(
        personID: personG,
        semantic: GoutouSemanticEvaluation(act: .stop, scope: .contact),
        latestOtherText: "以后别联系了",
        workspace: ws,
        now: fixedNow.addingTimeInterval(300)
    )
    expect(stopped?.activeNode?.status == .blocked && stopped?.activeNode?.blockedReason?.contains("停联") == true, "U08.6", "停联信号应立即冻结推进")

    // 验证谈判/职场领域自动识别
    let negDAG = GoutouGoalDAGStore.createBlueprint(mission: "年度谈薪涨薪20%", personID: UUID(), personName: "HR", workspace: ws, now: fixedNow)
    expect(negDAG.domain == "negotiation" && negDAG.nodes.first?.title.contains("锚定") == true, "U08.7", "谈薪任务应自动生成谈判三阶段 DAG")
    let workDAG = GoutouGoalDAGStore.createBlueprint(mission: "向老板汇报项目延期", personID: UUID(), personName: "老板", workspace: ws, now: fixedNow)
    expect(workDAG.domain == "workplace" && workDAG.nodes[1].title.contains("A/B"), "U08.8", "汇报任务应自动生成职场三阶段 DAG")
}

// ============================================================================
// U09: GoutouSkillForger 自主技能锻造师（从高胜率统计提炼并持久化到 SKILLS/）
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u09")
    defer { try? FileManager.default.removeItem(at: dir) }
    let personF = UUID()

    // 胜率样本不足时绝不滥造低质技能
    expect(GoutouSkillForger.forgeFromWinningStats(personID: personF, personName: "林夏", workspace: ws) == nil, "U09.1", "无足够实证胜率时不应伪造技能")

    GoutouCausalPlaybookEngine.recordOutcome(personID: personF, tacticTag: "共享旧梗回调", outcome: .win, evidence: "聊胶片展秒回长段", workspace: ws, now: fixedNow)
    GoutouCausalPlaybookEngine.recordOutcome(personID: personF, tacticTag: "共享旧梗回调", outcome: .win, evidence: "主动约下次再逛", workspace: ws, now: fixedNow)

    let forged = GoutouSkillForger.forgeFromWinningStats(personID: personF, personName: "林夏", workspace: ws)
    expect(forged != nil, "U09.2", "满足 >=2 轮且 >=65% 胜率应成功锻造专属 Skill")
    if let forged {
        expect(forged.id.hasPrefix("forged.") && forged.name.contains("共享旧梗回调"), "U09.3", "锻造技能 ID 与标题应规范")
        expect(forged.markdownBody.contains("100%") && forged.markdownBody.contains("聊胶片展秒回长段"), "U09.4", "技能正文应沉淀实证胜率与战果")
        let resolved = ws.resolveSkills(matching: "给林夏怎么回，用共享旧梗回调", domainHint: "dating", limit: 3)
        expect(resolved.contains(where: { $0.id == forged.id }), "U09.5", "锻造的 Skill 应能被 Workspace 按需路由命中")
    }
}

// ============================================================================
// U10: GoutouWarRoomRadar 全盘联系人主动优先级作战雷达
// ============================================================================
do {
    let (ws, dir) = makeTempWorkspace("u10")
    defer { try? FileManager.default.removeItem(at: dir) }
    let p1 = UUID()
    let p2 = UUID()

    // p1：有已到点逾期闭环（urgent = 3）+ 8 条事实待压缩（normal = 1）
    var d1 = ws.loadDossier(personID: p1, fallbackName: "林夏")
    d1.facts = (1...8).map { "事实记录\($0)" }
    ws.saveDossier(d1, notify: false)
    ws.upsertOpenLoop(GoutouOpenLoopItem(
        personID: p1,
        personName: "林夏",
        title: "确认周六看展地点",
        suggestedLine: "周六两点展馆门口见？",
        triggerAt: fixedNow.addingTimeInterval(-300),
        reason: "黄金窗口已到"
    ), notify: false)

    // p2：有遇阻目标 DAG（high = 2）
    let d2 = ws.loadDossier(personID: p2, fallbackName: "王总")
    ws.saveDossier(d2, notify: false)
    _ = GoutouGoalDAGStore.createBlueprint(mission: "向王总汇报延期方案", personID: p2, personName: "王总", domainHint: "workplace", workspace: ws, now: fixedNow)
    _ = GoutouGoalDAGStore.advanceOrReplan(
        personID: p2,
        semantic: GoutouSemanticEvaluation(act: .decline, scope: .plan),
        latestOtherText: "这个排期太慢不行",
        workspace: ws,
        now: fixedNow
    )

    let alerts = GoutouWarRoomRadar.scan(workspace: ws, now: fixedNow)
    expect(alerts.count >= 3, "U10.1", "雷达应扫描出闭环、遇阻 DAG 与记忆压缩全部告警")
    expect(alerts.first?.priority == .urgent && alerts.first?.personID == p1, "U10.2", "已到点闭环必须排在第一位（urgent）")
    expect(alerts.count >= 2 && alerts[1].priority == .high && alerts[1].personID == p2, "U10.3", "遇阻 DAG 必须紧随其后排第二（high）")
    expect(alerts.contains(where: { $0.category.contains("记忆可压缩") && $0.personID == p1 }), "U10.4", "积累 >=8 条事实时应提示睡眠压缩机会")
}

print("AgentUltra507Check summary: \(passedCount) passed, \(failedCount) failed")
if failedCount > 0 {
    exit(1)
}
