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
        case dossiers, selfAndTaste, skills, openLoops

        var title: String {
            switch self {
            case .dossiers: return "人物档案"
            case .selfAndTaste: return "SELF/品味"
            case .skills: return "全场景技能"
            case .openLoops: return "跨天闭环"
            }
        }
    }

    @State private var selectedTab: SectionTab = .dossiers
    @State private var dossiers: [GoutouPersonDossier] = []
    @State private var selfMarkdown: String = ""
    @State private var tasteMarkdown: String = ""
    @State private var skills: [GoutouWorkspaceSkill] = []
    @State private var openLoops: [GoutouOpenLoopItem] = []
    @State private var toastMessage: String?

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
                        GoutouDarwinIPC.post(.dossierChanged)
                        AppHaptics.success()
                        showToast("已写入 GoutouOS/TASTE.md 并通知键盘")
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
        workspace.syncSelfProfile(vault.selfProfile, toneDNA: vault.toneDNA)
        workspace.syncTasteMemory(vault.tasteMemory)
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
    }
}
