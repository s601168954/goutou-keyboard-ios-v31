import Foundation

/// Local checks only. A scan can justify an editing hint, never a host edit or a network request.
struct GoutouDraftAdvisor {
    private var recent: (owner: UUID, signal: GTAgentSignal, until: Date)?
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

    mutating func invalidate() {
        recent = nil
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
        fallback: GoutouWhisperCue, now: Date = Date()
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
