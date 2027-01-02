import UIKit
import XCTest

/// v5.0.21 第 3 步「键盘零点击」：假电脑端推新消息，走真实的长轮询、认人、让位与上报链路。
@MainActor
final class LiveInboxZeroTapTests: XCTestCase {

    /// 假电脑端：和真服务一样，版本没变就挂着，变了立刻返回。
    @MainActor
    private final class FakeBrain {
        var snapshot: GoutouLiveInboxSnapshot?
        var failStatus: Int?
        private(set) var requests: [GoutouLiveInboxLongPoller.Request] = []

        func fetch(_ request: GoutouLiveInboxLongPoller.Request) async -> GoutouLiveInboxLongPoller.Response {
            requests.append(request)
            for _ in 0..<400 {
                if Task.isCancelled { return (nil, 0) }
                if let failStatus { return (nil, failStatus) }
                if let snapshot, request.sinceRevision != snapshot.revision { return (snapshot, 200) }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            return (nil, 0)
        }
    }

    private func snapshot(
        _ revision: Int,
        _ name: String,
        id: String = "",
        incoming: String = "周末有空吗",
        replies: [String],
        state: String = "ready",
        llm: Bool = true,
        others: [GoutouLiveContactSummary] = [],
        renamed: [String: String] = [:]
    ) -> GoutouLiveInboxSnapshot {
        GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: revision,
            activeContact: name,
            activeContacts: [
                GoutouLiveContactSummary(contactName: name, personID: id, unreadCount: 1, latestPreview: incoming, latestRole: "other", hasReplies: !replies.isEmpty, revision: revision)
            ] + others,
            activeThread: GoutouLiveThreadPayload(
                contactName: name,
                personID: id,
                messages: [GoutouChatClipboardMessage(role: .other, text: incoming)],
                replies: replies,
                replyOptions: replies.map { GoutouAgentReplyOption(tag: "答应", text: $0, expectedReaction: "") },
                analysis: "约周末",
                repliesFingerprint: "fp-\(name)-\(revision)",
                candidateIDs: replies.indices.map { "cand_\(revision)_\($0)" },
                replyState: state
            ),
            companionState: "ok",
            companionDetail: "",
            llmConfigured: llm,
            renamed: renamed
        )
    }

    private func makeController() -> (KeyboardViewController, UIWindow) {
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.view.layoutIfNeeded()
        let table = GoutouPinyinTable()
        table.load(charsText: "#rank\t我想你好\nwo\t我\nxiang\t想\nni\t你\nhao\t好\n", wordsText: "woxiang\t我想8\nnihao\t你好9\n")
        vc.setPinyinTableForTesting(table)
        vc.simulateDocumentSwitchForTesting(UUID())
        vc.hostDraftOverrideForTesting = ""
        return (vc, window)
    }

    private func spin(_ timeout: TimeInterval = 3, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    /// 端到端：推新消息 → 候选自己出现 → 刚换上 0.6 秒内点不动 → 采用 → 改几个字 → 发送 → 只上报 1 次；自己打的话不上报。
    func testNewMessageShowsCandidatesThenAdoptEditSendReportsExactlyOnce() {
        let (vc, window) = makeController()
        defer { vc.stopLiveInboxPollingForTesting(); window.isHidden = true }
        var clock = CACurrentMediaTime()
        vc.nowProviderForTesting = { clock }
        var reported: [(contact: String, id: String, orig: String, final: String)] = []
        vc.onSentFeedbackReportedForTesting = { contact, id, orig, final, _ in reported.append((contact, id, orig, final)) }

        let brain = FakeBrain()
        vc.startLiveInboxPollingForTesting { await brain.fetch($0) }
        XCTAssertTrue(spin { !brain.requests.isEmpty }, "键盘空闲时必须自己挂上请求")
        XCTAssertFalse(vc.isLiveContactLockedForTesting)

        brain.snapshot = snapshot(5, "小雨", replies: ["有空呀，想去哪"])
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting == ["有空呀，想去哪"] }, "新消息的候选应零点击出现")
        XCTAssertEqual(vc.currentPersonNameForTesting, "小雨")
        XCTAssertTrue(vc.isLiveContactLockedForTesting)

        vc.triggerSmartReplySelectForTesting("有空呀，想去哪")
        XCTAssertNil(vc.currentAdoptedDraftForTesting, "候选刚换上的 0.6 秒内点击不算数")
        clock += 0.7
        vc.triggerSmartReplySelectForTesting("有空呀，想去哪")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.candidateID, "cand_5_0")

        vc.hostDraftOverrideForTesting = "有空呀，去爬山不"
        vc.textDidChange(nil)
        XCTAssertFalse(vc.isLiveInboxPollingForTesting, "输入框有字就停掉请求")
        vc.triggerHostSendClearForTesting()
        XCTAssertEqual(reported.count, 1)
        XCTAssertEqual(reported.first?.contact, "小雨")
        XCTAssertEqual(reported.first?.id, "cand_5_0")
        XCTAssertEqual(reported.first?.final, "有空呀，去爬山不")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)
        XCTAssertTrue(vc.isLiveInboxPollingForTesting, "发完回到空闲要重新挂上")

        vc.hostDraftOverrideForTesting = "这句是我自己打的"
        vc.textDidChange(nil)
        vc.triggerHostSendClearForTesting()
        XCTAssertEqual(reported.count, 1, "没采用候选的话，一个字都不能上报")
    }

    /// 第一条先到就能点；后面两条补齐时第一条不动，也不触发防误点。
    func testFirstStreamedCandidateIsTappableWhileOthersArrive() {
        let (vc, window) = makeController()
        defer { vc.stopLiveInboxPollingForTesting(); window.isHidden = true }
        var clock = CACurrentMediaTime()
        vc.nowProviderForTesting = { clock }
        let brain = FakeBrain()
        vc.startLiveInboxPollingForTesting { await brain.fetch($0) }

        brain.snapshot = snapshot(5, "小雨", replies: ["有空呀"], state: "generating")
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting == ["有空呀"] }, "第一条写完就要上屏")
        clock += 0.7
        brain.snapshot = snapshot(6, "小雨", replies: ["有空呀", "想去哪", "我来挑地方"])
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting.count == 3 })
        XCTAssertEqual(vc.currentSmartRepliesForTesting.first, "有空呀")
        vc.triggerSmartReplySelectForTesting("有空呀")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.candidateID, "cand_6_0", "补齐后面两条不该让第一条点不动")
    }

    /// 半句续写：接着已打的字往后补，一个字不改；连着 5 次没点当天就歇着。
    func testHalfSentenceContinuationFromReadyCandidatesAndFatigue() throws {
        let replies = ["有空呀，想去哪", "周六可以，我来接你"]
        XCTAssertEqual(GoutouSemanticTabEngine.continueFromCandidates(draft: "有空呀", candidates: replies)?.appendText, "，想去哪")
        XCTAssertEqual(GoutouSemanticTabEngine.continueFromCandidates(draft: "有空呀，", candidates: replies)?.appendText, "想去哪")
        XCTAssertEqual(GoutouSemanticTabEngine.continueFromCandidates(draft: "周六可以我", candidates: replies)?.appendText, "来接你")
        XCTAssertNil(GoutouSemanticTabEngine.continueFromCandidates(draft: "有空呀，想去哪", candidates: replies))
        XCTAssertNil(GoutouSemanticTabEngine.continueFromCandidates(draft: "没空", candidates: replies))

        let suite = "test.fatigue.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        for _ in 0..<5 { GoutouContinuationFatigue.noteShown(defaults: defaults, now: now) }
        XCTAssertTrue(GoutouContinuationFatigue.isResting(defaults: defaults, now: now))
        XCTAssertFalse(GoutouContinuationFatigue.isResting(defaults: defaults, now: now.addingTimeInterval(86400)))
        GoutouContinuationFatigue.noteAccepted(defaults: defaults, now: now)
        XCTAssertFalse(GoutouContinuationFatigue.isResting(defaults: defaults, now: now))
    }

    /// 「问军师」的完整回答进对话；等回答时换了输入框就不弹出来。
    func testAskAnswerIsShownInFullOnlyInTheSameField() throws {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        let doc = UUID()
        vc.simulateDocumentSwitchForTesting(doc)
        let long = String(repeating: "这话是在试探你有没有空。", count: 8)
        let parsed = try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: [
            "ok": true, "revision": 3, "active_contact": "小雨",
            "active_thread": ["contact_name": "小雨", "replies": ["有空呀"], "answer": long],
        ] as [String: Any]))
        let thread = try XCTUnwrap(parsed.activeThread)
        XCTAssertEqual(thread.answer, long)

        vc.showBrainAnswerForTesting(thread, query: "什么意思", capturedDocumentID: UUID())
        XCTAssertFalse(vc.currentAgentChatMessagesForTesting.contains { $0.text == long })
        vc.showBrainAnswerForTesting(thread, query: "什么意思", capturedDocumentID: doc)
        let shown = vc.currentAgentChatMessagesForTesting.suffix(2)
        XCTAssertEqual(shown.map(\.text), ["什么意思", long])
        XCTAssertEqual(shown.last?.suggestedLines, ["有空呀"])
    }

    /// 已锁定 A：A 的新候选直接更新；B 来消息不切人，只亮未读点。换输入框后解除锁定。
    func testLockedContactUpdatesInPlaceOthersOnlyLightUnreadDotAndNewFieldUnlocks() {
        let (vc, window) = makeController()
        defer { vc.stopLiveInboxPollingForTesting(); window.isHidden = true }
        let brain = FakeBrain()
        brain.snapshot = snapshot(1, "小雨", replies: ["第一批"])
        vc.startLiveInboxPollingForTesting { await brain.fetch($0) }
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting == ["第一批"] })

        brain.snapshot = snapshot(2, "小雨", incoming: "去不去嘛", replies: ["第二批"])
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting == ["第二批"] }, "同一个人只有名字、没有档案 ID 也要认得")
        XCTAssertEqual(brain.requests.last?.contact, "小雨", "锁定后只向电脑要这个人的")

        brain.snapshot = snapshot(3, "老王", incoming: "报表呢", replies: ["马上发你"])
        XCTAssertTrue(spin {
            if case .smartReplies(_, _, _, _, let unread, _)? = vc.topBarForTesting?.currentStateForTesting { return unread }
            return false
        }, "别人来消息要在名字旁亮点")
        XCTAssertEqual(vc.currentPersonNameForTesting, "小雨")
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["第二批"])

        vc.simulateDocumentSwitchForTesting(UUID())
        XCTAssertTrue(spin { vc.currentSmartRepliesForTesting == ["马上发你"] }, "换了输入框就重新认人")
        XCTAssertEqual(vc.currentPersonNameForTesting, "老王")
    }

    /// 同名但两边都有档案 ID 且不同：是两个人，绝不混。
    func testSameNameWithDifferentPersonIDsIsNotTheSamePerson() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.setExplicitContactForTesting(id: UUID(), name: "小雨")
        vc.applyLiveInboxSnapshotForTesting(snapshot(9, "小雨", id: UUID().uuidString, replies: ["别人的候选"]))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)
    }

    /// 正在打字时来消息：什么都不动；清空输入框后才出现。
    func testIncomingWhileTypingWaitsUntilIdle() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.switchTypingModeForTesting(fullPinyin: true)
        for ch in "wo" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.applyLiveInboxSnapshotForTesting(snapshot(4, "小雨", replies: ["有空呀"]))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "wo")
        XCTAssertTrue(vc.hasDeferredLiveInboxForTesting)
        for _ in 0..<2 { vc.triggerFullKeyboardActionForTesting(.delete) }
        vc.releaseDeferredUpdatesIfIdleForTesting()
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["有空呀"])
    }

    /// 你开始打字，候选收成小按钮；清空输入框后恢复。
    func testCandidatesYieldWhileTypingAndComeBackWhenCleared() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.switchTypingModeForTesting(fullPinyin: true)
        vc.applyLiveInboxSnapshotForTesting(snapshot(4, "小雨", replies: ["有空呀", "看情况"]))
        func isShowingReplies() -> Bool {
            if case .smartReplies? = vc.topBarForTesting?.currentStateForTesting { return true }
            return false
        }
        XCTAssertTrue(isShowingReplies())

        for ch in "woxiang" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(vc.hostDraftOverrideForTesting, "我想")
        vc.refreshTopBarForTesting()
        XCTAssertFalse(isShowingReplies(), "草稿里有字时 AI 候选必须让位")
        XCTAssertEqual(vc.currentSmartRepliesForTesting.count, 2, "只是收起，没有丢")

        vc.hostDraftOverrideForTesting = ""
        vc.refreshTopBarForTesting()
        XCTAssertTrue(isShowingReplies(), "清空后候选恢复")
    }

    /// 一个胶囊说清状态：离线 / 密码不对 / 没配模型 / 生成中。
    func testCapsuleTellsTheRealBrainState() {
        func capsule(_ vc: KeyboardViewController) -> WeTypeTopBarView.LiveCapsule? {
            if case .toolbar(_, _, _, _, _, _, let capsule, _, _)? = vc.topBarForTesting?.currentStateForTesting { return capsule }
            return nil
        }
        for (status, expected) in [(0, WeTypeTopBarView.LiveCapsule.offline), (401, .badPassword)] {
            let (vc, window) = makeController()
            let brain = FakeBrain()
            brain.failStatus = status
            vc.startLiveInboxPollingForTesting { await brain.fetch($0) }
            XCTAssertTrue(spin { capsule(vc) == expected }, "HTTP \(status) 应显示 \(expected)")
            vc.stopLiveInboxPollingForTesting()
            window.isHidden = true
        }
        for (state, llm, expected) in [("generating", true, WeTypeTopBarView.LiveCapsule.generating), ("no_llm", false, .noModel)] {
            let (vc, window) = makeController()
            let brain = FakeBrain()
            brain.snapshot = snapshot(1, "小雨", replies: [], state: state, llm: llm)
            vc.startLiveInboxPollingForTesting { await brain.fetch($0) }
            XCTAssertTrue(spin { capsule(vc) == expected }, "\(state) 应显示 \(expected)")
            vc.stopLiveInboxPollingForTesting()
            window.isHidden = true
        }
    }

    /// 加载条到点必撤。
    func testLoadingBarAlwaysGoesAway() {
        let (vc, window) = makeController()
        let original = WeTypeTopBarView.loadingTimeoutSeconds
        WeTypeTopBarView.loadingTimeoutSeconds = 0.05
        defer { WeTypeTopBarView.loadingTimeoutSeconds = original; window.isHidden = true }
        vc.topBarForTesting?.render(.loading("正在启动识屏…"))
        XCTAssertTrue(spin {
            if case .loading? = vc.topBarForTesting?.currentStateForTesting { return false }
            return true
        })
    }

    func testLongPollerBackoffAndNoBusyLoopAgainstOldServers() {
        XCTAssertEqual((1...5).map(GoutouLiveInboxLongPoller.backoffSeconds), [2, 5, 15, 15, 15])
        let waiting = GoutouLiveInboxLongPoller.Request(sinceRevision: 7, contact: nil)
        XCTAssertGreaterThan(waiting.timeoutSeconds, TimeInterval(waiting.waitSeconds))
        XCTAssertEqual(GoutouLiveInboxLongPoller.Request(sinceRevision: 0, contact: nil).waitSeconds, 0)
        let same = snapshot(7, "小雨", replies: [])
        XCTAssertGreaterThan(GoutouLiveInboxLongPoller.restSeconds(request: waiting, snapshot: same, elapsed: 0.05), 1)
        XCTAssertEqual(GoutouLiveInboxLongPoller.restSeconds(request: waiting, snapshot: same, elapsed: 15), 0)
    }

    // MARK: - v5.0.22 拿不准就问 / 记一条

    private func unsureSnapshot(_ revision: Int, _ names: [String]) -> GoutouLiveInboxSnapshot {
        let base = snapshot(revision, names[0], replies: ["第一个人的候选"], others: names.dropFirst().map {
            GoutouLiveContactSummary(contactName: $0, personID: "", unreadCount: 1, latestPreview: "在吗", latestRole: "other", hasReplies: false, revision: revision)
        })
        return GoutouLiveInboxSnapshot(
            unchanged: false, revision: revision, activeContact: base.activeContact, activeContacts: base.activeContacts,
            activeThread: base.activeThread, companionState: "ok", companionDetail: "", llmConfigured: true,
            contactCertain: false, suggestedContacts: names,
            suggestedThreads: [base.activeThread].compactMap { $0 }
        )
    }

    private func picker(_ vc: KeyboardViewController) -> (names: [String], question: String?)? {
        if case .whoPicker(let items)? = vc.topBarForTesting?.currentStateForTesting { return (items.map(\.name), nil) }
        if case .contactSwitcher(let contacts, _, let question)? = vc.topBarForTesting?.currentStateForTesting {
            return (contacts.map(\.contactName), question)
        }
        return nil
    }

    /// 电脑拿不准是谁：绝不把猜的候选摆上来，列名单让你点；关掉后同一个输入框不再追问，换框再问。
    func testUnsureContactAsksInsteadOfGuessing() throws {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.applyLiveInboxSnapshotForTesting(unsureSnapshot(3, ["小雨", "老王"]))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "没确定是谁之前不能显示任何人的候选")
        XCTAssertFalse(vc.isLiveContactLockedForTesting)
        XCTAssertEqual(picker(vc)?.names, ["小雨", "老王"])

        let bar = try XCTUnwrap(vc.topBarForTesting)
        vc.weTypeTopBarDidDismissContactSwitcher(bar)
        XCTAssertNil(picker(vc))
        vc.applyLiveInboxSnapshotForTesting(unsureSnapshot(4, ["小雨", "老王"]))
        XCTAssertNil(picker(vc), "关掉就别再追着问")

        vc.simulateDocumentSwitchForTesting(UUID())
        vc.applyLiveInboxSnapshotForTesting(unsureSnapshot(5, ["老王", "小雨"]))
        XCTAssertEqual(picker(vc)?.names, ["老王", "小雨"])
        // 还没点，电脑已经确定了：直接出候选
        vc.applyLiveInboxSnapshotForTesting(snapshot(6, "老王", replies: ["马上发你"]))
        XCTAssertNil(picker(vc))
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["马上发你"])
    }

    /// 旧版电脑端没有这两个字段：照旧直接认定。
    func testSnapshotCertaintyFieldsParse() throws {
        let old = try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: ["ok": true, "revision": 1]))
        XCTAssertTrue(old.contactCertain)
        let new = try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: ["ok": true, "revision": 1, "contact_certain": false, "suggested_contacts": ["小雨"]]))
        XCTAssertFalse(new.contactCertain)
        XCTAssertEqual(new.suggestedContacts, ["小雨"])
        XCTAssertEqual(old.renamed, [:])
        let box: [String: Any] = ["ok": true, "revision": 1, "active_contacts": [["contact_name": "小满"]], "renamed": ["小满": "周小满", "老同学": "王磊"]]
        XCTAssertEqual(GoutouLiveInboxSnapshot.parse(from: box)?.renamed, ["老同学": "王磊"], "「小满」现在是另一个人的名字")
    }

    /// 微信里改了备注：还是同一个人。名字跟着换、候选接着更新、按老名字记的事都在。
    func testNewRemarkIsStillTheSamePerson() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        let old = "甲\(UUID().uuidString.prefix(4))", now = "乙\(UUID().uuidString.prefix(4))"
        vc.applyLiveInboxSnapshotForTesting(snapshot(3, old, replies: ["有空呀"]))
        vc.chooseQuickMenuForTesting(.openNote)
        vc.submitPrivateInputForTesting("他不吃香菜")
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))

        vc.applyLiveInboxSnapshotForTesting(snapshot(4, now, replies: ["去爬山"], renamed: [old.lowercased(): now]))
        XCTAssertEqual(vc.currentPersonNameForTesting, now)
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["去爬山"], "这个输入框认定的还是 TA，候选照常换新")
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))

        vc.switchSmartContact(name: old, id: nil)
        XCTAssertFalse(vc.currentMemoriesForTesting.contains("他不吃香菜"), "老名字下面不留，免得以后串给别人")
        vc.switchSmartContact(name: now, id: nil)
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))
    }

    /// 「记一条」和「记住…」都只进记忆、不进微信；只知道名字的两个人互不串。
    func testNotesAreSavedPerPersonAndNeverReachTheHost() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        let a = "甲\(UUID().uuidString.prefix(4))", b = "乙\(UUID().uuidString.prefix(4))"
        vc.switchSmartContact(name: a, id: nil)
        vc.chooseQuickMenuForTesting(.openNote)
        guard case .privateAgentInput(_, _, let who)? = vc.topBarForTesting?.currentStateForTesting else { return XCTFail("应进入记一条") }
        XCTAssertEqual(who, a)
        vc.submitPrivateInputForTesting("他不吃香菜")
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))
        XCTAssertFalse(vc.isPrivateInputActiveForTesting)
        XCTAssertEqual(vc.hostDraftOverrideForTesting, "")

        vc.switchSmartContact(name: b, id: nil)
        XCTAssertFalse(vc.currentMemoriesForTesting.contains("他不吃香菜"), "绝不串到别人")
        vc.enterPrivateAgentInputForTesting(query: "")
        vc.submitPrivateInputForTesting("记住她怕狗")
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("她怕狗"), "问军师里说「记住」也要真的存下来")

        vc.switchSmartContact(name: a, id: nil)
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))
        XCTAssertFalse(vc.currentMemoriesForTesting.contains("她怕狗"))
        // 后来建了档案：之前记的跟着过去
        vc.switchSmartContact(name: a, id: UUID())
        XCTAssertTrue(vc.currentMemoriesForTesting.contains("他不吃香菜"))
    }

    /// 没选人时先问记谁的，点完直接开始写。
    func testNoteAsksWhoFirstWhenNobodyIsSelected() throws {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.applyLiveInboxSnapshotForTesting(unsureSnapshot(3, ["小雨", "老王"]))
        vc.chooseQuickMenuForTesting(.openNote)
        XCTAssertEqual(picker(vc)?.question, "记谁的？")
        vc.weTypeTopBar(try XCTUnwrap(vc.topBarForTesting), didSelectLiveContact: "老王")
        XCTAssertTrue(vc.isPrivateInputActiveForTesting)
        XCTAssertEqual(vc.currentPersonNameForTesting, "老王")
    }

    /// 拆条规则：编出来的、过期的、重复的不要；到期的自动不再用。
    func testMemoryNoteParsingAndExpiry() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-02T04:00:00Z"))
        let source = "小林不吃香菜，最近在考研别老约他，下周三他生日"
        let rows: [[String: Any]] = [
            ["content": "不吃香菜", "about": "them", "category": "偏好", "expires": ""],
            ["content": "最近在考研，别老约他", "about": "them", "category": "乱写", "expires": "2027-02-01"],
            ["content": "1月6日生日", "about": "them", "category": "事件", "expires": ""],
            ["content": "喜欢喝冰美式咖啡", "about": "them", "category": "偏好", "expires": ""],
            ["content": "不吃香菜", "about": "them", "category": "偏好", "expires": ""],
            ["content": "最近考研", "about": "them", "category": "近况", "expires": "2026-12-01"],
        ]
        let notes = GoutouMemoryNote.parse(rows, source: source, person: "小林", now: now)
        XCTAssertEqual(notes.map(\.content), ["不吃香菜", "最近在考研，别老约他", "1月6日生日"])
        XCTAssertEqual(notes.map(\.category), ["偏好", "事实", "事件"])

        let line = notes[1].storedLine
        XCTAssertEqual(line, "最近在考研，别老约他〔至2027-02-01〕")
        XCTAssertEqual(GoutouMemoryNote.activeLines([line, "不吃香菜"], now: now).count, 2)
        XCTAssertEqual(GoutouMemoryNote.activeLines([line, "不吃香菜"], now: now.addingTimeInterval(40 * 86400)), ["不吃香菜"])

        XCTAssertEqual(GoutouMemoryNote.verbatim("记住：我最近很忙")?.isAboutMe, true)
        XCTAssertEqual(GoutouMemoryNote.verbatim("我和他是室友")?.isAboutMe, false)
        XCTAssertTrue(GoutouMemoryNote.prompt(text: source, person: "小林", now: now).user.contains("下周三=2027-01-06"))

        let delta = GoutouKeyboardSyncDelta(personName: "小林", memoryNotes: notes).sanitized(now: now)
        XCTAssertFalse(delta.isEmpty)
        let back = try JSONDecoder().decode(GoutouKeyboardSyncDelta.self, from: JSONEncoder().encode(delta))
        XCTAssertEqual(back.memoryNotes, notes)
    }

    /// 拿不准时名字和候选并排：点那句 = 选了这个人 + 采用，一步完成。
    func testPickingAReplyAlsoPicksThePerson() throws {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        var clock = CACurrentMediaTime()
        vc.nowProviderForTesting = { clock }
        vc.applyLiveInboxSnapshotForTesting(unsureSnapshot(3, ["小雨", "老王"]))
        let bar = try XCTUnwrap(vc.topBarForTesting)
        guard case .whoPicker(let items) = bar.currentStateForTesting else { return XCTFail("应并排显示") }
        XCTAssertEqual(items.map(\.reply), ["第一个人的候选", nil])
        XCTAssertFalse(vc.isLiveContactLockedForTesting)

        vc.weTypeTopBar(bar, didPickReply: "第一个人的候选", forContact: "小雨")
        XCTAssertNil(vc.currentAdoptedDraftForTesting, "刚摆出来 0.6 秒内的点击不算数")
        clock += 0.7
        vc.weTypeTopBar(bar, didPickReply: "第一个人的候选", forContact: "小雨")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.contactName, "小雨")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.candidateID, "cand_3_0")
        XCTAssertEqual(vc.currentPersonNameForTesting, "小雨")
        XCTAssertTrue(vc.isLiveContactLockedForTesting)
        XCTAssertNil(picker(vc))
    }

    private func contact(_ name: String, _ preview: String, _ revision: Int = 1) -> GoutouLiveContactSummary {
        GoutouLiveContactSummary(contactName: name, personID: "", unreadCount: 0, latestPreview: preview, latestRole: "other", hasReplies: false, revision: revision)
    }

    /// 认错了人：你发出的那句出现在老王的聊天里，当场改成老王，且不显示「回答你自己」的候选。
    func testSentMessageCorrectsAWrongGuess() {
        let (vc, window) = makeController()
        defer { window.isHidden = true }
        vc.sentMatchEnabledForTesting = true
        var confirmed: [String] = []
        vc.onContactConfirmedForTesting = { confirmed.append($0) }
        vc.applyLiveInboxSnapshotForTesting(snapshot(3, "小雨", replies: ["有空呀"], others: [contact("老王", "报表呢")]))
        XCTAssertEqual(vc.currentPersonNameForTesting, "小雨")

        vc.hostDraftOverrideForTesting = "报表马上发你"
        vc.textDidChange(nil)
        vc.triggerHostSendClearForTesting()
        vc.applyLiveInboxSnapshotForTesting(snapshot(4, "小雨", replies: ["有空呀"], others: [contact("老王", "报表呢")]))
        XCTAssertTrue(confirmed.isEmpty, "还没看到落在谁那里，不下结论")
        vc.applyLiveInboxSnapshotForTesting(snapshot(5, "老王", incoming: "报表马上发你", replies: ["好的收到"]))
        XCTAssertEqual(confirmed, ["老王"])
        XCTAssertEqual(vc.currentPersonNameForTesting, "老王")
        XCTAssertTrue(vc.isLiveContactLockedForTesting)
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "那是在回答你自己发的话")
    }

    func testSentMessageMatcherOnlyTrustsOneClearHit() {
        let before = ["甲": "在吗", "乙": "好的"]
        func match(_ sent: String, _ contacts: [GoutouLiveContactSummary]) -> String? {
            GoutouSentMessageMatcher.match(sent: sent, contacts: contacts, before: before)?.contactName
        }
        XCTAssertEqual(match("嗯", [contact("甲", "嗯"), contact("乙", "好的")]), "甲")
        XCTAssertEqual(match("周六下午三点老地方见，别迟到啊", [contact("甲", "周六下午三点老地…")]), "甲")
        XCTAssertNil(match("好的", [contact("甲", "在吗"), contact("乙", "好的")]), "TA 本来就是这句，不算")
        XCTAssertNil(match("收到", [contact("甲", "收到"), contact("乙", "收到")]), "两个人都对得上就不认")
        XCTAssertNil(match("好的没问题", [contact("甲", "好的没问题那我周六过来接你")]))
        XCTAssertNil(match("[笑]😂", [contact("甲", "😂")].map { _ in contact("甲", "") }))
    }
}
