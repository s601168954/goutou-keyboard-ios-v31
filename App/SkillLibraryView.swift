import SwiftUI
import UIKit

/// 狗头军师典籍：完整离线内置 `shengjidaguai-china/goutoujunshi` 43 篇心理学与实战秘籍。
struct SkillLibraryView: View {
    @State private var docs: [GoutouSkillDocument] = []
    @State private var categoryFilter: CategoryFilter = .all
    @State private var searchText = ""
    @State private var selectedDoc: GoutouSkillDocument?

    enum CategoryFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case practical = "实战指南"
        case knowledge = "专业知识"
        var id: String { rawValue }
    }

    private var filteredDocs: [GoutouSkillDocument] {
        docs.filter { doc in
            let matchesCat: Bool
            switch categoryFilter {
            case .all: matchesCat = true
            case .practical: matchesCat = (doc.category == "practical")
            case .knowledge: matchesCat = (doc.category == "knowledge")
            }
            guard matchesCat else { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return doc.title.lowercased().contains(q)
                || doc.summary.lowercased().contains(q)
                || doc.keywords.contains(where: { $0.lowercased().contains(q) })
        }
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
                        Text("完整版 goutoujunshi Skill 典籍")
                            .font(.subheadline.weight(.bold))
                        Text("已离线装入全部 \(docs.count) 篇心理、关系与实战话术文档，AI 分析时按聊天意图自动按需挂载。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                Picker("分类", selection: $categoryFilter) {
                    ForEach(CategoryFilter.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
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
                                    .foregroundStyle(doc.category == "practical" ? Color(hex: 0x07C160) : Color.blue)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background((doc.category == "practical" ? Color(hex: 0x07C160) : Color.blue).opacity(0.12))
                                    .clipShape(Capsule())

                                Text(doc.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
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
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索话题：冷淡、邀约、吵架、拒绝、MBTI…")
        .navigationTitle("军师典籍 (43篇)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            GoutouSkillRouter.shared.loadIfNeeded()
            docs = GoutouSkillRouter.shared.documents
        }
        .sheet(item: $selectedDoc) { doc in
            SkillDocReaderSheet(doc: doc)
        }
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
