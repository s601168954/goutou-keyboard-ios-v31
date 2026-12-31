import UIKit

// MARK: - 1. 微信输入法风格：展开式全屏候选词网格（点击顶栏 ⌄ 展开）

final class WeTypeCandidateGridView: UIView {
    var onSelect: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let filterRow = UIStackView()
    private let allFilterBtn = NineKeyButton(type: .system)
    private let singleCharFilterBtn = NineKeyButton(type: .system)
    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    private var allCandidates: [String] = []
    private var singleCharsOnly: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = GoutouTheme.background

        filterRow.axis = .horizontal
        filterRow.spacing = 6
        filterRow.distribution = .fillEqually
        filterRow.translatesAutoresizingMaskIntoConstraints = false

        allFilterBtn.setTitle("全部候选", for: .normal)
        allFilterBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        allFilterBtn.addTarget(self, action: #selector(didTapAllFilter), for: .touchUpInside)

        singleCharFilterBtn.setTitle("只看单字", for: .normal)
        singleCharFilterBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        singleCharFilterBtn.addTarget(self, action: #selector(didTapSingleCharFilter), for: .touchUpInside)

        filterRow.addArrangedSubview(allFilterBtn)
        filterRow.addArrangedSubview(singleCharFilterBtn)

        scrollView.showsVerticalScrollIndicator = true
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        let backBtn = NineKeyButton(type: .system)
        backBtn.setTitle("返回键盘", for: .normal)
        backBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        backBtn.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 8)
        backBtn.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        addSubview(filterRow)
        addSubview(scrollView)
        addSubview(backBtn)

        NSLayoutConstraint.activate([
            filterRow.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            filterRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            filterRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            filterRow.heightAnchor.constraint(equalToConstant: 28),

            scrollView.topAnchor.constraint(equalTo: filterRow.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scrollView.bottomAnchor.constraint(equalTo: backBtn.topAnchor, constant: -6),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            backBtn.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            backBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            backBtn.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            backBtn.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func render(candidates: [String]) {
        allCandidates = candidates
        singleCharsOnly = false
        rebuildGrid()
    }

    private func rebuildGrid() {
        backgroundColor = GoutouTheme.background
        let singleList = allCandidates.filter { $0.count == 1 }
        allFilterBtn.setTitle("全部 (\(allCandidates.count))", for: .normal)
        singleCharFilterBtn.setTitle("只看单字 (\(singleList.count))", for: .normal)
        allFilterBtn.applyStyle(
            background: !singleCharsOnly ? GoutouTheme.brand : GoutouTheme.card,
            cornerRadius: 8,
            foreground: !singleCharsOnly ? .white : GoutouTheme.text
        )
        singleCharFilterBtn.applyStyle(
            background: singleCharsOnly ? GoutouTheme.brand : GoutouTheme.card,
            cornerRadius: 8,
            foreground: singleCharsOnly ? .white : GoutouTheme.text
        )
        filterRow.isHidden = singleList.isEmpty || singleList.count == allCandidates.count

        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let displayed = singleCharsOnly ? singleList : allCandidates
        // 单字/短词 5 列高效扫字，长词自动占 2 格不挤压变形
        let cols = singleCharsOnly ? 5 : 4
        var rowItems: [String] = []
        for word in displayed {
            rowItems.append(word)
            if rowItems.count == cols {
                stack.addArrangedSubview(makeRow(rowItems))
                rowItems = []
            }
        }
        if !rowItems.isEmpty {
            while rowItems.count < cols { rowItems.append("") }
            stack.addArrangedSubview(makeRow(rowItems))
        }
        scrollView.setContentOffset(.zero, animated: false)
    }

    @objc private func didTapAllFilter() {
        guard singleCharsOnly else { return }
        GoutouHaptics.selection()
        singleCharsOnly = false
        rebuildGrid()
    }

    @objc private func didTapSingleCharFilter() {
        guard !singleCharsOnly else { return }
        GoutouHaptics.selection()
        singleCharsOnly = true
        rebuildGrid()
    }

    private func makeRow(_ items: [String]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 5
        row.heightAnchor.constraint(equalToConstant: 36).isActive = true

        for word in items {
            let btn = NineKeyButton(type: .system)
            if word.isEmpty {
                btn.isUserInteractionEnabled = false
                btn.backgroundColor = .clear
            } else {
                btn.setTitle(word, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: word.count >= 4 ? 14 : 16, weight: .regular)
                btn.titleLabel?.adjustsFontSizeToFitWidth = true
                btn.titleLabel?.minimumScaleFactor = 0.72
                btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
                btn.payload = word
                btn.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7.5)
                btn.addTarget(self, action: #selector(didTapWord(_:)), for: .touchUpInside)
            }
            row.addArrangedSubview(btn)
        }
        return row
    }

    @objc private func didTapWord(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let word = sender.payload else { return }
        onSelect?(word)
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onClose?()
    }
}

// MARK: - 2. 微信输入法风格：左分类竖栏 + 右网格符号面板

final class WeTypeSymbolPanelView: UIView {
    var onInsert: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onClose: (() -> Void)?

    private struct Category {
        let title: String
        let items: [String]
    }

    private let categories: [Category] = [
        Category(title: "常用", items: [
            "，", "。", "？", "！", "/", "、", "：", "；",
            "…", "～", "—", "·", "「", "」", "（", "）",
            "“", "”", "@", "#", "￥", "%", "&", "❤️",
        ]),
        Category(title: "中文", items: [
            "，", "。", "？", "！", "、", "；", "：", "……",
            "——", "「", "」", "『", "』", "《", "》", "【",
            "】", "（", "）", "“", "”", "‘", "’", "·",
        ]),
        Category(title: "英文", items: [
            ",", ".", "?", "!", ":", ";", "'", "\"",
            "(", ")", "[", "]", "{", "}", "<", ">",
            "-", "_", "/", "\\", "|", "~", "`", "^",
        ]),
        Category(title: "数学", items: [
            "+", "-", "×", "÷", "=", "≠", "≈", "±",
            "<", ">", "≤", "≥", "%", "‰", "°", "℃",
            "√", "∞", "π", "∑", "²", "³", "½", "¼",
        ]),
        Category(title: "序号", items: [
            "①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧",
            "⑨", "⑩", "⑴", "⑵", "⑶", "⑷", "⑸", "⑹",
            "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ", "Ⅵ", "•", "▪",
        ]),
        Category(title: "颜文字", items: [
            "(・ω・)", "(≧▽≦)", "(╥﹏╥)", "(¬_¬)",
            "(｡•́︿•̀｡)", "(◍•ᴗ•◍)", "(*^▽^*)", "(╯°□°)╯",
            "(づ｡◕‿‿◕｡)づ", "ヽ(✿ﾟ▽ﾟ)ノ", "(๑•̀ㅂ•́)و✧", "(=^･ω･^=)",
        ]),
    ]

    private var selectedCategory = 0
    private let categoryStack = UIStackView()
    private var categoryButtons: [NineKeyButton] = []
    private let gridScroll = UIScrollView()
    private let gridStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = GoutouTheme.background

        let leftCard = UIView()
        leftCard.backgroundColor = GoutouTheme.card.withAlphaComponent(0.75)
        leftCard.layer.cornerRadius = 8
        leftCard.layer.cornerCurve = .continuous
        leftCard.translatesAutoresizingMaskIntoConstraints = false

        categoryStack.axis = .vertical
        categoryStack.distribution = .fillEqually
        categoryStack.spacing = 3
        categoryStack.translatesAutoresizingMaskIntoConstraints = false
        leftCard.addSubview(categoryStack)

        for (idx, cat) in categories.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(cat.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
            btn.tag = idx
            btn.addTarget(self, action: #selector(didTapCategory(_:)), for: .touchUpInside)
            categoryButtons.append(btn)
            categoryStack.addArrangedSubview(btn)
        }

        gridScroll.showsVerticalScrollIndicator = false
        gridScroll.alwaysBounceVertical = true
        gridScroll.translatesAutoresizingMaskIntoConstraints = false

        gridStack.axis = .vertical
        gridStack.spacing = 6
        gridStack.translatesAutoresizingMaskIntoConstraints = false
        gridScroll.addSubview(gridStack)

        let bottomRow = UIStackView()
        bottomRow.axis = .horizontal
        bottomRow.spacing = 6
        bottomRow.translatesAutoresizingMaskIntoConstraints = false

        let back = NineKeyButton(type: .system)
        back.setTitle("返回", for: .normal)
        back.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        back.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7)
        back.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)

        let del = NineKeyButton(type: .system)
        del.setTitle("⌫", for: .normal)
        del.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        del.applyKeycapStyle(background: GoutouTheme.function, cornerRadius: 7)
        del.addTarget(self, action: #selector(didTapDelete), for: .touchUpInside)

        bottomRow.addArrangedSubview(back)
        bottomRow.addArrangedSubview(del)
        back.widthAnchor.constraint(equalTo: bottomRow.widthAnchor, multiplier: 0.72).isActive = true

        addSubview(leftCard)
        addSubview(gridScroll)
        addSubview(bottomRow)

        NSLayoutConstraint.activate([
            leftCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            leftCard.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            leftCard.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -6),
            leftCard.widthAnchor.constraint(equalToConstant: 62),

            categoryStack.leadingAnchor.constraint(equalTo: leftCard.leadingAnchor, constant: 3),
            categoryStack.trailingAnchor.constraint(equalTo: leftCard.trailingAnchor, constant: -3),
            categoryStack.topAnchor.constraint(equalTo: leftCard.topAnchor, constant: 3),
            categoryStack.bottomAnchor.constraint(equalTo: leftCard.bottomAnchor, constant: -3),

            gridScroll.leadingAnchor.constraint(equalTo: leftCard.trailingAnchor, constant: 6),
            gridScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            gridScroll.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            gridScroll.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -6),

            gridStack.leadingAnchor.constraint(equalTo: gridScroll.contentLayoutGuide.leadingAnchor),
            gridStack.trailingAnchor.constraint(equalTo: gridScroll.contentLayoutGuide.trailingAnchor),
            gridStack.topAnchor.constraint(equalTo: gridScroll.contentLayoutGuide.topAnchor),
            gridStack.bottomAnchor.constraint(equalTo: gridScroll.contentLayoutGuide.bottomAnchor, constant: -4),
            gridStack.widthAnchor.constraint(equalTo: gridScroll.frameLayoutGuide.widthAnchor),

            bottomRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            bottomRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            bottomRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            bottomRow.heightAnchor.constraint(equalToConstant: 34),
        ])

        renderCategory(0)
    }

    private func renderCategory(_ index: Int) {
        selectedCategory = index
        for (i, btn) in categoryButtons.enumerated() {
            btn.applyStyle(
                background: i == index ? GoutouTheme.candidatePrimary : .clear,
                cornerRadius: 6,
                foreground: i == index ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
        }
        for v in gridStack.arrangedSubviews {
            gridStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let cat = categories[index]
        let cols = (cat.title == "颜文字") ? 2 : 4
        var row: [String] = []
        for sym in cat.items {
            row.append(sym)
            if row.count == cols {
                gridStack.addArrangedSubview(makeSymbolRow(row, smallFont: cols == 2))
                row = []
            }
        }
        if !row.isEmpty {
            while row.count < cols { row.append("") }
            gridStack.addArrangedSubview(makeSymbolRow(row, smallFont: cols == 2))
        }
        gridScroll.setContentOffset(.zero, animated: false)
    }

    private func makeSymbolRow(_ items: [String], smallFont: Bool) -> UIStackView {
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 5
        stack.heightAnchor.constraint(equalToConstant: 36).isActive = true

        for sym in items {
            let btn = NineKeyButton(type: .system)
            if sym.isEmpty {
                btn.isUserInteractionEnabled = false
            } else {
                btn.setTitle(sym, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: smallFont ? 14 : 18, weight: .regular)
                btn.payload = sym
                btn.applyKeycapStyle(background: GoutouTheme.key, cornerRadius: 7)
                btn.addTarget(self, action: #selector(didTapSymbol(_:)), for: .touchUpInside)
            }
            stack.addArrangedSubview(btn)
        }
        return stack
    }

    @objc private func didTapCategory(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        renderCategory(sender.tag)
    }

    @objc private func didTapSymbol(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let s = sender.payload else { return }
        onInsert?(s)
    }

    @objc private func didTapDelete() {
        GoutouHaptics.light()
        onDelete?()
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onClose?()
    }
}

// MARK: - 3. 微信输入法风格：大数字九宫格面板（123）

final class WeTypeNumberPadView: UIView {
    var onInsert: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onReturn: (() -> Void)?
    var onClose: (() -> Void)?

    private let returnButton = NineKeyButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setReturnTitle(_ title: String) {
        returnButton.setTitle(title, for: .normal)
    }

    private func setup() {
        backgroundColor = GoutouTheme.background

        let root = UIStackView()
        root.axis = .horizontal
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        // 左列：常用运算/连接符号
        let leftCol = UIStackView()
        leftCol.axis = .vertical
        leftCol.distribution = .fillEqually
        leftCol.spacing = 6
        leftCol.widthAnchor.constraint(equalToConstant: 52).isActive = true
        for sym in ["+", "-", "×", "."] {
            leftCol.addArrangedSubview(makeKey(sym, bg: GoutouTheme.function, font: 18, action: #selector(didTapLiteral(_:))))
        }

        // 中间：3×4 大数字键
        let centerCol = UIStackView()
        centerCol.axis = .vertical
        centerCol.distribution = .fillEqually
        centerCol.spacing = 6
        let rows = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
            ["返回", "0", "空格"],
        ]
        for r in rows {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.distribution = .fillEqually
            rowStack.spacing = 6
            for item in r {
                if item == "返回" {
                    rowStack.addArrangedSubview(makeKey("返回", bg: GoutouTheme.function, font: 14.5, action: #selector(didTapClose)))
                } else if item == "空格" {
                    rowStack.addArrangedSubview(makeKey("空格", bg: GoutouTheme.function, font: 14.5, action: #selector(didTapSpace)))
                } else {
                    rowStack.addArrangedSubview(makeKey(item, bg: GoutouTheme.key, font: 22, action: #selector(didTapLiteral(_:))))
                }
            }
            centerCol.addArrangedSubview(rowStack)
        }

        // 右列：⌫ + @ + 两行高发送/换行键
        let rightCol = UIStackView()
        rightCol.axis = .vertical
        rightCol.spacing = 6
        rightCol.widthAnchor.constraint(equalToConstant: 60).isActive = true

        let delBtn = makeKey("⌫", bg: GoutouTheme.function, font: 18, action: #selector(didTapDelete))
        let atBtn = makeKey("@", bg: GoutouTheme.function, font: 17, action: #selector(didTapLiteral(_:)))
        returnButton.setTitle("换行", for: .normal)
        returnButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        returnButton.applyKeycapStyle(background: GoutouTheme.brand, cornerRadius: 7, foreground: .white)
        returnButton.addTarget(self, action: #selector(didTapReturn), for: .touchUpInside)

        rightCol.addArrangedSubview(delBtn)
        rightCol.addArrangedSubview(atBtn)
        rightCol.addArrangedSubview(returnButton)

        delBtn.heightAnchor.constraint(equalTo: atBtn.heightAnchor).isActive = true
        returnButton.heightAnchor.constraint(equalTo: delBtn.heightAnchor, multiplier: 2, constant: 6).isActive = true

        root.addArrangedSubview(leftCol)
        root.addArrangedSubview(centerCol)
        root.addArrangedSubview(rightCol)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    private func makeKey(_ title: String, bg: UIColor, font: CGFloat, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: font, weight: .medium)
        btn.payload = title
        btn.applyKeycapStyle(background: bg, cornerRadius: 7)
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    @objc private func didTapLiteral(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        if let s = sender.payload { onInsert?(s) }
    }

    @objc private func didTapSpace() {
        GoutouHaptics.light()
        onInsert?(" ")
    }

    @objc private func didTapDelete() {
        GoutouHaptics.light()
        onDelete?()
    }

    @objc private func didTapReturn() {
        GoutouHaptics.medium()
        onReturn?()
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onClose?()
    }
}

// MARK: - 4. 微信输入法风格：本地剪贴板历史面板（支持一键粘贴 + 一键出下一句）

enum WeTypeClipboardHistory {
    private static let key = "goutou.wetype.clipboard.history.v1"

    /// Keep pasted model setup values out of clipboard history and out of automatic chat context.
    static func isReserved(_ raw: String, configuredKey: String? = nil) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if GoutouSmartBridge.isTextTransfer(text) || text.hasPrefix(GoutouConfig.marker) { return true }
        let head = text.prefix(48).lowercased()
        if ["sk-", "sk_", "aiza", "bearer ", "authorization:", "api_key=", "api-key:", "apikey=", "key="]
            .contains(where: { head.hasPrefix($0) }) { return true }
        if let key = configuredKey, !key.isEmpty, text == key { return true }
        guard text.count >= 24, !text.contains("://") else { return false }
        return text.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
                || [43, 45, 46, 47, 61, 95].contains(byte)
        }
    }

    static func load() -> [String] {
        let existing = UserDefaults.standard.stringArray(forKey: key) ?? []
        let secret = existing.isEmpty ? nil : GoutouConfig.load()?.apiKey
        return existing.filter { !isReserved($0, configuredKey: secret) }
    }

    static func record(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 600 else { return }
        guard !isReserved(clean) else { return }
        var items = load()
        items.removeAll { $0 == clean }
        items.insert(clean, at: 0)
        if items.count > 15 { items = Array(items.prefix(15)) }
        UserDefaults.standard.set(items, forKey: key)
    }

    static func remove(at index: Int) {
        var items = load()
        guard index >= 0 && index < items.count else { return }
        items.remove(at: index)
        UserDefaults.standard.set(items, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

final class WeTypeClipboardPanelView: UIView {
    var onInsert: ((String) -> Void)?
    var onAnalyzeAsNext: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private var items: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = GoutouTheme.panelBackground

        let header = UIView()
        header.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = "📋 剪贴板历史"
        title.font = .systemFont(ofSize: 13.5, weight: .semibold)
        title.textColor = GoutouTheme.text
        title.translatesAutoresizingMaskIntoConstraints = false

        let clearBtn = NineKeyButton(type: .system)
        clearBtn.setTitle("清空", for: .normal)
        clearBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
        clearBtn.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 11)
        clearBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        clearBtn.addTarget(self, action: #selector(didTapClear), for: .touchUpInside)
        clearBtn.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = NineKeyButton(type: .system)
        closeBtn.setTitle("返回", for: .normal)
        closeBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        closeBtn.applyStyle(background: GoutouTheme.brand, cornerRadius: 11, foreground: .white)
        closeBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        closeBtn.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(title)
        header.addSubview(clearBtn)
        header.addSubview(closeBtn)

        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        addSubview(header)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            header.heightAnchor.constraint(equalToConstant: 30),

            title.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            title.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            closeBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            clearBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -6),
            clearBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])
    }

    func reload(currentPasteboard: String?) {
        backgroundColor = GoutouTheme.panelBackground
        if let current = currentPasteboard {
            WeTypeClipboardHistory.record(current)
        }
        items = WeTypeClipboardHistory.load()

        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if items.isEmpty {
            let empty = UILabel()
            empty.text = "剪贴板还没有记录，复制对方的微信消息后会出现在这里。"
            empty.font = .systemFont(ofSize: 13)
            empty.textColor = GoutouTheme.secondary
            empty.numberOfLines = 0
            empty.textAlignment = .center
            stack.addArrangedSubview(empty)
            return
        }

        for (idx, text) in items.enumerated() {
            let card = UIView()
            card.backgroundColor = GoutouTheme.card
            card.layer.cornerRadius = 11
            card.layer.cornerCurve = .continuous

            let label = UILabel()
            label.text = text
            label.font = .systemFont(ofSize: 13.5)
            label.textColor = GoutouTheme.text
            label.numberOfLines = 2
            label.translatesAutoresizingMaskIntoConstraints = false

            let pasteBtn = NineKeyButton(type: .system)
            pasteBtn.setTitle("粘贴", for: .normal)
            pasteBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            pasteBtn.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 9)
            pasteBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            pasteBtn.tag = idx
            pasteBtn.addTarget(self, action: #selector(didTapPaste(_:)), for: .touchUpInside)
            pasteBtn.translatesAutoresizingMaskIntoConstraints = false

            let askBtn = NineKeyButton(type: .system)
            askBtn.setTitle("⚡ 帮我回", for: .normal)
            askBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            askBtn.applyStyle(background: GoutouTheme.candidatePrimary, cornerRadius: 9, foreground: GoutouTheme.candidatePrimaryText)
            askBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            askBtn.tag = idx
            askBtn.addTarget(self, action: #selector(didTapAsk(_:)), for: .touchUpInside)
            askBtn.translatesAutoresizingMaskIntoConstraints = false

            card.addSubview(label)
            card.addSubview(pasteBtn)
            card.addSubview(askBtn)

            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
                label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),

                askBtn.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 8),
                askBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
                askBtn.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),

                pasteBtn.centerYAnchor.constraint(equalTo: askBtn.centerYAnchor),
                pasteBtn.trailingAnchor.constraint(equalTo: askBtn.leadingAnchor, constant: -8),
            ])
            stack.addArrangedSubview(card)
        }
    }

    @objc private func didTapPaste(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard sender.tag < items.count else { return }
        onInsert?(items[sender.tag])
    }

    @objc private func didTapAsk(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard sender.tag < items.count else { return }
        onAnalyzeAsNext?(items[sender.tag])
    }

    @objc private func didTapClear() {
        GoutouHaptics.light()
        WeTypeClipboardHistory.clear()
        reload(currentPasteboard: nil)
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onClose?()
    }
}

// MARK: - 5. 微信输入法风格：2×4 快捷功能抽屉（点击左上角 🐶 弹出）

enum WeTypeQuickMenuAction {
    case modeNineKey
    case modeFullPinyin
    case modeEnglish
    case openDeluxeHub
    case openMentor
    case toggleShortcutScan
    case openClipboard
    case cycleSkin
    case openLocalConfig
    case close
}

final class WeTypeQuickMenuView: UIView {
    var onAction: ((WeTypeQuickMenuAction) -> Void)?

    private let grid = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        backgroundColor = GoutouTheme.panelBackground

        let header = UIView()
        header.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = "🐶 快捷切换"
        title.font = .systemFont(ofSize: 13.5, weight: .semibold)
        title.textColor = GoutouTheme.text
        title.translatesAutoresizingMaskIntoConstraints = false

        let close = NineKeyButton(type: .system)
        close.setImage(
            UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)),
            for: .normal
        )
        close.accessibilityLabel = "完成"
        close.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 14, foreground: GoutouTheme.secondary)
        close.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        close.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(title)
        header.addSubview(close)

        grid.axis = .vertical
        grid.spacing = 10
        grid.distribution = .fillEqually
        grid.translatesAutoresizingMaskIntoConstraints = false

        addSubview(header)
        addSubview(grid)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            header.heightAnchor.constraint(equalToConstant: 28),

            title.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            title.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            close.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            close.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 28),
            close.heightAnchor.constraint(equalToConstant: 28),

            grid.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }

    /// 精简快捷中控：仅保留最实用、零冗余的 5 项（上排 3 种输入键盘，下排 剪贴板 + 外观皮肤）。
    func render(activeModeTag: Int, skinName: String, shortcutScanEnabled: Bool = false) {
        backgroundColor = GoutouTheme.panelBackground
        for v in grid.arrangedSubviews {
            grid.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        let row1: [(String, String, WeTypeQuickMenuAction, Bool)] = [
            ("square.grid.3x3.fill", "九宫格", .modeNineKey, activeModeTag == 0),
            ("keyboard", "26键全拼", .modeFullPinyin, activeModeTag == 1),
            ("textformat.abc", "英文键盘", .modeEnglish, activeModeTag == 2),
        ]
        let row2: [(String, String, WeTypeQuickMenuAction, Bool)] = [
            ("doc.on.clipboard.fill", "剪贴板历史", .openClipboard, false),
            ("paintpalette.fill", "皮肤 · \(skinName)", .cycleSkin, false),
            ("gearshape.fill", "接口设置", .openLocalConfig, false),
        ]

        grid.addArrangedSubview(makeRow(row1))
        grid.addArrangedSubview(makeRow(row2))
    }

    private func makeRow(_ entries: [(String, String, WeTypeQuickMenuAction, Bool)]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.distribution = .fillEqually

        for (symbol, title, action, highlighted) in entries {
            let tile = MenuTileButton(symbol: symbol, title: title, highlighted: highlighted)
            tile.onTap = { [weak self] in
                GoutouHaptics.light()
                self?.onAction?(action)
            }
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onAction?(.close)
    }
}

private final class MenuTileButton: UIControl {
    var onTap: (() -> Void)?

    init(symbol: String, title: String, highlighted: Bool) {
        super.init(frame: .zero)
        backgroundColor = highlighted ? GoutouTheme.brand.withAlphaComponent(0.14) : GoutouTheme.card
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.borderWidth = highlighted ? 1.2 : 0.5
        layer.borderColor = (highlighted ? GoutouTheme.brand.withAlphaComponent(0.45) : GoutouTheme.divider.withAlphaComponent(0.22)).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.04
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)

        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
        icon.tintColor = highlighted ? GoutouTheme.brand : GoutouTheme.brand.withAlphaComponent(0.88)
        icon.contentMode = .scaleAspectFit

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 13, weight: highlighted ? .bold : .medium)
        label.textColor = highlighted ? GoutouTheme.brand : GoutouTheme.text
        label.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.spacing = 6
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
        ])

        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.65 : 1.0 }
    }

    @objc private func handleTap() {
        onTap?()
    }
}
