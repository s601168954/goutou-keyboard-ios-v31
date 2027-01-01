import SwiftUI
import UIKit

struct GTPendingTastePromotion: Equatable {
    let steerKey: String
    let chipTitle: String
    let ruleText: String
}

/// 键盘军师工作台：Apple / 微信输入法风格紧凑卡片布局，易点易读、信息分层清晰。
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
    var replyOptions: [GoutouAgentReplyOption] = []
    var followUps: [String]
    var rewriteDraft: String
    var preSendReport: GoutouPreSendReport?
    var simulationReport: GoutouAdversarialSimulation? = nil
    var xrayReport: GoutouXRayReport?
    var investmentBadge: String?
    var activeIntentTitle: String?
    var enabledCustomSkills: [GoutouCustomSkill]
    var lovePlaybook: GoutouLovePlaybook?
    var activeMissions: [GoutouAgentMission] = []
    var rewriteReplies: [String]
    var reminders: [GoutouMemoryReminder]
    var personalizedTopics: [String]
    var isLoading: Bool
    var statusBanner: String?
    var shortcutScanEnabled: Bool
    var shortcutScanName: String = "狗头识屏"
    /// v5.0.0：AI Agent 键盘全真感知、目标模式、两步预演、待发胶囊、剧情线、差分战果、品味记忆与键盘内私密对话
    var visualCue: String? = nil
    var pitfallWarning: String? = nil
    var worldContextNote: String? = nil
    var activeGoalMode: GoutouGoalMode = .auto
    var twoStepPreview: GoutouTwoStepPreview? = nil
    var pendingCapsule: GoutouPendingDraftCapsule? = nil
    var storyline: GoutouRollingStoryline? = nil
    var lastTurnDiff: GoutouTurnDiffReport? = nil
    var tasteRules: [String] = []
    var agentChatMessages: [GoutouKeyboardAgentMessage] = []
    /// v5.0.3：键盘内私密跟进目标卡片、未确认身份/变化发现、停联拦截与临时可靠分数
    var goalCard: GTGoalCard? = nil
    var hasUnconfirmedGoalChange: Bool = false
    var pendingGoalIdentityName: String? = nil
    var goalDecisionNote: String? = nil
    var suppressReplies: Bool = false
    var ephemeralSignalScore: Int? = nil
    /// v5.0.4：白名单智囊洞察胶囊（第三条路 + 军师自省 + 潜台词意图 + 结构化硬约束 + 安全共享梗）
    var agentInsight: GTAgentInsightCapsule? = nil
    var reflectionAcknowledged: Bool = false
    /// v5.0.5：3 独立回合调教达标后的可点击长期品味晋升确认卡 + 持久硬约束展示
    var pendingTastePromotion: GTPendingTastePromotion? = nil
    var activePersistentConstraints: [GTPlanConstraintSummary] = []
    /// v5.0.6：Goutou Code 实时工具流轨迹、档案可撤回快照标记、跨天闭环列表与 App Group 直连状态
    var liveHarnessTrace: [GoutouHarnessTraceItem] = []
    var canUndoDossier: Bool = false
    var workspaceOpenLoops: [GoutouOpenLoopItem] = []
    var isAppGroupConnected: Bool = false
    /// v5.0.7：Goutou OS Ultra 并发多专家辩论进度、多阶段目标 DAG、0.12s 预推演命中与私有云大脑连线态
    var liveSpecialistVerdicts: [GoutouSpecialistVerdict] = []
    var activeGoalDAG: GoutouGoalPlaybookDAG? = nil
    var prefetchMatch: GoutouPrefetchMatch? = nil
    var isBrainServerConnected: Bool = false
    /// v5.0.10：PC 微信无感伴侣活跃联系人快切条（仅 ≥2 位活跃联系人时在工作台顶部浮现，0.05s 秒切对象）
    var liveContacts: [GoutouLiveContactSummary] = []
    var liveCompanionDetail: String? = nil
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
    case runAdversarialSimulation
    case shortcutTapped
    case toggleMultiBubble
    case toggleToneDNA
    case selectProfile(UUID)
    case saveClipboardToMemory
    case setDefaultTone(String)
    case setTargetMBTI(String)
    /// v5.0.0 键盘原生超级智能体动作
    case steerVibe(GoutouVibeSteer)
    case selectGoalMode(GoutouGoalMode)
    case previewTwoSteps(candidate: String)
    case pinPendingCapsule(text: String, minutes: Int)
    case clearPendingCapsule
    case ghostContinueDraft
    case transformIntentDraft
    case openPrivateAgentInput
    case askKeyboardAgent(String)
    case clearKeyboardAgentChat
    case removeTasteRule(String)
    /// v5.0.3 键盘私密跟进目标动作（仅作用于本地目标会话，绝不写入宿主或自动发模型）
    case openPrivateGoalInput
    case performGoalAction(GTGoalAction)
    case confirmPendingGoalIdentity
    case dismissPendingGoalIdentity
    /// v5.0.4 自主智能体交互动作（采纳自省纠偏 / 顺嘴接安全共享梗 / ReAct 建议转为需确认的私密目标）
    case acknowledgeSelfReflection
    case useSharedMemoryHook(String)
    case promoteReActGoal(String)
    /// v5.0.5 3 回合调教长期品味显式晋升确认
    case confirmTastePromotion
    case dismissTastePromotion
    /// v5.0.6 Goutou Code 档案一键撤回、跨天闭环操作与草稿数字孪生压测
    case undoLastDossierPatch
    case completeOpenLoop(UUID)
    case useOpenLoopLine(id: UUID, text: String)
    case runTwinStressTestOnDraft
    /// v5.0.7 Goutou OS Ultra 3 专家并发辩论、记忆睡眠压缩与自主锻造技能
    case runParallelExpertDebate
    case compactActiveDossier
    case forgeWinningSkill
    /// v5.0.8：动态 2 轮交叉辩论蜂群 / 深度做梦盲区与微指纹 / 口语嘴替直出
    case runDynamicSwarm
    case runDeepDream
    case runSpokenIntentTransform
    /// v5.0.10：PC 微信无感实时收件箱一键切换活跃联系人 / v5.0.14 手动刷新实聊列表
    case switchLiveContact(String)
    case refreshLiveInbox
}

final class GoutouDeluxeHubView: UIView {

    enum Tab: Int, CaseIterable {
        case strategy, askAgent, rewrite, playbook

        var title: String {
            switch self {
            case .strategy: return "⚡出句"
            case .askAgent: return "🧠问军师"
            case .rewrite: return "✍️润色"
            case .playbook: return "🎯局势"
            }
        }
    }

    private enum Section: Int {
        case moreReplies, analysis, settings, relationship, questions, review, incoming, decks, commands, personality, momentsBait, datePlan, selfLearn, profiles
    }

    private var expandedSection: Section?
    private weak var disclosureRow: UIStackView?
    /// v5.0.9：出句页活体雷达默认单行摘要（首屏零滚动直出回复卡，点一下原地展开全部诊断）；问军师默认显示 5 个核心场景 + 展开更多。
    private var radarExpanded = false
    private var showAllQuickAsks = false
    var onAction: ((GoutouDeluxeAction) -> Void)?

    private var activeTab: Tab = .strategy
    private var selectedDeckIndex = 0
    private var latestSnapshot: GoutouDeluxeSnapshot?

    private let headerBar = UIView()
    private let segmentedTrack = UIView()
    private let tabStack = UIStackView()
    private var tabButtons: [NineKeyButton] = []
    private let closeButton = NineKeyButton(type: .system)
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let styleBadges = ["方案 1", "方案 2", "方案 3", "方案 4", "方案 5", "方案 6"]
    private let styleAccents: [UIColor] = [
        UIColor(goutouHex: 0x07C160),
        UIColor(goutouHex: 0x0EA5E9),
        UIColor(goutouHex: 0xF59E0B),
        UIColor(goutouHex: 0xEC4899),
        UIColor(goutouHex: 0x8B5CF6),
        UIColor(goutouHex: 0x64748B),
    ]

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
        radarExpanded = false
        showAllQuickAsks = false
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
        segmentedTrack.backgroundColor = GoutouTheme.panelControl.withAlphaComponent(0.75)
        closeButton.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 15, foreground: GoutouTheme.secondary)
        updateTabButtons()
        rebuildBody(snapshot)
    }

    private func setup() {
        backgroundColor = GoutouTheme.panelBackground
        clipsToBounds = true

        headerBar.translatesAutoresizingMaskIntoConstraints = false

        // 顶部原生胶囊分段栏：5 个标签等宽舒展，右侧固定 30×30 圆形关闭键，绝不再变形拉伸
        segmentedTrack.backgroundColor = GoutouTheme.panelControl.withAlphaComponent(0.75)
        segmentedTrack.layer.cornerRadius = 12
        segmentedTrack.layer.cornerCurve = .continuous
        segmentedTrack.translatesAutoresizingMaskIntoConstraints = false

        tabStack.axis = .horizontal
        tabStack.spacing = 2
        tabStack.distribution = .fillEqually
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        for tab in Tab.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tab.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.8
            btn.titleLabel?.lineBreakMode = .byClipping
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            btn.tag = tab.rawValue
            btn.addTarget(self, action: #selector(didTapTab(_:)), for: .touchUpInside)
            tabButtons.append(btn)
            tabStack.addArrangedSubview(btn)
        }
        segmentedTrack.addSubview(tabStack)

        closeButton.accessibilityLabel = "返回键盘"
        closeButton.setImage(
            UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)),
            for: .normal
        )
        closeButton.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.85), cornerRadius: 15, foreground: GoutouTheme.secondary)
        closeButton.addTarget(self, action: #selector(didTapClose), for: .touchUpInside)
        closeButton.setContentHuggingPriority(.required, for: .horizontal)
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        headerBar.addSubview(segmentedTrack)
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
            headerBar.heightAnchor.constraint(equalToConstant: 32),

            closeButton.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor),
            closeButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30),

            segmentedTrack.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor),
            segmentedTrack.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -8),
            segmentedTrack.topAnchor.constraint(equalTo: headerBar.topAnchor),
            segmentedTrack.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor),

            tabStack.leadingAnchor.constraint(equalTo: segmentedTrack.leadingAnchor, constant: 3),
            tabStack.trailingAnchor.constraint(equalTo: segmentedTrack.trailingAnchor, constant: -3),
            tabStack.topAnchor.constraint(equalTo: segmentedTrack.topAnchor, constant: 3),
            tabStack.bottomAnchor.constraint(equalTo: segmentedTrack.bottomAnchor, constant: -3),

            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 7),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),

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
            btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: selected ? .bold : .medium)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : .clear,
                cornerRadius: 9.5,
                foreground: selected ? .white : GoutouTheme.text
            )
            btn.layer.shadowColor = UIColor.black.cgColor
            btn.layer.shadowOpacity = selected ? 0.12 : 0
            btn.layer.shadowRadius = selected ? 3 : 0
            btn.layer.shadowOffset = CGSize(width: 0, height: 1)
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
            if !snap.isLoading && banner.contains("没生成出来") {
                let card = makeTappableCalloutCard(
                    symbol: "arrow.clockwise.circle.fill",
                    text: banner,
                    accent: GoutouTheme.warning,
                    action: #selector(didTapScanOrAnalyze)
                )
                card.accessibilityLabel = "点重试"
                contentStack.addArrangedSubview(card)
            } else {
                let card = makeCalloutCard(
                    symbol: snap.isLoading ? "sparkles" : "info.circle.fill",
                    text: banner,
                    accent: snap.isLoading ? GoutouTheme.brand : GoutouTheme.warning
                )
                contentStack.addArrangedSubview(card)
            }
        }

        switch activeTab {
        case .playbook:
            buildPlaybookTab(snap)
        case .strategy:
            buildStrategyTab(snap)
        case .askAgent:
            buildAskAgentTab(snap)
        case .rewrite:
            buildRewriteGuardTab(snap)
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
            let button = makeActionChip(title: title, primary: false, symbol: nil, height: 32, action: #selector(didTapSection(_:)))
            button.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .semibold)
            button.setImage(
                UIImage(
                    systemName: open ? "chevron.up" : "chevron.down",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                ),
                for: .normal
            )
            button.semanticContentAttribute = .forceRightToLeft
            button.tintColor = open ? GoutouTheme.brand : GoutouTheme.secondary
            button.imageEdgeInsets = UIEdgeInsets(top: 0, left: 5, bottom: 0, right: -5)
            button.tag = section.rawValue
            button.accessibilityLabel = title
            button.accessibilityValue = open ? "已展开" : "已收起"
            if open {
                button.applyStyle(
                    background: GoutouTheme.brand.withAlphaComponent(0.14),
                    cornerRadius: 10,
                    foreground: GoutouTheme.brand
                )
                button.layer.borderWidth = 1
                button.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.35).cgColor
            } else {
                button.layer.borderWidth = 0.5
                button.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.25).cgColor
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
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = color
        label.numberOfLines = 0
        label.text = text
        contentStack.addArrangedSubview(label)
    }

    private func addActions(_ buttons: [UIView]) {
        let row = UIStackView(arrangedSubviews: buttons)
        row.spacing = 8
        row.distribution = .fillEqually
        contentStack.addArrangedSubview(row)
    }

    // MARK: - 回复

    private func scanButton(_ snap: GoutouDeluxeSnapshot) -> UIView? {
        guard snap.shortcutScanEnabled,
              let url = KeyboardSwiftUILinkHost.shortcutURL(named: snap.shortcutScanName) else { return nil }
        let link = KeyboardSwiftUILinkHost()
        link.heightAnchor.constraint(equalToConstant: 36).isActive = true
        link.isUserInteractionEnabled = !snap.isLoading
        link.alpha = snap.isLoading ? 0.5 : 1
        let color = Color(GoutouTheme.brand)
        link.configure(url: url, signature: "hub_scan_v2_\(GoutouTheme.activeSkin.rawValue)", onTap: { [weak self] in
            self?.onAction?(.shortcutTapped)
        }) {
            HStack(spacing: 5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .bold))
                Text("识屏回复")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        return link
    }

    private func buildStrategyTab(_ snap: GoutouDeluxeSnapshot) {
        if snap.suppressReplies {
            contentStack.addArrangedSubview(makeCalloutCard(
                symbol: "hand.raised.fill",
                text: "已暂停对外出句：对方已明确表达不想再联系（或你已停止跟进），未发段、预演和候选都已清空。你仍可以正常手动打字。",
                accent: .systemRed
            ))
            if snap.goalCard != nil {
                contentStack.addArrangedSubview(makeTappableCalloutCard(
                    symbol: "pin.circle.fill",
                    text: "去「问军师」查看或调整当前跟进状态",
                    accent: GoutouTheme.secondary,
                    action: #selector(didTapJumpToAskAgent)
                ))
            }
            return
        }

        if snap.isBrainServerConnected || !snap.liveContacts.isEmpty {
            contentStack.addArrangedSubview(makeLiveContactSwitcherBar(snap))
        }

        if let pendingName = snap.pendingGoalIdentityName, !pendingName.isEmpty {
            contentStack.addArrangedSubview(makeTappableCalloutCard(
                symbol: "lock.shield.fill",
                text: "收到来自剪贴板的识屏信号（\(pendingName)），去「问军师」确认是 TA 后再关联私密跟进",
                accent: UIColor(goutouHex: 0x6366F1),
                action: #selector(didTapJumpToAskAgent)
            ))
        } else if snap.hasUnconfirmedGoalChange {
            // 仅作中立可发现提示，绝不在出句页自动曝光私密目标正文或原因
            contentStack.addArrangedSubview(makeTappableCalloutCard(
                symbol: "pin.circle.fill",
                text: "你跟进的事有新变化，等你确认 · 点这里去「问军师」看",
                accent: GoutouTheme.warning,
                action: #selector(didTapJumpToAskAgent)
            ))
        }

        let scan = scanButton(snap)
        let generateTitle = snap.replies.isEmpty ? (scan == nil ? "生成回复" : "用已有内容回复") : "换一批"
        let generate = makeActionChip(
            title: generateTitle,
            primary: scan == nil,
            symbol: snap.replies.isEmpty ? "sparkles" : "arrow.clockwise",
            action: #selector(didTapScanOrAnalyze)
        )
        generate.isEnabled = !snap.isLoading
        addActions([scan, generate].compactMap { $0 })

        if let decisionNote = snap.goalDecisionNote, !decisionNote.isEmpty {
            contentStack.addArrangedSubview(makeCalloutCard(
                symbol: "scope",
                text: "本轮节奏 · \(decisionNote)",
                accent: GoutouTheme.brand
            ))
        }

        // v5.0.5：3 独立回合重复微调达标 → 显式可点击晋升为长期品味铁律
        if let promo = snap.pendingTastePromotion {
            contentStack.addArrangedSubview(makeTastePromotionCard(promo))
        }

        // v5.0.4：军师自省纠偏卡 + 第三条路冲突破局卡 + 安全共享梗快捷接入
        if let insight = snap.agentInsight {
            if let reflection = insight.selfReflection, !snap.reflectionAcknowledged {
                contentStack.addArrangedSubview(makeSelfReflectionCard(reflection))
            }
            if let thirdWay = insight.thirdWay {
                addThirdWayCards(thirdWay)
            }
            if let hook = insight.sharedMemoryHook, !hook.isEmpty {
                let hookBtn = makeActionChip(
                    title: "✨ 顺嘴接共享梗：\(String(hook.prefix(18)))",
                    primary: false,
                    symbol: "sparkles",
                    height: 30,
                    action: #selector(didTapSharedMemoryHook(_:))
                )
                hookBtn.payload = hook
                hookBtn.isEnabled = !snap.isLoading
                contentStack.addArrangedSubview(hookBtn)
            }
        }

        if snap.replies.isEmpty && !snap.isLoading && snap.statusBanner == nil {
            contentStack.addArrangedSubview(makeEmptyCard(
                symbol: "bubble.left.and.sparkles",
                title: scan == nil ? "复制对方消息后即可出句" : "狗头军师智能体 · 一键识屏多行选句",
                subtitle: scan == nil
                    ? "复制对方刚发的微信，再点上方「生成回复」。"
                    : "点「识屏回复」自动锚定对方最新消息，弹出 6 行零 AI 味原声回复与操盘节奏建议。"
            ))
        }

        // v5.0.9：出句页首屏 0 滚动直出回复卡！把多行雷达压为单行可展开摘要胶囊（保留全部洞察原文，点一下原地展开完整细节）
        if !snap.replies.isEmpty {
            let plan = snap.lovePlaybook
            let score = plan?.intimacyScore ?? 0
            let stageName = plan?.stage.shortName ?? "破冰"
            let frameText = plan?.agentPlan?.selfLearning.frameStatus ?? ""
            let metaLeft = frameText.isEmpty
                ? "\(snap.personName) · \(stageName) \(score)°"
                : "\(snap.personName) · \(stageName) \(score)° · \(frameText)"
            contentStack.addArrangedSubview(makeCompactMetaStrip(
                left: metaLeft,
                right: "\(snap.replies.count) 条精句 · 点选填入"
            ))

            var radarLines: [String] = []
            var radarAccent: UIColor = GoutouTheme.brand
            if let pitfall = snap.pitfallWarning, !pitfall.isEmpty {
                radarAccent = .systemOrange
                radarLines.append("💣 避坑：\(pitfall)")
            }
            if let vc = snap.visualCue, !vc.isEmpty {
                radarLines.append("👁️ 视觉/时差：\(vc)")
            }
            if let timing = plan?.agentPlan?.timing, !timing.waitWindow.isEmpty {
                if !timing.shouldReplyNow || timing.action.contains("不回") {
                    radarAccent = .systemRed
                } else if timing.action.contains("延迟") || timing.action.contains("晾") {
                    radarAccent = .systemOrange
                }
                radarLines.append("⏱️ \(timing.action)（\(timing.waitWindow)）\(timing.reason.isEmpty ? "" : "· \(timing.reason)")")
            }
            if !snap.analysisHeadline.isEmpty {
                radarLines.append("🎯 诊断：\(snap.analysisHeadline)")
            }
            if let world = snap.worldContextNote, !world.isEmpty {
                radarLines.append("🌐 实景情报：\(String(world.prefix(70)))")
            }
            if !radarLines.isEmpty {
                contentStack.addArrangedSubview(makeExpandableRadarCard(
                    lines: radarLines,
                    accent: radarAccent,
                    expanded: radarExpanded
                ))
            }

            // 劝退/晾一会时提供一键「📌 存待发胶囊」挂在顶栏，到点一键发出！
            if let timing = plan?.agentPlan?.timing,
               (!timing.shouldReplyNow || timing.action.contains("晾") || timing.action.contains("缓")),
               let topReply = snap.replies.first {
                let pinBtn = makeActionChip(
                    title: "📌 忍住先不发 · 存首选句为待发胶囊",
                    primary: false,
                    symbol: "pin.fill",
                    height: 30,
                    action: #selector(didTapPinFirstReply)
                )
                pinBtn.payload = "pin::" + topReply
                contentStack.addArrangedSubview(pinBtn)
            }
        }

        // 若正在展示某条候选的「⚔️ 两步自博弈预演」，优先浮现在回复卡片上方，看清两步棋再发！
        if let preview = snap.twoStepPreview {
            buildTwoStepPreviewCard(preview)
        }

        // 宁缺毋滥：直接展示全部高杀伤原声回复卡片（首屏无需滚动直达前 2 条！每张卡自带「⚔️ 预演」按钮）
        let optionsToShow: [GoutouAgentReplyOption]
        if !snap.replyOptions.isEmpty {
            optionsToShow = snap.replyOptions
        } else {
            optionsToShow = snap.replies.enumerated().map { idx, text in
                let tag = idx < styleBadges.count ? styleBadges[idx] : "推荐"
                return GoutouAgentReplyOption(tag: tag, text: text, expectedReaction: "")
            }
        }
        for (index, opt) in optionsToShow.enumerated() {
            addStructuredReply(opt, index: index, snapshot: snap)
        }

        // 1 秒调教方向 + 目标模式轻量胶囊条（全部纯按钮零 UISlider，紧贴回复卡下方随手微调！）
        if !snap.replies.isEmpty {
            buildVibeSteeringWheel(snap)
        }
        buildGoalModeStrip(snap)

        var sections: [(Section, String)] = []
        if !snap.analysisHeadline.isEmpty || !snap.subtext.isEmpty || !snap.matchedGuides.isEmpty ||
            !snap.timingAdvice.isEmpty || !snap.reminders.isEmpty || !snap.followUps.isEmpty {
            sections.append((.analysis, "详细分析与分支"))
        }
        sections.append((.settings, "切目的 / 回复设置"))
        addSections(sections)

        switch expandedSection {
        case .analysis:
            var rows: [(String, String)] = []
            if !snap.analysisHeadline.isEmpty { rows.append(("局势判断", snap.analysisHeadline)) }
            if let hidden = snap.lovePlaybook?.agentPlan?.subtextRead.hiddenThought, !hidden.isEmpty {
                rows.append(("内心潜台词 X 光", hidden))
            } else if !snap.subtext.isEmpty {
                rows.append(("潜台词", snap.subtext))
            }
            if let timing = snap.lovePlaybook?.agentPlan?.timing, !timing.reason.isEmpty {
                rows.append(("节奏控场依据", "\(timing.action) · \(timing.waitWindow)\n\(timing.reason)"))
            } else if !snap.timingAdvice.isEmpty {
                rows.append(("节奏建议", snap.timingAdvice))
            }
            if let fc = snap.lovePlaybook?.agentPlan?.forecast, !fc.ifFollowPlan.isEmpty {
                var fcLines = ["✅ 预期效果：\(fc.ifFollowPlan)"]
                if !fc.likelyReactionA.isEmpty { fcLines.append("• 反应A：\(fc.likelyReactionA)") }
                if !fc.likelyReactionB.isEmpty { fcLines.append("• 反应B：\(fc.likelyReactionB)") }
                if !fc.ifCommonMistake.isEmpty { fcLines.append("⚠️ 误区警示：\(fc.ifCommonMistake)") }
                rows.append(("预期推演沙盘", fcLines.joined(separator: "\n")))
            }
            if !snap.followUps.isEmpty { rows.append(("后续应对", snap.followUps.joined(separator: "\n"))) }
            if !snap.matchedGuides.isEmpty { rows.append(("参考知识", snap.matchedGuides.joined(separator: " · "))) }
            if !rows.isEmpty {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
            }
            if let reminder = snap.reminders.first {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "\(reminder.badge) · \(reminder.title)",
                    text: reminder.suggestedOpener,
                    accent: UIColor(goutouHex: 0x07C160),
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        case .settings:
            buildReplySettings(snap)
        default:
            break
        }
    }

    private func addStructuredReply(_ option: GoutouAgentReplyOption, index: Int, snapshot: GoutouDeluxeSnapshot) {
        let bubbles = GoutouToneDNA.splitIntoBubbles(option.text, enabled: snapshot.multiBubbleEnabled)
        let accent = styleAccents[index % styleAccents.count]
        let badge = bubbles.count > 1 ? "\(option.tag) · 连发 \(bubbles.count) 条" : option.tag
        contentStack.addArrangedSubview(makeReplyCard(
            badge: badge,
            text: bubbles.joined(separator: "  /  "),
            rawPayload: option.text,
            footnote: option.expectedReaction.isEmpty ? nil : "🔮 预期：\(option.expectedReaction)",
            accent: accent,
            replaceDraft: false,
            isSmartBurst: true,
            showPreviewAction: true
        ))
    }

    private func buildGoalModeStrip(_ snap: GoutouDeluxeSnapshot) {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        for mode in GoutouGoalMode.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(mode.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            btn.payload = mode.rawValue
            btn.isEnabled = !snap.isLoading
            let selected = (snap.activeGoalMode == mode)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 11,
                foreground: selected ? .white : GoutouTheme.text
            )
            btn.addTarget(self, action: #selector(didTapGoalMode(_:)), for: .touchUpInside)
            stack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(scroll)
    }

    private func buildVibeSteeringWheel(_ snap: GoutouDeluxeSnapshot) {
        let label = UILabel()
        label.text = "🎛️ 1 秒调教方向（点一下立即重写，并永久记住你的品味）"
        label.font = .systemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(label)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        for steer in GoutouVibeSteer.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(steer.chipTitle, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .bold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.payload = steer.rawValue
            btn.isEnabled = !snap.isLoading
            btn.applyStyle(
                background: GoutouTheme.card,
                cornerRadius: 12,
                foreground: GoutouTheme.text
            )
            btn.layer.borderWidth = 0.6
            btn.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.32).cgColor
            btn.addTarget(self, action: #selector(didTapVibeSteer(_:)), for: .touchUpInside)
            stack.addArrangedSubview(btn)
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(scroll)
    }

    private func buildTwoStepPreviewCard(_ preview: GoutouTwoStepPreview) {
        let deltaStr = preview.attractionDelta >= 0 ? "+\(preview.attractionDelta)" : "\(preview.attractionDelta)"
        var rows: [(String, String)] = [
            ("⚔️ 两步自博弈预演 · \(preview.verdict)（心动 \(deltaStr)）", "测试句：「\(preview.candidateText)」"),
            ("💬 她大概率会回", preview.herPredictedReply),
        ]
        if !preview.herInnerOS.isEmpty {
            rows.append(("🧠 她真实内心 OS", preview.herInnerOS))
        }
        contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
        if !preview.yourNextMove.isEmpty {
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "👉 第二步连招 · 她回完后你这样接（点此填入）",
                text: preview.yourNextMove,
                accent: UIColor(goutouHex: 0x0EA5E9),
                replaceDraft: false,
                isSmartBurst: true
            ))
        }
        if !preview.upgradedCandidate.isEmpty {
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "💎 更狠精修版（点此直接填入）",
                text: preview.upgradedCandidate,
                accent: UIColor(goutouHex: 0x07C160),
                replaceDraft: false,
                isSmartBurst: true
            ))
        }
    }

    // MARK: - 🧠 问军师（v5.0.6 Goutou Code 键盘原生多轮工具终端：全程零切出微信！）

    private func buildAskAgentTab(_ snap: GoutouDeluxeSnapshot) {
        // v5.0.7：Goutou OS Ultra 实时状态条（当前联系人 + 硬约束数量 + 端云/App Group 直连指示）
        let hardCount = snap.activePersistentConstraints.filter(\.isHard).count
        let connBadge: String = {
            if snap.isBrainServerConnected { return "☁️ 私有大脑已联" }
            return snap.isAppGroupConnected ? "⚡App Group 直连" : "🛡️安全胶囊"
        }()
        let leftMeta = "● \(snap.personName) · 🔒\(hardCount)硬约束"
        contentStack.addArrangedSubview(makeCompactMetaStrip(left: leftMeta, right: connBadge))

        // v5.0.7：0.12s 预推演分支零延迟命中卡（不等大模型直接秒发！）
        if !snap.suppressReplies, let match = snap.prefetchMatch {
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "⚡ 预推演秒命中（\(match.latencyMs)ms · \(match.branch.triggerLabel) · \(match.branch.twinVerdict)）",
                text: match.branch.counterReply,
                footnote: "🎯 策略：\(match.branch.strategyNote)",
                accent: UIColor(goutouHex: 0x0EA5E9),
                replaceDraft: false,
                isSmartBurst: true
            ))
        }

        // v5.0.7：3 专家并发辩论实时胶囊条（[✓ 操盘手] [✓ 共鸣师] [✓ 孪生] [✓ 口癖]）
        if !snap.liveSpecialistVerdicts.isEmpty {
            let summaryLines = snap.liveSpecialistVerdicts.map { v in
                let icon = v.finished ? "✓" : "⏳"
                return "\(icon) [\(v.badge)] \(v.thesis)"
            }.joined(separator: "\n")
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("⚔️ 多专家并发对抗（\(snap.liveSpecialistVerdicts.count) 路）", summaryLines)
            ]))
        }

        // v5.0.7：多阶段自主目标路线图 DAG 卡片
        if !snap.suppressReplies, let dag = snap.activeGoalDAG, let active = dag.activeNode {
            let blockSuffix = active.blockedReason.map { "\n⚠️ 阻塞：\($0)" } ?? ""
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("🗺️ 目标路线图 DAG（\(dag.progressPercent)%）· \(dag.missionTitle)",
                 "第 \(active.order) 步（\(active.status.badge)）：\(active.title)\n👉 动作：\(active.suggestedMove)\(blockSuffix)")
            ]))
        }

        let askBtn = makeActionChip(
            title: "⌨️ 私密打字问军师（绝不发给对方）",
            primary: true,
            symbol: "keyboard.badge.ellipsis",
            action: #selector(didTapOpenPrivateAgentInput)
        )
        askBtn.isEnabled = !snap.isLoading
        let clearBtn = makeActionChip(
            title: "清空",
            primary: false,
            symbol: "trash",
            action: #selector(didTapClearAgentChat)
        )
        clearBtn.isEnabled = !snap.isLoading && !snap.agentChatMessages.isEmpty
        let topRow = UIStackView(arrangedSubviews: [askBtn, clearBtn])
        topRow.spacing = 6
        clearBtn.widthAnchor.constraint(equalToConstant: 74).isActive = true
        contentStack.addArrangedSubview(topRow)

        // v5.0.6：实时流式工具执行时间线（类似 Claude Code 终端实时展开每一步 Tool / Subagent）
        if snap.isLoading && !snap.liveHarnessTrace.isEmpty {
            let liveLines = snap.liveHarnessTrace.suffix(6).map(\.compactLine).joined(separator: "\n")
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("⚡ 正在执行自主工具链（\(snap.liveHarnessTrace.count) 步）", liveLines)
            ]))
        }

        // v5.0.6：档案自主更新可撤回提示条（1 键 git-revert 级撤销）
        if snap.canUndoDossier && !snap.suppressReplies {
            let undoBtn = makeActionChip(
                title: "↩️ 撤回最近一次档案改动",
                primary: false,
                symbol: "arrow.uturn.backward.circle.fill",
                height: 30,
                action: #selector(didTapUndoLastDossierPatch)
            )
            undoBtn.accessibilityLabel = "撤回最近一次档案改动"
            contentStack.addArrangedSubview(undoBtn)
        }

        // v5.0.6：跨天未完闭环（Open Loops）到点/待跟进浮窗卡
        if !snap.suppressReplies, let firstLoop = snap.workspaceOpenLoops.first {
            contentStack.addArrangedSubview(makeOpenLoopCard(firstLoop))
        }

        // v5.0.3：私密跟进目标区（离线无模型也可用，仅留本地，绝不写入微信）
        if snap.isBrainServerConnected || !snap.liveContacts.isEmpty {
            contentStack.addArrangedSubview(makeLiveContactSwitcherBar(snap))
        }

        if let pendingName = snap.pendingGoalIdentityName, !pendingName.isEmpty {
            contentStack.addArrangedSubview(makePendingIdentityCard(personName: pendingName))
        } else if let card = snap.goalCard {
            contentStack.addArrangedSubview(makeGoalFollowUpCard(card, suppressed: snap.suppressReplies))
        } else {
            let goalEntry = makeActionChip(
                title: "📌 交代一件要跟到底的事（离线可用 · 仅你可见）",
                primary: false,
                symbol: "pin.circle.fill",
                height: 34,
                action: #selector(didTapOpenPrivateGoalInput)
            )
            goalEntry.accessibilityLabel = "私下交代跟进目标"
            goalEntry.applyStyle(
                background: GoutouTheme.brand.withAlphaComponent(0.10),
                cornerRadius: 11,
                foreground: GoutouTheme.brand
            )
            goalEntry.layer.borderWidth = 0.7
            goalEntry.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.32).cgColor
            contentStack.addArrangedSubview(goalEntry)
        }

        let coreQuickAsks: [(String, String)] = [
            ("🐝 2轮动态蜂群", "__DYNAMIC_SWARM__"),
            ("🎙️ 嘴替转原话", "__SPOKEN_TRANSFORM__"),
            ("🧭 拆下一步", "结合最新局势、时间差、记忆与硬约束，帮我拆解这一轮最稳的下一步该怎么打？"),
            ("🧩 找第三条路", "当前时间/地点/偏好有冲突或撞车，帮我用约束求解找出保住硬条件的第三条路，只给 1 句低压力好问的话。"),
            ("🎭 孪生压测草稿", "__TWIN_STRESS_DRAFT__"),
        ]
        let extraQuickAsks: [(String, String)] = [
            ("⚔️ 3专家并发辩论", "__PARALLEL_DEBATE__"),
            ("🌙 深度做梦盲区", "__DEEP_DREAM__"),
            ("💼 职场汇报", "开启职场向上管理技能：帮我把当前情况整理成结论先行、带两个可执行选项的高情商微信回复。"),
            ("🤝 谈判报价", "开启商务谈判技能：守住底线锚点、用条件换条件，给我 2 句体面坚定的微信原话。"),
            ("🛡️ 高情商拒绝", "开启高情商拒绝技能：不编复杂借口、不留模糊希望，礼貌干净地拒绝当前请求。"),
            ("🌙 压缩去重记忆", "__COMPACT_DOSSIER__"),
            ("🪞 复盘有没有聊偏", "复盘一下最近这几轮我有没有聊偏、太冷淡或用力过猛，如果有请直接纠偏。"),
            ("🌐 搜真实去处", "结合我的城市和她的忌口偏好，帮我搜并推荐 2 个真实适合约她的具体去处，并给 2 句自然邀约原话。"),
        ]
        let visibleQuickAsks = showAllQuickAsks ? (coreQuickAsks + extraQuickAsks) : coreQuickAsks
        let qScroll = UIScrollView()
        qScroll.showsHorizontalScrollIndicator = false
        qScroll.heightAnchor.constraint(equalToConstant: 29).isActive = true
        let qStack = UIStackView()
        qStack.axis = .horizontal
        qStack.spacing = 6
        qStack.translatesAutoresizingMaskIntoConstraints = false
        qScroll.addSubview(qStack)
        for item in visibleQuickAsks {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(item.0, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            btn.payload = item.1
            btn.isEnabled = !snap.isLoading
            btn.applyStyle(background: GoutouTheme.card, cornerRadius: 11, foreground: GoutouTheme.text)
            btn.addTarget(self, action: #selector(didTapQuickAskAgent(_:)), for: .touchUpInside)
            qStack.addArrangedSubview(btn)
        }
        let toggleMoreBtn = NineKeyButton(type: .system)
        toggleMoreBtn.setTitle(showAllQuickAsks ? "收起 ▴" : "更多场景(8) ▾", for: .normal)
        toggleMoreBtn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .bold)
        toggleMoreBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        toggleMoreBtn.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.12), cornerRadius: 11, foreground: GoutouTheme.brand)
        toggleMoreBtn.addTarget(self, action: #selector(didTapToggleMoreQuickAsks), for: .touchUpInside)
        qStack.addArrangedSubview(toggleMoreBtn)
        NSLayoutConstraint.activate([
            qStack.leadingAnchor.constraint(equalTo: qScroll.contentLayoutGuide.leadingAnchor),
            qStack.trailingAnchor.constraint(equalTo: qScroll.contentLayoutGuide.trailingAnchor),
            qStack.topAnchor.constraint(equalTo: qScroll.contentLayoutGuide.topAnchor),
            qStack.bottomAnchor.constraint(equalTo: qScroll.contentLayoutGuide.bottomAnchor),
            qStack.heightAnchor.constraint(equalTo: qScroll.frameLayoutGuide.heightAnchor),
        ])
        contentStack.addArrangedSubview(qScroll)

        if snap.agentChatMessages.isEmpty {
            if snap.goalCard == nil && snap.pendingGoalIdentityName == nil {
                contentStack.addArrangedSubview(makeEmptyCard(
                    symbol: "brain.head.profile",
                    title: "Goutou Code · 多轮工具自主智能体",
                    subtitle: "点上方快捷指令或私密打字提问：大模型将自主调度 10 大工具（读档/改档/查跨周历史/按需加载全场景技能/数字孪生压测/去AI味克隆/排程闭环），全程不进微信。"
                ))
            }
        } else {
            for msg in snap.agentChatMessages.suffix(8).reversed() {
                if msg.isUser {
                    contentStack.addArrangedSubview(makeCalloutCard(
                        symbol: "person.fill",
                        text: "我问：\(msg.text)",
                        accent: UIColor(goutouHex: 0x6366F1)
                    ))
                } else {
                    var rows: [(String, String)] = []
                    if let trace = msg.reasoningTrace, !trace.isEmpty {
                        let traceLines = trace.enumerated().map { "✓ \($0.offset + 1). \($0.element)" }.joined(separator: "\n")
                        rows.append(("🧠 自主工具思考轨迹（\(trace.count) 步）", traceLines))
                    }
                    rows.append(("🐶 军师结论", msg.text))
                    if let twin = msg.twinVerdict, !twin.isEmpty {
                        rows.append(("🎭 1:1 数字孪生压测", twin))
                    }
                    if let loopTitle = msg.scheduledLoopTitle, !loopTitle.isEmpty {
                        rows.append(("⏰ 已排程跨天闭环", loopTitle))
                    }
                    if let world = msg.worldContextNote, !world.isEmpty {
                        rows.append(("🌐 现实联网参考", String(world.prefix(90))))
                    }
                    if let branches = msg.sandboxBranches, !branches.isEmpty {
                        rows.append(("⚔️ 两步沙盘后手", branches.joined(separator: "\n")))
                    }
                    contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
                    if !snap.suppressReplies {
                        for line in msg.suggestedLines.prefix(3) {
                            contentStack.addArrangedSubview(makeReplyCard(
                                badge: "已通过硬约束体检 · 点一下填入微信",
                                text: line,
                                accent: GoutouTheme.brand,
                                replaceDraft: false,
                                isSmartBurst: true
                            ))
                        }
                        if let goal = msg.suggestedGoal, !goal.isEmpty {
                            let goalBtn = makeActionChip(
                                title: "📌 转为跨天跟进目标：\(String(goal.prefix(16)))",
                                primary: false,
                                symbol: "pin.circle.fill",
                                height: 30,
                                action: #selector(didTapPromoteReActGoal(_:))
                            )
                            goalBtn.payload = goal
                            goalBtn.accessibilityLabel = "将此建议转为跨天跟进目标"
                            contentStack.addArrangedSubview(goalBtn)
                        }
                    }
                }
            }
        }
    }

    private func makeOpenLoopCard(_ loop: GoutouOpenLoopItem) -> UIView {
        let isDue = loop.isDue()
        let accent: UIColor = isDue ? GoutouTheme.brand : UIColor(goutouHex: 0x0EA5E9)
        let card = makeElevatedCard(cornerRadius: 13)
        card.layer.borderColor = accent.withAlphaComponent(0.40).cgColor
        card.layer.borderWidth = 0.8

        let header = UILabel()
        header.text = "⏰ 跨天闭环 · \(loop.countdownLabel())"
        header.font = .systemFont(ofSize: 11, weight: .bold)
        header.textColor = accent

        let title = UILabel()
        title.text = loop.title
        title.font = .systemFont(ofSize: 12.5, weight: .semibold)
        title.textColor = GoutouTheme.text
        title.numberOfLines = 0

        let btnRow = UIStackView()
        btnRow.axis = .horizontal
        btnRow.spacing = 6
        btnRow.distribution = .fillEqually

        if !loop.suggestedLine.isEmpty {
            let insertBtn = makeActionChip(
                title: "填入跟进句",
                primary: true,
                symbol: "arrow.up.circle.fill",
                height: 28,
                action: #selector(didTapUseOpenLoopLine(_:))
            )
            insertBtn.payload = "\(loop.id.uuidString)||\(loop.suggestedLine)"
            insertBtn.accessibilityLabel = "填入跨天闭环跟进句"
            btnRow.addArrangedSubview(insertBtn)
        }
        let doneBtn = makeActionChip(
            title: "标为完成",
            primary: false,
            symbol: "checkmark",
            height: 28,
            action: #selector(didTapCompleteOpenLoop(_:))
        )
        doneBtn.payload = loop.id.uuidString
        doneBtn.accessibilityLabel = "完成跨天闭环"
        btnRow.addArrangedSubview(doneBtn)

        let stack = UIStackView(arrangedSubviews: [header, title, btnRow])
        stack.axis = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        return card
    }

    private func makePendingIdentityCard(personName: String) -> UIView {
        let accent = UIColor(goutouHex: 0x6366F1)
        let card = makeElevatedCard(cornerRadius: 13)

        let titleLabel = UILabel()
        titleLabel.text = "🔒 先确认一下，现在聊的是「\(personName)」吗？"
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = GoutouTheme.text
        titleLabel.numberOfLines = 0

        let subLabel = UILabel()
        subLabel.text = "剪贴板回传不会自动暴露任何私密跟进。确认是 TA 后，我再把对应进度拿给你看。"
        subLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subLabel.textColor = GoutouTheme.secondary
        subLabel.numberOfLines = 0

        let confirmBtn = makeActionChip(
            title: "确认是「\(personName)」",
            primary: true,
            symbol: "checkmark.shield.fill",
            height: 32,
            action: #selector(didTapConfirmPendingGoalIdentity)
        )
        confirmBtn.accessibilityLabel = "确认当前联系人身份"

        let dismissBtn = makeActionChip(
            title: "先不用",
            primary: false,
            symbol: nil,
            height: 32,
            action: #selector(didTapDismissPendingGoalIdentity)
        )
        dismissBtn.widthAnchor.constraint(equalToConstant: 74).isActive = true

        let btnRow = UIStackView(arrangedSubviews: [confirmBtn, dismissBtn])
        btnRow.axis = .horizontal
        btnRow.spacing = 6

        let stack = UIStackView(arrangedSubviews: [titleLabel, subLabel, btnRow])
        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        card.layer.borderColor = accent.withAlphaComponent(0.35).cgColor
        card.layer.borderWidth = 0.8

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
        ])
        return card
    }

    private func makeGoalFollowUpCard(_ cardData: GTGoalCard, suppressed: Bool) -> UIView {
        let isPending = cardData.actions.contains(.accept)
        let isPaused = cardData.actions.contains(.resume)
        let accent: UIColor = suppressed
            ? .systemRed
            : (isPending ? GoutouTheme.warning : (isPaused ? GoutouTheme.secondary : GoutouTheme.brand))
        let statusText = suppressed ? "已停联" : (isPending ? "待你确认" : (isPaused ? "已暂停" : "跟进中"))

        let card = makeElevatedCard(cornerRadius: 14)
        card.layer.borderColor = accent.withAlphaComponent(isPending || suppressed ? 0.42 : 0.25).cgColor
        card.layer.borderWidth = (isPending || suppressed) ? 0.9 : 0.5

        let stripe = UIView()
        stripe.backgroundColor = accent
        stripe.layer.cornerRadius = 1.75
        stripe.translatesAutoresizingMaskIntoConstraints = false

        // Header: Status pill + privacy caption + optional replace button
        let statusPill = UILabel()
        statusPill.text = " \(statusText) "
        statusPill.font = .systemFont(ofSize: 10.5, weight: .bold)
        statusPill.textColor = accent
        statusPill.backgroundColor = accent.withAlphaComponent(0.14)
        statusPill.layer.cornerRadius = 6
        statusPill.clipsToBounds = true
        statusPill.setContentHuggingPriority(.required, for: .horizontal)

        let privateTag = UILabel()
        privateTag.text = "🔒 仅你可见 · 不进微信"
        privateTag.font = .systemFont(ofSize: 10, weight: .medium)
        privateTag.textColor = GoutouTheme.secondary
        privateTag.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let headerRow = UIStackView(arrangedSubviews: [statusPill, privateTag])
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 6

        if !suppressed {
            let newGoalBtn = NineKeyButton(type: .system)
            newGoalBtn.setTitle("换目标", for: .normal)
            newGoalBtn.titleLabel?.font = .systemFont(ofSize: 10.5, weight: .semibold)
            newGoalBtn.contentEdgeInsets = UIEdgeInsets(top: 2, left: 7, bottom: 2, right: 7)
            newGoalBtn.applyStyle(background: GoutouTheme.panelControl.withAlphaComponent(0.8), cornerRadius: 8, foreground: GoutouTheme.secondary)
            newGoalBtn.accessibilityLabel = "交代新的跟进目标"
            newGoalBtn.setContentHuggingPriority(.required, for: .horizontal)
            newGoalBtn.addTarget(self, action: #selector(didTapOpenPrivateGoalInput), for: .touchUpInside)
            headerRow.addArrangedSubview(newGoalBtn)
        }

        let titleLabel = UILabel()
        titleLabel.text = cardData.title
        titleLabel.font = .systemFont(ofSize: 13.5, weight: .bold)
        titleLabel.textColor = GoutouTheme.text
        titleLabel.numberOfLines = 0

        let bodyStack = UIStackView(arrangedSubviews: [headerRow, titleLabel])
        bodyStack.axis = .vertical
        bodyStack.spacing = 6
        bodyStack.translatesAutoresizingMaskIntoConstraints = false

        func addDetailRow(label: String, value: String, labelColor: UIColor, valueColor: UIColor, weight: UIFont.Weight = .regular) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let box = UIStackView()
            box.axis = .vertical
            box.spacing = 1.5
            let k = UILabel()
            k.text = label
            k.font = .systemFont(ofSize: 10.5, weight: .bold)
            k.textColor = labelColor
            let v = UILabel()
            v.text = trimmed
            v.font = .systemFont(ofSize: 12, weight: weight)
            v.textColor = valueColor
            v.numberOfLines = 0
            box.addArrangedSubview(k)
            box.addArrangedSubview(v)
            bodyStack.addArrangedSubview(box)
        }

        addDetailRow(label: "刚看到的变化", value: cardData.change, labelColor: accent, valueColor: GoutouTheme.text, weight: .medium)
        addDetailRow(label: "判断依据", value: cardData.basis, labelColor: GoutouTheme.secondary, valueColor: GoutouTheme.secondary)
        addDetailRow(label: "建议下一步", value: cardData.next, labelColor: GoutouTheme.brand, valueColor: GoutouTheme.text, weight: .medium)

        // Strictly render ONLY the buttons authorized in cardData.actions
        if !cardData.actions.isEmpty {
            let actionButtons = cardData.actions.map { makeGoalActionButton($0) }
            var idx = 0
            while idx < actionButtons.count {
                let end = min(idx + 4, actionButtons.count)
                let row = UIStackView(arrangedSubviews: Array(actionButtons[idx..<end]))
                row.axis = .horizontal
                row.spacing = 6
                row.distribution = .fillEqually
                bodyStack.addArrangedSubview(row)
                idx = end
            }
        }

        card.addSubview(stripe)
        card.addSubview(bodyStack)
        NSLayoutConstraint.activate([
            stripe.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 7),
            stripe.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stripe.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            stripe.widthAnchor.constraint(equalToConstant: 3.5),

            bodyStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            bodyStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            bodyStack.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 9),
            bodyStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        return card
    }

    private func makeGoalActionButton(_ action: GTGoalAction) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        let title: String
        let bg: UIColor
        let fg: UIColor
        let a11y: String

        switch action {
        case .accept:
            title = "接受"
            bg = GoutouTheme.brand
            fg = .white
            a11y = "接受并确认当前跟进"
        case .undo:
            title = "撤销"
            bg = GoutouTheme.panelControl.withAlphaComponent(0.9)
            fg = GoutouTheme.text
            a11y = "撤销上一步跟进操作"
        case .pause:
            title = "暂停"
            bg = GoutouTheme.panelControl.withAlphaComponent(0.85)
            fg = GoutouTheme.secondary
            a11y = "暂停当前跟进"
        case .resume:
            title = "继续"
            bg = GoutouTheme.brand.withAlphaComponent(0.15)
            fg = GoutouTheme.brand
            a11y = "继续当前跟进"
        case .done:
            title = "办完"
            bg = GoutouTheme.brand.withAlphaComponent(0.15)
            fg = GoutouTheme.brand
            a11y = "标记这件事已办完"
        case .stop:
            title = "停止"
            bg = UIColor.systemRed.withAlphaComponent(0.14)
            fg = .systemRed
            a11y = "停止跟进并暂停出句"
        case .forget:
            title = "忘记"
            bg = UIColor.systemRed.withAlphaComponent(0.10)
            fg = .systemRed
            a11y = "忘掉这条跟进目标"
        }

        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.titleLabel?.minimumScaleFactor = 0.85
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 6, bottom: 5, right: 6)
        btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
        btn.payload = action.rawValue
        btn.accessibilityIdentifier = "goal.action.\(action.rawValue)"
        btn.accessibilityLabel = a11y
        btn.applyStyle(background: bg, cornerRadius: 9.5, foreground: fg)
        btn.addTarget(self, action: #selector(didTapGoalAction(_:)), for: .touchUpInside)
        return btn
    }

    private func buildReplySettings(_ snap: GoutouDeluxeSnapshot) {
        let burst = makeActionChip(
            title: snap.multiBubbleEnabled ? "短句连发 · 开" : "短句连发 · 关",
            primary: false,
            symbol: "text.bubble",
            action: #selector(didTapToggleMultiBubble)
        )
        let tone = makeActionChip(
            title: snap.toneDNAEnabled ? "模仿我说话 · 开" : "模仿我说话 · 关",
            primary: false,
            symbol: "waveform",
            action: #selector(didTapToggleToneDNA)
        )
        addActions([burst, tone])
        addNote("开启短句连发后，长回复会自动拆成 2～3 条短微信，点一次发一条更像真人。")
        addNote("选一个聊天目的，立刻重算本轮回复：")
        let intentScroll = UIScrollView()
        intentScroll.showsHorizontalScrollIndicator = false
        intentScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let intentStack = UIStackView()
        intentStack.axis = .horizontal
        intentStack.spacing = 6
        intentStack.translatesAutoresizingMaskIntoConstraints = false
        intentScroll.addSubview(intentStack)
        for item in GoutouSubtextXRay.quickIntents {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(item.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.isEnabled = !snap.isLoading
            btn.payload = "\(item.title)|||\(item.instruction)"
            let selected = (snap.activeIntentTitle == item.title)
            btn.applyStyle(
                background: selected ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 12,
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
        let offline = makeActionChip(title: "没网也能回（离线话术）", primary: false, symbol: "bolt.slash", action: #selector(didTapOfflineFallback))
        offline.isEnabled = !snap.isLoading
        contentStack.addArrangedSubview(offline)
    }

    // MARK: - 操盘（狗头军师自主智能体总控台：节奏控场 + 潜台词 X 光 + 必做/禁做 + 预期沙盘 + 三步牵引 + 朋友圈狙击 + 自学档案）

    private func buildPlaybookTab(_ snap: GoutouDeluxeSnapshot) {
        let plan = snap.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
            personName: snap.personName, memories: [], warmthScore: 0
        )
        let risk = plan.stopLoss
        let accent: UIColor = risk.level >= 3 ? .systemRed : (risk.level >= 1 ? .systemOrange : GoutouTheme.brand)

        // 1. 关系状态主卡（头像 + 昵称 + 阶段 + 亲密度 + 6阶段进度轨 + 止损/核心动作）
        contentStack.addArrangedSubview(makeRelationshipHeroCard(snap: snap, plan: plan, accent: accent))

        if snap.suppressReplies {
            contentStack.addArrangedSubview(makeCalloutCard(
                symbol: "hand.raised.fill",
                text: "已暂停对外推荐与待发：对方已明确拒绝联系（或你停止了跟进），可随时手动打字或切换其他联系人。",
                accent: .systemRed
            ))
            if snap.goalCard != nil {
                contentStack.addArrangedSubview(makeTappableCalloutCard(
                    symbol: "pin.circle.fill",
                    text: "去「问军师」查看或撤销当前停联状态",
                    accent: GoutouTheme.secondary,
                    action: #selector(didTapJumpToAskAgent)
                ))
            }
            addSections([(.profiles, "切换档案")])
            if expandedSection == .profiles {
                buildProfileTab(snap)
            }
            return
        }

        if snap.isBrainServerConnected || !snap.liveContacts.isEmpty {
            contentStack.addArrangedSubview(makeLiveContactSwitcherBar(snap))
        }

        if let pendingName = snap.pendingGoalIdentityName, !pendingName.isEmpty {
            contentStack.addArrangedSubview(makeTappableCalloutCard(
                symbol: "lock.shield.fill",
                text: "收到来自剪贴板的识屏信号（\(pendingName)），去「问军师」确认是 TA 后再关联私密跟进",
                accent: UIColor(goutouHex: 0x6366F1),
                action: #selector(didTapJumpToAskAgent)
            ))
        } else if snap.hasUnconfirmedGoalChange {
            // 仅作中立可发现入口，不在局势页自动曝光私密目标内容
            contentStack.addArrangedSubview(makeTappableCalloutCard(
                symbol: "pin.circle.fill",
                text: "你跟进的事有新变化，等你确认 · 点这里去「问军师」看",
                accent: GoutouTheme.warning,
                action: #selector(didTapJumpToAskAgent)
            ))
        }

        // 2. 操作按钮行：识屏回复 + AI 深度操盘推演
        let refresh = makeActionChip(
            title: "AI 深度操盘",
            primary: false,
            symbol: "brain.head.profile",
            action: #selector(didTapPlaybookAI)
        )
        refresh.isEnabled = !snap.isLoading
        addActions([scanButton(snap), refresh].compactMap { $0 })

        // 2.2 v5.0.5：白名单智囊洞察（潜台词意图 + 跨会话持久硬/软约束 + 军师自省 + 第三条路）
        let displayedConstraints: [GTPlanConstraintSummary] = {
            var list = snap.agentInsight?.constraints ?? []
            var seen = Set(list.map { "\($0.dimension)::\($0.label)" })
            for c in snap.activePersistentConstraints {
                let k = "\(c.dimension)::\(c.label)"
                if seen.insert(k).inserted { list.append(c) }
            }
            return list
        }()
        if let promo = snap.pendingTastePromotion {
            contentStack.addArrangedSubview(makeTastePromotionCard(promo))
        }
        if (snap.agentInsight?.isSubstantive == true) || !displayedConstraints.isEmpty {
            var insightRows: [(String, String)] = []
            if let insight = snap.agentInsight, insight.subtextIntent != .neutral || insight.subtextOneLiner != nil {
                let badge = insight.subtextIntent.badgeTitle
                let desc = insight.subtextOneLiner ?? badge
                insightRows.append(("🔍 潜台词定位 · \(badge)", desc))
            }
            if !displayedConstraints.isEmpty {
                let tags = displayedConstraints.prefix(6).map { "\($0.isHard ? "🔒" : "🔓") \($0.label)" }.joined(separator: "  ·  ")
                insightRows.append(("🧭 持久硬/软约束（全出口防撞车）", tags))
            }
            if !insightRows.isEmpty {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: insightRows))
            }
            if let reflection = snap.agentInsight?.selfReflection, !snap.reflectionAcknowledged {
                contentStack.addArrangedSubview(makeSelfReflectionCard(reflection))
            }
            if let thirdWay = snap.agentInsight?.thirdWay {
                addThirdWayCards(thirdWay)
            }
        }

        // 2.5 v5.0.0：待发胶囊 + 跨天连续剧情时间线 + 跨屏自动差分真实战果 + 我调教出的品味铁律
        if let cap = snap.pendingCapsule {
            let capAccent: UIColor = cap.isReadyNow ? GoutouTheme.brand : .systemOrange
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "\(cap.topBarLabel()) · 点此立刻填入微信",
                text: cap.text,
                footnote: cap.reason.isEmpty ? "来自你暂存的待发胶囊（防秒回掉价）" : cap.reason,
                accent: capAccent,
                replaceDraft: false,
                isSmartBurst: true
            ))
            let clearCap = makeActionChip(title: "取消待发胶囊", primary: false, symbol: "pin.slash", height: 28, action: #selector(didTapClearPendingCapsule))
            contentStack.addArrangedSubview(clearCap)
        }
        if let sl = snap.storyline, (!sl.episodes.isEmpty || !sl.activeGoal.isEmpty) {
            var slRows: [(String, String)] = []
            if !sl.activeGoal.isEmpty {
                slRows.append(("🎯 当前主线目标（推进度 \(sl.goalProgress)%）", sl.activeGoal))
            }
            let epText = sl.episodes.prefix(3).map { ep in
                "[\(ep.dateLabel)] \(ep.summary)\(ep.openHook.isEmpty ? "" : "（钩子：\(ep.openHook)）")"
            }.joined(separator: "\n")
            if !epText.isEmpty {
                slRows.append(("🎬 跨天连续剧情线（不断片）", epText))
            }
            if !slRows.isEmpty {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: slRows))
            }
        }
        if let diff = snap.lastTurnDiff, !diff.userActualSent.isEmpty {
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("🔄 上轮跨屏自动差分 · \(diff.signal.rawValue)", "你实际发了：「\(diff.userActualSent.joined(separator: " / "))」\n\(diff.summaryLine)")
            ]))
        }
        if !snap.tasteRules.isEmpty {
            let rulesText = snap.tasteRules.prefix(5).map { "• \($0)" }.joined(separator: "\n")
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("🎛️ 已学习的你的专属品味铁律（永久生效）", rulesText)
            ]))
        }

        // 3. 大模型智能体直出核心操盘区（定时任务倒计时 + 节奏 + 潜台词 + 必做/禁做 + 预期推演 + 三步牵引）
        if let topMission = snap.activeMissions.first(where: { !$0.isCompleted }) {
            let mAccent: UIColor = topMission.isDue ? GoutouTheme.brand : .systemOrange
            if !topMission.script.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "\(topMission.countdownText()) · \(topMission.actionType) · 点此填入",
                    text: topMission.script,
                    footnote: topMission.reason.isEmpty ? "来自主 App 智能体定时任务（\(topMission.title)）" : topMission.reason,
                    accent: mAccent,
                    replaceDraft: false,
                    isSmartBurst: true
                ))
            } else {
                contentStack.addArrangedSubview(makeCalloutCard(
                    symbol: "bell.badge.fill",
                    text: "\(topMission.countdownText()) · \(topMission.title)",
                    accent: mAccent
                ))
            }
        }
        if let agent = plan.agentPlan {
            var coreRows: [(String, String)] = []
            if !agent.timing.waitWindow.isEmpty || !agent.timing.reason.isEmpty {
                let tLine = "【\(agent.timing.action)】\(agent.timing.waitWindow)\(agent.timing.reason.isEmpty ? "" : "\n\(agent.timing.reason)")"
                coreRows.append(("⏱️ 节奏控场（什么时候回 / 要不要回）", tLine))
            }
            if !agent.subtextRead.hiddenThought.isEmpty {
                let sig = agent.subtextRead.signalType.isEmpty ? "" : "[\(agent.subtextRead.signalType)] "
                coreRows.append(("🧠 实时内心潜台词 X 光", "\(sig)\(agent.subtextRead.hiddenThought)"))
            }
            if !plan.mustDo.isEmpty || !plan.mustAvoid.isEmpty {
                var actLines: [String] = []
                for d in plan.mustDo.prefix(2) { actLines.append("✅ 必做：\(d)") }
                for a in plan.mustAvoid.prefix(2) { actLines.append("🚫 禁做：\(a)") }
                coreRows.append(("⚡ 下一步必做 vs 禁做", actLines.joined(separator: "\n")))
            }
            if !agent.forecast.ifFollowPlan.isEmpty {
                var fc: [String] = ["📈 按方案做预期：\(agent.forecast.ifFollowPlan)"]
                if !agent.forecast.likelyReactionA.isEmpty { fc.append("• 预期反应A：\(agent.forecast.likelyReactionA)") }
                if !agent.forecast.likelyReactionB.isEmpty { fc.append("• 预期反应B：\(agent.forecast.likelyReactionB)") }
                if !agent.forecast.ifCommonMistake.isEmpty { fc.append("❌ 踩坑后果：\(agent.forecast.ifCommonMistake)") }
                coreRows.append(("🔮 预期推演沙盘", fc.joined(separator: "\n")))
            }
            if !agent.threeMoves.move1Now.isEmpty || !agent.threeMoves.move2Next.isEmpty {
                var moves: [String] = []
                if !agent.threeMoves.move1Now.isEmpty { moves.append("① 此刻：\(agent.threeMoves.move1Now)") }
                if !agent.threeMoves.move2Next.isEmpty { moves.append("② 今明：\(agent.threeMoves.move2Next)") }
                if !agent.threeMoves.move3Target.isEmpty { moves.append("③ 本周：\(agent.threeMoves.move3Target)") }
                coreRows.append(("♟️ 三步牵引路线图（牵着鼻子走）", moves.joined(separator: "\n")))
            }
            if !coreRows.isEmpty {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: coreRows))
            }
            if agent.threeMoves.move1Now.isEmpty && agent.momentsBait.caption.isEmpty {
                addNote("⚡ 当前为极速 2 秒视觉直读通道（已出 4 行精锐原话、节奏与避坑）；需要三步路线/朋友圈狙击时点上方「AI 深度操盘」。")
            }
        } else {
            var glanceRows: [(String, String)] = [
                ("🎯 本阶段目标", plan.stageGoal),
            ]
            if let avoid = plan.mustAvoid.first, !avoid.isEmpty {
                glanceRows.append(("🚫 当前避坑", avoid))
            }
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: glanceRows))
        }

        // 4. 场外与进阶武器分段：朋友圈狙击 / 邀约剧本 / 自学复盘 / 切换档案
        var sections: [(Section, String)] = [
            (.momentsBait, "朋友圈狙击"),
            (.datePlan, "邀约剧本"),
            (.selfLearn, "自学复盘"),
            (.profiles, "切换档案"),
        ]
        if plan.agentPlan == nil && !plan.missingIntel.isEmpty {
            sections = [(.relationship, "关系详情"), (.questions, "顺嘴探情报"), (.profiles, "切换档案")]
        }
        addSections(sections)

        switch expandedSection {
        case .momentsBait:
            if let bait = plan.agentPlan?.momentsBait, !bait.visualIdea.isEmpty || !bait.caption.isEmpty {
                var rows: [(String, String)] = []
                if !bait.visualIdea.isEmpty { rows.append(("📸 拍什么发朋友圈", bait.visualIdea)) }
                if !bait.bestTime.isEmpty { rows.append(("⏰ 最佳时段", bait.bestTime)) }
                if !bait.expectedEffect.isEmpty { rows.append(("🧲 反向吸引效应", bait.expectedEffect)) }
                if !rows.isEmpty {
                    contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
                }
                if !bait.caption.isEmpty {
                    contentStack.addArrangedSubview(makeReplyCard(
                        badge: "朋友圈文案（点一下直接填入/复制）",
                        text: bait.caption,
                        accent: UIColor(goutouHex: 0xEC4899),
                        replaceDraft: false,
                        isSmartBurst: false
                    ))
                }
            } else {
                addNote("点上方「AI 深度操盘」或识屏一次，智能体将根据她的近期状态定制专属朋友圈诱饵。")
            }

        case .datePlan:
            if let date = plan.agentPlan?.dateBlueprint, !date.inviteLine.isEmpty || !date.readiness.isEmpty {
                var rows: [(String, String)] = []
                if !date.readiness.isEmpty { rows.append(("🚦 邀约窗口判定", date.readiness)) }
                if !date.planBIfDeclined.isEmpty { rows.append(("🛡️ 她推辞时的反杀 Plan B", date.planBIfDeclined)) }
                rows.append(("💍 确认关系窗口", plan.confessionReadiness))
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
                if !date.inviteLine.isEmpty {
                    contentStack.addArrangedSubview(makeReplyCard(
                        badge: "零压力邀约 / 铺垫原话（点击填入）",
                        text: date.inviteLine,
                        accent: UIColor(goutouHex: 0x07C160),
                        replaceDraft: false,
                        isSmartBurst: false
                    ))
                }
            } else {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                    ("💍 确认关系窗口", plan.confessionReadiness),
                    ("🪜 晋级里程碑", plan.nextMilestone),
                ]))
            }

        case .selfLearn:
            var rows: [(String, String)] = []
            if let sl = plan.agentPlan?.selfLearning {
                if !sl.frameStatus.isEmpty { rows.append(("⚖️ 框架主导权", sl.frameStatus)) }
                if !sl.operatingThesis.isEmpty { rows.append(("🧭 持续运营总方针", sl.operatingThesis)) }
                if !sl.lastTurnReview.isEmpty { rows.append(("🔁 上轮自动因果复盘", sl.lastTurnReview)) }
                if !sl.effectiveTactics.isEmpty { rows.append(("✅ 已验证她吃哪一套", sl.effectiveTactics.map { "• \($0)" }.joined(separator: "\n"))) }
                if !sl.failedTactics.isEmpty { rows.append(("🚫 已拉黑雷区打法", sl.failedTactics.map { "• \($0)" }.joined(separator: "\n"))) }
                if !sl.emotionalHooks.isEmpty { rows.append(("🔥 她的情绪钩子", sl.emotionalHooks.joined(separator: " · "))) }
            }
            if !plan.strategyBrief.isEmpty {
                rows.append(("♟️ 本轮操盘思路", plan.strategyBrief))
            }
            if !rows.isEmpty {
                contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
            }
            for gap in plan.missingIntel.prefix(2) {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "🕵️ 顺嘴补情报 · \(gap.dimension)",
                    text: gap.naturalProbe,
                    footnote: gap.whyNeeded.isEmpty ? nil : "目的：\(gap.whyNeeded)",
                    accent: UIColor(goutouHex: 0x0EA5E9),
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
            if risk.level > 0 && !risk.gracefulExitLine.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "体面收尾 / 亮底线原话",
                    text: risk.gracefulExitLine,
                    accent: accent,
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }

        case .relationship:
            var rows: [(String, String)] = []
            if risk.level > 0 {
                if !risk.reason.isEmpty { rows.append(("风险判断", risk.reason)) }
                if !risk.evidence.isEmpty { rows.append(("观察依据", risk.evidence)) }
            }
            if let badge = snap.investmentBadge, !badge.isEmpty, badge != "待采集数据" {
                rows.append(("投入天平", badge))
            }
            rows.append(("本阶段目标", plan.stageGoal))
            rows.append(("晋级信号", plan.nextMilestone))
            rows.append(("确认关系", plan.confessionReadiness))
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))

        case .questions:
            for gap in plan.missingIntel.prefix(3) {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "\(gap.dimension) · \(gap.whyNeeded)",
                    text: gap.naturalProbe,
                    accent: UIColor(goutouHex: 0x0EA5E9),
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }

        case .profiles:
            buildProfileTab(snap)

        default:
            if risk.level > 0 && !risk.gracefulExitLine.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "建议这样体面收尾",
                    text: risk.gracefulExitLine,
                    accent: accent,
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        }
    }

    private func makeRelationshipHeroCard(
        snap: GoutouDeluxeSnapshot,
        plan: GoutouLovePlaybook,
        accent: UIColor
    ) -> UIView {
        let card = makeElevatedCard(cornerRadius: 14)

        // Row 1: Avatar + Name + Stage Pill + Right Intimacy Capsule
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.spacing = 8
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let cleanName = GoutouContactNameSanitizer.clean(snap.personName)
        let displayName = cleanName.isEmpty ? snap.personName : cleanName
        let initial = displayName.first.map(String.init) ?? "狗"

        let avatar = UILabel()
        avatar.text = initial
        avatar.font = .systemFont(ofSize: 13, weight: .bold)
        avatar.textColor = .white
        avatar.textAlignment = .center
        avatar.backgroundColor = accent
        avatar.layer.cornerRadius = 13
        avatar.clipsToBounds = true
        avatar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 26),
            avatar.heightAnchor.constraint(equalToConstant: 26),
        ])

        let nameLabel = UILabel()
        nameLabel.text = displayName
        nameLabel.font = .systemFont(ofSize: 14.5, weight: .bold)
        nameLabel.textColor = GoutouTheme.text
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stagePill = UILabel()
        stagePill.text = " \(plan.stage.emoji)\(plan.stage.shortName) "
        stagePill.font = .systemFont(ofSize: 10.5, weight: .bold)
        stagePill.textColor = accent
        stagePill.backgroundColor = accent.withAlphaComponent(0.13)
        stagePill.layer.cornerRadius = 7
        stagePill.clipsToBounds = true
        stagePill.setContentHuggingPriority(.required, for: .horizontal)
        stagePill.setContentCompressionResistancePriority(.required, for: .horizontal)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let sourceTag = plan.isFromLLM ? "AI 估算" : (snap.ephemeralSignalScore != nil ? "本轮核实" : (plan.intimacyScore == 0 ? "待分析" : "已锁定"))
        let scoreLabel = UILabel()
        scoreLabel.text = "亲密度 \(plan.intimacyScore)° · \(sourceTag)"
        scoreLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        scoreLabel.textColor = accent
        scoreLabel.setContentHuggingPriority(.required, for: .horizontal)
        scoreLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        topRow.addArrangedSubview(avatar)
        topRow.addArrangedSubview(nameLabel)
        topRow.addArrangedSubview(stagePill)
        topRow.addArrangedSubview(spacer)
        topRow.addArrangedSubview(scoreLabel)

        // Row 2: 6-Stage Mini Progress Rail
        let railStack = UIStackView()
        railStack.axis = .horizontal
        railStack.spacing = 4
        railStack.distribution = .fillEqually
        railStack.translatesAutoresizingMaskIntoConstraints = false

        let currentStep = plan.stage.stepIndex
        for stage in GoutouLoveStage.allCases {
            let col = UIStackView()
            col.axis = .vertical
            col.spacing = 2
            col.alignment = .fill

            let bar = UIView()
            bar.layer.cornerRadius = 2
            let reached = stage.stepIndex <= currentStep && (plan.intimacyScore > 0 || stage.stepIndex == 1)
            bar.backgroundColor = reached
                ? (stage.stepIndex == currentStep ? accent : accent.withAlphaComponent(0.45))
                : GoutouTheme.panelControl
            bar.heightAnchor.constraint(equalToConstant: 4).isActive = true

            let caption = UILabel()
            caption.text = stage.shortName
            caption.font = .systemFont(ofSize: 9.5, weight: stage.stepIndex == currentStep ? .bold : .regular)
            caption.textColor = stage.stepIndex == currentStep ? accent : GoutouTheme.secondary
            caption.textAlignment = .center

            col.addArrangedSubview(bar)
            col.addArrangedSubview(caption)
            railStack.addArrangedSubview(col)
        }

        // Row 3: Actionable Next-Step or Stop-Loss Highlight Box
        let risk = plan.stopLoss
        let calloutBox: UIView
        if risk.level > 0 {
            let advice = risk.action.isEmpty ? risk.reason : risk.action
            calloutBox = makeCalloutCard(
                symbol: risk.level >= 3 ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill",
                text: "\(risk.badge) · \(advice)",
                accent: accent
            )
        } else if !plan.isFromLLM && plan.intimacyScore == 0 {
            calloutBox = makeCalloutCard(
                symbol: "sparkles",
                text: "识屏或提供对方消息后，AI 会依据聊天内容客观估算亲密度并给出推进打法。",
                accent: GoutouTheme.secondary
            )
        } else {
            let step = plan.mustDo.first ?? plan.stageGoal
            calloutBox = makeCalloutCard(
                symbol: "scope",
                text: "下一步 · \(step)",
                accent: accent
            )
        }

        let inner = UIStackView(arrangedSubviews: [topRow, railStack, calloutBox])
        inner.axis = .vertical
        inner.spacing = 8
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)

        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
        ])
        return card
    }

    // MARK: - 润色

    private func buildRewriteGuardTab(_ snap: GoutouDeluxeSnapshot) {
        if snap.suppressReplies {
            contentStack.addArrangedSubview(makeCalloutCard(
                symbol: "hand.raised.fill",
                text: "已暂停润色与模拟出句：当前对象处于停联状态，候选和预演入口已收起，仍可正常手动输入。",
                accent: .systemRed
            ))
            return
        }
        if let report = snap.preSendReport, !snap.rewriteDraft.isEmpty {
            let warning = !report.memoryMineHits.isEmpty || report.safetyScore < 65
            let summary = warning ? (report.flags.first?.reason ?? report.headline) : "草稿安全分 \(report.safetyScore) · 选一种语气一键改写"
            contentStack.addArrangedSubview(makeCalloutCard(
                symbol: warning ? "exclamationmark.shield.fill" : "wand.and.stars",
                text: summary,
                accent: warning ? .systemRed : GoutouTheme.brand
            ))
        } else {
            contentStack.addArrangedSubview(makeEmptyCard(
                symbol: "wand.and.stars",
                title: "发前对抗模拟 & 高情商润色",
                subtitle: "先在微信输入框打一句草稿，点下方「模拟她怎么回」提前测她真实反应，或打 //自由指令 点 ⚡ 直连总参谋。"
            ))
        }

        // v4.0.15：键盘内一键双核对抗预演（克隆对方模拟回复 + 内心 OS + 必杀精修版！）
        let simBtn = makeActionChip(
            title: snap.isLoading ? "对抗模拟推演中…" : "⚔️ 模拟她看到这句怎么回（发前压测）",
            primary: !snap.rewriteDraft.isEmpty,
            symbol: "bolt.shield.fill",
            action: #selector(didTapAdversarialSimulation)
        )
        simBtn.isEnabled = !snap.isLoading && !snap.rewriteDraft.isEmpty
        contentStack.addArrangedSubview(simBtn)

        let contBtn = makeActionChip(
            title: "✨ 顺着我打的半句续写",
            primary: false,
            symbol: "text.append",
            height: 32,
            action: #selector(didTapGhostContinue)
        )
        contBtn.isEnabled = !snap.isLoading && !snap.rewriteDraft.isEmpty
        let intentBtn = makeActionChip(
            title: "🧠 大白话想法变原话",
            primary: false,
            symbol: "wand.and.stars.inverse",
            height: 32,
            action: #selector(didTapTransformIntent)
        )
        intentBtn.isEnabled = !snap.isLoading && !snap.rewriteDraft.isEmpty
        addActions([contBtn, intentBtn])

        if let sim = snap.simulationReport {
            let attStr = sim.attractionDelta >= 0 ? "+\(sim.attractionDelta)" : "\(sim.attractionDelta)"
            let defStr = sim.defenseDelta >= 0 ? "+\(sim.defenseDelta)" : "\(sim.defenseDelta)"
            var simRows: [(String, String)] = [
                ("⚔️ 对抗模拟判定", "\(sim.verdictBadge)（心动 \(attStr) · 防备 \(defStr)）"),
                ("💬 模拟她大概率回你", "「\(sim.predictedReply)」"),
            ]
            if !sim.innerMonologue.isEmpty {
                simRows.append(("🧠 她看到这句的内心 OS", sim.innerMonologue))
            }
            if !sim.critique.isEmpty {
                simRows.append(("🔎 质检诊断", sim.critique))
            }
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: simRows))
            if !sim.upgradedReply.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "🔥 对抗精修必杀版（点此直接替换草稿）",
                    text: sim.upgradedReply,
                    accent: GoutouTheme.brand,
                    replaceDraft: true,
                    isSmartBurst: false
                ))
            }
        }

        let pScroll = UIScrollView()
        pScroll.showsHorizontalScrollIndicator = false
        pScroll.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let pStack = UIStackView()
        pStack.axis = .horizontal
        pStack.spacing = 6
        pStack.translatesAutoresizingMaskIntoConstraints = false
        pScroll.addSubview(pStack)

        for persona in GoutouMicroPersonaCatalog.all {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(persona.name, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 11, bottom: 6, right: 11)
            btn.payload = persona.name
            btn.isEnabled = !snap.isLoading && !snap.rewriteDraft.isEmpty
            let active = (persona.name == snap.activeMicroPersona)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 13,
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
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "替换草稿 · 版本 \(idx + 1)",
                text: item,
                accent: styleAccents[idx % styleAccents.count],
                replaceDraft: true,
                isSmartBurst: false
            ))
        }

        var sections: [(Section, String)] = []
        if snap.preSendReport != nil { sections.append((.review, "发送前检查")) }
        if let xr = snap.xrayReport, !xr.originalText.isEmpty { sections.append((.incoming, "对方的消息")) }
        addSections(sections)

        if expandedSection == .review, let report = snap.preSendReport {
            var rows: [(String, String)] = [
                ("体检结论", report.headline),
                ("风险指标", "讨好度 \(report.simpingIndex) · 上头度 \(report.aggressionIndex) · 书面感 \(report.aiFlavorIndex)"),
            ]
            if !report.flags.isEmpty {
                rows.append(("提醒项", report.flags.prefix(3).map { "• \($0.reason)" }.joined(separator: "\n")))
            }
            if !report.timingAdvice.isEmpty {
                rows.append(("发送时机", report.timingAdvice))
            }
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
        } else if expandedSection == .incoming, let xr = snap.xrayReport {
            contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
                ("对方原话", xr.originalText),
                ("潜台词破译", "\(xr.verdictBadge) · \(xr.tacticName)\n\(xr.realSubtext)"),
            ]))
            for reply in xr.counterReplies.prefix(3) {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "反制参考",
                    text: reply,
                    accent: UIColor(goutouHex: 0x8B5CF6),
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        }
    }

    // MARK: - 话题

    private func buildTacticsTab(_ snap: GoutouDeluxeSnapshot) {
        if snap.personalizedTopics.isEmpty {
            contentStack.addArrangedSubview(makeEmptyCard(
                symbol: "sparkles.rectangle.stack",
                title: "专属话题与场景锦囊",
                subtitle: "点下方「场景锦囊」快速破冰，或用「斜杠短令」一键代写。"
            ))
        } else {
            for (idx, topic) in snap.personalizedTopics.prefix(2).enumerated() {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "和\(snap.personName)聊聊",
                    text: topic,
                    accent: styleAccents[idx % styleAccents.count],
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        }

        addSections([(.decks, "场景锦囊"), (.commands, "斜杠短令")])
        if expandedSection == .commands {
            buildCommands(snap)
        } else if expandedSection == .decks {
            buildDeck()
        }
    }

    private func buildCommands(_ snap: GoutouDeluxeSnapshot) {
        addNote("点选短令填入输入框，补上关键词再点顶栏 ✨ 即可自动生成：")
        let slashScroll = UIScrollView()
        slashScroll.showsHorizontalScrollIndicator = false
        slashScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let slashStack = UIStackView()
        slashStack.axis = .horizontal
        slashStack.spacing = 6
        slashStack.translatesAutoresizingMaskIntoConstraints = false
        slashScroll.addSubview(slashStack)

        for spec in GoutouSlashCommands.catalog {
            let btn = NineKeyButton(type: .system)
            btn.setTitle("\(spec.triggers[0]) \(spec.label)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.payload = "\(spec.triggers[0]) "
            btn.tag = 0
            btn.applyStyle(background: GoutouTheme.candidatePrimary, cornerRadius: 11, foreground: GoutouTheme.candidatePrimaryText)
            btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)
            slashStack.addArrangedSubview(btn)
        }
        for skill in snap.enabledCustomSkills where !skill.slashTrigger.isEmpty {
            let btn = NineKeyButton(type: .system)
            btn.setTitle("\(skill.slashTrigger) \(skill.name)", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
            btn.payload = "\(skill.slashTrigger) "
            btn.tag = 0
            btn.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.16), cornerRadius: 11, foreground: GoutouTheme.brand)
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
        catScroll.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let catStack = UIStackView()
        catStack.axis = .horizontal
        catStack.spacing = 6
        catStack.translatesAutoresizingMaskIntoConstraints = false
        catScroll.addSubview(catStack)

        for (idx, deck) in decks.enumerated() {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(deck.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            btn.tag = idx
            let active = (idx == selectedDeckIndex)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 13,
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
        contentStack.addArrangedSubview(makeCalloutCard(symbol: "book.pages.fill", text: "\(deck.subtitle) · \(deck.principle)", accent: GoutouTheme.brand))

        for (idx, line) in deck.lines.enumerated() {
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "离线参考 · \(idx + 1)",
                text: line,
                accent: styleAccents[idx % styleAccents.count],
                replaceDraft: false,
                isSmartBurst: false
            ))
        }
    }

    // MARK: - 档案

    private func buildProfileTab(_ snap: GoutouDeluxeSnapshot) {
        addActions([
            makeActionChip(title: "保存剪贴板到档案", primary: true, symbol: "tray.and.arrow.down.fill", action: #selector(didTapSaveMemory)),
            makeActionChip(title: "管理记忆", primary: false, symbol: "brain.head.profile", action: #selector(didTapClassicMentor)),
        ])

        contentStack.addArrangedSubview(makeCompactMetaStrip(
            left: "切换聊天对象",
            right: "共 \(snap.profiles.count) 位档案"
        ))

        for profile in snap.profiles {
            let isCurrent = (profile.id == snap.activeProfileID)
            let btn = NineKeyButton(type: .system)
            btn.payload = profile.id.uuidString
            btn.applyStyle(
                background: isCurrent ? GoutouTheme.brand.withAlphaComponent(0.12) : GoutouTheme.card,
                cornerRadius: 12,
                foreground: isCurrent ? GoutouTheme.brand : GoutouTheme.text
            )
            btn.layer.borderWidth = isCurrent ? 1 : 0.5
            btn.layer.borderColor = (isCurrent ? GoutouTheme.brand.withAlphaComponent(0.4) : GoutouTheme.divider.withAlphaComponent(0.2)).cgColor
            btn.setTitle(isCurrent ? "  \(profile.name)（当前）" : "  \(profile.name)", for: .normal)
            btn.setImage(
                UIImage(
                    systemName: isCurrent ? "checkmark.circle.fill" : "person.circle",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                ),
                for: .normal
            )
            btn.tintColor = isCurrent ? GoutouTheme.brand : GoutouTheme.secondary
            btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: isCurrent ? .semibold : .regular)
            btn.contentHorizontalAlignment = .leading
            btn.contentEdgeInsets = UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)
            btn.addTarget(self, action: #selector(didTapProfile(_:)), for: .touchUpInside)
            contentStack.addArrangedSubview(btn)
        }

        addSections([(.personality, "个性设置")])
        guard expandedSection == .personality else { return }

        contentStack.addArrangedSubview(makeInfoGroupCard(rows: [
            ("我的语气", snap.toneDNAMaturity.isEmpty ? "已开启口癖学习" : snap.toneDNAMaturity),
            ("对方 MBTI", snap.activeTargetMBTI.isEmpty ? "未设定" : snap.activeTargetMBTI),
        ]))

        let mbtiScroll = UIScrollView()
        mbtiScroll.showsHorizontalScrollIndicator = false
        mbtiScroll.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let mbtiStack = UIStackView()
        mbtiStack.axis = .horizontal
        mbtiStack.spacing = 5
        mbtiStack.translatesAutoresizingMaskIntoConstraints = false
        mbtiScroll.addSubview(mbtiStack)

        for t in GoutouMBTIGuide.allTypes {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(t, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
            btn.payload = t
            let active = (t == snap.activeTargetMBTI)
            btn.applyStyle(
                background: active ? GoutouTheme.brand : GoutouTheme.card,
                cornerRadius: 10,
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
            contentStack.addArrangedSubview(makeCalloutCard(symbol: "lightbulb.fill", text: mbtiTip, accent: GoutouTheme.warning))
        }
    }

    // MARK: - 苹果风卡片组件库

    private func makeElevatedCard(cornerRadius: CGFloat = 12) -> UIView {
        let card = UIView()
        card.backgroundColor = GoutouTheme.card
        card.layer.cornerRadius = cornerRadius
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.5
        card.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.22).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.05
        card.layer.shadowRadius = 4
        card.layer.shadowOffset = CGSize(width: 0, height: 1)
        return card
    }

    private func makeCompactMetaStrip(left: String, right: String) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 6

        let l = UILabel()
        l.text = left
        l.font = .systemFont(ofSize: 11.5, weight: .semibold)
        l.textColor = GoutouTheme.secondary

        let r = UILabel()
        r.text = right
        r.font = .systemFont(ofSize: 11, weight: .regular)
        r.textColor = GoutouTheme.secondary.withAlphaComponent(0.8)
        r.textAlignment = .right
        r.setContentHuggingPriority(.required, for: .horizontal)

        row.addArrangedSubview(l)
        row.addArrangedSubview(r)
        return row
    }

    private func makeActionChip(title: String, primary: Bool, symbol: String?, height: CGFloat = 36, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.titleLabel?.minimumScaleFactor = 0.84
        if let symbol {
            btn.setImage(
                UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)),
                for: .normal
            )
            btn.imageEdgeInsets = UIEdgeInsets(top: 0, left: -3, bottom: 0, right: 3)
            btn.tintColor = primary ? .white : GoutouTheme.brand
        }
        btn.applyStyle(
            background: primary ? GoutouTheme.brand : GoutouTheme.card,
            cornerRadius: 11,
            foreground: primary ? .white : GoutouTheme.text
        )
        if !primary {
            btn.layer.borderWidth = 0.5
            btn.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.24).cgColor
        }
        btn.heightAnchor.constraint(equalToConstant: height).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeCalloutCard(symbol: String, text: String, accent: UIColor) -> UIView {
        let card = UIView()
        card.backgroundColor = accent.withAlphaComponent(0.11)
        card.layer.cornerRadius = 10
        card.layer.cornerCurve = .continuous

        let stripe = UIView()
        stripe.backgroundColor = accent
        stripe.layer.cornerRadius = 1.5
        stripe.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        ))
        icon.tintColor = accent
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = GoutouTheme.text
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(stripe)
        card.addSubview(icon)
        card.addSubview(label)
        NSLayoutConstraint.activate([
            stripe.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 6),
            stripe.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
            stripe.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7),
            stripe.widthAnchor.constraint(equalToConstant: 3),

            icon.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 7),
            icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: 15),
            icon.heightAnchor.constraint(equalToConstant: 15),

            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -9),
        ])
        return card
    }

    private func makeEmptyCard(symbol: String, title: String, subtitle: String) -> UIView {
        let card = makeElevatedCard(cornerRadius: 13)
        let icon = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        ))
        icon.tintColor = GoutouTheme.brand
        icon.translatesAutoresizingMaskIntoConstraints = false

        let tLabel = UILabel()
        tLabel.text = title
        tLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        tLabel.textColor = GoutouTheme.text

        let sLabel = UILabel()
        sLabel.text = subtitle
        sLabel.font = .systemFont(ofSize: 12)
        sLabel.textColor = GoutouTheme.secondary
        sLabel.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [tLabel, sLabel])
        textStack.axis = .vertical
        textStack.spacing = 3
        textStack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(icon)
        card.addSubview(textStack)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),

            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            textStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 11),
            textStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -11),
        ])
        return card
    }

    private func makeInfoGroupCard(rows: [(String, String)]) -> UIView {
        let card = makeElevatedCard(cornerRadius: 12)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        for (index, item) in rows.enumerated() {
            if index > 0 {
                let divider = UIView()
                divider.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.18)
                divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                stack.addArrangedSubview(divider)
            }
            let rowBox = UIStackView()
            rowBox.axis = .vertical
            rowBox.spacing = 2

            let kLabel = UILabel()
            kLabel.text = item.0
            kLabel.font = .systemFont(ofSize: 10.5, weight: .bold)
            kLabel.textColor = GoutouTheme.brand

            let vLabel = UILabel()
            vLabel.text = item.1
            vLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
            vLabel.textColor = GoutouTheme.text
            vLabel.numberOfLines = 0

            rowBox.addArrangedSubview(kLabel)
            rowBox.addArrangedSubview(vLabel)
            stack.addArrangedSubview(rowBox)
        }

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
        ])
        return card
    }

    private func makeTappableCalloutCard(symbol: String, text: String, accent: UIColor, action: Selector) -> UIView {
        let btn = NineKeyButton(type: .system)
        btn.applyStyle(background: accent.withAlphaComponent(0.11), cornerRadius: 10)
        btn.addTarget(self, action: action, for: .touchUpInside)

        let stripe = UIView()
        stripe.backgroundColor = accent
        stripe.layer.cornerRadius = 1.5
        stripe.isUserInteractionEnabled = false
        stripe.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        ))
        icon.tintColor = accent
        icon.contentMode = .scaleAspectFit
        icon.isUserInteractionEnabled = false
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = GoutouTheme.text
        label.numberOfLines = 0
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false

        let chevron = UIImageView(image: UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        ))
        chevron.tintColor = accent.withAlphaComponent(0.75)
        chevron.isUserInteractionEnabled = false
        chevron.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(stripe)
        btn.addSubview(icon)
        btn.addSubview(label)
        btn.addSubview(chevron)
        NSLayoutConstraint.activate([
            stripe.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 6),
            stripe.topAnchor.constraint(equalTo: btn.topAnchor, constant: 7),
            stripe.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -7),
            stripe.widthAnchor.constraint(equalToConstant: 3),

            icon.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 7),
            icon.topAnchor.constraint(equalTo: btn.topAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: 15),
            icon.heightAnchor.constraint(equalToConstant: 15),

            chevron.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -8),
            chevron.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),

            label.topAnchor.constraint(equalTo: btn.topAnchor, constant: 7),
            label.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -7),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -6),
        ])
        return btn
    }

    private func makeReplyCard(
        badge: String,
        text: String,
        rawPayload: String? = nil,
        footnote: String? = nil,
        accent: UIColor = GoutouTheme.brand,
        replaceDraft: Bool,
        isSmartBurst: Bool,
        showPreviewAction: Bool = false
    ) -> UIView {
        let btn = NineKeyButton(type: .system)
        btn.payload = rawPayload ?? text
        btn.tag = isSmartBurst ? 2 : (replaceDraft ? 1 : 0)
        btn.applyStyle(background: GoutouTheme.card, cornerRadius: 12)
        btn.layer.borderWidth = 0.5
        btn.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.22).cgColor
        btn.layer.shadowColor = UIColor.black.cgColor
        btn.layer.shadowOpacity = 0.04
        btn.layer.shadowRadius = 3
        btn.layer.shadowOffset = CGSize(width: 0, height: 1)
        btn.accessibilityLabel = "\(badge)，\(text)"
        btn.accessibilityHint = replaceDraft ? "替换草稿" : "填入输入框"
        btn.addTarget(self, action: #selector(didTapReplyCard(_:)), for: .touchUpInside)

        let stripe = UIView()
        stripe.backgroundColor = accent
        stripe.layer.cornerRadius = 1.75
        stripe.isUserInteractionEnabled = false
        stripe.translatesAutoresizingMaskIntoConstraints = false

        let badgeLabel = UILabel()
        badgeLabel.numberOfLines = 2
        badgeLabel.text = badge
        badgeLabel.font = .systemFont(ofSize: 10.5, weight: .bold)
        badgeLabel.textColor = accent
        badgeLabel.isUserInteractionEnabled = false
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        let sendIcon = UIImageView(image: UIImage(
            systemName: replaceDraft ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.up.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        ))
        sendIcon.tintColor = accent.withAlphaComponent(0.78)
        sendIcon.isUserInteractionEnabled = false
        sendIcon.translatesAutoresizingMaskIntoConstraints = false

        let bodyLabel = UILabel()
        bodyLabel.text = text
        bodyLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        bodyLabel.textColor = GoutouTheme.text
        bodyLabel.numberOfLines = 0
        bodyLabel.isUserInteractionEnabled = false
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(stripe)
        btn.addSubview(badgeLabel)
        btn.addSubview(sendIcon)
        btn.addSubview(bodyLabel)

        var constraints: [NSLayoutConstraint] = [
            stripe.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 7),
            stripe.topAnchor.constraint(equalTo: btn.topAnchor, constant: 8),
            stripe.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -8),
            stripe.widthAnchor.constraint(equalToConstant: 3.5),

            sendIcon.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -10),
            sendIcon.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            sendIcon.widthAnchor.constraint(equalToConstant: 18),
            sendIcon.heightAnchor.constraint(equalToConstant: 18),

            badgeLabel.topAnchor.constraint(equalTo: btn.topAnchor, constant: 7),
            badgeLabel.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 8),

            bodyLabel.topAnchor.constraint(equalTo: badgeLabel.bottomAnchor, constant: 3),
            bodyLabel.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 8),
            bodyLabel.trailingAnchor.constraint(equalTo: sendIcon.leadingAnchor, constant: -8),
        ]

        if showPreviewAction {
            let previewBtn = NineKeyButton(type: .system)
            previewBtn.setTitle("⚔️预演", for: .normal)
            previewBtn.titleLabel?.font = .systemFont(ofSize: 10, weight: .bold)
            previewBtn.contentEdgeInsets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)
            previewBtn.payload = "preview::" + (rawPayload ?? text)
            previewBtn.applyStyle(
                background: UIColor(goutouHex: 0x6366F1).withAlphaComponent(0.13),
                cornerRadius: 7,
                foreground: UIColor(goutouHex: 0x6366F1)
            )
            previewBtn.accessibilityLabel = "预演对方看到这句怎么回"
            previewBtn.addTarget(self, action: #selector(didTapPreviewTwoSteps(_:)), for: .touchUpInside)
            previewBtn.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(previewBtn)
            constraints.append(contentsOf: [
                previewBtn.topAnchor.constraint(equalTo: btn.topAnchor, constant: 6),
                previewBtn.trailingAnchor.constraint(equalTo: sendIcon.leadingAnchor, constant: -6),
                badgeLabel.trailingAnchor.constraint(lessThanOrEqualTo: previewBtn.leadingAnchor, constant: -6),
            ])
        } else {
            constraints.append(badgeLabel.trailingAnchor.constraint(lessThanOrEqualTo: sendIcon.leadingAnchor, constant: -6))
        }

        if let footnote, !footnote.isEmpty {
            let footLabel = UILabel()
            footLabel.text = footnote
            footLabel.font = .systemFont(ofSize: 11, weight: .regular)
            footLabel.textColor = GoutouTheme.secondary
            footLabel.numberOfLines = 2
            footLabel.isUserInteractionEnabled = false
            footLabel.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(footLabel)
            constraints.append(contentsOf: [
                footLabel.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 3),
                footLabel.leadingAnchor.constraint(equalTo: stripe.trailingAnchor, constant: 8),
                footLabel.trailingAnchor.constraint(equalTo: sendIcon.leadingAnchor, constant: -8),
                footLabel.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -8),
            ])
        } else {
            constraints.append(bodyLabel.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -8))
        }

        NSLayoutConstraint.activate(constraints)
        return btn
    }

    // MARK: - Actions

    @objc private func didTapTab(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        if let tab = Tab(rawValue: sender.tag) {
            selectTab(tab)
        }
    }

    @objc private func didTapJumpToPlaybook() {
        GoutouHaptics.light()
        selectTab(.playbook)
    }

    @objc private func didTapJumpToAskAgent() {
        GoutouHaptics.light()
        selectTab(.askAgent)
    }

    @objc private func didTapOpenPrivateGoalInput() {
        GoutouHaptics.medium()
        onAction?(.openPrivateGoalInput)
    }

    @objc private func didTapGoalAction(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload, let action = GTGoalAction(rawValue: raw) else { return }
        onAction?(.performGoalAction(action))
    }

    @objc private func didTapConfirmPendingGoalIdentity() {
        GoutouHaptics.medium()
        onAction?(.confirmPendingGoalIdentity)
    }

    @objc private func didTapDismissPendingGoalIdentity() {
        GoutouHaptics.light()
        onAction?(.dismissPendingGoalIdentity)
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

    @objc private func didTapAdversarialSimulation() {
        GoutouHaptics.medium()
        onAction?(.runAdversarialSimulation)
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

    @objc private func didTapGoalMode(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload, let mode = GoutouGoalMode(rawValue: raw) else { return }
        onAction?(.selectGoalMode(mode))
    }

    @objc private func didTapVibeSteer(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload, let steer = GoutouVibeSteer(rawValue: raw) else { return }
        onAction?(.steerVibe(steer))
    }

    @objc private func didTapPreviewTwoSteps(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload, !raw.isEmpty else { return }
        let candidate = raw.hasPrefix("preview::") ? String(raw.dropFirst("preview::".count)) : raw
        guard !candidate.isEmpty else { return }
        onAction?(.previewTwoSteps(candidate: candidate))
    }

    @objc private func didTapPinFirstReply(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload, !raw.isEmpty else { return }
        let text = raw.hasPrefix("pin::") ? String(raw.dropFirst("pin::".count)) : raw
        guard !text.isEmpty else { return }
        onAction?(.pinPendingCapsule(text: text, minutes: 20))
    }

    @objc private func didTapClearPendingCapsule() {
        GoutouHaptics.light()
        onAction?(.clearPendingCapsule)
    }

    @objc private func didTapGhostContinue() {
        GoutouHaptics.medium()
        onAction?(.ghostContinueDraft)
    }

    @objc private func didTapTransformIntent() {
        GoutouHaptics.medium()
        onAction?(.transformIntentDraft)
    }

    @objc private func didTapOpenPrivateAgentInput() {
        GoutouHaptics.medium()
        onAction?(.openPrivateAgentInput)
    }

    @objc private func didTapQuickAskAgent(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let q = sender.payload, !q.isEmpty else { return }
        if q == "__DYNAMIC_SWARM__" {
            onAction?(.runDynamicSwarm)
            return
        }
        if q == "__DEEP_DREAM__" {
            onAction?(.runDeepDream)
            return
        }
        if q == "__SPOKEN_TRANSFORM__" {
            onAction?(.runSpokenIntentTransform)
            return
        }
        if q == "__PARALLEL_DEBATE__" {
            onAction?(.runParallelExpertDebate)
            return
        }
        if q == "__COMPACT_DOSSIER__" {
            onAction?(.compactActiveDossier)
            return
        }
        if q == "__TWIN_STRESS_DRAFT__" {
            onAction?(.runTwinStressTestOnDraft)
            return
        }
        onAction?(.askKeyboardAgent(q))
    }

    @objc private func didTapUndoLastDossierPatch() {
        GoutouHaptics.medium()
        onAction?(.undoLastDossierPatch)
    }

    @objc private func didTapCompleteOpenLoop(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let raw = sender.payload, let id = UUID(uuidString: raw) else { return }
        onAction?(.completeOpenLoop(id))
    }

    @objc private func didTapUseOpenLoopLine(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let raw = sender.payload else { return }
        let parts = raw.components(separatedBy: "||")
        guard parts.count >= 2, let id = UUID(uuidString: parts[0]) else { return }
        let text = parts.dropFirst().joined(separator: "||")
        guard !text.isEmpty else { return }
        onAction?(.useOpenLoopLine(id: id, text: text))
    }

    private func makeSelfReflectionCard(_ reflection: GTSelfReflectionAlert) -> UIView {
        let accent = UIColor(goutouHex: 0xF59E0B)
        let card = makeElevatedCard(cornerRadius: 13)
        card.layer.borderColor = accent.withAlphaComponent(0.45).cgColor
        card.layer.borderWidth = 0.9

        let titleLabel = UILabel()
        let countSuffix = reflection.retractedCount > 0 ? "（已收回 \(reflection.retractedCount) 条旧建议）" : ""
        titleLabel.text = "🪞 军师自省纠偏\(countSuffix)"
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .bold)
        titleLabel.textColor = accent
        titleLabel.numberOfLines = 0

        let reasonLabel = UILabel()
        reasonLabel.text = "\(reflection.reason)\n建议：\(reflection.adjustmentHint)"
        reasonLabel.font = .systemFont(ofSize: 12, weight: .regular)
        reasonLabel.textColor = GoutouTheme.text
        reasonLabel.numberOfLines = 0

        let ackBtn = makeActionChip(
            title: "采纳纠偏 · 切回自然暖口吻",
            primary: true,
            symbol: "checkmark.circle.fill",
            height: 30,
            action: #selector(didTapAcknowledgeReflection)
        )
        ackBtn.accessibilityLabel = "采纳军师自省纠偏"

        let stack = UIStackView(arrangedSubviews: [titleLabel, reasonLabel, ackBtn])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
        ])
        return card
    }

    private func addThirdWayCards(_ thirdWay: GTThirdWayCard) {
        var rows: [(String, String)] = [
            ("🧩 \(thirdWay.headline)", thirdWay.keepHardSummary),
        ]
        if let relax = thirdWay.relaxSoftSummary, !relax.isEmpty {
            rows.append(("↔️ 只松开软偏好", relax))
        }
        if thirdWay.stopAndHold && !thirdWay.singleQuestion.isEmpty {
            rows.append(("🛑 边界建议", thirdWay.singleQuestion))
        }
        contentStack.addArrangedSubview(makeInfoGroupCard(rows: rows))
        if !thirdWay.stopAndHold && !thirdWay.singleQuestion.isEmpty {
            contentStack.addArrangedSubview(makeReplyCard(
                badge: "🧩 第三条路破局单问 · 点此直接填入",
                text: thirdWay.singleQuestion,
                accent: UIColor(goutouHex: 0x0EA5E9),
                replaceDraft: false,
                isSmartBurst: false
            ))
        }
    }

    @objc private func didTapAcknowledgeReflection() {
        GoutouHaptics.medium()
        onAction?(.acknowledgeSelfReflection)
    }

    @objc private func didTapSharedMemoryHook(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let hook = sender.payload, !hook.isEmpty else { return }
        onAction?(.useSharedMemoryHook(hook))
    }

    @objc private func didTapPromoteReActGoal(_ sender: NineKeyButton) {
        GoutouHaptics.medium()
        guard let goal = sender.payload, !goal.isEmpty else { return }
        onAction?(.promoteReActGoal(goal))
    }

    private func makeTastePromotionCard(_ promo: GTPendingTastePromotion) -> UIView {
        let accent = GoutouTheme.brand
        let card = makeElevatedCard(cornerRadius: 13)
        card.layer.borderColor = accent.withAlphaComponent(0.45).cgColor
        card.layer.borderWidth = 0.9

        let titleLabel = UILabel()
        titleLabel.text = "✨ 常改「\(promo.chipTitle)」· 是否记为长期习惯？"
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .bold)
        titleLabel.textColor = accent
        titleLabel.numberOfLines = 0

        let detailLabel = UILabel()
        detailLabel.text = "规则：\(promo.ruleText)"
        detailLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        detailLabel.textColor = GoutouTheme.secondary
        detailLabel.numberOfLines = 0

        let confirmBtn = makeActionChip(
            title: "设为长期习惯",
            primary: true,
            symbol: "checkmark.circle.fill",
            height: 28,
            action: #selector(didTapConfirmTastePromotion)
        )
        confirmBtn.accessibilityLabel = "设为长期习惯"

        let dismissBtn = makeActionChip(
            title: "仅本轮",
            primary: false,
            symbol: "xmark",
            height: 28,
            action: #selector(didTapDismissTastePromotion)
        )
        dismissBtn.accessibilityLabel = "仅本轮生效"

        let btnRow = UIStackView(arrangedSubviews: [confirmBtn, dismissBtn])
        btnRow.axis = .horizontal
        btnRow.spacing = 8
        btnRow.distribution = .fillEqually

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, btnRow])
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11),
        ])
        return card
    }

    @objc private func didTapConfirmTastePromotion() {
        GoutouHaptics.medium()
        onAction?(.confirmTastePromotion)
    }

    @objc private func didTapDismissTastePromotion() {
        GoutouHaptics.light()
        onAction?(.dismissTastePromotion)
    }

    @objc private func didTapClearAgentChat() {
        GoutouHaptics.light()
        onAction?(.clearKeyboardAgentChat)
    }

    @objc private func didTapToggleRadar() {
        guard let snap = latestSnapshot else { return }
        GoutouHaptics.light()
        radarExpanded.toggle()
        rebuildBody(snap)
    }

    @objc private func didTapToggleMoreQuickAsks() {
        guard let snap = latestSnapshot else { return }
        GoutouHaptics.light()
        showAllQuickAsks.toggle()
        rebuildBody(snap)
    }

    private func makeExpandableRadarCard(lines: [String], accent: UIColor, expanded: Bool) -> UIView {
        let btn = NineKeyButton(type: .system)
        btn.applyStyle(background: accent.withAlphaComponent(0.11), cornerRadius: 11, foreground: accent)
        btn.layer.borderWidth = 0.6
        btn.layer.borderColor = accent.withAlphaComponent(0.28).cgColor
        btn.addTarget(self, action: #selector(didTapToggleRadar), for: .touchUpInside)

        let label = UILabel()
        label.text = expanded ? lines.joined(separator: "\n") : lines.joined(separator: "  ·  ")
        label.font = .systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = GoutouTheme.text
        label.numberOfLines = expanded ? 0 : 1
        label.lineBreakMode = .byTruncatingTail
        label.isUserInteractionEnabled = false
        label.translatesAutoresizingMaskIntoConstraints = false

        let chevron = UILabel()
        chevron.text = expanded ? "收起 ▴" : "详情 ▾"
        chevron.font = .systemFont(ofSize: 10.5, weight: .bold)
        chevron.textColor = accent
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        chevron.isUserInteractionEnabled = false
        chevron.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(label)
        btn.addSubview(chevron)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: btn.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: btn.bottomAnchor, constant: -6),

            chevron.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -10),
            chevron.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
        ])
        return btn
    }

    /// v5.0.14：PC 微信无感伴侣活跃联系人快切条（连通私有大脑即显示，支持 1+ 联系人与一键 ↻ 实时刷新）。
    private func makeLiveContactSwitcherBar(_ snap: GoutouDeluxeSnapshot) -> UIView {
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)

        let badge = UILabel()
        badge.text = "📡 实聊"
        badge.font = .systemFont(ofSize: 10.5, weight: .bold)
        badge.textColor = GoutouTheme.brand
        badge.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(badge)

        if snap.liveContacts.isEmpty {
            let syncBtn = NineKeyButton(type: .system)
            syncBtn.setTitle("↻ 同步 PC 微信", for: .normal)
            syncBtn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
            syncBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            syncBtn.applyStyle(
                background: GoutouTheme.brand.withAlphaComponent(0.14),
                cornerRadius: 13,
                foreground: GoutouTheme.brand
            )
            syncBtn.layer.borderWidth = 0.7
            syncBtn.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.4).cgColor
            syncBtn.addTarget(self, action: #selector(didTapRefreshLiveInbox), for: .touchUpInside)
            row.addArrangedSubview(syncBtn)
        } else {
            for contact in snap.liveContacts.prefix(6) {
                let isCurrent = contact.contactName == snap.personName
                let btn = NineKeyButton(type: .system)
                var title = isCurrent ? "🟢 \(contact.contactName)" : contact.contactName
                if contact.unreadCount > 0 {
                    title += "(\(contact.unreadCount))"
                }
                btn.setTitle(title, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: isCurrent ? .bold : .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
                btn.applyStyle(
                    background: isCurrent ? GoutouTheme.brand.withAlphaComponent(0.18) : GoutouTheme.panelControl,
                    cornerRadius: 13,
                    foreground: isCurrent ? GoutouTheme.brand : GoutouTheme.text
                )
                btn.layer.borderWidth = isCurrent ? 0.9 : 0.5
                btn.layer.borderColor = (isCurrent ? GoutouTheme.brand : GoutouTheme.divider).withAlphaComponent(0.45).cgColor
                btn.accessibilityIdentifier = contact.contactName
                btn.addTarget(self, action: #selector(didTapLiveContactChip(_:)), for: .touchUpInside)
                row.addArrangedSubview(btn)
            }

            let refreshBtn = NineKeyButton(type: .system)
            refreshBtn.setTitle("↻", for: .normal)
            refreshBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
            refreshBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            refreshBtn.applyStyle(
                background: GoutouTheme.panelControl,
                cornerRadius: 13,
                foreground: GoutouTheme.secondary
            )
            refreshBtn.layer.borderWidth = 0.5
            refreshBtn.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.45).cgColor
            refreshBtn.addTarget(self, action: #selector(didTapRefreshLiveInbox), for: .touchUpInside)
            row.addArrangedSubview(refreshBtn)
        }

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        return scroll
    }

    @objc private func didTapLiveContactChip(_ sender: NineKeyButton) {
        guard let name = sender.accessibilityIdentifier, !name.isEmpty else { return }
        GoutouHaptics.light()
        onAction?(.switchLiveContact(name))
    }

    @objc private func didTapRefreshLiveInbox() {
        GoutouHaptics.light()
        onAction?(.refreshLiveInbox)
    }
}
