import UIKit

/// 苹果原生级 26 键键盘视图（同时承担「中文 26 键全拼」与「英文 26 键」）：
/// - 顶栏集成 `SmartReplyStripView`（未拼字时直出下一句胶囊 + 润色 + Emoji + 🐶 军师；拼字时自动切换为拼音候选栏）；
/// - 原生按键弹出预览气泡（Key Popover）；
/// - 空格键滑动精准移光标（Spacebar Trackpad）；
/// - 长按删除键连续加速退格。
enum FullKeyboardAction {
    case letter(Character)
    case literal(String)
    case candidate(String)
    case space
    case delete
    case shift
    case returnKey
    case toggleMode
    case nextKeyboard
    case moveCursor(Int)
    case clearComposing
}

protocol FullPinyinKeyboardViewDelegate: AnyObject {
    func fullKeyboard(_ view: FullPinyinKeyboardView, didTrigger action: FullKeyboardAction)
}

final class FullPinyinKeyboardView: UIView {

    enum Page { case letters, numbers, symbols }

    weak var delegate: FullPinyinKeyboardViewDelegate?

    let smartStrip = SmartReplyStripView()
    var keyPopupEnabled = true

    private let isChineseMode: Bool
    private let showsGlobeKey: Bool
    private var page: Page = .letters
    private var shiftOn = false

    private let topBarContainer = UIView()
    private let candidateContainer = UIView()
    private let composingLabel = UILabel()
    private let candidateScroll = UIScrollView()
    private let candidateStack = UIStackView()
    private let rowsStack = UIStackView()

    private let keyPopover = KeyPopoverBubble()
    private var deleteTimer: Timer?
    private var spaceTrackAccumX: CGFloat = 0

    private let letterRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private let numberRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "￥", "&", "@", "\""],
    ]
    private let symbolRows: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "·"],
    ]
    private let punctuationRow = ["，", "。", "？", "！", "、"]
    private let englishPunctuationRow = [".", ",", "?", "!", "'"]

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

    private func setup() {
        backgroundColor = GoutouTheme.background

        topBarContainer.heightAnchor.constraint(equalToConstant: 36).isActive = true
        smartStrip.translatesAutoresizingMaskIntoConstraints = false
        candidateContainer.translatesAutoresizingMaskIntoConstraints = false
        candidateContainer.isHidden = true

        composingLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        composingLabel.textColor = GoutouTheme.brand
        composingLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        composingLabel.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.alwaysBounceHorizontal = true
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false

        candidateStack.axis = .horizontal
        candidateStack.spacing = 6
        candidateStack.alignment = .center
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        let clearBtn = NineKeyButton(type: .system)
        clearBtn.setTitle("✕", for: .normal)
        clearBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        clearBtn.applyStyle(background: GoutouTheme.function, cornerRadius: 12)
        clearBtn.addTarget(self, action: #selector(didTapClear), for: .touchUpInside)
        clearBtn.translatesAutoresizingMaskIntoConstraints = false

        candidateContainer.addSubview(composingLabel)
        candidateContainer.addSubview(candidateScroll)
        candidateContainer.addSubview(clearBtn)

        topBarContainer.addSubview(smartStrip)
        topBarContainer.addSubview(candidateContainer)

        rowsStack.axis = .vertical
        rowsStack.spacing = 7
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        let root = UIStackView(arrangedSubviews: [topBarContainer, rowsStack])
        root.axis = .vertical
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        keyPopover.isHidden = true
        addSubview(keyPopover)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            smartStrip.leadingAnchor.constraint(equalTo: topBarContainer.leadingAnchor),
            smartStrip.trailingAnchor.constraint(equalTo: topBarContainer.trailingAnchor),
            smartStrip.topAnchor.constraint(equalTo: topBarContainer.topAnchor),
            smartStrip.bottomAnchor.constraint(equalTo: topBarContainer.bottomAnchor),

            candidateContainer.leadingAnchor.constraint(equalTo: topBarContainer.leadingAnchor),
            candidateContainer.trailingAnchor.constraint(equalTo: topBarContainer.trailingAnchor),
            candidateContainer.topAnchor.constraint(equalTo: topBarContainer.topAnchor),
            candidateContainer.bottomAnchor.constraint(equalTo: topBarContainer.bottomAnchor),

            composingLabel.leadingAnchor.constraint(equalTo: candidateContainer.leadingAnchor, constant: 4),
            composingLabel.centerYAnchor.constraint(equalTo: candidateContainer.centerYAnchor),

            candidateScroll.leadingAnchor.constraint(equalTo: composingLabel.trailingAnchor, constant: 8),
            candidateScroll.trailingAnchor.constraint(equalTo: clearBtn.leadingAnchor, constant: -6),
            candidateScroll.topAnchor.constraint(equalTo: candidateContainer.topAnchor),
            candidateScroll.bottomAnchor.constraint(equalTo: candidateContainer.bottomAnchor),

            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.leadingAnchor),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.trailingAnchor),
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.bottomAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.frameLayoutGuide.heightAnchor),

            clearBtn.trailingAnchor.constraint(equalTo: candidateContainer.trailingAnchor),
            clearBtn.widthAnchor.constraint(equalToConstant: 28),
            clearBtn.heightAnchor.constraint(equalToConstant: 26),
            clearBtn.centerYAnchor.constraint(equalTo: candidateContainer.centerYAnchor),
        ])

        rebuildKeys()
    }

    func renderComposing(text: String, candidates: [String]) {
        let isComposing = isChineseMode && !text.isEmpty
        candidateContainer.isHidden = !isComposing
        smartStrip.isHidden = isComposing
        composingLabel.text = text

        for v in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        guard isComposing else { return }

        for (idx, word) in candidates.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: idx == 0 ? 16 : 15.5, weight: idx == 0 ? .semibold : .regular)
            btn.payload = word
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            btn.applyStyle(
                background: idx == 0 ? GoutouTheme.candidatePrimary : .clear,
                cornerRadius: 10,
                foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapCandidate(_:)), for: .touchUpInside)
            candidateStack.addArrangedSubview(btn)
        }
        candidateScroll.setContentOffset(.zero, animated: false)
    }

    func setShift(_ on: Bool) {
        shiftOn = on
        rebuildKeys()
    }

    private func rebuildKeys() {
        for v in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        switch page {
        case .letters:
            rowsStack.addArrangedSubview(makeKeyRow(letterRows[0], isLetters: true))
            rowsStack.addArrangedSubview(makeMiddleLetterRow())
            rowsStack.addArrangedSubview(makeBottomLetterRow())
        case .numbers:
            rowsStack.addArrangedSubview(makeKeyRow(numberRows[0], isLetters: false))
            rowsStack.addArrangedSubview(makeKeyRow(numberRows[1], isLetters: false))
            rowsStack.addArrangedSubview(makePunctuationRow(toggleTitle: "#+="))
        case .symbols:
            rowsStack.addArrangedSubview(makeKeyRow(symbolRows[0], isLetters: false))
            rowsStack.addArrangedSubview(makeKeyRow(symbolRows[1], isLetters: false))
            rowsStack.addArrangedSubview(makePunctuationRow(toggleTitle: "123"))
        }
        rowsStack.addArrangedSubview(makeBottomControlRow())
    }

    private func makeKeyRow(_ keys: [String], isLetters: Bool) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 5
        row.distribution = .fillEqually
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        for k in keys {
            let label = (isLetters && !isChineseMode && shiftOn) ? k.uppercased() : k
            let btn = makeCharKey(title: label, isLetter: isLetters)
            row.addArrangedSubview(btn)
        }
        return row
    }

    private func makeMiddleLetterRow() -> UIView {
        let wrap = UIView()
        wrap.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let row = makeKeyRow(letterRows[1], isLetters: true)
        row.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: wrap.topAnchor),
            row.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -16),
        ])
        return wrap
    }

    private func makeBottomLetterRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 5
        row.alignment = .fill
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let leftKey: NineKeyButton
        if isChineseMode {
            leftKey = makeFuncKey(title: "，", action: #selector(didTapComma))
        } else {
            leftKey = makeFuncKey(
                title: shiftOn ? "⬆︎" : "⇧",
                background: shiftOn ? GoutouTheme.key : GoutouTheme.function,
                action: #selector(didTapShift)
            )
        }
        leftKey.widthAnchor.constraint(equalToConstant: 44).isActive = true
        row.addArrangedSubview(leftKey)

        let center = makeKeyRow(letterRows[2], isLetters: true)
        row.addArrangedSubview(center)

        let del = makeDeleteKey()
        del.widthAnchor.constraint(equalToConstant: 44).isActive = true
        row.addArrangedSubview(del)
        return row
    }

    private func makePunctuationRow(toggleTitle: String) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 5
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let toggle = makeFuncKey(title: toggleTitle, fontSize: 13.5, action: #selector(didTapSubPageToggle))
        toggle.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(toggle)

        let punc = isChineseMode ? punctuationRow : englishPunctuationRow
        let mid = makeKeyRow(punc, isLetters: false)
        row.addArrangedSubview(mid)

        let del = makeDeleteKey()
        del.widthAnchor.constraint(equalToConstant: 48).isActive = true
        row.addArrangedSubview(del)
        return row
    }

    private func makeBottomControlRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 5
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let numBtn = makeFuncKey(title: page == .letters ? "123" : "ABC", fontSize: 14, action: #selector(didTapPageNumbers))
        numBtn.widthAnchor.constraint(equalToConstant: 46).isActive = true
        row.addArrangedSubview(numBtn)

        let modeTitle = isChineseMode ? "Eng" : "九键"
        let modeBtn = makeFuncKey(title: modeTitle, fontSize: 13.5, action: #selector(didTapToggleMode))
        modeBtn.widthAnchor.constraint(equalToConstant: 46).isActive = true
        row.addArrangedSubview(modeBtn)

        if showsGlobeKey {
            let globe = makeFuncKey(title: "🌐", fontSize: 16, action: #selector(didTapGlobe))
            globe.widthAnchor.constraint(equalToConstant: 38).isActive = true
            row.addArrangedSubview(globe)
        }

        let space = NineKeyButton(type: .system)
        space.setTitle(isChineseMode ? "空格 · 滑动移光标" : "space", for: .normal)
        space.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
        space.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 6.5)
        space.addTarget(self, action: #selector(didTapSpace), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSpacePan(_:)))
        space.addGestureRecognizer(pan)
        row.addArrangedSubview(space)

        let ret = NineKeyButton(type: .system)
        ret.setTitle(isChineseMode ? "换行" : "return", for: .normal)
        ret.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        ret.applyKeycapStyle(background: GoutouTheme.blue, cornerRadius: 6.5, foreground: .white)
        ret.widthAnchor.constraint(equalToConstant: 72).isActive = true
        ret.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)
        row.addArrangedSubview(ret)

        return row
    }

    private func makeCharKey(title: String, isLetter: Bool) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: isLetter ? 21 : 19, weight: .regular)
        btn.payload = title
        btn.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 6.5)
        btn.addTarget(self, action: #selector(didTouchDownChar(_:)), for: .touchDown)
        btn.addTarget(self, action: #selector(didTouchCancelChar(_:)), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        btn.addTarget(
            self,
            action: isLetter ? #selector(didTapLetter(_:)) : #selector(didTapLiteral(_:)),
            for: .touchUpInside
        )
        return btn
    }

    private func makeFuncKey(title: String, fontSize: CGFloat = 15, background: UIColor? = nil, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
        btn.applyKeycapStyle(background: background ?? GoutouTheme.function, cornerRadius: 6.5)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeDeleteKey() -> NineKeyButton {
        let del = makeFuncKey(title: "⌫", fontSize: 17, action: #selector(didTapDelete))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleDeleteLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        del.addGestureRecognizer(longPress)
        return del
    }

    // MARK: - 按键弹窗 & 事件

    @objc private func didTouchDownChar(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard keyPopupEnabled, let text = sender.payload else { return }
        let frameInSelf = sender.convert(sender.bounds, to: self)
        keyPopover.show(text: text, above: frameInSelf, in: bounds)
    }

    @objc private func didTouchCancelChar(_ sender: NineKeyButton) {
        keyPopover.hide()
    }

    @objc private func didTapLetter(_ sender: NineKeyButton) {
        keyPopover.hide()
        guard let str = sender.payload, let ch = str.first else { return }
        delegate?.fullKeyboard(self, didTrigger: .letter(ch))
    }

    @objc private func didTapLiteral(_ sender: NineKeyButton) {
        keyPopover.hide()
        guard let str = sender.payload else { return }
        delegate?.fullKeyboard(self, didTrigger: .literal(str))
    }

    @objc private func didTapComma() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .literal("，"))
    }

    @objc private func didTapShift() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .shift)
    }

    @objc private func didTapDelete() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .delete)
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

    @objc private func didTapGlobe() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .nextKeyboard)
    }

    @objc private func didTapPageNumbers() {
        GoutouHaptics.light()
        page = (page == .letters) ? .numbers : .letters
        rebuildKeys()
    }

    @objc private func didTapSubPageToggle() {
        GoutouHaptics.light()
        page = (page == .numbers) ? .symbols : .numbers
        rebuildKeys()
    }

    @objc private func didTapCandidate(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let word = sender.payload else { return }
        delegate?.fullKeyboard(self, didTrigger: .candidate(word))
    }

    @objc private func didTapClear() {
        GoutouHaptics.light()
        delegate?.fullKeyboard(self, didTrigger: .clearComposing)
    }
}

// MARK: - iOS 原生感按键弹出预览气泡

private final class KeyPopoverBubble: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 6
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
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(text: String, above keyFrame: CGRect, in containerBounds: CGRect) {
        backgroundColor = GoutouTheme.key
        label.textColor = GoutouTheme.text
        label.text = text

        let width: CGFloat = max(46, keyFrame.width + 14)
        let height: CGFloat = 54
        let rawX = keyFrame.midX - width / 2
        let x = min(max(4, rawX), max(4, containerBounds.width - width - 4))
        let y = max(2, keyFrame.minY - height - 4)
        frame = CGRect(x: x, y: y, width: width, height: height)
        isHidden = false
        superview?.bringSubviewToFront(self)
    }

    func hide() {
        isHidden = true
    }
}
