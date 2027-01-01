import SwiftUI
import UIKit
import UserNotifications

// MARK: - iOS Time-Sensitive 跨天闭环穿透通知调度器

enum GoutouTimeSensitiveNotifier {
    static func schedule(loop: GoutouOpenLoopItem, completion: ((Bool, String) -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            guard granted, error == nil else {
                DispatchQueue.main.async {
                    completion?(false, "未获得系统通知权限，请在系统设置中开启通知")
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "🐶 Goutou Code · 该跟进「\(loop.personName)」了"
            content.body = loop.suggestedLine.isEmpty
                ? loop.title
                : "\(loop.title)｜建议开场：\(loop.suggestedLine)"
            content.sound = .default
            if #available(iOS 15.0, *), loop.timeSensitive {
                content.interruptionLevel = .timeSensitive
            }

            let delay = max(5, loop.triggerAt.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let req = UNNotificationRequest(
                identifier: "goutou.openloop.\(loop.id.uuidString)",
                content: content,
                trigger: trigger
            )
            center.add(req) { addErr in
                DispatchQueue.main.async {
                    if let addErr {
                        completion?(false, "提醒排程失败：\(addErr.localizedDescription)")
                    } else {
                        completion?(true, "已排定 Time-Sensitive 提醒（\(loop.countdownLabel())）")
                    }
                }
            }
        }
    }

    static func cancel(loopID: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: ["goutou.openloop.\(loopID.uuidString)"]
        )
    }
}

// MARK: - Goutou Code 智能体大脑 IDE（SELF.md / TASTE.md / DOSSIER.md 撤销 / SKILLS / OPEN LOOPS）

struct AgentWorkspaceIDEView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    enum SectionTab: Int, CaseIterable {
        case warRoom, dossiers, selfAndTaste, skills, openLoops

        var title: String {
            switch self {
            case .warRoom: return "作战雷达"
            case .dossiers: return "档案"
            case .selfAndTaste: return "SELF"
            case .skills: return "技能"
            case .openLoops: return "闭环"
            }
        }
    }

    @State private var selectedTab: SectionTab = .warRoom
    @State private var warRoomAlerts: [GoutouWarRoomAlert] = []
    @State private var dossiers: [GoutouPersonDossier] = []
    @State private var selfMarkdown: String = ""
    @State private var tasteMarkdown: String = ""
    @State private var skills: [GoutouWorkspaceSkill] = []
    @State private var openLoops: [GoutouOpenLoopItem] = []
    @State private var toastMessage: String?
    @State private var isDreamingAll = false

    @State private var showingNewDAGSheet = false
    @State private var newDAGPersonID: UUID?
    @State private var newDAGMission = ""
    @State private var newDAGDomain = "general"

    @State private var showingNewSkillSheet = false
    @State private var newSkillName = ""
    @State private var newSkillDomain = "workplace"
    @State private var newSkillTriggers = ""
    @State private var newSkillBody = ""

    @State private var showingNewLoopSheet = false
    @State private var newLoopPersonName = ""
    @State private var newLoopTitle = ""
    @State private var newLoopSuggestedLine = ""
    @State private var newLoopDelayMinutes = 30

    private var workspace: GoutouOSWorkspace { GoutouOSWorkspace.shared }

    var body: some View {
        VStack(spacing: 0) {
            statusHeaderBanner
            Picker("工作区视图", selection: $selectedTab) {
                ForEach(SectionTab.allCases, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 14) {
                    switch selectedTab {
                    case .warRoom:
                        warRoomSection
                    case .dossiers:
                        dossiersSection
                    case .selfAndTaste:
                        selfAndTasteSection
                    case .skills:
                        skillsSection
                    case .openLoops:
                        openLoopsSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("Goutou Code 大脑 IDE")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            syncVaultToWorkspaceAndReload()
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
            }
        }
        .sheet(isPresented: $showingNewSkillSheet) {
            newSkillSheet
        }
        .sheet(isPresented: $showingNewLoopSheet) {
            newOpenLoopSheet
        }
        .sheet(isPresented: $showingNewDAGSheet) {
            newGoalDAGSheet
        }
    }

    // MARK: - Tab 0：跨全盘作战雷达 + 目标 DAG + 因果胜率 + 睡眠记忆压缩

    private var warRoomSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    newDAGPersonID = vault.activePerson?.id ?? dossiers.first?.personID
                    newDAGMission = ""
                    newDAGDomain = "general"
                    showingNewDAGSheet = true
                } label: {
                    Label("新建多阶段目标 DAG", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }

                Button {
                    guard !isDreamingAll else { return }
                    isDreamingAll = true
                    let dossiersSnapshot = dossiers
                    let ws = workspace
                    Task.detached(priority: .userInitiated) {
                        var compactedCount = 0
                        var contradictionCount = 0
                        var callbackTotal = 0
                        var blindSpotTotal = 0
                        for d in dossiersSnapshot {
                            let history = ws.loadSessionMessages(for: d.personID, limit: 40).map {
                                GoutouChatClipboardMessage(role: $0.role, text: $0.text)
                            }
                            let dream = GoutouTrueDreamEngine.runDeepDream(
                                personID: d.personID,
                                personName: d.name,
                                messages: history,
                                workspace: ws
                            )
                            if dream.compaction.compacted {
                                compactedCount += 1
                                contradictionCount += dream.compaction.resolvedContradictions.count
                            }
                            callbackTotal += dream.callbacks.count
                            blindSpotTotal += dream.blindSpots.count
                        }
                        await MainActor.run {
                            isDreamingAll = false
                            GoutouDarwinIPC.post(.dossierChanged)
                            reloadWorkspace()
                            AppHaptics.success()
                            showToast("🌙 深度做梦完成：压缩 \(compactedCount) 份档案（消解 \(contradictionCount) 处矛盾），更新 \(callbackTotal) 条共享伏笔、\(blindSpotTotal) 条盲区")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if isDreamingAll {
                            ProgressView().scaleEffect(0.75)
                        } else {
                            Image(systemName: "moon.stars.fill")
                        }
                        Text(isDreamingAll ? "做梦中…" : "全局深度做梦")
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(Color.purple.opacity(0.16))
                    .foregroundStyle(Color.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(isDreamingAll)
            }

            NavigationLink(destination: VoiceIntentStudioView()) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.and.mic")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.indigo)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("🎙️ 语音嘴替提词室 & 🛡️ 本地 PII 隐私脱敏网关")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                        Text("随口说大白话 1 秒转高情商原话 · 配置自定义敏感词绝不发云端")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(11)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            if warRoomAlerts.isEmpty {
                VStack(spacing: 6) {
                    Text("🛰️ 全盘关系局势平稳")
                        .font(.subheadline.weight(.bold))
                    Text("有到点闭环、多阶段目标 DAG 推进节点或档案矛盾积压时，作战雷达会自动排定最高优先级动作。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ForEach(warRoomAlerts) { alert in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(alert.category)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((alert.priority == .urgent ? Color.red : (alert.priority == .high ? Color.orange : Color.blue)).opacity(0.16))
                                .foregroundStyle(alert.priority == .urgent ? Color.red : (alert.priority == .high ? Color.orange : Color.blue))
                                .clipShape(Capsule())
                            Spacer()
                            Text(alert.personName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(alert.headline)
                            .font(.subheadline.weight(.bold))
                        Text(alert.actionHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(13)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
            }
        }
    }

    private var newGoalDAGSheet: some View {
        NavigationStack {
            Form {
                Section("选择对象与目标") {
                    Picker("目标联系人", selection: $newDAGPersonID) {
                        ForEach(dossiers) { d in
                            Text(d.name).tag(Optional(d.personID))
                        }
                    }
                    Picker("目标场景", selection: $newDAGDomain) {
                        Text("恋爱推进").tag("dating")
                        Text("职场汇报/推进").tag("workplace")
                        Text("谈薪/商务谈判").tag("negotiation")
                    }
                    TextField("高层目标（如：这周末约她看展并吃饭 / 下周谈薪涨 25%）", text: $newDAGMission)
                }
            }
            .navigationTitle("拆解多阶段目标 DAG")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingNewDAGSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("生成路线图") {
                        guard let pid = newDAGPersonID,
                              let dossier = dossiers.first(where: { $0.personID == pid }),
                              !newDAGMission.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        let missionCopy = newDAGMission
                        let domainCopy = newDAGDomain
                        let constraints = dossier.activeConstraints()
                        let facts = dossier.facts
                        let cfg = GoutouConfig.load()
                        let deepCfg = cfg?.routed(for: .deep)
                        let deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (deepCfg?.isReady == true)
                            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: deepCfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 14) }
                            : nil
                        showingNewDAGSheet = false
                        Task {
                            _ = await GoutouDynamicDAGPlanner.planLiveDAG(
                                mission: missionCopy,
                                personID: pid,
                                personName: dossier.name,
                                constraints: constraints,
                                facts: facts,
                                domainHint: domainCopy,
                                config: cfg,
                                deepTransport: deepTransport,
                                workspace: workspace
                            )
                            await MainActor.run {
                                GoutouDarwinIPC.post(.dossierChanged)
                                reloadWorkspace()
                                showToast("🗺️ 已生成动态活体目标 DAG 并同步微信键盘")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 顶部 App Group 连接状态条

    private var statusHeaderBanner: some View {
        let connected = workspace.isUsingAppGroupContainer || SharedConstants.isSharedContainerAvailable
        return HStack(spacing: 10) {
            Circle()
                .fill(connected ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(connected ? "⚡ App Group 共享工作区已连通（<5ms Darwin IPC）" : "本地沙盒工作区模式（侧载剪贴板降级）")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.primary)
                Text("GoutouOS/ · 零密钥明文存储 · 任意改档支持一键快照撤回")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                AppHaptics.light()
                syncVaultToWorkspaceAndReload()
                showToast("已同步最新关系档案与键盘变更")
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.bold))
                    .padding(7)
                    .background(Color.goutouCard)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.goutouCard.opacity(0.85))
    }

    // MARK: - Tab 1：人物活体档案（DOSSIER.md + 一键撤销）

    private var dossiersSection: some View {
        VStack(spacing: 12) {
            if dossiers.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.person.crop")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("还没有人物活体档案")
                        .font(.subheadline.weight(.bold))
                    Text("识屏一次或在「关系」页添加联系人后，系统会自动生成 DOSSIER.md 与跨周 SESSIONS.jsonl。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ForEach(dossiers) { dossier in
                    NavigationLink {
                        DossierMarkdownDetailView(dossierID: dossier.personID, fallbackName: dossier.name) {
                            reloadWorkspace()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(dossier.name)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.primary)
                                    Text(dossier.sceneDisplayTitle)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.14))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())
                                    if !dossier.snapshots.isEmpty {
                                        Text("可撤回 \(dossier.snapshots.count)")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.16))
                                            .foregroundStyle(Color.orange)
                                            .clipShape(Capsule())
                                    }
                                }
                                let hardCount = dossier.activeConstraints().filter(\.isHard).count
                                let histCount = workspace.loadSessionMessages(for: dossier.personID, limit: 400).count
                                Text("🔒 \(hardCount) 硬约束 · 📝 \(dossier.facts.count) 事实 · 💬 \(histCount) 条跨周会话")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 2：SELF.md & TASTE.md 实时编辑

    private var selfAndTasteSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("SELF.md（我是谁 & 真实生活）", systemImage: "doc.text.fill")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button("保存并同步") {
                        workspace.writeSelfMarkdown(selfMarkdown)
                        GoutouDarwinIPC.post(.dossierChanged)
                        AppHaptics.success()
                        showToast("已写入 GoutouOS/SELF.md 并通知键盘")
                    }
                    .font(.caption.weight(.bold))
                }
                TextEditor(text: $selfMarkdown)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 150)
                    .padding(8)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("TASTE.md（永久沟通品味铁律）", systemImage: "sparkles")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button("保存并同步") {
                        workspace.writeTasteMarkdown(tasteMarkdown)
                        // 同步 TASTE.md 中的条形品味铁律回 vault.tasteMemory，防止下次打开被覆盖
                        let parsedRules = tasteMarkdown
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { $0.hasPrefix("- ") }
                            .map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty && !$0.contains("暂无") && !$0.contains("尚未") }
                        if !parsedRules.isEmpty {
                            for rule in parsedRules where !vault.tasteMemory.rules.contains(rule) {
                                vault.tasteMemory.addRule(rule)
                            }
                            vault.tasteMemory.save()
                            vault.syncPrefsAndPersonToKeyboard()
                        }
                        GoutouDarwinIPC.post(.dossierChanged)
                        AppHaptics.success()
                        showToast("已写入 GoutouOS/TASTE.md 并同步到品味铁律与键盘")
                    }
                    .font(.caption.weight(.bold))
                }
                TextEditor(text: $tasteMarkdown)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 130)
                    .padding(8)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: - Tab 3：全场景可插拔技能（SKILLS/）

    private var skillsSection: some View {
        VStack(spacing: 12) {
            Button {
                newSkillName = ""
                newSkillDomain = "workplace"
                newSkillTriggers = ""
                newSkillBody = ""
                showingNewSkillSheet = true
            } label: {
                Label("新建自定义 Markdown 技能（职场/销售/生活均可）", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            ForEach(skills) { skill in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(skill.name)
                                    .font(.subheadline.weight(.bold))
                                Text(skill.domainLabel)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundStyle(Color.accentColor)
                                    .clipShape(Capsule())
                            }
                            Text(skill.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { skill.enabled },
                            set: { newVal in
                                var copy = skill
                                copy.enabled = newVal
                                workspace.saveCustomSkill(copy)
                                reloadWorkspace()
                            }
                        ))
                        .labelsHidden()
                    }
                    Text("触发词：\(skill.triggers.prefix(8).joined(separator: " / "))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Tab 4：跨天闭环 + Time-Sensitive 穿透提醒

    private var openLoopsSection: some View {
        VStack(spacing: 12) {
            Button {
                newLoopPersonName = vault.activePerson?.name ?? ""
                newLoopTitle = ""
                newLoopSuggestedLine = ""
                newLoopDelayMinutes = 30
                showingNewLoopSheet = true
            } label: {
                Label("新建跨天闭环提醒（支持 Time-Sensitive 穿透）", systemImage: "bell.badge.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if openLoops.isEmpty {
                VStack(spacing: 6) {
                    Text("当前没有待跟进的跨天闭环")
                        .font(.subheadline.weight(.semibold))
                    Text("在微信键盘对军师说「2小时后提醒我再问她周末安排」，智能体会调用 schedule_open_loop 自动写入这里并同步提醒。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ForEach(openLoops) { loop in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("[\(loop.personName)] \(loop.title)")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(loop.countdownLabel())
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((loop.isDue() ? Color.green : Color.blue).opacity(0.16))
                                .foregroundStyle(loop.isDue() ? Color.green : Color.blue)
                                .clipShape(Capsule())
                        }
                        if !loop.suggestedLine.isEmpty {
                            Text("建议开场：\(loop.suggestedLine)")
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        if !loop.reason.isEmpty {
                            Text("节奏依据：\(loop.reason)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            if !loop.suggestedLine.isEmpty {
                                Button("复制开场") {
                                    UIPasteboard.general.string = loop.suggestedLine
                                    AppHaptics.success()
                                    showToast("已复制开场话术")
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                            Button("发时效提醒") {
                                GoutouTimeSensitiveNotifier.schedule(loop: loop) { _, msg in
                                    showToast(msg)
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)

                            Spacer()
                            Button("完成") {
                                workspace.markOpenLoopCompleted(id: loop.id)
                                GoutouTimeSensitiveNotifier.cancel(loopID: loop.id)
                                reloadWorkspace()
                                showToast("已完成该跨天闭环")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.green)
                        }
                    }
                    .padding(14)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    // MARK: - Sheets

    private var newSkillSheet: some View {
        NavigationStack {
            Form {
                Section("基础信息") {
                    TextField("技能名称（如：甲方催稿反制）", text: $newSkillName)
                    Picker("场景领域", selection: $newSkillDomain) {
                        Text("职场沟通").tag("workplace")
                        Text("谈判报价").tag("negotiation")
                        Text("体面拒绝").tag("boundaries")
                        Text("恋爱推进").tag("dating")
                        Text("通用社交").tag("general")
                    }
                    TextField("触发关键词（空格分隔，如：甲方 改稿 催）", text: $newSkillTriggers)
                }
                Section("Markdown 方法论正文") {
                    TextEditor(text: $newSkillBody)
                        .frame(minHeight: 160)
                }
            }
            .navigationTitle("新建智能体技能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingNewSkillSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let name = newSkillName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let triggers = newSkillTriggers
                            .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                            .filter { !$0.isEmpty }
                        let skill = GoutouWorkspaceSkill(
                            id: "custom.\(UUID().uuidString.prefix(8))",
                            name: name,
                            domain: newSkillDomain,
                            triggers: triggers.isEmpty ? [name] : triggers,
                            summary: String(newSkillBody.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48)),
                            markdownBody: newSkillBody.isEmpty ? "# \(name)\n1. 保持自然真诚，结论先行。" : newSkillBody,
                            isBuiltIn: false,
                            enabled: true
                        )
                        workspace.saveCustomSkill(skill)
                        GoutouDarwinIPC.post(.dossierChanged)
                        showingNewSkillSheet = false
                        reloadWorkspace()
                        showToast("已保存技能「\(name)」，键盘与总参谋立即可用")
                    }
                }
            }
        }
    }

    private var newOpenLoopSheet: some View {
        NavigationStack {
            Form {
                Section("跨天闭环详情") {
                    TextField("联系人备注", text: $newLoopPersonName)
                    TextField("跟进事项（如：问她周末看展定好了吗）", text: $newLoopTitle)
                    TextField("到点建议开场句（可选）", text: $newLoopSuggestedLine)
                    Stepper("延迟提醒：\(newLoopDelayMinutes) 分钟后", value: $newLoopDelayMinutes, in: 5...2880, step: 15)
                }
            }
            .navigationTitle("新建时效跟进闭环")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingNewLoopSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("排程提醒") {
                        let title = newLoopTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        let matchedPerson = vault.people.first { $0.name == newLoopPersonName }
                        let loop = GoutouOpenLoopItem(
                            personID: matchedPerson?.id ?? vault.activePerson?.id,
                            personName: newLoopPersonName.isEmpty ? (vault.activePerson?.name ?? "对方") : newLoopPersonName,
                            title: title,
                            suggestedLine: newLoopSuggestedLine,
                            triggerAt: Date().addingTimeInterval(TimeInterval(newLoopDelayMinutes * 60)),
                            reason: "手动排定跨天跟进",
                            timeSensitive: true
                        )
                        workspace.upsertOpenLoop(loop)
                        GoutouTimeSensitiveNotifier.schedule(loop: loop) { _, msg in
                            showToast(msg)
                        }
                        showingNewLoopSheet = false
                        reloadWorkspace()
                    }
                }
            }
        }
    }

    // MARK: - Data Loading

    private func syncVaultToWorkspaceAndReload() {
        _ = vault.absorbKeyboardDeltas()
        // 保护用户在 IDE 手动编辑的 SELF.md：仅在文件为空或 SelfProfile 较新时覆盖
        let existingSelf = workspace.readSelfMarkdown().trimmingCharacters(in: .whitespacesAndNewlines)
        let selfFileMtime = (try? FileManager.default.attributesOfItem(atPath: workspace.selfMarkdownURL.path)[.modificationDate] as? Date)
        if existingSelf.isEmpty || (selfFileMtime.map { vault.selfProfile.updatedAt > $0 } ?? true) {
            workspace.syncSelfProfile(vault.selfProfile, toneDNA: vault.toneDNA)
        }
        // 保护用户在 IDE 手动编辑的 TASTE.md：仅在文件为空或有未同步的新铁律时刷新
        let existingTaste = workspace.readTasteMarkdown()
        let hasUnsyncedRule = vault.tasteMemory.rules.contains { !existingTaste.contains($0) }
        if existingTaste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasUnsyncedRule {
            workspace.syncTasteMemory(vault.tasteMemory)
        }
        for person in vault.people {
            let facts = person.activeMemories.map(\.content)
            let moments = person.sharedExperiences.map(\.summary)
            _ = workspace.patchDossier(
                personID: person.id,
                fallbackName: person.name,
                reason: "主 App 关系库同步",
                addFacts: facts,
                addSharedMoments: moments,
                relationshipLabel: person.relationship.rawValue,
                warmthScore: person.latestWarmthScore,
                notify: false
            )
        }
        reloadWorkspace()
    }

    private func reloadWorkspace() {
        warRoomAlerts = GoutouWarRoomRadar.scan(workspace: workspace)
        dossiers = workspace.listAllDossiers()
        selfMarkdown = workspace.readSelfMarkdown()
        tasteMarkdown = workspace.readTasteMarkdown()
        skills = workspace.allSkills()
        openLoops = workspace.loadOpenLoops()
    }

    private func showToast(_ msg: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = msg
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation { toastMessage = nil }
        }
    }
}

// MARK: - 单个联系人 DOSSIER.md 检视与一键撤销页

private struct DossierMarkdownDetailView: View {
    let dossierID: UUID
    let fallbackName: String
    let onChanged: () -> Void

    @State private var dossier: GoutouPersonDossier = GoutouPersonDossier(personID: UUID(), name: "")
    @State private var newFactText = ""
    @State private var semanticQuery = ""
    @State private var semanticHits: [(text: String, score: Float)] = []
    @State private var causalStats: [GoutouTacticOutcomeStat] = []
    @State private var blindSpots: [GoutouBlindSpotItem] = []
    @State private var callbacks: [GoutouSharedCallbackItem] = []
    @State private var goalDAG: GoutouGoalPlaybookDAG?
    @State private var toast: String?

    private var workspace: GoutouOSWorkspace { GoutouOSWorkspace.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TextField("快速补充一条事实或硬约束（如：对芒果过敏）", text: $newFactText)
                        .textFieldStyle(.roundedBorder)
                    Button("写入") {
                        let clean = newFactText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        _ = workspace.patchDossier(
                            personID: dossierID,
                            fallbackName: fallbackName,
                            reason: "主 App IDE 手动补充",
                            addFacts: [clean]
                        )
                        newFactText = ""
                        reload()
                        onChanged()
                        toast = "已写入 DOSSIER.md 并通知键盘（可一键撤回）"
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !dossier.snapshots.isEmpty {
                    Button(role: .destructive) {
                        if workspace.revertLastDossierChange(personID: dossierID) != nil {
                            reload()
                            onChanged()
                            toast = "↩️ 已撤回最近一次档案变动并同步键盘"
                        }
                    } label: {
                        Label("↩️ 撤回最近一次改动（剩余 \(dossier.snapshots.count) 个快照）", systemImage: "arrow.uturn.backward.circle.fill")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.orange.opacity(0.15))
                            .foregroundStyle(Color.orange)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                if let toast {
                    Text(toast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }

                // v5.0.7：512 维离线语义跨周历史检索（零字面重叠也能挖出旧梗！）
                VStack(alignment: .leading, spacing: 8) {
                    Text("🔍 512 维语义跨周历史检索（SESSIONS.jsonl）")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("搜语义（如：上次情绪低落 / 喜欢的咖啡）", text: $semanticQuery)
                            .textFieldStyle(.roundedBorder)
                        Button("检索") {
                            runSemanticHistorySearch()
                        }
                        .buttonStyle(.bordered)
                    }
                    ForEach(Array(semanticHits.enumerated()), id: \.offset) { _, hit in
                        HStack {
                            Text(hit.text)
                                .font(.caption)
                            Spacer()
                            Text(String(format: "%.0f%%", hit.score * 100))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                // v5.0.7：实证因果胜率表 + 一键锻造高胜率技能
                if !causalStats.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("📊 实证因果策略胜率表")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("⚒️ 锻造高胜率技能") {
                                if let forged = GoutouSkillForger.forgeFromWinningStats(personID: dossierID, personName: dossier.name.isEmpty ? fallbackName : dossier.name, workspace: workspace) {
                                    toast = "⚒️ 已锻造并保存技能「\(forged.name)」"
                                    onChanged()
                                } else {
                                    toast = "需至少 2 轮且胜率 ≥65% 方可锻造"
                                }
                            }
                            .font(.caption2.weight(.bold))
                        }
                        ForEach(causalStats) { stat in
                            HStack {
                                Text(stat.tacticTag)
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text("胜率 \(stat.winRatePercent)%（\(stat.wins)胜/\(stat.totalTrials)次）")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(stat.winRatePercent >= 65 ? .green : (stat.winRatePercent <= 35 ? .red : .secondary))
                            }
                            .padding(8)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                // v5.0.9：活体目标路线图 Goal DAG + 遇阻一键 Plan B 绕行
                if let dag = goalDAG {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("🗺️ 活体目标路线图（\(dag.progressPercent)%）")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if dag.nodes.contains(where: { $0.status == .blocked }) {
                                Button("🔀 触发 Plan B 绕行") {
                                    if GoutouDynamicDAGPlanner.replanBlockedDetour(personID: dossierID, workspace: workspace) != nil {
                                        GoutouDarwinIPC.post(.dossierChanged)
                                        reload()
                                        onChanged()
                                        toast = "🔀 已动态插入 Plan B 绕行节点并同步键盘"
                                    }
                                }
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.orange)
                            }
                        }
                        Text(dag.missionTitle)
                            .font(.subheadline.weight(.bold))
                        ForEach(dag.nodes) { node in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(node.order). \(node.title)")
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                    Text(node.status.badge)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background((node.status == .blocked ? Color.orange : (node.status == .completed ? Color.green : Color.blue)).opacity(0.15))
                                        .foregroundStyle(node.status == .blocked ? .orange : (node.status == .completed ? .green : .blue))
                                        .clipShape(Capsule())
                                }
                                Text(node.suggestedMove)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                // v5.0.9：深度做梦三视角盲区审讯
                if !blindSpots.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("🕵️ 深度做梦 · 三视角盲区审讯")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        ForEach(blindSpots) { spot in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(spot.title)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.orange)
                                Text(spot.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                // v5.0.9：共享伏笔库（严格仅双方可见）
                if !callbacks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("✨ 共享伏笔库（仅双方可见 · 供旧梗幽灵补全）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        ForEach(callbacks.prefix(8)) { cb in
                            HStack(alignment: .top, spacing: 6) {
                                Text(cb.category)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.14))
                                    .foregroundStyle(.purple)
                                    .clipShape(Capsule())
                                Text(cb.quote)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("DOSSIER.md 实时渲染")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(dossier.renderMarkdown())
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("\(dossier.name.isEmpty ? fallbackName : dossier.name) · 活体档案")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
    }

    private func reload() {
        dossier = workspace.loadDossier(personID: dossierID, fallbackName: fallbackName)
        causalStats = GoutouCausalPlaybookEngine.load(for: dossierID, workspace: workspace).stats
        blindSpots = GoutouTrueDreamEngine.loadBlindSpots(for: dossierID, workspace: workspace)
        callbacks = GoutouTrueDreamEngine.loadCallbacks(for: dossierID, workspace: workspace)
        goalDAG = GoutouGoalDAGStore.load(for: dossierID, workspace: workspace)
    }

    private func runSemanticHistorySearch() {
        let q = semanticQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            semanticHits = []
            return
        }
        let entries = workspace.loadSessionMessages(for: dossierID, limit: 300)
        if GoutouSemanticEngine.shared.isAvailable {
            let qVec = GoutouSemanticEngine.shared.embed(q)
            let ranked = entries.map { entry -> (text: String, score: Float) in
                let sim = GoutouSemanticEngine.shared.cosine(qVec, GoutouSemanticEngine.shared.embed(entry.text))
                let bonus: Float = entry.text.localizedCaseInsensitiveContains(q) ? 0.25 : 0
                return ("\(entry.role == .me ? "我" : "TA"): \(entry.text)", min(1.0, sim + bonus))
            }
            .filter { $0.score >= 0.28 }
            .sorted { $0.score > $1.score }
            semanticHits = Array(ranked.prefix(5))
        } else {
            let lex = workspace.searchSessionHistory(for: dossierID, query: q, limit: 5)
            semanticHits = lex.map { ("\( $0.role == .me ? "我" : "TA"): \($0.text)", 0.85) }
        }
    }
}
