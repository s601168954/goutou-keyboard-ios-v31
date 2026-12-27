import UIKit

/// 微信输入法（WeType）精准比例顶栏：
/// 1. 空闲态（40pt）：左上角 🐶 圆形品牌键（点开 2×4 中控，长按直进军师）+ 中间 5 个极简线性图标（⚡ 下一句/无感识屏、✨ 润色、📋 剪贴板、😀 表情、⌨️ 切换布局）+ 右侧 ⌄ 收起键盘；
/// 2. 拼字态（46pt）：上方 16pt 纯字母拼音条（绝不显示数字）+ 下方 30pt 纯汉字候选条（绝不显示数字，首词微信绿高亮 + 极细竖线分隔）+ 右侧 ⌄ 展开全屏候选网格；
/// 3. 智能回复态（42pt）：无编号纯净圆角候选胶囊，点一下直接上屏。
protocol WeTypeTopBarDelegate: AnyObject {
    func weTypeTopBarDidTapBrandMenu(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapQuickNext(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidLongPressQuickNext(_ bar: WeTypeTopBarView)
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

    static let idleHeight: CGFloat = 40
    static let composingHeight: CGFloat = 46
    static let smartHeight: CGFloat = 42

    weak var delegate: WeTypeTopBarDelegate?

    private var heightConstraint: NSLayoutConstraint?

    private let toolbarContainer = UIView()
    private let composingContainer = UIView()
    private let smartContainer = UIView()

    // Toolbar controls (微信输入法标志性清爽纯图标排布)
    private let brandButton = NineKeyButton(type: .system)
    private let toolsStack = UIStackView()
    private let nextIconButton = NineKeyButton(type: .system)
    private let nextUnreadDot = UIView()
    private let rewriteButton = NineKeyButton(type: .system)
    private let clipButton = NineKeyButton(type: .system)
    private let emojiButton = NineKeyButton(type: .system)
    private let layoutButton = NineKeyButton(type: .system)
    private let dismissButton = NineKeyButton(type: .system)

    // Composing controls (16pt 纯字母拼音条 + 30pt 纯汉字候选条)
    private let pinyinLabel = UILabel()
    private let pinyinDivider = UIView()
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
        backgroundColor = GoutouTheme.background
        let h = heightAnchor.constraint(equalToConstant: Self.idleHeight)
        h.priority = UILayoutPriority(999)
        h.isActive = true
        heightConstraint = h

        let hairline = UIView()
        hairline.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.3)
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
                container.topAnchor.constraint(equalTo: topAnchor),
                container.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -0.5),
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
        // 左上角：微信输入法同款 28pt 圆形图标（点开 2×4 中控，长按直达军师面板）
        brandButton.setTitle("🐶", for: .normal)
        brandButton.titleLabel?.font = .systemFont(ofSize: 15.5)
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 14)
        brandButton.accessibilityLabel = "快捷菜单与军师"
        brandButton.addTarget(self, action: #selector(didTapBrand), for: .touchUpInside)
        let brandLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressBrand(_:)))
        brandLong.minimumPressDuration = 0.35
        brandButton.addGestureRecognizer(brandLong)
        brandButton.translatesAutoresizingMaskIntoConstraints = false

        // 中间 5 个微信输入法式均匀线性图标（无厚重文字药丸，清爽克制）
        configureIconButton(nextIconButton, symbol: "bolt.circle.fill", size: 18, tint: GoutouTheme.brand, action: #selector(didTapQuickNext))
        nextIconButton.accessibilityLabel = "无感识屏与下一句"
        let nextLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressQuickNext(_:)))
        nextLong.minimumPressDuration = 0.4
        nextIconButton.addGestureRecognizer(nextLong)

        nextUnreadDot.backgroundColor = UIColor.systemOrange
        nextUnreadDot.layer.cornerRadius = 3.5
        nextUnreadDot.isHidden = true
        nextUnreadDot.isUserInteractionEnabled = false
        nextUnreadDot.translatesAutoresizingMaskIntoConstraints = false
        nextIconButton.addSubview(nextUnreadDot)
        NSLayoutConstraint.activate([
            nextUnreadDot.widthAnchor.constraint(equalToConstant: 7),
            nextUnreadDot.heightAnchor.constraint(equalToConstant: 7),
            nextUnreadDot.topAnchor.constraint(equalTo: nextIconButton.topAnchor, constant: 6),
            nextUnreadDot.centerXAnchor.constraint(equalTo: nextIconButton.centerXAnchor, constant: 9),
        ])

        configureIconButton(rewriteButton, symbol: "wand.and.stars", size: 16.5, tint: GoutouTheme.text, action: #selector(didTapRewrite))
        rewriteButton.accessibilityLabel = "高情商润色"

        configureIconButton(clipButton, symbol: "doc.on.clipboard", size: 16, tint: GoutouTheme.text, action: #selector(didTapClipboard))
        clipButton.accessibilityLabel = "剪贴板历史"

        configureIconButton(emojiButton, symbol: "face.smiling", size: 17, tint: GoutouTheme.text, action: #selector(didTapEmoji))
        emojiButton.accessibilityLabel = "表情面板"

        configureIconButton(layoutButton, symbol: "keyboard", size: 16, tint: GoutouTheme.text, action: #selector(didTapLayout))
        layoutButton.accessibilityLabel = "切换九键或全拼"

        toolsStack.axis = .horizontal
        toolsStack.spacing = 2
        toolsStack.distribution = .fillEqually
        toolsStack.alignment = .fill
        toolsStack.translatesAutoresizingMaskIntoConstraints = false
        for btn in [nextIconButton, rewriteButton, clipButton, emojiButton, layoutButton] {
            toolsStack.addArrangedSubview(btn)
        }

        // 右侧：微信输入法收起键盘图标
        configureIconButton(dismissButton, symbol: "keyboard.chevron.compact.down", size: 16.5, tint: GoutouTheme.secondary, action: #selector(didTapDismiss))
        dismissButton.accessibilityLabel = "收起键盘"
        dismissButton.translatesAutoresizingMaskIntoConstraints = false

        toolbarContainer.addSubview(brandButton)
        toolbarContainer.addSubview(toolsStack)
        toolbarContainer.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            brandButton.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor, constant: 2),
            brandButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            brandButton.widthAnchor.constraint(equalToConstant: 28),
            brandButton.heightAnchor.constraint(equalToConstant: 28),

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

        // 顶部 16pt 拼音预览条（纯字母，清晰明了）
        pinyinLabel.font = .systemFont(ofSize: 12, weight: .medium)
        pinyinLabel.textColor = GoutouTheme.brand
        pinyinLabel.lineBreakMode = .byTruncatingHead
        pinyinLabel.translatesAutoresizingMaskIntoConstraints = false

        pinyinDivider.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.22)
        pinyinDivider.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.alwaysBounceHorizontal = true
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false

        candidateStack.axis = .horizontal
        candidateStack.spacing = 0
        candidateStack.alignment = .center
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        configureIconButton(expandButton, symbol: "chevron.down", size: 14, tint: GoutouTheme.secondary, action: #selector(didTapExpand))
        expandButton.accessibilityLabel = "展开更多候选词"
        expandButton.translatesAutoresizingMaskIntoConstraints = false

        composingContainer.addSubview(pinyinLabel)
        composingContainer.addSubview(pinyinDivider)
        composingContainer.addSubview(candidateScroll)
        composingContainer.addSubview(expandButton)

        NSLayoutConstraint.activate([
            pinyinLabel.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor, constant: 6),
            pinyinLabel.trailingAnchor.constraint(lessThanOrEqualTo: composingContainer.trailingAnchor, constant: -6),
            pinyinLabel.topAnchor.constraint(equalTo: composingContainer.topAnchor, constant: 1),
            pinyinLabel.heightAnchor.constraint(equalToConstant: 15),

            pinyinDivider.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor),
            pinyinDivider.trailingAnchor.constraint(equalTo: composingContainer.trailingAnchor),
            pinyinDivider.topAnchor.constraint(equalTo: pinyinLabel.bottomAnchor, constant: 0.5),
            pinyinDivider.heightAnchor.constraint(equalToConstant: 0.5),

            candidateScroll.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor),
            candidateScroll.trailingAnchor.constraint(equalTo: expandButton.leadingAnchor, constant: -2),
            candidateScroll.topAnchor.constraint(equalTo: pinyinDivider.bottomAnchor),
            candidateScroll.bottomAnchor.constraint(equalTo: composingContainer.bottomAnchor),

            candidateStack.leadingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.leadingAnchor),
            candidateStack.trailingAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.trailingAnchor),
            candidateStack.topAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.topAnchor),
            candidateStack.bottomAnchor.constraint(equalTo: candidateScroll.contentLayoutGuide.bottomAnchor),
            candidateStack.heightAnchor.constraint(equalTo: candidateScroll.frameLayoutGuide.heightAnchor),

            expandButton.trailingAnchor.constraint(equalTo: composingContainer.trailingAnchor),
            expandButton.topAnchor.constraint(equalTo: pinyinDivider.bottomAnchor),
            expandButton.bottomAnchor.constraint(equalTo: composingContainer.bottomAnchor),
            expandButton.widthAnchor.constraint(equalToConstant: 32),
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
        smartMentorButton.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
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
            smartMentorButton.widthAnchor.constraint(equalToConstant: 60),
            smartMentorButton.heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    private func configureIconButton(
        _ button: NineKeyButton,
        symbol: String,
        size: CGFloat,
        tint: UIColor,
        action: Selector
    ) {
        let cfg = UIImage.SymbolConfiguration(pointSize: size, weight: .medium)
        button.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        button.setTitle(nil, for: .normal)
        button.tintColor = tint
        button.applyStyle(background: .clear, cornerRadius: 8, foreground: tint)
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    func refreshTheme() {
        backgroundColor = GoutouTheme.background
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 14)
        nextIconButton.tintColor = GoutouTheme.brand
        rewriteButton.tintColor = GoutouTheme.text
        clipButton.tintColor = GoutouTheme.text
        emojiButton.tintColor = GoutouTheme.text
        layoutButton.tintColor = GoutouTheme.text
        dismissButton.tintColor = GoutouTheme.secondary
        pinyinLabel.textColor = GoutouTheme.brand
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        lastCandidateSignature = ""
        render(currentState)
    }

    func render(_ state: DisplayState) {
        currentState = state

        switch state {
        case .toolbar(_, let hasUnread):
            heightConstraint?.constant = Self.idleHeight
            toolbarContainer.isHidden = false
            composingContainer.isHidden = true
            smartContainer.isHidden = true
            nextUnreadDot.isHidden = !hasUnread

        case .composing(let pinyin, let candidates, let expanded):
            heightConstraint?.constant = Self.composingHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = false
            smartContainer.isHidden = true
            pinyinLabel.text = pinyin
            let imgName = expanded ? "chevron.up" : "chevron.down"
            let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            expandButton.setImage(UIImage(systemName: imgName, withConfiguration: cfg), for: .normal)

            let sig = pinyin + "#" + candidates.joined(separator: "|")
            if sig != lastCandidateSignature {
                lastCandidateSignature = sig
                rebuildCandidates(candidates)
            }

        case .loading(let text):
            heightConstraint?.constant = Self.smartHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            clearSmartStack()

            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
            spinner.color = GoutouTheme.brand
            spinner.startAnimating()
            smartStack.addArrangedSubview(spinner)

            let label = UILabel()
            label.text = text
            label.font = .systemFont(ofSize: 12.5, weight: .medium)
            label.textColor = GoutouTheme.secondary
            smartStack.addArrangedSubview(label)

        case .smartReplies(let personName, let items, let isRewrite):
            heightConstraint?.constant = Self.smartHeight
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
                badge.font = .systemFont(ofSize: 11, weight: .semibold)
                badge.textColor = GoutouTheme.brand
                smartStack.addArrangedSubview(badge)
            }

            // 纯净候选回复胶囊，绝不加任何数字序号
            for (idx, text) in items.prefix(3).enumerated() {
                let btn = NineKeyButton(type: .system)
                let short = text.count > 22 ? String(text.prefix(21)) + "…" : text
                btn.setTitle(short, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
                btn.applyStyle(
                    background: idx == 0 ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    cornerRadius: 13,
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
            heightConstraint?.constant = Self.smartHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            smartStack.addArrangedSubview(close)

            let label = UILabel()
            label.text = message
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = GoutouTheme.warning
            smartStack.addArrangedSubview(label)
        }
    }

    /// 微信输入法经典候选栏：纯汉字、零数字、首词清翠绿加粗、极细竖线轻分隔
    private func rebuildCandidates(_ candidates: [String]) {
        for v in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for (idx, word) in candidates.enumerated() {
            if idx > 0 {
                let sep = UIView()
                sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.32)
                sep.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: 0.5),
                    sep.heightAnchor.constraint(equalToConstant: 13),
                ])
                candidateStack.addArrangedSubview(sep)
            }

            let btn = NineKeyButton(type: .system)
            btn.setTitle(word, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: idx == 0 ? 17 : 16.5, weight: idx == 0 ? .semibold : .regular)
            btn.payload = word
            btn.contentEdgeInsets = UIEdgeInsets(top: 2, left: 11, bottom: 2, right: 11)
            btn.applyStyle(
                background: .clear,
                cornerRadius: 6,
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
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        btn.applyStyle(
            background: accent ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 12,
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

    @objc private func didLongPressQuickNext(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidLongPressQuickNext(self)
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
