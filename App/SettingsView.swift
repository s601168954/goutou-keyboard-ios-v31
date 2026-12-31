import SwiftUI
import UIKit

/// Tab 4：设置中心（模型接口 + 键盘 5 套皮肤与手感 + 本地记忆备份恢复 + 快捷指令 + 实验室）。
struct SettingsView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var config: GoutouConfig = GoutouConfig.load() ?? .empty
    @State private var showingBackTapGuide = false
    @State private var showingImportSheet = false
    @State private var showingConfirmImportAlert = false
    @State private var showsAdvancedKeyboardPrefs = false
    @State private var importJSONText = ""
    @State private var toastMessage: String?

    var body: some View {
        NavigationStack {
            List {
                // 0. 我的真实档案（Self OS）与品味铁律
                Section {
                    NavigationLink {
                        AgentWorkspaceIDEView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("terminal.fill", color: Color(hex: 0x0EA5E9))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("💻 Goutou Code 智能体大脑 IDE")
                                    .font(.subheadline.weight(.semibold))
                                Text("SELF.md · 人物活体 DOSSIER 快照撤销 · 全场景技能 · 时效闭环")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    NavigationLink {
                        SelfProfileView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("person.text.rectangle.fill", color: Color(hex: 0x07C160))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("🪪 我的真实档案（Self OS）& 品味")
                                    .font(.subheadline.weight(.semibold))
                                Text(vault.selfProfile.completionSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("我是谁 & 调教品味")
                }

                // 1. 模型接口 & Pro 词库引擎
                Section {
                    NavigationLink {
                        APIConfigView(config: $config)
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("cpu.fill", color: .blue)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("AI 模型接口")
                                    .font(.subheadline.weight(.semibold))
                                Text(config.isReady ? config.summary : "点击配置 API 地址、Key 与模型")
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
                        ToneDNATrainerView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("waveform.and.person.filled", color: Color(hex: 0x07C160))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Tone DNA 个人口癖克隆")
                                    .font(.subheadline.weight(.semibold))
                                Text("\(vault.toneDNA.maturityLevel.level) · 支持批量导入/截图/打字自学习")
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
                            VStack(alignment: .leading, spacing: 3) {
                                Text("狗头军师典籍 (73 篇实战 Skill)")
                                    .font(.subheadline.weight(.semibold))
                                Text("30 篇全网严选高手实战 + 43 篇典籍 + 自定义导入，键盘 AI 实时调用")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    NavigationLink {
                        LexiconCenterView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("character.book.closed.fill", color: Color(hex: 0x07C160))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Pro 词库、模糊音与机械音效")
                                    .font(.subheadline.weight(.semibold))
                                Text("30 万 Pro 词库 · 10.4 万离线语义 · 6 套按键音效")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("智能引擎与词库")
                }

                // 2. 键盘外观皮肤与原生手感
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
                        Text("键盘高度（直接控制键盘）")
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
                            Text("真人短句拆条连发模式")
                            Text("AI 自动拆成 2～3 个短气泡，键盘顶栏逐条一键连发")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $vault.keyboardPrefs.autoOpenRepliesAfterScan) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("识屏完成后自动弹出多行回复页")
                            Text("每行一条完整回复带策略定位，选完即发更省心")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    DisclosureGroup("高级识屏与传输参数（8 项）", isExpanded: $showsAdvancedKeyboardPrefs) {
                        Toggle(isOn: $vault.keyboardPrefs.proactiveWhisperEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("✨ 打字停顿自动弹出顶栏 AI 耳语")
                                Text("默认关闭以保持纯净打字；开启后停顿约 1 秒会在顶栏主动给续写/防踩雷提示")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.smartBarAutoDetect) {
                            Label("顶栏自动监听并弹出识屏回复", systemImage: "sparkles.rectangle.stack")
                        }
                        Toggle(isOn: $vault.keyboardPrefs.fastScanModeEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("⚡ 极速 2 秒识屏模式（推荐）")
                                Text("2 秒直出 4 条高杀伤原话与节奏判决；需要完整三步路线时再点「AI 深度操盘」")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.sseStreamingEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("🌊 首句秒出流式加速")
                                Text("第一条完整回复生成好就立刻能点，无需干等全部完成")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.localBackCorrectionEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("✏️ 打错字自动回溯轻修正")
                                Text("继续打字发现前字选错（如 想→像）顶栏轻提示一键改回并可撤销")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.clipboardBridgeTransferEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("🛡️ 剪贴板安全传句（免费侧载兜底）")
                                Text("仅传当前放行的回复胶囊（5 分钟过期，绝不含 API 密钥与私密档案）")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.keepKeyboardOpenOnScan) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("识屏时保持键盘焦点")
                                Text("自动裁剪键盘区只扫聊天气泡，识屏完切回微信直接弹出回复")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Toggle(isOn: $vault.keyboardPrefs.shortcutScanEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("点键盘 ⚡ 一键唤起快捷指令识屏")
                                Text("自动运行下方指定名称的快捷指令完成识屏")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Text("快捷指令名称")
                                .font(.subheadline)
                            Spacer()
                            TextField("狗头识屏", text: $vault.keyboardPrefs.shortcutScanName)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline.weight(.medium))

                    Button {
                        AppHaptics.success()
                        vault.syncPrefsAndPersonToKeyboard()
                        showToast("皮肤与手感设置已同步到键盘")
                    } label: {
                        Label("立即应用并同步到键盘", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                } header: {
                    Text("键盘手感与皮肤")
                } footer: {
                    Text("微信输入法级极简布局（九宫格 + 26 键上滑快输 + 剪贴板 + 全屏候选 + 5 套皮肤）。")
                }

                // 3. 系统入口与快捷指令
                Section {
                    Button {
                        AppHaptics.light()
                        showingBackTapGuide = true
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("hand.tap.fill", color: Color.goutouAmber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("轻点背面 · 无感出下一句向导")
                                    .foregroundStyle(.primary)
                                Text("绑定快捷指令，微信内敲两下背面秒出回复")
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
                            settingsIcon("keyboard.fill", color: .green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("前往系统设置开启键盘与粘贴权限")
                                    .foregroundStyle(.primary)
                                Text("开启「允许完全访问」与「从其他 App 粘贴：允许」")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("快捷与权限")
                }

                // 4. 本地记忆隐私与备份
                Section {
                    Button {
                        if let json = vault.exportBackupJSON() {
                            UIPasteboard.general.string = json
                            AppHaptics.success()
                            showToast("已复制全部 \(vault.people.count) 位联系人与 \(vault.totalMemoryCount) 条记忆备份（JSON）")
                        }
                    } label: {
                        Label("复制本地记忆库备份（JSON）", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        importJSONText = ""
                        showingImportSheet = true
                    } label: {
                        Label("从备份 JSON 恢复记忆库", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("数据与隐私")
                } footer: {
                    Text("人物档案、记忆与模型 API Key 均仅保存在你的手机本地，不上传任何第三方中转服务器。")
                }

                // 5. 实验室、经典工具箱与关于
                Section {
                    NavigationLink {
                        SuperHubView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("square.grid.2x2.fill", color: Color(hex: 0x6366F1))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("经典工具箱（19 合 1 兵器库）")
                                Text("语音嘴替、星图、博弈树、危机急救、Boss 道场与技能工坊")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink {
                        MentorDojoView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("waveform.path.ecg", color: Color(hex: 0xF59E0B))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("聊天截图复盘 & 实时润色台")
                                Text("导入长截图复盘或手动润色")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink {
                        InspirationHubView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("wand.and.stars", color: Color(hex: 0xEC4899))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("灵感库 & 狗头斗图")
                                Text("高清表情包与话术灵感")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink {
                        LabsDiagnosticView()
                    } label: {
                        HStack(spacing: 12) {
                            settingsIcon("flask.fill", color: .purple)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("实验室与诊断")
                                Text("实时录屏 OCR 实验、App Group 通信探测")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    HStack {
                        Text("版本")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "5.0.9")
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("离线 Pro 引擎")
                        Spacer()
                        Text("43 篇 Skill + 30 万词库 + 10.4 万语义")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("更多")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的")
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
            .sheet(isPresented: $showingImportSheet) {
                NavigationStack {
                    VStack(spacing: 12) {
                        HStack {
                            Text("粘贴之前导出的狗头军师备份 JSON：")
                                .font(.subheadline)
                            Spacer()
                            Button("📋 粘贴剪贴板") {
                                if let str = UIPasteboard.general.string, !str.isEmpty {
                                    importJSONText = str
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                        TextEditor(text: $importJSONText)
                            .font(.system(.caption, design: .monospaced))
                            .padding(8)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(16)
                    .background(Color.goutouGroupedBg.ignoresSafeArea())
                    .navigationTitle("恢复记忆库")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showingImportSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("导入恢复") {
                                showingConfirmImportAlert = true
                            }
                            .disabled(importJSONText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .alert("确认覆盖恢复本地档案？", isPresented: $showingConfirmImportAlert) {
                        Button("取消", role: .cancel) {}
                        Button("确认覆盖导入", role: .destructive) {
                            if let count = vault.importBackupJSON(importJSONText) {
                                AppHaptics.success()
                                showingImportSheet = false
                                showToast("已成功恢复 \(count) 位联系人档案与个人配置")
                            } else {
                                showToast("JSON 格式无效，请检查内容")
                            }
                        }
                    } message: {
                        Text("导入将使用备份文件替换当前全部联系人、记忆、个人档案与品味规则，建议先复制一份当前备份。")
                    }
                }
            }
        }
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
                // 迷你键帽缩略预览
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
                    Label("实时屏幕识别（实验）", systemImage: "record.circle")
                }
                NavigationLink {
                    AppGroupDiagnosticView()
                } label: {
                    Label("App Group 共享通道诊断", systemImage: "wrench.and.screwdriver")
                }
            } header: {
                Text("高级工具")
            } footer: {
                Text("免费 Apple ID 侧载推荐使用「轻点背面 · 无感识屏出下一句」，无需 App Group 权限即可秒传键盘。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("实验室与诊断")
        .navigationBarTitleDisplayMode(.inline)
    }
}
