import UIKit

// MARK: - 1. 微信输入法风格：展开式全屏候选词网格（点击顶栏 ⌄ 展开）

final class WeTypeCandidateGridView: UIView {
    var onSelect: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let filterRow = UIStackView()
    private let allFilterBtn = NineKeyButton(type: .system)
    private let singleCharFilterBtn = NineKeyButton(type: .system)
    private let scrollView = GoutouScrollView()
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
    private let gridScroll = GoutouScrollView()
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
        gridScroll.delaysContentTouches = false
        gridScroll.canCancelContentTouches = true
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

    private let scrollView = GoutouScrollView()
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

// MARK: - 5. v5.0.18 极简 236pt 同高 2×4 军师菜单（点击左上角 🐶 零跳高展开）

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
    /// v5.0.18 Phase 3：瘦键盘·厚后端 236pt 同高军师菜单动作
    case openContactSwitcher
    case regenerateWithTone(String)
    case openPrivateAsk
    case openNote
    case setRelation(String)
    case triggerShortcutScanFallback
    case insertProbeQuestion(String)
    case cycleInputMode
}

final class WeTypeQuickMenuView: UIView {
    enum SubPage {
        case main
        case tonePicker
        case statusCard
        case moreTools
        /// TA 是你的谁
        case relation
    }

    var onAction: ((WeTypeQuickMenuAction) -> Void)?

    private let titleLabel = UILabel()
    private let backButton = NineKeyButton(type: .custom)
    private let closeButton = NineKeyButton(type: .custom)
    private let moreButton = NineKeyButton(type: .custom)
    private let contentStack = UIStackView()

    private var currentSubPage: SubPage = .main
    /// 在「更多」里切键盘类型时留在原页，方便连着切
    private var staysOnPage = false
    private var opensStatusFromHome = false
    private var lastActiveModeTag: Int = 0
    private var lastSkinName: String = ""
    private var lastShortcutScanEnabled: Bool = false
    private var lastContactName: String?
    private var lastBrainOnline: Bool = false
    private var lastIntimacyScore: Int?
    private var lastStage: String = ""
    private var lastStopLossLevel: Int = 0
    private var lastAnalysis: String = ""
    private var lastProbeQuestion: String = ""
    private var lastHardConstraints: [String] = []
    private var lastPlan: GoutouRapportPlan?
    private var lastRelationship = ""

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

        backButton.setTitle("←", for: .normal)
        backButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        backButton.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 12, foreground: GoutouTheme.text)
        backButton.accessibilityLabel = "返回军师菜单"
        backButton.isHidden = true
        backButton.addTarget(self, action: #selector(didTapBack), for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = "🐶 军师菜单"
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = GoutouTheme.text
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.isUserInteractionEnabled = true
        titleLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(didTapTitle)))

        closeButton.setImage(
            UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11.5, weight: .bold)),
            for: .normal
        )
        closeButton.accessibilityLabel = "关闭菜单"
        closeButton.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 12, foreground: GoutouTheme.secondary)
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(backButton)
        moreButton.setTitle("更多 ›", for: .normal)
        moreButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        moreButton.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 12, foreground: GoutouTheme.text)
        moreButton.accessibilityLabel = "更多功能"
        moreButton.addTarget(self, action: #selector(didTapMore), for: .touchUpInside)
        moreButton.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(titleLabel)
        header.addSubview(moreButton)
        header.addSubview(closeButton)

        contentStack.axis = .vertical
        contentStack.spacing = 8
        contentStack.distribution = .fillEqually
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(header)
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            header.heightAnchor.constraint(equalToConstant: 24),

            backButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            backButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 26),
            backButton.heightAnchor.constraint(equalToConstant: 24),

            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: moreButton.leadingAnchor, constant: -8),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            moreButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
            moreButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 58),
            moreButton.heightAnchor.constraint(equalToConstant: 24),

            closeButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24),

            contentStack.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    func render(
        activeModeTag: Int,
        skinName: String,
        shortcutScanEnabled: Bool = false,
        contactName: String? = nil,
        isBrainOnline: Bool = false,
        intimacyScore: Int? = nil,
        stage: String = "",
        stopLossLevel: Int = 0,
        analysis: String = "",
        probeQuestion: String = "",
        hardConstraints: [String] = [],
        plan: GoutouRapportPlan? = nil,
        relationship: String = "",
        resetToMain: Bool = true
    ) {
        lastActiveModeTag = activeModeTag
        lastSkinName = skinName
        lastShortcutScanEnabled = shortcutScanEnabled
        lastContactName = contactName
        lastBrainOnline = isBrainOnline
        lastIntimacyScore = intimacyScore
        lastStage = stage
        lastStopLossLevel = stopLossLevel
        lastAnalysis = analysis
        lastProbeQuestion = probeQuestion
        lastHardConstraints = hardConstraints
        lastPlan = plan
        lastRelationship = relationship
        if resetToMain && !staysOnPage {
            currentSubPage = .main
        }
        staysOnPage = false
        rebuildCurrentPage()
    }

    func switchSubPageForTesting(_ page: SubPage) {
        currentSubPage = page
        rebuildCurrentPage()
    }

    private func rebuildCurrentPage() {
        backgroundColor = GoutouTheme.panelBackground
        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        let isSub = (currentSubPage != .main)
        backButton.isHidden = !isSub
        moreButton.isHidden = isSub && currentSubPage != .statusCard
        moreButton.setTitle(currentSubPage == .statusCard ? "改关系" : "更多 ›", for: .normal)
        titleLabel.transform = isSub ? CGAffineTransform(translationX: 32, y: 0) : .identity

        switch currentSubPage {
        case .main:
            contentStack.distribution = .fillEqually
            let target = (lastContactName?.isEmpty == false) ? String(lastContactName!.prefix(6)) : "未选对象"
            if let plan = lastPlan, !plan.badge.isEmpty, lastContactName?.isEmpty == false {
                titleLabel.text = "\(target) · \(plan.title) ›"  // 点一下看凭什么、下一步怎么做
            } else {
                let scorePart = lastIntimacyScore.map { " · \($0)°" } ?? ""
                titleLabel.text = "🐶 \(target)\(scorePart) · \(lastBrainOnline ? "PC在线" : "纯手机")"
            }

            contentStack.addArrangedSubview(makeClosureRow([
                ("antenna.radiowaves.left.and.right", "切对象", { [weak self] in self?.onAction?(.openContactSwitcher) }, false),
                ("theatermasks.fill", "换语气", { [weak self] in self?.currentSubPage = .tonePicker; self?.rebuildCurrentPage() }, false),
            ]))
            contentStack.addArrangedSubview(makeClosureRow([
                ("bubble.left.and.text.bubble.right.fill", "问军师", { [weak self] in self?.onAction?(.openPrivateAsk) }, false),
                ("square.and.pencil", "记一条", { [weak self] in self?.onAction?(.openNote) }, false),
            ]))

        case .tonePicker:
            contentStack.distribution = .fillEqually
            titleLabel.text = "🎭 换语气 / 润色（直出 3 句到顶栏）"
            let row1: [(String, String, () -> Void, Bool)] = [
                ("bolt.fill", "极简自然", { [weak self] in self?.onAction?(.regenerateWithTone("shorter")) }, true),
                ("sparkles", "轻趣推拉", { [weak self] in self?.onAction?(.regenerateWithTone("playful")) }, false),
            ]
            let row2: [(String, String, () -> Void, Bool)] = [
                ("shield.lefthalf.filled", "稳重克制", { [weak self] in self?.onAction?(.regenerateWithTone("steady")) }, false),
                ("wand.and.stars", "润色当前草稿", { [weak self] in self?.onAction?(.regenerateWithTone("rewrite")) }, false),
            ]
            contentStack.addArrangedSubview(makeClosureRow(row1))
            contentStack.addArrangedSubview(makeClosureRow(row2))

        case .relation:
            contentStack.distribution = .fillEqually
            let name = (lastContactName?.isEmpty == false) ? lastContactName! : "TA"
            titleLabel.text = "\(name.prefix(6)) 看错了？点一个改过来"
            let choices: [(String, String)] = [
                ("sparkles", "暧昧"), ("heart.fill", "恋爱"), ("person.2.fill", "朋友"), ("briefcase.fill", "同事"),
                ("crown.fill", "老板"), ("doc.text.fill", "客户"), ("house.fill", "家人"), ("wand.and.stars", KeyboardViewController.autoRelation),
            ]
            let current = lastPlan?.isFixed == false ? KeyboardViewController.autoRelation : lastRelationship
            for half in [choices.prefix(4), choices.suffix(4)] {
                contentStack.addArrangedSubview(makeClosureRow(half.map { symbol, title in
                    (symbol, title, { [weak self] in self?.onAction?(.setRelation(title)) }, title == current)
                }))
            }

        case .statusCard where lastPlan != nil:
            contentStack.distribution = .fill
            if let plan = lastPlan { showPlan(plan) }

        case .statusCard:
            contentStack.distribution = .fill
            let name = (lastContactName?.isEmpty == false) ? lastContactName! : "当前对象"
            let sc = lastIntimacyScore.map { "\($0)°" } ?? "--°"
            let stg = lastStage.isEmpty ? "了解中" : lastStage
            titleLabel.text = "📊 \(String(name.prefix(6))) · \(sc) \(stg)"

            let card = UIStackView()
            card.axis = .vertical
            card.spacing = 6
            card.alignment = .fill
            card.isLayoutMarginsRelativeArrangement = true
            card.layoutMargins = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
            card.backgroundColor = GoutouTheme.card
            card.layer.cornerRadius = 12
            card.layer.cornerCurve = .continuous

            let summaryLbl = UILabel()
            if lastStopLossLevel >= 2 {
                summaryLbl.text = "⚠️ 止损预警（级别 \(lastStopLossLevel)）：\(lastAnalysis.isEmpty ? "近期互动偏单向消耗，建议降频保边界" : lastAnalysis)"
                summaryLbl.textColor = .systemOrange
            } else {
                summaryLbl.text = lastAnalysis.isEmpty
                    ? "PC 后端收到最新消息后，会自动推算亲密度、阶段与一句话建议。"
                    : "💡 \(lastAnalysis)"
                summaryLbl.textColor = GoutouTheme.text
            }
            summaryLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
            summaryLbl.numberOfLines = 2
            card.addArrangedSubview(summaryLbl)

            if !lastHardConstraints.isEmpty {
                let hcLbl = UILabel()
                hcLbl.text = "🚫 硬雷区：\(lastHardConstraints.prefix(4).joined(separator: " · "))"
                hcLbl.font = .systemFont(ofSize: 11.5, weight: .semibold)
                hcLbl.textColor = .systemRed
                hcLbl.lineBreakMode = .byTruncatingTail
                card.addArrangedSubview(hcLbl)
            }

            if !lastProbeQuestion.isEmpty {
                let qBtn = NineKeyButton(type: .custom)
                qBtn.setTitle("💬 顺嘴了解：\(lastProbeQuestion)", for: .normal)
                qBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                qBtn.titleLabel?.lineBreakMode = .byTruncatingTail
                qBtn.contentHorizontalAlignment = .left
                qBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
                qBtn.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 9, foreground: GoutouTheme.brand)
                qBtn.payload = lastProbeQuestion
                qBtn.addTarget(self, action: #selector(didTapProbeQuestion(_:)), for: .touchUpInside)
                card.addArrangedSubview(qBtn)
            }
            contentStack.addArrangedSubview(card)

        case .moreTools:
            contentStack.distribution = .fillEqually
            titleLabel.text = "更多"
            let modeTitle = ["九宫格", "26键", "英文"][min(max(lastActiveModeTag, 0), 2)]
            let row1: [(String, String, () -> Void, Bool)] = [
                ("chart.bar.xaxis", "你俩现在怎样", { [weak self] in self?.opensStatusFromHome = false; self?.currentSubPage = .statusCard; self?.rebuildCurrentPage() }, lastStopLossLevel >= 2),
                ("text.viewfinder", "截图识别", { [weak self] in self?.onAction?(.triggerShortcutScanFallback) }, false),
                ("keyboard", "键盘：\(modeTitle)", { [weak self] in self?.staysOnPage = true; self?.onAction?(.cycleInputMode) }, false),
                ("paintpalette.fill", "换皮肤", { [weak self] in self?.onAction?(.cycleSkin) }, false),
            ]
            let row2: [(String, String, () -> Void, Bool)] = [
                ("doc.on.clipboard.fill", "剪贴板", { [weak self] in self?.onAction?(.openClipboard) }, false),
                ("gearshape.fill", "接口设置", { [weak self] in self?.onAction?(.openLocalConfig) }, false),
                ("slider.horizontal.3", "高级工作台", { [weak self] in self?.onAction?(.openDeluxeHub) }, false),
            ]
            contentStack.addArrangedSubview(makeClosureRow(row1))
            contentStack.addArrangedSubview(makeClosureRow(row2))
        }
    }

    /// 走到哪一步：凭什么 / 还差什么 / 下一步 / 先别，外加一句可以直接发的
    private func showPlan(_ plan: GoutouRapportPlan) {
        let name = (lastContactName?.isEmpty == false) ? lastContactName! : "当前对象"
        titleLabel.text = "\(name.prefix(6)) · \(plan.title)"
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 5
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        card.backgroundColor = GoutouTheme.card
        card.layer.cornerRadius = 12
        card.layer.cornerCurve = .continuous
        let rows: [(String, String, UIColor)] = [
            ("现在", plan.now, GoutouTheme.text), ("还差", plan.need, GoutouTheme.secondary),
            ("下一步", plan.next, GoutouTheme.brand), ("先别", plan.avoid, GoutouTheme.warning),
        ]
        for (title, text, color) in rows where !text.isEmpty {
            let head = UILabel()
            head.text = title
            head.font = .systemFont(ofSize: 12, weight: .semibold)
            head.textColor = GoutouTheme.secondary
            head.setContentHuggingPriority(.required, for: .horizontal)
            head.widthAnchor.constraint(equalToConstant: 42).isActive = true
            let body = UILabel()
            body.text = text
            body.font = .systemFont(ofSize: 13, weight: .medium)
            body.textColor = color
            body.numberOfLines = title == "现在" ? 2 : 1
            body.adjustsFontSizeToFitWidth = true
            body.minimumScaleFactor = 0.8
            let row = UIStackView(arrangedSubviews: [head, body])
            row.spacing = 6
            row.alignment = .firstBaseline
            card.addArrangedSubview(row)
        }
        contentStack.addArrangedSubview(card)
        guard !plan.opener.isEmpty else { return }
        let send = NineKeyButton(type: .custom)
        send.setTitle("没话说就发：\(plan.opener)", for: .normal)
        send.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
        send.titleLabel?.lineBreakMode = .byTruncatingTail
        send.contentEdgeInsets = UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12)
        send.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 10, foreground: GoutouTheme.brand)
        send.payload = plan.opener
        send.heightAnchor.constraint(equalToConstant: 34).isActive = true
        send.addTarget(self, action: #selector(didTapProbeQuestion(_:)), for: .touchUpInside)
        contentStack.addArrangedSubview(send)
    }

    private func makeClosureRow(_ entries: [(String, String, () -> Void, Bool)]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 8
        row.distribution = .fillEqually

        for (symbol, title, handler, highlighted) in entries {
            let tile = MenuTileButton(symbol: symbol, title: title, highlighted: highlighted)
            tile.onTap = {
                GoutouHaptics.light()
                handler()
            }
            row.addArrangedSubview(tile)
        }
        return row
    }

    @objc private func didTapMore() {
        GoutouHaptics.light()
        currentSubPage = currentSubPage == .statusCard ? .relation : .moreTools
        rebuildCurrentPage()
    }

    @objc func didTapTitle() {
        guard currentSubPage == .main, lastPlan?.badge.isEmpty == false else { return }
        GoutouHaptics.light()
        currentSubPage = .statusCard
        opensStatusFromHome = true
        rebuildCurrentPage()
    }

    @objc private func didTapBack() {
        GoutouHaptics.light()
        // 从哪儿进的「你俩现在怎样」，就退回哪儿
        switch currentSubPage {
        case .relation: currentSubPage = .statusCard
        case .statusCard: currentSubPage = opensStatusFromHome ? .main : .moreTools
        default: currentSubPage = .main
        }
        rebuildCurrentPage()
    }

    @objc private func didTapProbeQuestion(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let q = sender.payload, !q.isEmpty else { return }
        onAction?(.insertProbeQuestion(q))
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

        let icon = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17.5, weight: .semibold)))
        icon.tintColor = highlighted ? GoutouTheme.brand : GoutouTheme.brand.withAlphaComponent(0.88)
        icon.contentMode = .scaleAspectFit

        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 11.5, weight: highlighted ? .bold : .medium)
        label.textColor = highlighted ? GoutouTheme.brand : GoutouTheme.text
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.spacing = 4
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
