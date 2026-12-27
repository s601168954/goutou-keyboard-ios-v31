import SwiftUI
import UIKit

/// 微信黑话 & 微表情权威破译词典（v4.0.7，大模型实时深度破译优先 + 离线词典兜底）：
struct SubtextDictView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var livePhrase = ""
    @State private var isDecodingLLM = false
    @State private var llmDecodedRisk = ""
    @State private var llmDecodedText = ""
    @State private var llmReplies: [String] = []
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
            Section("🧠 任意微信原话 · 大模型优先实时破译") {
                TextField("粘贴对方发的任意话或表情（如：最近好忙改天吧[微笑]）", text: $livePhrase, axis: .vertical)
                    .lineLimit(1...3)
                    .font(.subheadline)
                Button {
                    Task { await decodeWithLLM() }
                } label: {
                    HStack(spacing: 6) {
                        if isDecodingLLM { ProgressView() }
                        Text(isDecodingLLM ? "大模型正在深度破译潜台词…" : "🧠 大模型深度破译 + 定制 3 条高情商接法")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .disabled((livePhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || isDecodingLLM)

                if !llmDecodedText.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if !llmDecodedRisk.isEmpty {
                            Text(llmDecodedRisk)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.goutouAmber)
                        }
                        Text(llmDecodedText)
                            .font(.subheadline)
                        ForEach(llmReplies, id: \.self) { reply in
                            Button {
                                UIPasteboard.general.string = reply
                                AppHaptics.success()
                                withAnimation { toast = "已复制大模型定制接法" }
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

    @MainActor
    private func decodeWithLLM() async {
        let query = livePhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            : livePhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            withAnimation { toast = "请先在「设置 -> AI 模型接口」配置模型" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation { toast = nil } }
            return
        }
        isDecodingLLM = true
        defer { isDecodingLLM = false }
        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: query, multiBubbleEnabled: false)
        let system = """
        你是中国微信潜台词与微表情破译大师。请深度解析对方发的这句话/表情背后的真实心理，并给出 3 条最松弛体面的高情商微信接法。
        \(dnaBlock)
        严格输出 JSON：
        {"risk":"如🟠敷衍降温/🔴红旗画饼/🟢绿旗示好","decoded":"一针见血的潜台词解析(<=70字)","replies":["接法1","接法2","接法3"]}
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: "对方发来：\(query)")
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                llmDecodedRisk = (dict["risk"] as? String) ?? "🧠 大模型破译"
                llmDecodedText = (dict["decoded"] as? String) ?? raw
                llmReplies = (dict["replies"] as? [String]) ?? []
                AppHaptics.success()
            }
        } catch {
            withAnimation { toast = "破译失败：\(error.localizedDescription)" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation { toast = nil } }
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
