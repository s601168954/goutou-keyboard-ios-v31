import SwiftUI
import UIKit

/// 博弈论 3 步先手预测树（v4.0.5）：
/// 像 AlphaGo 下棋一样推演高难聊天局面：
/// 给出 3 条战略路径（稳健守势 / 精准试探 / 高价值反客为主），每条展开「第 1 步你发 → 第 2 步对方大概率反应 → 第 3 步反手杀招 + 胜率评分」！
struct GameTheoryPlannerView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    struct StrategyBranch: Identifiable {
        let id = UUID()
        let name: String
        let winRate: Int
        let move1: String
        let opponentLikely: String
        let move3Counter: String
        let riskNote: String
    }

    @State private var situation = ""
    @State private var objective = "既保持高价值框架，又自然推进关系"
    @State private var isThinking = false
    @State private var branches: [StrategyBranch] = []
    @State private var toast: String?

    private let presetSituations = [
        "对方冷淡了 3 天，刚才突然回了一句「在干嘛」",
        "暧昧了两个月还没确定关系，想试探对方真心",
        "吵完架冷战 24 小时，对方发了条伤感朋友圈",
        "约对方周末见面被回「最近有点忙看情况」"
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("⚔️ 博弈论 3 步先手推演（Depth-3 Lookahead）")
                        .font(.subheadline.weight(.bold))
                    Text("不再盲目猜下一句！一次性推演「你发 → 对方最可能反应 → 你的第 3 步反手杀招」，选出期望收益最高的最优解。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(presetSituations, id: \.self) { p in
                                Button {
                                    situation = p
                                } label: {
                                    Text(p)
                                        .font(.caption2)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color.goutouGroupedBg)
                                        .foregroundStyle(.primary)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    TextEditor(text: $situation)
                        .frame(minHeight: 88)
                        .padding(8)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("你的核心战略目标", text: $objective)
                        .padding(10)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        Task { await runGameTheoryTree() }
                    } label: {
                        HStack(spacing: 8) {
                            if isThinking { ProgressView().tint(.white) }
                            Text(isThinking ? "正在展开 3 步博弈推演树…" : "♟️ 启动 3 步博弈推演")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .disabled(situation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                ForEach(branches) { b in
                    branchCard(b)
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("博弈论 3 步预测树")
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

    private func branchCard(_ b: StrategyBranch) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(b.name)
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text("预期胜率 \(b.winRate)%")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color(hex: 0x07C160).opacity(0.15))
                    .foregroundStyle(Color(hex: 0x07C160))
                    .clipShape(Capsule())
            }

            stepRow(badge: "第1步 · 你发", text: b.move1, copyable: true)
            stepRow(badge: "第2步 · TA大概率回", text: b.opponentLikely, copyable: false)
            stepRow(badge: "第3步 · 反手杀招", text: b.move3Counter, copyable: true)

            Text("⚠️ 风险边界：\(b.riskNote)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(badge: String, text: String, copyable: Bool) -> some View {
        Button {
            guard copyable else { return }
            UIPasteboard.general.string = text
            AppHaptics.success()
            withAnimation { toast = "已复制「\(badge)」话术" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { withAnimation { toast = nil } }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(copyable ? Color.goutouAmber : .secondary)
                    Spacer()
                    if copyable {
                        Image(systemName: "doc.on.doc").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.goutouGroupedBg)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .disabled(!copyable)
    }

    @MainActor
    private func runGameTheoryTree() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            branches = [
                StrategyBranch(
                    name: "路径 A · 稳健守势（保框架）",
                    winRate: 82,
                    move1: "刚忙完一阵，你这两天怎么样呀",
                    opponentLikely: "「我也挺忙的哈哈」（概率 65%）",
                    move3Counter: "理解，那你先好好喘口气，周末有空再一起吃顿好的",
                    riskNote: "绝不追问为什么失联，保持松弛最高分"
                ),
                StrategyBranch(
                    name: "路径 B · 轻幽默拉扯（试探诚意）",
                    winRate: 76,
                    move1: "呦，失踪人口终于回归啦哈哈",
                    opponentLikely: "「哪有失踪，忙飞了嘛」（概率 70%）",
                    move3Counter: "行吧原谅你了，罚你这周请喝一杯咖啡补回来",
                    riskNote: "对方若情绪低落慎用调侃"
                ),
                StrategyBranch(
                    name: "路径 C · 清晰筛选（高效不内耗）",
                    winRate: 70,
                    move1: "这周刚好有空，周五晚或周日下午想约你见一面，你看方便不",
                    opponentLikely: "直接定时间（高诚意）或继续模糊（明确止损信号）",
                    move3Counter: "若继续模糊：没关系那咱们先不凑了，等你真有空再约",
                    riskNote: "直接看清对方诚意，绝不被长期吊着"
                )
            ]
            return
        }
        isThinking = true
        defer { isThinking = false }

        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: situation, multiBubbleEnabled: false)
        let system = """
        你是博弈论与亲密关系战略大师。针对用户局面推演 3 条截然不同的博弈路径（稳健守势 / 精准拉扯试探 / 高价值反客为主），每条推演 3 步。
        \(dnaBlock)
        只返回严格 JSON：
        {
          "branches": [
            {
              "name": "路径名称",
              "win_rate": 84,
              "move1": "第1步可直接发微信的话术",
              "opponent_likely": "对方最可能的反应与概率%",
              "move3_counter": "第3步顺势反手杀招话术",
              "risk_note": "20字内风控提醒"
            }
          ]
        }
        """
        let user = "局面：\(situation)\n目标：\(objective)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = dict["branches"] as? [[String: Any]] {
                branches = arr.map { item in
                    StrategyBranch(
                        name: (item["name"] as? String) ?? "战略路径",
                        winRate: min(99, max(30, (item["win_rate"] as? Int) ?? 75)),
                        move1: (item["move1"] as? String) ?? "",
                        opponentLikely: (item["opponent_likely"] as? String) ?? "",
                        move3Counter: (item["move3_counter"] as? String) ?? "",
                        riskNote: (item["risk_note"] as? String) ?? ""
                    )
                }
                AppHaptics.success()
            }
        } catch {
            withAnimation { toast = "推演失败：\(error.localizedDescription)" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { withAnimation { toast = nil } }
        }
    }
}
