import SwiftUI
import UIKit

/// Tab 2：狗头实战训练营（交互式聊天实战演练 + 8 维离线关系雷达 + 约会破冰策划师）。
struct MentorDojoView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    enum DojoSegment: String, CaseIterable {
        case radar = "8维局势雷达"
        case simulator = "实战演练"
        case datePlan = "约会策划"
    }

    @State private var segment: DojoSegment = .radar
    @State private var toastText: String?

    // 8 维离线雷达状态
    @State private var transcriptInput = ""
    @State private var selectedPersonID: UUID?
    @State private var diagnosis: OfflineChatDiagnosis?
    @State private var aiDeepResult: SmartAnalysisOutcome?
    @State private var isRunningAI = false
    @State private var aiError: String?

    // 实战演练状态
    @State private var activeScenario: DojoScenario?
    @AppStorage("goutou.dojo.bestScore") private var bestTotalScore: Int = 0
    @AppStorage("goutou.dojo.completedCount") private var completedCount: Int = 0

    // 约会策划状态
    @State private var selectedStage = "全部"

    private var mentorRankTitle: String {
        switch completedCount {
        case 0: return "见习军师"
        case 1...2: return "青铜破冰"
        case 3...5: return "黄金推拉"
        case 6...9: return "铂金读心"
        default: return "王者狗头军师"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("实战模块", selection: $segment) {
                    ForEach(DojoSegment.allCases, id: \.self) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                switch segment {
                case .radar:
                    radarAnalyzerView
                case .simulator:
                    simulatorListView
                case .datePlan:
                    datePlannerView
                }
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle("军师实战营")
            .overlay(alignment: .bottom) {
                if let toastText {
                    Text(toastText)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onAppear {
                if selectedPersonID == nil { selectedPersonID = vault.activePersonID }
            }
            .sheet(item: $activeScenario) { scenario in
                DojoPlaySheet(scenario: scenario) { score in
                    completedCount += 1
                    bestTotalScore = max(bestTotalScore, score)
                    showToast("通关「\(scenario.title)」！本局情商得分 \(score) 分")
                }
            }
        }
    }

    // MARK: - 1. 8 维离线语义局势雷达

    private var radarAnalyzerView: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 引擎徽章卡
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0x07C160), Color(hex: 0x0EA5E9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 48, height: 48)
                        Image(systemName: "waveform.path.ecg.rectangle.fill")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("10.4 万词离线语义诊断引擎")
                                .font(.subheadline.weight(.bold))
                            Text(GoutouSemanticEngine.shared.isAvailable ? "已就绪" : "轻量模式")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.16))
                                .foregroundStyle(.green)
                                .clipShape(Capsule())
                        }
                        Text("断网也能 0.1 秒测出 8 维关系信号、语义召回 TA 的记忆与最贴切高情商话术")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                // 聊天输入卡
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("粘贴聊天记录")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Menu {
                            Button("不限联系人") { selectedPersonID = nil }
                            ForEach(vault.people) { p in
                                Button("\(p.name)（\(p.activeMemories.count)条记忆）") {
                                    selectedPersonID = p.id
                                }
                            }
                        } label: {
                            let name = vault.people.first(where: { $0.id == selectedPersonID })?.name ?? "不限对象"
                            Label(name, systemImage: "person.circle")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.goutouAmber.opacity(0.14))
                                .foregroundStyle(Color.goutouAmber)
                                .clipShape(Capsule())
                        }
                    }

                    TextEditor(text: $transcriptInput)
                        .frame(minHeight: 96)
                        .padding(8)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if transcriptInput.isEmpty {
                                Text("示例：\n对方：周末有空吗？听说那家新开的火锅不错\n我：我也正想吃呢，周六下午还是晚上？")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(14)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.light()
                            if let clip = UIPasteboard.general.string {
                                transcriptInput = clip
                            }
                        } label: {
                            Label("粘贴", systemImage: "doc.on.clipboard")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.goutouGroupedBg)
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }

                        Button {
                            runOfflineRadar()
                        } label: {
                            Label("离线秒测雷达", systemImage: "scope")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(hex: 0x07C160))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                        .disabled(transcriptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button {
                            runAIDeepAnalysis()
                        } label: {
                            HStack(spacing: 4) {
                                if isRunningAI { ProgressView().tint(.white) } else { Image(systemName: "sparkles") }
                                Text("AI 精析")
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                        .disabled(isRunningAI || transcriptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let aiError {
                        Text(aiError).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if let diag = diagnosis {
                    // 8 维动画雷达图卡
                    VStack(spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("8 维关系局势雷达")
                                    .font(.headline)
                                Text(diag.headline)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.goutouAmber)
                            }
                            Spacer()
                            WarmthRingView(score: diag.overallWarmth, size: 56, lineWidth: 5.5)
                        }

                        EmotionRadarChartView(dimensions: diag.dimensions)
                            .frame(height: 224)

                        // 统计胶囊行
                        HStack(spacing: 8) {
                            statPill(title: "我方字数", value: "\(diag.myWordCount)")
                            statPill(title: "对方字数", value: "\(diag.otherWordCount)")
                            statPill(title: "对方提问", value: "\(diag.otherQuestionCount) 次")
                        }

                        // 军师离线策略建议
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lightbulb.fill")
                                .foregroundStyle(Color.goutouAmber)
                            Text(diag.tacticalAdvice)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(16)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // 语义召回的相关记忆
                    if !diag.recalledMemories.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("语义自动召回的 TA 相关记忆", systemImage: "brain.head.profile")
                                .font(.subheadline.weight(.bold))
                            ForEach(diag.recalledMemories) { mem in
                                HStack(spacing: 8) {
                                    Text(mem.category.rawValue)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.goutouIndigo.opacity(0.14))
                                        .foregroundStyle(Color.goutouIndigo)
                                        .clipShape(Capsule())
                                    Text(mem.content)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                }
                            }
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    // 离线语义匹配话术
                    if !diag.matchedPhrases.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("离线语义匹配 · 可直接抄的参考回复", systemImage: "text.bubble.fill")
                                .font(.subheadline.weight(.bold))
                            ForEach(diag.matchedPhrases) { item in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.reply)
                                        .font(.subheadline.weight(.medium))
                                    HStack {
                                        Text(item.scene)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button("复制") {
                                            UIPasteboard.general.string = item.reply
                                            AppHaptics.success()
                                            showToast("已复制参考回复")
                                        }
                                        .font(.caption.weight(.semibold))
                                    }
                                }
                                .padding(12)
                                .background(Color.goutouGroupedBg)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }

                if let outcome = aiDeepResult {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("AI 军师深度回复（已同步键盘顶栏）", systemImage: "sparkles")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                        }
                        Text("\(outcome.analysis) · \(outcome.tone)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(outcome.replies, id: \.self) { reply in
                            HStack {
                                Text(reply).font(.subheadline)
                                Spacer()
                                Button("复制") {
                                    UIPasteboard.general.string = reply
                                    AppHaptics.success()
                                    showToast("已复制 AI 建议")
                                }
                                .font(.caption.weight(.semibold))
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
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    // MARK: - 2. 交互式聊天实战演练

    private var simulatorListView: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [Color.goutouAmber, Color(hex: 0xEA580C)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 52, height: 52)
                        Image(systemName: "trophy.fill")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("当前军师段位：\(mentorRankTitle)")
                            .font(.subheadline.weight(.bold))
                        Text("已完成 \(completedCount) 场实战演练 · 最高情商分 \(bestTotalScore)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                ForEach(MentorDojoRepository.scenarios) { scenario in
                    Button {
                        AppHaptics.medium()
                        activeScenario = scenario
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color(hex: scenario.accentHex).opacity(0.16))
                                    .frame(width: 48, height: 48)
                                Image(systemName: scenario.symbol)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(Color(hex: scenario.accentHex))
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(scenario.category)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color(hex: scenario.accentHex).opacity(0.14))
                                        .foregroundStyle(Color(hex: scenario.accentHex))
                                        .clipShape(Capsule())
                                    Text(scenario.difficulty)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(scenario.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(scenario.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Color(hex: scenario.accentHex))
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(PressScaleButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    // MARK: - 3. 约会 & 破冰方案策划师

    private var datePlannerView: some View {
        let stages = ["全部", "刚认识/破冰", "暧昧升温", "稳定恋爱"]
        let plans = selectedStage == "全部"
            ? MentorDojoRepository.datePlans
            : MentorDojoRepository.datePlans.filter { $0.stage == selectedStage }

        return ScrollView {
            VStack(spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(stages, id: \.self) { st in
                            let active = selectedStage == st
                            Button {
                                AppHaptics.light()
                                selectedStage = st
                            } label: {
                                Text(st)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.goutouAmber : Color.goutouCard)
                                    .foregroundStyle(active ? Color.white : Color.primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                ForEach(plans) { plan in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(plan.stage)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.goutouAmber.opacity(0.16))
                                .foregroundStyle(Color.goutouAmber)
                                .clipShape(Capsule())
                            Text("\(plan.budget) · \(plan.vibe)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }

                        Text(plan.title)
                            .font(.headline)

                        // 一键邀约话术
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label("高通过率邀约话术", systemImage: "paperplane.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                Spacer()
                                Button("复制邀约") {
                                    UIPasteboard.general.string = plan.inviteMessage
                                    AppHaptics.success()
                                    showToast("邀约话术已复制！")
                                }
                                .font(.caption.weight(.semibold))
                            }
                            Text(plan.inviteMessage)
                                .font(.subheadline)
                        }
                        .padding(12)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        // 行程节奏
                        VStack(alignment: .leading, spacing: 5) {
                            Text("黄金节奏清单")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                            ForEach(plan.schedule, id: \.self) { step in
                                Text("• \(step)").font(.caption)
                            }
                        }

                        // 不冷场话题
                        VStack(alignment: .leading, spacing: 5) {
                            Text("不冷场破冰话题")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                            ForEach(plan.sparkTopics, id: \.self) { topic in
                                Text("💬 \(topic)").font(.caption)
                            }
                        }

                        // 避坑提示
                        VStack(alignment: .leading, spacing: 5) {
                            Text("军师避坑提醒")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.orange)
                            ForEach(plan.pitfalls, id: \.self) { pit in
                                Text("⚠️ \(pit)").font(.caption).foregroundStyle(.secondary)
                            }
                        }

                        // 约后升温话术
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("见面后黄金升温句")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.pink)
                                Text(plan.followUpMessage)
                                    .font(.caption)
                            }
                            Spacer()
                            Button("复制") {
                                UIPasteboard.general.string = plan.followUpMessage
                                AppHaptics.success()
                                showToast("约后升温话术已复制！")
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .padding(10)
                        .background(Color.pink.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(16)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    // MARK: - Helpers

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.weight(.bold))
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.goutouGroupedBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func runOfflineRadar() {
        AppHaptics.medium()
        let person = vault.people.first(where: { $0.id == selectedPersonID })
        withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
            diagnosis = GoutouSemanticEngine.shared.diagnoseOffline(
                rawTranscript: transcriptInput,
                person: person
            )
        }
    }

    private func runAIDeepAnalysis() {
        runOfflineRadar()
        isRunningAI = true
        aiError = nil
        let lines = transcriptInput
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { line -> GoutouChatClipboardMessage in
                let isMe = line.hasPrefix("我:") || line.hasPrefix("我：")
                let body = line.replacingOccurrences(of: "^(我|对方|她|他)[:：]\\s*", with: "", options: .regularExpression)
                return GoutouChatClipboardMessage(role: isMe ? .me : .other, text: body.isEmpty ? line : body)
            }
        Task {
            do {
                let outcome = try await vault.analyzeChatAndAutoRemember(
                    messages: lines,
                    overridePersonID: selectedPersonID
                )
                aiDeepResult = outcome
                AppHaptics.success()
                showToast("AI 精析完成，3 句回复已推至键盘顶栏！")
            } catch {
                aiError = error.localizedDescription
            }
            isRunningAI = false
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { toastText = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toastText = nil }
        }
    }
}

// MARK: - 8 维苹果风动画雷达图

struct EmotionRadarChartView: View {
    let dimensions: [EmotionRadarDimension]
    @State private var progress: Double = 0.05

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size * 0.34
            let count = max(3, dimensions.count)

            ZStack {
                // 3 层同心多边形网格
                ForEach([0.33, 0.66, 1.0], id: \.self) { level in
                    Path { path in
                        for i in 0..<count {
                            let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                            let pt = CGPoint(
                                x: center.x + CGFloat(cos(angle)) * radius * level,
                                y: center.y + CGFloat(sin(angle)) * radius * level
                            )
                            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                        }
                        path.closeSubpath()
                    }
                    .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                }

                // 径向轴线
                ForEach(0..<count, id: \.self) { i in
                    Path { path in
                        let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                        path.move(to: center)
                        path.addLine(to: CGPoint(
                            x: center.x + CGFloat(cos(angle)) * radius,
                            y: center.y + CGFloat(sin(angle)) * radius
                        ))
                    }
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                }

                // 数据填充区域
                Path { path in
                    for i in 0..<dimensions.count {
                        let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                        let val = dimensions[i].score * progress
                        let pt = CGPoint(
                            x: center.x + CGFloat(cos(angle)) * radius * val,
                            y: center.y + CGFloat(sin(angle)) * radius * val
                        )
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    path.closeSubpath()
                }
                .fill(LinearGradient(
                    colors: [Color(hex: 0x07C160).opacity(0.36), Color.goutouAmber.opacity(0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))

                Path { path in
                    for i in 0..<dimensions.count {
                        let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                        let val = dimensions[i].score * progress
                        let pt = CGPoint(
                            x: center.x + CGFloat(cos(angle)) * radius * val,
                            y: center.y + CGFloat(sin(angle)) * radius * val
                        )
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    path.closeSubpath()
                }
                .stroke(Color(hex: 0x07C160), lineWidth: 2)

                // 外圈文字标签 + 分数
                ForEach(Array(dimensions.enumerated()), id: \.offset) { i, dim in
                    let angle = Double(i) / Double(count) * 2 * .pi - .pi / 2
                    let lx = center.x + CGFloat(cos(angle)) * (radius + 28)
                    let ly = center.y + CGFloat(sin(angle)) * (radius + 22)
                    VStack(spacing: 0) {
                        Text(dim.label)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("\(Int(dim.score * 100))")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(hex: 0x07C160))
                    }
                    .position(x: lx, y: ly)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) {
                progress = 1.0
            }
        }
    }
}

// MARK: - 交互式实战演练弹窗

private struct DojoPlaySheet: View {
    @Environment(\.dismiss) private var dismiss
    let scenario: DojoScenario
    let onFinish: (Int) -> Void

    @State private var roundIndex = 0
    @State private var chosen: DojoChoice?
    @State private var scores: [Int] = []
    @State private var warmth = 60

    private var currentRound: DojoRound {
        scenario.rounds[min(roundIndex, scenario.rounds.count - 1)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("第 \(roundIndex + 1) / \(scenario.rounds.count) 回合")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.goutouAmber.opacity(0.16))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                        Spacer()
                        Label("当前温度 \(warmth)°", systemImage: "flame.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(warmth >= 65 ? Color.pink : Color.secondary)
                    }

                    // 场景提示
                    Text(currentRound.sceneHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    // 对方聊天气泡
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(Color.gray.opacity(0.25))
                            .frame(width: 36, height: 36)
                            .overlay(Text("TA").font(.caption.weight(.bold)))
                        Text(currentRound.opponentMessage)
                            .font(.body)
                            .padding(12)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Spacer(minLength: 24)
                    }

                    if let pick = chosen {
                        // 我方气泡
                        HStack {
                            Spacer(minLength: 24)
                            Text(pick.text)
                                .font(.body)
                                .padding(12)
                                .background(Color(hex: 0x07C160))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        // 对方反应
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(Color.gray.opacity(0.25))
                                .frame(width: 36, height: 36)
                                .overlay(Text("TA").font(.caption.weight(.bold)))
                            Text(pick.opponentReaction)
                                .font(.subheadline)
                                .padding(12)
                                .background(Color.goutouCard)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Spacer(minLength: 24)
                        }

                        // 军师即时打分复盘卡
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("🐶 军师点评 · \(pick.styleTag)")
                                    .font(.subheadline.weight(.bold))
                                Spacer()
                                Text("情商 \(pick.eqScore) 分")
                                    .font(.subheadline.weight(.heavy))
                                    .foregroundStyle(pick.eqScore >= 80 ? Color(hex: 0x07C160) : Color.orange)
                            }
                            Text(pick.mentorFeedback)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .background(Color.goutouAmber.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Button {
                            if roundIndex + 1 < scenario.rounds.count {
                                roundIndex += 1
                                chosen = nil
                            } else {
                                let avg = scores.isEmpty ? pick.eqScore : scores.reduce(0, +) / scores.count
                                onFinish(avg)
                                dismiss()
                            }
                        } label: {
                            Text(roundIndex + 1 < scenario.rounds.count ? "进入下一回合" : "完成本场实战")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.accentColor)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                    } else {
                        Text("你会怎么回？（点选一种策略）")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)

                        ForEach(currentRound.choices) { choice in
                            Button {
                                AppHaptics.medium()
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                    chosen = choice
                                    scores.append(choice.eqScore)
                                    warmth = min(100, max(10, warmth + choice.warmthDelta))
                                }
                            } label: {
                                Text(choice.text)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .background(Color.goutouCard)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PressScaleButtonStyle())
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle(scenario.category)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("退出") { dismiss() }
                }
            }
        }
    }
}
