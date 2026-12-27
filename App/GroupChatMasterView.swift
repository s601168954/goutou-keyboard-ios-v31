import SwiftUI
import UIKit

/// 群聊高情商生存大师（v4.0.4）：
/// 解决市面所有恋爱键盘完全空白的高频痛点——职场大群、暗恋对象在场的共同好友群、家族催婚群、客户群！
/// 输出：是否应该冒泡判决 + 3 条端水/隐形加分神回复 + 防踩坑提醒。
struct GroupChatMasterView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    enum GroupScene: String, CaseIterable, Identifiable {
        case crushInGroup = "暗恋对象在场的共同群"
        case workplace = "职场大群 / 领导在场"
        case family = "亲戚家族催婚群"
        case friends = "朋友聚会起哄群"
        case client = "客户 / 甲方项目群"
        var id: String { rawValue }

        var icon: String {
            switch self {
            case .crushInGroup: return "sparkles"
            case .workplace: return "building.2.fill"
            case .family: return "house.fill"
            case .friends: return "person.3.fill"
            case .client: return "briefcase.fill"
            }
        }

        var rule: String {
            switch self {
            case .crushInGroup:
                return "目标：既能大气幽默吸引暗恋对象注意，又绝不显得刻意跪舔或让旁人尴尬起哄，顺手给私聊留自然切口。"
            case .workplace:
                return "目标：留痕专业、不背黑锅、不越级抢风头、给足领导和同事台阶，语言简练滴水不漏。"
            case .family:
                return "目标：微笑端水、四两拨千斤化解催婚/比工资/说教，既护住个人边界又不伤长辈面子。"
            case .friends:
                return "目标：接梗自然、松弛合群、被起哄或调侃时用幽默自嘲体面化解。"
            case .client:
                return "目标：显得靠谱专业、温和稳住甲方预期、把模糊需求收敛成明确排期与选项。"
            }
        }
    }

    @State private var selectedScene: GroupScene = .crushInGroup
    @State private var groupLog = ""
    @State private var goalNote = ""
    @State private var isAnalyzing = false
    @State private var shouldSpeakVerdict = ""
    @State private var strategyTip = ""
    @State private var replies: [String] = []
    @State private var privateFollowUp = ""
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 群聊场景选择
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(GroupScene.allCases) { scene in
                            let active = (scene == selectedScene)
                            Button {
                                AppHaptics.light()
                                selectedScene = scene
                            } label: {
                                Label(scene.rawValue, systemImage: scene.icon)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(active ? Color.goutouAmber : Color.goutouCard)
                                    .foregroundStyle(active ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("粘贴群聊上下文")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button("粘贴剪贴板") {
                            if let clip = UIPasteboard.general.string { groupLog = clip }
                        }
                        .font(.caption.weight(.semibold))
                    }
                    Text(selectedScene.rule)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextEditor(text: $groupLog)
                        .frame(minHeight: 120)
                        .padding(8)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("补充你的小目标（可选，如：不想接这活 / 想顺便私聊 TA）", text: $goalNote)
                        .padding(10)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        Task { await analyzeGroupChat() }
                    } label: {
                        HStack(spacing: 8) {
                            if isAnalyzing { ProgressView().tint(.white) }
                            Text(isAnalyzing ? "正在拆解群聊局势…" : "🎭 生成群聊高情商生存方案")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .disabled(groupLog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAnalyzing)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if !shouldSpeakVerdict.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("🚦 冒泡判决：\(shouldSpeakVerdict)")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Color.goutouAmber)
                        }
                        if !strategyTip.isEmpty {
                            Text(strategyTip)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if !replies.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("💬 群内体面神回复（点击复制）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        ForEach(replies, id: \.self) { reply in
                            Button {
                                UIPasteboard.general.string = reply
                                AppHaptics.success()
                                showToast("已复制群聊回复")
                            } label: {
                                HStack {
                                    Text(reply)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(Color.goutouCard)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }

                if !privateFollowUp.isEmpty {
                    Button {
                        UIPasteboard.general.string = privateFollowUp
                        AppHaptics.success()
                        showToast("已复制顺手切私聊神句")
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("💌 群里说完顺手切「单独私聊」神句（点复制）")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hex: 0x07C160))
                            Text(privateFollowUp)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(hex: 0x07C160).opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("群聊高情商生存大师")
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

    @MainActor
    private func analyzeGroupChat() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            showToast("请先在「设置 -> AI 模型接口」配置模型")
            return
        }
        isAnalyzing = true
        defer { isAnalyzing = false }

        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: groupLog, multiBubbleEnabled: false)
        let system = """
        你是顶级人情世故与群聊政治生存大师。
        【当前群聊场景】\(selectedScene.rawValue)
        【场景铁律】\(selectedScene.rule)
        \(dnaBlock)
        必须只返回严格 JSON：
        {
          "should_speak": "建议立即接话 / 等几条刷屏后再冒泡 / 建议潜水不接招（三选一或简短结论）",
          "strategy_tip": "45字以内核心避坑与站位策略",
          "replies": ["稳妥端水版", "幽默加分版", "护边界不吃亏版"],
          "private_follow_up": "如果适合趁势给关键人物单独发一条私聊，写一句自然切入语；否则空字符串"
        }
        """
        let user = "群聊记录：\n\(groupLog)\n\n补充目标：\(goalNote.isEmpty ? "稳妥高情商应对" : goalNote)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                shouldSpeakVerdict = (dict["should_speak"] as? String) ?? "建议适度接话"
                strategyTip = (dict["strategy_tip"] as? String) ?? ""
                replies = (dict["replies"] as? [String]) ?? []
                privateFollowUp = (dict["private_follow_up"] as? String) ?? ""
                AppHaptics.success()
            }
        } catch {
            showToast("分析失败：\(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toast = nil }
        }
    }
}
