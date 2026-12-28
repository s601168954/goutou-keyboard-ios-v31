import SwiftUI
import UIKit

/// 键盘工作台只展示当前任务，分析和设置按需展开。
struct GoutouDeluxeSnapshot {
    var personName: String
    var profiles: [GoutouPersonProfile]
    var activeProfileID: UUID
    var defaultTone: String
    var activeMicroPersona: String
    var activeTargetMBTI: String
    var multiBubbleEnabled: Bool
    var toneDNAMaturity: String
    var toneDNAEnabled: Bool
    var timingAdvice: String
    var analysisHeadline: String
    var subtext: String
    var matchedGuides: [String]
    var replies: [String]
    var followUps: [String]
    var rewriteDraft: String
    var preSendReport: GoutouPreSendReport?
    var xrayReport: GoutouXRayReport?
    var investmentBadge: String?
    var activeIntentTitle: String?
    var enabledCustomSkills: [GoutouCustomSkill]
    var lovePlaybook: GoutouLovePlaybook?
    var rewriteReplies: [String]
    var reminders: [GoutouMemoryReminder]
    var personalizedTopics: [String]
    var isLoading: Bool
    var statusBanner: String?
    var shortcutScanEnabled: Bool
    var shortcutScanName: String = "狗头识屏"
}

enum GoutouDeluxeAction {
    case close
    case triggerScanOrAnalyze
    case triggerPlaybookAI
    case triggerIntent(title: String, instruction: String)
    case triggerOfflineFallback
    case openClassicMentor
    case insertText(String, replaceDraft: Bool)
    case insertSmartReply(String)
    case rewriteWithPersona(String)
    case shortcutTapped
    case toggleMultiBubble
    case toggleToneDNA
    case selectProfile(UUID)
    case saveClipboardToMemory
    case setDefaultTone(String)
    case setTargetMBTI(String)
}

final class GoutouDeluxeHubView: UIView {

    enum Tab: Int, CaseIterable {
        case strategy, rewrite, playbook, tactics, profile

        var title: String {
            switch self {
            case .strategy: return "回复"
            case .rewrite: return "润色"
            case .playbook: return "关系"
            case .tactics: return "话题"
            case .profile: return "档案"
            }
        }
    }

    private enum Section: Int {
        case moreReplies, analysis, settings, relationship, questions, review, incoming, decks, commands, personality
    }

    private var expandedSection: Section?
    private weak var disclosureRow: UIStackView?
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

    private let styleBadges = ["稳健接住", "轻松幽默", "温柔共情", "自然推进", "反客为主", "清晰边界"]

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func selectTab(_ tab: Tab) {
        activeTab = tab
        collapseSections()
        updateTabButtons()
        if let snap = latestSnapshot {
            rebuildBody(snap)
        }
    }

    private func collapseSections() {
        expandedSection = nil
        scrollView.setContentOffset(.zero, animated: false)
    }

    func render(_ snapshot: GoutouDeluxeSnapshot) {
        if let old = latestSnapshot,
           old.activeProfileID != snapshot.activeProfileID || old.personName != snapshot.personName ||
           (activeTab == .strategy && old.replies != snapshot.replies) ||
           (activeTab == .rewrite && old.rewriteReplies != snapshot.rewriteReplies) ||
           (activeTab == .playbook && old.lovePlaybook?.stopLoss != snapshot.lovePlaybook?.stopLoss) {
            collapseSections()
        }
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
        tabStack.spacing = 3
        tabStack.distribution = .fillEqually
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        for tab in Tab.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tab.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.78
            btn.titleLabel?.lineBreakMode = .byClipping
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            btn.tag = tab.rawValue
            btn.addTarget(self, action: #selector(didTapTab(_:)), for: .touchUpInside)
            tabButtons.append(btn)
            tabStack.addArrangedSubview(btn)
        }

        closeButton.accessibilityLabel = "返回键盘"
        closeButton.setTitle("✕", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        closeButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 11)
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        headerBar.addSubview(tabStack)
        headerBar.addSubview(closeButton)

        scrollView.showsVerticalScrollIndicator = true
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
            btn.accessibilityTraits = selected ? [.button, .selected] : .button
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
        case .playbook:
            buildPlaybookTab(snap)
        case .strategy:
            buildStrategyTab(snap)
        case .rewrite:
            buildRewriteGuardTab(snap)
        case .tactics:
            buildTacticsTab(snap)
        case .profile:
            buildProfileTab(snap)
        }
    }

    // 同一页一次只展开一项。展开后把入口留在视野里，避免内容藏在键盘下方。
    private func addSections(_ items: [(Section, String)]) {
        guard !items.isEmpty else { return }
        let row = UIStackView()
        row.spacing = 6
        row.distribution = .fillEqually
        for (section, title) in items {
            let open = expandedSection == section
            let button = makeActionChip(title: title, primary: false, action: #selector(didTapSection(_:)))
            button.setImage(UIImage(systemName: open ? "chevron.up" : "chevron.down",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)), for: .normal)
            button.semanticContentAttribute = .forceRightToLeft
            button.tintColor = GoutouTheme.secondary
            button.imageEdgeInsets = UIEdgeInsets(top: 0, left: 5, bottom: 0, right: -5)
            button.tag = section.rawValue
            button.accessibilityLabel = title
            button.accessibilityValue = open ? "已展开" : "已收起"
            if open {
                button.applyStyle(background: GoutouTheme.candidatePrimary, foreground: GoutouTheme.candidatePrimaryText)
            }
            row.addArrangedSubview(button)
        }
        contentStack.addArrangedSubview(row)
        disclosureRow = row
    }

    @objc private func didTapSection(_ sender: NineKeyButton) {
        guard let section = Section(rawValue: sender.tag), let snap = latestSnapshot else { return }
        GoutouHaptics.light()
        expandedSection = expandedSection == section ? nil : section
        rebuildBody(snap)
        layoutIfNeeded()
        let limit = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let target = expandedSection == nil ? 0 : min(disclosureRow?.frame.minY ?? 0, limit)
        scrollView.setContentOffset(CGPoint(x: 0, y: target), animated: false)
    }

    private func addNote(_ text: String, color: UIColor = GoutouTheme.secondary) {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13)
        label.textColor = color
        label.numberOfLines = 0
        label.text = text
        contentStack.addArrangedSubview(label)
    }

    private func addActions(_ buttons: [UIView]) {
        let row = UIStackView(arrangedSubviews: buttons)
        row.spacing = 6
        row.distribution = .fillEqually
        contentStack.addArrangedSubview(row)
    }

    // MARK: - 回复

    private func scanButton(_ snap: GoutouDeluxeSnapshot) -> UIView? {
        guard snap.shortcutScanEnabled,
              let url = KeyboardSwiftUILinkHost.shortcutURL(named: snap.shortcutScanName) else { return nil }
        let link = KeyboardSwiftUILinkHost()
        link.heightAnchor.constraint(equalToConstant: 34).isActive = true
        link.isUserInteractionEnabled = !snap.isLoading
        link.alpha = snap.isLoading ? 0.5 : 1
        let color = Color(GoutouTheme.brand)
        link.configure(url: url, signature: "hub_scan_\(GoutouTheme.activeSkin.rawValue)", onTap: { [weak self] in
            self?.onAction?(.shortcutTapped)
        }) {
            Text("识屏回复")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        return link
    }

    private func buildStrategyTab(_ snap: GoutouDeluxeSnapshot) {
        let scan = scanButton(snap)
        let generate = makeActionChip(
            title: snap.replies.isEmpty ? (scan == nil ? "生成回复" : "用已有内容回复") : "换一批",
            primary: scan == nil, action: #selector(didTapScanOrAnalyze)
        )
        generate.isEnabled = !snap.isLoading
        addActions([scan, generate].compactMap { $0 })

        if snap.replies.isEmpty && !snap.isLoading && snap.statusBanner == nil {
            addNote(scan == nil ? "先复制对方的消息，再点「生成回复」。" : "点「识屏回复」读取当前聊天，或用已有聊天内容生成回复。")
        }
        if !snap.replies.isEmpty {
            let score = snap.lovePlaybook?.intimacyScore ?? 0
            addNote("\(snap.personName) · 亲密度 \(score)°    点选填入输入框")
        }
        for (index, reply) in snap.replies.prefix(2).enumerated() {
            addReply(reply, index: index, snapshot: snap)
        }
        var sections: [(Section, String)] = []
        if snap.replies.count > 2 { sections.append((.moreReplies, "更多回复")) }
        if !snap.analysisHeadline.isEmpty || !snap.subtext.isEmpty || !snap.matchedGuides.isEmpty ||
            !snap.timingAdvice.isEmpty || !snap.reminders.isEmpty || !snap.followUps.isEmpty {
            sections.append((.analysis, "聊天分析"))
        }
        sections.append((.settings, "回复设置"))
        addSections(sections)
        switch expandedSection {
        case .moreReplies:
            for (index, reply) in snap.replies.enumerated().dropFirst(2) {
                addReply(reply, index: index, snapshot: snap)
            }
        case .analysis:
            if !snap.analysisHeadline.isEmpty { addNote(snap.analysisHeadline, color: GoutouTheme.text) }
            if !snap.subtext.isEmpty { addNote("对方可能在想｜\(snap.subtext)") }
            if !snap.timingAdvice.isEmpty { addNote(snap.timingAdvice) }
            for line in snap.followUps { addNote("· \(line)") }
            if !snap.matchedGuides.isEmpty { addNote("参考｜\(snap.matchedGuides.joined(separator: " · "))") }
            if let reminder = snap.reminders.first {
                contentStack.addArrangedSubview(makeReplyCard(badge: reminder.title, text: reminder.suggestedOpener, replaceDraft: false, isSmartBurst: false))
            }
        case .settings:
            buildReplySettings(snap)
        default:
            break
        }
    }

    private func addReply(_ text: String, index: Int, snapshot: GoutouDeluxeSnapshot) {
        let bubbles = GoutouToneDNA.splitIntoBubbles(text, enabled: snapshot.multiBubbleEnabled)
        let style = index < styleBadges.count ? styleBadges[index] : "推荐"
        let badge = bubbles.count > 1 ? "\(style) · 分 \(bubbles.count) 条" : style
        contentStack.addArrangedSubview(makeReplyCard(
            badge: badge, text: bubbles.joined(separator: "  /  "), rawPayload: text,
            replaceDraft: false, isSmartBurst: true
        ))
    }

    private func buildReplySettings(_ snap: GoutouDeluxeSnapshot) {
        let burst = makeActionChip(title: snap.multiBubbleEnabled ? "短句连发 · 开" : "短句连发 · 关",
                                   primary: false, action: #selector(didTapToggleMultiBubble))
        let tone = makeActionChip(title: snap.toneDNAEnabled ? "我的语气 · 开" : "我的语气 · 关",
                                  primary: false, action: #selector(didTapToggleToneDNA))
        addActions([burst, tone])
        addNote("选择目的，重新生成回复")
        let intentScroll = UIScrollView()
        intentScroll.showsHorizontalScrollIndicator = false
        intentScroll.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let intentStack = UIStackView()
        intentStack.axis = .horizontal
        intentStack.spacing = 6
        intentStack.translatesAutoresizingMaskIntoConstraints = false
        intentScroll.addSubview(intentStack)
        for item in GoutouSubtextXRay.quickIntents {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(item.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
            btn.isEnabled = !snap.isLoading
            btn.payload = "\(item.title)|||\(item.instruction)"
            let selected = (snap.activeIntentTitle == item.title)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 11,
                foreground: selected ? .white : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapQuickIntent(_:)), for: .touchUpInside)
            intentStack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            intentStack.leadingAnchor.constraint(equalTo: intentScroll.contentLayoutGuide.leadingAnchor),
            intentStack.trailingAnchor.constraint(equalTo: intentScroll.contentLayoutGuide.trailingAnchor),
            intentStack.topAnchor.constraint(equalTo: intentScroll.contentLayoutGuide.topAnchor),
            intentStack.bottomAnchor.constraint(equalTo: intentScroll.contentLayoutGuide.bottomAnchor),
            intentStack.heightAnchor.constraint(equalTo: intentScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(intentScroll)
        let offline = makeActionChip(title: "使用离线回复", primary: false, action: #selector(didTapOfflineFallback))
        offline.isEnabled = !snap.isLoading
        contentStack.addArrangedSubview(offline)
    }

    // MARK: - 关系

    private func buildPlaybookTab(_ snap: GoutouDeluxeSnapshot) {
        let plan = snap.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
            personName: snap.personName, memories: [], warmthScore: 0
        )
        let source = plan.isFromLLM ? "AI 估算" : (plan.intimacyScore == 0 ? "待分析" : "上次估算")
        addNote("\(snap.personName) · \(plan.stage.shortName) · 亲密度 \(plan.intimacyScore)°（\(source)）", color: GoutouTheme.text)

        let risk = plan.stopLoss
        if risk.level > 0 {
            let advice = risk.action.isEmpty ? risk.reason : risk.action
            contentStack.addArrangedSubview(makeBannerCard("\(risk.badge)\n\(advice)", accent: risk.level >= 3 ? .systemRed : .systemOrange))
            if !risk.gracefulExitLine.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(badge: "可以这样收尾", text: risk.gracefulExitLine, replaceDraft: false, isSmartBurst: false))
            }
        } else if !plan.isFromLLM && plan.intimacyScore == 0 {
            addNote("识屏或提供对方的消息后，AI 会根据聊天内容估算亲密度。")
        } else {
            let step = plan.mustDo.first ?? plan.stageGoal
            contentStack.addArrangedSubview(makeBannerCard("下一步 · \(step)", accent: GoutouTheme.brand))
        }

        let refresh = makeActionChip(title: "重新分析关系", primary: false, action: #selector(didTapPlaybookAI))
        refresh.isEnabled = !snap.isLoading
        addActions([scanButton(snap), refresh].compactMap { $0 })

        var sections: [(Section, String)] = [(.relationship, "关系详情")]
        if !plan.missingIntel.isEmpty { sections.append((.questions, "可以聊什么")) }
        addSections(sections)
        if expandedSection == .relationship {
            if risk.level > 0 {
                if !risk.reason.isEmpty && !risk.action.isEmpty { addNote(risk.reason) }
                if !risk.evidence.isEmpty { addNote(risk.evidence) }
            }
            if let badge = snap.investmentBadge, !badge.isEmpty, badge != "待采集数据" { addNote(badge) }
            addNote(GoutouLoveStage.allCases.map { $0 == plan.stage ? "【\($0.shortName)】" : $0.shortName }.joined(separator: " · "))
            if plan.isFromLLM { addNote(plan.strategyBrief, color: GoutouTheme.text) }
            addNote("当前目标｜\(plan.stageGoal)")
            addNote("观察信号｜\(plan.nextMilestone)")
            addNote("确认关系｜\(plan.confessionReadiness)")
            for item in plan.mustDo.dropFirst(risk.level > 0 ? 0 : 1) { addNote("建议 · \(item)") }
            for item in plan.mustAvoid { addNote("避免 · \(item)") }
        } else if expandedSection == .questions {
            for gap in plan.missingIntel.prefix(3) {
                contentStack.addArrangedSubview(makeReplyCard(badge: "\(gap.dimension) · \(gap.whyNeeded)",
                                                             text: gap.naturalProbe, replaceDraft: false, isSmartBurst: false))
            }
        }
    }

    // MARK: - 润色

    private func buildRewriteGuardTab(_ snap: GoutouDeluxeSnapshot) {
        if let report = snap.preSendReport, !snap.rewriteDraft.isEmpty {
            let warning = !report.memoryMineHits.isEmpty || report.safetyScore < 65
            let summary = warning ? (report.flags.first?.reason ?? report.headline) : "选择语气润色草稿，点选结果替换原文。"
            contentStack.addArrangedSubview(makeBannerCard(summary, accent: warning ? .systemRed : GoutouTheme.brand))
        } else {
            addNote("先在输入框写一句话，再选语气润色。")
        }

        let pScroll = UIScrollView()
        pScroll.showsHorizontalScrollIndicator = false
        pScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let pStack = UIStackView()
        pStack.axis = .horizontal
        pStack.spacing = 6
        pStack.translatesAutoresizingMaskIntoConstraints = false
        pScroll.addSubview(pStack)

        for persona in GoutouMicroPersonaCatalog.all {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(persona.name, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.payload = persona.name
            btn.isEnabled = !snap.isLoading && !snap.rewriteDraft.isEmpty
            let active = (persona.name == snap.activeMicroPersona)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 12,
                foreground: active ? .white : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapPersonaRewrite(_:)), for: .touchUpInside)
            pStack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            pStack.leadingAnchor.constraint(equalTo: pScroll.contentLayoutGuide.leadingAnchor),
            pStack.trailingAnchor.constraint(equalTo: pScroll.contentLayoutGuide.trailingAnchor),
            pStack.topAnchor.constraint(equalTo: pScroll.contentLayoutGuide.topAnchor),
            pStack.bottomAnchor.constraint(equalTo: pScroll.contentLayoutGuide.bottomAnchor),
            pStack.heightAnchor.constraint(equalTo: pScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(pScroll)

        for (idx, item) in snap.rewriteReplies.enumerated() {
            contentStack.addArrangedSubview(makeReplyCard(badge: "替换草稿 · \(idx + 1)", text: item, replaceDraft: true, isSmartBurst: false))
        }

        var sections: [(Section, String)] = []
        if snap.preSendReport != nil { sections.append((.review, "发送前检查")) }
        if let xr = snap.xrayReport, !xr.originalText.isEmpty { sections.append((.incoming, "对方的消息")) }
        addSections(sections)
        if expandedSection == .review, let report = snap.preSendReport {
            addNote(report.headline, color: GoutouTheme.text)
            addNote("讨好度 \(report.simpingIndex) · 上头度 \(report.aggressionIndex) · 书面感 \(report.aiFlavorIndex)")
            for flag in report.flags.prefix(3) { addNote("· \(flag.reason)") }
            addNote(report.timingAdvice)
        } else if expandedSection == .incoming, let xr = snap.xrayReport {
            addNote(xr.originalText, color: GoutouTheme.text)
            addNote("\(xr.verdictBadge) · \(xr.tacticName)")
            addNote(xr.realSubtext)
            for reply in xr.counterReplies.prefix(3) {
                contentStack.addArrangedSubview(makeReplyCard(badge: "参考回复", text: reply, replaceDraft: false, isSmartBurst: false))
            }
        }
    }

    // MARK: - 话题

    private func buildTacticsTab(_ snap: GoutouDeluxeSnapshot) {
        if snap.personalizedTopics.isEmpty { addNote("选一个场景找话题，或用斜杠短令起草消息。") }
        for topic in snap.personalizedTopics.prefix(2) {
            contentStack.addArrangedSubview(makeReplyCard(badge: "和\(snap.personName)聊聊", text: topic, replaceDraft: false, isSmartBurst: false))
        }
        addSections([(.decks, "场景锦囊"), (.commands, "斜杠短令")])
        if expandedSection == .commands {
            buildCommands(snap)
        } else if expandedSection == .decks {
            buildDeck()
        }
    }

    private func buildCommands(_ snap: GoutouDeluxeSnapshot) {
        addNote("点选短令，补上内容，再点键盘上的 ✨。")
        let slashScroll = UIScrollView()
        slashScroll.showsHorizontalScrollIndicator = false
        slashScroll.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let slashStack = UIStackView()
        slashStack.axis = .horizontal
        slashStack.spacing = 6
        slashStack.translatesAutoresizingMaskIntoConstraints = false
        slashScroll.addSubview(slashStack)

        for spec in GoutouSlashCommands.catalog {
            let btn = NineKeyButton(type: .system)
            btn.setTitle("\(spec.triggers[0]) \(spec.label)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
            btn.payload = "\(spec.triggers[0]) "
            btn.tag = 0
            btn.applyStyle(background: GoutouTheme.candidatePrimary, cornerRadius: 10, foreground: GoutouTheme.candidatePrimaryText)
            btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)
            slashStack.addArrangedSubview(btn)
        }
        // 同时展示用户在「无限技能工坊」启用的自定义斜杠插件！
        for skill in snap.enabledCustomSkills where !skill.slashTrigger.isEmpty {
            let btn = NineKeyButton(type: .system)
            btn.setTitle("\(skill.slashTrigger) \(skill.name)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
            btn.payload = "\(skill.slashTrigger) "
            btn.tag = 0
            btn.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.16), cornerRadius: 10, foreground: GoutouTheme.brand)
            btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)
            slashStack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            slashStack.leadingAnchor.constraint(equalTo: slashScroll.contentLayoutGuide.leadingAnchor),
            slashStack.trailingAnchor.constraint(equalTo: slashScroll.contentLayoutGuide.trailingAnchor),
            slashStack.topAnchor.constraint(equalTo: slashScroll.contentLayoutGuide.topAnchor),
            slashStack.bottomAnchor.constraint(equalTo: slashScroll.contentLayoutGuide.bottomAnchor),
            slashStack.heightAnchor.constraint(equalTo: slashScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(slashScroll)
    }

    private func buildDeck() {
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
        contentStack.addArrangedSubview(makeBannerCard("\(deck.subtitle) · \(deck.principle)", accent: GoutouTheme.brand))

        for line in deck.lines {
            contentStack.addArrangedSubview(makeReplyCard(badge: "参考回复", text: line, replaceDraft: false, isSmartBurst: false))
        }
    }

    // MARK: - 档案

    private func buildProfileTab(_ snap: GoutouDeluxeSnapshot) {
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.spacing = 6
        topRow.distribution = .fillEqually
        topRow.addArrangedSubview(makeActionChip(title: "保存剪贴板到档案", primary: true, action: #selector(didTapSaveMemory)))
        topRow.addArrangedSubview(makeActionChip(title: "管理记忆", primary: false, action: #selector(didTapClassicMentor)))
        contentStack.addArrangedSubview(topRow)

        let personHeader = UILabel()
        personHeader.text = "切换聊天对象（\(snap.profiles.count) 位档案）"
        personHeader.font = .systemFont(ofSize: 11.5, weight: .semibold)
        personHeader.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(personHeader)

        for profile in snap.profiles {
            let btn = NineKeyButton(type: .system)
            let isCurrent = (profile.id == snap.activeProfileID)
            btn.setTitle(isCurrent ? "✓ \(profile.name)（当前）" : "\(profile.name)", for: .normal)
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

        addSections([(.personality, "个性设置")])
        guard expandedSection == .personality else { return }
        addNote("我的语气 · \(snap.toneDNAMaturity)")
        let mbtiHeader = UILabel()
        mbtiHeader.text = "对方的 MBTI · \(snap.activeTargetMBTI)"
        mbtiHeader.font = .systemFont(ofSize: 11.5, weight: .semibold)
        mbtiHeader.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(mbtiHeader)

        let mbtiScroll = UIScrollView()
        mbtiScroll.showsHorizontalScrollIndicator = false
        mbtiScroll.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let mbtiStack = UIStackView()
        mbtiStack.axis = .horizontal
        mbtiStack.spacing = 5
        mbtiStack.translatesAutoresizingMaskIntoConstraints = false
        mbtiScroll.addSubview(mbtiStack)

        for t in GoutouMBTIGuide.allTypes {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(t, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            btn.payload = t
            let active = (t == snap.activeTargetMBTI)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 9,
                foreground: active ? .white : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapMBTI(_:)), for: .touchUpInside)
            mbtiStack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            mbtiStack.leadingAnchor.constraint(equalTo: mbtiScroll.contentLayoutGuide.leadingAnchor),
            mbtiStack.trailingAnchor.constraint(equalTo: mbtiScroll.contentLayoutGuide.trailingAnchor),
            mbtiStack.topAnchor.constraint(equalTo: mbtiScroll.contentLayoutGuide.topAnchor),
            mbtiStack.bottomAnchor.constraint(equalTo: mbtiScroll.contentLayoutGuide.bottomAnchor),
            mbtiStack.heightAnchor.constraint(equalTo: mbtiScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(mbtiScroll)

        let mbtiTip = GoutouMBTIGuide.strategy(for: snap.activeTargetMBTI)
        if !mbtiTip.isEmpty {
            contentStack.addArrangedSubview(makeBannerCard(mbtiTip, accent: GoutouTheme.warning))
        }
    }

    // MARK: - 卡片构造器

    private func makeActionChip(title: String, primary: Bool, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.titleLabel?.minimumScaleFactor = 0.84
        btn.applyStyle(
            background: primary ? GoutouTheme.brand : GoutouTheme.card,
            cornerRadius: 10,
            foreground: primary ? .white : GoutouTheme.text
        )
        btn.heightAnchor.constraint(equalToConstant: 34).isActive = true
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
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = GoutouTheme.text
        label.numberOfLines = 0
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

    private func makeReplyCard(
        badge: String,
        text: String,
        rawPayload: String? = nil,
        replaceDraft: Bool,
        isSmartBurst: Bool
    ) -> UIView {
        let btn = NineKeyButton(type: .system)
        btn.payload = rawPayload ?? text
        btn.tag = isSmartBurst ? 2 : (replaceDraft ? 1 : 0)
        btn.applyStyle(background: GoutouTheme.card, cornerRadius: 10)
        btn.accessibilityLabel = "\(badge)，\(text)"
        btn.accessibilityHint = replaceDraft ? "替换草稿" : "填入输入框"
        btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)

        let badgeLabel = UILabel()
        badgeLabel.numberOfLines = 2
        badgeLabel.text = badge
        badgeLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        badgeLabel.textColor = GoutouTheme.brand
        badgeLabel.isUserInteractionEnabled = false
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        let bodyLabel = UILabel()
        bodyLabel.text = text
        bodyLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        bodyLabel.textColor = GoutouTheme.text
        bodyLabel.numberOfLines = 0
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

    @objc private func didTapPlaybookAI() {
        GoutouHaptics.medium()
        onAction?(.triggerPlaybookAI)
    }

    @objc private func didTapQuickIntent(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let payload = sender.payload else { return }
        let parts = payload.components(separatedBy: "|||")
        guard parts.count == 2 else { return }
        onAction?(.triggerIntent(title: parts[0], instruction: parts[1]))
    }

    @objc private func didTapOfflineFallback() {
        GoutouHaptics.light()
        onAction?(.triggerOfflineFallback)
    }

    @objc private func didTapClassicMentor() {
        GoutouHaptics.medium()
        onAction?(.openClassicMentor)
    }

    @objc private func didTapToggleMultiBubble() {
        GoutouHaptics.light()
        onAction?(.toggleMultiBubble)
    }

    @objc private func didTapToggleToneDNA() {
        GoutouHaptics.light()
        onAction?(.toggleToneDNA)
    }

    @objc private func didTapReplyCard(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let text = sender.payload else { return }
        if sender.tag == 2 {
            onAction?(.insertSmartReply(text))
        } else {
            onAction?(.insertText(text, replaceDraft: sender.tag == 1))
        }
    }

    @objc private func didTapPersonaRewrite(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let persona = sender.payload else { return }
        onAction?(.rewriteWithPersona(persona))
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

    @objc private func didTapMBTI(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let mbti = sender.payload else { return }
        onAction?(.setTargetMBTI(mbti))
    }

    @objc private func didTapProfile(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let raw = sender.payload, let id = UUID(uuidString: raw) else { return }
        onAction?(.selectProfile(id))
    }
}
