import SwiftUI
import UIKit

/// Tab 2：主 App 本机模型接口配置页。
/// 支持常用服务商一键预设、填 API + Key 后自动拉取 `/models` 并搜索选择模型，仅保存至主 App 本机 Keychain（绝不写入系统剪贴板）。
struct APIConfigView: View {
    @Binding var config: GoutouConfig

    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var reasoningEffort: GoutouReasoningEffort = .auto
    @State private var visionEnabled: Bool = true
    @State private var liveWebSearchEnabled: Bool = true
    @State private var webSearchProvider: String = "auto"
    @State private var webSearchAPIKey: String = ""
    @State private var fastModel: String = ""
    @State private var deepModel: String = ""
    @State private var visionModel: String = ""
    @State private var brainServerURL: String = ""
    @State private var brainServerToken: String = ""
    @State private var brainHealthMessage: String?
    @State private var isTestingBrain = false
    @State private var revealKey = false

    @State private var fetchedModels: [String] = []
    @State private var isFetchingModels = false
    @State private var fetchError: String?
    @State private var showsModelPicker = false
    @State private var showsManualModel = false
    @State private var saved = false
    @State private var saveError: String?

    private var currentConfig: GoutouConfig {
        GoutouConfig(
            baseURL: baseURL.trimmed,
            model: model.trimmed,
            apiKey: apiKey.trimmed,
            reasoningEffort: reasoningEffort,
            visionEnabled: visionEnabled,
            liveWebSearchEnabled: liveWebSearchEnabled,
            webSearchProvider: webSearchProvider,
            webSearchAPIKey: webSearchAPIKey.trimmed,
            fastModel: fastModel.trimmed,
            deepModel: deepModel.trimmed,
            visionModel: visionModel.trimmed,
            brainServerURL: brainServerURL.trimmed,
            brainServerToken: brainServerToken.trimmed
        )
    }

    private var canFetchModels: Bool {
        !baseURL.trimmed.isEmpty && !isFetchingModels
    }

    var body: some View {
        List {
            presetSection
            endpointSection
            modelSection
            reasoningSection
            ultraRoutingAndCloudBrainSection
            saveSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("模型接口")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: syncFromBinding)
        .onChange(of: baseURL) { _ in
            saved = false
            saveError = nil
        }
        .onChange(of: apiKey) { _ in
            saved = false
            saveError = nil
        }
        .onChange(of: model) { _ in
            saved = false
            saveError = nil
        }
        .onChange(of: reasoningEffort) { _ in
            saved = false
            persistConfig()
        }
        .onChange(of: visionEnabled) { _ in
            saved = false
            persistConfig()
        }
        .onChange(of: liveWebSearchEnabled) { _ in
            saved = false
            persistConfig()
        }
        .onChange(of: webSearchProvider) { _ in
            saved = false
            persistConfig()
        }
        .onChange(of: webSearchAPIKey) { _ in
            saved = false
            saveError = nil
        }
        .onChange(of: fastModel) { _ in saved = false }
        .onChange(of: deepModel) { _ in saved = false }
        .onChange(of: visionModel) { _ in saved = false }
        .onChange(of: brainServerURL) { _ in
            saved = false
            brainHealthMessage = nil
        }
        .onChange(of: brainServerToken) { _ in saved = false }
        .sheet(isPresented: $showsModelPicker) {
            ModelPickerSheet(
                models: fetchedModels,
                selectedModel: $model,
                onSelect: { picked in
                    model = picked
                    persistConfig()
                }
            )
        }
    }

    // MARK: - 快捷服务商预设

    private var presetSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(GoutouProviderPreset.all) { preset in
                        let isSelected = baseURL.trimmed.lowercased() == preset.baseURL.lowercased()
                        Button {
                            baseURL = preset.baseURL
                            fetchError = nil
                            fetchedModels = []
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Text(preset.name)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Color.accentColor : Color(.tertiarySystemFill))
                                )
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
        } header: {
            Text("常用服务商")
        }
    }

    // MARK: - API 地址与 Key

    private var endpointSection: some View {
        Section {
            HStack(spacing: 8) {
                TextField("https://api.deepseek.com/v1", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                if !baseURL.isEmpty {
                    Button {
                        baseURL = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Group {
                    if revealKey {
                        TextField("API Key (sk-...，无密钥服务可留空)", text: $apiKey)
                    } else {
                        SecureField("API Key (sk-...，无密钥服务可留空)", text: $apiKey)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    revealKey.toggle()
                } label: {
                    Image(systemName: revealKey ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                if apiKey.isEmpty {
                    Button("粘贴") {
                        if let text = UIPasteboard.general.string?.trimmed,
                           !text.isEmpty,
                           !text.hasPrefix(GoutouConfig.marker),
                           !GoutouSmartBridge.isTextTransfer(text) {
                            apiKey = text
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("接口凭据")
        } footer: {
            Text("兼容 OpenAI 格式接口、中转站与本地无密钥服务（如 Ollama）；API Key 仅保存在主 App 本机 Keychain，绝不写入系统剪贴板。")
        }
    }

    // MARK: - 自动获取模型 + 选择器

    private var modelSection: some View {
        Section {
            Button {
                Task { await fetchModels() }
            } label: {
                HStack {
                    Label(
                        isFetchingModels ? "正在获取模型列表…" : (fetchedModels.isEmpty ? "获取模型列表" : "重新获取模型"),
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                    Spacer()
                    if isFetchingModels {
                        ProgressView()
                    } else if !fetchedModels.isEmpty {
                        Text("\(fetchedModels.count) 个可用")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!canFetchModels)

            if !fetchedModels.isEmpty {
                Button {
                    showsModelPicker = true
                } label: {
                    HStack {
                        Text("当前模型")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(model.trimmed.isEmpty ? "请选择" : model.trimmed)
                            .foregroundStyle(model.trimmed.isEmpty ? Color.accentColor : Color.secondary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            } else if !model.trimmed.isEmpty && !showsManualModel {
                HStack {
                    Text("当前模型")
                    Spacer()
                    Text(model.trimmed)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if let error = fetchError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                        .padding(.top, 2)
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            DisclosureGroup("手动输入模型名（可选）", isExpanded: $showsManualModel) {
                TextField("例如 deepseek-chat / gpt-4o-mini", text: $model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } header: {
            Text("选择模型")
        } footer: {
            Text("填好 API 地址和 Key 后直接点「获取模型列表」即可搜索选择，无需手敲模型名。")
        }
    }

    // MARK: - 思考强度（Reasoning Effort）

    private var reasoningSection: some View {
        Section {
            Picker("思考强度", selection: $reasoningEffort) {
                ForEach(GoutouReasoningEffort.allCases) { level in
                    Text(level.shortTitle).tag(level)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                Text(reasoningEffort.title)
                    .font(.subheadline.weight(.semibold))
                Text(reasoningEffort.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

            Toggle(isOn: $visionEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("👁️ 多模态视觉直读截图（推荐）")
                    Text("看懂她发的自拍/表情包/美食/语音条；若模型仅支持纯文本将自动无感降级为 OCR")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $liveWebSearchEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("🌐 现实世界实时联网检索")
                    Text("聊到餐厅/电影/天气/热点时 2 秒内检索真实世界细节，告别编空气套话")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if liveWebSearchEnabled {
                Picker("联网数据源", selection: $webSearchProvider) {
                    Text("自动免费源（天气/百科）").tag("auto")
                    Text("博查 Bocha（中文联网）").tag("bocha")
                    Text("Tavily（通用联网）").tag("tavily")
                    Text("高德 POI（真实餐厅/展馆）").tag("amap")
                }
                if webSearchProvider != "auto" {
                    SecureField("联网服务 API Key（仅存本机安全 Keychain）", text: $webSearchAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        } header: {
            Text("智能体大脑能力（视觉 / 联网 / 思考强度）")
        } footer: {
            Text("自动适配 OpenAI / Gemini / DeepSeek / 通义千问(enable_thinking) / 豆包方舟(thinking) / 智谱及常见中转站；若中转站不支持该参数会自动降级重试，绝不报错卡死。")
        }
    }

    // MARK: - v5.0.7 三脑多模型分流 + 个人私有大脑后端（可选）

    private var ultraRoutingAndCloudBrainSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("⚡ Fast 极速模型（顶栏流式/快速润色，留空复用主模型）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("如 gemini-2.5-flash / deepseek-chat", text: $fastModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("🧠 Deep 深度模型（3 专家并发辩论/复杂策略，留空复用主模型）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("如 claude-sonnet-4 / deepseek-reasoner", text: $deepModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("👁️ Vision 视觉模型（读图/朋友圈/表情包，留空复用主模型）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("如 gpt-4o / qwen-vl-max", text: $visionModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("☁️ 个人私有大脑后端（Goutou Brain Server · 可选）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("http://你的电脑或VPS地址:8765（留空走纯本机模式）", text: $brainServerURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }
            if !brainServerURL.trimmed.isEmpty {
                SecureField("私有大脑 Bearer Token（仅存 Keychain）", text: $brainServerToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button {
                    Task {
                        isTestingBrain = true
                        let status = await GoutouBrainServerClient.checkHealth(config: currentConfig)
                        await MainActor.run {
                            isTestingBrain = false
                            if let status, status.ok {
                                brainHealthMessage = "✅ 已连通 Goutou Brain \(status.version) · \(status.mcpToolCount) 个 MCP 工具在线"
                            } else {
                                brainHealthMessage = "⚠️ 暂未连通（不影响本机离线/直连模式，检查地址或服务是否启动）"
                            }
                        }
                    }
                } label: {
                    HStack {
                        Label(isTestingBrain ? "正在探测私有大脑…" : "测试私有大脑连通与 MCP 工具", systemImage: "network")
                        Spacer()
                        if isTestingBrain { ProgressView() }
                    }
                }
                .disabled(isTestingBrain)
            }
            if let msg = brainHealthMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(msg.hasPrefix("✅") ? .green : .orange)
            }
        } header: {
            Text("Goutou OS Ultra · 三脑分流与私有大脑后端")
        } footer: {
            Text("不填后端地址时 100% 纯手机端独立运行；填上自己电脑/VPS 运行的 Goutou Brain Server 后自动解锁服务端并发 MCP 现实工具与 24/7 记忆压缩，断连秒回本机。")
        }
    }

    // MARK: - 仅保存主 App 本机配置（绝不写剪贴板、不做假同步）

    private var saveSection: some View {
        Section {
            Button {
                saveLocalConfig()
            } label: {
                HStack {
                    Spacer()
                    Label(
                        saved ? "已保存到主 App 本机" : "保存主 App 接口配置",
                        systemImage: saved ? "checkmark.circle.fill" : "lock.shield.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(.white)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(
                currentConfig.isReady
                    ? (saved ? Color.green : Color.accentColor)
                    : Color(.systemGray4)
            )
            .disabled(!currentConfig.isReady)

            if let saveError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                        .padding(.top, 2)
                    Text(saveError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("主 App 与无感识屏：使用此处本机配置", systemImage: "iphone")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("「轻点背面 / 快捷指令识屏」、总参谋、关系复盘均直接使用主 App 本机 Keychain 凭据，不会写入系统剪贴板。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
                Label(
                    SharedConstants.isSharedContainerAvailable ? "App Group 共享通道已就绪" : "键盘微信内直连：需在键盘独立配置",
                    systemImage: SharedConstants.isSharedContainerAvailable ? "checkmark.shield.fill" : "keyboard"
                )
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(SharedConstants.isSharedContainerAvailable ? Color.green : Color.primary)
                Text(
                    SharedConstants.isSharedContainerAvailable
                        ? "当前签名已挂载共享容器（\(SharedConstants.appGroupID)）与共享 Keychain，在此保存后键盘扩展可自动直连使用，无需重复配置。"
                        : "免费侧载无共享容器，主 App 不会也不应把密钥同步给键盘。如需键盘内直连 AI，请切到「狗头军师」键盘 → 点 🐶 → ⚙ 设置 →「配置键盘本机接口」逐项粘贴保存。"
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } header: {
            Text("保存与生效路径")
        }
    }

    // MARK: - 动作

    private func syncFromBinding() {
        if baseURL.isEmpty && model.isEmpty && apiKey.isEmpty {
            baseURL = config.baseURL
            model = config.model
            apiKey = config.apiKey
            reasoningEffort = config.reasoningEffort
            visionEnabled = config.visionEnabled
            liveWebSearchEnabled = config.liveWebSearchEnabled
            webSearchProvider = config.webSearchProvider
            webSearchAPIKey = config.webSearchAPIKey
            fastModel = config.fastModel
            deepModel = config.deepModel
            visionModel = config.visionModel
            brainServerURL = config.brainServerURL
            brainServerToken = config.brainServerToken
        }
    }

    @MainActor
    private func fetchModels() async {
        isFetchingModels = true
        fetchError = nil
        defer { isFetchingModels = false }

        do {
            let result = try await GoutouModelService.fetchModels(baseURL: baseURL, apiKey: apiKey)
            baseURL = result.resolvedBaseURL
            fetchedModels = result.models
            if model.trimmed.isEmpty, let first = result.models.first {
                model = first
            }
            persistConfig()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            showsModelPicker = true
        } catch {
            fetchError = error.localizedDescription
            showsManualModel = true
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }

    private func persistConfig() {
        let updated = currentConfig
        guard updated.hasValidEndpoint else {
            config = updated
            return
        }
        if updated.save() {
            config = updated
            saveError = nil
        } else {
            saveError = "本机安全存储写入失败，原有配置未被覆盖，请解锁设备后重试。"
        }
    }

    private func saveLocalConfig() {
        let updated = currentConfig
        guard updated.isReady else { return }
        guard updated.chatCompletionsURL != nil else {
            saved = false
            saveError = "API 地址格式不正确，请填写以 https:// 或 http:// 开头的有效地址。"
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        guard updated.save() else {
            saved = false
            saveError = "本机安全存储写入失败，原有配置未被覆盖，请解锁设备后重试。"
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        config = updated
        saved = true
        saveError = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - 可搜索模型选择器 Sheet

private struct ModelPickerSheet: View {
    let models: [String]
    @Binding var selectedModel: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var filteredModels: [String] {
        let keyword = searchText.trimmed
        guard !keyword.isEmpty else { return models }
        return models.filter { $0.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredModels.isEmpty {
                    Text("没有匹配「\(searchText)」的模型")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredModels, id: \.self) { id in
                        Button {
                            selectedModel = id
                            onSelect(id)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismiss()
                        } label: {
                            HStack {
                                Text(id)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer()
                                if id == selectedModel.trimmed {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索模型，如 deepseek / gpt-4o")
            .navigationTitle("选择模型（\(models.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
