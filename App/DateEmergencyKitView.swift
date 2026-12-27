import SwiftUI
import UIKit

/// 约会全链路现场急救暗袋（v4.0.4）：
/// 洗手间打开 0.1 秒救场（话题卡 & 应急卡 100% 离线可用）：
/// 1. 反查户口 30 组氛围分级话题抽卡（轻松破冰 → 童年共鸣 → 价值观火花 → 轻暧昧二选一）
/// 2. 现场冷场 / 买单 AA / 转场散步 / 送回家收尾 6 大救急口语暗卡
/// 3. 约会结束 2 小时「黄金售后生成器」（锁死好感并自然埋下第二次见面钩子）
struct DateEmergencyKitView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    enum KitTab: String, CaseIterable, Identifiable {
        case cards = "抽话题卡"
        case rescue = "现场救急"
        case aftercare = "黄金售后"
        var id: String { rawValue }
    }

    struct TopicCard: Identifiable {
        let id = UUID()
        let level: String
        let question: String
        let followUp: String
    }

    private static let allCards: [TopicCard] = [
        // Lv1 轻松破冰
        TopicCard(level: "Lv.1 轻松破冰", question: "如果明天突然多出一整天完全不用回消息的假期，你会怎么挥霍？", followUp: "顺势接：听起来你骨子里挺会享受生活的嘛"),
        TopicCard(level: "Lv.1 轻松破冰", question: "你吃过最让你觉得「这趟值了」的一顿饭是在哪儿？", followUp: "顺势种草下次一起去探店！"),
        TopicCard(level: "Lv.1 轻松破冰", question: "你平时手机里最多的一类照片是什么？风景、美食还是搞笑截图？", followUp: "自然引出互相翻一张有趣照片看，拉近物理距离"),
        TopicCard(level: "Lv.1 轻松破冰", question: "有没有哪个瞬间让你觉得自己其实还挺小孩心性的？", followUp: "分享一个你自己的小糗事，瞬间降防御"),
        TopicCard(level: "Lv.1 轻松破冰", question: "如果可以瞬间学会一项完全没用但很酷的技能，你选什么？", followUp: "轻松接脑洞，最容易笑出声"),
        // Lv2 共鸣拉近
        TopicCard(level: "Lv.2 深度共鸣", question: "别人第一次见你时，最容易对你有哪种误解？", followUp: "顺势夸：其实聊下来发现你比第一眼更温柔/有趣"),
        TopicCard(level: "Lv.2 深度共鸣", question: "你能量快耗尽的时候，是靠独处充电还是找人吃顿好的回血？", followUp: "顺手记住 TA 的回血方式，以后哄人百发百中"),
        TopicCard(level: "Lv.2 深度共鸣", question: "从小到大，你干过最叛逆或者最冲动的一件事是什么？", followUp: "交换小秘密是心理学最快拉近亲密度的触发器"),
        TopicCard(level: "Lv.2 深度共鸣", question: "对你来说，一段关系里最加分的一个小细节是什么？", followUp: "直接拿到对方的情感通关密码！"),
        TopicCard(level: "Lv.2 深度共鸣", question: "你更喜欢提前把旅行攻略做满，还是走到哪算哪的随性派？", followUp: "自然过渡到：那咱们下次出门刚好互补呀"),
        // Lv3 轻暧昧火花
        TopicCard(level: "Lv.3 轻暧昧火花", question: "老实说，今天见我之前，你心里打了几分？现在涨了还是跌了哈哈", followUp: "带笑轻松问，对方不管怎么答都能顺势调侃升温"),
        TopicCard(level: "Lv.3 轻暧昧火花", question: "你平时跟不熟的人也这么聊得来，还是今天发挥特别好？", followUp: "制造「我们很特别」的专属感"),
        TopicCard(level: "Lv.3 轻暧昧火花", question: "如果你朋友一会儿问你今天约会怎么样，你打算怎么形容我？", followUp: "直接把气氛拉进轻暧昧轨道，幽默不油腻"),
        TopicCard(level: "Lv.3 轻暧昧火花", question: "二选一：你更吃直球偏爱，还是慢热细腻型？", followUp: "边聊边摸清对方偏好的推进节奏"),
    ]

    private static let rescueGuides: [(scene: String, say: String, tip: String)] = [
        ("🥶 突然安静冷场 5 秒", "「哈哈我刚刚突然放空了两秒，不过跟你待一块安静下来居然也不尴尬」", "把沉默主动定义为“舒服的默契”，瞬间化解紧张！"),
        ("💳 买单推拉 / AA 尴尬", "「这顿我来，你负责挑一会儿饭后的甜品或咖啡，完美分工」", "既显大方又不让对方有心理负担，顺手锁定下一场转场！"),
        ("🚶 吃完饭自然转场续摊", "「刚吃完走两步消消食？前面那条路晚上风挺舒服的，逛十分钟要是累了咱们就回」", "给极短时间承诺（十分钟）+ 随时可退出，对方同意率极高。"),
        ("📱 对方低头看手机", "不催不问“在跟谁聊”，笑着说「忙你的不急，我刚好也偷瞄一眼菜单/风景」", "情绪稳定、松弛不敏感反而极度加分。"),
        ("🌙 约会结束高分收尾", "「今天比我想象中还要开心，到家发个消息报平安，路上慢点」", "在气氛还在高点时主动优雅收尾，留出意犹未尽感。"),
    ]

    @State private var tab: KitTab = .cards
    @State private var cardIndex = Int.random(in: 0..<Self.allCards.count)
    @State private var aiCard: TopicCard?
    @State private var isDrawingAICard = false
    @State private var dateHighlight = ""
    @State private var isGeneratingAftercare = false
    @State private var aftercareLines: [String] = []
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("暗袋", selection: $tab) {
                ForEach(KitTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.goutouGroupedBg)

            ScrollView {
                VStack(spacing: 16) {
                    switch tab {
                    case .cards:
                        cardsSection
                    case .rescue:
                        rescueSection
                    case .aftercare:
                        aftercareSection
                    }
                }
                .padding(16)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
        }
        .navigationTitle("约会现场急救暗袋")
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

    private var cardsSection: some View {
        let card = aiCard ?? Self.allCards[cardIndex % Self.allCards.count]
        return VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(card.level)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.goutouAmber.opacity(0.16))
                        .foregroundStyle(Color.goutouAmber)
                        .clipShape(Capsule())
                    Spacer()
                    Text(aiCard != nil ? "🧠 大模型现编" : "离线精选")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(card.question)
                    .font(.title3.weight(.bold))
                    .lineSpacing(4)
                    .padding(.vertical, 8)

                Text("💡 追击心法：\(card.followUp)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(18)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            HStack(spacing: 12) {
                Button {
                    AppHaptics.medium()
                    Task { await drawRandomCardWithLLM() }
                } label: {
                    HStack(spacing: 6) {
                        if isDrawingAICard { ProgressView().tint(.white) }
                        Text(isDrawingAICard ? "大模型构思中…" : "🧠 大模型随机抽一题")
                            .font(.subheadline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.goutouAmber)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(isDrawingAICard)

                Button {
                    AppHaptics.light()
                    aiCard = nil
                    cardIndex = Int.random(in: 0..<Self.allCards.count)
                } label: {
                    Text("离线换卡")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(Color.goutouCard)
                        .foregroundStyle(.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var rescueSection: some View {
        VStack(spacing: 12) {
            ForEach(Self.rescueGuides, id: \.scene) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.scene)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.goutouAmber)
                    Text(item.say)
                        .font(.subheadline.weight(.medium))
                    Text("原理：\(item.tip)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var aftercareSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("约会结束 1～2 小时「黄金售后」生成器")
                    .font(.subheadline.weight(.bold))
                Text("填 1～2 个今天见面发生的真实小细节（如：喝了抹茶、聊到她家猫、走错路笑死），帮你生成锁死好感并自然埋下第二次约会钩子的回家微信！")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("今天约会的小细节…", text: $dateHighlight, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(10)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    Task { await generateAftercare() }
                } label: {
                    HStack(spacing: 6) {
                        if isGeneratingAftercare { ProgressView().tint(.white) }
                        Text(isGeneratingAftercare ? "正在结合你的口癖定制售后消息…" : "💘 生成黄金售后消息")
                            .font(.subheadline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.goutouAmber)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(dateHighlight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGeneratingAftercare)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            ForEach(aftercareLines, id: \.self) { line in
                Button {
                    UIPasteboard.general.string = line
                    AppHaptics.success()
                    showToast("已复制约会售后消息")
                } label: {
                    HStack {
                        Text(line)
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

    @MainActor
    private func drawRandomCardWithLLM() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            aiCard = nil
            cardIndex = Int.random(in: 0..<Self.allCards.count)
            return
        }
        isDrawingAICard = true
        defer { isDrawingAICard = false }
        let levels = ["Lv.1 轻松破冰", "Lv.2 深度共鸣", "Lv.3 轻暧昧火花"]
        let pickedLevel = levels.randomElement() ?? "Lv.2 深度共鸣"
        let memHint = vault.activePerson?.activeMemories.prefix(6).map(\.content).joined(separator: "；") ?? ""
        let seed = Int.random(in: 10000...99999)
        let system = """
        你是约会氛围大师。请完全随机原创 1 个绝对反查户口、自然有趣、容易聊开的约会现场口语问题（随机种子#\(seed)，层次：\(pickedLevel)），并附一句追击心法。
        严格只输出 JSON：{"level":"\(pickedLevel)","question":"自然好聊的一句话提问","follow_up":"对方回答后怎么顺势接话升温"}
        """
        let user = memHint.isEmpty ? "请随机原创一个新鲜有趣、绝不老套的约会问题。" : "参考对方兴趣/背景（自然融入不生硬）：\(memHint)"
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let q = dict["question"] as? String, !q.isEmpty {
                aiCard = TopicCard(
                    level: (dict["level"] as? String) ?? pickedLevel,
                    question: q,
                    followUp: (dict["follow_up"] as? String) ?? "听完后顺着细节真诚夸一句并分享你的经历"
                )
                AppHaptics.success()
                return
            }
        } catch {}
        aiCard = nil
        cardIndex = Int.random(in: 0..<Self.allCards.count)
    }

    @MainActor
    private func generateAftercare() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            aftercareLines = [
                "刚到家，今天和你聊「\(dateHighlight)」真的笑死我了，比预期还要开心哈哈",
                "安全到家啦，今天这趟挺舒服的，下次咱们把今天聊到那个坑也填上呀",
                "今天谢谢你陪我晃了这么久，早点洗漱休息，晚安～"
            ]
            return
        }
        isGeneratingAftercare = true
        defer { isGeneratingAftercare = false }
        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: dateHighlight, multiBubbleEnabled: false)
        let system = """
        你是约会关系推进专家。根据用户刚结束的约会细节，生成 3 条约会结束回家后发给对方的「黄金售后微信」：
        要求：自然提及 1 个共同小细节、表达真实开心不油腻、顺手轻轻埋下第二次约会钩子。
        \(dnaBlock)
        只返回严格 JSON：{"replies": ["版本1", "版本2", "版本3"]}
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: "今天约会细节：\(dateHighlight)")
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = dict["replies"] as? [String] {
                aftercareLines = arr
                AppHaptics.success()
            }
        } catch {
            showToast("生成失败：\(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { toast = nil }
        }
    }
}
