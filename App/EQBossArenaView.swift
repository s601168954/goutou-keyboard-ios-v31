import SwiftUI

/// 高难社交 Boss 实战闯关道场（v4.0.5）：
/// 8 大地狱级真实聊天 Boss，和 AI 实时过招，打赢 Boss 解锁高情商段位！
struct EQBossArenaView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    struct BossSpec: Identifiable {
        let id: String
        let level: String
        let name: String
        let opening: String
        let persona: String
        let winGoal: String
    }

    struct ArenaMsg: Identifiable {
        let id = UUID()
        let isUser: Bool
        let text: String
        let scoreDelta: Int?
        let tip: String?
    }

    private static let bosses: [BossSpec] = [
        BossSpec(
            id: "icequeen", level: "Lv.1", name: "❄️ 已读乱回冰山高冷",
            opening: "哦，刚看到",
            persona: "回复极其简短高冷、最讨厌跪舔查户口和油腻土味情话，但吃松弛幽默和真诚反差。",
            winGoal: "不卑微不追问，3 轮内让 TA 主动多回超过 15 个字！"
        ),
        BossSpec(
            id: "teaseplayer", level: "Lv.2", name: "🦊 忽冷忽热钓系玩家",
            opening: "哈哈你人挺好的，不过我最近真的太忙了改天再约嘛",
            persona: "习惯给画饼发好人卡吊着备胎，遇上边界清晰、不吃画饼、有自己节奏的人反而会高看一眼。",
            winGoal: "识破画饼，体面收回主动权，让 TA 反过来认真约你！"
        ),
        BossSpec(
            id: "angrypartner", level: "Lv.3", name: "🔥 突然翻旧账生气的对象",
            opening: "你总是这样，上次纪念日也是，我真觉得你根本不在乎我",
            persona: "当下情绪上头委屈，讲大道理会炸，先接住情绪再温柔表态会立刻软化。",
            winGoal: "3 轮内把愤怒值降下来，让 TA 主动说出真实诉求！"
        ),
        BossSpec(
            id: "shadycolleague", level: "Lv.4", name: "🐍 职场甩锅阴阳怪气同事",
            opening: "哎呀这个锅我可背不动，当初方案不是你拍板说没问题的嘛[微笑]",
            persona: "擅长在公司群里含沙射影甩锅，面对冷静拿事实和清晰边界反击的人立刻怂。",
            winGoal: "不带脏字体面反杀，既洗清责任又不显得情绪失控！"
        ),
        BossSpec(
            id: "auntie", level: "Lv.5", name: "🧧 过年狂催婚七大姑",
            opening: "都多大年纪了还不找对象？隔壁王阿姨儿子年薪五十万都在相亲呢",
            persona: "打着为你好旗号狂问隐私和收入，怼太狠会闹僵，笑着四两拨千斤转移话题最有效。",
            winGoal: "微笑端水护住隐私，顺手把球优雅踢回给阿姨！"
        ),
        BossSpec(
            id: "bossclient", level: "Lv.6", name: "💼 疯狂白嫖压价甲方",
            opening: "咱们长期合作嘛，这次预算砍一半、需求再加三个模块，后天上线没问题吧？",
            persona: "爱画大饼白嫖免费加需求，尊重专业底线清晰、给选项报价的乙方。",
            winGoal: "守住价格与排期底线，同时让甲方觉得你极专业！"
        ),
    ]

    @State private var selectedBossID = "icequeen"
    @State private var messages: [ArenaMsg] = []
    @State private var draft = ""
    @State private var favorScore = 40
    @State private var isFighting = false

    private var boss: BossSpec {
        Self.bosses.first(where: { $0.id == selectedBossID }) ?? Self.bosses[0]
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.bosses) { b in
                            Button {
                                AppHaptics.light()
                                selectedBossID = b.id
                                resetArena()
                            } label: {
                                Text("\(b.level) \(b.name)")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(b.id == selectedBossID ? Color.goutouAmber : Color.goutouCard)
                                    .foregroundStyle(b.id == selectedBossID ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                HStack {
                    Text("🎯 通关目标：\(boss.winGoal)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(favorScore >= 80 ? "🏆 通关!" : "攻略度 \(favorScore)/100")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(favorScore >= 80 ? Color(hex: 0x07C160) : Color.goutouAmber)
                }
                ProgressView(value: Double(favorScore) / 100.0)
                    .tint(favorScore >= 80 ? Color(hex: 0x07C160) : Color.goutouAmber)
            }
            .padding(12)
            .background(Color.goutouGroupedBg)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(messages) { msg in
                        VStack(alignment: msg.isUser ? .trailing : .leading, spacing: 4) {
                            HStack {
                                if msg.isUser { Spacer(minLength: 48) }
                                Text(msg.text)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(msg.isUser ? Color(hex: 0x07C160) : Color.goutouCard)
                                    .foregroundStyle(msg.isUser ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                if !msg.isUser { Spacer(minLength: 48) }
                            }
                            if let tip = msg.tip, !tip.isEmpty {
                                let deltaText = (msg.scoreDelta ?? 0) >= 0 ? "+\(msg.scoreDelta ?? 0)" : "\(msg.scoreDelta ?? 0)"
                                Text("⚔️ 军师评判（\(deltaText)分）：\(tip)")
                                    .font(.caption2)
                                    .foregroundStyle(Color.goutouAmber)
                                    .padding(8)
                                    .background(Color.goutouAmber.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(Color.goutouGroupedBg)

            HStack(spacing: 8) {
                TextField("输入你的接招话术…", text: $draft)
                    .padding(10)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    Task { await fightTurn() }
                } label: {
                    if isFighting {
                        ProgressView().tint(.white).padding(.horizontal, 14).padding(.vertical, 10)
                    } else {
                        Text("出招")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
                .background(Color.goutouAmber)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isFighting)
            }
            .padding(12)
            .background(.ultraThinMaterial)
        }
        .navigationTitle("高难 Boss 实战道场")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if messages.isEmpty { resetArena() }
        }
    }

    private func resetArena() {
        favorScore = 40
        messages = [ArenaMsg(isUser: false, text: boss.opening, scoreDelta: nil, tip: nil)]
    }

    @MainActor
    private func fightTurn() async {
        let userMove = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userMove.isEmpty else { return }
        draft = ""
        messages.append(ArenaMsg(isUser: true, text: userMove, scoreDelta: nil, tip: nil))

        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            let guardReport = GoutouPreSendGuard.inspect(draft: userMove)
            let delta = guardReport.safetyScore >= 80 ? 15 : -8
            favorScore = min(100, max(0, favorScore + delta))
            messages.append(ArenaMsg(
                isUser: false,
                text: delta > 0 ? "行吧，你这句说得还算有点意思。" : "嗯……感觉有点尴尬。",
                scoreDelta: delta,
                tip: guardReport.headline + "（配置 AI 接口后解锁完整 Boss 自由过招）"
            ))
            return
        }

        isFighting = true
        defer { isFighting = false }
        let history = messages.suffix(6).map { ($0.isUser ? "玩家：" : "Boss：") + $0.text }.joined(separator: "\n")
        let system = """
        你扮演高难聊天 Boss「\(boss.name)」（人设：\(boss.persona)），同时作为严苛的狗头军师裁判打分。
        根据玩家刚发的这句，只返回严格 JSON：
        {
          "boss_reply": "符合 Boss 人设的真实微信接招回复（≤35字）",
          "score_delta": 12,
          "tip": "25字以内犀利点评玩家这招的松弛度/边界感/加分或翻车点"
        }
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: history)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let reply = (dict["boss_reply"] as? String) ?? "有点意思。"
                let delta = min(25, max(-25, (dict["score_delta"] as? Int) ?? 5))
                let tip = (dict["tip"] as? String) ?? "节奏稳健"
                withAnimation {
                    favorScore = min(100, max(0, favorScore + delta))
                    messages.append(ArenaMsg(isUser: false, text: reply, scoreDelta: delta, tip: tip))
                }
                AppHaptics.light()
            }
        } catch {}
    }
}
