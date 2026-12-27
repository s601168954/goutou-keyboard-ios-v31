import SwiftUI
import UIKit

/// 狗头军师 v4.0 Pro 五标签旗舰主界面（军师 / 实战 / 人物 / 灵感 / 设置）。
struct ContentView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedTab: Tab = .home

    enum Tab: Hashable {
        case home
        case dojo
        case people
        case inspiration
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeDashboardView(selectedTab: $selectedTab)
                .tabItem {
                    Label("军师", systemImage: "sparkles")
                }
                .tag(Tab.home)

            MentorDojoView()
                .tabItem {
                    Label("实战", systemImage: "waveform.path.ecg")
                }
                .tag(Tab.dojo)

            PeopleVaultView()
                .tabItem {
                    Label("人物", systemImage: "person.2.fill")
                }
                .tag(Tab.people)

            InspirationHubView()
                .tabItem {
                    Label("灵感", systemImage: "wand.and.stars")
                }
                .tag(Tab.inspiration)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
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
    @FocusState private var isTryingKeyboard: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroAuroraCard
                    backTapShortcutBanner
                    quickActionsGrid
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
                    HStack(spacing: 6) {
                        Circle()
                            .fill(config.isReady ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(config.isReady ? config.model : "未配置 AI 模型")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())

                    Spacer()

                    Text("v4.0 Pro 旗舰版")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }

                Spacer(minLength: 36)

                VStack(alignment: .leading, spacing: 4) {
                    Text("懂你的中文聊天军师")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("敲两下背面无感识屏 · 自动记住 TA · 键盘顶栏点选下一句")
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
                        Text("轻点背面 · 无感出下一句")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("推荐")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.goutouAmber.opacity(0.16))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                    }
                    Text("不切微信、不存相册，1 秒后台读屏并把 3 句候选推上键盘顶栏")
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

    // MARK: - 双格快捷功能

    private var quickActionsGrid: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                NavigationLink {
                    ChatOCRView()
                } label: {
                    quickTile(
                        icon: "photo.on.rectangle.angled",
                        colors: [Color(hex: 0x007AFF), Color(hex: 0x5856D6)],
                        title: "识图存记忆",
                        subtitle: "选截图自动分析并记住 TA"
                    )
                }
                .buttonStyle(PressScaleButtonStyle())

                NavigationLink {
                    LexiconCenterView()
                } label: {
                    quickTile(
                        icon: "character.book.closed.fill",
                        colors: [Color(hex: 0x07C160), Color(hex: 0x0EA5E9)],
                        title: "30 万 Pro 词库",
                        subtitle: "联想 / 模糊音 / 机械音效"
                    )
                }
                .buttonStyle(PressScaleButtonStyle())
            }
            HStack(spacing: 12) {
                Button {
                    AppHaptics.light()
                    selectedTab = .dojo
                } label: {
                    quickTile(
                        icon: "waveform.path.ecg",
                        colors: [Color(hex: 0xF59E0B), Color(hex: 0xEF4444)],
                        title: "8 维局势雷达",
                        subtitle: "离线情绪诊断 & 实战演练"
                    )
                }
                .buttonStyle(PressScaleButtonStyle())

                Button {
                    AppHaptics.light()
                    selectedTab = .inspiration
                } label: {
                    quickTile(
                        icon: "wand.and.stars",
                        colors: [Color(hex: 0xEC4899), Color(hex: 0x8B5CF6)],
                        title: "话术 & 狗头斗图",
                        subtitle: "语义搜话术 / 16 张高清贴纸"
                    )
                }
                .buttonStyle(PressScaleButtonStyle())
            }
        }
    }

    private func quickTile(icon: String, colors: [Color], title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
