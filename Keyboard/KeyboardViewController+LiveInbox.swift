import UIKit

/// 实聊同步：长轮询、认人、让位、在线状态。
/// 从 KeyboardViewController.swift 拆出来，行为不变；状态仍放在主控制器里。
extension KeyboardViewController {

    // MARK: - v5.0.10/v5.0.14 PC 微信无感伴侣实时收件箱（自动追焦切换联系人 + 零截屏出句）

    func syncLiveInboxFromBrainServer(force: Bool, userRequested: Bool = false) {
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

    func switchLiveContactFromBrainServer(_ contactName: String, waitForReplies: Bool = true) {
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
        liveSwitchGeneration += 1
        let generation = liveSwitchGeneration
        Task { [weak self] in
            guard let snap = await GoutouSovereignBrainClient.setLiveFocus(
                config: cfg,
                contactName: contactName,
                waitForReplies: waitForReplies,
                timeoutSeconds: 28.0
            ) else {
                await MainActor.run {
                    guard self?.liveSwitchGeneration == generation else { return }
                    self?.isLiveReplyGenerating = false
                    self?.deluxeBanner = "⚠️ 切换「\(contactName)」超时，请确认电脑端私有大脑在线后重试"
                    self?.refreshDeluxeHub()
                    self?.refreshTopBarAndComposing()
                }
                return
            }
            await MainActor.run {
                guard let self, self.liveSwitchGeneration == generation else { return }
                self.applyLiveInboxSnapshot(snap, userInitiatedSwitch: true, capturedDocumentID: capturedDocID)
            }
        }
    }

    @MainActor
    func applyLiveInboxSnapshot(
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
        if isCurrentInbox { followNewRemarks(snap.renamed) }
        if !userInitiatedSwitch && confirmContactFromSentMessage(now: now) { return }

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
        // 电脑拿不准你打开的是谁的聊天：不猜，让你点
        let isUnsureWho = !userInitiatedSwitch && !isLiveContactLocked && !snap.contactCertain
        let canAutoBind = !isUnsureWho && !isLiveContactLocked && !isExplicitStop && hasSomethingToShow && isChatLikeInputField
        let decision = typingSessionGuard.evaluateLiveInbox(
            snap,
            capturedDocumentID: sourceDocumentID,
            userInitiatedSwitch: userInitiatedSwitch,
            isBusy: isTypingOrEditingDraft || (!userInitiatedSwitch && weTypeTopBar?.isUserTouchingReplies == true),
            isSameExplicitContact: isSameExplicitContact && (!isUnsureWho || isExplicitStop),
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
            if isUnsureWho && askWhoIfNeeded(snap) { return }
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
            if contactPickerMode == .unsure { isShowingLiveContactSwitcher = false }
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
        activeLivePlan = thread.plan
        activeLiveHint = thread.hint
        activeLiveWant = thread.want
        activeLiveReview = thread.review
        activeDraftNote = thread.draftNote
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

    var isBrainReachable: Bool {
        (config?.hasBrainServer == true || liveInboxFetchForTesting != nil) && brainReachability != .offline
    }

    /// 电脑已知离线、而手机自己配了模型：直接走手机，不再干等 28 秒
    func shouldAskBrainServer(_ cfg: GoutouConfig) -> Bool {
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
    func isSameLiveContact(name: String, personID: UUID?) -> Bool {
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
    func updateLiveInboxPolling() {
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

    func collapseSmartRepliesForTyping() {
        guard !areSmartRepliesCollapsed, draftLengthBeforeRewrite == 0, pendingBurstQueue.isEmpty,
              isStreamingCandidates || !activeSmartReplies.isEmpty else { return }
        areSmartRepliesCollapsed = true
    }

    /// 这一轮已经回了：屏上和暂存的候选都答的是旧消息，全部作废。
    func discardSuggestionsForAnsweredTurn() {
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
    func releaseDeferredExternalUpdatesIfIdle(now: Date = Date()) {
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
}
