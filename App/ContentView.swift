import SwiftUI
import UIKit

/// 狗头军师 v5.0.19 极简三标签主界面：
/// - Tab 1「状态」：三盏就绪灯（键盘权限 / AI 模型 / PC 微信伴侣）+ PC 实聊实时预览 + 手感测试框
/// - Tab 2「对象」：人物记忆库 + PC 实聊同步标识 + 截图导入
/// - Tab 3「设置」：明确分区「直接控制键盘」vs「控制 AI 与电脑大脑」+ 折叠旧版归档
struct ContentView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedTab: Tab = .status

    enum Tab: Hashable {
        case status
        case people
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            StatusDashboardView(selectedTab: $selectedTab)
                .tabItem {
                    Label("状态", systemImage: "dot.radiowaves.left.and.right")
                }
                .tag(Tab.status)

            PeopleVaultView()
                .tabItem {
                    Label("对象", systemImage: "person.2.fill")
                }
                .tag(Tab.people)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
                .tag(Tab.settings)
        }
        .tint(Color.accentColor)
    }
}

// MARK: - Tab 1：连接与实聊状态总览（30 秒看懂，零营销广告与重复入口）

private struct StatusDashboardView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @Binding var selectedTab: ContentView.Tab

    @State private var config: GoutouConfig = GoutouConfig.load() ?? .empty
    @State private var brainHealth: GoutouBrainHealthStatus?
    @State private var liveInbox: GoutouLiveInboxSnapshot?
    @State private var isProbingPC = false
    @State private var pcStatusMessage: String?
    @State private var isSyncingLLMToPC = false

    @State private var sampleText = ""
    @State private var copiedReminderID: String?
    @State private var reminderIndex: Int = 0
    @FocusState private var isTryingKeyboard: Bool

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "5.0.19"
    }

    private var isGoutouKeyboardEnabled: Bool {
        GoutouKeyboardStatus.isAdded && GoutouKeyboardStatus.fullAccess != false
    }

    private var isPCOnline: Bool {
        brainHealth?.ok == true
    }

    private var isPCModelSynced: Bool {
        let healthHasModel = !(brainHealth?.modelsConfigured.isEmpty ?? true)
        let inboxHasModel = liveInbox?.llmConfigured == true
        return healthHasModel || inboxHasModel
    }

    private var allReady: Bool {
        isGoutouKeyboardEnabled && config.isReady && (!config.hasBrainServer || (isPCOnline && isPCModelSynced))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    readinessDashboardCard
                    pcLiveInboxCard

                    let reminders = vault.todayReminders
                    if !reminders.isEmpty {
                        let safeIdx = reminderIndex % reminders.count
                        memoryReminderBanner(reminders[safeIdx], index: safeIdx, total: reminders.count)
                    }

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
                        Task { await refreshStatus(autoSyncLLM: true) }
                    } label: {
                        if isProbingPC {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .accessibilityLabel("刷新连接与 PC 实聊状态")
                }
            }
            .refreshable {
                await refreshStatus(autoSyncLLM: true)
            }
            .onAppear {
                config = GoutouConfig.load() ?? .empty
                Task { await refreshStatus(autoSyncLLM: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .goutouConfigChanged)) { _ in
                Task { await refreshStatus(autoSyncLLM: true) }
            }
        }
    }

    // MARK: - ① 三灯就绪总控卡

    private var readinessDashboardCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(allReady ? Color(hex: 0x07C160) : Color.goutouAmber)
                    .frame(width: 9, height: 9)
                Text(allReady ? "常驻游戏模式 · 已就绪" : "3 步连通状态")
                    .font(.headline)
                Spacer()
                Text("v\(appVersion)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.goutouGroupedBg)
                    .clipShape(Capsule())
            }

            // 灯 1：键盘权限
            Button {
                AppHaptics.light()
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                readinessLightRow(
                    icon: "keyboard.fill",
                    title: "狗头键盘与完全访问",
                    subtitle: isGoutouKeyboardEnabled ? "已启用" : (GoutouKeyboardStatus.isAdded ? "还差「允许完全访问」；开过的话切一次狗头键盘就会变绿" : "去系统设置添加狗头键盘，并允许完全访问"),
                    state: isGoutouKeyboardEnabled ? .green : .amber,
                    badge: isGoutouKeyboardEnabled ? "已开启" : "去开启"
                )
            }
            .buttonStyle(.plain)

            Divider().opacity(0.45)

            // 灯 2：AI 模型接口
            NavigationLink {
                APIConfigView(config: $config)
            } label: {
                readinessLightRow(
                    icon: "cpu.fill",
                    title: "AI 模型接口",
                    subtitle: config.isReady ? "当前模型：\(config.model)" : "点击填入 API 地址、Key 并选取模型",
                    state: config.isReady ? .green : .amber,
                    badge: config.isReady ? "已就绪" : "去配置"
                )
            }
            .buttonStyle(.plain)

            Divider().opacity(0.45)

            // 灯 3：PC 微信伴侣（常驻游戏模式）
            if config.hasBrainServer && isPCOnline && !isPCModelSynced && config.isReady {
                Button {
                    AppHaptics.light()
                    Task { await pushLLMConfigToPC() }
                } label: {
                    readinessLightRow(
                        icon: "desktopcomputer",
                        title: "PC 微信伴侣（常驻后端）",
                        subtitle: isSyncingLLMToPC ? "正在把手机模型下发给电脑…" : "电脑已在线 · 点一下自动下发模型激活预生成",
                        state: .amber,
                        badge: isSyncingLLMToPC ? "同步中" : "一键同步"
                    )
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink {
                    APIConfigView(config: $config)
                } label: {
                    let pcState: LightState = {
                        if !config.hasBrainServer { return .neutral }
                        if isPCOnline && isPCModelSynced { return .green }
                        if isPCOnline { return .amber }
                        return .amber
                    }()
                    let pcSubtitle: String = {
                        if !config.hasBrainServer {
                            return "未配置电脑地址（纯手机模式可用，连接 PC 可零截屏自动出候选）"
                        }
                        if isProbingPC && brainHealth == nil {
                            return "正在探测 PC 私有大脑与微信伴侣…"
                        }
                        if isPCOnline {
                            let count = liveInbox?.activeContacts.count ?? 0
                            let modelName = brainHealth?.modelsConfigured.first ?? config.model
                            if let err = brainHealth?.lastError, !err.isEmpty { return "在线 · \(modelName) 刚才出错：\(err)" }
                            if let first = brainHealth?.lastFirstMs, let total = brainHealth?.lastTotalMs {
                                return String(format: "在线 · %@ · 第一条 %.1f 秒，全部 %.1f 秒", modelName, Double(first) / 1000, Double(total) / 1000)
                            }
                            return "在线 · \(count) 个会话 · \(modelName)"
                        }
                        return pcStatusMessage ?? "暂未连上 PC 后端，请确认电脑已启动伴侣与内网穿透"
                    }()
                    let pcBadge: String = {
                        if !config.hasBrainServer { return "选配" }
                        if isPCOnline && isPCModelSynced { return "在线" }
                        if isPCOnline { return "待配模型" }
                        return "离线"
                    }()
                    readinessLightRow(
                        icon: "desktopcomputer",
                        title: "PC 微信伴侣（常驻后端）",
                        subtitle: pcSubtitle,
                        state: pcState,
                        badge: pcBadge
                    )
                }
                .buttonStyle(.plain)
            }

            if allReady {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(Color(hex: 0x07C160))
                    Text("切到微信聊天收到消息，键盘顶栏会自动浮出 3 条候选；点选修改发送即自动学你的口癖。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private enum LightState {
        case green
        case amber
        case neutral

        var color: Color {
            switch self {
            case .green: return Color(hex: 0x07C160)
            case .amber: return Color.goutouAmber
            case .neutral: return Color.secondary
            }
        }
    }

    private func readinessLightRow(
        icon: String,
        title: String,
        subtitle: String,
        state: LightState,
        badge: String
    ) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(state.color.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Text(badge)
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(state.color.opacity(0.14))
                .foregroundStyle(state.color)
                .clipShape(Capsule())
        }
        .contentShape(Rectangle())
    }

    // MARK: - ② PC 微信实聊实时预览卡

    private var pcLiveInboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("📡 PC 微信实聊预览", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.subheadline.weight(.bold))
                Spacer()
                if let snap = liveInbox, !snap.activeContacts.isEmpty {
                    Text("\(snap.activeContacts.count) 位活跃")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x07C160))
                } else if config.hasBrainServer {
                    Button("刷新") {
                        AppHaptics.light()
                        Task { await refreshStatus(autoSyncLLM: false) }
                    }
                    .font(.caption2.weight(.semibold))
                }
            }

            if !config.hasBrainServer {
                NavigationLink {
                    APIConfigView(config: $config)
                } label: {
                    HStack(spacing: 10) {
                        Text("连接 PC 微信伴侣后，此处会实时显示正在同步的对象与预生成候选；未连电脑也可在「设置」查看手机识屏兜底。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            } else if let snap = liveInbox, !snap.activeContacts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(snap.activeContacts.prefix(3)) { contact in
                        let isFocused = (snap.activeContact == contact.contactName)
                        HStack(spacing: 10) {
                            Circle()
                                .fill(contact.hasReplies ? Color(hex: 0x07C160) : Color.goutouAmber)
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(contact.contactName)
                                        .font(.subheadline.weight(isFocused ? .bold : .semibold))
                                        .lineLimit(1)
                                    if isFocused {
                                        Text("当前焦点")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color.accentColor.opacity(0.14))
                                            .foregroundStyle(Color.accentColor)
                                            .clipShape(Capsule())
                                    }
                                    if contact.unreadCount > 0 {
                                        Text("+\(contact.unreadCount)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Color.red.opacity(0.14))
                                            .foregroundStyle(.red)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(contact.latestPreview.isEmpty ? "已捕获会话" : contact.latestPreview)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(contact.hasReplies ? "候选就绪" : "待回复")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(contact.hasReplies ? Color(hex: 0x07C160) : .secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }

                if let thread = snap.activeThread, !thread.replies.isEmpty {
                    Divider().opacity(0.45)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("预生成候选（\(thread.contactName)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if let score = thread.intimacyScore {
                                Text("\(score)°\(thread.stage.isEmpty ? "" : " · \(thread.stage)")")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.goutouAmber.opacity(0.15))
                                    .foregroundStyle(Color.goutouAmber)
                                    .clipShape(Capsule())
                            }
                        }
                        ForEach(Array(thread.replies.prefix(2).enumerated()), id: \.offset) { idx, reply in
                            Text("\(idx + 1). \(reply)")
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.goutouGroupedBg)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            } else if isPCOnline {
                Text("PC 微信伴侣已在线，在电脑打开微信聊天窗口后会自动同步到这里和键盘顶栏。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text(pcStatusMessage ?? "暂未连上 PC 微信伴侣，下拉刷新或点击前往检查连接。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    NavigationLink("检查") {
                        APIConfigView(config: $config)
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - ③ 今日记忆锚点提醒（仅在有提醒时展示）

    private func memoryReminderBanner(_ reminder: GoutouMemoryReminder, index: Int, total: Int) -> some View {
        let isCopied = (copiedReminderID == reminder.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: 0x07C160).opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: reminder.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x07C160))
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(reminder.badge)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0x07C160).opacity(0.16))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(Capsule())
                        Text(reminder.personName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    Text(reminder.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                if total > 1 {
                    Button("\(index + 1)/\(total)") {
                        AppHaptics.light()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            reminderIndex = (index + 1) % total
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
            }

            Button {
                UIPasteboard.general.string = reminder.suggestedOpener
                copiedReminderID = reminder.id
                AppHaptics.success()
            } label: {
                HStack(spacing: 8) {
                    Text(isCopied ? "已复制：\(reminder.suggestedOpener)" : reminder.suggestedOpener)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.caption)
                        .foregroundStyle(Color(hex: 0x07C160))
                }
                .padding(10)
                .background(Color(hex: 0x07C160).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - ④ 当前关注对象

    private func activePersonCard(_ person: VaultPerson) -> some View {
        Button {
            AppHaptics.light()
            selectedTab = .people
        } label: {
            HStack(spacing: 12) {
                WarmthRingView(score: person.latestWarmthScore, size: 46, lineWidth: 4.5)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(person.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(person.toneStyle.shortLabel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(Capsule())
                    }
                    Text(person.activeMemories.first?.content ?? "还没有记忆，聊几句后会自动沉淀 TA 的偏好与雷区")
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

    // MARK: - ⑤ 键盘手感测试框

    private var keyboardSandboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("键盘手感测试", systemImage: "keyboard")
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

            TextField("点这里试打字：九宫格 / 26 键全拼 / 顶栏 📡 实聊候选", text: $sampleText, axis: .vertical)
                .lineLimit(2...4)
                .focused($isTryingKeyboard)
                .padding(12)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("提示：键盘已压至 \(vault.keyboardPrefs.compactHeightEnabled ? "236pt 紧凑高度" : "252pt 标准高度")，点左上角 🐶 打开同高 2×4 极简军师菜单。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - 自动探测 PC 伴侣并在需要时静默下发 LLM 配置

    @MainActor
    private func refreshStatus(autoSyncLLM: Bool) async {
        let cfg = GoutouConfig.load() ?? .empty
        config = cfg
        guard cfg.hasBrainServer else {
            brainHealth = nil
            liveInbox = nil
            pcStatusMessage = nil
            return
        }
        isProbingPC = true
        defer { isProbingPC = false }

        async let healthTask = GoutouBrainServerClient.checkHealth(config: cfg, timeoutSeconds: 4.5)
        async let inboxTask = GoutouSovereignBrainClient.fetchLiveInboxDetailed(config: cfg, sinceRevision: 0, timeoutSeconds: 5.0)
        var health = await healthTask
        let inboxRes = await inboxTask

        if autoSyncLLM, let h = health, h.ok, h.modelsConfigured.isEmpty, cfg.isReady {
            let syncRes = await GoutouSovereignBrainClient.syncLLMConfigToBrainServer(config: cfg, timeoutSeconds: 5.0)
            if syncRes.ok {
                health = await GoutouBrainServerClient.checkHealth(config: cfg, timeoutSeconds: 4.0) ?? h
            }
        }

        brainHealth = health
        liveInbox = inboxRes.snapshot
        vault.followNewRemarks(inboxRes.snapshot?.renamed ?? [:])
        if health?.ok == true {
            pcStatusMessage = nil
        } else if inboxRes.statusCode == 401 {
            pcStatusMessage = "PC 私有大脑连接密码不匹配（HTTP 401），请点上方核对 Token。"
        } else {
            pcStatusMessage = "暂未连上 PC 伴侣（不影响手机本地模式）。"
        }
    }

    @MainActor
    private func pushLLMConfigToPC() async {
        guard config.hasBrainServer, config.isReady else { return }
        isSyncingLLMToPC = true
        defer { isSyncingLLMToPC = false }
        let res = await GoutouSovereignBrainClient.syncLLMConfigToBrainServer(config: config)
        if res.ok {
            AppHaptics.success()
            await refreshStatus(autoSyncLLM: false)
        } else {
            pcStatusMessage = "模型同步失败：\(res.detail)"
        }
    }
}
