import UIKit

/// 军师面板的状态。控制器算，视图只负责画。
enum GoutouPanelState {
    case empty(banner: String?)
    case needsFullAccess(String)
    case loading
    case failed(summary: String, detail: String)
    case ready(GoutouResult)
    case needsConfig
}

/// 面板一次渲染需要的全部数据（控制器组装好丢进来）。
struct GoutouPanelSnapshot {
    var state: GoutouPanelState
    var segments: [GoutouSegment]
    var memory: [PersonMemory]
    var profiles: [GoutouPersonProfile]
    var activeProfileID: UUID
    var lastResult: GoutouResult?
    var configSummary: String
    var memoryNote: String?
    var memoryItems: [MemoryListItem] = []
    var memoryCounts: [MemoryListFilter: Int] = [:]
    var memoryFilter: MemoryListFilter = .all
    var memoryQuery: String = ""
    var memoryKeywords: [String] = []
    var memoryDetail: MemoryDetailModel? = nil
    var memoryEditDraft: MemoryEditDraft? = nil
    var memoryPendingDeleteID: UUID? = nil
    var sharedChat: SharedChatSnapshot? = nil
    var automaticChatNotice: String? = nil
    var sharedChatError: String? = nil
    var activeRecognizedChat: RecognizedChatContext? = nil
    var pendingSharedChat: PendingSharedChatUpdate? = nil
    var recognizedChatAnalysis: RecognizedChatAnalysisState = .idle
}

enum GoutouPanelAction {
    case back
    /// 兼容旧代码保留，v5.0.3 新设置页 UI 绝不触发剪贴板导入。
    case importConfig
    /// v5.0.3：键盘设置页独立本机配置子视图确认保存后发给控制器。
    case saveLocalConfig(GoutouConfig)
    case readAppGroupProbe
    case readRecognizedChat
    case useLatestSharedChat
    case useRecognizedChat
    case cancelRecognizedChatUse
    case analyzeRecognizedChat
    case cancelRecognizedChatAnalysis
    case insertRecognizedReply(String)
    case clearConfig
    case addSegment(GoutouSpeaker)
    case deleteSegment(Int)
    case importMemory
    case setMemoryFilter(MemoryListFilter)
    case setMemoryQuery(String)
    case searchMemoryFromClipboard
    case openMemory(UUID)
    case closeMemoryDetail
    case archiveMemory(UUID)
    case unarchiveMemory(UUID)
    case confirmMemory(UUID)
    case beginMemoryEdit(UUID)
    case cancelMemoryEdit
    case useClipboardForMemoryContent
    case cycleMemoryCategory
    case cycleMemoryImportance
    case saveMemoryEdit(UUID)
    case requestDeleteMemory(UUID)
    case cancelDeleteMemory
    case confirmDeleteMemory(UUID)
    case selectProfile(UUID)
    case createProfile
    case deleteProfile(UUID)
    case renameProfile(UUID)
    case analyze
    case cancel
    case clearSegments
    case copyFullAccessSteps
    case insertReply(String)
}

protocol GoutouPanelViewDelegate: AnyObject {
    func goutouPanel(_ panel: GoutouPanelView, didTrigger action: GoutouPanelAction)
}

/// 军师面板（Apple 卡片极简风，浅/深色自适应，保持 302pt 紧凑高度与全部交互契约）。
final class GoutouPanelView: UIView {

    weak var delegate: GoutouPanelViewDelegate?

    static let fullAccessSteps = "设置 → 通用 → 键盘 → 狗头军师 → 允许完全访问"
    static let contextWarningLength = 4000

    private let topBarHeight: CGFloat = 32
    private let statusHeight: CGFloat = 24
    private let speakerHeight: CGFloat = 40
    private let spacing: CGFloat = 6
    private let padding: CGFloat = 8

    private let bodyScroll = UIScrollView()
    private let bodyStack = UIStackView()
    private let localConfigEditorView = GoutouLocalConfigEditorView()
    private var showsLocalConfigEditor = false
    private let settingsButton = NineKeyButton(type: .system)

    /// 供 UIKit 测试注入剪贴板读取器；默认读取系统剪贴板，且仅在用户手动点击字段「粘贴」时触发。
    var localConfigClipboardReader: () -> String? {
        get { localConfigEditorView.clipboardReader }
        set { localConfigEditorView.clipboardReader = newValue }
    }
    private let memoryButton = NineKeyButton(type: .system)
    private let profileButton = NineKeyButton(type: .system)
    private let analyzeButton = NineKeyButton(type: .system)
    private let analyzeSpinner = UIActivityIndicatorView(style: .medium)
    private let statusButton = NineKeyButton(type: .system)

    private var speakerButtons: [GoutouSpeaker: NineKeyButton] = [:]

    private var state: GoutouPanelState = .empty(banner: nil)
    private var segments: [GoutouSegment] = []
    private var memory: [PersonMemory] = []
    private var profiles: [GoutouPersonProfile] = []
    private var activeProfileID: UUID? = nil
    private var lastResult: GoutouResult?
    private var memoryNote: String?
    private var memoryItems: [MemoryListItem] = []
    private var memoryCounts: [MemoryListFilter: Int] = [:]
    private var memoryFilter: MemoryListFilter = .all
    private var memoryQuery = ""
    private var memoryKeywords: [String] = []
    private var memoryDetail: MemoryDetailModel?
    private var memoryEditDraft: MemoryEditDraft?
    private var memoryPendingDeleteID: UUID?
    private var configSummary = ""
    private var showsContextDetail = false
    private var contextListPage = 0
    private var contextTextPage = 0
    private var contextTextIndex: Int?
    private static let contextRowsPerPage = 4
    private var showsFailureDetail = false
    private var managingProfileID: UUID?
    private var confirmingDelete = false
    private var sharedChat: SharedChatSnapshot?
    private var automaticChatNotice: String?
    private var sharedChatError: String?
    private var activeRecognizedChat: RecognizedChatContext?
    private var pendingSharedChat: PendingSharedChatUpdate?
    private var recognizedChatAnalysis: RecognizedChatAnalysisState = .idle
    private enum Screen { case main, settings, memory, profiles, sharedChat, contextText }
    private var screen: Screen = .main

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 骨架

    private func setup() {
        backgroundColor = GoutouTheme.panelBackground
        localConfigEditorView.onCancel = { [weak self] in
            guard let self = self else { return }
            self.closeLocalConfigEditor()
            self.rebuildBody()
            self.bodyScroll.setContentOffset(.zero, animated: false)
        }
        localConfigEditorView.onConfirm = { [weak self] config in
            guard let self = self else { return }
            self.closeLocalConfigEditor()
            self.rebuildBody()
            self.bodyScroll.setContentOffset(.zero, animated: false)
            self.delegate?.goutouPanel(self, didTrigger: .saveLocalConfig(config))
        }

        let main = UIStackView(arrangedSubviews: [
            makeTopBar(),
            makeStatusRow(),
            makeSpeakerRow(),
            makeBodyArea(),
        ])
        main.axis = .vertical
        main.spacing = spacing
        main.translatesAutoresizingMaskIntoConstraints = false
        addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            main.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            main.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            main.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    private func makeTopBar() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: topBarHeight).isActive = true

        let back = makeKey(title: "‹ 键盘", background: GoutouTheme.panelControl, fontSize: 13, weight: .medium, action: #selector(didTapBack))

        profileButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        profileButton.applyStyle(background: GoutouTheme.card, cornerRadius: 10)
        profileButton.accessibilityLabel = "切换人物档案"
        profileButton.addTarget(self, action: #selector(didTapProfiles), for: .touchUpInside)

        settingsButton.setTitle("⚙ 设置", for: .normal)
        settingsButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        settingsButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 10)
        settingsButton.addTarget(self, action: #selector(didTapSettings), for: .touchUpInside)

        for view in [back, profileButton, settingsButton] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            back.widthAnchor.constraint(equalToConstant: 68),
            back.topAnchor.constraint(equalTo: container.topAnchor),
            back.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            settingsButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            settingsButton.widthAnchor.constraint(equalToConstant: 68),
            settingsButton.topAnchor.constraint(equalTo: container.topAnchor),
            settingsButton.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            profileButton.leadingAnchor.constraint(equalTo: back.trailingAnchor, constant: 6),
            profileButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -6),
            profileButton.topAnchor.constraint(equalTo: container.topAnchor),
            profileButton.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func makeStatusRow() -> UIView {
        let container = UIView()
        container.heightAnchor.constraint(equalToConstant: statusHeight).isActive = true

        statusButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        statusButton.titleLabel?.lineBreakMode = .byTruncatingTail
        statusButton.contentHorizontalAlignment = .leading
        statusButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        statusButton.applyStyle(background: .clear, cornerRadius: 6, foreground: GoutouTheme.secondary)
        statusButton.accessibilityLabel = "上下文明细"
        statusButton.addTarget(self, action: #selector(didTapStatus), for: .touchUpInside)
        statusButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(statusButton)
        NSLayoutConstraint.activate([
            statusButton.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            statusButton.topAnchor.constraint(equalTo: container.topAnchor),
            statusButton.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    private func makeSpeakerRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = spacing
        row.distribution = .fillEqually
        row.heightAnchor.constraint(equalToConstant: speakerHeight).isActive = true

        for speaker in [GoutouSpeaker.opponent, .me, .background] {
            let button = makeClosureKey(title: speaker.buttonTitle, background: GoutouTheme.card, fontSize: 12.5, weight: .medium) {
                self.delegate?.goutouPanel(self, didTrigger: .addSegment(speaker))
            }
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.72
            speakerButtons[speaker] = button
            row.addArrangedSubview(button)
        }

        memoryButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
        memoryButton.titleLabel?.adjustsFontSizeToFitWidth = true
        memoryButton.titleLabel?.minimumScaleFactor = 0.72
        memoryButton.applyStyle(background: GoutouTheme.card, cornerRadius: 10)
        memoryButton.accessibilityLabel = "长期档案（记忆）"
        memoryButton.addTarget(self, action: #selector(didTapMemory), for: .touchUpInside)
        row.addArrangedSubview(memoryButton)

        analyzeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        analyzeButton.applyStyle(background: GoutouTheme.blue, cornerRadius: 10, foreground: .white)
        analyzeButton.accessibilityLabel = "开始分析"
        analyzeButton.addTarget(self, action: #selector(didTapAnalyze), for: .touchUpInside)
        analyzeSpinner.color = .white
        analyzeSpinner.hidesWhenStopped = true
        analyzeSpinner.translatesAutoresizingMaskIntoConstraints = false
        analyzeButton.addSubview(analyzeSpinner)
        NSLayoutConstraint.activate([
            analyzeSpinner.centerXAnchor.constraint(equalTo: analyzeButton.centerXAnchor),
            analyzeSpinner.centerYAnchor.constraint(equalTo: analyzeButton.centerYAnchor),
        ])
        row.addArrangedSubview(analyzeButton)
        return row
    }

    private var memoryButtonTitle: String {
        memory.isEmpty ? "🧠 记忆" : "🧠 \(memory.count)"
    }

    private func makeBodyArea() -> UIView {
        let container = UIView()
        bodyScroll.showsVerticalScrollIndicator = true
        bodyScroll.alwaysBounceVertical = true
        bodyScroll.translatesAutoresizingMaskIntoConstraints = false

        bodyStack.axis = .vertical
        bodyStack.spacing = 6
        bodyStack.alignment = .fill
        bodyStack.translatesAutoresizingMaskIntoConstraints = false
        bodyScroll.addSubview(bodyStack)

        container.addSubview(bodyScroll)
        NSLayoutConstraint.activate([
            bodyScroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bodyScroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bodyScroll.topAnchor.constraint(equalTo: container.topAnchor),
            bodyScroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            bodyStack.leadingAnchor.constraint(equalTo: bodyScroll.contentLayoutGuide.leadingAnchor),
            bodyStack.trailingAnchor.constraint(equalTo: bodyScroll.contentLayoutGuide.trailingAnchor),
            bodyStack.topAnchor.constraint(equalTo: bodyScroll.contentLayoutGuide.topAnchor),
            bodyStack.bottomAnchor.constraint(equalTo: bodyScroll.contentLayoutGuide.bottomAnchor),
            bodyStack.widthAnchor.constraint(equalTo: bodyScroll.frameLayoutGuide.widthAnchor),
        ])
        return container
    }

    // MARK: - 渲染

    func render(_ snapshot: GoutouPanelSnapshot) {
        self.sharedChat = snapshot.sharedChat
        self.automaticChatNotice = snapshot.automaticChatNotice
        self.sharedChatError = snapshot.sharedChatError
        self.activeRecognizedChat = snapshot.activeRecognizedChat
        self.pendingSharedChat = snapshot.pendingSharedChat
        self.recognizedChatAnalysis = snapshot.recognizedChatAnalysis
        self.state = snapshot.state
        self.segments = snapshot.segments
        self.memory = snapshot.memory
        self.profiles = snapshot.profiles
        self.activeProfileID = snapshot.activeProfileID
        self.lastResult = snapshot.lastResult
        self.memoryNote = snapshot.memoryNote
        self.memoryItems = snapshot.memoryItems
        self.memoryCounts = snapshot.memoryCounts
        self.memoryFilter = snapshot.memoryFilter
        self.memoryQuery = snapshot.memoryQuery
        self.memoryKeywords = snapshot.memoryKeywords
        self.memoryDetail = snapshot.memoryDetail
        self.memoryEditDraft = snapshot.memoryEditDraft
        self.memoryPendingDeleteID = snapshot.memoryPendingDeleteID
        self.configSummary = snapshot.configSummary
        renderStatus()
        rebuildBody()
        updateButtons()
    }

    private func updateButtons() {
        analyzeButton.isHidden = activeRecognizedChat != nil
        settingsButton.setTitle(screen == .settings ? "‹ 返回" : "⚙ 设置", for: .normal)
        memoryButton.setTitle(screen == .memory ? "‹ 返回" : memoryButtonTitle, for: .normal)
        let name = profiles.first { $0.id == activeProfileID }?.name ?? "默认"
        profileButton.setTitle(screen == .profiles ? "‹ 返回" : "🐶 \(name) ▾", for: .normal)

        for (speaker, button) in speakerButtons {
            let filled = segments.contains { $0.speaker == speaker }
            button.setTitle("\(speaker.buttonTitle)\(filled ? " ✓" : "")", for: .normal)
            button.applyStyle(
                background: filled ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                cornerRadius: 10,
                foreground: filled ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            )
            button.alpha = filled ? 1.0 : 0.85
        }
        memoryButton.applyStyle(
            background: (screen == .memory || !memory.isEmpty) ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 10,
            foreground: (screen == .memory || !memory.isEmpty) ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
        )

        if case .loading = state {
            analyzeButton.setTitle("", for: .normal)
            analyzeButton.isEnabled = false
            analyzeButton.alpha = 1
            analyzeSpinner.startAnimating()
        } else {
            analyzeSpinner.stopAnimating()
            analyzeButton.isEnabled = true
            analyzeButton.setTitle(lastResult == nil ? "分析" : "重分析", for: .normal)
        }
    }

    private func renderStatus() {
        var banner: String?
        switch state {
        case .empty(let text):
            if let text = text, !text.isEmpty { banner = text }
        case .needsFullAccess(let text):
            banner = text
        default:
            break
        }
        if let banner = banner {
            statusButton.setTitle(banner, for: .normal)
            statusButton.setTitleColor(GoutouTheme.warning, for: .normal)
            return
        }
        let total = segments.reduce(0) { $0 + $1.text.count }
        let tooLong = total > GoutouPanelView.contextWarningLength
        let suffix = showsContextDetail ? "（收起）" : (segments.isEmpty ? "" : " ›")
        statusButton.setTitle("上下文 \(segments.count) 段 · \(total) 字\(tooLong ? "（偏长）" : "")\(suffix)", for: .normal)
        statusButton.setTitleColor(tooLong ? GoutouTheme.warning : GoutouTheme.secondary, for: .normal)
    }

    private func rebuildBody() {
        if screen == .settings && showsLocalConfigEditor {
            localConfigEditorView.updateExistingConfigHint(hasExisting: !configSummary.isEmpty)
            if bodyStack.arrangedSubviews.count == 1 && bodyStack.arrangedSubviews.first === localConfigEditorView {
                return
            }
            for subview in bodyStack.arrangedSubviews {
                bodyStack.removeArrangedSubview(subview)
                subview.removeFromSuperview()
            }
            bodyStack.addArrangedSubview(localConfigEditorView)
            return
        }
        for subview in bodyStack.arrangedSubviews {
            bodyStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        if screen == .settings { buildSettingsBody(); return }
        if screen == .sharedChat { buildSharedChatBody(); return }
        if screen == .contextText { buildContextTextBody(); return }
        if screen == .memory {
            if memoryDetail != nil {
                buildMemoryDetailBody()
            } else {
                buildMemoryBody()
            }
            return
        }
        if screen == .profiles { buildProfilesBody(); return }
        if let pending = pendingSharedChat {
            buildPendingSharedChatBanner(pending)
        }
        if let active = activeRecognizedChat {
            bodyStack.addArrangedSubview(makeNoticeLabel(automaticChatNotice ?? "当前聊天 · \(active.messageCount) 条", color: GoutouTheme.secondary))
            buildRecognizedChatAnalysis()
            return
        }
        if showsContextDetail {
            buildContextDetailBody()
        } else {
            buildResultBody()
        }
    }

    private func buildResultBody() {
        switch state {
        case .loading:
            bodyStack.addArrangedSubview(makeLoadingRow())
        case .failed(let summary, let detail):
            bodyStack.addArrangedSubview(makeNoticeLabel(summary, color: GoutouTheme.warning))
            let actions = UIStackView()
            actions.axis = .horizontal
            actions.spacing = 6
            actions.distribution = .fillEqually
            actions.addArrangedSubview(makeActionButton(title: "重试", background: GoutouTheme.blue, fontSize: 13.5, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .analyze)
            })
            actions.addArrangedSubview(makeActionButton(
                title: showsFailureDetail ? "收起详情" : "查看详情",
                background: GoutouTheme.panelControl,
                fontSize: 13.5
            ) {
                self.showsFailureDetail.toggle()
                self.rebuildBody()
            })
            bodyStack.addArrangedSubview(actions)
            if showsFailureDetail {
                bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(detail, color: GoutouTheme.secondary)))
            }
        case .needsConfig:
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(
                "还没配置键盘直连 AI 接口，请在设置页独立配置（主 App 识屏不受影响）。",
                color: GoutouTheme.warning
            )))
            bodyStack.addArrangedSubview(makeActionButton(title: "去配置本机接口", background: GoutouTheme.blue, fontSize: 14, foreground: .white) {
                self.setScreen(.settings)
            })
        case .needsFullAccess:
            bodyStack.addArrangedSubview(makeActionButton(title: "复制开启完全访问的步骤", background: GoutouTheme.panelControl, fontSize: 13) {
                self.delegate?.goutouPanel(self, didTrigger: .copyFullAccessSteps)
            })
        case .empty(let banner):
            if let banner = banner, !banner.isEmpty {
                bodyStack.addArrangedSubview(makeNoticeLabel(banner, color: GoutouTheme.warning))
            }
        case .ready:
            break
        }

        if let note = memoryNote, !note.isEmpty {
            bodyStack.addArrangedSubview(makeNoticeLabel(note, color: GoutouTheme.secondary))
        }

        if let headline = lastResult?.headline, !headline.isEmpty {
            bodyStack.addArrangedSubview(makeSectionHeader("分析结论"))
            bodyStack.addArrangedSubview(makeHeadlineCard(headline))

            bodyStack.addArrangedSubview(makeSectionHeader("推荐回复"))
            let replies = lastResult?.replies ?? []
            if replies.isEmpty {
                bodyStack.addArrangedSubview(makeNoticeLabel("还没有候选。", color: GoutouTheme.secondary))
            } else {
                for (index, reply) in replies.enumerated() {
                    bodyStack.addArrangedSubview(makeReplyRow(index: index, text: reply))
                }
            }
        } else {
            let emptyCard = makeCardContainer(containing: makeNoticeLabel(
                "复制对方消息 → 点「👤对方」→ 点「分析」\nAI 将给出判断与高情商回复，点一下即可上屏。",
                color: GoutouTheme.secondary
            ))
            bodyStack.addArrangedSubview(emptyCard)
        }
    }

    func showSharedChatPreview() {
        closeLocalConfigEditor()
        screen = .sharedChat
        bodyScroll.setContentOffset(.zero, animated: false)
        rebuildBody()
        updateButtons()
    }

    private func makeReadChatButton() -> NineKeyButton {
        makeActionButton(title: "读取识别聊天", background: GoutouTheme.panelControl, fontSize: 13) {
            self.delegate?.goutouPanel(self, didTrigger: .readRecognizedChat)
        }
    }

    private func buildPendingSharedChatBanner(_ pending: PendingSharedChatUpdate) {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4
        stack.addArrangedSubview(makeSectionHeader("发现新聊天 · \(pending.messageCount) 条"))
        stack.addArrangedSubview(makeNoticeLabel(
            "保存时间：\(formatter.string(from: pending.updatedAt))",
            color: GoutouTheme.secondary
        ))
        if activeRecognizedChat != nil {
            stack.addArrangedSubview(makeNoticeLabel("使用后会替换当前聊天。", color: GoutouTheme.secondary))
        }
        stack.addArrangedSubview(makeActionButton(title: "使用最新聊天", background: GoutouTheme.blue, fontSize: 13.5, foreground: .white) {
            self.delegate?.goutouPanel(self, didTrigger: .useLatestSharedChat)
        })
        bodyStack.addArrangedSubview(makeCardContainer(containing: stack))
    }

    private func buildSharedChatBody() {
        let navRow = UIStackView()
        navRow.axis = .horizontal
        navRow.spacing = 6
        navRow.distribution = .fillEqually
        navRow.addArrangedSubview(makeReadChatButton())
        navRow.addArrangedSubview(makeActionButton(title: "返回军师面板", background: GoutouTheme.panelControl, fontSize: 13) {
            self.setScreen(.main)
        })
        bodyStack.addArrangedSubview(navRow)

        if let error = sharedChatError {
            bodyStack.addArrangedSubview(makeNoticeLabel(error, color: GoutouTheme.warning))
            return
        }
        guard let chat = sharedChat else {
            bodyStack.addArrangedSubview(makeNoticeLabel("尚未读取识别聊天。", color: GoutouTheme.secondary))
            return
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        bodyStack.addArrangedSubview(makeSectionHeader("\(chat.messages.count) 条聊天 · 保存时间：\(formatter.string(from: chat.updatedAt))"))
        if chat.isOlderThanThirtyMinutes() {
            bodyStack.addArrangedSubview(makeNoticeLabel("聊天内容可能较旧", color: GoutouTheme.warning))
        }
        if let active = activeRecognizedChat {
            bodyStack.addArrangedSubview(makeNoticeLabel("已使用识别聊天 · \(active.messageCount) 条", color: GoutouTheme.text))
            bodyStack.addArrangedSubview(makeActionButton(title: "取消使用识别聊天", background: GoutouTheme.panelControl, fontSize: 13) {
                self.delegate?.goutouPanel(self, didTrigger: .cancelRecognizedChatUse)
            })
            buildRecognizedChatAnalysis()
        } else {
            bodyStack.addArrangedSubview(makeNoticeLabel("已读取 \(chat.messages.count) 条聊天", color: GoutouTheme.secondary))
            bodyStack.addArrangedSubview(makeActionButton(title: "使用这份聊天", background: GoutouTheme.blue, fontSize: 14, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .useRecognizedChat)
            })
        }
        bodyStack.addArrangedSubview(makeNoticeLabel("仅供预览与准备上下文；再次点击读取可刷新。", color: GoutouTheme.secondary))
        for (index, message) in chat.messages.enumerated() {
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel("\(index + 1). \(message.role.displayName)：\(message.text)", color: GoutouTheme.text)))
        }
    }

    private func buildRecognizedChatAnalysis() {
        switch recognizedChatAnalysis {
        case .success(let result):
            buildRecognizedChatResult(result)
        case .idle:
            bodyStack.addArrangedSubview(makeSectionHeader("【聊天分析】"))
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(
                "还没分析。点下面的按钮，才会把这份聊天交给狗头军师分析。",
                color: GoutouTheme.secondary
            )))
        case .loading:
            bodyStack.addArrangedSubview(makeSectionHeader("【聊天分析】"))
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(
                "正在分析…（超时 \(Int(GoutouAIClient.timeout)) 秒）",
                color: GoutouTheme.secondary
            )))
        case .failure(let error):
            bodyStack.addArrangedSubview(makeSectionHeader("【聊天分析】"))
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(error.message, color: GoutouTheme.warning)))
        }

        if case .loading = recognizedChatAnalysis {
            bodyStack.addArrangedSubview(makeActionButton(title: "取消分析", background: GoutouTheme.panelControl, fontSize: 13) {
                self.delegate?.goutouPanel(self, didTrigger: .cancelRecognizedChatAnalysis)
            })
        } else {
            let hasResult: Bool
            if case .success = recognizedChatAnalysis { hasResult = true } else { hasResult = false }
            bodyStack.addArrangedSubview(makeActionButton(
                title: hasResult ? "重新分析" : "分析这段聊天",
                background: GoutouTheme.blue,
                fontSize: 14,
                foreground: .white
            ) {
                self.delegate?.goutouPanel(self, didTrigger: .analyzeRecognizedChat)
            })
        }
    }

    private func buildRecognizedChatResult(_ result: RecognizedChatResult) {
        bodyStack.addArrangedSubview(makeSectionHeader("【聊天分析】"))
        bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(result.analysis, color: GoutouTheme.text)))
        bodyStack.addArrangedSubview(makeSectionHeader("【对方状态】"))
        bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(result.tone, color: GoutouTheme.text)))
        bodyStack.addArrangedSubview(makeSectionHeader("【推荐回复】"))
        for (index, reply) in result.replies.enumerated() {
            bodyStack.addArrangedSubview(makeReplyCard(index: index, text: reply))
        }
        bodyStack.addArrangedSubview(makeNoticeLabel("点一条候选即可上屏。", color: GoutouTheme.secondary))
    }

    private static let replyCardMarks = ["①", "②", "③"]

    private func makeReplyCard(index: Int, text: String) -> NineKeyButton {
        let mark = index < Self.replyCardMarks.count ? Self.replyCardMarks[index] : "\(index + 1)."
        let card = NineKeyButton(type: .system)
        card.setTitle("\(mark) \(text)", for: .normal)
        card.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .regular)
        card.titleLabel?.numberOfLines = 0
        card.titleLabel?.lineBreakMode = .byWordWrapping
        card.contentHorizontalAlignment = .left
        card.titleEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        card.applyStyle(background: GoutouTheme.card, cornerRadius: 12)
        card.accessibilityLabel = "在第 \(index + 1) 条候选上上屏"
        card.payload = text
        card.addTarget(self, action: #selector(didTapRecognizedReply(_:)), for: .touchUpInside)
        return card
    }

    @objc private func didTapRecognizedReply(_ sender: NineKeyButton) {
        guard let reply = sender.payload else { return }
        delegate?.goutouPanel(self, didTrigger: .insertRecognizedReply(reply))
    }

    private func makeSectionHeader(_ title: String) -> UILabel {
        let label = makeNoticeLabel(title, color: GoutouTheme.secondary)
        label.font = .systemFont(ofSize: 11.5, weight: .semibold)
        return label
    }

    private func makeHeadlineCard(_ text: String) -> UIView {
        let container = UIView()
        container.backgroundColor = GoutouTheme.card
        container.layer.cornerRadius = 12
        container.layer.cornerCurve = .continuous

        let accent = UIView()
        accent.backgroundColor = GoutouTheme.brand
        accent.layer.cornerRadius = 2
        accent.translatesAutoresizingMaskIntoConstraints = false

        let label = makeHeadlineLabel(text)
        label.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(accent)
        container.addSubview(label)
        NSLayoutConstraint.activate([
            accent.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            accent.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            accent.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            accent.widthAnchor.constraint(equalToConstant: 3.5),

            label.leadingAnchor.constraint(equalTo: accent.trailingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
        ])
        return container
    }

    private func makeCardContainer(containing content: UIView) -> UIView {
        let card = UIView()
        card.backgroundColor = GoutouTheme.card
        card.layer.cornerRadius = 12
        card.layer.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
        ])
        return card
    }

    private func makeReplyRow(index: Int, text: String) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .fill

        let body = makeReplyButton("\(index + 1). \(text)")
        row.addArrangedSubview(body)

        let insert = NineKeyButton(type: .system)
        insert.setTitle("插入", for: .normal)
        insert.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        insert.applyStyle(background: GoutouTheme.blue, cornerRadius: 12, foreground: .white)
        insert.accessibilityLabel = "插入第 \(index + 1) 条"
        insert.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.delegate?.goutouPanel(self, didTrigger: .insertReply(text))
        }, for: .touchUpInside)
        insert.widthAnchor.constraint(equalToConstant: 54).isActive = true
        row.addArrangedSubview(insert)
        return row
    }

    private func buildContextDetailBody() {
        if segments.isEmpty {
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(
                "1. 复制对方的消息\n2. 点上方 👤对方 / 🙋我 添加对话\n3. 点「分析」获取高情商回复",
                color: GoutouTheme.secondary
            )))
            return
        }
        let pageCount = (segments.count - 1) / Self.contextRowsPerPage + 1
        contextListPage = min(contextListPage, pageCount - 1)
        let start = contextListPage * Self.contextRowsPerPage
        let end = min(start + Self.contextRowsPerPage, segments.count)
        bodyStack.addArrangedSubview(makeSectionHeader("上下文明细 · 第 \(contextListPage + 1)/\(pageCount) 页 · 共 \(segments.count) 段"))
        for index in start..<end {
            bodyStack.addArrangedSubview(makeSegmentRow(index: index, segment: segments[index]))
        }
        addPageControls(page: contextListPage, count: pageCount) { [weak self] page in
            self?.contextListPage = page
            self?.rebuildBody()
            self?.bodyScroll.setContentOffset(.zero, animated: false)
        }
        bodyStack.addArrangedSubview(makeActionButton(title: "清空上下文", background: GoutouTheme.panelControl, fontSize: 13) {
            self.delegate?.goutouPanel(self, didTrigger: .clearSegments)
        })
    }

    private func makeSegmentRow(index: Int, segment: GoutouSegment) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .fill

        let pages = GoutouTextPagination.pages(segment.text, characters: 240, lineBreaks: 6)
        let label = makeNoticeLabel(
            "\(index + 1). \(segment.speaker.promptLabel)：\(pages.first ?? "")\(pages.count > 1 ? "…" : "")",
            color: GoutouTheme.text
        )
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let content = UIStackView(arrangedSubviews: [label])
        content.axis = .vertical
        content.spacing = 6
        if pages.count > 1 {
            content.addArrangedSubview(makeActionButton(title: "查看第 \(index + 1) 段全文（\(segment.text.count) 字）", background: GoutouTheme.panelControl, fontSize: 12.5) { [weak self] in
                guard let self = self else { return }
                self.contextTextIndex = index
                self.contextTextPage = 0
                self.setScreen(.contextText)
                self.bodyScroll.setContentOffset(.zero, animated: false)
            })
        }
        row.addArrangedSubview(makeCardContainer(containing: content))

        let delete = NineKeyButton(type: .system)
        delete.setTitle("✕", for: .normal)
        delete.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        delete.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 12)
        delete.accessibilityLabel = "删掉第 \(index + 1) 段"
        delete.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.delegate?.goutouPanel(self, didTrigger: .deleteSegment(index))
        }, for: .touchUpInside)
        delete.widthAnchor.constraint(equalToConstant: 36).isActive = true
        row.addArrangedSubview(delete)
        return row
    }

    private func buildContextTextBody() {
        bodyStack.addArrangedSubview(makeActionButton(title: "返回上下文明细", background: GoutouTheme.panelControl, fontSize: 13) { [weak self] in
            guard let self = self else { return }
            self.showsContextDetail = true
            self.setScreen(.main)
            self.bodyScroll.setContentOffset(.zero, animated: false)
        })
        guard let index = contextTextIndex, segments.indices.contains(index) else {
            bodyStack.addArrangedSubview(makeNoticeLabel("这段上下文已不存在。", color: GoutouTheme.secondary))
            return
        }
        let segment = segments[index]
        let pages = GoutouTextPagination.pages(segment.text)
        guard !pages.isEmpty else { return }
        contextTextPage = min(contextTextPage, pages.count - 1)
        bodyStack.addArrangedSubview(makeSectionHeader("第 \(index + 1) 段 · \(segment.speaker.promptLabel) · 全文 \(segment.text.count) 字 · 第 \(contextTextPage + 1)/\(pages.count) 页"))
        bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(pages[contextTextPage], color: GoutouTheme.text)))
        addPageControls(page: contextTextPage, count: pages.count) { [weak self] page in
            self?.contextTextPage = page
            self?.rebuildBody()
            self?.bodyScroll.setContentOffset(.zero, animated: false)
        }
    }

    private func addPageControls(page: Int, count: Int, change: @escaping (Int) -> Void) {
        guard count > 1 else { return }
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6
        row.distribution = .fillEqually
        let previous = makeActionButton(title: "上一页", background: GoutouTheme.panelControl, fontSize: 13) { change(page - 1) }
        previous.isEnabled = page > 0
        previous.alpha = page > 0 ? 1 : 0.45
        let next = makeActionButton(title: "下一页", background: GoutouTheme.panelControl, fontSize: 13) { change(page + 1) }
        next.isEnabled = page + 1 < count
        next.alpha = page + 1 < count ? 1 : 0.45
        row.addArrangedSubview(previous)
        row.addArrangedSubview(next)
        bodyStack.addArrangedSubview(row)
    }

    private var appGroupDiagnosticStatus = "App Group：尚未测试"

    func showAppGroupDiagnostic(_ message: String) {
        appGroupDiagnosticStatus = message
        rebuildBody()
    }

    private func buildSettingsBody() {
        let summaryLabel = makeNoticeLabel(
            configSummary.isEmpty ? "当前键盘直连：未配置（识屏使用主 App 接口）" : "当前键盘直连：\(configSummary)",
            color: GoutouTheme.text
        )
        bodyStack.addArrangedSubview(makeCardContainer(containing: summaryLabel))

        bodyStack.addArrangedSubview(makeActionButton(title: "配置键盘本机接口", background: GoutouTheme.blue, fontSize: 14, foreground: .white) {
            self.localConfigEditorView.clearDraft()
            self.localConfigEditorView.updateExistingConfigHint(hasExisting: !self.configSummary.isEmpty)
            self.showsLocalConfigEditor = true
            self.rebuildBody()
            self.bodyScroll.setContentOffset(.zero, animated: false)
        })

        let secondaryRow = UIStackView()
        secondaryRow.axis = .horizontal
        secondaryRow.spacing = 6
        secondaryRow.distribution = .fillEqually
        secondaryRow.addArrangedSubview(makeReadChatButton())
        secondaryRow.addArrangedSubview(makeActionButton(title: "清空配置", background: GoutouTheme.panelControl, fontSize: 13) {
            self.delegate?.goutouPanel(self, didTrigger: .clearConfig)
        })
        bodyStack.addArrangedSubview(secondaryRow)

        bodyStack.addArrangedSubview(makeNoticeLabel(
            "主 App 识屏使用主 App 接口；免费侧载无共享容器，如需键盘在微信内直连 AI，可在此逐项手动粘贴配置（支持无密钥服务）。绝不自动读写剪贴板。",
            color: GoutouTheme.secondary
        ))

        if appGroupDiagnosticStatus != "App Group：尚未测试" {
            bodyStack.addArrangedSubview(makeNoticeLabel(appGroupDiagnosticStatus, color: GoutouTheme.secondary))
        }
    }

    private func buildProfilesBody() {
        if let managingID = managingProfileID, let profile = profiles.first(where: { $0.id == managingID }) {
            buildProfileManageBody(profile)
            return
        }
        bodyStack.addArrangedSubview(makeNoticeLabel(
            "每个人物独立保存上下文与记忆。点一下切换，长按管理。",
            color: GoutouTheme.secondary
        ))
        for profile in profiles {
            bodyStack.addArrangedSubview(makeProfileRow(profile))
        }
        bodyStack.addArrangedSubview(makeActionButton(title: "+ 新建人物", background: GoutouTheme.blue, fontSize: 14, foreground: .white) {
            self.delegate?.goutouPanel(self, didTrigger: .createProfile)
        })
    }

    private func buildProfileManageBody(_ profile: GoutouPersonProfile) {
        let info = UIStackView()
        info.axis = .vertical
        info.spacing = 4
        info.addArrangedSubview(makeHeadlineLabel("管理「\(profile.name)」"))
        let detail = "\(profile.segments.count) 段上下文 · \(profile.memory.count) 条记忆"
            + (profile.summary == nil ? "" : " · 有上次总结")
        info.addArrangedSubview(makeNoticeLabel(detail, color: GoutouTheme.secondary))
        bodyStack.addArrangedSubview(makeCardContainer(containing: info))

        bodyStack.addArrangedSubview(makeActionButton(
            title: "用剪贴板第一行改名",
            background: GoutouTheme.card,
            fontSize: 13.5
        ) {
            self.delegate?.goutouPanel(self, didTrigger: .renameProfile(profile.id))
        })
        bodyStack.addArrangedSubview(makeActionButton(
            title: confirmingDelete ? "再点一次确认删除" : "删除人物",
            background: confirmingDelete ? GoutouTheme.warning : GoutouTheme.panelControl,
            fontSize: 13.5,
            foreground: confirmingDelete ? .white : GoutouTheme.text
        ) {
            if self.confirmingDelete {
                self.confirmingDelete = false
                self.managingProfileID = nil
                self.delegate?.goutouPanel(self, didTrigger: .deleteProfile(profile.id))
            } else {
                self.confirmingDelete = true
                self.rebuildBody()
            }
        })
        bodyStack.addArrangedSubview(makeActionButton(title: "‹ 返回人物列表", background: GoutouTheme.panelControl, fontSize: 13) {
            self.managingProfileID = nil
            self.confirmingDelete = false
            self.rebuildBody()
        })
    }

    private func makeProfileRow(_ profile: GoutouPersonProfile) -> UIView {
        let isActive = profile.id == activeProfileID
        let title = NineKeyButton(type: .system)
        title.setTitle(
            "\(isActive ? "✓ " : "")\(profile.name)   \(profile.segments.count) 段 · \(profile.memory.count) 记忆",
            for: .normal
        )
        title.titleLabel?.font = .systemFont(ofSize: 13.5, weight: isActive ? .semibold : .regular)
        title.titleLabel?.numberOfLines = 0
        title.titleLabel?.lineBreakMode = .byWordWrapping
        title.contentHorizontalAlignment = .left
        title.titleEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        title.applyStyle(
            background: isActive ? GoutouTheme.candidatePrimary : GoutouTheme.card,
            cornerRadius: 12,
            foreground: isActive ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
        )
        title.accessibilityLabel = "切到 \(profile.name)"
        title.accessibilityIdentifier = profile.id.uuidString
        title.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.delegate?.goutouPanel(self, didTrigger: .selectProfile(profile.id))
        }, for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(didLongPressProfile(_:)))
        longPress.minimumPressDuration = 0.4
        title.addGestureRecognizer(longPress)
        return title
    }

    @objc private func didLongPressProfile(_ gesture: UILongPressGestureRecognizer) {
        guard
            gesture.state == .began,
            let raw = gesture.view?.accessibilityIdentifier,
            let id = UUID(uuidString: raw)
        else { return }
        managingProfileID = id
        confirmingDelete = false
        rebuildBody()
    }

    private func buildMemoryBody() {
        let name = profiles.first { $0.id == activeProfileID }?.name ?? "默认"
        let archivedCount = memoryCounts[.archived] ?? 0
        let header = archivedCount > 0
            ? "\(name) · \(memory.count) 条记忆（归档 \(archivedCount)）"
            : "\(name) · \(memory.count) 条记忆"
        bodyStack.addArrangedSubview(makeHeadlineLabel(header))

        if let note = memoryNote, !note.isEmpty {
            bodyStack.addArrangedSubview(makeNoticeLabel(note, color: GoutouTheme.secondary))
        }

        let chips = UIStackView()
        chips.axis = .horizontal
        chips.spacing = 4
        chips.distribution = .fillEqually
        for filter in MemoryListFilter.allCases {
            let count = memoryCounts[filter] ?? 0
            let isSelected = memoryFilter == filter
            let chip = makeClosureKey(
                title: "\(filter.label) \(count)",
                background: isSelected ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                fontSize: 12,
                weight: isSelected ? .semibold : .regular,
                foreground: isSelected ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
            ) {
                self.delegate?.goutouPanel(self, didTrigger: .setMemoryFilter(filter))
            }
            chip.titleLabel?.adjustsFontSizeToFitWidth = true
            chip.titleLabel?.minimumScaleFactor = 0.7
            chip.accessibilityLabel = "筛选：\(filter.label)"
            chip.heightAnchor.constraint(equalToConstant: 30).isActive = true
            chips.addArrangedSubview(chip)
        }
        bodyStack.addArrangedSubview(chips)

        let searchRow = UIStackView()
        searchRow.axis = .horizontal
        searchRow.spacing = 6
        let queryText = memoryQuery.isEmpty ? "搜索记忆（点右侧取词）" : "搜索：\(memoryQuery)"
        let queryLabel = makeNoticeLabel(queryText, color: memoryQuery.isEmpty ? GoutouTheme.secondary : GoutouTheme.text)
        queryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        searchRow.addArrangedSubview(makeCardContainer(containing: queryLabel))
        let clearButton = makeClosureKey(title: "✕", background: GoutouTheme.panelControl, fontSize: 12.5) {
            self.delegate?.goutouPanel(self, didTrigger: .setMemoryQuery(""))
        }
        clearButton.widthAnchor.constraint(equalToConstant: 34).isActive = true
        clearButton.accessibilityLabel = "清除搜索"
        searchRow.addArrangedSubview(clearButton)
        let clipboardButton = makeClosureKey(title: "取词", background: GoutouTheme.panelControl, fontSize: 12.5, weight: .medium) {
            self.delegate?.goutouPanel(self, didTrigger: .searchMemoryFromClipboard)
        }
        clipboardButton.widthAnchor.constraint(equalToConstant: 56).isActive = true
        clipboardButton.accessibilityLabel = "用剪贴板第一行当搜索词"
        searchRow.addArrangedSubview(clipboardButton)
        bodyStack.addArrangedSubview(searchRow)

        if !memoryKeywords.isEmpty {
            let keywordRow = UIStackView()
            keywordRow.axis = .horizontal
            keywordRow.spacing = 4
            keywordRow.distribution = .fillEqually
            for keyword in memoryKeywords.prefix(6) {
                let isSelected = memoryQuery == keyword
                let chip = makeClosureKey(
                    title: keyword,
                    background: isSelected ? GoutouTheme.candidatePrimary : GoutouTheme.card,
                    fontSize: 12,
                    foreground: isSelected ? GoutouTheme.candidatePrimaryText : GoutouTheme.text
                ) {
                    self.delegate?.goutouPanel(self, didTrigger: .setMemoryQuery(keyword))
                }
                chip.heightAnchor.constraint(equalToConstant: 28).isActive = true
                chip.accessibilityLabel = "搜索词：\(keyword)"
                keywordRow.addArrangedSubview(chip)
            }
            bodyStack.addArrangedSubview(keywordRow)
        }

        if memoryItems.isEmpty {
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel(
                memory.isEmpty
                    ? "还没有记忆。每次分析后会自动提炼长期事实，也可从剪贴板手动导入。"
                    : "当前筛选条件下没有记忆。",
                color: GoutouTheme.secondary
            )))
        } else {
            bodyStack.addArrangedSubview(makeSectionHeader("\(memoryFilter.label) · \(memoryItems.count) 条"))
            for item in memoryItems { bodyStack.addArrangedSubview(makeMemoryRow(item)) }
        }

        bodyStack.addArrangedSubview(makeActionButton(title: "+ 从剪贴板导入记忆", background: GoutouTheme.blue, fontSize: 13.5, foreground: .white) {
            self.delegate?.goutouPanel(self, didTrigger: .importMemory)
        })
    }

    private func buildMemoryDetailBody() {
        guard let detail = memoryDetail else {
            buildMemoryBody()
            return
        }
        bodyStack.addArrangedSubview(makeActionButton(title: "‹ 返回列表", background: GoutouTheme.panelControl, fontSize: 13) {
            self.delegate?.goutouPanel(self, didTrigger: .closeMemoryDetail)
        })

        if let draft = memoryEditDraft {
            bodyStack.addArrangedSubview(makeSectionHeader("编辑记忆"))
            bodyStack.addArrangedSubview(makeCardContainer(containing: makeNoticeLabel("内容：\(draft.content)", color: GoutouTheme.text)))
            bodyStack.addArrangedSubview(makeActionButton(title: "用剪贴板第一行替换内容", background: GoutouTheme.card, fontSize: 13) {
                self.delegate?.goutouPanel(self, didTrigger: .useClipboardForMemoryContent)
            })
            bodyStack.addArrangedSubview(makeActionButton(
                title: "分类：\(MemoryManagement.categoryTitle(draft.category)) ›",
                background: GoutouTheme.card,
                fontSize: 13
            ) {
                self.delegate?.goutouPanel(self, didTrigger: .cycleMemoryCategory)
            })
            bodyStack.addArrangedSubview(makeActionButton(
                title: "重要度：\(draft.importance)/5 ›",
                background: GoutouTheme.card,
                fontSize: 13
            ) {
                self.delegate?.goutouPanel(self, didTrigger: .cycleMemoryImportance)
            })
            let saveRow = UIStackView()
            saveRow.axis = .horizontal
            saveRow.spacing = 6
            saveRow.distribution = .fillEqually
            let save = makeClosureKey(title: "保存", background: GoutouTheme.blue, fontSize: 14, weight: .semibold, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .saveMemoryEdit(detail.id))
            }
            save.accessibilityLabel = "保存这条记忆"
            saveRow.addArrangedSubview(save)
            let cancel = makeClosureKey(title: "取消", background: GoutouTheme.panelControl, fontSize: 14) {
                self.delegate?.goutouPanel(self, didTrigger: .cancelMemoryEdit)
            }
            cancel.accessibilityLabel = "取消编辑"
            saveRow.addArrangedSubview(cancel)
            bodyStack.addArrangedSubview(saveRow)
            return
        }

        let fieldsStack = UIStackView()
        fieldsStack.axis = .vertical
        fieldsStack.spacing = 4
        for field in detail.fields {
            fieldsStack.addArrangedSubview(makeNoticeLabel("\(field.name)：\(field.value)", color: GoutouTheme.text))
        }
        if !detail.badges.isEmpty {
            fieldsStack.addArrangedSubview(makeNoticeLabel(detail.badges.map { "[\($0)]" }.joined(separator: " "), color: GoutouTheme.warning))
        }
        bodyStack.addArrangedSubview(makeCardContainer(containing: fieldsStack))

        if detail.isStale {
            bodyStack.addArrangedSubview(makeActionButton(title: "确认仍然有效", background: GoutouTheme.blue, fontSize: 14, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .confirmMemory(detail.id))
            })
        }

        let actions = UIStackView()
        actions.axis = .horizontal
        actions.spacing = 6
        actions.distribution = .fillEqually
        if detail.archived {
            let restore = makeClosureKey(title: "恢复", background: GoutouTheme.blue, fontSize: 14, weight: .semibold, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .unarchiveMemory(detail.id))
            }
            restore.accessibilityLabel = "恢复这条记忆"
            actions.addArrangedSubview(restore)
        } else {
            let edit = makeClosureKey(title: "编辑", background: GoutouTheme.card, fontSize: 14) {
                self.delegate?.goutouPanel(self, didTrigger: .beginMemoryEdit(detail.id))
            }
            edit.accessibilityLabel = "编辑这条记忆"
            actions.addArrangedSubview(edit)
            let archive = makeClosureKey(title: "归档", background: GoutouTheme.panelControl, fontSize: 14) {
                self.delegate?.goutouPanel(self, didTrigger: .archiveMemory(detail.id))
            }
            archive.accessibilityLabel = "手动归档这条记忆"
            actions.addArrangedSubview(archive)
        }
        bodyStack.addArrangedSubview(actions)

        if memoryPendingDeleteID == detail.id {
            bodyStack.addArrangedSubview(makeNoticeLabel(
                "确认永久删除？删除后无法恢复（归档可随时恢复）。",
                color: GoutouTheme.warning
            ))
            let confirmRow = UIStackView()
            confirmRow.axis = .horizontal
            confirmRow.spacing = 6
            confirmRow.distribution = .fillEqually
            let confirm = makeClosureKey(title: "确认删除", background: GoutouTheme.warning, fontSize: 14, weight: .semibold, foreground: .white) {
                self.delegate?.goutouPanel(self, didTrigger: .confirmDeleteMemory(detail.id))
            }
            confirm.accessibilityLabel = "确认删除这条记忆"
            confirmRow.addArrangedSubview(confirm)
            let cancel = makeClosureKey(title: "取消", background: GoutouTheme.panelControl, fontSize: 14) {
                self.delegate?.goutouPanel(self, didTrigger: .cancelDeleteMemory)
            }
            cancel.accessibilityLabel = "取消删除"
            confirmRow.addArrangedSubview(cancel)
            bodyStack.addArrangedSubview(confirmRow)
        } else {
            bodyStack.addArrangedSubview(makeActionButton(title: "删除这条记忆", background: GoutouTheme.panelControl, fontSize: 13) {
                self.delegate?.goutouPanel(self, didTrigger: .requestDeleteMemory(detail.id))
            })
        }
    }

    private func makeMemoryRow(_ item: MemoryListItem) -> UIView {
        let button = NineKeyButton(type: .system)
        let badges = item.badges.isEmpty ? "" : "  " + item.badges.map { "[\($0)]" }.joined()
        button.setTitle("\(item.content)\n\(item.subtitle)\(badges)", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 13)
        button.titleLabel?.numberOfLines = 3
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.contentHorizontalAlignment = .left
        button.titleEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        button.applyStyle(background: item.archived ? GoutouTheme.panelControl : GoutouTheme.card, cornerRadius: 12)
        button.accessibilityLabel = "记忆：\(item.content)"
        button.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            self.delegate?.goutouPanel(self, didTrigger: .openMemory(item.id))
        }, for: .touchUpInside)
        return button
    }

    private func makeLoadingRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 8
        row.alignment = .center

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = GoutouTheme.secondary
        spinner.startAnimating()
        row.addArrangedSubview(spinner)

        let label = UILabel()
        label.text = "分析中…（超时 \(Int(GoutouAIClient.timeout)) 秒）"
        label.font = .systemFont(ofSize: 13)
        label.textColor = GoutouTheme.secondary
        row.addArrangedSubview(label)

        let cancel = makeKey(title: "取消", background: GoutouTheme.panelControl, fontSize: 12.5, weight: .medium, action: #selector(didTapCancel))
        cancel.widthAnchor.constraint(equalToConstant: 56).isActive = true
        cancel.heightAnchor.constraint(equalToConstant: 28).isActive = true
        row.addArrangedSubview(cancel)
        return makeCardContainer(containing: row)
    }

    private func makeHeadlineLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 14.5, weight: .semibold)
        label.textColor = GoutouTheme.text
        label.numberOfLines = 2
        return label
    }

    private func makeReplyButton(_ text: String) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(text, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .regular)
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.lineBreakMode = .byWordWrapping
        button.contentHorizontalAlignment = .left
        button.titleEdgeInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 10)
        button.applyStyle(background: GoutouTheme.card, cornerRadius: 12)
        button.accessibilityLabel = "话术：\(text)"
        button.addTarget(self, action: #selector(didTapReply(_:)), for: .touchUpInside)
        button.payload = text
        return button
    }

    private func makeNoticeLabel(_ text: String, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13)
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func makeActionButton(
        title: String,
        background: UIColor,
        fontSize: CGFloat,
        foreground: UIColor? = nil,
        action: @escaping () -> Void
    ) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: fontSize, weight: background == GoutouTheme.blue ? .semibold : .medium)
        button.applyStyle(background: background, cornerRadius: 10, foreground: foreground)
        button.contentEdgeInsets = UIEdgeInsets(top: 9, left: 12, bottom: 9, right: 12)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func makeClosureKey(
        title: String,
        background: UIColor,
        fontSize: CGFloat,
        weight: UIFont.Weight = .regular,
        foreground: UIColor? = nil,
        action: @escaping () -> Void
    ) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: fontSize, weight: weight)
        button.applyStyle(background: background, cornerRadius: 10, foreground: foreground)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func makeKey(
        title: String,
        background: UIColor,
        fontSize: CGFloat,
        weight: UIFont.Weight = .regular,
        action: Selector
    ) -> NineKeyButton {
        let button = NineKeyButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: fontSize, weight: weight)
        button.applyStyle(background: background, cornerRadius: 10)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    // MARK: - 回调

    @objc private func didTapBack() {
        closeLocalConfigEditor()
        delegate?.goutouPanel(self, didTrigger: .back)
    }

    @objc private func didTapSettings() {
        setScreen(.settings)
    }

    @objc private func didTapMemory() {
        let leaving = screen == .memory
        setScreen(.memory)
        if leaving {
            delegate?.goutouPanel(self, didTrigger: .closeMemoryDetail)
        }
    }

    @objc private func didTapProfiles() {
        setScreen(.profiles)
    }

    @objc private func didTapStatus() {
        closeLocalConfigEditor()
        screen = .main
        contextTextIndex = nil
        contextListPage = 0
        showsContextDetail.toggle()
        renderStatus()
        rebuildBody()
        updateButtons()
        bodyScroll.setContentOffset(.zero, animated: false)
    }

    @objc private func didTapAnalyze() {
        delegate?.goutouPanel(self, didTrigger: .analyze)
    }

    @objc private func didTapCancel() {
        delegate?.goutouPanel(self, didTrigger: .cancel)
    }

    @objc private func didTapReply(_ sender: NineKeyButton) {
        guard let text = sender.payload else { return }
        delegate?.goutouPanel(self, didTrigger: .insertReply(text))
    }

    private func closeLocalConfigEditor() {
        showsLocalConfigEditor = false
        localConfigEditorView.clearDraft()
    }

    private func setScreen(_ target: Screen) {
        closeLocalConfigEditor()
        screen = (screen == target) ? .main : target
        managingProfileID = nil
        confirmingDelete = false
        updateButtons()
        rebuildBody()
    }

    func resetScreen() {
        closeLocalConfigEditor()
        screen = .main
        managingProfileID = nil
        confirmingDelete = false
        updateButtons()
        rebuildBody()
    }

    /// v5.0.9：从 `🐶 快捷切换 → 接口设置` 一键直达键盘本机 Keychain 接口编辑器。
    func openLocalConfigScreen() {
        screen = .settings
        showsLocalConfigEditor = true
        managingProfileID = nil
        confirmingDelete = false
        updateButtons()
        rebuildBody()
        bodyScroll.setContentOffset(.zero, animated: false)
    }
}
