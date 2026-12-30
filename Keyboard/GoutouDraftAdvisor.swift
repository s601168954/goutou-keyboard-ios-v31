import Foundation

/// Local checks only. A scan can justify an editing hint, never a host edit or a network request.
struct GoutouDraftAdvisor {
    private var recent: (owner: UUID, signal: GTAgentSignal, until: Date)?
    private var recentInsight: (owner: UUID, insight: GTAgentInsightCapsule, until: Date)?
    private var editedAt: Date?
    private var impression: (slot: GoutouArbiterSlotCandidate, since: Date)?
    private var arbiter: GoutouTopBarArbiter
    private let defaults: UserDefaults
    private static let storageKey = "goutou.keyboard.noticeBudget.503"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        arbiter = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(GoutouTopBarArbiter.self, from: $0) } ?? GoutouTopBarArbiter()
        arbiter.lastRenderedSemanticID = nil
    }

    mutating func update(_ signal: GTAgentSignal?, for person: UUID?, expiresAt: Date?, now: Date = Date()) {
        guard let signal, let person, signal.reliable, let deadline = expiresAt, deadline > now else {
            recent = nil
            return
        }
        guard !signal.repeated else { return }
        recent = (person, signal, min(deadline, now.addingTimeInterval(300)))
    }

    mutating func updateInsight(_ insight: GTAgentInsightCapsule?, for person: UUID?, expiresAt: Date?, now: Date = Date()) {
        guard let insight, let person, insight.isSubstantive, let deadline = expiresAt, deadline > now else {
            recentInsight = nil
            return
        }
        recentInsight = (person, insight.sanitized(now: now), min(deadline, now.addingTimeInterval(300)))
    }

    mutating func invalidate() {
        recent = nil
        recentInsight = nil
        editedAt = nil
        impression = nil
        arbiter.lastRenderedSemanticID = nil
    }

    mutating func didEdit(sessionID: UUID, now: Date = Date()) {
        editedAt = now
        if let seen = impression {
            let delta = arbiter.recordImplicitIgnore(
                category: seen.slot.category, scopeKey: seen.slot.scopeKey,
                visibleMs: Int64(now.timeIntervalSince(seen.since) * 1000),
                nowSec: Int64(now.timeIntervalSince1970), sessionID: sessionID.uuidString
            )
            if delta > 0 { saveBudget() }
        }
        impression = nil
    }

    /// Hidden by composition, an explicit request or a panel. This isn't a negative vote.
    mutating func interrupted() {
        impression = nil
    }

    mutating func dismiss(now: Date = Date()) {
        guard let seen = impression else { return }
        _ = arbiter.recordExplicitClose(
            category: seen.slot.category, semanticID: seen.slot.semanticID,
            scopeKey: seen.slot.scopeKey, nowSec: Int64(now.timeIntervalSince1970)
        )
        impression = nil
        saveBudget()
    }

    mutating func accepted() {
        guard let seen = impression else { return }
        arbiter.recordAcceptedOrReenabled(category: seen.slot.category, scopeKey: seen.slot.scopeKey)
        impression = nil
        saveBudget()
    }

    private func saveBudget() {
        // Only IDs, timestamps and category counters. Never write user input or generated text.
        if let data = try? JSONEncoder().encode(arbiter) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    mutating func review(
        draft: String, owner: UUID?, sessionID: UUID, revision: UInt64,
        fallback: GoutouWhisperCue, now: Date = Date(),
        hasUnconfirmedSecondPart: Bool = false,
        memories: [String] = [],
        persistentConstraints: [GTPlanConstraintSummary] = []
    ) -> GoutouWhisperCue {
        guard !draft.isEmpty else {
            impression = nil
            if case .pendingCapsule = fallback { return fallback }
            return .silent
        }
        guard let edit = editedAt else { return .silent }
        let elapsed = Int64(now.timeIntervalSince(edit) * 1000)
        guard elapsed >= 900, !draft.hasPrefix("/") else { return .silent }
        let scope = owner?.uuidString ?? sessionID.uuidString
        var cue = fallback
        var category = "assist"
        var key = "\(sessionID.uuidString)-\(revision)"
        var priority = GoutouTopBarPriority.p4ProactiveInsight
        if case .riskAlert = fallback { priority = .p3HighCostConflict; category = "risk" }

        var triggeredHighCost = false

        // 1. C04：对方只提换店、未取消日期，用户却在打“那改天吧”
        if let recent, recent.owner == owner, recent.until > now,
           recent.signal.kind == .changePlace, draft.count <= 40,
           ["那改天吧", "那就改天", "改天吧", "下次再约", "那就算了", "那下次吧"].contains(draft.trimmingCharacters(in: .punctuationCharacters)) {
            let latest = GoutouSemanticEvaluation(act: .decline, scope: .place)
            if case .highCostConflict = GoutouDraftIntentClassifier.classify(draft: draft, lastSemantic: latest) {
                category = "plan-scope"
                priority = .p3HighCostConflict
                key = recent.signal.token
                cue = .riskAlert(
                    badge: "对方提到换店，这句像要改期",
                    reason: "先确认是否还保留原来的时间",
                    rewriteHint: "区分改地点和改时间，保留本人真实意愿，不擅自确定哪天或哪家店"
                )
                triggeredHighCost = true
            }
        }

        // 2. v5.0.5 硬约束实时碰撞拦截（整合瞬态洞察 + 跨会话持久约束账本 + 记忆动态泛化约束，不受 300s TTL 限制）
        if !triggeredHighCost {
            let insightConstraints: [GTPlanConstraintSummary] = {
                guard let ri = recentInsight, ri.owner == owner, ri.until > now else { return [] }
                return ri.insight.constraints
            }()
            let combinedModelConstraints = insightConstraints + persistentConstraints.filter { !$0.isExpired(at: now) }
            let mergedConstraints: [GTPlanConstraintSummary] = (memories.isEmpty && combinedModelConstraints.isEmpty)
                ? []
                : GTInsightSynthesizer.extractVerifiableConstraints(
                    messages: [],
                    memories: memories,
                    modelConstraints: combinedModelConstraints,
                    now: now
                )
            if let conflict = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: draft, constraints: mergedConstraints, now: now) {
                category = "hard-constraint"
                priority = .p3HighCostConflict
                key = "\(conflict.constraint.dimension)-\(conflict.constraint.label)"
                cue = .riskAlert(
                    badge: conflict.badge,
                    reason: conflict.reason,
                    rewriteHint: conflict.rewriteHint
                )
                triggeredHighCost = true
            }
        }

        // 3. C05：拆条第二段尚未证实发出，用户却反问“我不都说过了吗”
        if !triggeredHighCost && hasUnconfirmedSecondPart {
            if case .highCostConflict(let badge, let reason) = GoutouDraftIntentClassifier.classify(
                draft: draft,
                hasUnconfirmedSecondPart: true
            ) {
                category = "unconfirmed-part"
                priority = .p3HighCostConflict
                key = "c05-\(revision)"
                cue = .riskAlert(
                    badge: badge,
                    reason: reason,
                    rewriteHint: "先温和补一句说明即可，避免反问对方是不是没看"
                )
                triggeredHighCost = true
            }
        }

        // 4. v5.0.4 军师自省防二次冷淡：刚收回降温策略时，拦住过冷短敷衍
        if !triggeredHighCost,
           let ri = recentInsight, ri.owner == owner, ri.until > now,
           ri.insight.selfReflection != nil {
            let trimmed = draft.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            if ["随便", "哦", "算了", "随你", "行吧", "嗯"].contains(trimmed) {
                category = "self-reflection"
                priority = .p3HighCostConflict
                key = "refl-\(revision)"
                cue = .riskAlert(
                    badge: "刚收回降温策略 · 这句偏冷易加重误会",
                    reason: "上轮连续降温已引起冷淡担忧，改用自然带温度的表达更稳",
                    rewriteHint: "换一句自然真诚带温度的短回复，不端着也不讨好"
                )
                triggeredHighCost = true
            }
        }

        // 5. C08：用户已写出优质自然长原话且无高代价冲突时，压低被动续写打扰，保持安静
        if !triggeredHighCost, case .ghostContinue = cue {
            if draft.count >= 12,
               GoutouDraftIntentClassifier.classify(draft: draft) == .naturalOriginalGood {
                cue = .silent
            }
        }

        guard cue != .silent else { impression = nil; return .silent }
        let slot = GoutouArbiterSlotCandidate(priority: priority, category: category,
                                             semanticID: "\(scope)-\(category)-\(key)", scopeKey: scope)
        let result = arbiter.arbitrate(candidates: [slot], composerActive: false,
                                       stallMs: elapsed, nowSec: Int64(now.timeIntervalSince1970),
                                       sessionID: sessionID.uuidString)
        guard let visible = result.winner else { impression = nil; return .silent }
        if impression?.slot.semanticID != visible.semanticID { impression = (visible, now) }
        if result.chargedDelta > 0 { saveBudget() }
        return cue
    }
}
