import AVFoundation
import Speech
import SwiftUI
import UIKit

/// v5.0.8：iOS 原生语音嘴替 & 连麦隐形提词室 + 本地 PII 隐私脱敏网关管理
/// （使用 iOS 原生 Speech 框架 `zh-CN` 实时听写，规避键盘扩展音频沙盒限制，结果直接写回共享工作区并通过 Darwin IPC 同步键盘）
final class GoutouSpeechCaptureController: ObservableObject {
    @Published var isListening = false
    @Published var transcript = ""
    @Published var statusNote = "点按麦克风说出你的大白话想法，或开启连麦实时提词"
    @Published var permissionDenied = false

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    deinit {
        stopListening()
    }

    func toggleListening() {
        if isListening {
            stopListening()
        } else {
            requestAndStart()
        }
    }

    private func requestAndStart() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                guard let self else { return }
                guard authStatus == .authorized else {
                    self.permissionDenied = true
                    self.statusNote = "请在 系统设置 → 隐私与安全性 → 语音识别 中授权狗头军师"
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            self.permissionDenied = true
                            self.statusNote = "请在 系统设置 → 隐私与安全性 → 麦克风 中授权狗头军师"
                            return
                        }
                        self.permissionDenied = false
                        self.startAudioSession()
                    }
                }
            }
        }
    }

    private func startAudioSession() {
        stopListening()
        guard let recognizer, recognizer.isAvailable else {
            statusNote = "当前设备语音识别服务暂不可用，可直接文字输入大白话想法"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            recognitionRequest = request

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            statusNote = "🎙️ 实时听写中… 说完点停止或一键转高情商原话"

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if error != nil || (result?.isFinal == true) {
                        self.stopListening()
                    }
                }
            }
        } catch {
            statusNote = "麦克风启动失败：\(error.localizedDescription)"
            stopListening()
        }
    }

    func stopListening() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if isListening {
            isListening = false
            statusNote = transcript.isEmpty ? "已停止录音" : "已捕获语音，点下方按钮 1 秒转高情商原话"
        }
    }
}

struct VoiceIntentStudioView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @StateObject private var speech = GoutouSpeechCaptureController()

    @State private var selectedSection = 0
    @State private var generatedReplies: [String] = []
    @State private var strategyNote = ""
    @State private var isTransforming = false
    @State private var copiedToast: String?

    // Privacy Vault custom terms
    @State private var privacyTerms: [String] = GoutouPrivacyTermsStore.load()
    @State private var newPrivacyTerm = ""
    @State private var privacySampleInput = "我手机号13800138000，预算600，发邮件到test@demo.cn对齐一下"
    @State private var maskedPreview = ""

    var body: some View {
        VStack(spacing: 0) {
            Picker("功能模式", selection: $selectedSection) {
                Text("🎙️ 语音嘴替 & 提词").tag(0)
                Text("🛡️ 本地 PII 脱敏网关").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 14) {
                    if selectedSection == 0 {
                        voiceIntentCard
                    } else {
                        privacyVaultCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("语音嘴替 & 隐私脱敏")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            speech.stopListening()
        }
        .overlay(alignment: .bottom) {
            if let copiedToast {
                Text(copiedToast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 16)
            }
        }
    }

    private var voiceIntentCard: some View {
        let isOnlineReady = (GoutouConfig.load()?.routed(for: .fast).isReady ?? false)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Label(vault.activePerson?.name ?? "通用聊天对象", systemImage: "person.crop.circle.fill")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
                Text(isOnlineReady ? "⚡ 极速模型直连" : "📱 离线语义引擎")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((isOnlineReady ? Color.green : Color.orange).opacity(0.14))
                    .foregroundStyle(isOnlineReady ? Color.green : Color.orange)
                    .clipShape(Capsule())
                Spacer()
            }

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("🎙️ 随口说大白话 → 1 秒转高情商原话")
                        .font(.headline)
                    Text(speech.statusNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    speech.toggleListening()
                } label: {
                    Image(systemName: speech.isListening ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(speech.isListening ? Color.red : Color.accentColor)
                }
            }

            if speech.permissionDenied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("前往系统设置开启麦克风与语音识别权限", systemImage: "gearshape.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.orange.opacity(0.15))
                        .foregroundStyle(Color.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            TextEditor(text: $speech.transcript)
                .frame(minHeight: 88)
                .padding(8)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if speech.transcript.isEmpty {
                        Text("例如：哎呀我不想陪她去排队两小时的网红店但又不想扫兴…")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .padding(14)
                            .allowsHitTesting(false)
                    }
                }

            Button {
                runTransform()
            } label: {
                HStack {
                    if isTransforming {
                        ProgressView().tint(.white)
                    }
                    Text(isTransforming ? "正在转为零 AI 味高情商原话…" : "⚡ 一键转 3 条可直接发微信的原话")
                        .font(.subheadline.weight(.bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.accentColor)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .disabled(isTransforming || speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if !strategyNote.isEmpty {
                Text("🧠 转化思路：\(strategyNote)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if !generatedReplies.isEmpty {
                Button {
                    pushGeneratedRepliesToKeyboard(prioritize: nil, openWeChat: true)
                } label: {
                    Label("⚡ 全部推到微信键盘并回微信", systemImage: "keyboard.badge.ellipsis")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color(hex: 0x07C160).opacity(0.16))
                        .foregroundStyle(Color(hex: 0x07C160))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            ForEach(Array(generatedReplies.enumerated()), id: \.offset) { idx, line in
                VStack(alignment: .leading, spacing: 6) {
                    Text("方案 \(idx + 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                    Text(line)
                        .font(.subheadline)
                    HStack(spacing: 12) {
                        Spacer()
                        Button("推到键盘") {
                            pushGeneratedRepliesToKeyboard(prioritize: line, openWeChat: false)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x07C160))

                        Button("复制去发微信") {
                            UIPasteboard.general.string = line
                            AppHaptics.success()
                            showToast("已复制方案 \(idx + 1)，切回微信直接粘贴发送")
                        }
                        .font(.caption.weight(.bold))
                    }
                }
                .padding(12)
                .background(Color.goutouGroupedBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(15)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var privacyVaultCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("🛡️ 本地双射 PII 脱敏网关（绝不把明文隐私发给云端）")
                .font(.headline)
            Text("外发给大模型前自动本地遮蔽手机号、18 位身份证、银行卡、邮箱、API 密钥及下方自定义词；云端返回后本地无痕还原，脱敏映射仅留单次内存绝不落盘。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                TextField("添加自定义敏感词（如公司代号/老板真名）", text: $newPrivacyTerm)
                    .textFieldStyle(.roundedBorder)
                Button("添加") {
                    let clean = newPrivacyTerm.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard clean.count >= 2 else { return }
                    if !privacyTerms.contains(clean) {
                        privacyTerms.append(clean)
                        GoutouPrivacyTermsStore.save(privacyTerms)
                    }
                    newPrivacyTerm = ""
                    refreshMaskPreview()
                }
                .buttonStyle(.borderedProminent)
            }

            if !privacyTerms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(privacyTerms, id: \.self) { term in
                            HStack(spacing: 4) {
                                Text(term).font(.caption.weight(.semibold))
                                Button {
                                    privacyTerms.removeAll { $0 == term }
                                    GoutouPrivacyTermsStore.save(privacyTerms)
                                    refreshMaskPreview()
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.caption2)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.orange.opacity(0.16))
                            .foregroundStyle(Color.orange)
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            Divider()
            Text("现场脱敏测试")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            TextField("输入测试句", text: $privacySampleInput)
                .textFieldStyle(.roundedBorder)
                .onChange(of: privacySampleInput) { _ in refreshMaskPreview() }

            Button("验证本地脱敏与无痕还原") {
                refreshMaskPreview()
            }
            .buttonStyle(.bordered)

            if !maskedPreview.isEmpty {
                Text(maskedPreview)
                    .font(.caption.monospaced())
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(15)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { refreshMaskPreview() }
    }

    private func refreshMaskPreview() {
        let res = GoutouPrivacyVault.mask(privacySampleInput, customTerms: privacyTerms)
        let restored = GoutouPrivacyVault.unmask(res.masked, session: res.session)
        let roundTripOK = (restored == privacySampleInput)
        maskedPreview = "外发密文：\(res.masked)\n遮蔽数量：\(res.session.redactedCount) 项（\(res.session.detectedKinds.joined(separator: "/"))）\n本地还原：\(roundTripOK ? "✅ 100% 无损一致" : "⚠️ 需核对")"
    }

    private func runTransform() {
        let raw = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        speech.stopListening()
        isTransforming = true
        let person = vault.activePerson
        let dossier = person.map { GoutouOSWorkspace.shared.loadDossier(personID: $0.id, fallbackName: $0.name) }
        let constraints = dossier?.activeConstraints() ?? []
        let cfg = GoutouConfig.load()?.routed(for: .fast)
        let transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = (cfg?.isReady == true)
            ? { req in await GoutouHarnessLLMClient.performAgentTurn(config: cfg!, messages: req.messages, tools: req.tools, temperature: req.temperature, maxTokens: req.maxTokens, timeoutSeconds: 12) }
            : nil

        Task {
            let res = await GoutouSpokenIntentEngine.transform(
                spokenIntent: raw,
                personName: person?.name ?? "对方",
                constraints: constraints,
                customPrivacyTerms: privacyTerms,
                fastTransport: transport
            )
            await MainActor.run {
                isTransforming = false
                generatedReplies = res.replies
                strategyNote = res.strategyNote
                pushGeneratedRepliesToKeyboard(prioritize: nil, openWeChat: false, silent: true)
            }
        }
    }

    private func pushGeneratedRepliesToKeyboard(prioritize firstLine: String?, openWeChat: Bool, silent: Bool = false) {
        guard !generatedReplies.isEmpty else { return }
        var ordered = generatedReplies
        if let firstLine {
            ordered.removeAll { $0 == firstLine }
            ordered.insert(firstLine, at: 0)
        }
        let person = vault.activePerson
        let packet = GoutouSmartReplyPacket(
            personName: person?.name ?? "对方",
            analysis: strategyNote.isEmpty ? "语音嘴替转化原话" : strategyNote,
            tone: "自然口语",
            replies: ordered,
            messages: [],
            generatedAt: Date(),
            fingerprint: "voice-\(UUID().uuidString.prefix(8))"
        )
        _ = vault.syncPrefsAndPersonToKeyboard(
            person: person,
            smartReply: packet,
            decision: .offer
        )
        GoutouDarwinIPC.post(.liveStateChanged)
        if !silent {
            AppHaptics.success()
            showToast(openWeChat ? "⚡ 已推送至微信键盘，正在切回微信…" : "⚡ 已同步至微信键盘顶栏与出句页")
        }
        if openWeChat, let wxURL = URL(string: "weixin://") {
            UIApplication.shared.open(wxURL)
        }
    }

    private func showToast(_ text: String) {
        copiedToast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if copiedToast == text { copiedToast = nil }
        }
    }
}
