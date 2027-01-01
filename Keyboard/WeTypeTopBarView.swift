import SwiftUI
import UIKit

/// 微信输入法（WeType）精准紧凑顶栏（适配 iOS 26 圆角键盘框，零越界）：
/// 1. 空闲态（34pt）：左上角唯一 🐶 圆形菜单键（点开狗头中控切换 9键/26键/英文/人物/风格，长按直进军师豪华工作台）
///    + 中间 4 个极简线性图标（⚡ 自动收起识屏/下一句、✨ 润色/军师工作台、📖 43篇锦囊与剪贴板、😊 表情）
///    + 最右侧纯净 ⌄ 向下箭头收起键盘；
/// 2. 拼字态（40pt）：上方 14pt 纯字母拼音条 + 下方 26pt 纯汉字候选条 + 右侧 ⌄ 展开全屏候选网格；
/// 3. 智能回复态（36pt）：无编号纯净圆角候选胶囊，点一下直接上屏。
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
    func weTypeTopBarDidTapIntimacyBadge(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTriggerDirectShortcut(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectCandidate word: String)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didLongPressCandidate word: String)
    func weTypeTopBarDidTapExpandCandidates(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSmartReply text: String, isRewrite: Bool)
    func weTypeTopBarDidDismissSmartReplies(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapWhisperAction(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidDismissWhisper(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidSubmitPrivateAgentQuery(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidSubmitPrivateGoal(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidCancelPrivateAgentInput(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapAcceptBackCorrection(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapUndoBackCorrection(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidDismissBackCorrection(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapAcceptInlineDiff(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapUndoInlineDiff(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidDismissInlineDiff(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapAcceptGhostTab(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapUndoGhostTab(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidDismissGhostTab(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapRegenerate(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSlashCommand command: String)
    func weTypeTopBarDidTapRunSlashCommand(_ bar: WeTypeTopBarView)
    /// v5.0.17：极简 5 槽与常驻游戏模式回调
    func weTypeTopBarDidTapLiveContactPill(_ bar: WeTypeTopBarView)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectLiveContact contactName: String)
    func weTypeTopBar(_ bar: WeTypeTopBarView, didPickRelation relation: String, forContact contactName: String)
    func weTypeTopBarDidTapAskRelation(_ bar: WeTypeTopBarView)
    /// 拿不准在跟谁聊时，直接点了某人的那句候选
    func weTypeTopBar(_ bar: WeTypeTopBarView, didPickReply reply: String, forContact contactName: String)
    func weTypeTopBarDidTapRefreshLiveContacts(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidDismissContactSwitcher(_ bar: WeTypeTopBarView)
    func weTypeTopBarDidTapClipboardHistory(_ bar: WeTypeTopBarView)
    /// v5.0.21 (3.2)：顶栏「没生成出来 · 点重试」按钮点击回调
    func weTypeTopBarDidTapRetry(_ bar: WeTypeTopBarView)
    /// v5.0.21 (4.8)：加载条挂满上限仍没结果，必须撤下
    func weTypeTopBar(_ bar: WeTypeTopBarView, loadingDidTimeOut text: String)
}

extension WeTypeTopBarDelegate {
    func weTypeTopBarDidTapAskRelation(_ bar: WeTypeTopBarView) {}
    func weTypeTopBar(_ bar: WeTypeTopBarView, didPickRelation relation: String, forContact contactName: String) {}
    func weTypeTopBar(_ bar: WeTypeTopBarView, didPickReply reply: String, forContact contactName: String) {}
    func weTypeTopBarDidTapWhisperAction(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidDismissWhisper(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidSubmitPrivateAgentQuery(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidSubmitPrivateGoal(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidCancelPrivateAgentInput(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapAcceptBackCorrection(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapUndoBackCorrection(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidDismissBackCorrection(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapAcceptInlineDiff(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapUndoInlineDiff(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidDismissInlineDiff(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapAcceptGhostTab(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapUndoGhostTab(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidDismissGhostTab(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapRegenerate(_ bar: WeTypeTopBarView) {}
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectSlashCommand command: String) {}
    func weTypeTopBarDidTapRunSlashCommand(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapLiveContactPill(_ bar: WeTypeTopBarView) {}
    func weTypeTopBar(_ bar: WeTypeTopBarView, didSelectLiveContact contactName: String) {}
    func weTypeTopBarDidTapRefreshLiveContacts(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidDismissContactSwitcher(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapClipboardHistory(_ bar: WeTypeTopBarView) {}
    func weTypeTopBarDidTapRetry(_ bar: WeTypeTopBarView) {}
    func weTypeTopBar(_ bar: WeTypeTopBarView, loadingDidTimeOut text: String) {}
}

final class WeTypeTopBarView: UIView {

    /// v5.0.21 (4.5)：一个胶囊说清状态
    enum LiveCapsule: Equatable {
        case contact
        case generating
        case noModel
        case badPassword
        case offline
    }

    /// 加载条最多挂这么久
    static var loadingTimeoutSeconds: TimeInterval = 10

    static let relationChoices = ["暧昧", "恋爱", "朋友", "同事", "老板", "客户", "家人"]

    struct WhoItem: Equatable {
        let name: String
        let reply: String?
    }

    enum DisplayState: Equatable {
        case toolbar(
            personName: String?,
            hasUnreadSmartReply: Bool,
            intimacyBadge: String? = nil,
            stopLossLevel: Int = 0,
            directShortcutURL: URL? = nil,
            isBrainOnline: Bool = false,
            capsule: LiveCapsule = .contact,
            collapsedReplyCount: Int = 0
        )
        case composing(pinyin: String, candidates: [String], expanded: Bool)
        case loading(String)
        case smartReplies(personName: String?, items: [String], isRewrite: Bool, intimacyScore: Int? = nil, hasOtherUnread: Bool = false)
        /// v5.0.17：顶栏内联 1 点快切 PC 微信联系人条（严格同高 38pt 零跳高）
        /// 拿不准在跟谁聊：每个人的名字后面跟着给 TA 的候选
        case whoPicker(items: [WhoItem])
        /// TA 是你的谁：第一次切到这个人时，趁等候选的几秒问一句
        case relationPicker(name: String)
        case contactSwitcher(contacts: [GoutouLiveContactSummary], activeContact: String?, question: String? = nil)
        case notice(String)
        /// v5.0.21 (3.2)：诚实失败 + 可点击重试（附具体原因：没配模型/密钥错/超时/额度不足/截断/网关没开）
        case failed(reason: String)
        /// v5.0.0：活体副驾驶「军师耳语条」
        case whisper(badge: String, isRisk: Bool, accentHex: UInt32)
        /// v5.0.0 / v5.0.3：键盘内「私密问军师 / 交代跟进目标」输入条
        case privateAgentInput(query: String, isGoalMode: Bool = false, notePerson: String? = nil)
        /// v5.0.2 (P2)：本地 <5ms 后文同音回溯改字极轻胶囊
        case backCorrection(from: String, to: String, canUndo: Bool)
        /// v5.0.2 (P1)：键盘直连真 SSE 流式候选
        case streamingReplies(personName: String?, items: [String], isStillStreaming: Bool, isRewrite: Bool)
        /// v5.0.7：顶栏原位外科手术 Diff
        case inlineDiff(reasonBadge: String, badSpan: String, replacementSpan: String, canUndo: Bool)
        /// v5.0.8：顶栏语义/旧梗幽灵续写
        case ghostTab(badge: String, previewSuffix: String, canUndo: Bool)
        /// v5.0.9：`/` 超级终端命令可视化托盘
        case slashPalette(prefix: String, canExecute: Bool)
    }

    /// v5.0.17：默认紧凑 38pt 顶栏（标准档 40pt），与 198pt 键区组成 236pt 轻盈人体工学整机高度，全状态恒定零跳动！
    static let compactHeight: CGFloat = 38
    static let standardHeight: CGFloat = 40
    static let fixedHeight: CGFloat = compactHeight
    static let idleHeight: CGFloat = fixedHeight
    static let composingHeight: CGFloat = fixedHeight
    static let smartHeight: CGFloat = fixedHeight

    weak var delegate: WeTypeTopBarDelegate?

    private var activeBarHeight: CGFloat = WeTypeTopBarView.compactHeight
    private var heightConstraint: NSLayoutConstraint?

    private let toolbarContainer = UIView()
    private let composingContainer = UIView()
    private let smartContainer = UIView()

    // v5.0.17 极简 5 槽工具栏（全部采用 .custom 零闪烁按钮）：
    // [🐶 唯一军师入口] + [📡 当前对象 / 离线 ⚡识屏 动态主胶囊] + [😊 表情] + [📋 剪贴板] + [⌄ 收起键盘]
    private let brandButton = NineKeyButton(type: .custom)
    private let brandStatusDot = UIView()
    private let primarySlotContainer = UIView()
    private let liveContactPillButton = NineKeyButton(type: .custom)
    private let nextIconButton = NineKeyButton(type: .custom)
    private let nextSwiftUILink = KeyboardSwiftUILinkHost()
    private let nextUnreadDot = UIView()
    private let emojiButton = NineKeyButton(type: .custom)
    private let clipButton = NineKeyButton(type: .custom)
    private let dismissButton = NineKeyButton(type: .custom)
    private let rightToolsStack = UIStackView()

    // Composing controls (12.5pt 拼音条 + 0.5pt 分割线 + 25pt 零闪烁候选条；纯联想时自动占满 38pt 单行)
    private let pinyinLabel = UILabel()
    private let pinyinDivider = UIView()
    private var pinyinHeightConstraint: NSLayoutConstraint?
    private var pinyinDividerHeightConstraint: NSLayoutConstraint?
    private let candidateScroll = GoutouScrollView()
    private let candidateStack = UIStackView()
    private let expandButton = NineKeyButton(type: .custom)
    /// 候选栏控件复用池 + 状态脏标记缓存：快速连打零销毁、零隐式动画、零闪烁
    private let associationTagLabel = UILabel()
    private var candidateButtonsPool: [NineKeyButton] = []
    private var candidateDividersPool: [UIView] = []
    private var lastPinyinDisplayText = ""
    private var lastIsAssociationMode: Bool? = nil
    private var lastExpandSymbolName = ""

    // Smart reply / contact switcher / loading / notice controls
    private let smartScroll = GoutouScrollView()
    private let smartStack = UIStackView()
    private let smartMentorButton = NineKeyButton(type: .custom)
    private var smartScrollTrailingWithMentor: NSLayoutConstraint?
    private var smartScrollTrailingFull: NSLayoutConstraint?
    private let privateInputBar = UIStackView()

    private var currentReplies: [String] = []
    private var currentIsRewrite = false
    private var currentState: DisplayState = .toolbar(personName: nil, hasUnreadSmartReply: false)
    private var loadingTimeoutWorkItem: DispatchWorkItem?

    /// 手指正按在候选条上（4.3：这时绝不能换内容）
    var isUserTouchingReplies: Bool {
        guard !smartContainer.isHidden else { return false }
        return smartScroll.isTracking
            || smartStack.arrangedSubviews.contains { ($0 as? UIControl)?.isTracking == true }
    }

    var liveCapsuleTitleForTesting: String? {
        liveContactPillButton.isHidden ? nil : liveContactPillButton.title(for: .normal)
    }
    var isShortcutCapsuleVisibleForTesting: Bool { !toolbarContainer.isHidden && !nextSwiftUILink.isHidden }
    var currentStateForTesting: DisplayState { currentState }
    private var lastCandidateSignature = ""
    private var wasStreamingReplies = false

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
        clipsToBounds = true
        let h = heightAnchor.constraint(equalToConstant: Self.idleHeight)
        h.priority = UILayoutPriority(999)
        h.isActive = true
        heightConstraint = h

        let hairline = UIView()
        hairline.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.24)
        hairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hairline)

        setupToolbarContainer()
        setupComposingContainer()
        setupSmartContainer()

        // 水平留足 12pt 安全边距，完美贴合 iOS 26 键盘顶部圆角不越界
        for container in [toolbarContainer, composingContainer, smartContainer] {
            container.translatesAutoresizingMaskIntoConstraints = false
            addSubview(container)
            NSLayoutConstraint.activate([
                container.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
                container.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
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

    func setCompactHeight(_ compact: Bool) {
        let target = compact ? Self.compactHeight : Self.standardHeight
        guard activeBarHeight != target else { return }
        activeBarHeight = target
        if heightConstraint?.constant != target {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                heightConstraint?.constant = target
                layoutIfNeeded()
            }
            CATransaction.commit()
        }
    }

    private func setupToolbarContainer() {
        // 槽 1（最左锚点）：唯一 🐶 军师菜单入口（26pt 圆形，带 PC 在线绿点 / 新消息橙点）
        brandButton.setTitle("🐶", for: .normal)
        brandButton.titleLabel?.font = .systemFont(ofSize: 14)
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 13)
        brandButton.accessibilityLabel = "狗头军师菜单"
        brandButton.addTarget(self, action: #selector(didTapBrand), for: .touchUpInside)
        let brandLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressBrand(_:)))
        brandLong.minimumPressDuration = 0.35
        brandButton.addGestureRecognizer(brandLong)
        brandButton.translatesAutoresizingMaskIntoConstraints = false

        brandStatusDot.backgroundColor = UIColor(goutouHex: 0x07C160)
        brandStatusDot.layer.cornerRadius = 3
        brandStatusDot.isHidden = true
        brandStatusDot.isUserInteractionEnabled = false
        brandStatusDot.translatesAutoresizingMaskIntoConstraints = false
        brandButton.addSubview(brandStatusDot)

        // 槽 2（动态主胶囊）：PC 在线时显示 [📡 对象名 · 68°] 一点快切；离线时平滑退化为 [⚡ 识屏]
        primarySlotContainer.translatesAutoresizingMaskIntoConstraints = false

        liveContactPillButton.setTitle("📡 PC实聊", for: .normal)
        liveContactPillButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        liveContactPillButton.titleLabel?.lineBreakMode = .byTruncatingTail
        liveContactPillButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10)
        liveContactPillButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 12, foreground: GoutouTheme.brand)
        liveContactPillButton.accessibilityLabel = "切换PC微信实聊对象"
        liveContactPillButton.addTarget(self, action: #selector(didTapLiveContactPill), for: .touchUpInside)
        liveContactPillButton.translatesAutoresizingMaskIntoConstraints = false

        nextIconButton.setTitle("⚡ 识屏", for: .normal)
        nextIconButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        nextIconButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10)
        nextIconButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 12, foreground: GoutouTheme.brand)
        nextIconButton.accessibilityLabel = "一键识屏出回复"
        nextIconButton.addTarget(self, action: #selector(didTapQuickNext), for: .touchUpInside)
        nextIconButton.translatesAutoresizingMaskIntoConstraints = false

        nextSwiftUILink.isHidden = true
        nextSwiftUILink.translatesAutoresizingMaskIntoConstraints = false

        let nextLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressQuickNext(_:)))
        nextLong.minimumPressDuration = 0.4
        primarySlotContainer.addGestureRecognizer(nextLong)
        primarySlotContainer.addSubview(liveContactPillButton)
        primarySlotContainer.addSubview(nextIconButton)
        primarySlotContainer.addSubview(nextSwiftUILink)

        nextUnreadDot.backgroundColor = UIColor.systemOrange
        nextUnreadDot.layer.cornerRadius = 3
        nextUnreadDot.isHidden = true
        nextUnreadDot.isUserInteractionEnabled = false
        nextUnreadDot.translatesAutoresizingMaskIntoConstraints = false
        primarySlotContainer.addSubview(nextUnreadDot)

        // 槽 3 & 槽 4（高频工具，彻底去重）：😊 表情 + 📋 剪贴板
        configureIconButton(emojiButton, symbol: "face.smiling", size: 17, tint: GoutouTheme.text, action: #selector(didTapEmoji))
        emojiButton.accessibilityLabel = "表情面板"

        configureIconButton(clipButton, symbol: "doc.on.clipboard", size: 15.5, tint: GoutouTheme.text, action: #selector(didTapClipboardHistory))
        clipButton.accessibilityLabel = "剪贴板历史"

        rightToolsStack.axis = .horizontal
        rightToolsStack.spacing = 4
        rightToolsStack.distribution = .fillEqually
        rightToolsStack.alignment = .fill
        rightToolsStack.translatesAutoresizingMaskIntoConstraints = false
        rightToolsStack.addArrangedSubview(emojiButton)
        rightToolsStack.addArrangedSubview(clipButton)

        // 槽 5（最右锚点）：纯净 ⌄ 收起键盘
        configureIconButton(dismissButton, symbol: "chevron.down", size: 15.5, tint: GoutouTheme.secondary, action: #selector(didTapDismiss))
        dismissButton.accessibilityLabel = "收起键盘"
        dismissButton.translatesAutoresizingMaskIntoConstraints = false

        toolbarContainer.addSubview(brandButton)
        toolbarContainer.addSubview(primarySlotContainer)
        toolbarContainer.addSubview(rightToolsStack)
        toolbarContainer.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            brandButton.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor),
            brandButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            brandButton.widthAnchor.constraint(equalToConstant: 26),
            brandButton.heightAnchor.constraint(equalToConstant: 26),

            brandStatusDot.widthAnchor.constraint(equalToConstant: 6),
            brandStatusDot.heightAnchor.constraint(equalToConstant: 6),
            brandStatusDot.trailingAnchor.constraint(equalTo: brandButton.trailingAnchor, constant: 1),
            brandStatusDot.topAnchor.constraint(equalTo: brandButton.topAnchor, constant: -1),

            primarySlotContainer.leadingAnchor.constraint(equalTo: brandButton.trailingAnchor, constant: 8),
            primarySlotContainer.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            primarySlotContainer.heightAnchor.constraint(equalToConstant: 26),
            primarySlotContainer.trailingAnchor.constraint(lessThanOrEqualTo: rightToolsStack.leadingAnchor, constant: -8),

            liveContactPillButton.leadingAnchor.constraint(equalTo: primarySlotContainer.leadingAnchor),
            liveContactPillButton.trailingAnchor.constraint(equalTo: primarySlotContainer.trailingAnchor),
            liveContactPillButton.topAnchor.constraint(equalTo: primarySlotContainer.topAnchor),
            liveContactPillButton.bottomAnchor.constraint(equalTo: primarySlotContainer.bottomAnchor),
            liveContactPillButton.widthAnchor.constraint(lessThanOrEqualToConstant: 156),

            nextIconButton.leadingAnchor.constraint(equalTo: primarySlotContainer.leadingAnchor),
            nextIconButton.trailingAnchor.constraint(equalTo: primarySlotContainer.trailingAnchor),
            nextIconButton.topAnchor.constraint(equalTo: primarySlotContainer.topAnchor),
            nextIconButton.bottomAnchor.constraint(equalTo: primarySlotContainer.bottomAnchor),

            nextSwiftUILink.leadingAnchor.constraint(equalTo: primarySlotContainer.leadingAnchor),
            nextSwiftUILink.trailingAnchor.constraint(equalTo: primarySlotContainer.trailingAnchor),
            nextSwiftUILink.topAnchor.constraint(equalTo: primarySlotContainer.topAnchor),
            nextSwiftUILink.bottomAnchor.constraint(equalTo: primarySlotContainer.bottomAnchor),

            nextUnreadDot.widthAnchor.constraint(equalToConstant: 6),
            nextUnreadDot.heightAnchor.constraint(equalToConstant: 6),
            nextUnreadDot.topAnchor.constraint(equalTo: primarySlotContainer.topAnchor, constant: -1),
            nextUnreadDot.trailingAnchor.constraint(equalTo: primarySlotContainer.trailingAnchor, constant: 1),

            dismissButton.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor),
            dismissButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: 30),
            dismissButton.heightAnchor.constraint(equalToConstant: 28),

            rightToolsStack.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -6),
            rightToolsStack.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            rightToolsStack.widthAnchor.constraint(equalToConstant: 78),
            rightToolsStack.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    private func setupComposingContainer() {
        composingContainer.isHidden = true

        // 顶部 12.5pt 拼音预览条（纯字母高对比亮色，纯联想态自动折叠让候选占满整栏）
        pinyinLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        pinyinLabel.textColor = GoutouTheme.candidatePrimaryText
        pinyinLabel.lineBreakMode = .byTruncatingHead
        pinyinLabel.translatesAutoresizingMaskIntoConstraints = false

        pinyinDivider.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.22)
        pinyinDivider.translatesAutoresizingMaskIntoConstraints = false

        candidateScroll.showsHorizontalScrollIndicator = false
        candidateScroll.alwaysBounceHorizontal = true
        // 消除 UIScrollView 默认 150ms 触控延迟，点选候选词 0ms 瞬发上屏！
        candidateScroll.delaysContentTouches = false
        candidateScroll.canCancelContentTouches = true
        candidateScroll.translatesAutoresizingMaskIntoConstraints = false

        candidateStack.axis = .horizontal
        candidateStack.spacing = 2
        candidateStack.alignment = .center
        candidateStack.translatesAutoresizingMaskIntoConstraints = false
        candidateScroll.addSubview(candidateStack)

        associationTagLabel.text = " 联想 "
        associationTagLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        associationTagLabel.textColor = GoutouTheme.secondary
        associationTagLabel.backgroundColor = GoutouTheme.panelControl.withAlphaComponent(0.75)
        associationTagLabel.layer.cornerRadius = 6
        associationTagLabel.clipsToBounds = true
        associationTagLabel.isHidden = true
        candidateStack.addArrangedSubview(associationTagLabel)

        configureIconButton(expandButton, symbol: "chevron.down", size: 14, tint: GoutouTheme.secondary, action: #selector(didTapExpand))
        expandButton.accessibilityLabel = "展开更多候选词"
        expandButton.translatesAutoresizingMaskIntoConstraints = false

        composingContainer.addSubview(pinyinLabel)
        composingContainer.addSubview(pinyinDivider)
        composingContainer.addSubview(candidateScroll)
        composingContainer.addSubview(expandButton)

        let pyH = pinyinLabel.heightAnchor.constraint(equalToConstant: 12.5)
        let divH = pinyinDivider.heightAnchor.constraint(equalToConstant: 0.5)
        pinyinHeightConstraint = pyH
        pinyinDividerHeightConstraint = divH

        NSLayoutConstraint.activate([
            pinyinLabel.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor, constant: 4),
            pinyinLabel.trailingAnchor.constraint(lessThanOrEqualTo: composingContainer.trailingAnchor, constant: -4),
            pinyinLabel.topAnchor.constraint(equalTo: composingContainer.topAnchor, constant: 1),
            pyH,

            pinyinDivider.leadingAnchor.constraint(equalTo: composingContainer.leadingAnchor),
            pinyinDivider.trailingAnchor.constraint(equalTo: composingContainer.trailingAnchor),
            pinyinDivider.topAnchor.constraint(equalTo: pinyinLabel.bottomAnchor),
            divH,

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
        smartScroll.delaysContentTouches = false
        smartScroll.canCancelContentTouches = true
        smartScroll.translatesAutoresizingMaskIntoConstraints = false

        smartStack.axis = .horizontal
        smartStack.spacing = 6
        smartStack.alignment = .center
        smartStack.translatesAutoresizingMaskIntoConstraints = false
        smartScroll.addSubview(smartStack)

        smartMentorButton.setTitle("工作台", for: .normal)
        smartMentorButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        smartMentorButton.addTarget(self, action: #selector(didTapOpenMentor), for: .touchUpInside)
        smartMentorButton.translatesAutoresizingMaskIntoConstraints = false

        privateInputBar.axis = .horizontal
        privateInputBar.spacing = 6
        privateInputBar.alignment = .center
        privateInputBar.isHidden = true
        privateInputBar.translatesAutoresizingMaskIntoConstraints = false

        smartContainer.addSubview(smartScroll)
        smartContainer.addSubview(privateInputBar)
        smartContainer.addSubview(smartMentorButton)

        let withMentor = smartScroll.trailingAnchor.constraint(equalTo: smartMentorButton.leadingAnchor, constant: -6)
        let fullWidth = smartScroll.trailingAnchor.constraint(equalTo: smartContainer.trailingAnchor)
        smartScrollTrailingWithMentor = withMentor
        smartScrollTrailingFull = fullWidth

        NSLayoutConstraint.activate([
            smartScroll.leadingAnchor.constraint(equalTo: smartContainer.leadingAnchor),
            withMentor,
            smartScroll.topAnchor.constraint(equalTo: smartContainer.topAnchor),
            smartScroll.bottomAnchor.constraint(equalTo: smartContainer.bottomAnchor),

            privateInputBar.leadingAnchor.constraint(equalTo: smartContainer.leadingAnchor),
            privateInputBar.trailingAnchor.constraint(equalTo: smartContainer.trailingAnchor),
            privateInputBar.topAnchor.constraint(equalTo: smartContainer.topAnchor),
            privateInputBar.bottomAnchor.constraint(equalTo: smartContainer.bottomAnchor),

            smartStack.leadingAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.leadingAnchor),
            smartStack.trailingAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.trailingAnchor, constant: -4),
            smartStack.topAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.topAnchor),
            smartStack.bottomAnchor.constraint(equalTo: smartScroll.contentLayoutGuide.bottomAnchor),
            smartStack.heightAnchor.constraint(equalTo: smartScroll.frameLayoutGuide.heightAnchor),

            smartMentorButton.trailingAnchor.constraint(equalTo: smartContainer.trailingAnchor),
            smartMentorButton.centerYAnchor.constraint(equalTo: smartContainer.centerYAnchor),
            smartMentorButton.widthAnchor.constraint(equalToConstant: 54),
            smartMentorButton.heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    /// v5.0.9：隐藏右侧「工作台」按钮时立刻释放 60pt 右侧死区，让耳语/Diff/幽灵补全/斜杠托盘占满整行！
    private func setSmartMentorVisible(_ visible: Bool) {
        smartMentorButton.isHidden = !visible
        smartScrollTrailingWithMentor?.isActive = visible
        smartScrollTrailingFull?.isActive = !visible
    }

    private func clearPrivateInputBar() {
        for v in privateInputBar.arrangedSubviews {
            privateInputBar.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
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
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 13)
        nextIconButton.tintColor = GoutouTheme.brand
        clipButton.tintColor = GoutouTheme.text
        emojiButton.tintColor = GoutouTheme.text
        dismissButton.tintColor = GoutouTheme.secondary
        pinyinLabel.textColor = GoutouTheme.candidatePrimaryText
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        lastCandidateSignature = ""
        lastPinyinDisplayText = ""
        lastIsAssociationMode = nil
        lastExpandSymbolName = ""
        render(currentState)
    }

    /// 还不知道 TA 是谁时，候选末尾多一个不挡事的小按钮
    var offersRelation = false

    func isShowingNotice(_ text: String) -> Bool { currentState == .notice(text) }

    func render(_ state: DisplayState) {
        let prevWasStreaming: Bool = {
            if case .streamingReplies = currentState { return true }
            return false
        }()
        wasStreamingReplies = prevWasStreaming
        currentState = state
        loadingTimeoutWorkItem?.cancel()
        loadingTimeoutWorkItem = nil
        if !privateInputBar.isHidden { privateInputBar.isHidden = true }
        if smartScroll.isHidden { smartScroll.isHidden = false }

        switch state {
        case .toolbar(let personName, let hasUnread, let intimacyBadge, let stopLossLevel, let directShortcutURL, let isBrainOnline, let capsule, let collapsedReplyCount):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = false
            composingContainer.isHidden = true
            smartContainer.isHidden = true
            nextUnreadDot.isHidden = !hasUnread
            brandStatusDot.isHidden = !(isBrainOnline || hasUnread)
            brandStatusDot.backgroundColor = hasUnread ? UIColor.systemOrange : UIColor(goutouHex: 0x07C160)

            let badgeTint: UIColor
            if stopLossLevel >= 3 {
                badgeTint = .systemRed
            } else if stopLossLevel == 2 {
                badgeTint = .systemOrange
            } else if stopLossLevel == 1 {
                badgeTint = GoutouTheme.warning
            } else {
                badgeTint = GoutouTheme.brand
            }

            if isBrainOnline {
                // 4.5：主胶囊只说一件事——现在是谁 / 在生成 / 差什么；分数看「局势」
                liveContactPillButton.isHidden = false
                nextIconButton.isHidden = true
                nextSwiftUILink.isHidden = true
                let shortName = String((personName ?? "").prefix(6))
                let pillTitle: String
                switch capsule {
                case .badPassword:
                    pillTitle = "电脑密码不对"
                case .noModel:
                    pillTitle = "电脑没配模型"
                case .generating:
                    pillTitle = shortName.isEmpty ? "生成中…" : "\(shortName) 生成中…"
                case .contact, .offline:
                    if collapsedReplyCount > 0 {
                        pillTitle = "💬 \(collapsedReplyCount)条回复"
                    } else if stopLossLevel >= 2 {
                        let badge = intimacyBadge ?? ""
                        pillTitle = "⚠️ " + (shortName.isEmpty ? badge : shortName) + " ▾"
                    } else {
                        pillTitle = shortName.isEmpty ? "选聊天 ▾" : "\(shortName) ▾"
                    }
                }
                UIView.performWithoutAnimation {
                    if liveContactPillButton.title(for: .normal) != pillTitle {
                        liveContactPillButton.setTitle(pillTitle, for: .normal)
                    }
                    liveContactPillButton.applyStyle(
                        background: badgeTint.withAlphaComponent(stopLossLevel >= 2 ? 0.20 : 0.14),
                        cornerRadius: 12,
                        foreground: badgeTint
                    )
                }
            } else if let shortcutURL = directShortcutURL {
                // 无 PC 离线兜底：自动退化为单一 ⚡ 识屏胶囊，零冗余按钮
                liveContactPillButton.isHidden = true
                nextSwiftUILink.isHidden = false
                nextIconButton.isHidden = true
                let tintColor = Color(GoutouTheme.brand)
                nextSwiftUILink.configure(
                    url: shortcutURL,
                    signature: "bolt_pill_\(GoutouTheme.activeSkin.rawValue)_\(capsule == .offline)",
                    onTap: { [weak self] in
                        guard let self else { return }
                        self.delegate?.weTypeTopBarDidTriggerDirectShortcut(self)
                    }
                ) {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(capsule == .offline ? "电脑离线 · 识屏" : "识屏")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(tintColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(tintColor.opacity(0.14))
                    .clipShape(Capsule())
                }
            } else {
                liveContactPillButton.isHidden = true
                nextSwiftUILink.isHidden = true
                nextIconButton.isHidden = false
                nextIconButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 12, foreground: GoutouTheme.brand)
            }

        case .composing(let pinyin, let candidates, let expanded):
            let isAssociationOnly = (pinyin == "联想")
            let visibleCandidates = candidates.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            // 硬不变量：绝不渲染「联想 ×」空白栏！
            if isAssociationOnly && visibleCandidates.isEmpty {
                if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
                toolbarContainer.isHidden = false
                composingContainer.isHidden = true
                smartContainer.isHidden = true
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            UIView.performWithoutAnimation {
                if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
                if !toolbarContainer.isHidden { toolbarContainer.isHidden = true }
                if composingContainer.isHidden { composingContainer.isHidden = false }
                if !smartContainer.isHidden { smartContainer.isHidden = true }

                if lastIsAssociationMode != isAssociationOnly {
                    lastIsAssociationMode = isAssociationOnly
                    pinyinLabel.isHidden = isAssociationOnly
                    pinyinDivider.isHidden = isAssociationOnly
                    pinyinHeightConstraint?.constant = isAssociationOnly ? 0 : 12.5
                    pinyinDividerHeightConstraint?.constant = isAssociationOnly ? 0 : 0.5
                }
                let nextPinyin = isAssociationOnly ? "" : GoutouIMEInvariantGuard.sanitizePinyinPreview(pinyin)
                if nextPinyin != lastPinyinDisplayText {
                    lastPinyinDisplayText = nextPinyin
                    pinyinLabel.text = nextPinyin
                }
                let imgName = isAssociationOnly ? "xmark" : (expanded ? "chevron.up" : "chevron.down")
                if imgName != lastExpandSymbolName {
                    lastExpandSymbolName = imgName
                    let cfg = UIImage.SymbolConfiguration(pointSize: isAssociationOnly ? 11.5 : 13.5, weight: .semibold)
                    expandButton.setImage(UIImage(systemName: imgName, withConfiguration: cfg), for: .normal)
                    expandButton.accessibilityLabel = isAssociationOnly ? "关闭联想" : "展开更多候选词"
                }

                let sig = pinyin + "#" + visibleCandidates.joined(separator: "|")
                if sig != lastCandidateSignature {
                    lastCandidateSignature = sig
                    rebuildCandidates(visibleCandidates, isAssociation: isAssociationOnly)
                }
                composingContainer.layoutIfNeeded()
            }
            CATransaction.commit()

        case .relationPicker(let name):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()
            let ask = UILabel()
            ask.text = "\(name.prefix(5)) 是你的？"
            ask.font = .systemFont(ofSize: 12.5, weight: .semibold)
            ask.textColor = GoutouTheme.text
            smartStack.addArrangedSubview(ask)
            for choice in Self.relationChoices {
                let chip = makePill(title: choice, accent: false, action: #selector(didTapRelation(_:)))
                chip.payload = choice
                chip.accessibilityLabel = "\(name) 是\(choice)"
                smartStack.addArrangedSubview(chip)
            }
            let skip = makePill(title: "跳过", accent: false, action: #selector(didTapRelation(_:)))
            skip.payload = KeyboardViewController.skippedRelation
            smartStack.addArrangedSubview(skip)
            smartScroll.setContentOffset(.zero, animated: false)

        case .whoPicker(let items):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let closeBtn = makePill(title: "✕", accent: false, action: #selector(didTapDismissContactSwitcher))
            closeBtn.accessibilityLabel = "都不是，收起"
            smartStack.addArrangedSubview(closeBtn)
            for item in items.prefix(3) {
                let nameBtn = makePill(title: "\(item.name.prefix(5)) ▾", accent: false, action: #selector(didTapLiveContactChip(_:)))
                nameBtn.payload = item.name
                nameBtn.accessibilityLabel = "在跟 \(item.name) 聊"
                smartStack.addArrangedSubview(nameBtn)
                guard let reply = item.reply else { continue }
                let shown = reply.replacingOccurrences(of: "||", with: " · ").replacingOccurrences(of: "\n", with: " ")
                let replyBtn = NineKeyButton(type: .custom)
                replyBtn.setTitle(shown.count > 18 ? "\(shown.prefix(17))…" : shown, for: .normal)
                replyBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
                replyBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
                replyBtn.applyStyle(background: GoutouTheme.candidatePrimary, cornerRadius: 12, foreground: GoutouTheme.candidatePrimaryText)
                replyBtn.payload = item.name
                replyBtn.accessibilityLabel = "回 \(item.name)：\(shown)"
                replyBtn.addTarget(self, action: #selector(didTapWhoReply(_:)), for: .touchUpInside)
                smartStack.addArrangedSubview(replyBtn)
            }
            let othersBtn = makePill(title: "其他人", accent: false, action: #selector(didTapRefreshLiveContacts))
            othersBtn.accessibilityLabel = "显示全部聊天对象"
            smartStack.addArrangedSubview(othersBtn)
            smartScroll.setContentOffset(.zero, animated: false)

        case .contactSwitcher(let contacts, let activeContact, let question):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let backBtn = makePill(title: "←", accent: false, action: #selector(didTapDismissContactSwitcher))
            backBtn.accessibilityLabel = "返回工具栏"
            smartStack.addArrangedSubview(backBtn)

            if let question {
                let ask = UILabel()
                ask.text = question
                ask.font = .systemFont(ofSize: 12, weight: .semibold)
                ask.textColor = GoutouTheme.secondary
                smartStack.addArrangedSubview(ask)
            }

            if contacts.isEmpty {
                let emptyLbl = UILabel()
                emptyLbl.text = "暂未发现 PC 微信活跃会话"
                emptyLbl.font = .systemFont(ofSize: 12, weight: .medium)
                emptyLbl.textColor = GoutouTheme.secondary
                smartStack.addArrangedSubview(emptyLbl)
            } else {
                for item in contacts.prefix(7) {
                    let isSelected = (activeContact?.lowercased() == item.contactName.lowercased())
                    let dot = item.unreadCount > 0 ? "● " : (item.hasReplies ? "✨ " : "")
                    let shortName = String(item.contactName.prefix(6))
                    let chip = NineKeyButton(type: .custom)
                    chip.setTitle("\(dot)\(shortName)", for: .normal)
                    chip.titleLabel?.font = .systemFont(ofSize: 12, weight: isSelected ? .bold : .medium)
                    chip.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
                    chip.payload = item.contactName
                    chip.applyStyle(
                        background: isSelected ? GoutouTheme.brand : GoutouTheme.card,
                        cornerRadius: 12,
                        foreground: isSelected ? .white : GoutouTheme.text
                    )
                    chip.layer.borderWidth = isSelected ? 0 : 0.5
                    chip.layer.borderColor = GoutouTheme.divider.withAlphaComponent(0.26).cgColor
                    chip.accessibilityLabel = "切换到 \(item.contactName)"
                    chip.addTarget(self, action: #selector(didTapLiveContactChip(_:)), for: .touchUpInside)
                    smartStack.addArrangedSubview(chip)
                }
            }

            let refreshBtn = makePill(title: "↻", accent: false, action: #selector(didTapRefreshLiveContacts))
            refreshBtn.accessibilityLabel = "刷新PC微信会话"
            smartStack.addArrangedSubview(refreshBtn)
            smartScroll.setContentOffset(.zero, animated: false)

        case .loading(let text):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(true)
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

            let expire = DispatchWorkItem { [weak self] in
                guard let self, case .loading(text) = self.currentState else { return }
                self.delegate?.weTypeTopBar(self, loadingDidTimeOut: text)
            }
            loadingTimeoutWorkItem = expire
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadingTimeoutSeconds, execute: expire)

        case .smartReplies(let personName, let items, let isRewrite, let intimacyScore, let hasOtherUnread):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            // v5.0.17：常驻游戏模式候选条全宽展示，取消右侧 54pt 臃肿「工作台」按钮占位
            setSmartMentorVisible(false)
            currentReplies = items
            currentIsRewrite = isRewrite
            clearSmartStack()

            if !isRewrite {
                let shortName = String((personName ?? "").prefix(5))
                let title: String
                if let score = intimacyScore, !shortName.isEmpty {
                    title = "\(shortName) \(score)° ▾"
                } else if !shortName.isEmpty {
                    title = "\(shortName) ▾"
                } else {
                    title = "切换 ▾"
                }
                let switcher = makePill(title: hasOtherUnread ? "● \(title)" : title, accent: false, action: #selector(didTapLiveContactPill))
                switcher.accessibilityLabel = hasOtherUnread ? "切换聊天对象，有其他人的新消息" : "切换聊天对象"
                smartStack.addArrangedSubview(switcher)
            } else {
                let badge = UILabel()
                badge.text = "润色"
                badge.font = .systemFont(ofSize: 11, weight: .semibold)
                badge.textColor = GoutouTheme.brand
                smartStack.addArrangedSubview(badge)
            }

            // 纯净候选回复胶囊，支持多条横向滑动，点一下上屏进输入框可自由删改，绝不加序号
            for (idx, text) in items.prefix(6).enumerated() {
                let btn = NineKeyButton(type: .custom)
                let cleanedDisplay = text
                    .replacingOccurrences(of: "||", with: " · ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let short = cleanedDisplay.count > 26 ? String(cleanedDisplay.prefix(25)) + "…" : cleanedDisplay
                btn.setTitle(short, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
                btn.applyStyle(
                    background: idx == 0 ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    cornerRadius: 12,
                    foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                )
                btn.layer.borderWidth = 0.5
                btn.layer.borderColor = (idx == 0 ? GoutouTheme.brand.withAlphaComponent(0.32) : GoutouTheme.divider.withAlphaComponent(0.22)).cgColor
                btn.tag = idx
                btn.addTarget(self, action: #selector(didTapSmartReply(_:)), for: .touchUpInside)
                smartStack.addArrangedSubview(btn)
            }

            if offersRelation && !isRewrite {
                let who = makePill(title: "TA 是你的？", accent: false, action: #selector(didTapAskRelation))
                who.accessibilityLabel = "告诉军师 TA 是你的谁，回法会跟着变"
                smartStack.addArrangedSubview(who)
            }

            let regen = makePill(title: "↻", accent: false, action: #selector(didTapRegenerate))
            regen.accessibilityLabel = "换一批回复"
            smartStack.addArrangedSubview(regen)

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            close.accessibilityLabel = "收起候选条"
            smartStack.addArrangedSubview(close)
            smartScroll.setContentOffset(.zero, animated: false)

        case .notice(let message):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(true)
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            smartStack.addArrangedSubview(close)

            let label = UILabel()
            label.text = message
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.textColor = GoutouTheme.warning
            smartStack.addArrangedSubview(label)

        case .failed(let reason):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            close.accessibilityLabel = "关闭失败提示"
            smartStack.addArrangedSubview(close)

            let cleanReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            let retryTitle = cleanReason.isEmpty ? "没生成出来 · 点重试" : "没生成出来 · 点重试（\(cleanReason)）"
            let retryBtn = NineKeyButton(type: .custom)
            retryBtn.setTitle(retryTitle, for: .normal)
            retryBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            retryBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            retryBtn.applyStyle(
                background: GoutouTheme.warning.withAlphaComponent(0.16),
                cornerRadius: 12,
                foreground: GoutouTheme.warning
            )
            retryBtn.layer.borderWidth = 0.6
            retryBtn.layer.borderColor = GoutouTheme.warning.withAlphaComponent(0.4).cgColor
            retryBtn.accessibilityLabel = "没生成出来 · 点重试"
            retryBtn.addTarget(self, action: #selector(didTapRetry), for: .touchUpInside)
            smartStack.addArrangedSubview(retryBtn)
            smartScroll.setContentOffset(.zero, animated: false)

        case .whisper(let badge, let isRisk, let accentHex):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let accent = UIColor(goutouHex: accentHex)
            let brand = NineKeyButton(type: .custom)
            brand.setTitle("🐶", for: .normal)
            brand.titleLabel?.font = .systemFont(ofSize: 14)
            brand.contentEdgeInsets = UIEdgeInsets(top: 3, left: 6, bottom: 3, right: 6)
            brand.applyStyle(background: accent.withAlphaComponent(0.16), cornerRadius: 12)
            brand.addTarget(self, action: #selector(didTapOpenMentor), for: .touchUpInside)
            smartStack.addArrangedSubview(brand)

            let cueBtn = NineKeyButton(type: .custom)
            cueBtn.setTitle(badge, for: .normal)
            cueBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
            cueBtn.titleLabel?.lineBreakMode = .byTruncatingTail
            cueBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            cueBtn.applyStyle(
                background: isRisk ? accent : accent.withAlphaComponent(0.15),
                cornerRadius: 13,
                foreground: isRisk ? .white : accent
            )
            cueBtn.layer.borderWidth = isRisk ? 0 : 0.8
            cueBtn.layer.borderColor = accent.withAlphaComponent(0.45).cgColor
            cueBtn.accessibilityLabel = badge
            cueBtn.addTarget(self, action: #selector(didTapWhisperAction), for: .touchUpInside)
            smartStack.addArrangedSubview(cueBtn)

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissWhisper))
            close.accessibilityLabel = "忽略当前提示"
            smartStack.addArrangedSubview(close)
            smartScroll.setContentOffset(.zero, animated: false)

        case .privateAgentInput(let query, let isGoalMode, let notePerson):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            smartScroll.isHidden = true
            privateInputBar.isHidden = false
            clearPrivateInputBar()

            let cancelBtn = makePill(title: "←", accent: false, action: #selector(didTapCancelPrivateAgent))
            cancelBtn.accessibilityLabel = notePerson != nil ? "不记了" : isGoalMode ? "退出私密目标输入" : "退出私密问军师"
            cancelBtn.setContentHuggingPriority(.required, for: .horizontal)
            cancelBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            privateInputBar.addArrangedSubview(cancelBtn)

            let promptLabel = UILabel()
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if let notePerson {
                let who = notePerson.isEmpty ? "" : "关于\(notePerson.prefix(5))，"
                promptLabel.text = trimmed.isEmpty ? "📝 \(who)想到啥说啥，一段话也行" : "📝 \(query)▏"
            } else if isGoalMode {
                promptLabel.text = trimmed.isEmpty
                    ? "📌 交代要跟进的事（不进微信）…"
                    : "📌 \(query)▏"
            } else {
                promptLabel.text = trimmed.isEmpty
                    ? "🐶 私密问军师（不进微信框）…"
                    : "🐶 \(query)▏"
            }
            promptLabel.font = .systemFont(ofSize: 12.5, weight: trimmed.isEmpty ? .medium : .semibold)
            promptLabel.textColor = trimmed.isEmpty ? GoutouTheme.secondary : GoutouTheme.text
            promptLabel.lineBreakMode = .byTruncatingHead
            promptLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
            promptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            privateInputBar.addArrangedSubview(promptLabel)

            if isGoalMode || notePerson != nil {
                let goalBtn = NineKeyButton(type: .custom)
                goalBtn.setTitle(notePerson != nil ? "记下" : "定目标", for: .normal)
                goalBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
                goalBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                goalBtn.applyStyle(
                    background: trimmed.isEmpty ? GoutouTheme.panelControl : GoutouTheme.brand,
                    cornerRadius: 12,
                    foreground: trimmed.isEmpty ? GoutouTheme.secondary : .white
                )
                goalBtn.accessibilityLabel = notePerson != nil ? "记下" : "确认记下跟进目标"
                goalBtn.isEnabled = !trimmed.isEmpty
                goalBtn.setContentHuggingPriority(.required, for: .horizontal)
                goalBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
                goalBtn.addTarget(self, action: notePerson != nil ? #selector(didTapSubmitPrivateAgent) : #selector(didTapSubmitPrivateGoal), for: .touchUpInside)
                privateInputBar.addArrangedSubview(goalBtn)
            } else {
                let goalBtn = NineKeyButton(type: .custom)
                goalBtn.setTitle("定目标", for: .normal)
                goalBtn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .semibold)
                goalBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)
                goalBtn.applyStyle(
                    background: trimmed.isEmpty ? GoutouTheme.panelControl : GoutouTheme.brand.withAlphaComponent(0.14),
                    cornerRadius: 12,
                    foreground: trimmed.isEmpty ? GoutouTheme.secondary : GoutouTheme.brand
                )
                goalBtn.accessibilityLabel = "设为跟进目标"
                goalBtn.isEnabled = !trimmed.isEmpty
                goalBtn.setContentHuggingPriority(.required, for: .horizontal)
                goalBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
                goalBtn.addTarget(self, action: #selector(didTapSubmitPrivateGoal), for: .touchUpInside)
                privateInputBar.addArrangedSubview(goalBtn)

                let sendBtn = NineKeyButton(type: .custom)
                sendBtn.setTitle("问军师", for: .normal)
                sendBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
                sendBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                sendBtn.applyStyle(
                    background: trimmed.isEmpty ? GoutouTheme.panelControl : GoutouTheme.brand,
                    cornerRadius: 12,
                    foreground: trimmed.isEmpty ? GoutouTheme.secondary : .white
                )
                sendBtn.accessibilityLabel = "私密发给军师"
                sendBtn.isEnabled = !trimmed.isEmpty
                sendBtn.setContentHuggingPriority(.required, for: .horizontal)
                sendBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
                sendBtn.addTarget(self, action: #selector(didTapSubmitPrivateAgent), for: .touchUpInside)
                privateInputBar.addArrangedSubview(sendBtn)
            }

        case .backCorrection(let fromText, let toText, let canUndo):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .custom)
            if canUndo {
                pill.setTitle("↩︎ 撤销改回「\(fromText)」", for: .normal)
                pill.applyStyle(
                    background: GoutouTheme.panelControl,
                    cornerRadius: 13,
                    foreground: GoutouTheme.text
                )
                pill.addTarget(self, action: #selector(didTapUndoBackCorrection), for: .touchUpInside)
            } else {
                pill.setTitle("✏️ \(fromText) → \(toText)", for: .normal)
                pill.applyStyle(
                    background: GoutouTheme.brand.withAlphaComponent(0.16),
                    cornerRadius: 13,
                    foreground: GoutouTheme.brand
                )
                pill.layer.borderWidth = 0.8
                pill.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.45).cgColor
                pill.addTarget(self, action: #selector(didTapAcceptBackCorrection), for: .touchUpInside)
            }
            pill.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            pill.contentEdgeInsets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
            pill.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            pill.alpha = 0.65
            smartStack.addArrangedSubview(pill)
            UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                pill.transform = .identity
                pill.alpha = 1.0
            }

            let hint = UILabel()
            hint.text = canUndo ? "已替换" : "点一下原地修正"
            hint.font = .systemFont(ofSize: 11.5, weight: .medium)
            hint.textColor = GoutouTheme.secondary
            smartStack.addArrangedSubview(hint)

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissBackCorrection))
            close.accessibilityLabel = "保持原字"
            smartStack.addArrangedSubview(close)
            smartScroll.setContentOffset(.zero, animated: false)

        case .streamingReplies(let personName, let items, let isStillStreaming, let isRewrite):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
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

            for (idx, text) in items.prefix(4).enumerated() {
                let btn = NineKeyButton(type: .custom)
                let cleanedDisplay = text
                    .replacingOccurrences(of: "||", with: " · ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let short = cleanedDisplay.count > 26 ? String(cleanedDisplay.prefix(25)) + "…" : cleanedDisplay
                btn.setTitle(short, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
                btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
                btn.applyStyle(
                    background: idx == 0 ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    cornerRadius: 13,
                    foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                )
                btn.layer.borderWidth = 0.5
                btn.layer.borderColor = (idx == 0 ? GoutouTheme.brand.withAlphaComponent(0.32) : GoutouTheme.divider.withAlphaComponent(0.22)).cgColor
                btn.tag = idx
                btn.addTarget(self, action: #selector(didTapSmartReply(_:)), for: .touchUpInside)
                smartStack.addArrangedSubview(btn)
            }

            if isStillStreaming {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.transform = CGAffineTransform(scaleX: 0.62, y: 0.62)
                spinner.color = GoutouTheme.brand
                spinner.startAnimating()
                smartStack.addArrangedSubview(spinner)
            } else {
                let regen = makePill(title: "↻", accent: false, action: #selector(didTapRegenerate))
                regen.accessibilityLabel = "换一批回复"
                smartStack.addArrangedSubview(regen)
            }
            if !wasStreamingReplies {
                smartScroll.setContentOffset(.zero, animated: false)
            }

        case .inlineDiff(let reasonBadge, let badSpan, let replacementSpan, let canUndo):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .custom)
            if canUndo {
                pill.setTitle("↩︎ 撤回改回「\(badSpan)」", for: .normal)
                pill.accessibilityIdentifier = "topBar.inlineDiff.undo"
                pill.accessibilityLabel = "撤回原位替换"
                pill.applyStyle(
                    background: GoutouTheme.panelControl,
                    cornerRadius: 13,
                    foreground: GoutouTheme.text
                )
                pill.addTarget(self, action: #selector(didTapUndoInlineDiff), for: .touchUpInside)
            } else {
                pill.setTitle("⚡ \(badSpan) → \(replacementSpan)", for: .normal)
                pill.accessibilityIdentifier = "topBar.inlineDiff.accept"
                pill.accessibilityLabel = "原位替换为\(replacementSpan)"
                pill.applyStyle(
                    background: UIColor(goutouHex: 0x07C160),
                    cornerRadius: 13,
                    foreground: .white
                )
                pill.addTarget(self, action: #selector(didTapAcceptInlineDiff), for: .touchUpInside)
            }
            pill.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
            pill.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            smartStack.addArrangedSubview(pill)

            let hint = UILabel()
            hint.text = canUndo ? "已原位替换" : "\(reasonBadge) · 点此秒换"
            hint.font = .systemFont(ofSize: 11, weight: .semibold)
            hint.textColor = GoutouTheme.secondary
            smartStack.addArrangedSubview(hint)

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissInlineDiff))
            close.accessibilityLabel = "关闭原位替换建议"
            smartStack.addArrangedSubview(close)
            smartScroll.setContentOffset(.zero, animated: false)

        case .ghostTab(let badge, let previewSuffix, let canUndo):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .custom)
            if canUndo {
                pill.setTitle("↩ 撤回补全", for: .normal)
                pill.accessibilityIdentifier = "topBar.ghostTab.undo"
                pill.accessibilityLabel = "撤回刚才的幽灵补全"
                pill.applyStyle(
                    background: GoutouTheme.panelControl,
                    cornerRadius: 13,
                    foreground: GoutouTheme.text
                )
                pill.addTarget(self, action: #selector(didTapUndoGhostTab), for: .touchUpInside)
            } else {
                let shortPreview = previewSuffix.count > 18 ? "\(String(previewSuffix.prefix(18)))…" : previewSuffix
                pill.setTitle("⇥ \(shortPreview)", for: .normal)
                pill.accessibilityIdentifier = "topBar.ghostTab.accept"
                pill.accessibilityLabel = "一键幽灵补全\(previewSuffix)"
                pill.applyStyle(
                    background: UIColor(goutouHex: 0x6366F1),
                    cornerRadius: 13,
                    foreground: .white
                )
                pill.addTarget(self, action: #selector(didTapAcceptGhostTab), for: .touchUpInside)
            }
            pill.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
            pill.contentEdgeInsets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            smartStack.addArrangedSubview(pill)

            let hint = UILabel()
            hint.text = canUndo ? "已补全" : "\(badge) · 点此接龙"
            hint.font = .systemFont(ofSize: 11, weight: .semibold)
            hint.textColor = GoutouTheme.secondary
            smartStack.addArrangedSubview(hint)

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissGhostTab))
            close.accessibilityLabel = "关闭幽灵补全建议"
            smartStack.addArrangedSubview(close)
            smartScroll.setContentOffset(.zero, animated: false)

        case .slashPalette(let prefix, let canExecute):
            if heightConstraint?.constant != activeBarHeight { heightConstraint?.constant = activeBarHeight }
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            if canExecute {
                let runBtn = NineKeyButton(type: .custom)
                runBtn.setTitle("⚡ 执行", for: .normal)
                runBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
                runBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                runBtn.applyStyle(background: GoutouTheme.brand, cornerRadius: 12, foreground: .white)
                runBtn.accessibilityLabel = "立即执行当前斜杠指令"
                runBtn.addTarget(self, action: #selector(didTapRunSlashCommand), for: .touchUpInside)
                smartStack.addArrangedSubview(runBtn)
            }

            let catalog: [(title: String, cmd: String)] = [
                ("🎙️ /嘴替", "/嘴替 "),
                ("💻 /算", "/算 "),
                ("🐝 /蜂群", "/蜂群 "),
                ("🗺️ /规划", "/规划 "),
                ("🔎 /调研", "/调研 "),
                ("⚖️ /风险", "/风险 "),
                ("🧩 /目标", "/目标 "),
                ("🌙 /做梦", "/做梦"),
                ("🛠️ /造工具", "/造工具 "),
            ]
            let lowerPrefix = prefix.replacingOccurrences(of: "／", with: "/").lowercased()
            let filtered = catalog.filter { item in
                lowerPrefix.count <= 1 || item.cmd.lowercased().hasPrefix(lowerPrefix) || item.title.lowercased().contains(lowerPrefix)
            }
            let shown = filtered.isEmpty ? catalog : filtered
            for entry in shown {
                let chip = NineKeyButton(type: .custom)
                chip.setTitle(entry.title, for: .normal)
                chip.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                chip.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
                chip.payload = entry.cmd
                chip.applyStyle(background: GoutouTheme.card, cornerRadius: 12, foreground: GoutouTheme.text)
                chip.layer.borderWidth = 0.5
                chip.layer.borderColor = GoutouTheme.brand.withAlphaComponent(0.28).cgColor
                chip.addTarget(self, action: #selector(didTapSlashChip(_:)), for: .touchUpInside)
                smartStack.addArrangedSubview(chip)
            }
            smartScroll.setContentOffset(.zero, animated: false)
        }
    }

    /// 微信输入法经典候选栏（v5.0.17 零闪烁升级：.custom 零动画按钮 + CATransaction 原子差分 + 复用池）
    private func rebuildCandidates(_ candidates: [String], isAssociation: Bool = false) {
        if associationTagLabel.isHidden != !isAssociation {
            associationTagLabel.isHidden = !isAssociation
        }
        associationTagLabel.textColor = GoutouTheme.secondary
        associationTagLabel.backgroundColor = GoutouTheme.panelControl.withAlphaComponent(0.75)

        let count = candidates.count
        while candidateButtonsPool.count < count {
            let idx = candidateButtonsPool.count
            if idx > 0 {
                let sep = UIView()
                sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.28)
                sep.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: 0.5),
                    sep.heightAnchor.constraint(equalToConstant: 12),
                ])
                candidateDividersPool.append(sep)
                candidateStack.addArrangedSubview(sep)
            }
            let btn = NineKeyButton(type: .custom)
            btn.addTarget(self, action: #selector(didTapCandidate(_:)), for: .touchUpInside)
            let long = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressCandidate(_:)))
            long.minimumPressDuration = 0.8
            btn.addGestureRecognizer(long)
            candidateButtonsPool.append(btn)
            candidateStack.addArrangedSubview(btn)
        }

        let insets = UIEdgeInsets(top: isAssociation ? 4 : 2, left: 12, bottom: isAssociation ? 4 : 2, right: 12)
        let primaryFont = UIFont.systemFont(ofSize: 17.5, weight: .semibold)
        let secondaryFont = UIFont.systemFont(ofSize: 16, weight: .medium)
        for idx in 0..<candidateButtonsPool.count {
            let btn = candidateButtonsPool[idx]
            let visible = idx < count
            if idx > 0 {
                let sep = candidateDividersPool[idx - 1]
                if sep.isHidden != !visible { sep.isHidden = !visible }
            }
            if btn.isHidden != !visible { btn.isHidden = !visible }
            guard visible else { continue }

            let word = candidates[idx]
            if btn.payload != word {
                btn.setTitle(word, for: .normal)
                btn.payload = word
            }
            let targetFont = (idx == 0) ? primaryFont : secondaryFont
            if btn.titleLabel?.font != targetFont {
                btn.titleLabel?.font = targetFont
            }
            if btn.contentEdgeInsets != insets {
                btn.contentEdgeInsets = insets
            }
            btn.applyStyle(
                background: .clear,
                cornerRadius: 6,
                foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
        }

        candidateStack.layoutIfNeeded()
        if candidateScroll.contentOffset.x != 0 {
            candidateScroll.setContentOffset(.zero, animated: false)
        }
    }

    private func clearSmartStack() {
        for v in smartStack.arrangedSubviews {
            smartStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
    }

    private func makePill(title: String, accent: Bool, action: Selector) -> NineKeyButton {
        let btn = NineKeyButton(type: .custom)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        btn.applyStyle(
            background: accent ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 11,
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

    @objc private func didTapClipboardHistory() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapClipboardHistory(self)
    }

    @objc private func didTapLiveContactPill() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapLiveContactPill(self)
    }

    @objc private func didTapLiveContactChip(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let name = sender.payload, !name.isEmpty else { return }
        delegate?.weTypeTopBar(self, didSelectLiveContact: name)
    }

    @objc private func didTapAskRelation() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapAskRelation(self)
    }

    @objc private func didTapRelation(_ sender: NineKeyButton) {
        guard let relation = sender.payload, case .relationPicker(let name) = currentState else { return }
        GoutouHaptics.selection()
        delegate?.weTypeTopBar(self, didPickRelation: relation, forContact: name)
    }

    @objc private func didTapWhoReply(_ sender: NineKeyButton) {
        guard let name = sender.payload, case .whoPicker(let items) = currentState,
              let reply = items.first(where: { $0.name == name })?.reply else { return }
        GoutouHaptics.medium()
        delegate?.weTypeTopBar(self, didPickReply: reply, forContact: name)
    }

    @objc private func didTapRefreshLiveContacts() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapRefreshLiveContacts(self)
    }

    @objc private func didTapDismissContactSwitcher() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissContactSwitcher(self)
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

    @objc private func didTapIntimacyBadge() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapIntimacyBadge(self)
    }

    @objc private func didTapCandidate(_ sender: NineKeyButton) {
        GoutouHaptics.selection()
        guard let word = sender.payload else { return }
        delegate?.weTypeTopBar(self, didSelectCandidate: word)
    }

    @objc private func didLongPressCandidate(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let word = (gesture.view as? NineKeyButton)?.payload else { return }
        delegate?.weTypeTopBar(self, didLongPressCandidate: word)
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

    @objc private func didTapWhisperAction() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapWhisperAction(self)
    }

    @objc private func didTapDismissWhisper() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissWhisper(self)
    }

    @objc private func didTapSubmitPrivateAgent() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidSubmitPrivateAgentQuery(self)
    }

    @objc private func didTapSubmitPrivateGoal() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidSubmitPrivateGoal(self)
    }

    @objc private func didTapCancelPrivateAgent() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidCancelPrivateAgentInput(self)
    }

    @objc private func didTapAcceptBackCorrection() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapAcceptBackCorrection(self)
    }

    @objc private func didTapUndoBackCorrection() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapUndoBackCorrection(self)
    }

    @objc private func didTapDismissBackCorrection() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissBackCorrection(self)
    }

    @objc private func didTapAcceptInlineDiff() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapAcceptInlineDiff(self)
    }

    @objc private func didTapUndoInlineDiff() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapUndoInlineDiff(self)
    }

    @objc private func didTapDismissInlineDiff() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissInlineDiff(self)
    }

    @objc private func didTapAcceptGhostTab() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapAcceptGhostTab(self)
    }

    @objc private func didTapUndoGhostTab() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapUndoGhostTab(self)
    }

    @objc private func didTapDismissGhostTab() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidDismissGhostTab(self)
    }

    @objc private func didTapRegenerate() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapRegenerate(self)
    }

    @objc private func didTapRetry() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapRetry(self)
    }

    @objc private func didTapSlashChip(_ sender: NineKeyButton) {
        GoutouHaptics.light()
        guard let cmd = sender.payload else { return }
        delegate?.weTypeTopBar(self, didSelectSlashCommand: cmd)
    }

    @objc private func didTapRunSlashCommand() {
        GoutouHaptics.medium()
        delegate?.weTypeTopBarDidTapRunSlashCommand(self)
    }
}
