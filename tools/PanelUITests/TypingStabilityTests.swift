import Foundation
import UIKit
import XCTest

/// v5.0.12：普通文字输入正确性、顶栏/空格一致性、跨度扣位与外部异步回传防打断回归测试。
/// 纯本地合成词表与合成文案，不依赖真实聊天记录、密钥或网络。
final class TypingStabilityTests: XCTestCase {

    private let baseNow = Date(timeIntervalSince1970: 1_800_100_000)

    /// 构造覆盖 wa 精确单字、多切分歧义（fangan / xianzai / 54268426）、长句、未完成尾部、简拼/混拼/纠错与英文的纯本地合成词表。
    private func makeSyntheticTable() -> GoutouPinyinTable {
        let table = GoutouPinyinTable()
        let charsTSV = [
            "#rank\t的一是在不了有和人这中大为上个国我以要他时来用们生到作地于出就分对成会可主发年动同工也能下过子说产种面而方后多定行学法所民得经十三之进着等部度家电力里如水化高自二理起小物现实加量都两体制机当使点从业本去把性好应开它合还因由其些然前外天政四日那社义事平形相全表间样与关各重新线内数正心反你明看原又么利比或但质气第向道命此变条只没结解问意建月公无系军很情者最立代想已通并提直题党程展五果料象员革位入常文总次品式活设及管特件长求老头基资边流路级少图山统接知较将组见计别她手角期根论运农指几九区强放决西被干做必战先回则任取据处队南给色光门即保治北造百规热领七海口东导器压志世金增争济阶油思术极交受联什认六共权收证改清己美再采转更单风切打白教速花带安场身车例真务具万每目至达走积示议声报斗完类八离华名确才科张信马节话米整空元况今集温传土许步群广石记需段研界拉林律叫且究观越织装影算低持音众书布复容儿须际商非验连断深难近矿千周委素技备半办青省列习响约支般史感劳便团往酸历市克何除消构府称太准精值号率族维划选标写存候毛亲快效斯院查江型眼王按格养易置派层片始却专状育厂京识适属圆包火住调满县局照参红细引听该铁价严喝玩笑找聊睡吧吗呀哇啦哈恩谁掉嗯挖娃瓦案猫咖",
            "wa\t哇挖娃瓦",
            "ya\t呀压牙亚雅",
            "wo\t我握窝卧",
            "xiang\t想相向像象",
            "qu\t去取趣区",
            "ni\t你呢尼泥拟",
            "hao\t好号豪",
            "liao\t聊料疗辽",
            "li\t里理力立利离",
            "jian\t见建间件简",
            "tian\t天田添填甜",
            "tiao\t条跳挑调",
            "fang\t方放房防访",
            "an\t安按暗案",
            "fan\t反范饭烦翻",
            "gan\t感干敢赶甘",
            "xian\t现先县线显",
            "xi\t西系细喜洗",
            "zai\t在再载",
            "shi\t是时事十市",
            "mao\t猫毛帽",
            "ka\t咖卡",
            "ma\t吗妈嘛马麻",
            "zen\t怎",
            "me\t么",
            "shou\t收手首受瘦",
            "dao\t到道倒刀",
            "ao\t奥傲熬",
            "na\t那哪拿纳",
            "o\t哦噢喔",
        ].joined(separator: "\n")

        let wordsTSV = [
            "nihao\t你好7",
            "woxiang\t我想7",
            "woxiangqu\t我想去7",
            "woxiangni\t我想你7",
            "liaotian\t聊天7",
            "fangan\t方案7|反感6",
            "xianzai\t现在7",
            "xian\t西安7",
            "xianshi\t现实6|显示6",
            "maoka\t猫咖6",
            "zenme\t怎么7",
            "shoudao\t收到7",
        ].joined(separator: "\n")

        table.load(charsText: charsTSV, wordsText: wordsTSV)
        return table
    }

    @MainActor
    private func makeController(table: GoutouPinyinTable) -> (vc: KeyboardViewController, window: UIWindow) {
        let vc = KeyboardViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 260)
        vc.view.layoutIfNeeded()
        vc.setPinyinTableForTesting(table)
        return (vc, window)
    }

    /// 回归 1：wa 默认内置模板不抢占合法精确词「哇」且可显式点选；用户自建快捷短语置顶且顶栏首选 == 空格提交；
    /// 联系人上下文词库提权同样保持顶栏首选 == 空格提交且元数据不丢失；旧配置 JSON（无 isBuiltIn 字段）完全兼容。
    @MainActor
    func testWaBuiltInTemplateVsUserCustomPhraseMatchesTopBarAndSpaceCommit() throws {
        // 1a. 旧配置 JSON 兼容性（不含 isBuiltIn 字段）
        let legacyJSON = """
        [
          {"id":"11111111-1111-1111-1111-111111111111","shortcut":"wa","text":"晚安好梦，明天见呀"},
          {"id":"22222222-2222-2222-2222-222222222222","shortcut":"dz","text":"合成测试路88号"}
        ]
        """
        let decodedLegacy = try JSONDecoder().decode([GoutouCustomPhrase].self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.count, 2)
        XCTAssertTrue(decodedLegacy[0].isBuiltInTemplate, "旧配置里的默认模板 wa 应识别为内置模板")
        XCTAssertFalse(decodedLegacy[1].isBuiltInTemplate, "旧配置里的用户自定义 dz 应保留为用户快捷短语")

        let table = makeSyntheticTable()
        let (vc, window) = makeController(table: table)
        defer { window.isHidden = true }

        var inserted: [String] = []
        var learned: [(py: String, word: String, extra: String?)] = []
        vc.onHostTextInsertedForTesting = { inserted.append($0) }
        vc.onFrequencyRecordForTesting = { learned.append(($0, $1, $2)) }

        // 1b. 26 键默认配置下输入 wa：顶栏首选必须是「哇」，内置模板排在合法精确字之后仍可显式点选，空格提交与顶栏首选完全一致！
        var defaultPrefs = GoutouKeyboardPrefs()
        defaultPrefs.customPhrases = decodedLegacy
        defaultPrefs.bigramPredictionEnabled = false
        vc.setTypingPrefsForTesting(defaultPrefs)
        vc.switchTypingModeForTesting(fullPinyin: true)

        for ch in "wa" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let snapDefault = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        XCTAssertEqual(snapDefault.candidates.first, "哇", "默认内置模板 wa 不应抢占精确单字「哇」")
        let builtInIndex = try XCTUnwrap(snapDefault.candidates.firstIndex(of: "晚安好梦，明天见呀"), "内置模板仍应在精确词后展示供显式选择")
        XCTAssertGreaterThan(builtInIndex, 0)
        XCTAssertEqual(snapDefault.items[builtInIndex].source, .builtInTemplate)

        // 按空格上屏：必须与顶栏第 1 项「哇」完全一致，且单次写入、单次学频
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(inserted, ["哇"], "空格提交必须与顶栏首选「哇」一致")
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "")
        XCTAssertEqual(learned.count, 1)
        XCTAssertEqual(learned.first?.word, "哇")

        // 显式点选内置模板：上屏整句、清串且不污染习惯词频
        inserted.removeAll()
        learned.removeAll()
        for ch in "wa" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.candidate("晚安好梦，明天见呀"))
        XCTAssertEqual(inserted, ["晚安好梦，明天见呀"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "")
        XCTAssertTrue(learned.isEmpty, "内置模板上屏不得污染用户习惯词频")

        // 1c. 用户自建快捷短语 wa → 稳定置顶且顶栏首选 == 空格提交（26 键与九宫格双路径一致，不重复写/不学频）
        inserted.removeAll()
        learned.removeAll()
        var userPrefs = defaultPrefs
        userPrefs.customPhrases = [GoutouCustomPhrase(shortcut: "wa", text: "自定义晚安短语", isBuiltIn: false)] + decodedLegacy
        vc.setTypingPrefsForTesting(userPrefs)

        for ch in "wa" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let snapUser26 = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        XCTAssertEqual(snapUser26.candidates.first, "自定义晚安短语")
        XCTAssertEqual(snapUser26.items.first?.source, .userCustomPhrase)
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(inserted, ["自定义晚安短语"], "26 键空格必须上屏顶栏首位用户自定义快捷短语（捕捉旧版 flushFullPinyin 绕过展示层 bug）")
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "")
        XCTAssertTrue(learned.isEmpty, "自定义快捷短语不得污染拼音词频")

        // 九宫格同步验证：92 锁 wa → 顶栏首选 == 空格提交 == 「自定义晚安短语」
        inserted.removeAll()
        learned.removeAll()
        vc.switchTypingModeForTesting(fullPinyin: false)
        vc.triggerNineKeyActionForTesting(.digit("9"))
        vc.triggerNineKeyActionForTesting(.digit("2"))
        vc.triggerNineKeyActionForTesting(.selectSyllable("wa"))
        let snapUser9 = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        XCTAssertEqual(snapUser9.candidates.first, "自定义晚安短语")
        vc.triggerNineKeyActionForTesting(.space)
        XCTAssertEqual(inserted, ["自定义晚安短语"], "九键空格必须上屏顶栏首位用户自定义快捷短语（捕捉旧版 flushComposing 绕过展示层 bug）")
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "")
        XCTAssertTrue(learned.isEmpty)

        // 1d. 联系人上下文词库提权：顶栏重排后空格提交必须与重排后首选一致，且保留 uiBoostedByContext 与跨度元数据
        inserted.removeAll()
        learned.removeAll()
        vc.switchTypingModeForTesting(fullPinyin: true)
        vc.updateContextLexiconForTesting(memories: ["她非常反感", "反感"])
        for ch in "fangan" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let snapCtx = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        XCTAssertEqual(snapCtx.candidates.first, "反感", "联系人上下文词应将「反感」提到首位")
        XCTAssertEqual(snapCtx.items.first?.uiBoostedByContext, true, "快照应保留 UI 上下文重排元数据")
        XCTAssertEqual(snapCtx.items.first?.consumedInputCount, 6)
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(inserted, ["反感"], "空格提交必须与上下文重排后的顶栏首选「反感」一致")
        XCTAssertEqual(learned.count, 1)
        vc.updateContextLexiconForTesting(memories: [])
    }

    /// 回归 2：九键一段选完保留尾巴、不同首音节跨度不误吃、多段人工锁音与双路径无重复写/学频。
    @MainActor
    func testNineKeyPartialSelectionAlternativeSpanAndMultiLock() throws {
        let table = makeSyntheticTable()
        let (vc, window) = makeController(table: table)
        defer { window.isHidden = true }

        var prefs = GoutouKeyboardPrefs()
        prefs.bigramPredictionEnabled = false
        vc.setTypingPrefsForTesting(prefs)
        vc.switchTypingModeForTesting(fullPinyin: false)

        var inserted: [String] = []
        var learned: [(py: String, word: String, extra: String?)] = []
        vc.onHostTextInsertedForTesting = { inserted.append($0) }
        vc.onFrequencyRecordForTesting = { learned.append(($0, $1, $2)) }

        // 2a. 969426478 (wo'xiang'qu) 点「我想」只消 7 位留 78 → 空格补「去」
        for d in "969426478" { vc.triggerNineKeyActionForTesting(.digit(d)) }
        vc.triggerNineKeyActionForTesting(.candidate("我想"))
        XCTAssertEqual(inserted, ["我想"])
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "78", "九键选完前段「我想」必须保留剩余 78")
        XCTAssertEqual(learned.count, 1)
        XCTAssertEqual(learned.first?.py, "woxiang")
        XCTAssertEqual(learned.first?.extra, "d:9694264")
        vc.triggerNineKeyActionForTesting(.space)
        XCTAssertEqual(inserted, ["我想", "去"])
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "")
        XCTAssertEqual(learned.count, 2)

        // 2b. 未完成尾部：96942647 (wo'xiang'q) 点「我想」保留尾巴 7
        inserted.removeAll()
        learned.removeAll()
        for d in "96942647" { vc.triggerNineKeyActionForTesting(.digit(d)) }
        vc.triggerNineKeyActionForTesting(.candidate("我想"))
        XCTAssertEqual(inserted, ["我想"])
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "7", "未完成尾部 7 绝不可被清空")

        // 2c. 候选来自另一切分：54268426 选「里」(li=2位) 必须仅消 2 位留 268426（捕捉旧版按 bestSegments[0] 误吃 4 位 bug）
        vc.triggerNineKeyActionForTesting(.clear)
        inserted.removeAll()
        for d in "54268426" { vc.triggerNineKeyActionForTesting(.digit(d)) }
        vc.triggerNineKeyActionForTesting(.candidate("里"))
        XCTAssertEqual(inserted, ["里"])
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "268426", "来自短首音节 li 的「里」只能消 2 位")

        // 2d. 人工多段锁音：54268426 锁 liao + tian → 选「聊」保留 tian 锁与 8426 → 空格直出「天」
        vc.triggerNineKeyActionForTesting(.clear)
        inserted.removeAll()
        for d in "54268426" { vc.triggerNineKeyActionForTesting(.digit(d)) }
        vc.triggerNineKeyActionForTesting(.selectSyllable("liao"))
        vc.triggerNineKeyActionForTesting(.selectSyllable("tian"))
        XCTAssertEqual(vc.currentNineKeyLockedSyllablesForTesting, ["liao", "tian"])
        vc.triggerNineKeyActionForTesting(.candidate("聊"))
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "8426")
        XCTAssertEqual(vc.currentNineKeyLockedSyllablesForTesting, ["tian"])
        vc.triggerNineKeyActionForTesting(.space)
        XCTAssertEqual(inserted, ["聊", "天"])
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "")
    }

    /// 回归 3：26 键全拼不同切分、未完成/不可切分尾部、人工分词、简拼/混拼/纠错与中英混打兼容。
    @MainActor
    func testFullPinyinDifferentSegmentationsIncompleteTailBoundaryAndMixedTyping() throws {
        let table = makeSyntheticTable()
        let (vc, window) = makeController(table: table)
        defer { window.isHidden = true }

        var prefs = GoutouKeyboardPrefs()
        prefs.bigramPredictionEnabled = false
        vc.setTypingPrefsForTesting(prefs)
        vc.switchTypingModeForTesting(fullPinyin: true)

        var inserted: [String] = []
        var learned: [(py: String, word: String, extra: String?)] = []
        vc.onHostTextInsertedForTesting = { inserted.append($0) }
        vc.onFrequencyRecordForTesting = { learned.append(($0, $1, $2)) }

        // 3a. 不同切分：fangan 中「反」来自 fan(3 字母) 而非 bestSegments[0] fang(4 字母)，选「反」必须保留 gan！
        for ch in "fangan" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let fanganSnap = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        let fanItem = try XCTUnwrap(fanganSnap.item(matchingText: "反"), "fangan 候选应包含备选切分首字「反」")
        XCTAssertEqual(fanItem.consumedInputCount, 3, "「反」应精确消费 fan 的 3 个字母")
        vc.triggerFullKeyboardActionForTesting(.candidate("哇"))
        XCTAssertTrue(inserted.isEmpty, "上一轮的候选不得上屏")
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "fangan", "过期点选不得吞掉当前拼音")
        vc.triggerFullKeyboardActionForTesting(.candidate("反"))
        XCTAssertEqual(inserted, ["反"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "gan", "选「反」后必须保留 gan（捕捉旧版按 fang 误吃 4 字母只剩 an 的 bug）")

        // 3b. 不同切分双字前缀：xianzai 中 bestSegments = ["xian", "zai"](2段)，选「西安」(2字=4字母) 必须保留 zai！
        vc.triggerFullKeyboardActionForTesting(.clearComposing)
        inserted.removeAll()
        for ch in "xianzai" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let xianzaiSnap = try XCTUnwrap(vc.currentComposingSnapshotForTesting)
        let xianWord = try XCTUnwrap(xianzaiSnap.item(matchingText: "西安"), "xianzai 应提供可验证跨度的前缀词「西安」")
        XCTAssertEqual(xianWord.consumedInputCount, 4)
        XCTAssertFalse(xianWord.consumesAllInput)
        vc.triggerFullKeyboardActionForTesting(.candidate("西安"))
        XCTAssertEqual(inserted, ["西安"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "zai", "选 2 字词「西安」绝不能因 word.count >= bestSegments.count 而丢掉 zai！")

        // 3c. 未完成/不可解析尾部：nihaoxx 按空格提交「你好」(5 字母) 必须保留尾巴 xx，再按空格上屏 xx 且不学频！
        vc.triggerFullKeyboardActionForTesting(.clearComposing)
        inserted.removeAll()
        learned.removeAll()
        for ch in "nihaoxx" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(inserted, ["你好"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "xx", "空格提交部分候选「你好」后绝不可无条件清尾丢失 xx！")
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(inserted, ["你好", "xx"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "")
        XCTAssertEqual(learned.count, 1, "仅「你好」记一次学频，原始残尾 xx 不污染词频")

        // 3d. 人工分词边界：xi'an'shi 点「西安」保留 shi
        vc.triggerFullKeyboardActionForTesting(.clearComposing)
        inserted.removeAll()
        for ch in "xi" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.boundary)
        for ch in "an" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.boundary)
        for ch in "shi" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        vc.triggerFullKeyboardActionForTesting(.candidate("西安"))
        XCTAssertEqual(inserted, ["西安"])
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "shi")

        // 3e. 简拼(nh) / 混拼(woxni) / 纠错(nihoa) / 英文热词(ok) / 原英文串(swift) 均保持可用且不污染词频
        vc.triggerFullKeyboardActionForTesting(.clearComposing)
        inserted.removeAll()
        learned.removeAll()
        for ch in "nh" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        XCTAssertTrue(vc.currentComposingSnapshotForTesting?.candidates.contains("你好") == true)
        vc.triggerFullKeyboardActionForTesting(.candidate("你好"))
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "")

        for ch in "woxni" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        XCTAssertEqual(vc.currentComposingSnapshotForTesting?.candidates.first, "我想你")
        vc.triggerFullKeyboardActionForTesting(.space)

        for ch in "nihoa" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        XCTAssertEqual(vc.currentComposingSnapshotForTesting?.candidates.first, "你好")
        vc.triggerFullKeyboardActionForTesting(.space)

        for ch in "ok" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        XCTAssertEqual(vc.currentComposingSnapshotForTesting?.candidates.first, "OK")
        vc.triggerFullKeyboardActionForTesting(.space)

        for ch in "swift" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        XCTAssertTrue(vc.currentComposingSnapshotForTesting?.candidates.contains("swift") == true)
        vc.triggerFullKeyboardActionForTesting(.candidate("swift"))

        XCTAssertEqual(inserted, ["你好", "我想你", "你好", "OK", "swift"])
        XCTAssertTrue(learned.isEmpty, "简拼/混拼/纠错/英文均不得污染中文拼音习惯词频")
    }

    /// 回归 4：快速打字/编辑草稿中途收到旧/新 PC 收件箱与识屏桥接回传，绝不切联系人、覆盖候选、开工作台或改宿主草稿；
    /// 空闲安全释放不重复应用，不把 PC 最新他人的来信误认为 iOS 当前输入对象，同时保留主动切换与停联保护。
    @MainActor
    func testRapidTypingInterruptionGuardPCInboxBridgeStopAndSafeIdleRelease() throws {
        let goalSuite = "test.v512.guard.goal.\(UUID().uuidString)"
        let bridgeSuite = "test.v512.guard.bridge.\(UUID().uuidString)"
        let goalDefaults = try XCTUnwrap(UserDefaults(suiteName: goalSuite))
        let bridgeDefaults = try XCTUnwrap(UserDefaults(suiteName: bridgeSuite))
        defer {
            goalDefaults.removePersistentDomain(forName: goalSuite)
            bridgeDefaults.removePersistentDomain(forName: bridgeSuite)
        }

        let table = makeSyntheticTable()
        let (vc, window) = makeController(table: table)
        defer { window.isHidden = true }

        let doc1 = UUID()
        let personA = UUID()
        let personB = UUID()
        vc.simulateDocumentSwitchForTesting(doc1)
        vc.resetGoalSession(defaults: goalDefaults, bindTo: personA)
        vc.setExplicitContactForTesting(id: personA, name: "林夏")
        vc.switchTypingModeForTesting(fullPinyin: true)

        var hostInserted: [String] = []
        vc.onHostTextInsertedForTesting = { hostInserted.append($0) }
        vc.hostDraftOverrideForTesting = "我在打草稿"

        // 4a. 快速拼字到一半（woxiang）：收到 PC 侧他人「王敏」来信 rev 10 + 迟到旧 rev 8 + 识屏自动开工作台桥接包
        for ch in "woxiang" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let candsBefore = try XCTUnwrap(vc.currentComposingSnapshotForTesting?.candidates)
        XCTAssertEqual(candsBefore.first, "我想")

        let pcOtherRev10 = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 10,
            activeContact: "王敏",
            activeContacts: [
                GoutouLiveContactSummary(contactName: "王敏", personID: personB.uuidString, unreadCount: 1, latestPreview: "周末有空吗", latestRole: "other", hasReplies: true, revision: 10)
            ],
            activeThread: GoutouLiveThreadPayload(
                contactName: "王敏",
                personID: personB.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "周末有空吗")],
                replies: ["周末下午有空呀"],
                replyOptions: [],
                analysis: "王敏新来信",
                repliesFingerprint: "fp-b-10"
            ),
            companionState: "online",
            companionDetail: "synthetic"
        )
        vc.applyLiveInboxSnapshotForTesting(pcOtherRev10, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow)

        // 迟到旧修订 rev 8 不得覆盖已暂存的 rev 10
        let pcStaleRev8 = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 8,
            activeContact: "王敏",
            activeContacts: [],
            activeThread: GoutouLiveThreadPayload(
                contactName: "王敏",
                personID: personB.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "旧消息")],
                replies: ["旧回复"],
                replyOptions: [],
                analysis: "旧分析",
                repliesFingerprint: "fp-b-8"
            ),
            companionState: "online",
            companionDetail: ""
        )
        vc.applyLiveInboxSnapshotForTesting(pcStaleRev8, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow)

        // 识屏桥接包（开启 autoOpenRepliesAfterScan）在拼字期间到达：必须暂存而非打断
        let bridgeDuringTyping = GoutouBridgePayload(
            updatedAt: baseNow,
            smartReply: GoutouSmartReplyPacket(
                personName: "林夏",
                analysis: "林夏新回复",
                tone: "自然",
                replies: ["好呀那晚点见"],
                messages: [.init(role: .other, text: "今晚七点见？")],
                generatedAt: baseNow,
                fingerprint: "fp-bridge-typing"
            ),
            prefs: nil,
            config: nil,
            activePersonName: "林夏",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: baseNow,
            expiresAt: baseNow.addingTimeInterval(240),
            revision: 1,
            decision: .offer,
            fromUntrustedPasteboard: false
        )
        XCTAssertTrue(vc.applyBridgePayload(bridgeDuringTyping, now: baseNow, bridgeDefaults: bridgeDefaults))
        // 同 eventID 重复到达仍被幂等拦截
        XCTAssertFalse(vc.applyBridgePayload(bridgeDuringTyping, now: baseNow, bridgeDefaults: bridgeDefaults))

        // 核验：联系人未切、拼字与候选丝毫未动、工作台未弹出、宿主草稿未篡改、已安全暂存
        XCTAssertEqual(vc.currentPersonNameForTesting, "林夏", "拼字期间绝不可被 PC 最新来信切到王敏")
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "woxiang", "拼字缓冲不可被清空或破坏")
        XCTAssertEqual(vc.currentComposingSnapshotForTesting?.candidates, candsBefore, "候选列表不可被异步回传覆盖")
        XCTAssertFalse(vc.isDeluxeHubVisibleForTesting, "拼字期间严禁自动弹出工作台")
        XCTAssertEqual(vc.hostDraftOverrideForTesting, "我在打草稿", "宿主草稿不可被外部回传篡改")
        XCTAssertTrue(hostInserted.isEmpty)
        XCTAssertTrue(vc.hasDeferredLiveInboxForTesting)
        XCTAssertTrue(vc.hasDeferredBridgeForTesting)

        // 4b. 选词完成但草稿仍非空（仍在编辑草稿）：再收到同人 PC rev 11 仍继续保护不打断
        vc.triggerFullKeyboardActionForTesting(.space)
        XCTAssertEqual(hostInserted, ["我想"])
        XCTAssertEqual(vc.hostDraftOverrideForTesting, "我在打草稿我想")

        let pcSameRev11 = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 11,
            activeContact: "林夏",
            activeContacts: [
                GoutouLiveContactSummary(contactName: "林夏", personID: personA.uuidString, unreadCount: 1, latestPreview: "到楼下了吗", latestRole: "other", hasReplies: true, revision: 11),
                GoutouLiveContactSummary(contactName: "王敏", personID: personB.uuidString, unreadCount: 1, latestPreview: "周末有空吗", latestRole: "other", hasReplies: true, revision: 10),
            ],
            activeThread: GoutouLiveThreadPayload(
                contactName: "林夏",
                personID: personA.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "到楼下了吗")],
                replies: ["刚下楼啦马上到"],
                replyOptions: [],
                analysis: "林夏询问进度",
                repliesFingerprint: "fp-a-11"
            ),
            companionState: "online",
            companionDetail: "synthetic"
        )
        vc.applyLiveInboxSnapshotForTesting(pcSameRev11, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(1))
        XCTAssertFalse(vc.isDeluxeHubVisibleForTesting, "编辑非空草稿期间严禁自动弹工作台")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "编辑草稿期间暂存更新不得抢先覆盖当前显示")
        vc.openDeluxeHubForTesting(tab: .rewrite)
        XCTAssertFalse(vc.applyBridgePayload(bridgeDuringTyping, now: baseNow, bridgeDefaults: bridgeDefaults))
        XCTAssertTrue(vc.hasDeferredBridgeForTesting, "工作台打开时仍应保护未完成草稿")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)

        // 4c. 发送/清空草稿回到空闲态：安全释放同文档、未过期的暂存更新（且单次释放不重复应用）
        vc.hostDraftOverrideForTesting = ""
        vc.releaseDeferredUpdatesIfIdleForTesting(now: baseNow.addingTimeInterval(2))
        XCTAssertFalse(vc.hasDeferredBridgeForTesting)
        XCTAssertFalse(vc.hasDeferredLiveInboxForTesting)
        XCTAssertEqual(vc.currentPersonNameForTesting, "林夏", "空闲释放后仍保持明确对象林夏")
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["刚下楼啦马上到"], "同人林夏最新暂存回复应在空闲后安全展示")
        XCTAssertEqual(vc.hostDraftOverrideForTesting, "", "释放更新绝不改写宿主草稿")

        // 4d. 空闲时收到 PC 侧他人「王敏」来信 rev 12：绝不把 PC 最新来信误认为 iOS 当前输入对象！
        let pcOtherIdleRev12 = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 12,
            activeContact: "王敏",
            activeContacts: pcSameRev11.activeContacts,
            activeThread: GoutouLiveThreadPayload(
                contactName: "王敏",
                personID: personB.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "晚上一起吃饭？")],
                replies: ["好呀吃啥"],
                replyOptions: [],
                analysis: "王敏邀约",
                repliesFingerprint: "fp-b-12"
            ),
            companionState: "online",
            companionDetail: "synthetic"
        )
        vc.applyLiveInboxSnapshotForTesting(pcOtherIdleRev12, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(3))
        XCTAssertEqual(vc.currentPersonNameForTesting, "林夏", "空闲态也不得把 PC 侧其他联系人来信强行切换为 iOS 当前对象")
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["刚下楼啦马上到"], "林夏当前候选不得被王敏来信覆盖")
        XCTAssertTrue(vc.activeLiveContactsForTesting.contains(where: { $0.contactName == "王敏" }), "他人状态应保留在活体联系人列表供主动切换")

        let unboundSameName = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 13,
            activeContact: "林夏",
            activeContacts: [],
            activeThread: GoutouLiveThreadPayload(
                contactName: "林夏",
                personID: "",
                messages: [.init(role: .other, text: "别再联系了")],
                replies: [],
                replyOptions: [],
                analysis: "同名来信",
                repliesFingerprint: "fp-unbound-13"
            ),
            companionState: "online",
            companionDetail: ""
        )
        vc.applyLiveInboxSnapshotForTesting(unboundSameName, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(3))
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["刚下楼啦马上到"], "仅同名的来信不得改动已绑定联系人的候选")
        XCTAssertFalse(vc.isCurrentContactSuppressed, "仅同名的来信不得触发当前联系人的停联")

        // 4e. 主动切换联系人（userInitiatedSwitch = true）仍立即生效
        vc.applyLiveInboxSnapshotForTesting(pcOtherIdleRev12, userInitiatedSwitch: true, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(4))
        XCTAssertEqual(vc.currentPersonNameForTesting, "王敏")
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["好呀吃啥"])

        // 4f. 拼字期间同一明确联系人触发明确停联 `.stop`：仍保留停联保护且绝不破坏手动拼字与草稿！
        vc.setExplicitContactForTesting(id: personA, name: "林夏")
        for ch in "woxiang" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        var stopPayload = GoutouBridgePayload(
            updatedAt: baseNow.addingTimeInterval(5),
            smartReply: GoutouSmartReplyPacket(personName: "林夏", analysis: "对方明确拒绝继续联系", tone: "边界", replies: [], messages: [], generatedAt: baseNow.addingTimeInterval(5), fingerprint: "fp-stop-typing"),
            prefs: nil,
            config: nil,
            activePersonName: "林夏",
            activePersonMemories: nil,
            activePersonID: personA,
            version: 2,
            eventID: UUID(),
            issuedAt: baseNow.addingTimeInterval(5),
            expiresAt: baseNow.addingTimeInterval(240),
            revision: 2,
            decision: .hold,
            fromUntrustedPasteboard: false
        )
        stopPayload.agentSignal = GTAgentSignal(kind: .stop, token: "5120512051205120", previous: nil, reliable: true, repeated: false, score: nil)
        XCTAssertTrue(vc.applyBridgePayload(stopPayload, now: baseNow.addingTimeInterval(5), bridgeDefaults: bridgeDefaults))
        XCTAssertTrue(vc.isCurrentContactSuppressed, "拼字期间同人明确 stop 必须立即生效停联保护")
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "woxiang", "停联保护不得清空或破坏用户正在进行的手动拼字")
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty)
    }

    /// 回归 5：相同内联拼音不重复 setMarkedText；切换新输入框时绝不把旧框标记写入或误清到新框，且丢弃旧文档暂存与错文档回包。
    @MainActor
    func testMarkedTextDeduplicationAndCrossDocumentIsolation() throws {
        let table = makeSyntheticTable()
        let (vc, window) = makeController(table: table)
        defer { window.isHidden = true }

        let doc1 = UUID()
        let doc2 = UUID()
        let personA = UUID()
        vc.simulateDocumentSwitchForTesting(doc1)
        vc.setExplicitContactForTesting(id: personA, name: "林夏")
        vc.switchTypingModeForTesting(fullPinyin: true)

        var markedCalls: [(text: String, docID: UUID)] = []
        var unmarkCalls: [UUID] = []
        vc.onSetMarkedTextForTesting = { markedCalls.append(($0, $1)) }
        vc.onUnmarkTextForTesting = { unmarkCalls.append($0) }

        // 5a. 输入 wo → 仅调用 1 次 setMarkedText；重复刷新相同拼音不得重复 setMarkedText
        for ch in "wo" { vc.triggerFullKeyboardActionForTesting(.letter(ch)) }
        let countAfterWo = markedCalls.count
        XCTAssertEqual(markedCalls.last?.text, "wo")
        XCTAssertEqual(markedCalls.last?.docID, doc1)

        vc.refreshTopBarForTesting()
        vc.refreshTopBarForTesting()
        XCTAssertEqual(markedCalls.count, countAfterWo, "相同文档相同内联拼音严禁重复调用 setMarkedText")

        // 5b. 拼字期间暂存一条 doc1 的 PC 快照，随后直接切换到新输入框 doc2
        let doc1Snap = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 20,
            activeContact: "林夏",
            activeContacts: [],
            activeThread: GoutouLiveThreadPayload(
                contactName: "林夏",
                personID: personA.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "旧框消息")],
                replies: ["不应出现在新框"],
                replyOptions: [],
                analysis: "旧框分析",
                repliesFingerprint: "fp-doc1-20"
            ),
            companionState: "online",
            companionDetail: ""
        )
        vc.applyLiveInboxSnapshotForTesting(doc1Snap, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow)
        XCTAssertTrue(vc.hasDeferredLiveInboxForTesting)

        markedCalls.removeAll()
        unmarkCalls.removeAll()

        vc.simulateDocumentSwitchForTesting(doc2)
        XCTAssertEqual(vc.currentSessionDocumentIDForTesting, doc2)
        XCTAssertEqual(vc.currentFullPinyinLettersForTesting, "", "切入新输入框必须清掉旧拼字缓冲")
        XCTAssertTrue(markedCalls.isEmpty, "切入新输入框绝不可把旧 markedText 写入 doc2")
        XCTAssertTrue(unmarkCalls.isEmpty, "切入新输入框绝不可对 doc2 误发旧标记的 unmarkText")
        XCTAssertFalse(vc.hasDeferredLiveInboxForTesting, "切入新输入框必须丢弃旧文档暂存更新")

        // 5c. 迟到的 doc1 异步回包到达 doc2：必须因错文档被拒绝
        let lateDoc1Snap = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 21,
            activeContact: "林夏",
            activeContacts: [],
            activeThread: GoutouLiveThreadPayload(
                contactName: "林夏",
                personID: personA.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "迟到错文档消息")],
                replies: ["错文档回复"],
                replyOptions: [],
                analysis: "错文档",
                repliesFingerprint: "fp-doc1-21"
            ),
            companionState: "online",
            companionDetail: ""
        )
        vc.applyLiveInboxSnapshotForTesting(lateDoc1Snap, userInitiatedSwitch: false, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(1))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "错文档迟到结果不得应用到新输入框")
        vc.applyLiveInboxSnapshotForTesting(lateDoc1Snap, userInitiatedSwitch: true, capturedDocumentID: doc1, now: baseNow.addingTimeInterval(1))
        XCTAssertTrue(vc.currentSmartRepliesForTesting.isEmpty, "主动切人请求的回包也必须留在发起的输入框")
    }

    /// 回归 6：词库冷加载状态锁与既有 syllablesByDigits 顺序契约保持兼容。
    func testPinyinTableOffLockLoadAndLegacyContractCompatibility() {
        let fresh = GoutouPinyinTable()
        XCTAssertFalse(fresh.isLoaded)
        fresh.load(
            charsText: "#rank\t你我他哇\nni\t你\nmi\t米\nwa\t哇\n",
            wordsText: "niwa\t你哇5\n"
        )
        XCTAssertTrue(fresh.isLoaded)
        XCTAssertEqual(fresh.syllablesByDigits["64"], ["ni", "mi"], "必须保持 syllablesByDigits 原有注册顺序兼容 NineKeyCheck")
        let state = fresh.weTypeFullPinyinState(rawPinyin: "wa", limit: 8)
        XCTAssertEqual(state.candidates.first, "哇")
        XCTAssertEqual(state.candidateItems.first?.consumedInputCount, 2)
        XCTAssertEqual(state.candidateItems.first?.source, .exactSingleSyllable)
    }

    /// 回归 7（v5.0.15）：根治九宫格上滑 24pt 误触强提交 `8e`/`9mo`、禁止空「联想 ×」栏、markedText 纯字母白名单与默认静默主动耳语。
    @MainActor
    func testV5015SwipeUpDigitGuardAndPureTypingInvariants() throws {
        // 7a. 上滑出数字硬门禁：拼写期 100% 禁止；空闲期 24pt 轻微抬手与斜向滑动均禁止，仅严格垂直 >=44pt 放行
        XCTAssertFalse(NineKeyKeyboardView.shouldTriggerSwipeUpDigit(startedWhileComposing: true, dy: 24, dx: 0))
        XCTAssertFalse(NineKeyKeyboardView.shouldTriggerSwipeUpDigit(startedWhileComposing: true, dy: 64, dx: 0))
        XCTAssertFalse(NineKeyKeyboardView.shouldTriggerSwipeUpDigit(startedWhileComposing: false, dy: 24, dx: 0))
        XCTAssertFalse(NineKeyKeyboardView.shouldTriggerSwipeUpDigit(startedWhileComposing: false, dy: 46, dx: 28))
        XCTAssertTrue(NineKeyKeyboardView.shouldTriggerSwipeUpDigit(startedWhileComposing: false, dy: 48, dx: 6))

        // 7b. 控制器二次保险：多数字拼写中途收到 replaceLastDigitWithLiteral 绝不强行 flush 提交半截词或漏出裸数字
        let (vc, window) = makeController(table: makeSyntheticTable())
        defer { window.isHidden = true }
        vc.switchTypingModeForTesting(fullPinyin: false)
        var inserted: [String] = []
        vc.onHostTextInsertedForTesting = { inserted.append($0) }
        for ch in "98396648" {
            vc.triggerNineKeyActionForTesting(.digit(ch))
        }
        vc.triggerNineKeyActionForTesting(.replaceLastDigitWithLiteral("8"))
        XCTAssertTrue(inserted.isEmpty, "多数字拼写中途严禁强行提交半截词或插入裸数字 8")
        XCTAssertEqual(vc.currentNineKeyDigitsForTesting, "98396648", "拼写中途被拦掉的上滑不得破坏当前数字缓冲")

        // 7c. 空联想数组绝不渲染「联想 ×」空白栏
        let topBar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: WeTypeTopBarView.fixedHeight))
        topBar.render(.composing(pinyin: "联想", candidates: [], expanded: false))
        topBar.layoutIfNeeded()
        func walk(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(walk) }
        let assocLabels = walk(topBar).compactMap { $0 as? UILabel }.filter { ($0.text ?? "").contains("联想") && !$0.isHidden }
        XCTAssertTrue(assocLabels.isEmpty || assocLabels.allSatisfy { $0.superview?.isHidden == true || $0.superview?.superview?.isHidden == true }, "候选为空时严禁显示空「联想」顶栏")

        // 7d. markedText 白名单与默认关闭主动耳语打扰
        XCTAssertEqual(GoutouIMEInvariantGuard.sanitizePinyinPreview("8e'9mo"), "e mo")
        XCTAssertFalse(GoutouKeyboardPrefs().proactiveWhisperEnabled, "默认应关闭停顿自动顶栏耳语，保持纯净打字心流")
    }

    /// 回归 8（v5.0.17 Phase 2）：紧凑高度 236pt 默认与 252pt 两档切换、候选/拼音全 .custom 零闪烁按钮、顶栏内联 1 点切人与选词删改实发闭环。
    @MainActor
    func testV5017CompactHeightZeroFlickerAndResidentEditFeedbackLoop() throws {
        let (vc, window) = makeController(table: makeSyntheticTable())
        defer { window.isHidden = true }

        // 8a. 默认紧凑高度 236pt（顶栏 38pt + 键区 198pt）；切标准档升至 252pt
        let defaultPrefs = GoutouKeyboardPrefs()
        XCTAssertTrue(defaultPrefs.compactHeightEnabled, "默认应开启 236pt 紧凑人体工学高度")
        vc.setTypingPrefsForTesting(defaultPrefs)
        XCTAssertEqual(WeTypeTopBarView.fixedHeight, 38)
        XCTAssertEqual(vc.currentKeyboardHeightForTesting, 236, accuracy: 0.5, "默认整机高度应为 236pt")
        var stdPrefs = GoutouKeyboardPrefs()
        stdPrefs.compactHeightEnabled = false
        vc.setTypingPrefsForTesting(stdPrefs)
        XCTAssertEqual(vc.currentKeyboardHeightForTesting, 252, accuracy: 0.5, "关闭紧凑模式后应切换至 252pt 标准档")
        stdPrefs.compactHeightEnabled = true
        vc.setTypingPrefsForTesting(stdPrefs)
        XCTAssertEqual(vc.currentKeyboardHeightForTesting, 236, accuracy: 0.5)

        // 8b. 零闪烁门禁：顶栏候选按钮与九键左侧拼音按钮均不得使用 .system（彻底杜绝 UIKit 隐式淡入淡出）
        let topBar = WeTypeTopBarView(frame: CGRect(x: 0, y: 0, width: 390, height: WeTypeTopBarView.fixedHeight))
        topBar.render(.composing(pinyin: "wo xiang", candidates: ["我想", "我", "握"], expanded: false))
        topBar.layoutIfNeeded()
        func walkViews(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(walkViews) }
        let topButtons = walkViews(topBar).compactMap { $0 as? UIButton }
        XCTAssertFalse(topButtons.isEmpty)
        XCTAssertTrue(topButtons.allSatisfy { $0.buttonType == .custom }, "顶栏按钮必须全部为 .custom 零闪烁类型")

        let nineKey = NineKeyKeyboardView(showsGlobeKey: false)
        nineKey.frame = CGRect(x: 0, y: 0, width: 390, height: 198)
        nineKey.render(digits: "96", pinyinHint: "wo", candidates: ["我"], page: .nineKey, syllableOptions: ["wo", "yo"], lockedSyllable: nil, lockedSyllables: [])
        nineKey.layoutIfNeeded()
        let sylButtons = walkViews(nineKey).compactMap { $0 as? NineKeyButton }.filter { $0.title(for: .normal) == "wo" || $0.title(for: .normal) == "yo" }
        XCTAssertEqual(sylButtons.count, 2)
        XCTAssertTrue(sylButtons.allSatisfy { $0.buttonType == .custom }, "九键左侧拼音列必须为 .custom 零闪烁按钮")

        // 8c. 顶栏内联 1 点快切 PC 联系人条：严格保持 38pt 零跳高并展示全部活跃会话
        let sampleContacts = [
            GoutouLiveContactSummary(contactName: "林知夏", personID: "", unreadCount: 1, latestPreview: "今晚吃啥", latestRole: "other", hasReplies: true, revision: 2),
            GoutouLiveContactSummary(contactName: "苏晚", personID: "", unreadCount: 0, latestPreview: "好呀", latestRole: "other", hasReplies: false, revision: 1),
        ]
        topBar.render(.contactSwitcher(contacts: sampleContacts, activeContact: "林知夏"))
        topBar.layoutIfNeeded()
        XCTAssertEqual(topBar.bounds.height, 38, accuracy: 0.5, "内联切人条必须严格保持 38pt 零跳高")
        let chipTitles = walkViews(topBar).compactMap { ($0 as? UIButton)?.title(for: .normal) }
        XCTAssertTrue(chipTitles.contains { $0.contains("林知夏") } && chipTitles.contains { $0.contains("苏晚") })

        // 8d. 常驻游戏模式闭环：选候选 -> 自由增删修改 -> 微信绿色发送清空输入框 -> 精准上报原候选与最终实发文本
        let doc1 = UUID()
        vc.simulateDocumentSwitchForTesting(doc1)
        let personID = UUID()
        let liveSnap = GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: 30,
            activeContact: "林知夏",
            activeContacts: sampleContacts,
            activeThread: GoutouLiveThreadPayload(
                contactName: "林知夏",
                personID: personID.uuidString,
                messages: [GoutouChatClipboardMessage(role: .other, text: "今晚去哪吃呀")],
                replies: ["行呀，今晚老地方见"],
                replyOptions: [GoutouAgentReplyOption(tag: "稳接", text: "行呀，今晚老地方见", expectedReaction: "")],
                analysis: "轻松定地点",
                repliesFingerprint: "fp-30",
                candidateIDs: ["cand_abc12345"],
                intimacyScore: 68,
                stage: "暧昧",
                stopLossLevel: 0
            ),
            companionState: "ok",
            companionDetail: "RapidOCR 在线",
            llmConfigured: true
        )
        vc.applyLiveInboxSnapshotForTesting(liveSnap, userInitiatedSwitch: true, capturedDocumentID: doc1, now: Date())
        XCTAssertEqual(vc.currentSmartRepliesForTesting, ["行呀，今晚老地方见"])

        var reported: [(contact: String, candID: String, orig: String, final: String, trigger: String)] = []
        vc.onSentFeedbackReportedForTesting = { reported.append(($0, $1, $2, $3, $4)) }

        vc.triggerSmartReplySelectForTesting("行呀，今晚老地方见")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.candidateID, "cand_abc12345")
        XCTAssertEqual(vc.currentAdoptedDraftForTesting?.originalCandidate, "行呀，今晚老地方见")

        // 用户自由修改草稿后点微信绿色发送清空输入框
        vc.hostDraftOverrideForTesting = "行，今晚7点老地方见，我先占座"
        vc.textDidChange(nil)
        vc.triggerHostSendClearForTesting()
        XCTAssertEqual(reported.count, 1, "点微信绿色发送清空输入框时应触发一次实发回流上报")
        XCTAssertEqual(reported.first?.contact, "林知夏")
        XCTAssertEqual(reported.first?.candID, "cand_abc12345")
        XCTAssertEqual(reported.first?.orig, "行呀，今晚老地方见")
        XCTAssertEqual(reported.first?.final, "行，今晚7点老地方见，我先占座")
        XCTAssertEqual(reported.first?.trigger, "host_send_detected")
    }

    /// 回归 9（v5.0.18 Phase 3）：236pt 同高 2×4 极简军师菜单（切对象/换语气/问军师/局势/切排/识屏/皮肤/更多）零跳高与子页切换。
    @MainActor
    func testV5018ZeroJumpStrategistQuickMenuAndSubPages() throws {
        let menu = WeTypeQuickMenuView(frame: CGRect(x: 0, y: 0, width: 390, height: 198))
        var actions: [String] = []
        menu.onAction = { act in
            switch act {
            case .openContactSwitcher: actions.append("switch")
            case .regenerateWithTone(let t): actions.append("tone:\(t)")
            case .openPrivateAsk: actions.append("ask")
            case .insertProbeQuestion(let q): actions.append("probe:\(q)")
            case .cycleInputMode: actions.append("cycleMode")
            default: break
            }
        }
        menu.render(
            activeModeTag: 0,
            skinName: "微信极简",
            shortcutScanEnabled: true,
            contactName: "林知夏",
            isBrainOnline: true,
            intimacyScore: 68,
            stage: "暧昧",
            stopLossLevel: 0,
            analysis: "互动升温，适合轻邀约",
            probeQuestion: "你平时下班一般几点能撤",
            hardConstraints: ["不吃辣"]
        )
        menu.layoutIfNeeded()
        func walk(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(walk) }
        let mainLabels = walk(menu).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(mainLabels.contains { $0.contains("切对象") } && mainLabels.contains { $0.contains("换语气") } && mainLabels.contains { $0.contains("问军师") } && mainLabels.contains { $0.contains("局势") })

        // 切到换语气子页：显示 4 个直白语气按钮
        menu.switchSubPageForTesting(.tonePicker)
        menu.layoutIfNeeded()
        let toneLabels = walk(menu).compactMap { ($0 as? UILabel)?.text }
        XCTAssertTrue(toneLabels.contains("极简自然") && toneLabels.contains("轻趣推拉") && toneLabels.contains("稳重克制") && toneLabels.contains("润色当前草稿"))

        // 切到局势只读卡：展示硬雷区 + 可一键上屏的顺嘴问题
        menu.switchSubPageForTesting(.statusCard)
        menu.layoutIfNeeded()
        let statusLabels = walk(menu).compactMap { ($0 as? UILabel)?.text }
        let statusButtons = walk(menu).compactMap { $0 as? UIButton }
        XCTAssertTrue(statusLabels.contains { $0.contains("不吃辣") }, "局势卡应展示硬雷区提醒")
        let probeBtn = statusButtons.first { ($0.title(for: .normal) ?? "").contains("你平时下班一般几点能撤") }
        XCTAssertNotNil(probeBtn, "局势卡应展示一键可点的顺嘴了解问题")
        probeBtn?.sendActions(for: .touchUpInside)
        XCTAssertEqual(actions, ["probe:你平时下班一般几点能撤"])
    }
}
