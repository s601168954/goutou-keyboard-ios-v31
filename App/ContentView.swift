import SwiftUI
import UIKit

/// 狗头军师 v5.0 AI Agent OS 极简三标签旗舰界面（大脑 / 关系 / 我的）。
/// 所有智能体验 95% 原地落在微信键盘内，主 App 极致清爽聚焦。
struct ContentView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedTab: Tab = .home

    enum Tab: Hashable {
        case home
        case people
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeDashboardView(selectedTab: $selectedTab)
                .tabItem {
                    Label("军师", systemImage: "brain.head.profile")
                }
                .tag(Tab.home)

            PeopleVaultView()
                .tabItem {
                    Label("关系", systemImage: "person.2.fill")
                }
                .tag(Tab.people)

            SettingsView()
                .tabItem {
                    Label("我的", systemImage: "person.crop.circle.fill")
                }
                .tag(Tab.settings)
        }
        .tint(Color.accentColor)
    }
}

// MARK: - Tab 1：旗舰工作台

private struct HomeDashboardView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @Binding var selectedTab: ContentView.Tab

    @State private var sampleText = ""
    @State private var config: GoutouConfig = GoutouConfig.load() ?? .empty
    @State private var showingBackTapGuide = false
    @State private var copiedReminderID: String?
    @State private var reminderIndex: Int = 0
    @AppStorage("goutou.onboarding.shortcutDone") private var shortcutGuideDone = false
    @AppStorage("goutou.onboarding.dismissed") private var onboardingDismissed = false
    @FocusState private var isTryingKeyboard: Bool

    private var isGoutouKeyboardEnabled: Bool {
        let active = UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []
        return active.contains { $0.lowercased().contains("keyboard") || $0.lowercased().contains("goutou") }
    }

    private var shouldShowOnboardingChecklist: Bool {
        !onboardingDismissed && (!config.isReady || !shortcutGuideDone || !isGoutouKeyboardEnabled)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroAuroraCard
                    if shouldShowOnboardingChecklist {
                        onboardingChecklistCard
                    }
                    agentCommanderHeroEntry
                    voiceAndPrivacyBanner
                    agentWorkspaceIDEBanner
                    superHubEntryBanner
                    let reminders = vault.todayReminders
                    if !reminders.isEmpty {
                        let safeIdx = reminderIndex % reminders.count
                        memoryReminderBanner(reminders[safeIdx], index: safeIdx, total: reminders.count)
                    }
                    backTapShortcutBanner
                    if let active = vault.activePerson {
                        activePersonCard(active)
                    }
                    keyboardSandboxCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle("狗头军师")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        AppHaptics.light()
                        showingBackTapGuide = true
                    } label: {
                        Image(systemName: "bolt.circle.fill")
                            .foregroundStyle(Color.goutouAmber)
                    }
                    .accessibilityLabel("无感识屏快捷配置")
                }
            }
            .onAppear {
                config = GoutouConfig.load() ?? .empty
            }
            .sheet(isPresented: $showingBackTapGuide) {
                BackTapGuideSheet()
            }
        }
    }

    // MARK: - 动态流光 Hero 卡

    private var heroAuroraCard: some View {
        ZStack(alignment: .bottomLeading) {
            BreathingAuroraBackground()

            Image("HeroBannerArt")
                .resizable()
                .scaledToFill()
                .opacity(0.68)
                .overlay(
                    LinearGradient(
                        colors: [.black.opacity(0.08), .black.opacity(0.72)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    NavigationLink {
                        APIConfigView(config: $config)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(config.isReady ? Color.green : Color.orange)
                                .frame(width: 7, height: 7)
                            Text(config.isReady ? config.model : "点击配置 AI 模型 ›")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "5.0.9")")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 36)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Goutou Sovereign OS · 端云主权智能体")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("斜杠终端托盘 · 语义幽灵补全 · 2轮动态蜂群 · 本地 PII 脱敏 · 深度做梦")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.86))
                }

                HStack(spacing: 8) {
                    heroStatPill(value: "\(vault.people.count)", label: "人物")
                    heroStatPill(value: "\(vault.totalMemoryCount)", label: "本地记忆")
                    heroStatPill(value: "\(vault.totalAssistCount)", label: "累计助聊")
                }
            }
            .padding(16)
        }
        .frame(height: 204)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
    }

    private func heroStatPill(value: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(value)
                .font(.caption.weight(.bold))
            Text(label)
                .font(.caption2)
                .opacity(0.82)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.16))
        .clipShape(Capsule())
    }

    // MARK: - 3 步极速上手就绪清单（全部完成后自动折叠，不占首页空间）

    private var onboardingChecklistCard: some View {
        let step1Done = isGoutouKeyboardEnabled
        let step2Done = config.isReady
        let step3Done = shortcutGuideDone
        let doneCount = [step1Done, step2Done, step3Done].filter { $0 }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("3 步极速上手（\(doneCount)/3）", systemImage: "checklist")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer()
                Button("先收起") {
                    withAnimation { onboardingDismissed = true }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            Button {
                AppHaptics.light()
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                checklistRow(
                    done: step1Done,
                    step: "1",
                    title: "在系统设置开启「狗头军师」键盘与完全访问",
                    actionLabel: step1Done ? "已开启" : "去开启"
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                APIConfigView(config: $config)
            } label: {
                checklistRow(
                    done: step2Done,
                    step: "2",
                    title: "配置 AI 模型接口并测通（支持 DeepSeek / OpenAI 等）",
                    actionLabel: step2Done ? "已就绪" : "去配置"
                )
            }
            .buttonStyle(.plain)

            Button {
                AppHaptics.light()
                showingBackTapGuide = true
                shortcutGuideDone = true
            } label: {
                checklistRow(
                    done: step3Done,
                    step: "3",
                    title: "建一条「狗头识屏」4 步快捷指令（点键盘 ⚡ 秒出句）",
                    actionLabel: step3Done ? "查看" : "看步骤"
                )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.goutouAmber.opacity(0.28), lineWidth: 1)
        )
    }

    private func checklistRow(done: Bool, step: String, title: String, actionLabel: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(done ? Color(hex: 0x07C160) : Color.goutouAmber.opacity(0.18))
                    .frame(width: 22, height: 22)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text(step)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.goutouAmber)
                }
            }
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(done ? .secondary : .primary)
                .strikethrough(done, color: .secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(actionLabel)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background((done ? Color.green : Color.accentColor).opacity(0.14))
                .foregroundStyle(done ? Color.green : Color.accentColor)
                .clipShape(Capsule())
        }
        .padding(.vertical, 2)
    }

    // MARK: - 🎙️ 语音嘴替提词室 & 🛡️ 本地 PII 脱敏网关（首页直达核心入口）

    private var voiceAndPrivacyBanner: some View {
        NavigationLink {
            VoiceIntentStudioView()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(hex: 0x6366F1), Color(hex: 0x10B981)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 48, height: 48)
                    Image(systemName: "waveform.and.mic")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("🎙️ 语音嘴替 & 🛡️ 隐私脱敏网关")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("直推键盘")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0x10B981).opacity(0.16))
                            .foregroundStyle(Color(hex: 0x10B981))
                            .clipShape(Capsule())
                    }
                    Text("随口说大白话 1 秒变微信原话直推键盘 · 管理本地敏感词绝不发云端")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    // MARK: - 🐶 超级智能体总参谋总入口（首页第 1 位：ReAct 对话指挥 + 全盘主动巡检 + 节奏定时任务）

    private var agentCommanderHeroEntry: some View {
        let pendingMissions = vault.agentMissions.filter { !$0.isCompleted }
        return VStack(spacing: 10) {
            NavigationLink {
                AgentCommanderView(initialMode: .chat)
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(
                                colors: [Color(hex: 0x07C160), Color(hex: 0x0EA5E9)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                            .frame(width: 48, height: 48)
                        Image(systemName: "brain.head.profile")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("🐶 狗头超级智能体 · 总参谋")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.primary)
                            Text("ReAct 9工具+识图")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(hex: 0x07C160).opacity(0.16))
                                .foregroundStyle(Color(hex: 0x07C160))
                                .clipShape(Capsule())
                        }
                        Text("自然语言下指令：调档 · 对抗模拟她怎么回 · 写记忆 · 改方针 · 推键盘")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(PressScaleButtonStyle())

            NavigationLink {
                AgentCommanderView(initialMode: .patrol)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: pendingMissions.isEmpty ? "antenna.radiowaves.left.and.right" : "bell.badge.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.goutouAmber)
                    if let first = pendingMissions.first {
                        Text("\(first.countdownText()) · [\(first.personName)] \(first.title)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text("🛰️ 一键全盘关系主动巡检 · 排定今日最该联系谁 / 晾谁 / 发什么朋友圈")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(pendingMissions.isEmpty ? "去巡检" : "\(pendingMissions.count) 项")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.goutouAmber.opacity(0.16))
                        .foregroundStyle(Color.goutouAmber)
                        .clipShape(Capsule())
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressScaleButtonStyle())
        }
    }

    // MARK: - 💻 Goutou Code 智能体大脑 IDE（SELF.md / DOSSIER.md 撤销 / 全场景 SKILLS / 时效闭环）

    private var agentWorkspaceIDEBanner: some View {
        let connected = GoutouOSWorkspace.shared.isUsingAppGroupContainer || SharedConstants.isSharedContainerAvailable
        return NavigationLink {
            AgentWorkspaceIDEView()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(hex: 0x0EA5E9), Color(hex: 0x6366F1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 48, height: 48)
                    Image(systemName: "terminal.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("💻 Goutou Code · 智能体大脑 IDE")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(connected ? "直连" : "工作区")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((connected ? Color.green : Color.blue).opacity(0.16))
                            .foregroundStyle(connected ? Color.green : Color.blue)
                            .clipShape(Capsule())
                    }
                    Text("检视/撤回人物活体 DOSSIER · 编辑 SELF/TASTE · 职场谈判技能 · 时效提醒")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    // MARK: - 17 合 1 超级兵器库总入口

    private var superHubEntryBanner: some View {
        NavigationLink {
            SuperHubView()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(hex: 0x6366F1), Color(hex: 0xEC4899)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 48, height: 48)
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("🚀 军师超级兵器库（19 合 1）")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("全功能")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0x6366F1).opacity(0.16))
                            .foregroundStyle(Color(hex: 0x6366F1))
                            .clipShape(Capsule())
                    }
                    Text("关系星图 · 博弈3步树 · 危机72h急救 · 无限技能工坊 · Boss道场 · 战报")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    // MARK: - 今日记忆锚点主动提醒（完整多行展示，不再截断成半句）

    private func memoryReminderBanner(_ reminder: GoutouMemoryReminder, index: Int, total: Int) -> some View {
        let isCopied = (copiedReminderID == reminder.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(hex: 0x07C160).opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: reminder.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x07C160))
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(reminder.badge)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color(hex: 0x07C160).opacity(0.16))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(Capsule())
                        Text(reminder.personName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text("本地记忆锚点提醒")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if total > 1 {
                    Button {
                        AppHaptics.light()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            reminderIndex = (index + 1) % total
                        }
                    } label: {
                        Text("\(index + 1)/\(total) 换一条")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.goutouGroupedBg)
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("记忆依据：\(reminder.title)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = reminder.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button {
                UIPasteboard.general.string = reminder.suggestedOpener
                copiedReminderID = reminder.id
                AppHaptics.success()
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isCopied ? "已复制开场话术，可直接粘贴发送" : "推荐跟进开场（点此一键复制）")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(hex: 0x07C160))
                        Text(reminder.suggestedOpener)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc.fill")
                        .font(.callout)
                        .foregroundStyle(Color(hex: 0x07C160))
                        .padding(.top, 2)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x07C160).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressScaleButtonStyle(scale: 0.98))
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - 方案 A 背面轻点核心入口

    private var backTapShortcutBanner: some View {
        Button {
            AppHaptics.medium()
            showingBackTapGuide = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color.goutouAmber, Color(hex: 0xEA580C)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 48, height: 48)
                    Image(systemName: "hand.tap.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("操作按钮双合一 · 2 秒零跳转识屏")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("极速版")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.goutouAmber.opacity(0.16))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                    }
                    Text("保留静音键 + 微信内按直接视觉识屏 · 零切屏、2 秒原地弹出 4 行高杀伤原话")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    // MARK: - 当前焦点联系人卡

    private func activePersonCard(_ person: VaultPerson) -> some View {
        Button {
            AppHaptics.light()
            selectedTab = .people
        } label: {
            HStack(spacing: 14) {
                WarmthRingView(score: person.latestWarmthScore, size: 52, lineWidth: 5)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("当前关注：\(person.name)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(person.toneStyle.shortLabel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                    }
                    Text(person.activeMemories.first?.content ?? "还没有记忆，识屏一次会自动记录 TA 的喜好与近况")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    // MARK: - 键盘体验沙盒

    private var keyboardSandboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("键盘手感沙盒", systemImage: "keyboard")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !sampleText.isEmpty {
                    Button("清空") {
                        AppHaptics.light()
                        sampleText = ""
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if isTryingKeyboard {
                    Button("收起") {
                        isTryingKeyboard = false
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            TextField("点这里体验：九键 / 26 键全拼 / 空格滑移光标 / 顶栏下一句", text: $sampleText, axis: .vertical)
                .lineLimit(2...4)
                .focused($isTryingKeyboard)
                .padding(12)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("小技巧：26 键字母上滑直接打数字/符号，删除键左滑清空拼音，空格键左右滑动移光标，左上角 🐶 打开快捷中控。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
