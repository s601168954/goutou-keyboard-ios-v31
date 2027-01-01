import Foundation
import UIKit
import XCTest

/// Exercise the serialized, no-App-Group path. Do not access a real pasteboard or credentials.
final class AgentSessionBridgeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testVenueHintWaitsForPauseAndChecksContactAndEvidenceLifetime() throws {
        let suite = "test.draft.advice.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID(), session = UUID()
        let signal = GTAgentSignal(kind: .changePlace, token: "aaaaaaaa11111111", previous: nil,
                                   reliable: true, repeated: false, score: nil)
        var advisor = GoutouDraftAdvisor(defaults: defaults)
        advisor.update(signal, for: a, expiresAt: now.addingTimeInterval(10), now: now)
        advisor.didEdit(sessionID: session, now: now)
        func review(_ person: UUID, at seconds: Double, _ draft: String = "那改天吧") -> GoutouWhisperCue {
            advisor.review(draft: draft, owner: person, sessionID: session, revision: 1,
                           fallback: .silent, now: now.addingTimeInterval(seconds))
        }
        XCTAssertEqual(review(a, at: 0.85), .silent)
        XCTAssertEqual(review(b, at: 1), .silent)
        XCTAssertEqual(review(a, at: 1, "不用改天，换一家吧"), .silent)
        guard case .riskAlert = review(a, at: 1) else { return XCTFail("Missing scope conflict") }
        advisor.dismiss(now: now.addingTimeInterval(1.2))
        XCTAssertEqual(review(a, at: 2), .silent)
        advisor = GoutouDraftAdvisor(defaults: defaults)
        advisor.update(signal, for: a, expiresAt: now.addingTimeInterval(10), now: now)
        advisor.didEdit(sessionID: session, now: now)
        XCTAssertEqual(review(a, at: 3), .silent)
        XCTAssertEqual(review(a, at: 11), .silent)
    }

    private func makePayload(person: UUID, revision: UInt64, signal: GTAgentSignal) -> GoutouBridgePayload {
        var packet = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(
                personName: "同名测试", analysis: "", tone: "", replies: ["OK"],
                messages: [.init(role: .me, text: "HISTORY_MARKER")],
                generatedAt: now, fingerprint: "demo"
            ),
            prefs: nil, config: GoutouBridgeConfigSnapshot(
                baseURL: "https://example.invalid", model: "example", apiKey: "SECRET_MARKER"
            ),
            activePersonName: "同名测试", activePersonMemories: ["MEMORY_MARKER"],
            activePersonID: person, eventID: UUID(), issuedAt: now,
            expiresAt: now.addingTimeInterval(300), sessionRef: person,
            revision: revision, decision: signal.kind == .stop ? .hold : .offer
        )
        packet.agentSignal = signal
        return packet
    }

    private func roundTrip(_ input: GoutouBridgePayload) throws -> GoutouBridgePayload {
        let text = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(input, now: now))
        XCTAssertLessThanOrEqual(text.utf8.count, 8192)
        let body = try XCTUnwrap(Data(base64Encoded: String(text.dropFirst(5))))
        let uti = try XCTUnwrap(GoutouSmartBridge.fitPasteboardCapsule(input, asTextTransfer: false, now: now))
        let result = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(text, now: now))
        let other = try XCTUnwrap(GoutouSmartBridge.decodeUntrustedPasteboardData(uti.encodedData, now: now))
        XCTAssertEqual(other.eventID, result.eventID)
        XCTAssertEqual(result.eventID, input.eventID)
        XCTAssertEqual(result.activePersonID, input.activePersonID)
        XCTAssertEqual(result.fromUntrustedPasteboard, true)
        XCTAssertEqual(other.agentSignal, result.agentSignal)
        XCTAssertEqual(result.agentSignal?.kind, input.agentSignal?.kind)
        XCTAssertEqual(result.agentSignal?.token, input.agentSignal?.token)
        XCTAssertNil(GoutouSmartBridge.decodeTextTransfer(text, now: now.addingTimeInterval(301)))
        for data in [body, uti.encodedData] {
            let json = String(decoding: data, as: UTF8.self)
            for marker in ["HISTORY_MARKER", "SECRET_MARKER", "MEMORY_MARKER", "GOAL_MARKER", "example.invalid"] {
                XCTAssertFalse(json.contains(marker))
            }
        }
        return result
    }

    func testReplanAcrossBridgeThenStopWithoutMixingPeople() throws {
        let suite = "test.turn.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID()
        var local = GTGoalSession(defaults: defaults)
        local.bind(a)
        local.propose("帮我跟进周六晚饭，我来找店 GOAL_MARKER")
        local.perform(.accept)
        XCTAssertNotNil(local.card)

        let messages: [GoutouChatClipboardMessage] = [
            .init(role: .me, text: "周六晚上七点见？"),
            .init(role: .other, text: "好"),
            .init(role: .me, text: "去那家火锅店？")
        ]
        let changed = messages + [.init(role: .other, text: "那家店人太多，换一家吧")]
        let move = GTSignalBuilder.make(previous: messages, current: changed, reliable: true, score: 42)
        XCTAssertEqual(move.kind, .changePlace)
        let received = try roundTrip(makePayload(person: a, revision: 12, signal: move))
        XCTAssertTrue(GoutouSmartBridge.shouldAccept(received, defaults: defaults, now: now))
        GoutouSmartBridge.recordAccepted(received, defaults: defaults, now: now)
        XCTAssertFalse(GoutouSmartBridge.shouldAccept(received, defaults: defaults, now: now))
        local.observe(try XCTUnwrap(received.agentSignal))
        XCTAssertTrue(local.card?.actions.contains(.accept) == true)
        local.perform(.accept)
        let saved = try XCTUnwrap(local.card)

        let newContact = try roundTrip(makePayload(person: b, revision: 1, signal: move))
        XCTAssertTrue(GoutouSmartBridge.shouldAccept(newContact, defaults: defaults, now: now))
        let old = try roundTrip(makePayload(person: a, revision: 11, signal: move))
        XCTAssertFalse(GoutouSmartBridge.shouldAccept(old, defaults: defaults, now: now))
        var restored = GTGoalSession(defaults: defaults)
        restored.bind(b)
        XCTAssertNil(restored.card)
        restored.bind(a)
        XCTAssertEqual(restored.card?.title, saved.title)
        restored.observe(move)
        XCTAssertFalse(restored.card?.actions.contains(.accept) == true)

        let end = changed + [.init(role: .other, text: "以后别再联系我了行吗？")]
        let stop = GTSignalBuilder.make(previous: changed, current: end, reliable: true, score: nil)
        XCTAssertEqual(stop.kind, .stop)
        let paused = try roundTrip(makePayload(person: a, revision: 13, signal: stop))
        XCTAssertTrue(paused.smartReply?.replies.isEmpty ?? true)
        restored.observe(try XCTUnwrap(paused.agentSignal))
        XCTAssertTrue(restored.suppressReplies)
        restored.bind(b)
        XCTAssertFalse(restored.suppressReplies)
    }

    func testLocalConfigKeychainFailurePreservesOldConfigAndNeverFallsBackToPlaintext() throws {
        let savedRaw = UserDefaults.standard.data(forKey: GoutouConfig.storageKey)
        let savedBackend = GoutouConfig.keychainBackend
        defer {
            GoutouConfig.keychainBackend = savedBackend
            if let savedRaw {
                UserDefaults.standard.set(savedRaw, forKey: GoutouConfig.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: GoutouConfig.storageKey)
            }
        }

        var keychainStore: String? = nil
        var allowWrite = true
        var deleteCount = 0
        GoutouConfig.keychainBackend = GoutouConfig.KeychainBackend(
            write: { secret in
                guard allowWrite else { return false }
                keychainStore = secret
                return true
            },
            read: { keychainStore },
            delete: {
                deleteCount += 1
                keychainStore = nil
                return true
            }
        )

        let first = GoutouConfig(baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat", apiKey: "sk-live-secret-1111")
        XCTAssertTrue(first.save(to: .standard))
        let storedData = try XCTUnwrap(UserDefaults.standard.data(forKey: GoutouConfig.storageKey))
        let storedText = String(decoding: storedData, as: UTF8.self)
        XCTAssertFalse(storedText.contains("sk-live-secret-1111"), "UserDefaults.standard 绝不能存明文 API Key")
        XCTAssertEqual(GoutouConfig.load(from: .standard)?.apiKey, "sk-live-secret-1111")

        // 模拟 Keychain 写入失败：返回 false，旧配置与旧密钥必须完整保留，绝不回落明文
        allowWrite = false
        let second = GoutouConfig(baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini", apiKey: "sk-new-secret-2222")
        XCTAssertFalse(second.save(to: .standard))
        let afterFailData = try XCTUnwrap(UserDefaults.standard.data(forKey: GoutouConfig.storageKey))
        XCTAssertFalse(String(decoding: afterFailData, as: UTF8.self).contains("sk-new-secret-2222"))
        let loadedAfterFail = try XCTUnwrap(GoutouConfig.load(from: .standard))
        XCTAssertEqual(loadedAfterFail.model, "deepseek-chat")
        XCTAssertEqual(loadedAfterFail.apiKey, "sk-live-secret-1111")

        // 切换无密钥服务（如 Ollama）：应清理旧 Keychain 密钥且不沿用旧 Key
        allowWrite = true
        let keyless = GoutouConfig(baseURL: "http://127.0.0.1:11434/v1", model: "qwen2.5", apiKey: "")
        XCTAssertTrue(keyless.save(to: .standard))
        XCTAssertGreaterThanOrEqual(deleteCount, 1)
        XCTAssertNil(keychainStore)
        let loadedKeyless = try XCTUnwrap(GoutouConfig.load(from: .standard))
        XCTAssertEqual(loadedKeyless.model, "qwen2.5")
        XCTAssertEqual(loadedKeyless.apiKey, "")
    }

    @MainActor
    func testLocalConfigEditorManualPasteMaskingRejectsBundleAndKeylessFlow() throws {
        let editor = GoutouLocalConfigEditorView(frame: CGRect(x: 0, y: 0, width: 390, height: 320))
        var clipboardReads = 0
        var clipboardContent: String? = nil
        editor.clipboardReader = {
            clipboardReads += 1
            return clipboardContent
        }
        var confirmed: [GoutouConfig] = []
        var cancelled = 0
        editor.onConfirm = { confirmed.append($0) }
        editor.onCancel = { cancelled += 1 }
        editor.layoutIfNeeded()

        func allViews(in root: UIView) -> [UIView] {
            [root] + root.subviews.flatMap { allViews(in: $0) }
        }
        func tapID(_ id: String) throws {
            let btn = try XCTUnwrap(
                allViews(in: editor).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == id },
                "Missing button \(id)"
            )
            btn.sendActions(for: .touchUpInside)
            editor.layoutIfNeeded()
        }

        // 渲染阶段绝不自动读剪贴板
        XCTAssertEqual(clipboardReads, 0)

        // 拒绝整包配置文本与 GTB1 桥接载荷
        clipboardContent = "\(GoutouConfig.marker)\nbase=https://x\nmodel=m\nkey=k"
        try tapID("localConfig.pasteEndpoint")
        XCTAssertEqual(clipboardReads, 1)
        clipboardContent = "GTB1:eyJ2ZXJzaW9uIjoyfQ=="
        try tapID("localConfig.pasteKey")
        XCTAssertEqual(clipboardReads, 2)

        // 逐项手动粘贴有效地址、模型与密钥；密钥全程遮挡不得出现在任何 UILabel 中
        clipboardContent = "https://api.custom-example.invalid/v1"
        try tapID("localConfig.pasteEndpoint")
        clipboardContent = "custom-test-model-v503"
        try tapID("localConfig.pasteModel")
        clipboardContent = "sk-editor-secret-9999"
        try tapID("localConfig.pasteKey")

        let allLabelText = allViews(in: editor).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertFalse(allLabelText.contains("sk-editor-secret-9999"), "API Key 绝不可在界面明文回显")
        XCTAssertTrue(allLabelText.contains("••••••••"))

        // 确认保存并清空草稿
        try tapID("localConfig.confirm")
        XCTAssertEqual(confirmed.count, 1)
        XCTAssertEqual(confirmed[0].baseURL, "https://api.custom-example.invalid/v1")
        XCTAssertEqual(confirmed[0].model, "custom-test-model-v503")
        XCTAssertEqual(confirmed[0].apiKey, "sk-editor-secret-9999")
        let afterConfirmLabels = allViews(in: editor).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertFalse(afterConfirmLabels.contains("https://api.custom-example.invalid/v1"), "确认后应清空地址草稿")
        XCTAssertFalse(afterConfirmLabels.contains("custom-test-model-v503"), "确认后应清空模型草稿")
        XCTAssertFalse(afterConfirmLabels.contains("sk-editor-secret-9999"), "确认后绝不可残留密钥")
        XCTAssertFalse(afterConfirmLabels.contains("••••••••"), "确认后应重置密钥遮挡状态")

        // 无密钥服务（Ollama）+ 取消清空流程
        try tapID("localConfig.toggleKeyless")
        clipboardContent = "http://127.0.0.1:11434/v1"
        try tapID("localConfig.pasteEndpoint")
        clipboardContent = "qwen2.5:7b"
        try tapID("localConfig.pasteModel")
        try tapID("localConfig.cancel")
        XCTAssertEqual(cancelled, 1)
        XCTAssertEqual(confirmed.count, 1)
    }

    func testClipboardHistoryBlocksSecretsAndBridgeTokens() {
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("GTB1:abc123"))
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("\(GoutouConfig.marker)\nbase=https://a\nmodel=m\nkey=k"))
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("sk-proj-1234567890abcdef"))
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("Bearer eyJhbGciOiJIUzI1NiJ9"))
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("AbCdEfGhIjKlMnOpQrStUvWxYz012345"))
        XCTAssertTrue(WeTypeClipboardHistory.isReserved("my-custom-key", configuredKey: "my-custom-key"))
        XCTAssertFalse(WeTypeClipboardHistory.isReserved("周六晚上七点去吃火锅吗"))
        XCTAssertFalse(WeTypeClipboardHistory.isReserved("OK"))
    }

    func testV504DraftAdvisorHardConstraintC05ReflectionAndNaturalQuiet() throws {
        let suite = "test.v504.advisor.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let personA = UUID()
        let personB = UUID()
        let session = UUID()
        var advisor = GoutouDraftAdvisor(defaults: defaults)
        let insight = GTAgentInsightCapsule(
            subtextIntent: .logisticFriction,
            constraints: [
                GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
                GTPlanConstraintSummary(dimension: "time", label: "周五晚不行", isHard: true),
            ],
            selfReflection: GTSelfReflectionAlert(
                reason: "连续降温后对方疑心你冷淡",
                retractedCount: 2,
                divergenceKind: "adviceRetracted",
                adjustmentHint: "切回自然暖口吻"
            ),
            generatedAt: now
        )
        advisor.updateInsight(insight, for: personA, expiresAt: now.addingTimeInterval(60), now: now)
        advisor.didEdit(sessionID: session, now: now)

        // 1. 撞硬约束「不吃辣」：必须拦截为 P3 .riskAlert，且跨人 B 绝不串扰
        let spicyCue = advisor.review(draft: "今晚去吃川菜麻辣火锅", owner: personA, sessionID: session, revision: 1, fallback: .silent, now: now.addingTimeInterval(1.0))
        if case .riskAlert(let badge, _, _) = spicyCue {
            XCTAssertTrue(badge.contains("不吃辣"), "应提示撞到硬条件不吃辣")
        } else {
            XCTFail("应触发不吃辣硬约束拦截")
        }
        let otherPersonCue = advisor.review(draft: "今晚去吃川菜麻辣火锅", owner: personB, sessionID: session, revision: 2, fallback: .silent, now: now.addingTimeInterval(1.2))
        XCTAssertEqual(otherPersonCue, .silent, "不同联系人绝不串扰硬约束")

        // 2. 主动避开不辣 → 静默放行
        let safeSoupCue = advisor.review(draft: "我挑了家不辣的清汤锅", owner: personA, sessionID: session, revision: 3, fallback: .silent, now: now.addingTimeInterval(1.5))
        XCTAssertEqual(safeSoupCue, .silent)

        // 3. C05 拆条第二段未证实发出时反问 → 必须拦截
        let c05Cue = advisor.review(draft: "我不都说过了吗", owner: personA, sessionID: session, revision: 4, fallback: .silent, now: now.addingTimeInterval(2.0), hasUnconfirmedSecondPart: true)
        if case .riskAlert(let badge, _, _) = c05Cue {
            XCTAssertTrue(badge.contains("第二段"), "C05 应提示未见第二段发出证据")
        } else {
            XCTFail("C05 应拦截未确认第二段的反问")
        }

        // 4. 自省态下打冷淡敷衍句「随便」 → 在独立噪音预算窗口下必须拦住防止二次误会
        let reflSuite = "test.v504.advisor.refl.\(UUID().uuidString)"
        let reflDefaults = try XCTUnwrap(UserDefaults(suiteName: reflSuite))
        defer { reflDefaults.removePersistentDomain(forName: reflSuite) }
        var reflAdvisor = GoutouDraftAdvisor(defaults: reflDefaults)
        reflAdvisor.updateInsight(insight, for: personA, expiresAt: now.addingTimeInterval(60), now: now)
        reflAdvisor.didEdit(sessionID: session, now: now)
        let coldCue = reflAdvisor.review(draft: "随便", owner: personA, sessionID: session, revision: 5, fallback: .silent, now: now.addingTimeInterval(2.5))
        if case .riskAlert(let badge, _, _) = coldCue {
            XCTAssertTrue(badge.contains("降温"), "自省态下应提示避免过冷敷衍")
        } else {
            XCTFail("自省态下应拦截过冷敷衍句")
        }

        // 5. C08 优质自然长原话 → 压制被动 ghostContinue 保持安静
        let goodOriginal = "周六晚上七点我先订一家清淡安静的小馆子，你下班直接过来就行"
        let quietCue = reflAdvisor.review(
            draft: goodOriginal,
            owner: personA,
            sessionID: session,
            revision: 6,
            fallback: .ghostContinue(badge: "✨ 顺着续写", partialDraft: goodOriginal),
            now: now.addingTimeInterval(3.0)
        )
        XCTAssertEqual(quietCue, .silent, "C08 优质自然原话应保持顶栏安静")
    }

    @MainActor
    func testV504KeyboardReActOfflineTraceThirdWayReflectionAndInsightBridge() throws {
        let suite = "test.v504.vc.\(UUID().uuidString)"
        let bridgeSuite = "test.v504.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
        }

        let personA = UUID()
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        let hub = try XCTUnwrap(vc.activeHubViewForTesting)

        func allViews(in root: UIView) -> [UIView] {
            [root] + root.subviews.flatMap { allViews(in: $0) }
        }
        func tapTitle(_ needle: String) throws {
            let btn = try XCTUnwrap(
                allViews(in: hub).compactMap { $0 as? UIButton }.first {
                    ($0.currentTitle?.contains(needle) == true) || ($0.accessibilityLabel?.contains(needle) == true)
                },
                "Missing button containing \(needle)"
            )
            btn.sendActions(for: .touchUpInside)
            hub.layoutIfNeeded()
        }

        // 1. 通过真实 GTB1 剪贴板往返投喂带第三条路 + 军师自省 + 安全共享梗的洞察胶囊
        let insight = GTAgentInsightCapsule(
            subtextIntent: .logisticFriction,
            subtextOneLiner: "她没否定见面，只是不想排队",
            constraints: [
                GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true),
                GTPlanConstraintSummary(dimension: "place", label: "避开排队店", isHard: false)
            ],
            thirdWay: GTThirdWayCard(
                headline: "第三条路 · 松开「避开排队店」",
                keepHardSummary: "守住：不吃辣",
                relaxSoftSummary: "换一家不用排队的清静店",
                singleQuestion: "时间照旧，我换家清淡不用排队的店发你选？",
                stopAndHold: false
            ),
            selfReflection: GTSelfReflectionAlert(
                reason: "连续压低热情后对方疑心你冷淡",
                retractedCount: 2,
                divergenceKind: "adviceRetracted",
                adjustmentHint: "收回降温套路，切回自然暖口吻"
            ),
            sharedMemoryHook: "上次一起看的胶片展",
            generatedAt: now
        )
        let signal = GTAgentSignal(kind: .changePlace, token: "5040504050405040", previous: nil, reliable: true, repeated: false, score: 72)
        let rawPayload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(
                personName: "林夏", analysis: "保留时间换一家店", tone: "轻松",
                replies: ["时间照旧，我换两家清静不用排队的发你选"],
                messages: [], generatedAt: now, fingerprint: "fp504ui"
            ),
            prefs: nil, config: nil, activePersonName: "林夏", activePersonMemories: nil,
            activePersonID: personA, eventID: UUID(), issuedAt: now,
            expiresAt: now.addingTimeInterval(300), sessionRef: personA,
            revision: 20, decision: .offer, agentSignal: signal, agentInsight: insight
        )
        let encoded = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(rawPayload, now: now))
        let decoded = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(encoded, now: now))
        XCTAssertTrue(vc.applyBridgePayload(decoded, now: now, bridgeDefaults: bridgeDefaults))
        XCTAssertNotNil(vc.currentAgentInsightForTesting?.thirdWay)
        XCTAssertNotNil(vc.currentAgentInsightForTesting?.selfReflection)

        // 2. 出句页应渲染「军师自省纠偏」「第三条路」「共享梗」，且可一键采纳纠偏
        vc.openDeluxeHubForTesting(tab: .strategy)
        hub.layoutIfNeeded()
        let strategyLabels = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertTrue(strategyLabels.contains("军师自省纠偏"), "出句页应展示军师自省纠偏卡")
        XCTAssertTrue(strategyLabels.contains("第三条路"), "出句页应展示第三条路破局卡")
        try tapTitle("采纳纠偏")
        let afterAckLabels = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertFalse(afterAckLabels.contains("军师自省纠偏"), "采纳纠偏后自省警告卡应收起")

        // 3. 切到「🧠问军师」，离线无 API Key 点「🧩 找第三条路」→ 必须执行多步 ReAct 工具链并渲染思考轨迹，且绝不写入宿主
        vc.openDeluxeHubForTesting(tab: .askAgent)
        hub.layoutIfNeeded()
        try tapTitle("找第三条路")
        XCTAssertTrue(hostInserted.isEmpty, "离线 ReAct 推理绝不能写入宿主输入框")
        let assistantMsg = try XCTUnwrap(vc.currentAgentChatMessagesForTesting.last(where: { !$0.isUser }))
        XCTAssertGreaterThanOrEqual(assistantMsg.reasoningTrace?.count ?? 0, 3, "离线 ReAct 必须记录多步思考轨迹")
        XCTAssertTrue(assistantMsg.suggestedLines.isEmpty, "没配模型时绝不编候选原话")
        XCTAssertTrue(assistantMsg.text.contains("非 AI 生成"), "本地规则提示必须标明不是 AI 生成")
        let askLabels = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertTrue(askLabels.contains("自主工具思考轨迹"), "问军师页应展示多步思考轨迹卡片")

        // 4. 点「转为跨天跟进目标」→ 仅创建需确认的本地私密目标卡，绝不写入宿主
        try tapTitle("转为跨天跟进目标")
        XCTAssertTrue(hostInserted.isEmpty, "从 ReAct 转跨天跟进目标绝不能写入宿主")
        XCTAssertTrue(vc.currentGoalCard?.actions.contains(.accept) == true, "新建议目标必须等待用户明确点接受确认")
    }

    @MainActor
    func testV505MemoryMergePersistentConstraintsDynamicGuardAndPromotionCard() throws {
        let suite = "test.v505.vc.\(UUID().uuidString)"
        let bridgeSuite = "test.v505.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        let savedTaste = UserDefaults.standard.data(forKey: GoutouTasteMemory.storageKey)
        defer {
            defaults.removePersistentDomain(forName: suite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
            if let savedTaste {
                UserDefaults.standard.set(savedTaste, forKey: GoutouTasteMemory.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: GoutouTasteMemory.storageKey)
            }
        }

        let personA = UUID()
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        // 1. 先经桥接切换活跃识屏对象（模拟 activeSmartPersonName != nil）
        let signal = GTAgentSignal(kind: .none, token: "5050505050505050", previous: nil, reliable: true, repeated: false, score: 70)
        let payload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(
                personName: "林夏", analysis: "聊到下午茶", tone: "轻松",
                replies: ["下午想喝点什么呀"], messages: [], generatedAt: now, fingerprint: "fp505mem"
            ),
            prefs: nil, config: nil, activePersonName: "林夏", activePersonMemories: nil,
            activePersonID: personA, eventID: UUID(), issuedAt: now,
            expiresAt: now.addingTimeInterval(300), sessionRef: personA,
            revision: 30, decision: .offer, agentSignal: signal
        )
        let encoded = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(payload, now: now))
        let decoded = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(encoded, now: now))
        XCTAssertTrue(vc.applyBridgePayload(decoded, now: now, bridgeDefaults: bridgeDefaults))

        // 2. 在微信键盘私密输入「记住她乳糖不耐受不能喝牛奶奶茶」→ 必须立即合并进 currentMemories 并沉淀动态持久硬约束
        vc.askKeyboardAgentForTesting("记住她乳糖不耐受不能喝牛奶奶茶")
        XCTAssertTrue(vc.currentMemoriesForTesting.contains(where: { $0.contains("乳糖不耐受") }), "识屏后键盘新记记忆必须即时合并可见")
        XCTAssertTrue(vc.currentPersistentConstraintsForTesting.contains(where: { $0.label == "乳糖不耐受" && $0.isHard }), "应自动泛化沉淀持久硬约束")
        XCTAssertTrue(hostInserted.isEmpty, "记住指令绝不写入宿主")

        // 3. 即使超过 300s 剪贴板 TTL，且重建新的 KeyboardViewController，持久约束账本依然拦截「请你喝芝士奶茶」并放行「无乳糖燕麦奶」
        let vc2 = KeyboardViewController()
        window.rootViewController = vc2
        vc2.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc2.view.layoutIfNeeded()
        vc2.resetGoalSession(defaults: defaults, bindTo: personA)
        let restoredConstraints = vc2.currentPersistentConstraintsForTesting
        XCTAssertTrue(restoredConstraints.contains(where: { $0.label == "乳糖不耐受" }), "重建键盘实例后持久硬约束必须自动恢复")

        let advisorSuite = "test.v505.advisor.\(UUID().uuidString)"
        let advisorDefaults = try XCTUnwrap(UserDefaults(suiteName: advisorSuite))
        defer { advisorDefaults.removePersistentDomain(forName: advisorSuite) }
        var advisor = GoutouDraftAdvisor(defaults: advisorDefaults)
        let session = UUID()
        let afterTTL = now.addingTimeInterval(600) // 远超 300s TTL
        advisor.didEdit(sessionID: session, now: afterTTL)
        let milkCue = advisor.review(
            draft: "今晚请你喝芝士奶茶呀",
            owner: personA,
            sessionID: session,
            revision: 1,
            fallback: .silent,
            now: afterTTL.addingTimeInterval(1.0),
            persistentConstraints: restoredConstraints
        )
        if case .riskAlert(let badge, _, _) = milkCue {
            XCTAssertTrue(badge.contains("乳糖不耐受"), "超 300s TTL 后持久硬约束仍须拦截芝士奶茶")
        } else {
            XCTFail("应触发乳糖不耐受持久硬约束拦截")
        }
        let oatSafe = advisor.review(
            draft: "我挑了杯无乳糖燕麦奶给你",
            owner: personA,
            sessionID: session,
            revision: 2,
            fallback: .silent,
            now: afterTTL.addingTimeInterval(1.2),
            persistentConstraints: restoredConstraints
        )
        XCTAssertEqual(oatSafe, .silent, "无乳糖燕麦奶应静默放行")

        // 4. 3 独立回合调教达标 → 渲染可点击「长期品味晋升确认卡」，点击「设为长期习惯」立即写入 tasteRules
        let ruleText = "偏好 6~14 字极简短句，严禁长篇大论"
        vc2.openDeluxeHubForTesting(tab: .strategy)
        vc2.triggerTastePromotionForTesting(steerKey: "shorter", chipTitle: "更短一点", ruleText: ruleText)
        let hub2 = try XCTUnwrap(vc2.activeHubViewForTesting)
        hub2.layoutIfNeeded()
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }
        let confirmBtn = try XCTUnwrap(
            allViews(in: hub2).compactMap { $0 as? UIButton }.first {
                ($0.currentTitle?.contains("设为长期习惯") == true) || ($0.accessibilityLabel?.contains("设为长期习惯") == true)
            },
            "应渲染可点击的长期品味晋升按钮"
        )
        confirmBtn.sendActions(for: .touchUpInside)
        hub2.layoutIfNeeded()
        XCTAssertTrue(vc2.currentTasteRulesForTesting.contains(ruleText), "点击设为长期习惯后应立即持久化到品味铁律")
    }

    @MainActor
    func testV505PersistentAgentChatPerPersonIsolationAndNoHostLeak() throws {
        let suite = "test.v505.chatui.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let personA = UUID()
        let personB = UUID()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        let vc1 = KeyboardViewController()
        window.rootViewController = vc1
        window.makeKeyAndVisible()
        vc1.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc1.view.layoutIfNeeded()
        vc1.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc1.onHostTextInsertedForTesting = { hostInserted.append($0) }
        vc1.askKeyboardAgentForTesting("帮我找第三条路")
        XCTAssertGreaterThanOrEqual(vc1.currentAgentChatMessagesForTesting.count, 2, "离线问军师应产生用户提问与 ReAct 回复")
        XCTAssertTrue(hostInserted.isEmpty, "问军师全流程绝不写入宿主")

        // 重建键盘实例（模拟 iOS 回收键盘扩展后重开）→ 联系人 A 对话应自动恢复
        let vc2 = KeyboardViewController()
        window.rootViewController = vc2
        vc2.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc2.view.layoutIfNeeded()
        vc2.resetGoalSession(defaults: defaults, bindTo: personA)
        XCTAssertGreaterThanOrEqual(vc2.currentAgentChatMessagesForTesting.count, 2, "重开键盘后联系人 A 的 ReAct 对话应持久化恢复")

        // 切至联系人 B → 严禁看到联系人 A 的私密问答
        vc2.resetGoalSession(defaults: defaults, bindTo: personB)
        XCTAssertTrue(vc2.currentAgentChatMessagesForTesting.isEmpty, "切至联系人 B 时严禁泄漏联系人 A 对话")

        // 切回联系人 A → 历史完整无损
        vc2.resetGoalSession(defaults: defaults, bindTo: personA)
        XCTAssertGreaterThanOrEqual(vc2.currentAgentChatMessagesForTesting.count, 2, "切回联系人 A 应完整恢复其历史对话")
    }

    @MainActor
    func testV506GoutouCodeLiveToolTimelineDossierUndoAndUniversalSkills() throws {
        let suite = "test.v506.vc.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v506-ws-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: defaults, bindTo: personA)
        vc.setWorkspaceForTesting(ws)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        let hub = try XCTUnwrap(vc.activeHubViewForTesting)
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }

        // 1. 实时工具流轨迹卡片渲染
        vc.openDeluxeHubForTesting(tab: .askAgent)
        vc.setLiveHarnessTraceForTesting([
            GoutouHarnessTraceItem(toolName: "read_person_dossier", displayTitle: "Read(DOSSIER)", detail: "林夏 · 1 硬约束", status: .done, hop: 1),
            GoutouHarnessTraceItem(toolName: "spawn_digital_twin", displayTitle: "Subagent(Twin)", detail: "压测中…", status: .running, hop: 2)
        ], isLoading: true)
        hub.layoutIfNeeded()
        let liveLabels = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertTrue(liveLabels.contains("正在执行自主工具链"), "运行中应渲染实时工具时间线卡片")
        XCTAssertTrue(liveLabels.contains("Read(DOSSIER)"), "应展示具体工具调用名")

        // 2. 结束加载后「记住…」写入 DOSSIER.json + DOSSIER.md，出现一键撤回按钮并可完整回滚
        vc.setLiveHarnessTraceForTesting([], isLoading: false)
        vc.askKeyboardAgentForTesting("记住她对花生过敏")
        XCTAssertTrue(hostInserted.isEmpty, "记住指令绝不写入宿主")
        XCTAssertTrue(vc.canUndoDossierForTesting, "写入活体档案后应有可撤回快照")
        XCTAssertTrue(ws.loadDossier(personID: personA).facts.contains("她对花生过敏"), "DOSSIER 应落盘该事实")
        hub.layoutIfNeeded()
        let undoBtn = try XCTUnwrap(
            allViews(in: hub).compactMap { $0 as? UIButton }.first {
                ($0.currentTitle?.contains("撤回最近一次档案改动") == true) || ($0.accessibilityLabel == "撤回最近一次档案改动")
            },
            "应渲染一键撤回档案改动按钮"
        )
        undoBtn.sendActions(for: .touchUpInside)
        hub.layoutIfNeeded()
        XCTAssertFalse(vc.canUndoDossierForTesting, "点击撤回后应恢复空快照栈")
        XCTAssertFalse(ws.loadDossier(personID: personA).facts.contains("她对花生过敏"), "撤回后该事实应从活体档案移除")

        // 3. 离线调用全场景通用技能（职场向上管理）→ 产出带 Load(SKILL) + Subagent(Twin) 轨迹与孪生结论的卡片
        vc.askKeyboardAgentForTesting("老板临时加需求要延期怎么汇报")
        XCTAssertTrue(hostInserted.isEmpty, "问军师绝不写入宿主")
        let lastReply = try XCTUnwrap(vc.currentAgentChatMessagesForTesting.last(where: { !$0.isUser }))
        XCTAssertTrue(lastReply.suggestedLines.isEmpty, "没配模型时绝不编候选原话")
        XCTAssertNil(lastReply.twinVerdict, "没有真实预演就不显示孪生结论")
        XCTAssertTrue(lastReply.text.contains("没生成出来") || lastReply.text.contains("非 AI 生成"), "必须直说没生成出来")
    }

    @MainActor
    func testV506WorkspaceOpenLoopCardActionAndPerPersonIsolation() throws {
        let suite = "test.v506.loop.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v506-loop-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        let personB = UUID()
        let loop = GoutouOpenLoopItem(
            personID: personA,
            personName: "林夏",
            title: "确认周六看展时间",
            suggestedLine: "周六下午两点展馆门口见？",
            triggerAt: Date().addingTimeInterval(-60),
            reason: "已到黄金确认窗口"
        )
        ws.upsertOpenLoop(loop, notify: false)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.setWorkspaceForTesting(ws)
        vc.resetGoalSession(defaults: defaults, bindTo: personB)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        let hub = try XCTUnwrap(vc.activeHubViewForTesting)
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }

        // 联系人 B 绝不能看到联系人 A 的跨天闭环
        vc.openDeluxeHubForTesting(tab: .askAgent)
        hub.layoutIfNeeded()
        let labelsB = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertFalse(labelsB.contains("确认周六看展时间"), "跨天闭环必须按联系人 UUID 严格隔离")

        // 切回联系人 A → 渲染跨天闭环卡片，点击「填入跟进句」写入宿主并自动标为完成
        vc.resetGoalSession(defaults: defaults, bindTo: personA)
        hub.layoutIfNeeded()
        let labelsA = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertTrue(labelsA.contains("确认周六看展时间"), "联系人 A 应看到自己的跨天闭环卡")
        let useBtn = try XCTUnwrap(
            allViews(in: hub).compactMap { $0 as? UIButton }.first {
                $0.accessibilityLabel == "填入跨天闭环跟进句"
            },
            "应渲染跨天闭环一键填入按钮"
        )
        useBtn.sendActions(for: .touchUpInside)
        XCTAssertEqual(hostInserted.last, "周六下午两点展馆门口见？", "点击填入跟进句应精确上屏")
        XCTAssertTrue(ws.loadOpenLoops(personID: personA).isEmpty, "填入后应自动完成该跨天闭环")
    }

    @MainActor
    func testV507TopBarSurgicalInlineDiffAcceptAndUndoWithoutOpeningDrawer() throws {
        let suite = "test.v507.diff.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v507-diff-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        ws.patchDossier(personID: personA, fallbackName: "林夏", reason: "seed", addFacts: ["乳糖不耐受"], notify: false)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.setWorkspaceForTesting(ws)
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        let topBar = try XCTUnwrap(vc.activeTopBarForTesting)
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }

        // 1. 触发原位外科手术 Diff：44pt 顶栏直接出「换」按钮，绝不自动展开大抽屉！
        let diff = try XCTUnwrap(vc.triggerInlineDiffForTesting(draft: "今晚请你喝芝士奶茶呀"))
        XCTAssertEqual(diff.badSpan, "芝士奶茶")
        XCTAssertEqual(diff.replacementSpan, "无乳糖燕麦奶")
        XCTAssertEqual(diff.deleteBackwardCount, 5)
        topBar.layoutIfNeeded()

        let acceptBtn = try XCTUnwrap(
            allViews(in: topBar).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "topBar.inlineDiff.accept" },
            "44pt 顶栏应渲染原位外科替换按钮"
        )
        acceptBtn.sendActions(for: .touchUpInside)
        topBar.layoutIfNeeded()

        XCTAssertEqual(hostInserted.last, "无乳糖燕麦奶呀", "点击原位替换应精确写入替换词与原尾缀")
        XCTAssertTrue(vc.isShowingInlineDiffUndoForTesting, "替换后应进入 5 秒一键撤回态")

        // 2. 点击顶栏「撤销」→ 原样恢复「芝士奶茶呀」并退出撤回态
        let undoBtn = try XCTUnwrap(
            allViews(in: topBar).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "topBar.inlineDiff.undo" },
            "替换后 44pt 顶栏应切换为原位撤销按钮"
        )
        undoBtn.sendActions(for: .touchUpInside)
        topBar.layoutIfNeeded()

        XCTAssertEqual(hostInserted.last, "芝士奶茶呀", "点击原位撤销必须完整还原原始尾部文本")
        XCTAssertFalse(vc.isShowingInlineDiffUndoForTesting, "撤销后应清空内联 Diff 撤回态")
    }

    @MainActor
    func testV507ParallelDebateGoalDAGAndSpeculativePrefetchUI() throws {
        let suite = "test.v507.ultra.\(UUID().uuidString)"
        let bridgeSuite = "test.v507.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v507-ultra-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        ws.patchDossier(personID: personA, fallbackName: "林夏", reason: "seed", addFacts: ["不吃辣"], notify: false)
        _ = GoutouGoalDAGStore.createBlueprint(mission: "本周敲定周六看展晚饭", personID: personA, personName: "林夏", workspace: ws, now: now)
        _ = GoutouSpeculativePrefetchStore.precomputeAndSave(
            personID: personA,
            personName: "林夏",
            constraints: [GTPlanConstraintSummary(dimension: "diet", label: "不吃辣", isHard: true)],
            workspace: ws,
            now: now
        )

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.setWorkspaceForTesting(ws)
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        // 1. 经受信任 App Group 载荷送入对方「排队人太多换一家」→ 零网络秒命中预推演分支
        let payload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(
                personName: "林夏", analysis: "换一家不排队", tone: "轻松",
                replies: ["时间照旧，我换两家清静小馆发你选"],
                messages: [.init(role: .other, text: "那家店排队人太多了，换一家吧")],
                generatedAt: now, fingerprint: "fp507prefetch"
            ),
            prefs: nil, config: nil, activePersonName: "林夏", activePersonMemories: ["不吃辣"],
            activePersonID: personA, eventID: UUID(), issuedAt: now,
            expiresAt: now.addingTimeInterval(300), sessionRef: personA,
            revision: 40, decision: .offer
        )
        XCTAssertTrue(vc.applyBridgePayload(payload, now: now, bridgeDefaults: bridgeDefaults))

        // 2. 触发 3 专家离线并发对抗辩论 → 产出 4 路专家结论，且绝不泄漏至宿主
        vc.openDeluxeHubForTesting(tab: .askAgent)
        vc.runParallelDebateForTesting(query: "老板临时加需求要延期怎么汇报")
        XCTAssertTrue(hostInserted.isEmpty, "3 专家辩论绝不可擅自写入宿主输入框")
        XCTAssertTrue(vc.liveSpecialistsForTesting.isEmpty, "没配模型时绝不伪造专家结论")
        XCTAssertTrue(vc.currentAgentChatMessagesForTesting.last?.text.contains("没生成出来") == true, "必须直说没生成出来")

        let hub = try XCTUnwrap(vc.activeHubViewForTesting)
        hub.layoutIfNeeded()
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }
        let labels = allViews(in: hub).compactMap { ($0 as? UILabel)?.text }.joined(separator: "\n")
        XCTAssertFalse(labels.contains("预推演秒命中"), "没有真实预生成结果时绝不弹写死的秒命中卡")
        XCTAssertFalse(labels.contains("多专家并发对抗"), "没有真实专家结论时不渲染辩论卡")
        XCTAssertTrue(labels.contains("目标路线图 DAG"), "应渲染多阶段自主目标路线图 DAG 卡片")
    }

    @MainActor
    func testV508GhostTabAcceptUndoAndStaleCursorGuardUI() throws {
        let suite = "test.v508.ghost.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v508-ghost-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        ws.patchDossier(personID: personA, fallbackName: "林夏", reason: "seed", addFacts: ["不吃辣"], notify: false)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.view.layoutIfNeeded()
        vc.setWorkspaceForTesting(ws)
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        let topBar = try XCTUnwrap(vc.activeTopBarForTesting)
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }

        // 1. 触发共享旧梗幽灵续写 → 44pt 顶栏零跳动浮现「⇥ 补全」按钮
        let cb = GoutouSharedCallbackItem(
            category: "心愿/想吃",
            quote: "最近老加班好想吃寿喜烧",
            speaker: "other",
            keywords: ["寿喜烧"],
            visibility: "shared_visible",
            createdAt: now
        )
        let decision = vc.triggerSemanticTabForTesting(draft: "周五下班去吃寿喜烧", callbacks: [cb])
        guard case .ghost(let ghost) = decision else {
            return XCTFail("命中共享旧梗应返回 .ghost 幽灵续写")
        }
        topBar.layoutIfNeeded()
        XCTAssertEqual(topBar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5, "顶栏幽灵补全态严禁高度跳动")

        let acceptBtn = try XCTUnwrap(
            allViews(in: topBar).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "topBar.ghostTab.accept" },
            "44pt 顶栏应渲染幽灵续写一键补全按钮"
        )
        acceptBtn.sendActions(for: .touchUpInside)
        topBar.layoutIfNeeded()

        XCTAssertEqual(hostInserted.last, ghost.appendText, "点击幽灵补全应仅追加续写尾缀")
        XCTAssertTrue(vc.isShowingGhostTabUndoForTesting, "补全后应进入 5 秒一键撤回态")

        // 2. 点击「↩ 撤回补全」→ 退出撤回态并清空提案
        let undoBtn = try XCTUnwrap(
            allViews(in: topBar).compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "topBar.ghostTab.undo" },
            "补全后 44pt 顶栏应切换为撤回补全按钮"
        )
        undoBtn.sendActions(for: .touchUpInside)
        topBar.layoutIfNeeded()
        XCTAssertFalse(vc.isShowingGhostTabUndoForTesting, "撤回后应退出幽灵补全撤回态")
        XCTAssertNil(vc.activeGhostTabForTesting, "撤回后应清空当前幽灵提案")
    }

    @MainActor
    func testV508DeepDreamPersistenceAndPrivacyVaultRoundTripUI() throws {
        let suite = "test.v508.dream.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v508-dream-\(UUID().uuidString)", isDirectory: true)
        let ws = GoutouOSWorkspace(customRootURL: tmpDir)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tmpDir)
        }

        let personA = UUID()
        ws.patchDossier(personID: personA, fallbackName: "林夏", reason: "seed", addFacts: ["刚搬到静安区", "之前住在浦东张江"], notify: false)
        ws.appendSessionMessages(
            [
                .init(role: .other, text: "哈哈哈周末好想去静安看独立胶片展呀~"),
                .init(role: .me, text: "周六有空一起"),
                .init(role: .other, text: "最近老加班真的好想吃热乎乎的寿喜烧呀"),
                .init(role: .other, text: "你之前烤糊的吐司真的像黑曜石笑死我了"),
                .init(role: .other, text: "我订了周六晚上的位子也买了门票哦"),
                .init(role: .other, text: "我选了一家很安静的小馆子"),
            ],
            for: personA
        )

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.setWorkspaceForTesting(ws)
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        vc.openDeluxeHubForTesting(tab: .askAgent)
        vc.runDeepDreamForTesting()
        XCTAssertTrue(hostInserted.isEmpty, "深度做梦复盘绝不可擅自向宿主输入框输出文本")

        let loadedCallbacks = GoutouTrueDreamEngine.loadCallbacks(for: personA, workspace: ws)
        XCTAssertGreaterThanOrEqual(loadedCallbacks.count, 2, "深度做梦应持久化共享伏笔库供键盘 <2ms 读取")
        let fp = try XCTUnwrap(GoutouTrueDreamEngine.loadFingerprint(for: personA, workspace: ws))
        XCTAssertGreaterThanOrEqual(fp.sampleCount, 4, "深度做梦应持久化对方语言微指纹基线")

        // 本地 PII 脱敏往返校验
        let original = "联系13800138000，项目代号天穹，预算600元"
        let (masked, session) = GoutouPrivacyVault.mask(original, customTerms: ["天穹"])
        XCTAssertFalse(masked.contains("13800138000"))
        XCTAssertFalse(masked.contains("天穹"))
        XCTAssertTrue(masked.contains("600元"))
        XCTAssertEqual(GoutouPrivacyVault.unmask(masked, session: session), original)
    }

    /// v5.0.21 第 2 步：没配模型时直说原因、不编候选；草稿和语气不丢；点顶栏按钮真的会重试。
    @MainActor
    func testV5021HonestFailureKeepsDraftToneAndRetryIsRealControl() throws {
        let suite = "test.v5021.fail.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let vc = KeyboardViewController()
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: defaults, bindTo: UUID())
        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        vc.triggerInlineRewriteForTesting(draft: "今晚加班去不了", tone: "稳重")
        XCTAssertEqual(vc.activeRewriteDraftForTesting, "今晚加班去不了", "润色失败不能丢草稿")
        XCTAssertEqual(vc.lastSelectedToneHintForTesting, "稳重", "润色失败不能丢语气选择")
        XCTAssertNotNil(vc.lastFailureReasonForTesting)
        XCTAssertEqual(vc.currentDeluxeBannerForTesting?.contains("没生成出来"), true)
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "失败时不许拿写死句冒充候选")

        let bar = try XCTUnwrap(vc.weTypeTopBarForTesting)
        bar.render(.failed(reason: "超时"))
        bar.layoutIfNeeded()
        func allViews(in root: UIView) -> [UIView] { [root] + root.subviews.flatMap { allViews(in: $0) } }
        let retry = try XCTUnwrap(allViews(in: bar).compactMap { $0 as? UIButton }.first {
            $0.title(for: .normal)?.contains("点重试（超时）") == true
        }, "顶栏应显示可点的失败原因")
        retry.sendActions(for: .touchUpInside)
        XCTAssertEqual(vc.activeRewriteDraftForTesting, "今晚加班去不了", "重试仍用原草稿")
        XCTAssertEqual(vc.lastSelectedToneHintForTesting, "稳重", "重试仍用原语气")
        XCTAssertFalse(allViews(in: bar).compactMap { ($0 as? UIButton)?.title(for: .normal) }.contains { $0.contains("（超时）") }, "重试后应刷新成这一次的真实原因")
        XCTAssertTrue(hostInserted.isEmpty, "失败与重试都不得写入输入框")
    }

    /// v5.0.21 第 2 步：关系不知道就按普通熟人，知道就照实传；切人后清掉上一个人的关系与语气。
    @MainActor
    func testV5021RelationshipIsNeutralUntilKnownAndNeverLeaksAcrossPeople() throws {
        let suite = "test.v5021.rel.\(UUID().uuidString)"
        let bridgeSuite = "test.v5021.rel.bridge.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("test-v5021-rel-\(UUID().uuidString)", isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
            try? FileManager.default.removeItem(at: tmpDir)
        }
        let vc = KeyboardViewController()
        vc.loadViewIfNeeded()
        vc.setWorkspaceForTesting(GoutouOSWorkspace(customRootURL: tmpDir))
        let personA = UUID()
        let personB = UUID()
        vc.resetGoalSession(defaults: defaults, bindTo: personA)
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "普通熟人", "未知关系绝不默认恋爱")

        let now = Date()
        func payload(_ name: String, _ id: UUID, revision: UInt64, relationship: String?) -> GoutouBridgePayload {
            var p = GoutouBridgePayload(
                updatedAt: now,
                smartReply: GoutouSmartReplyPacket(
                    personName: name, analysis: "在对排期", tone: "自然",
                    replies: ["我先看下排期再回你"], messages: [], generatedAt: now, fingerprint: "fp5021-\(revision)"
                ),
                prefs: nil, config: nil, activePersonName: name, activePersonMemories: nil,
                activePersonID: id, eventID: UUID(), issuedAt: now,
                expiresAt: now.addingTimeInterval(300), sessionRef: id,
                revision: revision, decision: .offer
            )
            p.activePersonRelationship = relationship
            return p
        }
        XCTAssertTrue(vc.applyBridgePayload(payload("丁皓", personA, revision: 60, relationship: "同事"), now: now, bridgeDefaults: bridgeDefaults))
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "同事")
        XCTAssertTrue(vc.applyBridgePayload(payload("贺岚", personB, revision: 61, relationship: nil), now: now, bridgeDefaults: bridgeDefaults))
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "普通熟人", "切到新的人不得沿用上一个人的关系")
    }
}
