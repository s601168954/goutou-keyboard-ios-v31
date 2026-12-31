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
}

extension WeTypeTopBarDelegate {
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
}

final class WeTypeTopBarView: UIView {

    enum DisplayState: Equatable {
        case toolbar(
            personName: String?,
            hasUnreadSmartReply: Bool,
            intimacyBadge: String? = nil,
            stopLossLevel: Int = 0,
            directShortcutURL: URL? = nil
        )
        case composing(pinyin: String, candidates: [String], expanded: Bool)
        case loading(String)
        case smartReplies(personName: String?, items: [String], isRewrite: Bool, intimacyScore: Int? = nil)
        case notice(String)
        /// v5.0.0：活体副驾驶「军师耳语条」（严格恒定 38pt 零跳动，踩坑/大白话想法/续写/待发胶囊时静默浮现）
        case whisper(badge: String, isRisk: Bool, accentHex: UInt32)
        /// v5.0.0 / v5.0.3：键盘内「私密问军师 / 交代跟进目标」输入条（打字绝不进入微信输入框，严格 44pt 零跳动）
        case privateAgentInput(query: String, isGoalMode: Bool = false)
        /// v5.0.2 (P2)：本地 <5ms 后文同音回溯改字极轻胶囊（点击原地修正，支持一步撤销，恒定 44pt 零跳动）
        case backCorrection(from: String, to: String, canUndo: Bool)
        /// v5.0.2 (P1)：键盘直连真 SSE 流式候选（首句到达即刻可点，右侧柔和呼吸态等待后续候选）
        case streamingReplies(personName: String?, items: [String], isStillStreaming: Bool, isRewrite: Bool)
        /// v5.0.7：Cursor Tab 级 44pt 顶栏原位外科手术 Diff（不弹抽屉，1 点原地只换踩雷词 + 5s 撤回）
        case inlineDiff(reasonBadge: String, badSpan: String, replacementSpan: String, canUndo: Bool)
        /// v5.0.8：Cursor Tab 级 44pt 顶栏语义/旧梗幽灵续写（1 点直接追加补全 + 5s 撤回，恒定 44pt 零跳动）
        case ghostTab(badge: String, previewSuffix: String, canUndo: Bool)
        /// v5.0.9：零记忆 `/` 超级终端命令可视化托盘（输入 `/` 自动浮出全部快捷指令芯片，恒定 44pt 零跳动）
        case slashPalette(prefix: String, canExecute: Bool)
    }

    /// 统一恒定 44pt 苹果/微信标准顶栏高度：空闲 / 拼字 / 联想 / 耳语 / 私密问答切换全程零跳动，同时彻底告别 23pt 矮小候选误触！
    static let fixedHeight: CGFloat = 44
    static let idleHeight: CGFloat = fixedHeight
    static let composingHeight: CGFloat = fixedHeight
    static let smartHeight: CGFloat = fixedHeight

    weak var delegate: WeTypeTopBarDelegate?

    private var heightConstraint: NSLayoutConstraint?

    private let toolbarContainer = UIView()
    private let composingContainer = UIView()
    private let smartContainer = UIView()

    // Toolbar controls (极简防越界排布：唯一狗头菜单 + 实时亲密度微胶囊 + 4 核心工具 + 纯净向下箭头收起)
    private let brandButton = NineKeyButton(type: .system)
    private let intimacyBadgeButton = NineKeyButton(type: .system)
    private let toolsStack = UIStackView()
    private let nextSlotContainer = UIView()
    private let nextIconButton = NineKeyButton(type: .system)
    private let nextSwiftUILink = KeyboardSwiftUILinkHost()
    private let nextUnreadDot = UIView()
    private let rewriteButton = NineKeyButton(type: .system)
    private let clipButton = NineKeyButton(type: .system)
    private let emojiButton = NineKeyButton(type: .system)
    private let dismissButton = NineKeyButton(type: .system)

    // Composing controls (13pt 纯字母拼音条 + 24pt 纯汉字候选条；纯联想时自动占满 38pt 单行)
    private let pinyinLabel = UILabel()
    private let pinyinDivider = UIView()
    private var pinyinHeightConstraint: NSLayoutConstraint?
    private var pinyinDividerHeightConstraint: NSLayoutConstraint?
    private let candidateScroll = UIScrollView()
    private let candidateStack = UIStackView()
    private let expandButton = NineKeyButton(type: .system)
    /// 候选栏控件复用池：快速连打时零销毁、零重建 UIButton/约束，消除主线程 Auto Layout 卡顿
    private let associationTagLabel = UILabel()
    private var candidateButtonsPool: [NineKeyButton] = []
    private var candidateDividersPool: [UIView] = []

    // Smart reply / loading / notice controls
    private let smartScroll = UIScrollView()
    private let smartStack = UIStackView()
    private let smartMentorButton = NineKeyButton(type: .system)
    private var smartScrollTrailingWithMentor: NSLayoutConstraint?
    private var smartScrollTrailingFull: NSLayoutConstraint?
    /// v5.0.9：私密输入专用非滚动定宽栏，确保「定目标 / 问军师」按钮永不被长文本顶出屏幕外！
    private let privateInputBar = UIStackView()

    private var currentReplies: [String] = []
    private var currentIsRewrite = false
    private var currentState: DisplayState = .toolbar(personName: nil, hasUnreadSmartReply: false)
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

    private func setupToolbarContainer() {
        // 左上角：唯一狗头菜单键（28pt 圆形，点开切换九宫格/26键/英文/剪贴板/皮肤，长按直进军师工作台）
        brandButton.setTitle("🐶", for: .normal)
        brandButton.titleLabel?.font = .systemFont(ofSize: 15)
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 14)
        brandButton.accessibilityLabel = "狗头快捷菜单"
        brandButton.addTarget(self, action: #selector(didTapBrand), for: .touchUpInside)
        let brandLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressBrand(_:)))
        brandLong.minimumPressDuration = 0.35
        brandButton.addGestureRecognizer(brandLong)
        brandButton.translatesAutoresizingMaskIntoConstraints = false

        // 实时 AI 亲密度 & 恋爱阶段微胶囊（点开直达工作台「关系」页）
        intimacyBadgeButton.setTitle("0° 破冰", for: .normal)
        intimacyBadgeButton.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        intimacyBadgeButton.titleLabel?.lineBreakMode = .byTruncatingTail
        intimacyBadgeButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        intimacyBadgeButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.14), cornerRadius: 12, foreground: GoutouTheme.brand)
        intimacyBadgeButton.accessibilityLabel = "当前亲密度与关系推进"
        intimacyBadgeButton.addTarget(self, action: #selector(didTapIntimacyBadge), for: .touchUpInside)
        intimacyBadgeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        intimacyBadgeButton.setContentHuggingPriority(.required, for: .horizontal)
        intimacyBadgeButton.translatesAutoresizingMaskIntoConstraints = false

        // 中间 4 个克制清晰的线性图标（高对比易点，全高 38pt 触控热区）
        configureIconButton(nextIconButton, symbol: "bolt.circle.fill", size: 18.5, tint: GoutouTheme.brand, action: #selector(didTapQuickNext))
        nextIconButton.accessibilityLabel = "一键识屏出回复"
        nextIconButton.translatesAutoresizingMaskIntoConstraints = false

        nextSwiftUILink.isHidden = true
        nextSwiftUILink.translatesAutoresizingMaskIntoConstraints = false
        nextSlotContainer.translatesAutoresizingMaskIntoConstraints = false
        // v5.0.9：长按手势挂在外层容器，确保默认开启 SwiftUI 快捷指令 Link 时长按 ⚡ 也能直接触发剪贴板/上下文秒算！
        let nextLong = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressQuickNext(_:)))
        nextLong.minimumPressDuration = 0.4
        nextSlotContainer.addGestureRecognizer(nextLong)
        nextSlotContainer.addSubview(nextIconButton)
        nextSlotContainer.addSubview(nextSwiftUILink)

        nextUnreadDot.backgroundColor = UIColor.systemOrange
        nextUnreadDot.layer.cornerRadius = 3
        nextUnreadDot.isHidden = true
        nextUnreadDot.isUserInteractionEnabled = false
        nextUnreadDot.translatesAutoresizingMaskIntoConstraints = false
        nextSlotContainer.addSubview(nextUnreadDot)
        NSLayoutConstraint.activate([
            nextIconButton.leadingAnchor.constraint(equalTo: nextSlotContainer.leadingAnchor),
            nextIconButton.trailingAnchor.constraint(equalTo: nextSlotContainer.trailingAnchor),
            nextIconButton.topAnchor.constraint(equalTo: nextSlotContainer.topAnchor),
            nextIconButton.bottomAnchor.constraint(equalTo: nextSlotContainer.bottomAnchor),

            nextSwiftUILink.leadingAnchor.constraint(equalTo: nextSlotContainer.leadingAnchor),
            nextSwiftUILink.trailingAnchor.constraint(equalTo: nextSlotContainer.trailingAnchor),
            nextSwiftUILink.topAnchor.constraint(equalTo: nextSlotContainer.topAnchor),
            nextSwiftUILink.bottomAnchor.constraint(equalTo: nextSlotContainer.bottomAnchor),

            nextUnreadDot.widthAnchor.constraint(equalToConstant: 6),
            nextUnreadDot.heightAnchor.constraint(equalToConstant: 6),
            nextUnreadDot.topAnchor.constraint(equalTo: nextSlotContainer.topAnchor, constant: 4),
            nextUnreadDot.centerXAnchor.constraint(equalTo: nextSlotContainer.centerXAnchor, constant: 9),
        ])

        configureIconButton(rewriteButton, symbol: "wand.and.stars", size: 16.5, tint: GoutouTheme.text, action: #selector(didTapRewrite))
        rewriteButton.accessibilityLabel = "军师工作台与润色"

        configureIconButton(clipButton, symbol: "book.closed", size: 16, tint: GoutouTheme.text, action: #selector(didTapClipboard))
        clipButton.accessibilityLabel = "话题与话术锦囊"

        configureIconButton(emojiButton, symbol: "face.smiling", size: 17, tint: GoutouTheme.text, action: #selector(didTapEmoji))
        emojiButton.accessibilityLabel = "表情面板"

        toolsStack.axis = .horizontal
        toolsStack.spacing = 4
        toolsStack.distribution = .fillEqually
        toolsStack.alignment = .fill
        toolsStack.translatesAutoresizingMaskIntoConstraints = false
        for btn in [nextSlotContainer, rewriteButton, clipButton, emojiButton] {
            toolsStack.addArrangedSubview(btn)
        }

        // 最右侧：纯净向下箭头收起键盘
        configureIconButton(dismissButton, symbol: "chevron.down", size: 16, tint: GoutouTheme.secondary, action: #selector(didTapDismiss))
        dismissButton.accessibilityLabel = "收起键盘"
        dismissButton.translatesAutoresizingMaskIntoConstraints = false

        toolbarContainer.addSubview(brandButton)
        toolbarContainer.addSubview(intimacyBadgeButton)
        toolbarContainer.addSubview(toolsStack)
        toolbarContainer.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            brandButton.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor),
            brandButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            brandButton.widthAnchor.constraint(equalToConstant: 28),
            brandButton.heightAnchor.constraint(equalToConstant: 28),

            intimacyBadgeButton.leadingAnchor.constraint(equalTo: brandButton.trailingAnchor, constant: 6),
            intimacyBadgeButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            intimacyBadgeButton.heightAnchor.constraint(equalToConstant: 24),
            intimacyBadgeButton.widthAnchor.constraint(lessThanOrEqualToConstant: 98),

            dismissButton.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor),
            dismissButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: 30),
            dismissButton.heightAnchor.constraint(equalToConstant: 30),

            toolsStack.leadingAnchor.constraint(equalTo: intimacyBadgeButton.trailingAnchor, constant: 6),
            toolsStack.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -6),
            toolsStack.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
            toolsStack.bottomAnchor.constraint(equalTo: toolbarContainer.bottomAnchor),
        ])
    }

    private func setupComposingContainer() {
        composingContainer.isHidden = true

        // 顶部 14pt 拼音预览条（纯字母高对比亮色，纯联想态自动折叠让候选占满整栏 38pt）
        pinyinLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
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

        let pyH = pinyinLabel.heightAnchor.constraint(equalToConstant: 14)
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
        brandButton.applyStyle(background: GoutouTheme.brand.withAlphaComponent(0.15), cornerRadius: 14)
        nextIconButton.tintColor = GoutouTheme.brand
        rewriteButton.tintColor = GoutouTheme.text
        clipButton.tintColor = GoutouTheme.text
        emojiButton.tintColor = GoutouTheme.text
        dismissButton.tintColor = GoutouTheme.secondary
        pinyinLabel.textColor = GoutouTheme.candidatePrimaryText
        smartMentorButton.applyStyle(background: GoutouTheme.brand, cornerRadius: 13, foreground: .white)
        lastCandidateSignature = ""
        render(currentState)
    }

    func render(_ state: DisplayState) {
        let prevWasStreaming: Bool = {
            if case .streamingReplies = currentState { return true }
            return false
        }()
        wasStreamingReplies = prevWasStreaming
        currentState = state
        privateInputBar.isHidden = true
        smartScroll.isHidden = false

        switch state {
        case .toolbar(let personName, let hasUnread, let intimacyBadge, let stopLossLevel, let directShortcutURL):
            heightConstraint?.constant = Self.idleHeight
            toolbarContainer.isHidden = false
            composingContainer.isHidden = true
            smartContainer.isHidden = true
            nextUnreadDot.isHidden = !hasUnread
            // v5.0.9：只要启用了快捷指令 URL 就始终保持 SwiftUI Link 可点（橙点浮于其上提示剪贴板有新消息），
            // 彻底杜绝普通复制剪贴板把 SwiftUI Link 藏掉导致旧 openURL 失效的坑！
            if let shortcutURL = directShortcutURL {
                nextSwiftUILink.isHidden = false
                nextIconButton.isHidden = true
                let tintColor = Color(GoutouTheme.brand)
                nextSwiftUILink.configure(
                    url: shortcutURL,
                    signature: "bolt_\(GoutouTheme.activeSkin.rawValue)",
                    onTap: { [weak self] in
                        guard let self else { return }
                        self.delegate?.weTypeTopBarDidTriggerDirectShortcut(self)
                    }
                ) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.system(size: 18.5, weight: .medium))
                        .foregroundStyle(tintColor)
                }
            } else {
                nextSwiftUILink.isHidden = true
                nextIconButton.isHidden = false
            }
            // v5.0.9：未绑定联系人或无分数时显示克制中性的「军师」，告别冷冰冰的「0° 破冰」
            let badgeText: String
            if let b = intimacyBadge, !b.isEmpty {
                badgeText = b
            } else if personName == nil {
                badgeText = "军师"
            } else {
                badgeText = "0° 破冰"
            }
            intimacyBadgeButton.setTitle(badgeText, for: .normal)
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
            intimacyBadgeButton.applyStyle(
                background: badgeTint.withAlphaComponent(stopLossLevel >= 2 ? 0.20 : 0.14),
                cornerRadius: 11,
                foreground: badgeTint
            )

        case .composing(let pinyin, let candidates, let expanded):
            let isAssociationOnly = (pinyin == "联想")
            let visibleCandidates = candidates.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            // 硬不变量：绝不渲染「联想 ×」空白栏！
            if isAssociationOnly && visibleCandidates.isEmpty {
                heightConstraint?.constant = Self.idleHeight
                toolbarContainer.isHidden = false
                composingContainer.isHidden = true
                smartContainer.isHidden = true
                return
            }
            heightConstraint?.constant = Self.composingHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = false
            smartContainer.isHidden = true
            pinyinLabel.isHidden = isAssociationOnly
            pinyinDivider.isHidden = isAssociationOnly
            pinyinHeightConstraint?.constant = isAssociationOnly ? 0 : 15
            pinyinDividerHeightConstraint?.constant = isAssociationOnly ? 0 : 0.5
            pinyinLabel.text = isAssociationOnly ? "" : GoutouIMEInvariantGuard.sanitizePinyinPreview(pinyin)
            let imgName = isAssociationOnly ? "xmark" : (expanded ? "chevron.up" : "chevron.down")
            let cfg = UIImage.SymbolConfiguration(pointSize: isAssociationOnly ? 12 : 14, weight: .semibold)
            expandButton.setImage(UIImage(systemName: imgName, withConfiguration: cfg), for: .normal)
            expandButton.accessibilityLabel = isAssociationOnly ? "关闭联想" : "展开更多候选词"

            let sig = pinyin + "#" + visibleCandidates.joined(separator: "|")
            if sig != lastCandidateSignature {
                lastCandidateSignature = sig
                rebuildCandidates(visibleCandidates, isAssociation: isAssociationOnly)
            }

        case .loading(let text):
            heightConstraint?.constant = Self.smartHeight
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

        case .smartReplies(let personName, let items, let isRewrite, let intimacyScore):
            heightConstraint?.constant = Self.smartHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(true)
            currentReplies = items
            currentIsRewrite = isRewrite
            clearSmartStack()

            let close = makePill(title: "✕", accent: false, action: #selector(didTapDismissReplies))
            smartStack.addArrangedSubview(close)

            if let score = intimacyScore, !isRewrite {
                let shortName = String((personName ?? "").prefix(5))
                let title = shortName.isEmpty ? "\(score)°" : "\(shortName) \(score)°"
                let badge = makePill(title: title, accent: false, action: #selector(didTapIntimacyBadge))
                badge.accessibilityLabel = "\(personName ?? "")，亲密度估算 \(score) 度，查看关系"
                smartStack.addArrangedSubview(badge)
            } else if let personName, !personName.isEmpty {
                let badge = UILabel()
                badge.text = isRewrite ? "润色" : personName
                badge.font = .systemFont(ofSize: 11, weight: .semibold)
                badge.textColor = GoutouTheme.brand
                smartStack.addArrangedSubview(badge)
            }

            // 纯净候选回复胶囊，支持多条横向滑动，隐藏 || 拆条标记并绝不加任何数字序号
            for (idx, text) in items.prefix(6).enumerated() {
                let btn = NineKeyButton(type: .system)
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

            let regen = makePill(title: "↻", accent: false, action: #selector(didTapRegenerate))
            regen.accessibilityLabel = "换一批回复"
            smartStack.addArrangedSubview(regen)
            smartScroll.setContentOffset(.zero, animated: false)

        case .notice(let message):
            heightConstraint?.constant = Self.smartHeight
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

        case .whisper(let badge, let isRisk, let accentHex):
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let accent = UIColor(goutouHex: accentHex)
            let brand = NineKeyButton(type: .system)
            brand.setTitle("🐶", for: .normal)
            brand.titleLabel?.font = .systemFont(ofSize: 14)
            brand.contentEdgeInsets = UIEdgeInsets(top: 3, left: 6, bottom: 3, right: 6)
            brand.applyStyle(background: accent.withAlphaComponent(0.16), cornerRadius: 12)
            brand.addTarget(self, action: #selector(didTapOpenMentor), for: .touchUpInside)
            smartStack.addArrangedSubview(brand)

            let cueBtn = NineKeyButton(type: .system)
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

        case .privateAgentInput(let query, let isGoalMode):
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            smartScroll.isHidden = true
            privateInputBar.isHidden = false
            clearPrivateInputBar()

            let cancelBtn = makePill(title: "←", accent: false, action: #selector(didTapCancelPrivateAgent))
            cancelBtn.accessibilityLabel = isGoalMode ? "退出私密目标输入" : "退出私密问军师"
            cancelBtn.setContentHuggingPriority(.required, for: .horizontal)
            cancelBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
            privateInputBar.addArrangedSubview(cancelBtn)

            let promptLabel = UILabel()
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if isGoalMode {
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

            if isGoalMode {
                let goalBtn = NineKeyButton(type: .system)
                goalBtn.setTitle("定目标", for: .normal)
                goalBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
                goalBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
                goalBtn.applyStyle(
                    background: trimmed.isEmpty ? GoutouTheme.panelControl : GoutouTheme.brand,
                    cornerRadius: 12,
                    foreground: trimmed.isEmpty ? GoutouTheme.secondary : .white
                )
                goalBtn.accessibilityLabel = "确认记下跟进目标"
                goalBtn.isEnabled = !trimmed.isEmpty
                goalBtn.setContentHuggingPriority(.required, for: .horizontal)
                goalBtn.setContentCompressionResistancePriority(.required, for: .horizontal)
                goalBtn.addTarget(self, action: #selector(didTapSubmitPrivateGoal), for: .touchUpInside)
                privateInputBar.addArrangedSubview(goalBtn)
            } else {
                let goalBtn = NineKeyButton(type: .system)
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

                let sendBtn = NineKeyButton(type: .system)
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
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .system)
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
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(true)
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
                let btn = NineKeyButton(type: .system)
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
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .system)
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
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            let pill = NineKeyButton(type: .system)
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
            heightConstraint?.constant = Self.fixedHeight
            toolbarContainer.isHidden = true
            composingContainer.isHidden = true
            smartContainer.isHidden = false
            setSmartMentorVisible(false)
            clearSmartStack()

            if canExecute {
                let runBtn = NineKeyButton(type: .system)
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
                let chip = NineKeyButton(type: .system)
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

    /// 微信输入法经典候选栏：纯汉字、零数字、首词无背景填充（纯净品牌色加粗）、复用按钮池零卡顿
    private func rebuildCandidates(_ candidates: [String], isAssociation: Bool = false) {
        associationTagLabel.isHidden = !isAssociation
        associationTagLabel.textColor = GoutouTheme.secondary
        associationTagLabel.backgroundColor = GoutouTheme.panelControl.withAlphaComponent(0.75)

        let count = candidates.count
        // 按需扩充复用池（上限 32），打字期间绝不销毁重建视图
        while candidateButtonsPool.count < count {
            let idx = candidateButtonsPool.count
            if idx > 0 {
                let sep = UIView()
                sep.backgroundColor = GoutouTheme.divider.withAlphaComponent(0.28)
                sep.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: 0.5),
                    sep.heightAnchor.constraint(equalToConstant: 13),
                ])
                candidateDividersPool.append(sep)
                candidateStack.addArrangedSubview(sep)
            }
            let btn = NineKeyButton(type: .system)
            btn.addTarget(self, action: #selector(didTapCandidate(_:)), for: .touchUpInside)
            candidateButtonsPool.append(btn)
            candidateStack.addArrangedSubview(btn)
        }

        let insets = UIEdgeInsets(top: isAssociation ? 6 : 3, left: 13, bottom: isAssociation ? 6 : 3, right: 13)
        for idx in 0..<candidateButtonsPool.count {
            let btn = candidateButtonsPool[idx]
            let visible = idx < count
            if idx > 0 {
                candidateDividersPool[idx - 1].isHidden = !visible
            }
            btn.isHidden = !visible
            guard visible else { continue }

            let word = candidates[idx]
            if btn.payload != word {
                UIView.performWithoutAnimation {
                    btn.setTitle(word, for: .normal)
                }
                btn.payload = word
            }
            btn.titleLabel?.font = .systemFont(ofSize: idx == 0 ? 19 : 17.5, weight: idx == 0 ? .semibold : .medium)
            btn.contentEdgeInsets = insets
            // 首候选高对比亮翠加粗，其余候选纯白/纯黑清晰可读
            btn.applyStyle(
                background: .clear,
                cornerRadius: 6,
                foreground: idx == 0 ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
        }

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

    @objc private func didTapIntimacyBadge() {
        GoutouHaptics.light()
        delegate?.weTypeTopBarDidTapIntimacyBadge(self)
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
