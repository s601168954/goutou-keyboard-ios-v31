import UIKit

/// 键盘顶栏「实时下一句推荐条」：
/// - 收到无感识屏 / App 同步的下一句回复时，直接以横向圆角胶囊展示 3 条候选，点一下秒上屏；
/// - 空闲时展示「⚡ 下一句」「✨ 润色」「😀」「🐶 军师」四个极简工具入口，不占额外高度。
protocol SmartReplyStripViewDelegate: AnyObject {
    func smartReplyStripDidTapQuickNext(_ view: SmartReplyStripView)
    func smartReplyStripDidTapRewriteDraft(_ view: SmartReplyStripView)
    func smartReplyStripDidTapEmoji(_ view: SmartReplyStripView)
    func smartReplyStripDidTapOpenMentor(_ view: SmartReplyStripView)
    func smartReplyStrip(_ view: SmartReplyStripView, didSelectReply text: String, isRewrite: Bool)
    func smartReplyStripDidDismissReplies(_ view: SmartReplyStripView)
}

final class SmartReplyStripView: UIView {

    enum State: Equatable {
        case idle(personName: String?)
        case loading(String)
        case replies(personName: String?, items: [String], isRewrite: Bool)
        case notice(String)
    }

    weak var delegate: SmartReplyStripViewDelegate?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let mentorButton = NineKeyButton(type: .system)
    private var currentReplies: [String] = []
    private var currentIsRewrite = false
    private var state: State = .idle(personName: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        mentorButton.setTitle("🐶 军师", for: .normal)
        mentorButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        mentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        mentorButton.accessibilityLabel = "打开狗头军师面板"
        mentorButton.addTarget(self, action: #selector(didTapMentor), for: .touchUpInside)
        mentorButton.translatesAutoresizingMaskIntoConstraints = false

        addSubview(scrollView)
        addSubview(mentorButton)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.trailingAnchor.constraint(equalTo: mentorButton.leadingAnchor, constant: -6),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),

            mentorButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            mentorButton.widthAnchor.constraint(equalToConstant: 70),
            mentorButton.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            mentorButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])

        render(.idle(personName: nil))
    }

    func refreshTheme() {
        mentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        render(state)
    }

    func render(_ newState: State) {
        state = newState
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        switch newState {
        case .idle(let personName):
            currentReplies = []
            currentIsRewrite = false

            let nextBtn = makeToolPill(title: "⚡ 下一句", accent: true, action: #selector(didTapQuickNext))
            nextBtn.accessibilityLabel = "读取上下文并生成下一句"
            stack.addArrangedSubview(nextBtn)

            let rewriteBtn = makeToolPill(title: "✨ 润色", accent: false, action: #selector(didTapRewrite))
            rewriteBtn.accessibilityLabel = "润色当前输入框内容"
            stack.addArrangedSubview(rewriteBtn)

            let emojiBtn = makeToolPill(title: "😀", accent: false, action: #selector(didTapEmoji))
            emojiBtn.accessibilityLabel = "打开表情面板"
            stack.addArrangedSubview(emojiBtn)

            if let name = personName, !name.isEmpty {
                let badge = UILabel()
                badge.text = "· \(name)"
                badge.font = .systemFont(ofSize: 12, weight: .medium)
                badge.textColor = GoutouTheme.secondary
                stack.addArrangedSubview(badge)
            }

        case .loading(let labelText):
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
            spinner.color = GoutouTheme.brand
            spinner.startAnimating()
            stack.addArrangedSubview(spinner)

            let label = UILabel()
            label.text = labelText
            label.font = .systemFont(ofSize: 12.5, weight: .medium)
            label.textColor = GoutouTheme.secondary
            stack.addArrangedSubview(label)

        case .replies(let personName, let items, let isRewrite):
            currentReplies = items
            currentIsRewrite = isRewrite

            let close = makeToolPill(title: "✕", accent: false, action: #selector(didTapDismiss))
            close.accessibilityLabel = "收起推荐回复"
            stack.addArrangedSubview(close)

            if let name = personName, !name.isEmpty {
                let tag = UILabel()
                tag.text = isRewrite ? "润色" : name
                tag.font = .systemFont(ofSize: 11.5, weight: .semibold)
                tag.textColor = GoutouTheme.brand
                stack.addArrangedSubview(tag)
            }

            let marks = ["①", "②", "③"]
            for (idx, text) in items.prefix(3).enumerated() {
                let btn = NineKeyButton(type: .system)
                let mark = idx < marks.count ? marks[idx] : "•"
                let preview = text.count > 22 ? String(text.prefix(21)) + "…" : text
                btn.setTitle("\(mark) \(preview)", for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                btn.applyStyle(
                    background: idx == 0 ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    cornerRadius: 13,
                    foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                )
                btn.tag = idx
                btn.accessibilityLabel = "插入推荐回复：\(text)"
                btn.addTarget(self, action: #selector(didTapReplyPill(_:)), for: .touchUpInside)
                stack.addArrangedSubview(btn)
            }

            let regen = makeToolPill(title: "↻", accent: false, action: #selector(didTapQuickNext))
            regen.accessibilityLabel = "换一批下一句"
            stack.addArrangedSubview(regen)

        case .notice(let message):
            let dismiss = makeToolPill(title: "✕", accent: false, action: #selector(didTapDismiss))
            stack.addArrangedSubview(dismiss)

            let label = UILabel()
            label.text = message
            label.font = .systemFont(ofSize: 12.5, weight: .medium)
            label.textColor = GoutouTheme.warning
            stack.addArrangedSubview(label)
        }

        scrollView.setContentOffset(.zero, animated: false)
    }

    private func makeToolPill(title: String, accent: Bool, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: accent ? .semibold : .medium)
        btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
        btn.applyStyle(
            background: accent ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 13,
            foreground: accent ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
        )
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    @objc private func didTapQuickNext() {
        GoutouHaptics.light()
        delegate?.smartReplyStripDidTapQuickNext(self)
    }

    @objc private func didTapRewrite() {
        GoutouHaptics.light()
        delegate?.smartReplyStripDidTapRewriteDraft(self)
    }

    @objc private func didTapEmoji() {
        GoutouHaptics.light()
        delegate?.smartReplyStripDidTapEmoji(self)
    }

    @objc private func didTapMentor() {
        GoutouHaptics.medium()
        delegate?.smartReplyStripDidTapOpenMentor(self)
    }

    @objc private func didTapDismiss() {
        GoutouHaptics.light()
        delegate?.smartReplyStripDidDismissReplies(self)
    }

    @objc private func didTapReplyPill(_ sender: NineKeyButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < currentReplies.count else { return }
        GoutouHaptics.medium()
        delegate?.smartReplyStrip(self, didSelectReply: currentReplies[idx], isRewrite: currentIsRewrite)
    }
}
