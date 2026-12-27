import SwiftUI
import UIKit

/// 双人关系心电图 & 量化投入天平视图（v4.0.3）：
/// 可视化展示字数投入比、主动提问比、关系温度 K 线、段位判决与自动注入键盘的投入校准指令。
struct RelationshipECGView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var selectedPersonID: UUID?
    @State private var xrayInput = ""
    @State private var xrayReport: GoutouXRayReport?
    @State private var isAnalyzingXRay = false
    @State private var xrayIsLLM = false
    @State private var aiECGInsight = ""
    @State private var isAnalyzingECG = false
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

                    Button {
                        Task { await runLLMECGDiagnosis() }
                    } label: {
                        HStack(spacing: 6) {
                            if isAnalyzingECG { ProgressView().tint(.white) }
                            Text(isAnalyzingECG ? "大模型正在深度复盘关系走势…" : "🧠 大模型深度复盘当前关系与投入天平")
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(hex: 0x6366F1))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isAnalyzingECG)

                    if !aiECGInsight.isEmpty {
                        Text(aiECGInsight)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                        Task { await runLLMXRay() }
                    } label: {
                        HStack(spacing: 6) {
                            if isAnalyzingXRay { ProgressView().tint(.white) }
                            Text(isAnalyzingXRay ? "大模型正在深度拆解潜台词…" : "🧠 大模型深度 X 光透视潜台词")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(xrayInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzingXRay)

                    if let xr = xrayReport {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("\(xr.verdictBadge) · \(xr.tacticName)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(xr.riskLevel >= 3 ? .red : (xr.riskLevel == 2 ? Color.goutouAmber : Color(hex: 0x07C160)))
                                Spacer()
                                Text(xrayIsLLM ? "🧠 大模型分析" : "⚡ 离线快检")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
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

    @MainActor
    private func runLLMXRay() async {
        let input = xrayInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        // 先立即给出离线快检结果，再优先由大模型深度覆盖思考！
        xrayReport = GoutouSubtextXRay.inspect(input)
        xrayIsLLM = false

        guard let cfg = GoutouConfig.load(), cfg.isReady else { return }
        isAnalyzingXRay = true
        defer { isAnalyzingXRay = false }

        let personCtx = currentPerson.map { p in
            let mems = p.activeMemories.prefix(8).map(\.content).joined(separator: "；")
            return "对方：\(p.name)（\(p.relationship.rawValue)，当前温度\(p.latestWarmthScore)°，我方字数投入比\(Int((report.myCharRatio * 100).rounded()))%），已知记忆：\(mems.isEmpty ? "暂无" : mems)"
        } ?? "对方：普通聊天对象"
        let dnaPrompt = vault.toneDNA.promptInjectionBlock(forContext: input, multiBubbleEnabled: false)

        let system = """
        你是顶级反操控与亲密关系潜台词透视专家。请深度剖析对方发的这句话背后隐藏的真实动机、是否有画饼/养鱼/推责/情绪勒索/真诚好感，并给出 3 条极具松弛感、不卑不亢且贴合用户口癖的反制/接招微信回复。
        \(dnaPrompt)
        严格只输出 JSON：
        {
          "risk_level": 0到3的整数(0安全绿旗,1观望,2警惕画饼/推拉,3高危红旗/PUA),
          "verdict_badge": "如🔴高危画饼/🟠试探拉扯/🟢真诚信号",
          "tactic_name": "4~10字手法命名",
          "surface_meaning": "表面意思(<=30字)",
          "real_subtext": "一针见血的真实潜台词剖析(30~80字)",
          "counter_replies": ["反制神句1", "反制神句2", "反制神句3"]
        }
        """
        let user = "\(personCtx)\n对方发来的原话：「\(input)」"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let realSub = dict["real_subtext"] as? String, !realSub.isEmpty {
                let risk = (dict["risk_level"] as? Int) ?? 1
                let badge = (dict["verdict_badge"] as? String) ?? "🧠 深度透视"
                let tactic = (dict["tactic_name"] as? String) ?? "潜台词深度解析"
                let surface = (dict["surface_meaning"] as? String) ?? "字面表达"
                let replies = (dict["counter_replies"] as? [String])?.filter { !$0.isEmpty } ?? []
                xrayReport = GoutouXRayReport(
                    originalText: input,
                    verdictBadge: badge,
                    riskLevel: risk,
                    surfaceMeaning: surface,
                    realSubtext: realSub,
                    tacticName: tactic,
                    counterReplies: replies
                )
                xrayIsLLM = true
                AppHaptics.success()
            }
        } catch {}
    }

    @MainActor
    private func runLLMECGDiagnosis() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            showToast("请先在「设置 -> AI 模型接口」配置模型")
            return
        }
        isAnalyzingECG = true
        defer { isAnalyzingECG = false }
        let p = currentPerson
        let mems = p?.activeMemories.prefix(10).map(\.content).joined(separator: "；") ?? "暂无"
        let recent = p?.sessions.prefix(4).map { "温度\($0.warmthScore)°: \($0.analysis)" }.joined(separator: "\n") ?? "暂无历史记录"
        let system = "你是顶级关系军师。根据双人投入天平与温度轨迹，用不超过 120 字犀利点出当前局势核心问题，并给出未来 3 天最具体的一步行动指令（直接输出中文段落，不要 Markdown 符号）。"
        let user = "联系人：\(p?.name ?? "默认")（\(p?.relationship.rawValue ?? "朋友")）\n段位：\(report.stageBadge) · 温度 \(report.latestWarmth)°\n投入比：我 \(Int((report.myCharRatio * 100).rounded()))% vs TA \(100 - Int((report.myCharRatio * 100).rounded()))%（我提问\(report.myQuestionCount)次 vs TA提问\(report.otherQuestionCount)次）\n记忆：\(mems)\n近期曲线：\n\(recent)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            aiECGInsight = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            AppHaptics.success()
        } catch {
            showToast("大模型复盘失败：\(error.localizedDescription)")
        }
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
