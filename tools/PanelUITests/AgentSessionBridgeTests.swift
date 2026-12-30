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
}
