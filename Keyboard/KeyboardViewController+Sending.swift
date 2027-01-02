import UIKit

/// 采用与实发：插入候选、核对最后真正发出去的那句并回报。
/// 从 KeyboardViewController.swift 拆出来，行为不变；状态仍放在主控制器里。
extension KeyboardViewController {

    /// v5.0.17：选词删改实发闭环上报（供 PC 私有大脑与真实绿色 `.me` 气泡核验，自动写入 `edit_pairs` 进化真实口癖）。
    func flushSentFeedbackIfEligible(finalText: String, triggerSource: String) {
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
    func captureOutgoingSentenceIfEligible() {
        if textDocumentProxy.isSecureTextEntry == true { return }
        let raw = effectiveHostDraftBeforeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        // 回车是「换行」的输入框里，按回车不等于发出去；真发送由「输入框瞬间清空」识别
        if textDocumentProxy.returnKeyType == .send, !raw.isEmpty {
            lastObservedHostDraftBefore = ""
            noteMessageSent(raw)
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
    func insertSmartBurstReply(_ rawReply: String) {
        guard !isCurrentContactSuppressed else {
            clearAllSuggestionsAndCandidatesForStop(reason: "对方已明确拒绝联系，已停止插入候选。")
            refreshDeluxeHub()
            refreshTopBarAndComposing()
            return
        }
        activeStreamHandle?.cancel()
        activeStreamHandle = nil
        isStreamingCandidates = false
        let bubbles = GoutouToneDNA.splitIntoBubbles(GoutouVoice.insertable(rawReply), enabled: keyboardPrefs.multiBubbleEnabled)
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
}
