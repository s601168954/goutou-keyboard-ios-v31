import UIKit

// MARK: - 触感引擎 & 微信输入法清爽多皮肤主题

enum GoutouHaptics {
    static var isEnabled: Bool = true
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let selectGen = UISelectionFeedbackGenerator()
    private static var lastImpactTime: CFTimeInterval = 0

    static func prepare() {
        guard isEnabled else { return }
        lightGen.prepare()
        mediumGen.prepare()
        selectGen.prepare()
    }

    static func light() {
        guard isEnabled else { return }
        let now = CACurrentMediaTime()
        guard now - lastImpactTime >= 0.022 else { return }
        lastImpactTime = now
        lightGen.impactOccurred(intensity: 0.65)
        lightGen.prepare()
    }

    static func medium() {
        guard isEnabled else { return }
        lastImpactTime = CACurrentMediaTime()
        mediumGen.impactOccurred(intensity: 0.85)
        mediumGen.prepare()
    }

    static func selection() {
        guard isEnabled else { return }
        let now = CACurrentMediaTime()
        guard now - lastImpactTime >= 0.022 else { return }
        lastImpactTime = now
        selectGen.selectionChanged()
        selectGen.prepare()
    }
}

/// 2.1 滑得动：允许在 UIButton / UIControl 上起手拖拽时直接取消按钮点击并进入平滑滚动。
final class GoutouScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        true
    }
}

enum GoutouTheme {
    static var activeSkin: GoutouKeyboardSkin = .apple

    /// 键盘底色（微信输入法高对比浅灰/深炭质感 + 5 套精选皮肤）
    static var background: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x161618) : UIColor(goutouHex: 0xECEEF1) }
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

    /// 键盘主键帽（微信输入法高对比圆润微立体键帽）
    static var key: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x424247) : UIColor(goutouHex: 0xFFFFFF) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x3D352B) : UIColor(goutouHex: 0xFFFDF9) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x243248) : UIColor(goutouHex: 0xF8FBFF) }
        case .midnight:
            return UIColor(goutouHex: 0x2B2F42)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x422C39) : UIColor(goutouHex: 0xFFF9FC) }
        }
    }

    /// 键盘功能键帽（微信输入法清晰分层功能键）
    static var function: UIColor {
        switch activeSkin {
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2C2C30) : UIColor(goutouHex: 0xDCE0E6) }
        case .amber:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2A241C) : UIColor(goutouHex: 0xDDD0BC) }
        case .aurora:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x182336) : UIColor(goutouHex: 0xC4D6E8) }
        case .midnight:
            return UIColor(goutouHex: 0x1D202D)
        case .sakura:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x302029) : UIColor(goutouHex: 0xE7CAD9) }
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
            return UIColor(goutouHex: 0x424763)
        default:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x5E5E66) : UIColor(goutouHex: 0xD2D6DC) }
        }
    }

    /// 首候选胶囊底色
    static var candidatePrimary: UIColor {
        blue.withAlphaComponent(0.18)
    }

    /// 首候选文字色（深色模式采用高亮度翡翠色，确保对比度 ≥ 7:1 一眼可辨）
    static var candidatePrimaryText: UIColor {
        switch activeSkin {
        case .midnight:
            return UIColor(goutouHex: 0xA5B4FC)
        case .apple:
            return UIColor { $0.userInterfaceStyle == .dark ? UIColor(goutouHex: 0x2EE58A) : UIColor(goutouHex: 0x07C160) }
        default:
            return blue
        }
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

extension UIColor {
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

class NineKeyButton: UIButton {
    var payload: String?
    var swipeUpPayload: String?
    var normalColor: UIColor = .clear
    var pressedColor: UIColor = GoutouTheme.pressed
    private var lastStyleKey: String?
    private var unreadDot: UIView?

    /// 右上角小红点：有未读。名字里不再塞「●」这种符号
    var showsUnreadDot = false {
        didSet {
            guard showsUnreadDot != oldValue else { return }
            if showsUnreadDot, unreadDot == nil {
                let dot = UIView()
                dot.backgroundColor = .systemRed
                dot.layer.cornerRadius = 3
                dot.isUserInteractionEnabled = false
                addSubview(dot)
                unreadDot = dot
            }
            unreadDot?.isHidden = !showsUnreadDot
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        unreadDot?.frame = CGRect(x: bounds.width - 9, y: 3, width: 6, height: 6)
    }

    static func makeZeroAnim() -> NineKeyButton {
        NineKeyButton(type: .custom)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            backgroundColor = isHighlighted ? pressedColor : normalColor
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            lastStyleKey = nil
            backgroundColor = isHighlighted ? pressedColor : normalColor
        }
    }

    private static func colorKey(_ c: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if c.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return "\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255)),\(Int(a * 255))"
        }
        return c.description
    }

    /// 面板卡片 / 胶囊风格（带样式脏标记缓存，避免打字期间无意义的图层与标题色重复提交导致闪烁）
    func applyStyle(background: UIColor, cornerRadius: CGFloat = 10, foreground: UIColor? = nil) {
        let resolvedText = foreground ?? Self.defaultForeground(for: background)
        let styleKey = "p|\(Self.colorKey(background))|\(Int(cornerRadius * 10))|\(Self.colorKey(resolvedText))"
        if lastStyleKey == styleKey {
            return
        }
        lastStyleKey = styleKey
        normalColor = background
        backgroundColor = isHighlighted ? pressedColor : background
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.borderWidth = 0
        layer.shadowOpacity = 0
        setTitleColor(resolvedText, for: .normal)
    }

    /// 微信输入法键帽风格：利落 7.5pt 连续圆角 + 轻盈 0.8pt 底部投影（带脏标记缓存）
    func applyKeycapStyle(background: UIColor, cornerRadius: CGFloat = 7.5, foreground: UIColor? = nil) {
        let resolvedText = foreground ?? Self.defaultForeground(for: background)
        let styleKey = "k|\(Self.colorKey(background))|\(Int(cornerRadius * 10))|\(Self.colorKey(resolvedText))"
        if lastStyleKey == styleKey {
            return
        }
        lastStyleKey = styleKey
        normalColor = background
        backgroundColor = isHighlighted ? pressedColor : background
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = false
        layer.borderWidth = 0
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 0.4
        layer.shadowOffset = CGSize(width: 0, height: 0.8)
        setTitleColor(resolvedText, for: .normal)
    }

    private static func defaultForeground(for background: UIColor) -> UIColor {
        if background == GoutouTheme.blue || background == GoutouTheme.brand || background == GoutouTheme.warning {
            return .white
        }
        return GoutouTheme.text
    }
}

/// 2.4 专用空格键控件：不使用会误吞点击的 UIPanGestureRecognizer，直接用 GoutouSpacebarStateMachine 追踪触控：
/// - 未进入光标模式时，在按键附近抬起一律触发空格，绝不丢键；
/// - 仅无拼音时，长按（0.35s）或横向滑动 ≥ 18pt 才进入光标移动模式；
/// - 有拼音时严禁进入光标模式。
final class GoutouSpacebarButton: NineKeyButton {
    var isComposingProvider: (() -> Bool)?
    var onTouchDownRollover: (() -> Void)?
    var onSpaceTap: (() -> Void)?
    var onCursorMove: ((Int) -> Void)?

    private var stateMachine = GoutouSpacebarStateMachine()
    private var longPressWorkItem: DispatchWorkItem?

    var isInCursorModeForTesting: Bool { stateMachine.isInCursorMode }

    deinit {
        longPressWorkItem?.cancel()
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        handleBegin(at: touch.location(in: self))
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        handleMove(to: touch.location(in: self))
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        handleEnd(at: touch?.location(in: self))
    }

    override func cancelTracking(with event: UIEvent?) {
        cancelLongPress()
        isHighlighted = false
        stateMachine.cancel()
    }

    private func handleBegin(at point: CGPoint) {
        isHighlighted = true
        onTouchDownRollover?()
        let composing = isComposingProvider?() ?? false
        stateMachine.begin(at: point, isComposing: composing)
        scheduleLongPressIfNeeded(isComposing: composing)
    }

    private func handleMove(to point: CGPoint) {
        let composing = isComposingProvider?() ?? false
        let res = stateMachine.move(to: point, isComposing: composing)
        if composing || stateMachine.isInCursorMode {
            cancelLongPress()
        }
        if res.enteredCursorMode {
            GoutouHaptics.light()
        }
        if res.cursorOffset != 0 {
            GoutouHaptics.selection()
            onCursorMove?(res.cursorOffset)
        }
    }

    private func handleEnd(at point: CGPoint?) {
        cancelLongPress()
        isHighlighted = false
        if stateMachine.end(at: point) {
            onSpaceTap?()
        }
    }

    private func scheduleLongPressIfNeeded(isComposing: Bool) {
        cancelLongPress()
        guard !isComposing else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let curComposing = self.isComposingProvider?() ?? false
            if self.stateMachine.triggerLongPress(isComposing: curComposing) {
                GoutouHaptics.light()
            }
        }
        longPressWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + GoutouSpacebarStateMachine.longPressDuration, execute: work)
    }

    private func cancelLongPress() {
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
    }

    /// 空格只由状态机触发；不挂 `.touchUpInside`，否则真机每次点击会触发两次。旁白激活走这里。
    override func accessibilityActivate() -> Bool {
        onTouchDownRollover?()
        onSpaceTap?()
        return true
    }

    // 供 UIKit 自动化测试驱动真实空格状态机
    func simulateTouchBeginForTesting(at point: CGPoint) {
        handleBegin(at: point)
    }

    func simulateTouchMoveForTesting(to point: CGPoint) {
        handleMove(to: point)
    }

    func simulateLongPressFireForTesting() {
        cancelLongPress()
        let curComposing = isComposingProvider?() ?? false
        if stateMachine.triggerLongPress(isComposing: curComposing) {
            GoutouHaptics.light()
        }
    }

    func simulateTouchEndForTesting(at point: CGPoint) {
        handleEnd(at: point)
    }
}

// MARK: - 动作定义

enum NineKeyAction {
    case digit(Character)
    case replaceLastDigitWithLiteral(String)
    case boundary
    case zero
    case literal(String)
    case candidate(String)
    case selectSyllable(String)
    case delete
    case space
    case clear
    case showLetters
    case showNumbers
    case showSymbols
    case openMentor
    case toggleMode
    case newline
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

// MARK: - 微信输入法（WeType）精准比例中文九宫格
//
// - 左列：空闲时为可滚动的常用标点栏，打字时切换为拼音音节选择列。
// - 中间（3 列 × 3 行）：利落圆角 T9 键帽（2~9 支持上滑直出对应数字）
// - 右列：⌫、重输/换行、2 行高主操作键（发送/换行）
// - 底行：符 | 123 | [🌐] | 空格（左右滑动移光标） | 中/英

final class NineKeyKeyboardView: UIView, UIInputViewAudioFeedback {

    var enableInputClicksWhenVisible: Bool { true }

    weak var delegate: NineKeyKeyboardViewDelegate?
    var isComposingProvider: (() -> Bool)?

    private let showsGlobeKey: Bool
    private let keySpacing: CGFloat = 4.5
    private let outerPadding: CGFloat = 5

    private let punctuationScroll = GoutouScrollView()
    private let syllableScroll = GoutouScrollView()
    private let syllableStack = UIStackView()
    private var lastSyllableSignature = ""
    /// 左侧拼音列复用池：快速打字期间零销毁重建视图，保证丝滑流畅
    private var syllableButtonsPool: [NineKeyButton] = []
    private var syllableDividersPool: [UIView] = []

    private let contextRightButton = NineKeyButton(type: .custom)
    private let returnButton = NineKeyButton(type: .custom)
    private var spaceButtonRef: GoutouSpacebarButton?
    private var deleteRepeatTimer: Timer?
    private var deleteRepeatTickCount: Int = 0
    private var deleteRepeatGuard = GoutouDeleteRepeatGuard()
    private var isComposingState = false
    /// 缓存主键盘所有可点击键帽，供零死区最近键路由（O(16) 微秒级几何吸附，彻底消灭键缝漏按）
    private var hitTargetKeys: [UIControl] = []
    /// 记录每个 T9 键帽触点起始坐标（仅空闲非拼写态允许严格垂直上滑 ≥44pt 直出数字 2~9，拼写连打期间彻底禁用防误触 `8e`/`9mo`！）
    private var t9TouchStartPoint: [ObjectIdentifier: CGPoint] = [:]
    private var t9SwipedUp: Set<ObjectIdentifier> = []
    private var lastTouchDownKeyID: ObjectIdentifier?
    /// 供测试与内部核验：触发此次按键时是否已经处于拼写缓冲态（用于彻底隔离拼写态误滑）
    private var t9StartedWhileComposing: Set<ObjectIdentifier> = []

    private let leftPunctuations = ["，", "。", "？", "！", "/", "、", "：", "；", "…", "～", "「", "」", "（", "）"]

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

    func setReturnTitle(_ title: String, emphasized: Bool = false) {
        UIView.performWithoutAnimation {
            if returnButton.title(for: .normal) != title {
                returnButton.setTitle(title, for: .normal)
            }
            if emphasized {
                returnButton.applyKeycapStyle(background: GoutouTheme.brand, cornerRadius: 8.5, foreground: .white)
            } else {
                returnButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 8.5, foreground: GoutouTheme.text)
            }
        }
    }

    func render(
        digits: String,
        pinyinHint: String,
        candidates: [String],
        page: NineKeyPage,
        syllableOptions: [String] = [],
        lockedSyllable: String? = nil,
        lockedSyllables: [String] = []
    ) {
        let composing = !digits.isEmpty
        if composing != isComposingState {
            isComposingState = composing
            updateContextRightButton()
            punctuationScroll.isHidden = composing
            syllableScroll.isHidden = !composing
        }
        if composing {
            let lockedJoined = lockedSyllables.joined(separator: "'")
            let sig = lockedJoined + "|" + (lockedSyllable ?? "") + "#" + syllableOptions.joined(separator: "|")
            if sig != lastSyllableSignature {
                lastSyllableSignature = sig
                rebuildSyllableColumn(options: syllableOptions, locked: lockedSyllable, lockedChain: lockedSyllables)
            }
        }
    }

    private func updateContextRightButton() {
        let nextTitle = isComposingState ? "重输" : "换行"
        UIView.performWithoutAnimation {
            if contextRightButton.title(for: .normal) != nextTitle {
                contextRightButton.setTitle(nextTitle, for: .normal)
            }
            contextRightButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .medium)
            contextRightButton.accessibilityLabel = isComposingState ? "重输拼音" : "换行"
            contextRightButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        }
    }

    // MARK: - 搭建微信输入法九宫格骨架

    private func setup() {
        backgroundColor = GoutouTheme.background

        let mainHStack = UIStackView()
        mainHStack.axis = .horizontal
        mainHStack.spacing = keySpacing
        mainHStack.alignment = .fill
        mainHStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mainHStack)

        // 1. 最左列：上 3 行高「标点/拼音自适应列」 + 底行「符」键
        let leftCol = UIStackView()
        leftCol.axis = .vertical
        leftCol.spacing = keySpacing

        let leftCard = makeLeftDynamicCard()
        let symbolKey = makeFunctionKey(title: "符", fontSize: 14, action: #selector(didTapShowSymbols))
        leftCol.addArrangedSubview(leftCard)
        leftCol.addArrangedSubview(symbolKey)
        leftCard.heightAnchor.constraint(equalTo: symbolKey.heightAnchor, multiplier: 3, constant: keySpacing * 2).isActive = true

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

        // 3. 最右列：⌫（1 行）+ 重输/换行（1 行）+ 发送/换行（2 行高主按钮）
        let rightCol = UIStackView()
        rightCol.axis = .vertical
        rightCol.spacing = keySpacing

        let deleteKey = makeDeleteKey()
        contextRightButton.addTarget(self, action: #selector(didTapContextRight), for: .touchUpInside)
        updateContextRightButton()

        returnButton.setTitle("换行", for: .normal)
        returnButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        returnButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 8.5, foreground: GoutouTheme.text)
        returnButton.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)

        rightCol.addArrangedSubview(deleteKey)
        rightCol.addArrangedSubview(contextRightButton)
        rightCol.addArrangedSubview(returnButton)

        deleteKey.heightAnchor.constraint(equalTo: contextRightButton.heightAnchor).isActive = true
        returnButton.heightAnchor.constraint(equalTo: deleteKey.heightAnchor, multiplier: 2, constant: keySpacing).isActive = true

        mainHStack.addArrangedSubview(leftCol)
        mainHStack.addArrangedSubview(centerCol)
        mainHStack.addArrangedSubview(rightCol)

        // 注册全部主键盘键帽到零死区吸附池（触点落入键缝自动路由给距离最近的按键）
        hitTargetKeys.append(contentsOf: [symbolKey, deleteKey, contextRightButton, returnButton])

        // 320pt 时两侧为 52/60pt，390pt 时为 56/64pt。横屏限制上限，余宽由中间三列平分。
        let growth: CGFloat = 4 / 70
        let symbolWidth = leftCol.widthAnchor.constraint(
            equalTo: widthAnchor, multiplier: growth, constant: 52 - 320 * growth
        )
        symbolWidth.priority = UILayoutPriority(998)
        NSLayoutConstraint.activate([
            symbolWidth,
            leftCol.widthAnchor.constraint(lessThanOrEqualToConstant: 62),
            rightCol.widthAnchor.constraint(equalTo: leftCol.widthAnchor, constant: 8),
            mainHStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: outerPadding),
            mainHStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -outerPadding),
            mainHStack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            mainHStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }

    /// 零死区智能触控路由：手指落入键与键之间的 4.5pt 空白缝隙时，自动吸附给几何距离最近的键帽，彻底消灭盲打漏键！
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        let direct = super.hitTest(point, with: event)
        if let hit = direct, hit !== self,
           (hit is UIControl || hit is UIScrollView || hit.superview is UIScrollView
            || hit.isDescendant(of: punctuationScroll) || hit.isDescendant(of: syllableScroll)) {
            return hit
        }
        // 落入空白键缝：在 18pt 半径内找距离最近的可见按键
        var bestKey: UIControl?
        var bestDistSq: CGFloat = 18 * 18
        for key in hitTargetKeys where !key.isHidden && key.isEnabled && key.alpha > 0.01 {
            let rect = key.convert(key.bounds, to: self)
            let clampedX = min(max(point.x, rect.minX), rect.maxX)
            let clampedY = min(max(point.y, rect.minY), rect.maxY)
            let dx = point.x - clampedX
            let dy = point.y - clampedY
            let distSq = dx * dx + dy * dy
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestKey = key
            }
        }
        return bestKey ?? direct
    }

    /// 微信输入法九宫格左列：空闲显示标点，打字瞬间切换为拼音音节选择列！
    private func makeLeftDynamicCard() -> UIView {
        let card = UIView()
        card.backgroundColor = GoutouTheme.function
        card.layer.cornerRadius = 7.5
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true

        // A. 标点滚动条（关闭 delaysContentTouches 消除 150ms 点按延迟）
        punctuationScroll.showsVerticalScrollIndicator = false
        punctuationScroll.alwaysBounceVertical = true
        punctuationScroll.delaysContentTouches = false
        punctuationScroll.canCancelContentTouches = true
        punctuationScroll.translatesAutoresizingMaskIntoConstraints = false

        let puncStack = UIStackView()
        puncStack.axis = .vertical
        puncStack.spacing = 0
        puncStack.translatesAutoresizingMaskIntoConstraints = false
        punctuationScroll.addSubview(puncStack)

        for (index, symbol) in leftPunctuations.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(symbol, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 17, weight: .regular)
            btn.payload = symbol
            btn.applyStyle(background: .clear, cornerRadius: 0)
            btn.heightAnchor.constraint(equalToConstant: 34).isActive = true
            btn.addTarget(self, action: #selector(didTapLiteral(_:)), for: .touchUpInside)
            puncStack.addArrangedSubview(btn)

            if index < leftPunctuations.count - 1 {
                let sep = UIView()
                sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.24)
                sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                puncStack.addArrangedSubview(sep)
            }
        }

        // B. 拼音音节选择列（打字时自动显现，0ms 瞬响应）
        syllableScroll.showsVerticalScrollIndicator = false
        syllableScroll.alwaysBounceVertical = true
        syllableScroll.delaysContentTouches = false
        syllableScroll.canCancelContentTouches = true
        syllableScroll.isHidden = true
        syllableScroll.translatesAutoresizingMaskIntoConstraints = false

        syllableStack.axis = .vertical
        syllableStack.spacing = 0
        syllableStack.translatesAutoresizingMaskIntoConstraints = false
        syllableScroll.addSubview(syllableStack)

        card.addSubview(punctuationScroll)
        card.addSubview(syllableScroll)

        NSLayoutConstraint.activate([
            punctuationScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            punctuationScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            punctuationScroll.topAnchor.constraint(equalTo: card.topAnchor),
            punctuationScroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            puncStack.leadingAnchor.constraint(equalTo: punctuationScroll.contentLayoutGuide.leadingAnchor),
            puncStack.trailingAnchor.constraint(equalTo: punctuationScroll.contentLayoutGuide.trailingAnchor),
            puncStack.topAnchor.constraint(equalTo: punctuationScroll.contentLayoutGuide.topAnchor),
            puncStack.bottomAnchor.constraint(equalTo: punctuationScroll.contentLayoutGuide.bottomAnchor),
            puncStack.widthAnchor.constraint(equalTo: punctuationScroll.frameLayoutGuide.widthAnchor),

            syllableScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            syllableScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            syllableScroll.topAnchor.constraint(equalTo: card.topAnchor),
            syllableScroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            syllableStack.leadingAnchor.constraint(equalTo: syllableScroll.contentLayoutGuide.leadingAnchor),
            syllableStack.trailingAnchor.constraint(equalTo: syllableScroll.contentLayoutGuide.trailingAnchor),
            syllableStack.topAnchor.constraint(equalTo: syllableScroll.contentLayoutGuide.topAnchor),
            syllableStack.bottomAnchor.constraint(equalTo: syllableScroll.contentLayoutGuide.bottomAnchor),
            syllableStack.widthAnchor.constraint(equalTo: syllableScroll.frameLayoutGuide.widthAnchor),
        ])
        return card
    }

    private func rebuildSyllableColumn(options: [String], locked: String?, lockedChain: [String] = []) {
        // 若用户已锁定 1 段以上音节，在左栏顶部置顶「‹ 上一音节」可点回退芯片，紧接着展示后续音节列表，选完前面秒选后面！
        var rows: [(title: String, payload: String, isUndoChip: Bool, isSelected: Bool)] = []
        if let lastLocked = lockedChain.last {
            rows.append(("‹ \(lastLocked)", NineKeyInputEngine.undoLockToken, true, true))
        }
        for syl in options {
            let selected = (locked == syl && lockedChain.isEmpty)
            rows.append((syl, syl, false, selected))
        }

        let count = rows.count
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        UIView.performWithoutAnimation {
            while syllableButtonsPool.count < count {
                let idx = syllableButtonsPool.count
                if idx > 0 {
                    let sep = UIView()
                    sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.24)
                    sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                    syllableDividersPool.append(sep)
                    syllableStack.addArrangedSubview(sep)
                }
                let btn = NineKeyButton(type: .custom)
                btn.isExclusiveTouch = false
                btn.titleLabel?.adjustsFontSizeToFitWidth = true
                btn.titleLabel?.minimumScaleFactor = 0.72
                btn.heightAnchor.constraint(equalToConstant: 28).isActive = true
                btn.addTarget(self, action: #selector(didTapSyllable(_:)), for: .touchUpInside)
                syllableButtonsPool.append(btn)
                syllableStack.addArrangedSubview(btn)
            }

            for idx in 0..<syllableButtonsPool.count {
                let btn = syllableButtonsPool[idx]
                let visible = idx < count
                if idx > 0 {
                    let sep = syllableDividersPool[idx - 1]
                    if sep.isHidden != !visible { sep.isHidden = !visible }
                }
                if btn.isHidden != !visible { btn.isHidden = !visible }
                guard visible else { continue }

                let row = rows[idx]
                if btn.payload != row.payload || btn.title(for: .normal) != row.title {
                    btn.setTitle(row.title, for: .normal)
                    btn.payload = row.payload
                }
                let targetFont = UIFont.systemFont(ofSize: row.title.count >= 5 ? 12 : 14, weight: row.isSelected ? .bold : .medium)
                if btn.titleLabel?.font != targetFont {
                    btn.titleLabel?.font = targetFont
                }
                btn.applyStyle(
                    background: row.isUndoChip ? GoutouTheme.brand.withAlphaComponent(0.20) : (row.isSelected ? GoutouTheme.candidatePrimary : .clear),
                    cornerRadius: 0,
                    foreground: row.isSelected ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                )
            }
            syllableStack.layoutIfNeeded()
        }
        CATransaction.commit()
        if syllableScroll.contentOffset.y != 0 {
            syllableScroll.setContentOffset(.zero, animated: false)
        }
    }

    private func makeT9Key(digit: String, letters: String) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.isExclusiveTouch = false
        btn.payload = digit
        btn.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7.5)
        btn.accessibilityLabel = digit == "1" ? "分词" : letters

        // 纯净居中大字，彻底去除九宫格角落数字，字母加微字距更舒展易认
        let mainLabel = UILabel()
        if digit == "1" {
            mainLabel.text = letters
            mainLabel.font = .systemFont(ofSize: 14, weight: .medium)
            mainLabel.textColor = GoutouTheme.secondary
        } else {
            mainLabel.attributedText = NSAttributedString(
                string: letters,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 17, weight: .medium),
                    .foregroundColor: GoutouTheme.text,
                    .kern: 0.8,
                ]
            )
        }
        mainLabel.textAlignment = .center
        mainLabel.isUserInteractionEnabled = false
        mainLabel.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(mainLabel)

        NSLayoutConstraint.activate([
            mainLabel.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
            mainLabel.centerYAnchor.constraint(equalTo: btn.centerYAnchor, constant: digit == "1" ? 0 : 2),
        ])

        // v5.0.9：右上角极轻 2~9 数字微提示，让用户一眼发现「上滑直出数字」绝不打扰主字母视觉
        if digit != "1" {
            let subDigit = UILabel()
            subDigit.text = digit
            subDigit.font = .systemFont(ofSize: 8.5, weight: .medium)
            subDigit.textColor = GoutouTheme.secondary.withAlphaComponent(0.45)
            subDigit.isUserInteractionEnabled = false
            subDigit.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(subDigit)
            NSLayoutConstraint.activate([
                subDigit.topAnchor.constraint(equalTo: btn.topAnchor, constant: 2.5),
                subDigit.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -4.5),
            ])
        }

        // 微信输入法级 0ms 零延迟按下即入字 + 双拇指无缝 rollover + 上滑 ≥24pt 直出数字 2~9！
        btn.swipeUpPayload = (digit != "1") ? digit : nil
        btn.addTarget(self, action: #selector(didTouchDownDigit(_:forEvent:)), for: .touchDown)
        btn.addTarget(self, action: #selector(didDragDigit(_:forEvent:)), for: [.touchDragInside, .touchDragOutside])
        btn.addTarget(self, action: #selector(didFinishDigit(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        hitTargetKeys.append(btn)
        return btn
    }

    private func makeCenterBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = keySpacing
        row.alignment = .fill

        let numKey = makeFunctionKey(title: "123", fontSize: 13.5, action: #selector(didTapShowNumbers))
        numKey.widthAnchor.constraint(equalToConstant: 44).isActive = true
        row.addArrangedSubview(numKey)
        hitTargetKeys.append(numKey)

        if showsGlobeKey {
            let globe = makeFunctionKey(title: "🌐", fontSize: 15, action: #selector(didTapNextKeyboard))
            globe.widthAnchor.constraint(equalToConstant: 34).isActive = true
            row.addArrangedSubview(globe)
            hitTargetKeys.append(globe)
        }

        let spaceKey = GoutouSpacebarButton(type: .custom)
        spaceKey.setTitle("空格", for: .normal)
        spaceKey.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
        spaceKey.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7.5)
        spaceKey.isComposingProvider = { [weak self] in
            guard let self else { return false }
            return self.isComposingProvider?() ?? self.isComposingState
        }
        spaceKey.onSpaceTap = { [weak self] in
            self?.didTapSpace()
        }
        spaceKey.onCursorMove = { [weak self] offset in
            guard let self else { return }
            self.delegate?.nineKeyKeyboardView(self, didTrigger: .moveCursor(offset))
        }
        spaceButtonRef = spaceKey
        row.addArrangedSubview(spaceKey)
        hitTargetKeys.append(spaceKey)
        // 带地球键的小键盘优先保留空格的点击和滑动区域。
        let minimumSpace = spaceKey.widthAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minimumSpace.priority = UILayoutPriority(999)
        minimumSpace.isActive = true

        let modeKey = NineKeyButton(type: .system)
        modeKey.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        let attr = NSMutableAttributedString(
            string: "中",
            attributes: [.font: UIFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: GoutouTheme.text]
        )
        attr.append(NSAttributedString(
            string: "/英",
            attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: GoutouTheme.secondary]
        ))
        modeKey.setAttributedTitle(attr, for: .normal)
        modeKey.addTarget(self, action: #selector(didTapToggleMode), for: .touchUpInside)
        modeKey.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(modeKey)
        hitTargetKeys.append(modeKey)

        return row
    }

    private func makeDeleteKey() -> NineKeyButton {
        let del = NineKeyButton(type: .system)
        del.setTitle("⌫", for: .normal)
        del.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        del.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7.5)
        del.addTarget(self, action: #selector(didTapDelete), for: .touchDown)
        del.addTarget(self, action: #selector(didEndDeleteTouch), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleDeleteLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        del.addGestureRecognizer(longPress)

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

    @objc private func didTouchDownDigit(_ sender: NineKeyButton, forEvent event: UIEvent?) {
        let keyID = ObjectIdentifier(sender)
        lastTouchDownKeyID = keyID
        t9SwipedUp.remove(keyID)
        if isComposingState {
            t9StartedWhileComposing.insert(keyID)
        } else {
            t9StartedWhileComposing.remove(keyID)
        }
        if let touch = event?.touches(for: sender)?.first {
            t9TouchStartPoint[keyID] = touch.location(in: self)
        }
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.key)
        guard let payload = sender.payload, let key = payload.first else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: key == "1" ? .boundary : .digit(key))
    }

    /// v5.0.15：彻底根治连打 `8e`/`9mo`/莫名提交——
    /// 1. 按键开始时若已处于拼写态，严禁上滑替换数字（大拇指从 8/9 抬手去按 3/6 绝不再误触）；
    /// 2. 即使空闲起手，也必须严格垂直上滑 `dy >= 44pt` 且水平偏移 `abs(dx) <= dy * 0.45` 才触发直出数字！
    @objc private func didDragDigit(_ sender: NineKeyButton, forEvent event: UIEvent?) {
        guard let swipeDigit = sender.swipeUpPayload else { return }
        let keyID = ObjectIdentifier(sender)
        guard keyID == lastTouchDownKeyID,
              !t9SwipedUp.contains(keyID),
              !t9StartedWhileComposing.contains(keyID),
              let start = t9TouchStartPoint[keyID],
              let touch = event?.touches(for: sender)?.first else { return }
        let cur = touch.location(in: self)
        let dy = start.y - cur.y
        let dx = abs(cur.x - start.x)
        if dy >= 44 && dx <= dy * 0.45 {
            t9SwipedUp.insert(keyID)
            GoutouHaptics.medium()
            WeTypeSoundPlayer.shared.play(.space)
            delegate?.nineKeyKeyboardView(self, didTrigger: .replaceLastDigitWithLiteral(swipeDigit))
        }
    }

    @objc private func didFinishDigit(_ sender: NineKeyButton) {
        let keyID = ObjectIdentifier(sender)
        t9TouchStartPoint.removeValue(forKey: keyID)
        t9SwipedUp.remove(keyID)
        t9StartedWhileComposing.remove(keyID)
    }

    /// 供自动化测试验证上滑出数字防误触门禁。
    static func shouldTriggerSwipeUpDigit(startedWhileComposing: Bool, dy: CGFloat, dx: CGFloat) -> Bool {
        guard !startedWhileComposing else { return false }
        return dy >= 44 && abs(dx) <= dy * 0.45
    }

    @objc private func didTapSyllable(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        WeTypeSoundPlayer.shared.play(.key)
        guard let syl = sender.payload else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: .selectSyllable(syl))
    }

    @objc private func didTapLiteral(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.key)
        guard let payload = sender.payload else { return }
        delegate?.nineKeyKeyboardView(self, didTrigger: .literal(payload))
    }

    private func currentComposingFlag() -> Bool {
        isComposingProvider?() ?? isComposingState
    }

    @objc private func didTapDelete() {
        deleteRepeatGuard.beginPress(isComposing: currentComposingFlag())
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
    }

    @objc private func didEndDeleteTouch() {
        stopDeleteRepeat()
        deleteRepeatGuard.endPress()
    }

    @objc private func didSwipeLeftDelete() {
        stopDeleteRepeat()
        deleteRepeatGuard.endPress()
        GoutouHaptics.medium()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.nineKeyKeyboardView(self, didTrigger: .clear)
    }

    private func stopDeleteRepeat() {
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
        deleteRepeatTickCount = 0
    }

    /// 3 阶加速连续退格（2.7：从拼音开始的长按，删到拼音空即止，须重新按才删正文）
    @objc private func handleDeleteLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopDeleteRepeat()
            guard deleteRepeatGuard.shouldContinueRepeat(isCurrentlyComposing: currentComposingFlag()) else { return }
            startDeleteRepeat(interval: 0.085)
        case .ended, .cancelled, .failed:
            stopDeleteRepeat()
            deleteRepeatGuard.endPress()
        default:
            break
        }
    }

    private func performDeleteRepeatTick() -> Bool {
        guard deleteRepeatGuard.shouldContinueRepeat(isCurrentlyComposing: currentComposingFlag()) else {
            stopDeleteRepeat()
            return false
        }
        deleteRepeatTickCount += 1
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.nineKeyKeyboardView(self, didTrigger: .delete)
        return true
    }

    private func startDeleteRepeat(interval: TimeInterval) {
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.performDeleteRepeatTick() else { return }
            if self.deleteRepeatTickCount == 6 {
                self.startDeleteRepeat(interval: 0.045)
            } else if self.deleteRepeatTickCount == 18 {
                self.startDeleteRepeat(interval: 0.025)
            }
        }
    }

    @objc private func didTapContextRight() {
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.space)
        if isComposingState {
            delegate?.nineKeyKeyboardView(self, didTrigger: .clear)
        } else {
            delegate?.nineKeyKeyboardView(self, didTrigger: .newline)
        }
    }

    @objc private func didTapSpace() {
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.space)
        delegate?.nineKeyKeyboardView(self, didTrigger: .space)
    }

    // MARK: - 测试辅助（直连生产状态与真实控件）
    var spaceButtonForTesting: GoutouSpacebarButton? { spaceButtonRef }
    var returnButtonTitleForTesting: String? { returnButton.title(for: .normal) }
    var contextRightButtonTitleForTesting: String? { contextRightButton.title(for: .normal) }

    func simulateDeleteLongPressForTesting(ticks: Int, releaseAfter: Bool = true) {
        didTapDelete()
        for _ in 0..<ticks {
            if !performDeleteRepeatTick() { break }
        }
        if releaseAfter {
            didEndDeleteTouch()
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
