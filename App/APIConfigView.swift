import SwiftUI
import UIKit

/// Tab 2：模型接口配置页。
/// 支持常用服务商一键预设、填 API + Key 后自动拉取 `/models` 并搜索选择模型，以及一键复制到键盘。
struct APIConfigView: View {
    @Binding var config: GoutouConfig

    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var reasoningEffort: GoutouReasoningEffort = .auto
    @State private var visionEnabled: Bool = true
    @State private var liveWebSearchEnabled: Bool = true
    @State private var revealKey = false

    @State private var fetchedModels: [String] = []
    @State private var isFetchingModels = false
    @State private var fetchError: String?
    @State private var showsModelPicker = false
    @State private var showsManualModel = false
    @State private var copied = false

    private var currentConfig: GoutouConfig {
        GoutouConfig(
            baseURL: baseURL,
            model: model,
            apiKey: apiKey,
            reasoningEffort: reasoningEffort,
            visionEnabled: visionEnabled,
            liveWebSearchEnabled: liveWebSearchEnabled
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
            syncSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("模型接口")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: syncFromBinding)
        .onChange(of: baseURL) { _ in copied = false }
        .onChange(of: apiKey) { _ in copied = false }
        .onChange(of: model) { _ in copied = false }
        .onChange(of: reasoningEffort) { _ in
            copied = false
            persistConfig()
            GoutouMemoryVault.shared.syncPrefsAndPersonToKeyboard()
        }
        .onChange(of: visionEnabled) { _ in
            copied = false
            persistConfig()
            GoutouMemoryVault.shared.syncPrefsAndPersonToKeyboard()
        }
        .onChange(of: liveWebSearchEnabled) { _ in
            copied = false
            persistConfig()
            GoutouMemoryVault.shared.syncPrefsAndPersonToKeyboard()
        }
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
                        TextField("API Key (sk-...)", text: $apiKey)
                    } else {
                        SecureField("API Key (sk-...)", text: $apiKey)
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
                        if let text = UIPasteboard.general.string?.trimmed, !text.isEmpty {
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
            Text("兼容所有 OpenAI 格式接口与中转站，Key 仅保存在本机。")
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
        } header: {
            Text("智能体大脑能力（视觉 / 联网 / 思考强度）")
        } footer: {
            Text("自动适配 OpenAI / Gemini / DeepSeek / 通义千问(enable_thinking) / 豆包方舟(thinking) / 智谱及常见中转站；若中转站不支持该参数会自动降级重试，绝不报错卡死。")
        }
    }

    // MARK: - 同步到键盘

    private var syncSection: some View {
        Section {
            Button {
                saveAndCopy()
            } label: {
                HStack {
                    Spacer()
                    Label(
                        copied ? "已复制 · 去键盘 ⚙ 设置导入" : "保存并复制到键盘",
                        systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc.fill"
                    )
                    .font(.headline)
                    .foregroundStyle(.white)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(
                currentConfig.isReady
                    ? (copied ? Color.green : Color.accentColor)
                    : Color(.systemGray4)
            )
            .disabled(!currentConfig.isReady)
        } footer: {
            Text("复制后切到「狗头军师」键盘 → 点 🐶 → ⚙ 设置 →「从剪贴板导入配置」。")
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
        config = updated
        if updated.isReady {
            updated.save()
        }
    }

    private func saveAndCopy() {
        let updated = currentConfig
        guard updated.isReady else { return }
        updated.save()
        config = updated
        UIPasteboard.general.string = updated.exportText
        GoutouMemoryVault.shared.syncPrefsAndPersonToKeyboard()
        copied = true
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
