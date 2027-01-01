import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Tab 3：极简清晰设置中心（v5.0.19）：
/// - 区块 1「直接控制键盘」：明确标注保存即实时同步键盘（皮肤/236pt或252pt高度/核心手感/词库音效）
/// - 区块 2「控制 AI 与电脑大脑」：模型与 PC 连接、我的画像与自动口癖、军师秘籍
/// - 区块 3「无 PC 备选、权限与数据」：手机识屏向导（全局唯一入口）、系统权限、JSON 备份
/// - 区块 4「旧版工具与实验室归档（保留）」：默认折叠，零删除旧代码，零干扰日常使用
struct SettingsView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var config: GoutouConfig = GoutouConfig.load() ?? .empty
    @State private var showingBackTapGuide = false
    @State private var backupDocument: VaultBackupDocument?
    @State private var showingExporter = false
    @State private var showingImporter = false
    @State private var showingConfirmClearPC = false
    @State private var showingConfirmImportAlert = false
    @State private var showsLegacyArchive = false
    @State private var showsLegacyScanPrefs = false
    @State private var importJSONText = ""
    @State private var toastMessage: String?

    var body: some View {
        NavigationStack {
            List {
                // 1. 直接控制键盘
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("键盘主题皮肤")
                            .font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(GoutouKeyboardSkin.allCases) { skin in
                                    skinPreviewCard(skin)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("键盘高度")
                            .font(.subheadline.weight(.semibold))
                        Picker("键盘高度", selection: $vault.keyboardPrefs.compactHeightEnabled) {
                            Text("紧凑 236pt（推荐）").tag(true)
                            Text("标准 252pt").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)

                    Toggle(isOn: $vault.keyboardPrefs.hapticsEnabled) {
                        Label("按键细腻触感震动", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    Toggle(isOn: $vault.keyboardPrefs.keyPopupEnabled) {
                        Label("26 键按键放大预览气泡", systemImage: "text.bubble")
                    }
                    Toggle(isOn: $vault.keyboardPrefs.multiBubbleEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("真人短句拆条连发")
                            Text("把回复拆成 2～3 个短气泡，键盘顶栏逐条一键发")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $vault.keyboardPrefs.localBackCorrectionEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("打错字自动回溯轻修正")
                            Text("继续打字发现前字选错（如 想→像）顶栏轻提示一键改回")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        LexiconCenterView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("character.book.closed.fill", color: Color(hex: 0x07C160))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("词库、模糊音与按键音效")
                                    .font(.subheadline.weight(.semibold))
                                Text("30 万 Pro 词库 · 习惯词频 · 6 套机械按键音效")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Button {
                        AppHaptics.success()
                        vault.syncPrefsAndPersonToKeyboard()
                        showToast("键盘外观与手感设置已同步")
                    } label: {
                        Label("立即同步到键盘", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("⌨️ 直接控制键盘（保存即同步）")
                } footer: {
                    Text("此处所有选项直接作用于微信里的狗头键盘：九宫格、26 键全拼、236pt 紧凑高度与 5 套皮肤。")
                }

                // 2. 控制 AI 与电脑大脑
                Section {
                    NavigationLink {
                        APIConfigView(config: $config)
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("cpu.fill", color: .blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI 模型与 PC 微信伴侣")
                                    .font(.subheadline.weight(.semibold))
                                Text(aiBrainSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(config.isReady ? Color.secondary : Color.orange)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Circle()
                                .fill(config.isReady ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                        }
                    }

                    NavigationLink {
                        SelfProfileView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("person.text.rectangle.fill", color: Color(hex: 0x07C160))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("我的画像与聊天原则")
                                    .font(.subheadline.weight(.semibold))
                                Text(vault.selfProfile.completionSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    NavigationLink {
                        ToneDNATrainerView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("waveform.and.person.filled", color: Color(hex: 0x10B981))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("个人口癖与自动学习")
                                    .font(.subheadline.weight(.semibold))
                                Text("\(vault.toneDNA.maturityLevel.level) · 键盘选词删改发送后自动吸收你的语气")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    NavigationLink {
                        SkillLibraryView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("books.vertical.fill", color: Color.goutouAmber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("军师秘籍（73 篇实战典籍）")
                                    .font(.subheadline.weight(.semibold))
                                Text("30 篇高手实战 + 43 篇典籍 + 我的秘籍，PC 后端与键盘共用")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    NavigationLink {
                        SkillStudioView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("wand.and.stars", color: Color(hex: 0x6366F1))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("自定义技能插件")
                                    .font(.subheadline.weight(.semibold))
                                Text("按需开关私人人设与自定义策略指令")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("🧠 控制 AI 与电脑大脑")
                } footer: {
                    Text("保存 AI 接口时会自动同步给 PC 私有大脑，用于常驻后台预生成顶栏候选。")
                }

                // 3. 无 PC 备选、权限与数据
                Section {
                    Button {
                        AppHaptics.light()
                        showingBackTapGuide = true
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("hand.tap.fill", color: Color.goutouAmber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("无 PC 备选：手机识屏快捷指令向导")
                                    .foregroundStyle(.primary)
                                Text("出门没开电脑时，点键盘 ⚡ 或背面轻点识屏兜底")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button {
                        AppHaptics.light()
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("gearshape.fill", color: .gray)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("系统设置：键盘完全访问与粘贴权限")
                                    .foregroundStyle(.primary)
                                Text("开启「允许完全访问」与「从其他 App 粘贴：允许」")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Button {
                        guard let json = vault.exportBackupJSON() else {
                            showToast("备份失败，请重试")
                            return
                        }
                        backupDocument = VaultBackupDocument(text: json)
                        showingExporter = true
                    } label: {
                        Label("备份全部数据到文件", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showingImporter = true
                    } label: {
                        Label("从备份文件恢复", systemImage: "square.and.arrow.down")
                    }

                    if config.hasBrainServer {
                        Button(role: .destructive) {
                            showingConfirmClearPC = true
                        } label: {
                            Label("清空电脑上的聊天记录", systemImage: "trash")
                        }
                    }
                } header: {
                    Text("📱 无 PC 备选、权限与数据")
                } footer: {
                    Text("档案和记忆存在手机里。让军师出句时，最近的聊天和这个人的记忆会发给你填的模型；连了电脑，档案也会同步到你的电脑。备份文件含聊天和记忆、不含密钥，请放在安全的地方。")
                }

                // 4. 旧版工具与实验室归档（默认折叠，保留旧代码不删除）
                Section {
                    DisclosureGroup("旧版工具与实验室归档（保留）", isExpanded: $showsLegacyArchive) {
                        NavigationLink {
                            AgentCommanderView(initialMode: .chat)
                        } label: {
                            archiveRow("🐶 旧版总参谋对话与巡检", detail: "主 App 内多轮对话与定时任务")
                        }

                        NavigationLink {
                            AgentWorkspaceIDEView()
                        } label: {
                            archiveRow("💻 极客大脑文件 IDE", detail: "查看 SELF.md / DOSSIER.md / 目标 DAG")
                        }

                        NavigationLink {
                            VoiceIntentStudioView()
                        } label: {
                            archiveRow("🎙️ 语音嘴替 & PII 敏感词管理", detail: "口语转原话与本地自定义脱敏词")
                        }

                        NavigationLink {
                            SuperHubView()
                        } label: {
                            archiveRow("🚀 旧版 19 合 1 兵器库", detail: "星图 / 博弈树 / 危机急救 / Boss 道场等独立工具")
                        }

                        NavigationLink {
                            MentorDojoView()
                        } label: {
                            archiveRow("📈 旧版截图复盘道场", detail: "导入长截图复盘或手动润色")
                        }

                        NavigationLink {
                            InspirationHubView()
                        } label: {
                            archiveRow("🎨 旧版灵感库 & 狗头斗图", detail: "表情包与静态话术参考")
                        }

                        NavigationLink {
                            LabsDiagnosticView()
                        } label: {
                            archiveRow("🧪 实验室与 App Group 诊断", detail: "共享容器诊断与旧版录屏实验")
                        }

                        DisclosureGroup("高级识屏与打字辅助开关（旧版兼容）", isExpanded: $showsLegacyScanPrefs) {
                            Toggle("打字停顿弹出顶栏耳语（默认关）", isOn: $vault.keyboardPrefs.proactiveWhisperEnabled)
                            Toggle("识屏后自动弹出多行回复页", isOn: $vault.keyboardPrefs.autoOpenRepliesAfterScan)
                            Toggle("顶栏自动监听识屏回传", isOn: $vault.keyboardPrefs.smartBarAutoDetect)
                            Toggle("极速 2 秒识屏模式", isOn: $vault.keyboardPrefs.fastScanModeEnabled)
                            Toggle("首句流式加速", isOn: $vault.keyboardPrefs.sseStreamingEnabled)
                            Toggle("剪贴板安全传句（免费侧载兜底）", isOn: $vault.keyboardPrefs.clipboardBridgeTransferEnabled)
                            Toggle("识屏时保持键盘焦点", isOn: $vault.keyboardPrefs.keepKeyboardOpenOnScan)
                            Toggle("点键盘 ⚡ 唤起快捷指令识屏", isOn: $vault.keyboardPrefs.shortcutScanEnabled)
                            HStack {
                                Text("快捷指令名称")
                                Spacer()
                                TextField("狗头识屏", text: $vault.keyboardPrefs.shortcutScanName)
                                    .multilineTextAlignment(.trailing)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption.weight(.medium))
                    }
                    .font(.subheadline.weight(.medium))

                    HStack {
                        Text("版本")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "5.0.19")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("核心规格")
                        Spacer()
                        Text("73 篇 Skill · 30 万词库 · 常驻模式")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("📦 归档与关于")
                } footer: {
                    Text("旧版功能已统一折叠收拢至此，日常使用只需关注「状态 / 对象 / 设置」前三个区块。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .onAppear {
                config = GoutouConfig.load() ?? .empty
            }
            .overlay(alignment: .bottom) {
                if let toastMessage {
                    Text(toastMessage)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showingBackTapGuide) {
                BackTapGuideSheet()
            }
            .fileExporter(
                isPresented: $showingExporter, document: backupDocument, contentType: .json,
                defaultFilename: "狗头军师备份-\(Self.backupStamp())"
            ) { result in
                if case .success = result {
                    AppHaptics.success()
                    showToast("已备份 \(vault.people.count) 个人、\(vault.totalMemoryCount) 条记忆")
                }
                backupDocument = nil
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                    showToast("读不出这个文件")
                    return
                }
                importJSONText = text
                showingConfirmImportAlert = true
            }
            .alert("用备份替换现在的全部数据？", isPresented: $showingConfirmImportAlert) {
                Button("取消", role: .cancel) { importJSONText = "" }
                Button("替换", role: .destructive) {
                    if let count = vault.importBackupJSON(importJSONText) {
                        AppHaptics.success()
                        showToast("已恢复 \(count) 个人")
                    } else {
                        showToast("这不是狗头军师的备份文件，数据没动")
                    }
                    importJSONText = ""
                }
            } message: {
                Text("现在的人物和记忆会被替换；手机里会自动另存一份替换前的。")
            }
            .alert("清空电脑上的聊天记录？", isPresented: $showingConfirmClearPC) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    Task {
                        let deleted = await GoutouSovereignBrainClient.forgetOnPC(config: config)
                        showToast(deleted.map { "已清空，共 \($0) 条" } ?? "没连上电脑，什么都没删")
                    }
                }
            } message: {
                Text("删掉电脑存的聊天，以及从中学到的改写习惯。微信里的聊天不受影响。")
            }
        }
    }

    private static func backupStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmm"
        return f.string(from: Date())
    }

    private var aiBrainSubtitle: String {
        if !config.isReady {
            return "未配置模型 · 点击填写 API 与 PC 伴侣"
        }
        let pcTag = config.hasBrainServer ? " · 已配置 PC 伴侣" : " · 纯手机模式"
        return "\(config.model)\(pcTag)"
    }

    private func archiveRow(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
    }

    private func skinPreviewCard(_ skin: GoutouKeyboardSkin) -> some View {
        let selected = vault.keyboardPrefs.skin == skin
        return Button {
            AppHaptics.light()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                vault.keyboardPrefs.skin = skin
                vault.keyboardPrefs.save()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                VStack(spacing: 3) {
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: skin.previewAccentHex).opacity(0.25))
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: skin.previewAccentHex))
                            .frame(width: 24)
                    }
                    .frame(height: 8)
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(skin == .midnight ? Color(hex: 0x262938) : Color.white.opacity(0.92))
                        }
                    }
                    .frame(height: 12)
                }
                .padding(6)
                .background(skinBgPreviewColor(skin))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(skin.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(skin.subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 108)
            .padding(8)
            .background(Color.goutouGroupedBg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Color(hex: skin.previewAccentHex) : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    private func skinBgPreviewColor(_ skin: GoutouKeyboardSkin) -> Color {
        switch skin {
        case .apple: return Color(hex: 0xD1D4D9)
        case .amber: return Color(hex: 0xEAE3D8)
        case .aurora: return Color(hex: 0xDCE7F2)
        case .midnight: return Color(hex: 0x12131A)
        case .sakura: return Color(hex: 0xF3E2EA)
        }
    }

    private func settingsIcon(_ systemName: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color)
                .frame(width: 30, height: 30)
            Image(systemName: systemName)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation { toastMessage = nil }
        }
    }
}

private struct LabsDiagnosticView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    LiveScreenCaptureView()
                } label: {
                    Label("实时屏幕识别（旧版实验）", systemImage: "record.circle")
                }
                NavigationLink {
                    AppGroupDiagnosticView()
                } label: {
                    Label("App Group 共享通道诊断", systemImage: "wrench.and.screwdriver")
                }
            } header: {
                Text("开发与通道诊断")
            } footer: {
                Text("优先推荐使用 PC 微信常驻伴侣；出门无电脑时可使用设置页的「手机识屏向导」。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("实验室与诊断")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct VaultBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
