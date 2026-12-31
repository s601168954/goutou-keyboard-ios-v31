import Foundation

// MARK: - 狗头军师 v5.0.5 全面智能化无 UIKit 核心契约测试（F01–F10，60+ 确定性断言）

private var totalChecks = 0
private var failedChecks: [String] = []

private func check(_ id: String, _ condition: Bool, _ detail: String) {
    totalChecks += 1
    if !condition {
        failedChecks.append("[\(id)] \(detail)")
        fputs("FAIL [\(id)]: \(detail)\n", stderr)
    }
}

private func runAll() {
    let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: F01 — SharedConstants 动态解析 embedded.mobileprovision（零隐私硬编码）
    do {
        let syntheticPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>TeamIdentifier</key>
            <array><string>DEMO998877</string></array>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.developer.team-identifier</key>
                <string>DEMO998877</string>
                <key>com.apple.security.application-groups</key>
                <array>
                    <string>group.com.demo.goutou.alpha</string>
                    <string>group.com.demo.goutou.beta</string>
                </array>
                <key>keychain-access-groups</key>
                <array>
                    <string>DEMO998877.*</string>
                </array>
            </dict>
        </dict>
        </plist>
        """
        var cmsWrapped = Data([0x30, 0x82, 0x01, 0x00, 0x06, 0x09])
        cmsWrapped.append(Data(syntheticPlist.utf8))
        cmsWrapped.append(Data([0x31, 0x00, 0x00]))

        let parsed = SharedConstants.parseProvisioningEntitlements(from: cmsWrapped)
        check("F01-01", parsed != nil, "应能从 CMS 包裹的字节中解析出描述文件权限")
        check("F01-02", parsed?.applicationGroups == ["group.com.demo.goutou.alpha", "group.com.demo.goutou.beta"], "应提取全部非通配符 App Group")
        check("F01-03", parsed?.teamIdentifier == "DEMO998877", "应提取 TeamIdentifier")
        check("F01-04", parsed?.keychainAccessGroups == ["DEMO998877.*"], "应提取 keychain-access-groups")

        // 优先选择真实可达的第二个容器
        let resolvedReachable = SharedConstants.resolveGroupInfo(provisioningData: cmsWrapped) { gid in
            gid == "group.com.demo.goutou.beta" ? URL(fileURLWithPath: "/tmp/demo-beta") : nil
        }
        check("F01-05", resolvedReachable.appGroupID == "group.com.demo.goutou.beta", "应优先选择当前进程真实可达的 App Group")
        check("F01-06", resolvedReachable.containerReachable, "可达标志应为 true")
        check("F01-07", resolvedReachable.sharedKeychainAccessGroup == "DEMO998877.goutouinput.shared", "应基于通配符推导共享 Keychain 组")

        // 无容器可达时仍保留声明首项；空/损坏数据绝不崩溃且安全回退默认组
        let resolvedDeclared = SharedConstants.resolveGroupInfo(provisioningData: cmsWrapped) { _ in nil }
        check("F01-08", resolvedDeclared.appGroupID == "group.com.demo.goutou.alpha", "容器未挂载时回退描述文件声明首组")
        check("F01-09", !resolvedDeclared.containerReachable, "容器未挂载时 containerReachable 应为 false")

        let badParsed = SharedConstants.parseProvisioningEntitlements(from: Data("not-a-plist".utf8))
        check("F01-10", badParsed == nil, "损坏数据应安全返回 nil 绝不崩溃")
        let fallbackInfo = SharedConstants.resolveGroupInfo(provisioningData: nil) { _ in nil }
        check("F01-11", fallbackInfo.appGroupID == SharedConstants.defaultFallbackAppGroupID, "无描述文件时平滑回退默认组")

        // v5.0.14 回归：真实 Apple 开发者描述文件恒含 com.apple.token，绝不能误选为共享 Keychain 组！
        let appleRealPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0">
        <dict>
            <key>TeamIdentifier</key>
            <array><string>DEMO998877</string></array>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.developer.team-identifier</key>
                <string>DEMO998877</string>
                <key>com.apple.security.application-groups</key>
                <array><string>group.com.demo.goutou.alpha</string></array>
                <key>keychain-access-groups</key>
                <array>
                    <string>DEMO998877.*</string>
                    <string>com.apple.token</string>
                </array>
            </dict>
        </dict>
        </plist>
        """
        let resolvedApple = SharedConstants.resolveGroupInfo(provisioningData: Data(appleRealPlist.utf8)) { _ in nil }
        check("F01-12", resolvedApple.sharedKeychainAccessGroup == "DEMO998877.goutouinput.shared", "应忽略 com.apple.token 并推导 Team 共享 Keychain 组（实得：\(resolvedApple.sharedKeychainAccessGroup ?? "nil")）")
    }

    // MARK: F02 — GTKeyboardConstraintLedger 按人持久化、隔离与自动过期淘汰
    do {
        let suiteName = "test.v505.ledger.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let ledger = GTKeyboardConstraintLedger(defaults: defaults)
        let personA = UUID().uuidString
        let personB = UUID().uuidString

        let activeC = GTPlanConstraintSummary(
            dimension: "diet", label: "乳糖不耐受", isHard: true,
            triggerTerms: ["牛奶", "奶茶", "拿铁"], avoidTerms: ["无乳糖", "燕麦奶"]
        )
        let expiredC = GTPlanConstraintSummary(
            dimension: "time", label: "周四出差", isHard: true,
            triggerTerms: ["周四晚"], avoidTerms: ["避开周四"],
            expiresAt: fixedNow.addingTimeInterval(-60)
        )
        let futureC = GTPlanConstraintSummary(
            dimension: "time", label: "周五出差", isHard: true,
            triggerTerms: ["周五晚"], avoidTerms: ["避开周五"],
            expiresAt: fixedNow.addingTimeInterval(3600)
        )

        ledger.upsert([activeC, expiredC, futureC], for: personA, now: fixedNow)

        // 重建实例核验持久化与过期淘汰
        let reloaded = GTKeyboardConstraintLedger(defaults: defaults)
        let listA = reloaded.activeConstraints(for: personA, now: fixedNow)
        check("F02-01", listA.count == 2, "过期约束应自动过滤，仅保留 2 条生效约束")
        check("F02-02", listA.contains(where: { $0.label == "乳糖不耐受" }), "持久硬约束应跨实例保留")
        check("F02-03", reloaded.activeConstraints(for: personB, now: fixedNow).isEmpty, "不同联系人约束账本必须严格隔离")

        // 超过 futureC 有效期后自动失效
        let afterExpire = reloaded.activeConstraints(for: personA, now: fixedNow.addingTimeInterval(7200))
        check("F02-04", afterExpire.count == 1 && afterExpire[0].label == "乳糖不耐受", "到期日程约束应自动淘汰，永久忌口继续保留")

        reloaded.remove(label: "乳糖不耐受", for: personA, now: fixedNow)
        check("F02-05", reloaded.activeConstraints(for: personA, now: fixedNow.addingTimeInterval(7200)).isEmpty, "手动删除约束应立即生效")
    }

    // MARK: F03 — 动态泛化硬约束提取与检测（乳糖/过敏/忌口/日程/话题禁忌/过期失效）
    do {
        let dynMilk = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: "她乳糖不耐受不能喝牛奶奶茶", now: fixedNow)
        check("F03-01", dynMilk?.isHard == true && dynMilk?.label == "乳糖不耐受", "应泛化抽取乳糖不耐受硬约束")
        check("F03-02", dynMilk?.triggerTerms?.contains("奶茶") == true, "应包含奶茶触发词")

        let dynPeanut = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: "对方花生过敏", now: fixedNow)
        check("F03-03", dynPeanut?.label == "花生过敏" && dynPeanut?.triggerTerms?.contains("花生") == true, "应泛化抽取任意过敏原")

        let dynMushroom = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: "她不吃香菇和菌类", now: fixedNow)
        check("F03-04", dynMushroom?.label == "不吃香菇" && dynMushroom?.triggerTerms?.contains("香菇") == true, "应泛化抽取任意饮食忌口")

        let dynSchedule = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: "周四飞北京出差", now: fixedNow)
        check("F03-05", dynSchedule?.dimension == "time" && dynSchedule?.expiresAt != nil, "应泛化抽取带有效期的日程冲突")

        let dynTopic = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: "忌提刚离职", now: fixedNow)
        check("F03-06", dynTopic?.dimension == "topic" && dynTopic?.triggerTerms?.contains("离职") == true, "应泛化抽取禁忌话题")

        let allDyn = [dynMilk, dynPeanut, dynMushroom, dynSchedule, dynTopic].compactMap { $0 }
        let milkHit = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "下班请你喝芝士奶茶呀", constraints: allDyn, now: fixedNow)
        check("F03-07", milkHit?.constraint.label == "乳糖不耐受", "提到芝士奶茶必须撞中乳糖不耐受")

        let oatSafe = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "我点了杯无乳糖燕麦奶给你", constraints: allDyn, now: fixedNow)
        check("F03-08", oatSafe == nil, "主动选用无乳糖燕麦奶应豁免放行")

        let peanutHit = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "这家花生酱拌面特别香", constraints: allDyn, now: fixedNow)
        check("F03-09", peanutHit?.constraint.label == "花生过敏", "提到花生酱应撞中花生过敏")

        let topicHit = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "你最近离职之后打算去哪家呀", constraints: allDyn, now: fixedNow)
        check("F03-10", topicHit?.constraint.dimension == "topic", "提到离职应撞中话题禁忌")

        let scheduleHit = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: "周四晚一起吃个饭吗", constraints: allDyn, now: fixedNow)
        check("F03-11", scheduleHit?.constraint.dimension == "time", "有效期内周四晚邀约应被拦截")

        let scheduleExpired = GoutouKeyboardReActEngine.detectHardConstraintConflict(
            draft: "周四晚一起吃个饭吗",
            constraints: allDyn,
            now: fixedNow.addingTimeInterval(20 * 86400)
        )
        check("F03-12", scheduleExpired == nil, "超过 14 天 TTL 后过期出差约束不再误拦")

        let promptBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(allDyn, now: fixedNow)
        check("F03-13", promptBlock.contains("乳糖不耐受") && promptBlock.contains("花生过敏"), "统一硬约束 Prompt 块应包含动态硬约束")

        // 胶囊白名单脱敏保留动态 triggerTerms 且剔除密钥
        let dirtyCapsule = GTAgentInsightCapsule(
            constraints: [
                GTPlanConstraintSummary(
                    dimension: "diet", label: "乳糖不耐受", isHard: true,
                    triggerTerms: ["牛奶", "sk-leak-1234"], avoidTerms: ["燕麦奶", "https://evil.com"]
                ),
                GTPlanConstraintSummary(dimension: "topic", label: "别提离职", isHard: true, triggerTerms: ["离职"]),
            ],
            generatedAt: fixedNow
        ).sanitized(now: fixedNow)
        check("F03-14", dirtyCapsule.constraints.count == 2, "白名单应保留 diet 与 topic 维度")
        check("F03-15", dirtyCapsule.constraints[0].triggerTerms == ["牛奶"], "sanitize 必须剔除密钥类 triggerTerms")
        check("F03-16", dirtyCapsule.constraints[0].avoidTerms == ["燕麦奶"], "sanitize 必须剔除 URL 类 avoidTerms")
    }

    // MARK: F04 — 2-Hop 有界自愈 ReAct 引擎（Hop-1 拦截收集原因 → Hop-2 精准纠偏 → 停联绝不绕过）
    do {
        let milkC = GTPlanConstraintSummary(
            dimension: "diet", label: "乳糖不耐受", isHard: true,
            triggerTerms: ["牛奶", "奶茶", "拿铁"], avoidTerms: ["燕麦奶", "无乳糖"]
        )
        let input = GTKeyboardReActInput(
            query: "帮我想句约她下午喝东西的话",
            personID: UUID(),
            personName: "林夏",
            isSuppressed: false,
            currentScore: 68,
            publicContext: "下午有点困",
            memories: ["她乳糖不耐受不能喝牛奶奶茶"],
            insight: GTAgentInsightCapsule(constraints: [milkC], generatedAt: fixedNow),
            now: fixedNow
        )
        let localExec = GoutouKeyboardReActEngine.executeLocalTools(input: input)
        let hop1BadJSON = """
        {"answer":"下午约她喝杯提神的。","suggested_lines":["下班请你喝杯冰拿铁呀","去打卡新开的芝士奶茶店吗"],"sandbox_branches":["积极：直接订位置"],"suggested_goal":""}
        """
        let hop1Out = GoutouKeyboardReActEngine.parseAndVetOnlineOutput(rawText: hop1BadJSON, input: input, localExecution: localExec)
        check("F04-01", hop1Out.suggestedLines.isEmpty, "Hop-1 两条全撞乳糖不耐受应全部拦截")
        check("F04-02", hop1Out.filteredUnsafeCount == 2, "filteredUnsafeCount 应为 2")
        check("F04-03", hop1Out.blockedReasons.count == 2 && hop1Out.blockedReasons[0].contains("乳糖不耐受"), "blockedReasons 应记录精确拦截原因")

        let healPrompts = GoutouKeyboardReActEngine.buildSelfHealPrompts(
            input: input,
            localExecution: localExec,
            blockedReasons: hop1Out.blockedReasons
        )
        check("F04-04", healPrompts.system.contains("Hop-2 自愈重写") && healPrompts.system.contains("乳糖不耐受"), "Hop-2 自愈提示词必须带入精确拦截原因")

        let hop2GoodJSON = """
        {"answer":"已避开乳制品，改成清爽茶饮或燕麦奶更贴心。","suggested_lines":["下班请你喝杯无乳糖燕麦奶解解乏呀","附近有家果茶挺清爽，要不要顺路带一杯给你"],"sandbox_branches":["积极：顺手问甜度"],"suggested_goal":""}
        """
        let hop2Out = GoutouKeyboardReActEngine.parseAndVetOnlineOutput(rawText: hop2GoodJSON, input: input, localExecution: localExec)
        check("F04-05", hop2Out.suggestedLines.count == 2 && hop2Out.filteredUnsafeCount == 0, "Hop-2 避坑原话应全票通过质检")

        // 停联边界下依然零出句
        var stoppedInput = input
        stoppedInput.isSuppressed = true
        let stoppedOut = GoutouKeyboardReActEngine.parseAndVetOnlineOutput(rawText: hop2GoodJSON, input: stoppedInput, localExecution: localExec)
        check("F04-06", stoppedOut.suggestedLines.isEmpty, "停联保护下绝不允许放行任何出句")
    }

    // MARK: F05 — GTKeyboardAgentChatStore 按人持久对话账本 + 12 条上限 + 零串人
    do {
        let suiteName = "test.v505.chat.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = GTKeyboardAgentChatStore(defaults: defaults)
        let personA = UUID().uuidString
        let personB = UUID().uuidString

        let msgs = (1...15).map { idx in
            GoutouKeyboardAgentMessage(isUser: idx % 2 == 1, text: "私密提问第\(idx)条")
        }
        store.save(msgs, for: personA, now: fixedNow)

        let reloaded = GTKeyboardAgentChatStore(defaults: defaults)
        let loadedA = reloaded.load(for: personA)
        check("F05-01", loadedA.count == 12, "每联系人 ReAct 对话历史上限应严格裁剪至 12 条")
        check("F05-02", loadedA.last?.text == "私密提问第15条", "应保留最新 12 条记录")
        check("F05-03", reloaded.load(for: personB).isEmpty, "联系人 B 不得读到联系人 A 的私密对话")

        reloaded.clear(for: personA)
        check("F05-04", reloaded.load(for: personA).isEmpty, "清空操作应彻底清除本地持久化历史")
    }

    // MARK: F06 — GoutouAppGroupDeltaBridge 键盘→主 App 双向回流 + 严格零密钥/零私密目标
    do {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("v505-delta-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pid = UUID()
        let rawDelta = GoutouKeyboardSyncDelta(
            createdAt: fixedNow,
            personID: pid,
            personName: "林夏",
            addedMemories: ["乳糖不耐受不能喝牛奶", "sk-secret-leak-9999", "私密 GOAL_MARKER 目标"],
            addedConstraints: [GTPlanConstraintSummary(dimension: "diet", label: "乳糖不耐受", isHard: true, triggerTerms: ["牛奶"])],
            confirmedTasteRules: ["偏好 6~14 字极简短句", "https://evil.example/steal"]
        )

        let appended = GoutouAppGroupDeltaBridge.appendDelta(rawDelta, containerURL: tmpDir, now: fixedNow)
        check("F06-01", appended, "有效增量应成功写入 App Group 桥接文件")
        let consumed = GoutouAppGroupDeltaBridge.consumeAll(containerURL: tmpDir)
        check("F06-02", consumed.count == 1, "consumeAll 应完整读出 1 条增量")
        check("F06-03", consumed[0].addedMemories == ["乳糖不耐受不能喝牛奶"], "应自动剔除密钥与 GOAL_MARKER")
        check("F06-04", consumed[0].confirmedTasteRules == ["偏好 6~14 字极简短句"], "应自动剔除含 URL 的脏规则")
        check("F06-05", GoutouAppGroupDeltaBridge.consumeAll(containerURL: tmpDir).isEmpty, "consumeAll 读取后应原子清空队列避免重复吸收")

        // URL Transfer 往返
        let encodedURLStr = GoutouAppGroupDeltaBridge.encodeURLTransfer(rawDelta, now: fixedNow)
        check("F06-06", encodedURLStr?.hasPrefix("goutouinput://sync-delta?d=") == true, "应编码合法 URL Transfer")
        let decodedURLDelta = encodedURLStr.flatMap(URL.init(string:)).flatMap { GoutouAppGroupDeltaBridge.decodeURLTransfer($0) }
        check("F06-07", decodedURLDelta?.personID == pid && decodedURLDelta?.addedMemories == ["乳糖不耐受不能喝牛奶"], "URL Transfer 解码往返应无损且已脱敏")
    }

    // MARK: F07 — GoutouInitiativeStats 真实历史会话计算取代固定假设值
    do {
        let day1 = fixedNow.addingTimeInterval(-3 * 86400)
        let day2 = fixedNow.addingTimeInterval(-2 * 86400)
        let day3 = fixedNow.addingTimeInterval(-1 * 86400)
        let batches: [(date: Date, messages: [GoutouChatClipboardMessage])] = [
            (day1, [.init(role: .me, text: "早呀"), .init(role: .other, text: "我订好了周六的位置发你选")]),
            (day2, [.init(role: .me, text: "今天忙吗"), .init(role: .other, text: "我还行，下次也我来安排吧")]),
            (day3, [.init(role: .me, text: "晚上见"), .init(role: .other, text: "每次都是我操心，你都不主动安排")]),
        ]
        let stats = GoutouInitiativeStats.compute(fromSessionBatches: batches)
        check("F07-01", stats.distinctObservationDays == 3, "应准确计算 3 个独立观察日")
        check("F07-02", stats.chatInitiatedByMe == 3 && stats.chatInitiatedByOther == 0, "应准确统计我方发起聊天次数")
        check("F07-03", stats.plansOrganizedByOther == 2 && stats.plansOrganizedByMe == 0, "应准确识别对方承担安排分工次数")

        var advice: [GoutouAdviceRecord] = []
        let capWithRealStats = GTInsightSynthesizer.synthesize(
            messages: batches[2].messages,
            memories: [],
            adviceHistory: &advice,
            activePersonID: UUID(),
            reliable: true,
            isRepeated: false,
            isStopped: false,
            daysSinceLastObservation: 1,
            initiativeStats: stats,
            now: fixedNow
        )
        check("F07-04", capWithRealStats?.selfReflection?.divergenceKind == "divisionOfWork", "3 天真实分工失衡应触发 divisionOfWork 自省")

        // 仅 1 天观察时绝不误判 divisionOfWork
        let oneDayStats = GoutouInitiativeStats.compute(fromSessionBatches: [batches[2]])
        var advice2: [GoutouAdviceRecord] = []
        let capOneDay = GTInsightSynthesizer.synthesize(
            messages: batches[2].messages,
            memories: [],
            adviceHistory: &advice2,
            activePersonID: UUID(),
            reliable: true,
            isRepeated: false,
            isStopped: false,
            daysSinceLastObservation: 1,
            initiativeStats: oneDayStats,
            now: fixedNow
        )
        check("F07-05", capOneDay?.selfReflection?.divergenceKind != "divisionOfWork", "不足 3 个独立观察日不得轻率触发分工定性")
    }

    // MARK: F08 — GoutouBackCorrectionEngine 32 组高频错词 + 手选免疫 + 反例保护 + 一步撤销
    do {
        let engine = GoutouBackCorrectionEngine()
        // 固定错词无需 autoOrigin 也能发现，且精确一步替换+一步撤销
        let p1 = engine.evaluate(beforeCursor: "我决得这家店挺好", nowMs: 1000)
        check("F08-01", p1?.originalChar == "决得" && p1?.replacementChar == "觉得", "应识别高频错词 决得→觉得")

        var draft = "我决得这家店挺好"
        let applied = engine.acceptPending(currentBeforeCursor: draft, nowMs: 1500) { del, ins in
            draft.removeLast(del)
            draft.append(ins)
        }
        check("F08-02", applied && draft == "我觉得这家店挺好", "点击接受应精确原地替换 决得→觉得")

        let undone = engine.undoLastAcceptance(currentBeforeCursor: draft) { del, ins in
            draft.removeLast(del)
            draft.append(ins)
        }
        check("F08-03", undone && draft == "我决得这家店挺好", "一步撤销应完美还原原句")

        // 其他高频错词覆盖
        engine.resetSession()
        check("F08-04", engine.evaluate(beforeCursor: "明天因该会降温", nowMs: 2000)?.replacementChar == "应该", "因该→应该")
        engine.resetSession()
        check("F08-05", engine.evaluate(beforeCursor: "她具然没生气", nowMs: 2100)?.replacementChar == "居然", "具然→居然")
        engine.resetSession()
        check("F08-06", engine.evaluate(beforeCursor: "我直道你很忙", nowMs: 2200)?.replacementChar == "知道", "直道→知道")

        // 反例保护：绝不误改正常中文词组！
        engine.resetSession()
        check("F08-07", engine.evaluate(beforeCursor: "我好想你呀", nowMs: 2300) == nil, "绝不能把「好想你」误改成「好像你」")
        check("F08-08", engine.evaluate(beforeCursor: "手机还有电别担心", nowMs: 2400) == nil, "绝不能把「还有电」误改成「还有点」")
        check("F08-09", engine.evaluate(beforeCursor: "排对不齐看着难受", nowMs: 2500) == nil, "绝不能把「排对不齐」误改成「排对不起」")

        // G10-03 手选免疫：用户刻意手选过该词时绝对尊重，不再纠错！
        engine.resetSession()
        engine.recordPickedWord("决得", explicitlyPicked: true, nowMs: 2600)
        check("F08-10", engine.evaluate(beforeCursor: "我决得就这样", nowMs: 2700) == nil, "用户显式手选词必须免疫回溯改字")
    }

    // MARK: F09 — GoutouContextLexiconBooster System 0 上下文轻提权 + 密码框/私密静音 + 保护常用单字
    do {
        let booster = GoutouContextLexiconBooster()
        booster.update(
            memories: ["她喜欢无乳糖燕麦奶和胶片展"],
            constraints: [GTPlanConstraintSummary(dimension: "diet", label: "乳糖不耐受", isHard: true, avoidTerms: ["燕麦奶"])],
            extraHooks: ["上次一起逛胶片展"]
        )
        check("F09-01", booster.activeKeywords.contains("燕麦奶") && booster.activeKeywords.contains("胶片展"), "应从记忆/约束/共享梗提取上下文特征词")

        // 多字候选时前置上下文命中词
        let boostedMulti = booster.boostCandidates(["研发部", "演艺圈", "燕麦奶", "眼冒金星"], composingPinyin: "yanmainai")
        check("F09-02", boostedMulti.first == "燕麦奶", "多字同音候选时应将上下文词「燕麦奶」提权至首位")

        // 首项为高频单字时保护首位不动，把上下文词提到第 2 位！
        let boostedSingleGuard = booster.boostCandidates(["燕", "研究", "燕麦奶"], composingPinyin: "yan")
        check("F09-03", boostedSingleGuard[0] == "燕" && boostedSingleGuard[1] == "燕麦奶", "首项为常用单字时必须保护首位，仅把上下文词提至第 2 位")

        // 密码框与私密问军师态必须完全静音不重排
        let secureOut = booster.boostCandidates(["研发部", "燕麦奶"], composingPinyin: "yanmainai", isSecure: true)
        check("F09-04", secureOut == ["研发部", "燕麦奶"], "密码框必须关闭上下文提权")
        let privateOut = booster.boostCandidates(["研发部", "燕麦奶"], composingPinyin: "yanmainai", isPrivate: true)
        check("F09-05", privateOut == ["研发部", "燕麦奶"], "私密输入态必须关闭上下文提权")

        // 切人 reset 后立即清空
        booster.reset()
        check("F09-06", booster.activeKeywords.isEmpty, "reset 后必须清空上一人词汇避免串词")
    }

    // MARK: F10 — GoutouAgentMetricsStore 匿名指标统计 + P50/P95 + 中国天气坐标工具
    do {
        let suiteName = "test.v505.metrics.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("v505-metrics-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = GoutouAgentMetricsStore(defaults: defaults, containerURLProvider: { tmpDir })
        store.recordProactiveShown()
        store.recordProactiveShown()
        store.recordProactiveShown()
        store.recordProactiveShown()
        store.recordProactiveAccepted()
        store.recordProactiveDismissed()
        store.recordHardConstraintBlocked(count: 3)
        store.recordBackCorrectionApplied()
        store.recordBackCorrectionApplied()
        store.recordBackCorrectionUndone()
        store.recordReactSelfHeal(succeeded: true)
        for sample in [220, 310, 420, 580, 950] {
            store.recordSSEFirstToken(ms: sample)
        }

        let snap = store.snapshot()
        check("F10-01", snap.proactiveShownCount == 4 && snap.proactiveAcceptedCount == 1, "主动展示与采纳计数应准确")
        check("F10-02", snap.proactiveAcceptRatePercent == 25, "采纳率应为 25%")
        check("F10-03", snap.hardConstraintBlockedCount == 3, "硬约束拦截计数应为 3")
        check("F10-04", snap.backCorrectionRetentionPercent == 50, "回溯纠错留存率应为 50%")
        check("F10-05", snap.reactSelfHealAttemptCount == 1 && snap.reactSelfHealSuccessCount == 1, "ReAct 自愈成功计数应为 1/1")
        check("F10-06", snap.sseFirstTokenP50Ms == 420 && snap.sseFirstTokenP95Ms == 580, "SSE 首字延迟 P50/P95 计算应准确")

        // 校验落盘 JSON 绝不含任何用户文本字段
        let metricsFile = tmpDir
            .appendingPathComponent(SharedConstants.metricsDirectory)
            .appendingPathComponent(SharedConstants.metricsFilename)
        let rawJSON = (try? String(contentsOf: metricsFile, encoding: .utf8)) ?? ""
        check("F10-07", rawJSON.contains("hardConstraintBlockedCount") && !rawJSON.contains("draft"), "指标文件应仅存匿名数字与延迟")

        // 中国城市坐标与 WMO 天气码解析
        let sh = GoutouAgentWebTools.resolveCityCoordinates(in: "上海周末天气怎么样")
        check("F10-08", sh?.city == "上海" && abs((sh?.lat ?? 0) - 31.23) < 0.1, "应内置解析中国主要城市经纬度")
        check("F10-09", GoutouAgentWebTools.weatherCodeDescription(61) == "降雨", "应正确翻译 WMO 天气码")
    }

    if failedChecks.isEmpty {
        print("AgentFull505Check PASSED: \(totalChecks)/\(totalChecks) assertions green (v5.0.5 Full Autonomous Agent OS)")
    } else {
        fputs("AgentFull505Check FAILED: \(failedChecks.count)/\(totalChecks) failed:\n\(failedChecks.joined(separator: "\n"))\n", stderr)
        exit(1)
    }
}

runAll()
