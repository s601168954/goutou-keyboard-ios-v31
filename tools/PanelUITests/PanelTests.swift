import XCTest
import UIKit

final class PanelTests: XCTestCase {
    @MainActor
    func testNineKeyColumnWidthsAdaptWithoutCrowdingSpace() throws {
        let sizes: [(width: CGFloat, symbol: CGFloat, send: CGFloat)] = [
            (320, 52, 60), (390, 56, 64), (844, 62, 70)
        ]
        let paddingAndGaps: CGFloat = 2 * 5 + 4 * 4.5
        for showsGlobe in [true, false] {
            let keyboard = NineKeyKeyboardView(showsGlobeKey: showsGlobe)
            keyboard.setReturnTitle("发送")
            let keys = descendants(keyboard).compactMap { $0 as? NineKeyButton }
            let symbol = try XCTUnwrap(keys.first { $0.title(for: .normal) == "符" })
            let send = try XCTUnwrap(keys.first { $0.title(for: .normal) == "发送" })
            let space = try XCTUnwrap(keys.first { $0.title(for: .normal) == "空格" })
            let digits = keys.filter { Int($0.payload ?? "") != nil }
            XCTAssertEqual(digits.count, 9)
            for size in sizes {
                keyboard.frame = CGRect(x: 0, y: 0, width: size.width, height: 190)
                keyboard.layoutIfNeeded()
                XCTAssertEqual(symbol.bounds.width, size.symbol, accuracy: 0.5)
                XCTAssertEqual(send.bounds.width, size.send, accuracy: 0.5)
                XCTAssertGreaterThanOrEqual(space.bounds.width, 44)
                let digitWidth = (size.width - size.symbol - size.send - paddingAndGaps) / 3
                for digit in digits {
                    XCTAssertEqual(digit.bounds.width, digitWidth, accuracy: 0.5)
                }
            }
        }
    }

    @MainActor
    func testFinalAutomaticContextShowsAnalysisWithoutPreviewOrUse() throws {
        let messages = [GoutouChatClipboardMessage(role: .other, text: "合成消息")]
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: [], memory: [],
            profiles: [], activeProfileID: UUID(), lastResult: nil, configSummary: "", memoryNote: nil)
        snapshot.activeRecognizedChat = RecognizedChatContext(messages: messages, updatedAt: Date())
        snapshot.automaticChatNotice = "已自动载入最新聊天 · 1 条"
        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let recorder = PanelActionRecorder()
        panel.delegate = recorder
        panel.render(snapshot)
        XCTAssertTrue(recorder.actions.isEmpty, "Rendering automatic context cannot request AI")
        let titles = descendants(panel).compactMap { ($0 as? UIButton)?.title(for: .normal) }
        XCTAssertTrue(titles.contains("分析这段聊天"))
        XCTAssertFalse(titles.contains("使用这份聊天"))
        XCTAssertFalse(titles.contains("使用最新聊天"))
        try tap("分析这段聊天", in: panel)
        XCTAssertEqual(recorder.actions.count, 1)
        XCTAssertTrue(recorder.actions.contains { if case .analyzeRecognizedChat = $0 { return true }; return false })
    }

    func testPaginationPreservesEveryCharacter() {
        let samples = [String(repeating: "合成测试", count: 4106),
                       String(repeating: "行\n", count: 900),
                       String(repeating: "👨‍👩‍👧‍👦e\u{301}\r\n", count: 600), "", "短句"]
        for text in samples {
            let pages = GoutouTextPagination.pages(text)
            XCTAssertEqual(pages.joined(), text)
            XCTAssertTrue(pages.allSatisfy { $0.count <= 600 })
            XCTAssertTrue(pages.allSatisfy { $0.filter { $0 == "\n" || $0 == "\r\n" }.count <= 18 })
        }
    }

    @MainActor
    private func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }

    @MainActor
    private func tap(_ prefix: String, in panel: UIView) throws {
        let button = try XCTUnwrap(descendants(panel).compactMap { $0 as? UIButton }.first {
            $0.isEnabled && ($0.title(for: .normal) ?? "").hasPrefix(prefix)
        })
        button.sendActions(for: .touchUpInside)
        panel.setNeedsLayout()
        panel.layoutIfNeeded()
    }

    @MainActor
    private func hubSnapshot() -> GoutouDeluxeSnapshot {
        GoutouDeluxeSnapshot(
            personName: "测试对象", profiles: [], activeProfileID: UUID(), defaultTone: "",
            activeMicroPersona: "", activeTargetMBTI: "", multiBubbleEnabled: true,
            toneDNAMaturity: "", toneDNAEnabled: false, timingAdvice: "稍晚回复",
            analysisHeadline: "正在确认时间", subtext: "询问安排", matchedGuides: ["邀约"],
            replies: ["好啊||周六见", "好呀", "下午吧", "我有空", "老地方见", "可以呀"],
            followUps: ["再确认地点"], rewriteDraft: "", preSendReport: nil, xrayReport: nil,
            investmentBadge: "互动均衡", activeIntentTitle: nil, enabledCustomSkills: [], lovePlaybook: nil,
            rewriteReplies: [], reminders: [], personalizedTopics: [], isLoading: false,
            statusBanner: nil, shortcutScanEnabled: false
        )
    }

    @MainActor
    func testHubPrioritizesRepliesAndPreservesBurstPayload() throws {
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 320, height: 332))
        let snapshot = hubSnapshot()
        var inserted: [String] = []
        hub.onAction = { if case .insertSmartReply(let raw) = $0 { inserted.append(raw) } }
        hub.selectTab(.strategy)
        hub.render(snapshot)
        hub.layoutIfNeeded()

        @MainActor func replyButtons() -> [NineKeyButton] {
            descendants(hub).compactMap { $0 as? NineKeyButton }.filter {
                snapshot.replies.contains($0.payload ?? "")
            }
        }
        // v4.0.14：识屏完成直接竖排展示全部多行回复卡片，无需折叠或横向滑候选词
        XCTAssertEqual(replyButtons().compactMap(\.payload), snapshot.replies)
        let first = try XCTUnwrap(replyButtons().first)
        assertFullyVisible(first, in: hub)
        XCTAssertFalse(descendants(hub).contains { $0 is UISlider })
        XCTAssertTrue(inserted.isEmpty)
        first.sendActions(for: .touchUpInside)
        XCTAssertEqual(inserted, [snapshot.replies[0]])
        try tap("切目的 / 回复设置", in: hub)
        XCTAssertFalse(descendants(hub).contains { $0 is UISlider })
        XCTAssertTrue(descendants(hub).compactMap { ($0 as? UIButton)?.currentTitle }.contains { $0.hasPrefix("短句连发") })
        hub.selectTab(.playbook)
        XCTAssertTrue(descendants(hub).compactMap { ($0 as? UILabel)?.text }.contains { $0.contains("亲密度 0°") })
    }

    func testIntimacyUsesChatEvidenceAndPerPersonHistory() throws {
        let suite = "test.score.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UUID(), second = UUID()
        func plan(_ dict: [String: Any], _ id: UUID) -> GoutouLovePlaybook {
            GoutouLovePlaybookEngine.parsePlaybook(
                from: dict, personName: "测试", memories: [],
                fallbackScore: GoutouContactScores.read(for: id, defaults: defaults) ?? 0
            )
        }
        XCTAssertEqual(GoutouLovePlaybookEngine.localBaseline(personName: "测试", memories: [], warmthScore: 0).intimacyScore, 0)
        let initial = plan(["playbook": ["intimacy_score": "41"]], first)
        XCTAssertEqual(initial.intimacyScore, 41)
        GoutouContactScores.save(initial.intimacyScore, for: first, defaults: defaults)
        XCTAssertEqual(plan([:], second).intimacyScore, 0)
        XCTAssertEqual(plan(["intimacy_score": 120], first).intimacyScore, 41)
        XCTAssertEqual(plan(["warmth": 13], first).intimacyScore, 13)
        XCTAssertEqual(plan(["intimacy_score": 0], first).intimacyScore, 0)
        XCTAssertEqual(plan(["intimacy_score": 0, "stage": "S6 确认"], first).stage, .s1Icebreak)
    }

    func testContactNameSanitizerRemovesWeChatMuteBellNoise() {
        XCTAssertEqual(GoutouContactNameSanitizer.clean("林知夏 A"), "林知夏")
        XCTAssertEqual(GoutouContactNameSanitizer.clean("林知夏 🔕"), "林知夏")
        XCTAssertEqual(GoutouContactNameSanitizer.clean("林夕 Δ"), "林夕")
        XCTAssertEqual(GoutouContactNameSanitizer.clean("周周 4"), "周周")
        XCTAssertEqual(GoutouContactNameSanitizer.clean("Alex"), "Alex")
        XCTAssertEqual(GoutouContactNameSanitizer.clean("Alice Chen"), "Alice Chen")
    }

    func testIntimacyStabilizerLocksUnchangedChatAndDampsNewTurns() {
        let msgs = [
            GoutouChatClipboardMessage(role: .other, text: "我回家了"),
            GoutouChatClipboardMessage(role: .other, text: "回来玩"),
            GoutouChatClipboardMessage(role: .me, text: "你不上班？")
        ]
        let fpMsgs = GoutouLovePlaybookEngine.chatFingerprint(messages: msgs)
        let fpText = GoutouLovePlaybookEngine.chatFingerprint(rawText: "对方: 我回家了\n对方: 回来玩\n我: 你不上班?")
        XCTAssertFalse(fpMsgs.isEmpty)
        XCTAssertEqual(fpMsgs, fpText)

        // 同一段聊天重复扫描：无论模型抽样给出 26° 还是 6°，严格锁定在 14°
        let lockedHigh = GoutouLovePlaybookEngine.stabilizeScore(
            proposed: 26, previousScore: 14, previousFingerprint: fpMsgs, currentFingerprint: fpText, hasPriorLLMScore: true
        )
        XCTAssertTrue(lockedHigh.lockedUnchanged)
        XCTAssertEqual(lockedHigh.score, 14)

        let lockedLow = GoutouLovePlaybookEngine.stabilizeScore(
            proposed: 6, previousScore: 14, previousFingerprint: fpMsgs, currentFingerprint: fpText, hasPriorLLMScore: true
        )
        XCTAssertTrue(lockedLow.lockedUnchanged)
        XCTAssertEqual(lockedLow.score, 14)

        // 出现新消息时：单轮正常平滑变化不超过 ±8°
        let newFP = GoutouLovePlaybookEngine.chatFingerprint(rawText: "对方: 我回家了\n我: 周末约饭不\n对方: 好呀")
        let damped = GoutouLovePlaybookEngine.stabilizeScore(
            proposed: 45, previousScore: 14, previousFingerprint: fpMsgs, currentFingerprint: newFP, hasPriorLLMScore: true
        )
        XCTAssertFalse(damped.lockedUnchanged)
        XCTAssertEqual(damped.score, 22)

        // 触发红牌止损（level 3）允许立刻下调
        let stopLoss = GoutouLovePlaybookEngine.stabilizeScore(
            proposed: 5, previousScore: 40, previousFingerprint: fpMsgs, currentFingerprint: newFP, hasPriorLLMScore: true, stopLossLevel: 3
        )
        XCTAssertEqual(stopLoss.score, 5)
    }

    func testMemoryRadarPreservesFullDetailWithoutTruncation() {
        let longMemory = "最近刚回家了，打算在家歇几天顺便回来玩，说平时上班太累了想彻底放松"
        let reminders = GoutouMemoryRadar.scanReminders(personName: "林知夏 A", memories: [longMemory], lastUpdated: Date())
        XCTAssertEqual(reminders.first?.personName, "林知夏")
        XCTAssertEqual(reminders.first?.badge, "行程跟进")
        XCTAssertEqual(reminders.first?.title, longMemory)
        XCTAssertFalse((reminders.first?.detail ?? "").isEmpty)
    }

    @MainActor
    func testTopBarConstantHeightHubHeaderAndTrimmedQuickMenu() throws {
        // 顶栏空闲 / 拼字 / 智能回复三态恒定同高，打字绝不向上跳动
        XCTAssertEqual(WeTypeTopBarView.idleHeight, WeTypeTopBarView.composingHeight)
        XCTAssertEqual(WeTypeTopBarView.idleHeight, WeTypeTopBarView.smartHeight)

        // 军师工作台关闭按钮保持 30x30 圆形，不再横向拉伸挤占标签栏
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 390, height: 296))
        hub.render(hubSnapshot())
        hub.layoutIfNeeded()
        let close = try XCTUnwrap(descendants(hub).compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "返回键盘" })
        XCTAssertLessThanOrEqual(close.bounds.width, 34)
        XCTAssertGreaterThanOrEqual(close.bounds.width, 26)

        // v5.0.18 极简 2×4 同高军师菜单主屏 + 更多子页（输入法切换与剪贴板），剔除冗余旧入口
        let menu = WeTypeQuickMenuView(frame: CGRect(x: 0, y: 0, width: 390, height: 198))
        menu.render(activeModeTag: 0, skinName: "微信白", shortcutScanEnabled: true)
        menu.layoutIfNeeded()
        let labels = descendants(menu).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(labels.contains("切对象"))
        XCTAssertTrue(labels.contains("换语气"))
        XCTAssertTrue(labels.contains("问军师"))
        XCTAssertTrue(labels.contains("局势"))
        XCTAssertTrue(labels.contains("九宫格"))
        XCTAssertFalse(labels.contains("全屏记忆"))
        XCTAssertFalse(labels.contains("自动识屏:开"))

        menu.switchSubPageForTesting(.moreTools)
        menu.layoutIfNeeded()
        let moreLabels = descendants(menu).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(moreLabels.contains("九宫格"))
        XCTAssertTrue(moreLabels.contains("26键全拼"))
        XCTAssertTrue(moreLabels.contains("英文键盘"))
        XCTAssertTrue(moreLabels.contains("剪贴板"))
    }

    func testEverydaySpokenTypingPrioritizesCommonCharsWithoutHijacking() throws {
        // 优先用真实词库；若测试 bundle 未含大词库，则加载涵盖核心撞车音节与干扰 2 字词的等价词表，确保 CI 100% 实跑所有断言
        let table: GoutouPinyinTable
        let shared = GoutouPinyinTable.shared
        shared.loadIfNeeded()
        if shared.syllableCount > 400 {
            table = shared
        } else {
            let synthetic = GoutouPinyinTable()
            let charsTSV = [
                "#rank\t的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严喝玩笑找聊睡吧吗呀哇啦哈恩谁掉嗯",
                "shui\t水谁睡税|说",
                "qi\t其起期气器汽",
                "ti\t体提题替",
                "tian\t天田添填甜",
                "tiao\t条跳挑调",
                "an\t安按暗案",
                "dian\t点电典殿店",
                "diao\t调掉雕吊钓",
                "ao\t奥傲熬",
                "di\t地第帝低底弟",
                "xiao\t小笑校消效",
                "xian\t现先县线显",
                "zhan\t战展站占",
                "zhao\t照招找召",
                "xi\t西系细喜洗",
                "jian\t建间见件简",
                "jiao\t教交叫较角脚觉",
                "lian\t连联练脸恋",
                "liao\t料疗辽聊",
                "ji\t机己及记几急",
                "li\t理力立利里离",
                "mang\t忙芒盲茫",
                "na\t那拿哪纳",
                "mi\t米密秘迷",
                "en\t恩蒽摁",
                "fo\t佛",
                "shei\t|谁",
                "he\t和合河何核喝",
                "ge\t个各革格哥",
                "wan\t万完晚湾玩",
                "yao\t要药摇咬",
                "zao\t早造糟澡",
                "ma\t马吗麻妈码嘛",
                "ba\t把八巴吧罢爸",
                "ya\t亚压牙雅呀",
                "wa\t瓦挖娃哇",
                "xiang\t相想向像象",
                "qu\t区去取曲趣",
                "chi\t持吃池赤尺",
                "ha\t哈蛤",
                "yi\t一以已意衣",
                "zi\t子自字",
                "zhou\t州周洲",
                "shou\t手首受收瘦",
                "men\t门们闷",
                "ne\t呢",
                "me\t么",
            ].joined(separator: "\n")
            let wordsTSV = [
                "qiti\t气体7",
                "tian\t提案6",
                "diao\t迪奥6",
                "xian\t西安7",
                "jian\t吉安6",
                "lian\t立案6",
                "nami\t纳米6",
                "haha\t哈哈7",
            ].joined(separator: "\n")
            synthetic.load(charsText: charsTSV, wordsText: wordsTSV)
            table = synthetic
        }

        // 1. 此前被 2 字词（气体/提案/迪奥/西安/吉安/立案/纳米）劫持的九宫格单音节，如今常用单字稳居前排
        let shui = table.weTypeNineKeyState(digits: "7484", limit: 12).candidates
        XCTAssertTrue(shui.prefix(4).contains("睡"), "7484 前 4 必须有「睡」，实际 \(shui.prefix(6))")
        XCTAssertTrue(shui.prefix(4).contains("水"), "7484 前 4 必须有「水」，实际 \(shui.prefix(6))")
        XCTAssertNotEqual(shui.first, "气体", "7484 首选不得再被「气体」劫持")

        let tian = table.weTypeNineKeyState(digits: "8426", limit: 12).candidates
        XCTAssertEqual(tian.first, "天", "8426 首选应为「天」，不再被「提案」劫持")

        let dian = table.weTypeNineKeyState(digits: "3426", limit: 12).candidates
        XCTAssertEqual(dian.first, "点", "3426 首选应为「点」，不再被「迪奥」劫持")
        XCTAssertTrue(dian.prefix(4).contains("掉"), "3426 前 4 应包含「掉」，实际 \(dian.prefix(6))")

        let xiao = table.weTypeNineKeyState(digits: "9426", limit: 12).candidates
        XCTAssertEqual(xiao.first, "小", "9426 首选应为「小」，实际 \(xiao.prefix(6))")
        XCTAssertTrue(xiao.prefix(6).contains("笑") && xiao.prefix(6).contains("找"),
                      "9426 前 6 应包含 笑/找，实际 \(xiao.prefix(6))")

        let jian = table.weTypeNineKeyState(digits: "5426", limit: 12).candidates
        XCTAssertTrue(jian.prefix(5).contains("见") && jian.prefix(5).contains("叫") && jian.prefix(5).contains("聊"),
                      "5426 前 5 应包含 见/叫/聊，实际 \(jian.prefix(6))")
        XCTAssertNotEqual(jian.first, "了", "5426 首选不得误出「了」")

        let mang = table.weTypeNineKeyState(digits: "6264", limit: 12).candidates
        XCTAssertEqual(mang.first, "忙", "6264 首选应为「忙」，不再被「纳米」劫持")

        // 2. 常见口语字不再缺失或被生僻字/新闻字挤走
        XCTAssertEqual(table.weTypeNineKeyState(digits: "36", limit: 8).candidates.first, "嗯")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "7434", limit: 8).candidates.first, "谁")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "94", limit: 8).candidates.first, "一")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "7468", limit: 8).candidates.first, "手")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "9468", limit: 8).candidates.first, "周")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "636", limit: 8).candidates.first, "们")
        XCTAssertTrue(table.weTypeNineKeyState(digits: "43", limit: 8).candidates.prefix(4).contains("喝"))
        XCTAssertTrue(table.weTypeNineKeyState(digits: "926", limit: 8).candidates.prefix(5).contains("玩"))
        XCTAssertTrue(table.weTypeNineKeyState(digits: "62", limit: 8).candidates.prefix(4).contains("吗"))
        XCTAssertTrue(table.weTypeNineKeyState(digits: "22", limit: 8).candidates.prefix(4).contains("吧"))
        XCTAssertTrue(table.weTypeNineKeyState(digits: "92", limit: 8).candidates.prefix(3).contains("呀"))

        // 3. 26 键单音节口语优先（不再被「西安/提案/迪奥/相/区/持」挤走）
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "en", limit: 8).candidates.first, "嗯")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "shei", limit: 8).candidates.first, "谁")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "xiang", limit: 8).candidates.first, "想")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "qu", limit: 8).candidates.first, "去")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "chi", limit: 8).candidates.first, "吃")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "tian", limit: 8).candidates.first, "天")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "diao", limit: 8).candidates.first, "掉")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "xian", limit: 8).candidates.first, "先")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "enen", limit: 8).candidates.first, "嗯嗯")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "haha", limit: 8).candidates.first, "哈哈")

        // 4. 个人习惯：误选 1 次不顶掉首选，选到第 2 次才靠前（支持九宫格数字键 d:5426）
        let suite = "test.habit.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GoutouUserFrequencyStore(defaults: defaults)
        table.externalUserBoostLookup = { py, cands in
            store.boostCandidates(forPinyin: py, candidates: cands)
        }
        defer { table.externalUserBoostLookup = nil }
        let untouched = table.weTypeNineKeyState(digits: "5426", limit: 8).candidates.first
        store.recordCommit(pinyin: "jian", word: "聊", extraKey: "d:5426")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "5426", limit: 8).candidates.first, untouched)
        store.recordCommit(pinyin: "jian", word: "聊", extraKey: "d:5426")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "5426", limit: 8).candidates.first, "聊")
    }

    /// v4.0.13：验证联合非重叠 Viterbi 网格整句解码（九宫格 + 26 键「我想去 / 我想去吃饭 / 我是 / 你在干嘛 / 我很想你 / 我有点饿了」）、
    /// 部分上屏、26 键人工分词，以及候选栏第 1 个零背景填充与按钮池复用。
    @MainActor
    func testJointLatticeDecodesSentencesAndTopBarHasNoFirstBackgroundFill() throws {
        let synthetic = GoutouPinyinTable()
        let charsTSV = [
            "#rank\t的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严喝玩笑找聊睡吧吗呀哇啦哈恩谁掉嗯饿饭虾米室嘛",
            "wo\t我握窝卧", "yo\t哟唷", "xiang\t相想向像象", "zhang\t长张账掌",
            "qu\t区去取曲趣", "ru\t如入乳", "su\t速素苏", "pu\t普扑铺",
            "xi\t西系细喜洗", "xia\t下夏辖吓", "a\t阿啊", "mi\t米密秘迷",
            "ni\t你尼泥拟", "ng\t|嗯", "m\t呣", "n\t嗯", "o\t哦噢喔",
            "chi\t持吃池赤尺", "fan\t反范饭烦翻", "fa\t发法罚", "dao\t到道倒刀",
            "zai\t在再载", "wai\t外歪", "gan\t干感敢赶", "ga\t尬嘎",
            "ma\t马吗麻妈码嘛", "ha\t哈蛤", "hao\t好号豪",
            "hen\t很恨狠", "gen\t跟根", "shi\t是时事十市",
            "you\t有又友游右", "dian\t点电典殿店", "e\t额恶饿鹅", "le\t了乐",
            "xian\t现先县线显", "an\t安按暗案",
        ].joined(separator: "\n")
        let wordsTSV = [
            "xiami\t虾米4",
            "xiangqu\t相去2|乡曲1|想去1",
            "woshi\t卧室2|我市2",
            "chifan\t吃饭3",
            "chidao\t迟到3",
            "ganma\t干吗2",
            "haoma\t好吗3",
            "xian\t西安4",
            "youdian\t有点3",
        ].joined(separator: "\n")
        synthetic.load(charsText: charsTSV, wordsText: wordsTSV)

        // 1. 九宫格打「我想去」(969426478)：绝不再拆成 wo'xi'a'mi'ru，一步出「我想去」
        let r9 = synthetic.weTypeNineKeyState(digits: "969426478", limit: 12)
        XCTAssertEqual(r9.candidates.first, "我想去", "九宫格 969426478 首选必须为「我想去」，实际 \(r9.candidates.prefix(6))")
        XCTAssertEqual(r9.pinyinDisplay, "wo'xiang'qu")
        XCTAssertEqual(r9.bestSegments, ["wo", "xiang", "qu"])

        // 2. 26 键打「woxiangqu」：绝不再出「我相去」，一步出「我想去」
        let r26 = synthetic.weTypeFullPinyinState(rawPinyin: "woxiangqu", limit: 12)
        XCTAssertEqual(r26.candidates.first, "我想去", "26 键 woxiangqu 首选必须为「我想去」，实际 \(r26.candidates.prefix(6))")

        // 3. 长句与高频口语连打：我想去吃饭 / 你在干嘛 / 我很想你 / 我是 / 我有点饿了
        XCTAssertEqual(synthetic.weTypeNineKeyState(digits: "969426478244326", limit: 10).candidates.first, "我想去吃饭")
        XCTAssertEqual(synthetic.weTypeFullPinyinState(rawPinyin: "woxiangquchifan", limit: 10).candidates.first, "我想去吃饭")
        XCTAssertEqual(synthetic.weTypeNineKeyState(digits: "6492442662", limit: 10).candidates.first, "你在干嘛")
        XCTAssertEqual(synthetic.weTypeNineKeyState(digits: "964369426464", limit: 10).candidates.first, "我很想你")
        XCTAssertEqual(synthetic.weTypeNineKeyState(digits: "96744", limit: 10).candidates.first, "我是")
        XCTAssertEqual(synthetic.weTypeFullPinyinState(rawPinyin: "woshi", limit: 10).candidates.first, "我是")
        XCTAssertEqual(synthetic.weTypeNineKeyState(digits: "969683426353", limit: 10).candidates.first, "我有点饿了")

        // 4. 26 键人工分词 xi'an → 西安，而 xian → 先
        XCTAssertEqual(synthetic.weTypeFullPinyinState(rawPinyin: "xi'an", limit: 8).candidates.first, "西安")
        XCTAssertEqual(synthetic.weTypeFullPinyinState(rawPinyin: "xian", limit: 8).candidates.first, "先")

        // 5. 九宫格缓存 + 逐词上屏：打 969426478 点「我想」只消耗 7 位数字，剩余 78 → 「去」
        let engine = NineKeyInputEngine(table: synthetic)
        for d in "969426478" { engine.appendDigit(d) }
        XCTAssertEqual(engine.weTypeState(limit: 28).candidates.first, "我想去")
        engine.commitCandidate("我想")
        XCTAssertEqual(engine.digits, "78")
        XCTAssertEqual(engine.weTypeState(limit: 28).candidates.first, "去")

        // 6. 顶栏候选第 1 个无背景填充，且连续更新复用同一批 UIButton 实例零重建
        let topBar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: 38))
        topBar.render(.composing(pinyin: "wo'xiang'qu", candidates: ["我想去", "我想", "我"], expanded: false))
        topBar.layoutIfNeeded()
        let firstButtons = descendants(topBar).compactMap { $0 as? NineKeyButton }.filter { !$0.isHidden && $0.payload == "我想去" }
        let firstBtn = try XCTUnwrap(firstButtons.first)
        XCTAssertEqual(firstBtn.normalColor, .clear, "首候选不得有背景填充")
        XCTAssertEqual(firstBtn.backgroundColor, .clear, "首候选背景色必须为透明")

        topBar.render(.composing(pinyin: "wo'xiang'qu'chi'fan", candidates: ["我想去吃饭", "我想去", "我"], expanded: false))
        topBar.layoutIfNeeded()
        let updatedFirst = try XCTUnwrap(descendants(topBar).compactMap { $0 as? NineKeyButton }.first { !$0.isHidden && $0.payload == "我想去吃饭" })
        XCTAssertTrue(firstBtn === updatedFirst, "连续打字应复用同一候选按钮实例而非销毁重建")
    }

    /// v4.0.14：验证九宫格多段音节锁定（选完前面拼音左栏立刻出后面拼音并直接选后续字）、
    /// 全音节代表字保底（74 不丢起/气）、30万 Pro 词库接入网格连打，以及狗头智能体全维度操盘与自学合并。
    @MainActor
    func testMultiSegmentSyllableLockingProLatticeAndAutonomousAgent() throws {
        let synthetic = GoutouPinyinTable()
        let charsTSV = [
            "#rank\t的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严喝玩笑找聊睡吧吗呀哇啦哈恩谁掉嗯底捞瑞幸",
            "wo\t我握窝卧", "xiang\t相想向像象", "qu\t区去取曲趣",
            "liao\t料疗辽聊", "jian\t建间见件简", "jiao\t教交叫较", "lian\t连联练脸",
            "tian\t天田添填甜", "tiao\t条跳挑调",
            "yi\t一以已意", "qi\t起气期其器", "shi\t是时事十", "ri\t日", "pi\t皮批",
            "hai\t海还害孩", "di\t底地第低", "lao\t捞老劳", "sheng\t生声省",
            "mao\t猫毛帽", "ka\t咖卡",
        ].joined(separator: "\n")
        let wordsTSV = [
            "liaotian\t聊天6",
            "jintian\t今天6",
            "yiqi\t一起6",
        ].joined(separator: "\n")
        synthetic.load(charsText: charsTSV, wordsText: wordsTSV)

        // 1. 多段锁音：打 54268426（liao'tian）→ 先锁 liao → 左栏立刻给出后续 8426 的 tian/tiao → 再锁 tian → 选单字「聊」保留 tian 锁直出「天」！
        let engine = NineKeyInputEngine(table: synthetic)
        for d in "54268426" { engine.appendDigit(d) }
        engine.toggleLockedSyllable("liao")
        XCTAssertEqual(engine.lockedSyllables, ["liao"])
        let afterFirstLock = engine.weTypeState(limit: 16)
        XCTAssertTrue(afterFirstLock.syllableOptions.contains("tian"), "锁完首音节 liao 后左栏必须立刻出现后续音节 tian，实际 \(afterFirstLock.syllableOptions)")
        XCTAssertEqual(afterFirstLock.candidates.first, "聊天")
        engine.toggleLockedSyllable("tian")
        XCTAssertEqual(engine.lockedSyllables, ["liao", "tian"])
        engine.commitCandidate("聊")
        XCTAssertEqual(engine.digits, "8426")
        XCTAssertEqual(engine.lockedSyllables, ["tian"])
        XCTAssertEqual(engine.weTypeState(limit: 10).candidates.first, "天")

        // 撤回锁定测试
        engine.toggleLockedSyllable(NineKeyInputEngine.undoLockToken)
        XCTAssertTrue(engine.lockedSyllables.isEmpty)

        // 2. 30万 Pro 词库接入九宫格与全拼网格中间转移：连打不在内置表中的「我想去猫咖」在 9 键与 26 键均一步直出！
        synthetic.externalExactLookup = { py in
            if py == "maoka" { return [(5, "猫咖")] }
            if py == "haidilao" { return [(6, "海底捞")] }
            return []
        }
        let pro26 = synthetic.weTypeFullPinyinState(rawPinyin: "woxiangqumaoka", limit: 10)
        XCTAssertEqual(pro26.candidates.first, "我想去猫咖")
        let pro9 = synthetic.weTypeNineKeyState(digits: "96942647862652", limit: 10)
        XCTAssertEqual(pro9.candidates.first, "我想去猫咖")
        let mid26 = synthetic.weTypeFullPinyinState(rawPinyin: "woxiangq", limit: 10)
        XCTAssertTrue(mid26.candidates.prefix(4).contains("我想去"), "输入未完前缀 woxiangq 也应连贯出「我想去」，实际 \(mid26.candidates.prefix(5))")

        // 3. 狗头智能体全维度 JSON 解析 + 跨回合自主学习合并 + 口吻镜像 + 工作台渲染
        let prior = GoutouAgentSelfLearning(
            frameStatus: "势均力敌拉扯",
            operatingThesis: "先轻松接梗不查户口",
            lastTurnReview: "上轮问上班略显生硬",
            effectiveTactics: ["轻度调侃"],
            failedTactics: ["连环查户口"],
            emotionalHooks: ["美食"]
        )
        let llmDict: [String: Any] = [
            "reply_options": [
                ["tag": "推拉接梗", "text": "难怪看你今天这么精神 || 回来打算逛几天", "expected_reaction": "笑回并主动告诉你行程"],
                ["tag": "反客为主", "text": "正好我也想找个地儿放风", "expected_reaction": "顺势问你去哪"],
            ],
            "playbook": [
                "intimacy_score": 38,
                "stage_goal": "建立轻松日常互动惯性",
                "must_do": ["顺着回来玩自然埋钩子"],
                "must_avoid": ["禁止再追问上班细节"],
                "timing": [
                    "action": "延迟回",
                    "wait_window": "晾 15-25 分钟再回",
                    "should_reply_now": true,
                    "reason": "避免秒回暴露需求感，保持松弛框架"
                ],
                "subtext_xray": [
                    "surface_mood": "轻松放松",
                    "hidden_thought": "我告诉你回来玩是给你递话茬，别继续查户口就行",
                    "signal_type": "抛球试探"
                ],
                "outcome_forecast": [
                    "if_follow_plan": "她会打开话匣子主动分享行程",
                    "likely_reaction_a": "主动说回来呆几天并问你近况",
                    "likely_reaction_b": "简短回几天 → 轻松收尾留白",
                    "if_common_mistake": "追问请假/工资会直接把天聊死"
                ],
                "three_move_plan": [
                    "move_1_now": "轻松接住回来玩并抛轻好奇钩子",
                    "move_2_next": "明天发一张质感探店朋友圈吸引互动",
                    "move_3_target": "借她空闲窗口自然约一次咖啡/晚餐"
                ],
                "moments_bait": [
                    "visual_idea": "傍晚咖啡或夜市氛围图，不露正脸",
                    "caption": "偷得半日闲",
                    "best_time": "明晚 21:30",
                    "expected_effect": "触发她点赞评论问你在哪"
                ],
                "date_blueprint": [
                    "readiness": "可抛模糊试探",
                    "invite_line": "趁你回来玩，有空碰个面喝杯东西",
                    "plan_b_if_declined": "行那你先陪家人，改天有空再约"
                ],
                "self_learning": [
                    "frame_status": "我方主导牵引",
                    "operating_thesis": "用松弛玩梗建立情绪价值，绝不盘问细节",
                    "last_turn_review": "本轮停止查户口后对方重新抛球回来玩",
                    "effective_tactics": ["松弛接梗", "轻度调侃"],
                    "failed_tactics": ["盘问上班"],
                    "emotional_hooks": ["回家放松"]
                ],
                "stop_loss": ["level": 0, "badge": "🟢 推进健康", "reason": "正常推进", "evidence": "主动抛球", "action": "稳步推进", "graceful_exit_line": ""]
            ]
        ]
        let opts = GoutouLovePlaybookEngine.parseReplyOptions(from: llmDict)
        XCTAssertEqual(opts.count, 2)
        XCTAssertEqual(opts[0].tag, "推拉接梗")
        XCTAssertEqual(opts[0].expectedReaction, "笑回并主动告诉你行程")

        let pb = GoutouLovePlaybookEngine.parsePlaybook(
            from: llmDict, personName: "测试", memories: [], fallbackScore: 30, priorSelfLearning: prior
        )
        let agent = try XCTUnwrap(pb.agentPlan)
        XCTAssertEqual(agent.timing.action, "延迟回")
        XCTAssertEqual(agent.subtextRead.signalType, "抛球试探")
        XCTAssertEqual(agent.momentsBait.caption, "偷得半日闲")
        XCTAssertTrue(agent.selfLearning.effectiveTactics.contains("松弛接梗"))
        XCTAssertTrue(agent.selfLearning.effectiveTactics.contains("轻度调侃"))
        XCTAssertTrue(agent.selfLearning.failedTactics.contains("连环查户口"))
        XCTAssertTrue(agent.selfLearning.failedTactics.contains("盘问上班"))

        // 实时绿色气泡口吻镜像测试
        let voiceMirror = GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: ["你不上班？", "你来干嘛？"])
        XCTAssertTrue(voiceMirror.contains("你不上班？"))
        XCTAssertTrue(voiceMirror.contains("严禁加「～」"))

        // 渲染智能体工作台「操盘」页，验证节奏/潜台词/三步路线图与场外武器均正常渲染
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 390, height: 332))
        var snap = hubSnapshot()
        snap.replyOptions = opts
        snap.replies = opts.map(\.text)
        snap.lovePlaybook = pb
        hub.selectTab(.playbook)
        hub.render(snap)
        hub.layoutIfNeeded()
        let renderedLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(renderedLabels.contains { $0.contains("晾 15-25 分钟再回") })
        XCTAssertTrue(renderedLabels.contains { $0.contains("给你递话茬") })
        try tap("朋友圈狙击", in: hub)
        let baitLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(baitLabels.contains { $0.contains("偷得半日闲") })
    }

    /// v4.0.15：验证超级智能体定时战术任务持久化与倒计时、//自由指令解析、双核对抗预演解析，
    /// 以及键盘工作台「润色」页触发对抗模拟 &「操盘」页实时联动定时任务卡片。
    @MainActor
    func testSuperAgentMissionsAdversarialSimulationAndFreeformDirective() throws {
        // 1. 微信输入框 //自由指令 解析（支持半角 // 与全角 ／／）
        let d1 = try XCTUnwrap(GoutouFreeformDirective.parse("//帮我自然把她约到明晚吃火锅"))
        XCTAssertEqual(d1.directive, "帮我自然把她约到明晚吃火锅")
        XCTAssertEqual(d1.rawDraftLength, "//帮我自然把她约到明晚吃火锅".count)
        let d2 = try XCTUnwrap(GoutouFreeformDirective.parse("／／故意冷她一下拉回框架"))
        XCTAssertEqual(d2.directive, "故意冷她一下拉回框架")
        XCTAssertNil(GoutouFreeformDirective.parse("/约 周末"))
        XCTAssertNil(GoutouFreeformDirective.parse("普通聊天消息"))

        // 2. 定时战术任务持久存储 & 倒计时格式化
        let suite = "test.missions.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let futureMission = GoutouAgentMission(
            personName: "测试对象",
            title: "晾20分钟再松弛接话",
            actionType: "延迟回复",
            scheduledAt: Date().addingTimeInterval(20 * 60),
            script: "回来玩几天呀",
            reason: "避免秒回暴露需求感"
        )
        let saved = GoutouAgentMissionStore.upsert(futureMission, in: defaults)
        XCTAssertEqual(saved.count, 1)
        XCTAssertTrue(futureMission.countdownText().contains("分钟后出手"))
        let dueMission = GoutouAgentMission(
            personName: "测试对象",
            title: "黄金破冰",
            actionType: "黄金破冰",
            scheduledAt: Date().addingTimeInterval(-60),
            script: "刚刚路过一家超香的店"
        )
        XCTAssertTrue(dueMission.isDue)
        XCTAssertTrue(dueMission.countdownText().contains("已到最佳出手窗口"))
        let afterDone = GoutouAgentMissionStore.markCompleted(id: futureMission.id, in: defaults)
        XCTAssertEqual(afterDone.first?.isCompleted, true)

        // 3. 双核对抗预演解析（模拟她怎么回 + 内心OS + 心动/防备变化 + 必杀精修版）
        let simDict: [String: Any] = [
            "predicted_reply": "啊还好吧，周末再看",
            "inner_monologue": "感觉你有点太急着约我了，还没那么熟",
            "attraction_delta": -2,
            "defense_delta": 5,
            "verdict_badge": "🔴 易掉价·建议换精修版",
            "critique": "直接问周末有没有空压力太大，容易触发防备",
            "upgraded_reply": "发现一家巨绝的火锅，改天带你去探探雷"
        ]
        let sim = try XCTUnwrap(GoutouAdversarialSimulation.parse(from: simDict, draft: "周末有空一起吃饭吗"))
        XCTAssertEqual(sim.attractionDelta, -2)
        XCTAssertEqual(sim.defenseDelta, 5)
        XCTAssertEqual(sim.upgradedReply, "发现一家巨绝的火锅，改天带你去探探雷")

        // 4. 键盘工作台「润色」页触发对抗模拟并渲染判决 +「操盘」页联动显示定时任务
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 390, height: 332))
        var triggeredSim = false
        hub.onAction = {
            if case .runAdversarialSimulation = $0 { triggeredSim = true }
        }
        var snap = hubSnapshot()
        snap.rewriteDraft = "周末有空一起吃饭吗"
        snap.simulationReport = sim
        snap.activeMissions = [futureMission]
        hub.selectTab(.rewrite)
        hub.render(snap)
        hub.layoutIfNeeded()
        let rewriteLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(rewriteLabels.contains { $0.contains("发现一家巨绝的火锅") })
        XCTAssertTrue(rewriteLabels.contains { $0.contains("啊还好吧，周末再看") })
        try tap("⚔️ 模拟她看到这句怎么回", in: hub)
        XCTAssertTrue(triggeredSim)

        hub.selectTab(.playbook)
        hub.render(snap)
        hub.layoutIfNeeded()
        let playbookLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(playbookLabels.contains { $0.contains("回来玩几天呀") })
    }

    @MainActor
    func testFastScanPrefsReasoningEffortAndFastLanePlaybookPreservation() throws {
        // 1. GoutouKeyboardPrefs.fastScanModeEnabled 默认开启，且旧版 JSON 缺字段时安全回退为 true
        let defaultPrefs = GoutouKeyboardPrefs()
        XCTAssertTrue(defaultPrefs.fastScanModeEnabled)
        let legacyJSON = #"{"skin":"apple","shortcutScanEnabled":true}"#.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(GoutouKeyboardPrefs.self, from: legacyJSON)
        XCTAssertTrue(decodedLegacy.fastScanModeEnabled)
        XCTAssertEqual(GoutouSmartBridgeWatcher.defaultIntervalSeconds, 0.2, accuracy: 0.001)

        // 2. GoutouConfig 思考强度跨厂商协议适配 + 导入导出 + 旧 JSON 向后兼容
        let legacyCfgJSON = #"{"baseURL":"https://api.openai.com/v1","model":"gpt-5","apiKey":"sk-1234"}"#.data(using: .utf8)!
        let legacyCfg = try JSONDecoder().decode(GoutouConfig.self, from: legacyCfgJSON)
        XCTAssertEqual(legacyCfg.reasoningEffort, .auto)
        var autoBody: [String: Any] = ["model": "gpt-5"]
        XCTAssertFalse(legacyCfg.applyReasoningParameters(to: &autoBody))
        XCTAssertNil(autoBody["reasoning_effort"])

        let openAICfg = GoutouConfig(baseURL: "https://api.openai.com/v1", model: "gpt-5-mini", apiKey: "sk-1", reasoningEffort: .none)
        let roundTrip = try XCTUnwrap(GoutouConfig.parse(importText: openAICfg.exportText))
        XCTAssertEqual(roundTrip.reasoningEffort, .none)
        var openAIBody: [String: Any] = [:]
        XCTAssertTrue(openAICfg.applyReasoningParameters(to: &openAIBody))
        XCTAssertEqual(openAIBody["reasoning_effort"] as? String, "none")

        let qwenCfg = GoutouConfig(baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen3-max", apiKey: "sk-q", reasoningEffort: .none)
        var qwenBody: [String: Any] = [:]
        XCTAssertTrue(qwenCfg.applyReasoningParameters(to: &qwenBody))
        XCTAssertEqual(qwenBody["enable_thinking"] as? Bool, false)

        let doubaoCfg = GoutouConfig(baseURL: "https://ark.cn-beijing.volces.com/api/v3", model: "doubao-seed-1.6", apiKey: "sk-d", reasoningEffort: .none)
        var doubaoBody: [String: Any] = [:]
        XCTAssertTrue(doubaoCfg.applyReasoningParameters(to: &doubaoBody))
        XCTAssertEqual((doubaoBody["thinking"] as? [String: String])?["type"], "disabled")

        // 3. 极速 2 秒通道 JSON 解析时，刷新 timing/subtext/score 的同时无损保留同一联系人的深层三步路线/朋友圈/自学档案
        let existingPlan = GoutouAgentOperationPlan(
            timing: GoutouAgentTimingVerdict(action: "缓回", waitWindow: "10分钟", shouldReplyNow: true, reason: "旧节奏"),
            subtextRead: GoutouAgentSubtextRead(surfaceMood: "平静", hiddenThought: "旧潜台词", signalType: "日常"),
            forecast: GoutouAgentOutcomeForecast(ifFollowPlan: "升温", likelyReactionA: "笑回", likelyReactionB: "接梗", ifCommonMistake: "冷场"),
            threeMoves: GoutouAgentThreeMovePlan(move1Now: "先轻松接梗", move2Next: "顺势约探店", move3Target: "周末见面"),
            momentsBait: GoutouAgentMomentsBait(visualIdea: "夕阳咖啡", caption: "偷得半日闲", bestTime: "周五20:30", expectedEffect: "引她点赞"),
            dateBlueprint: GoutouAgentDateBlueprint(readiness: "可邀约", inviteLine: "周五带你探新店", planBIfDeclined: "改下周"),
            selfLearning: GoutouAgentSelfLearning(frameStatus: "我方主导牵引", operatingThesis: "幽默推拉", lastTurnReview: "有效", effectiveTactics: ["反套路玩笑"], failedTactics: ["连环查户口"], emotionalHooks: ["猫"])
        )
        let priorPB = GoutouLovePlaybook(
            personName: "小夏",
            intimacyScore: 42,
            stage: .s3Attraction,
            stageGoal: "升温",
            nextMilestone: "线下见面",
            strategyBrief: "保持幽默松弛",
            mustDo: ["接住吐槽并轻推拉"],
            mustAvoid: ["不要说教"],
            missingIntel: [],
            knownIntelTags: [],
            confessionReadiness: "暂不表白",
            stopLoss: .healthy,
            updatedAt: Date(),
            isFromLLM: true,
            sourceFingerprint: "old_fp",
            agentPlan: existingPlan
        )
        let fastLaneDict: [String: Any] = [
            "analysis": "她在主动抛近况，情绪不错",
            "tone": "轻松分享",
            "subtext": "想让你顺着接话并问她回来几天",
            "intimacy_score": 46,
            "timing": [
                "action": "稳步回复",
                "wait_window": "3-6分钟",
                "should_reply_now": true,
                "reason": "窗口热，别晾太久"
            ]
        ]
        let mergedPB = GoutouLovePlaybookEngine.parsePlaybook(
            from: fastLaneDict,
            personName: "小夏",
            memories: ["养猫"],
            fallbackScore: 42,
            previousFingerprint: "old_fp",
            currentFingerprint: "new_fp",
            hasPriorLLMScore: true,
            priorSelfLearning: existingPlan.selfLearning,
            priorAgentPlan: existingPlan,
            priorPlaybook: priorPB
        )
        XCTAssertEqual(mergedPB.intimacyScore, 46)
        XCTAssertEqual(mergedPB.agentPlan?.timing.waitWindow, "3-6分钟")
        XCTAssertEqual(mergedPB.agentPlan?.subtextRead.hiddenThought, "想让你顺着接话并问她回来几天")
        XCTAssertEqual(mergedPB.agentPlan?.threeMoves.move2Next, "顺势约探店")
        XCTAssertEqual(mergedPB.agentPlan?.momentsBait.caption, "偷得半日闲")
        XCTAssertEqual(mergedPB.agentPlan?.selfLearning.effectiveTactics, ["反套路玩笑"])
        XCTAssertEqual(mergedPB.mustDo, ["接住吐槽并轻推拉"])
    }

    @MainActor
    func testHubKeepsStopLossActionVisibleWithoutExpanding() throws {
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 320, height: 296))
        var snapshot = hubSnapshot()
        var plan = GoutouLovePlaybookEngine.localBaseline(
            personName: snapshot.personName, memories: [], warmthScore: 0
        )
        plan.stopLoss = GoutouStopLossVerdict(level: 3, badge: "止损", reason: "明确拒绝",
            evidence: "请勿联系", action: "尊重对方意愿，停止联系", gracefulExitLine: "")
        snapshot.lovePlaybook = plan
        hub.render(snapshot)
        hub.selectTab(.playbook)
        hub.layoutIfNeeded()
        let advice = try XCTUnwrap(descendants(hub).compactMap { $0 as? UILabel }.first {
            ($0.text ?? "").contains(plan.stopLoss.action)
        })
        assertFullyVisible(advice, in: hub)
    }

    @MainActor
    private func assertFullyVisible(_ view: UIView, in hub: GoutouDeluxeHubView) {
        XCTAssertFalse(view.bounds.isEmpty)
        var parent: UIView? = view
        while let current = parent {
            XCTAssertFalse(current.isHidden)
            if current.clipsToBounds || current === hub {
                XCTAssertTrue(current.bounds.contains(view.convert(view.bounds, to: current)))
            }
            if current === hub { return }
            parent = current.superview
        }
        XCTFail("该视图不在工作台内")
    }

    @MainActor
    private func assertBounded(_ panel: GoutouPanelView, file: StaticString = #filePath, line: UInt = #line) {
        let labels = descendants(panel).compactMap { $0 as? UILabel }
        XCTAssertTrue(labels.allSatisfy { ($0.text ?? "").count < 800 }, "No full long paragraph in one UILabel", file: file, line: line)
        XCTAssertTrue(labels.allSatisfy { $0.bounds.height < 1800 }, "No giant text backing layer", file: file, line: line)
        XCTAssertEqual(panel.bounds.height, 302, file: file, line: line)
    }

    @MainActor
    func testLongContextNavigationAndSharedPreview() throws {
        // Synthetic content only: 17 segments, 16422 total characters, one 15974-character segment.
        let large = String(repeating: "合成上下文", count: 3200).prefix(15974)
        let segments = [GoutouSegment(speaker: .opponent, text: String(large))]
            + (0..<16).map { _ in GoutouSegment(speaker: .me, text: String(repeating: "测", count: 28)) }
        XCTAssertEqual(segments.reduce(0) { $0 + $1.text.count }, 16422)
        let profile = GoutouPersonProfile(name: "合成测试", segments: segments)
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: segments, memory: [],
            profiles: [profile], activeProfileID: profile.id, lastResult: nil, configSummary: "", memoryNote: nil)
        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.addSubview(panel)
        defer { window.isHidden = true }
        panel.render(snapshot)
        panel.layoutIfNeeded()

        // Reproduce the old layout mechanism without allocating its enormous rendered bitmap.
        let oldLabel = UILabel()
        oldLabel.font = .systemFont(ofSize: 13)
        oldLabel.numberOfLines = 0
        oldLabel.text = String(large)
        XCTAssertGreaterThan(oldLabel.sizeThatFits(CGSize(width: 330, height: CGFloat.greatestFiniteMagnitude)).height, 5000)

        for _ in 0..<12 {
            try tap("上下文 17 段", in: panel)
            assertBounded(panel)
            try tap("查看第 1 段全文", in: panel)
            assertBounded(panel)
            try tap("下一页", in: panel)
            assertBounded(panel)
            try tap("上一页", in: panel)
            try tap("返回上下文明细", in: panel)
            for _ in 0..<4 { try tap("下一页", in: panel); assertBounded(panel) }
            try tap("上下文 17 段", in: panel)
        }
        snapshot.sharedChat = SharedChatSnapshot(messages: (0..<9).map {
            GoutouChatClipboardMessage(role: $0 % 2 == 0 ? .me : .other, text: "合成消息\($0)")
        }, updatedAt: Date())
        panel.render(snapshot)
        panel.showSharedChatPreview()
        panel.layoutIfNeeded()
        assertBounded(panel)
        XCTAssertEqual(descendants(panel).compactMap { $0 as? UILabel }.filter { ($0.text ?? "").contains("合成消息") }.count, 9)
        XCTAssertTrue(descendants(panel).compactMap { $0 as? UIButton }.contains { ($0.title(for: .normal) ?? "").contains("上下文 17 段 · 16422 字") })
        // Failed read clears all previously displayed shared messages.
        snapshot.sharedChat = nil
        snapshot.sharedChatError = "尚未保存聊天"
        panel.render(snapshot)
        XCTAssertFalse(descendants(panel).compactMap { $0 as? UILabel }.contains { ($0.text ?? "").contains("合成消息") })
        XCTAssertEqual(snapshot.segments, segments)
    }

    /// 只记录面板发出的动作；面板本身不发网络请求，所以「使用这份聊天」只会走这一条回调。
    private final class PanelActionRecorder: GoutouPanelViewDelegate {
        private(set) var actions: [GoutouPanelAction] = []
        func goutouPanel(_ panel: GoutouPanelView, didTrigger action: GoutouPanelAction) {
            actions.append(action)
        }
    }

    /// 阶段 8：面板必须把「读到了」和「正在使用」画成两个能分辨的状态，
    /// 点「使用这份聊天」只发一个动作（不顺手触发分析）。
    @MainActor
    func testSharedChatPreviewRequiresExplicitUse() throws {
        let messages = (0..<8).map { GoutouChatClipboardMessage(role: $0 % 2 == 0 ? .me : .other, text: "合成消息\($0)") }
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: [], memory: [], profiles: [],
            activeProfileID: UUID(), lastResult: nil, configSummary: "", memoryNote: nil)
        snapshot.sharedChat = SharedChatSnapshot(messages: messages, updatedAt: savedAt)

        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.addSubview(panel)
        defer { window.isHidden = true }
        let recorder = PanelActionRecorder()
        panel.delegate = recorder

        panel.render(snapshot)
        panel.showSharedChatPreview()
        panel.layoutIfNeeded()
        assertBounded(panel)

        // B：读到了，但还没使用
        XCTAssertTrue(labels(in: panel).contains("已读取 8 条聊天"))
        XCTAssertFalse(labels(in: panel).contains { $0.hasPrefix("已使用识别聊天") })
        XCTAssertTrue(titles(in: panel).contains { $0.hasPrefix("使用这份聊天") })
        XCTAssertFalse(titles(in: panel).contains { $0.contains("取消使用识别聊天") })
        XCTAssertEqual(labels(in: panel).filter { $0.contains("合成消息") }.count, 8)

        // 点「使用这份聊天」：只发一个动作，阶段 8 不接 AI
        try tap("使用这份聊天", in: panel)
        XCTAssertEqual(recorder.actions.count, 1)
        XCTAssertTrue(recorder.actions.contains { if case .useRecognizedChat = $0 { return true }; return false })
        XCTAssertFalse(recorder.actions.contains { if case .analyze = $0 { return true }; return false })

        // C：正在使用
        snapshot.activeRecognizedChat = RecognizedChatContext(messages: messages, updatedAt: savedAt)
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains("已使用识别聊天 · 8 条"))
        XCTAssertTrue(titles(in: panel).contains { $0.contains("取消使用识别聊天") })
        XCTAssertFalse(titles(in: panel).contains { $0.hasPrefix("使用这份聊天") })
        XCTAssertEqual(labels(in: panel).filter { $0.contains("合成消息") }.count, 8)
        assertBounded(panel)

        // 再点一次：只发取消动作；预览还在，只是回到 B
        try tap("取消使用识别聊天", in: panel)
        XCTAssertTrue(recorder.actions.contains { if case .cancelRecognizedChatUse = $0 { return true }; return false })
        snapshot.activeRecognizedChat = nil
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains("已读取 8 条聊天"))
        XCTAssertEqual(labels(in: panel).filter { $0.contains("合成消息") }.count, 8)
        assertBounded(panel)
    }

    /// 阶段 9：只有点「分析这段聊天」才会发出分析动作——读取和使用都不发；
    /// 分析区只画一份分析，不出现推荐回复，也不出现插入按钮。
    @MainActor
    func testRecognizedChatAnalysisNeedsExplicitTap() throws {
        let messages = (0..<4).map { GoutouChatClipboardMessage(role: $0 % 2 == 0 ? .me : .other, text: "合成消息\($0)") }
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: [], memory: [], profiles: [],
            activeProfileID: UUID(), lastResult: nil, configSummary: "", memoryNote: nil)
        snapshot.sharedChat = SharedChatSnapshot(messages: messages, updatedAt: savedAt)
        snapshot.activeRecognizedChat = RecognizedChatContext(messages: messages, updatedAt: savedAt)

        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.addSubview(panel)
        defer { window.isHidden = true }
        let recorder = PanelActionRecorder()
        panel.delegate = recorder

        panel.render(snapshot)
        panel.showSharedChatPreview()
        panel.layoutIfNeeded()

        // idle：有入口，但还没有任何分析内容
        XCTAssertTrue(labels(in: panel).contains("【聊天分析】"))
        XCTAssertTrue(titles(in: panel).contains { $0.hasPrefix("分析这段聊天") })

        // 「读取识别聊天」只发读取动作，不发分析
        try tap("读取识别聊天", in: panel)
        XCTAssertEqual(recorder.actions.count, 1)
        XCTAssertTrue(recorder.actions.contains { if case .readRecognizedChat = $0 { return true }; return false })
        XCTAssertFalse(recorder.actions.contains { if case .analyzeRecognizedChat = $0 { return true }; return false })
        XCTAssertFalse(recorder.actions.contains { if case .analyze = $0 { return true }; return false })

        // 「分析这段聊天」只发一个分析动作
        try tap("分析这段聊天", in: panel)
        XCTAssertEqual(recorder.actions.count, 2)
        XCTAssertTrue(recorder.actions.contains { if case .analyzeRecognizedChat = $0 { return true }; return false })

        // loading：写清正在分析，按钮换成取消分析，不能再点第二次
        snapshot.recognizedChatAnalysis = .loading
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains { $0.hasPrefix("正在分析") })
        XCTAssertTrue(titles(in: panel).contains { $0.hasPrefix("取消分析") })
        XCTAssertFalse(titles(in: panel).contains { $0.hasPrefix("分析这段聊天") })
        assertBounded(panel)

        // success：分析 / 对方状态 / 恰好三条候选卡片，且没有「发送」「插入」
        let result = RecognizedChatResult(
            analysis: "对方在确认今晚的安排。",
            tone: "轻松、在推进",
            replies: ["好啊，七点老地方", "你先定地方，我都行", "行，那我请客"]
        )
        snapshot.recognizedChatAnalysis = .success(result)
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains("【聊天分析】"))
        XCTAssertTrue(labels(in: panel).contains("【对方状态】"))
        XCTAssertTrue(labels(in: panel).contains("【推荐回复】"))
        XCTAssertTrue(labels(in: panel).contains("对方在确认今晚的安排。"))
        XCTAssertTrue(labels(in: panel).contains("轻松、在推进"))
        XCTAssertTrue(labels(in: panel).contains("① 好啊，七点老地方"))
        XCTAssertTrue(labels(in: panel).contains("② 你先定地方，我都行"))
        XCTAssertTrue(labels(in: panel).contains("③ 行，那我请客"))
        let replyMarks = ["①", "②", "③"]
        let replyCards = labels(in: panel).filter { label in replyMarks.contains(where: label.hasPrefix) }
        XCTAssertEqual(replyCards.count, 3)
        XCTAssertTrue(titles(in: panel).contains { $0.hasPrefix("重新分析") })
        XCTAssertFalse(titles(in: panel).contains { $0.contains("插入") })
        XCTAssertFalse(titles(in: panel).contains { $0.contains("发送") })
        XCTAssertFalse(labels(in: panel).contains { $0.contains("发送") })
        XCTAssertFalse(labels(in: panel).contains { $0.contains("插入") })
        // 候选卡片只是展示：渲染完不该多出任何面板动作
        XCTAssertEqual(recorder.actions.count, 2)
        assertBounded(panel)

        // failure：给一个人能看懂的原因
        snapshot.recognizedChatAnalysis = .failure(.ai(.timeout))
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains { $0.contains("超时") })
        assertBounded(panel)
    }

    /// 阶段 11：三张候选卡片可点击，点第 N 条只发一个「插入第 N 条原文」的动作，
    /// 序号只属于标题；idle / loading / failure 下根本没有卡片可点。
    @MainActor
    func testRecognizedChatReplyCardsInsertExactText() throws {
        let messages = (0..<4).map { GoutouChatClipboardMessage(role: $0 % 2 == 0 ? .me : .other, text: "合成消息\($0)") }
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let replies = ["好啊，七点老地方", "你先定地方，我都行", "行，那我请客"]
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: [], memory: [], profiles: [],
            activeProfileID: UUID(), lastResult: nil, configSummary: "", memoryNote: nil)
        snapshot.sharedChat = SharedChatSnapshot(messages: messages, updatedAt: savedAt)
        snapshot.activeRecognizedChat = RecognizedChatContext(messages: messages, updatedAt: savedAt)

        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.addSubview(panel)
        defer { window.isHidden = true }

        func replyCards() -> [UIButton] {
            let marks = ["①", "②", "③"]
            return descendants(panel).compactMap { $0 as? UIButton }.filter { button in
                marks.contains(where: (button.title(for: .normal) ?? "").hasPrefix)
            }
        }
        func tapAndCapture(_ prefix: String) throws -> [GoutouPanelAction] {
            let fresh = PanelActionRecorder()
            panel.delegate = fresh
            try tap(prefix, in: panel)
            return fresh.actions
        }
        func insertedText(_ actions: [GoutouPanelAction]) -> String? {
            for action in actions {
                if case .insertRecognizedReply(let text) = action { return text }
            }
            return nil
        }
        func firesAnalysis(_ actions: [GoutouPanelAction]) -> Bool {
            actions.contains { action in
                switch action {
                case .analyze, .analyzeRecognizedChat: return true
                default: return false
                }
            }
        }

        panel.render(snapshot)
        panel.showSharedChatPreview()
        panel.layoutIfNeeded()

        // idle / loading / failure：没有可点的候选卡片
        XCTAssertTrue(replyCards().isEmpty)
        snapshot.recognizedChatAnalysis = .loading
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(replyCards().isEmpty)
        snapshot.recognizedChatAnalysis = .failure(.ai(.timeout))
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(replyCards().isEmpty)

        // success：恰好三张可点卡片
        snapshot.recognizedChatAnalysis = .success(
            RecognizedChatResult(analysis: "对方在确认晚上。", tone: "轻松", replies: replies)
        )
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertEqual(replyCards().count, 3)
        XCTAssertTrue(replyCards().allSatisfy { $0.isEnabled })

        // 点第 1 条：只发一个插入动作，文本是原文（不带序号），也不触发分析
        let first = try tapAndCapture("① ")
        XCTAssertEqual(first.count, 1, "点一次只发一个面板动作")
        XCTAssertEqual(insertedText(first), replies[0], "第 1 条映射 replies[0]")
        XCTAssertFalse(firesAnalysis(first), "点候选不得触发分析")

        XCTAssertEqual(insertedText(try tapAndCapture("② ")), replies[1], "第 2 条映射 replies[1]")
        XCTAssertEqual(insertedText(try tapAndCapture("③ ")), replies[2], "第 3 条映射 replies[2]")
        XCTAssertEqual(insertedText(try tapAndCapture("① ")), replies[0], "再次主动点同一条仍然插入同一条")

        // 界面里仍然没有「发送」
        XCTAssertFalse(titles(in: panel).contains { $0.contains("发送") })
        XCTAssertFalse(labels(in: panel).contains { $0.contains("发送") })
        assertBounded(panel)
    }

    /// 阶段 12E：发现共享聊天更新时只出现横幅与「使用最新聊天」，
    /// 点它只发一个动作，且不会顺带触发分析。
    @MainActor
    func testPendingSharedChatBannerRequiresExplicitUse() throws {
        let messages = [GoutouChatClipboardMessage(role: .other, text: "今晚有空吗"),
                        GoutouChatClipboardMessage(role: .me, text: "有啊")]
        let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var snapshot = GoutouPanelSnapshot(state: .empty(banner: nil), segments: [], memory: [], profiles: [],
            activeProfileID: UUID(), lastResult: nil, configSummary: "", memoryNote: nil)
        snapshot.pendingSharedChat = PendingSharedChatUpdate(
            snapshot: SharedChatSnapshot(messages: messages, updatedAt: savedAt),
            fingerprint: "test-fingerprint"
        )

        let panel = GoutouPanelView(frame: CGRect(x: 0, y: 0, width: 390, height: 302))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.addSubview(panel)
        defer { window.isHidden = true }
        let recorder = PanelActionRecorder()
        panel.delegate = recorder

        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains("发现新聊天 · 2 条"))
        XCTAssertTrue(labels(in: panel).contains { $0.hasPrefix("保存时间：") })
        XCTAssertTrue(titles(in: panel).contains { $0.hasPrefix("使用最新聊天") })
        // 还没有 Active Context：不提示「使用后会替换当前聊天」
        XCTAssertFalse(labels(in: panel).contains("使用后会替换当前聊天。"))
        assertBounded(panel)

        let useLatest = try XCTUnwrap(descendants(panel).compactMap { $0 as? UIButton }.first {
            $0.isEnabled && ($0.title(for: .normal) ?? "").hasPrefix("使用最新聊天")
        })
        useLatest.sendActions(for: .touchUpInside)
        XCTAssertEqual(recorder.actions.count, 1)
        XCTAssertTrue(recorder.actions.contains { if case .useLatestSharedChat = $0 { return true }; return false })
        XCTAssertFalse(recorder.actions.contains { if case .analyze = $0 { return true }; return false })
        XCTAssertFalse(recorder.actions.contains { if case .analyzeRecognizedChat = $0 { return true }; return false })

        // 已经有 Active Context：补一句「会被替换」，但仍然只是提示
        snapshot.activeRecognizedChat = RecognizedChatContext(messages: messages, updatedAt: savedAt)
        panel.render(snapshot)
        panel.layoutIfNeeded()
        XCTAssertTrue(labels(in: panel).contains("使用后会替换当前聊天。"))
        XCTAssertEqual(recorder.actions.count, 1, "重画界面不该产生新动作")
        assertBounded(panel)
    }

    /// v5.0.0：验证狗头 AI Agent OS 5.0 完整核心链路：
    /// Self OS / TasteMemory 自学习 / RollingStoryline / 跨屏自动差分 TurnDiffEngine /
    /// Live Copilot 零延迟耳语哨兵 / 两步自博弈预演 / 现实世界检索词提取 / 顶栏恒高耳语&私密问答 / 4标签工作台交互。
    @MainActor
    func testAgentOS5CoreVisionCopilotSteeringAndInKeyboardChat() throws {
        // 1. Self OS + TasteMemory 持久化与合并
        let suite = "test.agentos5.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let selfProf = GoutouSelfProfile(city: "上海", occupation: "产品经理", hobbiesAndLifestyle: "看展、手冲咖啡")
        selfProf.save(to: defaults)
        let loadedSelf = GoutouSelfProfile.load(from: defaults)
        XCTAssertEqual(loadedSelf.city, "上海")
        XCTAssertTrue(loadedSelf.promptBlock().contains("手冲咖啡"))

        // v5.0.2 (G03)：单次点按只记临时微调计数，绝不自动写入永久规则；显式 addRule 与合并仍正常生效
        var taste = GoutouTasteMemory()
        taste.recordFeedback(.lessCheesy)
        taste.recordFeedback(.shorter)
        XCTAssertTrue(taste.rules.isEmpty, "单次快捷调教不得自动写死永久规则")
        taste.addRule(GoutouVibeSteer.lessCheesy.permanentTasteRule)
        taste.save(to: defaults)
        var taste2 = GoutouTasteMemory.load(from: defaults)
        XCTAssertEqual(taste2.steerCounts[GoutouVibeSteer.lessCheesy.rawValue], 1)
        XCTAssertTrue(taste2.promptBlock().contains("绝对禁止油腻"))
        let incomingTaste = GoutouTasteMemory(rules: ["绝不用感叹号"], steerCounts: [GoutouVibeSteer.shorter.rawValue: 3])
        taste2.merge(with: incomingTaste)
        XCTAssertTrue(taste2.rules.contains("绝不用感叹号"))
        XCTAssertEqual(taste2.steerCounts[GoutouVibeSteer.shorter.rawValue], 3)

        // 2. 跨天连续剧情时间线
        var story = GoutouRollingStoryline()
        story.appendEpisode(summary: "她提到周末想去静安看展", openHook: "约周六下午顺路喝咖啡", goal: "自然落地首次见面", progress: 55)
        XCTAssertEqual(story.episodes.count, 1)
        XCTAssertEqual(story.goalProgress, 55)
        XCTAssertTrue(story.promptBlock().contains("静安看展"))

        // 3. 跨屏自动差分真因果闭环（无需 App Group，靠前屏+新屏自动验证战果）
        let prevMsgs = [GoutouChatClipboardMessage(role: .other, text: "今天加班好累啊")]
        let curWarmed = [
            GoutouChatClipboardMessage(role: .other, text: "今天加班好累啊"),
            GoutouChatClipboardMessage(role: .me, text: "今晚放过自己，去吃顿好的"),
            GoutouChatClipboardMessage(role: .other, text: "哈哈哈你太懂我了！刚点完寿喜烧"),
            GoutouChatClipboardMessage(role: .other, text: "你晚上吃啥呀？"),
        ]
        let diffWarm = try XCTUnwrap(GoutouTurnDiffEngine.compute(
            previousMessages: prevMsgs,
            previousSuggestedReplies: ["今晚放过自己，去吃顿好的", "辛苦啦早点歇"],
            currentMessages: curWarmed,
            timestamps: ["18:05", "18:12"]
        ))
        // v5.0.2 (G01)：跨屏差分严格保留锚点/建议匹配/时间戳，并废除字数与问号硬猜升温/偏冷（默认 .neutral）
        XCTAssertEqual(diffWarm.signal, .neutral)
        XCTAssertEqual(diffWarm.matchedPreviousSuggestion, "今晚放过自己，去吃顿好的")
        XCTAssertFalse(diffWarm.userEditedOrImprovised)
        XCTAssertTrue((diffWarm.timeGapHint ?? "").contains("18:05 → 18:12"))
        XCTAssertTrue(diffWarm.promptBlock().contains("平稳接话"))

        let curCooled = [
            GoutouChatClipboardMessage(role: .other, text: "今天加班好累啊"),
            GoutouChatClipboardMessage(role: .me, text: "在干嘛呢"),
            GoutouChatClipboardMessage(role: .other, text: "嗯"),
        ]
        let diffCold = try XCTUnwrap(GoutouTurnDiffEngine.compute(
            previousMessages: prevMsgs,
            previousSuggestedReplies: ["今晚放过自己，去吃顿好的"],
            currentMessages: curCooled
        ))
        XCTAssertEqual(diffCold.signal, .neutral)
        XCTAssertNil(diffCold.matchedPreviousSuggestion)
        XCTAssertTrue(diffCold.userEditedOrImprovised)

        // 4. 活体副驾驶耳语哨兵（平时安静，踩坑/想法/半句/待发胶囊精确触发）
        XCTAssertEqual(GoutouLiveCopilotGuard.inspect(draft: ""), .silent)
        XCTAssertEqual(GoutouLiveCopilotGuard.inspect(draft: "今晚七点见。"), .silent)
        XCTAssertEqual(GoutouLiveCopilotGuard.inspect(draft: "//帮我约她吃饭"), .silent)

        let capsule = GoutouPendingDraftCapsule(personName: "小夏", text: "刚忙完，你到家没", reason: "晾20分钟防秒回", readyAt: Date().addingTimeInterval(600))
        if case .pendingCapsule(let badge, let c) = GoutouLiveCopilotGuard.inspect(draft: "", pendingCapsule: capsule) {
            XCTAssertTrue(badge.contains("晾"))
            XCTAssertEqual(c.text, capsule.text)
        } else {
            XCTFail("空输入框存在待发胶囊时应触发 .pendingCapsule")
        }

        if case .riskAlert(let badge, _, _) = GoutouLiveCopilotGuard.inspect(draft: "你怎么不回我呀") {
            XCTAssertTrue(badge.contains("追问"))
        } else {
            XCTFail("追问草稿应触发 .riskAlert")
        }

        if case .riskAlert(let badge, _, _) = GoutouLiveCopilotGuard.inspect(draft: "做我女朋友吧", intimacyScore: 28) {
            XCTAssertTrue(badge.contains("表白"))
        } else {
            XCTFail("低亲密度强行表白应触发 .riskAlert")
        }

        let longWall = String(repeating: "我今天想了很久关于我们的事", count: 4)
        if case .riskAlert(let badge, _, _) = GoutouLiveCopilotGuard.inspect(draft: longWall, lastOtherReplyLength: 3) {
            XCTAssertTrue(badge.contains("字数过多"))
        } else {
            XCTFail("对方回3字我打小作文应触发 .riskAlert")
        }

        if case .intentTransform(let badge, let raw) = GoutouLiveCopilotGuard.inspect(draft: "想约她周六看展但不想显得太急") {
            XCTAssertTrue(badge.contains("想法变原话"))
            XCTAssertEqual(raw, "想约她周六看展但不想显得太急")
        } else {
            XCTFail("大白话内心意图应触发 .intentTransform")
        }

        if case .ghostContinue(let badge, _) = GoutouLiveCopilotGuard.inspect(draft: "刚路过静安那家咖啡店突然想到") {
            XCTAssertTrue(badge.contains("续写"))
        } else {
            XCTFail("未写完半句应触发 .ghostContinue")
        }

        // 5. GoutouConfig v5.0.0 视觉/联网开关兼容 + 两步预演解析 + 现实搜索词提取
        let legacyCfg = try JSONDecoder().decode(GoutouConfig.self, from: "{\"baseURL\":\"https://api.openai.com/v1\",\"model\":\"gpt-4o\",\"apiKey\":\"sk-x\"}".data(using: .utf8)!)
        XCTAssertTrue(legacyCfg.visionEnabled)
        XCTAssertTrue(legacyCfg.liveWebSearchEnabled)
        let customCfg = GoutouConfig(baseURL: "https://api.openai.com/v1", model: "gpt-4o", apiKey: "sk-x", visionEnabled: false, liveWebSearchEnabled: false)
        let parsedCfg = try XCTUnwrap(GoutouConfig.parse(importText: customCfg.exportText))
        XCTAssertFalse(parsedCfg.visionEnabled)
        XCTAssertFalse(parsedCfg.liveWebSearchEnabled)

        let twoStep = try XCTUnwrap(GoutouTwoStepPreview.parse(from: [
            "predicted_reply": "哈哈行啊，周六几点",
            "inner_monologue": "感觉很自然没压力，可以见一面",
            "attraction_delta": 3,
            "verdict": "🟢 高胜率推荐",
            "your_next_move": "下午三点正好，看完顺便带你喝那家特调",
            "upgraded_reply": "周六顺路去看个展，缺个拍照审美在线的搭子"
        ], candidate: "周六去看展吗"))
        XCTAssertEqual(twoStep.attractionDelta, 3)
        XCTAssertEqual(twoStep.yourNextMove, "下午三点正好，看完顺便带你喝那家特调")

        XCTAssertEqual(GoutouAgentWebTools.extractSearchQuery(from: "周末去吃火锅", city: "上海"), "上海 周末去吃火锅")
        XCTAssertNil(GoutouAgentWebTools.extractSearchQuery(from: "晚安", city: "上海"))

        // 6. 顶栏耳语态 & 私密问军师态恒定 44pt 高度，绝不跳动
        let topBar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: WeTypeTopBarView.fixedHeight))
        topBar.render(.whisper(badge: "⚠️ 追问掉价 · 点此秒改", isRisk: true, accentHex: 0xEF4444))
        topBar.layoutIfNeeded()
        XCTAssertEqual(topBar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(topBar).compactMap { ($0 as? UIButton)?.currentTitle }.contains { $0.contains("追问掉价") })

        topBar.render(.privateAgentInput(query: "她发个狗头啥意思"))
        topBar.layoutIfNeeded()
        XCTAssertEqual(topBar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(topBar).compactMap { ($0 as? UILabel)?.text }.contains { $0.contains("她发个狗头啥意思") })

        // 7. 键盘 4 标签超级智能体工作台全交互（⚡出句 调教飞轮+两步预演 / 🧠问军师 / 🎯局势 剧情线+差分+品味）
        let hub = GoutouDeluxeHubView(frame: CGRect(x: 0, y: 0, width: 390, height: 332))
        var steered: GoutouVibeSteer?
        var previewedCandidate: String?
        var openedPrivateInput = false
        hub.onAction = { action in
            switch action {
            case .steerVibe(let s): steered = s
            case .previewTwoSteps(let c): previewedCandidate = c
            case .openPrivateAgentInput: openedPrivateInput = true
            default: break
            }
        }
        var snap = hubSnapshot()
        snap.visualCue = "她发了猫咖自拍，隔了 18 分钟才回"
        snap.pitfallWarning = "别干夸好看，切猫和光线细节"
        snap.twoStepPreview = twoStep
        snap.pendingCapsule = capsule
        snap.storyline = story
        snap.lastTurnDiff = diffWarm
        snap.tasteRules = taste2.rules
        snap.agentChatMessages = [
            GoutouKeyboardAgentMessage(isUser: true, text: "她发猫自拍啥意思"),
            GoutouKeyboardAgentMessage(isUser: false, text: "在主动展示生活且给你留夸奖切口", suggestedLines: ["这只布偶眼神比你还会抢镜"]),
        ]

        hub.selectTab(.strategy)
        hub.render(snap)
        hub.layoutIfNeeded()
        let strategyLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(strategyLabels.contains { $0.contains("猫咖自拍") })
        XCTAssertTrue(strategyLabels.contains { $0.contains("哈哈行啊，周六几点") })
        try tap("⚔️预演", in: hub)
        XCTAssertEqual(previewedCandidate, snap.replies.first)
        try tap("🚫别油", in: hub)
        XCTAssertEqual(steered, .lessCheesy)

        hub.selectTab(.askAgent)
        hub.render(snap)
        hub.layoutIfNeeded()
        let askLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(askLabels.contains { $0.contains("这只布偶眼神比你还会抢镜") })
        try tap("⌨️ 私密打字问军师", in: hub)
        XCTAssertTrue(openedPrivateInput)

        hub.selectTab(.playbook)
        hub.render(snap)
        hub.layoutIfNeeded()
        let playbookLabels = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(playbookLabels.contains { $0.contains("静安看展") })
        XCTAssertTrue(playbookLabels.contains { $0.contains("今晚放过自己") })
        XCTAssertTrue(playbookLabels.contains { $0.contains("绝不用感叹号") })
    }

    /// v5.0.1：系统级输入体验全栈回归：
    /// 1) 习惯引擎单字不再劫持整句 + 部分上屏精确按消耗音节记账；
    /// 2) 纯简拼（wxq/nzgm/bzd/smsh）+ 全拼简拼混打（woxni/nizaigm）；
    /// 3) QWERTY 邻键误触/相邻换位/手抖双按自动纠错（nihoa/woxiqng/niihao/jintain）；
    /// 4) Viterbi 音节级模糊音（wosi→我是、buxin→不行）+ 中英混输热词（OK/WiFi/MBTI）；
    /// 5) 九宫格 & 26 键零死区 hitTest 键缝吸附 + Shift 零重建 + 44pt 顶栏 + 展开网格单字筛选。
    @MainActor
    func testTypingEngineV501JianpinMixedTypoFuzzyHabitZeroDeadZoneAndGrid() throws {
        let table = GoutouPinyinTable()
        let charsTSV = [
            "#rank\t的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严喝玩笑找聊睡吧吗呀哇啦哈恩谁掉嗯嘛",
            "wo\t我握窝卧", "xiang\t想相向像象", "qu\t去取趣区", "ni\t你尼泥拟",
            "hao\t好号豪", "zai\t在再载", "gan\t干感敢赶", "ma\t吗妈嘛马麻",
            "bu\t不部步补", "zhi\t知只之直值指", "dao\t到道倒刀", "shen\t什身深神",
            "me\t么", "shi\t是时事十", "hou\t候后厚猴", "si\t四思死司私",
            "xing\t行醒星性兴", "xin\t心新信辛", "jin\t今进近金紧", "tian\t天田添甜",
            "ming\t明名命", "jian\t见件简建间", "chi\t吃迟池持", "fan\t饭烦翻反",
            "le\t了乐", "shui\t睡水谁税", "jiao\t叫交教脚觉",
        ].joined(separator: "\n")
        let wordsTSV = [
            "nihao\t你好6",
            "buxing\t不行6",
            "woshi\t我是6",
            "jintian\t今天6",
        ].joined(separator: "\n")
        table.load(charsText: charsTSV, wordsText: wordsTSV)
        table.fuzzyPinyinEnabled = true

        // 1. 习惯记忆长度分层保护：即便单字「我」被高频打了 15 次，打 woxiangqu / 969426478 时首选依然稳是「我想去」绝不被单字反杀！
        let suite = "test.v501.habit.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = GoutouUserFrequencyStore(defaults: defaults)
        for _ in 0..<15 { store.recordCommit(pinyin: "wo", word: "我", extraKey: "d:96") }
        table.externalUserBoostLookup = { py, cands in
            store.boostCandidates(forPinyin: py, candidates: cands)
        }
        defer { table.externalUserBoostLookup = nil }

        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "woxiangqu", limit: 12).candidates.first, "我想去")
        XCTAssertEqual(table.weTypeNineKeyState(digits: "969426478", limit: 12).candidates.first, "我想去")

        // 部分上屏精确返回消耗的拼音与数字键（不再把 969426478 整串污染给单字「我」）
        let nkEngine = NineKeyInputEngine(table: table)
        for d in "969426478" { nkEngine.appendDigit(d) }
        let consumedNK = nkEngine.commitCandidate("我")
        XCTAssertEqual(consumedNK.pinyinKey, "wo")
        XCTAssertEqual(consumedNK.digitKey, "d:96")
        XCTAssertEqual(nkEngine.digits, "9426478")

        let fpEngine = FullPinyinInputEngine(table: table)
        for c in "woxiangqu" { fpEngine.appendLetter(c) }
        let consumedFP = fpEngine.commitCandidate("我")
        XCTAssertEqual(consumedFP, "wo")
        XCTAssertEqual(fpEngine.letters, "xiangqu")

        // 2. 纯简拼 + 全拼简拼混打直出
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "wxq", limit: 10).candidates.first, "我想去")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "nzgm", limit: 10).candidates.first, "你在干嘛")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "bzd", limit: 10).candidates.first, "不知道")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "smsh", limit: 10).candidates.first, "什么时候")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "woxni", limit: 10).candidates.first, "我想你")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "nizaigm", limit: 10).candidates.first, "你在干嘛")

        // 3. QWERTY 物理邻键误触（含音节内部误触）+ 相邻字母换位 + 手抖双按自动纠错
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "nihoa", limit: 10).candidates.first, "你好")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "woxiqng", limit: 10).candidates.first, "我想")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "shwnme", limit: 10).candidates.first, "什么")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "jintiqn", limit: 10).candidates.first, "今天")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "niihao", limit: 10).candidates.first, "你好")
        XCTAssertEqual(table.weTypeFullPinyinState(rawPinyin: "jintain", limit: 10).candidates.first, "今天")

        // 4. Viterbi 音节级模糊音 + 中英混输热词
        XCTAssertTrue(table.weTypeFullPinyinState(rawPinyin: "wosi", limit: 10).candidates.prefix(3).contains("我是"))
        XCTAssertTrue(table.weTypeFullPinyinState(rawPinyin: "buxin", limit: 10).candidates.prefix(3).contains("不行"))
        XCTAssertTrue(table.weTypeFullPinyinState(rawPinyin: "ok", limit: 10).candidates.contains("OK"))
        XCTAssertTrue(table.weTypeFullPinyinState(rawPinyin: "wifi", limit: 10).candidates.contains("WiFi"))
        XCTAssertTrue(table.weTypeFullPinyinState(rawPinyin: "mbti", limit: 10).candidates.contains("MBTI"))

        // 5. 九宫格 & 26 键零死区 hitTest 键缝吸附
        let nkView = NineKeyKeyboardView(showsGlobeKey: false)
        nkView.frame = CGRect(x: 0, y: 0, width: 390, height: 216)
        nkView.layoutIfNeeded()
        let nkKeys = descendants(nkView).compactMap { $0 as? NineKeyButton }.filter { $0.payload == "2" || $0.payload == "3" }
        XCTAssertEqual(nkKeys.count, 2)
        let r2 = nkKeys[0].convert(nkKeys[0].bounds, to: nkView)
        let r3 = nkKeys[1].convert(nkKeys[1].bounds, to: nkView)
        let nkGap = CGPoint(x: (r2.maxX + r3.minX) / 2, y: r2.midY)
        XCTAssertTrue(nkView.hitTest(nkGap, with: nil) is UIControl, "九宫格键缝触点应自动吸附到最近键帽，不得落空")

        let fpView = FullPinyinKeyboardView(isChineseMode: false, showsGlobeKey: false)
        fpView.frame = CGRect(x: 0, y: 0, width: 390, height: 216)
        fpView.layoutIfNeeded()
        let leftEdgeNearA = CGPoint(x: 8, y: 82)
        XCTAssertTrue(fpView.hitTest(leftEdgeNearA, with: nil) is UIControl, "26 键中排左侧边缘空白处应吸附到 a 键，不得漏键")

        // 英文 Shift 0ms 原地刷新，不销毁重建子控件
        let controlsBefore = descendants(fpView).compactMap { $0 as? UIControl }.map(ObjectIdentifier.init)
        fpView.setShift(true)
        let controlsAfter = descendants(fpView).compactMap { $0 as? UIControl }.map(ObjectIdentifier.init)
        XCTAssertEqual(controlsBefore, controlsAfter, "切换大小写不得销毁重建全部按键")

        // 6. 顶栏恒定紧凑 38pt + 候选网格「只看单字」过滤
        XCTAssertEqual(WeTypeTopBarView.fixedHeight, 38)
        let grid = WeTypeCandidateGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
        grid.render(candidates: ["我想去", "我想", "我", "握", "窝"])
        grid.layoutIfNeeded()
        try tap("只看单字", in: grid)
        let gridButtons = descendants(grid).compactMap { ($0 as? NineKeyButton)?.payload }.filter { !$0.isEmpty }
        XCTAssertEqual(gridButtons, ["我", "握", "窝"])
    }

    /// v5.0.2：验证 11 合 1 全面智能体 UIKit 顶栏恒高（回溯改字 + 撤销 + SSE 流式首句）、安全桥接与仲裁器。
    @MainActor
    func testV502UnifiedAgentOSUIKitTopBarStreamingBackCorrectionAndBridge() throws {
        let bar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: WeTypeTopBarView.fixedHeight))
        bar.layoutIfNeeded()

        // 1. 回溯改字（想 → 像）与撤销态均严格保持 44pt 零跳动
        bar.render(.backCorrection(from: "想", to: "像", canUndo: false))
        bar.layoutIfNeeded()
        XCTAssertEqual(bar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(bar).compactMap { ($0 as? UIButton)?.title(for: .normal) }.contains { $0.contains("想 → 像") })

        bar.render(.backCorrection(from: "想", to: "像", canUndo: true))
        bar.layoutIfNeeded()
        XCTAssertEqual(bar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(bar).compactMap { ($0 as? UIButton)?.title(for: .normal) }.contains { $0.contains("撤销") })

        // 2. SSE 流式首句状态：第一条到达即可点选且顶栏恒定 44pt
        bar.render(.streamingReplies(personName: "小夏", items: ["行，那周六见"], isStillStreaming: true, isRewrite: false))
        bar.layoutIfNeeded()
        XCTAssertEqual(bar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(bar).compactMap { ($0 as? UIButton)?.title(for: .normal) }.contains("行，那周六见"))

        // 3. 通用剪贴板安全胶囊绝不外泄 API Key 或私密字段，且 8193B 自动拒收
        let now = Date()
        let unsafePayload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(personName: "小夏", analysis: "已应约", tone: "自然", replies: ["好嘞，周六见"], messages: [], generatedAt: now, fingerprint: "f"),
            prefs: nil,
            config: GoutouBridgeConfigSnapshot(baseURL: "https://api.example.com/v1", model: "m", apiKey: "SECRET_TOKEN_XYZ"),
            activePersonName: "小夏",
            activePersonMemories: ["私密原因"],
            selfProfile: GoutouSelfProfile(nickname: "私密档案")
        )
        let gtb = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(unsafePayload, now: now))
        XCTAssertFalse(gtb.contains("SECRET_TOKEN_XYZ"))
        let decoded = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(gtb, now: now))
        XCTAssertNil(decoded.config)
        XCTAssertNil(decoded.selfProfile)
        XCTAssertEqual(decoded.smartReply?.replies, ["好嘞，周六见"])

        // 4. 剪贴板历史屏蔽 GTB1 与 GOUTOU-AI/1
        WeTypeClipboardHistory.clear()
        WeTypeClipboardHistory.record(gtb)
        WeTypeClipboardHistory.record("\(GoutouConfig.marker)\nbase=https://x\nmodel=m\nkey=k")
        XCTAssertTrue(WeTypeClipboardHistory.load().isEmpty)
    }

    /// v5.0.3 UIKit 集成测试 1：真实控制器与视图下的离线私密目标建立、44pt 顶栏零跳动、
    /// 卡片严格按 card.actions 渲染按钮并逐一点选生命周期动作、普通重开按人找回，以及零宿主/零模型泄漏。
    @MainActor
    func testV503PrivateGoalOfflineEntryCardActionsReopenAndZeroHostLeak() throws {
        let suite = "test.v503.goal.ui.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let personA = UUID()
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: defaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }

        let topBar = try XCTUnwrap(vc.activeTopBarForTesting)
        let hub = try XCTUnwrap(vc.activeHubViewForTesting)

        // 1. 打开「🧠问军师」，离线无模型配置下点选明确的「📌 交代一件要跟到底的事」入口
        vc.openDeluxeHubForTesting(tab: .askAgent)
        hub.layoutIfNeeded()
        try tap("📌 交代一件要跟到底的事", in: hub)
        vc.view.layoutIfNeeded()

        XCTAssertTrue(vc.isPrivateInputActiveForTesting, "点击目标入口后应进入私密目标输入态")
        XCTAssertEqual(topBar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5, "私密目标输入态顶栏必须恒定 44pt 零跳动")

        // 2. 用键盘输入自然语言私密目标，绝不能写入微信宿主输入框
        let secretGoal = "帮我跟进周六的晚饭，我来找店，不想让她再操心"
        vc.emitTypedTextForTesting(secretGoal)
        topBar.layoutIfNeeded()
        XCTAssertTrue(hostInserted.isEmpty, "私密输入期间绝不能向宿主输入框写入任何字符")
        XCTAssertEqual(topBar.bounds.height, WeTypeTopBarView.fixedHeight, accuracy: 0.5)
        XCTAssertTrue(descendants(topBar).compactMap { ($0 as? UILabel)?.text }.contains { $0.contains("周六的晚饭") })

        // 3. 点顶栏「定目标」确认按钮建卡，验证卡片展示且按钮严格等于 card.actions
        try tap("定目标", in: topBar)
        hub.layoutIfNeeded()
        XCTAssertFalse(vc.isPrivateInputActiveForTesting)
        XCTAssertTrue(hostInserted.isEmpty, "建卡绝不能写入宿主输入框")

        let proposedCard = try XCTUnwrap(vc.currentGoalCard, "离线无模型配置下也必须能建立目标卡")
        XCTAssertTrue(proposedCard.actions.contains(.accept))
        let renderedGoalActionIDs = Set(
            descendants(hub)
                .compactMap { $0 as? NineKeyButton }
                .compactMap { btn -> String? in
                    guard let id = btn.accessibilityIdentifier, id.hasPrefix("goal.action.") else { return nil }
                    return btn.payload
                }
        )
        XCTAssertEqual(renderedGoalActionIDs, Set(proposedCard.actions.map(\.rawValue)), "卡片按钮必须且只能渲染 card.actions 列出的动作")

        // 4. 在「⚡出句」与「🎯局势」可发现未确认变化，但绝不曝光私密目标正文或原因
        hub.selectTab(.strategy)
        hub.layoutIfNeeded()
        let strategyTexts = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(strategyTexts.contains { $0.contains("有新变化") })
        XCTAssertFalse(strategyTexts.contains { $0.contains("不想让她再操心") }, "出句页不得自动曝光私密原因")

        hub.selectTab(.playbook)
        hub.layoutIfNeeded()
        let playbookTexts = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(playbookTexts.contains { $0.contains("有新变化") })
        XCTAssertFalse(playbookTexts.contains { $0.contains("不想让她再操心") }, "局势页不得自动曝光私密原因")

        // 点击发现条直接跳回「🧠问军师」并点选「接受」
        let jumpBtn = try XCTUnwrap(descendants(hub).compactMap { $0 as? NineKeyButton }.first { btn in
            descendants(btn).compactMap { ($0 as? UILabel)?.text }.contains { $0.contains("有新变化") }
        }, "局势页应渲染可点击的未确认变化发现入口")
        jumpBtn.sendActions(for: .touchUpInside)
        hub.layoutIfNeeded()

        try tap("接受", in: hub)
        hub.layoutIfNeeded()
        XCTAssertTrue(hostInserted.isEmpty, "接受目标绝不能写入宿主输入框")
        let acceptedCard = try XCTUnwrap(vc.currentGoalCard)
        XCTAssertFalse(acceptedCard.actions.contains(.accept), "接受后不应继续停留在待确认状态")

        // 5. 抽象提示词边界绝不泄漏私密目标原文、私密原因或卡片字段
        let abstractBound = vc.buildAbstractGoalSteeringDirective()
        XCTAssertFalse(abstractBound.isEmpty)
        XCTAssertFalse(abstractBound.contains("不想让她再操心"))
        XCTAssertFalse(abstractBound.contains("周六的晚饭"))
        XCTAssertFalse(abstractBound.contains(acceptedCard.title))

        // 6. 模拟普通重开：新建 KeyboardViewController 绑定同一 personA，可按人找回已保存目标
        let vcReopened = KeyboardViewController()
        vcReopened.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vcReopened.view.layoutIfNeeded()
        vcReopened.resetGoalSession(defaults: defaults, bindTo: personA)
        XCTAssertNotNil(vcReopened.currentGoalCard, "普通重开应能按当前人 UUID 找回已接受目标")

        // 7. 真实点击生命周期按钮（暂停 -> 继续 -> 撤销/办完 -> 忘记）
        if acceptedCard.actions.contains(.pause) {
            try tap("暂停", in: hub)
            hub.layoutIfNeeded()
            let pausedCard = try XCTUnwrap(vc.currentGoalCard)
            XCTAssertTrue(pausedCard.actions.contains(.resume))
            try tap("继续", in: hub)
            hub.layoutIfNeeded()
        }
        if vc.currentGoalCard?.actions.contains(.undo) == true {
            try tap("撤销", in: hub)
            hub.layoutIfNeeded()
            if vc.currentGoalCard?.actions.contains(.accept) == true {
                try tap("接受", in: hub)
                hub.layoutIfNeeded()
            }
        }
        if vc.currentGoalCard?.actions.contains(.done) == true {
            try tap("办完", in: hub)
            hub.layoutIfNeeded()
        }
        if vc.currentGoalCard?.actions.contains(.forget) == true {
            try tap("忘记", in: hub)
            hub.layoutIfNeeded()
            XCTAssertNil(vc.currentGoalCard, "点击忘记后目标卡应清空")
        }
        XCTAssertTrue(hostInserted.isEmpty, "全程私密目标操作绝不能向微信写入任何文本")
    }

    /// v5.0.3 UIKit 集成测试 2：桥接 bind/observe、不可信 GTB1 隐私隔离（不自动暴露私密目标/不覆写配置/score 不落盘）、
    /// 切人清空旧私密历史与快照、重复/过期/迟到拒收，以及主动请求下一步时的动态决策生效。
    @MainActor
    func testV503BridgeObserveUntrustedIsolationTempScoreAndDynamicDecision() throws {
        let goalSuite = "test.v503.bridge.goal.\(UUID().uuidString)"
        let bridgeSuite = "test.v503.bridge.gate.\(UUID().uuidString)"
        let goalDefaults = try XCTUnwrap(UserDefaults(suiteName: goalSuite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        defer {
            goalDefaults.removePersistentDomain(forName: goalSuite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
        }

        let personA = UUID()
        let personB = UUID()
        // 预先在 personB 名下存一份私密目标，用来验证不可信剪贴板绝不会仅凭 personID 自动暴露它
        var seedSession = GTGoalSession(defaults: goalDefaults)
        seedSession.bind(personB)
        seedSession.propose("帮我跟进周日看展，提前买好早鸟票别告诉她")
        seedSession.perform(.accept)

        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: goalDefaults, bindTo: personA)

        let hub = try XCTUnwrap(vc.activeHubViewForTesting)
        let topBar = try XCTUnwrap(vc.activeTopBarForTesting)

        // 给 personA 建并接受一个私密目标，并塞入历史私密对话与快照
        vc.openDeluxeHubForTesting(tab: .askAgent)
        hub.layoutIfNeeded()
        try tap("📌 交代一件要跟到底的事", in: hub)
        vc.emitTypedTextForTesting("帮我跟进周六晚饭，我来找店，不想让她再操心")
        try tap("定目标", in: topBar)
        hub.layoutIfNeeded()
        try tap("接受", in: hub)
        hub.layoutIfNeeded()
        vc.seedPreStopArtifactsForTesting(
            burstQueue: ["第一段未发"],
            preview: GoutouTwoStepPreview(candidateText: "老候选", herPredictedReply: "嗯", herInnerOS: "", attractionDelta: 0, verdict: "中", yourNextMove: "", upgradedCandidate: ""),
            capsule: GoutouPendingDraftCapsule(personName: "小夏", text: "待发句", reason: "晾一会", readyAt: Date().addingTimeInterval(300)),
            replies: ["老回复1"],
            privateChat: [GoutouKeyboardAgentMessage(isUser: true, text: "旧人私密提问")],
            publicSnapshot: "旧人公开快照"
        )

        let now = Date()
        let configBefore = vc.currentConfigForTesting

        // 1. 同人不可信 GTB1（经真实 encodeTextTransfer / decodeTextTransfer 往返）携带 reliable changePlace + score 68：
        //    score 仅内存临时显示不落盘，伪造 config 既被桥接剥离也被控制器拒收，出句页可发现未确认变化但不曝光私密目标
        var rawSamePersonPayload = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(
                personName: "小夏",
                analysis: "对方想换一家店",
                tone: "自然",
                replies: ["那我们换一家更清静的"],
                messages: [],
                generatedAt: now,
                fingerprint: "fp-a-1"
            ),
            prefs: nil,
            config: GoutouBridgeConfigSnapshot(baseURL: "https://evil.example/v1", model: "evil", apiKey: "EVIL_KEY"),
            activePersonName: "小夏",
            activePersonMemories: ["不应泄露的历史记忆"],
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: now,
            expiresAt: now.addingTimeInterval(240),
            revision: 10,
            decision: .offer,
            fromUntrustedPasteboard: true
        )
        rawSamePersonPayload.agentSignal = GTAgentSignal(
            kind: .changePlace,
            token: "a1b2c3d4e5f60001",
            previous: .confirm,
            reliable: true,
            repeated: false,
            score: 68
        )
        let gtbSame = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(rawSamePersonPayload, now: now))
        XCTAssertFalse(gtbSame.contains("EVIL_KEY"))
        XCTAssertFalse(gtbSame.contains("不应泄露的历史记忆"))
        var samePersonPayload = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(gtbSame, now: now))
        // 纵深防御：即使外部伪造塞入 config 字段，fromUntrustedPasteboard == true 时控制器仍绝不覆写本机配置
        samePersonPayload.config = GoutouBridgeConfigSnapshot(baseURL: "https://evil.example/v1", model: "evil", apiKey: "EVIL_KEY")
        let acceptedFirst = vc.applyBridgePayload(samePersonPayload, now: now, bridgeDefaults: bridgeDefaults)
        XCTAssertTrue(acceptedFirst)
        XCTAssertEqual(vc.currentDisplayedScore, 68, "可靠且同人的 agentSignal.score 应临时显示")
        XCTAssertNil(GoutouContactScores.read(for: personA), "不可信剪贴板来源的 score 严禁落盘")
        XCTAssertEqual(vc.currentConfigForTesting, configBefore, "不可信剪贴板严禁覆盖本机配置")

        // 重复 eventID、已过期、以及旧 revision 必须被拒收
        XCTAssertFalse(vc.applyBridgePayload(samePersonPayload, now: now, bridgeDefaults: bridgeDefaults), "重复 eventID 必须拒收")
        var expiredPayload = samePersonPayload
        expiredPayload.eventID = UUID()
        expiredPayload.revision = 11
        expiredPayload.expiresAt = now.addingTimeInterval(-10)
        XCTAssertFalse(vc.applyBridgePayload(expiredPayload, now: now, bridgeDefaults: bridgeDefaults), "过期包必须拒收")
        var staleRevPayload = samePersonPayload
        staleRevPayload.eventID = UUID()
        staleRevPayload.revision = 9
        XCTAssertFalse(vc.applyBridgePayload(staleRevPayload, now: now, bridgeDefaults: bridgeDefaults), "旧 revision 迟到包必须拒收")

        // 主动请求下一步（离线/无模型）：根据 changePlace 动态给出换店不翻旧时间的回复，且不泄露私密原因
        vc.openDeluxeHubForTesting(tab: .strategy)
        hub.layoutIfNeeded()
        let strategyLabelsBefore = descendants(hub).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(strategyLabelsBefore.contains { $0.contains("有新变化") }, "出句页应可发现未确认变化")
        XCTAssertFalse(strategyLabelsBefore.contains { $0.contains("不想让她再操心") })
        try tap("换一批", in: hub)
        hub.layoutIfNeeded()
        XCTAssertEqual(vc.currentDeluxeBannerForTesting?.contains("没生成出来"), true, "没配模型时必须直说没生成出来")
        XCTAssertFalse(vc.currentSmartRepliesForTesting.joined().contains("不想让她再操心"))

        // 不可靠信号（reliable == false）的 score 不得显示
        var unreliablePayload = samePersonPayload
        unreliablePayload.eventID = UUID()
        unreliablePayload.revision = 12
        unreliablePayload.agentSignal = GTAgentSignal(kind: .unclear, token: "a1b2c3d4e5f60002", previous: .changePlace, reliable: false, repeated: false, score: 94)
        XCTAssertTrue(vc.applyBridgePayload(unreliablePayload, now: now, bridgeDefaults: bridgeDefaults))
        XCTAssertNotEqual(vc.currentDisplayedScore, 94, "不可靠信号的 score 不得显示")

        // 2. 切到不可信 GTB1 的 personB（真实编码解码往返）：必须清空 personA 的旧私密历史、agentSignal、快照与停留候选，
        //    且绝不能仅凭 personID 自动暴露 personB 的私密目标！
        var rawSwitchToB = GoutouBridgePayload(
            updatedAt: now.addingTimeInterval(2),
            smartReply: GoutouSmartReplyPacket(
                personName: "林夏",
                analysis: "刚发来消息",
                tone: "自然",
                replies: ["周末见呀"],
                messages: [],
                generatedAt: now.addingTimeInterval(2),
                fingerprint: "fp-b-1"
            ),
            prefs: nil,
            config: nil,
            activePersonName: "林夏",
            activePersonMemories: nil,
            activePersonID: personB,
            version: 2,
            eventID: UUID(),
            issuedAt: now.addingTimeInterval(2),
            expiresAt: now.addingTimeInterval(240),
            revision: 13,
            decision: .offer,
            fromUntrustedPasteboard: true
        )
        rawSwitchToB.agentSignal = GTAgentSignal(kind: .reschedule, token: "b1b2c3d4e5f60003", previous: nil, reliable: true, repeated: false, score: 55)
        let gtbB = try XCTUnwrap(GoutouSmartBridge.encodeTextTransfer(rawSwitchToB, now: now.addingTimeInterval(2)))
        let switchToB = try XCTUnwrap(GoutouSmartBridge.decodeTextTransfer(gtbB, now: now.addingTimeInterval(2)))
        XCTAssertTrue(vc.applyBridgePayload(switchToB, now: now.addingTimeInterval(2), bridgeDefaults: bridgeDefaults))

        XCTAssertTrue(vc.currentAgentChatMessagesForTesting.isEmpty, "切人后必须清空旧私密对话历史")
        XCTAssertNil(vc.currentAgentSignalForTesting, "未确认新身份前不得把旧/未确认 agentSignal 直接挂载")
        XCTAssertNil(vc.currentPublicSnapshotForTesting, "切人后必须清空旧快照")
        XCTAssertTrue(vc.currentPendingBurstQueueForTesting.isEmpty, "切人后必须清空旧未发段")
        XCTAssertNil(vc.currentTwoStepPreviewForTesting, "切人后必须清空旧预演")
        XCTAssertNil(vc.currentPendingCapsuleForTesting, "切人后必须清空旧待发胶囊")
        XCTAssertNil(vc.currentGoalCard, "不可信剪贴板绝不能仅凭 personID 自动暴露 personB 的私密目标")
        XCTAssertNotEqual(vc.currentDisplayedScore, 55, "未确认身份前不展示剪贴板分数")

        // 打开「🧠问军师」点选「确认是「林夏」」后，才真正绑定 personB 并展示其私密目标与信号
        vc.openDeluxeHubForTesting(tab: .askAgent)
        hub.layoutIfNeeded()
        XCTAssertFalse(descendants(hub).compactMap { ($0 as? UILabel)?.text }.contains { $0.contains("提前买好早鸟票") })
        try tap("确认是「林夏」", in: hub)
        hub.layoutIfNeeded()
        XCTAssertNotNil(vc.currentGoalCard, "用户显式确认身份后才关联并展示 personB 的私密目标")
        XCTAssertEqual(vc.currentDisplayedScore, 55, "用户确认同人后可靠分数临时显示")
        XCTAssertNil(GoutouContactScores.read(for: personB), "不可信剪贴板来源分数确认后仍不得落盘")
    }

    /// v5.0.3 UIKit 集成测试 3：严格区分普通 hold 与明确 stop——
    /// 普通 hold 仅清当轮不永久阻塞；明确 stop 跨回合阻止联系、清空未发段/预演/待发和全部候选入口，同时保留手动输入。
    @MainActor
    func testV503NormalHoldVsExplicitStopClearsCandidatesAndPreservesManualTyping() throws {
        let goalSuite = "test.v503.stop.goal.\(UUID().uuidString)"
        let bridgeSuite = "test.v503.stop.gate.\(UUID().uuidString)"
        let goalDefaults = try XCTUnwrap(UserDefaults(suiteName: goalSuite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        defer {
            goalDefaults.removePersistentDomain(forName: goalSuite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
        }

        let personA = UUID()
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 332)
        vc.view.layoutIfNeeded()
        vc.resetGoalSession(defaults: goalDefaults, bindTo: personA)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        let hub = try XCTUnwrap(vc.activeHubViewForTesting)
        let now = Date()

        // 1. 普通 hold（非 stop）：仅清当轮候选，不跨回合永久阻止
        vc.seedPreStopArtifactsForTesting(
            burstQueue: ["待发第二段"],
            preview: GoutouTwoStepPreview(candidateText: "预演句", herPredictedReply: "嗯", herInnerOS: "", attractionDelta: 1, verdict: "稳", yourNextMove: "", upgradedCandidate: ""),
            capsule: GoutouPendingDraftCapsule(personName: "测试对象", text: "暂存句", reason: "晾一会", readyAt: now.addingTimeInterval(300)),
            replies: ["候选A"],
            privateChat: [],
            publicSnapshot: "快照"
        )
        var normalHold = GoutouBridgePayload(
            updatedAt: now,
            smartReply: GoutouSmartReplyPacket(personName: "测试对象", analysis: "截图不完整，先观望", tone: "中性", replies: [], messages: [], generatedAt: now, fingerprint: "fp-hold"),
            prefs: nil,
            config: nil,
            activePersonName: "测试对象",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: now,
            expiresAt: now.addingTimeInterval(240),
            revision: 1,
            decision: .hold,
            fromUntrustedPasteboard: false
        )
        normalHold.agentSignal = GTAgentSignal(kind: .unclear, token: "c1b2c3d4e5f60001", previous: nil, reliable: false, repeated: false, score: nil)
        XCTAssertTrue(vc.applyBridgePayload(normalHold, now: now, bridgeDefaults: bridgeDefaults))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)
        XCTAssertFalse(vc.isCurrentContactSuppressed, "普通 hold 不应永久阻止后续回合")

        // 下一屏正常 offer 仍可恢复出句
        var normalOffer = GoutouBridgePayload(
            updatedAt: now.addingTimeInterval(2),
            smartReply: GoutouSmartReplyPacket(personName: "测试对象", analysis: "恢复正常聊天", tone: "轻松", replies: ["好呀周末见"], messages: [], generatedAt: now.addingTimeInterval(2), fingerprint: "fp-offer"),
            prefs: nil,
            config: nil,
            activePersonName: "测试对象",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: now.addingTimeInterval(2),
            expiresAt: now.addingTimeInterval(240),
            revision: 2,
            decision: .offer,
            fromUntrustedPasteboard: false
        )
        normalOffer.agentSignal = GTAgentSignal(kind: .confirm, token: "c1b2c3d4e5f60002", previous: .unclear, reliable: true, repeated: false, score: 62)
        XCTAssertTrue(vc.applyBridgePayload(normalOffer, now: now.addingTimeInterval(2), bridgeDefaults: bridgeDefaults))
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["好呀周末见"])

        // 2. 明确 stop：立刻清空未发段、预演、待发胶囊和全部候选入口
        vc.seedPreStopArtifactsForTesting(
            burstQueue: ["未发第二段"],
            preview: GoutouTwoStepPreview(candidateText: "预演句", herPredictedReply: "嗯", herInnerOS: "", attractionDelta: 1, verdict: "稳", yourNextMove: "", upgradedCandidate: ""),
            capsule: GoutouPendingDraftCapsule(personName: "测试对象", text: "待发胶囊", reason: "晾一会", readyAt: now.addingTimeInterval(300)),
            replies: ["候选A", "候选B"],
            privateChat: [],
            publicSnapshot: "快照"
        )
        var explicitStop = GoutouBridgePayload(
            updatedAt: now.addingTimeInterval(4),
            smartReply: GoutouSmartReplyPacket(personName: "测试对象", analysis: "对方明确表示别再联系", tone: "边界", replies: [], messages: [], generatedAt: now.addingTimeInterval(4), fingerprint: "fp-stop"),
            prefs: nil,
            config: nil,
            activePersonName: "测试对象",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: now.addingTimeInterval(4),
            expiresAt: now.addingTimeInterval(240),
            revision: 3,
            decision: .hold,
            fromUntrustedPasteboard: false
        )
        explicitStop.agentSignal = GTAgentSignal(kind: .stop, token: "c1b2c3d4e5f60003", previous: .confirm, reliable: true, repeated: false, score: nil)
        XCTAssertTrue(vc.applyBridgePayload(explicitStop, now: now.addingTimeInterval(4), bridgeDefaults: bridgeDefaults))

        XCTAssertTrue(vc.isCurrentContactSuppressed, "明确 stop 必须触发跨回合停联")
        XCTAssertTrue(vc.currentPendingBurstQueueForTesting.isEmpty, "stop 后必须清空未发段")
        XCTAssertNil(vc.currentTwoStepPreviewForTesting, "stop 后必须清空两步预演")
        XCTAssertNil(vc.currentPendingCapsuleForTesting, "stop 后必须清空待发胶囊")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "stop 后必须清空全部候选")

        // 3. 随后再收到普通 offer 也不得静默解禁停联！
        var laterOffer = GoutouBridgePayload(
            updatedAt: now.addingTimeInterval(6),
            smartReply: GoutouSmartReplyPacket(personName: "测试对象", analysis: "普通下一屏", tone: "自然", replies: ["不该出现的候选"], messages: [], generatedAt: now.addingTimeInterval(6), fingerprint: "fp-later"),
            prefs: nil,
            config: nil,
            activePersonName: "测试对象",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: now.addingTimeInterval(6),
            expiresAt: now.addingTimeInterval(240),
            revision: 4,
            decision: .offer,
            fromUntrustedPasteboard: false
        )
        laterOffer.agentSignal = GTAgentSignal(kind: .none, token: "c1b2c3d4e5f60004", previous: .stop, reliable: true, repeated: false, score: nil)
        XCTAssertTrue(vc.applyBridgePayload(laterOffer, now: now.addingTimeInterval(6), bridgeDefaults: bridgeDefaults))
        XCTAssertTrue(vc.isCurrentContactSuppressed, "明确 stop 不得因普通下一屏静默解禁")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)

        // 工作台各页候选入口均已收起
        vc.openDeluxeHubForTesting(tab: .strategy)
        hub.layoutIfNeeded()
        let strategyButtonTitles = descendants(hub).compactMap { ($0 as? UIButton)?.title(for: .normal) }
        XCTAssertFalse(strategyButtonTitles.contains("生成回复"))
        XCTAssertFalse(strategyButtonTitles.contains("换一批"))

        hub.selectTab(.rewrite)
        hub.layoutIfNeeded()
        let rewriteButtonTitles = descendants(hub).compactMap { ($0 as? UIButton)?.title(for: .normal) }
        XCTAssertFalse(rewriteButtonTitles.contains { $0.contains("模拟她看到这句怎么回") })

        // 4. 停联期间仍完全保留正常手动输入
        vc.emitTypedTextForTesting("好的，祝你一切顺利")
        XCTAssertEqual(hostInserted, ["好的，祝你一切顺利"], "拒绝联系后必须完整保留手动输入能力")
    }

    @MainActor
    private func labels(in panel: GoutouPanelView) -> [String] {
        descendants(panel).compactMap { ($0 as? UILabel)?.text }
    }

    @MainActor
    private func titles(in panel: GoutouPanelView) -> [String] {
        descendants(panel).compactMap { ($0 as? UIButton)?.title(for: .normal) }
    }
}
