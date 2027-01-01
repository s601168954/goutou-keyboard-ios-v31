import UIKit

/// 认人：苹果不让键盘看聊天标题，所以不猜。
/// 1. 拿不准时把每个人和给 TA 的候选并排摆出来，点哪句就等于选了谁；
/// 2. 你发出一句后，在手机本地比对「电脑上谁的最新消息变成了这句」，认错就当场改过来。你打的字不上传。
extension KeyboardViewController {

    struct PendingSentMessage {
        let text: String
        let documentID: UUID
        let at: Date
        /// 发出那一刻各人的最新消息，用来排除「本来就是这句」
        let previewsBefore: [String: String]
    }

    // MARK: 拿不准：并排摆出来

    /// 每个输入框只问一次。返回 true = 名单已经摆上，别再画别的。
    func askWhoIfNeeded(_ snap: GoutouLiveInboxSnapshot) -> Bool {
        guard !didAskWho, !snap.suggestedContacts.isEmpty, activeOverlay == .none, !isPanelVisible,
              !isTypingOrEditingDraft, !isPrivateAgentInputActive else { return false }
        guard !isShowingLiveContactSwitcher || contactPickerMode == .unsure else { return true }
        guard weTypeTopBar?.isUserTouchingReplies != true else { return true }
        let items = snap.suggestedContacts.map { name in
            WeTypeTopBarView.WhoItem(
                name: name,
                reply: snap.suggestedThreads.first { $0.contactName == name }.flatMap { sanitizeSmartReplies($0.replies).first }
            )
        }
        suggestedThreads = snap.suggestedThreads
        // 名单在手指底下换了：马上点的那一下不算
        if items != suggestedWho { lastAutoCandidateSwapAt = currentMediaTime() }
        suggestedWho = items
        isShowingLiveContactSwitcher = true
        contactPickerMode = .unsure
        refreshTopBarAndComposing()
        return true
    }

    /// 点了名字：手里已经有 TA 的候选就立刻全部展开，不用等电脑
    func bindFromSuggestion(_ contactName: String) -> Bool {
        guard let thread = suggestedThreads.first(where: { $0.contactName == contactName }), !thread.replies.isEmpty else { return false }
        didAskWho = true
        isShowingLiveContactSwitcher = false
        applyLiveInboxSnapshot(
            GoutouLiveInboxSnapshot(
                unchanged: false,
                revision: lastLiveInboxRevision,
                activeContact: contactName,
                activeContacts: activeLiveContacts,
                activeThread: thread,
                companionState: "ok",
                companionDetail: "",
                llmConfigured: true
            ),
            userInitiatedSwitch: true
        )
        if hasFullAccess, let cfg = config, cfg.hasBrainServer {
            Task { _ = await GoutouSovereignBrainClient.setLiveFocus(config: cfg, contactName: contactName, timeoutSeconds: 8) }
        }
        return true
    }

    /// 点了某人的那句候选：选人和采用一步完成
    func adoptSuggestion(_ reply: String, for contactName: String) {
        guard currentMediaTime() - lastAutoCandidateSwapAt >= Self.autoCandidateTapShieldSeconds,
              bindFromSuggestion(contactName), let bar = weTypeTopBar else { return }
        weTypeTopBar(bar, didSelectSmartReply: reply, isRewrite: false)
    }

    // MARK: TA 是你的谁

    private static let relationsKey = "goutou.keyboard.relations.v1"
    static let skippedRelation = "普通熟人"

    private func relationKey(_ name: String) -> String {
        GoutouContactNameSanitizer.clean(name).lowercased()
    }

    func savedRelation(for name: String) -> String? {
        (goalDefaults.dictionary(forKey: Self.relationsKey) as? [String: String])?[relationKey(name)]
    }

    /// 关系没标过才问；问过（包括跳过）就不再问
    func askRelationIfNeeded(for contactName: String) -> Bool {
        guard needsRelation(contactName) else { return false }
        relationPickerName = contactName
        return true
    }

    func needsRelation(_ contactName: String) -> Bool {
        let key = relationKey(contactName)
        return activeLiveContacts.first { relationKey($0.contactName) == key }?.needsRelation == true && savedRelation(for: contactName) == nil
    }

    /// 标一次，键盘、电脑、主 App 都跟着变
    func setRelation(_ relation: String, for contactName: String) {
        relationPickerName = nil
        let name = GoutouContactNameSanitizer.clean(contactName)
        var saved = (goalDefaults.dictionary(forKey: Self.relationsKey) as? [String: String]) ?? [:]
        saved[relationKey(name)] = relation
        goalDefaults.set(saved, forKey: Self.relationsKey)
        let skipped = relation == Self.skippedRelation
        let personID = activeLiveContacts.first { $0.contactName == contactName }.flatMap { UUID(uuidString: $0.personID) }
        if isSameLiveContact(name: name, personID: personID) {
            activeSmartPersonRelationship = skipped ? nil : relation
            activeLivePlan = nil
        }
        if !skipped {
            _ = GoutouAppGroupDeltaBridge.appendDelta(GoutouKeyboardSyncDelta(personID: personID, personName: name, relationship: relation))
        }
        guard hasFullAccess, let cfg = config, cfg.hasBrainServer, isBrainReachable else {
            refreshTopBarAndComposing()
            return
        }
        if skipped {
            refreshTopBarAndComposing()
            Task { _ = await GoutouSovereignBrainClient.setLiveRelation(config: cfg, contactName: contactName, relation: relation, waitForReplies: false, timeoutSeconds: 8) }
            return
        }
        let document = typingSessionGuard.documentID
        liveSwitchGeneration += 1
        let generation = liveSwitchGeneration
        weTypeTopBar?.render(.loading("按「\(relation)」想几句…"))
        Task { [weak self] in
            let snapshot = await GoutouSovereignBrainClient.setLiveRelation(config: cfg, contactName: contactName, relation: relation, waitForReplies: true)
            await MainActor.run {
                guard let self, self.liveSwitchGeneration == generation else { return }
                if let snapshot {
                    self.applyLiveInboxSnapshot(snapshot, userInitiatedSwitch: true, capturedDocumentID: document)
                } else {
                    self.refreshTopBarAndComposing()
                }
            }
        }
    }

    // MARK: 发出去以后：看这句落在谁那里

    func noteMessageSent(_ text: String) {
        guard textDocumentProxy.isSecureTextEntry != true, hasFullAccess || liveInboxFetchForTesting != nil || sentMatchEnabledForTesting,
              config?.hasBrainServer == true || liveInboxFetchForTesting != nil || sentMatchEnabledForTesting else { return }
        pendingSentMessage = PendingSentMessage(
            text: text,
            documentID: effectiveDocumentID,
            at: Date(),
            previewsBefore: Dictionary(activeLiveContacts.map { ($0.contactName, $0.latestPreview) }, uniquingKeysWith: { a, _ in a })
        )
    }

    /// 返回 true = 刚刚确认了是谁，这份快照里的候选可能是在「回答你自己那句」，不显示
    func confirmContactFromSentMessage(now: Date) -> Bool {
        guard let sent = pendingSentMessage else { return false }
        guard sent.documentID == effectiveDocumentID, now.timeIntervalSince(sent.at) < 60 else {
            pendingSentMessage = nil
            return false
        }
        guard !isTypingOrEditingDraft,
              let hit = GoutouSentMessageMatcher.match(sent: sent.text, contacts: activeLiveContacts, before: sent.previewsBefore) else { return false }
        pendingSentMessage = nil
        let personID = UUID(uuidString: hit.personID)
        if !isSameLiveContact(name: hit.contactName, personID: personID) {
            switchSmartContact(name: GoutouContactNameSanitizer.clean(hit.contactName), id: personID, bindGoal: personID != nil)
            isLiveContactAutoBound = true
        }
        isLiveContactLocked = true
        didAskWho = true
        if contactPickerMode == .unsure { isShowingLiveContactSwitcher = false }
        if pendingBurstQueue.isEmpty {
            activeSmartReplies = []
            activeReplyOptions = []
        }
        liveInboxNeedsFullSync = true
        onContactConfirmedForTesting?(hit.contactName)
        if hasFullAccess, let cfg = config, cfg.hasBrainServer {
            // 只说「TA 最新那条是我发的」，不带内容
            Task {
                _ = await GoutouSovereignBrainClient.postJSON(
                    config: cfg, path: "v1/live/answered",
                    body: ["contact_name": hit.contactName, "revision": hit.revision], timeout: 6
                )
            }
        }
        if !isActivelyComposingOrSelecting { refreshTopBarAndComposing() }
        return true
    }
}
