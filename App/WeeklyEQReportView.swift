import SwiftUI

/// 每周情商成长战报与 6 维能力复盘（v4.0.5，纯端侧实时汇总）：
struct WeeklyEQReportView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var isGeneratingReview = false
    @State private var aiCoachReview = ""

    private var avgWarmth: Int {
        guard !vault.people.isEmpty else { return 70 }
        let sum = vault.people.reduce(0) { $0 + $1.latestWarmthScore }
        return sum / vault.people.count
    }

    private var eqDimensions: [(name: String, score: Int, color: Color)] {
        let dnaBonus = min(20, vault.toneDNA.sampleCount / 5)
        let memBonus = min(18, vault.totalMemoryCount * 2)
        let assistBonus = min(15, vault.totalAssistCount * 2)
        return [
            ("松弛去AI味", min(98, 68 + dnaBonus), Color(hex: 0x07C160)),
            ("记忆精细度", min(98, 62 + memBonus), Color.goutouAmber),
            ("边界护城河", min(96, 74 + assistBonus / 2), Color(hex: 0x6366F1)),
            ("共情托底力", min(97, 72 + assistBonus), Color(hex: 0xEC4899)),
            ("主动推进力", min(95, 66 + avgWarmth / 5), Color(hex: 0x0EA5E9)),
            ("反套路清醒值", min(99, 78 + vault.customSkills.filter(\.isEnabled).count * 2), Color.purple),
        ]
    }

    private var overallScore: Int {
        let sum = eqDimensions.reduce(0) { $0 + $1.score }
        return sum / max(1, eqDimensions.count)
    }

    private var rankTitle: String {
        switch overallScore {
        case 90...: return "🏆 地表最强情商军师"
        case 82..<90: return "💎 钻石松弛段位"
        case 74..<82: return "🔥 黄金稳健控场"
        default: return "🌱 进阶成长中"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 战报 Hero 卡
                VStack(spacing: 10) {
                    Text(rankTitle)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.goutouAmber.opacity(0.18))
                        .foregroundStyle(Color.goutouAmber)
                        .clipShape(Capsule())

                    Text("\(overallScore)")
                        .font(.system(size: 54, weight: .black, design: .rounded))
                    Text("综合情商战斗力指数（基于本地真实数据实时计算）")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        miniPill("联系人", "\(vault.people.count)")
                        miniPill("沉淀记忆", "\(vault.totalMemoryCount)")
                        miniPill("口癖语料", "\(vault.toneDNA.sampleCount)")
                        miniPill("助聊次数", "\(vault.totalAssistCount)")
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                // 6 维能力柱状条
                VStack(alignment: .leading, spacing: 12) {
                    Text("📊 六维社交能力雷达")
                        .font(.subheadline.weight(.bold))
                    ForEach(eqDimensions, id: \.name) { dim in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(dim.name).font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(dim.score) 分").font(.caption.weight(.bold)).foregroundStyle(dim.color)
                            }
                            ProgressView(value: Double(dim.score) / 100.0)
                                .tint(dim.color)
                        }
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                // 联系人温度榜
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("🧠 大模型专属情商教练周评")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button {
                            Task { await generateCoachReview() }
                        } label: {
                            HStack(spacing: 4) {
                                if isGeneratingReview { ProgressView().scaleEffect(0.75) }
                                Text(isGeneratingReview ? "生成中…" : (aiCoachReview.isEmpty ? "生成深度点评" : "重新生成"))
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0x07C160))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                        .disabled(isGeneratingReview)
                    }
                    if aiCoachReview.isEmpty {
                        Text("结合你的联系人温度、记忆精细度与 Tone DNA 风格，让大模型为你写一份犀利且可执行的一周复盘与下周破局建议。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(aiCoachReview)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineSpacing(3)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    Text("🌡️ 关系温度排行")
                        .font(.subheadline.weight(.bold))
                    ForEach(vault.people.sorted { $0.latestWarmthScore > $1.latestWarmthScore }) { p in
                        HStack {
                            Text(p.name).font(.subheadline.weight(.semibold))
                            Text(p.relationship.rawValue)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.goutouGroupedBg)
                                .clipShape(Capsule())
                            Spacer()
                            Text("\(p.activeMemories.count) 条记忆")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("\(p.latestWarmthScore)°")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.goutouAmber)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("每周情商战报")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if aiCoachReview.isEmpty, let cfg = GoutouConfig.load(), cfg.isReady {
                Task { await generateCoachReview() }
            }
        }
    }

    @MainActor
    private func generateCoachReview() async {
        guard !isGeneratingReview else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            aiCoachReview = "请先在「设置 -> AI 模型接口」配置模型即可开启大模型专属周报点评。"
            return
        }
        isGeneratingReview = true
        defer { isGeneratingReview = false }
        let peopleSummary = vault.people.prefix(6).map { "\($0.name)(\($0.relationship.rawValue),温度\($0.latestWarmthScore)°,记忆\($0.activeMemories.count)条)" }.joined(separator: "；")
        let dims = eqDimensions.map { "\($0.name):\($0.score)分" }.joined(separator: "、")
        let system = "你是顶尖情商私人教练。根据用户的真实社交战报数据，用约 140 字写一段犀利温暖的周度复盘：先肯定最大优势，再点出 1 个最该补齐的短板，最后给 2 条下周立刻可执行的动作（纯中文自然分段，不要 Markdown 星号）。"
        let user = "综合分：\(overallScore)（\(rankTitle)）\n六维：\(dims)\n口癖语料：\(vault.toneDNA.sampleCount)句（\(vault.toneDNA.personaSummary)）\n联系人：\(peopleSummary)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            aiCoachReview = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            aiCoachReview = "周评生成失败：\(error.localizedDescription)"
        }
    }

    private func miniPill(_ label: String, _ val: String) -> some View {
        VStack(spacing: 2) {
            Text(val).font(.subheadline.weight(.bold))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.goutouGroupedBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
