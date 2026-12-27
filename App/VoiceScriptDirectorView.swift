import SwiftUI
import UIKit

/// 语音消息提词导演（v4.0.4）：
/// 关键时刻发一条 6–12 秒带轻笑与呼吸感的微信语音，情绪杀伤力比纯文字高 5 倍！
/// 自动把文字改编成极自然口语语音稿，标注 `[轻笑]` `[停顿0.5秒]` `[尾音放轻]` + 估算秒数 + 内建读稿倒计时！
struct VoiceScriptDirectorView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    enum VoiceVibe: String, CaseIterable, Identifiable {
        case gentle = "深夜温柔哄睡"
        case playful = "轻松俏皮带笑"
        case sincere = "真诚走心道歉"
        case calm = "低沉松弛安抚"
        var id: String { rawValue }
    }

    @State private var inputText = ""
    @State private var vibe: VoiceVibe = .playful
    @State private var isGenerating = false
    @State private var directedScript = ""
    @State private var estimatedSeconds = 8
    @State private var deliveryTip = ""
    @State private var isRehearsing = false
    @State private var rehearsalElapsed = 0
    @State private var rehearsalTask: Task<Void, Never>?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("把文字变成「6～12 秒高杀伤力微信语音稿」")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Button("粘贴") {
                            if let clip = UIPasteboard.general.string { inputText = clip }
                        }
                        .font(.caption.weight(.semibold))
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(VoiceVibe.allCases) { v in
                                Button {
                                    AppHaptics.light()
                                    vibe = v
                                } label: {
                                    Text(v.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(vibe == v ? Color.goutouAmber : Color.goutouGroupedBg)
                                        .foregroundStyle(vibe == v ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    TextEditor(text: $inputText)
                        .frame(minHeight: 96)
                        .padding(8)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        Task { await directScript() }
                    } label: {
                        HStack(spacing: 8) {
                            if isGenerating { ProgressView().tint(.white) }
                            Text(isGenerating ? "正在编排呼吸感与停顿…" : "🎙️ 生成黄金 10 秒语音提词稿")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.goutouAmber)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGenerating)
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if !directedScript.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("黄金时长：约 \(estimatedSeconds) 秒", systemImage: "waveform")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hex: 0x07C160))
                            Spacer()
                            if isRehearsing {
                                Text("⏱ \(rehearsalElapsed)s / \(estimatedSeconds)s")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(.red)
                            }
                        }

                        Text(directedScript)
                            .font(.title3.weight(.semibold))
                            .lineSpacing(6)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.goutouGroupedBg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        if !deliveryTip.isEmpty {
                            Text("🎬 导演指导：\(deliveryTip)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 10) {
                            Button {
                                toggleRehearsal()
                            } label: {
                                Label(isRehearsing ? "停止试读" : "开始试读计时", systemImage: isRehearsing ? "stop.fill" : "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(isRehearsing ? Color.red : Color(hex: 0x07C160))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            Button {
                                UIPasteboard.general.string = directedScript
                                AppHaptics.success()
                                showToast("已复制语音提词稿")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.subheadline.weight(.bold))
                                    .padding(12)
                                    .background(Color.goutouGroupedBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(14)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("语音消息提词导演")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { rehearsalTask?.cancel() }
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

    private func toggleRehearsal() {
        if isRehearsing {
            rehearsalTask?.cancel()
            rehearsalTask = nil
            isRehearsing = false
            return
        }
        isRehearsing = true
        rehearsalElapsed = 0
        let target = max(5, estimatedSeconds)
        rehearsalTask = Task {
            for sec in 1...target {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                await MainActor.run { rehearsalElapsed = sec }
            }
            await MainActor.run {
                AppHaptics.success()
                isRehearsing = false
            }
        }
    }

    @MainActor
    private func directScript() async {
        let clean = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            directedScript = "[轻吸气、语速放慢] 哎，\(clean) [停顿0.5秒] 哈哈行啦，你先好好歇着，[尾音放轻] 晚点再找你聊呀。"
            estimatedSeconds = max(6, min(14, clean.count / 3 + 4))
            deliveryTip = "靠近手机麦克风 15cm，带一点笑意自然念完，千万别像念课文。"
            return
        }
        isGenerating = true
        defer { isGenerating = false }

        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: clean, multiBubbleEnabled: false)
        let system = """
        你是微信高情商语音导演。把用户想表达的文字改编成一段念出来约 7~12 秒、极自然带呼吸感的口语语音提词稿。
        【目标氛围】\(vibe.rawValue)
        \(dnaBlock)
        要求：用中括号标注 2~3 个表演提示（如 [轻笑一声] [停顿0.5秒] [尾音放轻]），字数严格控制在 24~48 字（刚好 7~12 秒）。
        只返回严格 JSON：{"script": "带括号提示的口语语音稿", "seconds": 9, "tip": "25字以内发声与语速指导"}
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: clean)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                directedScript = (dict["script"] as? String) ?? clean
                estimatedSeconds = max(5, min(16, (dict["seconds"] as? Int) ?? 9))
                deliveryTip = (dict["tip"] as? String) ?? "保持微笑与放松气息，像面对面随口聊天一样说出。"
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
