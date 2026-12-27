import SwiftUI
import UIKit

/// Tab 3：高情商灵感中心（AI 实时语气工坊 + 离线实战话术库）。
struct InspirationHubView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var mode: HubMode = .rewriter
    @State private var inputText = ""
    @State private var isIncoming = true
    @State private var selectedTone: ReplyToneStyle = .naturalEQ
    @State private var selectedPersonID: UUID?
    @State private var generatedReplies: [String] = []
    @State private var isGenerating = false
    @State private var errorText: String?
    @State private var copiedFeedback: String?

    // 话术库状态
    @State private var selectedCategoryID: String? = nil
    @State private var phraseQuery = ""
    @State private var showFavoritesOnly = false
    @AppStorage("goutou.favorite.phrases") private var favoriteIDsRaw: String = ""

    enum HubMode: String, CaseIterable {
        case rewriter = "AI 工坊"
        case library = "语义话术"
        case stickers = "狗头斗图"
        case moments = "朋友圈"
    }

    private var favoriteSet: Set<String> {
        Set(favoriteIDsRaw.split(separator: ",").map(String.init))
    }

    private func toggleFavorite(_ id: String) {
        var set = favoriteSet
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favoriteIDsRaw = set.sorted().joined(separator: ",")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: $mode) {
                    ForEach(HubMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                switch mode {
                case .rewriter:
                    rewriterView
                case .library:
                    phraseLibraryView
                case .stickers:
                    StickerVaultView(onToast: showToast)
                case .moments:
                    MomentsStudioView(onToast: showToast)
                }
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle("灵感工坊")
            .overlay(alignment: .bottom) {
                if let copiedFeedback {
                    Text(copiedFeedback)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onAppear {
                if selectedPersonID == nil {
                    selectedPersonID = vault.activePersonID
                }
            }
        }
    }

    // MARK: - AI 语气工坊

    private var rewriterView: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    Image("InspirationLabArt")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 66, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("一句话瞬间拉满情商")
                            .font(.headline)
                        Text("贴对方发来的消息帮你想回复，或把你准备发的大白话一键润色成更动听的版本。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Picker("方向", selection: $isIncoming) {
                            Text("帮我回对方").tag(true)
                            Text("润色我的话").tag(false)
                        }
                        .pickerStyle(.segmented)

                        Menu {
                            Button("不绑定特定人") { selectedPersonID = nil }
                            ForEach(vault.people) { p in
                                Button("\(p.name)（\(p.activeMemories.count)条记忆）") {
                                    selectedPersonID = p.id
                                    selectedTone = p.toneStyle
                                }
                            }
                        } label: {
                            let name = vault.people.first(where: { $0.id == selectedPersonID })?.name ?? "不限对象"
                            Label(name, systemImage: "person.circle")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.goutouAmber.opacity(0.14))
                                .foregroundStyle(Color.goutouAmber)
                                .clipShape(Capsule())
                        }
                    }

                    TextEditor(text: $inputText)
                        .frame(minHeight: 96)
                        .padding(8)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if inputText.isEmpty {
                                Text(isIncoming ? "粘贴对方刚发来的那句话…" : "输入你本来想发的大白话…")
                                    .font(.subheadline)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }
                        }

                    // 6 种风格胶囊
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ReplyToneStyle.allCases) { tone in
                                let active = selectedTone == tone
                                Button {
                                    AppHaptics.light()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        selectedTone = tone
                                    }
                                } label: {
                                    Label(tone.shortLabel, systemImage: tone.symbol)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(active ? Color.accentColor : Color.goutouGroupedBg)
                                        .foregroundStyle(active ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            AppHaptics.light()
                            if let clip = UIPasteboard.general.string {
                                inputText = clip
                            }
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(Color.goutouGroupedBg)
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }

                        Button {
                            runRewrite()
                        } label: {
                            HStack(spacing: 6) {
                                if isGenerating {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "sparkles")
                                }
                                Text(isGenerating ? "军师思考中…" : "生成 3 条高情商版本")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                        .disabled(isGenerating || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if !generatedReplies.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("为你生成的 \(generatedReplies.count) 条方案")
                                .font(.headline)
                            Spacer()
                            Button {
                                pushRepliesToKeyboard()
                            } label: {
                                Label("推到键盘顶栏", systemImage: "keyboard.badge.ellipsis")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.goutouAmber.opacity(0.16))
                                    .foregroundStyle(Color.goutouAmber)
                                    .clipShape(Capsule())
                            }
                        }

                        ForEach(Array(generatedReplies.enumerated()), id: \.offset) { idx, reply in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(reply)
                                    .font(.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack {
                                    Text("方案 \(idx + 1) · \(selectedTone.shortLabel)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button {
                                        copyAndToast(reply)
                                    } label: {
                                        Label("复制", systemImage: "doc.on.doc")
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                            }
                            .padding(14)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    // MARK: - 高情商实战话术库

    private var phraseLibraryView: some View {
        let baseList: [HighEQPhrase]
        let q = phraseQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty && GoutouSemanticEngine.shared.isAvailable {
            let pool = selectedCategoryID == nil
                ? GoutouPhraseLibrary.allPhrases
                : GoutouPhraseLibrary.allPhrases.filter { $0.categoryID == selectedCategoryID }
            baseList = GoutouSemanticEngine.shared.rankPhrases(pool, forIncoming: q, limit: 24)
        } else {
            baseList = GoutouPhraseLibrary.phrases(for: selectedCategoryID, query: phraseQuery)
        }
        let list = baseList.filter { !showFavoritesOnly || favoriteSet.contains($0.id) }

        return ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("搜场景（如：冷场 / 约见面 / 拒绝 / 哄人）", text: $phraseQuery)
                    if !phraseQuery.isEmpty {
                        Button { phraseQuery = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.light()
                            showFavoritesOnly.toggle()
                        } label: {
                            Label("收藏", systemImage: showFavoritesOnly ? "heart.fill" : "heart")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(showFavoritesOnly ? Color.pink : Color.goutouCard)
                                .foregroundStyle(showFavoritesOnly ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.light()
                            selectedCategoryID = nil
                        } label: {
                            Text("全部")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selectedCategoryID == nil ? Color.accentColor : Color.goutouCard)
                                .foregroundStyle(selectedCategoryID == nil ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        ForEach(GoutouPhraseLibrary.categories) { cat in
                            let active = selectedCategoryID == cat.id
                            Button {
                                AppHaptics.light()
                                selectedCategoryID = active ? nil : cat.id
                            } label: {
                                Label(cat.title, systemImage: cat.symbol)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(active ? Color(hex: cat.tintHex) : Color.goutouCard)
                                    .foregroundStyle(active ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                LazyVStack(spacing: 11) {
                    ForEach(list) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(item.scene)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.goutouAmber)
                                Spacer()
                                Button {
                                    AppHaptics.light()
                                    toggleFavorite(item.id)
                                } label: {
                                    Image(systemName: favoriteSet.contains(item.id) ? "heart.fill" : "heart")
                                        .foregroundStyle(favoriteSet.contains(item.id) ? .pink : .secondary)
                                }
                            }
                            Text(item.reply)
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Label(item.tip, systemImage: "lightbulb.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    copyAndToast(item.reply)
                                } label: {
                                    Text("复制")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Color.accentColor.opacity(0.12))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    // MARK: - 操作

    private func runRewrite() {
        AppHaptics.medium()
        isGenerating = true
        errorText = nil
        let targetPerson = vault.people.first(where: { $0.id == selectedPersonID })
        Task {
            do {
                let results = try await vault.rewriteMessage(
                    input: inputText,
                    isIncomingMessage: isIncoming,
                    person: targetPerson,
                    tone: selectedTone
                )
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    generatedReplies = results
                }
                AppHaptics.success()
            } catch {
                errorText = error.localizedDescription
            }
            isGenerating = false
        }
    }

    private func pushRepliesToKeyboard() {
        let targetPerson = vault.people.first(where: { $0.id == selectedPersonID })
        let packet = GoutouSmartReplyPacket(
            personName: targetPerson?.name ?? "灵感工坊",
            analysis: "来自灵感工坊（\(selectedTone.rawValue)）",
            tone: selectedTone.shortLabel,
            replies: generatedReplies,
            messages: [GoutouChatClipboardMessage(role: isIncoming ? .other : .me, text: inputText)],
            generatedAt: Date(),
            fingerprint: UUID().uuidString
        )
        vault.syncPrefsAndPersonToKeyboard(person: targetPerson, smartReply: packet)
        AppHaptics.success()
        showToast("已推送 3 条回复到键盘顶栏")
    }

    private func copyAndToast(_ text: String) {
        UIPasteboard.general.string = text
        AppHaptics.success()
        showToast("已复制，切回微信直接粘贴")
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            copiedFeedback = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { copiedFeedback = nil }
        }
    }
}
