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
        activeTargetMBTI: String = "未知"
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
}

/// 免费 Apple ID 与付费开发者双通的 App ↔ Keyboard 静默同步桥。
///
/// 1. 优先尝试写入 App Group 共享目录（付费签名/带组权限时 100% 静默）；
/// 2. 同时将自定义 UTI (`com.goutou.smart-bridge.v1`) 写入系统剪贴板，并**原样保留用户原有的纯文本剪贴板内容**，
///    确保免费 Apple ID + SideStore 侧载环境下无需 App Group 也能秒传下一句、配置与皮肤。
enum GoutouSmartBridge {

    static let customPasteboardType = "com.goutou.smart-bridge.v1"
    static let textTransferPrefix = "GTB1:"
    static let bridgeDirectory = "com.example.goutouinput.bridge"
    static let bridgeFilename = "smart_bridge_v3.json"
    private static let lastConsumedKey = "goutou.smartbridge.lastUpdatedAt"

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

    /// 宿主 App / AppIntent 调用：写入最新桥接数据（前台时自动保留剪贴板中原有的纯文本，后台 AppIntent 跳过读取以防权限拦截）。
    static func publish(_ payload: GoutouBridgePayload, preservePlainText: Bool = true) {
        guard let data = try? encoder.encode(payload) else { return }

        // 通道 1：App Group（有权限就写）
        if let url = appGroupFileURL() {
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }

        // 通道 2：自定义 UTI 剪贴板通道（免费 Apple ID 必通）
        #if canImport(UIKit)
        let pasteboard = UIPasteboard.general
        var item: [String: Any] = [customPasteboardType: data]
        if preservePlainText, let existingString = pasteboard.string, !existingString.isEmpty {
            item["public.utf8-plain-text"] = existingString
        }
        pasteboard.setItems([item], options: [
            .expirationDate: Date().addingTimeInterval(60 * 60 * 24)
        ])
        #endif
    }

    /// 把桥接载荷编码为紧凑的 `GTB1:<base64>` 文本（供 iOS 快捷指令内置「拷贝至剪贴板」回传键盘，100% 绕过 iOS 18/26 后台禁止 App 写剪贴板限制！）
    static func encodeTextTransfer(_ payload: GoutouBridgePayload) -> String? {
        guard let data = try? encoder.encode(payload) else { return nil }
        return textTransferPrefix + data.base64EncodedString()
    }

    static func decodeTextTransfer(_ text: String) -> GoutouBridgePayload? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(textTransferPrefix) else { return nil }
        let b64 = String(trimmed.dropFirst(textTransferPrefix.count))
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? decoder.decode(GoutouBridgePayload.self, from: data)
    }

    static func isTextTransfer(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(textTransferPrefix)
    }

    /// 键盘调用：同时兼容 App Group、自定义 UTI 剪贴板、以及快捷指令「拷贝至剪贴板」传回的 `GTB1:` 载荷。
    static func readLatest(allowPasteboard: Bool = true) -> GoutouBridgePayload? {
        var candidates: [GoutouBridgePayload] = []

        if let url = appGroupFileURL(),
           let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(GoutouBridgePayload.self, from: data) {
            candidates.append(decoded)
        }

        #if canImport(UIKit)
        if allowPasteboard {
            if let data = UIPasteboard.general.data(forPasteboardType: customPasteboardType),
               let decoded = try? decoder.decode(GoutouBridgePayload.self, from: data) {
                candidates.append(decoded)
            }
            if let rawText = UIPasteboard.general.string,
               let decoded = decodeTextTransfer(rawText) {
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
