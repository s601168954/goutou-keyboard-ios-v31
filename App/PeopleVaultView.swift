import SwiftUI
import UIKit

/// Tab 2：对象档案与记忆中心（v5.0.19：联动 PC 微信实聊同步标识 + 一键建档 + 截图导入）。
struct PeopleVaultView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var searchText = ""
    @State private var selectedTag: RelationshipTag? = nil
    @State private var showingAddPerson = false
    @State private var liveContacts: [GoutouLiveContactSummary] = []
    @State private var pcOnline = false
    @State private var vaultToast: String?
    @State private var showingStartOver = false
    @State private var showingMerge = false

    private var liveContactNameSet: Set<String> {
        Set(liveContacts.map { GoutouContactNameSanitizer.clean($0.contactName).lowercased() })
    }

    private var unarchivedLiveContacts: [GoutouLiveContactSummary] {
        let existing = Set(vault.people.map { GoutouContactNameSanitizer.clean($0.name).lowercased() })
        return liveContacts.filter { c in
            let key = GoutouContactNameSanitizer.clean(c.contactName).lowercased()
            return !key.isEmpty && !existing.contains(key)
        }
    }

    private var filteredPeople: [VaultPerson] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return vault.people.filter { person in
            let tagMatch = (selectedTag == nil) || (person.relationship == selectedTag)
            let qMatch = q.isEmpty
                || person.name.lowercased().contains(q)
                || person.note.lowercased().contains(q)
                || person.memories.contains { $0.content.lowercased().contains(q) }
            return tagMatch && qMatch
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    storageNoticeCard
                    duplicateNamesCard
                    vaultOverviewCard
                    if !unarchivedLiveContacts.isEmpty {
                        pcLiveQuickImportBar
                    }
                    tagFilterStrip

                    if filteredPeople.isEmpty {
                        emptyStateCard
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredPeople) { person in
                                NavigationLink {
                                    PersonDetailView(personID: person.id)
                                } label: {
                                    personRowCard(person)
                                }
                                .buttonStyle(PressScaleButtonStyle(scale: 0.98))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle("对象")
            .searchable(text: $searchText, prompt: "搜联系人、备注或记忆关键词")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    NavigationLink {
                        ChatOCRView()
                    } label: {
                        Image(systemName: "photo.badge.plus")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("导入聊天截图")

                    Button {
                        AppHaptics.light()
                        showingAddPerson = true
                    } label: {
                        Image(systemName: "person.badge.plus")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("新建对象档案")
                }
            }
            .refreshable {
                await refreshLiveContacts()
            }
            .onAppear {
                Task { await refreshLiveContacts() }
            }
            .overlay(alignment: .bottom) {
                if let vaultToast {
                    Text(vaultToast)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .padding(.bottom, 16)
                }
            }
            .sheet(isPresented: $showingAddPerson) {
                AddPersonSheet()
            }
            .alert("从空白开始？", isPresented: $showingStartOver) {
                Button("取消", role: .cancel) {}
                Button("从空白开始", role: .destructive) { vault.startOverAfterDamage() }
            } message: {
                Text("损坏的原文件仍然留着，但 App 里会是空的。")
            }
            .alert("合并同名的人？", isPresented: $showingMerge) {
                Button("取消", role: .cancel) {}
                Button("合并") { vault.mergeDuplicateNames() }
            } message: {
                Text("同名档案的记忆和聊天会并到一起，合并前自动备份。")
            }
        }
    }

    /// 人物库出过问题时说清楚：发生了什么、数据在不在、你能做什么。
    @ViewBuilder
    private var storageNoticeCard: some View {
        switch vault.storageState {
        case .ok:
            EmptyView()
        case .notice(let text):
            noticeCard(text, color: .orange) {
                Button("知道了") { vault.dismissStorageNotice() }
            }
        case .unreadable:
            noticeCard("人物库暂时读不到，现在的改动不会保存。", color: .orange) {
                Button("再读一次") { vault.refreshFromDisk() }
            }
        case .damaged:
            noticeCard("人物库文件损坏，原文件已另存，现在是只读。可以到「设置」用备份文件恢复。", color: .red) {
                Button("不恢复，从空白开始", role: .destructive) { showingStartOver = true }
            }
        }
    }

    @ViewBuilder
    private var duplicateNamesCard: some View {
        let groups = vault.duplicateNameGroups
        if !groups.isEmpty {
            noticeCard("有重名：\(groups.map { $0[0].name }.prefix(3).joined(separator: "、"))。是同一个人就合并；不是的话，给其中一个改个名，军师才分得清。", color: .orange) {
                Button("合并同名的人") { showingMerge = true }
            }
        }
    }

    private func noticeCard<Actions: View>(_ text: String, color: Color, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
            actions()
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var vaultOverviewCard: some View {
        HStack(spacing: 14) {
            Image("PersonaVaultArt")
                .resizable()
                .scaledToFill()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.08), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 5) {
                Text("本地私密记忆库")
                    .font(.headline)
                Text("按人分开存在手机里。出句时，这个人的记忆会发给你填的模型；连了电脑也会同步过去。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Label("\(vault.people.count) 位对象", systemImage: "person.2.fill")
                    Label("\(vault.totalMemoryCount) 条记忆", systemImage: "brain.head.profile")
                    if pcOnline {
                        Label("PC 实聊在线", systemImage: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(Color(hex: 0x07C160))
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.goutouAmber)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var pcLiveQuickImportBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("📡 PC 微信正在聊（点一下一键建档）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(hex: 0x07C160))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(unarchivedLiveContacts.prefix(6)) { contact in
                        Button {
                            AppHaptics.success()
                            _ = vault.findOrCreatePerson(named: contact.contactName)
                            vault.save()
                            vault.syncPrefsAndPersonToKeyboard()
                            showVaultToast("已为「\(contact.contactName)」建档并同步键盘")
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.caption2)
                                Text(contact.contactName)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(hex: 0x07C160).opacity(0.14))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @MainActor
    private func refreshLiveContacts() async {
        guard let cfg = GoutouConfig.load(), cfg.hasBrainServer else {
            pcOnline = false
            liveContacts = []
            return
        }
        let res = await GoutouSovereignBrainClient.fetchLiveInboxDetailed(config: cfg, sinceRevision: 0, timeoutSeconds: 4.5)
        if let snap = res.snapshot {
            pcOnline = true
            liveContacts = snap.activeContacts
            vault.followNewRemarks(snap.renamed)
        } else {
            pcOnline = false
        }
    }

    private func showVaultToast(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            vaultToast = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { vaultToast = nil }
        }
    }

    private var tagFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(title: "全部", isSelected: selectedTag == nil) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selectedTag = nil
                    }
                }
                ForEach(RelationshipTag.allCases) { tag in
                    filterPill(title: tag.title, isSelected: selectedTag == tag) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            selectedTag = (selectedTag == tag) ? nil : tag
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func filterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(isSelected ? Color.accentColor : Color.goutouCard)
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func personRowCard(_ person: VaultPerson) -> some View {
        let isActive = vault.activePersonID == person.id
        return HStack(spacing: 13) {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: person.avatarHex), Color(hex: person.avatarHex).opacity(0.68)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Text(person.avatarInitial)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .stroke(isActive ? Color.goutouAmber : .clear, lineWidth: 2.5)
                    .padding(-3)
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(person.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(person.relationship.title)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(hex: person.relationship.tintHex).opacity(0.14))
                        .foregroundStyle(Color(hex: person.relationship.tintHex))
                        .clipShape(Capsule())
                    if isActive {
                        Text("当前")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.goutouAmber.opacity(0.16))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                    }
                    if liveContactNameSet.contains(GoutouContactNameSanitizer.clean(person.name).lowercased()) {
                        Text("📡 实聊")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0x07C160).opacity(0.14))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(Capsule())
                    }
                }

                if let firstMem = person.activeMemories.first {
                    Text(firstMem.content)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(person.note.isEmpty ? "默认风格：\(person.toneStyle.rawValue)" : person.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    Label("\(person.activeMemories.count) 条记忆", systemImage: "sparkles")
                    Label("\(person.sessions.count) 次复盘", systemImage: "bubble.left.and.bubble.right")
                    Label("亲密度 \(person.latestWarmthScore)°", systemImage: "flame.fill")
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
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

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("没有匹配的联系人")
                .font(.subheadline.weight(.semibold))
            Text("点右上角新建联系人，或轻点背面识屏时自动为你建档。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - 人物详情与记忆管理页

struct PersonDetailView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @Environment(\.dismiss) private var dismiss

    let personID: UUID

    @State private var selectedCategory: VaultMemoryCategory? = nil
    @State private var showArchived = false
    @State private var showingAddMemory = false
    @State private var editingMemory: VaultMemoryItem?
    @State private var syncToast: String?
    @State private var showDeleteConfirm = false
    @State private var isRecalculatingPlaybook = false

    private var person: VaultPerson? {
        vault.people.first(where: { $0.id == personID })
    }

    var body: some View {
        Group {
            if let person = person {
                ScrollView {
                    VStack(spacing: 16) {
                        headerProfileCard(person)
                        if person.latestChatSession != nil {
                            lovePlaybookCard(person)
                        } else {
                            Text("亲密度从 0° 开始。识屏或导入聊天并分析后，AI 会根据你们的互动更新估算。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let story = person.storyline, (!story.episodes.isEmpty || !story.activeGoal.isEmpty) {
                            storylineCard(story)
                        }
                        if let diff = person.lastTurnDiff, !diff.userActualSent.isEmpty {
                            turnDiffCard(diff)
                        }
                        if !person.sharedExperiences.isEmpty {
                            sharedExperiencesCard(person)
                        }
                        preferencesCard(person)
                        memoriesSection(person)
                        ComputerMemoriesView(personName: person.name)
                        if !person.sessions.isEmpty {
                            sessionsSection(person)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 92)
                }
                .background(Color.goutouGroupedBg.ignoresSafeArea())
                .safeAreaInset(edge: .bottom) {
                    syncBottomBar(person)
                }
                .navigationTitle(person.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                showingAddMemory = true
                            } label: {
                                Label("手动添加一条记忆", systemImage: "plus.circle")
                            }
                            Button {
                                vault.activePersonID = person.id
                                vault.save()
                                AppHaptics.success()
                                showToast("已设为当前默认聊天对象")
                            } label: {
                                Label("设为当前默认对象", systemImage: "checkmark.circle")
                            }
                            if person.lastShotID != nil {
                                Button {
                                    let count = vault.retractLastShot(for: person.id)
                                    AppHaptics.success()
                                    showToast("已撤回上次误识屏（级联清理 \(count) 条派生判断并同步键盘）")
                                } label: {
                                    Label("撤回上次误识屏", systemImage: "arrow.uturn.backward.circle")
                                }
                            }
                            Divider()
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("删除此人档案", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(isPresented: $showingAddMemory) {
                    MemoryEditorSheet(personID: person.id, existing: nil)
                }
                .sheet(item: $editingMemory) { item in
                    MemoryEditorSheet(personID: person.id, existing: item)
                }
                .alert("删除「\(person.name)」？", isPresented: $showDeleteConfirm) {
                    Button("取消", role: .cancel) {}
                    Button("确认删除", role: .destructive) {
                        vault.deletePerson(id: person.id)
                        dismiss()
                    }
                } message: {
                    Text("会删掉手机里的 \(person.memories.count) 条记忆和 \(person.sessions.count) 次复盘；键盘和电脑上 TA 的聊天、学到的习惯也一起删。电脑没开时，下次连上再删。")
                }
            } else {
                Text("联系人已删除")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func headerProfileCard(_ person: VaultPerson) -> some View {
        HStack(spacing: 16) {
            WarmthRingView(score: person.latestWarmthScore, size: 68, lineWidth: 6.5)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(person.name)
                        .font(.title3.weight(.bold))
                    Text(person.relationship.title)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: person.relationship.tintHex).opacity(0.15))
                        .foregroundStyle(Color(hex: person.relationship.tintHex))
                        .clipShape(Capsule())
                }
                Text("已记住 \(person.activeMemories.count) 条有效特征 · 累计复盘 \(person.sessions.count) 次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let latest = person.sessions.first {
                    Text("最近状态：\(latest.tone)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.goutouAmber)
                }
                if person.lastShotID != nil {
                    Button {
                        let count = vault.retractLastShot(for: person.id)
                        AppHaptics.success()
                        showToast("已撤回上次误识屏（清理 \(count) 条派生判断）")
                    } label: {
                        Label("撤回上次误识屏", systemImage: "arrow.uturn.backward")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.14))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func sharedExperiencesCard(_ person: VaultPerson) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("✨ 双方共同经历（可跨周自然接梗）")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text("\(person.sharedExperiences.count) 条")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ForEach(person.sharedExperiences.prefix(6)) { item in
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundStyle(Color.goutouAmber)
                    Text(item.summary)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    Button(role: .destructive) {
                        vault.removeSharedExperience(id: item.id, for: person.id)
                        AppHaptics.light()
                        showToast("已移除该共享经历")
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func lovePlaybookCard(_ person: VaultPerson) -> some View {
        let pb = person.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
            personName: person.name,
            memories: person.activeMemories.map(\.content),
            warmthScore: person.latestWarmthScore
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("🐶 智能体全维度操盘与自学档案")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Button {
                    Task {
                        isRecalculatingPlaybook = true
                        defer { isRecalculatingPlaybook = false }
                        do {
                            let fresh = try await vault.recalculateLovePlaybook(for: person.id)
                            AppHaptics.success()
                            showToast("智能体已更新 \(fresh.intimacyScore)°（\(fresh.stage.rawValue)）并同步键盘")
                        } catch {
                            showToast(error.localizedDescription)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if isRecalculatingPlaybook { ProgressView().scaleEffect(0.7) }
                        Text(isRecalculatingPlaybook ? "智能体推演中…" : "🧠 AI 重算同步键盘")
                            .font(.caption2.weight(.bold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.goutouAmber)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                }
                .disabled(isRecalculatingPlaybook)
            }

            HStack(spacing: 4) {
                ForEach(GoutouLoveStage.allCases) { st in
                    Text(st.shortName)
                        .font(.system(size: 10, weight: st == pb.stage ? .bold : .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            st == pb.stage
                                ? Color.goutouAmber
                                : (st.stepIndex < pb.stage.stepIndex ? Color.goutouAmber.opacity(0.2) : Color.goutouGroupedBg)
                        )
                        .foregroundStyle(st == pb.stage ? .white : (st.stepIndex < pb.stage.stepIndex ? Color.goutouAmber : .secondary))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            if pb.stopLoss.level >= 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("🚨 及时止损判决：\(pb.stopLoss.badge)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(pb.stopLoss.level >= 3 ? .red : .orange)
                    Text(pb.stopLoss.reason)
                        .font(.caption)
                    if !pb.stopLoss.action.isEmpty {
                        Text("行动：\(pb.stopLoss.action)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(pb.stopLoss.level >= 3 ? .red : .orange)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((pb.stopLoss.level >= 3 ? Color.red : Color.orange).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("🎯 本阶目标：\(pb.stageGoal)")
                    .font(.caption.weight(.semibold))
                Text("🪜 晋级里程碑：\(pb.nextMilestone)")
                    .font(.caption)
                    .foregroundStyle(Color.goutouAmber)
                Text("♟️ 本轮打法：\(pb.strategyBrief)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("💍 确认窗口：\(pb.confessionReadiness)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let agent = pb.agentPlan {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if !agent.timing.waitWindow.isEmpty {
                        Text("⏱️ 节奏控场：\(agent.timing.action) · \(agent.timing.waitWindow)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(agent.timing.shouldReplyNow ? Color(hex: 0x07C160) : Color.orange)
                        if !agent.timing.reason.isEmpty {
                            Text(agent.timing.reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !agent.subtextRead.hiddenThought.isEmpty {
                        Text("🧠 潜台词 X 光：\(agent.subtextRead.hiddenThought)")
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                    if !agent.forecast.ifFollowPlan.isEmpty {
                        Text("🔮 预期推演：\(agent.forecast.ifFollowPlan)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !agent.threeMoves.move1Now.isEmpty {
                        Text("♟️ 三步牵引：① \(agent.threeMoves.move1Now) → ② \(agent.threeMoves.move2Next) → ③ \(agent.threeMoves.move3Target)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !agent.selfLearning.operatingThesis.isEmpty || !agent.selfLearning.effectiveTactics.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("🧬 智能体自学运营档案 · \(agent.selfLearning.frameStatus)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.goutouAmber)
                            if !agent.selfLearning.operatingThesis.isEmpty {
                                Text("总方针：\(agent.selfLearning.operatingThesis)")
                                    .font(.caption)
                            }
                            if !agent.selfLearning.lastTurnReview.isEmpty {
                                Text("上轮复盘：\(agent.selfLearning.lastTurnReview)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !agent.selfLearning.effectiveTactics.isEmpty {
                                Text("✅ 有效招数：\(agent.selfLearning.effectiveTactics.joined(separator: "、"))")
                                    .font(.caption2)
                                    .foregroundStyle(Color(hex: 0x07C160))
                            }
                            if !agent.selfLearning.failedTactics.isEmpty {
                                Text("🚫 避坑黑名单：\(agent.selfLearning.failedTactics.joined(separator: "、"))")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if !agent.momentsBait.caption.isEmpty {
                        Button {
                            UIPasteboard.general.string = agent.momentsBait.caption
                            AppHaptics.success()
                            showToast("已复制朋友圈狙击文案")
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("🎯 朋友圈狙击（\(agent.momentsBait.bestTime)）· 点击复制文案")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(hex: 0xEC4899))
                                Text("画面：\(agent.momentsBait.visualIdea)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("文案：「\(agent.momentsBait.caption)」")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !pb.missingIntel.isEmpty {
                Divider()
                Text("🕵️ AI 急需补全的女生情报（点击自然套话即复制）")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(pb.missingIntel.prefix(3)) { gap in
                    Button {
                        UIPasteboard.general.string = gap.naturalProbe
                        AppHaptics.success()
                        showToast("已复制「\(gap.dimension)」自然套话")
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("🔍 \(gap.dimension) · \(gap.whyNeeded)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.goutouAmber)
                            Text("「\(gap.naturalProbe)」")
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func storylineCard(_ story: GoutouRollingStoryline) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("🎬 跨天连续剧情时间线")
                    .font(.subheadline.weight(.bold))
                Spacer()
                if !story.activeGoal.isEmpty {
                    Text("推进 \(story.goalProgress)%")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: 0x07C160).opacity(0.15))
                        .foregroundStyle(Color(hex: 0x07C160))
                        .clipShape(Capsule())
                }
            }
            if !story.activeGoal.isEmpty {
                Text("🎯 当前主线：\(story.activeGoal)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            ForEach(story.episodes.prefix(4)) { ep in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ep.dateLabel) · \(ep.summary)")
                        .font(.caption)
                        .foregroundStyle(.primary)
                    if !ep.openHook.isEmpty {
                        Text("🪝 未完钩子：\(ep.openHook)")
                            .font(.caption2)
                            .foregroundStyle(Color.goutouAmber)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func turnDiffCard(_ diff: GoutouTurnDiffReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("🔄 上轮跨屏自动差分战果")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(diff.signal.rawValue)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
            }
            Text("你实际发了：「\(diff.userActualSent.joined(separator: " / "))」")
                .font(.caption.weight(.medium))
            if !diff.otherActualReplies.isEmpty {
                Text("对方后续回：「\(diff.otherActualReplies.joined(separator: " / "))」")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(diff.summaryLine)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func preferencesCard(_ person: VaultPerson) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("专属沟通设定")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack {
                Label("TA 是谁", systemImage: "tag.fill")
                    .font(.subheadline)
                Spacer()
                Picker("关系", selection: Binding(
                    get: { person.relationship },
                    set: { newTag in
                        var copy = person
                        copy.relationship = newTag
                        vault.updatePerson(copy)
                    }
                )) {
                    ForEach(RelationshipTag.allCases) { tag in
                        Text(tag.title).tag(tag)
                    }
                }
                .pickerStyle(.menu)
            }

            Divider()

            HStack {
                Label("默认回复语气", systemImage: "wand.and.stars")
                    .font(.subheadline)
                Spacer()
                Picker("语气", selection: Binding(
                    get: { person.toneStyle },
                    set: { newTone in
                        var copy = person
                        copy.toneStyle = newTone
                        vault.updatePerson(copy)
                    }
                )) {
                    ForEach(ReplyToneStyle.allCases) { tone in
                        Text(tone.rawValue).tag(tone)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .padding(16)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func memoriesSection(_ person: VaultPerson) -> some View {
        let items = person.memories
            .filter { showArchived ? true : !$0.isArchived }
            .filter { selectedCategory == nil || $0.category == selectedCategory }
            .sorted { ($0.isPinned ? 1 : 0, $0.importance, $0.updatedAt) > ($1.isPinned ? 1 : 0, $1.importance, $1.updatedAt) }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本地记忆（\(items.count)）")
                    .font(.headline)
                Spacer()
                Button {
                    AppHaptics.light()
                    showingAddMemory = true
                } label: {
                    Label("新增记忆", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    catChip("全部", selected: selectedCategory == nil) { selectedCategory = nil }
                    ForEach(VaultMemoryCategory.allCases) { cat in
                        catChip(cat.rawValue, selected: selectedCategory == cat) {
                            selectedCategory = (selectedCategory == cat) ? nil : cat
                        }
                    }
                    catChip(showArchived ? "隐藏归档" : "含归档", selected: showArchived) {
                        showArchived.toggle()
                    }
                }
            }

            if items.isEmpty {
                VStack(spacing: 8) {
                    Text("还没有关于 TA 的记忆")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("使用「背面轻点识屏」或「截图识别」时，AI 会自动为你提炼并保存在这里，也可以随时手动添加。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(items) { item in
                        memoryItemCard(item, personID: person.id)
                    }
                }
            }
        }
    }

    private func catChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.light()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                action()
            }
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(selected ? Color.goutouAmber : Color.goutouCard)
                .foregroundStyle(selected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func memoryItemCard(_ item: VaultMemoryItem, personID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label(item.category.rawValue, systemImage: item.category.symbol)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.12))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())

                Text(item.source.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.goutouAmber)
                }
                if item.isArchived {
                    Text("已归档")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Text(String(repeating: "★", count: item.importance))
                    .font(.caption2)
                    .foregroundStyle(Color.goutouAmber)
            }

            Text(item.content)
                .font(.subheadline)
                .foregroundStyle(item.isArchived ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 14) {
                Button {
                    AppHaptics.light()
                    vault.togglePinMemory(id: item.id, for: personID)
                } label: {
                    Label(item.isPinned ? "取消置顶" : "置顶", systemImage: item.isPinned ? "pin.slash" : "pin")
                }
                Button {
                    editingMemory = item
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                Button {
                    vault.toggleArchiveMemory(id: item.id, for: personID)
                } label: {
                    Label(item.isArchived ? "恢复" : "归档", systemImage: "archivebox")
                }
                Spacer()
                Button(role: .destructive) {
                    vault.deleteMemory(id: item.id, for: personID)
                } label: {
                    Image(systemName: "trash")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sessionsSection(_ person: VaultPerson) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("聊天情绪复盘（最近 \(person.sessions.count) 次）")
                .font(.headline)

            ForEach(person.sessions.prefix(6)) { session in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(session.tone)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.goutouAmber.opacity(0.15))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                        Text("温度 \(session.warmthScore)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(session.createdAt, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(session.analysis)
                        .font(.subheadline)

                    // 双方投入比例条
                    VStack(alignment: .leading, spacing: 3) {
                        GeometryReader { geo in
                            HStack(spacing: 2) {
                                Capsule()
                                    .fill(Color.accentColor)
                                    .frame(width: max(8, geo.size.width * session.myRatio))
                                Capsule()
                                    .fill(Color.secondary.opacity(0.3))
                            }
                        }
                        .frame(height: 6)
                        HStack {
                            Text("我 \(Int(session.myRatio * 100))%")
                            Spacer()
                            Text("对方 \(Int((1 - session.myRatio) * 100))%")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func syncBottomBar(_ person: VaultPerson) -> some View {
        VStack(spacing: 6) {
            if let syncToast {
                Text(syncToast)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Button {
                AppHaptics.success()
                vault.activePersonID = person.id
                vault.syncPrefsAndPersonToKeyboard(person: person)
                showToast("已将「\(person.name)」的 \(person.activeMemories.count) 条记忆同步到键盘")
            } label: {
                Label("一键同步「\(person.name)」记忆到键盘", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressScaleButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            syncToast = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation { syncToast = nil }
        }
    }
}

// MARK: - 新建联系人 Sheet

private struct AddPersonSheet: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var relationship: RelationshipTag = .other
    @State private var toneStyle: ReplyToneStyle = .naturalEQ
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("联系人称呼（建议与微信备注一致）", text: $name)
                    Picker("TA 是谁", selection: $relationship) {
                        ForEach(RelationshipTag.allCases) { tag in
                            Text(tag.title).tag(tag)
                        }
                    }
                    Picker("默认回复语气", selection: $toneStyle) {
                        ForEach(ReplyToneStyle.allCases) { tone in
                            Text(tone.rawValue).tag(tone)
                        }
                    }
                } header: {
                    Text("基本信息")
                }

                Section {
                    TextField("补充背景（例如：喜欢喝拿铁、慢热型、爱看电影）", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                } header: {
                    Text("初始印象（可选）")
                }
            }
            .navigationTitle("新建人物档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        AppHaptics.success()
                        let created = vault.addPerson(name: name, relationship: relationship, toneStyle: toneStyle, note: note)
                        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            vault.addMemory(to: created.id, content: note, category: .fact, importance: 4, isPinned: true, source: .manual)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - 新增 / 编辑记忆 Sheet

private struct MemoryEditorSheet: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @Environment(\.dismiss) private var dismiss

    let personID: UUID
    let existing: VaultMemoryItem?

    @State private var content: String = ""
    @State private var category: VaultMemoryCategory = .preference
    @State private var importance: Int = 4
    @State private var isPinned: Bool = false
    /// 拆好的几条；空 = 还没拆，按原话存一条
    @State private var notes: [GoutouMemoryNote] = []
    @State private var isSplitting = false
    @State private var hint = ""

    private var trimmed: String { content.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func split() async {
        isSplitting = true
        hint = ""
        defer { isSplitting = false }
        let source = trimmed
        let name = vault.people.first { $0.id == personID }?.name ?? ""
        let found = await vault.splitIntoNotes(source, personName: name)
        guard source == trimmed else { return }
        notes = found
        if found.isEmpty {
            hint = "没拆出来，直接点「保存」会按原话存一条。"
        } else {
            AppHaptics.success()
        }
    }

    private func detail(_ note: GoutouMemoryNote) -> String {
        var parts = [note.category.isEmpty ? "事实" : note.category]
        if note.isAboutMe { parts.append("说的是你") }
        if let day = note.expiresAt { parts.append("\(day.formatted(.dateTime.month().day())) 后自动忘掉") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        existing == nil ? "想到啥说啥，一段话也行。比如：不吃香菜，最近在考研别老约，下周三生日" : "记忆内容",
                        text: $content,
                        axis: .vertical
                    )
                    .lineLimit(3...8)
                    .onChange(of: content) { _ in notes = [] }
                    if existing == nil && notes.isEmpty {
                        Button {
                            Task { await split() }
                        } label: {
                            HStack {
                                Label(isSplitting ? "正在分条，大概十几秒…" : "帮我分成几条", systemImage: "wand.and.stars")
                                if isSplitting { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(isSplitting || trimmed.count < 2)
                    }
                } header: {
                    Text("记忆内容")
                } footer: {
                    if !hint.isEmpty { Text(hint) }
                }

                if !notes.isEmpty {
                    Section {
                        ForEach(notes.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(notes[i].content)
                                Text(detail(notes[i])).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { notes.remove(atOffsets: $0) }
                    } header: {
                        Text("分成 \(notes.count) 条")
                    } footer: {
                        Text("不对的左滑删掉，再点保存。")
                    }
                }

                if notes.isEmpty {
                Section {
                    Picker("分类", selection: $category) {
                        ForEach(VaultMemoryCategory.allCases) { cat in
                            Text(cat.rawValue).tag(cat)
                        }
                    }
                    Stepper("重要度：\(String(repeating: "★", count: importance))", value: $importance, in: 1...5)
                    Toggle("置顶（每次优先喂给 AI）", isOn: $isPinned)
                }
                }
            }
            .navigationTitle(existing == nil ? "新增记忆" : "编辑记忆")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let existing {
                    content = existing.content
                    category = existing.category
                    importance = existing.importance
                    isPinned = existing.isPinned
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        AppHaptics.success()
                        if var existing {
                            existing.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
                            existing.category = category
                            existing.importance = importance
                            existing.isPinned = isPinned
                            vault.updateMemory(existing, for: personID)
                        } else if !notes.isEmpty {
                            vault.saveNotes(notes, for: personID)
                        } else {
                            vault.addMemory(
                                to: personID,
                                content: content,
                                category: category,
                                importance: importance,
                                isPinned: isPinned,
                                source: .manual
                            )
                        }
                        dismiss()
                    }
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
