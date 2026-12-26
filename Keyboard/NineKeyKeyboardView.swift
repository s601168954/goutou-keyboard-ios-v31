import UIKit

// MARK: - Apple 原生自适应主题（全面支持浅色 / 深色模式）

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

    /// 键盘底色（支持 5 套精选皮肤 + 苹果浅/深色自适应）
    static var background: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1C1C1E) : UIColor(goutouHex: 0xD1D4D9) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x1D1914) : UIColor(goutouHex: 0xEAE3D8) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x0F172A) : UIColor(goutouHex: 0xDCE7F2) }
        case .midnight:
            return UIColor(goutouHex: 0x12131A)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x22171D) : UIColor(goutouHex: 0xF3E2EA) }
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

    /// 军师面板卡片底色
    static var card: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x1E202B)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2C2C2E) : UIColor(goutouHex: 0xFFFFFF) }
        }
    }

    /// 键盘主键帽
    static var key: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x454548) : UIColor(goutouHex: 0xFFFFFF) }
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

    /// 键盘功能键帽
    static var function: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2C2C2E) : UIColor(goutouHex: 0xAEB4BE) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x28221B) : UIColor(goutouHex: 0xD7C9B4) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x162032) : UIColor(goutouHex: 0xB8CDE0) }
        case .midnight:
            return UIColor(goutouHex: 0x1B1D28)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2D1E26) : UIColor(goutouHex: 0xE2C4D3) }
        }
    }

    /// 军师面板次级按钮底色
    static var panelControl: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0x2A2D3D)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x3A3A3C) : UIColor(goutouHex: 0xE5E5EA) }
        }
    }

    /// 主强调色
    static var blue: UIColor {
        switch activeSkin {
        case .apple: return UIColor.systemBlue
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
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x5E5E62) : UIColor(goutouHex: 0xDCE0E6) }
        }
    }

    /// 首候选胶囊底色
    static var candidatePrimary: UIColor {
        blue.withAlphaComponent(0.16)
    }

    /// 首候选文字色
    static var candidatePrimaryText: UIColor {
        activeSkin == .midnight ? UIColor(goutouHex: 0xA5B4FC) : blue
    }

    /// 警示色
    static let warning = UIColor.systemOrange

    /// 军师品牌胶囊色
    static var brand: UIColor {
        switch activeSkin {
        case .apple, .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0xFF9F0A) : UIColor(goutouHex: 0xF58220) }
        case .aurora:
            return UIColor(goutouHex: 0x0EA5E9)
        case .midnight:
            return UIColor(goutouHex: 0x6366F1)
        case .sakura:
            return UIColor(goutouHex: 0xEC4899)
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

// MARK: - 键盘与面板通用按钮（支持连续圆角、系统键帽阴影与浅深色自适应）

final class NineKeyButton: UIButton {
    var payload: String?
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

    /// 面板卡片 / 胶囊风格：无生硬边框，使用连续圆角。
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

    /// iOS 原生键帽风格：柔和底部 1pt 阴影，无边框。
    func applyKeycapStyle(background: UIColor, cornerRadius: CGFloat = 6.5, foreground: UIColor? = nil) {
        normalColor = background
        backgroundColor = background
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = false
        layer.borderWidth = 0
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.24
        layer.shadowRadius = 0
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

// MARK: - 键盘 → 控制器的动作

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

// MARK: - 中文九键键盘（iOS 原生极简视觉）

final class NineKeyKeyboardView: UIView {

    weak var delegate: NineKeyKeyboardViewDelegate?

    private let compositionHeight: CGFloat = 32
    private let candidateHeight: CGFloat = 40
    private let bottomHeight: CGFloat = 45
    private let keySpacing: CGFloat = 6
    private let outerPadding: CGFloat = 6
    private let punctuationWidth: CGFloat = 50
    private let functionColumnWidth: CGFloat = 64

    private let showsGlobeKey: Bool
    let smartStrip = SmartReplyStripView()
    private let compositionRow = UIView()
    private let compositionLabel = UILabel()
    private let candidateScroll = UIScrollView()
    private let candidateStack = UIStackView()
    private let clearCandidateButton = NineKeyButton(type: .system)
    private let keysContainer = UIStackView()
    private var deleteRepeatTimer: Timer?
    private var spaceTrackAccumX: CGFloat = 0

    private var page: NineKeyPage = .nineKey
    private var hasRenderedKeys = false
    private var renderedCandidateSignature = ""

    private let numberRows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["ABC", "0", "⌫"],
    ]

    private let symbolRows: [[String]] = [
        ["，", "。", "？", "！"],
        ["、", "；", "：", "…"],
        ["@", "#", "￥", "&"],
        ["ABC", "%", "*", "⌫"],
    ]

    private let punctuationKeys = ["，", "。", "？", "！"]

    init(showsGlobeKey: Bool) {
        self.showsGlobeKey = showsGlobeKey
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 骨架

    private func setup() {
        backgroundColor = GoutouTheme.background

        keysContainer.axis = .vertical
        keysContainer.spacing = keySpacing
        keysContainer.distribution = .fillEqually

        let main = UIStackView(arrangedSubviews: [
            makeCompositionStrip(),
            makeCandidateBar(),
            keysContainer,
            makeBottomRow(),
        ])
        main.axis = .vertical
        main.spacing = 5
        main.translatesAutoresizingMaskIntoConstraints = false
        addSubview(main)

        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: leadingAnchor, constant: outerPadding),
            main.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -outerPadding),
            main.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            main.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    private func makeCompositionStrip() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: compositionHeight).isActive = true

        smartStrip.translatesAutoresizingMaskIntoConstraints = false
        compositionRow.translatesAutoresizingMaskIntoConstraints = false
        compositionRow.isHidden = true

        compositionLabel.font = .systemFont(ofSize: 14, weight: .medium)
        compositionLabel.textColor = GoutouTheme.secondary
        compositionLabel.lineBreakMode = .byTruncatingTail
        compositionLabel.translatesAutoresizingMaskIntoConstraints = false

        let mentor = NineKeyButton(type: .system)
        mentor.setTitle("🐶 军师", for: .normal)
        mentor.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        mentor.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        mentor.translatesAutoresizingMaskIntoConstraints = false
        mentor.accessibilityLabel = "打开狗头军师面板"
        mentor.addTarget(self, action: #selector(didTapMentor), for: .touchUpInside)

        compositionRow.addSubview(compositionLabel)
        compositionRow.addSubview(mentor)
        container.addSubview(smartStrip)
        container.addSubview(compositionRow)

        NSLayoutConstraint.activate([
            smartStrip.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            smartStrip.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            smartStrip.topAnchor.constraint(equalTo: container.topAnchor),
            smartStrip.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            compositionRow.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            compositionRow.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            compositionRow.topAnchor.constraint(equalTo: container.topAnchor),
            compositionRow.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            compositionLabel.leadingAnchor.constraint(equalTo: compositionRow.leadingAnchor, constant: 6),
            compositionLabel.trailingAnchor.constraint(lessThanOrEqualTo: mentor.leadingAnchor, constant: -8),
            compositionLabel.centerYAnchor.constraint(equalTo: compositionRow.centerYAnchor),

            mentor.trailingAnchor.constraint(equalTo: compositionRow.trailingAnchor),
            mentor.widthAnchor.constraint(equalToConstant: 70),
            mentor.topAnchor.constraint(equalTo: compositionRow.topAnchor, constant: 3),
            mentor.bottomAnchor.constraint(equalTo: compositionRow.bottomAnchor, constant: -3),
        ])
        return container
    }

    private func makeCandidateBar() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: candidateHeight).isActive = true

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.alwaysBounceHorizontal = true
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false

        candidateStack.axis = .horizontal
        candidateStack.spacing = 6
        candidateStack.alignment = .fill
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        clearCandidateButton.setTitle("清空", for: .normal)
        clearCandidateButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        clearCandidateButton.applyStyle(background: GoutouTheme.function, cornerRadius: 8)
        clearCandidateButton.accessibilityLabel = "清空"
        clearCandidateButton.addTarget(self, action: #selector(didTapClear), for: .touchUpInside)
        clearCandidateButton.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(candidateScroll)
        container.addSubview(clearCandidateButton)

        NSLayoutConstraint.activate([
            candidateScroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            candidateScroll.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            candidateScroll.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
            candidateScroll.trailingAnchor.constraint(equalTo: clearCandidateButton.leadingAnchor, constant: -6),

            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.leadingAnchor),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.trailingAnchor),
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.bottomAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.frameLayoutGuide.heightAnchor),

            clearCandidateButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            clearCandidateButton.widthAnchor.constraint(equalToConstant: 50),
            clearCandidateButton.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            clearCandidateButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
        ])
        return container
    }

    private func makeBottomRow() -> UIView {
        let row = UIView()
        row.heightAnchor.constraint(equalToConstant: bottomHeight).isActive = true

        let symbolsKey = makeFunctionKey(title: "符", action: #selector(didTapShowSymbols))
        let numbersKey = makeFunctionKey(title: "123", action: #selector(didTapShowNumbers))
        let spaceKey = makeKeycap(title: "空格", background: GoutouTheme.key, fontSize: 15, weight: .regular, action: #selector(didTapSpace))
        let spacePan = UIPanGestureRecognizer(target: self, action: #selector(handleSpacebarPan(_:)))
        spaceKey.addGestureRecognizer(spacePan)
        let languageKey = makeFunctionKey(title: "全拼", action: #selector(didTapToggleMode))
        let returnKey = makeKeycap(title: "换行", background: GoutouTheme.blue, fontSize: 14, weight: .semibold, foreground: .white, action: #selector(didTapReturn))

        let leftPair = UIStackView(arrangedSubviews: [symbolsKey, numbersKey])
        leftPair.axis = .horizontal
        leftPair.spacing = keySpacing
        leftPair.distribution = .fillEqually

        let rightPair = UIStackView(arrangedSubviews: [languageKey, returnKey])
        rightPair.axis = .horizontal
        rightPair.spacing = keySpacing
        rightPair.distribution = .fillEqually

        let outer = UIStackView()
        outer.axis = .horizontal
        outer.spacing = keySpacing
        outer.distribution = .fill
        outer.translatesAutoresizingMaskIntoConstraints = false

        if showsGlobeKey {
            let globe = makeFunctionKey(title: "🌐", fontSize: 17, action: #selector(didTapNextKeyboard))
            globe.widthAnchor.constraint(equalToConstant: 44).isActive = true
            outer.addArrangedSubview(globe)
        }
        outer.addArrangedSubview(leftPair)
        outer.addArrangedSubview(spaceKey)
        outer.addArrangedSubview(rightPair)

        row.addSubview(outer)
        NSLayoutConstraint.activate([
            outer.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            outer.topAnchor.constraint(equalTo: row.topAnchor),
            outer.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            leftPair.widthAnchor.constraint(equalTo: rightPair.widthAnchor),
            spaceKey.widthAnchor.constraint(equalTo: leftPair.widthAnchor, multiplier: 2.2 / 1.8),
        ])
        return row
    }

    // MARK: - 键盘区

    private func rebuildKeys() {
        for subview in keysContainer.arrangedSubviews {
            keysContainer.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        switch page {
        case .nineKey:
            keysContainer.addArrangedSubview(makeNineKeyArea())
        case .numbers:
            for row in numberRows {
                keysContainer.addArrangedSubview(makePageRow(row))
            }
        case .symbols:
            for row in symbolRows {
                keysContainer.addArrangedSubview(makePageRow(row))
            }
        }
    }

    private func makeNineKeyArea() -> UIView {
        let area = UIStackView()
        area.axis = .horizontal
        area.spacing = keySpacing
        area.distribution = .fill

        let punctuation = makePunctuationColumn()
        let grid = makeNumberGrid()
        let functions = makeFunctionColumn()

        area.addArrangedSubview(punctuation)
        area.addArrangedSubview(grid)
        area.addArrangedSubview(functions)

        punctuation.widthAnchor.constraint(equalToConstant: punctuationWidth).isActive = true
        functions.widthAnchor.constraint(equalToConstant: functionColumnWidth).isActive = true
        return area
    }

    private func makePunctuationColumn() -> UIView {
        let container = UIView()
        container.backgroundColor = GoutouTheme.function
        container.layer.cornerRadius = 8
        container.layer.cornerCurve = .continuous
        container.layer.masksToBounds = true

        let stack = UIStackView()
        stack.axis = .vertical
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        for symbol in punctuationKeys {
            let button = NineKeyButton(type: .system)
            button.setTitle(symbol, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 18, weight: .regular)
            button.applyStyle(background: .clear, cornerRadius: 0)
            button.payload = symbol
            button.accessibilityLabel = "标点 \(symbol)"
            button.addTarget(self, action: #selector(didTapLiteral(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        return container
    }

    private func makeNumberGrid() -> UIView {
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = keySpacing
        grid.distribution = .fillEqually

        for keys in [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]] {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = keySpacing
            row.distribution = .fillEqually
            for key in keys {
                row.addArrangedSubview(makeDigitKey(key))
            }
            grid.addArrangedSubview(row)
        }
        return grid
    }

    private func makeDigitKey(_ digit: String) -> NineKeyButton {
        let secondary = digit == "1" ? "分词" : NineKeyMapper.group(for: Character(digit)).uppercased()
        let button = makeKeycap(title: digit, background: GoutouTheme.key, fontSize: 20, weight: .regular, action: #selector(didTapDigit(_:)))
        button.payload = digit
        button.accessibilityLabel = "按键 \(digit)，包含 \(secondary)"

        guard !secondary.isEmpty else { return button }

        let title = NSMutableAttributedString(
            string: digit,
            attributes: [
                .font: UIFont.systemFont(ofSize: 20, weight: .regular),
                .foregroundColor: GoutouTheme.text,
            ]
        )
        title.append(NSAttributedString(
            string: "\n" + secondary,
            attributes: [
                .font: UIFont.systemFont(ofSize: 9.5, weight: .medium),
                .foregroundColor: GoutouTheme.secondary,
            ]
        ))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        title.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: title.length))

        button.setAttributedTitle(title, for: .normal)
        button.titleLabel?.numberOfLines = 2
        button.titleLabel?.textAlignment = .center
        return button
    }

    private func makeFunctionColumn() -> UIView {
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = keySpacing
        column.distribution = .fillEqually

        let delete = makeKeycap(title: "⌫", background: GoutouTheme.function, fontSize: 19, weight: .regular, action: #selector(didTapDelete))
        delete.accessibilityLabel = "删除"
        let retype = makeFunctionKey(title: "重输", action: #selector(didTapClear))
        let zero = makeKeycap(title: "0", background: GoutouTheme.function, fontSize: 19, weight: .regular, action: #selector(didTapZero))
        zero.accessibilityLabel = "数字 0"

        column.addArrangedSubview(delete)
        column.addArrangedSubview(retype)
        column.addArrangedSubview(zero)
        return column
    }

    private func makePageRow(_ keys: [String]) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = keySpacing
        row.distribution = .fillEqually

        for key in keys {
            let isDigit = key.count == 1 && key >= "0" && key <= "9"
            let background = isDigit ? GoutouTheme.key : GoutouTheme.function
            let button = makeKeycap(title: key, background: background, fontSize: 19, weight: .regular, action: #selector(didTapPageKey(_:)))
            button.payload = key
            if key == "ABC" {
                button.accessibilityLabel = "回到九键字母"
            } else if key == "⌫" {
                button.accessibilityLabel = "删除"
            } else {
                button.accessibilityLabel = "按键 \(key)"
            }
            row.addArrangedSubview(button)
        }
        return row
    }

    // MARK: - 候选项

    private func rebuildCandidates(_ candidates: [String], digits: String) {
        for subview in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        clearCandidateButton.alpha = digits.isEmpty ? 0.35 : 1.0
        clearCandidateButton.isEnabled = !digits.isEmpty

        if candidates.isEmpty {
            let label = UILabel()
            label.text = digits.isEmpty ? "" : "无匹配候选"
            label.font = .systemFont(ofSize: 13)
            label.textColor = GoutouTheme.secondary
            label.textAlignment = .left
            candidateStack.addArrangedSubview(label)
        } else {
            for (index, word) in candidates.enumerated() {
                candidateStack.addArrangedSubview(makeCandidateKey(word: word, primary: index == 0))
            }
        }
        candidateScroll.setContentOffset(.zero, animated: false)
    }

    private func makeCandidateKey(word: String, primary: Bool) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(word, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: primary ? 17 : 16, weight: primary ? .semibold : .regular)
        button.applyStyle(
            background: primary ? GoutouTheme.candidatePrimary : .clear,
            cornerRadius: 8,
            foreground: primary ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
        )
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        button.payload = word
        button.accessibilityLabel = "候选词 \(word)"
        button.addTarget(self, action: #selector(didTapCandidate(_:)), for: .touchUpInside)
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: word.count > 2 ? 64 : 44).isActive = true
        return button
    }

    // MARK: - 对外渲染入口

    func render(digits: String, pinyinHint: String, candidates: [String], page: NineKeyPage) {
        let isComposing = !digits.isEmpty
        compositionRow.isHidden = !isComposing
        smartStrip.isHidden = isComposing
        compositionLabel.text = compositionText(digits: digits, pinyinHint: pinyinHint, page: page)
        compositionLabel.textColor = digits.isEmpty ? GoutouTheme.secondary : GoutouTheme.text

        let signature = candidates.joined(separator: "|") + "#" + digits
        if signature != renderedCandidateSignature {
            renderedCandidateSignature = signature
            rebuildCandidates(candidates, digits: digits)
        }

        if !hasRenderedKeys || page != self.page {
            self.page = page
            hasRenderedKeys = true
            rebuildKeys()
        }
    }

    private func compositionText(digits: String, pinyinHint: String, page: NineKeyPage) -> String {
        if !digits.isEmpty {
            return pinyinHint.isEmpty ? digits : "\(digits) · \(pinyinHint)"
        }
        switch page {
        case .numbers: return "数字"
        case .symbols: return "符号"
        case .nineKey: return "九键拼音"
        }
    }

    // MARK: - 造键

    private func makeKeycap(
        title: String,
        background: UIColor,
        fontSize: CGFloat,
        weight: UIFont.Weight = .regular,
        foreground: UIColor? = nil,
        action: Selector
    ) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: fontSize, weight: weight)
        button.applyKeycapStyle(background: background, foreground: foreground)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func makeFunctionKey(title: String, fontSize: CGFloat = 13.5, action: Selector) -> NineKeyButton {
        let button = makeKeycap(title: title, background: GoutouTheme.function, fontSize: fontSize, weight: .medium, action: action)
        button.accessibilityLabel = title
        return button
    }

    // MARK: - 按键回调

    @objc private func didTapDigit(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let payload = sender.payload, let key = payload.first else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: key == "1" ? .boundary : .digit(key))
    }

    @objc private func didTapZero() {
        GoutouHaptics.light()
        delegate?.nineKeyKeyboardView(self, didTrigger: .zero)
    }

    @objc private func didTapLiteral(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let payload = sender.payload else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: .literal(payload))
    }

    @objc private func didTapCandidate(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let payload = sender.payload else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: .candidate(payload))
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

    @objc private func didTapPageKey(_ sender: NineKeyButton) {
        guard let payload = sender.payload else { return }
        switch payload {
        case "ABC":
            delegate?.nineKeyKeyboardView(self, didTrigger: .showLetters)
        case "⌫":
            delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
        default:
            delegate?.nineKeyKeyboardView(self, didTrigger: .literal(payload))
        }
    }

    @objc private func didTapDelete() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
    }

    @objc private func didTapSpace() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .space)
    }

    @objc private func didTapClear() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .clear)
    }

    @objc private func didTapShowNumbers() {
        delegate?.nineKeyKeyboardView(self, didTrigger: page == .numbers ? .showLetters : .showNumbers)
    }

    @objc private func didTapShowSymbols() {
        delegate?.nineKeyKeyboardView(self, didTrigger: page == .symbols ? .showLetters : .showSymbols)
    }

    @objc private func didTapToggleMode() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .toggleMode)
    }

    @objc private func didTapReturn() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .returnKey)
    }

    @objc private func didTapNextKeyboard() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .nextKeyboard)
    }

    @objc private func didTapMentor() {
        delegate?.nineKeyKeyboardView(self, didTrigger: .openMentor)
    }
}
