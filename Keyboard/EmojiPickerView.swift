import UIKit

/// 苹果原生风格分类 Emoji 面板：支持 6 大常用分类、网格流畅滑动、一键上屏与回退删除。
protocol EmojiPickerViewDelegate: AnyObject {
    func emojiPicker(_ view: EmojiPickerView, didSelect emoji: String)
    func emojiPickerDidTapBackspace(_ view: EmojiPickerView)
    func emojiPickerDidTapBack(_ view: EmojiPickerView)
}

final class EmojiPickerView: UIView {

    weak var delegate: EmojiPickerViewDelegate?

    private struct Group {
        let icon: String
        let title: String
        let items: [String]
    }

    private let groups: [Group] = [
        Group(icon: "😀", title: "表情", items: [
            "😂", "🥹", "😊", "😍", "🥰", "😘", "😏", "😌",
            "🤣", "😅", "😉", "🙃", "🤭", "🤔", "😳", "🥺",
            "😭", "😤", "😡", "🤯", "😴", "🥳", "🤩", "😎",
            "🤗", "🫡", "🫠", "🫢", "🤐", "🙄", "😬", "😇",
        ]),
        Group(icon: "👍", title: "手势", items: [
            "👍", "👌", "👏", "🙌", "🤝", "🙏", "✌️", "🤞",
            "🫶", "🫰", "💪", "👋", "🤚", "🤙", "👀", "🫣",
            "🤷", "🙆", "🙅", "🙇", "🎉", "✨", "🔥", "💯",
        ]),
        Group(icon: "❤️", title: "心动", items: [
            "❤️", "🩷", "🧡", "💛", "💚", "🩵", "💙", "💜",
            "🤍", "🖤", "💖", "💘", "💝", "💕", "💓", "💗",
            "🌹", "🌷", "🌸", "💐", "🧸", "🎀", "💍", "💌",
        ]),
        Group(icon: "🐶", title: "萌宠", items: [
            "🐶", "🐕", "🐱", "🐰", "🦊", "🐻", "🐼", "🐨",
            "🐯", "🦁", "🐮", "🐷", "🐸", "🐵", "🐥", "🐧",
            "🦋", "🐳", "🐬", "🍀", "🌙", "⭐️", "☀️", "🌈",
        ]),
        Group(icon: "☕️", title: "美食", items: [
            "🧋", "☕️", "🍵", "🍷", "🥂", "🍺", "🍰", "🧁",
            "🍦", "🍩", "🍪", "🍫", "🍓", "🍑", "🍒", "🍉",
            "🍜", "🍣", "🍲", "🍔", "🍟", "🍕", "🌮", "🍿",
        ]),
        Group(icon: "🎯", title: "日常", items: [
            "🎯", "🎬", "🎧", "🎵", "🎮", "📷", "✈️", "🚗",
            "🏖️", "🏔️", "🏕️", "🌃", "🎁", "🎈", "🏆", "💡",
            "📌", "✅", "⚡️", "💬", "📱", "💻", "⏰", "💤",
        ]),
    ]

    private var selectedGroup = 0
    private let titleLabel = UILabel()
    private let scrollView = UIScrollView()
    private let gridStack = UIStackView()
    private let tabStack = UIStackView()
    private var tabButtons: [NineKeyButton] = []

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

        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = GoutouTheme.secondary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        gridStack.axis = .vertical
        gridStack.spacing = 6
        gridStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(gridStack)

        let bottomBar = UIView()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false

        let backBtn = NineKeyButton(type: .system)
        backBtn.setTitle("ABC", for: .normal)
        backBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        backBtn.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 8)
        backBtn.addTarget(self, action: #selector(didTapBack), for: .touchUpInside)
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        let delBtn = NineKeyButton(type: .system)
        delBtn.setTitle("⌫", for: .normal)
        delBtn.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        delBtn.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 8)
        delBtn.addTarget(self, action: #selector(didTapBackspace), for: .touchUpInside)
        delBtn.translatesAutoresizingMaskIntoConstraints = false

        tabStack.axis = .horizontal
        tabStack.spacing = 4
        tabStack.distribution = .fillEqually
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        for (index, group) in groups.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(group.icon, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 18)
            btn.tag = index
            btn.addTarget(self, action: #selector(didTapTab(_:)), for: .touchUpInside)
            tabButtons.append(btn)
            tabStack.addArrangedSubview(btn)
        }

        bottomBar.addSubview(backBtn)
        bottomBar.addSubview(tabStack)
        bottomBar.addSubview(delBtn)

        addSubview(titleLabel)
        addSubview(scrollView)
        addSubview(bottomBar)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),

            scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -6),

            gridStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            gridStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -6),
            gridStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            gridStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            gridStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            bottomBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            bottomBar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            bottomBar.heightAnchor.constraint(equalToConstant: 36),

            backBtn.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            backBtn.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 2),
            backBtn.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -2),
            backBtn.widthAnchor.constraint(equalToConstant: 52),

            delBtn.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            delBtn.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 2),
            delBtn.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -2),
            delBtn.widthAnchor.constraint(equalToConstant: 48),

            tabStack.leadingAnchor.constraint(equalTo: backBtn.trailingAnchor, constant: 6),
            tabStack.trailingAnchor.constraint(equalTo: delBtn.leadingAnchor, constant: -6),
            tabStack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 2),
            tabStack.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -2),
        ])

        renderGroup(0)
    }

    private func renderGroup(_ index: Int) {
        selectedGroup = index
        let group = groups[index]
        titleLabel.text = group.title

        for (i, btn) in tabButtons.enumerated() {
            btn.applyStyle(
                background: i == index ? GoutouTheme.candidatePrimary : .clear,
                cornerRadius: 8
            )
        }

        for view in gridStack.arrangedSubviews {
            gridStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let columns = 8
        var rowItems: [String] = []
        for emoji in group.items {
            rowItems.append(emoji)
            if rowItems.count == columns {
                gridStack.addArrangedSubview(makeEmojiRow(rowItems))
                rowItems = []
            }
        }
        if !rowItems.isEmpty {
            gridStack.addArrangedSubview(makeEmojiRow(rowItems))
        }
        scrollView.setContentOffset(.zero, animated: false)
    }

    private func makeEmojiRow(_ items: [String]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 4
        row.heightAnchor.constraint(equalToConstant: 40).isActive = true

        for emoji in items {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(emoji, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 26)
            btn.payload = emoji
            btn.applyStyle(background: .clear, cornerRadius: 8)
            btn.addTarget(self, action: #selector(didTapEmoji(_:)), for: .touchUpInside)
            row.addArrangedSubview(btn)
        }
        return row
    }

    @objc private func didTapEmoji(_ sender: NineKeyButton) {
        guard let emoji = sender.payload else { return }
        GoutouHaptics.light()
        delegate?.emojiPicker(self, didSelect: emoji)
    }

    @objc private func didTapTab(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        renderGroup(sender.tag)
    }

    @objc private func didTapBackspace() {
        GoutouHaptics.light()
        delegate?.emojiPickerDidTapBackspace(self)
    }

    @objc private func didTapBack() {
        GoutouHaptics.light()
        delegate?.emojiPickerDidTapBack(self)
    }
}
