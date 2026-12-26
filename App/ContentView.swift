import SwiftUI
import UIKit

/// 主 App 根视图：极简三页原生 iOS TabView（军师 / 接口 / 设置）。
struct ContentView: View {
    @State private var selectedTab: Tab = .home
    @State private var config: GoutouConfig = GoutouConfig.load() ?? .empty

    enum Tab: Hashable {
        case home
        case api
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeTabView(
                config: $config,
                onOpenAPIConfig: { selectedTab = .api }
            )
            .tabItem {
                Label("军师", systemImage: "sparkles")
            }
            .tag(Tab.home)

            APIConfigView(config: $config)
                .tabItem {
                    Label("接口", systemImage: "cpu")
                }
                .tag(Tab.api)

            SettingsTabView(
                config: config,
                onOpenAPIConfig: { selectedTab = .api }
            )
            .tabItem {
                Label("设置", systemImage: "gearshape")
            }
            .tag(Tab.settings)
        }
        .onAppear {
            if let stored = GoutouConfig.load() {
                config = stored
            }
        }
    }
}

// MARK: - Tab 1: 军师首页（极简卡片布局）

private struct HomeTabView: View {
    @Binding var config: GoutouConfig
    let onOpenAPIConfig: () -> Void

    @State private var draft = ""
    @State private var showsGuide = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    heroHeaderCard
                    quickTryCard
                    ocrFeatureCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("狗头军师")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showsGuide = true
                    } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.body)
                    }
                    .accessibilityLabel("使用指南")
                }
            }
            .sheet(isPresented: $showsGuide) {
                QuickGuideSheet()
            }
        }
    }

    /// 品牌头 + 接口状态胶囊
    private var heroHeaderCard: some View {
        Button(action: onOpenAPIConfig) {
            HStack(spacing: 14) {
                appIconThumbnail

                VStack(alignment: .leading, spacing: 5) {
                    Text(config.isReady ? "AI 军师已就绪" : "配置你的 AI 接口")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(config.isReady ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(config.isReady ? config.model.trimmed : "填入 API 和 Key，一键拉取模型")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var appIconThumbnail: some View {
        if let image = UIImage(named: "AppIconPreview") ?? UIImage(named: "AppIcon60x60") {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.orange, Color.purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("🐶")
                    .font(.system(size: 28))
            }
            .frame(width: 52, height: 52)
        }
    }

    /// 键盘试打体验卡片
    private var quickTryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("体验键盘", systemImage: "keyboard")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !draft.isEmpty {
                    Button("清空") {
                        draft = ""
                    }
                    .font(.footnote.weight(.medium))
                }
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft)
                    .frame(minHeight: 104)
                    .scrollContentBackground(.hidden)
                    .font(.body)

                if draft.isEmpty {
                    Text("点击这里，长按 🌐 切到「狗头军师」试试打字或点 🐶 军师…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.tertiarySystemGroupedBackground))
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    /// 核心工具卡片：截图识别聊天
    private var ocrFeatureCard: some View {
        NavigationLink {
            ChatOCRView()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.blue, Color.cyan],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "text.viewfinder")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text("识别聊天截图")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("本机离线 OCR，自动整理左右对话")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 极简使用指南 Sheet

private struct QuickGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GuideStepRow(number: "1", title: "添加系统键盘", detail: "设置 → 通用 → 键盘 → 添加「狗头军师」，并开启「允许完全访问」。")
                    GuideStepRow(number: "2", title: "配置模型并同步", detail: "在「接口」页填 API 地址与 Key → 拉取并选定模型 → 点「复制到键盘」。")
                    GuideStepRow(number: "3", title: "键盘里一键分析", detail: "切到狗头键盘 → 顶栏 🐶 → ⚙ 设置导入配置；复制对方消息 → 点「对方」→「分析」。")
                } header: {
                    Text("三步上手")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("使用指南")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct GuideStepRow: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ContentView()
}
