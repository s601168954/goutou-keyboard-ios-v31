import UIKit

// MARK: - 触感引擎 & 微信输入法清爽多皮肤主题

enum GoutouHaptics {
    static var isEnabled: Bool = true
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let selectGen = UISelectionFeedbackGenerator()

    static func light() {
        guard isEnabled else { return }
        lightGen.impactOccurred(intensity: 0.65)
    }

    static func medium() {
        guard isEnabled else { return }
        mediumGen.impactOccurred(intensity: 0.85)
    }

    static func selection() {
        guard isEnabled else { return }
        selectGen.selectionChanged()
    }
}

enum GoutouTheme {
    static var activeSkin: GoutouKeyboardSkin = .apple

    /// 键盘底色（微信输入法浅灰/深炭质感 + 5 套精选皮肤）
    static var background: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1B1B1D) : UIColor(goutouHex: 0xECEEF1) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1D1914) : UIColor(goutouHex: 0xEFE8DD) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x0F172A) : UIColor(goutouHex: 0xE2ECF5) }
        case .midnight:
            return UIColor(goutouHex: 0x12131A)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x22171D) : UIColor(goutouHex: 0xF5E6EE) }
        }
    }

    /// 军师面板画布底色
    static var panelBackground: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x12131A)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1C1C1E) : UIColor(goutouHex: 0xF2F2F7) }
        }
    }

    /// 卡片 / 面板底色
    static var card: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x1E202B)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2C2C2E) : UIColor(goutouHex: 0xFFFFFF) }
        }
    }

    /// 键盘主键帽（微信输入法纯白清透微立体键帽）
    static var key: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x3A3A3D) : UIColor(goutouHex: 0xFFFFFF) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x352E25) : UIColor(goutouHex: 0xFFFDF9) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1E293B) : UIColor(goutouHex: 0xF8FBFF) }
        case .midnight:
            return UIColor(goutouHex: 0x262938)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x3A2732) : UIColor(goutouHex: 0xFFF9FC) }
        }
    }

    /// 键盘功能键帽（微信输入法柔和浅蓝灰/深灰功能键）
    static var function: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2B2B2E) : UIColor(goutouHex: 0xDCE0E6) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x28221B) : UIColor(goutouHex: 0xDDD0BC) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x162032) : UIColor(goutouHex: 0xC4D6E8) }
        case .midnight:
            return UIColor(goutouHex: 0x1B1D28)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2D1E26) : UIColor(goutouHex: 0xE7CAD9) }
        }
    }

    /// 次级控制底色
    static var panelControl: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x2A2D3D)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x3A3A3C) : UIColor(goutouHex: 0xE5E5EA) }
        }
    }

    /// 主强调色（默认微信输入法清翠绿，其余皮肤各有专属强调色）
    static var blue: UIColor {
        switch activeSkin {
        case .apple: return UIColor(goutouHex: 0x07C160)
        case .amber: return UIColor(goutouHex: 0xD97706)
        case .aurora: return UIColor(goutouHex: 0x0284C7)
        case .midnight: return UIColor(goutouHex: 0x6366F1)
        case .sakura: return UIColor(goutouHex: 0xDB2777)
        }
    }

    /// 主文字
    static var text: UIColor {
        activeSkin == .midnight ? UIColor(goutouHex: 0xF3F4F6) : UIColor.label
    }

    /// 次级文字
    static var secondary: UIColor {
        activeSkin == .midnight ? UIColor(goutouHex: 0x9CA3AF) : UIColor.secondaryLabel
    }

    /// 细分隔线
    static let divider = UIColor.separator

    /// 按下高亮态
    static var pressed: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x383C52)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x525256) : UIColor(goutouHex: 0xD2D6DC) }
        }
    }

    /// 首候选胶囊底色
    static var candidatePrimary: UIColor {
        blue.withAlphaComponent(0.15)
    }

    /// 首候选文字色
    static var candidatePrimaryText: UIColor {
        activeSkin == .midnight ? UIColor(goutouHex: 0xA5B4FC) : blue
    }

    /// 警示色
    static let warning = UIColor.systemOrange

    /// 品牌强调色（默认微信输入法清翠绿 / 琥珀皮肤暖金）
    static var brand: UIColor {
        switch activeSkin {
        case .apple: return UIColor(goutouHex: 0x07C160)
        case .amber: return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0xFF9F0A) : UIColor(goutouHex: 0xF58220) }
        case .aurora: return UIColor(goutouHex: 0x0EA5E9)
        case .midnight: return UIColor(goutouHex: 0x6366F1)
        case .sakura: return UIColor(goutouHex: 0xEC4899)
        }
    }

    static var englishBackground: UIColor { background }
    static var englishKey: UIColor { key }
    static var englishKeyPressed: UIColor { pressed }
    static var englishFunctionKey: UIColor { function }
    static var englishText: UIColor { text }
}

private extension UIColor {
    convenience init(goutouHex hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - 键盘与面板通用按钮（支持连续圆角、柔和微投影与浅深色自适应）

final class NineKeyButton: UIButton {
    var payload: String?
    var swipeUpPayload: String?
    var normalColor: UIColor = .clear
    var pressedColor: UIColor = GoutouTheme.pressed

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? pressedColor : normalColor
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            backgroundColor = isHighlighted ? pressedColor : normalColor
        }
    }

    /// 面板卡片 / 胶囊风格
    func applyStyle(background: UIColor, cornerRadius: CGFloat = 10, foreground: UIColor? = nil) {
        normalColor = background
        backgroundColor = background
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.borderWidth = 0
        layer.shadowOpacity = 0
        let resolvedText = foreground ?? Self.defaultForeground(for: background)
        setTitleColor(resolvedText, for: .normal)
    }

    /// 微信输入法键帽风格：圆润连续圆角 + 轻盈 0.8pt 底部投影
    func applyKeycapStyle(background: UIColor, cornerRadius: CGFloat = 7.5, foreground: UIColor? = nil) {
        normalColor = background
        backgroundColor = background
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = false
        layer.borderWidth = 0
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 0.5
        layer.shadowOffset = CGSize(width: 0, height: 1)
        let resolvedText = foreground ?? Self.defaultForeground(for: background)
        setTitleColor(resolvedText, for: .normal)
    }

    private static func defaultForeground(for background: UIColor) -> UIColor {
        if background == GoutouTheme.blue || background == GoutouTheme.brand || background == GoutouTheme.warning {
            return .white
        }
        return GoutouTheme.text
    }
}

// MARK: - 动作定义

enum NineKeyAction {
    case digit(Character)
    case boundary
    case zero
    case literal(String)
    case candidate(String)
    case delete
    case space
    case clear
    case showLetters
    case showNumbers
    case showSymbols
    case openMentor
    case toggleMode
    case returnKey
    case nextKeyboard
    case moveCursor(Int)
}

enum NineKeyPage {
    case nineKey
    case numbers
    case symbols
}

protocol NineKeyKeyboardViewDelegate: AnyObject {
    func nineKeyKeyboardView(_ view: NineKeyKeyboardView, didTrigger action: NineKeyAction)
}

// MARK: - 微信输入法（WeType）标准中文九宫格骨架
//
// 布局结构（严格对齐微信输入法 iOS 九宫格）：
// - 左列（48pt）：独立圆角垂直可滚动常用标点栏（，。？！、：；…～「」（））
// - 中间（3 列 × 3 行）：超大圆角 T9 键帽（2~9 支持上滑直接输入对应数字！）
// - 右列（58pt）：⌫（长按加速删 + 左滑清拼音）、重输/🐶 军师（智能切换）、2 行高标志性主操作「发送/换行」大键
// - 底行：符 | 123 | [🌐] | 空格（左右滑动移光标） | 中/英

final class NineKeyKeyboardView: UIView {

    weak var delegate: NineKeyKeyboardViewDelegate?

    private let showsGlobeKey: Bool
    private let keySpacing: CGFloat = 6
    private let outerPadding: CGFloat = 6

    private let contextRightButton = NineKeyButton(type: .system)
    private let returnButton = NineKeyButton(type: .system)
    private var deleteRepeatTimer: Timer?
    private var spaceTrackAccumX: CGFloat = 0
    private var isComposingState = false

    private let leftPunctuations = ["，", "。", "？", "！", "、", "：", "；", "…", "～", "「", "」", "（", "）"]

    private let nineKeySpecs: [[(digit: String, letters: String)]] = [
        [("1", "分词"), ("2", "ABC"), ("3", "DEF")],
        [("4", "GHI"), ("5", "JKL"), ("6", "MNO")],
        [("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ")],
    ]

    init(showsGlobeKey: Bool) {
        self.showsGlobeKey = showsGlobeKey
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        deleteRepeatTimer?.invalidate()
    }

    func setReturnTitle(_ title: String) {
        returnButton.setTitle(title, for: .normal)
    }

    func render(digits: String, pinyinHint: String, candidates: [String], page: NineKeyPage) {
        let composing = !digits.isEmpty
        if composing != isComposingState {
            isComposingState = composing
            updateContextRightButton()
        }
    }

    private func updateContextRightButton() {
        if isComposingState {
            contextRightButton.setTitle("重输", for: .normal)
            contextRightButton.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .medium)
            contextRightButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        } else {
            contextRightButton.setTitle("🐶", for: .normal)
            contextRightButton.titleLabel?.font = .systemFont(ofSize: 20)
            contextRightButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        }
    }

    // MARK: - 搭建微信输入法九宫格骨架

    private func setup() {
        backgroundColor = GoutouTheme.background

        // 顶部 3 行区（左标点纵条 + 中 3×3 九宫格 + 右 ⌫/重输/大发送）
        // 注意：微信输入法九宫格的「发送/换行」跨第 3、4 行（2 行高），所以整块按左右分栏！
        let mainHStack = UIStackView()
        mainHStack.axis = .horizontal
        mainHStack.spacing = keySpacing
        mainHStack.alignment = .fill
        mainHStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mainHStack)

        // 1. 最左列：上 3 行高垂直滚动标点栏 + 底行「符」键
        let leftCol = UIStackView()
        leftCol.axis = .vertical
        leftCol.spacing = keySpacing
        leftCol.widthAnchor.constraint(equalToConstant: 50).isActive = true

        let puncCard = makeVerticalPunctuationStrip()
        let symbolKey = makeFunctionKey(title: "符", fontSize: 15, action: #selector(didTapShowSymbols))
        leftCol.addArrangedSubview(puncCard)
        leftCol.addArrangedSubview(symbolKey)
        puncCard.heightAnchor.constraint(equalTo: symbolKey.heightAnchor, multiplier: 3, constant: keySpacing * 2).isActive = true

        // 2. 中间主区：3 行九宫格 + 底行（123 / [🌐] / 空格 / 中英）
        let centerCol = UIStackView()
        centerCol.axis = .vertical
        centerCol.spacing = keySpacing
        centerCol.distribution = .fillEqually

        for rowSpec in nineKeySpecs {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = keySpacing
            row.distribution = .fillEqually
            for item in rowSpec {
                row.addArrangedSubview(makeT9Key(digit: item.digit, letters: item.letters))
            }
            centerCol.addArrangedSubview(row)
        }
        centerCol.addArrangedSubview(makeCenterBottomRow())

        // 3. 最右列：⌫（1 行）+ 重输/🐶（1 行）+ 发送/换行（2 行高大主按钮！）
        let rightCol = UIStackView()
        rightCol.axis = .vertical
        rightCol.spacing = keySpacing
        rightCol.widthAnchor.constraint(equalToConstant: 60).isActive = true

        let deleteKey = makeDeleteKey()
        contextRightButton.addTarget(self, action: #selector(didTapContextRight), for: .touchUpInside)
        updateContextRightButton()

        returnButton.setTitle("换行", for: .normal)
        returnButton.titleLabel?.font = .systemFont(ofSize: 15.5, weight: .semibold)
        returnButton.applyKeycapStyle(background: GoutouTheme.brand, cornerRadius: 8, foreground: .white)
        returnButton.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)

        rightCol.addArrangedSubview(deleteKey)
        rightCol.addArrangedSubview(contextRightButton)
        rightCol.addArrangedSubview(returnButton)

        deleteKey.heightAnchor.constraint(equalTo: contextRightButton.heightAnchor).isActive = true
        returnButton.heightAnchor.constraint(equalTo: deleteKey.heightAnchor, multiplier: 2, constant: keySpacing).isActive = true

        mainHStack.addArrangedSubview(leftCol)
        mainHStack.addArrangedSubview(centerCol)
        mainHStack.addArrangedSubview(rightCol)

        NSLayoutConstraint.activate([
            mainHStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: outerPadding),
            mainHStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -outerPadding),
            mainHStack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            mainHStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    private func makeVerticalPunctuationStrip() -> UIView {
        let card = UIView()
        card.backgroundColor = GoutouTheme.function
        card.layer.cornerRadius = 7.5
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true

        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        card.addSubview(scroll)

        for (index, symbol) in leftPunctuations.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(symbol, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 17, weight: .regular)
            btn.payload = symbol
            btn.applyStyle(background: .clear, cornerRadius: 0)
            btn.heightAnchor.constraint(equalToConstant: 41).isActive = true
            btn.addTarget(self, action: #selector(didTapLiteral(_:)), for: .touchUpInside)
            stack.addArrangedSubview(btn)

            if index < leftPunctuations.count - 1 {
                let sep = UIView()
                sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.28)
                sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                stack.addArrangedSubview(sep)
            }
        }

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: card.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
        return card
    }

    private func makeT9Key(digit: String, letters: String) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.payload = digit
        btn.swipeUpPayload = (digit != "1") ? digit : nil
        btn.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7.5)
        btn.accessibilityLabel = digit == "1" ? "分词" : "\(digit) \(letters)"

        // 微信输入法经典排版：中间大字母（或分词），右上角小数字提示（上滑直出数字）
        let mainLabel = UILabel()
        mainLabel.text = letters
        mainLabel.font = .systemFont(ofSize: digit == "1" ? 15 : 17.5, weight: .medium)
        mainLabel.textColor = GoutouTheme.text
        mainLabel.textAlignment = .center
        mainLabel.isUserInteractionEnabled = false
        mainLabel.translatesAutoresizingMaskIntoConstraints = false

        let hintLabel = UILabel()
        hintLabel.text = digit == "1" ? "@/" : digit
        hintLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        hintLabel.textColor = GoutouTheme.secondary.withAlphaComponent(0.75)
        hintLabel.isUserInteractionEnabled = false
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(mainLabel)
        btn.addSubview(hintLabel)

        NSLayoutConstraint.activate([
            mainLabel.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
            mainLabel.centerYAnchor.constraint(equalTo: btn.centerYAnchor, constant: 3),

            hintLabel.topAnchor.constraint(equalTo: btn.topAnchor, constant: 4),
            hintLabel.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -6),
        ])

        btn.addTarget(self, action: #selector(didTapDigit(_:)), for: .touchUpInside)

        // 微信输入法经典：在 2~9 键帽上轻向上滑，直接输入对应数字！
        if digit != "1" {
            let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(didSwipeUpDigit(_:)))
            swipeUp.direction = .up
            btn.addGestureRecognizer(swipeUp)
        }
        return btn
    }

    private func makeCenterBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = keySpacing
        row.alignment = .fill

        let numKey = makeFunctionKey(title: "123", fontSize: 14.5, action: #selector(didTapShowNumbers))
        numKey.widthAnchor.constraint(equalToConstant: 46).isActive = true
        row.addArrangedSubview(numKey)

        if showsGlobeKey {
            let globe = makeFunctionKey(title: "🌐", fontSize: 15.5, action: #selector(didTapNextKeyboard))
            globe.widthAnchor.constraint(equalToConstant: 36).isActive = true
            row.addArrangedSubview(globe)
        }

        let spaceKey = NineKeyButton(type: .system)
        spaceKey.setTitle("空格", for: .normal)
        spaceKey.titleLabel?.font = .systemFont(ofSize: 15, weight: .regular)
        spaceKey.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7.5)
        spaceKey.addTarget(self, action: #selector(didTapSpace), for: .touchUpInside)
        let spacePan = UIPanGestureRecognizer(target: self, action: #selector(handleSpacebarPan(_:)))
        spaceKey.addGestureRecognizer(spacePan)
        row.addArrangedSubview(spaceKey)

        let modeKey = makeFunctionKey(title: "中/英", fontSize: 13.5, action: #selector(didTapToggleMode))
        modeKey.widthAnchor.constraint(equalToConstant: 50).isActive = true
        row.addArrangedSubview(modeKey)

        return row
    }

    private func makeDeleteKey() -> NineKeyButton {
        let del = makeFunctionKey(title: "⌫", fontSize: 18, action: #selector(didTapDelete))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleDeleteLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        del.addGestureRecognizer(longPress)

        // 微信输入法神技：在 ⌫ 键上向左轻滑一键清空当前拼音！
        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(didSwipeLeftDelete))
        swipeLeft.direction = .left
        del.addGestureRecognizer(swipeLeft)
        return del
    }

    private func makeFunctionKey(title: String, fontSize: CGFloat, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
        btn.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    // MARK: - 按键回调

    @objc private func didTapDigit(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let payload = sender.payload, let key = payload.first else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: key == "1" ? .boundary : .digit(key))
    }

    @objc private func didSwipeUpDigit(_ gesture: UISwipeGestureRecognizer) {
        guard let btn = gesture.view as? NineKeyButton, let digit = btn.swipeUpPayload else { return }
        GoutouHaptics.medium()
        delegate?.nineKeyKeyboardView(self, didTrigger: .literal(digit))
    }

    @objc private func didTapLiteral(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let payload = sender.payload else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: .literal(payload))
    }

    @objc private func didTapDelete() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
    }

    @objc private func didSwipeLeftDelete() {
        GoutouHaptics.medium()
        delegate?.nineKeyKeyboardView(self, didTrigger: .clear)
    }

    @objc private func handleDeleteLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            deleteRepeatTimer?.invalidate()
            deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: true) { [weak self] _ in
                guard let self else { return }
                GoutouHaptics.light()
                self.delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
            }
        case .ended, .cancelled, .failed:
            deleteRepeatTimer?.invalidate()
            deleteRepeatTimer = nil
        default:
            break
        }
    }

    @objc private func didTapContextRight() {
        GoutouHaptics.medium()
        if isComposingState {
            delegate?.nineKeyKeyboardView(self, didTrigger: .clear)
        } else {
            delegate?.nineKeyKeyboardView(self, didTrigger: .openMentor)
        }
    }

    @objc private func didTapSpace() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .space)
    }

    @objc private func handleSpacebarPan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            spaceTrackAccumX = 0
            GoutouHaptics.light()
        case .changed:
            let dx = gesture.translation(in: self).x
            gesture.setTranslation(.zero, in: self)
            spaceTrackAccumX += dx
            let step: CGFloat = 12
            if abs(spaceTrackAccumX) >= step {
                let offset = Int(spaceTrackAccumX / step)
                spaceTrackAccumX -= CGFloat(offset) * step
                GoutouHaptics.selection()
                delegate?.nineKeyKeyboardView(self, didTrigger: .moveCursor(offset))
            }
        default:
            spaceTrackAccumX = 0
        }
    }

    @objc private func didTapShowNumbers() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .showNumbers)
    }

    @objc private func didTapShowSymbols() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .showSymbols)
    }

    @objc private func didTapToggleMode() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .toggleMode)
    }

    @objc private func didTapReturn() {
        GoutouHaptics.medium()
        delegate?.nineKeyKeyboardView(self, didTrigger: .returnKey)
    }

    @objc private func didTapNextKeyboard() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .nextKeyboard)
    }
}
