import UIKit

/// 「记一条」：想到什么说什么，电脑在后台拆成几条；电脑不在或拆不出来就存原话，不会丢。
extension KeyboardViewController {

    /// 记给谁，按下「记下」那一刻就定死，等结果时切了人也不会记错
    struct NoteTarget: Codable {
        let key: String
        let personID: UUID?
        let name: String
        /// false = 没认出具体的人，用的是键盘默认档案
        let isNamed: Bool
    }

    private struct PendingNote: Codable {
        let id: UUID
        let target: NoteTarget
        let text: String
        let at: Date
    }

    private static let pendingNotesKey = "goutou.keyboard.pending_notes.v1"

    private var pendingNotes: [PendingNote] {
        get { goalDefaults.data(forKey: Self.pendingNotesKey).flatMap { try? JSONDecoder().decode([PendingNote].self, from: $0) } ?? [] }
        set { goalDefaults.set(try? JSONEncoder().encode(Array(newValue.suffix(12))), forKey: Self.pendingNotesKey) }
    }

    // MARK: 入口

    func openNoteInput() {
        if activeSmartPersonName == nil && !activeLiveContacts.isEmpty {
            isShowingLiveContactSwitcher = true
            contactPickerMode = .forNote
            refreshTopBarAndComposing()
            return
        }
        isShowingLiveContactSwitcher = false
        isPrivateAgentInputActive = true
        isPrivateGoalInputMode = false
        isPrivateNoteInputMode = true
        privateAgentQuery = ""
        refreshTopBarAndComposing()
    }

    func rememberNote(_ raw: String) {
        guard let spoken = GoutouMemoryNote.verbatim(raw) else {
            refreshTopBarAndComposing()
            return
        }
        let target = NoteTarget(
            key: currentStoragePersonKey(),
            personID: currentEffectivePersonID,
            name: currentPersonName,
            isNamed: activeSmartPersonName != nil
        )
        guard hasFullAccess, let cfg = config, cfg.hasBrainServer, isBrainReachable else {
            commitNotes([spoken], to: target)
            showNoteResult(count: 1, target: target)
            return
        }
        let pending = PendingNote(id: UUID(), target: target, text: raw, at: Date())
        pendingNotes.append(pending)
        refreshTopBarAndComposing()
        weTypeTopBar?.render(.notice("📝 记下了，正在分条…"))
        Task { [weak self] in
            let notes = await GoutouSovereignBrainClient.parseMemoryNotes(
                config: cfg,
                text: spoken.content,
                person: target.name,
                save: target.isNamed
            )
            await MainActor.run { self?.finishPendingNote(pending.id, notes: notes) }
        }
    }

    private func finishPendingNote(_ id: UUID, notes: [GoutouMemoryNote]) {
        // 已经按原话存过了（键盘中途被收掉又打开），别再存第二遍
        guard let pending = pendingNotes.first(where: { $0.id == id }) else { return }
        pendingNotes.removeAll { $0.id == id }
        let final = notes.isEmpty ? [GoutouMemoryNote.verbatim(pending.text)].compactMap { $0 } : notes
        commitNotes(final, to: pending.target)
        showNoteResult(count: final.count, target: pending.target)
    }

    /// 上次没等到结果键盘就被系统收掉的，按原话补存
    func flushAbandonedNotes(now: Date = Date()) {
        for pending in pendingNotes where now.timeIntervalSince(pending.at) > 45 {
            finishPendingNote(pending.id, notes: [])
        }
    }

    private func showNoteResult(count: Int, target: NoteTarget) {
        guard activeOverlay == .none, !isPanelVisible, !isTypingOrEditingDraft, !isPrivateAgentInputActive else { return }
        refreshTopBarAndComposing()
        let text = target.isNamed ? "📝 记住了 \(count) 条 · \(target.name.prefix(6))" : "📝 记住了 \(count) 条"
        weTypeTopBar?.render(.notice(text))
        // 看一眼就行，别一直挡着候选
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.weTypeTopBar?.isShowingNotice(text) == true else { return }
            self.refreshTopBarAndComposing()
        }
    }

    // MARK: 存

    /// 存到键盘本地（立刻生效）、活体档案，并排队交给主 App
    @discardableResult
    func commitNotes(_ notes: [GoutouMemoryNote], to target: NoteTarget) -> [GTPlanConstraintSummary] {
        let mine = notes.filter(\.isAboutMe).map(\.content)
        if !mine.isEmpty {
            selfProfile.recentLifeStatus = ([selfProfile.recentLifeStatus] + mine).filter { !$0.isEmpty }.joined(separator: "；")
            selfProfile.save()
        }
        let theirs = notes.filter { !$0.isAboutMe }
        guard !theirs.isEmpty else { return [] }

        for note in theirs.reversed() { appendLocalPersonMemory(note.storedLine, for: target.key) }
        if !target.isNamed {
            for note in theirs { _ = try? GoutouMemoryRepository.addMemory(content: note.content, personID: activeProfileID, sourceType: .manual) }
            memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        }
        let constraints = theirs.compactMap { GTInsightSynthesizer.extractDynamicConstraint(fromMemory: $0.content) }
        if !constraints.isEmpty { _ = keyboardConstraintLedger.upsert(constraints, for: target.key) }
        let lasting = theirs.filter { $0.expiresAt == nil }.map(\.content)
        if let pid = target.personID, !lasting.isEmpty || !constraints.isEmpty {
            _ = workspaceForAgent.patchDossier(
                personID: pid,
                fallbackName: target.name,
                reason: "键盘记一条",
                addFacts: lasting,
                addConstraints: constraints
            )
        }
        refreshContextLexiconBooster()
        _ = GoutouAppGroupDeltaBridge.appendDelta(GoutouKeyboardSyncDelta(
            personID: target.personID,
            personName: target.name,
            addedMemories: theirs.map(\.content),
            addedConstraints: constraints,
            memoryNotes: target.isNamed ? theirs : nil
        ))
        return constraints
    }

    // MARK: 拿不准在跟谁聊

    /// 电脑不敢认定是谁：列出几个人让你点，绝不猜。每个输入框只问一次。
    func askWhoIfNeeded(_ snap: GoutouLiveInboxSnapshot) -> Bool {
        guard !didAskWho, !snap.suggestedContacts.isEmpty, activeOverlay == .none, !isPanelVisible,
              !isTypingOrEditingDraft, !isPrivateAgentInputActive else { return false }
        guard !isShowingLiveContactSwitcher || contactPickerMode == .unsure else { return true }
        suggestedLiveContacts = snap.suggestedContacts.compactMap { name in
            activeLiveContacts.first { $0.contactName == name }
        }
        guard !suggestedLiveContacts.isEmpty else { return false }
        isShowingLiveContactSwitcher = true
        contactPickerMode = .unsure
        refreshTopBarAndComposing()
        return true
    }
}
