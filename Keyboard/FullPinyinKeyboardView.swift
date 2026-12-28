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

final class FullPinyinKeyboardView: UIView {

    weak var delegate: FullPinyinKeyboardViewDelegate?
    var keyPopupEnabled = true

    private let isChineseMode: Bool
    private let showsGlobeKey: Bool
    private var shiftOn = false

    private let rowsStack = UIStackView()
    private let returnButton = NineKeyButton(type: .system)
    private let keyPopover = WeTypeKeyPopover()
    private weak var activeTrackingKey: WeTypeSwipeKey?
    private var deleteTimer: Timer?
    private var spaceTrackAccumX: CGFloat = 0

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

    func setReturnTitle(_ title: String) {
        returnButton.setTitle(title, for: .normal)
    }

    func setShift(_ on: Bool) {
        shiftOn = on
        rebuildKeys()
    }

    private func setup() {
        backgroundColor = GoutouTheme.background

        rowsStack.axis = .vertical
        rowsStack.spacing = 6
        rowsStack.distribution = .fillEqually
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)

        keyPopover.isHidden = true
        addSubview(keyPopover)

        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            rowsStack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])

        rebuildKeys()
    }

    private func rebuildKeys() {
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
            key.onTouchDown = { [weak self, weak key] in
                guard let self, let key else { return }
                // 双拇指高速连打 rollover：后指按下新键时若前键尚未抬手，立刻先结算前键主字符，杜绝快打丢字或倒序！
                if let prev = self.activeTrackingKey, prev !== key {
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
                }
                self.keyPopover.hide()
            }
            key.onCommitMain = { [weak self] text in
                guard let self, let ch = text.first else { return }
                self.delegate?.fullKeyboard(self, didTrigger: .letter(ch))
            }
            key.onCommitSub = { [weak self] sub in
                guard let self else { return }
                self.delegate?.fullKeyboard(self, didTrigger: .literal(sub))
            }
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
        }
        leftKey.widthAnchor.constraint(equalToConstant: 40).isActive = true
        row.addArrangedSubview(leftKey)

        row.addArrangedSubview(makeDualRow(specs))

        let del = makeDeleteKey()
        del.widthAnchor.constraint(equalToConstant: 40).isActive = true
        row.addArrangedSubview(del)
        return row
    }

    /// 微信输入法 26 键标准底行：符 | 123 | [🌐] | 空格（滑动移光标） | 中/英 | 发送/换行
    private func makeWeTypeBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4.5

        let symBtn = makeFuncKey(title: "符", fontSize: 14, action: #selector(didTapShowSymbols))
        symBtn.widthAnchor.constraint(equalToConstant: 38).isActive = true
        row.addArrangedSubview(symBtn)

        let numBtn = makeFuncKey(title: "123", fontSize: 13.5, action: #selector(didTapShowNumbers))
        numBtn.widthAnchor.constraint(equalToConstant: 42).isActive = true
        row.addArrangedSubview(numBtn)

        if showsGlobeKey {
            let globe = makeFuncKey(title: "🌐", fontSize: 15, action: #selector(didTapGlobe))
            globe.widthAnchor.constraint(equalToConstant: 34).isActive = true
            row.addArrangedSubview(globe)
        }

        let space = NineKeyButton(type: .system)
        space.setTitle(isChineseMode ? "空格" : "space", for: .normal)
        space.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
        space.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 6.5)
        space.addTarget(self, action: #selector(didTapSpace), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSpacePan(_:)))
        space.addGestureRecognizer(pan)
        row.addArrangedSubview(space)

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
        modeBtn.addTarget(self, action: #selector(didTapToggleMode), for: .touchUpInside)
        modeBtn.widthAnchor.constraint(equalToConstant: 46).isActive = true
        row.addArrangedSubview(modeBtn)

        returnButton.setTitle(isChineseMode ? "换行" : "return", for: .normal)
        returnButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        returnButton.applyKeycapStyle(background: GoutouTheme.brand, cornerRadius: 6.5, foreground: .white)
        returnButton.widthAnchor.constraint(equalToConstant: 62).isActive = true
        returnButton.removeTarget(nil, action: nil, for: .allEvents)
        returnButton.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)
        row.addArrangedSubview(returnButton)

        return row
    }

    private func makeFuncKey(title: String, fontSize: CGFloat, background: UIColor? = nil, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
        btn.applyKeycapStyle(background: background ?? GoutouTheme.function, cornerRadius: 6.5)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeDeleteKey() -> NineKeyButton {
        let del = makeFuncKey(title: "⌫", fontSize: 17.5, action: #selector(didTapDelete))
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
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .boundary)
    }

    @objc private func didTapShift() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .shift)
    }

    @objc private func didTapDelete() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .delete)
    }

    @objc private func didSwipeLeftDelete() {
        GoutouHaptics.medium()
        delegate?.fullKeyboard(self, didTrigger: .clearComposing)
    }

    @objc private func handleDeleteLongPress(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            deleteTimer?.invalidate()
            deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: true) { [weak self] _ in
                guard let self else { return }
                GoutouHaptics.light()
                self.delegate?.fullKeyboard(self, didTrigger: .delete)
            }
        case .ended, .cancelled, .failed:
            deleteTimer?.invalidate()
            deleteTimer = nil
        default:
            break
        }
    }

    @objc private func didTapSpace() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .space)
    }

    @objc private func handleSpacePan(_ gesture: UIPanGestureRecognizer) {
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
                delegate?.fullKeyboard(self, didTrigger: .moveCursor(offset))
            }
        default:
            spaceTrackAccumX = 0
        }
    }

    @objc private func didTapReturn() {
        GoutouHaptics.medium()
        delegate?.fullKeyboard(self, didTrigger: .returnKey)
    }

    @objc private func didTapToggleMode() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .toggleMode)
    }

    @objc private func didTapShowSymbols() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .showSymbols)
    }

    @objc private func didTapShowNumbers() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .showNumbers)
    }

    @objc private func didTapGlobe() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .nextKeyboard)
    }
}

// MARK: - 微信输入法标志性双层可上滑键帽

private final class WeTypeSwipeKey: UIControl {
    let mainText: String
    let subText: String

    var onTouchDown: (() -> Void)?
    var onPreview: ((String, UIView) -> Void)?
    var onEndPreview: (() -> Void)?
    var onCommitMain: ((String) -> Void)?
    var onCommitSub: ((String) -> Void)?

    private var touchStartY: CGFloat = 0
    private var isSwipedUp = false
    private var committedEarly = false

    private let mainLabel = UILabel()
    private let subLabel = UILabel()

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

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        touchStartY = touch.location(in: self).y
        isSwipedUp = false
        committedEarly = false
        onTouchDown?()
        backgroundColor = GoutouTheme.pressed
        GoutouHaptics.light()
        onPreview?(mainText, self)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !committedEarly else { return false }
        let dy = touchStartY - touch.location(in: self).y
        let nowUp = dy >= 20
        if nowUp != isSwipedUp {
            isSwipedUp = nowUp
            if nowUp { GoutouHaptics.selection() }
            onPreview?(nowUp ? subText : mainText, self)
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        backgroundColor = GoutouTheme.key
        onEndPreview?()
        guard !committedEarly else {
            committedEarly = false
            return
        }
        committedEarly = true
        if isSwipedUp {
            onCommitSub?(subText)
        } else {
            onCommitMain?(mainText)
        }
    }

    override func cancelTracking(with event: UIEvent?) {
        backgroundColor = GoutouTheme.key
        committedEarly = false
        onEndPreview?()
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

        let width: CGFloat = max(44, keyFrame.width + 12)
        let height: CGFloat = 46
        let rawX = keyFrame.midX - width / 2
        let x = min(max(4, rawX), max(4, containerBounds.width - width - 4))
        // 首行按键空间紧凑时不再直接压在指尖下方
        guard keyFrame.minY >= 20 else {
            isHidden = true
            return
        }
        let y = max(2, keyFrame.minY - height - 4)
        frame = CGRect(x: x, y: y, width: width, height: height)
        isHidden = false
        superview?.bringSubviewToFront(self)
    }

    func hide() {
        isHidden = true
    }
}
