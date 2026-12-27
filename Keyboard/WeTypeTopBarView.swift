import UIKit

/// 微信输入法（WeType）风格一体化 44pt 顶栏：
/// 1. 空闲态：左上角 🐶 快捷菜单 + 中间线性快捷图标（⚡ 下一句 / ✨ 润色 / 📋 剪贴板 / 😀 表情 / ⌨️ 布局）+ 右侧 ⌄ 收起键盘；
/// 2. 拼字态：上方细条显示拼音串 + 下方横向流畅候选词条 + 最右侧 ⌄ 展开全屏候选网格；
/// 3. 智能回复态：收到背面轻点识屏或 ⚡/✨ 结果时，直接平滑切换为横向 3 条下一句胶囊，点一下秒上屏！
protocol WeTypeTopBarDelegate: AnyObject {
    func weTypeTopBarDidTapBrandMenu(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapQuickNext(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapRewrite(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapClipboard(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapEmoji(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapLayoutSwitch(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapDismissKeyboard(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapOpenMentor(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectCandidate word: String)
    func weTypeTopBarDidTapExpandCandidates(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSmartReply text: String, isRewrite: Bool)
    func weTypeTopBarDidDismissSmartReplies(_ bar: WeTypeTopBarView)
}

final class WeTypeTopBarView: UIView {

    enum DisplayState: Equatable {
        case toolbar(personName: String?, hasUnreadSmartReply: Bool)
        case composing(pinyin: String, candidates: [String], expanded: Bool)
        case loading(String)
        case smartReplies(personName: String?, items: [String], isRewrite: Bool)
        case notice(String)
    }

    weak var delegate: WeTypeTopBarDelegate?

    private let toolbarContainer = UIView()
    private let composingContainer = UIView()
    private let smartContainer = UIView()

    // Toolbar controls
    private let brandButton = NineKeyButton(type: .system)
    private let toolsStack = UIStackView()
    private let nextPillButton = NineKeyButton(type: .system)
    private let rewriteButton = NineKeyButton(type: .system)
    private let clipButton = NineKeyButton(type: .system)
    private let emojiButton = NineKeyButton(type: .system)
    private let layoutButton = NineKeyButton(type: .system)
    private let dismissButton = NineKeyButton(type: .system)

    // Composing controls
    private let pinyinLabel = UILabel()
    private let candidateScroll = UIScrollView()
    private let candidateStack = UIStackView()
    private let expandButton = NineKeyButton(type: .system)

    // Smart reply / loading / notice controls
    private let smartScroll = UIScrollView()
    private let smartStack = UIStackView()
    private let smartMentorButton = NineKeyButton(type: .system)

    private var currentReplies: [String] = []
    private var currentIsRewrite = false
    private var currentState: DisplayState = .toolbar(personName: nil, hasUnreadSmartReply: false)
    private var lastCandidateSignature = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        heightAnchor.constraint(equalToConstant: 44).isActive = true

        // 顶栏底部极细分割线（微信输入法标志性清爽层次）
        let hairline = UIView()
        hairline.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.35)
        hairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hairline)

        setupToolbarContainer()
        setupComposingContainer()
        setupSmartContainer()

        for container in [toolbarContainer, composingContainer, smartContainer] {
            container.translatesAutoresizingMaskIntoConstraints = false
            addSubview(container)
            NSLayoutConstraint.activate([
                container.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
                container.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                container.topAnchor.constraint(equalTo: topAnchor, constant: 2),
                container.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            ])
        }

        NSLayoutConstraint.activate([
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.bottomAnchor.constraint(equalTo: bottomAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        render(.toolbar(personName: nil, hasUnreadSmartReply: false))
    }

    private func setupToolbarContainer() {
        // 左上角：微信输入法同款圆形品牌功能图标（点击打开 2×4 快捷功能面板，长按直进军师）
        brandButton.setTitle("🐶", for: .normal)
        brandButton.titleLabel?.font = .systemFont(ofSize: 17)
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.16), cornerRadius: 15)
        brandButton.accessibilityLabel = "快捷菜单与军师"
        brandButton.addTarget(self, action: #selector(didTapBrand), for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressBrand(_:)))
        longPress.minimumPressDuration = 0.35
        brandButton.addGestureRecognizer(longPress)
        brandButton.translatesAutoresizingMaskIntoConstraints = false

        // 中间：微信输入法一字排开的清爽工具按钮
        configureSymbolButton(nextPillButton, symbol: "bolt.fill", title: "下一句", tint: GoutouTheme.brand, action: #selector(didTapQuickNext))
        configureSymbolButton(rewriteButton, symbol: "sparkles", title: "润色", tint: GoutouTheme.text, action: #selector(didTapRewrite))
        configureSymbolButton(clipButton, symbol: "doc.on.clipboard", title: nil, tint: GoutouTheme.text, action: #selector(didTapClipboard))
        clipButton.accessibilityLabel = "剪贴板历史"
        configureSymbolButton(emojiButton, symbol: "face.smiling", title: nil, tint: GoutouTheme.text, action: #selector(didTapEmoji))
        emojiButton.accessibilityLabel = "表情面板"
        configureSymbolButton(layoutButton, symbol: "keyboard", title: nil, tint: GoutouTheme.text, action: #selector(didTapLayout))
        layoutButton.accessibilityLabel = "切换输入布局"

        toolsStack.axis = .horizontal
        toolsStack.spacing = 4
        toolsStack.distribution = .fillProportionally
        toolsStack.alignment = .center
        toolsStack.translatesAutoresizingMaskIntoConstraints = false
        for btn in [nextPillButton, rewriteButton, clipButton, emojiButton, layoutButton] {
            toolsStack.addArrangedSubview(btn)
        }

        // 最右侧：微信输入法经典收起键盘按钮
        configureSymbolButton(dismissButton, symbol: "keyboard.chevron.compact.down", title: nil, tint: GoutouTheme.secondary, action: #selector(didTapDismiss))
        dismissButton.accessibilityLabel = "收起键盘"
        dismissButton.translatesAutoresizingMaskIntoConstraints = false

        toolbarContainer.addSubview(brandButton)
        toolbarContainer.addSubview(toolsStack)
        toolbarContainer.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            brandButton.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor),
            brandButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            brandButton.widthAnchor.constraint(equalToConstant: 32),
            brandButton.heightAnchor.constraint(equalToConstant: 32),

            dismissButton.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor),
            dismissButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: 34),
            dismissButton.heightAnchor.constraint(equalToConstant: 34),

            toolsStack.leadingAnchor.constraint(equalTo: brandButton.trailingAnchor, constant: 6),
            toolsStack.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -4),
            toolsStack.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
            toolsStack.bottomAnchor.constraint(equalTo: toolbarContainer.bottomAnchor),
        ])
    }

    private func setupComposingContainer() {
        composingContainer.isHidden = true

        pinyinLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        pinyinLabel.textColor = GoutouTheme.brand
        pinyinLabel.lineBreakMode = .byTruncatingHead
        pinyinLabel.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.alwaysBounceHorizontal = true
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false

        candidateStack.axis = .horizontal
        candidateStack.spacing = 4
        candidateStack.alignment = .center
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        configureSymbolButton(expandButton, symbol: "chevron.down", title: nil, tint: GoutouTheme.secondary, action: #selector(didTapExpand))
        expandButton.accessibilityLabel = "展开更多候选词"
        expandButton.translatesAutoresizingMaskIntoConstraints = false

        composingContainer.addSubview(pinyinLabel)
        composingContainer.addSubview(candidateScroll)
        composingContainer.addSubview(expandButton)

        NSLayoutConstraint.activate([
            pinyinLabel.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor, constant: 4),
            pinyinLabel.trailingAnchor.constraint(lessThanOrEqualTo: expandButton.leadingAnchor, constant: -6),
            pinyinLabel.topAnchor.constraint(equalTo: composingContainer.topAnchor, constant: 1),
            pinyinLabel.heightAnchor.constraint(equalToConstant: 14),

            candidateScroll.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor),
            candidateScroll.trailingAnchor.constraint(equalTo: expandButton.leadingAnchor, constant: -4),
            candidateScroll.topAnchor.constraint(equalTo: pinyinLabel.bottomAnchor),
            candidateScroll.bottomAnchor.constraint(equalTo: composingContainer.bottomAnchor),

            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.leadingAnchor),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.trailingAnchor),
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.bottomAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.frameLayoutGuide.heightAnchor),

            expandButton.trailingAnchor.constraint(equalTo: composingContainer.trailingAnchor),
            expandButton.centerYAnchor.constraint(equalTo: composingContainer.centerYAnchor),
            expandButton.widthAnchor.constraint(equalToConstant: 34),
            expandButton.heightAnchor.constraint(equalToConstant: 34),
        ])
    }

    private func setupSmartContainer() {
        smartContainer.isHidden = true

        smartScroll.showsHorizontalScrollIndicator = false
        smartScroll.alwaysBounceHorizontal = true
        smartScroll.translatesAutoresizingMaskIntoConstraints = false

        smartStack.axis = .horizontal
        smartStack.spacing = 6
        smartStack.alignment = .center
        smartStack.translatesAutoresizingMaskIntoConstraints = false
        smartScroll.addSubview(smartStack)

        smartMentorButton.setTitle("🐶 军师", for: .normal)
        smartMentorButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 14, foreground: .white)
        smartMentorButton.addTarget(self, action: #selector(didTapOpenMentor), for: .touchUpInside)
        smartMentorButton.translatesAutoresizingMaskIntoConstraints = false

        smartContainer.addSubview(smartScroll)
        smartContainer.addSubview(smartMentorButton)

        NSLayoutConstraint.activate([
            smartScroll.leadingAnchor.constraint(equalTo: smartContainer.leadingAnchor),
            smartScroll.trailingAnchor.constraint(equalTo: smartMentorButton.leadingAnchor, constant: -6),
            smartScroll.topAnchor.constraint(equalTo: smartContainer.topAnchor),
            smartScroll.bottomAnchor.constraint(equalTo: smartContainer.bottomAnchor),

            smartStack.leadingAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.leadingAnchor),
            smartStack.trailingAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.trailingAnchor, constant: -4),
            smartStack.topAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.topAnchor),
            smartStack.bottomAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.bottomAnchor),
            smartStack.heightAnchor.constraint(equalTo: smartScroll.frameLayoutGuide.heightAnchor),

            smartMentorButton.trailingAnchor.constraint(equalTo: smartContainer.trailingAnchor),
            smartMentorButton.centerYAnchor.constraint(equalTo: smartContainer.centerYAnchor),
            smartMentorButton.widthAnchor.constraint(equalToConstant: 66),
            smartMentorButton.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    private func configureSymbolButton(
        _ button: NineKeyButton,
        symbol: String,
        title: String?,
        tint: UIColor,
        action: Selector
    ) {
        let cfg = UIImage.SymbolConfiguration(pointSize: title == nil ? 16 : 12.5, weight: .medium)
        button.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        button.tintColor = tint
        if let title {
            button.setTitle(" \(title)", for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
            button.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 10)
            button.applyStyle(background: GoutouTheme.card.withAlphaComponent(0.92), cornerRadius: 14, foreground: tint)
        } else {
            button.setTitle(nil, for: .normal)
            button.applyStyle(background: .clear, cornerRadius: 10, foreground: tint)
        }
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    func refreshTheme() {
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.16), cornerRadius: 15)
        nextPillButton.applyStyle(background: GoutouTheme.card.withAlphaComponent(0.92), cornerRadius: 14, foreground: GoutouTheme.brand)
        nextPillButton.tintColor = GoutouTheme.brand
        rewriteButton.applyStyle(background: GoutouTheme.card.withAlphaComponent(0.92), cornerRadius: 14, foreground: GoutouTheme.text)
        rewriteButton.tintColor = GoutouTheme.text
        clipButton.tintColor = GoutouTheme.text
        emojiButton.tintColor = GoutouTheme.text
        layoutButton.tintColor = GoutouTheme.text
        dismissButton.tintColor = GoutouTheme.secondary
        pinyinLabel.textColor = GoutouTheme.brand
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 14, foreground: .white)
        lastCandidateSignature = ""
        render(currentState)
    }

    func render(_ state: DisplayState) {
        currentState = state

        switch state {
        case .toolbar(_, let hasUnread):
            toolbarContainer.isHidden = false
            composingContainer.isHidden = true
            smartContainer.isHidden = true
            nextPillButton.setTitle(hasUnread ? " 下一句•" : " 下一句", for: .normal)

        case .composing(let pinyin, let candidates, let expanded):
            toolbarContainer.isHidden = true
            composingContainer.isHidden = false
            smartContainer.isHidden = true
            pinyinLabel.text = pinyin
            let imgName = expanded ? "chevron.up" : "chevron.down"
            let cfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            expandButton.setImage(UIImage(systemName: imgName, withConfiguration: cfg), for: .normal)

            let sig = pinyin + "#" + candidates.joined(separator: "|")
            if sig != lastCandidateSignature {
                lastCandidateSignature = sig
                rebuildCandidates(candidates)
            }

        case .loading(let text):
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            clearSmartStack()

            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
            spinner.color = GoutouTheme.brand
            spinner.startAnimating()
            smartStack.addArrangedSubview(spinner)

            let label = UILabel()
            label.text = text
            label.font = .systemFont(ofSize: 13, weight: .medium)
            label.textColor = GoutouTheme.secondary
            smartStack.addArrangedSubview(label)

        case .smartReplies(let personName, let items, let isRewrite):
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            currentReplies = items
            currentIsRewrite = isRewrite
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            smartStack.addArrangedSubview(close)

            if let personName, !personName.isEmpty {
                let badge = UILabel()
                badge.text = isRewrite ? "润色" : personName
                badge.font = .systemFont(ofSize: 11.5, weight: .bold)
                badge.textColor = GoutouTheme.brand
                smartStack.addArrangedSubview(badge)
            }

            let marks = ["①", "②", "③"]
            for (idx, text) in items.prefix(3).enumerated() {
                let btn = NineKeyButton(type: .system)
                let mark = idx < marks.count ? marks[idx] : "•"
                let short = text.count > 22 ? String(text.prefix(21)) + "…" : text
                btn.setTitle("\(mark) \(short)", for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                btn.applyStyle(
                    background: idx == 0 ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    cornerRadius: 14,
                    foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                )
                btn.tag = idx
                btn.addTarget(self, action: #selector(didTapSmartReply(_:)), for: .touchUpInside)
                smartStack.addArrangedSubview(btn)
            }

            let regen = makePill(title: "↻", accent: false, action: #selector(didTapQuickNext))
            smartStack.addArrangedSubview(regen)
            smartScroll.setContentOffset(.zero, animated: false)

        case .notice(let message):
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            smartStack.addArrangedSubview(close)

            let label = UILabel()
            label.text = message
            label.font = .systemFont(ofSize: 12.5, weight: .medium)
            label.textColor = GoutouTheme.warning
            smartStack.addArrangedSubview(label)
        }
    }

    private func rebuildCandidates(_ candidates: [String]) {
        for v in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for (idx, word) in candidates.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: idx == 0 ? 17 : 16, weight: idx == 0 ? .semibold : .regular)
            btn.payload = word
            btn.contentEdgeInsets = UIEdgeInsets(top: 2, left: 10, bottom: 2, right: 10)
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

    private func clearSmartStack() {
        for v in smartStack.arrangedSubviews {
            smartStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
    }

    private func makePill(title: String, accent: Bool, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
        btn.applyStyle(
            background: accent ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 13,
            foreground: accent ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
        )
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    // MARK: - Actions

    @objc private func didTapBrand() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapBrandMenu(self)
    }

    @objc private func didLongPressBrand(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapOpenMentor(self)
    }

    @objc private func didTapQuickNext() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapQuickNext(self)
    }

    @objc private func didTapRewrite() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapRewrite(self)
    }

    @objc private func didTapClipboard() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapClipboard(self)
    }

    @objc private func didTapEmoji() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapEmoji(self)
    }

    @objc private func didTapLayout() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapLayoutSwitch(self)
    }

    @objc private func didTapDismiss() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapDismissKeyboard(self)
    }

    @objc private func didTapOpenMentor() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapOpenMentor(self)
    }

    @objc private func didTapCandidate(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let word = sender.payload else { return }
        delegate?.weTypeTopBar(self, didSelectCandidate: word)
    }

    @objc private func didTapExpand() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapExpandCandidates(self)
    }

    @objc private func didTapSmartReply(_ sender: NineKeyButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < currentReplies.count else { return }
        GoutouHaptics.medium()
        delegate?.weTypeTopBar(self, didSelectSmartReply: currentReplies[idx], isRewrite: currentIsRewrite)
    }

    @objc private func didTapDismissReplies() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissSmartReplies(self)
    }
}
