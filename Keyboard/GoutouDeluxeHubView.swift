import SwiftUI
import UIKit

/// 键盘内「✨ 狗头军师 · 终极豪华工作台」（v4.0.2）：
/// 1. ⚡ 策略下一句：亲密度 0°–100° 滑块 + 43 篇 Skill 挂载 + Tone DNA 口癖状态 + 黄金发送时机 + 真人短句连发开关 + 6 维风格回复 + 3 种后续预演 + 记忆锚点提醒
/// 2. ✨ 防翻车体检 & 润色大师：实时本地扫描「舔狗度 / 情绪上头 / AI书面味 / 踩中 TA 记忆雷区」+ 16 组精细微人设一键排雷改写
/// 3. 📖 离线锦囊 & 破冰话题：8 大 43 篇离线锦囊 + 基于当前联系人本地记忆生成的「冷场救命专属话题」
/// 4. 👤 档案 & MBTI & 口癖：对象速切 + 16 型 MBTI 攻防 + 剪贴板一键记人 + Tone DNA 语料成熟度实时查看
struct GoutouDeluxeSnapshot {
    var personName: String
    var profiles: [GoutouPersonProfile]
    var activeProfileID: UUID
    var defaultTone: String
    var activeMicroPersona: String
    var activeTargetMBTI: String
    var intimacyLevel: Int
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
    case setIntimacy(Int)
    case toggleMultiBubble
    case toggleToneDNA
    case selectProfile(UUID)
    case saveClipboardToMemory
    case setDefaultTone(String)
    case setTargetMBTI(String)
}

final class GoutouDeluxeHubView: UIView {

    enum Tab: Int, CaseIterable {
        case playbook = 0
        case strategy = 1
        case rewrite = 2
        case tactics = 3
        case profile = 4

        var title: String {
            switch self {
            case .playbook: return "💘战略"
            case .strategy: return "⚡下句"
            case .rewrite: return "🛡️体检"
            case .tactics: return "📖锦囊"
            case .profile: return "👤档案"
            }
        }
    }

    var onAction: ((GoutouDeluxeAction) -> Void)?

    private var activeTab: Tab = .playbook
    private var selectedDeckIndex = 0
    private var latestSnapshot: GoutouDeluxeSnapshot?

    private let headerBar = UIView()
    private let tabStack = UIStackView()
    private var tabButtons: [NineKeyButton] = []
    private let closeButton = NineKeyButton(type: .system)
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private weak var intimacyLabelRef: UILabel?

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
        tabStack.spacing = 3
        tabStack.distribution = .fillEqually
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        for tab in Tab.allCases {
            let btn = NineKeyButton(type: .system)
            btn.setTitle(tab.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.78
            btn.titleLabel?.lineBreakMode = .byClipping
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)
            btn.tag = tab.rawValue
            btn.addTarget(self, action: #selector(didTapTab(_:)), for: .touchUpInside)
            tabButtons.append(btn)
            tabStack.addArrangedSubview(btn)
        }

        closeButton.setTitle("✕", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        closeButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 11)
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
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
        intimacyLabelRef = nil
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
        scrollView.setContentOffset(.zero, animated: false)
    }

    // MARK: - Tab 0: 💘 顶级恋爱高手全周期推进战略 + 实时 AI 亲密度 + 女生情报探测 + 及时止损判决

    private func buildPlaybookTab(_ snap: GoutouDeluxeSnapshot) {
        let pb = snap.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
            personName: snap.personName,
            memories: [],
            warmthScore: snap.intimacyLevel
        )

        // 顶部一键 AI 战略推演按钮行
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.spacing = 6
        topRow.distribution = .fillEqually
        let aiBtn = makeActionChip(
            title: snap.isLoading ? "AI 深度推演中…" : "🧠 AI 重算亲密度与战略",
            primary: true,
            action: #selector(didTapPlaybookAI)
        )
        aiBtn.isEnabled = !snap.isLoading
        topRow.addArrangedSubview(aiBtn)
        if snap.shortcutScanEnabled, let shortcutURL = KeyboardSwiftUILinkHost.shortcutURL(named: snap.shortcutScanName) {
            let linkChip = KeyboardSwiftUILinkHost()
            linkChip.heightAnchor.constraint(equalToConstant: 30).isActive = true
            let bgColor = Color(GoutouTheme.card)
            let fgColor = Color(GoutouTheme.text)
            linkChip.configure(url: shortcutURL, signature: "hub_scan_\(GoutouTheme.activeSkin.rawValue)") {
                Text("⚡ 一键无感识屏")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(fgColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(bgColor)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            topRow.addArrangedSubview(linkChip)
        } else {
            let scanBtn = makeActionChip(
                title: "⚡ 识屏/出下句",
                primary: false,
                action: #selector(didTapScanOrAnalyze)
            )
            topRow.addArrangedSubview(scanBtn)
        }
        contentStack.addArrangedSubview(topRow)

        // 1. 🚨 及时止损红/橙/黄牌警报卡（若触发，直接置顶保护用户绝不当舔狗！）
        if pb.stopLoss.level >= 1 {
            let alertColor: UIColor = pb.stopLoss.level >= 3 ? .systemRed : (pb.stopLoss.level == 2 ? .systemOrange : GoutouTheme.warning)
            let slCard = UIView()
            slCard.backgroundColor = alertColor.withAlphaComponent(0.16)
            slCard.layer.cornerRadius = 11
            slCard.layer.cornerCurve = .continuous

            let sv = UIStackView()
            sv.axis = .vertical
            sv.spacing = 4
            sv.translatesAutoresizingMaskIntoConstraints = false
            slCard.addSubview(sv)

            let head = UILabel()
            head.text = "🚨 及时止损判决：\(pb.stopLoss.badge)"
            head.font = .systemFont(ofSize: 12.5, weight: .bold)
            head.textColor = alertColor
            sv.addArrangedSubview(head)

            let reason = UILabel()
            reason.text = "真相：\(pb.stopLoss.reason)"
            reason.font = .systemFont(ofSize: 11.5, weight: .semibold)
            reason.textColor = GoutouTheme.text
            reason.numberOfLines = 3
            sv.addArrangedSubview(reason)

            if !pb.stopLoss.evidence.isEmpty {
                let ev = UILabel()
                ev.text = "信号依据：\(pb.stopLoss.evidence)"
                ev.font = .systemFont(ofSize: 11)
                ev.textColor = GoutouTheme.secondary
                ev.numberOfLines = 2
                sv.addArrangedSubview(ev)
            }

            if !pb.stopLoss.action.isEmpty {
                let act = UILabel()
                act.text = "立刻行动：\(pb.stopLoss.action)"
                act.font = .systemFont(ofSize: 11.5, weight: .semibold)
                act.textColor = alertColor
                act.numberOfLines = 2
                sv.addArrangedSubview(act)
            }

            NSLayoutConstraint.activate([
                sv.topAnchor.constraint(equalTo: slCard.topAnchor, constant: 8),
                sv.bottomAnchor.constraint(equalTo: slCard.bottomAnchor, constant: -8),
                sv.leadingAnchor.constraint(equalTo: slCard.leadingAnchor, constant: 10),
                sv.trailingAnchor.constraint(equalTo: slCard.trailingAnchor, constant: -10),
            ])
            contentStack.addArrangedSubview(slCard)

            if !pb.stopLoss.gracefulExitLine.isEmpty {
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: "🛡️ 体面抽离 / 亮底线（点一下直接上屏）",
                    text: pb.stopLoss.gracefulExitLine,
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        }

        // 2. 实时 AI 亲密度 & 6 阶段恋爱推进路线图
        let stageCard = UIView()
        stageCard.backgroundColor = GoutouTheme.card
        stageCard.layer.cornerRadius = 11
        stageCard.layer.cornerCurve = .continuous

        let stv = UIStackView()
        stv.axis = .vertical
        stv.spacing = 6
        stv.translatesAutoresizingMaskIntoConstraints = false
        stageCard.addSubview(stv)

        let titleRow = UIStackView()
        titleRow.axis = .horizontal
        let nameLbl = UILabel()
        nameLbl.text = "\(pb.stage.emoji) \(pb.personName) · 亲密度 \(pb.intimacyScore)°"
        nameLbl.font = .systemFont(ofSize: 13, weight: .bold)
        nameLbl.textColor = GoutouTheme.text
        let srcLbl = UILabel()
        srcLbl.text = pb.isFromLLM ? "🧠 AI实时推算" : "点上方AI深算"
        srcLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        srcLbl.textColor = pb.isFromLLM ? GoutouTheme.brand : GoutouTheme.secondary
        titleRow.addArrangedSubview(nameLbl)
        titleRow.addArrangedSubview(UIView())
        titleRow.addArrangedSubview(srcLbl)
        stv.addArrangedSubview(titleRow)

        // 6 阶段紧凑胶囊进度条（S1破冰 → S6确认）
        let ladder = UIStackView()
        ladder.axis = .horizontal
        ladder.spacing = 3
        ladder.distribution = .fillEqually
        for st in GoutouLoveStage.allCases {
            let pill = UILabel()
            pill.text = st.shortName
            pill.textAlignment = .center
            pill.font = .systemFont(ofSize: 10, weight: st == pb.stage ? .bold : .medium)
            pill.layer.cornerRadius = 6
            pill.clipsToBounds = true
            if st == pb.stage {
                pill.backgroundColor = GoutouTheme.brand
                pill.textColor = .white
            } else if st.stepIndex < pb.stage.stepIndex {
                pill.backgroundColor = GoutouTheme.brand.withAlphaComponent(0.22)
                pill.textColor = GoutouTheme.brand
            } else {
                pill.backgroundColor = GoutouTheme.panelControl
                pill.textColor = GoutouTheme.secondary
            }
            pill.heightAnchor.constraint(equalToConstant: 20).isActive = true
            ladder.addArrangedSubview(pill)
        }
        stv.addArrangedSubview(ladder)

        let goalLbl = UILabel()
        goalLbl.text = "🎯 本阶目标：\(pb.stageGoal)"
        goalLbl.font = .systemFont(ofSize: 11.5, weight: .semibold)
        goalLbl.textColor = GoutouTheme.text
        goalLbl.numberOfLines = 2
        stv.addArrangedSubview(goalLbl)

        let mileLbl = UILabel()
        mileLbl.text = "🪜 下步晋级：\(pb.nextMilestone)"
        mileLbl.font = .systemFont(ofSize: 11)
        mileLbl.textColor = GoutouTheme.brand
        mileLbl.numberOfLines = 2
        stv.addArrangedSubview(mileLbl)

        let confLbl = UILabel()
        confLbl.text = "💍 确认关系窗：\(pb.confessionReadiness)"
        confLbl.font = .systemFont(ofSize: 11)
        confLbl.textColor = GoutouTheme.secondary
        confLbl.numberOfLines = 2
        stv.addArrangedSubview(confLbl)

        NSLayoutConstraint.activate([
            stv.topAnchor.constraint(equalTo: stageCard.topAnchor, constant: 8),
            stv.bottomAnchor.constraint(equalTo: stageCard.bottomAnchor, constant: -8),
            stv.leadingAnchor.constraint(equalTo: stageCard.leadingAnchor, constant: 10),
            stv.trailingAnchor.constraint(equalTo: stageCard.trailingAnchor, constant: -10),
        ])
        contentStack.addArrangedSubview(stageCard)

        // 3. 🧠 本轮顶级高手战略打法 + 必做 / 禁忌
        let planCard = UIView()
        planCard.backgroundColor = GoutouTheme.card
        planCard.layer.cornerRadius = 11
        planCard.layer.cornerCurve = .continuous

        let pv = UIStackView()
        pv.axis = .vertical
        pv.spacing = 4
        pv.translatesAutoresizingMaskIntoConstraints = false
        planCard.addSubview(pv)

        let pHead = UILabel()
        pHead.text = "♟️ 顶级军师本轮打法思路"
        pHead.font = .systemFont(ofSize: 11.5, weight: .bold)
        pHead.textColor = GoutouTheme.brand
        pv.addArrangedSubview(pHead)

        let pBody = UILabel()
        pBody.text = pb.strategyBrief
        pBody.font = .systemFont(ofSize: 12)
        pBody.textColor = GoutouTheme.text
        pBody.numberOfLines = 4
        pv.addArrangedSubview(pBody)

        for item in pb.mustDo.prefix(2) {
            let l = UILabel()
            l.text = "✅ 必做：\(item)"
            l.font = .systemFont(ofSize: 11)
            l.textColor = UIColor(red: 0.03, green: 0.65, blue: 0.34, alpha: 1)
            l.numberOfLines = 2
            pv.addArrangedSubview(l)
        }
        for item in pb.mustAvoid.prefix(2) {
            let l = UILabel()
            l.text = "🚫 禁忌：\(item)"
            l.font = .systemFont(ofSize: 11)
            l.textColor = .systemRed
            l.numberOfLines = 2
            pv.addArrangedSubview(l)
        }
        NSLayoutConstraint.activate([
            pv.topAnchor.constraint(equalTo: planCard.topAnchor, constant: 8),
            pv.bottomAnchor.constraint(equalTo: planCard.bottomAnchor, constant: -8),
            pv.leadingAnchor.constraint(equalTo: planCard.leadingAnchor, constant: 10),
            pv.trailingAnchor.constraint(equalTo: planCard.trailingAnchor, constant: -10),
        ])
        contentStack.addArrangedSubview(planCard)

        // 4. 🕵️ AI 急需了解的女生详细情报 + 顺嘴自然套话（点一下直发！）
        if !pb.missingIntel.isEmpty {
            let intelHeader = UILabel()
            intelHeader.text = "🕵️ AI 急需补全的女生情报（点自然套话顺嘴了解，绝不查户口）"
            intelHeader.font = .systemFont(ofSize: 11, weight: .bold)
            intelHeader.textColor = GoutouTheme.secondary
            intelHeader.numberOfLines = 2
            contentStack.addArrangedSubview(intelHeader)

            for gap in pb.missingIntel.prefix(3) {
                let badge = "🔍 探知「\(gap.dimension)」· \(gap.whyNeeded)"
                contentStack.addArrangedSubview(makeReplyCard(
                    badge: badge,
                    text: gap.naturalProbe,
                    replaceDraft: false,
                    isSmartBurst: false
                ))
            }
        }
    }

    // MARK: - Tab 1: 策略下一句 + 亲密度滑块 + 短句连发开关 + 发送时机 + 记忆提醒

    private func buildStrategyTab(_ snap: GoutouDeluxeSnapshot) {
        // 顶部主操作行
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

        let burstBtn = makeActionChip(
            title: snap.multiBubbleEnabled ? "💬 连发:开" : "💬 连发:关",
            primary: false,
            action: #selector(didTapToggleMultiBubble)
        )
        if snap.multiBubbleEnabled {
            burstBtn.applyStyle(background: GoutouTheme.candidatePrimary, cornerRadius: 10, foreground: GoutouTheme.candidatePrimaryText)
        }

        let offlineBtn = makeActionChip(
            title: "🎲 离线急救",
            primary: false,
            action: #selector(didTapOfflineFallback)
        )

        actionRow.addArrangedSubview(scanBtn)
        actionRow.addArrangedSubview(burstBtn)
        actionRow.addArrangedSubview(offlineBtn)
        contentStack.addArrangedSubview(actionRow)

        // 🎯 1 秒定战略意图胶囊条（不让 AI 瞎猜你想推进还是想拒绝！）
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

        // ⚖️ 投入天平校准提示（如检测到单向内耗自动提醒减字保框架）
        if let badge = snap.investmentBadge, !badge.isEmpty, badge != "待采集数据" {
            contentStack.addArrangedSubview(makeBannerCard("⚖️ 关系心电段位：\(badge)（已自动校准字数与框架）", accent: GoutouTheme.warning))
        }

        // 亲密度单指滑块 + Tone DNA 徽章
        let sliderCard = UIView()
        sliderCard.backgroundColor = GoutouTheme.card
        sliderCard.layer.cornerRadius = 10
        sliderCard.layer.cornerCurve = .continuous

        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let intLabel = UILabel()
        intLabel.text = "🔥 \(GoutouIntimacyScale.label(for: snap.intimacyLevel))"
        intLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        intLabel.textColor = GoutouTheme.text
        intimacyLabelRef = intLabel

        let dnaChip = NineKeyButton(type: .system)
        dnaChip.setTitle(snap.toneDNAEnabled ? "🧬 口癖:开" : "🧬 口癖:关", for: .normal)
        dnaChip.titleLabel?.font = .systemFont(ofSize: 10.5, weight: .semibold)
        dnaChip.contentEdgeInsets = UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)
        dnaChip.applyStyle(
            background: snap.toneDNAEnabled ? GoutouTheme.candidatePrimary : GoutouTheme.panelControl,
            cornerRadius: 8,
            foreground: snap.toneDNAEnabled ? GoutouTheme.candidatePrimaryText : GoutouTheme.secondary
        )
        dnaChip.addTarget(self, action: #selector(didTapToggleToneDNA), for: .touchUpInside)

        topRow.addArrangedSubview(intLabel)
        topRow.addArrangedSubview(UIView())
        topRow.addArrangedSubview(dnaChip)

        let slider = UISlider()
        slider.minimumValue = 0
        slider.maximumValue = 100
        slider.value = Float(snap.intimacyLevel)
        slider.minimumTrackTintColor = GoutouTheme.brand
        slider.addTarget(self, action: #selector(didSlideIntimacy(_:)), for: .valueChanged)
        slider.addTarget(self, action: #selector(didFinishSlideIntimacy(_:)), for: [.touchUpInside, .touchUpOutside])
        slider.translatesAutoresizingMaskIntoConstraints = false

        sliderCard.addSubview(topRow)
        sliderCard.addSubview(slider)
        NSLayoutConstraint.activate([
            topRow.topAnchor.constraint(equalTo: sliderCard.topAnchor, constant: 6),
            topRow.leadingAnchor.constraint(equalTo: sliderCard.leadingAnchor, constant: 10),
            topRow.trailingAnchor.constraint(equalTo: sliderCard.trailingAnchor, constant: -10),
            slider.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 2),
            slider.leadingAnchor.constraint(equalTo: sliderCard.leadingAnchor, constant: 10),
            slider.trailingAnchor.constraint(equalTo: sliderCard.trailingAnchor, constant: -10),
            slider.bottomAnchor.constraint(equalTo: sliderCard.bottomAnchor, constant: -4),
            slider.heightAnchor.constraint(equalToConstant: 24),
        ])
        contentStack.addArrangedSubview(sliderCard)

        // 今日记忆锚点提醒（如有）
        if let reminder = snap.reminders.first {
            let remBtn = makeReplyCard(
                badge: "💡 \(reminder.badge) · \(reminder.title)（点发自然关心）",
                text: reminder.suggestedOpener,
                replaceDraft: false,
                isSmartBurst: false
            )
            contentStack.addArrangedSubview(remBtn)
        }

        // 命中秘籍 + 黄金发送时机 + 局势洞察
        if !snap.analysisHeadline.isEmpty || !snap.subtext.isEmpty || !snap.matchedGuides.isEmpty || !snap.timingAdvice.isEmpty {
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
                tag.text = "📖 Skill：\(snap.matchedGuides.joined(separator: " · "))"
                tag.font = .systemFont(ofSize: 11, weight: .semibold)
                tag.textColor = GoutouTheme.brand
                inner.addArrangedSubview(tag)
            }
            if !snap.timingAdvice.isEmpty {
                let timing = UILabel()
                timing.text = snap.timingAdvice
                timing.font = .systemFont(ofSize: 11.5, weight: .semibold)
                timing.textColor = GoutouTheme.warning
                timing.numberOfLines = 2
                inner.addArrangedSubview(timing)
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
            empty.text = "复制对方一句话或轻点背面识屏，再点「⚡ 秒算下一句」即可按你的 Tone DNA + 亲密度 + 43 篇秘籍生成真人感回复。"
            empty.font = .systemFont(ofSize: 12)
            empty.textColor = GoutouTheme.secondary
            empty.numberOfLines = 0
            empty.textAlignment = .center
            contentStack.addArrangedSubview(empty)
        } else {
            for (idx, reply) in snap.replies.enumerated() {
                let baseBadge = idx < styleBadges.count ? styleBadges[idx] : "推荐"
                let bubbles = GoutouToneDNA.splitIntoBubbles(reply, enabled: snap.multiBubbleEnabled)
                let badge = bubbles.count >= 2 ? "\(baseBadge) · \(bubbles.count)泡连发" : baseBadge
                let display = bubbles.joined(separator: "  /  ")
                contentStack.addArrangedSubview(makeReplyCard(badge: badge, text: display, rawPayload: reply, replaceDraft: false, isSmartBurst: true))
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

    // MARK: - Tab 2: 发前防翻车体检 + 16 组精细微人设润色大师

    private func buildRewriteGuardTab(_ snap: GoutouDeluxeSnapshot) {
        // 发前防翻车体检报告卡（纯离线 <2ms）
        if let report = snap.preSendReport, !snap.rewriteDraft.isEmpty {
            let guardCard = UIView()
            let accentColor: UIColor = !report.memoryMineHits.isEmpty || report.safetyScore < 65
                ? .systemRed
                : (report.safetyScore < 85 ? GoutouTheme.warning : UIColor(red: 0.03, green: 0.76, blue: 0.38, alpha: 1))
            guardCard.backgroundColor = accentColor.withAlphaComponent(0.13)
            guardCard.layer.cornerRadius = 11
            guardCard.layer.cornerCurve = .continuous

            let v = UIStackView()
            v.axis = .vertical
            v.spacing = 4
            v.translatesAutoresizingMaskIntoConstraints = false
            guardCard.addSubview(v)

            let h = UILabel()
            h.text = report.headline
            h.font = .systemFont(ofSize: 12.5, weight: .bold)
            h.textColor = GoutouTheme.text
            h.numberOfLines = 2
            v.addArrangedSubview(h)

            let metrics = UILabel()
            metrics.text = "讨好度 \(report.simpingIndex)  ·  上头度 \(report.aggressionIndex)  ·  AI味 \(report.aiFlavorIndex)"
            metrics.font = .systemFont(ofSize: 11, weight: .semibold)
            metrics.textColor = GoutouTheme.secondary
            v.addArrangedSubview(metrics)

            for flag in report.flags.prefix(3) {
                let fl = UILabel()
                fl.text = "• [\(flag.badge)] \(flag.reason)"
                fl.font = .systemFont(ofSize: 11.5)
                fl.textColor = GoutouTheme.text
                fl.numberOfLines = 2
                v.addArrangedSubview(fl)
            }

            let t = UILabel()
            t.text = report.timingAdvice
            t.font = .systemFont(ofSize: 11, weight: .medium)
            t.textColor = GoutouTheme.brand
            t.numberOfLines = 2
            v.addArrangedSubview(t)

            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: guardCard.topAnchor, constant: 8),
                v.bottomAnchor.constraint(equalTo: guardCard.bottomAnchor, constant: -8),
                v.leadingAnchor.constraint(equalTo: guardCard.leadingAnchor, constant: 10),
                v.trailingAnchor.constraint(equalTo: guardCard.trailingAnchor, constant: -10),
            ])
            contentStack.addArrangedSubview(guardCard)
        } else {
            contentStack.addArrangedSubview(makeBannerCard(
                "在微信输入框打一句准备发的话，这里 1 毫秒自动做「发前防翻车体检（讨好度/情绪上头/撞上 TA 记忆雷区）」并可一键微人设改写。",
                accent: GoutouTheme.brand
            ))
        }

        // 横向 16 组微人设一键改写胶囊
        let pTitle = UILabel()
        pTitle.text = "选择微人设一键排雷/润色（当前：\(snap.activeMicroPersona)）"
        pTitle.font = .systemFont(ofSize: 11.5, weight: .semibold)
        pTitle.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(pTitle)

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
            contentStack.addArrangedSubview(makeReplyCard(badge: "✨ 替换版 \(idx + 1)", text: item, replaceDraft: true, isSmartBurst: false))
        }

        // 🔍 反向读心 · 对方话术 X 光照妖镜（自动扫描剪贴板里对方刚发的话，1ms 纯离线识破画饼/养鱼/PUA）
        if let xr = snap.xrayReport, !xr.originalText.isEmpty {
            let xCard = UIView()
            let xColor: UIColor = xr.riskLevel >= 3 ? .systemRed : (xr.riskLevel == 2 ? GoutouTheme.warning : GoutouTheme.brand)
            xCard.backgroundColor = xColor.withAlphaComponent(0.12)
            xCard.layer.cornerRadius = 11
            xCard.layer.cornerCurve = .continuous

            let xv = UIStackView()
            xv.axis = .vertical
            xv.spacing = 4
            xv.translatesAutoresizingMaskIntoConstraints = false
            xCard.addSubview(xv)

            let xTitle = UILabel()
            xTitle.text = "🔍 照妖镜：\(xr.verdictBadge) · \(xr.tacticName)"
            xTitle.font = .systemFont(ofSize: 12, weight: .bold)
            xTitle.textColor = GoutouTheme.text
            xTitle.numberOfLines = 2
            xv.addArrangedSubview(xTitle)

            let xSub = UILabel()
            xSub.text = "潜台词：\(xr.realSubtext)"
            xSub.font = .systemFont(ofSize: 11.5)
            xSub.textColor = GoutouTheme.secondary
            xSub.numberOfLines = 3
            xv.addArrangedSubview(xSub)

            NSLayoutConstraint.activate([
                xv.topAnchor.constraint(equalTo: xCard.topAnchor, constant: 8),
                xv.bottomAnchor.constraint(equalTo: xCard.bottomAnchor, constant: -8),
                xv.leadingAnchor.constraint(equalTo: xCard.leadingAnchor, constant: 10),
                xv.trailingAnchor.constraint(equalTo: xCard.trailingAnchor, constant: -10),
            ])
            contentStack.addArrangedSubview(xCard)

            for reply in xr.counterReplies.prefix(3) {
                contentStack.addArrangedSubview(makeReplyCard(badge: "🛡️ 反制神句（点发）", text: reply, replaceDraft: false, isSmartBurst: false))
            }
        }
    }

    // MARK: - Tab 3: 43 篇离线锦囊 + 基于 TA 记忆的冷场救命专属话题

    private func buildTacticsTab(_ snap: GoutouDeluxeSnapshot) {
        // ⚡ 极速斜杠指令速插条（手不离键盘：点 `/约 ` 补 3 个字再点 ⚡ 直接原地变神句！）
        let slashHeader = UILabel()
        slashHeader.text = "⚡ 极速斜杠短令（点入输入框补几字再点 ⚡/✨ 原地变神句）"
        slashHeader.font = .systemFont(ofSize: 11, weight: .bold)
        slashHeader.textColor = GoutouTheme.secondary
        contentStack.addArrangedSubview(slashHeader)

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

        if !snap.personalizedTopics.isEmpty {
            let topicTitle = UILabel()
            topicTitle.text = "🎯 冷场救命 · 基于「\(snap.personName)」记忆的专属新话题"
            topicTitle.font = .systemFont(ofSize: 11.5, weight: .bold)
            topicTitle.textColor = GoutouTheme.brand
            contentStack.addArrangedSubview(topicTitle)

            for t in snap.personalizedTopics.prefix(2) {
                contentStack.addArrangedSubview(makeReplyCard(badge: "破冰开聊", text: t, replaceDraft: false, isSmartBurst: false))
            }
        }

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
        contentStack.addArrangedSubview(makeBannerCard("心法（\(deck.subtitle)）：\(deck.principle)", accent: GoutouTheme.brand))

        for line in deck.lines {
            contentStack.addArrangedSubview(makeReplyCard(badge: "离线点发", text: line, replaceDraft: false, isSmartBurst: false))
        }
    }

    // MARK: - Tab 4: 档案速切 + 对方 MBTI + Tone DNA 状态

    private func buildProfileTab(_ snap: GoutouDeluxeSnapshot) {
        let dnaInfo = makeBannerCard("🧬 Tone DNA 口癖状态：\(snap.toneDNAMaturity)（在主 App 可批量导入几百句训练）", accent: GoutouTheme.brand)
        contentStack.addArrangedSubview(dnaInfo)

        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.spacing = 6
        topRow.distribution = .fillEqually
        topRow.addArrangedSubview(makeActionChip(title: "💾 记剪贴板入档案", primary: true, action: #selector(didTapSaveMemory)))
        topRow.addArrangedSubview(makeActionChip(title: "🧠 完整记忆管理", primary: false, action: #selector(didTapClassicMentor)))
        contentStack.addArrangedSubview(topRow)

        // 对方 MBTI 专属攻防选择
        let mbtiHeader = UILabel()
        mbtiHeader.text = "对方 MBTI 专属攻防（当前：\(snap.activeTargetMBTI)）"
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

        let personHeader = UILabel()
        personHeader.text = "切换当前聊天对象（\(snap.profiles.count) 位档案）"
        personHeader.font = .systemFont(ofSize: 11.5, weight: .semibold)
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
        btn.heightAnchor.constraint(equalToConstant: 30).isActive = true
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
        label.numberOfLines = 3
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

    @objc private func didSlideIntimacy(_ sender: UISlider) {
        let val = Int(sender.value.rounded())
        intimacyLabelRef?.text = "🔥 \(GoutouIntimacyScale.label(for: val))"
    }

    @objc private func didFinishSlideIntimacy(_ sender: UISlider) {
        GoutouHaptics.selection()
        onAction?(.setIntimacy(Int(sender.value.rounded())))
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
