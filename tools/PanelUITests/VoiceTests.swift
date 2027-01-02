import UIKit
import XCTest

/// v5.0.25：说人话 + 军师自己看出你俩是什么关系、走到哪一步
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
            GoutouVoice.Card(tag: $0.tag, text: GoutouVoice.polish($0.text))
        }
        XCTAssertGreaterThan(cards.count, 3)
        for row in try XCTUnwrap(rules.vectors["picks"] as? [[String: Any]]) {
            let picked = GoutouVoice.choose(
                row["cards"] == nil ? cards : GoutouVoice.cards(from: row["cards"]), last: row["last"] as? String ?? "", group: row["group"] as? String ?? "",
                askStreak: row["ask_streak"] as? Int ?? 0
            )
            XCTAssertEqual(picked.map(\.text), row["expect"] as? [String], "对方说：\(row["last"] ?? "")")
        }
        XCTAssertEqual(GoutouVoice.choose(cards, last: "到家啦", group: "dating").count, 3)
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
        XCTAssertTrue(love.user.contains("再补一句"), "最后一句是我说的，不能当成对方刚说了话")
        XCTAssertNil(GoutouVoice.request(messages: [(isMe: true, text: "在吗")], relationship: "朋友", romantic: false), "对方一句都没说过，没法回")
        // 刚认识、聊得来：不是朋友腔也不是情侣腔
        let fresh = try XCTUnwrap(GoutouVoice.request(messages: [(isMe: false, text: "刚下班")], relationship: "聊得来", romantic: false))
        XCTAssertEqual(fresh.group, "fresh")
        XCTAssertTrue(fresh.system.contains("别撩"))
        // 连着发的几条当一口气说的；看不到的图要说清楚
        let burst = try XCTUnwrap(GoutouVoice.request(
            messages: [(isMe: true, text: "到家没"), (isMe: false, text: "到了"), (isMe: false, text: "[图片]"), (isMe: false, text: "你看")],
            relationship: "聊得来", romantic: false
        ))
        XCTAssertEqual(burst.lastOther, "到了\n[图片]\n你看")
        XCTAssertTrue(burst.user.contains("刚连着发了 3 条") && burst.user.contains("3. 你看") && burst.user.contains("看不到内容"), burst.user)
        XCTAssertFalse(fresh.user.contains("看不到内容"))
        // TA 在问你就先答上；TA 只剩「哈哈」了就换个话头；在答你的话就都不用说
        let nudged: ([(isMe: Bool, text: String)]) throws -> (asked: Bool, lull: Bool) = { messages in
            let user = try XCTUnwrap(GoutouVoice.request(messages: messages, relationship: "聊得来", romantic: false)).user
            return (user.contains(rules.prompt["asked"] ?? "?"), user.contains(rules.prompt["lull"] ?? "?"))
        }
        XCTAssertTrue(try nudged([(isMe: false, text: "你一般带啥装备")]) == (true, false))
        XCTAssertTrue(try nudged([(isMe: true, text: "它就是故意的"), (isMe: false, text: "哈哈哈 😂")]) == (false, true))
        XCTAssertTrue(try nudged([(isMe: true, text: "你是杭州的吗"), (isMe: false, text: "对")]) == (false, false))
        XCTAssertTrue(try nudged([(isMe: true, text: "那你先睡"), (isMe: false, text: "哈哈")]) == (false, false))
        XCTAssertFalse(work.user.contains(rules.prompt["asked"] ?? "?"), "公事不用这一句")
        let camping = ["你都带啥", "天幕椅子都有", "就一个帐篷，你呢"].map { GoutouVoice.Card(tag: "", text: $0) }
        XCTAssertEqual(GoutouVoice.choose(camping, last: "你一般带啥装备", group: "fresh").map(\.text), ["天幕椅子都有", "就一个帐篷，你呢", "你都带啥"])
        // 没说过的事不替你编：留半句开头，填进输入框时「…」去掉，光标停在后面接着打
        XCTAssertTrue(try XCTUnwrap(GoutouVoice.request(messages: [(isMe: false, text: "上次开会是在哪")], relationship: "同事", romantic: false)).user.contains("绝不能替他编"))
        XCTAssertEqual(GoutouVoice.insertable("上次去的是…"), "上次去的是")
        XCTAssertEqual(GoutouVoice.insertable("到家了"), "到家了")
        let unknown = try XCTUnwrap(GoutouVoice.request(messages: [(isMe: false, text: "在吗")], relationship: "普通熟人", romantic: false))
        XCTAssertTrue(unknown.system.contains("看聊天内容判断"))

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
            ["没事，你陪阿姨", "那下周？"]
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

    private func buttons(in view: UIView) -> [UIButton] {
        ((view as? UIButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
    }

    private func makeKeyboard() -> (KeyboardViewController, UIWindow) {
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.simulateDocumentSwitchForTesting(UUID())
        vc.hostDraftOverrideForTesting = ""
        return (vc, window)
    }

    private func snapshot(_ name: String, plan: [String: Any]) throws -> GoutouLiveInboxSnapshot {
        try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: [
            "ok": true, "revision": 3, "active_contact": name,
            "active_contacts": [["contact_name": name, "unread_count": 1, "latest_role": "other", "stage": plan["name"] ?? ""]],
            "active_thread": [
                "contact_name": name, "messages": [["role": "other", "text": "在吗"]], "replies": ["在啊"], "reply_state": "ready", "plan": plan,
            ],
        ] as [String: Any]))
    }

    /// 走到哪、凭什么、还差什么、下一步、先别：一屏放得下，不用滑
    func testStatusPageSaysWhereYouAreAndWhy() throws {
        let plan = try XCTUnwrap(GoutouRapportPlan.parse([
            "step": 2, "name": "聊得来", "relation": "聊得来", "since": "认识第 3 天", "trend": "近了",
            "now": "跟你开得起玩笑，这周 TA 主动找过你 2 次，会反过来问你的事", "need": "TA 愿意跟你说点心里话",
            "next": "聊高兴时顺口约看展", "avoid": "别连着追问", "opener": "展看了没",
        ] as [String: Any]))
        XCTAssertEqual(plan.title, "聊得来 ↑ · 认识第 3 天")
        let menu = WeTypeQuickMenuView(frame: CGRect(x: 0, y: 0, width: 390, height: 198))
        var inserted: [String] = []
        menu.onAction = { if case .insertProbeQuestion(let text) = $0 { inserted.append(text) } }
        menu.render(activeModeTag: 0, skinName: "", contactName: "林知夏", plan: plan)
        XCTAssertTrue(labels(in: menu).contains("林知夏 · 聊得来 ↑ · 认识第 3 天 ›"), "首页一眼看到走到哪：\(labels(in: menu))")
        menu.didTapTitle()
        menu.layoutIfNeeded()
        let texts = labels(in: menu)
        for line in ["现在", "还差", "下一步", "先别", "TA 愿意跟你说点心里话", "聊高兴时顺口约看展", "别连着追问"] {
            XCTAssertTrue(texts.contains(line), "缺：\(line)")
        }
        XCTAssertTrue(texts.contains { $0.contains("主动找过你 2 次") })
        let send = try XCTUnwrap(buttons(in: menu).first { ($0.title(for: .normal) ?? "").contains("展看了没") })
        XCTAssertGreaterThan(send.bounds.height, 20)
        XCTAssertLessThanOrEqual(send.convert(send.bounds, to: menu).maxY, 198)
        send.sendActions(for: .touchUpInside)
        XCTAssertEqual(inserted, ["展看了没"])
        // 从首页点进来的，退回首页
        try XCTUnwrap(buttons(in: menu).first { $0.accessibilityLabel == "返回军师菜单" }).sendActions(for: .touchUpInside)
        XCTAssertTrue(labels(in: menu).contains("林知夏 · 聊得来 ↑ · 认识第 3 天 ›"))

        // 对方明确拒绝：不给开场白
        let stop = try XCTUnwrap(GoutouRapportPlan.parse(["step": 0, "name": "到此为止", "relation": "朋友", "now": "TA 说得很清楚了", "next": "不再主动联系", "avoid": "别解释", "opener": ""] as [String: Any]))
        menu.render(activeModeTag: 0, skinName: "", contactName: "林知夏", plan: stop)
        menu.switchSubPageForTesting(.statusCard)
        XCTAssertTrue(labels(in: menu).contains("林知夏 · 到此为止"))
        XCTAssertFalse(buttons(in: menu).contains { ($0.title(for: .normal) ?? "").contains("没话说就发") })
        XCTAssertNil(GoutouRapportPlan.parse(["name": "聊得来"] as [String: Any]))
        XCTAssertNil(GoutouRapportPlan.parse(nil))
        // 还没看出来：不在名字后面挂字
        XCTAssertEqual(GoutouRapportPlan.parse(["step": 0, "name": "还在看", "now": "再聊几句就看得出来"] as [String: Any])?.badge, "")
    }

    /// 键盘从不问「TA 是你的谁」：状态直接挂在名字后面，电脑看出来的关系手机也照着用
    func testStatusSitsNextToTheNameAndNothingIsAsked() throws {
        let (vc, window) = makeKeyboard()
        defer { window.isHidden = true }
        let crush = "阿\(UUID().uuidString.prefix(4))"
        vc.applyLiveInboxSnapshotForTesting(try snapshot(crush, plan: [
            "step": 2, "name": "聊得来", "relation": "聊得来", "trend": "近了", "now": "a", "next": "b", "avoid": "c", "opener": "",
        ]))
        let bar = try XCTUnwrap(vc.topBarForTesting)
        vc.refreshTopBarForTesting()
        guard case .smartReplies(_, _, _, _, _, let stage) = bar.currentStateForTesting else { return XCTFail("\(bar.currentStateForTesting)") }
        XCTAssertEqual(stage, "聊得来 ↑")
        let titles = buttons(in: bar).compactMap { $0.title(for: .normal) }
        XCTAssertTrue(titles.contains(crush), "备注是什么就是什么：\(titles)")
        XCTAssertEqual(buttons(in: bar).first { $0.title(for: .normal) == crush }?.accessibilityValue, "聊得来 ↑")
        XCTAssertFalse(titles.contains { $0.contains("是你的") }, "不许再问")
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "聊得来")
        XCTAssertEqual(vc.activeLiveContacts.first?.stage, "聊得来")

        // 换了人，上一个人的进度和关系绝不能留着
        vc.switchSmartContact(name: "老王\(UUID().uuidString.prefix(4))", id: nil)
        XCTAssertNil(vc.activeLivePlan)
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "普通熟人")
    }

    /// 名单里备注是什么就显示什么：不塞 ●、✨、▾ 这些符号，未读用右上角的小红点
    func testNamesAreShownExactlyAsSaved() throws {
        let bar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: 38))
        let contacts = [
            GoutouLiveContactSummary(
                contactName: "2号楼王姐", personID: "", unreadCount: 3, latestPreview: "在吗", latestRole: "other", hasReplies: false, revision: 1, stage: "聊得来"
            ),
            GoutouLiveContactSummary(contactName: "林知夏", personID: "", unreadCount: 0, latestPreview: "好", latestRole: "other", hasReplies: true, revision: 2),
        ]
        bar.render(.contactSwitcher(contacts: contacts, activeContact: nil))
        bar.layoutIfNeeded()
        let chips = buttons(in: bar).compactMap { $0 as? NineKeyButton }.filter { $0.payload != nil }
        XCTAssertEqual(chips.map { $0.title(for: .normal) }, ["2号楼王姐", "林知夏"])
        XCTAssertEqual(chips.map(\.showsUnreadDot), [true, false])
        XCTAssertEqual(chips.first?.accessibilityValue, "聊得来")
        for chip in chips {
            XCTAssertFalse((chip.attributedTitle(for: .normal)?.string ?? "").contains { "●✨▾".contains($0) })
        }
        XCTAssertEqual(WeTypeTopBarView.shownName("一二三四五六七八九十"), "一二三四五六七…")

        // 有候选时先说 TA 想要什么；太长只留头半句
        let wants = ["想被夸一句，顺便问问好不好吃": "想被夸一句", "": "", "已经推辞两次了不想麻烦你": "已经推辞两次了不想…"].map { text, want in
            (GoutouLiveThreadPayload(contactName: "林知夏", personID: "", messages: [], replies: [], replyOptions: [], analysis: text, repliesFingerprint: "").want, want)
        }
        for (got, want) in wants { XCTAssertEqual(got, want) }

        // 出不了候选时，名字后面说清楚为什么
        bar.render(.toolbar(personName: "林知夏", hasUnreadSmartReply: false, isBrainOnline: true, stage: "发了图，电脑点开才看得到"))
        XCTAssertEqual(bar.liveCapsuleTitleForTesting, "林知夏")
        XCTAssertTrue(buttons(in: bar).contains { $0.accessibilityValue == "发了图，电脑点开才看得到" })
    }

    /// 点评你自己刚发的那句：说砸了名字后面橙色提醒、给能补救的话；说得好是绿色；普通的话不出声
    func testWhatYouJustSaidIsRatedOnlyWhenItMatters() throws {
        func sent(_ name: String, review: [String: Any]?, replies: [String], analysis: String, state: String, hint: String = "", revision: Int) throws -> GoutouLiveInboxSnapshot {
            var thread: [String: Any] = [
                "contact_name": name, "messages": [["role": "other", "text": "今天面试卡住了"], ["role": "me", "text": "哦"]],
                "replies": replies, "analysis": analysis, "reply_state": state, "hint": hint, "replies_fingerprint": replies.isEmpty ? "" : "review:\(revision)",
            ]
            thread["review"] = review
            return try XCTUnwrap(GoutouLiveInboxSnapshot.parse(from: [
                "ok": true, "revision": revision, "active_contact": name, "active_contacts": [["contact_name": name, "unread_count": 0, "latest_role": "me"]], "active_thread": thread,
            ] as [String: Any]))
        }
        let (vc, window) = makeKeyboard()
        defer { window.isHidden = true }
        let name = "阿\(UUID().uuidString.prefix(4))"
        let bar = try XCTUnwrap(vc.topBarForTesting)
        vc.applyLiveInboxSnapshotForTesting(try sent(name, review: ["verdict": "bad", "why": "这句太敷衍了"], replies: ["刚在想怎么说", "后来你怎么接的"], analysis: "这句太敷衍了", state: "ready", revision: 3))
        vc.refreshTopBarForTesting()
        guard case .smartReplies(_, let items, _, _, _, let stage) = bar.currentStateForTesting else { return XCTFail("\(bar.currentStateForTesting)") }
        XCTAssertEqual(items, ["刚在想怎么说", "后来你怎么接的"])
        XCTAssertEqual(stage, "这句太敷衍了")
        XCTAssertEqual(bar.noteTone, .bad)
        let pill = try XCTUnwrap(buttons(in: bar).first { $0.title(for: .normal) == name })
        XCTAssertEqual(pill.attributedTitle(for: .normal)?.attribute(.foregroundColor, at: name.count + 3, effectiveRange: nil) as? UIColor, .systemOrange)

        // 说得好、没什么要添的：只在名字后面说一声
        vc.applyLiveInboxSnapshotForTesting(try sent(name, review: ["verdict": "good", "why": "这句她爱听"], replies: [], analysis: "这句她爱听", state: "not_needed", hint: "这句她爱听", revision: 4))
        vc.refreshTopBarForTesting()
        XCTAssertEqual(bar.noteTone, .good)
        XCTAssertEqual(vc.activeLiveHint, "这句她爱听")
        XCTAssertTrue(vc.activeSmartReplies.isEmpty, "上一句的补救话要撤下")
        bar.render(.toolbar(personName: name, hasUnreadSmartReply: false, isBrainOnline: true, stage: "这句她爱听"))
        let note = try XCTUnwrap(buttons(in: bar).first { $0.accessibilityValue == "这句她爱听" })
        XCTAssertEqual(note.attributedTitle(for: .normal)?.attribute(.foregroundColor, at: name.count + 3, effectiveRange: nil) as? UIColor, .systemGreen)
        // 普通的话：什么都不说
        vc.applyLiveInboxSnapshotForTesting(try sent(name, review: nil, replies: [], analysis: "", state: "not_needed", revision: 5))
        vc.refreshTopBarForTesting()
        XCTAssertEqual(bar.noteTone, .plain)
        XCTAssertTrue(vc.activeLiveHint.isEmpty && vc.activeSmartReplies.isEmpty)

        // 润色时：先说你这句草稿给人的感觉
        bar.render(.smartReplies(personName: name, items: ["今天咋样"], isRewrite: true, stage: "有点像审问"))
        XCTAssertTrue(labels(in: bar).contains("有点像审问"))
        bar.render(.smartReplies(personName: name, items: ["今天咋样"], isRewrite: true))
        XCTAssertTrue(labels(in: bar).contains("润色"))
    }

    /// 最近聊过的人都在名单里，横着滑得到，不是只有前几个
    func testEveryoneYouTalkedToRecentlyIsListed() {
        let bar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: 38))
        let contacts = (1...20).map { GoutouLiveContactSummary(contactName: "朋友\($0)", personID: "", unreadCount: 0, latestPreview: "好", latestRole: "other", hasReplies: false, revision: 1) }
        bar.render(.contactSwitcher(contacts: contacts, activeContact: nil))
        XCTAssertEqual(buttons(in: bar).compactMap { ($0 as? NineKeyButton)?.payload }.filter { $0.hasPrefix("朋友") }.count, 20)
    }

    /// 看错了能改：改过的以你为准；点「自动判断」就交还给军师
    func testYourCorrectionWinsUntilYouHandItBack() throws {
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
        for title in ["暧昧", "自动判断"] {
            try XCTUnwrap(tiles.first { tile in walk(tile).contains { ($0 as? UILabel)?.text == title } }, title).sendActions(for: .touchUpInside)
        }
        XCTAssertEqual(picked, ["暧昧", "自动判断"])

        let (vc, window) = makeKeyboard()
        defer { window.isHidden = true }
        let name = "阿\(UUID().uuidString.prefix(4))"
        vc.applyLiveInboxSnapshotForTesting(try snapshot(name, plan: ["step": 0, "name": "同事", "relation": "同事", "now": "", "next": "", "avoid": "", "opener": ""]))
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "同事")
        vc.setRelation("暧昧", for: name)
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "暧昧")
        vc.switchSmartContact(name: name, id: nil)
        XCTAssertEqual(vc.savedRelation(for: name), "暧昧", "切走再回来还记得")
        vc.setRelation(KeyboardViewController.autoRelation, for: name)
        XCTAssertNil(vc.savedRelation(for: name))
        XCTAssertEqual(vc.currentPersonRelationshipForTesting, "普通熟人")

        let delta = GoutouKeyboardSyncDelta(personName: name, relationship: "暧昧").sanitized()
        XCTAssertFalse(delta.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(GoutouKeyboardSyncDelta.self, from: JSONEncoder().encode(delta)).relationship, "暧昧")
        XCTAssertTrue(GoutouKeyboardSyncDelta(personName: name).isEmpty)
    }
}
