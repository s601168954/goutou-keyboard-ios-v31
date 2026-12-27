import SwiftUI
import UIKit

/// 微信黑话 & 微表情权威破译词典（v4.0.5，纯离线秒查）：
struct SubtextDictView: View {
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var toast: String?

    private let categories = ["全部", "恋爱暧昧", "敷衍降温", "微信表情", "边界冲突", "职场暗语"]

    private var filtered: [GoutouSubtextEntry] {
        GoutouWeChatSubtextDict.entries.filter { entry in
            let catOK = (selectedCategory == "全部" || entry.category == selectedCategory)
            guard catOK else { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return entry.phrase.lowercased().contains(q)
                || entry.decoded.lowercased().contains(q)
                || entry.surface.lowercased().contains(q)
        }
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { cat in
                            Button {
                                AppHaptics.light()
                                selectedCategory = cat
                            } label: {
                                Text(cat)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(selectedCategory == cat ? Color.goutouAmber : Color.goutouGroupedBg)
                                    .foregroundStyle(selectedCategory == cat ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("共收录 \(filtered.count) 条高频暗语（点击回复即复制）") {
                ForEach(filtered) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("「\(entry.phrase)」")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(riskLabel(entry.riskLevel))
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(riskColor(entry.riskLevel).opacity(0.14))
                                .foregroundStyle(riskColor(entry.riskLevel))
                                .clipShape(Capsule())
                        }
                        Text("潜台词：\(entry.decoded)")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        ForEach(entry.bestReplies, id: \.self) { reply in
                            Button {
                                UIPasteboard.general.string = reply
                                AppHaptics.success()
                                withAnimation { toast = "已复制高情商接法" }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { withAnimation { toast = nil } }
                            } label: {
                                HStack {
                                    Text("💬 \(reply)")
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(8)
                                .background(Color.goutouGroupedBg)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜暗语：洗澡 / 改天 / 嗯 / 微笑 / 原则上…")
        .navigationTitle("微信黑话潜台词词典")
        .navigationBarTitleDisplayMode(.inline)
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

    private func riskLabel(_ level: Int) -> String {
        switch level {
        case 0: return "🟢 绿旗"
        case 1: return "🟡 观望"
        case 2: return "🟠 预警"
        default: return "🔴 红旗"
        }
    }

    private func riskColor(_ level: Int) -> Color {
        switch level {
        case 0: return Color(hex: 0x07C160)
        case 1: return .blue
        case 2: return Color.goutouAmber
        default: return .red
        }
    }
}
