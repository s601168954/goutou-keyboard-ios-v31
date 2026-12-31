import AppIntents
import Foundation
import UIKit

/// 方案 A 核心：后台无感识屏 AppIntent（不切出微信、不保存相册）。
///
/// 在 iOS「快捷指令」里只需两步：
///   1. 截屏（系统只在内存中抓一帧，不入相册）
///   2. 狗头军师 · 无感识屏出下一句（输入：屏幕截图）
/// 再绑定到「设置 → 辅助功能 → 触控 → 轻点背面（轻点两下）」或 iPhone 16 Pro 左侧「操作按钮」。
@available(iOS 16.0, *)
struct AnalyzeScreenChatIntent: AppIntent {
    static var title: LocalizedStringResource = "无感识屏出下一句"
    static var description = IntentDescription(
        "在后台静默识别当前聊天屏幕、自动匹配并保存该联系人本地记忆，并把 3 条下一句回复直推到狗头军师键盘顶栏。"
    )
    /// 关键：false = 纯后台静默运行，完全不切出微信！
    static var openAppWhenRun: Bool = false

    @Parameter(title: "屏幕画面", description: "直接连接快捷指令的「截屏」动作输出")
    var screenshot: IntentFile

    @Parameter(title: "指定联系人（可选）", description: "留空时自动从聊天顶部标题匹配或建档")
    var personHint: String?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let image = UIImage(data: screenshot.data) else {
            return .result(
                value: "",
                dialog: IntentDialog("未能读取屏幕画面，请检查快捷指令是否已将「截屏」传给本动作。")
            )
        }

        let startedAt = Date()
        var fallbackMessages: [GoutouChatClipboardMessage] = []
        var fallbackTargetName: String? = nil
        var fallbackReliableIncoming = false
        var fallbackPlaceholderOnly = false
        do {
            // v5.0.0：单屏极速 OCR 提取联系人名、气泡与微信时间戳，同时裁剪压缩出多模态视觉截图（看懂照片/表情包/语音条）
            let ocrResult = try await ChatOCRService.recognizeFastSingleScreen(image: image)
            let cropped = ChatScreenCropper.filterOutsideKeyboard(lines: ocrResult.lines)
            let effectiveLines = cropped.lines.isEmpty ? ocrResult.lines : cropped.lines
            let parsed = ChatLayoutParser.analyze(lines: effectiveLines)

            // 1. 保留标准聊天消息数组（v5.0.2 G05-08 / v5.0.3：绝不把 `.unknown` 说话人强行归为 `.other`，防止误触发记忆/计分/肯定信号！）
            let keptChatBubbles = parsed.messages.filter { $0.kind.isChat && $0.isKept }
            let unknownBubbleCount = keptChatBubbles.filter { $0.role == .unknown }.count
            let hasUnknownLatestBubble = keptChatBubbles.last?.role == .unknown
            let chatMessages = keptChatBubbles.compactMap { msg -> GoutouChatClipboardMessage? in
                switch msg.role {
                case .me:
                    return GoutouChatClipboardMessage(role: .me, text: msg.text)
                case .other:
                    return GoutouChatClipboardMessage(role: .other, text: msg.text)
                case .unknown:
                    return nil
                }
            }
            let hasReliableTextIncoming = chatMessages.contains { $0.role == .other } && !hasUnknownLatestBubble

            // 2. 保留微信时间戳（`14:51` / `昨天 22:30`）、系统提示（撤回/拍一拍）与通话记录，且未知说话人绝不标成 TA！
            var capturedTimestamps: [String] = []
            var timelineLines: [String] = []
            for msg in parsed.messages {
                let clean = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                switch msg.kind {
                case .nonChatCandidate(.dateSeparator):
                    capturedTimestamps.append(clean)
                    timelineLines.append("--- [微信时间] \(clean) ---")
                case .nonChatCandidate(.systemNotice):
                    timelineLines.append("--- [系统提示] \(clean) ---")
                case .nonChatCandidate(.callRecord):
                    timelineLines.append("--- [通话记录] \(clean) ---")
                case .chat where msg.isKept:
                    let who: String
                    switch msg.role {
                    case .me: who = "我"
                    case .other: who = "TA"
                    case .unknown: who = "说话人未明"
                    }
                    timelineLines.append("\(who): \(clean)")
                default:
                    break
                }
            }
            let timelineTranscript = timelineLines.joined(separator: "\n")

            // 3. 在后台线程压出裁掉键盘区的视觉小图（不阻塞 MainActor）
            let keepFraction = cropped.keyboardTopY ?? 0.90
            let visionJPEG = await Task.detached(priority: .userInitiated) {
                ChatOCRService.makeVisionJPEGData(from: image, keepTopFraction: keepFraction)
            }.value

            let headerMeta = Self.inferHeaderMeta(from: effectiveLines)
            let detectedHeader = headerMeta.name
            let targetName = (personHint?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? personHint
                : detectedHeader

            let effectiveMessages: [GoutouChatClipboardMessage]
            let isPlaceholderOnly: Bool
            if !chatMessages.isEmpty {
                effectiveMessages = chatMessages
                isPlaceholderOnly = false
            } else if visionJPEG != nil && (GoutouConfig.load()?.visionEnabled ?? true) {
                // 纯图片/表情包画面允许视觉直读，但标记为占位文本，绝不单独驱动文本计分、记忆写入或肯定信号（G05-08）
                effectiveMessages = [GoutouChatClipboardMessage(role: .other, text: "[画面含图片/表情包，请仅依据截图画面判断]")]
                isPlaceholderOnly = true
            } else if unknownBubbleCount > 0 {
                // 画面里仅有说话人归属未明的气泡：不确定即保留，不调用模型、不产生肯定信号，并向键盘同步普通 hold
                let degraded = GoutouMemoryVault.shared.publishLocalDegradedScan(
                    messages: [],
                    headerTitle: targetName,
                    temporaryIfUnnamed: true,
                    hasReliableIncomingSpeaker: false,
                    isPlaceholderInput: true
                )
                return .result(
                    value: degraded.transferString ?? "",
                    dialog: IntentDialog("当前屏幕说话人归属未明，已暂缓判断并保持保留状态。")
                )
            } else {
                return .result(
                    value: "",
                    dialog: IntentDialog("当前屏幕键盘以外区域未检测到聊天气泡，请在聊天界面再试。")
                )
            }

            let reliableIncoming = hasReliableTextIncoming && !isPlaceholderOnly
            fallbackMessages = effectiveMessages
            fallbackTargetName = targetName
            fallbackReliableIncoming = reliableIncoming
            fallbackPlaceholderOnly = isPlaceholderOnly

            let shotID = UUID()
            let useFastLane = GoutouMemoryVault.shared.keyboardPrefs.fastScanModeEnabled
            let outcome: SmartAnalysisOutcome
            if useFastLane {
                outcome = try await GoutouMemoryVault.shared.analyzeChatFastLane(
                    messages: effectiveMessages,
                    headerTitle: targetName,
                    temporaryIfUnnamed: true,
                    visionJPEGData: visionJPEG,
                    timelineTranscript: timelineTranscript.isEmpty ? nil : timelineTranscript,
                    capturedTimestamps: capturedTimestamps,
                    sourceShotID: shotID,
                    hasReliableIncomingSpeaker: reliableIncoming,
                    isPlaceholderInput: isPlaceholderOnly
                )
            } else {
                outcome = try await GoutouMemoryVault.shared.analyzeChatAndAutoRemember(
                    messages: effectiveMessages,
                    headerTitle: targetName,
                    temporaryIfUnnamed: true,
                    visionJPEGData: visionJPEG,
                    timelineTranscript: timelineTranscript.isEmpty ? nil : timelineTranscript,
                    capturedTimestamps: capturedTimestamps,
                    sourceShotID: shotID,
                    hasReliableIncomingSpeaker: reliableIncoming,
                    isPlaceholderInput: isPlaceholderOnly
                )
            }

            let elapsed = String(format: "%.1fs", Date().timeIntervalSince(startedAt))
            let transferText = outcome.bridgeTransferString ?? ""
            let modePrefix = useFastLane ? "👁️⚡ \(elapsed) 智能识屏" : "👁️🧠 \(elapsed) 深度识屏"
            if outcome.replies.isEmpty {
                return .result(
                    value: transferText,
                    dialog: IntentDialog("\(modePrefix) · \(outcome.analysis)")
                )
            }
            let timingNote: String = {
                if let t = outcome.person.lovePlaybook?.agentPlan?.timing, !t.waitWindow.isEmpty {
                    return "（\(t.action)：\(t.waitWindow)）"
                }
                return ""
            }()
            let memNote = outcome.addedMemories.isEmpty
                ? ""
                : "，沉淀 \(outcome.addedMemories.count) 条记忆"
            return .result(
                value: transferText,
                dialog: IntentDialog("\(modePrefix) · 已为「\(outcome.person.name)」出 \(outcome.replies.count) 条精句\(timingNote)\(memNote)。")
            )
        } catch is CancellationError {
            return .result(
                value: "",
                dialog: IntentDialog("已有更新的识屏请求，已自动放弃本次过期结果。")
            )
        } catch {
            // v5.0.3：模型不可用（断网/未配密钥/接口超时）时，按已识别文字走本地语义降级并回传受限信号！
            if !fallbackMessages.isEmpty {
                let degraded = GoutouMemoryVault.shared.publishLocalDegradedScan(
                    messages: fallbackMessages,
                    headerTitle: fallbackTargetName,
                    temporaryIfUnnamed: true,
                    hasReliableIncomingSpeaker: fallbackReliableIncoming,
                    isPlaceholderInput: fallbackPlaceholderOnly
                )
                return .result(
                    value: degraded.transferString ?? "",
                    dialog: IntentDialog("模型暂不可用，已按本地语义为「\(degraded.personName)」同步信号（\(error.localizedDescription)）。")
                )
            }
            return .result(
                value: "",
                dialog: IntentDialog("识屏分析失败：\(error.localizedDescription)")
            )
        }
    }

    /// 从屏幕顶部导航栏区域（y ∈ 4.5%...12.5%，居中偏上）提取联系人备注名并识别是否为群聊 `(N)`。
    private static func inferHeaderMeta(from lines: [ChatOCRLine]) -> (name: String?, isGroup: Bool) {
        let ignored: Set<String> = [
            "微信", "返回", "消息", "聊天", "QQ", "小红书", "抖音",
            "对方正在输入...", "对方正在输入", "当前通话中", "未连接", "正在连接", "语音通话中"
        ]
        let candidates = lines.compactMap { line -> (cleaned: String, isGroup: Bool, centerX: Double)? in
            let raw = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ignored.contains(raw) else { return nil }
            let isGroup = raw.range(of: #"[（(]\d+[)）]\s*$"#, options: .regularExpression) != nil
            let withoutCount = raw.replacingOccurrences(of: #"\s*[（(]\d+[)）]\s*$"#, with: "", options: .regularExpression)
            let text = GoutouContactNameSanitizer.clean(withoutCount)
            guard text.count >= 1, text.count <= 22 else { return nil }
            guard !ignored.contains(text) else { return nil }
            // 仅排除被误读为微信免打扰铃铛的孤立符号 "A" / "Δ" / "4"，保留正常 1 字母英文名（如 K / J）
            if text.count == 1 && ["A", "Δ", "4"].contains(text) { return nil }
            if text.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil { return nil }
            if text.allSatisfy({ $0.isNumber || $0 == "%" || $0 == "+" || $0 == "." }) { return nil }
            let cy = line.box.centerY
            let cx = line.box.centerX
            guard cy >= 0.045 && cy <= 0.125 && cx >= 0.22 && cx <= 0.78 else { return nil }
            return (cleaned: text, isGroup: isGroup, centerX: cx)
        }
        let sorted = candidates.sorted { abs($0.centerX - 0.5) < abs($1.centerX - 0.5) }
        guard let first = sorted.first else { return (nil, false) }
        return (first.cleaned, first.isGroup)
    }
}

@available(iOS 16.0, *)
struct GoutouAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AnalyzeScreenChatIntent(),
            phrases: [
                "用\(.applicationName)识屏出下一句",
                "\(.applicationName)帮我回消息",
                "\(.applicationName)看屏回复"
            ]
        )
    }
}
