import UIKit

/// 微信输入法（WeType）标准 26 键全拼 & 英文布局框架：
/// - 键帽双层标注：居中主字母 + 右上角淡色副数字/符号（q-p 对应 1-0，a-l/z-m 对应高频标点）；
/// - 微信输入法标志性「上滑快输」：手指在任意字母键帽上轻向上滑（≥18pt），气泡实时切到副字符，松手直接上屏；
/// - 空格键滑动移光标、删除键长按加速删 + 左滑清空当前拼音、底行严格对齐微信输入法（符 | 123 | 空格 | 中/英 | 发送）。
enum FullKeyboardAction {
    case letter(Character)
    case literal(String)
    case candidate(String)
    case space
    case delete
    case shift
    case returnKey
    case toggleMode
    case showSymbols
    case showNumbers
    case nextKeyboard
    case moveCursor(Int)
    case clearComposing
    case boundary
}

protocol FullPinyinKeyboardViewDelegate: AnyObject {
    func fullKeyboard(_ view: FullPinyinKeyboardView, didTrigger action: FullKeyboardAction)
}

final class FullPinyinKeyboardView: UIView, UIInputViewAudioFeedback {

    var enableInputClicksWhenVisible: Bool { true }

    weak var delegate: FullPinyinKeyboardViewDelegate?
    var keyPopupEnabled = true
    var isComposingProvider: (() -> Bool)?

    private let isChineseMode: Bool
    private let showsGlobeKey: Bool
    private var shiftOn = false

    private let rowsStack = UIStackView()
    private let returnButton = NineKeyButton(type: .custom)
    private let keyPopover = WeTypeKeyPopover()
    private weak var activeTrackingKey: WeTypeSwipeKey?
    private var deleteTimer: Timer?
    private var deleteTickCount: Int = 0
    private var deleteRepeatGuard = GoutouDeleteRepeatGuard()
    private var spaceButtonRef: GoutouSpacebarButton?
    /// 缓存全部 26 个字母键与功能键：1) Shift 原地 0ms 刷新绝不销毁重建视图；2) 零死区最近键几何路由！
    private var swipeKeys: [WeTypeSwipeKey] = []
    private var hitTargetKeys: [UIControl] = []
    private weak var shiftButton: NineKeyButton?
    private weak var symbolButtonRef: NineKeyButton?
    private weak var numberButtonRef: NineKeyButton?
    private weak var modeButtonRef: NineKeyButton?
    private weak var boundaryOrShiftButtonRef: NineKeyButton?
    private weak var deleteButtonRef: NineKeyButton?

    /// 微信输入法经典 26 键双层键帽映射（主字符 + 上滑副字符）
    private let row1: [(String, String)] = [
        ("q", "1"), ("w", "2"), ("e", "3"), ("r", "4"), ("t", "5"),
        ("y", "6"), ("u", "7"), ("i", "8"), ("o", "9"), ("p", "0"),
    ]
    private let row2: [(String, String)] = [
        ("a", "@"), ("s", "#"), ("d", "￥"), ("f", "%"), ("g", "&"),
        ("h", "*"), ("j", "("), ("k", ")"), ("l", "："),
    ]
    private let row3: [(String, String)] = [
        ("z", "，"), ("x", "。"), ("c", "？"), ("v", "！"),
        ("b", "“"), ("n", "”"), ("m", "、"),
    ]
    private let row2En: [(String, String)] = [
        ("a", "@"), ("s", "#"), ("d", "$"), ("f", "%"), ("g", "&"),
        ("h", "*"), ("j", "("), ("k", ")"), ("l", ":"),
    ]
    private let row3En: [(String, String)] = [
        ("z", "-"), ("x", "_"), ("c", "/"), ("v", "?"),
        ("b", "!"), ("n", ","), ("m", "."),
    ]

    init(isChineseMode: Bool, showsGlobeKey: Bool) {
        self.isChineseMode = isChineseMode
        self.showsGlobeKey = showsGlobeKey
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        deleteTimer?.invalidate()
    }

    /// 2.5 26 键上滑符号防误触门禁：沿用九宫格规则（无拼音、dy >= 44pt 且明显向上）。
    static func shouldTriggerSwipeUpSymbol(startedWhileComposing: Bool, dy: CGFloat, dx: CGFloat) -> Bool {
        guard !startedWhileComposing else { return false }
        return dy >= 44 && abs(dx) <= dy * 0.45
    }

    /// 2.2 任意键按下时，先把还没抬起的字母键结算掉，杜绝快打倒序/乱序。
    @objc func flushActiveKeyForRollover() {
        if let prev = activeTrackingKey {
            activeTrackingKey = nil
            prev.commitEarlyForRollover()
        }
    }

    func setReturnTitle(_ title: String, emphasized: Bool = false) {
        UIView.performWithoutAnimation {
            if returnButton.title(for: .normal) != title {
                returnButton.setTitle(title, for: .normal)
            }
            if emphasized {
                returnButton.applyKeycapStyle(background: GoutouTheme.brand, cornerRadius: 6.5, foreground: .white)
            } else {
                returnButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 6.5, foreground: GoutouTheme.text)
            }
        }
    }

    func setShift(_ on: Bool) {
        guard shiftOn != on || shiftButton != nil else { return }
        shiftOn = on
        // 0ms 原地刷新大小写与 Shift 键外观，彻底告别切换大小写重建 40 个视图导致的卡顿闪烁！
        if !isChineseMode {
            for key in swipeKeys {
                key.setUppercased(on)
            }
            if let shiftBtn = shiftButton {
                shiftBtn.setTitle(on ? "⬆︎" : "⇧", for: .normal)
                shiftBtn.applyKeycapStyle(background: on ? GoutouTheme.key : GoutouTheme.function, cornerRadius: 6.5)
            }
        }
    }

    private func setup() {
        backgroundColor = GoutouTheme.background
        // 允许顶行（q-p）的按键预览气泡像苹果原生键盘一样自然浮出至顶栏区域，不再被裁切或隐藏！
        clipsToBounds = false

        rowsStack.axis = .vertical
        rowsStack.spacing = 5.5
        rowsStack.distribution = .fillEqually
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)

        keyPopover.isHidden = true
        addSubview(keyPopover)

        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            rowsStack.topAnchor.constraint(equalTo: topAnchor, constant: 2.5),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2.5),
        ])

        rebuildKeys()
    }

    /// 零死区智能触控路由：手指落在键缝或中排左右 15pt 空白边缘时，自动精准吸附至几何距离最近的按键，彻底消灭漏键！
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        let direct = super.hitTest(point, with: event)
        if let hit = direct, hit !== self, hit is UIControl {
            return hit
        }
        var bestKey: UIControl?
        var bestDistSq: CGFloat = 24 * 24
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

    private func rebuildKeys() {
        swipeKeys.removeAll(keepingCapacity: true)
        hitTargetKeys.removeAll(keepingCapacity: true)
        shiftButton = nil
        for v in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        rowsStack.addArrangedSubview(makeDualRow(row1))
        rowsStack.addArrangedSubview(makeIndentedMiddleRow(isChineseMode ? row2 : row2En))
        rowsStack.addArrangedSubview(makeThirdRow(isChineseMode ? row3 : row3En))
        rowsStack.addArrangedSubview(makeWeTypeBottomRow())
    }

    private func makeDualRow(_ specs: [(String, String)]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually

        for (main, alt) in specs {
            let displayMain = (!isChineseMode && shiftOn) ? main.uppercased() : main
            let key = WeTypeSwipeKey(mainText: displayMain, subText: alt)
            key.isComposingProvider = { [weak self] in
                self?.isComposingProvider?() ?? false
            }
            key.onTouchDown = { [weak self, weak key] in
                guard let self, let key else { return }
                // 双拇指高速连打 rollover：后指按下新键时若前键尚未抬手，立刻先结算前键主字符，杜绝快打丢字或倒序！
                if let prev = self.activeTrackingKey, prev !== key {
                    self.activeTrackingKey = nil
                    prev.commitEarlyForRollover()
                }
                self.activeTrackingKey = key
            }
            key.onPreview = { [weak self] text, keyView in
                guard let self, self.keyPopupEnabled else { return }
                let rect = keyView.convert(keyView.bounds, to: self)
                self.keyPopover.show(text: text, above: rect, in: self.bounds)
            }
            key.onEndPreview = { [weak self, weak key] in
                guard let self else { return }
                if self.activeTrackingKey === key {
                    self.activeTrackingKey = nil
                    self.keyPopover.hide()
                } else if self.activeTrackingKey == nil {
                    self.keyPopover.hide()
                }
            }
            key.onCommitMain = { [weak self] text in
                guard let self, let ch = text.first else { return }
                self.delegate?.fullKeyboard(self, didTrigger: .letter(ch))
            }
            key.onCommitSub = { [weak self] sub in
                guard let self else { return }
                self.delegate?.fullKeyboard(self, didTrigger: .literal(sub))
            }
            swipeKeys.append(key)
            hitTargetKeys.append(key)
            row.addArrangedSubview(key)
        }
        return row
    }

    private func makeIndentedMiddleRow(_ specs: [(String, String)]) -> UIView {
        let wrap = UIView()
        let row = makeDualRow(specs)
        row.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: wrap.topAnchor),
            row.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 15),
            row.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -15),
        ])
        return wrap
    }

    private func makeThirdRow(_ specs: [(String, String)]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4.5
        row.alignment = .fill

        let leftKey: NineKeyButton
        if isChineseMode {
            leftKey = makeFuncKey(title: "分词", fontSize: 13, action: #selector(didTapBoundary))
        } else {
            leftKey = makeFuncKey(
                title: shiftOn ? "⬆︎" : "⇧",
                fontSize: 16.5,
                background: shiftOn ? GoutouTheme.key : GoutouTheme.function,
                action: #selector(didTapShift)
            )
            shiftButton = leftKey
        }
        leftKey.widthAnchor.constraint(equalToConstant: 40).isActive = true
        boundaryOrShiftButtonRef = leftKey
        row.addArrangedSubview(leftKey)
        hitTargetKeys.append(leftKey)

        row.addArrangedSubview(makeDualRow(specs))

        let del = makeDeleteKey()
        del.widthAnchor.constraint(equalToConstant: 40).isActive = true
        deleteButtonRef = del
        row.addArrangedSubview(del)
        hitTargetKeys.append(del)
        return row
    }

    /// 微信输入法 26 键标准底行：符 | 123 | [🌐] | 空格（滑动移光标） | 中/英 | 发送/换行
    private func makeWeTypeBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4.5

        let symBtn = makeFuncKey(title: "符", fontSize: 14, action: #selector(didTapShowSymbols))
        symBtn.widthAnchor.constraint(equalToConstant: 38).isActive = true
        symbolButtonRef = symBtn
        row.addArrangedSubview(symBtn)
        hitTargetKeys.append(symBtn)

        let numBtn = makeFuncKey(title: "123", fontSize: 13.5, action: #selector(didTapShowNumbers))
        numBtn.widthAnchor.constraint(equalToConstant: 42).isActive = true
        numberButtonRef = numBtn
        row.addArrangedSubview(numBtn)
        hitTargetKeys.append(numBtn)

        if showsGlobeKey {
            let globe = makeFuncKey(title: "🌐", fontSize: 15, action: #selector(didTapGlobe))
            globe.widthAnchor.constraint(equalToConstant: 34).isActive = true
            row.addArrangedSubview(globe)
            hitTargetKeys.append(globe)
        }

        let space = GoutouSpacebarButton(type: .custom)
        space.setTitle(isChineseMode ? "空格" : "space", for: .normal)
        space.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
        space.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 6.5)
        space.onTouchDownRollover = { [weak self] in
            self?.flushActiveKeyForRollover()
        }
        space.isComposingProvider = { [weak self] in
            self?.isComposingProvider?() ?? false
        }
        space.onSpaceTap = { [weak self] in
            self?.didTapSpace()
        }
        space.onCursorMove = { [weak self] offset in
            guard let self else { return }
            self.delegate?.fullKeyboard(self, didTrigger: .moveCursor(offset))
        }
        space.addTarget(self, action: #selector(didTapSpace), for: .touchUpInside)
        spaceButtonRef = space
        row.addArrangedSubview(space)
        hitTargetKeys.append(space)

        let modeBtn = NineKeyButton(type: .system)
        modeBtn.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 6.5)
        let attr = NSMutableAttributedString(
            string: isChineseMode ? "中" : "英",
            attributes: [.font: UIFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: GoutouTheme.text]
        )
        attr.append(NSAttributedString(
            string: isChineseMode ? "/英" : "/中",
            attributes: [.font: UIFont.systemFont(ofSize: 11, weight: .regular), .foregroundColor: GoutouTheme.secondary]
        ))
        modeBtn.setAttributedTitle(attr, for: .normal)
        modeBtn.addTarget(self, action: #selector(flushActiveKeyForRollover), for: .touchDown)
        modeBtn.addTarget(self, action: #selector(didTapToggleMode), for: .touchUpInside)
        modeBtn.widthAnchor.constraint(equalToConstant: 46).isActive = true
        modeButtonRef = modeBtn
        row.addArrangedSubview(modeBtn)
        hitTargetKeys.append(modeBtn)

        returnButton.setTitle(isChineseMode ? "换行" : "return", for: .normal)
        returnButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        returnButton.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 6.5, foreground: GoutouTheme.text)
        returnButton.widthAnchor.constraint(equalToConstant: 62).isActive = true
        returnButton.removeTarget(nil, action: nil, for: .allEvents)
        returnButton.addTarget(self, action: #selector(flushActiveKeyForRollover), for: .touchDown)
        returnButton.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)
        row.addArrangedSubview(returnButton)
        hitTargetKeys.append(returnButton)

        return row
    }

    private func makeFuncKey(title: String, fontSize: CGFloat, background: UIColor? = nil, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
        btn.applyKeycapStyle(background: background ?? GoutouTheme.function, cornerRadius: 6.5)
        btn.addTarget(self, action: #selector(flushActiveKeyForRollover), for: .touchDown)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeDeleteKey() -> NineKeyButton {
        let del = NineKeyButton(type: .system)
        del.setTitle("⌫", for: .normal)
        del.titleLabel?.font = .systemFont(ofSize: 17.5, weight: .medium)
        del.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 6.5)
        // v5.0.9：按下 0ms 即触发一次退格（手感对齐原生 iOS），长按 0.35s 进入三阶加速连删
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

    // MARK: - Actions

    @objc private func didTapBoundary() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .boundary)
    }

    @objc private func didTapShift() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .shift)
    }

    @objc private func didTapDelete() {
        flushActiveKeyForRollover()
        deleteRepeatGuard.beginPress(isComposing: isComposingProvider?() ?? false)
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.fullKeyboard(self, didTrigger: .delete)
    }

    @objc private func didEndDeleteTouch() {
        stopDeleteRepeat()
        deleteRepeatGuard.endPress()
    }

    @objc private func didSwipeLeftDelete() {
        flushActiveKeyForRollover()
        stopDeleteRepeat()
        deleteRepeatGuard.endPress()
        GoutouHaptics.medium()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.fullKeyboard(self, didTrigger: .clearComposing)
    }

    private func stopDeleteRepeat() {
        deleteTimer?.invalidate()
        deleteTimer = nil
        deleteTickCount = 0
    }

    /// 3 阶加速连续退格（2.7：从拼音开始的长按，删到拼音空即止，须重新按才删正文）
    @objc private func handleDeleteLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopDeleteRepeat()
            guard deleteRepeatGuard.shouldContinueRepeat(isCurrentlyComposing: isComposingProvider?() ?? false) else { return }
            startDeleteRepeat(interval: 0.085)
        case .ended, .cancelled, .failed:
            stopDeleteRepeat()
            deleteRepeatGuard.endPress()
        default:
            break
        }
    }

    private func performDeleteRepeatTick() -> Bool {
        guard deleteRepeatGuard.shouldContinueRepeat(isCurrentlyComposing: isComposingProvider?() ?? false) else {
            stopDeleteRepeat()
            return false
        }
        deleteTickCount += 1
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.delete)
        delegate?.fullKeyboard(self, didTrigger: .delete)
        return true
    }

    private func startDeleteRepeat(interval: TimeInterval) {
        deleteTimer?.invalidate()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.performDeleteRepeatTick() else { return }
            if self.deleteTickCount == 6 {
                self.startDeleteRepeat(interval: 0.045)
            } else if self.deleteTickCount == 18 {
                self.startDeleteRepeat(interval: 0.025)
            }
        }
    }

    @objc private func didTapSpace() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.space)
        delegate?.fullKeyboard(self, didTrigger: .space)
    }

    @objc private func didTapReturn() {
        flushActiveKeyForRollover()
        GoutouHaptics.medium()
        delegate?.fullKeyboard(self, didTrigger: .returnKey)
    }

    @objc private func didTapToggleMode() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .toggleMode)
    }

    @objc private func didTapShowSymbols() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .showSymbols)
    }

    @objc private func didTapShowNumbers() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .showNumbers)
    }

    @objc private func didTapGlobe() {
        flushActiveKeyForRollover()
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .nextKeyboard)
    }

    // MARK: - 测试辅助（直连真实键帽与状态机）
    var spaceButtonForTesting: GoutouSpacebarButton? { spaceButtonRef }
    var returnButtonTitleForTesting: String? { returnButton.title(for: .normal) }

    func simulateLetterBeginForTesting(_ letter: String, at point: CGPoint = CGPoint(x: 15, y: 20)) -> Bool {
        guard let key = swipeKeys.first(where: { $0.mainText.lowercased() == letter.lowercased() }) else { return false }
        key.simulateBeginForTesting(at: point)
        return true
    }

    func simulateLetterMoveForTesting(_ letter: String, to point: CGPoint) {
        swipeKeys.first(where: { $0.mainText.lowercased() == letter.lowercased() })?.simulateMoveForTesting(to: point)
    }

    func simulateLetterEndForTesting(_ letter: String, at point: CGPoint = CGPoint(x: 15, y: 20)) {
        swipeKeys.first(where: { $0.mainText.lowercased() == letter.lowercased() })?.simulateEndForTesting(at: point)
    }

    func simulateLetterCancelForTesting(_ letter: String) {
        swipeKeys.first(where: { $0.mainText.lowercased() == letter.lowercased() })?.cancelTracking(with: nil)
    }

    func simulateDeletePressForTesting() {
        deleteButtonRef?.sendActions(for: .touchDown)
        deleteButtonRef?.sendActions(for: .touchUpInside)
    }

    func simulateDeleteLongPressForTesting(ticks: Int, releaseAfter: Bool = true) {
        didTapDelete()
        for _ in 0..<ticks {
            if !performDeleteRepeatTick() { break }
        }
        if releaseAfter {
            didEndDeleteTouch()
        }
    }

    func simulateSymbolPressForTesting() {
        symbolButtonRef?.sendActions(for: .touchDown)
        symbolButtonRef?.sendActions(for: .touchUpInside)
    }

    func simulateModePressForTesting() {
        modeButtonRef?.sendActions(for: .touchDown)
        modeButtonRef?.sendActions(for: .touchUpInside)
    }
}

// MARK: - 微信输入法标志性双层可上滑键帽

private final class WeTypeSwipeKey: UIControl {
    private(set) var mainText: String
    let subText: String

    var isComposingProvider: (() -> Bool)?
    var onTouchDown: (() -> Void)?
    var onPreview: ((String, UIView) -> Void)?
    var onEndPreview: (() -> Void)?
    var onCommitMain: ((String) -> Void)?
    var onCommitSub: ((String) -> Void)?

    private var touchStartPoint: CGPoint = .zero
    private var startedWhileComposing = false
    private var isSwipedUp = false
    private var committedEarly = false

    private let mainLabel = UILabel()
    private let subLabel = UILabel()

    func setUppercased(_ upper: Bool) {
        let next = upper ? mainText.uppercased() : mainText.lowercased()
        guard next != mainText else { return }
        mainText = next
        mainLabel.text = next
    }

    init(mainText: String, subText: String) {
        self.mainText = mainText
        self.subText = subText
        super.init(frame: .zero)

        isExclusiveTouch = false
        backgroundColor = GoutouTheme.key
        layer.cornerRadius = 6.5
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 0.4
        layer.shadowOffset = CGSize(width: 0, height: 0.8)

        mainLabel.text = mainText
        mainLabel.font = .systemFont(ofSize: 19.5, weight: .regular)
        mainLabel.textColor = GoutouTheme.text
        mainLabel.textAlignment = .center
        mainLabel.isUserInteractionEnabled = false
        mainLabel.translatesAutoresizingMaskIntoConstraints = false

        subLabel.text = subText
        subLabel.font = .systemFont(ofSize: 9, weight: .medium)
        subLabel.textColor = GoutouTheme.secondary.withAlphaComponent(0.65)
        subLabel.textAlignment = .right
        subLabel.isUserInteractionEnabled = false
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(mainLabel)
        addSubview(subLabel)

        NSLayoutConstraint.activate([
            mainLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            mainLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 2.5),

            subLabel.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            subLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func commitEarlyForRollover() {
        guard !committedEarly else { return }
        committedEarly = true
        backgroundColor = GoutouTheme.key
        onEndPreview?()
        if isSwipedUp {
            onCommitSub?(subText)
        } else {
            onCommitMain?(mainText)
        }
    }

    func simulateBeginForTesting(at point: CGPoint) {
        handleBegin(at: point)
    }

    func simulateMoveForTesting(to point: CGPoint) {
        _ = handleMove(to: point)
    }

    func simulateEndForTesting(at point: CGPoint?) {
        handleEnd(at: point)
    }

    private func handleBegin(at point: CGPoint) {
        touchStartPoint = point
        isSwipedUp = false
        committedEarly = false
        onTouchDown?()
        startedWhileComposing = isComposingProvider?() ?? false
        backgroundColor = GoutouTheme.pressed
        GoutouHaptics.light()
        WeTypeSoundPlayer.shared.play(.key)
        onPreview?(mainText, self)
    }

    private func handleMove(to point: CGPoint) -> Bool {
        guard !committedEarly else { return false }
        let dy = touchStartPoint.y - point.y
        let dx = point.x - touchStartPoint.x
        let nowUp = FullPinyinKeyboardView.shouldTriggerSwipeUpSymbol(
            startedWhileComposing: startedWhileComposing,
            dy: dy,
            dx: dx
        )
        if nowUp != isSwipedUp {
            isSwipedUp = nowUp
            if nowUp { GoutouHaptics.selection() }
            onPreview?(nowUp ? subText : mainText, self)
        }
        return true
    }

    private func handleEnd(at point: CGPoint?) {
        backgroundColor = GoutouTheme.key
        onEndPreview?()
        guard !committedEarly else {
            committedEarly = false
            return
        }
        committedEarly = true
        if isSwipedUp {
            onCommitSub?(subText)
        } else if let pt = point, bounds.width > 0, bounds.height > 0, !bounds.insetBy(dx: -36, dy: -36).contains(pt) {
            // 手指大幅滑出键帽外松手 → 取消误触
            return
        } else {
            onCommitMain?(mainText)
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        handleBegin(at: touch.location(in: self))
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        handleMove(to: touch.location(in: self))
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        handleEnd(at: touch?.location(in: self))
    }

    override func cancelTracking(with event: UIEvent?) {
        backgroundColor = GoutouTheme.key
        onEndPreview?()
        guard !committedEarly else {
            committedEarly = false
            return
        }
        // 2.5 触摸被系统取消时不丢字：直接结算已按下的主/副字符
        committedEarly = true
        if isSwipedUp {
            onCommitSub?(subText)
        } else {
            onCommitMain?(mainText)
        }
    }
}

// MARK: - 微信输入法平滑浮出按键预览气泡

private final class WeTypeKeyPopover: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 11
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: 3)

        label.font = .systemFont(ofSize: 30, weight: .medium)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(text: String, above keyFrame: CGRect, in containerBounds: CGRect) {
        backgroundColor = GoutouTheme.key
        label.textColor = GoutouTheme.text
        label.text = text

        let width: CGFloat = max(46, keyFrame.width + 14)
        let height: CGFloat = 48
        let rawX = keyFrame.midX - width / 2
        let x = min(max(3, rawX), max(3, containerBounds.width - width - 3))
        // 所有 3 行（含顶行 q-p 与上滑数字 1-0！）均完整浮出在按键上方，且严格约束在 44pt 顶栏高度内不被裁切
        let y = max(-42, keyFrame.minY - height - 4)
        frame = CGRect(x: x, y: y, width: width, height: height)
        isHidden = false
        superview?.bringSubviewToFront(self)
    }

    func hide() {
        isHidden = true
    }
}
