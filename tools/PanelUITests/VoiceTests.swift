import UIKit
import XCTest

/// v5.0.24：说人话 + 你俩走到哪一步
@MainActor
final class VoiceTests: XCTestCase {

    /// 手机和电脑读同一份规则，每个样例算出来都必须一样
    func testPhoneAgreesWithTheComputerOnEveryExportedSample() throws {
        let rules = try XCTUnwrap(GoutouVoice.rules, "voice.json 没打进包，手机就退回老腔调了")
        let lines = try XCTUnwrap(rules.vectors["lines"] as? [[String: Any]])
        XCTAssertGreaterThan(lines.count, 15)
        for row in lines {
            let text = try XCTUnwrap(row["text"] as? String)
            let polished = GoutouVoice.polish(text)
            XCTAssertEqual(polished, row["polished"] as? String)
            let score = GoutouVoice.smell(polished, last: row["last"] as? String ?? "", group: row["group"] as? String ?? "")
            XCTAssertEqual(score, row["smell"] as? Int, text)
        }
        let cards = GoutouVoice.cards(from: rules.vectors["cards"]).map {
            GoutouVoice.Card(tag: $0.tag, text: GoutouVoice.polish($0.text), pull: $0.pull)
        }
        XCTAssertGreaterThan(cards.count, 3)
        for row in try XCTUnwrap(rules.vectors["picks"] as? [[String: Any]]) {
            let picked = GoutouVoice.choose(
                cards, last: row["last"] as? String ?? "", group: row["group"] as? String ?? "",
                herPast: row["past"] as? String ?? "", step: row["step"] as? Int ?? 0, askStreak: row["ask_streak"] as? Int ?? 0
            )
            XCTAssertEqual(picked.map(\.text), row["expect"] as? [String], "对方说：\(row["last"] ?? "")")
        }
    }

    func testRequestUsesExamplesOfTheRightRelationship() throws {
        let rules = try XCTUnwrap(GoutouVoice.rules)
        let work = try XCTUnwrap(GoutouVoice.request(
            messages: [(isMe: false, text: "会议改到下午了")], relationship: "同事", romantic: false, facts: ["一个组的"], taboos: ["不加班"], extras: ["语气干脆", ""]
        ))
        XCTAssertEqual(work.group, "workplace")
        XCTAssertEqual(work.shots.map(\.user), rules.shots["workplace"]?.map(\.user))
        XCTAssertTrue(work.system.contains("不是恋爱关系") && work.system.contains("一个组的") && work.system.contains("语气干脆"))
        XCTAssertTrue(work.user.contains("不加班") && work.user.contains("雷区"), "雷区要紧挨着这次的聊天")
        XCTAssertTrue(work.user.contains("对方最新一句：会议改到下午了"))

        let love = try XCTUnwrap(GoutouVoice.request(
            messages: [(isMe: false, text: "我妈寄了腊肠"), (isMe: true, text: "吃了没"), (isMe: false, text: "还没"), (isMe: true, text: "啥时候吃")],
            relationship: "暧昧", romantic: true
        ))
        XCTAssertEqual(love.group, "dating")
        XCTAssertEqual(love.askStreak, 2)
        XCTAssertEqual(love.lastOther, "还没")
        XCTAssertTrue(love.herPast.contains("腊肠"))
        XCTAssertTrue(love.user.contains("再补一句"), "最后一句是我说的，不能当成对方刚说了话")
        XCTAssertNil(GoutouVoice.request(messages: [(isMe: true, text: "在吗")], relationship: "朋友", romantic: false), "对方一句都没说过，没法回")

        // 范例以一问一答的形式真的发出去了，顺序不乱
        var config = GoutouConfig.empty
        config.baseURL = "https://example.com/v1"
        config.apiKey = "test"
        config.model = "m"
        let sent = try GoutouAIClient.buildURLRequest(config: config, systemPrompt: work.system, userMessage: work.user, shots: work.shots)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(sent.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 2 + 2 * work.shots.count)
        XCTAssertEqual(messages.first?["role"], "system")
        XCTAssertEqual(messages[2]["role"], "assistant")
        XCTAssertEqual(messages.last?["content"], work.user)
    }

    /// 截图识别、润色这些入口也过一遍：收拾标点，AI 腔去掉，至少留一条
    func testTidyDropsAIFlavourButNeverReturnsNothing() {
        XCTAssertEqual(
            GoutouVoice.tidy(["没事，你陪阿姨", "嘴硬归嘴硬，笑可是藏不住的", "那下周？"], group: "dating"),
            ["没事 你陪阿姨", "那下周？"]
        )
        XCTAssertEqual(GoutouVoice.tidy(["辛苦了 抱抱", "一切都会好起来的，早点休息"], group: "dating").count, 1)
        XCTAssertEqual(GoutouVoice.tidy([], group: "dating"), [])
        XCTAssertTrue(GoutouVoice.examplesBlock(relationship: "暧昧", romantic: true).contains("对方："))
    }

    // MARK: - 走到哪一步

    private func labels(in view: UIView) -> [String] {
        func walk(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(walk) }
        return walk(view).compactMap { ($0 as? UILabel)?.text }
    }

    func testStatusPageShowsStepNextMoveAndOneTapOpener() throws {
        let plan = try XCTUnwrap(GoutouRapportPlan.parse([
            "step": 2, "name": "有趣", "now": "这周 TA 主动找过你 2 次", "next": "聊高兴时顺口约看展", "avoid": "别连着追问", "opener": "展看了没",
        ] as [String: Any]))
        let menu = WeTypeQuickMenuView(frame: CGRect(x: 0, y: 0, width: 390, height: 198))
        var inserted: [String] = []
        menu.onAction = { if case .insertProbeQuestion(let text) = $0 { inserted.append(text) } }
        menu.render(activeModeTag: 0, skinName: "", contactName: "林知夏", plan: plan)
        menu.switchSubPageForTesting(.statusCard)
        menu.layoutIfNeeded()
        let texts = labels(in: menu)
        XCTAssertTrue(texts.contains("林知夏 · 第 2 步 · 有趣"), "\(texts)")
        for line in ["现在", "下一步", "先别", "这周 TA 主动找过你 2 次", "聊高兴时顺口约看展", "别连着追问"] {
            XCTAssertTrue(texts.contains(line), "缺：\(line)")
        }
        func buttons(_ v: UIView) -> [UIButton] { ((v as? UIButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
        let send = try XCTUnwrap(buttons(menu).first { ($0.title(for: .normal) ?? "").contains("展看了没") })
        XCTAssertGreaterThan(send.bounds.height, 20)
        XCTAssertLessThanOrEqual(send.convert(send.bounds, to: menu).maxY, 198)
        send.sendActions(for: .touchUpInside)
        XCTAssertEqual(inserted, ["展看了没"])

        // 对方明确拒绝：不给开场白
        let stop = try XCTUnwrap(GoutouRapportPlan.parse(["step": 0, "name": "到此为止", "now": "对方说得很清楚了", "next": "不再主动联系", "avoid": "别解释", "opener": ""] as [String: Any]))
        menu.render(activeModeTag: 0, skinName: "", contactName: "林知夏", plan: stop)
        menu.switchSubPageForTesting(.statusCard)
        XCTAssertTrue(labels(in: menu).contains("林知夏 · 到此为止"))
        XCTAssertFalse(buttons(menu).contains { ($0.title(for: .normal) ?? "").contains("没话说就发") })
        XCTAssertNil(GoutouRapportPlan.parse(["name": "有趣"] as [String: Any]))
        XCTAssertNil(GoutouRapportPlan.parse(nil))
    }

    func testPlanFollowsThePersonAndNeverLeaksToTheNextOne() throws {
        let snapshot = try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: [
            "ok": true, "revision": 3, "active_contact": "小雨",
            "active_contacts": [["contact_name": "小雨", "unread_count": 1, "latest_role": "other"]],
            "active_thread": [
                "contact_name": "小雨", "messages": [["role": "other", "text": "在吗"]], "replies": ["在啊"], "reply_state": "ready",
                "plan": ["step": 4, "name": "见面", "now": "a", "next": "b", "avoid": "c", "opener": ""],
            ],
        ] as [String: Any]))
        XCTAssertEqual(snapshot.activeThread?.plan?.title, "第 4 步 · 见面")
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.simulateDocumentSwitchForTesting(UUID())
        vc.hostDraftOverrideForTesting = ""
        vc.applyLiveInboxSnapshotForTesting(snapshot)
        XCTAssertEqual(vc.activeLivePlan?.step, 4)
        vc.switchSmartContact(name: "老王", id: nil)
        XCTAssertNil(vc.activeLivePlan, "换了人，上一个人的进度绝不能留着")
    }

    // MARK: - TA 是你的谁

    /// 第一次切到这个人时问一句；标过或跳过都不再问，关系立刻生效，也会带给主 App
    func testAsksWhoTheyAreOnceAndRemembers() throws {
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.simulateDocumentSwitchForTesting(UUID())
        vc.hostDraftOverrideForTesting = ""
        let crush = "阿\(UUID().uuidString.prefix(4))", other = "老\(UUID().uuidString.prefix(4))"
        vc.activeLiveContacts = [crush, other].map {
            GoutouLiveContactSummary(contactName: $0, personID: "", unreadCount: 1, latestPreview: "在吗", latestRole: "other", hasReplies: false, revision: 1, needsRelation: true)
        }
        let bar = try XCTUnwrap(vc.topBarForTesting)

        // 候选已经摆着时不挡路，只在末尾多个小按钮，点了才问
        vc.switchSmartContact(name: crush, id: nil)
        vc.refreshTopBarForTesting()
        bar.render(.smartReplies(personName: crush, items: ["在啊"], isRewrite: false))
        func buttons(_ v: UIView) -> [UIButton] { ((v as? UIButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
        let who = { buttons(bar).first { $0.title(for: .normal) == "TA 是你的？" } }
        try XCTUnwrap(who()).sendActions(for: .touchUpInside)
        XCTAssertEqual(vc.relationPickerName, crush)
        XCTAssertEqual(bar.currentStateForTesting, .relationPicker(name: crush))
        vc.weTypeTopBar(bar, didPickRelation: "暧昧", forContact: crush)
        XCTAssertNil(vc.relationPickerName)
        XCTAssertFalse(vc.askRelationIfNeeded(for: crush), "标过就不再问")
        bar.render(.smartReplies(personName: crush, items: ["在啊"], isRewrite: false))
        XCTAssertNil(who(), "标过了，小按钮也收起来")
        vc.switchSmartContact(name: crush, id: nil)
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "暧昧")

        XCTAssertTrue(vc.askRelationIfNeeded(for: other))
        vc.weTypeTopBar(bar, didPickRelation: KeyboardViewController.skippedRelation, forContact: other)
        XCTAssertFalse(vc.askRelationIfNeeded(for: other), "跳过也算答过")
        vc.switchSmartContact(name: other, id: nil)
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "普通熟人", "上一个人的关系绝不能带过来")

        // 开始打字就不再挡着
        vc.activeLiveContacts = [GoutouLiveContactSummary(contactName: "新人\(UUID().uuidString.prefix(4))", personID: "", unreadCount: 1, latestPreview: "", latestRole: "other", hasReplies: false, revision: 1, needsRelation: true)]
        XCTAssertTrue(vc.askRelationIfNeeded(for: vc.activeLiveContacts[0].contactName))
        vc.hostDraftOverrideForTesting = "在"
        vc.refreshTopBarForTesting()
        XCTAssertNil(vc.relationPickerName)

        let delta = GoutouKeyboardSyncDelta(personName: crush, relationship: "暧昧").sanitized()
        XCTAssertFalse(delta.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(GoutouKeyboardSyncDelta.self, from: JSONEncoder().encode(delta)).relationship, "暧昧")
        XCTAssertTrue(GoutouKeyboardSyncDelta(personName: crush).isEmpty)
    }

    /// 以后想改：你俩现在怎样 → 改关系
    func testRelationCanBeChangedFromTheStatusPage() throws {
        let menu = WeTypeQuickMenuView(frame: CGRect(x: 0, y: 0, width: 390, height: 198))
        var picked: [String] = []
        menu.onAction = { if case .setRelation(let relation) = $0 { picked.append(relation) } }
        menu.render(activeModeTag: 0, skinName: "", contactName: "林知夏", relationship: "朋友")
        func walk(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(walk) }
        let more = { walk(menu).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "更多功能" } }
        XCTAssertEqual(more()?.title(for: .normal), "更多 ›")
        menu.switchSubPageForTesting(.statusCard)
        XCTAssertEqual(more()?.title(for: .normal), "改关系")
        XCTAssertEqual(more()?.isHidden, false)
        more()?.sendActions(for: .touchUpInside)
        menu.layoutIfNeeded()
        let tiles = walk(menu).compactMap { $0 as? UIControl }.filter { !($0 is UIButton) }
        XCTAssertEqual(tiles.count, 8)
        let crush = try XCTUnwrap(tiles.first { tile in walk(tile).contains { ($0 as? UILabel)?.text == "暧昧" } })
        crush.sendActions(for: .touchUpInside)
        XCTAssertEqual(picked, ["暧昧"])
    }
}
