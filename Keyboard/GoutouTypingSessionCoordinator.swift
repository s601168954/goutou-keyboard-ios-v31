import CoreGraphics
import Foundation

// MARK: - v5.0.12 统一输入候选快照、可核验跨度构建与防打断会话护栏（纯 Foundation，零 Timer / 零 UIKit）

/// 绑定单次输入修订与文档身份的统一候选快照：顶栏展示、展开网格、点选与空格上屏一律共享同一份快照。
struct GoutouComposingSnapshot: Equatable {
    let revision: UInt64
    let documentID: UUID
    let modeTag: String
    let rawInput: String
    let pinyinDisplay: String
    let items: [GoutouCandidateItem]
    let syllableOptions: [String]
    let limit: Int

    var candidates: [String] {
        items.map(\.text)
    }

    var primaryItem: GoutouCandidateItem? {
        items.first
    }

    func item(matchingText word: String) -> GoutouCandidateItem? {
        items.first(where: { $0.text == word })
    }
}

/// 将底层引擎候选、快捷短语/内置模板优先级规则与联系人上下文轻提权合并为单一快照，全程保留每条候选的消费跨度与来源元数据。
enum GoutouComposingSnapshotBuilder {

    static func compose(
        revision: UInt64,
        documentID: UUID,
        modeTag: String,
        rawInput: String,
        pinyinDisplay: String,
        shortcutMatchKey: String,
        totalInputUnits: Int,
        engineItems: [GoutouCandidateItem],
        syllableOptions: [String] = [],
        customPhrases: [GoutouCustomPhrase],
        contextBooster: (([String]) -> [String])? = nil,
        limit: Int = 28
    ) -> GoutouComposingSnapshot {
        let safeTotal = max(0, totalInputUnits)
        let cap = max(limit, 1)

        // 1. 规范化底层引擎候选并确保每条跨度在合法区间 0...safeTotal 内
        var normalizedEngine: [GoutouCandidateItem] = []
        var seen = Set<String>()
        for item in engineItems where !item.text.isEmpty && !seen.contains(item.text) {
            seen.insert(item.text)
            let clamped = max(0, min(item.consumedInputCount, safeTotal))
            normalizedEngine.append(GoutouCandidateItem(
                text: item.text,
                consumedInputCount: clamped,
                consumedSegments: item.consumedSegments,
                source: item.source,
                consumesAllInput: item.consumesAllInput || (safeTotal > 0 && clamped >= safeTotal),
                allowsFrequencyLearning: item.allowsFrequencyLearning,
                learnPinyinKey: item.learnPinyinKey,
                learnDigitKey: item.learnDigitKey,
                uiBoostedByContext: item.uiBoostedByContext,
                uiBoostedByHabit: item.uiBoostedByHabit,
                matchedShortcut: item.matchedShortcut
            ))
        }

        // 2. 分离用户自定义快捷短语（可预期最高优先级）与内置默认模板（合法精确/常用中文词后展示，绝不抢占 wa → 哇 首选）
        let cleanShortcut = shortcutMatchKey.lowercased().filter { $0 >= "a" && $0 <= "z" }
        var userPhraseItems: [GoutouCandidateItem] = []
        var builtInTemplateItems: [GoutouCandidateItem] = []
        if !cleanShortcut.isEmpty && !customPhrases.isEmpty {
            var phraseSeen = Set<String>()
            for phrase in customPhrases where phrase.shortcut == cleanShortcut && !phrase.text.isEmpty {
                guard phraseSeen.insert(phrase.text).inserted else { continue }
                let item = GoutouCandidateItem(
                    text: phrase.text,
                    consumedInputCount: safeTotal,
                    consumedSegments: [],
                    source: phrase.isBuiltInTemplate ? .builtInTemplate : .userCustomPhrase,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: "",
                    learnDigitKey: nil,
                    matchedShortcut: cleanShortcut
                )
                if phrase.isBuiltInTemplate {
                    builtInTemplateItems.append(item)
                } else {
                    userPhraseItems.append(item)
                }
            }
        }

        var merged: [GoutouCandidateItem] = []
        var mergedSeen = Set<String>()

        // 2a. 用户自建快捷短语置顶（与旧配置完全兼容，点选与空格均严格对齐）
        for item in userPhraseItems where mergedSeen.insert(item.text).inserted {
            merged.append(item)
        }
        let pinnedUserPrefixCount = merged.count

        // 2b. 融入底层引擎候选
        for item in normalizedEngine where mergedSeen.insert(item.text).inserted {
            merged.append(item)
        }

        // 2c. 内置默认模板：若存在合法精确/高频中文候选，放到前排精确候选之后（最多让位 4 项以便顶栏仍可见并可显式点选）
        if !builtInTemplateItems.isEmpty {
            let uninsertedTemplates = builtInTemplateItems.filter { !mergedSeen.contains($0.text) }
            if !uninsertedTemplates.isEmpty {
                var insertAt = pinnedUserPrefixCount
                let engineSlice = merged[pinnedUserPrefixCount...]
                if engineSlice.contains(where: { $0.isLegitimateChineseMatch }) {
                    var protectedCount = 0
                    for item in engineSlice {
                        if item.isLegitimateChineseMatch && protectedCount < 4 {
                            insertAt += 1
                            protectedCount += 1
                        } else {
                            break
                        }
                    }
                    if protectedCount == 0 {
                        insertAt = min(pinnedUserPrefixCount + 1, merged.count)
                    }
                }
                for (offset, item) in uninsertedTemplates.enumerated() {
                    mergedSeen.insert(item.text)
                    merged.insert(item, at: min(insertAt + offset, merged.count))
                }
            }
        }

        // 3. 联系人上下文词库轻提权（保留用户快捷短语置顶，且完整保留每条候选的跨度与来源元数据！）
        if let contextBooster, merged.count > pinnedUserPrefixCount + 1 {
            let pinnedHead = Array(merged.prefix(pinnedUserPrefixCount))
            let reorderable = Array(merged.dropFirst(pinnedUserPrefixCount))
            let boostedTexts = contextBooster(reorderable.map(\.text))

            var lookup: [String: (index: Int, item: GoutouCandidateItem)] = [:]
            for (idx, item) in reorderable.enumerated() where lookup[item.text] == nil {
                lookup[item.text] = (idx, item)
            }

            var reordered: [GoutouCandidateItem] = []
            reordered.reserveCapacity(reorderable.count)
            var reorderedSeen = Set<String>()
            for (newIdx, word) in boostedTexts.enumerated() where !reorderedSeen.contains(word) {
                if var hit = lookup[word] {
                    reorderedSeen.insert(word)
                    if newIdx < hit.index {
                        hit.item.uiBoostedByContext = true
                    }
                    reordered.append(hit.item)
                }
            }
            for item in reorderable where !reorderedSeen.contains(item.text) {
                reorderedSeen.insert(item.text)
                reordered.append(item)
            }
            merged = pinnedHead + reordered
        }

        let finalItems = Array(merged.prefix(cap))
        return GoutouComposingSnapshot(
            revision: revision,
            documentID: documentID,
            modeTag: modeTag,
            rawInput: rawInput,
            pinyinDisplay: pinyinDisplay,
            items: finalItems,
            syllableOptions: syllableOptions,
            limit: limit
        )
    }
}

// MARK: - 内联高亮拼音（setMarkedText）去重与跨输入框防误写追踪器

struct GoutouMarkedTextTracker: Equatable {
    private(set) var isMarked: Bool = false
    private(set) var lastMarkedText: String? = nil
    private(set) var markedDocumentID: UUID? = nil

    /// 相同文档下相同内联拼音不重复调用 `setMarkedText`。
    mutating func beginSetMarkedText(_ text: String, documentID: UUID) -> Bool {
        if isMarked && lastMarkedText == text && markedDocumentID == documentID {
            return false
        }
        isMarked = true
        lastMarkedText = text
        markedDocumentID = documentID
        return true
    }

    /// 仅当标记确实属于当前文档时才向宿主 proxy 发送清空/取消标记，杜绝把旧框标记误写/误清到新输入框。
    mutating func beginClearMarkedText(forDocumentID documentID: UUID) -> Bool {
        let shouldTouchProxy = isMarked && (markedDocumentID == nil || markedDocumentID == documentID)
        isMarked = false
        lastMarkedText = nil
        markedDocumentID = nil
        return shouldTouchProxy
    }

    mutating func didCommitTextIntoHost() {
        isMarked = false
        lastMarkedText = nil
        markedDocumentID = nil
    }

    /// 宿主切换输入框时仅本地清零，严禁触碰新输入框的 markedText。
    mutating func didSwitchDocument(to newDocumentID: UUID) {
        if markedDocumentID != newDocumentID {
            isMarked = false
            lastMarkedText = nil
            markedDocumentID = nil
        }
    }

    /// 外部文本变更/选区变更/宿主清空时仅本地复位标记状态，绝不向宿主发送 `setMarkedText("")` 或删字。
    mutating func resetLocally() {
        isMarked = false
        lastMarkedText = nil
        markedDocumentID = nil
    }
}

// MARK: - v5.0.21 手感止血纯逻辑守卫（2.3 回车防误发 / 2.4 空格光标状态机 / 2.6 外部变动防残留 / 2.7 长按删停）

/// 2.3 回车/换行防误发守卫：
/// - 有拼音时回车只上屏，上屏后 0.4 秒内再次回车忽略；
/// - 九键「重输」切回「换行」后 0.4 秒内按换行忽略；
/// - 普通无拼音状态下的回车/发送与空闲换行零延迟、绝不误吞。
struct GoutouReturnKeyGuard: Equatable {
    static let cooldownSeconds: TimeInterval = 0.4

    private(set) var returnBlockedUntil: TimeInterval = 0
    private(set) var contextNewlineBlockedUntil: TimeInterval = 0

    mutating func didCommitComposingViaReturn(now: TimeInterval) {
        returnBlockedUntil = now + Self.cooldownSeconds
    }

    func shouldAllowReturn(now: TimeInterval) -> Bool {
        now >= returnBlockedUntil
    }

    mutating func didTransitionNineKeyContextToNewline(now: TimeInterval) {
        contextNewlineBlockedUntil = now + Self.cooldownSeconds
    }

    func shouldAllowContextNewline(now: TimeInterval) -> Bool {
        now >= contextNewlineBlockedUntil
    }

    mutating func reset() {
        returnBlockedUntil = 0
        contextNewlineBlockedUntil = 0
    }
}

/// 2.4 空格键纯状态机：
/// - 未进入光标模式且在按键附近（< 60pt）抬起 → 一律触发空格，绝不丢键；
/// - 仅在无拼音时，长按或横向位移 ≥ 18pt 才进入光标移动模式；
/// - 有拼音时严禁进入光标模式。
struct GoutouSpacebarStateMachine: Equatable {
    static let cursorActivationDistance: CGFloat = 18
    /// 未进入光标模式时，滑出这个距离才视为放弃；拼音态手指漂移不得丢空格。
    static let tapCancelDistance: CGFloat = 60
    static let cursorStepPoints: CGFloat = 12
    static let longPressDuration: TimeInterval = 0.35

    private(set) var isTracking: Bool = false
    private(set) var startedWhileComposing: Bool = false
    private(set) var isInCursorMode: Bool = false
    private(set) var didMoveCursor: Bool = false
    private var startPoint: CGPoint = .zero
    private var lastPoint: CGPoint = .zero
    private var maxDistance: CGFloat = 0
    private var accumX: CGFloat = 0

    mutating func begin(at point: CGPoint, isComposing: Bool) {
        isTracking = true
        startedWhileComposing = isComposing
        isInCursorMode = false
        didMoveCursor = false
        startPoint = point
        lastPoint = point
        maxDistance = 0
        accumX = 0
    }

    /// 返回本次移动应产生的光标偏移量（0 表示未移动）以及是否刚进入光标模式。
    mutating func move(to point: CGPoint, isComposing: Bool) -> (cursorOffset: Int, enteredCursorMode: Bool) {
        guard isTracking else { return (0, false) }
        let dxFromStart = point.x - startPoint.x
        let dyFromStart = point.y - startPoint.y
        let dist = hypot(dxFromStart, dyFromStart)
        if dist > maxDistance { maxDistance = dist }

        if isComposing || startedWhileComposing {
            lastPoint = point
            return (0, false)
        }

        if !isInCursorMode {
            if abs(dxFromStart) >= Self.cursorActivationDistance {
                isInCursorMode = true
                let stepOffset = dxFromStart > 0 ? 1 : -1
                didMoveCursor = true
                accumX = 0
                lastPoint = point
                return (stepOffset, true)
            }
            lastPoint = point
            return (0, false)
        }

        accumX += (point.x - lastPoint.x)
        lastPoint = point
        if abs(accumX) >= Self.cursorStepPoints {
            let offset = Int(accumX / Self.cursorStepPoints)
            accumX -= CGFloat(offset) * Self.cursorStepPoints
            if offset != 0 {
                didMoveCursor = true
            }
            return (offset, false)
        }
        return (0, false)
    }

    /// 长按计时到期：仅无拼音且尚未大幅移动时进入光标模式。
    mutating func triggerLongPress(isComposing: Bool) -> Bool {
        guard isTracking, !isInCursorMode, !isComposing, !startedWhileComposing else { return false }
        guard maxDistance < Self.cursorActivationDistance else { return false }
        isInCursorMode = true
        accumX = 0
        return true
    }

    /// 手指抬起：返回是否应当触发空格。
    mutating func end(at point: CGPoint?) -> Bool {
        guard isTracking else { return false }
        let wasCursorMode = isInCursorMode
        let dist: CGFloat
        if let pt = point {
            dist = hypot(pt.x - startPoint.x, pt.y - startPoint.y)
        } else {
            dist = maxDistance
        }
        reset()
        guard !wasCursorMode else { return false }
        return dist < Self.tapCancelDistance
    }

    mutating func cancel() {
        reset()
    }

    mutating func reset() {
        isTracking = false
        startedWhileComposing = false
        isInCursorMode = false
        didMoveCursor = false
        startPoint = .zero
        lastPoint = .zero
        maxDistance = 0
        accumX = 0
    }
}

/// 2.7 长按删除守卫：从拼音态开始的长按，删到拼音空即止，绝不侵入正文；须松手重按才删正文。
struct GoutouDeleteRepeatGuard: Equatable {
    private(set) var startedWhileComposing: Bool = false

    mutating func beginPress(isComposing: Bool) {
        startedWhileComposing = isComposing
    }

    func shouldContinueRepeat(isCurrentlyComposing: Bool) -> Bool {
        if startedWhileComposing {
            return isCurrentlyComposing
        }
        return true
    }

    mutating func endPress() {
        startedWhileComposing = false
    }
}

/// 2.6 宿主外部文本变化判定器：区分「键盘自身 setMarkedText 回声」与「宿主清空/点到别处/外部改写」，
/// 绝不在普通打字时误清拼音，也绝不在外部改动时误删用户已有正文。
enum GoutouComposingExternalResetEvaluator {
    /// 文本是否为当前拼音的回声（相同，或滞后的前缀/删字前的旧版本）。
    static func isPinyinEcho(_ text: String, marked: String) -> Bool {
        guard !text.isEmpty, !marked.isEmpty else { return false }
        func letters(_ s: String) -> String { s.lowercased().filter { $0 != "'" && $0 != " " } }
        if text == marked { return true }
        let a = letters(text), b = letters(marked)
        guard !a.isEmpty, a.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        return b.hasPrefix(a) || a.hasPrefix(b)
    }

    static func shouldResetComposingLocally(
        isComposing: Bool,
        isSecureField: Bool,
        withinOwnMutationWindow: Bool,
        baseBeforeComposing: String,
        baseAfterComposing: String,
        lastMarkedText: String?,
        currentBefore: String,
        currentAfter: String,
        currentSelected: String,
        hostEchoedMarkedText: Bool = false
    ) -> Bool {
        guard isComposing, !isSecureField else { return false }
        let marked = lastMarkedText ?? ""
        // 用户主动框选了已有文本：立刻本地复位拼字，绝不覆盖选区
        // （部分宿主会把 markedText 当作选中文字上报，不算框选）
        if !currentSelected.isEmpty && !isPinyinEcho(currentSelected, marked: marked) {
            return true
        }
        // 刚刚由我们自己发出的 setMarkedText/insertText 回声窗口内，除宿主已明显从非空清空外不误判
        if withinOwnMutationWindow {
            if !baseBeforeComposing.isEmpty && currentBefore.isEmpty && currentAfter.isEmpty {
                return true
            }
            return false
        }
        // 1. 宿主被清空（如微信发送 / 搜索框 × 清空）
        if currentBefore.isEmpty && currentAfter.isEmpty {
            // 空输入框里刚起拼：有的宿主从不上报 markedText，与“被清空”无法区分；只有见过回声才认定为清空。
            if baseBeforeComposing.isEmpty && baseAfterComposing.isEmpty && !hostEchoedMarkedText {
                return false
            }
            return true
        }
        // 2. 光标后的正文发生变化（典型：用户点到正文中间别处，afterText 变长或变化）
        if currentAfter != baseAfterComposing {
            return true
        }
        // 3. 光标前的文本不再与「起拼前文本」或「起拼前文本 + markedText」兼容
        if currentBefore == baseBeforeComposing {
            return false
        }
        // 宿主回声滞后时，正文后面跟的是更早一版拼音，仍属于自己的输入
        if currentBefore.hasPrefix(baseBeforeComposing),
           isPinyinEcho(String(currentBefore.dropFirst(baseBeforeComposing.count)), marked: marked) {
            return false
        }
        if !marked.isEmpty {
            if currentBefore == baseBeforeComposing + marked {
                return false
            }
            if currentBefore.hasSuffix(marked) {
                return false
            }
        }
        return true
    }
}

// MARK: - 手机输入会话、文档/修订追踪与外部异步回传防打断守卫

struct GoutouDeferredLiveInboxUpdate: Equatable {
    let snapshot: GoutouLiveInboxSnapshot
    let documentID: UUID
    let receivedAt: Date
    let ttlSeconds: TimeInterval

    func isExpired(at now: Date) -> Bool {
        now.timeIntervalSince(receivedAt) > ttlSeconds
    }
}

struct GoutouDeferredBridgeUpdate {
    let payload: GoutouBridgePayload
    let documentID: UUID
    let receivedAt: Date
    let bridgeDefaults: UserDefaults

    func isExpired(at now: Date) -> Bool {
        if let exp = payload.expiresAt, now > exp {
            return true
        }
        return now.timeIntervalSince(receivedAt) > GoutouSmartBridge.maxPasteboardTTLSeconds
    }
}

enum GoutouLiveInboxDeliveryDecision: Equatable {
    case dropUnchanged
    case dropStaleRevision
    case dropWrongDocument
    case deferUntilIdle
    case retainOtherContactPassive
    case applyStopProtectionOnly
    case applyNow
}

enum GoutouBridgeDeliveryDecision: Equatable {
    case dropDuplicateDeferred
    case deferUntilIdle
    case applyStopProtectionOnly
    case applyNow
}

struct GoutouTypingInterruptionGuard {
    private(set) var sessionID: UUID
    private(set) var documentID: UUID
    private(set) var draftRevision: UInt64 = 0
    private(set) var lastAppliedLiveInboxRevision: Int = 0
    var markedTextTracker = GoutouMarkedTextTracker()

    private(set) var deferredLiveInbox: GoutouDeferredLiveInboxUpdate? = nil
    private(set) var deferredBridge: GoutouDeferredBridgeUpdate? = nil

    init(documentID: UUID = UUID(), sessionID: UUID = UUID()) {
        self.documentID = documentID
        self.sessionID = sessionID
    }

    mutating func bumpDraftRevision() {
        draftRevision &+= 1
    }

    /// 检测宿主输入框切换：更新文档与会话 ID、递增修订号、清空旧文档暂存更新并重置标记追踪（不写新框）。
    @discardableResult
    mutating func switchDocumentIfNeeded(to newDocumentID: UUID) -> Bool {
        guard newDocumentID != documentID else { return false }
        documentID = newDocumentID
        sessionID = UUID()
        draftRevision &+= 1
        markedTextTracker.didSwitchDocument(to: newDocumentID)
        deferredLiveInbox = nil
        deferredBridge = nil
        return true
    }

    /// 当前是否处于用户正在输入/选词/编辑草稿的受保护窗口。
    static func isInputBusy(
        isComposing: Bool,
        isSelectingCandidates: Bool,
        isPrivateInput: Bool,
        hasNonEmptyHostDraft: Bool,
        isTypingToolOverlayOpen: Bool
    ) -> Bool {
        isComposing || isSelectingCandidates || isPrivateInput || hasNonEmptyHostDraft || isTypingToolOverlayOpen
    }

    /// 校验异步任务回包是否仍属于当前会话、文档与（可选）草稿修订号。
    func isValidAsyncContext(
        capturedSessionID: UUID,
        capturedDocumentID: UUID,
        capturedDraftRevision: UInt64? = nil
    ) -> Bool {
        guard capturedSessionID == sessionID, capturedDocumentID == documentID else {
            return false
        }
        if let expectedDraft = capturedDraftRevision, expectedDraft != draftRevision {
            return false
        }
        return true
    }

    /// 仲裁 PC 微信无感伴侣回传快照：
    /// - 错文档 / 旧修订直接丢弃；
    /// - 正在拼字、选词或编辑草稿时仅暂存（同一明确联系人遇明确停联红线仍保留停联保护）；
    /// - 空闲且未锁定任何人：直接展示（调用方随即锁定此人）；
    /// - 已锁定 A：只有 A 或用户主动切人可立即展示，其他联系人仅被动留存列表，绝不抢切当前对象！
    /// - `isFullResync`：长轮询重新要的全量（换输入框 / 换人 / 电脑端重置后），同版本或更低版本也要接受。
    mutating func evaluateLiveInbox(
        _ snap: GoutouLiveInboxSnapshot,
        capturedDocumentID: UUID,
        userInitiatedSwitch: Bool,
        isBusy: Bool,
        isSameExplicitContact: Bool,
        isExplicitStop: Bool,
        canAutoBind: Bool = false,
        isFullResync: Bool = false,
        now: Date = Date()
    ) -> GoutouLiveInboxDeliveryDecision {
        guard capturedDocumentID == documentID else { return .dropWrongDocument }
        guard !snap.unchanged else { return .dropUnchanged }
        if isFullResync {
            lastAppliedLiveInboxRevision = min(lastAppliedLiveInboxRevision, max(0, snap.revision - 1))
        }
        if !userInitiatedSwitch && snap.revision <= lastAppliedLiveInboxRevision {
            return .dropStaleRevision
        }
        if userInitiatedSwitch {
            lastAppliedLiveInboxRevision = max(lastAppliedLiveInboxRevision, snap.revision)
            if deferredLiveInbox?.snapshot.revision ?? 0 <= snap.revision {
                deferredLiveInbox = nil
            }
            return .applyNow
        }

        if isBusy {
            if isSameExplicitContact && isExplicitStop {
                lastAppliedLiveInboxRevision = max(lastAppliedLiveInboxRevision, snap.revision)
                return .applyStopProtectionOnly
            }
            let existingRev = deferredLiveInbox?.snapshot.revision ?? 0
            if snap.revision > existingRev {
                deferredLiveInbox = GoutouDeferredLiveInboxUpdate(
                    snapshot: snap,
                    documentID: documentID,
                    receivedAt: now,
                    ttlSeconds: 180
                )
            }
            return .deferUntilIdle
        }

        // 空闲态：绝不把 PC 侧其他联系人的最新来信擅自切换为 iOS 当前聊天对象
        if !isSameExplicitContact && !canAutoBind {
            lastAppliedLiveInboxRevision = max(lastAppliedLiveInboxRevision, snap.revision)
            return .retainOtherContactPassive
        }

        lastAppliedLiveInboxRevision = max(lastAppliedLiveInboxRevision, snap.revision)
        return .applyNow
    }

    /// 仲裁识屏 / App Group / 剪贴板桥接包：
    /// - 用户主动操作或完全空闲时立即应用；
    /// - 拼字/选词/编辑草稿期间：同人明确停联立即执行停联保护（不碰手动输入），其余有效包按文档暂存待空闲释放。
    mutating func evaluateBridgePayload(
        _ payload: GoutouBridgePayload,
        bridgeDefaults: UserDefaults,
        userInitiated: Bool,
        isBusy: Bool,
        isSameBoundContact: Bool,
        isExplicitStop: Bool,
        now: Date = Date()
    ) -> GoutouBridgeDeliveryDecision {
        if userInitiated || !isBusy {
            if let existing = deferredBridge, let incID = payload.eventID, existing.payload.eventID == incID {
                deferredBridge = nil
            }
            return .applyNow
        }
        if isSameBoundContact && isExplicitStop {
            return .applyStopProtectionOnly
        }
        if let existing = deferredBridge, let incID = payload.eventID, existing.payload.eventID == incID {
            return .dropDuplicateDeferred
        }
        let existingRev = deferredBridge?.payload.revision ?? 0
        let incomingRev = payload.revision ?? 0
        if deferredBridge == nil || incomingRev >= existingRev {
            deferredBridge = GoutouDeferredBridgeUpdate(
                payload: payload,
                documentID: documentID,
                receivedAt: now,
                bridgeDefaults: bridgeDefaults
            )
        }
        return .deferUntilIdle
    }

    /// 消息已经发出去：打字期间压下的旧候选回答的是上一轮，直接丢弃。
    mutating func discardDeferredUpdates() {
        deferredLiveInbox = nil
        deferredBridge = nil
    }

    /// 空闲安全释放暂存的桥接包（单次弹出，过期或错文档直接丢弃，绝不重复应用）。
    mutating func popReleasableDeferredBridge(now: Date = Date()) -> GoutouDeferredBridgeUpdate? {
        guard let item = deferredBridge else { return nil }
        deferredBridge = nil
        guard item.documentID == documentID, !item.isExpired(at: now) else {
            return nil
        }
        return item
    }

    /// 空闲安全释放暂存的 PC 收件箱快照（单次弹出，过期/错文档/旧修订直接丢弃，绝不重复应用）。
    mutating func popReleasableDeferredLiveInbox(now: Date = Date()) -> GoutouLiveInboxSnapshot? {
        guard let item = deferredLiveInbox else { return nil }
        deferredLiveInbox = nil
        guard item.documentID == documentID,
              !item.isExpired(at: now),
              item.snapshot.revision > lastAppliedLiveInboxRevision else {
            return nil
        }
        return item.snapshot
    }

    mutating func clearDeferredUpdates() {
        deferredLiveInbox = nil
        deferredBridge = nil
    }
}
