import SwiftUI
import UIKit

/// 狗头军师全栈典籍：
/// - 20 篇全网严选「高手实战」Skill（语用潜台词、Spence 信号博弈、Gottman 连接/修复、Chris Voss 战术共情、多线接梗、推拉曲解、废测反框架、峰终节奏、约会闭环、去 AI 味双闸门）；
/// - 43 篇完整 `goutoujunshi` 心理与实战参考；
/// - 支持用户随时导入/新建自己的专属秘籍，实时同步进键盘 AI 按需路由！
struct SkillLibraryView: View {
    @State private var docs: [GoutouSkillDocument] = []
    @State private var categoryFilter: CategoryFilter = .all
    @State private var searchText = ""
    @State private var selectedDoc: GoutouSkillDocument?
    @State private var showingCreator = false
    @State private var newTitle = ""
    @State private var newKeywords = ""
    @State private var newBody = ""
    @State private var toast: String?

    enum CategoryFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case combat = "高手实战"
        case practical = "实战指南"
        case knowledge = "专业知识"
        case custom = "我的秘籍"
        var id: String { rawValue }
    }

    private var filteredDocs: [GoutouSkillDocument] {
        docs.filter { doc in
            let matchesCat: Bool
            switch categoryFilter {
            case .all: matchesCat = true
            case .combat: matchesCat = (doc.category == "combat")
            case .practical: matchesCat = (doc.category == "practical")
            case .knowledge: matchesCat = (doc.category == "knowledge")
            case .custom: matchesCat = (doc.category == "custom")
            }
            guard matchesCat else { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return doc.title.lowercased().contains(q)
                || doc.summary.lowercased().contains(q)
                || doc.keywords.contains(where: { $0.lowercased().contains(q) })
        }
    }

    private var combatCount: Int {
        docs.filter { $0.category == "combat" }.count
    }

    private var customCount: Int {
        docs.filter { $0.category == "custom" }.count
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.goutouAmber.opacity(0.16))
                            .frame(width: 44, height: 44)
                        Image(systemName: "books.vertical.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.goutouAmber)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("全网严选恋爱高手 Skill 典籍（\(docs.count) 篇）")
                            .font(.subheadline.weight(.bold))
                        Text("含 \(combatCount) 篇高密度「高手实战」招式卡 + 正反微信对话库，以及 \(customCount) 篇我的秘籍。键盘出句、润色与问军师会自动按聊天信号与亲密度阶段精准调用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CategoryFilter.allCases) { cat in
                            let selected = (categoryFilter == cat)
                            Button {
                                AppHaptics.light()
                                categoryFilter = cat
                            } label: {
                                Text(filterBadgeTitle(cat))
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(selected ? Color.goutouAmber : Color.secondary.opacity(0.12))
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    AppHaptics.light()
                    showingCreator = true
                } label: {
                    Label("导入 / 新建我的专属实战秘籍（同步键盘 AI）", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
            }

            Section("共 \(filteredDocs.count) 篇") {
                ForEach(filteredDocs) { doc in
                    Button {
                        AppHaptics.light()
                        selectedDoc = doc
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(doc.categoryLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(badgeColor(for: doc.category))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(badgeColor(for: doc.category).opacity(0.14))
                                    .clipShape(Capsule())

                                Text(doc.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 4)
                                if doc.category == "combat" || doc.category == "custom" {
                                    Text("AI 优选")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Color.goutouAmber)
                                }
                            }
                            if !doc.summary.isEmpty {
                                Text(doc.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            if !doc.keywords.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        if let stages = doc.stages, !stages.isEmpty {
                                            Text(stages.joined(separator: "/"))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.goutouAmber)
                                        }
                                        ForEach(doc.keywords.prefix(5), id: \.self) { kw in
                                            Text("#\(kw)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if doc.category == "custom" {
                            Button(role: .destructive) {
                                GoutouSkillRouter.shared.deleteCustomDocument(id: doc.id)
                                GoutouDarwinIPC.post(.dossierChanged)
                                reloadDocs()
                                showToast("已删除自定义秘籍「\(doc.title)」")
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索实战场景：废测、推拉、自拍、被鸽、回避、潜台词…")
        .navigationTitle("军师典籍 (\(docs.count)篇)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    AppHaptics.light()
                    showingCreator = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .onAppear {
            reloadDocs()
        }
        .sheet(item: $selectedDoc) { doc in
            SkillDocReaderSheet(doc: doc)
        }
        .sheet(isPresented: $showingCreator) {
            NavigationStack {
                Form {
                    Section("基础信息") {
                        TextField("秘籍标题（如：应对慢热女生破冰实战）", text: $newTitle)
                        TextField("触发关键词（空格或逗号分隔，如：慢热 高冷 破冰）", text: $newKeywords)
                    }
                    Section("实战心法 / 书摘 / 正反对话范例（AI 将实时按需调用）") {
                        TextEditor(text: $newBody)
                            .frame(minHeight: 180)
                    }
                }
                .navigationTitle("导入我的专属秘籍")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingCreator = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存并同步键盘") {
                            let kws = newKeywords
                                .components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，、;；")))
                                .filter { !$0.isEmpty }
                            if let saved = GoutouSkillRouter.shared.saveCustomDocument(
                                title: newTitle,
                                keywords: kws,
                                body: newBody
                            ) {
                                GoutouDarwinIPC.post(.dossierChanged)
                                newTitle = ""; newKeywords = ""; newBody = ""
                                showingCreator = false
                                reloadDocs()
                                categoryFilter = .custom
                                AppHaptics.success()
                                showToast("已保存「\(saved.title)」，键盘 AI 立即生效")
                            }
                        }
                        .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 16)
            }
        }
    }

    private func reloadDocs() {
        GoutouSkillRouter.shared.loadIfNeeded()
        GoutouSkillRouter.shared.reloadCustomDocuments()
        docs = GoutouSkillRouter.shared.documents
    }

    private func badgeColor(for category: String) -> Color {
        switch category {
        case "combat": return Color.goutouAmber
        case "custom": return Color.purple
        case "practical": return Color(hex: 0x07C160)
        default: return Color.blue
        }
    }

    private func filterBadgeTitle(_ cat: CategoryFilter) -> String {
        switch cat {
        case .all: return "全部(\(docs.count))"
        case .combat: return "🔥高手实战(\(combatCount))"
        case .practical: return "实战指南(\(docs.filter { $0.category == "practical" }.count))"
        case .knowledge: return "专业知识(\(docs.filter { $0.category == "knowledge" }.count))"
        case .custom: return "我的秘籍(\(customCount))"
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { withAnimation { toast = nil } }
    }
}

private struct SkillDocReaderSheet: View {
    let doc: GoutouSkillDocument
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let cue = doc.streamCue, !cue.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("⚡ 键盘 AI 实时口诀")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.goutouAmber)
                            Text(cue)
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.goutouAmber.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !doc.keywords.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(doc.keywords, id: \.self) { kw in
                                    Text(kw)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.goutouAmber)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.goutouAmber.opacity(0.14))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    Text(doc.body.isEmpty ? doc.promptExcerpt : doc.body)
                        .font(.system(size: 14.5))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                        .foregroundStyle(.primary)
                }
                .padding(16)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle(doc.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(copied ? "已复制" : "复制全文") {
                        UIPasteboard.general.string = doc.body.isEmpty ? doc.promptExcerpt : doc.body
                        AppHaptics.success()
                        copied = true
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
