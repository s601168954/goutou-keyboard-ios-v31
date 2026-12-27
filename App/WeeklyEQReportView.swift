import SwiftUI

/// 每周情商成长战报与 6 维能力复盘（v4.0.5，纯端侧实时汇总）：
struct WeeklyEQReportView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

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
