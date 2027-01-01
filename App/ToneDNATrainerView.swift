import PhotosUI
import SwiftUI
import UIKit

/// Tone DNA 大语料个人口癖克隆训练中心（v4.0.2）：
/// 解决「仅靠 8 句样本量不够」的痛点，提供四大持续供血通道：
/// 1. 批量导入大段聊天记录（一次喂进几十～数百句你的真实微信原话）
/// 2. 聊天截图自动提取本人气泡（只抓右侧 `我` 发的原话入库）
/// 3. 24+ 场景仿微信自由对练（可无限追加轮次 + AI 陪聊持续采样）
/// 4. 键盘日常打字静默沉淀（在微信正常发消息时纯本地持续进化，越用越像你）
struct ToneDNATrainerView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var dna: GoutouToneDNA = GoutouToneDNA.load()
    @State private var activeMode: TrainerTab = .overview

    // 批量导入
    @State private var bulkText = ""
    @State private var myPrefixHint = "我"

    // 截图自采
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isImportingPhotos = false

    // 自由对练（v4.0.7：真正无限随机，优先大模型实时生成新场景与真实对手回应）
    @State private var scenarioIndex = Int.random(in: 0..<max(1, GoutouToneDNA.trainingScenarios.count))
    @State private var currentScenarioTitle = "准备随机生成场景…"
    @State private var currentScenarioHint = "像平时发微信一样随便回一句…"
    @State private var recentScenarioTopics: [String] = []
    @State private var isGeneratingScenario = false
    @State private var scenarioIsFromLLM = false
    @State private var chatDraft = ""
    @State private var chatHistory: [(isMe: Bool, text: String)] = []
    @State private var isAIReplying = false

    // AI 深度提炼 & 盲测对比
    @State private var isCalibratingAI = false
    @State private var compareSampleAI = ""
    @State private var compareSampleDNA = ""
    @State private var toast: String?
    @State private var showingClearConfirm = false

    enum TrainerTab: String, CaseIterable, Identifiable {
        case overview = "指纹画像"
        case bulkImport = "批量导入"
        case liveChat = "无限对练"
        case corpus = "语料库"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("模式", selection: $activeMode) {
                ForEach(TrainerTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.goutouGroupedBg)

            ScrollView {
                VStack(spacing: 16) {
                    maturityHeaderCard

                    switch activeMode {
                    case .overview:
                        overviewSection
                    case .bulkImport:
                        bulkImportSection
                    case .liveChat:
                        liveChatSection
                    case .corpus:
                        corpusSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
        }
        .navigationTitle("Tone DNA 口癖克隆")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            dna = GoutouToneDNA.load()
            if activeMode == .liveChat && chatHistory.isEmpty && !isGeneratingScenario {
                Task { await generateRandomScenario(resetChat: true) }
            }
        }
        .onChange(of: activeMode) { mode in
            if mode == .liveChat && chatHistory.isEmpty && !isGeneratingScenario {
                Task { await generateRandomScenario(resetChat: true) }
            }
        }
        .alert("确认清空口癖语料库？", isPresented: $showingClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                dna = GoutouToneDNA()
                GoutouProfileMirror.publish(selfProfile: vault.selfProfile, tasteMemory: vault.tasteMemory, toneDNA: dna, resetTone: true)
                saveAndSync()
                showToast("已清空口癖语料库")
            }
        } message: {
            Text("将清空全部 \(dna.sampleCount) 条已采集的个人真实口癖语料与统计画像，无法撤销。")
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
                    .padding(.bottom, 16)
            }
        }
    }

    // MARK: - 成熟度仪表盘

    private var maturityHeaderCard: some View {
        let m = dna.maturityLevel
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.level)
                        .font(.headline.weight(.bold))
                    Text(m.nextHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { dna.isEnabled },
                    set: { val in
                        dna.isEnabled = val
                        saveAndSync()
                    }
                ))
                .labelsHidden()
            }

            ProgressView(value: min(1.0, max(0.02, m.progress)))
                .tint(Color.goutouAmber)

            HStack(spacing: 12) {
                statMini("真实语料", "\(dna.sampleCount) 句")
                statMini("中位句长", "\(dna.avgLength) 字")
                statMini("省句号率", "\(dna.noPeriodRatio)%")
                statMini("笑声偏好", dna.laughStyle)
            }
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func statMini(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.bold))
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Tab 1: 口癖指纹画像与盲测

    private var overviewSection: some View {
        VStack(spacing: 14) {
            // 键盘静默自学习开关
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { dna.autoLearnFromKeyboard },
                    set: { val in
                        dna.autoLearnFromKeyboard = val
                        saveAndSync()
                        showToast(val ? "已开启：日常在微信打字发送将自动沉淀口癖" : "已关闭键盘自动采集")
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("键盘日常打字静默自学习（推荐）")
                            .font(.subheadline.weight(.semibold))
                        Text("你在微信每发一句真实消息（自动跳过密码框），纯本地沉淀进语料库，用几天就攒够几百句，越用越像你。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            // 统计学挖掘出来的指纹细节
            VStack(alignment: .leading, spacing: 10) {
                Text("统计学口癖指纹")
                    .font(.subheadline.weight(.bold))

                if dna.sampleCount == 0 {
                    Text("还没有语料样本。点上方「批量导入」粘几十句你以前的聊天，或点「无限对练」随便聊几轮，马上生成专属指纹！")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(dna.personaSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if !dna.topEndings.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("句尾语气词分布")
                                .font(.caption.weight(.semibold))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(dna.topEndings, id: \.self) { item in
                                        Text(item)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(Color.blue.opacity(0.12))
                                            .foregroundStyle(.blue)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    if !dna.catchphrases.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("自动挖掘的个人高频口头禅")
                                .font(.caption.weight(.semibold))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(dna.catchphrases, id: \.self) { word in
                                        Text(word)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(Color.goutouAmber.opacity(0.16))
                                            .foregroundStyle(Color.goutouAmber)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    if !dna.aiStyleNotes.isEmpty {
                        Text("AI 深度提炼：\(dna.aiStyleNotes)")
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await runAIDeepCalibration() }
                    } label: {
                        HStack(spacing: 6) {
                            if isCalibratingAI {
                                ProgressView().tint(.white)
                            }
                            Text(isCalibratingAI ? "提炼中…" : "AI 深度提炼 + 盲测对比")
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(dna.sampleCount < 3 || isCalibratingAI)

                    Button {
                        saveAndSync()
                        AppHaptics.success()
                        showToast("已将 \(dna.sampleCount) 条口癖语料指纹同步到键盘")
                    } label: {
                        Text("同步到键盘")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Color.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !compareSampleDNA.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("真假本人盲测预览（对方：「刚下班累死了你在干嘛」）")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("普通 AI 回复（机器人味）：")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(compareSampleAI)
                            .font(.caption)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("注入你的 Tone DNA 后（本人味）：")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(hex: 0x07C160))
                        Text(compareSampleDNA)
                            .font(.subheadline.weight(.medium))
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: - Tab 2: 批量导入大段聊天记录 & 多截图提取本人气泡

    private var bulkImportSection: some View {
        VStack(spacing: 14) {
            // 方式 A：批量选多张聊天截图，只提右侧「我」的真实原话！
            VStack(alignment: .leading, spacing: 10) {
                Text("通道 1：多张微信截图一键采本人原话")
                    .font(.subheadline.weight(.bold))
                Text("一次性选 1～10 张你平时的微信聊天截图，本地 Vision OCR 自动只抓取右侧「你自己发的气泡」入库，绝不上传原图。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 10, matching: .images) {
                    HStack {
                        if isImportingPhotos {
                            ProgressView()
                        } else {
                            Image(systemName: "photo.stack.fill")
                        }
                        Text(isImportingPhotos ? "正在本地识别截图提取你的原话…" : "选择多张微信聊天截图批量采样")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .onChange(of: selectedPhotoItems) { items in
                    guard !items.isEmpty else { return }
                    Task { await importFromScreenshots(items) }
                }
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            // 方式 B：直接粘贴大段聊天记录文本（支持数百行！）
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("通道 2：粘贴大段历史聊天记录")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button("粘贴剪贴板") {
                        if let clip = UIPasteboard.general.string {
                            bulkText = clip
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
                Text("支持每行一句你发过的话，也支持带「我：/ 对方：」或微信昵称前缀的整段聊天导出，一次可导入几百条。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("我的昵称前缀（可选）：")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("我", text: $myPrefixHint)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }

                TextEditor(text: $bulkText)
                    .frame(minHeight: 150)
                    .padding(8)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    let parsed = GoutouToneDNA.parseBulkText(bulkText, myPrefixHint: myPrefixHint)
                    let added = dna.ingest(parsed)
                    saveAndSync()
                    if added > 0 {
                        bulkText = ""
                        AppHaptics.success()
                        showToast("成功吞入 \(added) 句你的真实语料（总计 \(dna.sampleCount) 句）")
                    } else {
                        showToast("未识别到新的有效句子，请检查内容是否重复或过短")
                    }
                } label: {
                    Text("解析并加入 Tone DNA 语料库")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(bulkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .background(Color.goutouCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: - Tab 3: 真正无限随机的仿微信大模型对练采样

    private var liveChatSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Text(scenarioIsFromLLM ? "🧠 AI 随机场景" : "🎲 随机场景")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(scenarioIsFromLLM ? Color(hex: 0x07C160).opacity(0.16) : Color.goutouAmber.opacity(0.16))
                        .foregroundStyle(scenarioIsFromLLM ? Color(hex: 0x07C160) : Color.goutouAmber)
                        .clipShape(Capsule())
                    Text(currentScenarioTitle)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    Task { await generateRandomScenario(resetChat: true) }
                } label: {
                    HStack(spacing: 4) {
                        if isGeneratingScenario {
                            ProgressView().scaleEffect(0.7)
                        }
                        Text(isGeneratingScenario ? "构思中…" : "随机换场景 🎲")
                    }
                    .font(.caption.weight(.semibold))
                }
                .disabled(isGeneratingScenario || isAIReplying)
            }

            VStack(spacing: 8) {
                if chatHistory.isEmpty && isGeneratingScenario {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("大模型正在为你随机生成全新微信对练场景…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else {
                    ForEach(Array(chatHistory.suffix(10).enumerated()), id: \.offset) { _, msg in
                        HStack {
                            if msg.isMe { Spacer(minLength: 48) }
                            Text(msg.text)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(msg.isMe ? Color(hex: 0x07C160) : Color.goutouCard)
                                .foregroundStyle(msg.isMe ? .white : .primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            if !msg.isMe { Spacer(minLength: 48) }
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.goutouCard.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(spacing: 8) {
                TextField(currentScenarioHint, text: $chatDraft)
                    .padding(10)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    sendTrainingReply()
                } label: {
                    Text(isAIReplying ? "…" : "发送")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(hex: 0x07C160))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAIReplying || isGeneratingScenario)
            }

            Text("优先由大模型实时随机生成无限不重样场景与对手接茬；每发一句都会实时入库并进化你的 Tone DNA。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Tab 4: 语料库管理

    private var corpusSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("已沉淀 \(dna.sampleCount) 条本人真实语料")
                    .font(.subheadline.weight(.bold))
                Spacer()
                if !dna.corpus.isEmpty {
                    Button("清空重置", role: .destructive) {
                        showingClearConfirm = true
                    }
                    .font(.caption)
                }
            }

            ForEach(Array(dna.corpus.reversed().prefix(60))) { item in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        if !item.incoming.isEmpty {
                            Text("对方：\(item.incoming)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(item.userReply)
                            .font(.subheadline)
                        Text("\(item.source.rawValue) · \(item.scenario)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button {
                        dna.corpus.removeAll { $0.id == item.id }
                        dna.recomputeStatistics()
                        saveAndSync()
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    // MARK: - 逻辑方法

    private func sendTrainingReply() {
        let reply = chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return }
        let lastIncoming = chatHistory.last(where: { !$0.isMe })?.text ?? ""
        let scenarioTitle = currentScenarioTitle.isEmpty ? "自由对练" : currentScenarioTitle

        chatDraft = ""
        chatHistory.append((true, reply))
        _ = dna.ingest([GoutouToneDNASample(scenario: scenarioTitle, incoming: lastIncoming, userReply: reply, source: .dialogueTraining)])
        saveAndSync()
        AppHaptics.light()

        // 始终优先大模型顺着聊下去，实现真正无限随机对练；仅未配置模型时走随机离线兜底
        if let cfg = GoutouConfig.load(), cfg.isReady {
            Task { await fetchNextAIPartnerTurn(config: cfg, userSaid: reply) }
        } else {
            applyOfflineRandomScenario(resetChat: false)
        }
    }

    @MainActor
    private func generateRandomScenario(resetChat: Bool) async {
        guard !isGeneratingScenario else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            applyOfflineRandomScenario(resetChat: resetChat)
            return
        }
        isGeneratingScenario = true
        defer { isGeneratingScenario = false }

        let relations = ["刚认识不久的暧昧对象", "聊得挺来的心动对象", "熟络多年的损友", "平时关系不错的同事", "刚约完第一次饭的对象", "异地热恋对象", "性格慢热有点傲娇的对象", "刚加微信的同城同好", "平时爱斗嘴的闺蜜/哥们", "有点小委屈的恋人"]
        let moods = ["深夜emo微醺", "刚下班累瘫吐槽", "周末突然心血来潮", "分享一件离谱趣事", "带点小试探和拉扯", "突发尴尬求救", "下雨天发呆", "刚看完电影/探完店兴奋", "轻微吃醋阴阳一下", "突然发消息约饭/散步"]
        let rel = relations.randomElement() ?? "暧昧对象"
        let mood = moods.randomElement() ?? "下班吐槽"
        let seed = Int.random(in: 10000...99999)
        let avoid = recentScenarioTopics.suffix(8).joined(separator: "、")

        let system = """
        你是一个极具生活气息的微信真实对练出题官。请彻底随机原创一个生活化、毫无套路感的中国年轻人微信聊天开场场景（禁止重复以下近期主题：\(avoid.isEmpty ? "无" : avoid)）。
        严格只输出 JSON（不要 Markdown 代码块）：
        {
          "title": "6~12字生动场景标题",
          "incoming": "对方发来的第一句真实微信原话（10~28字，自然口语，绝不书面腔）",
          "hint": "8~16字轻松输入提示"
        }
        """
        let user = "随机种子#\(seed)：关系=「\(rel)」，气氛/情境=「\(mood)」。请立刻生成一个鲜活、出人意料又极其真实的微信开场场景。"

        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
               let incoming = (dict["incoming"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !incoming.isEmpty {
                currentScenarioTitle = title
                currentScenarioHint = (dict["hint"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "按你平时发微信的口吻直接回…"
                scenarioIsFromLLM = true
                recentScenarioTopics.append(title)
                if recentScenarioTopics.count > 20 { recentScenarioTopics.removeFirst() }
                if resetChat {
                    chatHistory = [(false, incoming)]
                } else {
                    chatHistory.append((false, incoming))
                }
                AppHaptics.light()
                return
            }
        } catch {}

        applyOfflineRandomScenario(resetChat: resetChat)
    }

    private func applyOfflineRandomScenario(resetChat: Bool) {
        let scenarios = GoutouToneDNA.trainingScenarios
        guard !scenarios.isEmpty else { return }
        var nextIdx = Int.random(in: 0..<scenarios.count)
        if scenarios.count > 1 && nextIdx == scenarioIndex {
            nextIdx = (nextIdx + 1 + Int.random(in: 0..<(scenarios.count - 1))) % scenarios.count
        }
        scenarioIndex = nextIdx
        let picked = scenarios[nextIdx]
        currentScenarioTitle = picked.title
        currentScenarioHint = picked.hint
        scenarioIsFromLLM = false
        if resetChat {
            chatHistory = [(false, picked.incoming)]
        } else {
            chatHistory.append((false, picked.incoming))
        }
    }

    @MainActor
    private func fetchNextAIPartnerTurn(config: GoutouConfig, userSaid: String) async {
        isAIReplying = true
        defer { isAIReplying = false }
        let historyText = chatHistory.suffix(8).map { ($0.isMe ? "对方(用户)：" : "我：") + $0.text }.joined(separator: "\n")
        let system = "你正在「\(currentScenarioTitle)」的微信场景里和用户真人聊天（随机度高、绝不套话、不重复问同类问题）。请顺着用户刚才那句自然接一句极真实的中文微信短消息（8~28字，带生活细节或小抛梗让对话顺畅推进，直接输出消息正文不要引号）。"
        do {
            let reply = try await vault.rawQuickChat(config: config, system: system, user: historyText)
            let clean = reply.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\"", with: "")
            if !clean.isEmpty {
                chatHistory.append((false, String(clean.prefix(60))))
                return
            }
        } catch {}
        applyOfflineRandomScenario(resetChat: false)
    }

    @MainActor
    private func importFromScreenshots(_ items: [PhotosPickerItem]) async {
        isImportingPhotos = true
        defer {
            isImportingPhotos = false
            selectedPhotoItems = []
        }
        var collected: [GoutouToneDNASample] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let ocr = try? await ChatOCRService.recognize(image: image) else { continue }
            let cropped = ChatScreenCropper.filterOutsideKeyboard(lines: ocr.lines)
            let parsed = ChatLayoutParser.analyze(lines: cropped.lines.isEmpty ? ocr.lines : cropped.lines)
            var lastOther = ""
            for msg in parsed.messages where msg.kind.isChat && msg.isKept {
                if msg.role == .other {
                    lastOther = msg.text
                } else if msg.role == .me {
                    collected.append(GoutouToneDNASample(
                        scenario: "微信截图",
                        incoming: lastOther,
                        userReply: msg.text,
                        source: .ocrMine
                    ))
                    lastOther = ""
                }
            }
        }
        let added = dna.ingest(collected)
        saveAndSync()
        if added > 0 {
            AppHaptics.success()
            showToast("从截图里成功采到 \(added) 句你的真实发言（总计 \(dna.sampleCount) 句）")
        } else {
            showToast("未在截图中找到新的右侧「我」聊天气泡")
        }
    }

    @MainActor
    private func runAIDeepCalibration() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            showToast("请先在「设置 -> AI 模型接口」配置模型")
            return
        }
        isCalibratingAI = true
        defer { isCalibratingAI = false }
        let sampleBlock = dna.corpus.suffix(30).map { "-\($0.userReply)" }.joined(separator: "\n")
        let system = """
        你是语言风格分析专家。根据下面这位用户的真实微信发言样本，输出严格 JSON：
        {
          "style_notes": "不超过60字的精准语言风格总结（含句式、标点、语气词、情绪克制度）",
          "plain_ai": "针对对方说「刚下班累死了你在干嘛」的一句普通AI书面回复",
          "dna_reply": "严格模仿该用户本人真实口癖的一句微信回复（绝对像他自己打的）"
        }
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: sampleBlock)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let notes = dict["style_notes"] as? String { dna.aiStyleNotes = notes }
                compareSampleAI = (dict["plain_ai"] as? String) ?? ""
                compareSampleDNA = (dict["dna_reply"] as? String) ?? ""
                saveAndSync()
                AppHaptics.success()
                showToast("AI 深度口癖提炼与盲测对比已完成")
            }
        } catch {
            showToast("提炼失败：\(error.localizedDescription)")
        }
    }

    private func saveAndSync() {
        dna.save()
        vault.toneDNA = dna
        vault.syncPrefsAndPersonToKeyboard()
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation { toast = nil }
        }
    }
}
