import SwiftUI
import UIKit

/// 人物关系知识图谱星图视图（v4.0.5）：
/// 把本地长期记忆升维为 6 大节点簇辐射星图，点选任意星点直接预览记忆与切入开场白，并提示尚未了解的关系盲区。
struct KnowledgeGraphView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedPersonID: UUID?
    @State private var selectedNode: GoutouGraphNode?
    @State private var isGeneratingStrategy = false
    @State private var llmOpeners: [String] = []
    @State private var llmSummary = ""
    @State private var toast: String?

    private var person: VaultPerson? {
        if let id = selectedPersonID, let p = vault.people.first(where: { $0.id == id }) { return p }
        return vault.activePerson ?? vault.people.first
    }

    private var graph: GoutouRelationshipGraph {
        guard let p = person else {
            return GoutouKnowledgeGraphBuilder.build(personName: "默认联系人", memories: [])
        }
        let raw = p.activeMemories.map { ($0.content, $0.category.rawValue, $0.importance) }
        return GoutouKnowledgeGraphBuilder.build(personName: p.name, memories: raw)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                personPickerBar

                // 辐射星图画布
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("🕸️ 「\(graph.personName)」关系星图")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Text("丰满度 \(graph.densityScore)%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.goutouAmber)
                    }

                    if graph.nodes.isEmpty {
                        Text("这位联系人还没有本地记忆。识屏或手动添加几条关于 TA 的喜好/雷区/日程后，这里会自动绽放专属关系星图！")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 24)
                    } else {
                        GraphStarMapCanvas(
                            centerName: graph.personName,
                            nodes: Array(graph.nodes.prefix(12)),
                            selectedID: selectedNode?.id,
                            onSelect: { node in
                                AppHaptics.light()
                                selectedNode = node
                            }
                        )
                        .frame(height: 250)
                    }

                    // 6 大图例
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GoutouGraphNode.Cluster.allCases) { c in
                                HStack(spacing: 4) {
                                    Circle().fill(Color(hex: c.hexColor)).frame(width: 7, height: 7)
                                    Text(c.rawValue).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if let node = selectedNode ?? graph.nodes.first {
                    selectedNodeCard(node)
                }

                // 大模型优先星图策略与专属切入句
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("🧠 大模型星图策略推演")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button {
                            Task { await generateGraphStrategyWithLLM() }
                        } label: {
                            HStack(spacing: 4) {
                                if isGeneratingStrategy { ProgressView().scaleEffect(0.75) }
                                Text(isGeneratingStrategy ? "推演中…" : "一键生成破冰与推进策略")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0x6366F1))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                        .disabled(isGeneratingStrategy)
                    }
                    if !llmSummary.isEmpty {
                        Text(llmSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(llmOpeners, id: \.self) { line in
                        Button {
                            UIPasteboard.general.string = line
                            AppHaptics.success()
                            withAnimation { toast = "已复制大模型定制切入句" }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { withAnimation { toast = nil } }
                        } label: {
                            HStack {
                                Text("✨ \(line)")
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(9)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !graph.blindSpots.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("🔭 关系图谱盲区侦测（下次聊天可自然探知）")
                            .font(.subheadline.weight(.bold))
                        ForEach(graph.blindSpots, id: \.self) { spot in
                            Text("• \(spot)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("关系知识图谱")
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

    private var personPickerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(vault.people) { p in
                    let active = (p.id == person?.id)
                    Button {
                        AppHaptics.light()
                        selectedPersonID = p.id
                        selectedNode = nil
                        llmOpeners = []
                        llmSummary = ""
                    } label: {
                        Text("\(p.name) (\(p.activeMemories.count))")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(active ? Color.goutouAmber : Color.goutouCard)
                            .foregroundStyle(active ? .white : .primary)
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }

    @MainActor
    private func generateGraphStrategyWithLLM() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            withAnimation { toast = "请先在「设置 -> AI 模型接口」配置模型" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation { toast = nil } }
            return
        }
        isGeneratingStrategy = true
        defer { isGeneratingStrategy = false }
        let memText = person?.activeMemories.prefix(16).map { "[\($0.category.rawValue)] \($0.content)" }.joined(separator: "\n") ?? "暂无记忆"
        let spots = graph.blindSpots.joined(separator: "；")
        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: memText, multiBubbleEnabled: false)
        let system = """
        你是人物关系图谱军师。请综合该联系人的全部记忆节点与未探知盲区，输出严格 JSON：
        \(dnaBlock)
        {"summary":"<=60字的当前关系破局与推进建议","openers":["结合记忆的自然开聊句1","自然探知盲区的话题句2","轻松升温邀约句3"]}
        """
        let user = "联系人：\(graph.personName)（\(person?.relationship.rawValue ?? "朋友")）\n已有记忆节点：\n\(memText)\n当前盲区：\(spots.isEmpty ? "无" : spots)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                llmSummary = (dict["summary"] as? String) ?? ""
                llmOpeners = (dict["openers"] as? [String]) ?? []
                AppHaptics.success()
            }
        } catch {
            withAnimation { toast = "推演失败：\(error.localizedDescription)" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation { toast = nil } }
        }
    }

    private func selectedNodeCard(_ node: GoutouGraphNode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(node.cluster.rawValue)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: node.cluster.hexColor).opacity(0.16))
                    .foregroundStyle(Color(hex: node.cluster.hexColor))
                    .clipShape(Capsule())
                Spacer()
                Text("重要度 \(node.weight)/5")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(node.detail)
                .font(.subheadline.weight(.semibold))
            Button {
                UIPasteboard.general.string = node.openerSuggestion
                AppHaptics.success()
                withAnimation { toast = "已复制基于此记忆节点的话题切入句" }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { withAnimation { toast = nil } }
            } label: {
                HStack {
                    Text(node.openerSuggestion)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "doc.on.doc")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct GraphStarMapCanvas: View {
    let centerName: String
    let nodes: [GoutouGraphNode]
    let selectedID: String?
    let onSelect: (GoutouGraphNode) -> Void

    var body: some View {
        GeometryReader { geo in
            let cx = geo.size.width * 0.5
            let cy = geo.size.height * 0.5
            let radius = min(geo.size.width, geo.size.height) * 0.36
            let count = max(1, nodes.count)

            ZStack {
                // 连线层
                Path { path in
                    for idx in 0..<nodes.count {
                        let pt = pointFor(index: idx, total: count, cx: cx, cy: cy, radius: radius)
                        path.move(to: CGPoint(x: cx, y: cy))
                        path.addLine(to: pt)
                    }
                }
                .stroke(Color.secondary.opacity(0.24), lineWidth: 1.2)

                // 外圈节点
                ForEach(Array(nodes.enumerated()), id: \.element.id) { idx, node in
                    let pt = pointFor(index: idx, total: count, cx: cx, cy: cy, radius: radius)
                    let isSel = (node.id == selectedID)
                    Button {
                        onSelect(node)
                    } label: {
                        Text(node.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(hex: node.cluster.hexColor))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(isSel ? Color.primary : Color.clear, lineWidth: 2)
                            )
                            .shadow(color: Color(hex: node.cluster.hexColor).opacity(0.35), radius: 5, y: 2)
                    }
                    .position(pt)
                }

                // 中心人物核心
                Text(String(centerName.prefix(6)))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(
                        LinearGradient(colors: [Color.goutouAmber, Color(hex: 0xEA580C)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .clipShape(Circle())
                    .shadow(color: Color.goutouAmber.opacity(0.4), radius: 10, y: 4)
                    .position(x: cx, y: cy)
            }
        }
    }

    private func pointFor(index: Int, total: Int, cx: CGFloat, cy: CGFloat, radius: CGFloat) -> CGPoint {
        let angle = (CGFloat(index) / CGFloat(total)) * CGFloat.pi * 2.0 - CGFloat.pi / 2.0
        let rScale: CGFloat = (index % 2 == 0) ? 1.0 : 0.78
        return CGPoint(
            x: cx + cos(angle) * radius * rScale,
            y: cy + sin(angle) * radius * rScale
        )
    }
}
