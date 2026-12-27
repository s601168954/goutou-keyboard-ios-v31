import SwiftUI
import UIKit

/// 双人关系心电图 & 量化投入天平视图（v4.0.3）：
/// 可视化展示字数投入比、主动提问比、关系温度 K 线、段位判决与自动注入键盘的投入校准指令。
struct RelationshipECGView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedPersonID: UUID?
    @State private var xrayInput = ""
    @State private var xrayReport: GoutouXRayReport?
    @State private var toast: String?

    private var currentPerson: VaultPerson? {
        if let id = selectedPersonID, let p = vault.people.first(where: { $0.id == id }) {
            return p
        }
        return vault.activePerson ?? vault.people.first
    }

    private var report: GoutouRelationshipECGReport {
        guard let person = currentPerson else {
            return GoutouRelationshipECG.analyze(personName: "默认联系人", sessions: [])
        }
        let mapped = person.sessions.map { ($0.createdAt, $0.warmthScore, $0.messages) }
        return GoutouRelationshipECG.analyze(personName: person.name, sessions: mapped)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 联系人横向切换
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vault.people) { p in
                            let active = (p.id == currentPerson?.id)
                            Button {
                                AppHaptics.light()
                                selectedPersonID = p.id
                            } label: {
                                Text(p.name)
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

                // 1. 段位判决 & 投入天平卡片
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(report.stageBadge)
                            .font(.headline.weight(.bold))
                        Spacer()
                        Text("温度 \(report.latestWarmth)°")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.goutouAmber)
                    }

                    Text(report.balanceVerdict)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    // 双人字数投入天平条
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("我投入 \(Int((report.myCharRatio * 100).rounded()))% (\(report.myChars)字)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(report.myCharRatio > 0.65 ? .red : Color(hex: 0x07C160))
                            Spacer()
                            Text("TA投入 \(100 - Int((report.myCharRatio * 100).rounded()))% (\(report.otherChars)字)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.blue)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.blue.opacity(0.25))
                                Capsule()
                                    .fill(report.myCharRatio > 0.65 ? Color.red : Color(hex: 0x07C160))
                                    .frame(width: max(12, geo.size.width * CGFloat(report.myCharRatio)))
                            }
                        }
                        .frame(height: 10)
                    }

                    HStack(spacing: 10) {
                        metricBox("采样消息", "\(report.totalMessages) 条")
                        metricBox("我主动提问", "\(report.myQuestionCount) 次")
                        metricBox("TA主动提问", "\(report.otherQuestionCount) 次")
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                // 2. 关系温度心电 K 线图
                VStack(alignment: .leading, spacing: 10) {
                    Text("📈 关系温度心电 K 线")
                        .font(.subheadline.weight(.bold))

                    if report.points.isEmpty {
                        Text("目前暂无历史会话点位，使用一次识屏分析后会自动绘出关系温度心电曲线。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 16)
                    } else {
                        ECGLineChartView(points: report.points)
                            .frame(height: 140)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                // 3. 反向读心 · 话术 X 光照妖镜
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("🔍 话术 X 光照妖镜（反画饼 / 反养鱼 / 反 PUA）")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button("粘贴") {
                            if let clip = UIPasteboard.general.string {
                                xrayInput = clip
                                xrayReport = GoutouSubtextXRay.inspect(clip)
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }

                    TextField("粘一句对方说的让你纠结/别扭的话（如：等我忙完一定陪你）", text: $xrayInput, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(10)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        AppHaptics.medium()
                        xrayReport = GoutouSubtextXRay.inspect(xrayInput)
                    } label: {
                        Text("⚡ 1 毫秒 X 光透视潜台词")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.goutouAmber)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(xrayInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let xr = xrayReport {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(xr.verdictBadge) · \(xr.tacticName)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(xr.riskLevel >= 3 ? .red : (xr.riskLevel == 2 ? Color.goutouAmber : Color(hex: 0x07C160)))
                            Text("表面意思：\(xr.surfaceMeaning)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("真实潜台词：\(xr.realSubtext)")
                                .font(.subheadline.weight(.medium))

                            if !xr.counterReplies.isEmpty {
                                Divider()
                                Text("体面反制 / 夺回主动权回复（点击复制）：")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                                ForEach(xr.counterReplies, id: \.self) { reply in
                                    Button {
                                        UIPasteboard.general.string = reply
                                        AppHaptics.success()
                                        showToast("已复制反制神句")
                                    } label: {
                                        Text(reply)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(9)
                                            .background(Color.goutouGroupedBg)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(Color.goutouGroupedBg.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("关系心电图 & 照妖镜")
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

    private func metricBox(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.weight(.bold))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.goutouGroupedBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func showToast(_ msg: String) {
        withAnimation { toast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { toast = nil }
        }
    }
}

private struct ECGLineChartView: View {
    let points: [GoutouECGPoint]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height - 22
            let stepX: CGFloat = points.count > 1 ? w / CGFloat(points.count - 1) : w / 2

            ZStack(alignment: .topLeading) {
                Path { path in
                    for (idx, pt) in points.enumerated() {
                        let x = points.count > 1 ? CGFloat(idx) * stepX : w / 2
                        let y = h * (1.0 - CGFloat(min(100, max(0, pt.warmth))) / 100.0)
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.goutouAmber, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                    let x = points.count > 1 ? CGFloat(idx) * stepX : w / 2
                    let y = h * (1.0 - CGFloat(min(100, max(0, pt.warmth))) / 100.0)
                    Circle()
                        .fill(Color.goutouAmber)
                        .frame(width: 8, height: 8)
                        .position(x: x, y: y)
                    Text("\(pt.warmth)°")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .position(x: x, y: max(10, y - 12))
                    Text(pt.label)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .position(x: x, y: h + 12)
                }
            }
        }
    }
}
