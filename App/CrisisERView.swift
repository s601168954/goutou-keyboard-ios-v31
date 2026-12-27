import SwiftUI
import UIKit

/// 关系危机 72 小时急救中心（v4.0.5）：
/// 遇到刚吵大架 / 已读不回 24h / 疑似变心冷淡 / 说错话社死 / 怀疑被养鱼 / 分手挽回评估，
/// 立刻启动「30秒情绪止血 → 0-2h/2-24h/24-72h 分时段 SOP → AI 急救三步话术」！
struct CrisisERView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    struct CrisisCase: Identifiable {
        let id: String
        let icon: String
        let title: String
        let stopBleeding: String
        let phase0to2h: String
        let phase2to24h: String
        let phase24to72h: String
        let emergencyLines: [String]
    }

    private static let cases: [CrisisCase] = [
        CrisisCase(
            id: "fight",
            icon: "flame.fill",
            title: "💥 刚吵完大架 / 冷战",
            stopBleeding: "立刻放下手机深呼吸 3 次！情绪上头时发出去的小作文 95% 都会把小矛盾炸成死局。",
            phase0to2h: "绝对禁忌：绝不连环发语音、绝不翻旧账、绝不发「算了分手吧」试探底线。",
            phase2to24h: "降温破冰窗口：发一条≤30字、先认可感受再给冷静空间的体面停火消息。",
            phase24to72h: "理性修复：约定面对面或语音把核心期待对齐，一次只解决眼前这一件事。",
            emergencyLines: [
                "刚刚我语气也有点急，不想在情绪上头的时候伤到你，咱们都先缓一会儿再好好聊",
                "我知道你现在肯定挺委屈的，这件事我想解决掉而不是赢过你，等你心情好点告诉我",
                "先停火十分钟好不好，我在意的是你，不是非要争出谁对谁错"
            ]
        ),
        CrisisCase(
            id: "ghosted",
            icon: "clock.badge.exclamationmark",
            title: "💬 已读不回超 24 小时",
            stopBleeding: "对方没回≠你不够好，可能真忙、可能在逃避、也可能降温。此刻连环发「在吗？」直接判死刑！",
            phase0to2h: "绝对禁忌：禁止质问「为什么不回我」、禁止发伤感朋友圈阴阳怪气。",
            phase2to24h: "彻底断联 24 小时，把注意力拉回你自己的工作、健身和社交。",
            phase24to72h: "若 48 小时后仍想体面确认一次，发一条极低压力、不带任何埋怨的轻盈话题；若仍无回应果断止损。",
            emergencyLines: [
                "感觉你这两天忙飞了，先不打扰你节奏，忙完冒个泡就行",
                "（48小时后破冰）刚路过一家挺有意思的店突然想到你，最近还顺利不？",
                "（彻底止损）感觉咱们最近节奏不太对得上，那我就先不打扰啦，祝好"
            ]
        ),
        CrisisCase(
            id: "awkward",
            icon: "bolt.slash.fill",
            title: "😰 说错话瞬间冷场社死",
            stopBleeding: "越疯狂解释越尴尬！大大方方自嘲认领，反而显得情商极高、内心强大。",
            phase0to2h: "绝对禁忌：不要发 200 字长篇辩解「我真不是那个意思」。",
            phase2to24h: "1 句轻自嘲 + 立刻给个真诚补救或自然切新话题。",
            phase24to72h: "正常相处，绝不再反复提起那句尴尬的话。",
            emergencyLines: [
                "哈哈撤回不及了，刚才那句说得像个直男AI，我自罚一杯咖啡",
                "嘴比脑子快了一秒，我的本意其实是想夸你来着哈哈",
                "行，刚才那段掐掉重播，今天过得咋样？"
            ]
        ),
        CrisisCase(
            id: "cooling",
            icon: "snowflake",
            title: "🧊 突然冷淡 / 疑似变心",
            stopBleeding: "人越想抓紧流沙，流得越快。此刻唯一正确的动作是「同步减投、回撤框架」。",
            phase0to2h: "立刻把你的字数和回复频率降到与对方持平或略低于对方。",
            phase2to24h: "观察对方是否主动回流；用关系心电图复盘过去 7 天投入天平。",
            phase24to72h: "若持续敷衍超过一周，体面表达边界并把精力转投到更值得的人身上。",
            emergencyLines: [
                "感觉你最近状态挺累的，先好好给自己充个电，不用勉强回我",
                "好呀，那你也早点休息，我也去忙自己的事咯",
                "我觉得感情讲究双向奔赴，如果你最近需要空间可以直接跟我说"
            ]
        ),
    ]

    @State private var selectedID = "fight"
    @State private var detailContext = ""
    @State private var isGenerating = false
    @State private var aiLines: [String] = []
    @State private var toast: String?

    private var activeCase: CrisisCase {
        Self.cases.first(where: { $0.id == selectedID }) ?? Self.cases[0]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.cases) { c in
                            let active = (c.id == selectedID)
                            Button {
                                AppHaptics.light()
                                selectedID = c.id
                                aiLines = []
                            } label: {
                                Text(c.title)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(active ? Color.red : Color.goutouCard)
                                    .foregroundStyle(active ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                // 30 秒情绪止血卡
                VStack(alignment: .leading, spacing: 6) {
                    Text("🩸 第 0 步 · 30 秒情绪止血")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.red)
                    Text(activeCase.stopBleeding)
                        .font(.subheadline.weight(.medium))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // 72 小时分时段行动时间轴
                VStack(alignment: .leading, spacing: 10) {
                    Text("⏱ 72 小时标准急救时间轴")
                        .font(.subheadline.weight(.bold))
                    phaseRow("0～2 小时", activeCase.phase0to2h, .red)
                    phaseRow("2～24 小时", activeCase.phase2to24h, Color.goutouAmber)
                    phaseRow("24～72 小时", activeCase.phase24to72h, Color(hex: 0x07C160))
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // 定制急救话术
                VStack(alignment: .leading, spacing: 10) {
                    Text("💊 急救话术（点击复制）")
                        .font(.subheadline.weight(.bold))

                    ForEach(aiLines.isEmpty ? activeCase.emergencyLines : aiLines, id: \.self) { line in
                        Button {
                            UIPasteboard.general.string = line
                            AppHaptics.success()
                            withAnimation { toast = "已复制急救话术" }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { withAnimation { toast = nil } }
                        } label: {
                            HStack {
                                Text(line)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(11)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }

                    TextField("补充具体经过（可选），让 AI 按你的 Tone DNA 定制专属急救包", text: $detailContext)
                        .padding(10)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        Task { await generateCustomER() }
                    } label: {
                        HStack(spacing: 6) {
                            if isGenerating { ProgressView().tint(.white) }
                            Text(isGenerating ? "正在定制专属急救话术…" : "🚑 AI 定制本次危机专属急救话术")
                                .font(.caption.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.red)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(detailContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("关系危机 72h 急救中心")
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

    private func phaseRow(_ tag: String, _ detail: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(tag)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(color)
                .clipShape(Capsule())
            Text(detail)
                .font(.caption)
                .foregroundStyle(.primary)
        }
    }

    @MainActor
    private func generateCustomER() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else { return }
        isGenerating = true
        defer { isGenerating = false }
        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: detailContext, multiBubbleEnabled: false)
        let system = """
        你是关系危机急救专家（遵循 goutoujunshi 反内耗、先降温护边界原则）。
        危机类型：\(activeCase.title)
        \(dnaBlock)
        针对用户具体经过，生成 3 条克制体面、能立刻止血并留住回旋余地的微信急救消息。
        只返回严格 JSON：{"replies": ["话术1", "话术2", "话术3"]}
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: detailContext)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = dict["replies"] as? [String] {
                aiLines = arr
                AppHaptics.success()
            }
        } catch {}
    }
}
