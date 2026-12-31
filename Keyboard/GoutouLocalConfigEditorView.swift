import UIKit

/// v5.0.3：键盘扩展独立本机模型配置子视图（仅 UIKit 使用）。
///
/// 安全与隐私约束：
/// 1. 严禁触碰 `textDocumentProxy`、网络请求或剪贴板历史，绝不把私密输入发送给微信或外部网络；
/// 2. 严禁自动读取或写入 `UIPasteboard.general` —— 仅在用户主动点击各字段「粘贴」按钮时读取一次；
/// 3. 绝不预填、复制或回显主 App 或已有配置的 API Key；API Key 在界面中全程遮挡；
/// 4. 支持无密钥服务（如本地 Ollama），开启时自动清空草稿密钥；
/// 5. 点击取消、确认或离开页面时立即清空全部草稿状态，不保留任何历史。
final class GoutouLocalConfigEditorView: UIView {

    /// 用户主动点击「粘贴」按钮时才调用的剪贴板读取器（默认直读系统剪贴板，可注入以隔离 UIKit 测试）。
    var clipboardReader: () -> String? = { UIPasteboard.general.string }

    /// 用户确认 endpoint / model / key（或无密钥模式）后回传待保存配置；视图会立即清空自身草稿。
    var onConfirm: ((GoutouConfig) -> Void)?

    /// 用户取消编辑时回调；视图会立即清空自身草稿且不改动已有配置。
    var onCancel: (() -> Void)?

    private struct EndpointPreset {
        let title: String
        let baseURL: String
        let prefersKeyless: Bool
    }

    private static let endpointPresets: [EndpointPreset] = [
        EndpointPreset(title: "DeepSeek", baseURL: "https://api.deepseek.com/v1", prefersKeyless: false),
        EndpointPreset(title: "OpenAI", baseURL: "https://api.openai.com/v1", prefersKeyless: false),
        EndpointPreset(title: "硅基流动", baseURL: "https://api.siliconflow.cn/v1", prefersKeyless: false),
        EndpointPreset(title: "Ollama", baseURL: "http://127.0.0.1:11434/v1", prefersKeyless: true),
    ]

    private var draftEndpoint: String = ""
    private var draftModel: String = ""
    private var draftAPIKey: String = ""
    private var isKeylessService: Bool = false
    private var hasExistingConfig: Bool = false
    private var statusMessage: String?
    private var statusIsWarning: Bool = false

    private let stack = UIStackView()
    private let endpointValueLabel = UILabel()
    private let endpointTargetLabel = UILabel()
    private let endpointClearButton = NineKeyButton(type: .system)

    private let modelValueLabel = UILabel()
    private let modelClearButton = NineKeyButton(type: .system)

    private let keyValueLabel = UILabel()
    private let keyPasteButton = NineKeyButton(type: .system)
    private let keyClearButton = NineKeyButton(type: .system)
    private let keylessToggleButton = NineKeyButton(type: .system)

    private let confirmSummaryLabel = UILabel()
    private let existingConfigNoteLabel = UILabel()
    private let statusLabel = UILabel()
    private let confirmButton = NineKeyButton(type: .system)
    private let cancelButton = NineKeyButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupLayout()
        refreshUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        draftEndpoint = ""
        draftModel = ""
        draftAPIKey = ""
        isKeylessService = false
        statusMessage = nil
    }

    func updateExistingConfigHint(hasExisting: Bool) {
        hasExistingConfig = hasExisting
        refreshUI()
    }

    /// 立即清空所有内存草稿与状态提示（无历史记录）。
    func clearDraft() {
        draftEndpoint = ""
        draftModel = ""
        draftAPIKey = ""
        isKeylessService = false
        statusMessage = nil
        statusIsWarning = false
        refreshUI()
    }

    // MARK: - 布局构建

    private func setupLayout() {
        backgroundColor = .clear

        stack.axis = .vertical
        stack.spacing = 6
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let header = makeLabel("键盘本机接口配置（独立 Keychain 保存）", size: 12.5, weight: .semibold, color: GoutouTheme.text)
        let privacyHint = makeLabel(
            "逐项手动点「粘贴」填入，绝不自动读写剪贴板、绝不发给微信或网络，取消即清空。",
            size: 11.5,
            weight: .regular,
            color: GoutouTheme.secondary
        )
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(privacyHint)
        stack.addArrangedSubview(makePresetRow())
        stack.addArrangedSubview(makeEndpointCard())
        stack.addArrangedSubview(makeModelCard())
        stack.addArrangedSubview(makeKeyCard())
        stack.addArrangedSubview(makeConfirmCard())

        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        statusLabel.accessibilityIdentifier = "localConfig.status"
        stack.addArrangedSubview(statusLabel)

        let actionRow = UIStackView()
        actionRow.axis = .horizontal
        actionRow.spacing = 6
        actionRow.distribution = .fillEqually

        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .medium)
        cancelButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 10)
        cancelButton.contentEdgeInsets = UIEdgeInsets(top: 9, left: 10, bottom: 9, right: 10)
        cancelButton.accessibilityIdentifier = "localConfig.cancel"
        cancelButton.addAction(UIAction { [weak self] _ in
            self?.handleCancel()
        }, for: .touchUpInside)

        confirmButton.setTitle("确认保存", for: .normal)
        confirmButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .semibold)
        confirmButton.applyStyle(background: GoutouTheme.blue, cornerRadius: 10, foreground: .white)
        confirmButton.contentEdgeInsets = UIEdgeInsets(top: 9, left: 10, bottom: 9, right: 10)
        confirmButton.accessibilityIdentifier = "localConfig.confirm"
        confirmButton.addAction(UIAction { [weak self] _ in
            self?.handleConfirm()
        }, for: .touchUpInside)

        actionRow.addArrangedSubview(cancelButton)
        actionRow.addArrangedSubview(confirmButton)
        stack.addArrangedSubview(actionRow)
    }

    private func makePresetRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 4
        row.distribution = .fillEqually

        for preset in Self.endpointPresets {
            let button = NineKeyButton(type: .system)
            button.setTitle(preset.title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.72
            button.applyStyle(background: GoutouTheme.card, cornerRadius: 8)
            button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
            button.accessibilityLabel = "常用地址：\(preset.title)"
            button.addAction(UIAction { [weak self] _ in
                self?.applyPreset(preset)
            }, for: .touchUpInside)
            row.addArrangedSubview(button)
        }
        return row
    }

    private func makeEndpointCard() -> UIView {
        let headerRow = makeFieldHeader(
            title: "1. 接口地址 (Endpoint)",
            pasteTitle: "粘贴地址",
            pasteIdentifier: "localConfig.pasteEndpoint",
            clearButton: endpointClearButton,
            clearIdentifier: "localConfig.clearEndpoint",
            onPaste: { [weak self] in self?.handlePasteEndpoint() },
            onClear: { [weak self] in
                self?.draftEndpoint = ""
                self?.clearStatus()
                self?.refreshUI()
            }
        )

        endpointValueLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        endpointValueLabel.numberOfLines = 2
        endpointValueLabel.lineBreakMode = .byCharWrapping
        endpointValueLabel.accessibilityIdentifier = "localConfig.endpointValue"

        endpointTargetLabel.font = .systemFont(ofSize: 11, weight: .regular)
        endpointTargetLabel.textColor = GoutouTheme.secondary
        endpointTargetLabel.numberOfLines = 2
        endpointTargetLabel.lineBreakMode = .byCharWrapping

        let content = UIStackView(arrangedSubviews: [headerRow, endpointValueLabel, endpointTargetLabel])
        content.axis = .vertical
        content.spacing = 4
        return wrapCard(content)
    }

    private func makeModelCard() -> UIView {
        let headerRow = makeFieldHeader(
            title: "2. 模型名称 (Model)",
            pasteTitle: "粘贴模型",
            pasteIdentifier: "localConfig.pasteModel",
            clearButton: modelClearButton,
            clearIdentifier: "localConfig.clearModel",
            onPaste: { [weak self] in self?.handlePasteModel() },
            onClear: { [weak self] in
                self?.draftModel = ""
                self?.clearStatus()
                self?.refreshUI()
            }
        )

        modelValueLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        modelValueLabel.numberOfLines = 2
        modelValueLabel.lineBreakMode = .byCharWrapping
        modelValueLabel.accessibilityIdentifier = "localConfig.modelValue"

        let content = UIStackView(arrangedSubviews: [headerRow, modelValueLabel])
        content.axis = .vertical
        content.spacing = 4
        return wrapCard(content)
    }

    private func makeKeyCard() -> UIView {
        let titleLabel = makeLabel("3. API 密钥 (遮挡不回显)", size: 12, weight: .semibold, color: GoutouTheme.text)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        keyPasteButton.setTitle("粘贴密钥", for: .normal)
        keyPasteButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        keyPasteButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 8)
        keyPasteButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)
        keyPasteButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyPasteButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        keyPasteButton.accessibilityIdentifier = "localConfig.pasteKey"
        keyPasteButton.addAction(UIAction { [weak self] _ in
            self?.handlePasteKey()
        }, for: .touchUpInside)

        keyClearButton.setTitle("清空", for: .normal)
        keyClearButton.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
        keyClearButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 8, foreground: GoutouTheme.secondary)
        keyClearButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 7, bottom: 5, right: 7)
        keyClearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        keyClearButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        keyClearButton.accessibilityIdentifier = "localConfig.clearKey"
        keyClearButton.addAction(UIAction { [weak self] _ in
            self?.draftAPIKey = ""
            self?.clearStatus()
            self?.refreshUI()
        }, for: .touchUpInside)

        let headerRow = UIStackView(arrangedSubviews: [titleLabel, keyPasteButton, keyClearButton])
        headerRow.axis = .horizontal
        headerRow.spacing = 6
        headerRow.alignment = .center

        keyValueLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        keyValueLabel.numberOfLines = 2
        keyValueLabel.accessibilityIdentifier = "localConfig.keyValue"

        keylessToggleButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        keylessToggleButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        keylessToggleButton.accessibilityIdentifier = "localConfig.toggleKeyless"
        keylessToggleButton.addAction(UIAction { [weak self] _ in
            self?.handleToggleKeyless()
        }, for: .touchUpInside)

        let content = UIStackView(arrangedSubviews: [headerRow, keyValueLabel, keylessToggleButton])
        content.axis = .vertical
        content.spacing = 5
        return wrapCard(content)
    }

    private func makeConfirmCard() -> UIView {
        let title = makeLabel("保存前核对", size: 12, weight: .semibold, color: GoutouTheme.secondary)

        confirmSummaryLabel.font = .systemFont(ofSize: 12, weight: .regular)
        confirmSummaryLabel.textColor = GoutouTheme.text
        confirmSummaryLabel.numberOfLines = 0
        confirmSummaryLabel.accessibilityIdentifier = "localConfig.confirmSummary"

        existingConfigNoteLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        existingConfigNoteLabel.textColor = GoutouTheme.secondary
        existingConfigNoteLabel.numberOfLines = 0
        existingConfigNoteLabel.text = "点击「确认保存」后才会更新当前配置；点击「取消」不改动已有配置。"

        let content = UIStackView(arrangedSubviews: [title, confirmSummaryLabel, existingConfigNoteLabel])
        content.axis = .vertical
        content.spacing = 4
        return wrapCard(content)
    }

    private func makeFieldHeader(
        title: String,
        pasteTitle: String,
        pasteIdentifier: String,
        clearButton: NineKeyButton,
        clearIdentifier: String,
        onPaste: @escaping () -> Void,
        onClear: @escaping () -> Void
    ) -> UIStackView {
        let label = makeLabel(title, size: 12, weight: .semibold, color: GoutouTheme.text)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let paste = NineKeyButton(type: .system)
        paste.setTitle(pasteTitle, for: .normal)
        paste.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        paste.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 8)
        paste.contentEdgeInsets = UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)
        paste.setContentCompressionResistancePriority(.required, for: .horizontal)
        paste.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        paste.accessibilityIdentifier = pasteIdentifier
        paste.addAction(UIAction { _ in onPaste() }, for: .touchUpInside)

        clearButton.setTitle("清空", for: .normal)
        clearButton.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
        clearButton.applyStyle(background: GoutouTheme.panelControl, cornerRadius: 8, foreground: GoutouTheme.secondary)
        clearButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 7, bottom: 5, right: 7)
        clearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        clearButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        clearButton.accessibilityIdentifier = clearIdentifier
        clearButton.addAction(UIAction { _ in onClear() }, for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [label, paste, clearButton])
        row.axis = .horizontal
        row.spacing = 6
        row.alignment = .center
        return row
    }

    private func makeLabel(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func wrapCard(_ content: UIView) -> UIView {
        let card = UIView()
        card.backgroundColor = GoutouTheme.card
        card.layer.cornerRadius = 10
        card.layer.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -8),
        ])
        return card
    }

    // MARK: - 交互逻辑

    private func applyPreset(_ preset: EndpointPreset) {
        draftEndpoint = preset.baseURL
        isKeylessService = preset.prefersKeyless
        if preset.prefersKeyless {
            draftAPIKey = ""
        }
        clearStatus()
        refreshUI()
    }

    private func readSingleFieldFromClipboard() -> String? {
        guard let raw = clipboardReader()?.trimmed, !raw.isEmpty else {
            showStatus("剪贴板为空，请先复制对应内容再点粘贴。", warning: true)
            return nil
        }
        if Self.isDisallowedBundleOrBridgeText(raw) {
            showStatus("不支持整包或桥接文本，请分别复制单个字段后再粘贴。", warning: true)
            return nil
        }
        if raw.contains("\n") || raw.contains("\r") {
            showStatus("请仅复制单行内容后再粘贴。", warning: true)
            return nil
        }
        return raw
    }

    private static func isDisallowedBundleOrBridgeText(_ text: String) -> Bool {
        let trimmed = text.trimmed
        if trimmed.hasPrefix(GoutouConfig.marker) { return true }
        if GoutouSmartBridge.isTextTransfer(trimmed) { return true }
        return false
    }

    private func handlePasteEndpoint() {
        guard let text = readSingleFieldFromClipboard() else { return }
        let probe = GoutouConfig(baseURL: text, model: "probe", apiKey: "")
        guard probe.chatCompletionsURL != nil else {
            showStatus("剪贴板内容不是有效的 http(s) 接口地址。", warning: true)
            return
        }
        draftEndpoint = text
        clearStatus()
        refreshUI()
    }

    private func handlePasteModel() {
        guard let text = readSingleFieldFromClipboard() else { return }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || text.count > 200 {
            showStatus("剪贴板内容不像模型名称，请复制单个模型 ID。", warning: true)
            return
        }
        draftModel = text
        clearStatus()
        refreshUI()
    }

    private func handlePasteKey() {
        guard !isKeylessService else {
            showStatus("当前已开启无密钥服务，如需粘贴 API Key 请先关闭无密钥模式。", warning: false)
            return
        }
        guard let text = readSingleFieldFromClipboard() else { return }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || text.count > 4096 {
            // 绝不在提示语中回显剪贴板原文
            showStatus("剪贴板内容格式异常，请复制单个 API Key。", warning: true)
            return
        }
        draftAPIKey = text
        clearStatus()
        refreshUI()
    }

    private func handleToggleKeyless() {
        isKeylessService.toggle()
        if isKeylessService {
            draftAPIKey = ""
        }
        clearStatus()
        refreshUI()
    }

    private func handleCancel() {
        clearDraft()
        onCancel?()
    }

    private func handleConfirm() {
        let cleanEndpoint = draftEndpoint.trimmed
        let cleanModel = draftModel.trimmed
        let cleanKey = isKeylessService ? "" : draftAPIKey.trimmed

        let candidate = GoutouConfig(
            baseURL: cleanEndpoint,
            model: cleanModel,
            apiKey: cleanKey
        )

        guard candidate.chatCompletionsURL != nil else {
            showStatus("请先粘贴有效的 http(s) 接口地址（Endpoint）。", warning: true)
            return
        }
        guard !cleanModel.isEmpty else {
            showStatus("请先粘贴模型名称（Model）。", warning: true)
            return
        }
        if !isKeylessService && cleanKey.isEmpty {
            showStatus("请先粘贴 API Key，或开启「无密钥服务」。", warning: true)
            return
        }

        clearDraft()
        onConfirm?(candidate)
    }

    private func showStatus(_ message: String, warning: Bool) {
        statusMessage = message
        statusIsWarning = warning
        refreshUI()
    }

    private func clearStatus() {
        statusMessage = nil
        statusIsWarning = false
    }

    // MARK: - 状态刷新

    private func refreshUI() {
        let cleanEndpoint = draftEndpoint.trimmed
        let cleanModel = draftModel.trimmed
        let hasKey = !draftAPIKey.trimmed.isEmpty

        if cleanEndpoint.isEmpty {
            endpointValueLabel.text = "未粘贴（如 https://api.deepseek.com/v1）"
            endpointValueLabel.textColor = GoutouTheme.secondary
            endpointTargetLabel.text = nil
            endpointTargetLabel.isHidden = true
            endpointClearButton.isHidden = true
        } else {
            endpointValueLabel.text = cleanEndpoint
            endpointValueLabel.textColor = GoutouTheme.text
            if let resolved = GoutouConfig(baseURL: cleanEndpoint, model: "m", apiKey: "").chatCompletionsURL {
                endpointTargetLabel.text = "请求端点：\(resolved.absoluteString)"
                endpointTargetLabel.isHidden = false
            } else {
                endpointTargetLabel.text = "地址格式无效"
                endpointTargetLabel.isHidden = false
            }
            endpointClearButton.isHidden = false
        }

        if cleanModel.isEmpty {
            modelValueLabel.text = "未粘贴（如 deepseek-chat / gpt-4o-mini）"
            modelValueLabel.textColor = GoutouTheme.secondary
            modelClearButton.isHidden = true
        } else {
            modelValueLabel.text = cleanModel
            modelValueLabel.textColor = GoutouTheme.text
            modelClearButton.isHidden = false
        }

        if isKeylessService {
            keyValueLabel.text = "已选择无密钥服务（留空，保存时将安全清空旧密钥）"
            keyValueLabel.textColor = GoutouTheme.secondary
            keyPasteButton.isEnabled = false
            keyPasteButton.alpha = 0.45
            keyClearButton.isHidden = true
            keylessToggleButton.setTitle("无密钥服务（如本地 Ollama）：开 ✓", for: .normal)
            keylessToggleButton.applyStyle(
                background: GoutouTheme.candidatePrimary,
                cornerRadius: 8,
                foreground: GoutouTheme.candidatePrimaryText
            )
        } else {
            keyPasteButton.isEnabled = true
            keyPasteButton.alpha = 1.0
            keyClearButton.isHidden = !hasKey
            if hasKey {
                // 密钥全程遮挡，不回显任何字符
                keyValueLabel.text = "••••••••（已粘贴，已遮挡且不回显）"
                keyValueLabel.textColor = GoutouTheme.text
            } else {
                keyValueLabel.text = "未粘贴（点右侧粘贴，或开启下方无密钥服务）"
                keyValueLabel.textColor = GoutouTheme.secondary
            }
            keylessToggleButton.setTitle("无密钥服务（如本地 Ollama）：关", for: .normal)
            keylessToggleButton.applyStyle(
                background: GoutouTheme.panelControl,
                cornerRadius: 8,
                foreground: GoutouTheme.text
            )
        }

        let endpointPreview = cleanEndpoint.isEmpty ? "待粘贴" : cleanEndpoint
        let modelPreview = cleanModel.isEmpty ? "待粘贴" : cleanModel
        let keyPreview: String
        if isKeylessService {
            keyPreview = "无密钥服务（留空）"
        } else if hasKey {
            keyPreview = "••••••••（已遮挡）"
        } else {
            keyPreview = "待粘贴"
        }
        confirmSummaryLabel.text = "地址：\(endpointPreview)\n模型：\(modelPreview)\n密钥：\(keyPreview)"
        existingConfigNoteLabel.isHidden = !hasExistingConfig

        if let statusMessage, !statusMessage.isEmpty {
            statusLabel.text = statusMessage
            statusLabel.textColor = statusIsWarning ? GoutouTheme.warning : GoutouTheme.secondary
            statusLabel.isHidden = false
        } else {
            statusLabel.text = nil
            statusLabel.isHidden = true
        }
    }
}
