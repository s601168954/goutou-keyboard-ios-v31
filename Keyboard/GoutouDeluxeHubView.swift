import UIKit

/// 键盘内「✨ 狗头军师 · 豪华工作台」（v5.0.0）：
/// 不离开微信，即可一站式使用：
/// 1. ⚡ 策略下一句（完整 43 篇 goutoujunshi 知识库按需路由 + 潜台词透视 + 6 维风格回复 + 3 种后续分支预演）
/// 2. ✨ 润色大师（6 种人设风格原地升级草稿）
/// 3. 📖 43 篇离线锦囊（零网络零延迟，8 大高频社交场景秒发神回复）
/// 4. 👤 档案速切 & 速记（一键切换聊天对象、切换语气、记住剪贴板关键事实）
struct GoutouDeluxeSnapshot {
    var personName: String
    var profiles: [GoutouPersonProfile]
    var activeProfileID: UUID
    var defaultTone: String
    var analysisHeadline: String
    var subtext: String
    var matchedGuides: [String]
    var replies: [String]
    var followUps: [String]
    var rewriteDraft: String
    var rewriteReplies: [String]
    var isLoading: Bool
    var statusBanner: String?
    var shortcutScanEnabled: Bool
}

enum GoutouDeluxeAction {
    case close
    case triggerScanOrAnalyze
    case triggerOfflineFallback
    case openClassicMentor
    case insertText(String, replaceDraft: Bool)
    case rewriteWithTone(String)
    case selectProfile(UUID)
    case saveClipboardToMemory
    case setDefaultTone(String)
}

final class GoutouDeluxeHubView: UIView {

    enum Tab: Int, CaseIterable {
        case strategy = 0
        case rewrite = 1
        case tactics = 2
        case profile = 3

        var title: String {
            switch self {
            case .strategy: return "⚡ 下句"
            case .rewrite: return "✨ 润色"
            case .tactics: return "📖 锦囊"
            case .profile: return "👤 档案"
            }
        }
    }

    var onAction: ((GoutouDeluxeAction) -> Void)?

    private var activeTab: Tab = .strategy
    private var selectedDeckIndex = 0
    private var latestSnapshot: GoutouDeluxeSnapshot?

    private let headerBar = UIView()
    private let tabStack = UIStackView()
    private var tabButtons: [NineKeyButton] = []
    private let closeButton = NineKeyButton(type: .system)
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let tonePresets = ["自然高情商", "幽默风趣", "温柔共情", "暧昧升温", "体面拒绝", "职场得体"]
    private let styleBadges = ["稳健接住", "轻松幽默", "温柔共情", "自然推进", "反客为主", "清晰边界"]

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func selectTab(_ tab: Tab) {
        activeTab = tab
        updateTabButtons()
        if let snap = latestSnapshot {
            rebuildBody(snap)
        }
    }

    func render(_ snapshot: GoutouDeluxeSnapshot) {
        latestSnapshot = snapshot
        backgroundColor = GoutouTheme.panelBackground
        updateTabButtons()
        rebuildBody(snapshot)
    }

    private func setup() {
        backgroundColor = GoutouTheme.panelBackground
        clipsToBounds = true

        headerBar.translatesAutoresizingMaskIntoConstraints = false
        tabStack.axis = .horizontal
        tabStack.spacing = 5
        tabStack.distribution = .fillEqually
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        for tab in Tab.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tab.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            btn.tag = tab.rawValue
            btn.addTarget(self, action: #selector(didTapTab(_:)), for: .touchUpInside)
            tabButtons.append(btn)
            tabStack.addArrangedSubview(btn)
        }

        closeButton.setTitle("返回", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        closeButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 11)
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        headerBar.addSubview(tabStack)
        headerBar.addSubview(closeButton)

        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        contentStack.axis = .vertical
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        addSubview(headerBar)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            headerBar.heightAnchor.constraint(equalToConstant: 28),

            closeButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            tabStack.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor),
            tabStack.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
            tabStack.topAnchor.constraint(equalTo: headerBar.topAnchor),
            tabStack.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -6),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])

        updateTabButtons()
    }

    private func updateTabButtons() {
        for (idx, btn) in tabButtons.enumerated() {
            let selected = (idx == activeTab.rawValue)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 11,
                foreground: selected ? .white : GoutouTheme.text
            )
        }
    }

    private func clearContent() {
        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
    }

    private func rebuildBody(_ snap: GoutouDeluxeSnapshot) {
        clearContent()

        if let banner = snap.statusBanner, !banner.isEmpty {
            let card = makeBannerCard(banner, accent: snap.isLoading ? GoutouTheme.brand : GoutouTheme.warning)
            contentStack.addArrangedSubview(card)
        }

        switch activeTab {
        case .strategy:
            buildStrategyTab(snap)
        case .rewrite:
            buildRewriteTab(snap)
        case .tactics:
            buildTacticsTab()
        case .profile:
            buildProfileTab(snap)
        }
        scrollView.setContentOffset(.zero, animated: false)
    }

    // MARK: - Tab 1: 策略下一句 + 43 篇知识库命中 + 后续分支预演

    private func buildStrategyTab(_ snap: GoutouDeluxeSnapshot) {
        let actionRow = UIStackView()
        actionRow.axis = .horizontal
        actionRow.spacing = 6
        actionRow.distribution = .fillEqually

        let scanBtn = makeActionChip(
            title: snap.isLoading ? "思考中…" : "⚡ 秒算下一句",
            primary: true,
            action: #selector(didTapScanOrAnalyze)
        )
        scanBtn.isEnabled = !snap.isLoading

        let offlineBtn = makeActionChip(
            title: "🎲 离线急救",
            primary: false,
            action: #selector(didTapOfflineFallback)
        )

        let classicBtn = makeActionChip(
            title: "🧠 深度面板",
            primary: false,
            action: #selector(didTapClassicMentor)
        )

        actionRow.addArrangedSubview(scanBtn)
        actionRow.addArrangedSubview(offlineBtn)
        actionRow.addArrangedSubview(classicBtn)
        contentStack.addArrangedSubview(actionRow)

        // 命中秘籍 + 局势洞察卡
        if !snap.analysisHeadline.isEmpty || !snap.subtext.isEmpty || !snap.matchedGuides.isEmpty {
            let card = UIView()
            card.backgroundColor = GoutouTheme.card
            card.layer.cornerRadius = 11
            card.layer.cornerCurve = .continuous

            let inner = UIStackView()
            inner.axis = .vertical
            inner.spacing = 4
            inner.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(inner)

            if !snap.matchedGuides.isEmpty {
                let tag = UILabel()
                tag.text = "📖 已挂载 Skill：\(snap.matchedGuides.joined(separator: " · "))"
                tag.font = .systemFont(ofSize: 11, weight: .semibold)
                tag.textColor = GoutouTheme.brand
                tag.numberOfLines = 1
                inner.addArrangedSubview(tag)
            }
            if !snap.analysisHeadline.isEmpty {
                let headline = UILabel()
                headline.text = "洞察：\(snap.analysisHeadline)"
                headline.font = .systemFont(ofSize: 13, weight: .semibold)
                headline.textColor = GoutouTheme.text
                headline.numberOfLines = 2
                inner.addArrangedSubview(headline)
            }
            if !snap.subtext.isEmpty {
                let sub = UILabel()
                sub.text = "潜台词：\(snap.subtext)"
                sub.font = .systemFont(ofSize: 12)
                sub.textColor = GoutouTheme.secondary
                sub.numberOfLines = 2
                inner.addArrangedSubview(sub)
            }

            NSLayoutConstraint.activate([
                inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
                inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
                inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
                inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            ])
            contentStack.addArrangedSubview(card)
        }

        if snap.replies.isEmpty {
            let empty = UILabel()
            empty.text = "复制对方一句话，或轻点手机背面识屏，再点「⚡ 秒算下一句」即可按 43 篇军师秘籍生成 6 条风格分明的微信回复。"
            empty.font = .systemFont(ofSize: 12.5)
            empty.textColor = GoutouTheme.secondary
            empty.numberOfLines = 0
            empty.textAlignment = .center
            contentStack.addArrangedSubview(empty)
        } else {
            for (idx, reply) in snap.replies.enumerated() {
                let badge = idx < styleBadges.count ? styleBadges[idx] : "推荐"
                contentStack.addArrangedSubview(makeReplyCard(badge: badge, text: reply, replaceDraft: false))
            }
        }

        if !snap.followUps.isEmpty {
            let branchCard = UIView()
            branchCard.backgroundColor = GoutouTheme.card
            branchCard.layer.cornerRadius = 11
            branchCard.layer.cornerCurve = .continuous

            let v = UIStackView()
            v.axis = .vertical
            v.spacing = 4
            v.translatesAutoresizingMaskIntoConstraints = false
            branchCard.addSubview(v)

            let title = UILabel()
            title.text = "🔮 发送后对方反应预演"
            title.font = .systemFont(ofSize: 11.5, weight: .semibold)
            title.textColor = GoutouTheme.brand
            v.addArrangedSubview(title)

            for item in snap.followUps {
                let lbl = UILabel()
                lbl.text = "• \(item)"
                lbl.font = .systemFont(ofSize: 12)
                lbl.textColor = GoutouTheme.text
                lbl.numberOfLines = 2
                v.addArrangedSubview(lbl)
            }
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: branchCard.topAnchor, constant: 8),
                v.bottomAnchor.constraint(equalTo: branchCard.bottomAnchor, constant: -8),
                v.leadingAnchor.constraint(equalTo: branchCard.leadingAnchor, constant: 10),
                v.trailingAnchor.constraint(equalTo: branchCard.trailingAnchor, constant: -10),
            ])
            contentStack.addArrangedSubview(branchCard)
        }
    }

    // MARK: - Tab 2: 润色大师

    private func buildRewriteTab(_ snap: GoutouDeluxeSnapshot) {
        let previewCard = UIView()
        previewCard.backgroundColor = GoutouTheme.card
        previewCard.layer.cornerRadius = 10
        previewCard.layer.cornerCurve = .continuous

        let previewLabel = UILabel()
        previewLabel.text = snap.rewriteDraft.isEmpty
            ? "先在微信输入框打一句大白话（或复制一段草稿），再点下方风格一键润色升级。"
            : "当前草稿：\(snap.rewriteDraft)"
        previewLabel.font = .systemFont(ofSize: 12.5)
        previewLabel.textColor = snap.rewriteDraft.isEmpty ? GoutouTheme.secondary : GoutouTheme.text
        previewLabel.numberOfLines = 2
        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        previewCard.addSubview(previewLabel)
        NSLayoutConstraint.activate([
            previewLabel.topAnchor.constraint(equalTo: previewCard.topAnchor, constant: 8),
            previewLabel.bottomAnchor.constraint(equalTo: previewCard.bottomAnchor, constant: -8),
            previewLabel.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 10),
            previewLabel.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor, constant: -10),
        ])
        contentStack.addArrangedSubview(previewCard)

        // 2×3 风格按钮
        let row1 = UIStackView()
        let row2 = UIStackView()
        for r in [row1, row2] {
            r.axis = .horizontal
            r.spacing = 6
            r.distribution = .fillEqually
        }
        for (idx, tone) in tonePresets.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tone, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            btn.payload = tone
            let isDefault = (tone == snap.defaultTone)
            btn.applyStyle(
                background: isDefault ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                cornerRadius: 9,
                foreground: isDefault ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
            btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
            btn.addTarget(self, action: #selector(didTapRewriteTone(_:)), for: .touchUpInside)
            if idx < 3 { row1.addArrangedSubview(btn) } else { row2.addArrangedSubview(btn) }
        }
        contentStack.addArrangedSubview(row1)
        contentStack.addArrangedSubview(row2)

        for (idx, item) in snap.rewriteReplies.enumerated() {
            contentStack.addArrangedSubview(makeReplyCard(badge: "替换版 \(idx + 1)", text: item, replaceDraft: true))
        }
    }

    // MARK: - Tab 3: 43 篇实战精华离线锦囊

    private func buildTacticsTab() {
        let decks = GoutouSkillRouter.offlineDecks
        let catScroll = UIScrollView()
        catScroll.showsHorizontalScrollIndicator = false
        catScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let catStack = UIStackView()
        catStack.axis = .horizontal
        catStack.spacing = 6
        catStack.translatesAutoresizingMaskIntoConstraints = false
        catScroll.addSubview(catStack)

        for (idx, deck) in decks.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(deck.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.tag = idx
            let active = (idx == selectedDeckIndex)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 12,
                foreground: active ? .white : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapDeck(_:)), for: .touchUpInside)
            catStack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            catStack.leadingAnchor.constraint(equalTo: catScroll.contentLayoutGuide.leadingAnchor),
            catStack.trailingAnchor.constraint(equalTo: catScroll.contentLayoutGuide.trailingAnchor),
            catStack.topAnchor.constraint(equalTo: catScroll.contentLayoutGuide.topAnchor),
            catStack.bottomAnchor.constraint(equalTo: catScroll.contentLayoutGuide.bottomAnchor),
            catStack.heightAnchor.constraint(equalTo: catScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(catScroll)

        let deck = decks[min(selectedDeckIndex, decks.count - 1)]
        let tipCard = makeBannerCard("心法（\(deck.subtitle)）：\(deck.principle)", accent: GoutouTheme.brand)
        contentStack.addArrangedSubview(tipCard)

        for line in deck.lines {
            contentStack.addArrangedSubview(makeReplyCard(badge: "点发", text: line, replaceDraft: false))
        }
    }

    // MARK: - Tab 4: 人物档案速切与记忆速记

    private func buildProfileTab(_ snap: GoutouDeluxeSnapshot) {
        let saveMemBtn = makeActionChip(
            title: "💾 把剪贴板记入「\(snap.personName)」的长期记忆",
            primary: true,
            action: #selector(didTapSaveMemory)
        )
        contentStack.addArrangedSubview(saveMemBtn)

        let toneHeader = UILabel()
        toneHeader.text = "默认回复风格（当前：\(snap.defaultTone)）"
        toneHeader.font = .systemFont(ofSize: 12, weight: .semibold)
        toneHeader.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(toneHeader)

        let toneRow1 = UIStackView()
        let toneRow2 = UIStackView()
        for r in [toneRow1, toneRow2] {
            r.axis = .horizontal
            r.spacing = 6
            r.distribution = .fillEqually
        }
        for (idx, tone) in tonePresets.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tone, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
            btn.payload = tone
            let selected = (tone == snap.defaultTone)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 8,
                foreground: selected ? .white : GoutouTheme.text
            )
            btn.heightAnchor.constraint(equalToConstant: 28).isActive = true
            btn.addTarget(self, action: #selector(didTapSetDefaultTone(_:)), for: .touchUpInside)
            if idx < 3 { toneRow1.addArrangedSubview(btn) } else { toneRow2.addArrangedSubview(btn) }
        }
        contentStack.addArrangedSubview(toneRow1)
        contentStack.addArrangedSubview(toneRow2)

        let personHeader = UILabel()
        personHeader.text = "切换当前聊天对象（\(snap.profiles.count) 位档案）"
        personHeader.font = .systemFont(ofSize: 12, weight: .semibold)
        personHeader.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(personHeader)

        for profile in snap.profiles {
            let btn = NineKeyButton(type: .system)
            let isCurrent = (profile.id == snap.activeProfileID)
            btn.setTitle(isCurrent ? "✓ \(profile.name)（当前）" : "👤 \(profile.name)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: isCurrent ? .semibold : .regular)
            btn.contentHorizontalAlignment = .leading
            btn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            btn.payload = profile.id.uuidString
            btn.applyStyle(
                background: isCurrent ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                cornerRadius: 10,
                foreground: isCurrent ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapProfile(_:)), for: .touchUpInside)
            contentStack.addArrangedSubview(btn)
        }
    }

    // MARK: - 卡片构造器

    private func makeActionChip(title: String, primary: Bool, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.applyStyle(
            background: primary ? GoutouTheme.brand : GoutouTheme.card,
            cornerRadius: 10,
            foreground: primary ? .white : GoutouTheme.text
        )
        btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeBannerCard(_ text: String, accent: UIColor) -> UIView {
        let card = UIView()
        card.backgroundColor = accent.withAlphaComponent(0.14)
        card.layer.cornerRadius = 9
        card.layer.cornerCurve = .continuous

        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = GoutouTheme.text
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -9),
        ])
        return card
    }

    private func makeReplyCard(badge: String, text: String, replaceDraft: Bool) -> UIView {
        let btn = NineKeyButton(type: .system)
        btn.payload = text
        btn.tag = replaceDraft ? 1 : 0
        btn.applyStyle(background: GoutouTheme.card, cornerRadius: 10)
        btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)

        let badgeLabel = UILabel()
        badgeLabel.text = badge
        badgeLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        badgeLabel.textColor = GoutouTheme.brand
        badgeLabel.isUserInteractionEnabled = false
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        let bodyLabel = UILabel()
        bodyLabel.text = text
        bodyLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        bodyLabel.textColor = GoutouTheme.text
        bodyLabel.numberOfLines = 3
        bodyLabel.isUserInteractionEnabled = false
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(badgeLabel)
        btn.addSubview(bodyLabel)

        NSLayoutConstraint.activate([
            badgeLabel.topAnchor.constraint(equalTo: btn.topAnchor, constant: 7),
            badgeLabel.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 10),
            badgeLabel.trailingAnchor.constraint(lessThanOrEqualTo: btn.trailingAnchor, constant: -10),

            bodyLabel.topAnchor.constraint(equalTo: badgeLabel.bottomAnchor, constant: 3),
            bodyLabel.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 10),
            bodyLabel.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -10),
            bodyLabel.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -8),
        ])
        return btn
    }

    // MARK: - Actions

    @objc private func didTapTab(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        if let tab = Tab(rawValue: sender.tag) {
            selectTab(tab)
        }
    }

    @objc private func didTapClose() {
        GoutouHaptics.light()
        onAction?(.close)
    }

    @objc private func didTapScanOrAnalyze() {
        GoutouHaptics.medium()
        onAction?(.triggerScanOrAnalyze)
    }

    @objc private func didTapOfflineFallback() {
        GoutouHaptics.light()
        onAction?(.triggerOfflineFallback)
    }

    @objc private func didTapClassicMentor() {
        GoutouHaptics.medium()
        onAction?(.openClassicMentor)
    }

    @objc private func didTapReplyCard(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let text = sender.payload else { return }
        onAction?(.insertText(text, replaceDraft: sender.tag == 1))
    }

    @objc private func didTapRewriteTone(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let tone = sender.payload else { return }
        onAction?(.rewriteWithTone(tone))
    }

    @objc private func didTapDeck(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        selectedDeckIndex = sender.tag
        if let snap = latestSnapshot {
            rebuildBody(snap)
        }
    }

    @objc private func didTapSaveMemory() {
        GoutouHaptics.medium()
        onAction?(.saveClipboardToMemory)
    }

    @objc private func didTapSetDefaultTone(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let tone = sender.payload else { return }
        onAction?(.setDefaultTone(tone))
    }

    @objc private func didTapProfile(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let raw = sender.payload, let id = UUID(uuidString: raw) else { return }
        onAction?(.selectProfile(id))
    }
}
