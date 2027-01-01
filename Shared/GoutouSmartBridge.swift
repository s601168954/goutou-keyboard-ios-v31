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
    /// v5.0.15：打字停顿自动在顶栏弹出 AI 耳语/续写钩子（默认关闭，把顶栏 100% 让给纯净打字，按需开启）
    var proactiveWhisperEnabled: Bool = false
    /// v5.0.17：默认紧凑高度 236pt（38pt 顶栏 + 198pt 键区）；关闭则切回标准 252pt（40pt 顶栏 + 212pt 键区）
    var compactHeightEnabled: Bool = true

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
        clipboardBridgeTransferEnabled: Bool = true,
        proactiveWhisperEnabled: Bool = false,
        compactHeightEnabled: Bool = true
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
        self.proactiveWhisperEnabled = proactiveWhisperEnabled
        self.compactHeightEnabled = compactHeightEnabled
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
        proactiveWhisperEnabled = (try? c.decode(Bool.self, forKey: .proactiveWhisperEnabled)) ?? false
        compactHeightEnabled = (try? c.decode(Bool.self, forKey: .compactHeightEnabled)) ?? true
    }

    private static let v409AutoScanMigratedKey = "goutou.keyboard.prefs.v409.autoscan.migrated"

    private static let updatedAtKey = "goutou.keyboard.prefs.v3.updatedAt"
    /// 键盘在「完全访问」下弹出时报到用
    static let fullAccessSeenKey = "goutou.keyboard.fullAccessSeenAt"

    /// 主 App 和键盘共用一份：共享区与本进程各存一份，谁新用谁的（没开完全访问时键盘写不进共享区）。
    static func load() -> GoutouKeyboardPrefs {
        load(own: .standard, shared: SharedConstants.sharedDefaults)
    }

    static func load(own: UserDefaults, shared: UserDefaults?) -> GoutouKeyboardPrefs {
        guard let shared, shared.data(forKey: storageKey) != nil,
              shared.double(forKey: updatedAtKey) >= own.double(forKey: updatedAtKey)
        else { return load(from: own) }
        return load(from: shared)
    }

    /// 共享区里已经有设置时，就不再听 5 分钟过期的桥接包里那份。
    static var hasSharedCopy: Bool {
        SharedConstants.sharedDefaults?.data(forKey: storageKey) != nil
    }

    static func load(from defaults: UserDefaults) -> GoutouKeyboardPrefs {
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

    func save() {
        save(own: .standard, shared: SharedConstants.sharedDefaults)
    }

    /// 内容没变就不更新时间，免得旧的一端把新的一端盖回去。
    func save(own: UserDefaults, shared: UserDefaults?, now: Date = Date()) {
        let hasStored = own.data(forKey: Self.storageKey) != nil || shared?.data(forKey: Self.storageKey) != nil
        if hasStored, Self.load(own: own, shared: shared) == self {
            if let shared, shared.data(forKey: Self.storageKey) == nil {
                save(to: shared)
                shared.set(own.double(forKey: Self.updatedAtKey), forKey: Self.updatedAtKey)
            }
            return
        }
        for target in [own, shared].compactMap({ $0 }) {
            save(to: target)
            target.set(now.timeIntervalSince1970, forKey: Self.updatedAtKey)
        }
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
            defaults.set(true, forKey: Self.v409AutoScanMigratedKey)
        }
    }
}

// MARK: - 我的画像 / 口癖 / 禁忌的共享副本（不过期，键盘下次弹出就生效）

struct GoutouProfileMirror: Codable, Equatable {
    var updatedAt: TimeInterval = 0
    var selfProfile: GoutouSelfProfile
    var tasteMemory: GoutouTasteMemory
    var toneDNA: GoutouToneDNA
    /// 主 App 里删过规矩 / 清空过口癖的时间：键盘要整份替换，不能再把旧的并回来
    var tasteResetAt: TimeInterval = 0
    var toneResetAt: TimeInterval = 0
    /// 已删除的联系人：键盘里还留着这个人就清掉
    var deletedPersonIDs: [UUID] = []

    static let storageKey = "goutou.shared.profile.v1"

    static func load(from defaults: UserDefaults? = SharedConstants.sharedDefaults) -> GoutouProfileMirror? {
        defaults?.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(GoutouProfileMirror.self, from: $0) }
    }

    /// 主 App 调用：内容有变化才写。
    static func publish(
        selfProfile: GoutouSelfProfile, tasteMemory: GoutouTasteMemory, toneDNA: GoutouToneDNA,
        resetTaste: Bool = false, resetTone: Bool = false, deletedPersonID: UUID? = nil,
        to defaults: UserDefaults? = SharedConstants.sharedDefaults, now: Date = Date()
    ) {
        guard let defaults else { return }
        let old = load(from: defaults)
        var next = old ?? GoutouProfileMirror(selfProfile: selfProfile, tasteMemory: tasteMemory, toneDNA: toneDNA)
        next.selfProfile = selfProfile
        next.tasteMemory = tasteMemory
        next.toneDNA = toneDNA
        let t = now.timeIntervalSince1970
        if resetTaste { next.tasteResetAt = t }
        if resetTone { next.toneResetAt = t }
        if let deletedPersonID {
            next.deletedPersonIDs = Array(([deletedPersonID] + next.deletedPersonIDs).prefix(50))
        }
        guard next != old else { return }
        next.updatedAt = max(t, (old?.updatedAt ?? 0) + 0.001)
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: storageKey) }
    }

    /// 键盘调用：比上次处理过的新才返回。
    static func loadIfNewer(than applied: TimeInterval, from defaults: UserDefaults? = SharedConstants.sharedDefaults) -> GoutouProfileMirror? {
        guard let mirror = load(from: defaults), mirror.updatedAt > applied else { return nil }
        return mirror
    }

    func mergedTaste(local: GoutouTasteMemory, lastApplied: TimeInterval) -> GoutouTasteMemory {
        guard tasteResetAt <= lastApplied else { return tasteMemory }
        var merged = local
        merged.merge(with: tasteMemory)
        return merged
    }

    func mergedTone(local: GoutouToneDNA, lastApplied: TimeInterval) -> GoutouToneDNA {
        guard toneResetAt <= lastApplied else { return toneDNA }
        var merged = toneDNA
        _ = merged.ingest(local.corpus)
        return merged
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
    /// v5.0.3：当轮已验证的有限智能体信号（受限枚举 + 16 位小写十六进制短标识，不含原文/目标）
    var agentSignal: GTAgentSignal? = nil
    /// v5.0.4：白名单智囊洞察胶囊（潜台词枚举 + 结构化硬/软约束 + 第三条路 + 军师自省 + 安全共享梗，绝不含密钥/私密原文）
    var agentInsight: GTAgentInsightCapsule? = nil
    /// v5.0.9：可信 App Group 通道镜像的自定义脱敏敏感词（绝不经不可信剪贴板传出）
    var customPrivacyTerms: [String]? = nil
    /// v5.0.21 (3.3)：主 App 8 种关系标签直传键盘（缺省为 nil，键盘默认按「普通熟人」中性处理，绝不推断为恋爱）
    var activePersonRelationship: String? = nil

    /// 生成严格遵循白名单的通用剪贴板安全胶囊（绝不带出 apiKey/baseURL/model/selfProfile/toneDNA/memories/tasks/目标/私密原文！G07-01）
    func sanitizedForUntrustedPasteboard(now: Date = Date()) -> GoutouBridgePayload {
        let issued = issuedAt ?? now
        let exp = min(
            expiresAt ?? issued.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds),
            issued.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds)
        )
        let safeSignal = GoutouSmartBridge.sanitizeAgentSignal(agentSignal)
        let effectiveDecision: GoutouActionDecision = {
            if safeSignal?.kind == .stop { return .hold }
            if let explicit = decision { return explicit }
            if let sr = smartReply {
                return sr.replies.isEmpty ? .hold : .offer
            }
            return .keep
        }()
        let suppressReplies = (effectiveDecision == .hold || safeSignal?.kind == .stop)
        let safeReply: GoutouSmartReplyPacket? = smartReply.map { sr in
            let cleanedPerson = GoutouContactNameSanitizer.clean(sr.personName)
            let safePersonName = String((cleanedPerson.isEmpty ? sr.personName : cleanedPerson).prefix(24))
            return GoutouSmartReplyPacket(
                personName: safePersonName,
                analysis: String(sr.analysis.prefix(80)),
                tone: String(sr.tone.prefix(24)),
                replies: suppressReplies ? [] : sr.replies,
                messages: [], // 通用剪贴板不暴露全量聊天历史或原文（G07-01）
                generatedAt: sr.generatedAt,
                fingerprint: sr.fingerprint,
                matchedGuides: nil,
                subtext: sr.subtext.map { String($0.prefix(60)) },
                followUps: nil,
                replyOptions: suppressReplies ? [] : sr.replyOptions,
                visualCue: sr.visualCue.map { String($0.prefix(60)) },
                pitfallWarning: sr.pitfallWarning.map { String($0.prefix(60)) },
                worldContextNote: nil
            )
        }
        let safeActivePersonName: String? = activePersonName.flatMap { raw in
            let cleaned = GoutouContactNameSanitizer.clean(raw)
            let candidate = cleaned.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
            return candidate.isEmpty ? nil : String(candidate.prefix(24))
        }
        let safeInsight: GTAgentInsightCapsule? = (safeSignal?.kind == .stop) ? nil : agentInsight?.sanitized(now: issued)
        return GoutouBridgePayload(
            updatedAt: issued,
            smartReply: safeReply,
            prefs: nil,           // 不从通用剪贴板修改偏好/权限
            config: nil,          // 绝对禁止带出模型地址或 API Key！
            activePersonName: safeActivePersonName,
            activePersonMemories: nil, // 禁止经通用剪贴板暴露私人记忆！
            toneDNA: nil,
            reminders: nil,
            investmentCalibration: nil,
            investmentBadge: investmentBadge.map { String($0.prefix(24)) },
            customSkills: nil,
            lovePlaybook: nil,
            activePersonID: activePersonID,
            agentMissions: nil,   // 禁止经通用剪贴板暴露任务列表！
            selfProfile: nil,     // 禁止经通用剪贴板暴露个人档案！
            tasteMemory: nil,
            storyline: nil,
            lastTurnDiff: nil,
            version: version ?? 2,
            eventID: eventID,     // 保持原值（旧包不随机伪造 UUID，避免每次解码破坏去重）
            issuedAt: issued,
            expiresAt: exp,
            sessionRef: sessionRef,
            revision: revision,   // 保持原值（不伪造 1，避免误伤按人隔离的修订号）
            decision: effectiveDecision,
            publicSnapshot: nil,           // 禁止经通用剪贴板带出事实摘要/原文
            activeDelegationSummary: nil,  // 禁止经通用剪贴板透传委托目标或任务
            fromUntrustedPasteboard: true,
            agentSignal: safeSignal,
            agentInsight: safeInsight,
            customPrivacyTerms: nil,
            activePersonRelationship: activePersonRelationship.map { String($0.prefix(16)) }
        )
    }
}

/// 免费 Apple ID 与付费开发者双通的 App ↔ Keyboard 静默同步桥（v5.0.3 安全加固版）。
///
/// 1. App Group 共享目录（仅受保护容器可用时）可写受控内部同步（仍严禁明文密钥）；
/// 2. 通用剪贴板（`com.goutou.smart-bridge.v1` 与 `GTB1:`）严格实行**白名单零密钥胶囊**：
///    绝不序列化 `apiKey` / `baseURL` / `selfProfile` / 私人记忆 / 任务清单 / 目标 / 原文；
///    最终编码硬限 `≤ 8192` 字节、签发有效期 `≤ 300` 秒、跨通道幂等去重、按联系人与通道隔离 `revision`！
enum GoutouSmartBridge {

    static let customPasteboardType = "com.goutou.smart-bridge.v1"
    static let textTransferPrefix = "GTB1:"
    static let bridgeDirectory = "com.example.goutouinput.bridge"
    static let bridgeFilename = "smart_bridge_v3.json"
    static let maxPasteboardCapsuleBytes = 8192
    static let maxPasteboardTTLSeconds: TimeInterval = 300
    static let maxFutureClockSkewSeconds: TimeInterval = 30
    private static let maxConsumedEventRecords = 512
    private static let lastConsumedKey = "goutou.smartbridge.lastUpdatedAt"
    private static let lastConsumedByScopeKey = "goutou.smartbridge.lastUpdatedByScope.v3"
    private static let consumedEventIDsKey = "goutou.smartbridge.consumedEventIDs.v2"
    private static let lastAppliedRevisionsByScopeKey = "goutou.smartbridge.lastAppliedRevByScope.v3"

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

    /// 校验 `GTAgentSignal.token` 必须为严格 16 位小写十六进制，杜绝任何原文或摘要混入。
    static func isValidAgentSignalToken(_ token: String) -> Bool {
        guard token.count == 16 else { return false }
        return token.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) || // '0'...'9'
            (scalar.value >= 0x61 && scalar.value <= 0x66)    // 'a'...'f'
        }
    }

    /// 清洗并校验跨进程传输的 `GTAgentSignal`：非法 token 直接丢弃，分数仅在可信且 0...100 内保留。
    static func sanitizeAgentSignal(_ signal: GTAgentSignal?) -> GTAgentSignal? {
        guard let signal, isValidAgentSignalToken(signal.token) else { return nil }
        let validScore: Int? = {
            guard signal.reliable, !signal.repeated, let s = signal.score, (0...100).contains(s) else {
                return nil
            }
            return s
        }()
        return GTAgentSignal(
            kind: signal.kind,
            token: signal.token,
            previous: signal.previous,
            reliable: signal.reliable,
            repeated: signal.repeated,
            score: validScore
        )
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
    /// 先逐条删去尾部完整候选；若仍超限则清理次要文案或 `smartReply`（始终保留 `agentSignal` 状态，绝不截断半条候选！）。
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
        // v5.0.9：优先裁掉次要分析文案与冗余字段，尽力保住每一条完整候选回复！
        while current.2 > maxPasteboardCapsuleBytes {
            if var sr = safe.smartReply, (sr.visualCue != nil || sr.subtext != nil || sr.pitfallWarning != nil) {
                sr.visualCue = nil
                sr.subtext = nil
                sr.pitfallWarning = nil
                safe.smartReply = sr
            } else if safe.agentInsight != nil {
                safe.agentInsight = nil
            } else if safe.publicSnapshot != nil {
                safe.publicSnapshot = nil
            } else if safe.activeDelegationSummary != nil {
                safe.activeDelegationSummary = nil
            } else if var sr = safe.smartReply, let opts = sr.replyOptions, !opts.isEmpty {
                sr.replyOptions = nil
                safe.smartReply = sr
            } else if var sr = safe.smartReply, !sr.replies.isEmpty {
                sr.replies.removeLast()
                safe.smartReply = sr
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
        // 通道 1：App Group（受保护共享容器可用时写受控内部数据，严禁带出凭据并校验 agentSignal）
        if let url = appGroupFileURL() {
            var groupSafe = payload
            groupSafe.config = nil // 凭据不经 JSON 桥包同步
            groupSafe.fromUntrustedPasteboard = false
            groupSafe.agentSignal = sanitizeAgentSignal(payload.agentSignal)
            groupSafe.agentInsight = (groupSafe.agentSignal?.kind == .stop) ? nil : payload.agentInsight?.sanitized()
            if groupSafe.agentSignal?.kind == .stop {
                groupSafe.decision = .hold
                if var sr = groupSafe.smartReply {
                    sr.replies = []
                    sr.replyOptions = []
                    groupSafe.smartReply = sr
                }
            }
            if let data = try? encoder.encode(groupSafe) {
                let dir = url.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
                GoutouDarwinIPC.post(.liveStateChanged)
            }
        }

        // 通道 2：自定义 UTI 剪贴板通道（严格白名单零密钥胶囊 ≤ 8 KiB；纯设置/偏好同步不覆写通用剪贴板）
        let hasPasteboardPayloads = (payload.smartReply != nil || payload.agentSignal != nil || payload.agentInsight != nil || payload.decision == .hold)
        guard allowGeneralPasteboard, hasPasteboardPayloads else { return }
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

    /// 把白名单零密钥安全胶囊编码为紧凑的 `GTB1:<base64>` 文本（硬限 ≤ 8192 UTF-8 字节，绝不含 apiKey/个人档案/记忆/任务/目标/原文！G07-01）。
    static func encodeTextTransfer(_ payload: GoutouBridgePayload, now: Date = Date()) -> String? {
        fitPasteboardCapsule(payload, asTextTransfer: true, now: now)?.textTransfer
    }

    /// 解码并按不可信输入严格校验通用剪贴板载荷（大小 ≤ 8192 字节、未过期 ≤ 300s、无未来伪造时间，且剥离一切敏感配置/档案/目标/原文！G07-02/G07-06/G07-07）。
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
        // 强制按不可信来源剥离所有配置/档案/历史/任务/目标，即使收到旧版剪贴板包也绝不越权！（G07-02）
        var safe = raw.sanitizedForUntrustedPasteboard(now: issued)
        safe.fromUntrustedPasteboard = true
        return safe
    }

    static func isTextTransfer(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(textTransferPrefix)
    }

    /// 通道 × 联系人隔离键：
    /// 1. 可信通道（App Group）与临时/不可信剪贴板通道分开，防止剪贴板伪造高修订号锁死可信通道；
    /// 2. 不同联系人按 `activePersonID`（或 `sessionRef`）隔离，无明确 ID 的临时会话独立归入 `ephemeral`，杜绝互相拒包！
    private static func channelNamespace(for payload: GoutouBridgePayload) -> String {
        (payload.fromUntrustedPasteboard == true) ? "untrusted" : "trusted"
    }

    private static func contactScope(for payload: GoutouBridgePayload) -> String {
        if let pid = payload.activePersonID {
            return "person:\(pid.uuidString)"
        }
        if let sid = payload.sessionRef {
            return "session:\(sid.uuidString)"
        }
        return "ephemeral"
    }

    private static func revisionScopeKey(for payload: GoutouBridgePayload) -> String {
        "\(channelNamespace(for: payload))::\(contactScope(for: payload))"
    }

    /// 跨通道确定性去重键：
    /// - 新包使用 `eventID`（跨 App Group / UTI / GTB1 共享，同一事件最多应用一次，G07-04）；
    /// - 缺 `eventID` 的旧包使用基于内容与时间戳的确定性签名，避免轮询或开关切换导致重复消费。
    private static func deduplicationKey(for payload: GoutouBridgePayload) -> String {
        if let evID = payload.eventID {
            return "ev:\(evID.uuidString)"
        }
        let issuedMs = Int64(((payload.issuedAt ?? payload.updatedAt).timeIntervalSince1970 * 1000).rounded())
        let fp = payload.smartReply?.fingerprint ?? ""
        let sigTok = payload.agentSignal?.token ?? ""
        let dec = payload.decision?.rawValue ?? ""
        let rev = payload.revision.map(String.init) ?? ""
        return "legacy:\(channelNamespace(for: payload)):\(contactScope(for: payload)):\(issuedMs):\(fp):\(sigTok):\(dec):\(rev)"
    }

    /// 跨通道（group / uti / GTB1）幂等与版本校验门禁：
    /// - 同一 eventID 跨三通道与重启仅应用一次（G07-04）；
    /// - 修订号按「通道信任度 × 联系人」隔离，同联系人同通道的旧 revision 拒绝覆盖新版本（G07-05），不同联系人互不拒包；
    /// - 缺 `eventID` 的旧包与临时通道同样保持幂等去重，不被开关切换破坏。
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
        let scopeKey = revisionScopeKey(for: payload)
        if let incomingRev = payload.revision {
            let currentRev = loadLastRevision(for: scopeKey, from: defaults)
            if currentRev > 0 && incomingRev < currentRev {
                return false
            }
        }
        let dedupKey = deduplicationKey(for: payload)
        let consumed = loadConsumedEvents(from: defaults, now: now)
        if payload.fromUntrustedPasteboard != true, let evID = payload.eventID {
            // v5.0.9：可信 App Group 通道允许对同一 eventID 已到达的不可信剪贴板包做一次“升级补全”，
            // 一旦可信包消费完成则双键同时锁死，绝不重放！
            if consumed["ev:\(evID.uuidString):trusted"] != nil {
                return false
            }
            return true
        }
        if consumed[dedupKey] != nil {
            return false
        }
        if payload.eventID != nil {
            return true
        }
        return isNewer(payload, defaults: defaults)
    }

    static func recordAccepted(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard, now: Date = Date()) {
        let scopeKey = revisionScopeKey(for: payload)
        markConsumed(payload, defaults: defaults)
        if let incomingRev = payload.revision {
            let currentRev = loadLastRevision(for: scopeKey, from: defaults)
            if incomingRev >= currentRev {
                saveLastRevision(incomingRev, for: scopeKey, to: defaults)
            }
        }
        let dedupKey = deduplicationKey(for: payload)
        var consumed = loadConsumedEvents(from: defaults, now: now)
        let ts = now.timeIntervalSince1970
        consumed[dedupKey] = ts
        if payload.fromUntrustedPasteboard != true, let evID = payload.eventID {
            consumed["ev:\(evID.uuidString):trusted"] = ts
        }
        if consumed.count > maxConsumedEventRecords {
            let sorted = consumed.sorted { $0.value > $1.value }.prefix(maxConsumedEventRecords)
            consumed = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
        }
        defaults.set(consumed, forKey: consumedEventIDsKey)
    }

    private static func loadLastRevision(for scopeKey: String, from defaults: UserDefaults) -> UInt64 {
        let map = (defaults.dictionary(forKey: lastAppliedRevisionsByScopeKey) as? [String: String]) ?? [:]
        return map[scopeKey].flatMap(UInt64.init) ?? 0
    }

    private static func saveLastRevision(_ revision: UInt64, for scopeKey: String, to defaults: UserDefaults) {
        var map = (defaults.dictionary(forKey: lastAppliedRevisionsByScopeKey) as? [String: String]) ?? [:]
        map[scopeKey] = String(revision)
        defaults.set(map, forKey: lastAppliedRevisionsByScopeKey)
    }

    private static func loadConsumedEvents(from defaults: UserDefaults, now: Date) -> [String: Double] {
        let raw = (defaults.dictionary(forKey: consumedEventIDsKey) as? [String: Double]) ?? [:]
        // 保留 24 小时内的消费记录，覆盖 300s 剪贴板有效期并支持跨重启/切开关防重放
        let cutoff = now.timeIntervalSince1970 - 86400
        return raw.filter { $0.value >= cutoff }
    }

    /// 键盘调用：同时兼容 App Group、自定义 UTI 剪贴板、以及快捷指令「拷贝至剪贴板」传回的 `GTB1:` 安全胶囊。
    /// 同一事件或相近时间戳下优先选择可信 App Group 通道，避免不可信剪贴板覆盖可信容器。
    static func readLatest(allowPasteboard: Bool = true, now: Date = Date()) -> GoutouBridgePayload? {
        var candidates: [GoutouBridgePayload] = []

        if let url = appGroupFileURL(),
           let data = try? Data(contentsOf: url),
           var decoded = try? decoder.decode(GoutouBridgePayload.self, from: data) {
            decoded.fromUntrustedPasteboard = false
            decoded.config = nil
            decoded.agentSignal = sanitizeAgentSignal(decoded.agentSignal)
            decoded.agentInsight = (decoded.agentSignal?.kind == .stop) ? nil : decoded.agentInsight?.sanitized()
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

        return candidates.max { lhs, rhs in
            if let lID = lhs.eventID, let rID = rhs.eventID, lID == rID {
                let lhsTrusted = (lhs.fromUntrustedPasteboard != true)
                let rhsTrusted = (rhs.fromUntrustedPasteboard != true)
                if lhsTrusted != rhsTrusted {
                    return !lhsTrusted && rhsTrusted
                }
            }
            let delta = lhs.updatedAt.timeIntervalSince(rhs.updatedAt)
            if abs(delta) > 0.001 {
                return delta < 0
            }
            let lhsTrusted = (lhs.fromUntrustedPasteboard != true)
            let rhsTrusted = (rhs.fromUntrustedPasteboard != true)
            if lhsTrusted != rhsTrusted {
                return !lhsTrusted && rhsTrusted
            }
            let lhsScore = (lhs.agentSignal != nil ? 2 : 0) + (lhs.smartReply != nil ? 1 : 0)
            let rhsScore = (rhs.agentSignal != nil ? 2 : 0) + (rhs.smartReply != nil ? 1 : 0)
            return lhsScore < rhsScore
        }
    }

    /// 判断某份载荷是否比本端同通道同联系人的上次同步更新。
    static func isNewer(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard) -> Bool {
        let scopeKey = revisionScopeKey(for: payload)
        let map = (defaults.dictionary(forKey: lastConsumedByScopeKey) as? [String: Double]) ?? [:]
        let last = map[scopeKey] ?? 0
        return payload.updatedAt.timeIntervalSince1970 > last + 0.01
    }

    static func markConsumed(_ payload: GoutouBridgePayload, defaults: UserDefaults = .standard) {
        let scopeKey = revisionScopeKey(for: payload)
        let incoming = payload.updatedAt.timeIntervalSince1970
        var map = (defaults.dictionary(forKey: lastConsumedByScopeKey) as? [String: Double]) ?? [:]
        let existing = map[scopeKey] ?? 0
        if incoming >= existing {
            map[scopeKey] = incoming
            defaults.set(map, forKey: lastConsumedByScopeKey)
        }
        let globalExisting = defaults.double(forKey: lastConsumedKey)
        if incoming >= globalExisting {
            defaults.set(incoming, forKey: lastConsumedKey)
        }
    }
    private static func appGroupFileFingerprint() -> String? {
        guard let url = appGroupFileURL(),
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return nil
        }
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        return "\(Int64((mtime * 1000).rounded())):\(size)"
    }

    /// 供低功耗监听端做 O(1) stat 变化探测，避免无更新时每 0.2s 在主线程反序列化 100KB JSON。
    static func currentAppGroupFileStamp() -> String? {
        appGroupFileFingerprint()
    }
}

#if canImport(UIKit)
/// 轻量事件/低功耗桥接监听器：仅观察 `UIPasteboard.general.changeCount` 整数变化（绝不触发 iOS 粘贴提示），
/// App Group 文件仅在 `stat(mtime,size)` 真正变化或低频兜底（≥2s）时才触发解码，彻底消除 5Hz 主线程 I/O 风暴！
final class GoutouSmartBridgeWatcher {
    static let defaultIntervalSeconds: Double = 0.2

    private var source: DispatchSourceTimer?
    private var lastChangeCount: Int = -1
    private var lastGroupStamp: String?
    private var groupCheckTicks: Int = 0

    func start(
        intervalSeconds: Double = GoutouSmartBridgeWatcher.defaultIntervalSeconds,
        onSmartBridgeChange: @escaping () -> Void,
        onPlainClipboardChange: @escaping () -> Void,
        onPeriodicGroupCheck: @escaping () -> Void
    ) {
        stop()
        lastChangeCount = UIPasteboard.general.changeCount
        lastGroupStamp = GoutouSmartBridge.currentAppGroupFileStamp()
        groupCheckTicks = 0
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
                self.groupCheckTicks += 1
                // 每 5 拍 (~1s) 做一次极轻量 stat 对比，仅当共享文件 mtime/size 真正改变时才触发 JSON 读取！
                if self.groupCheckTicks >= 5 {
                    self.groupCheckTicks = 0
                    let stamp = GoutouSmartBridge.currentAppGroupFileStamp()
                    if stamp != self.lastGroupStamp {
                        self.lastGroupStamp = stamp
                        onPeriodicGroupCheck()
                    }
                }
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
