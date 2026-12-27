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

    // 自由对练
    @State private var scenarioIndex = 0
    @State private var chatDraft = ""
    @State private var chatHistory: [(isMe: Bool, text: String)] = []
    @State private var isAIReplying = false

    // AI 深度提炼 & 盲测对比
    @State private var isCalibratingAI = false
    @State private var compareSampleAI = ""
    @State private var compareSampleDNA = ""
    @State private var toast: String?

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
            if chatHistory.isEmpty, let first = GoutouToneDNA.trainingScenarios.first {
                chatHistory = [(false, first.incoming)]
            }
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

    // MARK: - Tab 3: 无限仿微信自由对练采样

    private var liveChatSection: some View {
        let scenarios = GoutouToneDNA.trainingScenarios
        let current = scenarios[scenarioIndex % scenarios.count]

        return VStack(spacing: 12) {
            HStack {
                Text("场景 \(scenarioIndex % scenarios.count + 1)/\(scenarios.count) · \(current.title)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.goutouAmber)
                Spacer()
                Button("换个话题 ↻") {
                    scenarioIndex = (scenarioIndex + 1) % scenarios.count
                    let next = scenarios[scenarioIndex]
                    chatHistory.append((false, next.incoming))
                }
                .font(.caption.weight(.semibold))
            }

            VStack(spacing: 8) {
                ForEach(Array(chatHistory.suffix(8).enumerated()), id: \.offset) { _, msg in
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
            .padding(12)
            .background(Color.goutouCard.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(spacing: 8) {
                TextField(current.hint, text: $chatDraft)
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
                .disabled(chatDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAIReplying)
            }

            Text("每发一句都会实时入库并重算口癖指纹；若已配好 AI 模型，对手还会根据你的话持续接茬陪你无限聊下去。")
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
                        dna = GoutouToneDNA()
                        saveAndSync()
                        showToast("已清空口癖语料库")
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
        let scenarioTitle = GoutouToneDNA.trainingScenarios[scenarioIndex % GoutouToneDNA.trainingScenarios.count].title

        chatDraft = ""
        chatHistory.append((true, reply))
        _ = dna.ingest([GoutouToneDNASample(scenario: scenarioTitle, incoming: lastIncoming, userReply: reply, source: .dialogueTraining)])
        saveAndSync()
        AppHaptics.light()

        // 若有可用模型则让 AI 顺着聊下去，实现无限自由采样；否则无缝切下一条场景题
        if let cfg = GoutouConfig.load(), cfg.isReady {
            Task { await fetchNextAIPartnerTurn(config: cfg, userSaid: reply) }
        } else {
            scenarioIndex = (scenarioIndex + 1) % GoutouToneDNA.trainingScenarios.count
            chatHistory.append((false, GoutouToneDNA.trainingScenarios[scenarioIndex].incoming))
        }
    }

    @MainActor
    private func fetchNextAIPartnerTurn(config: GoutouConfig, userSaid: String) async {
        isAIReplying = true
        defer { isAIReplying = false }
        let historyText = chatHistory.suffix(6).map { ($0.isMe ? "用户：" : "我：") + $0.text }.joined(separator: "\n")
        let system = "你正在微信里和用户轻松聊天以采集用户的真实口癖。顺着对方的话自然接一句极短、接地气的微信消息（≤20字，不要用AI腔，直接输出消息文本本身）。"
        do {
            let reply = try await vault.rawQuickChat(config: config, system: system, user: historyText)
            let clean = reply.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\"", with: "")
            if !clean.isEmpty {
                chatHistory.append((false, String(clean.prefix(45))))
                return
            }
        } catch {}
        scenarioIndex = (scenarioIndex + 1) % GoutouToneDNA.trainingScenarios.count
        chatHistory.append((false, GoutouToneDNA.trainingScenarios[scenarioIndex].incoming))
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
