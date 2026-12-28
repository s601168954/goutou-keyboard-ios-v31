import Foundation
import UIKit

/// 狗头军师 iOS 键盘。纯系统控件 + Auto Layout，不联网、不读剪贴板。
///
/// 两种布局：
/// - 英文 26 键（原有实现，行为不变）
/// - 中文九键（对标 Android 稳定版布局；候选来自 GoutouPinyinTable，输入状态在 NineKeyInputEngine）
@objc private protocol GoutouDynamicURLOpener {
    @objc(openURL:options:completionHandler:)
    func goutou_openURL(_ url: URL, options: [String: Any], completionHandler: ((Bool) -> Void)?)
}

final class KeyboardViewController: UIInputViewController {

    // MARK: - 英文 26 键（照 iOS 系统键盘排）

    private enum EnglishPage { case letters, numbers, symbols }

    private let englishKeyHeight: CGFloat = 44
    private let englishSpacing: CGFloat = 6
    private let englishHeight: CGFloat = 252
    private weak var englishContainer: UIView?
    private var heightConstraint: NSLayoutConstraint?

    private var englishPage: EnglishPage = .letters
    private var shiftOn = false

    private let englishLetterRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private let englishNumberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "￥", "&", "@", "\""],
    ]
    private let englishSymbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "·"],
    ]
    private let englishPunctuationRow = [".", ",", "?", "!", "'"]

    // MARK: - 布局模式（新增）

    private enum Mode: String {
        case chineseNineKey
        case chineseFullPinyin
        case englishQWERTY
    }

    private enum WeTypeOverlay: Equatable {
        case none
        case candidates
        case symbols
        case numbers
        case clipboard
        case emoji
        case quickMenu
        case deluxeHub
    }

    private static let modeStorageKey = "goutou.keyboard.mode"
    private static let lastChineseModeKey = "goutou.keyboard.lastChineseMode"
    /// 恒定低高度零跳动设计（适配 iOS 26 圆角键盘容器）：
    /// 空闲 / 拼字 / 智能回复统一固定为 38pt 顶栏 + 190pt 键区 = 228pt，打字与选词全程零上下抖动！
    /// 军师工作台 296pt，经典全屏军师面板保持 302pt 兼容 GoutouPanelTests。
    private let weTypeIdleHeight: CGFloat = 228
    private let weTypeComposingHeight: CGFloat = 228
    private let weTypeSmartHeight: CGFloat = 228
    private let deluxeHubHeight: CGFloat = 332
    private let mentorPanelHeight: CGFloat = 302
    private var nineKeyHeight: CGFloat { weTypeIdleHeight }

    private let bridgeWatcher = GoutouSmartBridgeWatcher()

    private var mode: Mode = .chineseNineKey
    private var lastChineseMode: Mode = .chineseNineKey
    private var page: NineKeyPage = .nineKey
    private let nineKeyEngine = NineKeyInputEngine()
    private let fullPinyinEngine = FullPinyinInputEngine()
    private weak var weTypeTopBar: WeTypeTopBarView?
    private weak var contentAreaView: UIView?
    private weak var nineKeyView: NineKeyKeyboardView?
    private weak var fullKeyboardView: FullPinyinKeyboardView?
    private weak var candidateGridView: WeTypeCandidateGridView?
    private weak var symbolPanelView: WeTypeSymbolPanelView?
    private weak var numberPadView: WeTypeNumberPadView?
    private weak var clipboardPanelView: WeTypeClipboardPanelView?
    private weak var emojiPickerView: EmojiPickerView?
    private weak var quickMenuView: WeTypeQuickMenuView?
    private weak var deluxeHubView: GoutouDeluxeHubView?
    private var activeOverlay: WeTypeOverlay = .none
    private var isEmojiVisible = false
    private var keyboardPrefs: GoutouKeyboardPrefs = .load()
    private var activeSmartReplies: [String] = []
    private var activeReplyOptions: [GoutouAgentReplyOption] = []
    private var activeSmartPersonName: String?
    private var activeSmartHeadline: String = ""
    private var activeSmartSubtext: String = ""
    private var activeSmartGuides: [String] = []
    private var activeSmartFollowUps: [String] = []
    private var activeRewriteDraft: String = ""
    private var activeRewriteReplies: [String] = []
    private var activeSimulationReport: GoutouAdversarialSimulation?
    private var activeAgentMissions: [GoutouAgentMission] = GoutouAgentMissionStore.load()
    private var activeTimingAdvice: String = ""
    private var toneDNA: GoutouToneDNA = GoutouToneDNA.load()
    private var activeReminders: [GoutouMemoryReminder] = []
    private var activeInvestmentBadge: String?
    private var activeInvestmentCalibration: String = ""
    private var activeStrategicIntentTitle: String?
    private var activeStrategicIntentInstruction: String?
    private var activeLovePlaybook: GoutouLovePlaybook?
    private var bridgePersonID: UUID?
    private var bridgeMemories: [String] = []
    private var smartRequestID = UUID()
    private var lastTextChangeSyncTime: CFTimeInterval = 0

    private var currentPersonName: String {
        activeSmartPersonName ?? profiles.first(where: { $0.id == activeProfileID })?.name ?? "默认对象"
    }

    private var currentMemories: [String] {
        activeSmartPersonName == nil ? memory.map(\.content) : bridgeMemories
    }

    private var currentScore: Int {
        activeLovePlaybook?.intimacyScore ?? 0
    }

    private var scoreOwner: UUID? {
        activeSmartPersonName == nil ? activeProfileID : bridgePersonID
    }

    private func applyPlaybook(_ plan: GoutouLovePlaybook) {
        guard GoutouContactNameSanitizer.clean(plan.personName) == GoutouContactNameSanitizer.clean(currentPersonName) || plan.personName == currentPersonName else { return }
        activeLovePlaybook = plan
        if let id = scoreOwner {
            GoutouContactScores.save(plan.intimacyScore, fingerprint: plan.sourceFingerprint, for: id)
        }
    }

    // 更换联系人时不能沿用前一人的回复、聊天或仍在请求中的估分。
    private func switchSmartContact(name: String?, id: UUID?) {
        smartRequestID = UUID()
        smartStripTask?.cancel()
        smartStripTask = nil
        deluxeLoading = false
        deluxeBanner = nil
        activeSmartPersonName = name
        bridgePersonID = id
        bridgeMemories = []
        activeSmartReplies = []
        activeReplyOptions = []
        activeSmartHeadline = ""
        activeSmartSubtext = ""
        activeSmartGuides = []
        activeSmartFollowUps = []
        activeRewriteReplies = []
        activeSimulationReport = nil
        activeReminders = []
        activeInvestmentBadge = nil
        activeInvestmentCalibration = ""
        activeTimingAdvice = ""
        activeStrategicIntentTitle = nil
        activeStrategicIntentInstruction = nil
        pendingBurstQueue = []
        draftLengthBeforeRewrite = 0
        recognizedChat = RecognizedChatSession()
        activeLovePlaybook = nil
        if let owner = scoreOwner, let score = GoutouContactScores.read(for: owner) {
            var baseline = GoutouLovePlaybookEngine.localBaseline(
                personName: currentPersonName, memories: currentMemories, warmthScore: score
            )
            baseline.sourceFingerprint = GoutouContactScores.readFingerprint(for: owner)
            activeLovePlaybook = baseline
        }
    }

    private var customSkills: [GoutouCustomSkill] = GoutouSkillStudioStore.load()
    /// 真人短句拆条连发队列（发完第 1 泡后，第 2/3 泡自动挂在顶栏，一点即上屏）
    private var pendingBurstQueue: [String] = []
    private var deluxeLoading: Bool = false
    private var deluxeBanner: String?
    private var smartStripTask: URLSessionTask?
    private var draftLengthBeforeRewrite: Int = 0
    private var hasUnreadSmartReply = false
    /// 微信输入法同款「选词后即时上下文联想」（上屏一个词后顶栏自动浮出后续高概率词，点一下连打成句）
    private var activeAssociations: [String] = []

    // MARK: - 军师面板状态（新增）

    private weak var mentorPanel: GoutouPanelView?
    private var segments: [GoutouSegment] = []
    private var memory: [PersonMemory] = []
    /// 自动归纳完之后给一句提示
    private var memoryNote: String?
    /// 上一次分析的记忆筛选结果（调试用，不进主界面）
    private var lastMemorySelection: MemorySelectionResult?
    /// 6.9 记忆管理页：筛选 / 搜索词 / 正在看的那条 / 编辑草稿。
    /// 全部按 `activeProfileID` 来算——换人物就重置，绝不跨人物复用。
    private var memoryFilter: MemoryListFilter = .all
    private var memoryQuery = ""
    private var memoryDetailID: UUID?
    private var memoryEditDraft: MemoryEditDraft?
    /// 正在等二次确认的删除（删了就找不回来，所以要确认）
    private var memoryPendingDeleteID: UUID?
    /// 全部人物档案 + 当前是谁（第六阶段：一人一份上下文/记忆/总结）
    private var profiles: [GoutouPersonProfile] = []
    private var activeProfileID: UUID = GoutouProfileStore.activeProfile().id
    private var panelState: GoutouPanelState = .empty(banner: nil)
    /// 识别聊天：预览 → 使用 → 取消使用 的状态机（纯内存，不持久化，阶段 8 不接 AI）
    private var recognizedChat = RecognizedChatSession()
    /// 阶段 12E：共享聊天是否有更新（独立状态，不和 AI 分析状态混在一起）。
    private var sharedChatUpdate = SharedChatUpdateState.idle
    /// 键盘当前已经预览过或使用过的共享聊天指纹：用来判断「是不是同一份聊天」。
    private var knownSharedChatFingerprint: String?
    private var automaticChatNotice: String?
    /// 阶段 9：识别聊天分析的状态机 + 在途请求（只有用户点「分析这段聊天」才会赋值）
    private var recognizedChatAnalysis = RecognizedChatAnalysisSession()
    private var recognizedChatTask: URLSessionTask?
    /// 上一次成功的结果（失败时也留着，结果区不会空掉）
    private var lastResult: GoutouResult?
    private var panelTask: URLSessionTask?
    private var isPanelVisible = false
    private var config: GoutouConfig? = GoutouConfig.load()
    private var skillText: String = ""

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardPrefs = GoutouKeyboardPrefs.load()
        applyKeyboardPrefs(keyboardPrefs, rebuildIfSkinChanged: false)
        let stored = UserDefaults.standard.string(forKey: KeyboardViewController.modeStorageKey)
        mode = Mode(rawValue: stored ?? "") ?? .chineseNineKey
        if let savedCn = UserDefaults.standard.string(forKey: KeyboardViewController.lastChineseModeKey),
           let cnMode = Mode(rawValue: savedCn), cnMode != .englishQWERTY {
            lastChineseMode = cnMode
        } else if mode != .englishQWERTY {
            lastChineseMode = mode
        }
        skillText = KeyboardViewController.loadSkillText()
        // 词库 400KB 左右，提前读进来，别等到第一次按键时卡一下，并挂接 30 万 Pro 词库支持长句多字连打。
        GoutouPinyinTable.shared.loadIfNeeded()
        GoutouPinyinTable.shared.externalExactLookup = { GoutouLexiconPro.shared.exactWords(forPinyin: $0) }
        GoutouPinyinTable.shared.externalPrefixLookup = { GoutouLexiconPro.shared.prefixWords(forPinyin: $0, limit: $1) }
        GoutouPinyinTable.shared.externalNextWordLookup = { GoutouLexiconPro.shared.nextWordPredictions(after: $0, limit: $1) }
        GoutouPinyinTable.shared.externalFuzzyVariants = { [weak self] py in
            (self?.keyboardPrefs.fuzzyPinyinEnabled ?? true) ? GoutouLexiconPro.fuzzyVariants(of: py) : []
        }
        GoutouPinyinTable.shared.externalUserBoostLookup = { py, cands in
            GoutouUserFrequencyStore.shared.boostCandidates(forPinyin: py, candidates: cands)
        }
        // 上次没清掉的上下文接着用（退出面板、键盘被回收都不会丢）
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        rebuildKeyboard()
    }

    /// 军师人格：直接把仓库里那份 SKILL.md 打进键盘 bundle，两边共用同一份口径。
    private static func loadSkillText() -> String {
        guard
            let url = Bundle.main.url(forResource: "GoutouSkill", withExtension: "md"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text
    }

    /// 切布局：清掉 view 上的一切重建，避免两种布局互相残留。
    private func rebuildKeyboard() {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }
        for constraint in view.constraints {
            view.removeConstraint(constraint)
        }
        weTypeTopBar = nil
        contentAreaView = nil
        nineKeyView = nil
        fullKeyboardView = nil
        englishContainer = nil
        candidateGridView = nil
        symbolPanelView = nil
        numberPadView = nil
        clipboardPanelView = nil
        emojiPickerView = nil
        quickMenuView = nil
        deluxeHubView = nil
        mentorPanel = nil
        heightConstraint = nil
        nineKeyEngine.clear()
        fullPinyinEngine.clear()
        page = .nineKey
        activeOverlay = .none
        isEmojiVisible = false

        view.backgroundColor = GoutouTheme.background
        view.clipsToBounds = true
        buildWeTypeShell()

        if isPanelVisible {
            showMentorPanel()
        } else {
            updateReturnKeyTitle()
            refreshTopBarAndComposing()
        }
    }

    // MARK: - 搭建界面

    private func buildLayout() {
        for subview in view.subviews {
            subview.removeFromSuperview()
        }
        for constraint in view.constraints {
            view.removeConstraint(constraint)
        }
        view.backgroundColor = GoutouTheme.englishBackground

        let root = UIStackView()
        root.axis = .vertical
        root.spacing = englishSpacing
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        englishContainer = root

        root.addArrangedSubview(makeEnglishTopBar())

        switch englishPage {
        case .letters:
            root.addArrangedSubview(makeEnglishRow(englishLetterRows[0], letters: true))
            root.addArrangedSubview(makeEnglishRow(englishLetterRows[1], letters: true))
            root.addArrangedSubview(makeEnglishLetterBottomKeysRow())
        case .numbers:
            for row in englishNumberRows {
                root.addArrangedSubview(makeEnglishRow(row, letters: false))
            }
            root.addArrangedSubview(makeEnglishPunctuationKeysRow(backTitle: "#+="))
        case .symbols:
            for row in englishSymbolRows {
                root.addArrangedSubview(makeEnglishRow(row, letters: false))
            }
            root.addArrangedSubview(makeEnglishPunctuationKeysRow(backTitle: "123"))
        }
        root.addArrangedSubview(makeEnglishBottomRow())

        let panel = GoutouPanelView()
        panel.delegate = self
        panel.isHidden = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        mentorPanel = panel

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: englishSpacing),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -englishSpacing),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -7),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let height = view.heightAnchor.constraint(equalToConstant: isPanelVisible ? nineKeyHeight : englishHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
    }

    private func makeEnglishTopBar() -> UIView {
        let bar = UIView()
        bar.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let title = UILabel()
        title.text = englishPage == .letters ? "English" : (englishPage == .numbers ? "数字" : "符号")
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = GoutouTheme.secondary
        title.translatesAutoresizingMaskIntoConstraints = false

        let mentor = NineKeyButton(type: .system)
        mentor.setTitle("🐶 军师", for: .normal)
        mentor.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        mentor.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        mentor.accessibilityLabel = "打开狗头军师面板"
        mentor.addTarget(self, action: #selector(handleOpenMentorFromEnglish), for: .touchUpInside)
        mentor.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(title)
        bar.addSubview(mentor)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            mentor.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            mentor.widthAnchor.constraint(equalToConstant: 74),
            mentor.topAnchor.constraint(equalTo: bar.topAnchor, constant: 3),
            mentor.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -3),
        ])
        return bar
    }

    @objc private func handleOpenMentorFromEnglish() {
        showMentorPanel()
    }

    /// 一行键：按权重分宽度（权重和不要求等于 1，内部按比例算）。
    private func makeEnglishRow(_ keys: [String], letters: Bool) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill
        for key in keys {
            let title = letters ? (shiftOn ? key.uppercased() : key.lowercased()) : key
            row.addArrangedSubview(makeEnglishKey(
                title: title,
                action: letters ? #selector(handleLetter(_:)) : #selector(handleLiteral(_:))
            ))
        }
        applyWeights(row, weights: Array(repeating: 1, count: keys.count))
        return row
    }

    /// 字母页第三行：⇧ + zxcvbnm + ⌫
    private func makeEnglishLetterBottomKeysRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let shift = makeEnglishKey(
            title: shiftOn ? "⬆︎" : "⇧",
            action: #selector(handleShift),
            background: shiftOn ? GoutouTheme.englishKey : GoutouTheme.englishFunctionKey
        )
        shift.accessibilityLabel = shiftOn ? "关闭大写" : "大写"
        row.addArrangedSubview(shift)

        for key in englishLetterRows[2] {
            let title = shiftOn ? key.uppercased() : key.lowercased()
            row.addArrangedSubview(makeEnglishKey(title: title, action: #selector(handleLetter(_:))))
        }

        let delete = makeEnglishKey(
            title: "⌫",
            action: #selector(handleDelete),
            background: GoutouTheme.englishFunctionKey
        )
        delete.accessibilityLabel = "删除"
        row.addArrangedSubview(delete)

        applyWeights(row, weights: [1.5] + Array(repeating: 1, count: englishLetterRows[2].count) + [1.5])
        return row
    }

    /// 数字/符号页第三行：#+= 或 123 + 标点 + ⌫
    private func makeEnglishPunctuationKeysRow(backTitle: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let back = makeEnglishKey(
            title: backTitle,
            action: #selector(handleSwitchEnglishPage),
            fontSize: 15,
            background: GoutouTheme.englishFunctionKey
        )
        back.accessibilityLabel = backTitle == "123" ? "回到数字页" : "切换到更多符号"
        row.addArrangedSubview(back)

        for key in englishPunctuationRow {
            row.addArrangedSubview(makeEnglishKey(title: key, action: #selector(handleLiteral(_:))))
        }

        let delete = makeEnglishKey(
            title: "⌫",
            action: #selector(handleDelete),
            background: GoutouTheme.englishFunctionKey
        )
        delete.accessibilityLabel = "删除"
        row.addArrangedSubview(delete)

        applyWeights(row, weights: [1.5] + Array(repeating: 1, count: englishPunctuationRow.count) + [1.5])
        return row
    }

    /// 底行：123/ABC + 🌐 + 中 + 空格 + 换行（和系统键盘一样）。
    private func makeEnglishBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = englishSpacing
        row.distribution = .fill
        row.alignment = .fill

        let pageTitle = englishPage == .letters ? "123" : "ABC"
        let pageKey = makeEnglishKey(
            title: pageTitle,
            action: #selector(handleToggleEnglishPage),
            fontSize: 16,
            background: GoutouTheme.englishFunctionKey
        )
        pageKey.accessibilityLabel = pageTitle == "123" ? "数字和符号" : "回到字母"
        row.addArrangedSubview(pageKey)

        if needsInputModeSwitchKey {
            let globe = makeEnglishKey(
                title: "🌐",
                action: #selector(handleNextKeyboard),
                fontSize: 18,
                background: GoutouTheme.englishFunctionKey
            )
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            row.addArrangedSubview(globe)
        }

        row.addArrangedSubview(makeEnglishKey(
            title: "中",
            action: #selector(handleSwitchToChinese),
            fontSize: 16,
            background: GoutouTheme.englishFunctionKey
        ))
        row.addArrangedSubview(makeEnglishKey(title: "空格", action: #selector(handleSpace), fontSize: 15))
        row.addArrangedSubview(makeEnglishKey(
            title: "换行",
            action: #selector(handleReturn),
            fontSize: 15,
            background: GoutouTheme.englishFunctionKey
        ))

        var weights: [CGFloat] = [1.5]
        if needsInputModeSwitchKey { weights.append(1.5) }
        weights.append(contentsOf: [1.5, 5, 1.5])
        applyWeights(row, weights: weights)
        return row
    }

    /// 按行内权重把宽度分下去（用一个 layout guide 扣掉间距，避免和 spacing 打架）。
    private func applyWeights(_ row: UIStackView, weights: [CGFloat]) {
        let views = row.arrangedSubviews
        guard !views.isEmpty, views.count == weights.count else { return }
        let total = weights.reduce(0, +)
        guard total > 0 else { return }

        let guide = UILayoutGuide()
        row.addLayoutGuide(guide)
        guide.leadingAnchor.constraint(equalTo: row.leadingAnchor).isActive = true
        guide.widthAnchor.constraint(
            equalTo: row.widthAnchor,
            constant: -englishSpacing * CGFloat(views.count - 1)
        ).isActive = true
        for subview in views {
            guard let index = views.firstIndex(of: subview) else { continue }
            subview.widthAnchor.constraint(
                equalTo: guide.widthAnchor,
                multiplier: weights[index] / total
            ).isActive = true
        }
    }

    private func makeEnglishKey(
        title: String,
        action: Selector,
        fontSize: CGFloat = 22,
        background: UIColor = GoutouTheme.englishKey
    ) -> NineKeyButton {
        let key = NineKeyButton(type: .system)
        key.setTitle(title, for: .normal)
        key.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .regular)
        key.applyKeycapStyle(background: background, cornerRadius: 5.5)
        key.pressedColor = GoutouTheme.englishKeyPressed
        key.addTarget(self, action: action, for: .touchUpInside)
        key.heightAnchor.constraint(equalToConstant: englishKeyHeight).isActive = true
        return key
    }

    // MARK: - 按键动作

    @objc private func handleLetter(_ sender: UIButton) {
        guard let text = sender.title(for: .normal) else { return }
        textDocumentProxy.insertText(text)
        if shiftOn {
            // 和系统键盘一样：大写只作用一个字母
            shiftOn = false
            buildLayout()
        }
    }

    /// 数字页 / 符号页的字符键：按下就上屏。
    @objc private func handleLiteral(_ sender: UIButton) {
        guard let text = sender.title(for: .normal) else { return }
        textDocumentProxy.insertText(text)
    }

    @objc private func handleShift() {
        shiftOn.toggle()
        buildLayout()
    }

    /// 字母页的「123」/ 数字页的「ABC」：字母页 ↔ 数字页。
    @objc private func handleToggleEnglishPage() {
        englishPage = englishPage == .letters ? .numbers : .letters
        buildLayout()
    }

    /// 数字页的「#+=」/ 符号页的「123」：数字页 ↔ 符号页。
    @objc private func handleSwitchEnglishPage() {
        englishPage = englishPage == .numbers ? .symbols : .numbers
        buildLayout()
    }

    @objc private func handleSpace() {
        textDocumentProxy.insertText(" ")
    }

    @objc private func handleDelete() {
        textDocumentProxy.deleteBackward()
    }

    @objc private func handleReturn() {
        textDocumentProxy.insertText("\n")
    }

    @objc private func handleNextKeyboard() {
        advanceToNextInputMode()
    }

    // MARK: - 微信输入法一体化键盘骨架（44pt 顶栏 + 258pt 主键盘/抽屉区 = 302pt）

    private func buildWeTypeShell() {
        let topBar = WeTypeTopBarView()
        topBar.delegate = self
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        let contentArea = UIView()
        contentArea.backgroundColor = GoutouTheme.background
        contentArea.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentArea)

        // 主键盘区：按当前模式挂载九宫格 / 26 键全拼 / 英文 26 键
        switch mode {
        case .chineseNineKey:
            let kb = NineKeyKeyboardView(showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            nineKeyView = kb
        case .chineseFullPinyin:
            let kb = FullPinyinKeyboardView(isChineseMode: true, showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.keyPopupEnabled = keyboardPrefs.keyPopupEnabled
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            fullKeyboardView = kb
        case .englishQWERTY:
            let kb = FullPinyinKeyboardView(isChineseMode: false, showsGlobeKey: needsInputModeSwitchKey)
            kb.delegate = self
            kb.keyPopupEnabled = keyboardPrefs.keyPopupEnabled
            kb.translatesAutoresizingMaskIntoConstraints = false
            contentArea.addSubview(kb)
            pinEdges(kb, to: contentArea)
            fullKeyboardView = kb
        }

        // 微信输入法同款抽屉面板矩阵（复用同一个 contentArea，顶栏始终保持连贯）
        let candGrid = WeTypeCandidateGridView()
        candGrid.isHidden = true
        candGrid.onSelect = { [weak self] word in
            self?.commitExpandedCandidate(word)
        }
        candGrid.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        candGrid.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(candGrid)
        pinEdges(candGrid, to: contentArea)

        let symPanel = WeTypeSymbolPanelView()
        symPanel.isHidden = true
        symPanel.onInsert = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
        }
        symPanel.onDelete = { [weak self] in
            self?.textDocumentProxy.deleteBackward()
        }
        symPanel.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        symPanel.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(symPanel)
        pinEdges(symPanel, to: contentArea)

        let numPad = WeTypeNumberPadView()
        numPad.isHidden = true
        numPad.onInsert = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
        }
        numPad.onDelete = { [weak self] in
            self?.textDocumentProxy.deleteBackward()
        }
        numPad.onReturn = { [weak self] in
            self?.textDocumentProxy.insertText("\n")
        }
        numPad.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        numPad.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(numPad)
        pinEdges(numPad, to: contentArea)

        let clipPanel = WeTypeClipboardPanelView()
        clipPanel.isHidden = true
        clipPanel.onInsert = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
            self?.setOverlay(.none)
        }
        clipPanel.onAnalyzeAsNext = { [weak self] text in
            self?.setOverlay(.none)
            self?.runQuickNextSentence(overrideText: text)
        }
        clipPanel.onClose = { [weak self] in
            self?.setOverlay(.none)
        }
        clipPanel.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(clipPanel)
        pinEdges(clipPanel, to: contentArea)

        let emoji = EmojiPickerView()
        emoji.delegate = self
        emoji.isHidden = true
        emoji.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(emoji)
        pinEdges(emoji, to: contentArea)

        let quickMenu = WeTypeQuickMenuView()
        quickMenu.isHidden = true
        quickMenu.onAction = { [weak self] action in
            self?.handleQuickMenuAction(action)
        }
        quickMenu.translatesAutoresizingMaskIntoConstraints = false
        contentArea.addSubview(quickMenu)
        pinEdges(quickMenu, to: contentArea)

        let deluxeHub = GoutouDeluxeHubView()
        deluxeHub.isHidden = true
        deluxeHub.onAction = { [weak self] action in
            self?.handleDeluxeHubAction(action)
        }
        deluxeHub.translatesAutoresizingMaskIntoConstraints = false
        // 工作台独占键盘区域，避免顶栏和正文同时显示同一组回复。
        view.addSubview(deluxeHub)
        pinEdges(deluxeHub, to: view)

        // 全屏军师分析 / 人物记忆面板（保持原 302pt 完整兼容）
        let panel = GoutouPanelView()
        panel.delegate = self
        panel.isHidden = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),

            contentArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentArea.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            contentArea.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let height = view.heightAnchor.constraint(equalToConstant: weTypeIdleHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height

        weTypeTopBar = topBar
        contentAreaView = contentArea
        candidateGridView = candGrid
        symbolPanelView = symPanel
        numberPadView = numPad
        clipboardPanelView = clipPanel
        emojiPickerView = emoji
        quickMenuView = quickMenu
        deluxeHubView = deluxeHub
        mentorPanel = panel
    }

    private func pinEdges(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    // MARK: - 军师面板（完整保留原有功能）

    private func showMentorPanel() {
        isPanelVisible = true
        setOverlay(.none)
        heightConstraint?.constant = mentorPanelHeight
        weTypeTopBar?.isHidden = true
        contentAreaView?.isHidden = true
        mentorPanel?.isHidden = false
        mentorPanel?.resetScreen()
        syncFromSmartBridge(allowPasteboard: hasFullAccess)
        checkForSharedChatUpdate()
        refreshPanel()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateReturnKeyTitle()
        if hasFullAccess, let clip = UIPasteboard.general.string, !GoutouSmartBridge.isTextTransfer(clip) {
            WeTypeClipboardHistory.record(clip)
        }
        if keyboardPrefs.smartBarAutoDetect {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
            startBridgeWatcher()
        }
        guard isPanelVisible else { return }
        checkForSharedChatUpdate()
        refreshPanel()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        bridgeWatcher.stop()
    }

    deinit {
        bridgeWatcher.stop()
    }

    private func startBridgeWatcher() {
        guard hasFullAccess else { return }
        bridgeWatcher.start(
            onSmartBridgeChange: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect else { return }
                self.syncFromSmartBridge(allowPasteboard: true)
            },
            onPlainClipboardChange: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect, !self.isPanelVisible else { return }
                self.hasUnreadSmartReply = true
                self.refreshTopBarAndComposing()
            },
            onPeriodicGroupCheck: { [weak self] in
                guard let self, self.keyboardPrefs.smartBarAutoDetect else { return }
                self.syncFromSmartBridge(allowPasteboard: false)
            }
        )
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateReturnKeyTitle()
        // 打字过程中绝不在主线程频繁扫 App Group 磁盘 JSON，节流 1.5s 保持 120Hz 流畅
        guard keyboardPrefs.smartBarAutoDetect,
              nineKeyEngine.digits.isEmpty,
              fullPinyinEngine.isEmpty else { return }
        let now = CACurrentMediaTime()
        guard now - lastTextChangeSyncTime >= 1.5 else { return }
        lastTextChangeSyncTime = now
        syncFromSmartBridge(allowPasteboard: false)
    }

    private func hideMentorPanel() {
        isPanelVisible = false
        panelTask?.cancel()
        panelTask = nil
        recognizedChatTask?.cancel()
        recognizedChatTask = nil
        recognizedChatAnalysis.cancelInFlight()
        mentorPanel?.isHidden = true
        weTypeTopBar?.isHidden = false
        contentAreaView?.isHidden = false
        heightConstraint?.constant = weTypeIdleHeight
        refreshTopBarAndComposing()
    }

    /// 换人物时把记忆管理页的状态清干净，免得看到上一个人的筛选结果
    private func resetMemoryBrowser() {
        memoryFilter = .all
        memoryQuery = ""
        memoryDetailID = nil
        memoryEditDraft = nil
        memoryPendingDeleteID = nil
    }

    private func refreshPanel() {
        // 记忆管理页要连归档的一起看，所以这里单独从 Repository 读一份完整的（很便宜）
        let now = Date()
        let allMemories = GoutouMemoryRepository.getMemories(personID: activeProfileID, includeArchived: true)
        mentorPanel?.render(GoutouPanelSnapshot(
            state: panelState,
            segments: segments,
            memory: memory,
            profiles: profiles,
            activeProfileID: activeProfileID,
            lastResult: lastResult,
            configSummary: config?.summary ?? "",
            memoryNote: memoryNote,
            memoryItems: MemoryManagement.items(
                personID: activeProfileID,
                memories: allMemories,
                filter: memoryFilter,
                query: memoryQuery,
                now: now
            ),
            memoryCounts: MemoryManagement.counts(personID: activeProfileID, memories: allMemories, now: now),
            memoryFilter: memoryFilter,
            memoryQuery: memoryQuery,
            memoryKeywords: MemoryManagement.quickKeywords(personID: activeProfileID, memories: allMemories),
            memoryDetail: memoryDetailID.flatMap {
                MemoryManagement.detail(id: $0, personID: activeProfileID, memories: allMemories, now: now)
            },
            memoryEditDraft: memoryEditDraft,
            memoryPendingDeleteID: memoryPendingDeleteID,
            sharedChat: recognizedChat.preview,
            automaticChatNotice: automaticChatNotice,
            sharedChatError: recognizedChat.errorMessage,
            activeRecognizedChat: recognizedChat.active,
            pendingSharedChat: sharedChatUpdate.pending,
            recognizedChatAnalysis: recognizedChatAnalysis.state
        ))
    }

    /// 给用户看的一句话；技术原文留给「查看详情」。
    private static func friendlyFailureSummary(_ error: GoutouAIError) -> String {
        switch error {
        case .badJSON, .badURL:
            return "分析失败，返回格式异常"
        case .reasoningOnly:
            return "分析失败：模型只回了思考，没有正文"
        case .timeout:
            return "分析失败：等太久了（超时）"
        case .network:
            return "分析失败：网络没通"
        case .http:
            return "分析失败：接口返回了错误"
        case .empty:
            return "分析失败：接口没给内容"
        case .notConfigured:
            return "还没配置 AI 接口"
        case .truncated:
            return "分析失败：模型输出被截断"
        }
    }

    /// 重新读一遍档案总表（改过档案之后调一次）。
    private func refreshProfiles() {
        let book = GoutouProfileStore.loadBook()
        let changed = activeProfileID != book.activeProfileID || profiles.isEmpty
        profiles = book.profiles
        activeProfileID = book.activeProfileID
        if changed { switchSmartContact(name: nil, id: nil) }
    }

    /// 切到另一个人物：上下文/记忆/上次总结整组换掉。
    private func selectProfile(id: UUID) {
        GoutouProfileStore.select(id: id)
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        resetMemoryBrowser()
        panelTask?.cancel()
        panelTask = nil
        if let summary = GoutouProfileStore.activeProfile().summary {
            let restored = GoutouResult(headline: summary.headline, replies: summary.replies)
            lastResult = restored
            panelState = .ready(restored)
        } else {
            lastResult = nil
            panelState = .empty(banner: nil)
        }
        refreshPanel()
    }

    private func createProfile() {
        let profile = GoutouProfileStore.create(name: "人物 \(profiles.count + 1)")
        refreshProfiles()
        segments = []
        memory = []
        resetMemoryBrowser()
        lastResult = nil
        panelState = .empty(banner: "已新建「\(profile.name)」——把名字复制过来点「✏️ 改名」")
        refreshPanel()
    }

    private func deleteProfile(id: UUID) {
        GoutouProfileStore.delete(id: id)
        refreshProfiles()
        segments = GoutouSegmentStore.load()
        memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
        resetMemoryBrowser()
        if let summary = GoutouProfileStore.activeProfile().summary {
            let restored = GoutouResult(headline: summary.headline, replies: summary.replies)
            lastResult = restored
            panelState = .ready(restored)
        } else {
            lastResult = nil
            panelState = .empty(banner: nil)
        }
        refreshPanel()
    }

    /// 没有 App Group，没法在键盘里打字输入名字：拿剪贴板第一行当名字。
    private func renameProfile(id: UUID) {
        guard let text = clipboardText() else {
            panelState = .needsFullAccess("剪贴板里没读到内容。先把名字复制好再来改名（没开「允许完全访问」时读剪贴板会失败）。")
            refreshPanel()
            return
        }
        let firstLine = text.split(separator: "\n").first.map(String.init) ?? text
        let name = String(firstLine.trimmed.prefix(20))
        guard !name.isEmpty else {
            panelState = .empty(banner: "剪贴板第一行是空的")
            refreshPanel()
            return
        }
        GoutouProfileStore.rename(id: id, to: name)
        refreshProfiles()
        panelState = .empty(banner: "已改名为「\(name)」")
        refreshPanel()
    }

    /// 分析成功之后，把这次总结记在当前人物名下（切回来还能看到）。
    private func saveSummary(_ result: GoutouResult) {
        GoutouProfileStore.updateProfile(id: activeProfileID) { profile in
            profile.summary = GoutouSavedSummary(headline: result.headline, replies: result.replies, savedAt: Date())
        }
        refreshProfiles()
    }

    private func clipboardText() -> String? {
        let text = UIPasteboard.general.string?.trimmed
        guard let text, !text.isEmpty, !GoutouSmartBridge.isTextTransfer(text),
              !text.hasPrefix(GoutouConfig.marker) else { return nil }
        return text
    }

    /// 剪贴板第一行（记忆管理的搜索词 / 替换内容都只用第一行）
    private func clipboardFirstLine() -> String? {
        guard let text = clipboardText() else { return nil }
        let first = text.split(separator: "\n").first.map(String.init) ?? text
        let value = first.trimmed
        return value.isEmpty ? nil : value
    }

    /// 背景优先读草稿（你在聊天框里打的那句），读不到再退到剪贴板。
    private func draftText() -> String? {
        let text = textDocumentProxy.documentContextBeforeInput?.trimmed
        return (text?.isEmpty ?? true) ? nil : text
    }

    private func addSegment(_ speaker: GoutouSpeaker) {
        let content = speaker == .background ? (draftText() ?? clipboardText()) : clipboardText()
        guard let text = content, !text.isEmpty else {
            panelState = .needsFullAccess(speaker == .background
                ? "草稿和剪贴板都没读到内容。要么先打一句背景，要么复制一段再点。没开「允许完全访问」时读剪贴板会失败。"
                : "剪贴板里没读到内容。要么剪贴板是空的，要么没开「允许完全访问」。")
            refreshPanel()
            return
        }
        segments.append(GoutouSegment(speaker: speaker, text: text))
        GoutouSegmentStore.save(segments)
        panelState = .empty(banner: nil)
        refreshPanel()
    }

    /// 长期档案：把剪贴板里的一段文字当成一条记忆存下来。
    private func importMemoryFromClipboard() {
        guard let text = clipboardText() else {
            panelState = .needsFullAccess("剪贴板里没读到内容。先把「她生日 3 月 5 日」这类内容复制好，再点导入。没开「允许完全访问」时读剪贴板会失败。")
            refreshPanel()
            return
        }
        do {
            _ = try GoutouMemoryRepository.addMemory(content: text, personID: activeProfileID, sourceType: .manual)
            memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
            panelState = .empty(banner: "已记下第 \(memory.count) 条，下次分析会带上")
        } catch {
            panelState = .empty(banner: "这条没记住（内容为空或人物不存在）")
        }
        refreshPanel()
    }

    private func importConfigFromClipboard() {
        guard let text = UIPasteboard.general.string else {
            panelState = .needsFullAccess("剪贴板里没读到内容。要么先在 App 里点「复制配置」，要么没开「允许完全访问」。")
            refreshPanel()
            return
        }
        guard let parsed = GoutouConfig.parse(importText: text) else {
            panelState = .empty(banner: "剪贴板里不是配置文本（第一行应该是 \(GoutouConfig.marker)）")
            refreshPanel()
            return
        }
        parsed.save()
        config = parsed
        panelState = .empty(banner: "已导入：\(parsed.summary)")
        refreshPanel()
    }

    // MARK: - 识别聊天分析（阶段 9）

    /// 作废在途请求并清掉这份聊天已有的分析：读取新聊天、取消使用、取消分析都走这里。
    private func dropRecognizedChatAnalysis() {
        recognizedChatTask?.cancel()
        recognizedChatTask = nil
        recognizedChatAnalysis.invalidate()
    }

    /// FINAL: opening the dog entry reads validated local data and adopts new content.
    /// No analysis request can originate here; failures preserve the existing context.
    private func checkForSharedChatUpdate() {
        guard hasFullAccess else {
            // App Group 读不到就别假装发现了更新（自动检查与网络 AI 的完全访问不是一回事，这里只按能否读容器判断）
            sharedChatUpdate = .idle
            return
        }
        let previousTask = recognizedChatTask
        let loaded = SharedChatAutoLoader.load(read: { try SharedChatStore().read() },
            chat: &recognizedChat, analysis: &recognizedChatAnalysis,
            cancelPrevious: { previousTask?.cancel() })
        switch loaded {
        case .adopted(let count):
            recognizedChatTask = nil
            automaticChatNotice = "已自动载入最新聊天 · \(count) 条"
            sharedChatUpdate = .upToDate
        case .unchanged:
            automaticChatNotice = recognizedChat.active.map { "当前聊天 · \($0.messageCount) 条" }
        case .failed:
            break
        }
    }

    /// 用户主动点「分析这段聊天」才会走到这里。
    ///
    /// 准入判断全在状态机里（完全访问 / 配置 / 人格 / 有没有 Active Context / 是不是正在跑），
    /// 这里只负责把 Prompt 拼好交给现有 AI 网络层，再按代际号把结果写回去。
    /// 不碰 `segments` / `lastResult` / 记忆链路，也不插输入框。
    private func startRecognizedChatAnalysis() {
        let start = recognizedChatAnalysis.begin(
            hasFullAccess: hasFullAccess,
            config: config,
            skillAvailable: !skillText.isEmpty,
            context: recognizedChat.active
        )
        guard case .started(let generation) = start else {
            // .alreadyRunning 不会改状态；其它情况状态机已经写好了失败原因。
            refreshPanel()
            return
        }

        guard let activeContext = recognizedChat.active,
              let userMessage = RecognizedChatPrompt.userMessage(messages: activeContext.messages) else {
            recognizedChatAnalysis.complete(generation: generation, result: .failure(.noActiveContext))
            refreshPanel()
            return
        }
        guard let config = config else {
            recognizedChatAnalysis.complete(generation: generation, result: .failure(.notConfigured))
            refreshPanel()
            return
        }


        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: userMessage, maxDocs: 2)
        let enrichedSkill = routed.promptBlock.isEmpty ? skillText : "\(skillText)\n\n\(routed.promptBlock)"

        recognizedChatTask = GoutouAIClient.analyzeChat(
            config: config,
            systemPrompt: RecognizedChatPrompt.systemPrompt(skill: enrichedSkill),
            userMessage: userMessage
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // 代际号对不上（用户已经读了别的聊天 / 取消使用 / 收起面板）就一个字都不写。
                guard self.recognizedChatAnalysis.generation == generation else { return }
                self.recognizedChatTask = nil
                switch result {
                case .success(let fields):
                    // 宽容拆出来的字段在这里做阶段 10 的严格归一化：恰好 3 条、非空、去重、长度上限。
                    self.recognizedChatAnalysis.complete(
                        generation: generation,
                        result: RecognizedChatResult.normalized(fields)
                    )
                case .failure(let error):
                    self.recognizedChatAnalysis.complete(generation: generation, result: .failure(.ai(error)))
                }
                self.refreshPanel()
            }
        }
        refreshPanel()
    }

    private func startAnalysis() {
        guard !segments.isEmpty else {
            panelState = .empty(banner: "先加至少一段上下文（点 👤对方 / 🙋我）")
            refreshPanel()
            return
        }
        guard let config = config, config.isReady else {
            panelState = .needsConfig
            refreshPanel()
            return
        }
        guard !skillText.isEmpty else {
            panelState = .failed(
                summary: "分析失败：军师人格没打进包",
                detail: "GoutouSkill.md 不在 Keyboard Extension 的 bundle 里，需要重新构建一次。"
            )
            refreshPanel()
            return
        }

        panelTask?.cancel()
        panelState = .loading
        refreshPanel()

        let rawJoined = segments.map(\.text).joined(separator: "\n")
        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: rawJoined, maxDocs: 2)
        let enrichedSkill = routed.promptBlock.isEmpty ? skillText : "\(skillText)\n\n\(routed.promptBlock)"
        let systemPrompt = GoutouPrompt.systemPrompt(skill: enrichedSkill)
        // 只把「和这次聊天最相关」的 Top-K 发给模型；筛选出任何问题就退回少量高重要度记忆
        let selection = MemorySelector.select(
            personID: activeProfileID,
            chat: segments,
            task: .current,
            memories: memory
        )
        let chosen = (selection.items.isEmpty && !memory.isEmpty)
            ? MemorySelector.fallback(personID: activeProfileID, memories: memory).items
            : selection.items
        lastMemorySelection = selection
        // 近期状态标一下，免得模型把它当永久事实
        let memoryLines = chosen.map { $0.category.isStable ? $0.content : "（近期）\($0.content)" }
        let userMessage = GoutouPrompt.userMessage(
            segments: segments,
            memory: memoryLines,
            extraRequirement: GoutouPrompt.replyRequirement
        )
        let analysisPersonID = activeProfileID
        let analysisSegments = segments
        let analysisSessionID = UUID()
        panelTask = GoutouAIClient.analyze(
            config: config,
            systemPrompt: systemPrompt,
            userMessage: userMessage
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.panelTask = nil
                switch result {
                case .success(let value):
                    self.lastResult = value
                    self.panelState = .ready(value)
                    self.saveSummary(value)
                    self.refreshPanel()
                    // 主分析成功之后才去归纳记忆（失败路径根本不走这里）
                    self.runMemoryExtraction(
                        personID: analysisPersonID,
                        segments: analysisSegments,
                        sessionID: analysisSessionID
                    )
                case .failure(let error):
                    self.panelState = .failed(
                        summary: KeyboardViewController.friendlyFailureSummary(error),
                        detail: error.message
                    )
                }
                self.refreshPanel()
            }
        }
    }

    // MARK: - 自动归纳记忆（第六阶段补：最近聊天 → 人物记忆）

    /// 主分析成功后才调用；任何一步失败都**不改记忆**。
    private func runMemoryExtraction(personID: UUID, segments: [GoutouSegment], sessionID: UUID) {
        guard let config = config, config.isReady, !segments.isEmpty else { return }
        memoryNote = "正在归纳这次聊天…"
        refreshPanel()
        GoutouMemoryExtractor.extract(config: config, existing: memory, segments: segments) { [weak self] candidates in
            DispatchQueue.main.async {
                guard let self = self else { return }
                // 解析失败 / 请求失败 → 记忆一个字都不动
                guard let candidates = candidates else {
                    self.memoryNote = nil
                    self.refreshPanel()
                    return
                }
                self.commitMemory(candidates, personID: personID, sessionID: sessionID, messageCount: segments.count)
            }
        }
    }

    /// 事务提交：再次确认还是这个人，再算新数组，最后一次性写回。
    private func commitMemory(
        _ candidates: [GoutouMemoryCandidate],
        personID: UUID,
        sessionID: UUID,
        messageCount: Int
    ) {
        guard personID == activeProfileID else {
            memoryNote = nil
            refreshPanel()
            return
        }
        let existing = GoutouMemoryRepository.getMemories(personID: personID, includeArchived: true)
        let applied = GoutouMemoryApplier.apply(
            candidates,
            to: existing,
            personID: personID,
            sessionID: sessionID,
            messageRange: messageCount > 0 ? 1...messageCount : nil
        )
        guard applied.changed > 0 else {
            memoryNote = "这次没有新的可记内容"
            refreshPanel()
            runMemoryMaintenanceIfNeeded(personID: personID)
            return
        }
        do {
            try GoutouMemoryRepository.replaceMemories(applied.items, personID: personID)
            memory = GoutouMemoryRepository.getMemories(personID: personID)
            memoryNote = "已从本次聊天更新 \(applied.changed) 条记忆"
            refreshPanel()
            runMemoryMaintenanceIfNeeded(personID: personID)
            return
        } catch {
            // 落盘失败：界面上的记忆保持原样，不做假承诺
            memoryNote = "记忆没写进去（人物不存在），这次不算"
        }
        refreshPanel()
    }

    /// 6.8 轻量整理：合并近义记忆、归档过期的近期状态。
    ///
    /// 全在本地算（不联网、不花 Token、没有 Timer）：每次分析成功只累加计数，
    /// 达到阈值（条数 / 次数的任一）且距上次整理够久，才真正整理一次。
    private func runMemoryMaintenanceIfNeeded(personID: UUID) {
        guard personID == activeProfileID else { return }
        guard let plan = MemoryMaintenance.noteAnalysisAndMaybeRun(personID: personID) else { return }
        memory = GoutouMemoryRepository.getMemories(personID: personID)
        lastMemorySelection = nil
        if plan.mergedGroupCount > 0 || plan.archivedCount > 0 {
            memoryNote = "顺手整理了记忆：合并 \(plan.mergedGroupCount) 组、归档 \(plan.archivedCount) 条"
        }
        refreshPanel()
    }

    private func refreshNineKeyView() {
        let state = nineKeyEngine.weTypeState(limit: 28)
        nineKeyView?.render(
            digits: nineKeyEngine.digitsDisplay,
            pinyinHint: state.pinyinDisplay,
            candidates: state.candidates,
            page: page,
            syllableOptions: state.syllableOptions,
            lockedSyllable: nineKeyEngine.lockedSyllable,
            lockedSyllables: nineKeyEngine.lockedSyllables
        )
        refreshTopBarAndComposing()
    }

    /// 把正在拼的拼音按首候选上屏，并顺手学习个人用字习惯。
    private func flushComposing() {
        let digitsBefore = nineKeyEngine.digits
        let pyBefore = nineKeyEngine.weTypeState(limit: 28).pinyinDisplay.replacingOccurrences(of: "'", with: "")
        if let text = nineKeyEngine.flushWeTypeText() {
            if !digitsBefore.isEmpty {
                GoutouUserFrequencyStore.shared.recordCommit(pinyin: pyBefore, word: text, extraKey: "d:\(digitsBefore)")
            }
            textDocumentProxy.insertText(text)
        }
        refreshNineKeyView()
    }

    /// 微信输入法九宫格按键分发。
    private func handleNineKeyAction(_ action: NineKeyAction) {
        switch action {
        case .digit(let key):
            activeAssociations = []
            nineKeyEngine.appendDigit(key)
            refreshNineKeyView()

        case .boundary:
            activeAssociations = []
            nineKeyEngine.toggleBoundaryAtEnd()
            refreshNineKeyView()

        case .selectSyllable(let syllable):
            activeAssociations = []
            nineKeyEngine.toggleLockedSyllable(syllable)
            refreshNineKeyView()

        case .zero, .space:
            activeAssociations = []
            if nineKeyEngine.digits.isEmpty {
                textDocumentProxy.insertText(" ")
            } else {
                flushComposing()
            }

        case .literal(let text):
            activeAssociations = []
            flushComposing()
            textDocumentProxy.insertText(text)

        case .candidate(let word):
            commitExpandedCandidate(word)

        case .delete:
            activeAssociations = []
            if !nineKeyEngine.deleteBackward() {
                textDocumentProxy.deleteBackward()
            }
            refreshNineKeyView()

        case .clear:
            activeAssociations = []
            nineKeyEngine.clear()
            refreshNineKeyView()

        case .openMentor:
            showMentorPanel()

        case .showLetters:
            setOverlay(.none)

        case .showNumbers:
            flushComposing()
            setOverlay(activeOverlay == .numbers ? .none : .numbers)

        case .showSymbols:
            flushComposing()
            setOverlay(activeOverlay == .symbols ? .none : .symbols)

        case .toggleMode:
            flushComposing()
            lastChineseMode = .chineseNineKey
            UserDefaults.standard.set(lastChineseMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
            switchToMode(.englishQWERTY)

        case .newline:
            activeAssociations = []
            flushComposing()
            textDocumentProxy.insertText("\n")

        case .returnKey:
            flushComposing()
            captureOutgoingSentenceIfEligible()
            textDocumentProxy.insertText("\n")

        case .nextKeyboard:
            advanceToNextInputMode()

        case .moveCursor(let offset):
            flushComposing()
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
    }

    private func switchToMode(_ newMode: Mode) {
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: KeyboardViewController.modeStorageKey)
        if newMode != .englishQWERTY {
            lastChineseMode = newMode
            UserDefaults.standard.set(newMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
        }
        rebuildKeyboard()
    }

    @objc private func handleSwitchToChinese() {
        switchToMode(.chineseNineKey)
    }
}

// MARK: - 九键键盘回调

extension KeyboardViewController: NineKeyKeyboardViewDelegate {
    func nineKeyKeyboardView(_ view: NineKeyKeyboardView, didTrigger action: NineKeyAction) {
        handleNineKeyAction(action)
    }
}

// MARK: - 军师面板回调

extension KeyboardViewController: GoutouPanelViewDelegate {
    func goutouPanel(_ panel: GoutouPanelView, didTrigger action: GoutouPanelAction) {
        switch action {
        case .back:
            hideMentorPanel()

        case .readAppGroupProbe:
            guard hasFullAccess else {
                panel.showAppGroupDiagnostic("App Group：请先开启键盘「允许完全访问」，再读取测试。")
                break
            }
            do {
                let probe = try AppGroupDiagnostics().readProbe()
                panel.showAppGroupDiagnostic("主 App → 输入法通信成功\n写入时间：\(probe.timestamp)\n固定测试值：\(probe.value)")
            } catch {
                panel.showAppGroupDiagnostic("App Group：\(error.localizedDescription)")
            }

        case .readRecognizedChat:
            // 重新读取＝先作废旧预览和旧的活动上下文，再读文件（读失败也不会留下旧聊天当上下文）。
            dropRecognizedChatAnalysis()
            if hasFullAccess {
                recognizedChat.read { try SharedChatStore().read() }
            } else {
                recognizedChat.invalidate(withError: "没有开启键盘完全访问。请到设置开启「允许完全访问」后重试。")
            }
            // 刚读到的这份就是键盘「已经知道」的聊天的了：不再提示发现新聊天
            if let preview = recognizedChat.preview {
                knownSharedChatFingerprint = SharedChatUpdateDetector.fingerprint(of: preview)
                sharedChatUpdate = .upToDate
            }
            refreshPanel()
            panel.showSharedChatPreview()

        case .useLatestSharedChat:
            // 用户明确点了才动：先取消在跑的旧 AI 请求、作废旧分析（analysis / tone / replies），
            // 再把 Active 换成最新这份。**不**调用 AI。
            guard let pending = sharedChatUpdate.pending else { break }
            dropRecognizedChatAnalysis()
            recognizedChat.adoptActive(pending.snapshot)
            knownSharedChatFingerprint = pending.fingerprint
            sharedChatUpdate = .upToDate
            refreshPanel()

        case .useRecognizedChat:
            // 只改本地状态：不读文件、不写人物记忆、不发任何网络请求（阶段 9 才接 AI）。
            recognizedChat.usePreview()
            refreshPanel()

        case .cancelRecognizedChatUse:
            // 只取消使用：预览仍在，共享聊天文件不动；这份聊天已有的分析也一起作废。
            recognizedChat.cancelUse()
            dropRecognizedChatAnalysis()
            refreshPanel()

        case .analyzeRecognizedChat:
            // 阶段 9 唯一会发网络请求的分支。
            startRecognizedChatAnalysis()

        case .cancelRecognizedChatAnalysis:
            dropRecognizedChatAnalysis()
            refreshPanel()

        case .insertRecognizedReply(let reply):
            // 阶段 11：只有「当前结果里逐字有这一条」才把原文插进输入框。
            // 不重新分析、不清草稿、不加空格 / 换行、不模拟回车、不发送、不写记忆、不落盘。
            let proxy = textDocumentProxy
            RecognizedReplyInsert.perform(reply, from: recognizedChatAnalysis) { proxy.insertText($0) }

        case .importConfig:
            importConfigFromClipboard()

        case .clearConfig:
            GoutouConfig.clear()
            config = nil
            panelState = .empty(banner: "配置已清空")
            refreshPanel()

        case .addSegment(let speaker):
            addSegment(speaker)

        case .deleteSegment(let index):
            guard segments.indices.contains(index) else { break }
            segments.remove(at: index)
            GoutouSegmentStore.save(segments)
            panelState = .empty(banner: "已删掉第 \(index + 1) 段，可以重新分析")
            refreshPanel()

        case .importMemory:
            importMemoryFromClipboard()

        case .setMemoryFilter(let filter):
            memoryFilter = filter
            refreshPanel()

        case .setMemoryQuery(let query):
            memoryQuery = query.trimmed
            refreshPanel()

        case .searchMemoryFromClipboard:
            guard let word = clipboardFirstLine() else {
                panelState = .needsFullAccess("剪贴板里没读到内容。先把要搜的词复制好再点「📋 取词」（没开「允许完全访问」时读剪贴板会失败）。")
                refreshPanel()
                break
            }
            memoryQuery = word
            memoryDetailID = nil
            memoryEditDraft = nil
            refreshPanel()

        case .openMemory(let id):
            memoryDetailID = id
            memoryEditDraft = nil
            refreshPanel()

        case .closeMemoryDetail:
            memoryDetailID = nil
            memoryEditDraft = nil
            memoryPendingDeleteID = nil
            refreshPanel()

        case .requestDeleteMemory(let id):
            memoryPendingDeleteID = id
            refreshPanel()

        case .cancelDeleteMemory:
            memoryPendingDeleteID = nil
            refreshPanel()

        case .confirmDeleteMemory(let id):
            memoryPendingDeleteID = nil
            // 删完就没这条了，先把详情收起来再刷新，免得渲染一个不存在的 id
            memoryDetailID = nil
            memoryEditDraft = nil
            performMemoryAction(.delete(id), successNote: "已删掉这条记忆")

        case .archiveMemory(let id):
            performMemoryAction(.archive(id), successNote: "已归档（不参与分析，随时可以恢复）")

        case .unarchiveMemory(let id):
            performMemoryAction(.unarchive(id), successNote: "已恢复，重新参与分析")

        case .confirmMemory(let id):
            performMemoryAction(.confirm(id), successNote: "已确认仍然有效，权重恢复")

        case .beginMemoryEdit(let id):
            guard let target = GoutouMemoryRepository.getMemory(id: id, personID: activeProfileID) else { break }
            memoryDetailID = id
            memoryEditDraft = MemoryEditDraft(memory: target)
            refreshPanel()

        case .cancelMemoryEdit:
            memoryEditDraft = nil
            refreshPanel()

        case .cycleMemoryCategory:
            memoryEditDraft?.nextCategory()
            refreshPanel()

        case .cycleMemoryImportance:
            memoryEditDraft?.nextImportance()
            refreshPanel()

        case .useClipboardForMemoryContent:
            guard var draft = memoryEditDraft else { break }
            guard let word = clipboardFirstLine() else {
                panelState = .needsFullAccess("剪贴板里没读到内容。先把新内容复制好再点「用剪贴板第一行替换内容」（没开「允许完全访问」时读剪贴板会失败）。")
                refreshPanel()
                break
            }
            draft.content = word
            memoryEditDraft = draft
            refreshPanel()

        case .saveMemoryEdit(let id):
            guard let draft = memoryEditDraft else { break }
            memoryEditDraft = nil
            performMemoryAction(
                .update(id: id, content: draft.content, category: draft.category, importance: draft.importance),
                successNote: "已保存这条记忆"
            )

        case .selectProfile(let id):
            selectProfile(id: id)

        case .createProfile:
            createProfile()

        case .deleteProfile(let id):
            deleteProfile(id: id)

        case .renameProfile(let id):
            renameProfile(id: id)

        case .analyze:
            startAnalysis()

        case .cancel:
            panelTask?.cancel()
            panelTask = nil
            panelState = .empty(banner: "已取消")
            refreshPanel()

        case .clearSegments:
            segments = []
            GoutouSegmentStore.clear()
            panelState = .empty(banner: nil)
            refreshPanel()

        case .copyFullAccessSteps:
            UIPasteboard.general.string = GoutouPanelView.fullAccessSteps
            panelState = .empty(banner: "已复制。照着走一遍：\(GoutouPanelView.fullAccessSteps)")
            refreshPanel()

        case .insertReply(let text):
            textDocumentProxy.insertText(text)
            hideMentorPanel()
        }
    }

    /// 记忆管理的写操作：一律走 Repository（personID 校验在那一层），
    /// 失败就一个字都不改，并且提示用的是人话。
    private func performMemoryAction(_ action: MemoryManagement.Action, successNote: String) {
        do {
            _ = try MemoryManagement.apply(action, personID: activeProfileID)
            memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
            memoryNote = successNote
        } catch MemoryRepositoryError.personMismatch {
            memoryNote = "这条记忆不属于当前人物，已拒绝"
        } catch MemoryRepositoryError.emptyContent {
            memoryNote = "内容不能为空"
        } catch {
            memoryNote = "这次没改成（记忆可能已经不在了）"
        }
        // 记忆变了：上一轮的筛选结果和缓存都不能再复用
        lastMemorySelection = nil
        refreshPanel()
    }
}

// MARK: - v3.1 微信输入法一体化顶栏、抽屉矩阵、26 键全拼与智能桥接

extension KeyboardViewController {

    private func updateReturnKeyTitle() {
        let title: String
        switch textDocumentProxy.returnKeyType {
        case .send: title = "发送"
        case .search: title = "搜索"
        case .go: title = "前往"
        case .done: title = "完成"
        case .next: title = "下一项"
        case .join: title = "加入"
        case .route: title = "路线"
        default: title = (mode == .englishQWERTY) ? "return" : "换行"
        }
        nineKeyView?.setReturnTitle(title)
        fullKeyboardView?.setReturnTitle(title)
        numberPadView?.setReturnTitle(title)
    }

    private func applyKeyboardPrefs(_ prefs: GoutouKeyboardPrefs, rebuildIfSkinChanged: Bool) {
        let skinChanged = GoutouTheme.activeSkin != prefs.skin
        keyboardPrefs = prefs
        prefs.save()
        GoutouTheme.activeSkin = prefs.skin
        GoutouHaptics.isEnabled = prefs.hapticsEnabled
        fullKeyboardView?.keyPopupEnabled = prefs.keyPopupEnabled
        if skinChanged && rebuildIfSkinChanged {
            rebuildKeyboard()
        } else {
            weTypeTopBar?.refreshTheme()
        }
    }

    private func enrichWithProLexicon(pinyin: String, baseCandidates: [String]) -> [String] {
        // 30 万 Pro 词库精确/前缀/模糊音已在 GoutouPinyinTable 联合网格内核一次融合，
        // 这里仅做 O(k) 自定义快捷短语前置（避免每次按键重复 6 次 mmap 二分拖慢帧率）
        guard !keyboardPrefs.customPhrases.isEmpty else { return baseCandidates }
        let clean = pinyin.lowercased().filter { $0 >= "a" && $0 <= "z" }
        guard !clean.isEmpty else { return baseCandidates }

        var customHits: [String] = []
        for phrase in keyboardPrefs.customPhrases where phrase.shortcut == clean && !phrase.text.isEmpty {
            customHits.append(phrase.text)
        }
        guard !customHits.isEmpty else { return baseCandidates }

        var merged = customHits
        var seen = Set(customHits)
        for w in baseCandidates where !w.isEmpty && !seen.contains(w) && merged.count < 32 {
            seen.insert(w)
            merged.append(w)
        }
        return merged
    }

    private func currentComposingInfo() -> (pinyin: String, candidates: [String])? {
        switch mode {
        case .chineseNineKey:
            guard !nineKeyEngine.digits.isEmpty else { return nil }
            let state = nineKeyEngine.weTypeState(limit: 28)
            let enriched = enrichWithProLexicon(pinyin: state.pinyinDisplay, baseCandidates: state.candidates)
            return (state.pinyinDisplay, enriched)
        case .chineseFullPinyin:
            guard !fullPinyinEngine.isEmpty else { return nil }
            let enriched = enrichWithProLexicon(pinyin: fullPinyinEngine.letters, baseCandidates: fullPinyinEngine.candidates)
            return (fullPinyinEngine.composingDisplay, enriched)
        case .englishQWERTY:
            return nil
        }
    }

    private func updateKeyboardHeight(for height: CGFloat) {
        guard !isPanelVisible else { return }
        let target = activeOverlay == .deluxeHub ? deluxeHubHeight : height
        if heightConstraint?.constant != target {
            heightConstraint?.constant = target
        }
    }

    private func refreshTopBarAndComposing() {
        if let comp = currentComposingInfo() {
            updateKeyboardHeight(for: weTypeComposingHeight)
            weTypeTopBar?.render(.composing(
                pinyin: comp.pinyin,
                candidates: comp.candidates,
                expanded: activeOverlay == .candidates
            ))
            if activeOverlay == .candidates {
                candidateGridView?.render(candidates: comp.candidates)
            }
            return
        }

        if activeOverlay == .candidates {
            setOverlay(.none)
        }

        if !pendingBurstQueue.isEmpty {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.smartReplies(
                personName: "再发下句(\(pendingBurstQueue.count))",
                items: pendingBurstQueue,
                isRewrite: false
            ))
        } else if !activeSmartReplies.isEmpty && !keyboardPrefs.autoOpenRepliesAfterScan {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.smartReplies(
                personName: currentPersonName,
                items: activeSmartReplies,
                isRewrite: draftLengthBeforeRewrite > 0,
                intimacyScore: currentScore
            ))
        } else if !activeAssociations.isEmpty && keyboardPrefs.bigramPredictionEnabled {
            updateKeyboardHeight(for: weTypeComposingHeight)
            weTypeTopBar?.render(.composing(
                pinyin: "联想",
                candidates: activeAssociations,
                expanded: false
            ))
        } else {
            updateKeyboardHeight(for: weTypeIdleHeight)
            let name = activeSmartPersonName ?? profiles.first(where: { $0.id == activeProfileID })?.name
            let pb = currentLivePlaybook(forName: name ?? "默认对象")
            let rawDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let isTypingSlash = rawDraft.hasPrefix("/") || rawDraft.hasPrefix("／")
            let directURL: URL? = (keyboardPrefs.shortcutScanEnabled && hasFullAccess && !isTypingSlash)
                ? KeyboardSwiftUILinkHost.shortcutURL(named: keyboardPrefs.shortcutScanName)
                : nil
            weTypeTopBar?.render(.toolbar(
                personName: name,
                hasUnreadSmartReply: hasUnreadSmartReply,
                intimacyBadge: pb.topBarBadgeText,
                stopLossLevel: pb.stopLoss.level,
                directShortcutURL: directURL
            ))
        }
    }

    private func setOverlay(_ overlay: WeTypeOverlay) {
        activeOverlay = overlay
        isEmojiVisible = (overlay == .emoji)

        let showKeyboard = (overlay == .none)
        nineKeyView?.isHidden = !showKeyboard
        fullKeyboardView?.isHidden = !showKeyboard

        candidateGridView?.isHidden = (overlay != .candidates)
        symbolPanelView?.isHidden = (overlay != .symbols)
        numberPadView?.isHidden = (overlay != .numbers)
        clipboardPanelView?.isHidden = (overlay != .clipboard)
        emojiPickerView?.isHidden = (overlay != .emoji)
        quickMenuView?.isHidden = (overlay != .quickMenu)
        deluxeHubView?.isHidden = (overlay != .deluxeHub)
        weTypeTopBar?.isHidden = isPanelVisible || overlay == .deluxeHub

        if overlay == .deluxeHub {
            updateKeyboardHeight(for: deluxeHubHeight)
        } else if !isPanelVisible && currentComposingInfo() == nil {
            updateKeyboardHeight(for: activeSmartReplies.isEmpty ? weTypeIdleHeight : weTypeSmartHeight)
        }

        switch overlay {
        case .candidates:
            if let comp = currentComposingInfo() {
                candidateGridView?.render(candidates: comp.candidates)
            }
        case .clipboard:
            let rawClip = hasFullAccess ? UIPasteboard.general.string : nil
            let clip = (rawClip != nil && !GoutouSmartBridge.isTextTransfer(rawClip!)) ? rawClip : nil
            clipboardPanelView?.reload(currentPasteboard: clip)
        case .quickMenu:
            let tag: Int
            switch mode {
            case .chineseNineKey: tag = 0
            case .chineseFullPinyin: tag = 1
            case .englishQWERTY: tag = 2
            }
            quickMenuView?.render(
                activeModeTag: tag,
                skinName: keyboardPrefs.skin.title,
                shortcutScanEnabled: keyboardPrefs.shortcutScanEnabled
            )
        case .deluxeHub:
            refreshDeluxeHub()
        default:
            break
        }

        if let comp = currentComposingInfo() {
            weTypeTopBar?.render(.composing(
                pinyin: comp.pinyin,
                candidates: comp.candidates,
                expanded: overlay == .candidates
            ))
        }
    }

    private func openDeluxeHub(tab: GoutouDeluxeHubView.Tab) {
        flushComposing()
        flushFullPinyin()
        activeRewriteDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !deluxeLoading { deluxeBanner = nil }
        if activeRewriteDraft.isEmpty {
            activeRewriteReplies = []
            activeSimulationReport = nil
        }
        deluxeHubView?.selectTab(tab)
        setOverlay(.deluxeHub)
    }

    private func refreshDeluxeHub() {
        guard let hub = deluxeHubView else { return }
        let currentName = currentPersonName
        let memTexts = currentMemories
        let currentDraft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !currentDraft.isEmpty {
            activeRewriteDraft = currentDraft
        }
        let guardReport: GoutouPreSendReport? = activeRewriteDraft.isEmpty
            ? nil
            : GoutouPreSendGuard.inspect(
                draft: activeRewriteDraft,
                memories: memTexts,
                intimacy: currentScore
            )
        let localReminders = activeReminders.isEmpty
            ? GoutouMemoryRadar.scanReminders(personName: currentName, memories: memTexts, lastUpdated: Date())
            : activeReminders
        let topics = GoutouMemoryRadar.personalizedTopics(personName: currentName, memories: memTexts)
        let incomingForXRay = recognizedChat.active?.messages.last(where: { $0.role == .other })?.text
            ?? (hasFullAccess ? clipboardText() : nil) ?? ""
        let xrayReport: GoutouXRayReport? = incomingForXRay.isEmpty ? nil : GoutouSubtextXRay.inspect(incomingForXRay)

        let snap = GoutouDeluxeSnapshot(
            personName: currentName,
            profiles: profiles,
            activeProfileID: scoreOwner ?? activeProfileID,
            defaultTone: keyboardPrefs.defaultTone,
            activeMicroPersona: keyboardPrefs.activeMicroPersona,
            activeTargetMBTI: keyboardPrefs.activeTargetMBTI,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled,
            toneDNAMaturity: toneDNA.maturityLevel.level,
            toneDNAEnabled: toneDNA.isEnabled,
            timingAdvice: activeTimingAdvice,
            analysisHeadline: activeSmartHeadline,
            subtext: activeSmartSubtext,
            matchedGuides: activeSmartGuides,
            replies: activeSmartReplies,
            replyOptions: activeReplyOptions,
            followUps: activeSmartFollowUps,
            rewriteDraft: activeRewriteDraft,
            preSendReport: guardReport,
            simulationReport: activeSimulationReport,
            xrayReport: xrayReport,
            investmentBadge: activeInvestmentBadge,
            activeIntentTitle: activeStrategicIntentTitle,
            enabledCustomSkills: customSkills.filter(\.isEnabled),
            lovePlaybook: currentLivePlaybook(forName: currentName),
            activeMissions: activeAgentMissions.filter { !$0.isCompleted },
            rewriteReplies: activeRewriteReplies,
            reminders: localReminders,
            personalizedTopics: topics,
            isLoading: deluxeLoading,
            statusBanner: deluxeBanner,
            shortcutScanEnabled: keyboardPrefs.shortcutScanEnabled && hasFullAccess,
            shortcutScanName: keyboardPrefs.shortcutScanName
        )
        hub.render(snap)
    }

    /// 键盘静默本地口癖自学习（仅在非密码框且用户开启 autoLearnFromKeyboard 时，纯端侧记录真实中文发送句）。
    private func captureOutgoingSentenceIfEligible() {
        guard toneDNA.autoLearnFromKeyboard else { return }
        if textDocumentProxy.isSecureTextEntry == true { return }
        guard let raw = textDocumentProxy.documentContextBeforeInput?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.count >= 4, raw.count <= 60 else { return }
        // 排除纯数字/验证码/网址
        if raw.allSatisfy({ $0.isNumber || $0 == " " || $0 == "-" }) { return }
        if raw.lowercased().contains("http") || raw.contains("@") { return }
        GoutouUserFrequencyStore.shared.recordSentText(raw)
        let added = toneDNA.ingest([GoutouToneDNASample(
            scenario: "微信实发",
            incoming: "",
            userReply: raw,
            source: .keyboardAuto
        )])
        if added > 0 {
            toneDNA.save()
        }
    }

    /// 插入带短句拆条连发能力的智能回复：发第 1 泡，余下泡自动挂顶栏一键连发！
    private func insertSmartBurstReply(_ rawReply: String) {
        let bubbles = GoutouToneDNA.splitIntoBubbles(rawReply, enabled: keyboardPrefs.multiBubbleEnabled)
        guard let first = bubbles.first else { return }
        textDocumentProxy.insertText(first)
        segments.append(GoutouSegment(speaker: .me, text: rawReply.replacingOccurrences(of: "||", with: " ")))
        GoutouSegmentStore.save(segments)
        if bubbles.count >= 2 {
            pendingBurstQueue = Array(bubbles.dropFirst())
        } else {
            pendingBurstQueue = []
        }
        activeSmartReplies = []
        setOverlay(.none)
        refreshTopBarAndComposing()
    }

    private func handleDeluxeHubAction(_ action: GoutouDeluxeAction) {
        switch action {
        case .close:
            setOverlay(.none)

        case .shortcutTapped:
            collapseAfterShortcut()

        case .triggerScanOrAnalyze:
            activeStrategicIntentTitle = nil
            activeStrategicIntentInstruction = nil
            deluxeBanner = nil
            runQuickNextSentence()

        case .triggerPlaybookAI:
            deluxeBanner = "正在分析聊天…"
            runKeyboardLovePlaybookWithAI()

        case .triggerIntent(let title, let instruction):
            activeStrategicIntentTitle = title
            activeStrategicIntentInstruction = instruction
            deluxeBanner = nil
            runQuickNextSentence()

        case .triggerOfflineFallback:
            let source = latestAvailableContext().text
            let offline = GoutouSkillRouter.shared.offlineQuickAssist(for: source)
            activeSmartHeadline = offline.headline
            activeSmartSubtext = "已使用 43 篇离线军师知识库应急生成（零网络延迟）"
            activeSmartGuides = [offline.guideTitle]
            activeTimingAdvice = GoutouPreSendGuard.timingAdvice(forIncoming: source)
            activeSmartReplies = offline.replies
            activeSmartFollowUps = [
                "对方积极：顺势聊细节或给具体时间邀约",
                "对方含糊：轻松带过不追问，留半天观察窗口",
                "对方冷淡：主动收线保边界，把精力留给自己"
            ]
            deluxeBanner = nil
            refreshDeluxeHub()
            refreshTopBarAndComposing()

        case .openClassicMentor:
            showMentorPanel()

        case .insertText(let text, let replaceDraft):
            if replaceDraft && !activeRewriteDraft.isEmpty {
                let count = min(activeRewriteDraft.count, 120)
                for _ in 0..<count {
                    textDocumentProxy.deleteBackward()
                }
                activeRewriteDraft = ""
            }
            textDocumentProxy.insertText(text)
            segments.append(GoutouSegment(speaker: .me, text: text))
            GoutouSegmentStore.save(segments)
            setOverlay(.none)

        case .insertSmartReply(let rawReply):
            insertSmartBurstReply(rawReply)

        case .rewriteWithPersona(let persona):
            var next = keyboardPrefs
            next.activeMicroPersona = persona
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                activeRewriteDraft = draft
            } else if activeRewriteDraft.isEmpty, hasFullAccess, let clip = clipboardText() {
                activeRewriteDraft = String(clip.prefix(120))
            }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "已切换微人设「\(persona)」；打一句草稿即可一键体检并润色"
                refreshDeluxeHub()
                return
            }
            runInlineDraftRewrite(overrideDraft: activeRewriteDraft, overrideTone: persona)

        case .runAdversarialSimulation:
            let draft = (textDocumentProxy.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isEmpty {
                activeRewriteDraft = draft
            }
            guard !activeRewriteDraft.isEmpty else {
                deluxeBanner = "请先在微信输入框打一句准备发的草稿，再点对抗模拟"
                refreshDeluxeHub()
                return
            }
            runKeyboardAdversarialSimulation(draft: activeRewriteDraft)

        case .toggleMultiBubble:
            var next = keyboardPrefs
            next.multiBubbleEnabled.toggle()
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = nil
            refreshDeluxeHub()

        case .toggleToneDNA:
            toneDNA.isEnabled.toggle()
            toneDNA.save()
            deluxeBanner = nil
            refreshDeluxeHub()

        case .selectProfile(let id):
            if id == activeProfileID && activeSmartPersonName != nil {
                switchSmartContact(name: nil, id: nil)
            }
            selectProfile(id: id)
            refreshTopBarAndComposing()
            refreshDeluxeHub()

        case .saveClipboardToMemory:
            guard hasFullAccess, let text = clipboardText() else {
                deluxeBanner = "剪贴板为空或未开启「允许完全访问」"
                refreshDeluxeHub()
                return
            }
            if (try? GoutouMemoryRepository.addMemory(content: text, personID: activeProfileID, sourceType: .manual)) != nil {
                memory = GoutouMemoryRepository.getMemories(personID: activeProfileID)
                deluxeBanner = "已记住「\(String(text.prefix(18)))…」（当前共 \(memory.count) 条记忆）"
            } else {
                deluxeBanner = "保存记忆失败，请重试"
            }
            refreshDeluxeHub()

        case .setDefaultTone(let tone):
            var next = keyboardPrefs
            next.defaultTone = tone
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = "默认语气已设为「\(tone)」"
            refreshDeluxeHub()

        case .setTargetMBTI(let mbti):
            var next = keyboardPrefs
            next.activeTargetMBTI = mbti
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            deluxeBanner = nil
            refreshDeluxeHub()
        }
    }

    private func commitExpandedCandidate(_ word: String) {
        let committedPinyin: String
        let extraDigitKey: String?
        switch mode {
        case .chineseNineKey:
            committedPinyin = nineKeyEngine.weTypeState(limit: 28).pinyinDisplay.replacingOccurrences(of: "'", with: "")
            extraDigitKey = nineKeyEngine.digits.isEmpty ? nil : "d:\(nineKeyEngine.digits)"
        case .chineseFullPinyin:
            committedPinyin = fullPinyinEngine.letters.replacingOccurrences(of: "'", with: "")
            extraDigitKey = nil
        case .englishQWERTY:
            committedPinyin = ""
            extraDigitKey = nil
        }
        GoutouUserFrequencyStore.shared.recordCommit(pinyin: committedPinyin, word: word, extraKey: extraDigitKey)
        textDocumentProxy.insertText(word)
        let wasComposing: Bool
        switch mode {
        case .chineseNineKey:
            wasComposing = !nineKeyEngine.digits.isEmpty
            if wasComposing {
                nineKeyEngine.commitCandidate(word)
            }
            if nineKeyEngine.digits.isEmpty {
                setOverlay(.none)
                activeAssociations = keyboardPrefs.bigramPredictionEnabled
                    ? GoutouLexiconPro.shared.nextWordPredictions(after: word, limit: 10)
                    : []
            } else {
                activeAssociations = []
            }
            refreshNineKeyView()
        case .chineseFullPinyin:
            wasComposing = !fullPinyinEngine.isEmpty
            if wasComposing {
                fullPinyinEngine.commitCandidate(word)
            }
            if fullPinyinEngine.isEmpty {
                setOverlay(.none)
                activeAssociations = keyboardPrefs.bigramPredictionEnabled
                    ? GoutouLexiconPro.shared.nextWordPredictions(after: word, limit: 10)
                    : []
            } else {
                activeAssociations = []
            }
            refreshTopBarAndComposing()
        case .englishQWERTY:
            activeAssociations = []
            setOverlay(.none)
            refreshTopBarAndComposing()
        }
    }

    private func handleQuickMenuAction(_ action: WeTypeQuickMenuAction) {
        switch action {
        case .modeNineKey:
            setOverlay(.none)
            switchToMode(.chineseNineKey)
        case .modeFullPinyin:
            setOverlay(.none)
            switchToMode(.chineseFullPinyin)
        case .modeEnglish:
            setOverlay(.none)
            switchToMode(.englishQWERTY)
        case .openDeluxeHub:
            openDeluxeHub(tab: .strategy)
        case .openMentor:
            showMentorPanel()
        case .toggleShortcutScan:
            var next = keyboardPrefs
            next.shortcutScanEnabled.toggle()
            applyKeyboardPrefs(next, rebuildIfSkinChanged: false)
            let tag: Int
            switch mode {
            case .chineseNineKey: tag = 0
            case .chineseFullPinyin: tag = 1
            case .englishQWERTY: tag = 2
            }
            quickMenuView?.render(
                activeModeTag: tag,
                skinName: keyboardPrefs.skin.title,
                shortcutScanEnabled: keyboardPrefs.shortcutScanEnabled
            )
            let tip = next.shortcutScanEnabled
                ? "已开启：点 ⚡ 将自动收起键盘并唤起快捷指令「\(next.shortcutScanName)」识屏"
                : "已切换为剪贴板/上下文秒算模式（仍可用敲背面无感识屏）"
            weTypeTopBar?.render(.notice(tip))
        case .openClipboard:
            setOverlay(.clipboard)
        case .cycleSkin:
            let all = GoutouKeyboardSkin.allCases
            if let idx = all.firstIndex(of: keyboardPrefs.skin) {
                var nextPrefs = keyboardPrefs
                nextPrefs.skin = all[(idx + 1) % all.count]
                applyKeyboardPrefs(nextPrefs, rebuildIfSkinChanged: true)
            }
        case .close:
            setOverlay(.none)
        }
    }

    /// 静默同步来自 App / 背面轻点 AppIntent 的桥接载荷（皮肤、配置、记忆、下一句回复）。
    private func syncFromSmartBridge(allowPasteboard: Bool) {
        guard let payload = GoutouSmartBridge.readLatest(allowPasteboard: allowPasteboard) else { return }
        guard GoutouSmartBridge.isNewer(payload) else { return }
        GoutouSmartBridge.markConsumed(payload)

        if let prefs = payload.prefs {
            applyKeyboardPrefs(prefs, rebuildIfSkinChanged: true)
        }
        if let cfgSnap = payload.config {
            let newCfg = GoutouConfig(baseURL: cfgSnap.baseURL, model: cfgSnap.model, apiKey: cfgSnap.apiKey)
            if newCfg.isReady && newCfg != config {
                newCfg.save()
                config = newCfg
            }
        }
        let rawPersonName = payload.smartReply?.personName ?? payload.activePersonName
        let personName = rawPersonName.map { GoutouContactNameSanitizer.clean($0) }.flatMap { $0.isEmpty ? rawPersonName : $0 }
        if let personName, !personName.isEmpty {
            if activeSmartPersonName != personName || bridgePersonID != payload.activePersonID {
                switchSmartContact(name: personName, id: payload.activePersonID)
            }
            bridgeMemories = payload.activePersonMemories ?? []
        }
        if let syncedDNA = payload.toneDNA {
            // 合并主 App 训练的语料与键盘自己日常采集的语料，绝不互相覆盖！
            var merged = syncedDNA
            _ = merged.ingest(toneDNA.corpus)
            toneDNA = merged
            toneDNA.save()
        }
        if let syncedReminders = payload.reminders {
            activeReminders = syncedReminders
        }
        if let invBadge = payload.investmentBadge, !invBadge.isEmpty {
            activeInvestmentBadge = invBadge
        }
        if let invCal = payload.investmentCalibration {
            activeInvestmentCalibration = invCal
        }
        if let syncedSkills = payload.customSkills, !syncedSkills.isEmpty {
            customSkills = syncedSkills
            GoutouSkillStudioStore.save(syncedSkills)
        }
        if let syncedMissions = payload.agentMissions {
            activeAgentMissions = syncedMissions
            GoutouAgentMissionStore.save(syncedMissions)
        }
        if payload.smartReply != nil || payload.lovePlaybook != nil {
            smartRequestID = UUID()
            smartStripTask?.cancel()
            deluxeLoading = false
            deluxeBanner = nil
        }
        if var syncedPB = payload.lovePlaybook {
            let cleanedPBName = GoutouContactNameSanitizer.clean(syncedPB.personName)
            if !cleanedPBName.isEmpty { syncedPB.personName = cleanedPBName }
            if syncedPB.personName == personName {
                applyPlaybook(syncedPB)
            }
        }
        if let packet = payload.smartReply, !packet.replies.isEmpty {
            pendingBurstQueue = []
            activeSmartHeadline = packet.analysis
            activeSmartSubtext = packet.subtext ?? packet.tone
            activeSmartGuides = packet.matchedGuides ?? []
            activeSmartFollowUps = packet.followUps ?? []
            activeTimingAdvice = GoutouPreSendGuard.timingAdvice(
                forIncoming: packet.messages.last?.text ?? ""
            )
            let cleanedReplies = sanitizeSmartReplies(packet.replies)
            activeSmartReplies = cleanedReplies.isEmpty ? packet.replies : cleanedReplies
            if let opts = packet.replyOptions, !opts.isEmpty {
                let cleanedOpts = opts.compactMap { opt -> GoutouAgentReplyOption? in
                    let cleanArr = sanitizeSmartReplies([opt.text])
                    guard let cleanText = cleanArr.first else { return nil }
                    return GoutouAgentReplyOption(tag: opt.tag, text: cleanText, expectedReaction: opt.expectedReaction)
                }
                activeReplyOptions = cleanedOpts.isEmpty ? opts : cleanedOpts
            } else {
                activeReplyOptions = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: activeSmartReplies)
            }
            draftLengthBeforeRewrite = 0
            hasUnreadSmartReply = false
            let snapshot = SharedChatSnapshot(messages: packet.messages, updatedAt: packet.generatedAt)
            recognizedChat.adoptActive(snapshot)
            knownSharedChatFingerprint = packet.fingerprint
            // 识屏完成后自动弹出多行全宽回复页，彻底告别顶栏横滑候选词！
            if keyboardPrefs.autoOpenRepliesAfterScan && !isPanelVisible && nineKeyEngine.digits.isEmpty && fullPinyinEngine.isEmpty {
                openDeluxeHub(tab: .strategy)
                return
            }
        }
        if personName != nil || payload.lovePlaybook != nil {
            refreshTopBarAndComposing()
            if activeOverlay == .deluxeHub {
                refreshDeluxeHub()
            }
        }
    }

    private func flushFullPinyin() {
        let pyBefore = fullPinyinEngine.letters.replacingOccurrences(of: "'", with: "")
        if let text = fullPinyinEngine.flushText() {
            if !pyBefore.isEmpty {
                GoutouUserFrequencyStore.shared.recordCommit(pinyin: pyBefore, word: text)
            }
            textDocumentProxy.insertText(text)
        }
        refreshTopBarAndComposing()
    }

    /// 唤起快捷指令「狗头识屏」截取全屏聊天 → 识别完毕后键盘顶栏自动浮出下一句！
    /// 注意（iOS 18 / iOS 26 适配）：
    /// 1. 必须先在键盘存活时调用 3 参 `openURL:options:completionHandler:`（1 参 `openURL:` 在 iOS 18+ 已失效）；
    /// 2. 绝不能在唤起 URL 前先 `dismissKeyboard()`，否则扩展 Responder Chain 提前断开导致无反应！
    private func triggerAutoCollapseShortcutScan() {
        guard hasFullAccess else {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice("请先在设置→键盘→狗头军师打开「允许完全访问」"))
            return
        }
        let name = keyboardPrefs.shortcutScanName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = name.isEmpty ? "狗头识屏" : name
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?/")
        guard let encoded = targetName.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "shortcuts://run-shortcut?name=\(encoded)") else {
            runQuickNextSentence()
            return
        }
        updateKeyboardHeight(for: weTypeSmartHeight)
        weTypeTopBar?.render(.loading("正在启动「\(targetName)」识屏…"))
        openExternalURL(url) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if opened {
                    if !self.keyboardPrefs.keepKeyboardOpenOnScan {
                        self.dismissKeyboard()
                    } else if self.activeOverlay == .deluxeHub {
                        self.setOverlay(.none)
                    }
                } else {
                    self.weTypeTopBar?.render(.notice("未能拉起快捷指令，请确认已装「快捷指令」App并开启完全访问"))
                }
            }
        }
    }

    /// iOS 16–26 / ARM64e PAC 安全的 Keyboard Extension 外部 URL 跳转：
    /// 使用 Swift AnyObject 动态 objc_msgSend 调用 3 参 `openURL:options:completionHandler:`，
    /// 彻底杜绝 `unsafeBitCast(IMP)` 在 iPhone 16 Pro (ARM64e PAC) 上触发 SIGSEGV 闪退！
    private func openExternalURL(_ url: URL, completion: @escaping (Bool) -> Void) {
        var responder: UIResponder? = self
        while let current = responder {
            let anyObj: AnyObject = current
            if let openFn = anyObj.goutou_openURL {
                openFn(url, [:], { success in
                    completion(success)
                })
                return
            }
            responder = current.next
        }

        if let extCtx = extensionContext {
            extCtx.open(url) { [weak self] success in
                if success {
                    completion(true)
                } else if let self {
                    self.openExternalURLLegacy(url, completion: completion)
                } else {
                    completion(false)
                }
            }
            return
        }

        openExternalURLLegacy(url, completion: completion)
    }

    private func openExternalURLLegacy(_ url: URL, completion: @escaping (Bool) -> Void) {
        if #available(iOS 18.0, *) {
            completion(false)
            return
        }
        let selector1 = sel_registerName("openURL:")
        var responder: UIResponder? = self
        while let current = responder {
            if current.responds(to: selector1) {
                _ = current.perform(selector1, with: url)
                completion(true)
                return
            }
            responder = current.next
        }
        completion(false)
    }

    private func latestAvailableContext(overrideText: String? = nil) -> (text: String, hasIncoming: Bool) {
        if let text = overrideText?.trimmed, !text.isEmpty {
            return ("对方刚发来：\(text)", true)
        }
        let clip = hasFullAccess ? clipboardText() : nil
        let copiedChat = clip.flatMap { try? GoutouChatClipboardCodec.decode($0) }
        if let messages = copiedChat?.messages ?? recognizedChat.active?.messages, !messages.isEmpty {
            let recent = messages.suffix(12)
            let text = recent.map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
            return (text, recent.contains { $0.role == .other && !$0.text.trimmed.isEmpty })
        }
        if let clip, clip.count <= 800 {
            WeTypeClipboardHistory.record(clip)
            return ("对方刚发来：\(clip)", true)
        }
        if activeSmartPersonName == nil && !segments.isEmpty {
            let recent = segments.suffix(6)
            let text = recent.map { "\($0.speaker.promptLabel)：\($0.text)" }.joined(separator: "\n")
            return (text, recent.contains { $0.speaker == .opponent && !$0.text.trimmed.isEmpty })
        }
        if let draft = textDocumentProxy.documentContextBeforeInput?.trimmed, !draft.isEmpty {
            return ("我正在输入：\(draft)", false)
        }
        return ("", false)
    }

    /// 强力清洗 AI 回复数组：彻底剔除「这三句里我最爱最后一句」「建议发这句」「点评：」等模型旁白元评论，
    /// 保证每条挂到顶栏的胶囊都是 100% 可直接发送给对方的真实微信原话！
    private func sanitizeSmartReplies(_ raw: [String]) -> [String] {
        let metaMarkers = [
            "这三句", "这几句", "最爱最后一句", "最推荐", "推荐发", "建议发", "建议你",
            "第一句", "第二句", "第三句", "最后一句", "点评", "解析：", "思路：", "理由：",
            "为什么这样回", "这句话的好处", "说明："
        ]
        var out: [String] = []
        var seen = Set<String>()
        for item in raw {
            var line = item.trimmingCharacters(in: .whitespacesAndNewlines)
            // 去掉前导序号（如 "1. "、"① "、"回复1："）
            if let r = line.range(of: #"^(?:[1-6][\.\、\)\:]\s*|[①②③④⑤⑥]\s*|回复\s*[1-6]\s*[\:：]\s*)"#, options: .regularExpression) {
                line.removeSubrange(r)
            }
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”「」"))
            guard !line.isEmpty, line.count <= 140 else { continue }
            if metaMarkers.contains(where: { line.contains($0) }) { continue }
            if !seen.contains(line) {
                seen.insert(line)
                out.append(line)
            }
        }
        return out
    }

    /// 顶栏「⚡ 下一句」：
    /// 0. 极速斜杠指令优先：若微信输入框以 `/约 /哄 /拒 /夸 /撩 /怼 /撤 /借` 开头，秒变 3 条神句原地替换！
    /// 1. 检查刚识屏返回的最新桥接结果；
    /// 2. 校验完全访问权限与接口配置（彻底告别微信内莫名「网络失败」）；
    /// 3. 按需挂载 43 篇 `goutoujunshi` 知识库 + 本地人物记忆 + 独立 ephemeral URLSession；
    /// 4. 若断网则自动兜底离线 43 篇锦囊回复。
    private func runQuickNextSentence(overrideText: String? = nil, skipDraftDirectives: Bool = false) {
        if !skipDraftDirectives,
           overrideText == nil,
           let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        if !skipDraftDirectives,
           overrideText == nil,
           let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let slash = GoutouSkillStudioStore.matchCustomSlash(rawDraft, in: customSkills) ?? GoutouSlashCommands.parse(rawDraft) {
            runSlashCommand(slash)
            return
        }
        if !skipDraftDirectives,
           overrideText == nil,
           let payload = GoutouSmartBridge.readLatest(allowPasteboard: hasFullAccess),
           GoutouSmartBridge.isNewer(payload),
           let packet = payload.smartReply,
           !packet.replies.isEmpty {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
            return
        }

        // 先尝试同步一次宿主 App 可能刚保存的新配置
        if config == nil || !(config?.isReady ?? false) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
        }

        guard hasFullAccess else {
            let msg = "未开「允许完全访问」，微信内无法联网：设置→键盘→狗头军师开启"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }

        guard let cfg = config, cfg.isReady else {
            let msg = "请先在狗头军师 App 配好模型接口并点同步"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }

        let context = latestAvailableContext(overrideText: overrideText)
        let contextText = context.text
        guard !contextText.isEmpty else {
            let msg = "请先识屏或复制对方的消息。"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }

        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: contextText, maxDocs: 2)
        activeSmartGuides = routed.titles
        activeTimingAdvice = GoutouPreSendGuard.timingAdvice(forIncoming: contextText)
        let myRecentTexts = (recognizedChat.active?.messages ?? []).filter { $0.role == .me }.map(\.text)
        let liveVoiceBlock = GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: myRecentTexts)
        let dnaBlock = toneDNA.promptInjectionBlock(
            forContext: contextText,
            multiBubbleEnabled: keyboardPrefs.multiBubbleEnabled
        )
        let intimacyBlock = GoutouIntimacyScale.instruction(for: currentScore)
        let personaBlock = GoutouMicroPersonaCatalog.instruction(for: keyboardPrefs.activeMicroPersona)
        let mbtiBlock = GoutouMBTIGuide.strategy(for: keyboardPrefs.activeTargetMBTI)
        let intentBlock = activeStrategicIntentInstruction ?? ""
        let activePluginBlock = customSkills
            .filter(\.isEnabled)
            .prefix(3)
            .map { "[\($0.name)] \($0.systemRule)" }
            .joined(separator: "\n")
        let pluginHeader = activePluginBlock.isEmpty ? "" : "【用户已启用的自定义军师插件】\n\(activePluginBlock)"
        let memoryHints = currentMemories.prefix(8).map { "- \($0)" }.joined(separator: "\n")
        let priorOps = activeLovePlaybook?.agentPlan?.selfLearning
        let grandmasterBlock = GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
            personName: currentPersonName,
            relationship: "重点发展对象",
            memories: currentMemories,
            ecgSummary: activeInvestmentBadge ?? "结合聊天判断投入天平",
            previousScore: currentScore,
            priorSelfLearning: priorOps
        )
        let latestAnchorBlock: String = {
            if let msgs = recognizedChat.active?.messages, !msgs.isEmpty {
                var tailCount = 0
                if let lastRole = msgs.last?.role {
                    for m in msgs.reversed() {
                        if m.role == lastRole { tailCount += 1 } else { break }
                    }
                }
                let latest = msgs.suffix(max(1, tailCount)).map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
                return "【绝对锚定最底端最新消息（严禁再去回前情旧句！）】\n\(latest)"
            }
            return ""
        }()
        let systemPrompt = """
        你是「狗头军师智能体（Goutou Autonomous Dating Agent）」，全面由大模型智能思考与操盘。
        \(GoutouAgentCouncilProtocol.internalVettingInstruction)
        【亲密度与微人设】\(intimacyBlock) 微人设：\(personaBlock)。\(mbtiBlock)
        \(intentBlock)
        \(pluginHeader)
        \(activeInvestmentCalibration)
        \(liveVoiceBlock)
        \(dnaBlock)
        \(routed.promptBlock)
        \(grandmasterBlock)
        请结合聊天内容（务必紧扣最底端对方最新发的消息，绝不回旧句），输出严格合法 JSON（不要 Markdown 围栏）：
        {
          "headline": "20字以内局势判断",
          "subtext": "40字以内对方真实内心潜台词",
          "reply_options": [
            {"tag": "推拉接梗", "text": "零AI味真人微信短句", "expected_reaction": "预期她怎么回(<=18字)"},
            {"tag": "反客为主", "text": "...", "expected_reaction": "..."},
            {"tag": "松弛共情", "text": "...", "expected_reaction": "..."},
            {"tag": "埋钩引探", "text": "...", "expected_reaction": "..."},
            {"tag": "轻撩升温", "text": "...", "expected_reaction": "..."},
            {"tag": "冷静留白", "text": "...", "expected_reaction": "..."}
          ],
          "replies": ["回复1", "回复2", "回复3", "回复4", "回复5", "回复6"],
          "follow_ups": ["对方积极：...", "对方含糊：...", "对方冷淡：..."],
          "playbook": { ...完整智能体操盘结构... }
        }
        要求：reply_options 给 5~6 条可直接发微信的零 AI 味口语成品，不带序号，高度贴合本人原声。
        """
        let userPrompt: String = {
            var parts: [String] = []
            if !memoryHints.isEmpty { parts.append("关于对方的长期记忆：\n\(memoryHints)") }
            parts.append("聊天记录（从旧到新排列，最底端最新）：\n\(contextText)")
            if !latestAnchorBlock.isEmpty { parts.append(latestAnchorBlock) }
            return parts.joined(separator: "\n\n")
        }()

        draftLengthBeforeRewrite = 0
        requestInlineReplies(
            config: cfg,
            system: systemPrompt,
            user: userPrompt,
            loadingText: "正在生成回复…",
            isRewrite: false,
            fallbackSourceText: contextText,
            updateRelationship: context.hasIncoming
        )
    }

    /// 微信输入框直接输入 `//自由指令`（例如 `//帮我自然把她约到明晚吃火锅`）：自动清掉指令并直连狗头超级智能体定制 6 行方案！
    private func runFreeformAgentDirective(_ parsed: GoutouFreeformDirective) {
        flushComposing()
        flushFullPinyin()
        let toDelete = min(parsed.rawDraftLength, 140)
        for _ in 0..<toDelete {
            textDocumentProxy.deleteBackward()
        }
        activeStrategicIntentTitle = "自由指令"
        activeStrategicIntentInstruction = "【用户实时直达超级智能体指令（最高优先级，必须严格围绕此目标制定方案！）】\(parsed.directive)"
        deluxeBanner = "🧠 正在执行超级智能体指令：\(parsed.directive)"
        openDeluxeHub(tab: .strategy)
        let hasCtx = !latestAvailableContext().text.isEmpty
        runQuickNextSentence(
            overrideText: hasCtx ? nil : "用户实时指令：\(parsed.directive)",
            skipDraftDirectives: true
        )
    }

    /// 键盘内双核对抗预演：1:1 克隆当前对象模拟看到草稿后的真实回复、内心 OS、心动/防备变化，并给出必杀精修版！
    private func runKeyboardAdversarialSimulation(draft: String) {
        guard hasFullAccess else {
            deluxeBanner = "请先在设置→键盘→狗头军师开启「允许完全访问」"
            refreshDeluxeHub()
            return
        }
        guard let cfg = config ?? GoutouConfig.load(), cfg.isReady else {
            deluxeBanner = "请先在主 App 配好 AI 模型接口并同步键盘"
            refreshDeluxeHub()
            return
        }
        let recentMsgs = recognizedChat.active?.messages.suffix(12) ?? []
        let recentChat = recentMsgs.map { "\($0.role.displayName): \($0.text)" }.joined(separator: "\n")
        let myTexts = recentMsgs.filter { $0.role == .me }.map(\.text)
        let prompts = GoutouAdversarialSimulation.buildPrompt(
            personName: currentPersonName,
            relationship: "重点发展对象",
            memories: currentMemories,
            recentChat: recentChat,
            selfLearning: activeLovePlaybook?.agentPlan?.selfLearning,
            voiceMirror: GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: myTexts),
            dnaBlock: toneDNA.promptInjectionBlock(forContext: draft, multiBubbleEnabled: false),
            draft: draft
        )
        guard let req = try? GoutouAIClient.buildURLRequest(config: cfg, systemPrompt: prompts.system, userMessage: prompts.user, temperature: 0.45) else {
            deluxeBanner = "模型地址格式无效"
            refreshDeluxeHub()
            return
        }

        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = "⚔️ 正在 1:1 克隆「\(currentPersonName)」模拟她看到这句的真实反应…"
        refreshDeluxeHub()

        let session = URLSession(configuration: .ephemeral)
        smartStripTask = session.dataTask(with: req) { [weak self] data, _, err in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "对抗模拟失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else {
                    self.deluxeBanner = "模型返回为空，请重试"
                    self.refreshDeluxeHub()
                    return
                }
                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                if let dict = GoutouAIClient.decodePayload(rawText),
                   let sim = GoutouAdversarialSimulation.parse(from: dict, draft: draft) {
                    self.activeSimulationReport = sim
                    self.deluxeBanner = nil
                } else {
                    self.deluxeBanner = "未能解析模拟结果，请重试"
                }
                self.refreshDeluxeHub()
            }
        }
        smartStripTask?.resume()
    }

    /// 执行极速斜杠短令（`/约 /哄 /拒 /夸 /撩 /怼 /撤 /借`）：联网按 Tone DNA 定制，断网 0ms 离线模板兜底，点击直接原地替换！
    private func runSlashCommand(_ slash: GoutouSlashCommandMatch) {
        flushComposing()
        flushFullPinyin()
        draftLengthBeforeRewrite = slash.rawDraftLength
        activeRewriteDraft = "\(slash.command) \(slash.argument)".trimmed

        if !hasFullAccess || config == nil || !(config?.isReady ?? false) {
            activeSmartReplies = slash.offlineTemplates
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.smartReplies(
                personName: "\(slash.command)\(slash.label)",
                items: slash.offlineTemplates,
                isRewrite: true
            ))
            return
        }

        guard let cfg = config else { return }
        let dnaBlock = toneDNA.promptInjectionBlock(forContext: slash.argument, multiBubbleEnabled: false)
        let intimacyBlock = GoutouIntimacyScale.instruction(for: currentScore)
        let systemPrompt = """
        你是狗头军师极速斜杠指令代写专家（当前指令：\(slash.command) · \(slash.label)）。
        【指令任务】\(slash.systemDirective)
        【亲密度】\(intimacyBlock)
        \(dnaBlock)
        只返回严格 JSON：{"replies": ["版本1", "版本2", "版本3"]}，每条可直接发微信，零 AI 味不带序号。
        """
        let userPrompt = slash.argument.isEmpty ? "请按「\(slash.label)」场景生成 3 条自然高情商微信。" : "核心内容：\(slash.argument)"
        requestInlineReplies(
            config: cfg,
            system: systemPrompt,
            user: userPrompt,
            loadingText: "正在执行 \(slash.command) \(slash.label)…",
            isRewrite: true,
            fallbackSourceText: slash.argument
        )
    }

    /// 顶栏「✨ 润色」：读取当前输入框里刚打的大白话，原地给出高情商替换版！
    private func runInlineDraftRewrite(overrideDraft: String? = nil, overrideTone: String? = nil) {
        flushComposing()
        flushFullPinyin()

        guard hasFullAccess else {
            let msg = "未开「允许完全访问」：设置→键盘→狗头军师开启"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }
        if config == nil || !(config?.isReady ?? false) {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
        }
        guard let cfg = config, cfg.isReady else {
            let msg = "请先在狗头军师 App 配好模型接口"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.notice(msg))
            return
        }
        let rawDraft = (overrideDraft ?? textDocumentProxy.documentContextBeforeInput ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawDraft.isEmpty else {
            openDeluxeHub(tab: .strategy)
            return
        }
        let targetDraft = rawDraft.count > 120 ? String(rawDraft.suffix(120)) : rawDraft
        draftLengthBeforeRewrite = (overrideDraft == nil) ? targetDraft.count : 0
        activeRewriteDraft = targetDraft
        let tone = overrideTone ?? keyboardPrefs.defaultTone

        let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: targetDraft, maxDocs: 1)
        let dnaBlock = toneDNA.promptInjectionBlock(forContext: targetDraft, multiBubbleEnabled: false)
        let personaInst = GoutouMicroPersonaCatalog.instruction(for: tone)
        let guardInfo = GoutouPreSendGuard.inspect(
            draft: targetDraft,
            memories: memory.map(\.content),
            intimacy: currentScore
        )
        let guardHint = guardInfo.flags.isEmpty
            ? ""
            : "【发前体检发现的雷点，改写时务必规避】：\(guardInfo.flags.map { "\($0.badge)(\($0.reason))" }.joined(separator: "；"))"

        let systemPrompt = """
        你是狗头军师高情商排雷润色大师。
        【目标微人设】\(personaInst)
        【当前亲密度】\(GoutouIntimacyScale.instruction(for: currentScore))
        \(guardHint)
        \(dnaBlock)
        \(routed.promptBlock)
        把用户准备发送的草稿改写成 3 条更高情商、零AI味、完全像用户本人平时说话的版本，原意不变但更松弛体面。
        只返回严格 JSON：{"replies": ["版本1", "版本2", "版本3"]}
        """
        requestInlineReplies(
            config: cfg,
            system: systemPrompt,
            user: targetDraft,
            loadingText: "正在按「\(tone)」润色草稿…",
            isRewrite: true,
            fallbackSourceText: targetDraft
        )
    }

    private func requestInlineReplies(
        config: GoutouConfig,
        system: String,
        user: String,
        loadingText: String,
        isRewrite: Bool,
        fallbackSourceText: String,
        updateRelationship: Bool = false
    ) {
        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        deluxeBanner = loadingText
        if activeOverlay == .deluxeHub {
            refreshDeluxeHub()
        } else {
            updateKeyboardHeight(for: weTypeSmartHeight)
            weTypeTopBar?.render(.loading(loadingText))
        }

        guard let request = try? GoutouAIClient.buildURLRequest(config: config, systemPrompt: system, userMessage: user) else {
            deluxeLoading = false
            let msg = "模型地址格式无效，请检查 Base URL"
            deluxeBanner = msg
            if activeOverlay == .deluxeHub { refreshDeluxeHub() }
            weTypeTopBar?.render(.notice(msg))
            return
        }

        // 使用独立 ephemeral 会话（绝不复用切 App 后失活的 URLSession.shared 死连接）
        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = 30
        sessionCfg.timeoutIntervalForResource = 35
        sessionCfg.waitsForConnectivity = false
        sessionCfg.allowsCellularAccess = true
        sessionCfg.allowsExpensiveNetworkAccess = true
        sessionCfg.allowsConstrainedNetworkAccess = true
        let session = URLSession(configuration: sessionCfg)

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false

                if let err = error as NSError?, err.code == NSURLErrorCancelled { return }
                if let err = error as NSError? {
                    let hint: String
                    if err.code == NSURLErrorNotConnectedToInternet || err.code == NSURLErrorCannotFindHost {
                        hint = "网络未通（若开着 LocalDevVPN 或代理请先检查），已切离线锦囊"
                    } else if err.code == NSURLErrorTimedOut {
                        hint = "模型响应超时，已切离线锦囊"
                    } else {
                        hint = "连接失败(\(err.code))：\(err.localizedDescription)"
                    }
                    // 断网自动兜底离线 43 篇锦囊，绝不让用户卡死
                    let offline = GoutouSkillRouter.shared.offlineQuickAssist(for: fallbackSourceText)
                    self.activeSmartHeadline = offline.headline
                    self.activeSmartSubtext = hint
                    self.activeSmartGuides = [offline.guideTitle]
                    if isRewrite {
                        self.activeRewriteReplies = offline.replies
                    } else {
                        self.activeSmartReplies = offline.replies
                    }
                    self.deluxeBanner = hint
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else {
                        self.weTypeTopBar?.render(.smartReplies(
                            personName: "离线兜底",
                            items: offline.replies,
                            isRewrite: isRewrite
                        ))
                    }
                    return
                }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    let msg = http.statusCode == 401
                        ? "API Key 无效 (HTTP 401)，请回 App 重新同步"
                        : "模型接口异常 (HTTP \(http.statusCode))"
                    self.deluxeBanner = msg
                    if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                    self.weTypeTopBar?.render(.notice(msg))
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any]
                else {
                    self.deluxeBanner = "模型返回为空，请重试"
                    if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                    self.weTypeTopBar?.render(.notice("模型返回为空，请重试"))
                    return
                }

                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                let dict = GoutouAIClient.decodePayload(rawText) ?? GoutouAIClient.lenientFields(in: rawText)
                var replies: [String] = []
                var structuredOptions: [GoutouAgentReplyOption] = []
                if let d = dict {
                    let parsedOpts = GoutouLovePlaybookEngine.parseReplyOptions(from: d)
                    if !parsedOpts.isEmpty {
                        structuredOptions = parsedOpts.compactMap { opt -> GoutouAgentReplyOption? in
                            guard let clean = self.sanitizeSmartReplies([opt.text]).first else { return nil }
                            return GoutouAgentReplyOption(tag: opt.tag, text: clean, expectedReaction: opt.expectedReaction)
                        }
                        replies = structuredOptions.map(\.text)
                    }
                    if replies.isEmpty {
                        if let arr = d["replies"] as? [String] {
                            replies = self.sanitizeSmartReplies(arr)
                        } else if let result = GoutouAIClient.buildResult(fromText: rawText) {
                            replies = self.sanitizeSmartReplies(result.replies)
                        }
                    }
                    if !isRewrite {
                        if let h = (d["headline"] as? String)?.trimmed, !h.isEmpty {
                            self.activeSmartHeadline = h
                        }
                        if let s = (d["subtext"] as? String)?.trimmed, !s.isEmpty {
                            self.activeSmartSubtext = s
                        }
                        if let f = d["follow_ups"] as? [String] {
                            self.activeSmartFollowUps = f.map { $0.trimmed }.filter { !$0.isEmpty }
                        }
                    }
                }
                guard !replies.isEmpty else {
                    self.deluxeBanner = "解析失败，点 ↻ 重试"
                    if self.activeOverlay == .deluxeHub { self.refreshDeluxeHub() }
                    self.weTypeTopBar?.render(.notice("解析失败，点 ↻ 重试"))
                    return
                }

                self.deluxeBanner = nil
                if isRewrite {
                    self.activeRewriteReplies = Array(replies.prefix(3))
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else {
                        self.activeSmartReplies = self.activeRewriteReplies
                        self.weTypeTopBar?.render(.smartReplies(
                            personName: "润色",
                            items: self.activeRewriteReplies,
                            isRewrite: true
                        ))
                    }
                } else {
                    if updateRelationship, let dict, GoutouLovePlaybookEngine.score(in: dict) != nil {
                        let curFP: String
                        if let activeMsgs = self.recognizedChat.active?.messages, !activeMsgs.isEmpty {
                            curFP = GoutouLovePlaybookEngine.chatFingerprint(messages: activeMsgs)
                        } else {
                            curFP = GoutouLovePlaybookEngine.chatFingerprint(rawText: fallbackSourceText)
                        }
                        let prevFP = self.activeLovePlaybook?.sourceFingerprint
                            ?? self.scoreOwner.flatMap { GoutouContactScores.readFingerprint(for: $0) }
                        let hasPrior = (self.activeLovePlaybook?.isFromLLM == true) || (prevFP != nil && self.currentScore > 0)
                        let plan = GoutouLovePlaybookEngine.parsePlaybook(
                            from: dict,
                            personName: self.currentPersonName,
                            memories: self.currentMemories,
                            fallbackScore: self.currentScore,
                            previousFingerprint: prevFP,
                            currentFingerprint: curFP,
                            hasPriorLLMScore: hasPrior,
                            priorSelfLearning: self.activeLovePlaybook?.agentPlan?.selfLearning
                        )
                        self.applyPlaybook(plan)
                    }
                    self.activeSmartReplies = Array(replies.prefix(6))
                    self.activeReplyOptions = structuredOptions.isEmpty
                        ? GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: self.activeSmartReplies)
                        : Array(structuredOptions.prefix(6))
                    if self.activeOverlay == .deluxeHub {
                        self.refreshDeluxeHub()
                    } else if self.keyboardPrefs.autoOpenRepliesAfterScan && !self.isPanelVisible && self.nineKeyEngine.digits.isEmpty && self.fullPinyinEngine.isEmpty {
                        self.openDeluxeHub(tab: .strategy)
                        return
                    }
                    self.refreshTopBarAndComposing()
                }
            }
        }
        smartStripTask = task
        task.resume()
    }
}

// MARK: - 微信输入法顶栏回调

extension KeyboardViewController: WeTypeTopBarDelegate {
    func weTypeTopBarDidTapBrandMenu(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(activeOverlay == .quickMenu ? .none : .quickMenu)
    }

    func weTypeTopBarDidTapQuickNext(_ bar: WeTypeTopBarView) {
        hasUnreadSmartReply = false
        setOverlay(.none)
        // 0. 微信输入框 `//自由指令` 直达超级智能体（如 `//怎么自然约她明晚吃火锅`）
        if let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        // 若输入框正写着极速斜杠短令（含自定义技能工坊指令，如 `/催款` `/约 周六看电影`），优先原地变身神句！
        if let rawDraft = textDocumentProxy.documentContextBeforeInput,
           let slash = GoutouSkillStudioStore.matchCustomSlash(rawDraft, in: customSkills) ?? GoutouSlashCommands.parse(rawDraft) {
            runSlashCommand(slash)
            return
        }
        // 若刚通过背面轻点/快捷指令传回了最新识屏结果，立刻上屏展示
        if let payload = GoutouSmartBridge.readLatest(allowPasteboard: hasFullAccess),
           GoutouSmartBridge.isNewer(payload),
           let packet = payload.smartReply,
           !packet.replies.isEmpty {
            syncFromSmartBridge(allowPasteboard: hasFullAccess)
            return
        }
        // 若开启了「自动收起键盘识屏」，自动收起键盘并唤起快捷指令识屏
        if keyboardPrefs.shortcutScanEnabled {
            triggerAutoCollapseShortcutScan()
        } else {
            runQuickNextSentence()
        }
    }

    func weTypeTopBarDidLongPressQuickNext(_ bar: WeTypeTopBarView) {
        hasUnreadSmartReply = false
        setOverlay(.none)
        runQuickNextSentence()
    }

    func weTypeTopBarDidTapRewrite(_ bar: WeTypeTopBarView) {
        let rawDraft = textDocumentProxy.documentContextBeforeInput ?? ""
        if let freeDirective = GoutouFreeformDirective.parse(rawDraft) {
            runFreeformAgentDirective(freeDirective)
            return
        }
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let slash = GoutouSkillStudioStore.matchCustomSlash(draft, in: customSkills) ?? GoutouSlashCommands.parse(draft) {
            setOverlay(.none)
            runSlashCommand(slash)
            return
        }
        if !draft.isEmpty {
            // 有草稿时直接打开「🛡️ 体检 & 润色」标签：1 毫秒展示防翻车体检报告，并可一键微人设改写！
            openDeluxeHub(tab: .rewrite)
        } else {
            openDeluxeHub(tab: .strategy)
        }
    }

    func weTypeTopBarDidTapClipboard(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        if activeOverlay == .deluxeHub {
            setOverlay(.none)
        } else {
            openDeluxeHub(tab: .tactics)
        }
    }

    func weTypeTopBarDidTapEmoji(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(activeOverlay == .emoji ? .none : .emoji)
    }

    func weTypeTopBarDidTapLayoutSwitch(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        setOverlay(.none)
        switch mode {
        case .chineseNineKey:
            switchToMode(.chineseFullPinyin)
        case .chineseFullPinyin:
            switchToMode(.englishQWERTY)
        case .englishQWERTY:
            switchToMode(.chineseNineKey)
        }
    }

    func weTypeTopBarDidTapDismissKeyboard(_ bar: WeTypeTopBarView) {
        flushComposing()
        flushFullPinyin()
        dismissKeyboard()
    }

    func weTypeTopBarDidTapOpenMentor(_ bar: WeTypeTopBarView) {
        openDeluxeHub(tab: .strategy)
    }

    func weTypeTopBarDidTapIntimacyBadge(_ bar: WeTypeTopBarView) {
        openDeluxeHub(tab: .playbook)
    }

    func weTypeTopBarDidTriggerDirectShortcut(_ bar: WeTypeTopBarView) {
        collapseAfterShortcut()
    }

    private func collapseAfterShortcut() {
        // 默认识屏时保留键盘在微信输入框的焦点（ChatScreenCropper 自动精准裁剪键盘/工作台区），
        // 这样快捷指令完成切回微信时，键盘会自动弹在屏幕上并立即展开多行回复页！
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if self.activeOverlay == .deluxeHub { self.setOverlay(.none) }
            if !self.keyboardPrefs.keepKeyboardOpenOnScan {
                self.dismissKeyboard()
            }
        }
    }

    /// 返回当前联系人最新的 AI 恋爱推进战略（若尚未跑过大模型，先给出基于本地记忆的实时基线）。
    private func currentLivePlaybook(forName name: String) -> GoutouLovePlaybook {
        if let pb = activeLovePlaybook, pb.personName == name {
            return pb
        }
        let memTexts = currentMemories
        let lastIncoming = recognizedChat.active?.messages.last(where: { $0.role == .other })?.text ?? ""
        return GoutouLovePlaybookEngine.localBaseline(
            personName: name,
            memories: memTexts,
            warmthScore: 0,
            lastIncoming: lastIncoming
        )
    }

    /// 键盘内直接调用大模型深度推算：实时 AI 亲密度 + S1~S6 恋爱推进框架 + 女生情报缺口自然套话 + 及时止损判决！
    private func runKeyboardLovePlaybookWithAI() {
        guard hasFullAccess else {
            deluxeBanner = "请先在系统设置 → 键盘 → 狗头军师打开「允许完全访问」"
            refreshDeluxeHub()
            return
        }
        guard let cfg = config ?? GoutouConfig.load(), cfg.isReady else {
            deluxeBanner = "请先在主 App「设置 → AI 模型接口」配置模型并导入键盘"
            refreshDeluxeHub()
            return
        }
        let name = currentPersonName
        let memTexts = currentMemories
        let context = latestAvailableContext()
        guard context.hasIncoming else {
            deluxeBanner = "请先识屏或复制对方的消息。"
            refreshDeluxeHub()
            return
        }
        let prevScore = currentScore
        let ecgNote = activeInvestmentBadge ?? "结合聊天判断投入天平"

        let priorOps = activeLovePlaybook?.agentPlan?.selfLearning
        let systemPrompt = GoutouLovePlaybookEngine.buildGrandmasterJSONSchemaPrompt(
            personName: name,
            relationship: "重点发展对象",
            memories: memTexts,
            ecgSummary: ecgNote,
            previousScore: prevScore,
            priorSelfLearning: priorOps
        ) + "\n请严格只输出包含 `playbook` 对象的 JSON，不要输出额外解释。"

        let curFP: String
        if let activeMsgs = recognizedChat.active?.messages, !activeMsgs.isEmpty {
            curFP = GoutouLovePlaybookEngine.chatFingerprint(messages: activeMsgs)
        } else {
            curFP = GoutouLovePlaybookEngine.chatFingerprint(rawText: context.text)
        }
        let prevFP = activeLovePlaybook?.sourceFingerprint
            ?? scoreOwner.flatMap { GoutouContactScores.readFingerprint(for: $0) }
        let hasPrior = (activeLovePlaybook?.isFromLLM == true) || (prevFP != nil && prevScore > 0)

        let userPrompt = "最新聊天上下文：\n\(context.text)"

        guard let req = try? GoutouAIClient.buildURLRequest(config: cfg, systemPrompt: systemPrompt, userMessage: userPrompt, temperature: 0.25) else {
            deluxeBanner = "模型地址格式无效"
            refreshDeluxeHub()
            return
        }

        let requestID = UUID()
        smartRequestID = requestID
        smartStripTask?.cancel()
        deluxeLoading = true
        refreshDeluxeHub()
        let session = URLSession(configuration: .ephemeral)
        smartStripTask = session.dataTask(with: req) { [weak self] data, _, err in
            defer { session.finishTasksAndInvalidate() }
            DispatchQueue.main.async {
                guard let self, self.smartRequestID == requestID else { return }
                self.deluxeLoading = false
                if let err {
                    self.deluxeBanner = "战略推演失败：\(err.localizedDescription)"
                    self.refreshDeluxeHub()
                    return
                }
                guard let data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else {
                    self.deluxeBanner = "未能解析模型返回，请重试"
                    self.refreshDeluxeHub()
                    return
                }
                let rawText = GoutouAIClient.stripThinking(GoutouAIClient.extractText(from: msg))
                if let payload = GoutouAIClient.decodePayload(rawText), GoutouLovePlaybookEngine.score(in: payload) != nil {
                    let parsed = GoutouLovePlaybookEngine.parsePlaybook(
                        from: payload,
                        personName: name,
                        memories: memTexts,
                        fallbackScore: prevScore,
                        previousFingerprint: prevFP,
                        currentFingerprint: curFP,
                        hasPriorLLMScore: hasPrior,
                        priorSelfLearning: priorOps
                    )
                    self.applyPlaybook(parsed)
                    if hasPrior && prevFP == curFP && !curFP.isEmpty {
                        self.deluxeBanner = "聊天内容未变化，亲密度保持 \(parsed.intimacyScore)°（已更新战略建议）"
                    } else {
                        self.deluxeBanner = nil
                    }
                    self.refreshDeluxeHub()
                    self.refreshTopBarAndComposing()
                } else {
                    self.deluxeBanner = "未获得有效估分，已保留原分数。"
                    self.refreshDeluxeHub()
                }
            }
        }
        smartStripTask?.resume()
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectCandidate word: String) {
        commitExpandedCandidate(word)
    }

    func weTypeTopBarDidTapExpandCandidates(_ bar: WeTypeTopBarView) {
        if currentComposingInfo() == nil && !activeAssociations.isEmpty {
            activeAssociations = []
            refreshTopBarAndComposing()
            return
        }
        setOverlay(activeOverlay == .candidates ? .none : .candidates)
    }

    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSmartReply text: String, isRewrite: Bool) {
        if !pendingBurstQueue.isEmpty {
            // 正在连发队列中：发出被选中的那一泡，并从剩余队列移除！
            textDocumentProxy.insertText(text)
            if let idx = pendingBurstQueue.firstIndex(of: text) {
                pendingBurstQueue.remove(at: idx)
            } else {
                pendingBurstQueue.removeFirst()
            }
            refreshTopBarAndComposing()
            return
        }
        if isRewrite && draftLengthBeforeRewrite > 0 {
            for _ in 0..<draftLengthBeforeRewrite {
                textDocumentProxy.deleteBackward()
            }
            draftLengthBeforeRewrite = 0
            textDocumentProxy.insertText(text)
            segments.append(GoutouSegment(speaker: .me, text: text))
            GoutouSegmentStore.save(segments)
            activeSmartReplies = []
            refreshTopBarAndComposing()
            return
        }
        insertSmartBurstReply(text)
    }

    func weTypeTopBarDidDismissSmartReplies(_ bar: WeTypeTopBarView) {
        smartStripTask?.cancel()
        smartStripTask = nil
        pendingBurstQueue = []
        activeSmartReplies = []
        draftLengthBeforeRewrite = 0
        refreshTopBarAndComposing()
    }
}

// MARK: - 26 键全拼 & 英文键盘回调

extension KeyboardViewController: FullPinyinKeyboardViewDelegate {
    func fullKeyboard(_ view: FullPinyinKeyboardView, didTrigger action: FullKeyboardAction) {
        switch action {
        case .letter(let ch):
            activeAssociations = []
            if mode == .chineseFullPinyin {
                fullPinyinEngine.appendLetter(ch)
                refreshTopBarAndComposing()
            } else {
                textDocumentProxy.insertText(String(ch))
                if shiftOn {
                    shiftOn = false
                    view.setShift(false)
                }
            }

        case .literal(let text):
            activeAssociations = []
            flushFullPinyin()
            textDocumentProxy.insertText(text)

        case .candidate(let word):
            commitExpandedCandidate(word)

        case .space:
            activeAssociations = []
            if mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty {
                flushFullPinyin()
            } else {
                textDocumentProxy.insertText(" ")
            }

        case .delete:
            activeAssociations = []
            if mode == .chineseFullPinyin && fullPinyinEngine.deleteBackward() {
                refreshTopBarAndComposing()
            } else {
                textDocumentProxy.deleteBackward()
            }

        case .shift:
            shiftOn.toggle()
            view.setShift(shiftOn)

        case .returnKey:
            flushFullPinyin()
            captureOutgoingSentenceIfEligible()
            textDocumentProxy.insertText("\n")

        case .toggleMode:
            flushFullPinyin()
            if mode == .englishQWERTY {
                switchToMode(lastChineseMode)
            } else {
                lastChineseMode = .chineseFullPinyin
                UserDefaults.standard.set(lastChineseMode.rawValue, forKey: KeyboardViewController.lastChineseModeKey)
                switchToMode(.englishQWERTY)
            }

        case .showSymbols:
            flushFullPinyin()
            setOverlay(activeOverlay == .symbols ? .none : .symbols)

        case .showNumbers:
            flushFullPinyin()
            setOverlay(activeOverlay == .numbers ? .none : .numbers)

        case .nextKeyboard:
            advanceToNextInputMode()

        case .moveCursor(let offset):
            flushFullPinyin()
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)

        case .clearComposing:
            fullPinyinEngine.clear()
            refreshTopBarAndComposing()

        case .boundary:
            if mode == .chineseFullPinyin && !fullPinyinEngine.isEmpty {
                fullPinyinEngine.appendBoundary()
                refreshTopBarAndComposing()
            } else {
                textDocumentProxy.insertText("，")
            }
        }
    }
}

extension KeyboardViewController: EmojiPickerViewDelegate {
    func emojiPicker(_ view: EmojiPickerView, didSelect emoji: String) {
        textDocumentProxy.insertText(emoji)
    }

    func emojiPickerDidTapBackspace(_ view: EmojiPickerView) {
        textDocumentProxy.deleteBackward()
    }

    func emojiPickerDidTapBack(_ view: EmojiPickerView) {
        setOverlay(.none)
    }
}
