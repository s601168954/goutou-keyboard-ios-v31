import Foundation
import UIKit

/// 狗头军师 iOS 键盘。纯系统控件 + Auto Layout，不联网、不读剪贴板。
///
/// 两种布局：
/// - 英文 26 键（原有实现，行为不变）
/// - 中文九键（对标 Android 稳定版布局；候选来自 GoutouPinyinTable，输入状态在 NineKeyInputEngine）
@objc private protocol GoutouDynamicURLOpener {
    @objc(openURL:options:completionHandler:)
    func goutou_openURL(_ url: URL, options: [String: Any], completionHandler: ((Bool) -> Void)?)
}

final class KeyboardViewController: UIInputViewController {

    // MARK: - 英文 26 键（照 iOS 系统键盘排）

    private enum EnglishPage { case letters, numbers, symbols }

    private let englishKeyHeight: CGFloat = 44
    private let englishSpacing: CGFloat = 6
    private let englishHeight: CGFloat = 252
    private weak var englishContainer: UIView?
    private var heightConstraint: NSLayoutConstraint?

    private var englishPage: EnglishPage = .letters
    private var shiftOn = false

    private let englishLetterRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private let englishNumberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "￥", "&", "@", "\""],
    ]
    private let englishSymbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "·"],
    ]
    private let englishPunctuationRow = [".", ",", "?", "!", "'"]

    // MARK: - 布局模式（新增）

    private enum Mode: String {
        case chineseNineKey
        case chineseFullPinyin
        case englishQWERTY
    }

    private enum WeTypeOverlay: Equatable {
        case none
        case candidates
        case symbols
        case numbers
        case clipboard
        case emoji
        case quickMenu
        case deluxeHub
    }

    private static let modeStorageKey = "goutou.keyboard.mode"
    private static let lastChineseModeKey = "goutou.keyboard.lastChineseMode"
    /// v5.0.17 紧凑人体工学尺寸（默认 236pt = 38pt 顶栏 + 198pt 键区；设置可切标准 252pt = 40pt + 212pt）。
    /// 经典全屏军师面板保持 302pt 兼容 GoutouPanelTests。
    private var weTypeIdleHeight: CGFloat { keyboardPrefs.compactHeightEnabled ? 236 : 252 }
    private var weTypeComposingHeight: CGFloat { weTypeIdleHeight }
    private var weTypeSmartHeight: CGFloat { weTypeIdleHeight }
    private let deluxeHubHeight: CGFloat = 332
    private let mentorPanelHeight: CGFloat = 302
    private var nineKeyHeight: CGFloat { weTypeIdleHeight }

    /// v5.0.17：常驻游戏模式「选词 → 自由删增 → 实发回流」闭环状态
    struct ActiveAdoptedDraft: Equatable {
        let contactName: String
        let candidateID: String
        let originalCandidate: String
        var latestDraftText: String
        let documentID: UUID
        let insertedAt: Date
    }
    private var isShowingLiveContactSwitcher = false
    private var activeLiveCandidateIDs: [String] = []
    private var activeLiveIntimacyScore: Int?
    private var activeLiveStage: String = ""
    private var activeLiveStopLossLevel: Int = 0
    private var activeLiveProbeQuestion: String = ""
    private var activeAdoptedDraft: ActiveAdoptedDraft?
    private var lastObservedHostDraftBefore: String = ""
    private var lastObservedHostDraftDocID: UUID?
    private var lastBackspaceTimestamp: CFTimeInterval = 0
    /// 仅单测拦截实发回流上报
    var onSentFeedbackReportedForTesting: ((String, String, String, String, String) -> Void)?
    /// 原生 iOS 内联拼音高亮（setMarkedText）状态标记 + 英文双击空格句号时间戳 + v5.0.12 输入会话/防打断守卫
    private var typingSessionGuard = GoutouTypingInterruptionGuard()
    private var hasMarkedComposingText: Bool { typingSessionGuard.markedTextTracker.isMarked }
    private var activeComposingSnapshot: GoutouComposingSnapshot?
    private var composingSnapshotCacheKey: String = ""
    private var lastEnglishSpaceTime: CFTimeInterval = 0
    /// v5.0.21：2.3 回车/换行防误发冷却守卫 + 2.6 外部变动基线追踪
    private var returnKeyGuard = GoutouReturnKeyGuard()
    private var lastNineKeyComposingFlag = false
    private var ownProxyMutationSuppressUntil: CFTimeInterval = 0
    private var composingBaseBefore: String = ""
    private var composingBaseAfter: String = ""
    private var hasRecordedComposingBase = false
    private var hostEchoedMarkedText = false

    private let bridgeWatcher = GoutouSmartBridgeWatcher()

    private var mode: Mode = .chineseNineKey
    private var lastChineseMode: Mode = .chineseNineKey
    private var page: NineKeyPage = .nineKey
    private var nineKeyEngine = NineKeyInputEngine()
    private var fullPinyinEngine = FullPinyinInputEngine()
    private weak var weTypeTopBar: WeTypeTopBarView?
    private weak var contentAreaView: UIView?
    private weak var nineKeyView: NineKeyKeyboardView?
    private weak var fullKeyboardView: FullPinyinKeyboardView?
    private weak var candidateGridView: WeTypeCandidateGridView?
    private weak var symbolPanelView: WeTypeSymbolPanelView?
    private weak var numberPadView: WeTypeNumberPadView?
    private weak var clipboardPanelView: WeTypeClipboardPanelView?
    private weak var emojiPickerView: EmojiPickerView?
    private weak var quickMenuView: WeTypeQuickMenuView?
    private weak var deluxeHubView: GoutouDeluxeHubView?
    private var activeOverlay: WeTypeOverlay = .none
    private var isEmojiVisible = false
    private var keyboardPrefs: GoutouKeyboardPrefs = .load()
    private var activeSmartReplies: [String] = [] {
        didSet {
            guard activeSmartReplies != oldValue else { return }
            if activeSmartReplies.isEmpty || !isStreamingCandidates { areSmartRepliesCollapsed = false }
            if !activeSmartReplies.isEmpty { isLiveReplyGenerating = false }
        }
    }
    /// v5.0.21 (4.7)：你开始打字，AI 候选就收成小按钮，清空输入框后恢复
    private var areSmartRepliesCollapsed = false
    private var activeReplyOptions: [GoutouAgentReplyOption] = []
    private var activeSmartPersonName: String?
    /// v5.0.21 (3.3)：当前联系人关系标签（缺省为 nil -> 默认「普通熟人」，绝不推断为恋爱）
    private var activeSmartPersonRelationship: String?
    /// v5.0.21 (3.2/3.7)：保留最近一次选中的语气和可重试动作，失败时草稿与语气不丢失
    private var lastSelectedToneHint: String?
    private enum LastFailedGenerationAction {
        case quickNext(overrideText: String?)
        case regenerate
        case tone(toneHint: String, draft: String)
        case rewrite(draft: String, tone: String)
        case askBrain(query: String, draft: String)
    }
    private var lastFailedGenerationAction: LastFailedGenerationAction?
    private var lastFailureReason: String?
    private var activeSmartHeadline: String = ""
    private var activeSmartSubtext: String = ""
    private var activeSmartGuides: [String] = []
    private var activeSmartFollowUps: [String] = []
    private var activeRewriteDraft: String = ""
    private var activeRewriteReplies: [String] = []
    private var activeSimulationReport: GoutouAdversarialSimulation?
    private var activeAgentMissions: [GoutouAgentMission] = GoutouAgentMissionStore.load()
    /// v5.0.0：键盘即智能体核心状态（视觉/避坑/实景情报 + 目标模式 + 两步预演 + 待发胶囊 + 跨天剧情 + 跨屏差分 + 品味记忆 + 活体耳语 + 私密问军师）
    private var activeVisualCue: String?
    private var activePitfallWarning: String?
    private var activeWorldContextNote: String?
    private var activeGoalMode: GoutouGoalMode = .auto
    private var activeTwoStepPreview: GoutouTwoStepPreview?
    private var activePendingCapsule: GoutouPendingDraftCapsule? = GoutouPendingDraftCapsule.load()
    private var activeStoryline: GoutouRollingStoryline?
    private var activeTurnDiff: GoutouTurnDiffReport?
    private var selfProfile: GoutouSelfProfile = GoutouSelfProfile.load()
    private var tasteMemory: GoutouTasteMemory = GoutouTasteMemory.load()
    private var activeAgentChatMessages: [GoutouKeyboardAgentMessage] = []
    private var activeWhisperCue: GoutouWhisperCue = .silent
    private var dismissedWhisperDraft: String?
    private var isPrivateAgentInputActive: Bool = false
    private var isPrivateGoalInputMode: Bool = false
    private var privateAgentQuery: String = ""
    // MARK: - v5.0.3 键盘私密跟进目标会话（仅留键盘本地，绝不跨进程/不发模型/不写宿主）
    private var goalDefaults: UserDefaults = .standard
    private lazy var goalSession: GTGoalSession = GTGoalSession(defaults: goalDefaults)
    private lazy var draftAdvisor: GoutouDraftAdvisor = GoutouDraftAdvisor(defaults: goalDefaults)
    /// v5.0.5：按人持久硬约束账本 + 按人持久 ReAct 对话账本 + System 0 上下文提权 + 3 回合品味晋升确认
    private lazy var keyboardConstraintLedger: GTKeyboardConstraintLedger = GTKeyboardConstraintLedger(defaults: goalDefaults)
    private lazy var agentChatStore: GTKeyboardAgentChatStore = GTKeyboardAgentChatStore(defaults: goalDefaults)
    private let contextLexiconBooster = GoutouContextLexiconBooster()
    private var pendingTastePromotion: GTPendingTastePromotion?
    private var currentContactLocalMemories: [String] = []
    private var lastRecordedWhisperKey: String?
    private var boundGoalPersonID: UUID?
    private var activeAgentSignal: GTAgentSignal?
    private var lastObservedSignalToken: String?
    private var lastAuthorizedGoalAction: GTGoalAction?
    private var pendingUntrustedPersonID: UUID?
    private var pendingUntrustedPersonName: String?
    private var pendingUntrustedSignal: GTAgentSignal?
    private var pendingUntrustedInsight: GTAgentInsightCapsule?
    private var pendingUntrustedExpiresAt: Date?
    private var activeAgentInsight: GTAgentInsightCapsule?
    private var reflectionAcknowledged: Bool = false
    private var ephemeralSignalScore: Int?
    private var ephemeralSignalScorePersonID: UUID?
    private var stoppedUnboundPersonIDs: Set<UUID> = []
    /// 仅供 UIKit 集成测试观察宿主文本写入、内联标记、词频学习与 v5.0.4/v5.0.12 控制器状态（生产默认 nil，零开销）
    var onHostTextInsertedForTesting: ((String) -> Void)?
    var onHostNewlineInsertedForTesting: (() -> Void)?
    var onHostDeleteBackwardForTesting: (() -> Void)?
    var onSetMarkedTextForTesting: ((String, UUID) -> Void)?
    var onUnmarkTextForTesting: ((UUID) -> Void)?
    var onFrequencyRecordForTesting: ((String, String, String?) -> Void)?
    var documentIdentifierOverrideForTesting: UUID?
    var hostDraftOverrideForTesting: String?
    var hostAfterOverrideForTesting: String?
    var hostSelectedOverrideForTesting: String?
    var nowProviderForTesting: (() -> TimeInterval)?
    var currentAgentInsightForTesting: GTAgentInsightCapsule? { activeAgentInsight }
    /// v5.0.6：Goutou Code 共享工作区、<5ms Darwin IPC 监听与实时工具流轨迹
    private var workspaceForAgent: GoutouOSWorkspace = .shared
    private var darwinIPCTokens: [GoutouDarwinIPC.ObserverToken] = []
    private var activeLiveHarnessTrace: [GoutouHarnessTraceItem] = []
    private var activeHarnessTask: Task<Void, Never>?
    /// v5.0.7：Goutou OS Ultra 顶栏外科手术 Diff + 并发多专家辩论状态 + 0.12s 预推演命中
    private var activeInlineDiffProposal: GoutouInlineDiffProposal?
    private var showingInlineDiffUndo: Bool = false
    private var inlineDiffUndoWorkItem: DispatchWorkItem?
    /// v5.0.8：Goutou Sovereign OS 顶栏语义/旧梗幽灵续写 + 异步语义 Tab 防抖
    private var activeGhostTabProposal: GoutouGhostTabProposal?
    private var showingGhostTabUndo: Bool = false
    private var ghostTabUndoWorkItem: DispatchWorkItem?
    private var semanticTabDebounceWorkItem: DispatchWorkItem?
    private var semanticTabGeneration: UInt64 = 0
    private var lastScheduledSemanticDraft: String = ""
    private var dismissedGhostTabDraft: String?
    /// v5.0.9：每联系人内存缓存（杜绝每次按键读 App Group 磁盘 JSON，0ms 响应）+ 剪贴板 changeCount 门禁 + 快捷指令 loading 自动超时回收
    private var cachedDossierPersonID: UUID?
    private var cachedDossier: GoutouPersonDossier?
    private var cachedCallbacksPersonID: UUID?
    private var cachedCallbacks: [GoutouSharedCallbackItem] = []
    private var cachedConstraintsKey: String?
    private var cachedConstraints: [GTPlanConstraintSummary] = []
    private var lastRecordedPasteboardChangeCount: Int = -1
    private var shortcutLoadingResetWorkItem: DispatchWorkItem?
    private var suppressSelectionInvalidationUntil: CFTimeInterval = 0
    /// v5.0.10：PC 微信无感伴侣实时收件箱状态（樱花内网穿透 / 局域网零截屏自动切人 + 预生成回复同步）
    private var lastLiveInboxRevision: Int = 0
    private var lastLiveInboxPollAt: CFTimeInterval = 0
    /// v5.0.21 (4.1)：键盘可见且空闲时常驻的长轮询
    private let liveInboxPoller = GoutouLiveInboxLongPoller()
    private var liveInboxFetchForTesting: GoutouLiveInboxLongPoller.Fetch?
    private var liveInboxNeedsFullSync = true
    private var isKeyboardOnScreen = false
    /// v5.0.21 (4.2)：本输入框是否已认定在和谁聊。未锁定时电脑来的候选直接显示并锁定；锁定后只认这个人
    private var isLiveContactLocked = false
    private var isLiveContactAutoBound = false
    private var activeLiveRepliesFingerprint = ""
    /// 已经用过 / 关掉 / 回答过的那批候选，不再自动弹回来
    private var consumedLiveRepliesFingerprint = ""
    /// v5.0.21 (4.3)：自动换候选的时刻，0.6 秒内的点击不算数
    private var lastAutoCandidateSwapAt: TimeInterval = -.infinity
    /// 当前这串拼音里已经一段段选出来的部分
    private var composedRun: [(text: String, syllables: [String])] = []
    private static let autoCandidateTapShieldSeconds: TimeInterval = 0.6
    private var isReleasingDeferredUpdates = false
    private enum BrainReachability { case unknown, online, badPassword, offline }
    private var brainReachability: BrainReachability = .unknown
    private var isPCModelMissing = false
    private var isLiveReplyGenerating = false
    private var pasteboardCountAtDraftObservation = -1
    private var activeLiveContacts: [GoutouLiveContactSummary] = []
    private var activeLiveCompanionDetail: String?
    private var lastAutoStreamedLiveFingerprint: String = ""
    private var activeLiveSpecialists: [GoutouSpecialistVerdict] = []
    private var activePrefetchMatch: GoutouPrefetchMatch?
    private var activeTimingAdvice: String = ""
    private var toneDNA: GoutouToneDNA = GoutouToneDNA.load()
    private var activeReminders: [GoutouMemoryReminder] = []
    private var activeInvestmentBadge: String?
    private var activeInvestmentCalibration: String = ""
    private var activeStrategicIntentTitle: String?
    private var activeStrategicIntentInstruction: String?
    private var activeLovePlaybook: GoutouLovePlaybook?
    private var bridgePersonID: UUID?
    private var bridgeMemories: [String] = []
    private var smartRequestID = UUID()
    private var lastTextChangeSyncTime: CFTimeInterval = 0

    private static let localPersonMemoriesStorageKey = "goutou.keyboard.local_person_memories.v1"
    private let fallbackDocumentID = UUID()
    private var lastObservedProxyDocumentID: UUID?
    private static let documentIdentifierSelector = NSSelectorFromString("documentIdentifier")

    /// 安全读取 `UITextDocumentProxy.documentIdentifier`：
    /// UIKit 头文件将该属性标为 nonnull `NSUUID *`，但在独立测试宿主或键盘冷启动 XPC 尚未就绪时
    /// `_UITextDocumentInterface.documentIdentifier` 会返回 `nil`，直接属性访问会触发 Swift 强解包崩溃。
    /// 通过 `NSObject.perform(_:)` 按可空 ObjC 返回值安全读取，零崩溃且兼容真实宿主与 ARM64e PAC。
    private func liveProxyDocumentID() -> UUID? {
        guard let proxyObject = textDocumentProxy as? NSObject,
              proxyObject.responds(to: Self.documentIdentifierSelector),
              let raw = proxyObject.perform(Self.documentIdentifierSelector)?.takeUnretainedValue() else {
            return nil
        }
        if let uuid = raw as? UUID { return uuid }
        if let nsuuid = raw as? NSUUID { return nsuuid as UUID }
        return nil
    }

    private var effectiveDocumentID: UUID {
        if let override = documentIdentifierOverrideForTesting {
            return override
        }
        if let live = liveProxyDocumentID() {
            return live
        }
        return lastObservedProxyDocumentID ?? fallbackDocumentID
    }

    private var effectiveHostDraftBeforeInput: String {
        hostDraftOverrideForTesting ?? (textDocumentProxy.documentContextBeforeInput ?? "")
    }

    private var effectiveHostDraftAfterInput: String {
        hostAfterOverrideForTesting ?? (textDocumentProxy.documentContextAfterInput ?? "")
    }

    private var effectiveHostSelectedText: String {
        hostSelectedOverrideForTesting ?? (textDocumentProxy.selectedText ?? "")
    }

    private func currentMediaTime() -> TimeInterval {
        nowProviderForTesting?() ?? CACurrentMediaTime()
    }

    private var hasActiveComposingPinyin: Bool {
        (mode == .chineseNineKey && !nineKeyEngine.digits.isEmpty)
            || (mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty)
    }

    private func markOwnProxyMutation(window: TimeInterval = 0.25) {
        let now = currentMediaTime()
        ownProxyMutationSuppressUntil = max(ownProxyMutationSuppressUntil, now + window)
        suppressSelectionInvalidationUntil = max(suppressSelectionInvalidationUntil, now + window)
    }

    private func captureComposingBaseIfNeeded() {
        guard !hasRecordedComposingBase else { return }
        hasRecordedComposingBase = true
        composingBaseBefore = effectiveHostDraftBeforeInput
        composingBaseAfter = effectiveHostDraftAfterInput
    }

    private func resetComposingBase() {
        hasRecordedComposingBase = false
        hostEchoedMarkedText = false
        composingBaseBefore = ""
        composingBaseAfter = ""
    }

    private func resetComposingAfterExternalEvent(clearHostMarkedText: Bool) {
        let wasComposing = !nineKeyEngine.digits.isEmpty || !fullPinyinEngine.isEmpty || hasMarkedComposingText
        nineKeyEngine.clear()
        fullPinyinEngine.clear()
        activeAssociations = []
        invalidateComposingSnapshot()
        resetComposingBase()
        lastNineKeyComposingFlag = false
        if clearHostMarkedText && effectiveHostSelectedText.isEmpty {
            clearInlineMarkedText()
        } else {
            typingSessionGuard.markedTextTracker.resetLocally()
        }
        if wasComposing {
            if activeOverlay == .candidates {
                setOverlay(.none)
            } else if mode == .chineseNineKey {
                refreshNineKeyView()
            } else {
                refreshTopBarAndComposing()
            }
            updateReturnKeyTitle()
        }
    }

    private var isActivelyComposingOrSelecting: Bool {
        !nineKeyEngine.digits.isEmpty
            || !fullPinyinEngine.isEmpty
            || hasMarkedComposingText
            || activeOverlay == .candidates
            || !activeAssociations.isEmpty
            || isPrivateAgentInputActive
    }

    private var isTypingOrEditingDraft: Bool {
        let isComposing = !nineKeyEngine.digits.isEmpty || !fullPinyinEngine.isEmpty || hasMarkedComposingText
        let isSelecting = activeOverlay == .candidates
        let hasDraft = !effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (hostDraftOverrideForTesting == nil && (
                !(textDocumentProxy.documentContextAfterInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !(textDocumentProxy.selectedText ?? "").isEmpty
            ))
        let isTypingTool = (activeOverlay == .symbols || activeOverlay == .numbers || activeOverlay == .emoji || activeOverlay == .clipboard)
        return GoutouTypingInterruptionGuard.isInputBusy(
            isComposing: isComposing,
            isSelectingCandidates: isSelecting,
            isPrivateInput: isPrivateAgentInputActive,
            hasNonEmptyHostDraft: hasDraft,
            isTypingToolOverlayOpen: isTypingTool
        )
    }

    /// 当前明确绑定的联系人。默认档案与仅识别到姓名的记录无法证明身份。
    private var currentExplicitContactID: UUID? {
        if let bridgePersonID { return bridgePersonID }
        if activeSmartPersonName != nil { return boundGoalPersonID }
        if let prof = profiles.first(where: { $0.id == activeProfileID }) {
            let cleaned = GoutouContactNameSanitizer.clean(prof.name)
            if !cleaned.isEmpty && cleaned != "默认" && cleaned != "默认对象" {
                return prof.id
            }
        }
        return nil
    }

    private func invalidateComposingSnapshot() {
        activeComposingSnapshot = nil
        composingSnapshotCacheKey = ""
    }

    private func syncDocumentContextIfNeeded() {
        if documentIdentifierOverrideForTesting == nil, let live = liveProxyDocumentID() {
            lastObservedProxyDocumentID = live
        }
        let docID = effectiveDocumentID
        guard typingSessionGuard.switchDocumentIfNeeded(to: docID) else { return }
        liveInboxPoller.stop()
        liveInboxNeedsFullSync = true
        // 换了输入框就不知道对面是谁了：解除锁定；上个框自动认出来的人一并清掉，避免拿旧对象的档案出句
        if isLiveContactAutoBound {
            switchSmartContact(name: nil, id: nil)
        }
        isLiveContactLocked = false
        isLiveReplyGenerating = false
        areSmartRepliesCollapsed = false
        // 切入新输入框：清空旧拼字缓冲、旧文档异步请求与上一个聊天的 AI 候选/连发队列/私密提问态（2.8 换聊天就清场），绝不把旧 markedText 写入或误清到新输入框！
        nineKeyEngine.clear()
        fullPinyinEngine.clear()
        composedRun = []
        GoutouUserFrequencyStore.shared.resetContext()
        activeAssociations = []
        activeSmartReplies = []
        activeReplyOptions = []
        activeLiveCandidateIDs = []
        activeRewriteReplies = []
        activeRewriteDraft = ""
        draftLengthBeforeRewrite = 0
        pendingBurstQueue = []
        isPrivateAgentInputActive = false
        isPrivateGoalInputMode = false
        privateAgentQuery = ""
        activeWhisperCue = .silent
        dismissedWhisperDraft = nil
        dismissedGhostTabDraft = nil
        hasUnreadSmartReply = false
        isShowingLiveContactSwitcher = false
        activeAdoptedDraft = nil
        lastObservedHostDraftBefore = ""
        lastObservedHostDraftDocID = docID
        resetComposingBase()
        returnKeyGuard.reset()
        lastNineKeyComposingFlag = false
        invalidateComposingSnapshot()
        invalidateInlineTabAndRewriteState()
        backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
        showingBackCorrectionUndo = false
        stallWorkItem?.cancel()
        stallSecondPassWorkItem?.cancel()
        backCorrectionExpireWorkItem?.cancel()
        shortcutLoadingResetWorkItem?.cancel()
        semanticTabDebounceWorkItem?.cancel()
        semanticTabGeneration &+= 1
        smartRequestID = UUID()
        activeHarnessTask?.cancel()
        activeHarnessTask = nil
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        smartStripTask?.cancel()
        smartStripTask = nil
        turnContext.sessionID = typingSessionGuard.sessionID
        turnContext.draftRev = typingSessionGuard.draftRevision
        if activeOverlay == .candidates {
            setOverlay(.none)
        } else if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
        updateReturnKeyTitle()
    }

    private var currentPersonName: String {
        activeSmartPersonName ?? profiles.first(where: { $0.id == activeProfileID })?.name ?? "默认对象"
    }

    /// v5.0.21 (3.3)：当前对象关系（主 App 8 种关系直传；未知/旧数据一律默认「普通熟人」，严禁默认恋爱）
    private var currentPersonRelationship: String {
        if let rel = activeSmartPersonRelationship?.trimmingCharacters(in: .whitespacesAndNewlines), !rel.isEmpty {
            return rel == "其他" ? "普通熟人" : rel
        }
        if let pid = currentEffectivePersonID {
            let d = workspaceForAgent.loadDossier(personID: pid, fallbackName: currentPersonName)
            let label = d.relationshipLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty && label != "熟悉中" {
                return label == "其他" ? "普通熟人" : label
            }
        }
        return "普通熟人"
    }

    private var isCurrentPersonRomantic: Bool {
        GoutouSkillRouter.isRomanticRelationship(currentPersonRelationship)
    }

    private func classifyFailureReason(error: Error? = nil, statusCode: Int? = nil, finishReason: String? = nil, rawReason: String? = nil) -> String {
        if let r = rawReason?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
            let low = r.lowercased()
            if r.contains("没配模型") || low.contains("no_llm") || low.contains("not_configured") { return "没配模型" }
            if r.contains("密钥错") || low.contains("invalid_api_key") || low.contains("unauthorized") { return "密钥错" }
            if r.contains("额度不足") || low.contains("quota") || low.contains("insufficient") || low.contains("rate_limit") { return "额度不足" }
            if r.contains("超时") || low.contains("timeout") { return "超时" }
            if r.contains("截断") || low.contains("truncat") || low.contains("length") { return "截断" }
            if r.contains("网关没开") || low.contains("unreachable") || low.contains("connection refused") { return "网关没开" }
            return String(r.prefix(24))
        }
        if finishReason == "length" { return "截断" }
        if let code = statusCode {
            if code == 401 || code == 403 { return "密钥错" }
            if code == 402 || code == 429 { return "额度不足" }
            if code == 408 || code == 504 { return "超时" }
            if code >= 500 { return "网关没开" }
        }
        if let aiErr = error as? GoutouAIError {
            switch aiErr {
            case .notConfigured: return "没配模型"
            case .badURL: return "网关地址错"
            case .timeout: return "超时"
            case .truncated, .reasoningOnly(true): return "截断"
            case .http(let code, _):
                if code == 401 || code == 403 { return "密钥错" }
                if code == 402 || code == 429 { return "额度不足" }
                return "HTTP \(code)"
            case .network: return "网关没开"
            case .empty, .badJSON, .reasoningOnly(false): return "返回格式异常"
            }
        }
        if let nsErr = error as NSError? {
            if nsErr.domain == NSURLErrorDomain {
                if nsErr.code == NSURLErrorTimedOut { return "超时" }
                if nsErr.code == NSURLErrorCannotConnectToHost || nsErr.code == NSURLErrorCannotFindHost || nsErr.code == NSURLErrorNotConnectedToInternet {
                    return "网关没开"
                }
            }
        }
        return "网络异常"
    }

    private func presentGenerationFailure(
        reason: String,
        retryAction: LastFailedGenerationAction,
        preserveDraftAndTone: Bool = false
    ) {
        let cleanReason = classifyFailureReason(rawReason: reason)
        lastFailureReason = cleanReason
        lastFailedGenerationAction = retryAction
        deluxeLoading = false
        isStreamingCandidates = false
        isLiveReplyGenerating = false
        if !preserveDraftAndTone {
            activeSmartReplies = []
            activeReplyOptions = []
        }
        let bannerText = "没生成出来 · 点重试（\(cleanReason)）"
        deluxeBanner = bannerText
        if activeOverlay == .deluxeHub {
            refreshDeluxeHub()
        } else if !isActivelyComposingOrSelecting {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.failed(reason: cleanReason))
        }
    }

    private func currentStoragePersonKey() -> String {
        (currentEffectivePersonID ?? activeProfileID).uuidString
    }

    private func loadLocalPersonMemories(for key: String) -> [String] {
        guard let map = goalDefaults.dictionary(forKey: Self.localPersonMemoriesStorageKey) as? [String: [String]] else {
            return []
        }
        return map[key] ?? []
    }

    private func appendLocalPersonMemory(_ content: String, for key: String) {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2 else { return }
        var map = (goalDefaults.dictionary(forKey: Self.localPersonMemoriesStorageKey) as? [String: [String]]) ?? [:]
        var list = map[key] ?? []
        list.removeAll { $0 == clean }
        list.insert(clean, at: 0)
        if list.count > 24 { list = Array(list.prefix(24)) }
        map[key] = list
        goalDefaults.set(map, forKey: Self.localPersonMemoriesStorageKey)
        currentContactLocalMemories = list
    }

    private func invalidateContactCaches() {
        cachedDossierPersonID = nil
        cachedDossier = nil
        cachedCallbacksPersonID = nil
        cachedCallbacks = []
        cachedConstraintsKey = nil
        cachedConstraints = []
    }

    private func cachedDossierForCurrentContact() -> GoutouPersonDossier? {
        guard let pid = currentEffectivePersonID else { return nil }
        if cachedDossierPersonID == pid, let hit = cachedDossier {
            return hit
        }
        let loaded = workspaceForAgent.loadDossier(personID: pid, fallbackName: currentPersonName)
        cachedDossierPersonID = pid
        cachedDossier = loaded
        return loaded
    }

    private func cachedCallbacksForCurrentContact() -> [GoutouSharedCallbackItem] {
        guard let pid = currentEffectivePersonID else { return [] }
        if cachedCallbacksPersonID == pid {
            return cachedCallbacks
        }
        let loaded = GoutouTrueDreamEngine.loadCallbacks(for: pid, workspace: workspaceForAgent)
        cachedCallbacksPersonID = pid
        cachedCallbacks = loaded
        return loaded
    }

    /// v5.0.6 / v5.0.9：合并主 App 桥接记忆、GoutouOS 活体档案事实（走 RAM 缓存零磁盘读）与键盘内「记住…」本地按人记忆！
    private var currentMemories: [String] {
        let base = activeSmartPersonName == nil ? memory.map(\.content) : bridgeMemories
        let dossierFacts: [String] = cachedDossierForCurrentContact()?.facts ?? []
        var merged: [String] = []
        var seen = Set<String>()
        for item in (currentContactLocalMemories + dossierFacts + base) {
            let clean = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            merged.append(clean)
        }
        return merged
    }

    private func activeMergedHardConstraints(now: Date = Date()) -> [GTPlanConstraintSummary] {
        let key = currentStoragePersonKey()
        if cachedConstraintsKey == key {
            return cachedConstraints
        }
        let persisted = keyboardConstraintLedger.activeConstraints(for: key, now: now)
        let insightItems = activeAgentInsight?.constraints ?? []
        let dossierConstraints: [GTPlanConstraintSummary] = cachedDossierForCurrentContact()?.activeConstraints(at: now) ?? []
        let computed = GTInsightSynthesizer.extractVerifiableConstraints(
            messages: [],
            memories: currentMemories,
            modelConstraints: insightItems + dossierConstraints + persisted,
            now: now
        )
        cachedConstraintsKey = key
        cachedConstraints = computed
        return computed
    }

    private func refreshContextLexiconBooster() {
        invalidateContactCaches()
        guard !isCurrentContactSuppressed else {
            contextLexiconBooster.reset()
            return
        }
        let hooks = activeAgentInsight?.sharedMemoryHook.map { [$0] } ?? []
        contextLexiconBooster.update(
            memories: currentMemories,
            constraints: activeMergedHardConstraints(),
            extraHooks: hooks
        )
    }

    /// v5.0.5：全键盘 5 大出句出口统一发前硬约束 + 套话 + 雷区记忆质检。
    private func vetKeyboardCandidates(_ raw: [String], now: Date = Date()) -> [String] {
        let cleaned = sanitizeSmartReplies(raw)
        guard !cleaned.isEmpty else { return [] }
        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            cleaned,
            constraints: activeMergedHardConstraints(now: now),
            memories: currentMemories,
            isSuppressed: isCurrentContactSuppressed,
            now: now
        )
        if vet.filteredCount > 0 {
            GoutouAgentMetricsStore.shared.recordHardConstraintBlocked(count: vet.filteredCount)
        }
        return vet.accepted
    }

    private var currentEffectivePersonID: UUID? {
        bridgePersonID ?? (activeSmartPersonName == nil ? activeProfileID : nil)
    }

    private var validEphemeralSignalScore: Int? {
        guard let score = ephemeralSignalScore,
              let owner = ephemeralSignalScorePersonID,
              owner == boundGoalPersonID,
              owner == currentEffectivePersonID else { return nil }
        return score
    }

    private var currentScore: Int {
        if let pb = activeLovePlaybook, pb.isFromLLM {
            return pb.intimacyScore
        }
        if let temp = validEphemeralSignalScore {
            return temp
        }
        return activeLovePlaybook?.intimacyScore ?? 0
    }

    var currentDisplayedScore: Int {
        currentScore
    }

    var isCurrentContactSuppressed: Bool {
        if isContactBlockedByStopBoundary || goalSession.suppressReplies {
            return true
        }
        if let pid = currentEffectivePersonID, stoppedUnboundPersonIDs.contains(pid) {
            return true
        }
        return false
    }

    var currentGoalCard: GTGoalCard? {
        guard boundGoalPersonID != nil, pendingUntrustedPersonID == nil else { return nil }
        return goalSession.card
    }

    private var hasUnconfirmedGoalChange: Bool {
        guard !isCurrentContactSuppressed, let card = currentGoalCard else { return false }
        return card.actions.contains(.accept)
    }

    private var scoreOwner: UUID? {
        activeSmartPersonName == nil ? activeProfileID : bridgePersonID
    }

    private func applyPlaybook(_ plan: GoutouLovePlaybook) {
        guard GoutouContactNameSanitizer.clean(plan.personName) == GoutouContactNameSanitizer.clean(currentPersonName) || plan.personName == currentPersonName else { return }
        activeLovePlaybook = plan
        if let id = scoreOwner {
            GoutouContactScores.save(plan.intimacyScore, fingerprint: plan.sourceFingerprint, for: id)
        }
    }

    // 更换联系人或发生误识别时，彻底清空前一位联系人的私密历史、agentSignal、快照、旧操作与停留候选。
    private func switchSmartContact(name: String?, id: UUID?, bindGoal: Bool = true, isInitialLoad: Bool = false) {
        smartRequestID = UUID()
        smartStripTask?.cancel()
        smartStripTask = nil
        deluxeLoading = false
        deluxeBanner = nil
        activeSmartPersonName = name
        activeSmartPersonRelationship = nil
        lastSelectedToneHint = nil
        lastFailedGenerationAction = nil
        lastFailureReason = nil
        bridgePersonID = id
        bridgeMemories = []
        activeSmartReplies = []
        activeReplyOptions = []
        activeSmartHeadline = ""
        activeSmartSubtext = ""
        activeSmartGuides = []
        activeSmartFollowUps = []
        activeRewriteReplies = []
        activeSimulationReport = nil
        activeVisualCue = nil
        activePitfallWarning = nil
        activeWorldContextNote = nil
        activeTwoStepPreview = nil
        activeStoryline = nil
        activeTurnDiff = nil
        activeGoalMode = .auto
        activeReminders = []
        activeInvestmentBadge = nil
        activeInvestmentCalibration = ""
        activeTimingAdvice = ""
        activeStrategicIntentTitle = nil
        activeStrategicIntentInstruction = nil
        activePublicSnapshot = nil
        activeDelegationSummary = nil
        activeAgentChatMessages = []
        activeAgentSignal = nil
        activeAgentInsight = nil
        reflectionAcknowledged = false
        pendingTastePromotion = nil
        activeInlineDiffProposal = nil
        showingInlineDiffUndo = false
        inlineDiffUndoWorkItem?.cancel()
        activeGhostTabProposal = nil
        showingGhostTabUndo = false
        ghostTabUndoWorkItem?.cancel()
        semanticTabDebounceWorkItem?.cancel()
        semanticTabGeneration &+= 1
        lastScheduledSemanticDraft = ""
        dismissedGhostTabDraft = nil
        invalidateContactCaches()
        activeLiveSpecialists = []
        activePrefetchMatch = nil
        currentContactLocalMemories = []
        lastRecordedWhisperKey = nil
        contextLexiconBooster.reset()
        lastObservedSignalToken = nil
        lastAuthorizedGoalAction = nil
        pendingUntrustedPersonID = nil
        pendingUntrustedPersonName = nil
        pendingUntrustedSignal = nil
        pendingUntrustedInsight = nil
        pendingUntrustedExpiresAt = nil
        ephemeralSignalScore = nil
        ephemeralSignalScorePersonID = nil
        activeWhisperCue = .silent
        dismissedWhisperDraft = nil
        draftAdvisor.invalidate()
        hasUnreadSmartReply = false
        if !isInitialLoad {
            activePendingCapsule = nil
            GoutouPendingDraftCapsule.clear()
        } else if let cap = activePendingCapsule,
                  GoutouContactNameSanitizer.clean(cap.personName) != GoutouContactNameSanitizer.clean(currentPersonName) {
            activePendingCapsule = nil
        }
        pendingBurstQueue = []
        draftLengthBeforeRewrite = 0
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        draftPartLedger.clearAllSuggestionsAndQueue()
        backCorrectionEngine.resetSession()
        isContactBlockedByStopBoundary = false
        if bindGoal {
            let targetGoalID = (name == nil && id == nil) ? activeProfileID : id
            boundGoalPersonID = targetGoalID
            goalSession.bind(targetGoalID)
            if let key = targetGoalID?.uuidString {
                currentContactLocalMemories = loadLocalPersonMemories(for: key)
                activeAgentChatMessages = agentChatStore.load(for: key)
            }
            if goalSession.suppressReplies {
                isContactBlockedByStopBoundary = true
            } else if let pid = targetGoalID, stoppedUnboundPersonIDs.contains(pid) {
                isContactBlockedByStopBoundary = true
            }
            refreshContextLexiconBooster()
        } else {
            boundGoalPersonID = nil
            goalSession.bind(nil)
        }
        isLiveContactLocked = (name != nil || id != nil)
        isLiveContactAutoBound = false
        isLiveReplyGenerating = false
        activeLiveRepliesFingerprint = ""
        liveInboxNeedsFullSync = true
        liveInboxPoller.stop()
        turnContext = GoutouTurnContext(personID: id ?? activeProfileID, sessionID: UUID(), turnID: UUID(), requestID: UUID(), draftRev: 0, evidenceRev: turnContext.evidenceRev + 1, mode: isPrivateAgentInputActive ? .privateAgent : .normalTyping)
        scopedFeedback.beginNewTurn(turnContext.turnID.uuidString)
        recognizedChat = RecognizedChatSession()
        activeLovePlaybook = nil
        if bindGoal, let owner = scoreOwner, let score = GoutouContactScores.read(for: owner) {
            var baseline = GoutouLovePlaybookEngine.localBaseline(
                personName: currentPersonName, memories: currentMemories, warmthScore: score
            )
            baseline.sourceFingerprint = GoutouContactScores.readFingerprint(for: owner)
            activeLovePlaybook = baseline
        }
    }

    private var customSkills: [GoutouCustomSkill] = GoutouSkillStudioStore.load()
    /// 真人短句拆条连发队列（发完第 1 泡后，第 2/3 泡自动挂在顶栏，一点即上屏）
    private var pendingBurstQueue: [String] = []
    private var deluxeLoading: Bool = false
    private var deluxeBanner: String?
    private var smartStripTask: URLSessionTask?
    private var activeStreamHandle: GoutouCancellableHandle?
    private var turnContext = GoutouTurnContext()
    private var draftPartLedger = GoutouDraftPartLedger()
    private var scopedFeedback = GoutouScopedFeedbackEngine.load()
    private var backCorrectionEngine = GoutouBackCorrectionEngine()
    private var topBarArbiter = GoutouTopBarArbiter()
    private var delegationStore = GoutouDelegationStore.load()
    private var activePublicSnapshot: String?
    private var activeDelegationSummary: String?
    private var isContactBlockedByStopBoundary = false
    private var isStreamingCandidates = false
    private var showingBackCorrectionUndo = false
    private var stallWorkItem: DispatchWorkItem?
    private var stallSecondPassWorkItem: DispatchWorkItem?
    private var backCorrectionExpireWorkItem: DispatchWorkItem?
    private var draftLengthBeforeRewrite: Int = 0
    private var hasUnreadSmartReply = false
    /// 微信输入法同款「选词后即时上下文联想」（上屏一个词后顶栏自动浮出后续高概率词，点一下连打成句）
    private var activeAssociations: [String] = []

    // MARK: - 军师面板状态（新增）

    private weak var mentorPanel: GoutouPanelView?
    private var segments: [GoutouSegment] = []
    private var memory: [PersonMemory] = []
    /// 自动归纳完之后给一句提示
    private var memoryNote: String?
    /// 上一次分析的记忆筛选结果（调试用，不进主界面）
    private var lastMemorySelection: MemorySelectionResult?
    /// 6.9 记忆管理页：筛选 / 搜索词 / 正在看的那条 / 编辑草稿。
    /// 全部按 `activeProfileID` 来算——换人物就重置，绝不跨人物复用。
    private var memoryFilter: MemoryListFilter = .all
    private var memoryQuery = ""
    private var memoryDetailID: UUID?
    private var memoryEditDraft: MemoryEditDraft?
    /// 正在等二次确认的删除（删了就找不回来，所以要确认）
    private var memoryPendingDeleteID: UUID?
    /// 全部人物档案 + 当前是谁（第六阶段：一人一份上下文/记忆/总结）
    private var profiles: [GoutouPersonProfile] = []
    private var activeProfileID: UUID = GoutouProfileStore.activeProfile().id
    private var panelState: GoutouPanelState = .empty(banner: nil)
    /// 识别聊天：预览 → 使用 → 取消使用 的状态机（纯内存，不持久化，阶段 8 不接 AI）
    private var recognizedChat = RecognizedChatSession()
    /// 阶段 12E：共享聊天是否有更新（独立状态，不和 AI 分析状态混在一起）。
    private var sharedChatUpdate = SharedChatUpdateState.idle
    /// 键盘当前已经预览过或使用过的共享聊天指纹：用来判断「是不是同一份聊天」。
    private var knownSharedChatFingerprint: String?
    private var automaticChatNotice: String?
    /// 阶段 9：识别聊天分析的状态机 + 在途请求（只有用户点「分析这段聊天」才会赋值）
    private var recognizedChatAnalysis = RecognizedChatAnalysisSession()
    private var recognizedChatTask: URLSessionTask?
    /// 上一次成功的结果（失败时也留着，结果区不会空掉）
    private var lastResult: GoutouResult?
    private var panelTask: URLSessionTask?
    private var isPanelVisible = false
    private var config: GoutouConfig? = GoutouConfig.load()
    private var skillText: String = ""

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardPrefs = GoutouKeyboardPrefs.load()
        applyKeyboardPrefs(keyboardPrefs, rebuildIfSkinChanged: false)
        let stored = UserDefaults.standard.string(forKey: KeyboardViewController.modeStorageKey)
        mode = Mode(rawValue: stored ?? "") ?? .chineseNineKey
        if let savedCn = UserDefaults.standard.string(forKey: KeyboardViewController.lastChineseModeKey),
           let cnMode = Mode(rawValue: savedCn), cnMode != .englishQWERTY {
            lastChineseMode = cnMode
        } else if mode != .englishQWERTY {
            lastChineseMode = mode
        }
        skillText = KeyboardViewController.loadSkillText()
        // 词库与网格索引后台高优异步预热，彻底消除键盘冷启动主线程 400ms 卡顿！
        GoutouPinyinTable.shared.externalExactLookup = { GoutouLexiconPro.shared.exactWords(forPinyin: $0) }
        GoutouPinyinTable.shared.externalPrefixLookup = { GoutouLexiconPro.shared.prefixWords(forPinyin: $0, limit: $1) }
        GoutouPinyinTable.shared.externalNextWordLookup = { GoutouLexiconPro.shared.nextWordPredictions(after: $0, limit: $1) }
        GoutouPinyinTable.shared.externalT9Lookup = { GoutouLexiconPro.shared.t9Words(forDigits: $0) }
        GoutouPinyinTable.shared.externalLMTransitionScore = { GoutouLexiconPro.shared.lmTransitionScore(from: $0, to: $1) }
        GoutouPinyinTable.shared.externalPrecedingContextProvider = { [weak self] in
            guard let self, !self.isPrivateAgentInputActive, self.textDocumentProxy.isSecureTextEntry != true else { return "" }
            return self.effectiveHostDraftBeforeInput
        }
        GoutouPinyinTable.shared.externalFuzzyVariants = { [weak self] py in
            (self?.keyboardPrefs.fuzzyPinyinEnabled ?? true) ? GoutouLexiconPro.fuzzyVariants(of: py) : []
        }
        GoutouPinyinTable.shared.externalUserBoostLookup = { py, cands in
            GoutouUserFrequencyStore.shared.boostCandidates(forPinyin: py, candidates: cands)
        }
        GoutouPinyinTable.shared.externalUserLexicon = { GoutouUserFrequencyStore.shared.lexicon }
        GoutouPinyinTable.shared.fuzzyPinyinEnabled = keyboardPrefs.fuzzyPinyinEnabled
        if documentIdentifierOverrideForTesting == nil, let live = liveProxyDocumentID() {
            lastObservedProxyDocumentID = live
        }
        let initialDocID = effectiveDocumentID
        typingSessionGuard = GoutouTypingInterruptionGuard(documentID: initialDocID)
        turnContext.sessionID = typingSessionGuard.sessionID
        turnContext.draftRev = typingSessionGuard.draftRevision
        GoutouPinyinTable.shared.preloadAsync { [weak self] in
            guard let self else { return }
            if !self.nineKeyEngine.digits.isEmpty {
                self.nineKeyEngine.reloadAfterTableReady()
                self.invalidateComposingSnapshot()
                self.refreshNineKeyView()
            } else if !self.fullPinyinEngine.isEmpty {
                self.fullPinyinEngine.reloadAfterTableReady()
                self.invalidateComposingSnapshot()
                self.refreshTopBarAndComposing()
            }
        }
        // v5.0.9：全键盘出句直连统一挂载本地 PII 脱敏引擎（纯 Foundation 钩子，零外部耦合）
        GoutouAIClient.outboundPrivacyMasker = { texts in
            let terms = GoutouPrivacyTermsStore.load()
            var session: GoutouPrivacyMaskSession?
            let masked = texts.map { text -> String in
                let res = GoutouPrivacyVault.mask(text, customTerms: terms, reusing: session)
                session = res.session
                return res.masked
            }
            let finalSession = session
            return (masked, { raw in
                guard let finalSession else { return raw }
                return GoutouPrivacyVault.unmask(raw, session: finalSession)
            })
        }
        // 上次没清掉的上下文接着用（退出面板、键盘被回收都不会丢）
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        currentContactLocalMemories = loadLocalPersonMemories(for: activeProfileID.uuidString)
        activeAgentChatMessages = agentChatStore.load(for: activeProfileID.uuidString)
        refreshContextLexiconBooster()
        registerDarwinIPCObservers()
        rebuildKeyboard()
    }

    private func registerDarwinIPCObservers() {
        darwinIPCTokens.forEach { $0.invalidate() }
        darwinIPCTokens = [
            GoutouDarwinIPC.observe(.liveStateChanged) { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect, !self.isTypingOrEditingDraft else { return }
                self.syncFromSmartBridge(allowPasteboard: false)
            },
            GoutouDarwinIPC.observe(.dossierChanged) { [weak self] in
                guard let self, !self.isActivelyComposingOrSelecting else { return }
                GoutouSkillRouter.shared.reloadCustomDocuments()
                self.refreshContextLexiconBooster()
                self.invalidateComposingSnapshot()
                if self.activeOverlay == .deluxeHub {
                    self.refreshDeluxeHub()
                }
            },
            GoutouDarwinIPC.observe(.openLoopsChanged) { [weak self] in
                guard let self else { return }
                if self.activeOverlay == .deluxeHub {
                    self.refreshDeluxeHub()
                }
            }
        ]
    }

    /// 军师人格：直接把仓库里那份 SKILL.md 打进键盘 bundle，两边共用同一份口径。
    private static func loadSkillText() -> String {
        guard
            let url = Bundle.main.url(forResource: "GoutouSkill", withExtension: "md"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text
    }

    /// 切布局：清掉 view 上的一切重建，避免两种布局互相残留。
    private func rebuildKeyboard() {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }
        for constraint in view.constraints {
            view.removeConstraint(constraint)
        }
        weTypeTopBar = nil
        contentAreaView = nil
        nineKeyView = nil
        fullKeyboardView = nil
        englishContainer = nil
        candidateGridView = nil
        symbolPanelView = nil
        numberPadView = nil
        clipboardPanelView = nil
        emojiPickerView = nil
        quickMenuView = nil
        deluxeHubView = nil
        mentorPanel = nil
        heightConstraint = nil
        nineKeyEngine.clear()
        fullPinyinEngine.clear()
        page = .nineKey
        activeOverlay = .none
        isEmojiVisible = false

        view.backgroundColor = GoutouTheme.background
        view.clipsToBounds = true
        buildWeTypeShell()

        if isPanelVisible {
            showMentorPanel()
        } else {
            updateReturnKeyTitle()
            refreshTopBarAndComposing()
        }
    }

    // MARK: - 搭建界面

    private func buildLayout() {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }
        for constraint in view.constraints {
            view.removeConstraint(constraint)
        }
        view.backgroundColor = GoutouTheme.englishBackground

        let root = UIStackView()
        root.axis = .vertical
        root.spacing = englishSpacing
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        englishContainer = root

        root.addArrangedSubview(makeEnglishTopBar())

        switch englishPage {
        case .letters:
            root.addArrangedSubview(makeEnglishRow(englishLetterRows[0], letters: true))
            root.addArrangedSubview(makeEnglishRow(englishLetterRows[1], letters: true))
            root.addArrangedSubview(makeEnglishLetterBottomKeysRow())
        case .numbers:
            for row in englishNumberRows {
                root.addArrangedSubview(makeEnglishRow(row, letters: false))
            }
            root.addArrangedSubview(makeEnglishPunctuationKeysRow(backTitle: "#+="))
        case .symbols:
            for row in englishSymbolRows {
                root.addArrangedSubview(makeEnglishRow(row, letters: false))
            }
            root.addArrangedSubview(makeEnglishPunctuationKeysRow(backTitle: "123"))
        }
        root.addArrangedSubview(makeEnglishBottomRow())

        let panel = GoutouPanelView()
        panel.delegate = self
        panel.isHidden = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        mentorPanel = panel

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: englishSpacing),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -englishSpacing),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -7),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let height = view.heightAnchor.constraint(equalToConstant: isPanelVisible ? nineKeyHeight : englishHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
    }

    private func makeEnglishTopBar() -> UIView {
        let bar = UIView()
        bar.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let title = UILabel()
        title.text = englishPage == .letters ? "English" : (englishPage == .numbers ? "数字" : "符号")
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = GoutouTheme.secondary
        title.translatesAutoresizingMaskIntoConstraints = false

        let mentor = NineKeyButton(type: .system)
        mentor.setTitle("🐶 军师", for: .normal)
        mentor.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        mentor.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        mentor.accessibilityLabel = "打开狗头军师面板"
        mentor.addTarget(self, action: #selector(handleOpenMentorFromEnglish), for: .touchUpInside)
        mentor.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(title)
        bar.addSubview(mentor)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            mentor.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            mentor.widthAnchor.constraint(equalToConstant: 74),
            mentor.topAnchor.constraint(equalTo: bar.topAnchor, constant: 3),
            mentor.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -3),
        ])
        return bar
    }

    @objc private func handleOpenMentorFromEnglish() {
        showMentorPanel()
    }

    /// 一行键：按权重分宽度（权重和不要求等于 1，内部按比例算）。
    private func makeEnglishRow(_ keys: [String], letters: Bool) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill
        for key in keys {
            let title = letters ? (shiftOn ? key.uppercased() : key.lowercased()) : key
            row.addArrangedSubview(makeEnglishKey(
                title: title,
                action: letters ? #selector(handleLetter(_:)) : #selector(handleLiteral(_:))
            ))
        }
        applyWeights(row, weights: Array(repeating: 1, count: keys.count))
        return row
    }

    /// 字母页第三行：⇧ + zxcvbnm + ⌫
    private func makeEnglishLetterBottomKeysRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let shift = makeEnglishKey(
            title: shiftOn ? "⬆︎" : "⇧",
            action: #selector(handleShift),
            background: shiftOn ? GoutouTheme.englishKey : GoutouTheme.englishFunctionKey
        )
        shift.accessibilityLabel = shiftOn ? "关闭大写" : "大写"
        row.addArrangedSubview(shift)

        for key in englishLetterRows[2] {
            let title = shiftOn ? key.uppercased() : key.lowercased()
            row.addArrangedSubview(makeEnglishKey(title: title, action: #selector(handleLetter(_:))))
        }

        let delete = makeEnglishKey(
            title: "⌫",
            action: #selector(handleDelete),
            background: GoutouTheme.englishFunctionKey
        )
        delete.accessibilityLabel = "删除"
        row.addArrangedSubview(delete)

        applyWeights(row, weights: [1.5] + Array(repeating: 1, count: englishLetterRows[2].count) + [1.5])
        return row
    }

    /// 数字/符号页第三行：#+= 或 123 + 标点 + ⌫
    private func makeEnglishPunctuationKeysRow(backTitle: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let back = makeEnglishKey(
            title: backTitle,
            action: #selector(handleSwitchEnglishPage),
            fontSize: 15,
            background: GoutouTheme.englishFunctionKey
        )
        back.accessibilityLabel = backTitle == "123" ? "回到数字页" : "切换到更多符号"
        row.addArrangedSubview(back)

        for key in englishPunctuationRow {
            row.addArrangedSubview(makeEnglishKey(title: key, action: #selector(handleLiteral(_:))))
        }

        let delete = makeEnglishKey(
            title: "⌫",
            action: #selector(handleDelete),
            background: GoutouTheme.englishFunctionKey
        )
        delete.accessibilityLabel = "删除"
        row.addArrangedSubview(delete)

        applyWeights(row, weights: [1.5] + Array(repeating: 1, count: englishPunctuationRow.count) + [1.5])
        return row
    }

    /// 底行：123/ABC + 🌐 + 中 + 空格 + 换行（和系统键盘一样）。
    private func makeEnglishBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let pageTitle = englishPage == .letters ? "123" : "ABC"
        let pageKey = makeEnglishKey(
            title: pageTitle,
            action: #selector(handleToggleEnglishPage),
            fontSize: 16,
            background: GoutouTheme.englishFunctionKey
        )
        pageKey.accessibilityLabel = pageTitle == "123" ? "数字和符号" : "回到字母"
        row.addArrangedSubview(pageKey)

        if needsInputModeSwitchKey {
            let globe = makeEnglishKey(
                title: "🌐",
                action: #selector(handleNextKeyboard),
                fontSize: 18,
                background: GoutouTheme.englishFunctionKey
            )
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            row.addArrangedSubview(globe)
        }

        row.addArrangedSubview(makeEnglishKey(
            title: "中",
            action: #selector(handleSwitchToChinese),
            fontSize: 16,
            background: GoutouTheme.englishFunctionKey
        ))
        row.addArrangedSubview(makeEnglishKey(title: "空格", action: #selector(handleSpace), fontSize: 15))
        row.addArrangedSubview(makeEnglishKey(
            title: "换行",
            action: #selector(handleReturn),
            fontSize: 15,
            background: GoutouTheme.englishFunctionKey
        ))

        var weights: [CGFloat] = [1.5]
        if needsInputModeSwitchKey { weights.append(1.5) }
        weights.append(contentsOf: [1.5, 5, 1.5])
        applyWeights(row, weights: weights)
        return row
    }

    /// 按行内权重把宽度分下去（用一个 layout guide 扣掉间距，避免和 spacing 打架）。
    private func applyWeights(_ row: UIStackView, weights: [CGFloat]) {
        let views = row.arrangedSubviews
        guard !views.isEmpty, views.count == weights.count else { return }
        let total = weights.reduce(0, +)
        guard total > 0 else { return }

        let guide = UILayoutGuide()
        row.addLayoutGuide(guide)
        guide.leadingAnchor.constraint(equalTo: row.leadingAnchor).isActive = true
        guide.widthAnchor.constraint(
            equalTo: row.widthAnchor,
            constant: -englishSpacing * CGFloat(views.count - 1)
        ).isActive = true
        for subview in views {
            guard let index = views.firstIndex(of: subview) else { continue }
            subview.widthAnchor.constraint(
                equalTo: guide.widthAnchor,
                multiplier: weights[index] / total
            ).isActive = true
        }
    }

    private func makeEnglishKey(
        title: String,
        action: Selector,
        fontSize: CGFloat = 22,
        background: UIColor = GoutouTheme.englishKey
    ) -> NineKeyButton {
        let key = NineKeyButton(type: .system)
        key.setTitle(title, for: .normal)
        key.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .regular)
        key.applyKeycapStyle(background: background, cornerRadius: 5.5)
        key.pressedColor = GoutouTheme.englishKeyPressed
        key.addTarget(self, action: action, for: .touchUpInside)
        key.heightAnchor.constraint(equalToConstant: englishKeyHeight).isActive = true
        return key
    }

    // MARK: - 按键动作

    @objc private func handleLetter(_ sender: UIButton) {
        guard let text = sender.title(for: .normal) else { return }
        emitTypedText(text)
        if shiftOn {
            // 和系统键盘一样：大写只作用一个字母
            shiftOn = false
            buildLayout()
        }
    }

    /// 数字页 / 符号页的字符键：按下就上屏。
    @objc private func handleLiteral(_ sender: UIButton) {
        guard let text = sender.title(for: .normal) else { return }
        emitTypedText(text)
    }

    @objc private func handleShift() {
        shiftOn.toggle()
        buildLayout()
    }

    /// 字母页的「123」/ 数字页的「ABC」：字母页 ↔ 数字页。
    @objc private func handleToggleEnglishPage() {
        englishPage = englishPage == .letters ? .numbers : .letters
        buildLayout()
    }

    /// 数字页的「#+=」/ 符号页的「123」：数字页 ↔ 符号页。
    @objc private func handleSwitchEnglishPage() {
        englishPage = englishPage == .numbers ? .symbols : .numbers
        buildLayout()
    }

    @objc private func handleSpace() {
        emitTypedText(" ")
    }

    @objc private func handleDelete() {
        emitTypedBackspace()
    }

    @objc private func handleReturn() {
        if isPrivateAgentInputActive {
            submitPrivateAgentInput()
        } else {
            textDocumentProxy.insertText("\n")
        }
    }

    @objc private func handleNextKeyboard() {
        advanceToNextInputMode()
    }

    // MARK: - 微信输入法一体化键盘骨架（44pt 顶栏 + 258pt 主键盘/抽屉区 = 302pt）

    private func buildWeTypeShell() {
        let topBar = WeTypeTopBarView()
        topBar.delegate = self
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        let contentArea = UIView()
        contentArea.backgroundColor = GoutouTheme.background
        // 允许 26 键顶行按键预览气泡自然浮出到顶栏区域，不被裁切
        contentArea.clipsToBounds = false
        contentArea.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentArea)

        // 主键盘区：按当前模式挂载九宫格 / 26 键全拼 / 英文 26 键
        switch mode {
        case .chineseNineKey:
            let kb = NineKeyKeyboardView(showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.isComposingProvider = { [weak self] in self?.hasActiveComposingPinyin ?? false }
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            nineKeyView = kb
        case .chineseFullPinyin:
            let kb = FullPinyinKeyboardView(isChineseMode: true, showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.isComposingProvider = { [weak self] in self?.hasActiveComposingPinyin ?? false }
            kb.keyPopupEnabled = keyboardPrefs.keyPopupEnabled
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            fullKeyboardView = kb
        case .englishQWERTY:
            let kb = FullPinyinKeyboardView(isChineseMode: false, showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.isComposingProvider = { false }
            kb.keyPopupEnabled = keyboardPrefs.keyPopupEnabled
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            fullKeyboardView = kb
        }

        // 微信输入法同款抽屉面板矩阵（复用同一个 contentArea，顶栏始终保持连贯）
        let candGrid = WeTypeCandidateGridView()
        candGrid.isHidden = true
        candGrid.onSelect = { [weak self] word in
            guard let self, self.activeOverlay == .candidates else { return }
            self.commitExpandedCandidate(word, limit: 120)
        }
        candGrid.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        candGrid.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(candGrid)
        pinEdges(candGrid, to: contentArea)

        let symPanel = WeTypeSymbolPanelView()
        symPanel.isHidden = true
        symPanel.onInsert = { [weak self] text in
            self?.emitTypedText(text)
        }
        symPanel.onDelete = { [weak self] in
            self?.emitTypedBackspace()
        }
        symPanel.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        symPanel.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(symPanel)
        pinEdges(symPanel, to: contentArea)

        let numPad = WeTypeNumberPadView()
        numPad.isHidden = true
        numPad.onInsert = { [weak self] text in
            self?.emitTypedText(text)
        }
        numPad.onDelete = { [weak self] in
            self?.emitTypedBackspace()
        }
        numPad.onReturn = { [weak self] in
            guard let self else { return }
            if self.isPrivateAgentInputActive {
                self.submitPrivateAgentInput()
            } else {
                self.textDocumentProxy.insertText("\n")
            }
        }
        numPad.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        numPad.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(numPad)
        pinEdges(numPad, to: contentArea)

        let clipPanel = WeTypeClipboardPanelView()
        clipPanel.isHidden = true
        clipPanel.onInsert = { [weak self] text in
            self?.emitTypedText(text)
            self?.setOverlay(.none)
        }
        clipPanel.onAnalyzeAsNext = { [weak self] text in
            self?.setOverlay(.none)
            self?.runQuickNextSentence(overrideText: text)
        }
        clipPanel.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        clipPanel.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(clipPanel)
        pinEdges(clipPanel, to: contentArea)

        let emoji = EmojiPickerView()
        emoji.delegate = self
        emoji.isHidden = true
        emoji.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(emoji)
        pinEdges(emoji, to: contentArea)

        let quickMenu = WeTypeQuickMenuView()
        quickMenu.isHidden = true
        quickMenu.onAction = { [weak self] action in
            self?.handleQuickMenuAction(action)
        }
        quickMenu.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(quickMenu)
        pinEdges(quickMenu, to: contentArea)

        let deluxeHub = GoutouDeluxeHubView()
        deluxeHub.isHidden = true
        deluxeHub.onAction = { [weak self] action in
            self?.handleDeluxeHubAction(action)
        }
        deluxeHub.translatesAutoresizingMaskIntoConstraints = false
        // 工作台独占键盘区域，避免顶栏和正文同时显示同一组回复。
        view.addSubview(deluxeHub)
        pinEdges(deluxeHub, to: view)

        // 全屏军师分析 / 人物记忆面板（保持原 302pt 完整兼容）
        let panel = GoutouPanelView()
        panel.delegate = self
        panel.isHidden = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),

            contentArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentArea.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            contentArea.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let height = view.heightAnchor.constraint(equalToConstant: weTypeIdleHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height

        weTypeTopBar = topBar
        topBar.setCompactHeight(keyboardPrefs.compactHeightEnabled)
        contentAreaView = contentArea
        candidateGridView = candGrid
        symbolPanelView = symPanel
        numberPadView = numPad
        clipboardPanelView = clipPanel
        emojiPickerView = emoji
        quickMenuView = quickMenu
        deluxeHubView = deluxeHub
        mentorPanel = panel
    }

    private func pinEdges(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    // MARK: - 军师面板（完整保留原有功能）

    private func showMentorPanel() {
        isPanelVisible = true
        liveInboxPoller.stop()
        setOverlay(.none)
        heightConstraint?.constant = mentorPanelHeight
        weTypeTopBar?.isHidden = true
        contentAreaView?.isHidden = true
        mentorPanel?.isHidden = false
        mentorPanel?.resetScreen()
        syncFromSmartBridge(allowPasteboard: hasFullAccess)
        checkForSharedChatUpdate()
        refreshPanel()
    }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        [.left, .right, .bottom]
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        GoutouHaptics.prepare()
        if let latestCfg = GoutouConfig.load() {
            config = latestCfg
        }
        adoptSharedSettingsIfChanged()
        if hasFullAccess {
            SharedConstants.sharedDefaults?.set(Date().timeIntervalSince1970, forKey: GoutouKeyboardPrefs.fullAccessSeenKey)
        }
        syncDocumentContextIfNeeded()
        updateReturnKeyTitle()
        if hasFullAccess && !isTypingOrEditingDraft {
            let curChangeCount = UIPasteboard.general.changeCount
            if curChangeCount != lastRecordedPasteboardChangeCount {
                lastRecordedPasteboardChangeCount = curChangeCount
                if let clip = UIPasteboard.general.string,
                   !WeTypeClipboardHistory.isReserved(clip, configuredKey: config?.apiKey) {
                    WeTypeClipboardHistory.record(clip)
                }
            }
        }
        if keyboardPrefs.smartBarAutoDetect {
            startBridgeWatcher()
            if !isTypingOrEditingDraft {
                syncFromSmartBridge(allowPasteboard: hasFullAccess)
            }
        }
        isKeyboardOnScreen = true
        liveInboxNeedsFullSync = true
        updateLiveInboxPolling()
        guard isPanelVisible else { return }
        checkForSharedChatUpdate()
        refreshPanel()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        invalidateContactCaches()
        activeAssociations = []
        if activeOverlay != .deluxeHub {
            activeTwoStepPreview = nil
            activeSimulationReport = nil
        }
        if !isPanelVisible {
            lastResult = nil
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        disableSystemEdgeGestureDelays()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }

    /// 2.9 边缘键去掉系统手势延迟，消除 q/a/p/⌫/符/发送 等靠边键的首触滞后。
    private func disableSystemEdgeGestureDelays() {
        guard let recognizers = view.window?.gestureRecognizers else { return }
        for recognizer in recognizers {
            recognizer.delaysTouchesBegan = false
        }
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        guard currentMediaTime() >= suppressSelectionInvalidationUntil else { return }
        if hasActiveComposingPinyin || hasMarkedComposingText {
            resetComposingAfterExternalEvent(clearHostMarkedText: false)
        }
        invalidateInlineTabAndRewriteState()
    }

    private func invalidateInlineTabAndRewriteState() {
        if activeInlineDiffProposal != nil || showingInlineDiffUndo {
            inlineDiffUndoWorkItem?.cancel()
            activeInlineDiffProposal = nil
            showingInlineDiffUndo = false
        }
        if activeGhostTabProposal != nil || showingGhostTabUndo {
            ghostTabUndoWorkItem?.cancel()
            activeGhostTabProposal = nil
            showingGhostTabUndo = false
        }
        draftLengthBeforeRewrite = 0
        lastScheduledSemanticDraft = ""
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        resetComposingAfterExternalEvent(clearHostMarkedText: true)
        bridgeWatcher.stop()
        GoutouUserFrequencyStore.shared.flush()
        if hasFullAccess { GoutouUserFrequencyStore.shared.syncBackup(with: SharedConstants.sharedDefaults) }
        isKeyboardOnScreen = false
        liveInboxPoller.stop()
    }

    deinit {
        stallWorkItem?.cancel()
        stallSecondPassWorkItem?.cancel()
        backCorrectionExpireWorkItem?.cancel()
        inlineDiffUndoWorkItem?.cancel()
        ghostTabUndoWorkItem?.cancel()
        semanticTabDebounceWorkItem?.cancel()
        shortcutLoadingResetWorkItem?.cancel()
        activeHarnessTask?.cancel()
        darwinIPCTokens.forEach { $0.invalidate() }
        darwinIPCTokens.removeAll()
        bridgeWatcher.stop()
    }

    private func startBridgeWatcher() {
        guard hasFullAccess else { return }
        bridgeWatcher.start(
            onSmartBridgeChange: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect, !self.isTypingOrEditingDraft else { return }
                self.syncFromSmartBridge(allowPasteboard: true)
            },
            onPlainClipboardChange: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect, !self.isPanelVisible, !self.isTypingOrEditingDraft else { return }
                if let raw = UIPasteboard.general.string,
                   WeTypeClipboardHistory.isReserved(raw, configuredKey: self.config?.apiKey) {
                    return
                }
                self.hasUnreadSmartReply = true
                self.refreshTopBarAndComposing()
            },
            onPeriodicGroupCheck: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect, !self.isTypingOrEditingDraft else { return }
                self.syncFromSmartBridge(allowPasteboard: false)
            }
        )
    }

    override func textWillChange(_ textInput: UITextInput?) {
        super.textWillChange(textInput)
        syncDocumentContextIfNeeded()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncDocumentContextIfNeeded()
        updateReturnKeyTitle()
        // 2.6 正在拼字时区分「自身 setMarkedText 回声」与「宿主清空/点到别处/外部改写」：外部变更时仅本地复位，绝不误删正文
        if !nineKeyEngine.digits.isEmpty || !fullPinyinEngine.isEmpty || hasMarkedComposingText {
            let markedNow = typingSessionGuard.markedTextTracker.lastMarkedText ?? ""
            if !markedNow.isEmpty && effectiveHostDraftBeforeInput.hasSuffix(markedNow) {
                hostEchoedMarkedText = true
            }
            let shouldReset = GoutouComposingExternalResetEvaluator.shouldResetComposingLocally(
                isComposing: true,
                isSecureField: textDocumentProxy.isSecureTextEntry == true,
                withinOwnMutationWindow: currentMediaTime() < ownProxyMutationSuppressUntil,
                baseBeforeComposing: composingBaseBefore,
                baseAfterComposing: composingBaseAfter,
                lastMarkedText: typingSessionGuard.markedTextTracker.lastMarkedText,
                currentBefore: effectiveHostDraftBeforeInput,
                currentAfter: effectiveHostDraftAfterInput,
                currentSelected: effectiveHostSelectedText,
                hostEchoedMarkedText: hostEchoedMarkedText
            )
            if shouldReset {
                resetComposingAfterExternalEvent(clearHostMarkedText: false)
            } else {
                return
            }
        }
        // v5.0.17：双通道实发捕获——覆盖用户点微信原生绿色「发送」键（未经过键盘 Return，输入框瞬间从非空清空）
        if textDocumentProxy.isSecureTextEntry != true {
            let curBefore = effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let curAfter = (textDocumentProxy.documentContextAfterInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let curDoc = effectiveDocumentID
            if lastObservedHostDraftDocID == curDoc,
               curBefore.isEmpty, curAfter.isEmpty,
               !lastObservedHostDraftBefore.isEmpty,
               (CACurrentMediaTime() - lastBackspaceTimestamp) > 0.35 {
                let sentSnapshot = lastObservedHostDraftBefore
                lastObservedHostDraftBefore = ""
                // 「剪切」也会让输入框瞬间清空：剪贴板刚变过就不是发送
                if hasFullAccess, activeAdoptedDraft != nil, pasteboardCountAtDraftObservation >= 0,
                   UIPasteboard.general.changeCount != pasteboardCountAtDraftObservation {
                    activeAdoptedDraft = nil
                } else {
                    flushSentFeedbackIfEligible(finalText: sentSnapshot, triggerSource: "host_send_detected")
                    discardSuggestionsForAnsweredTurn()
                }
            } else {
                // 采用后又自己删光：这条没发出去，不再算数
                if curBefore.isEmpty, curAfter.isEmpty, !lastObservedHostDraftBefore.isEmpty,
                   let adopted = activeAdoptedDraft, adopted.documentID == curDoc,
                   Date().timeIntervalSince(adopted.insertedAt) > 0.5 {
                    activeAdoptedDraft = nil
                }
                // 没走拼音（英文、符号、粘贴）直接打进第一个字，同样让位
                if lastObservedHostDraftBefore.isEmpty, !curBefore.isEmpty, activeAdoptedDraft == nil {
                    collapseSmartRepliesForTyping()
                }
                lastObservedHostDraftBefore = curBefore
                lastObservedHostDraftDocID = curDoc
                if hasFullAccess, activeAdoptedDraft != nil {
                    pasteboardCountAtDraftObservation = UIPasteboard.general.changeCount
                }
                if var adopted = activeAdoptedDraft, adopted.documentID == curDoc, !curBefore.isEmpty {
                    adopted.latestDraftText = curBefore
                    activeAdoptedDraft = adopted
                }
            }
        }
        // 光标移动或宿主内容变更：立即使待确认的回溯改字失效并递增草稿修订号（G10-04 / G05-07）
        if let prop = backCorrectionEngine.pendingProposal {
            let curBefore = String(effectiveHostDraftBeforeInput.suffix(32))
            let curAfter = textDocumentProxy.documentContextAfterInput ?? ""
            if curBefore != prop.expectedTailSnapshot || !curAfter.isEmpty {
                backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
                typingSessionGuard.bumpDraftRevision()
                turnContext.draftRev = typingSessionGuard.draftRevision
            }
        }
        if mode == .englishQWERTY && activeOverlay == .none && !isPanelVisible && !isPrivateAgentInputActive {
            applySmartEnglishAutoShift()
        }
        if !activeAssociations.isEmpty && !isTypingOrEditingDraft {
            activeAssociations = []
        }
        if activeOverlay == .none && !isPanelVisible && !isPrivateAgentInputActive {
            refreshTopBarAndComposing()
        }
        // 草稿已发送/清空回归空闲时，安全释放同文档未过期的暂存更新
        if !isTypingOrEditingDraft {
            releaseDeferredExternalUpdatesIfIdle()
        }
        guard keyboardPrefs.smartBarAutoDetect, !isTypingOrEditingDraft else { return }
        let now = CACurrentMediaTime()
        guard now - lastTextChangeSyncTime >= 1.5 else { return }
        lastTextChangeSyncTime = now
        syncFromSmartBridge(allowPasteboard: false)
    }

    private func hideMentorPanel() {
        isPanelVisible = false
        panelTask?.cancel()
        panelTask = nil
        recognizedChatTask?.cancel()
        recognizedChatTask = nil
        recognizedChatAnalysis.cancelInFlight()
        mentorPanel?.isHidden = true
        weTypeTopBar?.isHidden = false
        contentAreaView?.isHidden = false
        heightConstraint?.constant = weTypeIdleHeight
        refreshTopBarAndComposing()
    }

    /// 换人物时把记忆管理页的状态清干净，免得看到上一个人的筛选结果
    private func resetMemoryBrowser() {
        memoryFilter = .all
        memoryQuery = ""
        memoryDetailID = nil
        memoryEditDraft = nil
        memoryPendingDeleteID = nil
    }

    private func refreshPanel() {
        // 记忆管理页要连归档的一起看，所以这里单独从 Repository 读一份完整的（很便宜）
        let now = Date()
        let allMemories = GoutouMemoryRepository.getMemories(personID: activeProfileID, includeArchived: true)
        mentorPanel?.render(GoutouPanelSnapshot(
            state: panelState,
            segments: segments,
            memory: memory,
            profiles: profiles,
            activeProfileID: activeProfileID,
            lastResult: lastResult,
            configSummary: config?.summary ?? "",
            memoryNote: memoryNote,
            memoryItems: MemoryManagement.items(
                personID: activeProfileID,
                memories: allMemories,
                filter: memoryFilter,
                query: memoryQuery,
                now: now
            ),
            memoryCounts: MemoryManagement.counts(personID: activeProfileID, memories: allMemories, now: now),
            memoryFilter: memoryFilter,
            memoryQuery: memoryQuery,
            memoryKeywords: MemoryManagement.quickKeywords(personID: activeProfileID, memories: allMemories),
            memoryDetail: memoryDetailID.flatMap {
                MemoryManagement.detail(id: $0, personID: activeProfileID, memories: allMemories, now: now)
            },
            memoryEditDraft: memoryEditDraft,
            memoryPendingDeleteID: memoryPendingDeleteID,
            sharedChat: recognizedChat.preview,
            automaticChatNotice: automaticChatNotice,
            sharedChatError: recognizedChat.errorMessage,
            activeRecognizedChat: recognizedChat.active,
            pendingSharedChat: sharedChatUpdate.pending,
            recognizedChatAnalysis: recognizedChatAnalysis.state
        ))
    }

    /// 给用户看的一句话；技术原文留给「查看详情」。
    private static func friendlyFailureSummary(_ error: GoutouAIError) -> String {
        switch error {
        case .badJSON, .badURL:
            return "分析失败，返回格式异常"
        case .reasoningOnly:
            return "分析失败：模型只回了思考，没有正文"
        case .timeout:
            return "分析失败：等太久了（超时）"
        case .network:
            return "分析失败：网络没通"
        case .http:
            return "分析失败：接口返回了错误"
        case .empty:
            return "分析失败：接口没给内容"
        case .notConfigured:
            return "还没配置 AI 接口"
        case .truncated:
            return "分析失败：模型输出被截断"
        }
    }

    /// 重新读一遍档案总表（改过档案之后调一次）。
    private func refreshProfiles() {
        let wasEmpty = profiles.isEmpty
        let book = GoutouProfileStore.loadBook()
        let changed = activeProfileID != book.activeProfileID || wasEmpty
        profiles = book.profiles
        activeProfileID = book.activeProfileID
        if changed {
            switchSmartContact(name: nil, id: nil, bindGoal: true, isInitialLoad: wasEmpty)
        }
    }

    /// 切到另一个人物：上下文/记忆/上次总结整组换掉。
    private func selectProfile(id: UUID) {
        GoutouProfileStore.select(id: id)
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        resetMemoryBrowser()
        panelTask?.cancel()
        panelTask = nil
        if let summary = GoutouProfileStore.activeProfile().summary {
            let restored = GoutouResult(headline: summary.headline, replies: summary.replies)
            lastResult = restored
            panelState = .ready(restored)
        } else {
            lastResult = nil
            panelState = .empty(banner: nil)
        }
        refreshPanel()
    }

    private func createProfile() {
        let profile = GoutouProfileStore.create(name: "人物 \(profiles.count + 1)")
        refreshProfiles()
        segments = []
        memory = []
        resetMemoryBrowser()
        lastResult = nil
        panelState = .empty(banner: "已新建「\(profile.name)」——把名字复制过来点「✏️ 改名」")
        refreshPanel()
    }

    private func deleteProfile(id: UUID) {
        GoutouProfileStore.delete(id: id)
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        resetMemoryBrowser()
        if let summary = GoutouProfileStore.activeProfile().summary {
            let restored = GoutouResult(headline: summary.headline, replies: summary.replies)
            lastResult = restored
            panelState = .ready(restored)
        } else {
            lastResult = nil
            panelState = .empty(banner: nil)
        }
        refreshPanel()
    }

    /// 没有 App Group，没法在键盘里打字输入名字：拿剪贴板第一行当名字。
    private func renameProfile(id: UUID) {
        guard let text = clipboardText() else {
            panelState = .needsFullAccess("剪贴板里没读到内容。先把名字复制好再来改名（没开「允许完全访问」时读剪贴板会失败）。")
            refreshPanel()
            return
        }
        let firstLine = text.split(separator: "\n").first.map(String.init) ?? text
        let name = String(firstLine.trimmed.prefix(20))
        guard !name.isEmpty else {
            panelState = .empty(banner: "剪贴板第一行是空的")
            refreshPanel()
            return
        }
        GoutouProfileStore.rename(id: id, to: name)
        refreshProfiles()
        panelState = .empty(banner: "已改名为「\(name)」")
        refreshPanel()
    }

    /// 分析成功之后，把这次总结记在当前人物名下（切回来还能看到）。
    private func saveSummary(_ result: GoutouResult) {
        GoutouProfileStore.updateProfile(id: activeProfileID) { profile in
            profile.summary = GoutouSavedSummary(headline: result.headline, replies: result.replies, savedAt: Date())
        }
        refreshProfiles()
    }

    private func clipboardText() -> String? {
        let text = UIPasteboard.general.string?.trimmed
        guard let text, !text.isEmpty,
              !WeTypeClipboardHistory.isReserved(text, configuredKey: config?.apiKey) else { return nil }
        return text
    }

    /// 剪贴板第一行（记忆管理的搜索词 / 替换内容都只用第一行）
    private func clipboardFirstLine() -> String? {
        guard let text = clipboardText() else { return nil }
        let first = text.split(separator: "\n").first.map(String.init) ?? text
        let value = first.trimmed
        return value.isEmpty ? nil : value
    }

    /// 背景优先读草稿（你在聊天框里打的那句），读不到再退到剪贴板。
    private func draftText() -> String? {
        let text = textDocumentProxy.documentContextBeforeInput?.trimmed
        return (text?.isEmpty ?? true) ? nil : text
    }

    private func addSegment(_ speaker: GoutouSpeaker) {
        let content = speaker == .background ? (draftText() ?? clipboardText()) : clipboardText()
        guard let text = content, !text.isEmpty else {
            panelState = .needsFullAccess(speaker == .background
                ? "草稿和剪贴板都没读到内容。要么先打一句背景，要么复制一段再点。没开「允许完全访问」时读剪贴板会失败。"
                : "剪贴板里没读到内容。要么剪贴板是空的，要么没开「允许完全访问」。")
            refreshPanel()
            return
        }
        segments.append(GoutouSegment(speaker: speaker, text: text))
        GoutouSegmentStore.save(segments)
        panelState = .empty(banner: nil)
        refreshPanel()
    }

    /// 长期档案：把剪贴板里的一段文字当成一条记忆存下来。
    private func importMemoryFromClipboard() {
        guard let text = clipboardText() else {
            panelState = .needsFullAccess("剪贴板里没读到内容。先把「她生日 3 月 5 日」这类内容复制好，再点导入。没开「允许完全访问」时读剪贴板会失败。")
            refreshPanel()
            return
        }
        do {
            _ = try GoutouMemoryRepository.addMemory(content: text, personID: activeProfileID, sourceType: .manual)
            memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
            panelState = .empty(banner: "已记下第 \(memory.count) 条，下次分析会带上")
        } catch {
            panelState = .empty(banner: "这条没记住（内容为空或人物不存在）")
        }
        refreshPanel()
    }

    private func importConfigFromClipboard() {
        guard let text = UIPasteboard.general.string else {
            panelState = .needsFullAccess("剪贴板里没读到内容，请改用「配置键盘本机接口」逐项手动粘贴保存。")
            refreshPanel()
            return
        }
        guard let parsed = GoutouConfig.parse(importText: text) else {
            panelState = .empty(banner: "剪贴板里不是配置文本（请使用「配置键盘本机接口」逐项粘贴保存）")
            refreshPanel()
            return
        }
        guard parsed.save() else {
            panelState = .empty(banner: "本机配置保存失败（Keychain 写入未成功），已保留原有配置")
            refreshPanel()
            return
        }
        config = GoutouConfig.load() ?? parsed
        panelState = .empty(banner: "已保存：\(parsed.summary)")
        refreshPanel()
    }

    // MARK: - 识别聊天分析（阶段 9）

    /// 作废在途请求并清掉这份聊天已有的分析：读取新聊天、取消使用、取消分析都走这里。
    private func dropRecognizedChatAnalysis() {
        recognizedChatTask?.cancel()
        recognizedChatTask = nil
        recognizedChatAnalysis.invalidate()
    }

    /// FINAL: opening the dog entry reads validated local data and adopts new content.
    /// No analysis request can originate here; failures preserve the existing context.
    private func checkForSharedChatUpdate() {
        guard hasFullAccess else {
            // App Group 读不到就别假装发现了更新（自动检查与网络 AI 的完全访问不是一回事，这里只按能否读容器判断）
            sharedChatUpdate = .idle
            return
        }
        let previousTask = recognizedChatTask
        let loaded = SharedChatAutoLoader.load(read: { try SharedChatStore().read() },
            chat: &recognizedChat, analysis: &recognizedChatAnalysis,
            cancelPrevious: { previousTask?.cancel() })
        switch loaded {
        case .adopted(let count):
            recognizedChatTask = nil
            automaticChatNotice = "已自动载入最新聊天 · \(count) 条"
            sharedChatUpdate = .upToDate
        case .unchanged:
            automaticChatNotice = recognizedChat.active.map { "当前聊天 · \($0.messageCount) 条" }
        case .failed:
            break
        }
    }

    /// 用户主动点「分析这段聊天」才会走到这里。
    ///
    /// 准入判断全在状态机里（完全访问 / 配置 / 人格 / 有没有 Active Context / 是不是正在跑），
    /// 这里只负责把 Prompt 拼好交给现有 AI 网络层，再按代际号把结果写回去。
    /// 不碰 `segments` / `lastResult` / 记忆链路，也不插输入框。
    private func startRecognizedChatAnalysis() {
        let start = recognizedChatAnalysis.begin(
            hasFullAccess: hasFullAccess,
            config: config,
            skillAvailable: !skillText.isEmpty,
            context: recognizedChat.active
        )
        guard case .started(let generation) = start else {
            // .alreadyRunning 不会改状态；其它情况状态机已经写好了失败原因。
            refreshPanel()
            return
        }

        guard let activeContext = recognizedChat.active,
              let userMessage = RecognizedChatPrompt.userMessage(messages: activeContext.messages) else {
            recognizedChatAnalysis.complete(generation: generation, result: .failure(.noActiveContext))
            refreshPanel()
            return
        }
        guard let config = config else {
            recognizedChatAnalysis.complete(generation: generation, result: .failure(.notConfigured))
            refreshPanel()
            return
        }


        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: userMessage, warmthScore: currentScore, maxDocs: 2)
        let enrichedSkill = routed.promptBlock.isEmpty ? skillText : "\(skillText)\n\n\(routed.promptBlock)"

        recognizedChatTask = GoutouAIClient.analyzeChat(
            config: config,
            systemPrompt: RecognizedChatPrompt.systemPrompt(skill: enrichedSkill),
            userMessage: userMessage
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // 代际号对不上（用户已经读了别的聊天 / 取消使用 / 收起面板）就一个字都不写。
                guard self.recognizedChatAnalysis.generation == generation else { return }
                self.recognizedChatTask = nil
                switch result {
                case .success(let fields):
                    // 宽容拆出来的字段在这里做阶段 10 的严格归一化：恰好 3 条、非空、去重、长度上限。
                    self.recognizedChatAnalysis.complete(
                        generation: generation,
                        result: RecognizedChatResult.normalized(fields)
                    )
                case .failure(let error):
                    self.recognizedChatAnalysis.complete(generation: generation, result: .failure(.ai(error)))
                }
                self.refreshPanel()
            }
        }
        refreshPanel()
    }

    private func startAnalysis() {
        guard !segments.isEmpty else {
            panelState = .empty(banner: "先加至少一段上下文（点 👤对方 / 🙋我）")
            refreshPanel()
            return
        }
        guard let config = config, config.isReady else {
            panelState = .needsConfig
            refreshPanel()
            return
        }
        guard !skillText.isEmpty else {
            panelState = .failed(
                summary: "分析失败：军师人格没打进包",
                detail: "GoutouSkill.md 不在 Keyboard Extension 的 bundle 里，需要重新构建一次。"
            )
            refreshPanel()
            return
        }

        panelTask?.cancel()
        panelState = .loading
        refreshPanel()

        let rawJoined = segments.map(\.text).joined(separator: "\n")
        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: rawJoined, warmthScore: currentScore, maxDocs: 2)
        let enrichedSkill = routed.promptBlock.isEmpty ? skillText : "\(skillText)\n\n\(routed.promptBlock)"
        let systemPrompt = GoutouPrompt.systemPrompt(skill: enrichedSkill)
        // 只把「和这次聊天最相关」的 Top-K 发给模型；筛选出任何问题就退回少量高重要度记忆
        let selection = MemorySelector.select(
            personID: activeProfileID,
            chat: segments,
            task: .current,
            memories: memory
        )
        let chosen = (selection.items.isEmpty && !memory.isEmpty)
            ? MemorySelector.fallback(personID: activeProfileID, memories: memory).items
            : selection.items
        lastMemorySelection = selection
        // 近期状态标一下，免得模型把它当永久事实
        let memoryLines = chosen.map { $0.category.isStable ? $0.content : "（近期）\($0.content)" }
        let userMessage = GoutouPrompt.userMessage(
            segments: segments,
            memory: memoryLines,
            extraRequirement: GoutouPrompt.replyRequirement
        )
        let analysisPersonID = activeProfileID
        let analysisSegments = segments
        let analysisSessionID = UUID()
        panelTask = GoutouAIClient.analyze(
            config: config,
            systemPrompt: systemPrompt,
            userMessage: userMessage
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.panelTask = nil
                switch result {
                case .success(let value):
                    self.lastResult = value
                    self.panelState = .ready(value)
                    self.saveSummary(value)
                    self.refreshPanel()
                    // 主分析成功之后才去归纳记忆（失败路径根本不走这里）
                    self.runMemoryExtraction(
                        personID: analysisPersonID,
                        segments: analysisSegments,
                        sessionID: analysisSessionID
                    )
                case .failure(let error):
                    self.panelState = .failed(
                        summary: KeyboardViewController.friendlyFailureSummary(error),
                        detail: error.message
                    )
                }
                self.refreshPanel()
            }
        }
    }

    // MARK: - 自动归纳记忆（第六阶段补：最近聊天 → 人物记忆）

    /// 主分析成功后才调用；任何一步失败都**不改记忆**。
    private func runMemoryExtraction(personID: UUID, segments: [GoutouSegment], sessionID: UUID) {
        guard let config = config, config.isReady, !segments.isEmpty else { return }
        memoryNote = "正在归纳这次聊天…"
        refreshPanel()
        GoutouMemoryExtractor.extract(config: config, existing: memory, segments: segments) { [weak self] candidates in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // 解析失败 / 请求失败 → 记忆一个字都不动
                guard let candidates = candidates else {
                    self.memoryNote = nil
                    self.refreshPanel()
                    return
                }
                self.commitMemory(candidates, personID: personID, sessionID: sessionID, messageCount: segments.count)
            }
        }
    }

    /// 事务提交：再次确认还是这个人，再算新数组，最后一次性写回。
    private func commitMemory(
        _ candidates: [GoutouMemoryCandidate],
        personID: UUID,
        sessionID: UUID,
        messageCount: Int
    ) {
        guard personID == activeProfileID else {
            memoryNote = nil
            refreshPanel()
            return
        }
        let existing = GoutouMemoryRepository.getMemories(personID: personID, includeArchived: true)
        let applied = GoutouMemoryApplier.apply(
            candidates,
            to: existing,
            personID: personID,
            sessionID: sessionID,
            messageRange: messageCount > 0 ? 1...messageCount : nil
        )
        guard applied.changed > 0 else {
            memoryNote = "这次没有新的可记内容"
            refreshPanel()
            runMemoryMaintenanceIfNeeded(personID: personID)
            return
        }
        do {
            try GoutouMemoryRepository.replaceMemories(applied.items, personID: personID)
            memory = GoutouMemoryRepository.getMemories(personID: personID)
            memoryNote = "已从本次聊天更新 \(applied.changed) 条记忆"
            refreshPanel()
            runMemoryMaintenanceIfNeeded(personID: personID)
            return
        } catch {
            // 落盘失败：界面上的记忆保持原样，不做假承诺
            memoryNote = "记忆没写进去（人物不存在），这次不算"
        }
        refreshPanel()
    }

    /// 6.8 轻量整理：合并近义记忆、归档过期的近期状态。
    ///
    /// 全在本地算（不联网、不花 Token、没有 Timer）：每次分析成功只累加计数，
    /// 达到阈值（条数 / 次数的任一）且距上次整理够久，才真正整理一次。
    private func runMemoryMaintenanceIfNeeded(personID: UUID) {
        guard personID == activeProfileID else { return }
        guard let plan = MemoryMaintenance.noteAnalysisAndMaybeRun(personID: personID) else { return }
        memory = GoutouMemoryRepository.getMemories(personID: personID)
        lastMemorySelection = nil
        if plan.mergedGroupCount > 0 || plan.archivedCount > 0 {
            memoryNote = "顺手整理了记忆：合并 \(plan.mergedGroupCount) 组、归档 \(plan.archivedCount) 条"
        }
        refreshPanel()
    }

    private func refreshNineKeyView() {
        let nowNineComposing = (mode == .chineseNineKey && !nineKeyEngine.digits.isEmpty)
        if lastNineKeyComposingFlag && !nowNineComposing {
            returnKeyGuard.didTransitionNineKeyContextToNewline(now: currentMediaTime())
        }
        lastNineKeyComposingFlag = nowNineComposing
        let snap = (mode == .chineseNineKey) ? currentComposingSnapshot(limit: 28) : nil
        nineKeyView?.render(
            digits: nineKeyEngine.digitsDisplay,
            pinyinHint: snap?.pinyinDisplay ?? "",
            candidates: snap?.candidates ?? [],
            page: page,
            syllableOptions: snap?.syllableOptions ?? [],
            lockedSyllable: nineKeyEngine.lockedSyllable,
            lockedSyllables: nineKeyEngine.lockedSyllables
        )
        refreshTopBarAndComposing()
    }

    /// 同步原生 iOS 内联拼音高亮（setMarkedText）：经纯字母白名单硬不变量清洗（绝不泄漏数字 8e/9mo），相同文档下相同内联拼音不重复调用；私密问军师态严格静默！
    private func syncInlineMarkedText(_ preview: String?) {
        if isPrivateAgentInputActive {
            clearInlineMarkedText()
            return
        }
        let docID = effectiveDocumentID
        let display = GoutouIMEInvariantGuard.sanitizePinyinPreview(preview)
        if !display.isEmpty {
            captureComposingBaseIfNeeded()
            guard typingSessionGuard.markedTextTracker.beginSetMarkedText(display, documentID: docID) else {
                return
            }
            markOwnProxyMutation()
            textDocumentProxy.setMarkedText(display, selectedRange: NSRange(location: display.utf16.count, length: 0))
            onSetMarkedTextForTesting?(display, docID)
        } else {
            clearInlineMarkedText()
        }
    }

    private func clearInlineMarkedText() {
        let docID = effectiveDocumentID
        resetComposingBase()
        guard typingSessionGuard.markedTextTracker.beginClearMarkedText(forDocumentID: docID) else {
            return
        }
        markOwnProxyMutation()
        textDocumentProxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        textDocumentProxy.unmarkText()
        onUnmarkTextForTesting?(docID)
    }

    /// 英文模式句首/句末智能首字母自动大写
    private func applySmartEnglishAutoShift() {
        guard mode == .englishQWERTY, !isPrivateAgentInputActive else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        let shouldCap: Bool
        if trimmed.isEmpty {
            shouldCap = true
        } else if let last = trimmed.last, (last == "." || last == "!" || last == "?" || last == "\n"),
                  before.hasSuffix(" ") || before.hasSuffix("\n") {
            shouldCap = true
        } else {
            shouldCap = false
        }
        if shouldCap && !shiftOn {
            shiftOn = true
            fullKeyboardView?.setShift(true)
        }
    }

    private func insertHostText(_ text: String) {
        markOwnProxyMutation()
        textDocumentProxy.insertText(text)
        onHostTextInsertedForTesting?(text)
    }

    private func insertHostNewline() {
        markOwnProxyMutation()
        textDocumentProxy.insertText("\n")
        onHostNewlineInsertedForTesting?()
    }

    /// 统一键盘输出路由器：若正处于「私密问军师 / 交代目标」模式，所有打字只写入私密提问框，绝不泄露进微信输入框！
    private func emitTypedText(_ text: String, explicitlyPicked: Bool = false) {
        GoutouUserFrequencyStore.shared.noteOtherInput()
        if isPrivateAgentInputActive {
            privateAgentQuery += text
            refreshTopBarAndComposing()
        } else {
            // 苹果 UITextInput 原子规范：带 markedText 时调用 insertText 会一次性把高亮拼音替换为最终汉字并自动 unmark
            typingSessionGuard.markedTextTracker.didCommitTextIntoHost()
            resetComposingBase()
            insertHostText(text)
            if var draftOverride = hostDraftOverrideForTesting {
                draftOverride.append(text)
                hostDraftOverrideForTesting = draftOverride
            }
            typingSessionGuard.bumpDraftRevision()
            turnContext.draftRev = typingSessionGuard.draftRevision
            showingBackCorrectionUndo = false
            invalidateInlineTabAndRewriteState()
            draftAdvisor.didEdit(sessionID: turnContext.sessionID)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                backCorrectionEngine.isEnabled = keyboardPrefs.localBackCorrectionEnabled
                backCorrectionEngine.recordPickedWord(text, explicitlyPicked: explicitlyPicked, nowMs: nowMs)
                evaluateBackCorrectionIfEligible(nowMs: nowMs)
            }
            scheduleIdleStallEvaluation()
        }
    }

    private func emitTypedBackspace() {
        if isPrivateAgentInputActive {
            if !privateAgentQuery.isEmpty {
                privateAgentQuery.removeLast()
            }
            refreshTopBarAndComposing()
        } else {
            clearInlineMarkedText()
            lastBackspaceTimestamp = CACurrentMediaTime()
            markOwnProxyMutation()
            textDocumentProxy.deleteBackward()
            GoutouUserFrequencyStore.shared.noteBackspace()
            onHostDeleteBackwardForTesting?()
            if var draftOverride = hostDraftOverrideForTesting, !draftOverride.isEmpty {
                draftOverride.removeLast()
                hostDraftOverrideForTesting = draftOverride
            }
            typingSessionGuard.bumpDraftRevision()
            turnContext.draftRev = typingSessionGuard.draftRevision
            showingBackCorrectionUndo = false
            invalidateInlineTabAndRewriteState()
            draftAdvisor.didEdit(sessionID: turnContext.sessionID)
            backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
            scheduleIdleStallEvaluation()
            if !isTypingOrEditingDraft {
                releaseDeferredExternalUpdatesIfIdle()
            }
        }
    }

    private func evaluateBackCorrectionIfEligible(nowMs: Int64) {
        guard keyboardPrefs.localBackCorrectionEnabled,
              !isPrivateAgentInputActive,
              textDocumentProxy.isSecureTextEntry != true else {
            return
        }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let mode: GoutouInputMode = isPrivateAgentInputActive ? .privateAgent : .normalTyping
        if backCorrectionEngine.evaluate(beforeCursor: before, afterCursor: after, inputMode: mode, nowMs: nowMs) != nil {
            backCorrectionExpireWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
                self.refreshTopBarAndComposing()
            }
            backCorrectionExpireWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
            refreshTopBarAndComposing()
        }
    }

    /// 停顿门槛仲裁（900ms P3 / 1200ms P4），仅使用可取消 `DispatchWorkItem`（绝不使用 Timer！）。
    private func scheduleIdleStallEvaluation() {
        stallWorkItem?.cancel()
        stallSecondPassWorkItem?.cancel()
        let p3Work = DispatchWorkItem { [weak self] in
            guard let self, self.currentComposingInfo() == nil, !self.isPrivateAgentInputActive else { return }
            self.refreshTopBarAndComposing()
        }
        let p4Work = DispatchWorkItem { [weak self] in
            guard let self, self.currentComposingInfo() == nil, !self.isPrivateAgentInputActive else { return }
            self.refreshTopBarAndComposing()
        }
        stallWorkItem = p3Work
        stallSecondPassWorkItem = p4Work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: p3Work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25, execute: p4Work)
    }

    /// 统一按当前修订绑定的候选快照提交首候选（空格键专用：顶栏所见即空格所上屏，部分词保留未消费尾部，不重复写/不重复学频）。
    private func commitFirstCandidateOnSpace() {
        guard let snapshot = currentComposingSnapshot(limit: 28) else {
            clearInlineMarkedText()
            refreshNineKeyView()
            return
        }
        if let primary = snapshot.primaryItem {
            commitComposingCandidate(primary, snapshot: snapshot, explicitlyPicked: false)
            return
        }
        let fallback = snapshot.pinyinDisplay.isEmpty ? snapshot.rawInput : snapshot.pinyinDisplay.replacingOccurrences(of: "'", with: "")
        switch mode {
        case .chineseNineKey:
            nineKeyEngine.clear()
        case .chineseFullPinyin:
            fullPinyinEngine.clear()
        case .englishQWERTY:
            break
        }
        invalidateComposingSnapshot()
        if !fallback.isEmpty {
            emitTypedText(fallback, explicitlyPicked: false)
        } else {
            clearInlineMarkedText()
        }
        if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
    }

    /// 结束当前输入态时的有界全量冲刷（标点/换行/切面板/切模式）：走同一快照路径，最多 8 步避免丢失残尾且杜绝无界循环。
    private func flushActiveComposing(forceFullClear: Bool = true) {
        for _ in 0..<8 {
            guard let snapshot = currentComposingSnapshot(limit: 28) else {
                clearInlineMarkedText()
                break
            }
            if let primary = snapshot.primaryItem {
                commitComposingCandidate(primary, snapshot: snapshot, explicitlyPicked: false)
            } else {
                let fallback = snapshot.pinyinDisplay.isEmpty ? snapshot.rawInput : snapshot.pinyinDisplay.replacingOccurrences(of: "'", with: "")
                if mode == .chineseNineKey {
                    nineKeyEngine.clear()
                } else if mode == .chineseFullPinyin {
                    fullPinyinEngine.clear()
                }
                invalidateComposingSnapshot()
                if !fallback.isEmpty {
                    emitTypedText(fallback, explicitlyPicked: false)
                } else {
                    clearInlineMarkedText()
                }
                break
            }
            if !forceFullClear { break }
            if mode == .chineseNineKey && nineKeyEngine.digits.isEmpty { break }
            if mode == .chineseFullPinyin && fullPinyinEngine.isEmpty { break }
            if mode == .englishQWERTY { break }
        }
        if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
    }

    /// 把正在拼的九宫格拼音冲刷上屏（仅在当前模式为九宫格时走统一快照，避免双路径重复写入/学频）。
    private func flushComposing() {
        if mode == .chineseNineKey {
            flushActiveComposing(forceFullClear: true)
        } else if !nineKeyEngine.digits.isEmpty {
            nineKeyEngine.clear()
            invalidateComposingSnapshot()
        }
    }

    /// 微信输入法九宫格按键分发。
    private func handleNineKeyAction(_ action: NineKeyAction) {
        switch action {
        case .digit(let key):
            activeAssociations = []
            nineKeyEngine.appendDigit(key)
            refreshNineKeyView()

        case .replaceLastDigitWithLiteral(let digit):
            // 仅当当前缓冲只剩刚按下的那 1 位数字时才允许上滑替换直出，拼写多字中途绝不强行提交半截错词！
            guard nineKeyEngine.digits.count <= 1 else { break }
            activeAssociations = []
            _ = nineKeyEngine.deleteBackward()
            refreshNineKeyView()
            emitTypedText(digit)

        case .boundary:
            activeAssociations = []
            nineKeyEngine.toggleBoundaryAtEnd()
            refreshNineKeyView()

        case .selectSyllable(let syllable):
            activeAssociations = []
            nineKeyEngine.toggleLockedSyllable(syllable)
            refreshNineKeyView()

        case .zero, .space:
            activeAssociations = []
            if nineKeyEngine.digits.isEmpty {
                emitTypedText(" ")
            } else {
                commitFirstCandidateOnSpace()
            }

        case .literal(let text):
            activeAssociations = []
            flushComposing()
            emitTypedText(text)

        case .candidate(let word):
            commitExpandedCandidate(word)

        case .delete:
            activeAssociations = []
            if !nineKeyEngine.deleteBackward() {
                emitTypedBackspace()
            }
            refreshNineKeyView()

        case .clear:
            activeAssociations = []
            nineKeyEngine.clear()
            invalidateComposingSnapshot()
            refreshNineKeyView()
            if !isTypingOrEditingDraft {
                releaseDeferredExternalUpdatesIfIdle()
            }

        case .openMentor:
            showMentorPanel()

        case .showLetters:
            setOverlay(.none)

        case .showNumbers:
            flushComposing()
            setOverlay(activeOverlay == .numbers ? .none : .numbers)

        case .showSymbols:
            flushComposing()
            setOverlay(activeOverlay == .symbols ? .none : .symbols)

        case .toggleMode:
            flushComposing()
            lastChineseMode = .chineseNineKey
            UserDefaults.standard.set(lastChineseMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
            switchToMode(.englishQWERTY)

        case .newline:
            activeAssociations = []
            if !nineKeyEngine.digits.isEmpty {
                flushComposing()
                return
            }
            guard returnKeyGuard.shouldAllowContextNewline(now: currentMediaTime()) else { return }
            if isPrivateAgentInputActive {
                submitPrivateAgentInput()
            } else {
                insertHostNewline()
            }

        case .returnKey:
            if !nineKeyEngine.digits.isEmpty {
                flushComposing()
                returnKeyGuard.didCommitComposingViaReturn(now: currentMediaTime())
                updateReturnKeyTitle()
                return
            }
            guard returnKeyGuard.shouldAllowReturn(now: currentMediaTime()) else { return }
            if isPrivateAgentInputActive {
                submitPrivateAgentInput()
            } else if let rawDraft = textDocumentProxy.documentContextBeforeInput,
                      let superCmd = GoutouSuperTerminalParser.parse(rawDraft) {
                runSuperTerminalCommand(superCmd)
            } else {
                captureOutgoingSentenceIfEligible()
                insertHostNewline()
            }

        case .nextKeyboard:
            advanceToNextInputMode()

        case .moveCursor(let offset):
            guard !isPrivateAgentInputActive, nineKeyEngine.digits.isEmpty else { return }
            markOwnProxyMutation()
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
    }

    private func switchToMode(_ newMode: Mode) {
        clearInlineMarkedText()
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: KeyboardViewController.modeStorageKey)
        if newMode != .englishQWERTY {
            lastChineseMode = newMode
            UserDefaults.standard.set(newMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
        }
        rebuildKeyboard()
        if newMode == .englishQWERTY {
            applySmartEnglishAutoShift()
        }
    }

    @objc private func handleSwitchToChinese() {
        switchToMode(.chineseNineKey)
    }
}

// MARK: - 九键键盘回调

extension KeyboardViewController: NineKeyKeyboardViewDelegate {
    func nineKeyKeyboardView(_ view: NineKeyKeyboardView, didTrigger action: NineKeyAction) {
        handleNineKeyAction(action)
    }
}

// MARK: - 军师面板回调

extension KeyboardViewController: GoutouPanelViewDelegate {
    func goutouPanel(_ panel: GoutouPanelView, didTrigger action: GoutouPanelAction) {
        switch action {
        case .back:
            hideMentorPanel()

        case .readAppGroupProbe:
            guard hasFullAccess else {
                panel.showAppGroupDiagnostic("App Group：请先开启键盘「允许完全访问」，再读取测试。")
                break
            }
            do {
                let probe = try AppGroupDiagnostics().readProbe()
                panel.showAppGroupDiagnostic("主 App → 输入法通信成功\n写入时间：\(probe.timestamp)\n固定测试值：\(probe.value)")
            } catch {
                panel.showAppGroupDiagnostic("App Group：\(error.localizedDescription)")
            }

        case .readRecognizedChat:
            // 重新读取＝先作废旧预览和旧的活动上下文，再读文件（读失败也不会留下旧聊天当上下文）。
            dropRecognizedChatAnalysis()
            if hasFullAccess {
                recognizedChat.read { try SharedChatStore().read() }
            } else {
                recognizedChat.invalidate(withError: "没有开启键盘完全访问。请到设置开启「允许完全访问」后重试。")
            }
            // 刚读到的这份就是键盘「已经知道」的聊天的了：不再提示发现新聊天
            if let preview = recognizedChat.preview {
                knownSharedChatFingerprint = SharedChatUpdateDetector.fingerprint(of: preview)
                sharedChatUpdate = .upToDate
            }
            refreshPanel()
            panel.showSharedChatPreview()

        case .useLatestSharedChat:
            // 用户明确点了才动：先取消在跑的旧 AI 请求、作废旧分析（analysis / tone / replies），
            // 再把 Active 换成最新这份。**不**调用 AI。
            guard let pending = sharedChatUpdate.pending else { break }
            dropRecognizedChatAnalysis()
            recognizedChat.adoptActive(pending.snapshot)
            knownSharedChatFingerprint = pending.fingerprint
            sharedChatUpdate = .upToDate
            refreshPanel()

        case .useRecognizedChat:
            // 只改本地状态：不读文件、不写人物记忆、不发任何网络请求（阶段 9 才接 AI）。
            recognizedChat.usePreview()
            refreshPanel()

        case .cancelRecognizedChatUse:
            // 只取消使用：预览仍在，共享聊天文件不动；这份聊天已有的分析也一起作废。
            recognizedChat.cancelUse()
            dropRecognizedChatAnalysis()
            refreshPanel()

        case .analyzeRecognizedChat:
            // 阶段 9 唯一会发网络请求的分支。
            startRecognizedChatAnalysis()

        case .cancelRecognizedChatAnalysis:
            dropRecognizedChatAnalysis()
            refreshPanel()

        case .insertRecognizedReply(let reply):
            // 阶段 11：只有「当前结果里逐字有这一条」才把原文插进输入框。
            // 不重新分析、不清草稿、不加空格 / 换行、不模拟回车、不发送、不写记忆、不落盘。
            let proxy = textDocumentProxy
            RecognizedReplyInsert.perform(reply, from: recognizedChatAnalysis) { proxy.insertText($0) }

        case .importConfig:
            importConfigFromClipboard()

        case .saveLocalConfig(let localConfig):
            if localConfig.save() {
                config = GoutouConfig.load() ?? localConfig
                panelState = .empty(banner: "已保存本机配置：\(localConfig.summary)")
            } else {
                panelState = .empty(banner: "本机配置保存失败（Keychain 写入未成功），已保留原有配置")
            }
            refreshPanel()

        case .clearConfig:
            if GoutouConfig.clear() {
                config = nil
                panelState = .empty(banner: "配置已清空")
            } else {
                panelState = .empty(banner: "清空配置失败，请重试")
            }
            refreshPanel()

        case .addSegment(let speaker):
            addSegment(speaker)

        case .deleteSegment(let index):
            guard segments.indices.contains(index) else { break }
            segments.remove(at: index)
            GoutouSegmentStore.save(segments)
            panelState = .empty(banner: "已删掉第 \(index + 1) 段，可以重新分析")
            refreshPanel()

        case .importMemory:
            importMemoryFromClipboard()

        case .setMemoryFilter(let filter):
            memoryFilter = filter
            refreshPanel()

        case .setMemoryQuery(let query):
            memoryQuery = query.trimmed
            refreshPanel()

        case .searchMemoryFromClipboard:
            guard let word = clipboardFirstLine() else {
                panelState = .needsFullAccess("剪贴板里没读到内容。先把要搜的词复制好再点「📋 取词」（没开「允许完全访问」时读剪贴板会失败）。")
                refreshPanel()
                break
            }
            memoryQuery = word
            memoryDetailID = nil
            memoryEditDraft = nil
            refreshPanel()

        case .openMemory(let id):
            memoryDetailID = id
            memoryEditDraft = nil
            refreshPanel()

        case .closeMemoryDetail:
            memoryDetailID = nil
            memoryEditDraft = nil
            memoryPendingDeleteID = nil
            refreshPanel()

        case .requestDeleteMemory(let id):
            memoryPendingDeleteID = id
            refreshPanel()

        case .cancelDeleteMemory:
            memoryPendingDeleteID = nil
            refreshPanel()

        case .confirmDeleteMemory(let id):
            memoryPendingDeleteID = nil
            // 删完就没这条了，先把详情收起来再刷新，免得渲染一个不存在的 id
            memoryDetailID = nil
            memoryEditDraft = nil
            performMemoryAction(.delete(id), successNote: "已删掉这条记忆")

        case .archiveMemory(let id):
            performMemoryAction(.archive(id), successNote: "已归档（不参与分析，随时可以恢复）")

        case .unarchiveMemory(let id):
            performMemoryAction(.unarchive(id), successNote: "已恢复，重新参与分析")

        case .confirmMemory(let id):
            performMemoryAction(.confirm(id), successNote: "已确认仍然有效，权重恢复")

        case .beginMemoryEdit(let id):
            guard let target = GoutouMemoryRepository.getMemory(id: id, personID: activeProfileID) else { break }
            memoryDetailID = id
            memoryEditDraft = MemoryEditDraft(memory: target)
            refreshPanel()

        case .cancelMemoryEdit:
            memoryEditDraft = nil
            refreshPanel()

        case .cycleMemoryCategory:
            memoryEditDraft?.nextCategory()
            refreshPanel()

        case .cycleMemoryImportance:
            memoryEditDraft?.nextImportance()
            refreshPanel()

        case .useClipboardForMemoryContent:
            guard var draft = memoryEditDraft else { break }
            guard let word = clipboardFirstLine() else {
                panelState = .needsFullAccess("剪贴板里没读到内容。先把新内容复制好再点「用剪贴板第一行替换内容」（没开「允许完全访问」时读剪贴板会失败）。")
                refreshPanel()
                break
            }
            draft.content = word
            memoryEditDraft = draft
            refreshPanel()

        case .saveMemoryEdit(let id):
            guard let draft = memoryEditDraft else { break }
            memoryEditDraft = nil
            performMemoryAction(
                .update(id: id, content: draft.content, category: draft.category, importance: draft.importance),
                successNote: "已保存这条记忆"
            )

        case .selectProfile(let id):
            selectProfile(id: id)

        case .createProfile:
            createProfile()

        case .deleteProfile(let id):
            deleteProfile(id: id)

        case .renameProfile(let id):
            renameProfile(id: id)

        case .analyze:
            startAnalysis()

        case .cancel:
            panelTask?.cancel()
            panelTask = nil
            panelState = .empty(banner: "已取消")
            refreshPanel()

        case .clearSegments:
            segments = []
            GoutouSegmentStore.clear()
            panelState = .empty(banner: nil)
            refreshPanel()

        case .copyFullAccessSteps:
            UIPasteboard.general.string = GoutouPanelView.fullAccessSteps
            panelState = .empty(banner: "已复制。照着走一遍：\(GoutouPanelView.fullAccessSteps)")
            refreshPanel()

        case .insertReply(let text):
            textDocumentProxy.insertText(text)
            hideMentorPanel()
        }
    }

    /// 记忆管理的写操作：一律走 Repository（personID 校验在那一层），
    /// 失败就一个字都不改，并且提示用的是人话。
    private func performMemoryAction(_ action: MemoryManagement.Action, successNote: String) {
        do {
            _ = try MemoryManagement.apply(action, personID: activeProfileID)
            memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
            memoryNote = successNote
        } catch MemoryRepositoryError.personMismatch {
            memoryNote = "这条记忆不属于当前人物，已拒绝"
        } catch MemoryRepositoryError.emptyContent {
            memoryNote = "内容不能为空"
        } catch {
            memoryNote = "这次没改成（记忆可能已经不在了）"
        }
        // 记忆变了：上一轮的筛选结果和缓存都不能再复用
        lastMemorySelection = nil
        refreshPanel()
    }
}

// MARK: - v3.1 微信输入法一体化顶栏、抽屉矩阵、26 键全拼与智能桥接

extension KeyboardViewController {

    private func updateReturnKeyTitle() {
        let title: String
        let emphasized: Bool
        if hasActiveComposingPinyin {
            title = "确定"
            emphasized = true
        } else {
            switch textDocumentProxy.returnKeyType {
            case .send: title = "发送"; emphasized = true
            case .search: title = "搜索"; emphasized = true
            case .go: title = "前往"; emphasized = true
            case .done: title = "完成"; emphasized = true
            case .next: title = "下一项"; emphasized = false
            case .join: title = "加入"; emphasized = true
            case .route: title = "路线"; emphasized = true
            default: title = (mode == .englishQWERTY) ? "return" : "换行"; emphasized = false
            }
        }
        nineKeyView?.setReturnTitle(title, emphasized: emphasized)
        fullKeyboardView?.setReturnTitle(title, emphasized: emphasized)
        numberPadView?.setReturnTitle(title)
    }

    private static let appliedProfileMirrorKey = "goutou.shared.profile.appliedAt"

    /// 主 App 改过的设置、画像、口癖、禁忌，键盘每次弹出都对一遍；不受桥接包 5 分钟有效期限制。
    private func adoptSharedSettingsIfChanged() {
        let latest = GoutouKeyboardPrefs.load()
        if latest != keyboardPrefs {
            applyKeyboardPrefs(latest, rebuildIfSkinChanged: true)
        }
        let defaults = UserDefaults.standard
        let applied = defaults.double(forKey: Self.appliedProfileMirrorKey)
        guard let mirror = GoutouProfileMirror.loadIfNewer(than: applied) else { return }
        selfProfile = mirror.selfProfile
        selfProfile.save()
        tasteMemory = mirror.mergedTaste(local: tasteMemory, lastApplied: applied)
        tasteMemory.save()
        toneDNA = mirror.mergedTone(local: toneDNA, lastApplied: applied)
        toneDNA.save()
        if let current = bridgePersonID, mirror.deletedPersonIDs.contains(current) {
            switchSmartContact(name: nil, id: nil, bindGoal: false)
        }
        defaults.set(mirror.updatedAt, forKey: Self.appliedProfileMirrorKey)
    }

    private func applyKeyboardPrefs(_ prefs: GoutouKeyboardPrefs, rebuildIfSkinChanged: Bool) {
        let skinChanged = GoutouTheme.activeSkin != prefs.skin
        keyboardPrefs = prefs
        prefs.save()
        invalidateComposingSnapshot()
        GoutouTheme.activeSkin = prefs.skin
        GoutouHaptics.isEnabled = prefs.hapticsEnabled
        WeTypeSoundPlayer.shared.activePackID = prefs.soundPackID
        GoutouPinyinTable.shared.fuzzyPinyinEnabled = prefs.fuzzyPinyinEnabled
        fullKeyboardView?.keyPopupEnabled = prefs.keyPopupEnabled
        weTypeTopBar?.setCompactHeight(prefs.compactHeightEnabled)
        if !isPanelVisible && activeOverlay != .deluxeHub {
            updateKeyboardHeight(for: weTypeIdleHeight)
        }
        if skinChanged && rebuildIfSkinChanged {
            rebuildKeyboard()
        } else {
            weTypeTopBar?.refreshTheme()
        }
    }

    /// v5.0.12：统一与输入修订、文档身份绑定的候选快照（顶栏、展开网格、点选与空格共享同一份结果与跨度元数据）。
    private func currentComposingSnapshot(limit: Int = 28) -> GoutouComposingSnapshot? {
        let isSecure = (textDocumentProxy.isSecureTextEntry == true)
        let docID = effectiveDocumentID
        let phraseSig = keyboardPrefs.customPhrases.map { "\($0.shortcut)=\($0.text):\($0.isBuiltInTemplate)" }.joined(separator: "|")
        let ctxSig = contextLexiconBooster.activeKeywords.joined(separator: ",")

        switch mode {
        case .chineseNineKey:
            guard !nineKeyEngine.digits.isEmpty else {
                invalidateComposingSnapshot()
                return nil
            }
            let rev = nineKeyEngine.inputRevision
            let cacheKey = "9|\(docID.uuidString)|\(rev)|\(limit)|\(isSecure)|\(isPrivateAgentInputActive)|\(phraseSig)|\(ctxSig)"
            if composingSnapshotCacheKey == cacheKey, let cached = activeComposingSnapshot {
                return cached
            }
            let state = nineKeyEngine.weTypeState(limit: limit)
            let cleanPy = state.pinyinDisplay.replacingOccurrences(of: "'", with: "")
            let booster = contextLexiconBooster
            let isPrivate = isPrivateAgentInputActive
            let snap = GoutouComposingSnapshotBuilder.compose(
                revision: rev,
                documentID: docID,
                modeTag: "nineKey",
                rawInput: nineKeyEngine.digits,
                pinyinDisplay: state.pinyinDisplay,
                shortcutMatchKey: state.pinyinDisplay,
                totalInputUnits: nineKeyEngine.digits.count,
                engineItems: state.candidateItems,
                syllableOptions: state.syllableOptions,
                customPhrases: keyboardPrefs.customPhrases,
                contextBooster: { cands in
                    booster.boostCandidates(
                        cands,
                        composingPinyin: cleanPy,
                        isSecure: isSecure,
                        isPrivate: isPrivate
                    )
                },
                limit: limit
            )
            composingSnapshotCacheKey = cacheKey
            activeComposingSnapshot = snap
            return snap

        case .chineseFullPinyin:
            guard !fullPinyinEngine.isEmpty else {
                invalidateComposingSnapshot()
                return nil
            }
            let rev = fullPinyinEngine.inputRevision
            let cacheKey = "26|\(docID.uuidString)|\(rev)|\(limit)|\(isSecure)|\(isPrivateAgentInputActive)|\(phraseSig)|\(ctxSig)"
            if composingSnapshotCacheKey == cacheKey, let cached = activeComposingSnapshot {
                return cached
            }
            let engineItems = limit > 28
                ? fullPinyinEngine.expandedCandidateItems(limit: limit)
                : fullPinyinEngine.candidateItems
            let cleanPy = fullPinyinEngine.letters.replacingOccurrences(of: "'", with: "")
            let booster = contextLexiconBooster
            let isPrivate = isPrivateAgentInputActive
            let snap = GoutouComposingSnapshotBuilder.compose(
                revision: rev,
                documentID: docID,
                modeTag: "fullPinyin",
                rawInput: fullPinyinEngine.letters,
                pinyinDisplay: fullPinyinEngine.composingDisplay,
                shortcutMatchKey: fullPinyinEngine.letters,
                totalInputUnits: fullPinyinEngine.pureLetterCount,
                engineItems: engineItems,
                syllableOptions: [],
                customPhrases: keyboardPrefs.customPhrases,
                contextBooster: { cands in
                    booster.boostCandidates(
                        cands,
                        composingPinyin: cleanPy,
                        isSecure: isSecure,
                        isPrivate: isPrivate
                    )
                },
                limit: limit
            )
            composingSnapshotCacheKey = cacheKey
            activeComposingSnapshot = snap
            return snap

        case .englishQWERTY:
            invalidateComposingSnapshot()
            return nil
        }
    }

    private func currentComposingInfo(limit: Int = 28) -> (pinyin: String, candidates: [String])? {
        guard let snap = currentComposingSnapshot(limit: limit) else { return nil }
        return (snap.pinyinDisplay, snap.candidates)
    }

    private func updateKeyboardHeight(for height: CGFloat) {
        guard !isPanelVisible else { return }
        let target = activeOverlay == .deluxeHub ? deluxeHubHeight : height
        if heightConstraint?.constant != target {
            heightConstraint?.constant = target
        }
    }

    private func refreshTopBarAndComposing() {
        updateReturnKeyTitle()
        if let comp = currentComposingInfo(limit: 28) {
            liveInboxPoller.stop()
            collapseSmartRepliesForTyping()
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeComposingHeight)
            syncInlineMarkedText(comp.pinyin)
            weTypeTopBar?.render(.composing(
                pinyin: comp.pinyin,
                candidates: comp.candidates,
                expanded: activeOverlay == .candidates
            ))
            if activeOverlay == .candidates, let fullComp = currentComposingInfo(limit: 120) {
                candidateGridView?.render(candidates: fullComp.candidates)
            }
            return
        }

        clearInlineMarkedText()
        if areSmartRepliesCollapsed && !isTypingOrEditingDraft { areSmartRepliesCollapsed = false }
        updateLiveInboxPolling()

        if activeOverlay == .candidates {
            setOverlay(.none)
        }

        if isPrivateAgentInputActive {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeIdleHeight)
            weTypeTopBar?.render(.privateAgentInput(query: privateAgentQuery, isGoalMode: isPrivateGoalInputMode))
            return
        }

        if isShowingLiveContactSwitcher {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeIdleHeight)
            weTypeTopBar?.render(.contactSwitcher(
                contacts: activeLiveContacts,
                activeContact: activeSmartPersonName ?? activeLiveContacts.first?.contactName
            ))
            return
        }

        // P2：纯本地 <5ms 后文同音回溯改字或一步撤销提示（不占 AI 打扰预算，优先级高于 P3/P4）
        if showingInlineDiffUndo, let diff = activeInlineDiffProposal {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeIdleHeight)
            weTypeTopBar?.render(.inlineDiff(
                reasonBadge: diff.reasonBadge,
                badSpan: diff.badSpan,
                replacementSpan: diff.replacementSpan,
                canUndo: true
            ))
            return
        }
        if showingGhostTabUndo, let ghost = activeGhostTabProposal {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeIdleHeight)
            weTypeTopBar?.render(.ghostTab(
                badge: ghost.badge,
                previewSuffix: ghost.appendText,
                canUndo: true
            ))
            return
        }
        if keyboardPrefs.localBackCorrectionEnabled {
            if showingBackCorrectionUndo, let undo = backCorrectionEngine.lastUndo {
                draftAdvisor.interrupted()
                let fromCh = String(undo.originalTail.suffix(1))
                updateKeyboardHeight(for: weTypeIdleHeight)
                weTypeTopBar?.render(.backCorrection(from: fromCh, to: "", canUndo: true))
                return
            }
            if let prop = backCorrectionEngine.pendingProposal {
                draftAdvisor.interrupted()
                updateKeyboardHeight(for: weTypeIdleHeight)
                weTypeTopBar?.render(.backCorrection(from: prop.originalChar, to: prop.replacementChar, canUndo: false))
                return
            }
        }

        if !isCurrentContactSuppressed && !pendingBurstQueue.isEmpty {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.smartReplies(
                personName: "再发下句(\(pendingBurstQueue.count))",
                items: pendingBurstQueue,
                isRewrite: false
            ))
        } else if !isCurrentContactSuppressed && !areSmartRepliesCollapsed && isStreamingCandidates && !activeSmartReplies.isEmpty {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.streamingReplies(
                personName: currentPersonName,
                items: activeSmartReplies,
                isStillStreaming: true,
                isRewrite: draftLengthBeforeRewrite > 0
            ))
        } else if !isCurrentContactSuppressed && !areSmartRepliesCollapsed && !activeSmartReplies.isEmpty {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.smartReplies(
                personName: currentPersonName,
                items: activeSmartReplies,
                isRewrite: draftLengthBeforeRewrite > 0,
                intimacyScore: currentScore,
                hasOtherUnread: hasUnreadSmartReply
            ))
        } else if !activeAssociations.isEmpty && keyboardPrefs.bigramPredictionEnabled {
            draftAdvisor.interrupted()
            updateKeyboardHeight(for: weTypeComposingHeight)
            weTypeTopBar?.render(.composing(
                pinyin: "联想",
                candidates: activeAssociations,
                expanded: false
            ))
        } else {
            updateKeyboardHeight(for: weTypeIdleHeight)
            let isSecureEntry = (textDocumentProxy.isSecureTextEntry == true)
            let name = activeSmartPersonName ?? (activeLovePlaybook != nil ? profiles.first(where: { $0.id == activeProfileID })?.name : nil)
            let pb = currentLivePlaybook(forName: name ?? currentPersonName)
            let rawFullBefore = isSecureEntry ? "" : (textDocumentProxy.documentContextBeforeInput ?? "")
            let rawDraft = rawFullBefore.trimmingCharacters(in: .whitespacesAndNewlines)

            // v5.0.9：输入 `/` 自动浮出可视化斜杠超级终端托盘（0 记忆成本，恒定 44pt 零跳动）
            if !isSecureEntry && (rawDraft.hasPrefix("/") || rawDraft.hasPrefix("／")) {
                let canExec = (GoutouSuperTerminalParser.parse(rawDraft) != nil)
                    || (GoutouFreeformDirective.parse(rawDraft) != nil)
                    || (GoutouSkillStudioStore.matchCustomSlash(rawDraft, in: customSkills) != nil)
                    || (GoutouSlashCommands.parse(rawDraft) != nil)
                weTypeTopBar?.render(.slashPalette(prefix: rawDraft, canExecute: canExec))
                return
            }

            if !isCurrentContactSuppressed && !isSecureEntry && keyboardPrefs.proactiveWhisperEnabled {
                // v5.0.9：保留已到达且仍匹配当前草稿尾部的在线语义 Tab 提案，防止 0.95s 停顿复检反手擦除！
                if let diff = activeInlineDiffProposal, !showingInlineDiffUndo,
                   !diff.expectedTailSnapshot.isEmpty, rawFullBefore.hasSuffix(diff.expectedTailSnapshot) {
                    weTypeTopBar?.render(.inlineDiff(
                        reasonBadge: diff.reasonBadge,
                        badSpan: diff.badSpan,
                        replacementSpan: diff.replacementSpan,
                        canUndo: false
                    ))
                    return
                }
                if let ghost = activeGhostTabProposal, !showingGhostTabUndo,
                   !ghost.expectedTailSnapshot.isEmpty, rawFullBefore.hasSuffix(ghost.expectedTailSnapshot) {
                    weTypeTopBar?.render(.ghostTab(
                        badge: ghost.badge,
                        previewSuffix: ghost.appendText,
                        canUndo: false
                    ))
                    return
                }

                let lastIncomingLen = recognizedChat.active?.messages.last(where: { $0.role == .other })?.text.count ?? 20
                let rawCue = GoutouLiveCopilotGuard.inspect(
                    draft: rawDraft,
                    intimacyScore: pb.intimacyScore,
                    lastOtherReplyLength: lastIncomingLen,
                    pendingCapsule: activePendingCapsule
                )
                let cue = draftAdvisor.review(
                    draft: rawDraft,
                    owner: boundGoalPersonID,
                    sessionID: turnContext.sessionID,
                    revision: turnContext.draftRev,
                    fallback: rawCue,
                    hasUnconfirmedSecondPart: !draftPartLedger.unconfirmedDraftedTexts.isEmpty,
                    memories: currentMemories,
                    persistentConstraints: activeMergedHardConstraints()
                )
                activeWhisperCue = cue
                // 4.5：耳语类提示不再抢顶栏；只有踩到硬雷区、且能一键改掉时才提示
                if case .riskAlert = cue, dismissedWhisperDraft != rawDraft,
                   let diff = GoutouInlineDiffEngine.propose(
                       draft: rawFullBefore,
                       constraints: activeMergedHardConstraints(),
                       hasSelfReflection: activeAgentInsight?.selfReflection != nil && !reflectionAcknowledged
                   ) {
                    let cueKey = "\(turnContext.sessionID.uuidString)-\(turnContext.draftRev)-\(rawDraft.count)"
                    if lastRecordedWhisperKey != cueKey {
                        lastRecordedWhisperKey = cueKey
                        GoutouAgentMetricsStore.shared.recordProactiveShown()
                    }
                    activeInlineDiffProposal = diff
                    showingInlineDiffUndo = false
                    weTypeTopBar?.render(.inlineDiff(
                        reasonBadge: diff.reasonBadge,
                        badSpan: diff.badSpan,
                        replacementSpan: diff.replacementSpan,
                        canUndo: false
                    ))
                    return
                }
                // v5.0.8 / v5.0.9：本地 <2ms 语义外科 Diff + 共享旧梗幽灵补全（走 RAM 缓存）+ 防抖在线 Cursor-Tab
                if dismissedWhisperDraft != rawDraft && dismissedGhostTabDraft != rawDraft {
                    let sharedCallbacks = cachedCallbacksForCurrentContact()
                    let localTab = GoutouSemanticTabEngine.proposeLocally(
                        draft: rawFullBefore,
                        constraints: activeMergedHardConstraints(),
                        callbacks: sharedCallbacks,
                        hasSelfReflection: activeAgentInsight?.selfReflection != nil && !reflectionAcknowledged
                    )
                    switch localTab {
                    case .diff(let diff):
                        activeInlineDiffProposal = diff
                        showingInlineDiffUndo = false
                        weTypeTopBar?.render(.inlineDiff(
                            reasonBadge: diff.reasonBadge,
                            badSpan: diff.badSpan,
                            replacementSpan: diff.replacementSpan,
                            canUndo: false
                        ))
                        return
                    case .ghost(let ghost):
                        activeGhostTabProposal = ghost
                        showingGhostTabUndo = false
                        weTypeTopBar?.render(.ghostTab(
                            badge: ghost.badge,
                            previewSuffix: ghost.appendText,
                            canUndo: false
                        ))
                        return
                    case .keep:
                        if let ghost = GoutouSemanticTabEngine.continueFromCandidates(draft: rawFullBefore, candidates: activeSmartReplies) {
                            activeGhostTabProposal = ghost
                            showingGhostTabUndo = false
                            weTypeTopBar?.render(.ghostTab(badge: ghost.badge, previewSuffix: ghost.appendText, canUndo: false))
                            return
                        }
                        scheduleOnlineSemanticTabIfEligible(
                            rawFullBefore: rawFullBefore,
                            callbacks: sharedCallbacks
                        )
                    }
                }
            } else {
                draftAdvisor.interrupted()
                activeWhisperCue = .silent
                semanticTabDebounceWorkItem?.cancel()
                semanticTabGeneration &+= 1
                lastScheduledSemanticDraft = ""
            }
            let isBrainOnline = isBrainReachable
            let directURL: URL? = (!isBrainOnline && !isCurrentContactSuppressed && keyboardPrefs.shortcutScanEnabled && hasFullAccess)
                ? KeyboardSwiftUILinkHost.shortcutURL(named: keyboardPrefs.shortcutScanName)
                : nil
            let effectiveScore = activeLiveIntimacyScore ?? (pb.intimacyScore > 0 ? pb.intimacyScore : nil)
            let effectiveStopLoss = max(activeLiveStopLossLevel, isCurrentContactSuppressed ? 3 : pb.stopLoss.level)
            let badgeDisplay: String? = {
                if isCurrentContactSuppressed { return "已停联" }
                if let sc = effectiveScore {
                    let stg = activeLiveStage.isEmpty ? pb.stage.shortName : activeLiveStage
                    return stg.isEmpty ? "\(sc)°" : "\(sc)° \(stg)"
                }
                if name == nil && pb.intimacyScore == 0 { return nil }
                return pb.topBarBadgeText
            }()
            let capsule: WeTypeTopBarView.LiveCapsule = {
                if brainReachability == .offline { return .offline }
                if brainReachability == .badPassword { return .badPassword }
                if isLiveReplyGenerating { return .generating }
                if isPCModelMissing { return .noModel }
                return .contact
            }()
            weTypeTopBar?.render(.toolbar(
                personName: isLiveContactLocked ? currentPersonName : nil,
                hasUnreadSmartReply: !isCurrentContactSuppressed && hasUnreadSmartReply,
                intimacyBadge: badgeDisplay,
                stopLossLevel: effectiveStopLoss,
                directShortcutURL: directURL,
                isBrainOnline: isBrainOnline,
                capsule: capsule,
                collapsedReplyCount: (areSmartRepliesCollapsed && !isCurrentContactSuppressed) ? activeSmartReplies.count : 0
            ))
        }
    }

    private func setOverlay(_ overlay: WeTypeOverlay) {
        activeOverlay = overlay
        isEmojiVisible = (overlay == .emoji)

        let showKeyboard = (overlay == .none)
        nineKeyView?.isHidden = !showKeyboard
        fullKeyboardView?.isHidden = !showKeyboard

        candidateGridView?.isHidden = (overlay != .candidates)
        symbolPanelView?.isHidden = (overlay != .symbols)
        numberPadView?.isHidden = (overlay != .numbers)
        clipboardPanelView?.isHidden = (overlay != .clipboard)
        emojiPickerView?.isHidden = (overlay != .emoji)
        quickMenuView?.isHidden = (overlay != .quickMenu)
        deluxeHubView?.isHidden = (overlay != .deluxeHub)
        weTypeTopBar?.isHidden = isPanelVisible || overlay == .deluxeHub

        if overlay == .deluxeHub {
            updateKeyboardHeight(for: deluxeHubHeight)
        } else if !isPanelVisible && currentComposingInfo() == nil {
            updateKeyboardHeight(for: activeSmartReplies.isEmpty ? weTypeIdleHeight : weTypeSmartHeight)
        }

        switch overlay {
        case .candidates:
            if let comp = currentComposingInfo(limit: 120) {
                candidateGridView?.render(candidates: comp.candidates)
            }
        case .clipboard:
            let rawClip = hasFullAccess ? UIPasteboard.general.string : nil
            let clip = rawClip.flatMap { !WeTypeClipboardHistory.isReserved($0, configuredKey: config?.apiKey) ? $0 : nil }
            clipboardPanelView?.reload(currentPasteboard: clip)
        case .quickMenu:
            let tag: Int
            switch mode {
            case .chineseNineKey: tag = 0
            case .chineseFullPinyin: tag = 1
            case .englishQWERTY: tag = 2
            }
            let activeName = activeSmartPersonName ?? activeLiveContacts.first?.contactName
            let pb = currentLivePlaybook(forName: activeName ?? currentPersonName)
            let effScore = activeLiveIntimacyScore ?? (pb.intimacyScore > 0 ? pb.intimacyScore : nil)
            let effStage = activeLiveStage.isEmpty ? pb.stage.shortName : activeLiveStage
            let effStop = max(activeLiveStopLossLevel, isCurrentContactSuppressed ? 3 : pb.stopLoss.level)
            let effAnalysis = activeSmartHeadline.isEmpty ? pb.strategyBrief : activeSmartHeadline
            let effProbe = activeLiveProbeQuestion.isEmpty ? (pb.missingIntel.first?.naturalProbe ?? "") : activeLiveProbeQuestion
            quickMenuView?.render(
                activeModeTag: tag,
                skinName: keyboardPrefs.skin.title,
                shortcutScanEnabled: keyboardPrefs.shortcutScanEnabled,
                contactName: activeName,
                isBrainOnline: isBrainReachable,
                intimacyScore: effScore,
                stage: effStage,
                stopLossLevel: effStop,
                analysis: effAnalysis,
                probeQuestion: effProbe,
                hardConstraints: activeMergedHardConstraints().map(\.label)
            )
        case .deluxeHub:
            refreshDeluxeHub()
        default:
            break
        }

        if let comp = currentComposingInfo() {
            weTypeTopBar?.render(.composing(
                pinyin: comp.pinyin,
                candidates: comp.candidates,
                expanded: overlay == .candidates
            ))
        }
    }

    private func openDeluxeHub(tab: GoutouDeluxeHubView.Tab) {
        flushComposing()
        flushFullPinyin()
        if let latestCfg = GoutouConfig.load() {
            config = latestCfg
        }
        activeRewriteDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !deluxeLoading { deluxeBanner = nil }
        if activeRewriteDraft.isEmpty {
            activeRewriteReplies = []
            activeSimulationReport = nil
        }
        deluxeHubView?.selectTab(tab)
        setOverlay(.deluxeHub)
        if hasFullAccess, config?.hasBrainServer == true {
            syncLiveInboxFromBrainServer(force: activeLiveContacts.isEmpty)
        }
    }

    private func refreshDeluxeHub() {
        guard let hub = deluxeHubView else { return }
        let currentName = currentPersonName
        let memTexts = currentMemories
        let currentDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !currentDraft.isEmpty {
            activeRewriteDraft = currentDraft
        }
        let guardReport: GoutouPreSendReport? = activeRewriteDraft.isEmpty
            ? nil
            : GoutouPreSendGuard.inspect(
                draft: activeRewriteDraft,
                memories: memTexts,
                intimacy: currentScore
            )
        let localReminders = activeReminders.isEmpty
            ? GoutouMemoryRadar.scanReminders(personName: currentName, memories: memTexts, lastUpdated: Date())
            : activeReminders
        let topics = GoutouMemoryRadar.personalizedTopics(personName: currentName, memories: memTexts)
        let incomingForXRay = recognizedChat.active?.messages.last(where: { $0.role == .other })?.text
            ?? (hasFullAccess ? clipboardText() : nil) ?? ""
        let xrayReport: GoutouXRayReport? = incomingForXRay.isEmpty ? nil : GoutouSubtextXRay.inspect(incomingForXRay)

        let suppressed = isCurrentContactSuppressed
        let dynamicDecision = buildDynamicGoalDecision()
        let snap = GoutouDeluxeSnapshot(
            personName: currentName,
            profiles: profiles,
            activeProfileID: scoreOwner ?? activeProfileID,
            defaultTone: keyboardPrefs.defaultTone,
            activeMicroPersona: keyboardPrefs.activeMicroPersona,
            activeTargetMBTI: keyboardPrefs.activeTargetMBTI,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled,
            toneDNAMaturity: toneDNA.maturityLevel.level,
            toneDNAEnabled: toneDNA.isEnabled,
            timingAdvice: activeTimingAdvice,
            analysisHeadline: activeSmartHeadline,
            subtext: activeSmartSubtext,
            matchedGuides: activeSmartGuides,
            replies: suppressed ? [] : activeSmartReplies,
            replyOptions: suppressed ? [] : activeReplyOptions,
            followUps: suppressed ? [] : activeSmartFollowUps,
            rewriteDraft: activeRewriteDraft,
            preSendReport: suppressed ? nil : guardReport,
            simulationReport: suppressed ? nil : activeSimulationReport,
            xrayReport: suppressed ? nil : xrayReport,
            investmentBadge: activeInvestmentBadge,
            activeIntentTitle: activeStrategicIntentTitle,
            enabledCustomSkills: customSkills.filter(\.isEnabled),
            lovePlaybook: currentLivePlaybook(forName: currentName),
            activeMissions: suppressed ? [] : activeAgentMissions.filter { !$0.isCompleted },
            rewriteReplies: suppressed ? [] : activeRewriteReplies,
            reminders: suppressed ? [] : localReminders,
            personalizedTopics: suppressed ? [] : topics,
            isLoading: deluxeLoading,
            statusBanner: deluxeBanner,
            shortcutScanEnabled: !suppressed && keyboardPrefs.shortcutScanEnabled && hasFullAccess,
            shortcutScanName: keyboardPrefs.shortcutScanName,
            visualCue: activeVisualCue,
            pitfallWarning: activePitfallWarning,
            worldContextNote: activeWorldContextNote,
            activeGoalMode: activeGoalMode,
            twoStepPreview: suppressed ? nil : activeTwoStepPreview,
            pendingCapsule: suppressed ? nil : activePendingCapsule,
            storyline: activeStoryline,
            lastTurnDiff: activeTurnDiff,
            tasteRules: tasteMemory.rules,
            agentChatMessages: activeAgentChatMessages,
            goalCard: currentGoalCard,
            hasUnconfirmedGoalChange: hasUnconfirmedGoalChange,
            pendingGoalIdentityName: pendingUntrustedPersonName,
            goalDecisionNote: dynamicDecision.note,
            suppressReplies: suppressed,
            ephemeralSignalScore: validEphemeralSignalScore,
            agentInsight: suppressed ? nil : activeAgentInsight,
            reflectionAcknowledged: reflectionAcknowledged,
            pendingTastePromotion: suppressed ? nil : pendingTastePromotion,
            activePersistentConstraints: suppressed ? [] : activeMergedHardConstraints(),
            liveHarnessTrace: activeLiveHarnessTrace,
            canUndoDossier: currentEffectivePersonID.map { workspaceForAgent.canRevertDossier(personID: $0) } ?? false,
            workspaceOpenLoops: suppressed ? [] : workspaceForAgent.loadOpenLoops(personID: currentEffectivePersonID),
            isAppGroupConnected: workspaceForAgent.isUsingAppGroupContainer || SharedConstants.isSharedContainerAvailable,
            liveSpecialistVerdicts: activeLiveSpecialists,
            activeGoalDAG: suppressed ? nil : currentEffectivePersonID.flatMap { GoutouGoalDAGStore.load(for: $0, workspace: workspaceForAgent) },
            prefetchMatch: suppressed ? nil : activePrefetchMatch,
            isBrainServerConnected: isBrainReachable,
            liveContacts: activeLiveContacts,
            liveCompanionDetail: activeLiveCompanionDetail
        )
        hub.render(snap)
    }

    /// v5.0.17：选词删改实发闭环上报（供 PC 私有大脑与真实绿色 `.me` 气泡核验，自动写入 `edit_pairs` 进化真实口癖）。
    private func flushSentFeedbackIfEligible(finalText: String, triggerSource: String) {
        // v5.0.21 (4.4)：只上报「采用过军师候选」的那一句；你自己打的字一个都不传。
        // 不管最后报不报，这次采用都到此为止，绝不和下一句配成一对
        guard let adopted = activeAdoptedDraft else { return }
        activeAdoptedDraft = nil
        if textDocumentProxy.isSecureTextEntry == true { return }
        let clean = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2, clean.count <= 400 else { return }
        if clean.allSatisfy({ $0.isNumber || $0 == " " || $0 == "-" }) { return }
        if clean.lowercased().contains("http") || clean.contains("@") { return }
        guard adopted.documentID == effectiveDocumentID,
              Date().timeIntervalSince(adopted.insertedAt) < 600 else { return }
        let contactName = adopted.contactName
        let candID = adopted.candidateID
        let origCand = adopted.originalCandidate
        onSentFeedbackReportedForTesting?(contactName, candID, origCand, clean, triggerSource)

        guard hasFullAccess, let cfg = config, cfg.hasBrainServer else { return }
        let targetContact = contactName
        let targetCandID = candID
        let targetOrig = origCand
        Task { [weak self] in
            _ = await GoutouSovereignBrainClient.reportSentFeedback(
                config: cfg,
                contactName: targetContact,
                candidateID: targetCandID,
                originalCandidate: targetOrig,
                finalSentText: clean,
                triggerSource: triggerSource
            )
            // 1.2 秒后复查 PC 微信，触发绿色 `.me` 气泡真发核验与焦点自动追随
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await MainActor.run {
                self?.syncLiveInboxFromBrainServer(force: true)
            }
        }
    }

    /// v5.0.2 (B2/B4) + v5.0.17 实发回流：回车/发送记录本地常用字频并向 PC 后端上报改写实发闭环。
    private func captureOutgoingSentenceIfEligible() {
        if textDocumentProxy.isSecureTextEntry == true { return }
        let raw = effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        // 回车是「换行」的输入框里，按回车不等于发出去；真发送由「输入框瞬间清空」识别
        if textDocumentProxy.returnKeyType == .send, !raw.isEmpty {
            lastObservedHostDraftBefore = ""
            flushSentFeedbackIfEligible(finalText: raw, triggerSource: "keyboard_return")
            discardSuggestionsForAnsweredTurn()
        }
        guard toneDNA.autoLearnFromKeyboard else { return }
        guard raw.count >= 4, raw.count <= 60 else { return }
        if raw.allSatisfy({ $0.isNumber || $0 == " " || $0 == "-" }) { return }
        if raw.lowercased().contains("http") || raw.contains("@") { return }
        GoutouUserFrequencyStore.shared.recordSentText(raw)
        backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
        showingBackCorrectionUndo = false
        invalidateInlineTabAndRewriteState()
    }

    /// v5.0.2 (B2) + v5.0.17 常驻游戏模式：插句即记录 `activeAdoptedDraft`，支持用户继续自由删增后实发回流！
    private func insertSmartBurstReply(_ rawReply: String) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，已停止插入候选。")
            refreshDeluxeHub()
            refreshTopBarAndComposing()
            return
        }
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        let bubbles = GoutouToneDNA.splitIntoBubbles(rawReply, enabled: keyboardPrefs.multiBubbleEnabled)
        guard let first = bubbles.first else { return }
        let matchedIdx = activeSmartReplies.firstIndex(of: rawReply)
        let matchedCandID = matchedIdx.flatMap { $0 < activeLiveCandidateIDs.count ? activeLiveCandidateIDs[$0] : nil } ?? ""
        activeAdoptedDraft = ActiveAdoptedDraft(
            contactName: activeSmartPersonName ?? activeLiveContacts.first?.contactName ?? "",
            candidateID: matchedCandID,
            originalCandidate: first,
            latestDraftText: first,
            documentID: effectiveDocumentID,
            insertedAt: Date()
        )
        lastObservedHostDraftBefore = first
        lastObservedHostDraftDocID = effectiveDocumentID
        draftPartLedger.stageSuggestions(bubbles)
        _ = draftPartLedger.markInserted(first)
        insertHostText(first)
        consumedLiveRepliesFingerprint = activeLiveRepliesFingerprint
        if bubbles.count <= 1 {
            activeSmartReplies = []
        }
        // 若当前处于临时调教回合，按 `(personID, steerKey, turnID)` 记录一次采用（同一回合多次仍只计 1 次，G03-01）
        if let steerKey = scopedFeedback.activeEphemeralSteer,
           let steer = GoutouVibeSteer(rawValue: steerKey) {
            let eligible = scopedFeedback.recordAdoptedSteer(
                steerKey: steer.rawValue,
                ruleText: steer.permanentTasteRule,
                personID: bridgePersonID,
                turnID: turnContext.turnID.uuidString,
                hasAccess: hasFullAccess,
                succeeded: true
            )
            scopedFeedback.save()
            if eligible {
                pendingTastePromotion = GTPendingTastePromotion(
                    steerKey: steer.rawValue,
                    chipTitle: steer.chipTitle,
                    ruleText: steer.permanentTasteRule
                )
                deluxeBanner = "常改\(steer.chipTitle)，可在工作台一键设为长期习惯"
            }
        }
        if bubbles.count >= 2 {
            pendingBurstQueue = Array(bubbles.dropFirst())
        } else {
            pendingBurstQueue = []
        }
        activeSmartReplies = []
        setOverlay(.none)
        refreshTopBarAndComposing()
    }

    private func handleDeluxeHubAction(_ action: GoutouDeluxeAction) {
        switch action {
        case .close:
            setOverlay(.none)

        case .shortcutTapped:
            collapseAfterShortcut()

        case .triggerScanOrAnalyze:
            activeStrategicIntentTitle = nil
            activeStrategicIntentInstruction = nil
            deluxeBanner = nil
            if let retry = lastFailedGenerationAction, lastFailureReason != nil {
                executeRetryAction(retry)
            } else {
                runQuickNextSentence()
            }

        case .triggerPlaybookAI:
            deluxeBanner = "正在分析聊天…"
            runKeyboardLovePlaybookWithAI()

        case .triggerIntent(let title, let instruction):
            activeStrategicIntentTitle = title
            activeStrategicIntentInstruction = instruction
            deluxeBanner = nil
            runQuickNextSentence()

        case .triggerOfflineFallback:
            guard !isCurrentContactSuppressed else {
                clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，已停止离线兜底。")
                deluxeBanner = "对方已明确拒绝联系，已停止离线兜底。"
                refreshDeluxeHub()
                refreshTopBarAndComposing()
                return
            }
            applyGroundedOfflineDecision(sourceText: latestAvailableContext().text)

        case .openClassicMentor:
            showMentorPanel()

        case .insertText(let text, let replaceDraft):
            guard !isCurrentContactSuppressed else {
                clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已停止插入候选。")
                refreshDeluxeHub()
                refreshTopBarAndComposing()
                return
            }
            activeStreamHandle?.cancel()
            activeStreamHandle = nil
            isStreamingCandidates = false
            if replaceDraft && !activeRewriteDraft.isEmpty {
                let count = min(activeRewriteDraft.count, 120)
                for _ in 0..<count {
                    textDocumentProxy.deleteBackward()
                }
                activeRewriteDraft = ""
            }
            _ = draftPartLedger.markInserted(text)
            insertHostText(text)
            setOverlay(.none)

        case .insertSmartReply(let rawReply):
            insertSmartBurstReply(rawReply)

        case .rewriteWithPersona(let persona):
            var next = keyboardPrefs
            next.activeMicroPersona = persona
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                activeRewriteDraft = draft
            } else if activeRewriteDraft.isEmpty, hasFullAccess, let clip = clipboardText() {
                activeRewriteDraft = String(clip.prefix(120))
            }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "已切换微人设「\(persona)」；打一句草稿即可一键体检并润色"
                refreshDeluxeHub()
                return
            }
            runInlineDraftRewrite(overrideDraft: activeRewriteDraft, overrideTone: persona)

        case .runAdversarialSimulation:
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                activeRewriteDraft = draft
            }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "请先在微信输入框打一句准备发的草稿，再点对抗模拟"
                refreshDeluxeHub()
                return
            }
            runKeyboardAdversarialSimulation(draft: activeRewriteDraft)

        case .toggleMultiBubble:
            var next = keyboardPrefs
            next.multiBubbleEnabled.toggle()
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = nil
            refreshDeluxeHub()

        case .toggleToneDNA:
            toneDNA.isEnabled.toggle()
            toneDNA.save()
            deluxeBanner = nil
            refreshDeluxeHub()

        case .selectProfile(let id):
            if id == activeProfileID && activeSmartPersonName != nil {
                switchSmartContact(name: nil, id: nil)
            }
            selectProfile(id: id)
            isLiveContactLocked = true
            isLiveContactAutoBound = false
            refreshTopBarAndComposing()
            refreshDeluxeHub()

        case .saveClipboardToMemory:
            guard hasFullAccess, let text = clipboardText() else {
                deluxeBanner = "剪贴板为空或未开启「允许完全访问」"
                refreshDeluxeHub()
                return
            }
            let personKey = currentStoragePersonKey()
            appendLocalPersonMemory(text, for: personKey)
            if activeSmartPersonName == nil {
                _ = try? GoutouMemoryRepository.addMemory(content: text, personID: activeProfileID, sourceType: .manual)
                memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
            }
            var extracted: [GTPlanConstraintSummary] = []
            if let dyn = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: text) {
                extracted = [dyn]
                _ = keyboardConstraintLedger.upsert(extracted, for: personKey)
            }
            refreshContextLexiconBooster()
            _ = GoutouAppGroupDeltaBridge.appendDelta(GoutouKeyboardSyncDelta(
                personID: currentEffectivePersonID,
                personName: currentPersonName,
                addedMemories: [text],
                addedConstraints: extracted
            ))
            deluxeBanner = "已记住「\(String(text.prefix(18)))…」（当前共 \(currentMemories.count) 条记忆）"
            refreshDeluxeHub()

        case .setDefaultTone(let tone):
            var next = keyboardPrefs
            next.defaultTone = tone
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = "默认语气已设为「\(tone)」"
            refreshDeluxeHub()

        case .setTargetMBTI(let mbti):
            var next = keyboardPrefs
            next.activeTargetMBTI = mbti
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = nil
            refreshDeluxeHub()

        case .steerVibe(let steer):
            runVibeSteer(steer)

        case .selectGoalMode(let goalMode):
            activeGoalMode = goalMode
            activeStrategicIntentTitle = goalMode == .auto ? nil : goalMode.title
            activeStrategicIntentInstruction = goalMode == .auto ? nil : goalMode.instruction
            activeTwoStepPreview = nil
            runQuickNextSentence(skipDraftDirectives: true)

        case .previewTwoSteps(let candidate):
            runTwoStepPreview(candidate: candidate)

        case .pinPendingCapsule(let text, let minutes):
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "当前对象处于停联状态，已暂停保存待发胶囊。"
                refreshDeluxeHub()
                return
            }
            let cap = GoutouPendingDraftCapsule(
                personName: currentPersonName,
                text: text,
                reason: "防秒回掉价 · 到点在顶栏一键发出",
                readyAt: Date().addingTimeInterval(TimeInterval(max(1, minutes) * 60))
            )
            activePendingCapsule = cap
            cap.save()
            dismissedWhisperDraft = nil
            deluxeBanner = "📌 已存为待发胶囊（\(minutes) 分钟后顶栏提醒一键发出）"
            refreshDeluxeHub()
            refreshTopBarAndComposing()

        case .clearPendingCapsule:
            activePendingCapsule = nil
            GoutouPendingDraftCapsule.clear()
            deluxeBanner = nil
            refreshDeluxeHub()
            refreshTopBarAndComposing()

        case .ghostContinueDraft:
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "对方已明确拒绝联系，已暂停续写。"
                refreshDeluxeHub()
                return
            }
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty { activeRewriteDraft = draft }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "先在微信输入框打前半句，再点「顺着续写」"
                refreshDeluxeHub()
                return
            }
            runGhostContinue(partialDraft: activeRewriteDraft)

        case .transformIntentDraft:
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "对方已明确拒绝联系，已暂停转化出句。"
                refreshDeluxeHub()
                return
            }
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty { activeRewriteDraft = draft }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "先在微信输入框写下你的大白话想法，再点「想法变原话」"
                refreshDeluxeHub()
                return
            }
            runIntentTransform(rawIntent: activeRewriteDraft)

        case .openPrivateAgentInput:
            isPrivateAgentInputActive = true
            isPrivateGoalInputMode = false
            privateAgentQuery = ""
            setOverlay(.none)
            refreshTopBarAndComposing()

        case .openPrivateGoalInput:
            isPrivateAgentInputActive = true
            isPrivateGoalInputMode = true
            privateAgentQuery = ""
            setOverlay(.none)
            refreshTopBarAndComposing()

        case .performGoalAction(let goalAction):
            handleGoalAction(goalAction)

        case .confirmPendingGoalIdentity:
            confirmPendingGoalIdentity()

        case .dismissPendingGoalIdentity:
            dismissPendingGoalIdentity()

        case .askKeyboardAgent(let question):
            runKeyboardAgentChat(query: question)

        case .clearKeyboardAgentChat:
            activeAgentChatMessages = []
            agentChatStore.clear(for: currentStoragePersonKey())
            deluxeBanner = nil
            refreshDeluxeHub()

        case .removeTasteRule(let rule):
            tasteMemory.removeRule(rule)
            tasteMemory.save()
            refreshDeluxeHub()

        case .acknowledgeSelfReflection:
            reflectionAcknowledged = true
            deluxeBanner = "🪞 已采纳自省纠偏：本轮收回降温策略，切回自然带温度的真实口吻"
            refreshDeluxeHub()

        case .useSharedMemoryHook(let hook):
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "当前对象处于停联状态，已暂停外发建议。"
                refreshDeluxeHub()
                return
            }
            deluxeHubView?.selectTab(.askAgent)
            runKeyboardAgentChat(query: "顺嘴自然带出我们共同的「\(hook)」梗，给 2 句不刻意的开场原话")

        case .promoteReActGoal(let goal):
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "当前对象处于停联状态，暂不新建跟进目标。"
                refreshDeluxeHub()
                return
            }
            proposePrivateGoal(goal)

        case .confirmTastePromotion:
            if let promo = pendingTastePromotion {
                tasteMemory.addRule(promo.ruleText)
                tasteMemory.save()
                _ = GoutouAppGroupDeltaBridge.appendDelta(GoutouKeyboardSyncDelta(
                    personID: currentEffectivePersonID,
                    personName: currentPersonName,
                    confirmedTasteRules: [promo.ruleText]
                ))
                pendingTastePromotion = nil
                deluxeBanner = "✨ 已记为长期品味习惯：「\(promo.chipTitle)」"
                refreshDeluxeHub()
            }

        case .dismissTastePromotion:
            pendingTastePromotion = nil
            deluxeBanner = nil
            refreshDeluxeHub()

        case .undoLastDossierPatch:
            if let pid = currentEffectivePersonID,
               let reverted = workspaceForAgent.revertLastDossierChange(personID: pid) {
                refreshContextLexiconBooster()
                deluxeBanner = "↩️ 已撤回对「\(reverted.name)」的最近一次档案改动"
            } else {
                deluxeBanner = "暂无可撤回的档案快照"
            }
            refreshDeluxeHub()

        case .completeOpenLoop(let id):
            workspaceForAgent.markOpenLoopCompleted(id: id)
            deluxeBanner = "✅ 已完成该跨天闭环"
            refreshDeluxeHub()

        case .useOpenLoopLine(let id, let text):
            guard !isCurrentContactSuppressed else {
                deluxeBanner = "当前对象处于停联状态，已暂停外发。"
                refreshDeluxeHub()
                return
            }
            workspaceForAgent.markOpenLoopCompleted(id: id)
            insertSmartBurstReply(text)

        case .runTwinStressTestOnDraft:
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                activeRewriteDraft = draft
            }
            let targetDraft = !activeRewriteDraft.isEmpty ? activeRewriteDraft : (activeSmartReplies.first ?? "")
            guard !targetDraft.isEmpty else {
                deluxeBanner = "先在微信输入框打一句草稿，再点「🎭 孪生压测草稿」"
                refreshDeluxeHub()
                return
            }
            runKeyboardAgentChat(query: "派发数字孪生子智能体压测我准备发的这句：「\(targetDraft)」，预演 TA 的真实回复、内心 OS 和胜率，如果有风险请帮我克隆口癖重写 2 条更稳的。")

        case .runParallelExpertDebate:
            runParallelExpertDebate()

        case .compactActiveDossier:
            guard let pid = currentEffectivePersonID else {
                deluxeBanner = "当前未绑定具体联系人档案"
                refreshDeluxeHub()
                return
            }
            let report = GoutouMemoryCompactor.compactDossier(personID: pid, workspace: workspaceForAgent)
            if report.compacted {
                refreshContextLexiconBooster()
                deluxeBanner = "🌙 睡眠压缩完成：\(report.beforeFactCount)→\(report.afterFactCount) 条（消解 \(report.resolvedContradictions.count) 处矛盾，支持一键撤回）"
            } else {
                deluxeBanner = "🌙 当前档案已很精炼，暂无矛盾或冗余"
            }
            refreshDeluxeHub()

        case .forgeWinningSkill:
            guard let pid = currentEffectivePersonID else { return }
            if let forged = GoutouSkillForger.forgeFromWinningStats(personID: pid, personName: currentPersonName, workspace: workspaceForAgent) {
                deluxeBanner = "⚒️ 已自动锻造专属技能「\(forged.name)」并存入 SKILLS/"
            } else {
                deluxeBanner = "再积累 2 轮实证高胜率战果即可自动锻造专属技能"
            }
            refreshDeluxeHub()

        case .runDynamicSwarm:
            runDynamicSwarmCommand(rawQuery: nil)

        case .runDeepDream:
            runDeepDreamReview()

        case .runSpokenIntentTransform:
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            runSpokenIntentConvert(rawText: draft.isEmpty ? activeRewriteDraft : draft)

        case .switchLiveContact(let contactName):
            switchLiveContactFromBrainServer(contactName)

        case .refreshLiveInbox:
            syncLiveInboxFromBrainServer(force: true, userRequested: true)
        }
    }

    // MARK: - v5.0.10/v5.0.14 PC 微信无感伴侣实时收件箱（自动追焦切换联系人 + 零截屏出句）

    private func syncLiveInboxFromBrainServer(force: Bool, userRequested: Bool = false) {
        if let latestCfg = GoutouConfig.load() {
            config = latestCfg
        }
        guard hasFullAccess,
              let cfg = config,
              cfg.hasBrainServer else { return }
        if !userRequested && !keyboardPrefs.smartBarAutoDetect { return }
        if textDocumentProxy.isSecureTextEntry == true { return }
        if !force && !userRequested && isTypingOrEditingDraft { return }
        let nowMono = CACurrentMediaTime()
        if !force && !userRequested && (nowMono - lastLiveInboxPollAt) < 1.5 { return }
        lastLiveInboxPollAt = nowMono
        let sinceRev = (force || userRequested || activeLiveContacts.isEmpty) ? 0 : lastLiveInboxRevision
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID

        if userRequested {
            deluxeBanner = "📡 正在同步 PC 微信实聊列表…"
            refreshDeluxeHub()
        }

        Task { [weak self] in
            let res = await GoutouSovereignBrainClient.fetchLiveInboxDetailed(
                config: cfg,
                sinceRevision: sinceRev,
                timeoutSeconds: 6.5
            )
            await MainActor.run {
                guard let self else { return }
                self.noteBrainResponse(snapshot: res.snapshot, statusCode: res.statusCode)
                guard let snap = res.snapshot else {
                    if userRequested {
                        if res.statusCode == 401 || res.statusCode == 403 {
                            self.deluxeBanner = "🔑 私有大脑连接密码未同步（HTTP \(res.statusCode)），请打开主 App「模型接口」点一下「测试连通」自动同步"
                        } else if res.statusCode > 0 {
                            self.deluxeBanner = "⚠️ 私有大脑返回 HTTP \(res.statusCode)，请检查电脑端服务状态"
                        } else {
                            self.deluxeBanner = "⚠️ 暂未连上电脑私有大脑（超时/断网），请确认樱花穿透与 PC 服务在线后重试"
                        }
                        self.refreshDeluxeHub()
                    }
                    return
                }
                // 全局 PC 活跃联系人目录（📡 实聊）不受冷启动 documentID/sessionID 切换影响，确保随时可见且绝不打断输入！
                if snap.revision >= self.lastLiveInboxRevision {
                    if !snap.companionDetail.isEmpty {
                        self.activeLiveCompanionDetail = snap.companionDetail
                    }
                    if !snap.unchanged && !snap.activeContacts.isEmpty {
                        self.activeLiveContacts = snap.activeContacts
                    }
                }
                if userRequested {
                    let count = self.activeLiveContacts.count
                    self.deluxeBanner = count > 0
                        ? "📡 已同步 \(count) 个 PC 微信会话，点上方联系人即可一键切换"
                        : "📡 私有大脑已连通，但 PC 微信暂未读取到会话（请确认电脑已登录微信）"
                    if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                }
                guard self.typingSessionGuard.sessionID == capturedSessionID else {
                    if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                    return
                }
                self.applyLiveInboxSnapshot(snap, userInitiatedSwitch: false, capturedDocumentID: capturedDocID)
                if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
            }
        }
    }

    private func switchLiveContactFromBrainServer(_ contactName: String, waitForReplies: Bool = true) {
        if let latestCfg = GoutouConfig.load() {
            config = latestCfg
        }
        guard hasFullAccess, let cfg = config, cfg.hasBrainServer else { return }
        let capturedDocID = typingSessionGuard.documentID
        deluxeBanner = "📡 正在切换到「\(contactName)」…"
        if activeOverlay == .deluxeHub {
            refreshDeluxeHub()
        } else {
            weTypeTopBar?.render(.loading("正在切换到 \(String(contactName.prefix(6)))…"))
        }
        Task { [weak self] in
            guard let snap = await GoutouSovereignBrainClient.setLiveFocus(
                config: cfg,
                contactName: contactName,
                waitForReplies: waitForReplies,
                timeoutSeconds: 28.0
            ) else {
                await MainActor.run {
                    self?.isLiveReplyGenerating = false
                    self?.deluxeBanner = "⚠️ 切换「\(contactName)」超时，请确认电脑端私有大脑在线后重试"
                    self?.refreshDeluxeHub()
                    self?.refreshTopBarAndComposing()
                }
                return
            }
            await MainActor.run {
                self?.applyLiveInboxSnapshot(snap, userInitiatedSwitch: true, capturedDocumentID: capturedDocID)
            }
        }
    }

    @MainActor
    private func applyLiveInboxSnapshot(
        _ snap: GoutouLiveInboxSnapshot,
        userInitiatedSwitch: Bool = false,
        capturedDocumentID: UUID? = nil,
        isFullResync: Bool = false,
        now: Date = Date()
    ) {
        let sourceDocumentID = capturedDocumentID ?? typingSessionGuard.documentID
        guard sourceDocumentID == effectiveDocumentID else { return }
        if isFullResync { lastLiveInboxRevision = min(lastLiveInboxRevision, snap.revision) }
        let isCurrentInbox = snap.revision >= lastLiveInboxRevision
        if isCurrentInbox, !snap.companionDetail.isEmpty { activeLiveCompanionDetail = snap.companionDetail }
        guard !snap.unchanged else { return }
        if isCurrentInbox, !snap.activeContacts.isEmpty {
            activeLiveContacts = snap.activeContacts
        }
        lastLiveInboxRevision = max(lastLiveInboxRevision, snap.revision)

        guard let thread = snap.activeThread else {
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            return
        }

        let targetName = GoutouContactNameSanitizer.clean(snap.activeContact ?? thread.contactName)
        let resolvedName = targetName.isEmpty ? thread.contactName : targetName
        let matchedID = UUID(uuidString: thread.personID)
        let isSameByID = matchedID != nil && matchedID == currentExplicitContactID
        let isSameExplicitContact = isSameLiveContact(name: resolvedName, personID: matchedID)

        // 先检查停联红线：同一明确联系人若收到对方明确拒绝继续联系，即便正在打字也要保留停联保护（绝不碰手动输入）
        let isExplicitStop: Bool = {
            guard let lastOther = thread.messages.last(where: { $0.role == .other })?.text else { return false }
            let priorMe = thread.messages.last(where: { $0.role == .me })?.text
            let sem = GoutouSemanticEvaluator.evaluate(priorMessage: priorMe, incomingMessage: lastOther)
            return sem.act == .stop
        }()
        // 只有名字对得上、手机这边却绑着确定档案：停联是重操作，不凭同名触发，也不动现有候选
        if isExplicitStop && isSameExplicitContact && !isSameByID && currentExplicitContactID != nil && !userInitiatedSwitch {
            return
        }

        let hasSomethingToShow = !thread.replies.isEmpty || thread.replyState == "generating"
        let canAutoBind = !isLiveContactLocked && !isExplicitStop && hasSomethingToShow && isChatLikeInputField
        let decision = typingSessionGuard.evaluateLiveInbox(
            snap,
            capturedDocumentID: sourceDocumentID,
            userInitiatedSwitch: userInitiatedSwitch,
            isBusy: isTypingOrEditingDraft || (!userInitiatedSwitch && weTypeTopBar?.isUserTouchingReplies == true),
            isSameExplicitContact: isSameExplicitContact,
            isExplicitStop: isExplicitStop,
            canAutoBind: canAutoBind,
            isFullResync: isFullResync,
            now: now
        )

        switch decision {
        case .dropUnchanged, .dropStaleRevision, .dropWrongDocument:
            return

        case .deferUntilIdle:
            if !isTypingOrEditingDraft { releaseDeferredAfterTouchEnds() }
            return

        case .retainOtherContactPassive:
            // 严禁把 PC 侧其他联系人的最新来信擅自切换为 iOS 当前输入对象！仅留存在活体联系人列表并按空闲轻提示。
            if activeOverlay == .deluxeHub {
                refreshDeluxeHub()
            } else if !isTypingOrEditingDraft && !isPanelVisible {
                hasUnreadSmartReply = true
                refreshTopBarAndComposing()
            }
            return

        case .applyStopProtectionOnly:
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确表达拒绝继续联系，已自动暂停出句。")
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            if !isActivelyComposingOrSelecting {
                refreshTopBarAndComposing()
            }
            return

        case .applyNow:
            break
        }

        let isDifferentContact = activeSmartPersonName?.lowercased() != resolvedName.lowercased()
            || matchedID != bridgePersonID
        if (userInitiatedSwitch && isDifferentContact) || !isSameExplicitContact {
            switchSmartContact(name: resolvedName, id: matchedID, bindGoal: matchedID != nil)
            isLiveContactAutoBound = !userInitiatedSwitch
        } else if isSameExplicitContact && activeSmartPersonName == nil {
            activeSmartPersonName = resolvedName
            if let matchedID { bridgePersonID = matchedID }
        }
        // 显示了谁的候选，这个输入框就认定在和谁聊；手里这份就是此人最新状态，无需再要全量
        isLiveContactLocked = true
        liveInboxNeedsFullSync = false

        if let pid = matchedID, !thread.messages.isEmpty {
            _ = workspaceForAgent.appendSessionMessages(thread.messages, for: pid, source: "pc_live_uia")
        }

        if isExplicitStop {
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确表达拒绝继续联系，已自动暂停出句。")
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            if !isActivelyComposingOrSelecting {
                refreshTopBarAndComposing()
            }
            return
        }
        isContactBlockedByStopBoundary = false

        if !thread.messages.isEmpty {
            let chatSnap = SharedChatSnapshot(messages: thread.messages, updatedAt: now)
            _ = recognizedChat.adoptActive(chatSnap)
            noteConversationForTyping(names: [resolvedName] + activeLiveContacts.map(\.contactName))
            knownSharedChatFingerprint = SharedChatFingerprint.make(messages: thread.messages)
            activeTimingAdvice = GoutouPreSendGuard.timingAdvice(
                forIncoming: thread.messages.last?.text ?? ""
            )
        }

        let isConsumed = !userInitiatedSwitch && !thread.repliesFingerprint.isEmpty
            && thread.repliesFingerprint == consumedLiveRepliesFingerprint
        let cleanedReplies = isConsumed ? [] : sanitizeSmartReplies(thread.replies)
        activeLiveRepliesFingerprint = thread.repliesFingerprint
        isLiveReplyGenerating = (thread.replyState == "generating")
        let hasNewerFromOthers = snap.activeContacts.contains {
            $0.unreadCount > 0 && $0.latestRole == "other" && !isSameLiveContact(name: $0.contactName, personID: UUID(uuidString: $0.personID))
        }
        activeLiveCandidateIDs = thread.candidateIDs
        activeLiveIntimacyScore = thread.intimacyScore
        activeLiveStage = thread.stage
        activeLiveStopLossLevel = thread.stopLossLevel
        activeLiveProbeQuestion = thread.probeQuestion
        if !cleanedReplies.isEmpty {
            // 只是在后面补齐第 2、3 条时，第一条没动，不用防误点
            if !userInitiatedSwitch && (activeSmartReplies.isEmpty || !cleanedReplies.starts(with: activeSmartReplies)) {
                lastAutoCandidateSwapAt = currentMediaTime()
            }
            activeSmartReplies = cleanedReplies
            activeReplyOptions = thread.replyOptions.isEmpty
                ? GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: cleanedReplies)
                : thread.replyOptions
            activeSmartHeadline = thread.analysis.isEmpty ? "📡 PC 微信实时已同步「\(resolvedName)」" : thread.analysis
            hasUnreadSmartReply = hasNewerFromOthers
            deluxeBanner = userInitiatedSwitch ? "📡 已秒切至「\(resolvedName)」" : nil
            if !isActivelyComposingOrSelecting {
                refreshTopBarAndComposing()
            }
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            return
        }

        hasUnreadSmartReply = hasNewerFromOthers
        // 对方又发了新的、或你已经在电脑上回了：屏上那批答的是旧消息，撤下
        let isAnswered = thread.replyState == "not_needed" && thread.messages.last?.role == .me
        if thread.replyState == "generating" || thread.replyState == "error" || isAnswered {
            if pendingBurstQueue.isEmpty {
                activeSmartReplies = []
                activeReplyOptions = []
            }
        }

        // 若 PC 侧未配 LLM Key（仅在手机端配置了 API Key），仅在完全空闲且未编辑草稿时才自动流式出句
        let isIdleForAutoStream = !isTypingOrEditingDraft && !isPanelVisible
        if let lastMsg = thread.messages.last,
           lastMsg.role == .other,
           config?.isReady == true,
           isIdleForAutoStream {
            let liveFP = "\(resolvedName)::\(SharedChatFingerprint.make(messages: thread.messages))"
            if liveFP != lastAutoStreamedLiveFingerprint {
                lastAutoStreamedLiveFingerprint = liveFP
                activeSmartHeadline = "📡 已无感同步「\(resolvedName)」最新来信，正在生成回复…"
                refreshTopBarAndComposing()
                if activeOverlay == .deluxeHub { refreshDeluxeHub() }
                runQuickNextSentence(skipDraftDirectives: true)
                return
            }
        }

        deluxeBanner = userInitiatedSwitch ? "📡 已切至「\(resolvedName)」" : nil
        if !isActivelyComposingOrSelecting {
            refreshTopBarAndComposing()
        }
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
    }

    /// 打字参考聊天内容：对方刚说过的店名、地点、人名在候选里小幅加分。只放内存。
    private func noteConversationForTyping(names: [String]) {
        let heard = (recognizedChat.active?.messages ?? []).filter { $0.role == .other }.suffix(6).map(\.text)
        GoutouUserFrequencyStore.shared.setConversationContext(heard.joined(separator: "\n"))
        let table = GoutouPinyinTable.shared
        guard table.isLoaded else { return }
        GoutouUserFrequencyStore.shared.setContactNames(names.map(GoutouContactNameSanitizer.clean)) { table.readings(of: $0) }
    }

    // MARK: - v5.0.21 第 3 步：键盘零点击（长轮询 / 认人 / 让位 / 在线状态）

    private var isBrainReachable: Bool {
        (config?.hasBrainServer == true || liveInboxFetchForTesting != nil) && brainReachability != .offline
    }

    /// 电脑已知离线、而手机自己配了模型：直接走手机，不再干等 28 秒
    private func shouldAskBrainServer(_ cfg: GoutouConfig) -> Bool {
        cfg.hasBrainServer && (brainReachability != .offline || !cfg.isReady)
    }

    /// 搜索框、网址栏、表单里不自动冒出聊天候选
    private var isChatLikeInputField: Bool {
        switch textDocumentProxy.returnKeyType ?? .default {
        case .search, .google, .yahoo, .go, .next, .route, .join, .done, .continue, .emergencyCall:
            return false
        default:
            return true
        }
    }

    /// 同一个人：档案 ID 一致；或至少一边没有 ID 时名字一致。两边都有 ID 却不同，一定是两个人。
    private func isSameLiveContact(name: String, personID: UUID?) -> Bool {
        let boundID = currentExplicitContactID
        if let personID, let boundID { return personID == boundID }
        let boundName = GoutouContactNameSanitizer.clean(activeSmartPersonName ?? (boundID == nil ? "" : currentPersonName)).lowercased()
        let incoming = GoutouContactNameSanitizer.clean(name).lowercased()
        return !boundName.isEmpty && boundName == incoming
    }

    private var shouldPollLiveInbox: Bool {
        guard isKeyboardOnScreen, keyboardPrefs.smartBarAutoDetect, !isPanelVisible else { return false }
        if liveInboxFetchForTesting == nil {
            guard hasFullAccess, config?.hasBrainServer == true else { return false }
        }
        return textDocumentProxy.isSecureTextEntry != true && !isTypingOrEditingDraft
    }

    /// 空闲就挂着，打字 / 收起 / 进面板就停。可以随便重复调用。
    private func updateLiveInboxPolling() {
        guard shouldPollLiveInbox else {
            liveInboxPoller.stop()
            return
        }
        guard !liveInboxPoller.isRunning else { return }
        let testFetch = liveInboxFetchForTesting
        let cfg = config
        liveInboxPoller.start(
            fetch: { request in
                if let testFetch { return await testFetch(request) }
                guard let cfg else { return (nil, 0) }
                return await GoutouSovereignBrainClient.fetchLiveInboxDetailed(
                    config: cfg,
                    sinceRevision: request.sinceRevision,
                    preferredContact: request.contact,
                    waitSeconds: request.waitSeconds,
                    timeoutSeconds: request.timeoutSeconds
                )
            },
            nextRequest: { [weak self] in
                guard let self, self.shouldPollLiveInbox else { return nil }
                return GoutouLiveInboxLongPoller.Request(
                    sinceRevision: self.liveInboxNeedsFullSync ? 0 : self.lastLiveInboxRevision,
                    contact: self.isLiveContactLocked ? self.activeSmartPersonName : nil
                )
            },
            onResponse: { [weak self] request, response in
                self?.handleLiveInboxPoll(request: request, response: response)
            }
        )
    }

    private func handleLiveInboxPoll(request: GoutouLiveInboxLongPoller.Request, response: GoutouLiveInboxLongPoller.Response) {
        guard let snap = response.snapshot else {
            // 挂起中的请求断了可能只是隧道掐线：先不喊离线，改发一次立即返回的全量探测来判断
            if request.waitSeconds == 0 || response.statusCode > 0 {
                noteBrainResponse(snapshot: nil, statusCode: response.statusCode)
            }
            liveInboxNeedsFullSync = true
            return
        }
        noteBrainResponse(snapshot: snap, statusCode: response.statusCode)
        if snap.unchanged {
            // 电脑端版本号反而更小：它的数据重置过，重新要全量
            if snap.revision < request.sinceRevision { liveInboxNeedsFullSync = true }
            return
        }
        liveInboxNeedsFullSync = false
        applyLiveInboxSnapshot(
            snap,
            userInitiatedSwitch: false,
            capturedDocumentID: typingSessionGuard.documentID,
            isFullResync: request.sinceRevision == 0 || snap.revision < request.sinceRevision
        )
        updateLiveInboxPolling()
    }

    /// 根据真实请求结果更新「电脑在不在线 / 密码对不对 / 有没有模型」，变了才刷新顶栏。
    private func noteBrainResponse(snapshot: GoutouLiveInboxSnapshot?, statusCode: Int) {
        let reach: BrainReachability
        if snapshot != nil {
            reach = .online
        } else {
            reach = (statusCode == 401 || statusCode == 403) ? .badPassword : .offline
        }
        let missing = snapshot.map { !$0.llmConfigured && config?.isReady != true } ?? isPCModelMissing
        guard reach != brainReachability || missing != isPCModelMissing else { return }
        brainReachability = reach
        isPCModelMissing = missing
        if reach != .online { isLiveReplyGenerating = false }
        if activeOverlay == .none, !isPanelVisible, !isActivelyComposingOrSelecting {
            refreshTopBarAndComposing()
        }
    }

    private func collapseSmartRepliesForTyping() {
        guard !areSmartRepliesCollapsed, draftLengthBeforeRewrite == 0, pendingBurstQueue.isEmpty,
              isStreamingCandidates || !activeSmartReplies.isEmpty else { return }
        areSmartRepliesCollapsed = true
    }

    /// 这一轮已经回了：屏上和暂存的候选都答的是旧消息，全部作废。
    private func discardSuggestionsForAnsweredTurn() {
        typingSessionGuard.discardDeferredUpdates()
        consumedLiveRepliesFingerprint = activeLiveRepliesFingerprint
        guard pendingBurstQueue.isEmpty, !isStreamingCandidates, draftLengthBeforeRewrite == 0 else { return }
        activeSmartReplies = []
        activeReplyOptions = []
    }

    private func releaseDeferredAfterTouchEnds() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.typingSessionGuard.deferredLiveInbox != nil, !self.isTypingOrEditingDraft else { return }
            if self.weTypeTopBar?.isUserTouchingReplies == true {
                self.releaseDeferredAfterTouchEnds()
            } else {
                self.releaseDeferredExternalUpdatesIfIdle()
            }
        }
    }

    /// 当键盘离开拼字/选词/草稿编辑态回到空闲后，安全释放同文档未过期的暂存回传（绝不重复应用，不误切他人）。
    private func releaseDeferredExternalUpdatesIfIdle(now: Date = Date()) {
        guard !isTypingOrEditingDraft, !isPanelVisible, weTypeTopBar?.isUserTouchingReplies != true else { return }
        // 4.8：打字期间压下来的识屏结果，放出来时只更新候选，不突然弹大面板
        isReleasingDeferredUpdates = true
        defer { isReleasingDeferredUpdates = false }
        if let deferredBridge = typingSessionGuard.popReleasableDeferredBridge(now: now) {
            _ = applyBridgePayload(
                deferredBridge.payload,
                now: now,
                bridgeDefaults: deferredBridge.bridgeDefaults,
                userInitiated: false
            )
        }
        if !isTypingOrEditingDraft,
           let deferredLive = typingSessionGuard.popReleasableDeferredLiveInbox(now: now) {
            applyLiveInboxSnapshot(
                deferredLive,
                userInitiatedSwitch: false,
                capturedDocumentID: typingSessionGuard.documentID,
                now: now
            )
        }
    }

    private func runParallelExpertDebate(customQuery: String? = nil) {
        guard !isCurrentContactSuppressed else {
            deluxeBanner = "当前对象处于停联保护态，已暂停多专家对抗辩论。"
            refreshDeluxeHub()
            return
        }
        let ctx = latestAvailableContext().text
        let query = customQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? customQuery!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (ctx.isEmpty ? "结合档案和硬约束，给我 2 条最高胜率且零 AI 味的下一步回复" : "针对当前最新消息，3 专家并发辩论给出最稳高胜率回复")

        let persistedConstraints = activeMergedHardConstraints()
        let causalDirective = GoutouCausalPlaybookEngine.promptDirectiveBlock(for: currentEffectivePersonID, workspace: workspaceForAgent)
        let goalDirective = GoutouGoalDAGStore.promptDirectiveBlock(for: currentEffectivePersonID, workspace: workspaceForAgent)
        let input = GoutouHarnessInput(
            query: query,
            personID: currentEffectivePersonID,
            personName: currentPersonName,
            isSuppressed: false,
            currentScore: currentScore,
            publicContext: ctx,
            memories: currentMemories,
            constraints: persistedConstraints,
            insight: activeAgentInsight,
            activeSignal: activeAgentSignal,
            selfProfile: selfProfile,
            tasteRules: tasteMemory.rules,
            toneDNA: toneDNA,
            recentChatTurns: activeAgentChatMessages,
            enableWebSearch: hasFullAccess && (config?.liveWebSearchEnabled ?? false),
            workspace: workspaceForAgent
        )

        // v5.0.21 (3.2)：没有模型时严禁输出写死句或假孪生分数，直接返回诚实失败提示
        guard hasFullAccess, let cfg = config, cfg.isReady || cfg.hasBrainServer else {
            let reason = !hasFullAccess ? "未开完全访问" : "没配模型"
            activeLiveSpecialists = []
            activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                isUser: false,
                text: "没生成出来 · 点重试（\(reason)）",
                suggestedLines: []
            ))
            agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
            deluxeBanner = "没生成出来 · 点重试（\(reason)）"
            refreshDeluxeHub()
            return
        }

        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        let expectedPersonID = currentEffectivePersonID
        smartRequestID = requestID
        activeHarnessTask?.cancel()
        deluxeLoading = true
        activeLiveSpecialists = [
            GoutouSpecialistVerdict(role: .strategist, badge: "操盘手", thesis: "并发推演中…", finished: false),
            GoutouSpecialistVerdict(role: .empathy, badge: "共鸣师", thesis: "并发读潜台词中…", finished: false),
            GoutouSpecialistVerdict(role: .twinCritic, badge: "孪生\(String(currentPersonName.prefix(4)))", thesis: "等待草案压测…", finished: false)
        ]
        deluxeBanner = cfg.hasBrainServer ? "☁️ 私有大脑并发 3 专家 + MCP 联算中…" : "⚔️ Fast/Deep 三脑并发对抗辩论中…"
        refreshDeluxeHub()

        let fastCfg = cfg.routed(for: .fast)
        let deepCfg = cfg.routed(for: .deep)

        activeHarnessTask = Task { [weak self] in
            var cloudRes: GoutouParallelDebateResult? = nil
            if cfg.hasBrainServer {
                cloudRes = await GoutouBrainServerClient.requestCloudDebate(
                    config: cfg,
                    input: input,
                    causalDirective: causalDirective,
                    goalDirective: goalDirective
                )
            }
            let result: GoutouParallelDebateResult
            if let cloudRes {
                result = cloudRes
            } else {
                result = await GoutouParallelDebateEngine.runDebate(
                    input: input,
                    causalDirective: causalDirective,
                    goalDirective: goalDirective,
                    fastTransport: fastCfg.isReady ? { req in
                        await GoutouHarnessLLMClient.performAgentTurn(
                            config: fastCfg,
                            messages: req.messages,
                            tools: nil,
                            temperature: req.temperature,
                            maxTokens: req.maxTokens,
                            timeoutSeconds: 18
                        )
                    } : nil,
                    deepTransport: deepCfg.isReady ? { req in
                        await GoutouHarnessLLMClient.performAgentTurn(
                            config: deepCfg,
                            messages: req.messages,
                            tools: nil,
                            temperature: req.temperature,
                            maxTokens: req.maxTokens,
                            timeoutSeconds: 22
                        )
                    } : nil,
                    onSpecialistUpdate: { verdict in
                        DispatchQueue.main.async {
                            guard let self,
                                  self.smartRequestID == requestID,
                                  self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID),
                                  self.currentEffectivePersonID == expectedPersonID else { return }
                            if let idx = self.activeLiveSpecialists.firstIndex(where: { $0.role == verdict.role }) {
                                self.activeLiveSpecialists[idx] = verdict
                            } else {
                                self.activeLiveSpecialists.append(verdict)
                            }
                            if self.activeOverlay == .deluxeHub {
                                self.refreshDeluxeHub()
                            }
                        }
                    }
                )
            }
            await MainActor.run {
                guard let self,
                      self.smartRequestID == requestID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID),
                      self.currentEffectivePersonID == expectedPersonID else { return }
                self.deluxeLoading = false
                self.deluxeBanner = nil
                self.activeLiveSpecialists = result.specialists
                let safeLines = self.vetKeyboardCandidates(result.finalCards.map(\.text))
                let topTwin = result.finalCards.first.flatMap { c -> String? in
                    guard let v = c.twinVerdict else { return nil }
                    return c.twinPredictedReply.map { "\(v) · 预计回「\($0)」" } ?? v
                }
                self.activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                    isUser: false,
                    text: (result.usedBrainServer ? "☁️ " : "") + result.synthesisAnswer,
                    suggestedLines: Array(safeLines.prefix(3)),
                    reasoningTrace: result.specialists.map { "[\($0.badge)] \($0.thesis)" },
                    sandboxBranches: result.sandboxBranches,
                    twinVerdict: topTwin
                ))
                if self.activeAgentChatMessages.count > 12 {
                    self.activeAgentChatMessages = Array(self.activeAgentChatMessages.suffix(12))
                }
                self.agentChatStore.save(self.activeAgentChatMessages, for: self.currentStoragePersonKey())
                self.refreshDeluxeHub()
            }
        }
    }

    /// v5.0.12：顶栏点选 / 展开网格点选 / 空格提交的唯一统一上屏与学频入口（严格按快照修订与跨度提交，绝不重复写入或重复学频）。
    private func commitComposingCandidate(
        _ item: GoutouCandidateItem,
        snapshot: GoutouComposingSnapshot,
        explicitlyPicked: Bool
    ) {
        let currentDocID = effectiveDocumentID
        guard snapshot.documentID == currentDocID else { return }
        // 你特意绕开首选、选了同样长短的另一个：原首选的老本打折
        let passedOver: String? = {
            guard explicitlyPicked, let top = snapshot.items.first, top.text != item.text,
                  top.consumedInputCount == item.consumedInputCount, top.text.count == item.text.count else { return nil }
            return top.text
        }()

        switch mode {
        case .chineseNineKey:
            guard snapshot.modeTag == "nineKey", !nineKeyEngine.digits.isEmpty,
                  snapshot.revision == nineKeyEngine.inputRevision else { return }
            let consumed = nineKeyEngine.commitCandidateItem(item)
            invalidateComposingSnapshot()
            emitTypedText(item.text, explicitlyPicked: explicitlyPicked)
            if consumed.shouldLearn && (!consumed.pinyinKey.isEmpty || consumed.digitKey != nil) {
                GoutouUserFrequencyStore.shared.recordCommit(
                    pinyin: consumed.pinyinKey,
                    word: item.text,
                    extraKey: consumed.digitKey,
                    syllables: item.consumedSegments,
                    passedOver: passedOver
                )
                onFrequencyRecordForTesting?(consumed.pinyinKey, item.text, consumed.digitKey)
            }
            noteComposedSegment(item, finished: nineKeyEngine.digits.isEmpty)
            if nineKeyEngine.digits.isEmpty {
                setOverlay(.none)
                activeAssociations = (!isPrivateAgentInputActive && keyboardPrefs.bigramPredictionEnabled)
                    ? GoutouUserFrequencyStore.shared.associations(
                        after: item.text,
                        base: GoutouLexiconPro.shared.nextWordPredictions(after: item.text, limit: 10)
                    )
                    : []
            } else {
                activeAssociations = []
            }
            refreshNineKeyView()

        case .chineseFullPinyin:
            guard snapshot.modeTag == "fullPinyin", !fullPinyinEngine.isEmpty,
                  snapshot.revision == fullPinyinEngine.inputRevision else { return }
            let consumed = fullPinyinEngine.commitCandidateItem(item)
            invalidateComposingSnapshot()
            emitTypedText(item.text, explicitlyPicked: explicitlyPicked)
            if consumed.shouldLearn && !consumed.pinyinKey.isEmpty {
                GoutouUserFrequencyStore.shared.recordCommit(
                    pinyin: consumed.pinyinKey,
                    word: item.text,
                    syllables: item.consumedSegments,
                    passedOver: passedOver
                )
                onFrequencyRecordForTesting?(consumed.pinyinKey, item.text, nil)
            }
            noteComposedSegment(item, finished: fullPinyinEngine.isEmpty)
            if fullPinyinEngine.isEmpty {
                setOverlay(.none)
                activeAssociations = (!isPrivateAgentInputActive && keyboardPrefs.bigramPredictionEnabled)
                    ? GoutouUserFrequencyStore.shared.associations(
                        after: item.text,
                        base: GoutouLexiconPro.shared.nextWordPredictions(after: item.text, limit: 10)
                    )
                    : []
            } else {
                activeAssociations = []
            }
            refreshTopBarAndComposing()

        case .englishQWERTY:
            activeAssociations = []
            setOverlay(.none)
            refreshTopBarAndComposing()
        }
    }

    /// 一段拼音分几次选完（林 → 知 → 夏）：拼起来记成一个新词，第 2 次出现才生效。
    private func noteComposedSegment(_ item: GoutouCandidateItem, finished: Bool) {
        if item.consumedSegments.count == item.text.count {
            composedRun.append((item.text, item.consumedSegments))
        } else {
            composedRun = []
        }
        guard finished else { return }
        if composedRun.count >= 2, !isPrivateAgentInputActive {
            GoutouUserFrequencyStore.shared.recordComposedWord(
                composedRun.map(\.text).joined(),
                syllables: composedRun.flatMap(\.syllables)
            )
        }
        composedRun = []
    }

    private func commitExpandedCandidate(_ word: String, limit: Int = 28) {
        guard typingSessionGuard.documentID == effectiveDocumentID else { return }
        if let snapshot = currentComposingSnapshot(limit: limit) {
            guard let matched = snapshot.item(matchingText: word) else { return }
            WeTypeSoundPlayer.shared.play(.space)
            commitComposingCandidate(matched, snapshot: snapshot, explicitlyPicked: true)
            return
        }

        // 非拼字态：点选上屏后的上下文联想词
        guard activeAssociations.contains(word) else { return }
        WeTypeSoundPlayer.shared.play(.space)
        emitTypedText(word, explicitlyPicked: true)
        if !isPrivateAgentInputActive && keyboardPrefs.bigramPredictionEnabled {
            activeAssociations = GoutouLexiconPro.shared.nextWordPredictions(after: word, limit: 10)
        } else {
            activeAssociations = []
        }
        setOverlay(.none)
        if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
    }

    private func handleQuickMenuAction(_ action: WeTypeQuickMenuAction) {
        switch action {
        case .modeNineKey:
            setOverlay(.none)
            switchToMode(.chineseNineKey)
        case .modeFullPinyin:
            setOverlay(.none)
            switchToMode(.chineseFullPinyin)
        case .modeEnglish:
            setOverlay(.none)
            switchToMode(.englishQWERTY)
        case .openDeluxeHub:
            openDeluxeHub(tab: .strategy)
        case .openMentor:
            showMentorPanel()
        case .toggleShortcutScan:
            var next = keyboardPrefs
            next.shortcutScanEnabled.toggle()
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            let tag: Int
            switch mode {
            case .chineseNineKey: tag = 0
            case .chineseFullPinyin: tag = 1
            case .englishQWERTY: tag = 2
            }
            quickMenuView?.render(
                activeModeTag: tag,
                skinName: keyboardPrefs.skin.title,
                shortcutScanEnabled: keyboardPrefs.shortcutScanEnabled
            )
            let tip = next.shortcutScanEnabled
                ? "已开启：点 ⚡ 将自动收起键盘并唤起快捷指令「\(next.shortcutScanName)」识屏"
                : "已切换为剪贴板/上下文秒算模式（仍可用敲背面无感识屏）"
            weTypeTopBar?.render(.notice(tip))
        case .openClipboard:
            setOverlay(.clipboard)
        case .cycleSkin:
            let all = GoutouKeyboardSkin.allCases
            if let idx = all.firstIndex(of: keyboardPrefs.skin) {
                var nextPrefs = keyboardPrefs
                nextPrefs.skin = all[(idx + 1) % all.count]
                applyKeyboardPrefs(nextPrefs, rebuildIfSkinChanged: true)
            }
        case .openLocalConfig:
            setOverlay(.none)
            showMentorPanel()
            mentorPanel?.openLocalConfigScreen()
        case .openContactSwitcher:
            setOverlay(.none)
            isShowingLiveContactSwitcher = true
            refreshTopBarAndComposing()
            if hasFullAccess, config?.hasBrainServer == true {
                syncLiveInboxFromBrainServer(force: true, userRequested: false)
            }
        case .regenerateWithTone(let tone):
            setOverlay(.none)
            runToneRegenerateFromBrainOrLocal(toneHint: tone)
        case .openPrivateAsk:
            setOverlay(.none)
            isPrivateAgentInputActive = true
            isPrivateGoalInputMode = false
            privateAgentQuery = ""
            refreshTopBarAndComposing()
        case .triggerShortcutScanFallback:
            setOverlay(.none)
            if keyboardPrefs.shortcutScanEnabled {
                triggerAutoCollapseShortcutScan()
            } else {
                runQuickNextSentence()
            }
        case .insertProbeQuestion(let question):
            setOverlay(.none)
            insertHostText(question)
            refreshTopBarAndComposing()
        case .cycleInputMode:
            let nextMode: Mode
            switch mode {
            case .chineseNineKey: nextMode = .chineseFullPinyin
            case .chineseFullPinyin: nextMode = .englishQWERTY
            case .englishQWERTY: nextMode = .chineseNineKey
            }
            switchToMode(nextMode)
            setOverlay(.quickMenu)
        case .close:
            setOverlay(.none)
        }
    }

    /// v5.0.21 (3.2/3.6/3.7)：军师菜单「换语气 / 润色」优先直连 PC 后端（等待 28s > 服务端 20s，带请求 ID 去重）；
    /// 失败时保留草稿与语气选择，显示「没生成出来 · 点重试（原因）」，绝不丢草稿/语气也不两头各跑一次！
    private func runToneRegenerateFromBrainOrLocal(toneHint: String, explicitDraft: String? = nil) {
        let draft = (explicitDraft ?? effectiveHostDraftBeforeInput).trimmingCharacters(in: .whitespacesAndNewlines)
        lastSelectedToneHint = toneHint
        if !draft.isEmpty {
            activeRewriteDraft = draft
        }
        let previousReplies = activeSmartReplies
        if hasFullAccess, let cfg = config, shouldAskBrainServer(cfg) {
            let contact = activeSmartPersonName ?? activeLiveContacts.first?.contactName ?? ""
            let capturedDocID = typingSessionGuard.documentID
            let reqID = UUID().uuidString
            let label = toneHint == "rewrite" ? "正在润色草稿…" : "正在按新语气生成 3 句…"
            weTypeTopBar?.render(.loading(label))
            Task { [weak self] in
                let res = await GoutouSovereignBrainClient.regenerateLiveRepliesDetailed(
                    config: cfg,
                    contactName: contact,
                    toneHint: toneHint,
                    draft: draft,
                    excludeReplies: previousReplies,
                    requestID: reqID,
                    timeoutSeconds: 28.0
                )
                await MainActor.run {
                    guard let self else { return }
                    if let snap = res.snapshot, let thread = snap.activeThread, !thread.replies.isEmpty {
                        self.lastFailureReason = nil
                        self.lastFailedGenerationAction = nil
                        if toneHint == "rewrite", !draft.isEmpty, self.effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines) == draft {
                            // 润色是替换草稿，不是接在后面
                            self.draftLengthBeforeRewrite = self.effectiveHostDraftBeforeInput.count
                        }
                        self.applyLiveInboxSnapshot(snap, userInitiatedSwitch: true, capturedDocumentID: capturedDocID)
                    } else {
                        let reason = res.errorReason ?? (res.snapshot?.llmConfigured == false ? "没配模型" : "超时")
                        self.presentGenerationFailure(
                            reason: reason,
                            retryAction: .tone(toneHint: toneHint, draft: draft),
                            preserveDraftAndTone: true
                        )
                    }
                }
            }
            return
        }
        if toneHint == "rewrite" && !draft.isEmpty {
            runInlineDraftRewrite(overrideDraft: draft, overrideTone: toneHint)
        } else {
            runQuickNextSentence(skipDraftDirectives: true)
        }
    }

    /// v5.0.3 / v5.0.12 安全加固版静默桥接同步：读取最新桥接包并统一走 `applyBridgePayload` 生产门禁。
    private func syncFromSmartBridge(allowPasteboard: Bool, userInitiated: Bool = false) {
        if !userInitiated && isTypingOrEditingDraft { return }
        guard let payload = GoutouSmartBridge.readLatest(allowPasteboard: allowPasteboard) else { return }
        _ = applyBridgePayload(payload, userInitiated: userInitiated)
    }

    /// 生产级桥接包处理入口（同时供真机桥接与 UIKit 集成测试直接调用）：
    /// 1. 严格经 `expiresAt` 与 `GoutouSmartBridge.shouldAccept` 校验 8 KiB / 300s TTL / 修订号 / 跨通道 eventID 幂等去重；
    /// 2. 拼字、选词或编辑草稿期间，非用户主动触发的回传按文档暂存（不切联系人、不覆盖候选、不开工作台、不改宿主草稿）；
    ///    同人明确 `.stop` 停联保护仍立即生效且不破坏手动打字；
    /// 3. 通用剪贴板 (`fromUntrustedPasteboard == true`) 按不可信处理，绝不覆盖本机配置/档案/记忆/任务；
    /// 4. 严格区分普通 `.hold` 与明确 `.stop`。
    @discardableResult
    func applyBridgePayload(
        _ payload: GoutouBridgePayload,
        now: Date = Date(),
        bridgeDefaults: UserDefaults = .standard,
        userInitiated: Bool = false
    ) -> Bool {
        if let exp = payload.expiresAt, now > exp {
            return false
        }
        guard GoutouSmartBridge.shouldAccept(payload, defaults: bridgeDefaults, now: now) else {
            return false
        }

        let incomingPersonID = payload.activePersonID
        let incomingSignal = GoutouSmartBridge.sanitizeAgentSignal(payload.agentSignal)
        let isSameBoundPerson = (incomingPersonID != nil && incomingPersonID == boundGoalPersonID)
        let explicitStopBySignal = (incomingSignal?.kind == .stop && incomingSignal?.reliable == true)
        let explicitStopByLegacyHold: Bool = {
            guard incomingSignal == nil, payload.decision == .hold else { return false }
            let combined = [payload.smartReply?.analysis, payload.smartReply?.pitfallWarning, payload.publicSnapshot]
                .compactMap { $0 }.joined(separator: " ")
            let stopMarkers = ["拒绝联系", "停止联系", "停联", "别再联系", "不要再联系"]
            return stopMarkers.contains { combined.contains($0) }
        }()
        let incomingExplicitStop = explicitStopBySignal || explicitStopByLegacyHold

        let bridgeDecision = typingSessionGuard.evaluateBridgePayload(
            payload,
            bridgeDefaults: bridgeDefaults,
            userInitiated: userInitiated,
            isBusy: isTypingOrEditingDraft,
            isSameBoundContact: isSameBoundPerson,
            isExplicitStop: incomingExplicitStop,
            now: now
        )

        switch bridgeDecision {
        case .dropDuplicateDeferred:
            return false
        case .deferUntilIdle:
            return true
        case .applyStopProtectionOnly:
            GoutouSmartBridge.recordAccepted(payload, defaults: bridgeDefaults, now: now)
            if let signal = incomingSignal, isSameBoundPerson {
                activeAgentSignal = signal
                lastObservedSignalToken = signal.token
                goalSession.observe(signal)
            }
            if let pid = incomingPersonID {
                stoppedUnboundPersonIDs.insert(pid)
            }
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(
                reason: payload.smartReply?.analysis ?? "对方已明确拒绝联系，先停手尊重边界。"
            )
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            if !isActivelyComposingOrSelecting {
                refreshTopBarAndComposing()
            }
            return true
        case .applyNow:
            break
        }

        GoutouSmartBridge.recordAccepted(payload, defaults: bridgeDefaults, now: now)

        let trustedContainer = (payload.fromUntrustedPasteboard != true)

        if trustedContainer, !GoutouKeyboardPrefs.hasSharedCopy, let prefs = payload.prefs {
            applyKeyboardPrefs(prefs, rebuildIfSkinChanged: true)
        }
        // 安全红线（G07-02）：绝不从通用剪贴板覆写 API Key 或 Base URL！
        if trustedContainer, let cfgSnap = payload.config {
            let effort = cfgSnap.reasoningEffort.flatMap(GoutouReasoningEffort.init(rawValue:)) ?? .auto
            let newCfg = GoutouConfig(
                baseURL: cfgSnap.baseURL,
                model: cfgSnap.model,
                apiKey: cfgSnap.apiKey,
                reasoningEffort: effort,
                visionEnabled: cfgSnap.visionEnabled ?? true,
                liveWebSearchEnabled: cfgSnap.liveWebSearchEnabled ?? true
            )
            if newCfg.isReady && newCfg != config, newCfg.save() {
                config = GoutouConfig.load() ?? newCfg
            }
        }

        let rawPersonName = payload.smartReply?.personName ?? payload.activePersonName
        let cleanedPersonName = rawPersonName
            .map { GoutouContactNameSanitizer.clean($0) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let incomingInsight = (incomingSignal?.kind == .stop) ? nil : payload.agentInsight?.sanitized()

        let isIdentityMissing = (incomingPersonID == nil && cleanedPersonName == nil)
        let isUnidentifiedContact = (incomingPersonID == nil)

        if isUnidentifiedContact {
            // 误识别或身份未明：清空旧人私密历史、agentSignal、快照、旧操作和停留候选，解绑目标会话避免串人。
            if !isIdentityMissing || payload.decision == .hold || incomingSignal != nil || activeSmartPersonName != nil {
                switchSmartContact(name: cleanedPersonName, id: nil, bindGoal: false)
            }
        } else if let pid = incomingPersonID {
            if isSameBoundPerson {
                if let name = cleanedPersonName, !name.isEmpty {
                    activeSmartPersonName = name
                }
                bridgePersonID = pid
                isLiveContactLocked = true
                if trustedContainer, let mems = payload.activePersonMemories {
                    bridgeMemories = mems
                }
            } else if trustedContainer {
                switchSmartContact(name: cleanedPersonName, id: pid, bindGoal: true)
                bridgeMemories = payload.activePersonMemories ?? []
            } else {
                // 不可信剪贴板来源指向不同/未确认的 personID：
                // 立即清空旧人私密历史/信号/快照/候选，解绑旧目标，且绝不自动绑定并暴露新 personID 的私密目标！
                switchSmartContact(name: cleanedPersonName, id: pid, bindGoal: false)
                pendingUntrustedPersonID = pid
                pendingUntrustedPersonName = cleanedPersonName ?? "新联系人"
                pendingUntrustedSignal = incomingSignal
                pendingUntrustedInsight = incomingInsight
                pendingUntrustedExpiresAt = payload.expiresAt ?? now.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds)
            }
        }

        if let rel = payload.activePersonRelationship?.trimmingCharacters(in: .whitespacesAndNewlines), !rel.isEmpty {
            activeSmartPersonRelationship = (rel == "其他") ? "普通熟人" : rel
        }
        if let snap = payload.publicSnapshot {
            activePublicSnapshot = snap
        }
        if let delSummary = payload.activeDelegationSummary {
            activeDelegationSummary = delSummary
        }
        if trustedContainer, let syncedDNA = payload.toneDNA {
            var merged = syncedDNA
            _ = merged.ingest(toneDNA.corpus)
            toneDNA = merged
            toneDNA.save()
        }
        if trustedContainer, let syncedReminders = payload.reminders {
            activeReminders = syncedReminders
        }
        if let invBadge = payload.investmentBadge, !invBadge.isEmpty {
            activeInvestmentBadge = invBadge
        }
        if trustedContainer, let invCal = payload.investmentCalibration {
            activeInvestmentCalibration = invCal
        }
        if trustedContainer, let syncedSkills = payload.customSkills, !syncedSkills.isEmpty {
            customSkills = syncedSkills
            GoutouSkillStudioStore.save(syncedSkills)
        }
        if trustedContainer, let syncedMissions = payload.agentMissions {
            activeAgentMissions = syncedMissions
            GoutouAgentMissionStore.save(syncedMissions)
        }
        if trustedContainer, let syncedSelf = payload.selfProfile {
            selfProfile = syncedSelf
            syncedSelf.save()
        }
        if trustedContainer, let syncedTaste = payload.tasteMemory {
            tasteMemory.merge(with: syncedTaste)
            tasteMemory.save()
        }
        if trustedContainer, let syncedStoryline = payload.storyline {
            activeStoryline = syncedStoryline
        }
        if trustedContainer, let syncedDiff = payload.lastTurnDiff {
            activeTurnDiff = syncedDiff
        }
        if trustedContainer, let syncedPrivacyTerms = payload.customPrivacyTerms {
            GoutouPrivacyTermsStore.save(syncedPrivacyTerms)
        }
        invalidateContactCaches()

        // 仅当联系人已明确绑定且与当前载荷同人时才向 GTGoalSession.observe 喂入信号；
        // agentSignal.score 仅在 reliable == true 且同人时做纯内存临时显示，不可信剪贴板绝不落盘！
        if let signal = incomingSignal {
            if let boundID = boundGoalPersonID, boundID == incomingPersonID {
                activeAgentSignal = signal
                lastObservedSignalToken = signal.token
                goalSession.observe(signal)
                let signalDeadline = payload.expiresAt ?? now.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds)
                draftAdvisor.update(signal, for: boundID, expiresAt: signalDeadline, now: now)
                if signal.reliable, let score = signal.score, (0...100).contains(score) {
                    ephemeralSignalScore = score
                    ephemeralSignalScorePersonID = boundID
                } else {
                    ephemeralSignalScore = nil
                    ephemeralSignalScorePersonID = nil
                }
            } else {
                // 未确认身份/误识别时绝不显示 agentSignal.score
                ephemeralSignalScore = nil
                ephemeralSignalScorePersonID = nil
            }
        }
        if let insight = incomingInsight, insight.isSubstantive,
           let boundID = boundGoalPersonID, boundID == incomingPersonID,
           incomingSignal?.kind != .stop {
            activeAgentInsight = insight
            reflectionAcknowledged = false
            if !insight.constraints.isEmpty {
                _ = keyboardConstraintLedger.upsert(insight.constraints, for: boundID.uuidString, now: now)
            }
            let insightDeadline = payload.expiresAt ?? now.addingTimeInterval(GoutouSmartBridge.maxPasteboardTTLSeconds)
            draftAdvisor.updateInsight(insight, for: boundID, expiresAt: insightDeadline, now: now)
            refreshContextLexiconBooster()
        }

        if payload.smartReply != nil || payload.lovePlaybook != nil || payload.decision == .hold || incomingSignal != nil {
            smartRequestID = UUID()
            smartStripTask?.cancel()
            activeStreamHandle?.cancel()
            activeStreamHandle = nil
            isStreamingCandidates = false
            deluxeLoading = false
            deluxeBanner = nil
        }
        if trustedContainer, var syncedPB = payload.lovePlaybook {
            let cleanedPBName = GoutouContactNameSanitizer.clean(syncedPB.personName)
            if !cleanedPBName.isEmpty { syncedPB.personName = cleanedPBName }
            if syncedPB.personName == cleanedPersonName {
                applyPlaybook(syncedPB)
            }
        }

        let isExplicitStop = incomingExplicitStop || goalSession.suppressReplies
            || (incomingPersonID.map { stoppedUnboundPersonIDs.contains($0) } ?? false)

        if isExplicitStop {
            if let pid = incomingPersonID, explicitStopBySignal || explicitStopByLegacyHold {
                stoppedUnboundPersonIDs.insert(pid)
            }
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(
                reason: payload.smartReply?.analysis ?? "对方已明确拒绝联系，先停手尊重边界。"
            )
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            refreshTopBarAndComposing()
            return true
        }

        // 普通 hold（如身份未明、信息模糊、合法空结果）：仅清空当轮候选，绝不跨回合永久阻止联系！
        if payload.decision == .hold {
            isContactBlockedByStopBoundary = false
            pendingBurstQueue = []
            draftPartLedger.clearAllSuggestionsAndQueue()
            activeSmartReplies = []
            activeReplyOptions = []
            activeTwoStepPreview = nil
            activeSmartHeadline = payload.smartReply?.analysis ?? "这屏信息还不够稳，先观望一下"
            activePitfallWarning = payload.smartReply?.pitfallWarning
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            refreshTopBarAndComposing()
            return true
        }

        isContactBlockedByStopBoundary = false
        if trustedContainer, let packet = payload.smartReply, let pid = incomingPersonID, !packet.messages.isEmpty {
            _ = workspaceForAgent.appendSessionMessages(packet.messages, for: pid, source: "bridge", now: now)
            // v5.0.7：先尝试 <1ms 命中上次预推演分支，随后在后台预埋下一轮 3 走势反手！
            if let lastIncoming = packet.messages.last(where: { $0.role == .other })?.text {
                activePrefetchMatch = GoutouSpeculativePrefetchStore.matchIncoming(
                    lastIncoming,
                    for: pid,
                    workspace: workspaceForAgent,
                    now: now
                )
            }
            _ = GoutouSpeculativePrefetchStore.precomputeAndSave(
                personID: pid,
                personName: cleanedPersonName ?? currentPersonName,
                constraints: activeMergedHardConstraints(now: now),
                workspace: workspaceForAgent,
                now: now
            )
        }
        if let packet = payload.smartReply, !packet.replies.isEmpty {
            pendingBurstQueue = []
            draftPartLedger.clearAllSuggestionsAndQueue()
            activeTwoStepPreview = nil
            activeSmartHeadline = packet.analysis
            activeSmartSubtext = packet.subtext ?? packet.tone
            activeSmartGuides = packet.matchedGuides ?? []
            activeSmartFollowUps = packet.followUps ?? []
            activeVisualCue = packet.visualCue
            activePitfallWarning = packet.pitfallWarning
            activeWorldContextNote = packet.worldContextNote
            activeTimingAdvice = GoutouPreSendGuard.timingAdvice(
                forIncoming: packet.messages.last?.text ?? ""
            )
            let cleanedReplies = sanitizeSmartReplies(packet.replies)
            activeSmartReplies = cleanedReplies
            if let opts = packet.replyOptions, !opts.isEmpty {
                let cleanedOpts = opts.compactMap { opt -> GoutouAgentReplyOption? in
                    let cleanArr = sanitizeSmartReplies([opt.text])
                    guard let cleanText = cleanArr.first else { return nil }
                    return GoutouAgentReplyOption(tag: opt.tag, text: cleanText, expectedReaction: opt.expectedReaction)
                }
                activeReplyOptions = cleanedOpts
            } else {
                activeReplyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: activeSmartReplies)
            }
            draftLengthBeforeRewrite = 0
            hasUnreadSmartReply = false
            if !packet.messages.isEmpty {
                let snapshot = SharedChatSnapshot(messages: packet.messages, updatedAt: packet.generatedAt)
                recognizedChat.adoptActive(snapshot)
                knownSharedChatFingerprint = packet.fingerprint
            }
            // P0 保护（G09-01 / v5.0.12）：拼字、选词、编辑草稿或私密输入期间绝不自动弹出工作台抢焦点！
            if keyboardPrefs.autoOpenRepliesAfterScan && !isReleasingDeferredUpdates && !isPanelVisible && !isTypingOrEditingDraft {
                openDeluxeHub(tab: .strategy)
                return true
            }
        }
        if cleanedPersonName != nil || payload.lovePlaybook != nil || incomingSignal != nil {
            if !isActivelyComposingOrSelecting {
                refreshTopBarAndComposing()
            }
            if activeOverlay == .deluxeHub {
                refreshDeluxeHub()
            }
        }
        return true
    }

    private func flushFullPinyin() {
        if mode == .chineseFullPinyin {
            flushActiveComposing(forceFullClear: true)
        } else if !fullPinyinEngine.isEmpty {
            fullPinyinEngine.clear()
            invalidateComposingSnapshot()
        }
    }

    /// 唤起快捷指令「狗头识屏」截取全屏聊天 → 识别完毕后键盘顶栏自动浮出下一句！
    /// 注意（iOS 18 / iOS 26 适配）：
    /// 1. 必须先在键盘存活时调用 3 参 `openURL:options:completionHandler:`（1 参 `openURL:` 在 iOS 18+ 已失效）；
    /// 2. 绝不能在唤起 URL 前先 `dismissKeyboard()`，否则扩展 Responder Chain 提前断开导致无反应！
    private func triggerAutoCollapseShortcutScan() {
        guard hasFullAccess else {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice("请先在设置→键盘→狗头军师打开「允许完全访问」"))
            return
        }
        let name = keyboardPrefs.shortcutScanName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = name.isEmpty ? "狗头识屏" : name
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?/")
        guard let encoded = targetName.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "shortcuts://run-shortcut?name=\(encoded)") else {
            runQuickNextSentence()
            return
        }
        updateKeyboardHeight(for: weTypeSmartHeight)
        weTypeTopBar?.render(.loading("正在启动「\(targetName)」识屏…"))
        shortcutLoadingResetWorkItem?.cancel()
        let resetWork = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.refreshTopBarAndComposing()
        }
        shortcutLoadingResetWorkItem = resetWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: resetWork)
        openExternalURL(url) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if opened {
                    if !self.keyboardPrefs.keepKeyboardOpenOnScan {
                        self.dismissKeyboard()
                    } else if self.activeOverlay == .deluxeHub {
                        self.setOverlay(.none)
                    }
                } else {
                    self.weTypeTopBar?.render(.notice("未能拉起快捷指令，请确认已装「快捷指令」App并开启完全访问"))
                }
            }
        }
    }

    /// iOS 16–26 / ARM64e PAC 安全的 Keyboard Extension 外部 URL 跳转：
    /// 使用 Swift AnyObject 动态 objc_msgSend 调用 3 参 `openURL:options:completionHandler:`，
    /// 彻底杜绝 `unsafeBitCast(IMP)` 在 iPhone 16 Pro (ARM64e PAC) 上触发 SIGSEGV 闪退！
    private func openExternalURL(_ url: URL, completion: @escaping (Bool) -> Void) {
        var responder: UIResponder? = self
        while let current = responder {
            let anyObj: AnyObject = current
            if let openFn = anyObj.goutou_openURL {
                openFn(url, [:], { success in
                    completion(success)
                })
                return
            }
            responder = current.next
        }

        if let extCtx = extensionContext {
            extCtx.open(url) { [weak self] success in
                if success {
                    completion(true)
                } else if let self {
                    self.openExternalURLLegacy(url, completion: completion)
                } else {
                    completion(false)
                }
            }
            return
        }

        openExternalURLLegacy(url, completion: completion)
    }

    private func openExternalURLLegacy(_ url: URL, completion: @escaping (Bool) -> Void) {
        if #available(iOS 18.0, *) {
            completion(false)
            return
        }
        let selector1 = sel_registerName("openURL:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector1) {
                _ = current.perform(selector1, with: url)
                completion(true)
                return
            }
            responder = current.next
        }
        completion(false)
    }

    /// v5.0.21 (3.4/3.7)：实时/识屏聊天绝对优先于剪贴板；普通复制内容绝不当成「对方说的」；绝不把旧候选拼回上下文！
    private func latestAvailableContext(overrideText: String? = nil) -> (text: String, hasIncoming: Bool) {
        if let text = overrideText?.trimmed, !text.isEmpty {
            return ("对方刚发来：\(text)", true)
        }
        // 1. 实时/识屏聊天记录最高优先（绝不被剪贴板抢占）
        if let messages = recognizedChat.active?.messages, !messages.isEmpty {
            let recent = messages.suffix(20)
            let text = recent.map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
            return (text, recent.contains { $0.role == .other && !$0.text.trimmed.isEmpty })
        }
        // 2. 仅当剪贴板是结构化聊天包（GoutouChatClipboardCodec）时才作为聊天记录读取；普通复制文本绝不当成对方说的话！
        let clip = hasFullAccess ? clipboardText() : nil
        if let copiedChat = clip.flatMap({ try? GoutouChatClipboardCodec.decode($0) }), !copiedChat.messages.isEmpty {
            let recent = copiedChat.messages.suffix(20)
            let text = recent.map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
            return (text, recent.contains { $0.role == .other && !$0.text.trimmed.isEmpty })
        }
        if let draft = textDocumentProxy.documentContextBeforeInput?.trimmed, !draft.isEmpty {
            return ("我正在输入：\(draft)", false)
        }
        return ("", false)
    }

    /// 强力清洗 AI 回复数组：彻底剔除「这三句里我最爱最后一句」「建议发这句」「点评：」等模型旁白元评论，
    /// 保证每条挂到顶栏的胶囊都是 100% 可直接发送给对方的真实微信原话！
    private func sanitizeSmartReplies(_ raw: [String]) -> [String] {
        let metaMarkers = [
            "这三句", "这几句", "最爱最后一句", "最推荐", "推荐发", "建议发", "建议你",
            "第一句", "第二句", "第三句", "最后一句", "点评", "解析：", "思路：", "理由：",
            "为什么这样回", "这句话的好处", "说明："
        ]
        var out: [String] = []
        var seen = Set<String>()
        for item in raw {
            var line = item.trimmingCharacters(in: .whitespacesAndNewlines)
            // 去掉前导序号（如 "1. "、"① "、"回复1："）
            if let r = line.range(of: #"^(?:[1-6][\.\、\)\:]\s*|[①②③④⑤⑥]\s*|回复\s*[1-6]\s*[\:：]\s*)"#, options: .regularExpression) {
                line.removeSubrange(r)
            }
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”「」"))
            guard !line.isEmpty, line.count <= 140 else { continue }
            if metaMarkers.contains(where: { line.contains($0) }) { continue }
            if !seen.contains(line) {
                seen.insert(line)
                out.append(line)
            }
        }
        return out
    }

    /// 顶栏「⚡ 下一句」：
    /// 0. 极速斜杠指令优先：若微信输入框以 `/约 /哄 /拒 /夸 /撩 /怼 /撤 /借` 开头，秒变 3 条神句原地替换！
    /// 1. 检查刚识屏返回的最新桥接结果；
    /// 2. 校验完全访问权限与接口配置（彻底告别微信内莫名「网络失败」）；
    /// 3. 按需挂载 43 篇 `goutoujunshi` 知识库 + 本地人物记忆 + 独立 ephemeral URLSession；
    /// 4. 若断网则自动兜底离线 43 篇锦囊回复。
    private func runQuickNextSentence(overrideText: String? = nil, skipDraftDirectives: Bool = false) {
        if !skipDraftDirectives,
           overrideText == nil,
           let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        if !skipDraftDirectives,
           overrideText == nil,
           let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let slash = GoutouSkillStudioStore.matchCustomSlash(rawDraft, in: customSkills) ?? GoutouSlashCommands.parse(rawDraft) {
            runSlashCommand(slash)
            return
        }
        if !skipDraftDirectives,
           overrideText == nil,
           let payload = GoutouSmartBridge.readLatest(allowPasteboard: hasFullAccess),
           GoutouSmartBridge.shouldAccept(payload) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
            return
        }
        if isCurrentContactSuppressed && overrideText == nil {
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，建议停手别再发。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            weTypeTopBar?.render(.notice("对方已明确拒绝联系，建议停手别再发。"))
            return
        }

        // 先尝试同步一次宿主 App 可能刚保存的新配置
        if config == nil || !(config?.isReady ?? false) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
        }

        if !hasFullAccess || config == nil || !(config?.isReady ?? false) {
            let reason = !hasFullAccess ? "未开完全访问" : "没配模型"
            if let note = buildDynamicGoalDecision().note {
                activeSmartHeadline = "本地提示（非 AI 生成）：\(note)"
            }
            presentGenerationFailure(reason: reason, retryAction: .quickNext(overrideText: overrideText))
            return
        }

        guard let cfg = config, cfg.isReady else { return }

        let context = latestAvailableContext(overrideText: overrideText)
        let contextText = context.text
        guard !contextText.isEmpty else {
            let msg = "请先识屏或同步聊天记录。"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }

        let relLabel = currentPersonRelationship
        let isRomantic = isCurrentPersonRomantic
        let routed = GoutouSkillRouter.shared.routedPromptSupplement(
            for: contextText,
            warmthScore: currentScore,
            relationship: relLabel,
            maxDocs: 2
        )
        activeSmartGuides = routed.titles
        activeTimingAdvice = GoutouPreSendGuard.timingAdvice(forIncoming: contextText)
        let myRecentTexts = (recognizedChat.active?.messages ?? []).filter { $0.role == .me }.map(\.text)
        let liveVoiceBlock = GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: myRecentTexts)
        let dnaBlock = toneDNA.promptInjectionBlock(
            forContext: contextText,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled
        )
        let intimacyBlock = GoutouIntimacyScale.instruction(for: currentScore)
        let personaBlock = GoutouMicroPersonaCatalog.instruction(for: keyboardPrefs.activeMicroPersona)
        let mbtiBlock = GoutouMBTIGuide.strategy(for: keyboardPrefs.activeTargetMBTI)
        let abstractGoalBound = buildAbstractGoalSteeringDirective()
        let intentBlock = [activeStrategicIntentInstruction ?? "", abstractGoalBound]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let activePluginBlock = customSkills
            .filter(\.isEnabled)
            .prefix(3)
            .map { "[\($0.name)] \($0.systemRule)" }
            .joined(separator: "\n")
        let pluginHeader = activePluginBlock.isEmpty ? "" : "【用户已启用的自定义军师插件】\n\(activePluginBlock)"
        let memoryHints = currentMemories.prefix(8).map { "- \($0)" }.joined(separator: "\n")
        let priorOps = activeLovePlaybook?.agentPlan?.selfLearning
        // 出句只要一行判断 + 3 条候选；约 30 个字段的操盘表只在打开军师面板时才要，否则白白多等几秒
        let wantsPlaybook = isRomantic && activeOverlay == .deluxeHub
        let grandmasterBlock: String = wantsPlaybook
            ? GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
                personName: currentPersonName,
                relationship: relLabel,
                memories: currentMemories,
                ecgSummary: activeInvestmentBadge ?? "结合聊天判断投入天平",
                previousScore: currentScore,
                priorSelfLearning: priorOps
            )
            : isRomantic ? "【当前对象关系：\(relLabel)】语气自然有温度，不油腻、不越界。"
            : "【当前对象关系：\(relLabel)（非恋爱关系）】请保持得体自然的分寸，严禁暧昧、撩人或恋爱推拉腔，聚焦当下实际问题。"
        let latestAnchorBlock: String = {
            if let msgs = recognizedChat.active?.messages, !msgs.isEmpty {
                var tailCount = 0
                if let lastRole = msgs.last?.role {
                    for m in msgs.reversed() {
                        if m.role == lastRole { tailCount += 1 } else { break }
                    }
                }
                let latest = msgs.suffix(max(1, tailCount)).map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
                if msgs.last?.role == .me {
                    return "【现在轮到对方】最后一句是我自己说的，对方还没回。要写的是「再补一句」：承接我刚说的，不重复、不催、不假装对方刚说了话。\n\(latest)"
                }
                return "【绝对锚定最底端最新消息（严禁再去回前情旧句！）】\n\(latest)"
            }
            return ""
        }()
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let roleHeader = isRomantic
            ? "你是「狗头军师」中文沟通与恋爱助手，直接给出自然真人短句回复。"
            : "你是「狗头军师」中文沟通助手（当前关系：\(relLabel)），直接给出得体自然的真人微信回复，严禁暧昧。"
        let systemPrompt = """
        \(roleHeader)
        【严禁编造事实红线】用户没给过的时间（如具体几点前）、地点、金额、折扣、已做过的事（如已订座/已发完），一律不得断言；没确定的可以反问，或说「我看下再回你」「核对完发你」。
        \(GoutouAgentCouncilProtocol.internalVettingInstruction)
        \(isRomantic ? "【亲密度与微人设】\(intimacyBlock) 微人设：\(personaBlock)。\(mbtiBlock)" : "【关系分寸】严格按「\(relLabel)」沟通，不得越界。")
        \(constraintBlock)
        \(intentBlock)
        \(pluginHeader)
        \(activeInvestmentCalibration)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        \(activeStoryline?.promptBlock() ?? "")
        \(activeTurnDiff?.promptBlock() ?? "")
        \(liveVoiceBlock)
        \(dnaBlock)
        \(routed.promptBlock)
        \(grandmasterBlock)
        请结合聊天内容（务必紧扣最底端对方最新发的消息，绝不回旧句），输出严格合法 JSON（不要 Markdown 围栏）：
        {
          "headline": "24字以内一针见血局势判断",
          "subtext": "40字以内对方真实意图",
          "reply_options": [
            {"tag": "2~4字场景意图(如答应/改时间/婉拒/先核对)", "text": "零AI味真人微信短句", "expected_reaction": "预期对方怎么回(<=18字)"},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."},
            {"tag": "2~4字场景意图", "text": "...", "expected_reaction": "..."}
          ],
          "replies": ["回复1", "回复2", "回复3"],
          "follow_ups": ["对方积极：...", "对方含糊：...", "对方冷淡：..."]\(wantsPlaybook ? ",\n          \"playbook\": { ...完整智能体操盘结构... }" : "")
        }
        要求：reply_options 给 3~4 条角度明显拉开、可直接发微信、零 AI 味、绝不编造未确认事实的真人口语成品，不带序号。
        """
        let userPrompt: String = {
            var parts: [String] = []
            if !memoryHints.isEmpty { parts.append("关于对方的长期记忆：\n\(memoryHints)") }
            parts.append("聊天记录（从旧到新排列，最底端最新）：\n\(contextText)")
            if !latestAnchorBlock.isEmpty { parts.append(latestAnchorBlock) }
            return parts.joined(separator: "\n\n")
        }()

        draftLengthBeforeRewrite = 0
        requestInlineReplies(
            config: cfg,
            system: systemPrompt,
            user: userPrompt,
            loadingText: "正在生成回复…",
            isRewrite: false,
            fallbackSourceText: contextText,
            updateRelationship: context.hasIncoming
        )
    }

    /// 微信输入框直接输入 `//自由指令`（例如 `//帮我自然把她约到明晚吃火锅`）：自动清掉指令并直连狗头超级智能体定制 6 行方案！
    private func runFreeformAgentDirective(_ parsed: GoutouFreeformDirective) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已暂停执行自由指令。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            weTypeTopBar?.render(.notice("对方已明确拒绝联系，建议停手别再发。"))
            return
        }
        flushComposing()
        flushFullPinyin()
        let toDelete = min(parsed.rawDraftLength, 140)
        for _ in 0..<toDelete {
            textDocumentProxy.deleteBackward()
        }
        activeStrategicIntentTitle = "自由指令"
        activeStrategicIntentInstruction = "【用户实时直达超级智能体指令（最高优先级，必须严格围绕此目标制定方案！）】\(parsed.directive)"
        deluxeBanner = "🧠 正在执行超级智能体指令：\(parsed.directive)"
        openDeluxeHub(tab: .strategy)
        let hasCtx = !latestAvailableContext().text.isEmpty
        runQuickNextSentence(
            overrideText: hasCtx ? nil : "用户实时指令：\(parsed.directive)",
            skipDraftDirectives: true
        )
    }

    /// 键盘内双核对抗预演：1:1 克隆当前对象模拟看到草稿后的真实回复、内心 OS、心动/防备变化，并给出必杀精修版！
    private func runKeyboardAdversarialSimulation(draft: String) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已暂停对抗模拟。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            refreshDeluxeHub()
            return
        }
        guard hasFullAccess else {
            deluxeBanner = "请先在设置→键盘→狗头军师开启「允许完全访问」"
            refreshDeluxeHub()
            return
        }
        guard let cfg = config ?? GoutouConfig.load(), cfg.isReady else {
            deluxeBanner = "请先在主 App 配好 AI 模型接口并同步键盘"
            refreshDeluxeHub()
            return
        }
        let recentMsgs = recognizedChat.active?.messages.suffix(12) ?? []
        let recentChat = recentMsgs.map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
        let myTexts = recentMsgs.filter { $0.role == .me }.map(\.text)
        let prompts = GoutouAdversarialSimulation.buildPrompt(
            personName: currentPersonName,
            relationship: currentPersonRelationship,
            memories: currentMemories,
            recentChat: recentChat,
            selfLearning: activeLovePlaybook?.agentPlan?.selfLearning,
            voiceMirror: GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: myTexts),
            dnaBlock: toneDNA.promptInjectionBlock(forContext: draft, multiBubbleEnabled: false),
            draft: draft
        )
        guard cfg.chatCompletionsURL != nil else {
            deluxeBanner = "模型地址格式无效"
            refreshDeluxeHub()
            return
        }

        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "⚔️ 正在 1:1 克隆「\(currentPersonName)」模拟她看到这句的真实反应…"
        refreshDeluxeHub()

        smartStripTask = GoutouAIClient.performRaw(
            config: cfg,
            systemPrompt: prompts.system,
            userMessage: prompts.user,
            temperature: 0.45,
            timeoutSeconds: 35
        ) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self,
                      self.smartRequestID == requestID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID) else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "对抗模拟失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else {
                    self.deluxeBanner = "模型返回为空，请重试"
                    self.refreshDeluxeHub()
                    return
                }
                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                if let dict = GoutouAIClient.decodePayload(rawText),
                   let sim = GoutouAdversarialSimulation.parse(from: dict, draft: draft) {
                    self.activeSimulationReport = sim
                    self.deluxeBanner = nil
                } else {
                    self.deluxeBanner = "未能解析模拟结果，请重试"
                }
                self.refreshDeluxeHub()
            }
        }
    }

    /// 执行极速斜杠短令（`/约 /哄 /拒 /夸 /撩 /怼 /撤 /借`）：联网按 Tone DNA 定制，断网 0ms 离线模板兜底，点击直接原地替换！
    private func runSlashCommand(_ slash: GoutouSlashCommandMatch) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已暂停斜杠代写。")
            weTypeTopBar?.render(.notice("对方已明确拒绝联系，建议停手别再发。"))
            return
        }
        flushComposing()
        flushFullPinyin()
        draftLengthBeforeRewrite = slash.rawDraftLength
        activeRewriteDraft = "\(slash.command) \(slash.argument)".trimmed

        if !hasFullAccess || config == nil || !(config?.isReady ?? false) {
            let reason = !hasFullAccess ? "未开完全访问" : "没配模型"
            presentGenerationFailure(reason: reason, retryAction: .quickNext(overrideText: nil), preserveDraftAndTone: true)
            return
        }

        guard let cfg = config else { return }
        let dnaBlock = toneDNA.promptInjectionBlock(forContext: slash.argument, multiBubbleEnabled: false)
        let intimacyBlock = GoutouIntimacyScale.instruction(for: currentScore)
        let systemPrompt = """
        你是狗头军师极速斜杠指令代写专家（当前指令：\(slash.command) · \(slash.label)）。
        【指令任务】\(slash.systemDirective)
        【亲密度】\(intimacyBlock)
        \(dnaBlock)
        只返回严格 JSON：{"replies": ["版本1", "版本2", "版本3"]}，每条可直接发微信，零 AI 味不带序号。
        """
        let userPrompt = slash.argument.isEmpty ? "请按「\(slash.label)」场景生成 3 条自然高情商微信。" : "核心内容：\(slash.argument)"
        requestInlineReplies(
            config: cfg,
            system: systemPrompt,
            user: userPrompt,
            loadingText: "正在执行 \(slash.command) \(slash.label)…",
            isRewrite: true,
            fallbackSourceText: slash.argument
        )
    }

    /// 顶栏「✨ 润色」：读取当前输入框里刚打的大白话，原地给出高情商替换版！
    private func runInlineDraftRewrite(overrideDraft: String? = nil, overrideTone: String? = nil) {
        flushComposing()
        flushFullPinyin()

        let rawDraft = (overrideDraft ?? textDocumentProxy.documentContextBeforeInput ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tone = overrideTone ?? lastSelectedToneHint ?? keyboardPrefs.defaultTone
        if !rawDraft.isEmpty {
            activeRewriteDraft = rawDraft
        }
        lastSelectedToneHint = tone

        guard hasFullAccess else {
            presentGenerationFailure(reason: "未开完全访问", retryAction: .rewrite(draft: rawDraft, tone: tone), preserveDraftAndTone: true)
            return
        }
        if config == nil || !(config?.isReady ?? false) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
        }
        guard let cfg = config, cfg.isReady else {
            presentGenerationFailure(reason: "没配模型", retryAction: .rewrite(draft: rawDraft, tone: tone), preserveDraftAndTone: true)
            return
        }
        guard !rawDraft.isEmpty else {
            openDeluxeHub(tab: .strategy)
            return
        }
        let targetDraft = rawDraft.count > 120 ? String(rawDraft.suffix(120)) : rawDraft
        draftLengthBeforeRewrite = (overrideDraft == nil) ? targetDraft.count : 0
        activeRewriteDraft = targetDraft
        // v5.0.2 / v5.0.3：若对方已明确要求停止联系，润色同样拦截，不继续生成对外候选！
        if isCurrentContactSuppressed {
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，建议停手别再发。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            weTypeTopBar?.render(.notice("对方已明确拒绝联系，建议停手别再发。"))
            return
        }

        // v5.0.2 / v5.0.13：键盘直连润色优先走真 SSE 候选行协议（首句 0.3–0.6s 立即点选），同步挂载紧凑版高手实战招式与去 AI 味口语闸门！
        let abstractBound = buildAbstractGoalSteeringDirective()
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let visibleEvidence = activePublicSnapshot ?? latestAvailableContext().text
        let compactSkillCue = GoutouSkillRouter.shared.routedCompactStyleCue(
            for: visibleEvidence.isEmpty ? targetDraft : "\(visibleEvidence)\n\(targetDraft)",
            warmthScore: currentScore,
            relationship: currentPersonRelationship
        )
        let combinedBounds = ["润色目标风格：\(tone)", compactSkillCue, abstractBound, constraintBlock]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let prompts = GoutouAIClient.buildCandidateStreamPrompts(
            scopedVisibleEvidence: visibleEvidence,
            verifiedSentState: draftPartLedger.verifiedSentTexts.joined(separator: " / "),
            approvedAbstractBounds: combinedBounds,
            ephemeralTweak: scopedFeedback.activeEphemeralSteer ?? "",
            requestedDraft: targetDraft,
            requestMode: "user_requested"
        )
        runDirectCandidateStream(
            config: cfg,
            systemPrompt: prompts.system,
            userMessage: prompts.user,
            loadingText: "正在按「\(tone)」流式润色…",
            isRewrite: true,
            preserveOriginalFirst: targetDraft
        )
    }

    /// v5.0.2 统一键盘直连 SSE 候选流通道（供润色、1秒临时微调与换批复用）：
    /// 第一条完整闭合候选到达立即上顶栏/工作台可点选；遇 REPLY_NONE / 协议违规清零候选绝不兜底！
    private func runDirectCandidateStream(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        loadingText: String,
        isRewrite: Bool,
        preserveOriginalFirst: String? = nil
    ) {
        let reqID = UUID()
        smartRequestID = reqID
        turnContext.requestID = reqID
        let boundContext = turnContext
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        let capturedDraftRev = typingSessionGuard.draftRevision
        smartStripTask?.cancel()
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        deluxeLoading = true
        isStreamingCandidates = true
        deluxeBanner = loadingText
        if isRewrite {
            activeRewriteReplies = preserveOriginalFirst.map { [$0] } ?? []
        } else {
            activeSmartReplies = []
            activeReplyOptions = []
        }
        if activeOverlay == .deluxeHub {
            refreshDeluxeHub()
        } else {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.loading(loadingText))
        }

        let streamStartTime = CACurrentMediaTime()
        var recordedFirstToken = false

        activeStreamHandle = GoutouAIClient.streamCandidates(
            config: config,
            systemPrompt: systemPrompt,
            userMessage: userMessage,
            sseEnabled: keyboardPrefs.sseStreamingEnabled,
            onCandidate: { [weak self] _, all in
                DispatchQueue.main.async {
                    guard let self,
                          self.smartRequestID == reqID,
                          !self.isCurrentContactSuppressed,
                          self.typingSessionGuard.isValidAsyncContext(
                              capturedSessionID: capturedSessionID,
                              capturedDocumentID: capturedDocID,
                              capturedDraftRevision: isRewrite ? capturedDraftRev : nil
                          ),
                          boundContext.isValidResponse(for: self.turnContext, requireDraftMatch: isRewrite) else { return }
                    if !recordedFirstToken {
                        recordedFirstToken = true
                        let elapsedMs = Int(((CACurrentMediaTime() - streamStartTime) * 1000.0).rounded())
                        GoutouAgentMetricsStore.shared.recordSSEFirstToken(ms: elapsedMs)
                    }
                    let safeCandidates = self.vetKeyboardCandidates(all)
                    guard !safeCandidates.isEmpty || isRewrite else { return }
                    if isRewrite {
                        var list = preserveOriginalFirst.map { [$0] } ?? []
                        for c in safeCandidates where !list.contains(c) { list.append(c) }
                        self.activeRewriteReplies = Array(list.prefix(3))
                        self.activeSmartReplies = self.activeRewriteReplies
                    } else {
                        self.activeSmartReplies = Array(safeCandidates.prefix(4))
                        self.activeReplyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: self.activeSmartReplies)
                    }
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else if !self.isActivelyComposingOrSelecting {
                        self.weTypeTopBar?.render(.streamingReplies(
                            personName: isRewrite ? "润色" : self.currentPersonName,
                            items: self.activeSmartReplies,
                            isStillStreaming: true,
                            isRewrite: isRewrite
                        ))
                    }
                }
            },
            onComplete: { [weak self] finalState, finalCandidates, errMsg in
                DispatchQueue.main.async {
                    guard let self,
                          self.smartRequestID == reqID,
                          !self.isCurrentContactSuppressed,
                          self.typingSessionGuard.isValidAsyncContext(
                              capturedSessionID: capturedSessionID,
                              capturedDocumentID: capturedDocID,
                              capturedDraftRevision: isRewrite ? capturedDraftRev : nil
                          ),
                          boundContext.isValidResponse(for: self.turnContext, requireDraftMatch: isRewrite) else { return }
                    self.deluxeLoading = false
                    self.isStreamingCandidates = false
                    self.activeStreamHandle = nil

                    switch finalState {
                    case .held:
                        // 合法空结果（REPLY_NONE 或隐私守卫）：清空旧候选与队列，严禁走离线兜底！（G08-06 / G08-07）
                        self.pendingBurstQueue = []
                        self.draftPartLedger.clearAllSuggestionsAndQueue()
                        self.activeSmartReplies = []
                        self.activeReplyOptions = []
                        self.activeRewriteReplies = []
                        self.deluxeBanner = "当前不建议继续发送对外候选。"
                        if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                        if !self.isActivelyComposingOrSelecting {
                            self.refreshTopBarAndComposing()
                        }

                    case .cancelled:
                        break

                    case .finished, .usable:
                        let safeFinal = self.vetKeyboardCandidates(finalCandidates)
                        self.deluxeBanner = (safeFinal.isEmpty && !finalCandidates.isEmpty) ? "🛡️ 候选触碰硬约束已自动拦截，点重试换一批" : nil
                        if isRewrite {
                            var list = preserveOriginalFirst.map { [$0] } ?? []
                            for c in safeFinal where !list.contains(c) { list.append(c) }
                            self.activeRewriteReplies = Array(list.prefix(3))
                            self.activeSmartReplies = self.activeRewriteReplies
                        } else {
                            self.activeSmartReplies = Array(safeFinal.prefix(4))
                            self.activeReplyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: self.activeSmartReplies)
                        }
                        if self.activeOverlay == .deluxeHub {
                            self.refreshDeluxeHub()
                        } else if !self.isActivelyComposingOrSelecting {
                            self.weTypeTopBar?.render(.smartReplies(
                                personName: isRewrite ? "润色" : self.currentPersonName,
                                items: self.activeSmartReplies,
                                isRewrite: isRewrite,
                                intimacyScore: isRewrite ? nil : self.currentScore
                            ))
                        }

                    default:
                        let reason = self.classifyFailureReason(rawReason: errMsg ?? "超时")
                        let retryAct: LastFailedGenerationAction = isRewrite
                            ? .rewrite(draft: self.activeRewriteDraft, tone: self.lastSelectedToneHint ?? self.keyboardPrefs.defaultTone)
                            : .quickNext(overrideText: nil)
                        self.presentGenerationFailure(reason: reason, retryAction: retryAct, preserveDraftAndTone: isRewrite)
                    }
                }
            }
        )
    }

    private func requestInlineReplies(
        config: GoutouConfig,
        system: String,
        user: String,
        loadingText: String,
        isRewrite: Bool,
        fallbackSourceText: String,
        updateRelationship: Bool = false
    ) {
        let requestID = UUID()
        let expectedPersonID = currentEffectivePersonID
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        let capturedDraftRev = typingSessionGuard.draftRevision
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = loadingText
        if activeOverlay == .deluxeHub {
            refreshDeluxeHub()
        } else {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.loading(loadingText))
        }

        guard config.chatCompletionsURL != nil else {
            deluxeLoading = false
            let msg = "模型地址格式无效，请检查 Base URL"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            weTypeTopBar?.render(.notice(msg))
            return
        }

        let task = GoutouAIClient.performRaw(
            config: config,
            systemPrompt: system,
            userMessage: user,
            timeoutSeconds: 30
        ) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self,
                      self.smartRequestID == requestID,
                      self.currentEffectivePersonID == expectedPersonID,
                      self.typingSessionGuard.isValidAsyncContext(
                          capturedSessionID: capturedSessionID,
                          capturedDocumentID: capturedDocID,
                          capturedDraftRevision: isRewrite ? capturedDraftRev : nil
                      ),
                      !self.isCurrentContactSuppressed else { return }
                self.deluxeLoading = false

                if let err = error as NSError?, err.code == NSURLErrorCancelled { return }
                if let err = error as NSError? {
                    let reason = self.classifyFailureReason(error: err)
                    let retryAct: LastFailedGenerationAction = isRewrite
                        ? .rewrite(draft: self.activeRewriteDraft, tone: self.lastSelectedToneHint ?? self.keyboardPrefs.defaultTone)
                        : .quickNext(overrideText: nil)
                    self.presentGenerationFailure(reason: reason, retryAction: retryAct, preserveDraftAndTone: isRewrite)
                    return
                }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    let reason = self.classifyFailureReason(statusCode: http.statusCode)
                    let retryAct: LastFailedGenerationAction = isRewrite
                        ? .rewrite(draft: self.activeRewriteDraft, tone: self.lastSelectedToneHint ?? self.keyboardPrefs.defaultTone)
                        : .quickNext(overrideText: nil)
                    self.presentGenerationFailure(reason: reason, retryAction: retryAct, preserveDraftAndTone: isRewrite)
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let firstChoice = choices.first,
                      let msg = firstChoice["message"] as? [String: Any]
                else {
                    let retryAct: LastFailedGenerationAction = isRewrite
                        ? .rewrite(draft: self.activeRewriteDraft, tone: self.lastSelectedToneHint ?? self.keyboardPrefs.defaultTone)
                        : .quickNext(overrideText: nil)
                    self.presentGenerationFailure(reason: "返回格式异常", retryAction: retryAct, preserveDraftAndTone: isRewrite)
                    return
                }
                let finishReason = firstChoice["finish_reason"] as? String

                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                let dict = GoutouAIClient.decodePayload(rawText) ?? GoutouAIClient.lenientFields(in: rawText)
                var replies: [String] = []
                var structuredOptions: [GoutouAgentReplyOption] = []
                if let d = dict {
                    let parsedOpts = GoutouLovePlaybookEngine.parseReplyOptions(from: d)
                    if !parsedOpts.isEmpty {
                        structuredOptions = parsedOpts.compactMap { opt -> GoutouAgentReplyOption? in
                            guard let clean = self.vetKeyboardCandidates([opt.text]).first else { return nil }
                            return GoutouAgentReplyOption(tag: opt.tag, text: clean, expectedReaction: opt.expectedReaction)
                        }
                        replies = structuredOptions.map(\.text)
                    }
                    if replies.isEmpty {
                        if let arr = d["replies"] as? [String] {
                            replies = self.vetKeyboardCandidates(arr)
                        } else if let result = GoutouAIClient.buildResult(fromText: rawText) {
                            replies = self.vetKeyboardCandidates(result.replies)
                        }
                    }
                    if !isRewrite {
                        if let h = (d["headline"] as? String)?.trimmed, !h.isEmpty {
                            self.activeSmartHeadline = h
                        }
                        if let s = (d["subtext"] as? String)?.trimmed, !s.isEmpty {
                            self.activeSmartSubtext = s
                        }
                        if let f = d["follow_ups"] as? [String] {
                            self.activeSmartFollowUps = f.map { $0.trimmed }.filter { !$0.isEmpty }
                        }
                    }
                }
                guard !replies.isEmpty else {
                    let reason = self.classifyFailureReason(finishReason: finishReason, rawReason: finishReason == "length" ? "截断" : "返回格式异常")
                    let retryAct: LastFailedGenerationAction = isRewrite
                        ? .rewrite(draft: self.activeRewriteDraft, tone: self.lastSelectedToneHint ?? self.keyboardPrefs.defaultTone)
                        : .quickNext(overrideText: nil)
                    self.presentGenerationFailure(reason: reason, retryAction: retryAct, preserveDraftAndTone: isRewrite)
                    return
                }

                self.lastFailureReason = nil
                self.lastFailedGenerationAction = nil
                self.deluxeBanner = nil
                if isRewrite {
                    self.activeRewriteReplies = Array(replies.prefix(3))
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else if !self.isActivelyComposingOrSelecting {
                        self.activeSmartReplies = self.activeRewriteReplies
                        self.weTypeTopBar?.render(.smartReplies(
                            personName: "润色",
                            items: self.activeRewriteReplies,
                            isRewrite: true
                        ))
                    }
                } else {
                    if updateRelationship, let dict, GoutouLovePlaybookEngine.score(in: dict) != nil {
                        let curFP: String
                        if let activeMsgs = self.recognizedChat.active?.messages, !activeMsgs.isEmpty {
                            curFP = GoutouLovePlaybookEngine.chatFingerprint(messages: activeMsgs)
                        } else {
                            curFP = GoutouLovePlaybookEngine.chatFingerprint(rawText: fallbackSourceText)
                        }
                        let prevFP = self.activeLovePlaybook?.sourceFingerprint
                            ?? self.scoreOwner.flatMap { GoutouContactScores.readFingerprint(for: $0) }
                        let hasPrior = (self.activeLovePlaybook?.isFromLLM == true) || (prevFP != nil && self.currentScore > 0)
                        let plan = GoutouLovePlaybookEngine.parsePlaybook(
                            from: dict,
                            personName: self.currentPersonName,
                            memories: self.currentMemories,
                            fallbackScore: self.currentScore,
                            previousFingerprint: prevFP,
                            currentFingerprint: curFP,
                            hasPriorLLMScore: hasPrior,
                            priorSelfLearning: self.activeLovePlaybook?.agentPlan?.selfLearning
                        )
                        self.applyPlaybook(plan)
                    }
                    self.activeSmartReplies = Array(replies.prefix(6))
                    self.activeReplyOptions = structuredOptions.isEmpty
                        ? GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: self.activeSmartReplies)
                        : Array(structuredOptions.prefix(6))
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else if self.keyboardPrefs.autoOpenRepliesAfterScan && !self.isPanelVisible && !self.isTypingOrEditingDraft {
                        self.openDeluxeHub(tab: .strategy)
                        return
                    }
                    if !self.isActivelyComposingOrSelecting {
                        self.refreshTopBarAndComposing()
                    }
                }
            }
        }
        smartStripTask = task
    }
}

// MARK: - 微信输入法顶栏回调

extension KeyboardViewController: WeTypeTopBarDelegate {
    func weTypeTopBarDidTapBrandMenu(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(activeOverlay == .quickMenu ? .none : .quickMenu)
    }

    func weTypeTopBarDidTapQuickNext(_ bar: WeTypeTopBarView) {
        hasUnreadSmartReply = false
        setOverlay(.none)
        // 0. 微信/全 App 输入框 `/超级终端` 指令（/code /forge /research /audit /plan /swarm /dag /dream /voice）
        if let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let superCmd = GoutouSuperTerminalParser.parse(rawDraft) {
            runSuperTerminalCommand(superCmd)
            return
        }
        // 0.5 微信输入框 `//自由指令` 直达超级智能体（如 `//怎么自然约她明晚吃火锅`）
        if let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        // 若输入框正写着极速斜杠短令（含自定义技能工坊指令，如 `/催款` `/约 周六看电影`），优先原地变身神句！
        if let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let slash = GoutouSkillStudioStore.matchCustomSlash(rawDraft, in: customSkills) ?? GoutouSlashCommands.parse(rawDraft) {
            runSlashCommand(slash)
            return
        }
        // 若刚通过背面轻点/快捷指令传回了最新识屏结果，立刻上屏展示（含 hold 清空决策）
        if let payload = GoutouSmartBridge.readLatest(allowPasteboard: hasFullAccess),
           GoutouSmartBridge.shouldAccept(payload) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess, userInitiated: true)
            return
        }
        // 若开启了「自动收起键盘识屏」，自动收起键盘并唤起快捷指令识屏
        if keyboardPrefs.shortcutScanEnabled {
            triggerAutoCollapseShortcutScan()
        } else {
            runQuickNextSentence()
        }
    }

    func weTypeTopBarDidLongPressQuickNext(_ bar: WeTypeTopBarView) {
        hasUnreadSmartReply = false
        setOverlay(.none)
        runQuickNextSentence()
    }

    func weTypeTopBarDidTapRewrite(_ bar: WeTypeTopBarView) {
        let rawDraft = textDocumentProxy.documentContextBeforeInput ?? ""
        if let superCmd = GoutouSuperTerminalParser.parse(rawDraft) {
            runSuperTerminalCommand(superCmd)
            return
        }
        if let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if GoutouSpokenIntentEngine.looksLikeSpokenIntent(draft) {
            runSpokenIntentConvert(rawText: draft)
            return
        }
        if let slash = GoutouSkillStudioStore.matchCustomSlash(draft, in: customSkills) ?? GoutouSlashCommands.parse(draft) {
            setOverlay(.none)
            runSlashCommand(slash)
            return
        }
        if !draft.isEmpty {
            // 有草稿时直接打开「🛡️ 体检 & 润色」标签：1 毫秒展示防翻车体检报告，并可一键微人设改写！
            openDeluxeHub(tab: .rewrite)
        } else {
            openDeluxeHub(tab: .strategy)
        }
    }

    func weTypeTopBarDidTapClipboard(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        if activeOverlay == .deluxeHub {
            setOverlay(.none)
        } else {
            openDeluxeHub(tab: .askAgent)
        }
    }

    func weTypeTopBarDidTapWhisperAction(_ bar: WeTypeTopBarView) {
        guard !isCurrentContactSuppressed else { return }
        let cue = activeWhisperCue
        if cue != .silent {
            draftAdvisor.accepted()
            GoutouAgentMetricsStore.shared.recordProactiveAccepted()
        }
        switch cue {
        case .riskAlert(let badge, _, let hint):
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !draft.isEmpty else { return }
            activeRewriteDraft = draft
            let localCloned = GoutouVoiceClonerSubagent.cloneLocally(
                draft: draft,
                tasteRules: tasteMemory.rules,
                toneDNA: toneDNA
            ).clonedDraft
            let safeLocal = vetKeyboardCandidates([localCloned])
            if !safeLocal.isEmpty {
                activeRewriteReplies = safeLocal
            }
            openDeluxeHub(tab: .rewrite)
            deluxeBanner = "\(badge) · 正在秒改高情商安全版…"
            refreshDeluxeHub()
            runInlineDraftRewrite(overrideDraft: draft, overrideTone: hint)

        case .intentTransform(_, let rawIntent):
            activeRewriteDraft = rawIntent
            openDeluxeHub(tab: .rewrite)
            runIntentTransform(rawIntent: rawIntent)

        case .ghostContinue(_, let partial):
            activeRewriteDraft = partial
            openDeluxeHub(tab: .rewrite)
            runGhostContinue(partialDraft: partial)

        case .pendingCapsule(_, let capsule):
            insertSmartBurstReply(capsule.text)
            activePendingCapsule = nil
            GoutouPendingDraftCapsule.clear()
            refreshTopBarAndComposing()

        case .silent:
            break
        }
    }

    func weTypeTopBarDidDismissWhisper(_ bar: WeTypeTopBarView) {
        let rawDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        dismissedWhisperDraft = rawDraft
        draftAdvisor.dismiss()
        GoutouAgentMetricsStore.shared.recordProactiveDismissed()
        let nowSec = Int64(Date().timeIntervalSince1970)
        let shouldOfferMute = topBarArbiter.recordExplicitClose(
            category: "whisper",
            semanticID: "\(currentPersonName)::\(rawDraft.prefix(24))",
            scopeKey: currentPersonName,
            nowSec: nowSec
        )
        if shouldOfferMute {
            deluxeBanner = "少弹这类提醒？可在工作台或设置中静音"
        }
        if case .pendingCapsule = activeWhisperCue {
            activePendingCapsule = nil
            GoutouPendingDraftCapsule.clear()
        }
        activeWhisperCue = .silent
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidSubmitPrivateAgentQuery(_ bar: WeTypeTopBarView) {
        submitPrivateAgentInput()
    }

    func weTypeTopBarDidSubmitPrivateGoal(_ bar: WeTypeTopBarView) {
        submitPrivateGoalInput()
    }

    func weTypeTopBarDidCancelPrivateAgentInput(_ bar: WeTypeTopBarView) {
        isPrivateAgentInputActive = false
        isPrivateGoalInputMode = false
        privateAgentQuery = ""
        refreshTopBarAndComposing()
    }

    private func submitPrivateAgentInput() {
        flushComposing()
        flushFullPinyin()
        let q = privateAgentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let goalMode = isPrivateGoalInputMode
        isPrivateAgentInputActive = false
        isPrivateGoalInputMode = false
        privateAgentQuery = ""
        guard !q.isEmpty else {
            refreshTopBarAndComposing()
            return
        }
        if let superCmd = GoutouSuperTerminalParser.parse(q) {
            runSuperTerminalCommand(superCmd)
            return
        }
        if goalMode || isNaturalLanguageGoalProposal(q) {
            proposePrivateGoal(q)
            return
        }
        // v5.0.21 (3.2/3.6)：连接 PC 私有大脑时，「问军师」托管给 PC 后端（等待 28s > 服务端 20s，带 request_id 去重，失败诚实提示不双发）
        if hasFullAccess, let cfg = config, shouldAskBrainServer(cfg) {
            let draft = effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines)
            askBrainServer(cfg, query: q, draft: draft, loadingText: "军师后端思考中…")
            return
        }
        openDeluxeHub(tab: .askAgent)
        runKeyboardAgentChat(query: q)
    }

    /// 问电脑端军师：候选照常上顶栏，完整回答放进「问军师」对话里
    private func askBrainServer(_ cfg: GoutouConfig, query: String, draft: String, loadingText: String) {
        let contact = activeSmartPersonName ?? activeLiveContacts.first?.contactName ?? ""
        let capturedDocID = typingSessionGuard.documentID
        weTypeTopBar?.render(.loading(loadingText))
        Task { [weak self] in
            let res = await GoutouSovereignBrainClient.askLiveBrainDetailed(
                config: cfg,
                contactName: contact,
                query: query,
                draft: draft,
                requestID: UUID().uuidString,
                timeoutSeconds: 28.0
            )
            await MainActor.run {
                guard let self else { return }
                guard let snap = res.snapshot, let thread = snap.activeThread, !thread.replies.isEmpty else {
                    let reason = res.errorReason ?? (res.snapshot?.llmConfigured == false ? "没配模型" : "超时")
                    self.presentGenerationFailure(
                        reason: reason,
                        retryAction: .askBrain(query: query, draft: draft),
                        preserveDraftAndTone: !draft.isEmpty
                    )
                    return
                }
                self.lastFailureReason = nil
                self.lastFailedGenerationAction = nil
                self.applyLiveInboxSnapshot(snap, userInitiatedSwitch: true, capturedDocumentID: capturedDocID)
                self.showBrainAnswer(thread, query: query, capturedDocumentID: capturedDocID)
            }
        }
    }

    /// 等回答时用户已经换了输入框或正在打字，就不弹面板打断，只留顶栏候选
    private func showBrainAnswer(_ thread: GoutouLiveThreadPayload, query: String, capturedDocumentID: UUID?) {
        guard !thread.answer.isEmpty, !query.isEmpty,
              effectiveDocumentID == capturedDocumentID,
              !isActivelyComposingOrSelecting else { return }
        activeAgentChatMessages.append(GoutouKeyboardAgentMessage(isUser: true, text: query))
        activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
            isUser: false,
            text: thread.answer,
            suggestedLines: thread.replies
        ))
        activeAgentChatMessages = Array(activeAgentChatMessages.suffix(12))
        agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
        deluxeBanner = nil
        openDeluxeHub(tab: .askAgent)
    }

    private func submitPrivateGoalInput() {
        flushComposing()
        flushFullPinyin()
        let q = privateAgentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        isPrivateAgentInputActive = false
        isPrivateGoalInputMode = false
        privateAgentQuery = ""
        guard !q.isEmpty else {
            refreshTopBarAndComposing()
            return
        }
        proposePrivateGoal(q)
    }

    // MARK: - v5.0.3 键盘私密跟进目标生命周期 & 本地动态决策（零模型/零联网/零宿主泄漏）

    private func isNaturalLanguageGoalProposal(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return false }
        let explicitMarkers = [
            "帮我跟进", "跟进一下", "跟进这", "把这事跟", "把这件事跟", "跟到底",
            "替我盯着", "帮我盯着", "帮我盯一下", "定个目标", "设个目标", "跟进目标",
            "不想让她再操心", "不想让他再操心", "帮我持续跟", "帮我把"
        ]
        if explicitMarkers.contains(where: { trimmed.contains($0) }) {
            return true
        }
        let hasFollowVerb = trimmed.contains("跟进") || trimmed.contains("盯住")
        let planNouns = ["饭", "约", "周", "明", "店", "展", "电影", "见面", "计划", "安排", "咖啡"]
        return hasFollowVerb && planNouns.contains(where: { trimmed.contains($0) })
    }

    private func proposePrivateGoal(_ rawGoal: String) {
        let text = rawGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            refreshTopBarAndComposing()
            return
        }
        let targetID = boundGoalPersonID ?? activeProfileID
        if boundGoalPersonID != targetID {
            boundGoalPersonID = targetID
            goalSession.bind(targetID)
        }
        // 以用户此刻主动交代为准，清除悬空的未确认剪贴板身份
        pendingUntrustedPersonID = nil
        pendingUntrustedPersonName = nil
        pendingUntrustedSignal = nil

        goalSession.propose(text)
        lastAuthorizedGoalAction = nil
        deluxeBanner = "先帮你草拟成跟进卡了，核对一下点「接受」就记稳（仅留键盘本地，不发模型也不进微信）。"
        openDeluxeHub(tab: .askAgent)
        refreshTopBarAndComposing()
    }

    private func handleGoalAction(_ action: GTGoalAction) {
        guard boundGoalPersonID != nil else { return }
        goalSession.perform(action)
        lastAuthorizedGoalAction = action
        switch action {
        case .stop:
            if let pid = boundGoalPersonID {
                stoppedUnboundPersonIDs.insert(pid)
            }
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(reason: "已按你的决定停止跟进与出句，你仍可以正常手动打字。")
            deluxeBanner = "已停手，未发段、预演、待发和候选都已清空。"
        case .forget:
            if let pid = boundGoalPersonID {
                stoppedUnboundPersonIDs.remove(pid)
            }
            isContactBlockedByStopBoundary = goalSession.suppressReplies
            activeAgentSignal = nil
            lastObservedSignalToken = nil
            ephemeralSignalScore = nil
            ephemeralSignalScorePersonID = nil
            deluxeBanner = "已忘掉这件事，不留痕迹。"
        case .pause:
            deluxeBanner = "先暂停跟进，想恢复随时点「继续」。"
        case .resume:
            isContactBlockedByStopBoundary = goalSession.suppressReplies
            deluxeBanner = "已恢复跟进，继续替你留意。"
        case .done:
            if let pid = boundGoalPersonID {
                stoppedUnboundPersonIDs.remove(pid)
            }
            isContactBlockedByStopBoundary = goalSession.suppressReplies
            deluxeBanner = "太好了，这件事标记为办完啦。"
        case .undo:
            if !goalSession.suppressReplies, let pid = boundGoalPersonID {
                stoppedUnboundPersonIDs.remove(pid)
            }
            isContactBlockedByStopBoundary = goalSession.suppressReplies
            deluxeBanner = "已撤销上一步。"
        case .accept:
            isContactBlockedByStopBoundary = goalSession.suppressReplies
            if isContactBlockedByStopBoundary {
                if let pid = boundGoalPersonID {
                    stoppedUnboundPersonIDs.insert(pid)
                }
                clearAllSuggestionsAndCandidatesForStop(reason: "已确认停止联系，未发段、预演和候选都已清空。")
                deluxeBanner = "已确认停联，所有候选入口已收起。"
            } else {
                deluxeBanner = "记稳了，后面有动静我再提醒你。"
            }
        }
        refreshDeluxeHub()
        refreshTopBarAndComposing()
    }

    private func confirmPendingGoalIdentity() {
        guard let pid = pendingUntrustedPersonID else { return }
        let name = pendingUntrustedPersonName
        let pendingSig = pendingUntrustedSignal
        let pendingIns = pendingUntrustedInsight
        let pendingExp = pendingUntrustedExpiresAt
        pendingUntrustedPersonID = nil
        pendingUntrustedPersonName = nil
        pendingUntrustedSignal = nil
        pendingUntrustedInsight = nil
        pendingUntrustedExpiresAt = nil

        boundGoalPersonID = pid
        bridgePersonID = pid
        if let name, !name.isEmpty {
            activeSmartPersonName = name
        }
        isLiveContactLocked = true
        goalSession.bind(pid)
        currentContactLocalMemories = loadLocalPersonMemories(for: pid.uuidString)
        activeAgentChatMessages = agentChatStore.load(for: pid.uuidString)
        if let sig = pendingSig {
            activeAgentSignal = sig
            lastObservedSignalToken = sig.token
            goalSession.observe(sig)
            draftAdvisor.update(sig, for: pid, expiresAt: pendingExp, now: Date())
            if sig.reliable, let score = sig.score, (0...100).contains(score) {
                // 不可信剪贴板来源分数仅做当前会话临时展示，严禁落盘！
                ephemeralSignalScore = score
                ephemeralSignalScorePersonID = pid
            }
            if (sig.kind == .stop && sig.reliable) || goalSession.suppressReplies {
                stoppedUnboundPersonIDs.insert(pid)
                isContactBlockedByStopBoundary = true
                clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，已清空候选与待发。")
            }
        } else if goalSession.suppressReplies || stoppedUnboundPersonIDs.contains(pid) {
            isContactBlockedByStopBoundary = true
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已清空候选与待发。")
        }
        if !isCurrentContactSuppressed, let ins = pendingIns, ins.isSubstantive {
            activeAgentInsight = ins
            reflectionAcknowledged = false
            if !ins.constraints.isEmpty {
                _ = keyboardConstraintLedger.upsert(ins.constraints, for: pid.uuidString)
            }
            draftAdvisor.updateInsight(ins, for: pid, expiresAt: pendingExp, now: Date())
        }
        refreshContextLexiconBooster()
        deluxeBanner = nil
        refreshDeluxeHub()
        refreshTopBarAndComposing()
    }

    private func dismissPendingGoalIdentity() {
        pendingUntrustedPersonID = nil
        pendingUntrustedPersonName = nil
        pendingUntrustedSignal = nil
        pendingUntrustedInsight = nil
        pendingUntrustedExpiresAt = nil
        ephemeralSignalScore = nil
        ephemeralSignalScorePersonID = nil
        deluxeBanner = "已忽略本次剪贴板身份关联，私密跟进未改动。"
        refreshDeluxeHub()
        refreshTopBarAndComposing()
    }

    /// 明确停联 / 拒绝联系后的全量清空：清掉未发段、两步预演、对抗模拟、待发胶囊、在途请求和全部候选入口，仅保留手动打字。
    private func clearAllSuggestionsAndCandidatesForStop(reason: String) {
        smartRequestID = UUID()
        smartStripTask?.cancel()
        smartStripTask = nil
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        deluxeLoading = false
        pendingBurstQueue = []
        draftPartLedger.clearAllSuggestionsAndQueue()
        activeSmartReplies = []
        activeReplyOptions = []
        activeRewriteReplies = []
        activeSmartFollowUps = []
        activeTwoStepPreview = nil
        activeSimulationReport = nil
        activeAgentInsight = nil
        reflectionAcknowledged = false
        activePendingCapsule = nil
        GoutouPendingDraftCapsule.clear()
        activeWhisperCue = .silent
        draftAdvisor.invalidate()
        hasUnreadSmartReply = false
        draftLengthBeforeRewrite = 0
        activeSmartHeadline = reason
        activePitfallWarning = "已停止对外出句与待发提醒，保留正常手动输入。"
    }

    /// 依据本轮已核实语义信号与用户已确认目标状态生成本地规则提示与在线动作边界（v5.0.21 3.2：彻底删除写死假 AI 回复，仅留本地规则提示）：
    /// 绝不引用或拼接任何私密目标原文、私密原因或 GTGoalCard 原文！
    private func buildDynamicGoalDecision() -> (note: String?, abstractPromptBound: String?) {
        guard !isCurrentContactSuppressed else { return (nil, nil) }
        if let card = currentGoalCard, card.actions.contains(.resume) {
            return (nil, nil)
        }
        if lastAuthorizedGoalAction == .pause {
            return (nil, nil)
        }
        if lastAuthorizedGoalAction == .done {
            return ("这件事已办完，按平时自然轻松聊就行。", nil)
        }

        if let reflection = activeAgentInsight?.selfReflection, !reflectionAcknowledged {
            return (
                "🪞 自省提示：\(reflection.adjustmentHint)",
                "【本轮动作边界】收回连续降温策略，使用自然带温度的真实短句回应，不端着也不讨好。"
            )
        }

        if let sig = activeAgentSignal {
            if !sig.reliable {
                return (
                    "这轮信息还不够稳，先温和轻接或观望，别替对方拍板。",
                    "【本轮动作边界】当前信号可靠度不足，回复保持温和中性，不擅自拍板推进。"
                )
            }
            switch sig.kind {
            case .changePlace:
                return (
                    "对方想换个地方，原定时间照旧；围绕换店沟通，别重新翻时间。",
                    "【本轮动作边界】对方倾向更换地点，保留原定时间，不追问不施压，严禁编造未挑好的具体餐厅。"
                )
            case .reschedule:
                return (
                    "对方需要改期，先自然接住给台阶，别当成已经约妥，留好下次敲时间的余地。",
                    "【本轮动作边界】对方需要改期，当前时间尚未敲定，回复保持松弛给台阶，不催促不默认已约好。"
                )
            case .declinePlan:
                return (
                    "对方婉拒了这次安排，体面收口留余地，不追问原因也不硬推。",
                    "【本轮动作边界】对方婉拒了本次安排，体面给台阶轻松收口，不追问原因不施压。"
                )
            case .confirm:
                return (
                    "对方已经点头确认，简短利落接住收尾就行，不用重复确认或画蛇添足。",
                    "【本轮动作边界】对方已确认当前安排，简短利落接住并收尾，不重复发问不画蛇添足。"
                )
            case .unclear:
                return (
                    "这轮意思还不太明朗，先温和轻接或观望，别擅自替对方拍板。",
                    "【本轮动作边界】本轮语义尚不明确，回复保持温和中性，不擅自推进或替对方拍板。"
                )
            case .stop:
                return (nil, nil)
            case .none:
                break
            }
        }

        if let card = currentGoalCard, !card.actions.contains(.accept), !card.actions.contains(.resume) {
            return (
                "跟进稳步推进中：保持松弛省心，不催促、不查户口。",
                "【本轮动作边界】保持低压力自然推进，替对方省心，不催促不查户口。"
            )
        }
        return (nil, nil)
    }

    /// 返回给在线提示词使用的纯抽象动作边界（严格枚举常量，绝不含任何私密目标、原因或卡片原文）。
    func buildAbstractGoalSteeringDirective() -> String {
        buildDynamicGoalDecision().abstractPromptBound ?? ""
    }

    /// v5.0.21 (3.2)：无模型时绝不伪造任何 AI 候选！仅展示明确标注「本地提示（非 AI 生成）」的规则建议 + 诚实失败重试提示。
    private func applyGroundedOfflineDecision(sourceText: String) {
        let decision = buildDynamicGoalDecision()
        activeSmartReplies = []
        activeReplyOptions = []
        activeSmartFollowUps = []
        activeSmartGuides = ["本地规则提示（非 AI 生成）"]
        if let note = decision.note, !note.isEmpty {
            activeSmartHeadline = "本地提示（非 AI 生成）：\(note)"
            activeSmartSubtext = "未配置可用模型，未生成 AI 候选"
            activeTimingAdvice = note
        } else {
            activeSmartHeadline = "本地提示（非 AI 生成）：当前未配置 AI 模型"
            activeSmartSubtext = "配置模型后即可生成真实 AI 候选"
            activeTimingAdvice = GoutouPreSendGuard.timingAdvice(forIncoming: sourceText)
        }
        presentGenerationFailure(reason: "没配模型", retryAction: .quickNext(overrideText: nil))
    }

    // MARK: - v5.0.2 键盘原生 AI Agent 引擎（B3 本轮临时微调 + SSE 流式首句 + 两步自博弈预演 + 私密问军师）

    private func runVibeSteer(_ steer: GoutouVibeSteer) {
        // v5.0.2 (B3)：单次点按仅写入本轮 ephemeral_tweak，绝不直接改写永久品味规则！
        scopedFeedback.triggerEphemeralSteer(steer.rawValue, turnID: turnContext.turnID.uuidString)
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，建议停手别再发。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            refreshDeluxeHub()
            return
        }
        guard hasFullAccess, let cfg = config, cfg.isReady else {
            deluxeBanner = "仅本轮生效，未改默认习惯（请先配好本机模型并开启完全访问）"
            refreshDeluxeHub()
            return
        }
        let ctx = activePublicSnapshot ?? latestAvailableContext().text
        let abstractBound = buildAbstractGoalSteeringDirective()
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let combinedBounds = [steer.steeringDirective, abstractBound, constraintBlock]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let prompts = GoutouAIClient.buildCandidateStreamPrompts(
            scopedVisibleEvidence: ctx,
            verifiedSentState: draftPartLedger.verifiedSentTexts.joined(separator: " / "),
            approvedAbstractBounds: combinedBounds,
            ephemeralTweak: steer.chipTitle,
            requestedDraft: "",
            requestMode: "user_requested"
        )
        activeTwoStepPreview = nil
        runDirectCandidateStream(
            config: cfg,
            systemPrompt: prompts.system,
            userMessage: prompts.user,
            loadingText: "仅本轮生效，未改默认习惯 · 正在\(steer.chipTitle)…",
            isRewrite: false
        )
    }

    private func runTwoStepPreview(candidate: String) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已暂停两步预演。")
            deluxeBanner = "对方已明确拒绝联系，建议停手别再发。"
            refreshDeluxeHub()
            return
        }
        guard hasFullAccess, let cfg = config, cfg.isReady else {
            deluxeBanner = "请先配置大模型接口并开启完全访问"
            refreshDeluxeHub()
            return
        }
        let ctx = latestAvailableContext().text
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let system = """
        你是「狗头军师 · 两步自博弈推演引擎」。
        请先 1:1 真实扮演对方「\(currentPersonName)」看到候选句后的第一反应，再站在顶级军师视角给出：如果她这样回，第二步你应该怎么接（以及如果原候选句不够狠，给出更好的精修版）。
        \(constraintBlock)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        只返回严格 JSON：
        {"predicted_reply":"她最可能发的微信原话","inner_monologue":"≤30字她内心真实OS","attraction_delta":整数(-5到+5),"verdict":"🟢高胜率推荐|🟡稳健可用|🔴易掉价建议换精修版","your_next_move":"她回完后你的下一步杀招原话","upgraded_reply":"若原句可更强则给精修版，否则留空"}
        """
        let user = """
        对象：\(currentPersonName)（当前亲密度 \(currentScore)°）
        记忆：\(currentMemories.prefix(8).joined(separator: "；"))
        聊天上下文：\(ctx)
        准备发出的候选句：「\(candidate)」
        """
        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "⚔️ 正在自博弈预演她看到这句的真实反应与第二步连招…"
        refreshDeluxeHub()

        smartStripTask = GoutouAIClient.performRaw(
            config: cfg,
            systemPrompt: system,
            userMessage: user,
            temperature: 0.45,
            timeoutSeconds: 28
        ) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "两步预演失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else {
                    self.deluxeBanner = "未能解析预演结果"
                    self.refreshDeluxeHub()
                    return
                }
                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                if let dict = GoutouAIClient.decodePayload(rawText),
                   var preview = GoutouTwoStepPreview.parse(from: dict, candidate: candidate) {
                    let activeConstraints = self.activeMergedHardConstraints()
                    if !preview.upgradedCandidate.isEmpty,
                       GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: preview.upgradedCandidate, constraints: activeConstraints) != nil {
                        GoutouAgentMetricsStore.shared.recordHardConstraintBlocked()
                        preview.upgradedCandidate = ""
                    }
                    self.activeTwoStepPreview = preview
                    self.deluxeBanner = nil
                } else {
                    self.deluxeBanner = "未能解析预演 JSON，请重试"
                }
                self.refreshDeluxeHub()
            }
        }
    }

    private func runGhostContinue(partialDraft: String) {
        guard hasFullAccess, let cfg = config, cfg.isReady else {
            deluxeBanner = "请先配置大模型接口并开启完全访问"
            refreshDeluxeHub()
            return
        }
        let ctx = latestAvailableContext().text
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let system = """
        你是「狗头军师 · 半句无缝续写助手」。用户已经在微信输入框打了前半句，请**保留并顺着用户的前半句**无缝补完后半句，自然埋钩或制造幽默/暧昧张力，输出 3 个完整成句版本（零 AI 味，短口语）。
        \(constraintBlock)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        只返回严格 JSON：{"replies":["完整句1","完整句2","完整句3"]}
        """
        let user = "对象：\(currentPersonName)\n聊天背景：\(ctx)\n用户已打的前半句：「\(partialDraft)」"
        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "✨ 正在顺着「\(String(partialDraft.prefix(12)))…」无缝续写…"
        refreshDeluxeHub()
        smartStripTask = GoutouAIClient.performRaw(config: cfg, systemPrompt: system, userMessage: user, temperature: 0.55, timeoutSeconds: 25) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self,
                      self.smartRequestID == requestID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID) else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "续写失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                if let data,
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = root["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any] {
                    let raw = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                    if let dict = GoutouAIClient.decodePayload(raw), let arr = dict["replies"] as? [String] {
                        self.activeRewriteReplies = Array(self.vetKeyboardCandidates(arr).prefix(3))
                        self.deluxeBanner = self.activeRewriteReplies.isEmpty ? "未能生成安全续写（已自动避开硬约束）" : "✨ 点一下直接替换成完整句"
                        self.refreshDeluxeHub()
                        return
                    }
                }
                self.deluxeBanner = "续写解析失败，请重试"
                self.refreshDeluxeHub()
            }
        }
    }

    private func runIntentTransform(rawIntent: String) {
        guard hasFullAccess, let cfg = config, cfg.isReady else {
            deluxeBanner = "请先配置大模型接口并开启完全访问"
            refreshDeluxeHub()
            return
        }
        let ctx = latestAvailableContext().text
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(activeMergedHardConstraints())
        let system = """
        你是「狗头军师 · 想法直变微信原话引擎」。用户在输入框写的是他的【真实内心想法/大白话诉求】（不能直接发给对方！）。
        请直接替他转化成 3 条完全像真人随口发微信、零 AI 味、自然得体的成品原话。
        \(constraintBlock)
        \(selfProfile.promptBlock())
        \(tasteMemory.promptBlock())
        \(toneDNA.promptInjectionBlock(forContext: rawIntent, multiBubbleEnabled: false))
        只返回严格 JSON：{"replies":["成品微信1","成品微信2","成品微信3"]}
        """
        let user = "对象：\(currentPersonName)（\(currentScore)°）\n聊天上下文：\(ctx)\n用户的真实想法：「\(rawIntent)」"
        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "🧠 正在把你的想法变成 3 条微信原话…"
        refreshDeluxeHub()
        smartStripTask = GoutouAIClient.performRaw(config: cfg, systemPrompt: system, userMessage: user, temperature: 0.5, timeoutSeconds: 25) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self,
                      self.smartRequestID == requestID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID) else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "转化失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                if let data,
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = root["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any] {
                    let raw = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                    if let dict = GoutouAIClient.decodePayload(raw), let arr = dict["replies"] as? [String] {
                        self.activeRewriteReplies = Array(self.vetKeyboardCandidates(arr).prefix(3))
                        self.deluxeBanner = self.activeRewriteReplies.isEmpty ? "未能生成安全转化（已自动避开硬约束）" : "🧠 点一下直接替换掉输入框想法"
                        self.refreshDeluxeHub()
                        return
                    }
                }
                self.deluxeBanner = "转化解析失败，请重试"
                self.refreshDeluxeHub()
            }
        }
    }

    private func runKeyboardAgentChat(query rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        // 私密自然语言跟进目标在本地直接建卡，绝不送往模型或联网检索！
        if isNaturalLanguageGoalProposal(query) {
            proposePrivateGoal(query)
            return
        }
        activeAgentChatMessages.append(GoutouKeyboardAgentMessage(isUser: true, text: query))
        if activeAgentChatMessages.count > 16 {
            activeAgentChatMessages = Array(activeAgentChatMessages.suffix(16))
        }

        // 支持直接在键盘说「记住…」即时写入按人持久记忆 + 动态硬约束 + App Group 回流，0 延迟全出口生效！
        if query.hasPrefix("记住") || query.hasPrefix("记一下") {
            let content = query
                .replacingOccurrences(of: "记一下", with: "")
                .replacingOccurrences(of: "记住", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ：:，,。"))
            if content.count >= 2 {
                var extractedConstraint: GTPlanConstraintSummary? = nil
                if content.hasPrefix("我") {
                    selfProfile.recentLifeStatus = selfProfile.recentLifeStatus.isEmpty ? content : "\(selfProfile.recentLifeStatus)；\(content)"
                    selfProfile.save()
                } else {
                    let personKey = currentStoragePersonKey()
                    appendLocalPersonMemory(content, for: personKey)
                    if activeSmartPersonName == nil {
                        _ = try? GoutouMemoryRepository.addMemory(content: content, personID: activeProfileID, sourceType: .manual)
                        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
                    }
                    if let dyn = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: content) {
                        extractedConstraint = dyn
                        _ = keyboardConstraintLedger.upsert([dyn], for: personKey)
                    }
                    if let pid = currentEffectivePersonID {
                        _ = workspaceForAgent.patchDossier(
                            personID: pid,
                            fallbackName: currentPersonName,
                            reason: "微信键盘快捷记住",
                            addFacts: [content],
                            addConstraints: extractedConstraint.map { [$0] } ?? []
                        )
                    }
                    refreshContextLexiconBooster()
                    _ = GoutouAppGroupDeltaBridge.appendDelta(GoutouKeyboardSyncDelta(
                        personID: currentEffectivePersonID,
                        personName: currentPersonName,
                        addedMemories: [content],
                        addedConstraints: extractedConstraint.map { [$0] } ?? []
                    ))
                }
                let constraintNote = extractedConstraint.map { "（已同步启用硬约束防撞车：🔒 \($0.label)）" } ?? ""
                activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                    isUser: false,
                    text: "✅ 已立刻记进「\(currentPersonName)」活体档案：「\(content)」\(constraintNote)，接下来全键盘出句与护航都会自动避坑（支持一键撤回）！",
                    dossierUpdated: true
                ))
                agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
                deluxeBanner = nil
                refreshDeluxeHub()
                return
            }
        }

        let ctx = latestAvailableContext().text
        let abstractGoalStage: String? = {
            guard let card = currentGoalCard else { return nil }
            if card.actions.contains(.accept) { return "有待确认目标变动" }
            if card.actions.contains(.resume) { return "跟进已暂停" }
            return "有活跃跟进目标"
        }()
        let persistedConstraints = activeMergedHardConstraints()
        let effectiveInsightForReAct: GTAgentInsightCapsule? = {
            guard !isCurrentContactSuppressed else { return nil }
            if let ins = activeAgentInsight {
                return GTAgentInsightCapsule(
                    subtextIntent: ins.subtextIntent,
                    subtextOneLiner: ins.subtextOneLiner,
                    constraints: persistedConstraints,
                    thirdWay: ins.thirdWay,
                    selfReflection: reflectionAcknowledged ? nil : ins.selfReflection,
                    sharedMemoryHook: ins.sharedMemoryHook,
                    generatedAt: ins.generatedAt
                )
            }
            guard !persistedConstraints.isEmpty else { return nil }
            return GTAgentInsightCapsule(constraints: persistedConstraints)
        }()
        let reactInput = GTKeyboardReActInput(
            query: query,
            personID: currentEffectivePersonID,
            personName: currentPersonName,
            isSuppressed: isCurrentContactSuppressed,
            currentScore: currentScore,
            publicContext: ctx,
            memories: currentMemories,
            sharedExperiences: [],
            insight: effectiveInsightForReAct,
            activeSignal: activeAgentSignal,
            goalStageSummary: abstractGoalStage,
            city: selfProfile.city,
            tasteRules: tasteMemory.rules,
            selfProfileBlock: selfProfile.promptBlock(),
            enableWebSearch: hasFullAccess && (config?.liveWebSearchEnabled ?? false),
            isGroupChat: false
        )

        // v5.0.21 (3.2)：停联或未配置模型时绝不用写死句冒充 AI 候选、绝不伪造孪生分数！
        guard !isCurrentContactSuppressed, hasFullAccess, let cfg = config, cfg.isReady else {
            let offlineOut = GoutouKeyboardReActEngine.runOffline(input: reactInput)
            let reason = isCurrentContactSuppressed ? "停联保护" : (!hasFullAccess ? "未开完全访问" : "没配模型")
            let answerText = isCurrentContactSuppressed
                ? offlineOut.answer
                : (offlineOut.answer.contains("本地提示") ? offlineOut.answer : "本地提示（非 AI 生成）：没生成出来 · 点重试（\(reason)）")
            activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                isUser: false,
                text: answerText,
                suggestedLines: [],
                worldContextNote: nil,
                reasoningTrace: offlineOut.trace.map { "[\($0.tool.displayTitle)] \($0.summary)" },
                sandboxBranches: nil,
                suggestedGoal: isCurrentContactSuppressed ? nil : offlineOut.suggestedGoal,
                twinVerdict: nil
            ))
            if activeAgentChatMessages.count > 12 {
                activeAgentChatMessages = Array(activeAgentChatMessages.suffix(12))
            }
            agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
            deluxeBanner = isCurrentContactSuppressed ? "对方已明确拒绝联系，建议停手别再发。" : "没生成出来 · 点重试（\(reason)）"
            refreshDeluxeHub()
            return
        }

        // v5.0.6 在线真正多轮 OpenAI Function-Calling 自主智能体（Goutou Code Harness + 实时流式工具轨迹！）
        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        activeHarnessTask?.cancel()
        activeLiveHarnessTrace = [
            GoutouHarnessTraceItem(
                toolName: "init",
                displayTitle: "GoutouCode",
                detail: "启动多轮自主工具循环（10 工具 + 双子智能体）…",
                status: .running,
                hop: 1
            )
        ]
        deluxeLoading = true
        deluxeBanner = "🧠 Goutou Code 自主调度工具链思考中…"
        refreshDeluxeHub()

        let harnessInput = GoutouHarnessInput(
            query: query,
            personID: currentEffectivePersonID,
            personName: currentPersonName,
            isSuppressed: isCurrentContactSuppressed,
            currentScore: currentScore,
            sceneHint: nil,
            publicContext: ctx,
            memories: currentMemories,
            constraints: persistedConstraints,
            insight: effectiveInsightForReAct,
            activeSignal: activeAgentSignal,
            selfProfile: selfProfile,
            tasteRules: tasteMemory.rules,
            toneDNA: toneDNA,
            recentChatTurns: activeAgentChatMessages,
            enableWebSearch: hasFullAccess && cfg.liveWebSearchEnabled,
            webSearchProvider: cfg.webSearchProvider,
            webSearchAPIKey: cfg.webSearchAPIKey,
            workspace: workspaceForAgent,
            maxHops: 5
        )

        activeHarnessTask = Task { [weak self] in
            let result = await GoutouAgentHarness.runOnline(
                config: cfg,
                input: harnessInput,
                onStepUpdate: { step in
                    DispatchQueue.main.async {
                        guard let self, self.smartRequestID == requestID else { return }
                        if let idx = self.activeLiveHarnessTrace.firstIndex(where: { $0.toolName == step.toolName && $0.hop == step.hop && $0.status == .running }) {
                            self.activeLiveHarnessTrace[idx] = step
                        } else {
                            self.activeLiveHarnessTrace.append(step)
                        }
                        self.deluxeBanner = "⚡ \(step.compactLine)"
                        self.refreshDeluxeHub()
                    }
                }
            )
            await MainActor.run {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                self.activeLiveHarnessTrace = []
                self.deluxeBanner = nil
                if result.filteredUnsafeCount > 0 {
                    GoutouAgentMetricsStore.shared.recordHardConstraintBlocked(count: result.filteredUnsafeCount)
                }
                if result.dossierUpdated {
                    self.refreshContextLexiconBooster()
                }
                let traceTexts = result.trace.map { "[\($0.displayTitle)] \($0.detail)" }
                let cleanLines = self.vetKeyboardCandidates(result.suggestedLines)
                let topTwinNote: String? = result.replyCards.first.flatMap { card in
                    guard let v = card.twinVerdict, !v.isEmpty else { return nil }
                    let pred = card.twinPredictedReply.map { " · 预计回「\($0)」" } ?? ""
                    return "\(v)\(pred)"
                }
                let loopNote = result.scheduledLoop.map { "\($0.title)（\($0.countdownLabel())）" }
                self.activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                    isUser: false,
                    text: result.answer,
                    suggestedLines: self.isCurrentContactSuppressed ? [] : Array(cleanLines.prefix(3)),
                    worldContextNote: result.worldContextNote,
                    reasoningTrace: traceTexts,
                    sandboxBranches: self.isCurrentContactSuppressed ? nil : (result.sandboxBranches.isEmpty ? nil : result.sandboxBranches),
                    suggestedGoal: self.isCurrentContactSuppressed ? nil : result.suggestedGoal,
                    twinVerdict: topTwinNote,
                    dossierUpdated: result.dossierUpdated,
                    scheduledLoopTitle: loopNote
                ))
                if self.activeAgentChatMessages.count > 12 {
                    self.activeAgentChatMessages = Array(self.activeAgentChatMessages.suffix(12))
                }
                self.agentChatStore.save(self.activeAgentChatMessages, for: self.currentStoragePersonKey())
                self.refreshDeluxeHub()
            }
        }
    }

    private func runReActSelfHealHop2(
        config cfg: GoutouConfig,
        requestID: UUID,
        reactInput: GTKeyboardReActInput,
        localExec: GTKeyboardReActLocalExecution,
        hop1Output: GTKeyboardReActOutput
    ) {
        deluxeBanner = "🛡️ 拦截到踩雷候选，正在自动自愈重思避坑版…"
        refreshDeluxeHub()
        let healPrompts = GoutouKeyboardReActEngine.buildSelfHealPrompts(
            input: reactInput,
            localExecution: localExec,
            blockedReasons: hop1Output.blockedReasons
        )
        smartStripTask = GoutouAIClient.performRaw(
            config: cfg,
            systemPrompt: healPrompts.system,
            userMessage: healPrompts.user,
            temperature: 0.38,
            timeoutSeconds: 15
        ) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                self.deluxeBanner = nil
                if err == nil,
                   let data,
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = root["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any] {
                    let raw = GoutouAIClient.extractText(from: msg)
                    let healed = GoutouKeyboardReActEngine.parseAndVetOnlineOutput(
                        rawText: raw,
                        input: reactInput,
                        localExecution: localExec
                    )
                    if !healed.suggestedLines.isEmpty {
                        GoutouAgentMetricsStore.shared.recordReactSelfHeal(succeeded: true)
                        var mergedTrace = hop1Output.trace
                        mergedTrace.append(GTReActTraceStep(
                            tool: .auditAndVetReply,
                            summary: "Hop-2 自愈重思通过：安全放行 \(healed.suggestedLines.count) 条",
                            succeeded: true
                        ))
                        let combined = GTKeyboardReActOutput(
                            answer: healed.answer,
                            trace: mergedTrace,
                            suggestedLines: healed.suggestedLines,
                            thirdWay: healed.thirdWay,
                            selfReflection: healed.selfReflection,
                            worldContextNote: healed.worldContextNote,
                            suggestedGoal: healed.suggestedGoal,
                            sandboxBranches: healed.sandboxBranches.isEmpty ? hop1Output.sandboxBranches : healed.sandboxBranches,
                            filteredUnsafeCount: hop1Output.filteredUnsafeCount + healed.filteredUnsafeCount,
                            blockedReasons: healed.blockedReasons
                        )
                        self.appendReActResult(combined)
                        return
                    }
                }
                GoutouAgentMetricsStore.shared.recordReactSelfHeal(succeeded: false)
                let safeOffline = GoutouKeyboardReActEngine.runOffline(input: reactInput)
                var mergedTrace = hop1Output.trace
                mergedTrace.append(GTReActTraceStep(
                    tool: .auditAndVetReply,
                    summary: "Hop-2 兜底：切用本地零雷区合规原话",
                    succeeded: true
                ))
                let combined = GTKeyboardReActOutput(
                    answer: hop1Output.answer,
                    trace: mergedTrace,
                    suggestedLines: safeOffline.suggestedLines,
                    thirdWay: hop1Output.thirdWay,
                    selfReflection: hop1Output.selfReflection,
                    worldContextNote: hop1Output.worldContextNote,
                    suggestedGoal: hop1Output.suggestedGoal,
                    sandboxBranches: hop1Output.sandboxBranches.isEmpty ? safeOffline.sandboxBranches : hop1Output.sandboxBranches,
                    filteredUnsafeCount: hop1Output.filteredUnsafeCount
                )
                self.appendReActResult(combined)
            }
        }
    }

    private func appendReActResult(_ output: GTKeyboardReActOutput, prefixNote: String? = nil) {
        let finalText = prefixNote.map { "\($0)\n\(output.answer)" } ?? output.answer
        let traceTexts = output.trace.map { "[\($0.tool.displayTitle)] \($0.summary)" }
        let cleanLines = sanitizeSmartReplies(output.suggestedLines)
        activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
            isUser: false,
            text: finalText,
            suggestedLines: isCurrentContactSuppressed ? [] : Array(cleanLines.prefix(3)),
            worldContextNote: output.worldContextNote,
            reasoningTrace: traceTexts,
            sandboxBranches: isCurrentContactSuppressed ? nil : (output.sandboxBranches.isEmpty ? nil : output.sandboxBranches),
            suggestedGoal: isCurrentContactSuppressed ? nil : output.suggestedGoal
        ))
        if activeAgentChatMessages.count > 12 {
            activeAgentChatMessages = Array(activeAgentChatMessages.suffix(12))
        }
        agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
        deluxeBanner = nil
        refreshDeluxeHub()
    }

    func weTypeTopBarDidTapEmoji(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(activeOverlay == .emoji ? .none : .emoji)
    }

    func weTypeTopBarDidTapLayoutSwitch(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(.none)
        switch mode {
        case .chineseNineKey:
            switchToMode(.chineseFullPinyin)
        case .chineseFullPinyin:
            switchToMode(.englishQWERTY)
        case .englishQWERTY:
            switchToMode(.chineseNineKey)
        }
    }

    func weTypeTopBarDidTapDismissKeyboard(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        dismissKeyboard()
    }

    func weTypeTopBarDidTapOpenMentor(_ bar: WeTypeTopBarView) {
        openDeluxeHub(tab: .strategy)
    }

    func weTypeTopBarDidTapIntimacyBadge(_ bar: WeTypeTopBarView) {
        openDeluxeHub(tab: .playbook)
    }

    func weTypeTopBarDidTriggerDirectShortcut(_ bar: WeTypeTopBarView) {
        collapseAfterShortcut()
    }

    private func collapseAfterShortcut() {
        // 默认识屏时保留键盘在微信输入框的焦点（ChatScreenCropper 自动精准裁剪键盘/工作台区），
        // 这样快捷指令完成切回微信时，键盘会自动弹在屏幕上并立即展开多行回复页！
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if self.activeOverlay == .deluxeHub { self.setOverlay(.none) }
            if !self.keyboardPrefs.keepKeyboardOpenOnScan {
                self.dismissKeyboard()
            }
        }
    }

    /// 返回当前联系人最新的 AI 恋爱推进战略（若尚未跑过大模型，先给出基于本地记忆或本轮可靠临时分数的实时基线）。
    private func currentLivePlaybook(forName name: String) -> GoutouLovePlaybook {
        if let pb = activeLovePlaybook, pb.personName == name {
            if !pb.isFromLLM, let temp = validEphemeralSignalScore, pb.intimacyScore != temp {
                var patched = GoutouLovePlaybookEngine.localBaseline(
                    personName: name,
                    memories: currentMemories,
                    warmthScore: temp,
                    lastIncoming: recognizedChat.active?.messages.last(where: { $0.role == .other })?.text ?? ""
                )
                patched.sourceFingerprint = pb.sourceFingerprint
                return patched
            }
            return pb
        }
        let memTexts = currentMemories
        let lastIncoming = recognizedChat.active?.messages.last(where: { $0.role == .other })?.text ?? ""
        return GoutouLovePlaybookEngine.localBaseline(
            personName: name,
            memories: memTexts,
            warmthScore: validEphemeralSignalScore ?? 0,
            lastIncoming: lastIncoming
        )
    }

    /// 键盘内直接调用大模型深度推算：实时 AI 亲密度 + S1~S6 恋爱推进框架 + 女生情报缺口自然套话 + 及时止损判决！
    private func runKeyboardLovePlaybookWithAI() {
        guard hasFullAccess else {
            deluxeBanner = "请先在系统设置 → 键盘 → 狗头军师打开「允许完全访问」"
            refreshDeluxeHub()
            return
        }
        guard let cfg = config ?? GoutouConfig.load(), cfg.isReady else {
            deluxeBanner = "请先在主 App「设置 → AI 模型接口」配置模型并导入键盘"
            refreshDeluxeHub()
            return
        }
        let name = currentPersonName
        let memTexts = currentMemories
        let context = latestAvailableContext()
        guard context.hasIncoming else {
            deluxeBanner = "请先识屏或复制对方的消息。"
            refreshDeluxeHub()
            return
        }
        let prevScore = currentScore
        let ecgNote = activeInvestmentBadge ?? "结合聊天判断投入天平"

        let priorOps = activeLovePlaybook?.agentPlan?.selfLearning
        let systemPrompt = GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
            personName: name,
            relationship: currentPersonRelationship,
            memories: memTexts,
            ecgSummary: ecgNote,
            previousScore: prevScore,
            priorSelfLearning: priorOps
        ) + "\n请严格只输出包含 `playbook` 对象的 JSON，不要输出额外解释。"

        let curFP: String
        if let activeMsgs = recognizedChat.active?.messages, !activeMsgs.isEmpty {
            curFP = GoutouLovePlaybookEngine.chatFingerprint(messages: activeMsgs)
        } else {
            curFP = GoutouLovePlaybookEngine.chatFingerprint(rawText: context.text)
        }
        let prevFP = activeLovePlaybook?.sourceFingerprint
            ?? scoreOwner.flatMap { GoutouContactScores.readFingerprint(for: $0) }
        let hasPrior = (activeLovePlaybook?.isFromLLM == true) || (prevFP != nil && prevScore > 0)

        let userPrompt = "最新聊天上下文：\n\(context.text)"

        guard cfg.chatCompletionsURL != nil else {
            deluxeBanner = "模型地址格式无效"
            refreshDeluxeHub()
            return
        }

        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        refreshDeluxeHub()
        smartStripTask = GoutouAIClient.performRaw(
            config: cfg,
            systemPrompt: systemPrompt,
            userMessage: userPrompt,
            temperature: 0.25,
            timeoutSeconds: 40
        ) { [weak self] data, _, err in
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "战略推演失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else {
                    self.deluxeBanner = "未能解析模型返回，请重试"
                    self.refreshDeluxeHub()
                    return
                }
                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                if let payload = GoutouAIClient.decodePayload(rawText), GoutouLovePlaybookEngine.score(in: payload) != nil {
                    let parsed = GoutouLovePlaybookEngine.parsePlaybook(
                        from: payload,
                        personName: name,
                        memories: memTexts,
                        fallbackScore: prevScore,
                        previousFingerprint: prevFP,
                        currentFingerprint: curFP,
                        hasPriorLLMScore: hasPrior,
                        priorSelfLearning: priorOps
                    )
                    self.applyPlaybook(parsed)
                    if hasPrior && prevFP == curFP && !curFP.isEmpty {
                        self.deluxeBanner = "聊天内容未变化，亲密度保持 \(parsed.intimacyScore)°（已更新战略建议）"
                    } else {
                        self.deluxeBanner = nil
                    }
                    self.refreshDeluxeHub()
                    self.refreshTopBarAndComposing()
                } else {
                    self.deluxeBanner = "未获得有效估分，已保留原分数。"
                    self.refreshDeluxeHub()
                }
            }
        }
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectCandidate word: String) {
        commitExpandedCandidate(word)
    }

    /// 长按候选：不再出现。以后自己拼出来用它会自动恢复，所以不再多问一步。
    func weTypeTopBar(_ bar: WeTypeTopBarView, didLongPressCandidate word: String) {
        guard word.count >= 2, currentComposingInfo() != nil,
              !keyboardPrefs.customPhrases.contains(where: { $0.text == word }) else { return }
        GoutouHaptics.medium()
        GoutouUserFrequencyStore.shared.block(word)
        nineKeyEngine.reloadAfterTableReady()
        fullPinyinEngine.reloadAfterTableReady()
        invalidateComposingSnapshot()
        if mode == .chineseNineKey { refreshNineKeyView() } else { refreshTopBarAndComposing() }
    }

    func weTypeTopBarDidTapExpandCandidates(_ bar: WeTypeTopBarView) {
        if currentComposingInfo() == nil && !activeAssociations.isEmpty {
            activeAssociations = []
            refreshTopBarAndComposing()
            return
        }
        setOverlay(activeOverlay == .candidates ? .none : .candidates)
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSmartReply text: String, isRewrite: Bool) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "当前对象处于停联状态，已停止插入候选。")
            refreshTopBarAndComposing()
            return
        }
        // 4.3 防发错人：候选刚被自动换掉，这一下点的是上一批
        guard currentMediaTime() - lastAutoCandidateSwapAt >= Self.autoCandidateTapShieldSeconds else { return }
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        if !pendingBurstQueue.isEmpty {
            // 正在连发队列中：仅把实插这一泡推进到 .drafted，不提前标 .verifiedSent！（G02-02）
            _ = draftPartLedger.markInserted(text)
            insertHostText(text)
            if let idx = pendingBurstQueue.firstIndex(of: text) {
                pendingBurstQueue.remove(at: idx)
            } else {
                pendingBurstQueue.removeFirst()
            }
            refreshTopBarAndComposing()
            return
        }
        if isRewrite && draftLengthBeforeRewrite > 0 {
            for _ in 0..<draftLengthBeforeRewrite {
                textDocumentProxy.deleteBackward()
            }
            draftLengthBeforeRewrite = 0
            _ = draftPartLedger.markInserted(text)
            insertHostText(text)
            activeSmartReplies = []
            refreshTopBarAndComposing()
            return
        }
        insertSmartBurstReply(text)
    }

    func weTypeTopBarDidDismissSmartReplies(_ bar: WeTypeTopBarView) {
        smartStripTask?.cancel()
        smartStripTask = nil
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        pendingBurstQueue = []
        draftPartLedger.dismissPendingQueue()
        consumedLiveRepliesFingerprint = activeLiveRepliesFingerprint
        activeSmartReplies = []
        draftLengthBeforeRewrite = 0
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapAcceptBackCorrection(_ bar: WeTypeTopBarView) {
        backCorrectionExpireWorkItem?.cancel()
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let ok = backCorrectionEngine.acceptPending(
            currentBeforeCursor: before,
            currentAfterCursor: after,
            inputMode: isPrivateAgentInputActive ? .privateAgent : .normalTyping,
            nowMs: nowMs
        ) { [weak self] deleteCount, insertText in
            guard let self else { return }
            for _ in 0..<deleteCount {
                self.textDocumentProxy.deleteBackward()
            }
            self.textDocumentProxy.insertText(insertText)
        }
        showingBackCorrectionUndo = ok
        if ok {
            GoutouAgentMetricsStore.shared.recordBackCorrectionApplied()
            let undoExpire = DispatchWorkItem { [weak self] in
                self?.showingBackCorrectionUndo = false
                self?.refreshTopBarAndComposing()
            }
            backCorrectionExpireWorkItem = undoExpire
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: undoExpire)
        }
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapUndoBackCorrection(_ bar: WeTypeTopBarView) {
        backCorrectionExpireWorkItem?.cancel()
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let undone = backCorrectionEngine.undoLastAcceptance(currentBeforeCursor: before) { [weak self] deleteCount, restoreText in
            guard let self else { return }
            for _ in 0..<deleteCount {
                self.textDocumentProxy.deleteBackward()
            }
            self.textDocumentProxy.insertText(restoreText)
        }
        if undone {
            GoutouAgentMetricsStore.shared.recordBackCorrectionUndone()
        }
        showingBackCorrectionUndo = false
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidDismissBackCorrection(_ bar: WeTypeTopBarView) {
        backCorrectionExpireWorkItem?.cancel()
        backCorrectionEngine.invalidatePendingOnCursorMoveOrEdit()
        showingBackCorrectionUndo = false
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapAcceptInlineDiff(_ bar: WeTypeTopBarView) {
        inlineDiffUndoWorkItem?.cancel()
        guard let diff = activeInlineDiffProposal else { return }
        // 光标移动安全核验：若用户已把光标移到句中或修改内容，绝不误删文字！
        let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
        let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""
        if !currentAfter.isEmpty || (!currentBefore.isEmpty && !diff.expectedTailSnapshot.isEmpty && !currentBefore.hasSuffix(diff.expectedTailSnapshot)) {
            activeInlineDiffProposal = nil
            showingInlineDiffUndo = false
            refreshTopBarAndComposing()
            return
        }
        draftAdvisor.accepted()
        GoutouAgentMetricsStore.shared.recordProactiveAccepted()
        suppressSelectionInvalidationUntil = CACurrentMediaTime() + 0.35
        for _ in 0..<diff.deleteBackwardCount {
            textDocumentProxy.deleteBackward()
        }
        insertHostText(diff.insertText)
        showingInlineDiffUndo = true
        let expire = DispatchWorkItem { [weak self] in
            self?.showingInlineDiffUndo = false
            self?.activeInlineDiffProposal = nil
            self?.refreshTopBarAndComposing()
        }
        inlineDiffUndoWorkItem = expire
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: expire)
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapUndoInlineDiff(_ bar: WeTypeTopBarView) {
        inlineDiffUndoWorkItem?.cancel()
        guard let diff = activeInlineDiffProposal else { return }
        let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
        let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""
        if !currentAfter.isEmpty || (!currentBefore.isEmpty && !diff.insertText.isEmpty && !currentBefore.hasSuffix(diff.insertText)) {
            showingInlineDiffUndo = false
            activeInlineDiffProposal = nil
            refreshTopBarAndComposing()
            return
        }
        for _ in 0..<diff.undoDeleteCount {
            textDocumentProxy.deleteBackward()
        }
        insertHostText(diff.undoRestoreText)
        showingInlineDiffUndo = false
        activeInlineDiffProposal = nil
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidDismissInlineDiff(_ bar: WeTypeTopBarView) {
        inlineDiffUndoWorkItem?.cancel()
        showingInlineDiffUndo = false
        activeInlineDiffProposal = nil
        dismissedWhisperDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        draftAdvisor.dismiss()
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapAcceptGhostTab(_ bar: WeTypeTopBarView) {
        ghostTabUndoWorkItem?.cancel()
        guard let ghost = activeGhostTabProposal else { return }
        // 严格核验光标尾部未发生偏移且光标后无正文
        let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
        let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""
        if !currentAfter.isEmpty || (!currentBefore.isEmpty && !ghost.expectedTailSnapshot.isEmpty && !currentBefore.hasSuffix(ghost.expectedTailSnapshot)) {
            activeGhostTabProposal = nil
            showingGhostTabUndo = false
            refreshTopBarAndComposing()
            return
        }
        draftAdvisor.accepted()
        GoutouContinuationFatigue.noteAccepted()
        GoutouAgentMetricsStore.shared.recordProactiveAccepted()
        suppressSelectionInvalidationUntil = CACurrentMediaTime() + 0.35
        insertHostText(ghost.appendText)
        showingGhostTabUndo = true
        let expire = DispatchWorkItem { [weak self] in
            self?.showingGhostTabUndo = false
            self?.activeGhostTabProposal = nil
            self?.refreshTopBarAndComposing()
        }
        ghostTabUndoWorkItem = expire
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: expire)
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapUndoGhostTab(_ bar: WeTypeTopBarView) {
        ghostTabUndoWorkItem?.cancel()
        guard let ghost = activeGhostTabProposal else { return }
        let currentBefore = textDocumentProxy.documentContextBeforeInput ?? ""
        let currentAfter = textDocumentProxy.documentContextAfterInput ?? ""
        if !currentAfter.isEmpty || (!currentBefore.isEmpty && !ghost.appendText.isEmpty && !currentBefore.hasSuffix(ghost.appendText)) {
            showingGhostTabUndo = false
            activeGhostTabProposal = nil
            refreshTopBarAndComposing()
            return
        }
        for _ in 0..<ghost.undoDeleteCount {
            textDocumentProxy.deleteBackward()
        }
        showingGhostTabUndo = false
        activeGhostTabProposal = nil
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidDismissGhostTab(_ bar: WeTypeTopBarView) {
        ghostTabUndoWorkItem?.cancel()
        semanticTabDebounceWorkItem?.cancel()
        showingGhostTabUndo = false
        activeGhostTabProposal = nil
        dismissedGhostTabDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        draftAdvisor.dismiss()
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapRegenerate(_ bar: WeTypeTopBarView) {
        hasUnreadSmartReply = false
        // 旧候选只用来告诉后端「别重复」；换一批失败时原来那批还在，不会两手空空
        let previousReplies = activeSmartReplies
        if hasFullAccess, let cfg = config, shouldAskBrainServer(cfg) {
            let contact = activeSmartPersonName ?? activeLiveContacts.first?.contactName ?? ""
            let draft = effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let capturedDocID = typingSessionGuard.documentID
            let reqID = UUID().uuidString
            // 「润色」只对草稿有意义：输入框空了就别再带着它换一批
            let toneHint = (lastSelectedToneHint == "rewrite" && draft.isEmpty) ? "" : (lastSelectedToneHint ?? "")
            weTypeTopBar?.render(.loading("正在换一批自然回复…"))
            Task { [weak self] in
                let res = await GoutouSovereignBrainClient.regenerateLiveRepliesDetailed(
                    config: cfg,
                    contactName: contact,
                    toneHint: toneHint,
                    draft: draft,
                    excludeReplies: previousReplies,
                    requestID: reqID,
                    timeoutSeconds: 28.0
                )
                await MainActor.run {
                    guard let self else { return }
                    if let snap = res.snapshot, let thread = snap.activeThread, !thread.replies.isEmpty {
                        self.lastFailureReason = nil
                        self.lastFailedGenerationAction = nil
                        self.applyLiveInboxSnapshot(snap, userInitiatedSwitch: true, capturedDocumentID: capturedDocID)
                    } else {
                        let reason = res.errorReason ?? (res.snapshot?.llmConfigured == false ? "没配模型" : "超时")
                        self.presentGenerationFailure(reason: reason, retryAction: .regenerate, preserveDraftAndTone: true)
                    }
                }
            }
            return
        }
        runQuickNextSentence(skipDraftDirectives: true)
    }

    func weTypeTopBarDidTapRetry(_ bar: WeTypeTopBarView) {
        if let action = lastFailedGenerationAction {
            executeRetryAction(action)
        } else {
            weTypeTopBarDidTapRegenerate(bar)
        }
    }

    private func executeRetryAction(_ action: LastFailedGenerationAction) {
        switch action {
        case .quickNext(let overrideText):
            runQuickNextSentence(overrideText: overrideText, skipDraftDirectives: true)
        case .regenerate:
            if let bar = weTypeTopBar {
                weTypeTopBarDidTapRegenerate(bar)
            } else {
                runQuickNextSentence(skipDraftDirectives: true)
            }
        case .tone(let toneHint, let draft):
            runToneRegenerateFromBrainOrLocal(toneHint: toneHint, explicitDraft: draft)
        case .rewrite(let draft, let tone):
            runInlineDraftRewrite(overrideDraft: draft, overrideTone: tone)
        case .askBrain(let query, let draft):
            if hasFullAccess, let cfg = config, shouldAskBrainServer(cfg) {
                askBrainServer(cfg, query: query, draft: draft, loadingText: "军师后端重试中…")
            } else {
                openDeluxeHub(tab: .askAgent)
                runKeyboardAgentChat(query: query)
            }
        }
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, loadingDidTimeOut text: String) {
        // 识屏拉不起来就算了；出句还在后台跑，胶囊上继续写「生成中…」，结果到了照样上屏
        isLiveReplyGenerating = !text.contains("识屏")
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapLiveContactPill(_ bar: WeTypeTopBarView) {
        if areSmartRepliesCollapsed && !activeSmartReplies.isEmpty && !isActivelyComposingOrSelecting {
            areSmartRepliesCollapsed = false
            refreshTopBarAndComposing()
            return
        }
        if brainReachability == .badPassword {
            bar.render(.notice("电脑密码不对：打开主 App「模型接口」点一下「测试连通」"))
            return
        }
        if isPCModelMissing && !isLiveReplyGenerating && activeLiveContacts.isEmpty {
            bar.render(.notice("电脑没配模型：打开主 App「模型接口」，保存后会自动同步到电脑"))
            return
        }
        flushComposing()
        flushFullPinyin()
        setOverlay(.none)
        isShowingLiveContactSwitcher.toggle()
        refreshTopBarAndComposing()
        if isShowingLiveContactSwitcher {
            syncLiveInboxFromBrainServer(force: true, userRequested: false)
        }
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectLiveContact contactName: String) {
        isShowingLiveContactSwitcher = false
        switchLiveContactFromBrainServer(contactName, waitForReplies: true)
    }

    func weTypeTopBarDidTapRefreshLiveContacts(_ bar: WeTypeTopBarView) {
        syncLiveInboxFromBrainServer(force: true, userRequested: true)
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidDismissContactSwitcher(_ bar: WeTypeTopBarView) {
        isShowingLiveContactSwitcher = false
        refreshTopBarAndComposing()
    }

    func weTypeTopBarDidTapClipboardHistory(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(activeOverlay == .clipboard ? .none : .clipboard)
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSlashCommand command: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("／") {
            let delCount = min(before.count, 32)
            for _ in 0..<delCount {
                textDocumentProxy.deleteBackward()
            }
        }
        insertHostText(command)
        if !command.hasSuffix(" "), let superCmd = GoutouSuperTerminalParser.parse(command) {
            runSuperTerminalCommand(superCmd)
        } else {
            refreshTopBarAndComposing()
        }
    }

    func weTypeTopBarDidTapRunSlashCommand(_ bar: WeTypeTopBarView) {
        weTypeTopBarDidTapQuickNext(bar)
    }

    // MARK: - v5.0.8 Goutou Sovereign Agent OS（防抖在线语义 Tab / 超级终端 / 动态蜂群 / 深度做梦 / 嘴替直出）

    private func scheduleOnlineSemanticTabIfEligible(
        rawFullBefore: String,
        callbacks: [GoutouSharedCallbackItem]
    ) {
        let trimmed = rawFullBefore.trimmingCharacters(in: .whitespacesAndNewlines)
        // v5.0.9：草稿未变化时直接保活在途 0.65s 语义 Tab 请求，彻底消除 0.95s/1.25s 停顿定时器反手误杀在途请求！
        if !trimmed.isEmpty && trimmed == lastScheduledSemanticDraft {
            return
        }
        semanticTabDebounceWorkItem?.cancel()
        guard textDocumentProxy.isSecureTextEntry != true,
              trimmed.count >= 4, trimmed.count <= 85,
              !trimmed.hasPrefix("/"), !trimmed.hasPrefix("／"),
              !GoutouContinuationFatigue.isResting(),
              !isCurrentContactSuppressed,
              hasFullAccess,
              let cfg = config, cfg.isReady || cfg.hasBrainServer else {
            lastScheduledSemanticDraft = ""
            return
        }
        lastScheduledSemanticDraft = trimmed
        semanticTabGeneration &+= 1
        let gen = semanticTabGeneration
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        let capturedDraftRev = typingSessionGuard.draftRevision
        let expectedTail = String(rawFullBefore.suffix(32))
        let constraints = activeMergedHardConstraints()
        let ctx = latestAvailableContext().text
        let personName = currentPersonName
        let privacyTerms = GoutouPrivacyTermsStore.load()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.semanticTabGeneration == gen,
                  self.typingSessionGuard.isValidAsyncContext(
                      capturedSessionID: capturedSessionID,
                      capturedDocumentID: capturedDocID,
                      capturedDraftRevision: capturedDraftRev
                  ),
                  !self.isActivelyComposingOrSelecting,
                  self.activeOverlay == .none else { return }
            let liveBefore = self.effectiveHostDraftBeforeInput
            guard liveBefore.hasSuffix(expectedTail) else { return }

            let fastCfg = cfg.routed(for: .fast)
            let fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = fastCfg.isReady
                ? { req in
                    await GoutouHarnessLLMClient.performAgentTurn(
                        config: fastCfg,
                        messages: req.messages,
                        tools: req.tools,
                        temperature: req.temperature,
                        maxTokens: req.maxTokens,
                        timeoutSeconds: 2.2
                    )
                }
                : nil

            Task { [weak self] in
                let decision = await GoutouSemanticTabEngine.proposeOnline(
                    draft: liveBefore,
                    personName: personName,
                    publicContext: ctx,
                    constraints: constraints,
                    callbacks: callbacks,
                    customPrivacyTerms: privacyTerms,
                    config: cfg,
                    fastTransport: fastTransport
                )
                await MainActor.run {
                    guard let self, self.semanticTabGeneration == gen,
                          self.typingSessionGuard.isValidAsyncContext(
                              capturedSessionID: capturedSessionID,
                              capturedDocumentID: capturedDocID,
                              capturedDraftRevision: capturedDraftRev
                          ),
                          !self.isActivelyComposingOrSelecting,
                          self.activeOverlay == .none else { return }
                    let afterBefore = self.effectiveHostDraftBeforeInput
                    guard afterBefore.hasSuffix(expectedTail) else { return }
                    switch decision {
                    case .diff(let diff):
                        self.activeInlineDiffProposal = diff
                        self.showingInlineDiffUndo = false
                        self.weTypeTopBar?.render(.inlineDiff(
                            reasonBadge: diff.reasonBadge,
                            badSpan: diff.badSpan,
                            replacementSpan: diff.replacementSpan,
                            canUndo: false
                        ))
                    case .ghost(let ghost):
                        GoutouContinuationFatigue.noteShown()
                        self.activeGhostTabProposal = ghost
                        self.showingGhostTabUndo = false
                        self.weTypeTopBar?.render(.ghostTab(
                            badge: ghost.badge,
                            previewSuffix: ghost.appendText,
                            canUndo: false
                        ))
                    case .keep:
                        break
                    }
                }
            }
        }
        semanticTabDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func runSuperTerminalCommand(_ cmd: GoutouSuperCommand) {
        // v5.0.9：执行 `/超级终端` 指令前自动清空宿主输入框里的原始指令串，彻底杜绝 `/code` `/voice` 残留在微信发送框误发出去！
        if !isPrivateAgentInputActive,
           let liveBefore = textDocumentProxy.documentContextBeforeInput,
           GoutouSuperTerminalParser.parse(liveBefore)?.kind == cmd.kind {
            let delCount = min(cmd.rawCommandLength, liveBefore.count)
            for _ in 0..<delCount {
                textDocumentProxy.deleteBackward()
            }
        }
        switch cmd.kind {
        case .dream:
            openDeluxeHub(tab: .askAgent)
            runDeepDreamReview()
        case .voice:
            let arg = cmd.argument.isEmpty ? activeRewriteDraft : cmd.argument
            runSpokenIntentConvert(rawText: arg)
        case .dag:
            openDeluxeHub(tab: .askAgent)
            runLiveDAGPlan(mission: cmd.argument.isEmpty ? "推进当前关系/工作核心目标" : cmd.argument)
        case .code, .forge, .research, .audit, .plan, .swarm:
            openDeluxeHub(tab: .askAgent)
            let fullQ = cmd.argument.isEmpty ? "/\(cmd.kind.rawValue)" : "/\(cmd.kind.rawValue) \(cmd.argument)"
            runDynamicSwarmCommand(rawQuery: fullQ)
        }
    }

    private func runDynamicSwarmCommand(rawQuery: String?) {
        guard !isCurrentContactSuppressed else {
            deluxeBanner = "当前对象处于停联保护态，已停止多智能体蜂群出句。"
            refreshDeluxeHub()
            return
        }
        let ctx = latestAvailableContext().text
        let query = rawQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? rawQuery!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (ctx.isEmpty ? "启动 2 轮工具武装动态蜂群，给我 2 条最高胜率合规原话" : "针对当前最新局势，启动 2 轮交叉辩论给出最稳方案")

        let persistedConstraints = activeMergedHardConstraints()
        let causalDirective = GoutouCausalPlaybookEngine.promptDirectiveBlock(for: currentEffectivePersonID, workspace: workspaceForAgent)
        let goalDirective = GoutouGoalDAGStore.promptDirectiveBlock(for: currentEffectivePersonID, workspace: workspaceForAgent)
        let privacyTerms = GoutouPrivacyTermsStore.load()

        let input = GoutouHarnessInput(
            query: query,
            personID: currentEffectivePersonID,
            personName: currentPersonName,
            isSuppressed: false,
            currentScore: currentScore,
            publicContext: ctx,
            memories: currentMemories,
            constraints: persistedConstraints,
            insight: activeAgentInsight,
            activeSignal: activeAgentSignal,
            selfProfile: selfProfile,
            tasteRules: tasteMemory.rules,
            toneDNA: toneDNA,
            recentChatTurns: activeAgentChatMessages,
            enableWebSearch: hasFullAccess && (config?.liveWebSearchEnabled ?? false),
            workspace: workspaceForAgent
        )

        let cfg = hasFullAccess ? config : nil
        let fastCfg = cfg?.routed(for: .fast)
        let deepCfg = cfg?.routed(for: .deep)
        let fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (fastCfg?.isReady == true)
            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: fastCfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 14) }
            : nil
        let deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (deepCfg?.isReady == true)
            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: deepCfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 18) }
            : nil

        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        let expectedPersonID = currentEffectivePersonID
        smartRequestID = requestID
        activeHarnessTask?.cancel()
        deluxeLoading = true
        deluxeBanner = (cfg?.hasBrainServer == true)
            ? "🐝 PC 私有大脑动态蜂群 + 沙盒/MCP 2轮辩论中…"
            : "🐝 动态蜂群 2 轮交叉质询推演中…"
        refreshDeluxeHub()

        activeHarnessTask = Task { [weak self] in
            let outcome = await GoutouDynamicSwarmEngine.runSwarm(
                input: input,
                config: cfg,
                causalDirective: causalDirective,
                goalDirective: goalDirective,
                customPrivacyTerms: privacyTerms,
                fastTransport: fastTransport,
                deepTransport: deepTransport
            )
            await MainActor.run {
                guard let self,
                      self.smartRequestID == requestID,
                      self.currentEffectivePersonID == expectedPersonID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID),
                      !self.isCurrentContactSuppressed else { return }
                self.deluxeLoading = false
                var traceLines: [String] = []
                if outcome.privacyRedactedCount > 0 {
                    traceLines.append("🛡️ 本地 PII 脱敏保护：已遮蔽 \(outcome.privacyRedactedCount) 项敏感信息并本地无痕还原")
                }
                if !outcome.spawnedRoleBadges.isEmpty {
                    traceLines.append("🐝 孵化角色（\(outcome.mode)）：\(outcome.spawnedRoleBadges.joined(separator: " + "))")
                }
                for ev in outcome.toolEvidence.prefix(3) {
                    traceLines.append("🔧 \(ev)")
                }
                for reb in outcome.rebuttals.prefix(2) {
                    traceLines.append("⚔️ \(reb.badge)→\(reb.targetPeer)：\(reb.critique)")
                }
                if let sbx = outcome.sandboxSummary {
                    traceLines.append("💻 \(sbx)")
                }
                if let forged = outcome.forgedToolName {
                    traceLines.append("🛠️ 已热注册新 MCP 工具：\(forged)")
                }
                let lines = outcome.replyCards.map(\.text)
                self.activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                    isUser: false,
                    text: outcome.answer,
                    suggestedLines: Array(lines.prefix(3)),
                    reasoningTrace: traceLines,
                    twinVerdict: outcome.replyCards.first?.twinVerdict
                ))
                self.agentChatStore.save(self.activeAgentChatMessages, for: self.currentStoragePersonKey())
                if !lines.isEmpty {
                    self.activeSmartReplies = lines
                }
                self.deluxeBanner = outcome.usedBrainServer ? "☁️ PC 私有大脑动态蜂群已完成" : nil
                self.refreshDeluxeHub()
            }
        }
    }

    private func runDeepDreamReview() {
        guard let pid = currentEffectivePersonID else {
            deluxeBanner = "当前未绑定具体联系人档案"
            refreshDeluxeHub()
            return
        }
        let history = workspaceForAgent.loadSessionMessages(for: pid, limit: 40).map {
            GoutouChatClipboardMessage(role: $0.role, text: $0.text)
        }
        let fallbackMsgs = recognizedChat.active?.messages ?? []
        let allMsgs = history.isEmpty ? fallbackMsgs : history
        let report = GoutouTrueDreamEngine.runDeepDream(
            personID: pid,
            personName: currentPersonName,
            messages: allMsgs,
            pastSteers: Array(tasteMemory.steerCounts.keys),
            workspace: workspaceForAgent
        )
        refreshContextLexiconBooster()
        var trace: [String] = [
            "📊 微指纹基线：样本 \(report.fingerprint.sampleCount) 条｜均值 \(Int(report.fingerprint.avgChars.rounded())) 字｜句号率 \(Int(report.fingerprint.periodEndingRate * 100))%"
        ]
        if let anom = report.anomaly {
            trace.append("\(anom.badge)：\(anom.reason)")
        }
        for bs in report.blindSpots {
            trace.append("🪞 盲区·\(bs.title)：\(bs.detail)")
        }
        if !report.callbacks.isEmpty {
            trace.append("🎯 共享伏笔库：已提炼 \(report.callbacks.count) 条（打字命中关键词自动浮现幽灵补全）")
        }
        for er in report.editDiffRules {
            trace.append("✍️ 改写差分规律（\(er.supportCount)次验证）：\(er.rule)")
        }
        let summary = "🌙 深度做梦复盘完成：压缩 \(report.compaction.beforeFactCount)→\(report.compaction.afterFactCount) 条，提炼 \(report.callbacks.count) 条共享伏笔、\(report.blindSpots.count) 条三视角盲区。"
        activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
            isUser: false,
            text: summary,
            suggestedLines: report.anomaly.map { [$0.advice] } ?? [],
            reasoningTrace: trace
        ))
        agentChatStore.save(activeAgentChatMessages, for: currentStoragePersonKey())
        deluxeBanner = report.anomaly?.badge ?? "🌙 深度做梦完成（共享伏笔与微指纹已更新）"
        refreshDeluxeHub()
    }

    private func runSpokenIntentConvert(rawText: String) {
        let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            openDeluxeHub(tab: .askAgent)
            deluxeBanner = "先在输入框打一句或用系统听写说一句大白话，再点「🎙️ 嘴替转原话」"
            refreshDeluxeHub()
            return
        }
        openDeluxeHub(tab: .rewrite)
        activeRewriteDraft = clean
        deluxeLoading = true
        deluxeBanner = "🎙️ 正在把大白话直转为 3 条高情商原话…"
        refreshDeluxeHub()

        let constraints = activeMergedHardConstraints()
        let privacyTerms = GoutouPrivacyTermsStore.load()
        let fastCfg = hasFullAccess ? config?.routed(for: .fast) : nil
        let fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (fastCfg?.isReady == true)
            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: fastCfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 10) }
            : nil

        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        smartRequestID = requestID
        activeHarnessTask?.cancel()
        activeHarnessTask = Task { [weak self] in
            let res = await GoutouSpokenIntentEngine.transform(
                spokenIntent: clean,
                personName: self?.currentPersonName ?? "对方",
                constraints: constraints,
                customPrivacyTerms: privacyTerms,
                fastTransport: fastTransport
            )
            await MainActor.run {
                guard let self,
                      self.smartRequestID == requestID,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID) else { return }
                self.deluxeLoading = false
                self.activeRewriteReplies = res.replies
                self.deluxeBanner = "🎙️ \(res.strategyNote)"
                if self.activeOverlay == .deluxeHub {
                    self.refreshDeluxeHub()
                }
            }
        }
    }

    private func runLiveDAGPlan(mission: String) {
        guard let pid = currentEffectivePersonID else {
            deluxeBanner = "当前未绑定联系人，无法创建动态目标路线图"
            refreshDeluxeHub()
            return
        }
        let constraints = activeMergedHardConstraints()
        let dossier = workspaceForAgent.loadDossier(personID: pid, fallbackName: currentPersonName)
        let cfg = hasFullAccess ? config : nil
        let deepCfg = cfg?.routed(for: .deep)
        let deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (deepCfg?.isReady == true)
            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: deepCfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 14) }
            : nil

        let requestID = UUID()
        let capturedSessionID = typingSessionGuard.sessionID
        let capturedDocID = typingSessionGuard.documentID
        smartRequestID = requestID
        activeHarnessTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "🧩 正在生成专属动态多阶段目标路线图 DAG…"
        refreshDeluxeHub()

        activeHarnessTask = Task { [weak self] in
            let dag = await GoutouDynamicDAGPlanner.planLiveDAG(
                mission: mission,
                personID: pid,
                personName: self?.currentPersonName ?? "对方",
                constraints: constraints,
                facts: dossier.facts + (self?.currentMemories ?? []),
                config: cfg,
                deepTransport: deepTransport,
                workspace: self?.workspaceForAgent ?? .shared
            )
            await MainActor.run {
                guard let self,
                      self.smartRequestID == requestID,
                      self.currentEffectivePersonID == pid,
                      self.typingSessionGuard.isValidAsyncContext(capturedSessionID: capturedSessionID, capturedDocumentID: capturedDocID) else { return }
                self.deluxeLoading = false
                let trace = dag.nodes.map { "第\($0.order)步[\($0.status.badge)] \($0.title) → \($0.suggestedMove)" }
                self.activeAgentChatMessages.append(GoutouKeyboardAgentMessage(
                    isUser: false,
                    text: "🧩 已为「\(dag.personName)」生成动态活体路线图：\(dag.missionTitle)（共 \(dag.nodes.count) 阶段）",
                    suggestedLines: dag.activeNode.map { [$0.suggestedMove] } ?? [],
                    reasoningTrace: trace
                ))
                self.agentChatStore.save(self.activeAgentChatMessages, for: self.currentStoragePersonKey())
                self.deluxeBanner = "🧩 动态路线图 DAG 已写入档案"
                self.refreshDeluxeHub()
            }
        }
    }
}

// MARK: - 26 键全拼 & 英文键盘回调

extension KeyboardViewController: FullPinyinKeyboardViewDelegate {
    func fullKeyboard(_ view: FullPinyinKeyboardView, didTrigger action: FullKeyboardAction) {
        switch action {
        case .letter(let ch):
            activeAssociations = []
            if mode == .chineseFullPinyin {
                fullPinyinEngine.appendLetter(ch)
                refreshTopBarAndComposing()
            } else {
                emitTypedText(String(ch))
                if shiftOn {
                    shiftOn = false
                    view.setShift(false)
                }
            }

        case .literal(let text):
            activeAssociations = []
            flushFullPinyin()
            emitTypedText(text)

        case .candidate(let word):
            commitExpandedCandidate(word)

        case .space:
            activeAssociations = []
            if mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty {
                commitFirstCandidateOnSpace()
            } else if mode == .englishQWERTY && !isPrivateAgentInputActive {
                let now = CACurrentMediaTime()
                let before = textDocumentProxy.documentContextBeforeInput ?? ""
                if now - lastEnglishSpaceTime <= 0.38,
                   before.hasSuffix(" "),
                   before.count >= 2 {
                    let prevChar = before[before.index(before.endIndex, offsetBy: -2)]
                    if prevChar.isLetter || prevChar.isNumber {
                        textDocumentProxy.deleteBackward()
                        textDocumentProxy.insertText(". ")
                        lastEnglishSpaceTime = 0
                        shiftOn = true
                        view.setShift(true)
                        return
                    }
                }
                lastEnglishSpaceTime = now
                emitTypedText(" ")
            } else {
                emitTypedText(" ")
            }

        case .delete:
            activeAssociations = []
            if mode == .chineseFullPinyin && fullPinyinEngine.deleteBackward() {
                refreshTopBarAndComposing()
            } else {
                emitTypedBackspace()
            }

        case .shift:
            shiftOn.toggle()
            view.setShift(shiftOn)

        case .returnKey:
            if mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty {
                flushFullPinyin()
                returnKeyGuard.didCommitComposingViaReturn(now: currentMediaTime())
                updateReturnKeyTitle()
                return
            }
            guard returnKeyGuard.shouldAllowReturn(now: currentMediaTime()) else { return }
            if isPrivateAgentInputActive {
                submitPrivateAgentInput()
            } else if let rawDraft = textDocumentProxy.documentContextBeforeInput,
                      let superCmd = GoutouSuperTerminalParser.parse(rawDraft) {
                runSuperTerminalCommand(superCmd)
            } else {
                captureOutgoingSentenceIfEligible()
                insertHostNewline()
            }

        case .toggleMode:
            flushFullPinyin()
            if mode == .englishQWERTY {
                switchToMode(lastChineseMode)
            } else {
                lastChineseMode = .chineseFullPinyin
                UserDefaults.standard.set(lastChineseMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
                switchToMode(.englishQWERTY)
            }

        case .showSymbols:
            flushFullPinyin()
            setOverlay(activeOverlay == .symbols ? .none : .symbols)

        case .showNumbers:
            flushFullPinyin()
            setOverlay(activeOverlay == .numbers ? .none : .numbers)

        case .nextKeyboard:
            advanceToNextInputMode()

        case .moveCursor(let offset):
            guard !isPrivateAgentInputActive, !(mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty) else { return }
            markOwnProxyMutation()
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)

        case .clearComposing:
            fullPinyinEngine.clear()
            invalidateComposingSnapshot()
            refreshTopBarAndComposing()
            if !isTypingOrEditingDraft {
                releaseDeferredExternalUpdatesIfIdle()
            }

        case .boundary:
            if mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty {
                fullPinyinEngine.appendBoundary()
                refreshTopBarAndComposing()
            } else {
                emitTypedText("，")
            }
        }
    }
}

extension KeyboardViewController: EmojiPickerViewDelegate {
    func emojiPicker(_ view: EmojiPickerView, didSelect emoji: String) {
        emitTypedText(emoji)
    }

    func emojiPickerDidTapBackspace(_ view: EmojiPickerView) {
        emitTypedBackspace()
    }

    func emojiPickerDidTapBack(_ view: EmojiPickerView) {
        setOverlay(.none)
    }
}

// MARK: - v5.0.3 UIKit 集成测试辅助接口（仅 internal 暴露真实控制器与视图，零业务逻辑旁路）

extension KeyboardViewController {
    var activeHubViewForTesting: GoutouDeluxeHubView? { deluxeHubView }
    var activeTopBarForTesting: WeTypeTopBarView? { weTypeTopBar }
    var currentAgentChatMessagesForTesting: [GoutouKeyboardAgentMessage] { activeAgentChatMessages }
    var currentAgentSignalForTesting: GTAgentSignal? { activeAgentSignal }
    var currentPublicSnapshotForTesting: String? { activePublicSnapshot }
    var currentPendingBurstQueueForTesting: [String] { pendingBurstQueue }
    var currentPendingCapsuleForTesting: GoutouPendingDraftCapsule? { activePendingCapsule }
    var currentTwoStepPreviewForTesting: GoutouTwoStepPreview? { activeTwoStepPreview }
    var currentSmartRepliesForTesting: [String] { activeSmartReplies }
    var currentKeyboardHeightForTesting: CGFloat { heightConstraint?.constant ?? weTypeIdleHeight }
    var currentAdoptedDraftForTesting: ActiveAdoptedDraft? { activeAdoptedDraft }
    func triggerSmartReplySelectForTesting(_ text: String, isRewrite: Bool = false) {
        guard let bar = weTypeTopBar else { return }
        weTypeTopBar(bar, didSelectSmartReply: text, isRewrite: isRewrite)
    }
    func triggerHostSendClearForTesting() {
        hostDraftOverrideForTesting = ""
        textDidChange(nil)
    }
    var currentConfigForTesting: GoutouConfig? { config }
    var isPrivateInputActiveForTesting: Bool { isPrivateAgentInputActive }
    var currentPrivateAgentQueryForTesting: String { privateAgentQuery }
    var activeNineKeyViewForTesting: NineKeyKeyboardView? { nineKeyView }
    var activeFullKeyboardViewForTesting: FullPinyinKeyboardView? { fullKeyboardView }
    var hasMarkedComposingTextForTesting: Bool { hasMarkedComposingText }
    func enterPrivateAgentInputForTesting(query: String, isGoalMode: Bool = false) {
        isPrivateAgentInputActive = true
        isPrivateGoalInputMode = isGoalMode
        privateAgentQuery = query
        refreshTopBarAndComposing()
    }
    var currentMemoriesForTesting: [String] { currentMemories }
    var currentPersistentConstraintsForTesting: [GTPlanConstraintSummary] { activeMergedHardConstraints() }
    var currentTasteRulesForTesting: [String] { tasteMemory.rules }
    var canUndoDossierForTesting: Bool {
        currentEffectivePersonID.map { workspaceForAgent.canRevertDossier(personID: $0) } ?? false
    }

    func setWorkspaceForTesting(_ workspace: GoutouOSWorkspace) {
        workspaceForAgent = workspace
        refreshContextLexiconBooster()
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
    }

    func setLiveHarnessTraceForTesting(_ trace: [GoutouHarnessTraceItem], isLoading: Bool = true) {
        activeLiveHarnessTrace = trace
        deluxeLoading = isLoading
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
    }

    var activeInlineDiffForTesting: GoutouInlineDiffProposal? { activeInlineDiffProposal }
    var isShowingInlineDiffUndoForTesting: Bool { showingInlineDiffUndo }
    var activeGhostTabForTesting: GoutouGhostTabProposal? { activeGhostTabProposal }
    var isShowingGhostTabUndoForTesting: Bool { showingGhostTabUndo }
    var liveSpecialistsForTesting: [GoutouSpecialistVerdict] { activeLiveSpecialists }

    func triggerSemanticTabForTesting(draft: String, callbacks: [GoutouSharedCallbackItem] = []) -> GoutouSemanticTabDecision {
        let decision = GoutouSemanticTabEngine.proposeLocally(
            draft: draft,
            constraints: activeMergedHardConstraints(),
            callbacks: callbacks
        )
        switch decision {
        case .diff(let diff):
            activeInlineDiffProposal = diff
            showingInlineDiffUndo = false
            weTypeTopBar?.render(.inlineDiff(
                reasonBadge: diff.reasonBadge,
                badSpan: diff.badSpan,
                replacementSpan: diff.replacementSpan,
                canUndo: false
            ))
        case .ghost(let ghost):
            activeGhostTabProposal = ghost
            showingGhostTabUndo = false
            weTypeTopBar?.render(.ghostTab(
                badge: ghost.badge,
                previewSuffix: ghost.appendText,
                canUndo: false
            ))
        case .keep:
            break
        }
        return decision
    }

    func runDeepDreamForTesting() {
        runDeepDreamReview()
    }

    func triggerInlineDiffForTesting(draft: String) -> GoutouInlineDiffProposal? {
        guard let diff = GoutouInlineDiffEngine.propose(
            draft: draft,
            constraints: activeMergedHardConstraints()
        ) else { return nil }
        activeInlineDiffProposal = diff
        showingInlineDiffUndo = false
        weTypeTopBar?.render(.inlineDiff(
            reasonBadge: diff.reasonBadge,
            badSpan: diff.badSpan,
            replacementSpan: diff.replacementSpan,
            canUndo: false
        ))
        return diff
    }

    func runParallelDebateForTesting(query: String? = nil) {
        runParallelExpertDebate(customQuery: query)
    }

    func triggerTastePromotionForTesting(steerKey: String, chipTitle: String, ruleText: String) {
        pendingTastePromotion = GTPendingTastePromotion(steerKey: steerKey, chipTitle: chipTitle, ruleText: ruleText)
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
    }

    func askKeyboardAgentForTesting(_ query: String) {
        runKeyboardAgentChat(query: query)
    }

    func resetGoalSession(defaults: UserDefaults, bindTo personID: UUID? = nil) {
        goalDefaults = defaults
        goalSession = GTGoalSession(defaults: defaults)
        draftAdvisor = GoutouDraftAdvisor(defaults: defaults)
        keyboardConstraintLedger = GTKeyboardConstraintLedger(defaults: defaults)
        agentChatStore = GTKeyboardAgentChatStore(defaults: defaults)
        stoppedUnboundPersonIDs.removeAll()
        isContactBlockedByStopBoundary = false
        let targetID = personID ?? activeProfileID
        boundGoalPersonID = targetID
        if let explicit = personID, explicit != activeProfileID {
            bridgePersonID = explicit
        } else {
            bridgePersonID = nil
        }
        goalSession.bind(targetID)
        currentContactLocalMemories = loadLocalPersonMemories(for: targetID.uuidString)
        activeAgentChatMessages = agentChatStore.load(for: targetID.uuidString)
        refreshContextLexiconBooster()
        if goalSession.suppressReplies {
            isContactBlockedByStopBoundary = true
        }
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
        refreshTopBarAndComposing()
    }

    func showBrainAnswerForTesting(_ thread: GoutouLiveThreadPayload, query: String, capturedDocumentID: UUID) {
        showBrainAnswer(thread, query: query, capturedDocumentID: capturedDocumentID)
    }

    func openDeluxeHubForTesting(tab: GoutouDeluxeHubView.Tab) {
        openDeluxeHub(tab: tab)
    }

    func emitTypedTextForTesting(_ text: String) {
        emitTypedText(text)
    }

    // MARK: - v5.0.12 普通文字输入正确性与防打断生产入口测试桥（仅转发真实控制器生产路径，零业务逻辑旁路）

    var currentComposingSnapshotForTesting: GoutouComposingSnapshot? {
        currentComposingSnapshot(limit: 28)
    }

    var currentPersonNameForTesting: String { currentPersonName }
    var currentPersonRelationshipForTesting: String { currentPersonRelationship }
    var lastSelectedToneHintForTesting: String? { lastSelectedToneHint }
    var activeRewriteDraftForTesting: String { activeRewriteDraft }
    var currentDeluxeBannerForTesting: String? { deluxeBanner }
    var lastFailureReasonForTesting: String? { lastFailureReason }
    var weTypeTopBarForTesting: WeTypeTopBarView? { weTypeTopBar }
    func latestAvailableContextForTesting(overrideText: String? = nil) -> (text: String, hasIncoming: Bool) {
        latestAvailableContext(overrideText: overrideText)
    }
    func triggerToneRegenerateForTesting(_ toneHint: String, draft: String? = nil) {
        runToneRegenerateFromBrainOrLocal(toneHint: toneHint, explicitDraft: draft)
    }
    func triggerInlineRewriteForTesting(draft: String, tone: String) {
        runInlineDraftRewrite(overrideDraft: draft, overrideTone: tone)
    }
    var isDeluxeHubVisibleForTesting: Bool { activeOverlay == .deluxeHub }
    var activeLiveContactsForTesting: [GoutouLiveContactSummary] { activeLiveContacts }
    var currentNineKeyDigitsForTesting: String { nineKeyEngine.digits }
    var currentNineKeyLockedSyllablesForTesting: [String] { nineKeyEngine.lockedSyllables }
    var currentFullPinyinLettersForTesting: String { fullPinyinEngine.letters }
    var hasDeferredBridgeForTesting: Bool { typingSessionGuard.deferredBridge != nil }
    var hasDeferredLiveInboxForTesting: Bool { typingSessionGuard.deferredLiveInbox != nil }
    var currentSessionDocumentIDForTesting: UUID { typingSessionGuard.documentID }

    func setPinyinTableForTesting(_ table: GoutouPinyinTable) {
        nineKeyEngine = NineKeyInputEngine(table: table)
        fullPinyinEngine = FullPinyinInputEngine(table: table)
        invalidateComposingSnapshot()
        if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
    }

    func setTypingPrefsForTesting(_ prefs: GoutouKeyboardPrefs) {
        keyboardPrefs = prefs
        GoutouPinyinTable.shared.fuzzyPinyinEnabled = prefs.fuzzyPinyinEnabled
        weTypeTopBar?.setCompactHeight(prefs.compactHeightEnabled)
        if !isPanelVisible && activeOverlay != .deluxeHub {
            updateKeyboardHeight(for: weTypeIdleHeight)
        }
        invalidateComposingSnapshot()
        if mode == .chineseNineKey {
            refreshNineKeyView()
        } else {
            refreshTopBarAndComposing()
        }
    }

    func switchTypingModeForTesting(fullPinyin: Bool) {
        switchToMode(fullPinyin ? .chineseFullPinyin : .chineseNineKey)
    }

    func triggerNineKeyActionForTesting(_ action: NineKeyAction) {
        handleNineKeyAction(action)
    }

    func triggerFullKeyboardActionForTesting(_ action: FullKeyboardAction) {
        guard let view = fullKeyboardView else {
            switch action {
            case .letter(let ch):
                activeAssociations = []
                fullPinyinEngine.appendLetter(ch)
                refreshTopBarAndComposing()
            case .space:
                activeAssociations = []
                if !fullPinyinEngine.isEmpty {
                    commitFirstCandidateOnSpace()
                } else {
                    emitTypedText(" ")
                }
            case .candidate(let word):
                commitExpandedCandidate(word)
            case .boundary:
                fullPinyinEngine.appendBoundary()
                refreshTopBarAndComposing()
            case .clearComposing:
                fullPinyinEngine.clear()
                invalidateComposingSnapshot()
                refreshTopBarAndComposing()
            default:
                break
            }
            return
        }
        fullKeyboard(view, didTrigger: action)
    }

    func updateContextLexiconForTesting(memories: [String], constraints: [GTPlanConstraintSummary] = []) {
        contextLexiconBooster.update(memories: memories, constraints: constraints)
        invalidateComposingSnapshot()
        refreshTopBarAndComposing()
    }

    func setExplicitContactForTesting(id: UUID, name: String) {
        switchSmartContact(name: name, id: id, bindGoal: true)
    }

    func applyLiveInboxSnapshotForTesting(
        _ snap: GoutouLiveInboxSnapshot,
        userInitiatedSwitch: Bool = false,
        capturedDocumentID: UUID? = nil,
        now: Date = Date()
    ) {
        applyLiveInboxSnapshot(
            snap,
            userInitiatedSwitch: userInitiatedSwitch,
            capturedDocumentID: capturedDocumentID,
            now: now
        )
    }

    /// 用假电脑端跑真实的长轮询链路
    func startLiveInboxPollingForTesting(fetch: @escaping GoutouLiveInboxLongPoller.Fetch) {
        liveInboxPoller.stop()
        liveInboxFetchForTesting = fetch
        isKeyboardOnScreen = true
        liveInboxNeedsFullSync = true
        updateLiveInboxPolling()
    }
    var isLiveInboxPollingForTesting: Bool { liveInboxPoller.isRunning }
    var isLiveContactLockedForTesting: Bool { isLiveContactLocked }
    var topBarForTesting: WeTypeTopBarView? { weTypeTopBar }
    func stopLiveInboxPollingForTesting() {
        liveInboxPoller.stop()
        liveInboxFetchForTesting = nil
        isKeyboardOnScreen = false
    }

    func simulateDocumentSwitchForTesting(_ newDocumentID: UUID) {
        documentIdentifierOverrideForTesting = newDocumentID
        syncDocumentContextIfNeeded()
    }

    func releaseDeferredUpdatesIfIdleForTesting(now: Date = Date()) {
        releaseDeferredExternalUpdatesIfIdle(now: now)
    }

    func refreshTopBarForTesting() {
        refreshTopBarAndComposing()
    }

    func seedPreStopArtifactsForTesting(
        burstQueue: [String],
        preview: GoutouTwoStepPreview,
        capsule: GoutouPendingDraftCapsule,
        replies: [String],
        privateChat: [GoutouKeyboardAgentMessage],
        publicSnapshot: String
    ) {
        pendingBurstQueue = burstQueue
        activeTwoStepPreview = preview
        activePendingCapsule = capsule
        activeSmartReplies = replies
        activeReplyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: replies)
        activeAgentChatMessages = privateChat
        activePublicSnapshot = publicSnapshot
        if activeOverlay == .deluxeHub { refreshDeluxeHub() }
        refreshTopBarAndComposing()
    }
}
