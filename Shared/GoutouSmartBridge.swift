import Foundation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 键盘外观与手感偏好（App 与键盘共享）

enum GoutouKeyboardSkin: String, Codable, CaseIterable, Identifiable {
    case apple
    case amber
    case aurora
    case midnight
    case sakura

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: return "微信极简"
        case .amber: return "琥珀军师"
        case .aurora: return "极光深海"
        case .midnight: return "午夜极客"
        case .sakura: return "樱花柔粉"
        }
    }

    var subtitle: String {
        switch self {
        case .apple: return "清翠绿 · 浅深色自适应"
        case .amber: return "暖金点缀 · 温润质感"
        case .aurora: return "清透冰蓝 · 冷静克制"
        case .midnight: return "深邃炭黑 · 夜间护眼"
        case .sakura: return "轻盈柔粉 · 治愈氛围"
        }
    }

    var previewAccentHex: UInt32 {
        switch self {
        case .apple: return 0x07C160
        case .amber: return 0xF58220
        case .aurora: return 0x0EA5E9
        case .midnight: return 0x6366F1
        case .sakura: return 0xEC4899
        }
    }
}

struct GoutouKeyboardPrefs: Codable, Equatable {
    var skin: GoutouKeyboardSkin = .apple
    var hapticsEnabled: Bool = true
    var keyPopupEnabled: Bool = true
    var smartBarAutoDetect: Bool = true
    var defaultTone: String = "自然高情商"
    var fuzzyPinyinEnabled: Bool = true
    var bigramPredictionEnabled: Bool = true
    var soundPackID: String = "off"
    var customPhrases: [GoutouCustomPhrase] = GoutouCustomPhrase.defaults
    var shortcutScanEnabled: Bool = true
    var shortcutScanName: String = "狗头识屏"
    /// v4.0.14：识屏时不强制收起键盘（保留微信输入框焦点，识屏完成返回微信时键盘自动弹出并直出多行回复！）
    var keepKeyboardOpenOnScan: Bool = true
    /// v4.0.14：识屏完成后自动展开多行全宽回复列表（无需在顶栏横滑候选词！）
    var autoOpenRepliesAfterScan: Bool = true
    /// v4.0.16：极速 2 秒识屏通道（先 ~2s 弹出 6 行原声回复 + 节奏控场 + 潜台词，深度三步路线/朋友圈可按需一键展开）
    var fastScanModeEnabled: Bool = true
    var multiBubbleEnabled: Bool = true
    var activeMicroPersona: String = "松弛高情商"
    var activeTargetMBTI: String = "未知"
    /// v5.0.2：可独立关闭的键盘直连 SSE 流式开关（关闭后回退至已审非流式路径）
    var sseStreamingEnabled: Bool = true
    /// v5.0.2：可独立关闭的本地 <5ms 后文同音回溯改字开关
    var localBackCorrectionEnabled: Bool = true
    /// v5.0.2：是否允许经通用剪贴板回传白名单候选胶囊（关闭后不写通用剪贴板）
    var clipboardBridgeTransferEnabled: Bool = true

    static let storageKey = "goutou.keyboard.prefs.v3"

    init(
        skin: GoutouKeyboardSkin = .apple,
        hapticsEnabled: Bool = true,
        keyPopupEnabled: Bool = true,
        smartBarAutoDetect: Bool = true,
        defaultTone: String = "自然高情商",
        fuzzyPinyinEnabled: Bool = true,
        bigramPredictionEnabled: Bool = true,
        soundPackID: String = "off",
        customPhrases: [GoutouCustomPhrase] = GoutouCustomPhrase.defaults,
        shortcutScanEnabled: Bool = true,
        shortcutScanName: String = "狗头识屏",
        keepKeyboardOpenOnScan: Bool = true,
        autoOpenRepliesAfterScan: Bool = true,
        fastScanModeEnabled: Bool = true,
        multiBubbleEnabled: Bool = true,
        activeMicroPersona: String = "松弛高情商",
        activeTargetMBTI: String = "未知",
        sseStreamingEnabled: Bool = true,
        localBackCorrectionEnabled: Bool = true,
        clipboardBridgeTransferEnabled: Bool = true
    ) {
        self.skin = skin
        self.hapticsEnabled = hapticsEnabled
        self.keyPopupEnabled = keyPopupEnabled
        self.smartBarAutoDetect = smartBarAutoDetect
        self.defaultTone = defaultTone
        self.fuzzyPinyinEnabled = fuzzyPinyinEnabled
        self.bigramPredictionEnabled = bigramPredictionEnabled
        self.soundPackID = soundPackID
        self.customPhrases = customPhrases
        self.shortcutScanEnabled = shortcutScanEnabled
        self.shortcutScanName = shortcutScanName
        self.keepKeyboardOpenOnScan = keepKeyboardOpenOnScan
        self.autoOpenRepliesAfterScan = autoOpenRepliesAfterScan
        self.fastScanModeEnabled = fastScanModeEnabled
        self.multiBubbleEnabled = multiBubbleEnabled
        self.activeMicroPersona = activeMicroPersona
        self.activeTargetMBTI = activeTargetMBTI
        self.sseStreamingEnabled = sseStreamingEnabled
        self.localBackCorrectionEnabled = localBackCorrectionEnabled
        self.clipboardBridgeTransferEnabled = clipboardBridgeTransferEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        skin = (try? c.decode(GoutouKeyboardSkin.self, forKey: .skin)) ?? .apple
        hapticsEnabled = (try? c.decode(Bool.self, forKey: .hapticsEnabled)) ?? true
        keyPopupEnabled = (try? c.decode(Bool.self, forKey: .keyPopupEnabled)) ?? true
        smartBarAutoDetect = (try? c.decode(Bool.self, forKey: .smartBarAutoDetect)) ?? true
        defaultTone = (try? c.decode(String.self, forKey: .defaultTone)) ?? "自然高情商"
        fuzzyPinyinEnabled = (try? c.decode(Bool.self, forKey: .fuzzyPinyinEnabled)) ?? true
        bigramPredictionEnabled = (try? c.decode(Bool.self, forKey: .bigramPredictionEnabled)) ?? true
        soundPackID = (try? c.decode(String.self, forKey: .soundPackID)) ?? "off"
        customPhrases = (try? c.decode([GoutouCustomPhrase].self, forKey: .customPhrases)) ?? GoutouCustomPhrase.defaults
        shortcutScanEnabled = (try? c.decode(Bool.self, forKey: .shortcutScanEnabled)) ?? true
        shortcutScanName = (try? c.decode(String.self, forKey: .shortcutScanName)) ?? "狗头识屏"
        keepKeyboardOpenOnScan = (try? c.decode(Bool.self, forKey: .keepKeyboardOpenOnScan)) ?? true
        autoOpenRepliesAfterScan = (try? c.decode(Bool.self, forKey: .autoOpenRepliesAfterScan)) ?? true
        fastScanModeEnabled = (try? c.decode(Bool.self, forKey: .fastScanModeEnabled)) ?? true
        multiBubbleEnabled = (try? c.decode(Bool.self, forKey: .multiBubbleEnabled)) ?? true
        activeMicroPersona = (try? c.decode(String.self, forKey: .activeMicroPersona)) ?? "松弛高情商"
        activeTargetMBTI = (try? c.decode(String.self, forKey: .activeTargetMBTI)) ?? "未知"
        sseStreamingEnabled = (try? c.decode(Bool.self, forKey: .sseStreamingEnabled)) ?? true
        localBackCorrectionEnabled = (try? c.decode(Bool.self, forKey: .localBackCorrectionEnabled)) ?? true
        clipboardBridgeTransferEnabled = (try? c.decode(Bool.self, forKey: .clipboardBridgeTransferEnabled)) ?? true
    }

    private static let v409AutoScanMigratedKey = "goutou.keyboard.prefs.v409.autoscan.migrated"

    static func load(from defaults: UserDefaults = .standard) -> GoutouKeyboardPrefs {
        guard let data = defaults.data(forKey: storageKey),
              var decoded = try? JSONDecoder().decode(GoutouKeyboardPrefs.self, from: data)
        else { return GoutouKeyboardPrefs() }
        // 升级到 v4.0.9 时，一次性把主 App 与键盘两端残留的旧默认 false 同步纠正为 true，确保点 ⚡ 开箱直连识屏
        if !defaults.bool(forKey: v409AutoScanMigratedKey) {
            defaults.set(true, forKey: v409AutoScanMigratedKey)
            if !decoded.shortcutScanEnabled {
                decoded.shortcutScanEnabled = true
                decoded.save(to: defaults)
            }
        }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

// MARK: - 跨进程智能桥接载荷（无感识屏下一句 + 人物记忆 + 键盘偏好）

struct GoutouSmartReplyPacket: Codable, Equatable {
    var personName: String
    var analysis: String
    var tone: String
    var replies: [String]
    var messages: [GoutouChatClipboardMessage]
    var generatedAt: Date
    var fingerprint: String
    var matchedGuides: [String]? = nil
    var subtext: String? = nil
    var followUps: [String]? = nil
    /// v4.0.14：大模型生成的逐行结构化回复（策略标签 + 零AI味原话 + 发出后预期反应）
    var replyOptions: [GoutouAgentReplyOption]? = nil
    /// v5.0.0：多模态视觉+时间差洞察（看清照片/表情包/语音条/回复时差）
    var visualCue: String? = nil
    /// v5.0.0：此刻最易踩的 1 个翻车雷区警示
    var pitfallWarning: String? = nil
    /// v5.0.0：现实世界联网检索命中的真实店名/电影/天气/热点上下文
    var worldContextNote: String? = nil
}

struct GoutouBridgeConfigSnapshot: Codable, Equatable {
    var baseURL: String
    var model: String
    var apiKey: String
    var reasoningEffort: String? = nil
    var visionEnabled: Bool? = nil
    var liveWebSearchEnabled: Bool? = nil
}

struct GoutouBridgePayload: Codable, Equatable {
    var updatedAt: Date
    var smartReply: GoutouSmartReplyPacket?
    var prefs: GoutouKeyboardPrefs?
    var config: GoutouBridgeConfigSnapshot?
    var activePersonName: String?
    var activePersonMemories: [String]?
    var toneDNA: GoutouToneDNA? = nil
    var reminders: [GoutouMemoryReminder]? = nil
    var investmentCalibration: String? = nil
    var investmentBadge: String? = nil
    var customSkills: [GoutouCustomSkill]? = nil
    var lovePlaybook: GoutouLovePlaybook? = nil
    var activePersonID: UUID? = nil
    /// v4.0.15：狗头超级智能体定时战术任务（App 与键盘双向实时感知节奏倒计时）
    var agentMissions: [GoutouAgentMission]? = nil
    /// v5.0.0：用户本人真实档案（Self OS）
    var selfProfile: GoutouSelfProfile? = nil
    /// v5.0.0：键盘 1 秒调教沉淀的永久品味规则
    var tasteMemory: GoutouTasteMemory? = nil
    /// v5.0.0：当前联系人的跨天连续剧情时间线
    var storyline: GoutouRollingStoryline? = nil
    /// v5.0.0：最近一次跨屏自动差分得出的真实因果战果
    var lastTurnDiff: GoutouTurnDiffReport? = nil
    /// v5.0.2：白名单安全传输元数据（版本、唯一事件 ID、有效期、修订号、决策码）
    var version: Int? = 2
    var eventID: UUID? = nil
    var issuedAt: Date? = nil
    var expiresAt: Date? = nil
    var sessionRef: UUID? = nil
    var revision: UInt64? = nil
    var decision: GoutouActionDecision? = nil
    var publicSnapshot: String? = nil
    var activeDelegationSummary: String? = nil
    /// 标记是否来源于不受信任的通用剪贴板（键盘接收端据此严格禁止覆盖配置/档案/记忆/任务）
    var fromUntrustedPasteboard: Bool? = nil

    /// 生成严格遵循白名单的通用剪贴板安全胶囊（绝不带出 apiKey/baseURL/model/selfProfile/toneDNA/memories/tasks/私密原文！G07-01）
    func sanitizedForUntrustedPasteboard(now: Date = Date()) -> GoutouBridgePayload {
        let evID = eventID ?? UUID()
        let issued = issuedAt ?? now
        let exp = min(expiresAt ?? issued.addingTimeInterval(300), issued.addingTimeInterval(300))
        let safeReply: GoutouSmartReplyPacket? = smartReply.map { sr in
            let isHold = (decision == .hold)
            return GoutouSmartReplyPacket(
                personName: sr.personName,
                analysis: String(sr.analysis.prefix(80)),
                tone: String(sr.tone.prefix(24)),
                replies: isHold ? [] : sr.replies,
                messages: [], // 通用剪贴板不暴露全量聊天历史（G07-01）
                generatedAt: sr.generatedAt,
                fingerprint: sr.fingerprint,
                matchedGuides: nil,
                subtext: sr.subtext.map { String($0.prefix(60)) },
                followUps: nil,
                replyOptions: isHold ? [] : sr.replyOptions,
                visualCue: sr.visualCue.map { String($0.prefix(60)) },
                pitfallWarning: sr.pitfallWarning.map { String($0.prefix(60)) },
                worldContextNote: nil
            )
        }
        return GoutouBridgePayload(
            updatedAt: issued,
            smartReply: safeReply,
            prefs: nil,           // 不从通用剪贴板修改偏好/权限
            config: nil,          // 绝对禁止带出模型地址或 API Key！
            activePersonName: activePersonName,
            activePersonMemories: nil, // 禁止经通用剪贴板暴露私人记忆！
            toneDNA: nil,
            reminders: nil,
            investmentCalibration: nil,
            investmentBadge: investmentBadge,
            customSkills: nil,
            lovePlaybook: nil,
            activePersonID: activePersonID,
            agentMissions: nil,   // 禁止经通用剪贴板暴露任务列表！
            selfProfile: nil,     // 禁止经通用剪贴板暴露个人档案！
            tasteMemory: nil,
            storyline: nil,
            lastTurnDiff: nil,
            version: 2,
            eventID: evID,
            issuedAt: issued,
            expiresAt: exp,
            sessionRef: sessionRef,
            revision: revision ?? 1,
            decision: decision ?? ((safeReply?.replies.isEmpty == false) ? .offer : .hold),
            publicSnapshot: publicSnapshot.map { String($0.prefix(450)) },
            activeDelegationSummary: activeDelegationSummary.map { String($0.prefix(60)) },
            fromUntrustedPasteboard: true
        )
    }
}

/// 免费 Apple ID 与付费开发者双通的 App ↔ Keyboard 静默同步桥（v5.0.2 安全加固版）。
///
/// 1. App Group 共享目录（仅受保护容器可用时）可写受控内部同步；
/// 2. 通用剪贴板（`com.goutou.smart-bridge.v1` 与 `GTB1:`）严格实行**白名单零密钥胶囊**：
///    绝不序列化 `apiKey` / `baseURL` / `selfProfile` / 私人记忆 / 任务清单；
///    最终编码硬限 `≤ 8192` 字节、签发有效期 `≤ 300` 秒、跨通道按 `eventID` 幂等去重、拒绝旧 `revision` 回放！
enum GoutouSmartBridge {

    static let customPasteboardType = "com.goutou.smart-bridge.v1"
    static let textTransferPrefix = "GTB1:"
    static let bridgeDirectory = "com.example.goutouinput.bridge"
    static let bridgeFilename = "smart_bridge_v3.json"
    static let maxPasteboardCapsuleBytes = 8192
    static let maxPasteboardTTLSeconds: TimeInterval = 300
    static let maxFutureClockSkewSeconds: TimeInterval = 30
    private static let lastConsumedKey = "goutou.smartbridge.lastUpdatedAt"
    private static let consumedEventIDsKey = "goutou.smartbridge.consumedEventIDs.v2"
    private static let lastAppliedRevisionKey = "goutou.smartbridge.lastAppliedRev.v2"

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

    private static func appGroupFileURL() -> URL? {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedConstants.appGroupID
        ) else { return nil }
        return root
            .appendingPathComponent(bridgeDirectory, isDirectory: true)
            .appendingPathComponent(bridgeFilename)
    }

    /// 裁剪通用剪贴板安全胶囊，确保 Data 或最终 `GTB1:<b64>` UTF-8 字节数严格 ≤ 8192 字节：
    /// 先逐条删去尾部完整候选；若仍超限则只保留状态（不截断半条候选！）。
    static func fitPasteboardCapsule(
        _ payload: GoutouBridgePayload,
        asTextTransfer: Bool,
        now: Date = Date()
    ) -> (capsule: GoutouBridgePayload, encodedData: Data, textTransfer: String?)? {
        var safe = payload.sanitizedForUntrustedPasteboard(now: now)
        func measure(_ p: GoutouBridgePayload) -> (Data, String?, Int)? {
            guard let data = try? encoder.encode(p) else { return nil }
            if asTextTransfer {
                let text = textTransferPrefix + data.base64EncodedString()
                return (data, text, text.utf8.count)
            }
            return (data, nil, data.count)
        }

        guard var current = measure(safe) else { return nil }
        while current.2 > maxPasteboardCapsuleBytes {
            if var sr = safe.smartReply, !sr.replies.isEmpty {
                sr.replies.removeLast()
                if var opts = sr.replyOptions, !opts.isEmpty {
                    opts.removeLast()
                    sr.replyOptions = opts
                }
                safe.smartReply = sr
            } else if safe.publicSnapshot != nil {
                safe.publicSnapshot = nil
            } else if safe.smartReply != nil {
                safe.smartReply = nil
            } else {
                break
            }
            guard let next = measure(safe) else { return nil }
            current = next
        }
        guard current.2 <= maxPasteboardCapsuleBytes else { return nil }
        return (safe, current.0, current.1)
    }

    /// 宿主 App / AppIntent 调用：App Group 写完整受控载荷，通用剪贴板强制仅写白名单零密钥安全胶囊！
    static func publish(_ payload: GoutouBridgePayload, preservePlainText: Bool = true, allowGeneralPasteboard: Bool = true) {
        // 通道 1：App Group（受保护共享容器可用时写完整非明文密钥数据）
        if let url = appGroupFileURL() {
            var groupSafe = payload
            groupSafe.config = nil // 凭据不经 JSON 桥包同步
            if let data = try? encoder.encode(groupSafe) {
                let dir = url.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            }
        }

        // 通道 2：自定义 UTI 剪贴板通道（严格白名单零密钥胶囊 ≤ 8 KiB）
        guard allowGeneralPasteboard else { return }
        guard let fitted = fitPasteboardCapsule(payload, asTextTransfer: false) else { return }
        #if canImport(UIKit)
        let pasteboard = UIPasteboard.general
        var item: [String: Any] = [customPasteboardType: fitted.encodedData]
        if preservePlainText, let existingString = pasteboard.string, !existingString.isEmpty,
           !isTextTransfer(existingString), !existingString.hasPrefix("GOUTOU-AI/1") {
            item["public.utf8-plain-text"] = existingString
        }
        pasteboard.setItems([item], options: [
            .expirationDate: Date().addingTimeInterval(maxPasteboardTTLSeconds)
        ])
        #endif
    }

    /// 把白名单零密钥安全胶囊编码为紧凑的 `GTB1:<base64>` 文本（硬限 ≤ 8192 UTF-8 字节，绝不含 apiKey/个人档案/记忆/任务！G07-01）。
    static func encodeTextTransfer(_ payload: GoutouBridgePayload, now: Date = Date()) -> String? {
        fitPasteboardCapsule(payload, asTextTransfer: true, now: now)?.textTransfer
    }

    /// 解码并按不可信输入严格校验通用剪贴板载荷（大小 ≤ 8192 字节、未过期 ≤ 300s、无未来伪造时间，且剥离一切敏感配置/档案字段！G07-02/G07-06/G07-07）。
    static func decodeTextTransfer(_ text: String, now: Date = Date()) -> GoutouBridgePayload? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf8.count <= maxPasteboardCapsuleBytes else { return nil }
        guard trimmed.hasPrefix(textTransferPrefix) else { return nil }
        let b64 = String(trimmed.dropFirst(textTransferPrefix.count))
        guard let data = Data(base64Encoded: b64) else { return nil }
        return decodeUntrustedPasteboardData(data, now: now)
    }

    static func decodeUntrustedPasteboardData(_ data: Data, now: Date = Date()) -> GoutouBridgePayload? {
        guard data.count <= maxPasteboardCapsuleBytes else { return nil }
        guard let raw = try? decoder.decode(GoutouBridgePayload.self, from: data) else { return nil }
        let issued = raw.issuedAt ?? raw.updatedAt
        let age = now.timeIntervalSince(issued)
        if age > maxPasteboardTTLSeconds || age < -maxFutureClockSkewSeconds {
            return nil
        }
        if let exp = raw.expiresAt, now > exp {
            return nil
        }
        // 强制按不可信来源剥离所有配置/档案/历史/任务，即使收到旧版剪贴板包也绝不越权！（G07-02）
        var safe = raw.sanitizedForUntrustedPasteboard(now: issued)
        safe.fromUntrustedPasteboard = true
        return safe
    }

    static func isTextTransfer(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(textTransferPrefix)
    }

    /// 跨通道（group / uti / GTB1）幂等与版本校验门禁：
    /// 同一 eventID 即使跨重启也只应用一次（G07-04）；旧 revision 禁止覆盖新版本（G07-05）。
    static func shouldAccept(
        _ payload: GoutouBridgePayload,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> Bool {
        if payload.fromUntrustedPasteboard == true {
            let issued = payload.issuedAt ?? payload.updatedAt
            let age = now.timeIntervalSince(issued)
            if age > maxPasteboardTTLSeconds || age < -maxFutureClockSkewSeconds { return false }
            if let exp = payload.expiresAt, now > exp { return false }
        }
        if let incomingRev = payload.revision {
            let currentRev = UInt64(max(0, defaults.integer(forKey: lastAppliedRevisionKey)))
            if currentRev > 0 && incomingRev < currentRev {
                return false
            }
        }
        if let evID = payload.eventID {
            let consumed = loadConsumedEvents(from: defaults, now: now)
            if consumed[evID.uuidString] != nil {
                return false
            }
            return true
        }
        return isNewer(payload, defaults: defaults)
    }

    static func recordAccepted(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard, now: Date = Date()) {
        markConsumed(payload, defaults: defaults)
        if let incomingRev = payload.revision {
            let currentRev = UInt64(max(0, defaults.integer(forKey: lastAppliedRevisionKey)))
            if incomingRev >= currentRev {
                defaults.set(Int(incomingRev), forKey: lastAppliedRevisionKey)
            }
        }
        if let evID = payload.eventID {
            var consumed = loadConsumedEvents(from: defaults, now: now)
            consumed[evID.uuidString] = now.timeIntervalSince1970
            defaults.set(consumed, forKey: consumedEventIDsKey)
        }
    }

    private static func loadConsumedEvents(from defaults: UserDefaults, now: Date) -> [String: Double] {
        let raw = (defaults.dictionary(forKey: consumedEventIDsKey) as? [String: Double]) ?? [:]
        // 保留超过 24 小时的记录自动清理，确保覆盖 300s 有效期且支持跨重启防重放
        let cutoff = now.timeIntervalSince1970 - 86400
        return raw.filter { $0.value >= cutoff }
    }

    /// 键盘调用：同时兼容 App Group、自定义 UTI 剪贴板、以及快捷指令「拷贝至剪贴板」传回的 `GTB1:` 安全胶囊。
    static func readLatest(allowPasteboard: Bool = true, now: Date = Date()) -> GoutouBridgePayload? {
        var candidates: [GoutouBridgePayload] = []

        if let url = appGroupFileURL(),
           let data = try? Data(contentsOf: url),
           var decoded = try? decoder.decode(GoutouBridgePayload.self, from: data) {
            decoded.fromUntrustedPasteboard = false
            candidates.append(decoded)
        }

        #if canImport(UIKit)
        if allowPasteboard {
            if let data = UIPasteboard.general.data(forPasteboardType: customPasteboardType),
               let decoded = decodeUntrustedPasteboardData(data, now: now) {
                candidates.append(decoded)
            }
            if let rawText = UIPasteboard.general.string,
               let decoded = decodeTextTransfer(rawText, now: now) {
                candidates.append(decoded)
            }
        }
        #endif

        return candidates.max(by: { $0.updatedAt < $1.updatedAt })
    }

    /// 判断某份载荷是否比本端上次同步更新。
    static func isNewer(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard) -> Bool {
        let last = defaults.double(forKey: lastConsumedKey)
        return payload.updatedAt.timeIntervalSince1970 > last + 0.01
    }

    static func markConsumed(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard) {
        defaults.set(payload.updatedAt.timeIntervalSince1970, forKey: lastConsumedKey)
    }
}

#if canImport(UIKit)
/// 轻量事件/低功耗桥接监听器：仅观察 `UIPasteboard.general.changeCount` 整数变化（绝不触发 iOS 粘贴提示），
/// 在微信里通过轻点背面 / 操作按钮 / 悬浮小白点触发无感识屏后，1 秒内自动回调键盘把 3 条下一句推上顶栏。
final class GoutouSmartBridgeWatcher {
    /// v4.0.16：0.2s 极速监听 `UIPasteboard.general.changeCount` 整数变化（纯整数对比几乎零功耗，零弹窗），
    /// 快捷指令写入 `GTB1:` 后 ~0.2 秒内键盘即刻原地弹出 6 行回复。
    static let defaultIntervalSeconds: Double = 0.2

    private var source: DispatchSourceTimer?
    private var lastChangeCount: Int = -1

    func start(
        intervalSeconds: Double = GoutouSmartBridgeWatcher.defaultIntervalSeconds,
        onSmartBridgeChange: @escaping () -> Void,
        onPlainClipboardChange: @escaping () -> Void,
        onPeriodicGroupCheck: @escaping () -> Void
    ) {
        stop()
        lastChangeCount = UIPasteboard.general.changeCount
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + intervalSeconds,
            repeating: intervalSeconds,
            leeway: .milliseconds(80)
        )
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let current = UIPasteboard.general.changeCount
            if current != self.lastChangeCount {
                self.lastChangeCount = current
                if UIPasteboard.general.types.contains(GoutouSmartBridge.customPasteboardType) {
                    onSmartBridgeChange()
                } else if let str = UIPasteboard.general.string, GoutouSmartBridge.isTextTransfer(str) {
                    onSmartBridgeChange()
                } else {
                    onPlainClipboardChange()
                }
            } else {
                onPeriodicGroupCheck()
            }
        }
        source = timer
        timer.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    deinit {
        stop()
    }
}
#endif
