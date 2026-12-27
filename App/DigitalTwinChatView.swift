import SwiftUI
import UIKit

/// AI 数字分身沙盘（v4.0.3 独创黑科技）：
/// 直接读取本地人物档案（TA 的长期记忆 + 历史聊天记录 + MBTI + 关系阶段）1:1 克隆出「TA 的数字分身」。
/// 发关键消息（表白 / 约见面 / 吵架修复 / 设边界）前，先跟分身试聊 3 轮：
/// - 实时跳动「💓 心动值」与「🛡️ 防御值」双仪表盘；
/// - 狗头军师场边实时点评这句哪里加分、哪里踩雷，并给更强替代句；
/// - 预演通关后，一键复制神句去微信真发，实现「未战先胜、零翻车实战」！
struct DigitalTwinChatView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    struct TwinTurn: Identifiable {
        let id = UUID()
        let isUser: Bool
        let text: String
        let coachNote: String?
        let betterLine: String?
    }

    @State private var selectedPersonID: UUID?
    @State private var customGoal = "想自然约 TA 这周末出来见面"
    @State private var turns: [TwinTurn] = []
    @State private var draft = ""
    @State private var attractionScore = 55
    @State private var defenseScore = 30
    @State private var isSimulating = false
    @State private var toast: String?

    private var person: VaultPerson? {
        if let id = selectedPersonID, let p = vault.people.first(where: { $0.id == id }) { return p }
        return vault.activePerson ?? vault.people.first
    }

    private let quickGoals = [
        "想自然约 TA 这周末出来见面",
        "吵架冷战后体面破冰修复",
        "关系暧昧想试探进一步升级",
        "对方突然冷淡想高价值挽回节奏",
        "委婉拒绝对方又不伤和气"
    ]

    var body: some View {
        VStack(spacing: 0) {
            // 顶部：克隆对象 + 实时心动/防御双仪表盘
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vault.people) { p in
                            let active = (p.id == person?.id)
                            Button {
                                AppHaptics.light()
                                selectedPersonID = p.id
                                resetSimulation()
                            } label: {
                                Text("🪞 克隆「\(p.name)」")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(active ? Color.goutouAmber : Color.goutouCard)
                                    .foregroundStyle(active ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                HStack(spacing: 12) {
                    meterPill(title: "💓 心动值", value: attractionScore, color: Color(hex: 0xEC4899))
                    meterPill(title: "🛡️ 防御值", value: defenseScore, color: defenseScore >= 60 ? .red : .blue)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickGoals, id: \.self) { g in
                            Button {
                                customGoal = g
                            } label: {
                                Text(g)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(customGoal == g ? Color.accentColor.opacity(0.16) : Color.goutouCard)
                                    .foregroundStyle(customGoal == g ? Color.accentColor : .secondary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.goutouGroupedBg)

            ScrollView {
                VStack(spacing: 12) {
                    if turns.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "person.2.wave.2.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(Color.goutouAmber)
                            Text("已按「\(person?.name ?? "对方")」的 \(person?.activeMemories.count ?? 0) 条记忆克隆数字分身")
                                .font(.subheadline.weight(.bold))
                            Text("先在这里试发一句你打算发给 TA 的话，看看分身最可能怎么回、会不会拉高防御值，预演通关再去微信真发！")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                    } else {
                        ForEach(turns) { turn in
                            VStack(alignment: turn.isUser ? .trailing : .leading, spacing: 6) {
                                HStack {
                                    if turn.isUser { Spacer(minLength: 44) }
                                    Text(turn.text)
                                        .font(.subheadline)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(turn.isUser ? Color(hex: 0x07C160) : Color.goutouCard)
                                        .foregroundStyle(turn.isUser ? .white : .primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    if !turn.isUser { Spacer(minLength: 44) }
                                }

                                if let coach = turn.coachNote, !coach.isEmpty {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("🐶 军师场边复盘：\(coach)")
                                            .font(.caption)
                                            .foregroundStyle(Color.goutouAmber)
                                        if let better = turn.betterLine, !better.isEmpty {
                                            Button {
                                                UIPasteboard.general.string = better
                                                AppHaptics.success()
                                                showToast("已复制通关神句，去微信直接发")
                                            } label: {
                                                HStack {
                                                    Text("✨ 更优通关句：\(better)")
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                        .multilineTextAlignment(.leading)
                                                    Spacer()
                                                    Image(systemName: "doc.on.doc")
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                                .padding(8)
                                                .background(Color.goutouCard)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            }
                                        }
                                    }
                                    .padding(10)
                                    .background(Color.goutouAmber.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(Color.goutouGroupedBg)

            // 底部试发输入栏
            HStack(spacing: 8) {
                TextField("输入你想试发给「\(person?.name ?? "TA")」的话…", text: $draft)
                    .padding(10)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    Task { await sendSimulationTurn() }
                } label: {
                    if isSimulating {
                        ProgressView().tint(.white).padding(.horizontal, 14).padding(.vertical, 10)
                    } else {
                        Text("试发")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
                .background(Color.goutouAmber)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSimulating)
            }
            .padding(12)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("AI 数字分身沙盘")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("重置") { resetSimulation() }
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
                    .padding(.bottom, 68)
            }
        }
    }

    private func meterPill(title: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption2.weight(.semibold))
                Spacer()
                Text("\(value)").font(.caption.weight(.bold)).foregroundStyle(color)
            }
            ProgressView(value: Double(min(100, max(0, value))) / 100.0)
                .tint(color)
        }
        .padding(8)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func resetSimulation() {
        turns = []
        attractionScore = 55
        defenseScore = 30
    }

    @MainActor
    private func sendSimulationTurn() async {
        let userText = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userText.isEmpty else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            showToast("请先在「设置 -> AI 模型接口」配置模型")
            return
        }

        draft = ""
        turns.append(TwinTurn(isUser: true, text: userText, coachNote: nil, betterLine: nil))
        isSimulating = true
        defer { isSimulating = false }

        let pName = person?.name ?? "对方"
        let pRel = person?.relationship.rawValue ?? "暧昧"
        let pMems = (person?.activeMemories.prefix(12).map { "- \($0.content)" } ?? []).joined(separator: "\n")
        let recentSamples = (person?.sessions.first?.messages.filter { $0.role == .other }.prefix(6).map { "「\($0.text)」" } ?? []).joined(separator: "、")
        let history = turns.suffix(6).map { ($0.isUser ? "用户：" : "\(pName)：") + $0.text }.joined(separator: "\n")

        let system = """
        你现在同时扮演两个角色：
        1. 「\(pName)」的 1:1 真实数字分身（关系：\(pRel)，对方 MBTI：\(vault.keyboardPrefs.activeTargetMBTI)）。你必须严格按 TA 的已知记忆与历史说话语气做最真实的微信反应，绝不无脑迎合！
        2. 「狗头军师」场边教练，客观评估用户刚刚这句对心动值/防御值的真实影响，并给出一句更高级的替代通关句（结合用户 Tone DNA）。
        【关于 \(pName) 的本地记忆】：\(pMems.isEmpty ? "暂无" : pMems)
        【\(pName) 历史真实原话参考】：\(recentSamples.isEmpty ? "无" : recentSamples)
        【本次沙盘演练目标】：\(customGoal)
        \(vault.toneDNA.promptInjectionBlock(forContext: userText, multiBubbleEnabled: false))

        只返回严格 JSON：
        {
          "twin_reply": "分身最真实的一句微信回复",
          "attraction_delta": 5,
          "defense_delta": -5,
          "coach_note": "30字以内犀利场边点评（指出加分点或踩雷点）",
          "better_line": "一句更稳更高级、零AI味的通关替代句"
        }
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: history)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let twinReply = (dict["twin_reply"] as? String) ?? "嗯嗯看到啦"
                let aDelta = (dict["attraction_delta"] as? Int) ?? 0
                let dDelta = (dict["defense_delta"] as? Int) ?? 0
                let coach = dict["coach_note"] as? String
                let better = dict["better_line"] as? String

                withAnimation(.spring()) {
                    attractionScore = min(100, max(0, attractionScore + aDelta))
                    defenseScore = min(100, max(0, defenseScore + dDelta))
                    turns.append(TwinTurn(isUser: false, text: twinReply, coachNote: coach, betterLine: better))
                }
                AppHaptics.light()
            }
        } catch {
            showToast("沙盘模拟失败：\(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toast = nil }
        }
    }
}
