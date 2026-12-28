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
        do {
            // v4.0.16：单屏实时识屏走极速 1440px OCR 通道（~0.25s），异形/长图自动回退全精度
            let ocrResult = try await ChatOCRService.recognizeFastSingleScreen(image: image)
            // 自动裁剪键盘及底部输入栏区域：哪怕键盘弹出状态直接识屏，也绝不把键盘按键误识别成聊天内容
            let cropped = ChatScreenCropper.filterOutsideKeyboard(lines: ocrResult.lines)
            let effectiveLines = cropped.lines.isEmpty ? ocrResult.lines : cropped.lines
            let parsed = ChatLayoutParser.analyze(lines: effectiveLines)
            let chatMessages = parsed.messages
                .filter { $0.kind.isChat && $0.isKept }
                .map { msg -> GoutouChatClipboardMessage in
                    let role: GoutouChatRole
                    switch msg.role {
                    case .me: role = .me
                    case .other, .unknown: role = .other
                    }
                    return GoutouChatClipboardMessage(role: role, text: msg.text)
                }

            guard !chatMessages.isEmpty else {
                return .result(
                    value: "",
                    dialog: IntentDialog("当前屏幕键盘以外区域未检测到聊天气泡，请在聊天界面再试。")
                )
            }

            let detectedHeader = Self.inferHeaderName(from: effectiveLines)
            let targetName = (personHint?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? personHint
                : detectedHeader

            let useFastLane = GoutouMemoryVault.shared.keyboardPrefs.fastScanModeEnabled
            let outcome: SmartAnalysisOutcome
            if useFastLane {
                outcome = try await GoutouMemoryVault.shared.analyzeChatFastLane(
                    messages: chatMessages,
                    headerTitle: targetName,
                    temporaryIfUnnamed: true
                )
            } else {
                outcome = try await GoutouMemoryVault.shared.analyzeChatAndAutoRemember(
                    messages: chatMessages,
                    headerTitle: targetName,
                    temporaryIfUnnamed: true
                )
            }

            let elapsed = String(format: "%.1fs", Date().timeIntervalSince(startedAt))
            let transferText = outcome.bridgeTransferString ?? ""
            let timingNote: String = {
                if let t = outcome.person.lovePlaybook?.agentPlan?.timing, !t.waitWindow.isEmpty {
                    return "（\(t.action)：\(t.waitWindow)）"
                }
                return ""
            }()
            let memNote = outcome.addedMemories.isEmpty
                ? ""
                : "，已沉淀 \(outcome.addedMemories.count) 条记忆"
            let modePrefix = useFastLane ? "⚡ \(elapsed) 极速识屏" : "🧠 \(elapsed) 深度识屏"
            return .result(
                value: transferText,
                dialog: IntentDialog("\(modePrefix) · 已为「\(outcome.person.name)」弹出 \(outcome.replies.count) 行回复\(timingNote)\(memNote)。")
            )
        } catch {
            return .result(
                value: "",
                dialog: IntentDialog("识屏分析失败：\(error.localizedDescription)")
            )
        }
    }

    /// 从屏幕顶部导航栏区域（y ∈ 4%...12%，居中偏上）启发式提取对方备注名，
    /// 并剔除微信免打扰铃铛（🔕）被 Vision OCR 误读为尾随 "A" / "Δ" / "4" 的噪点。
    private static func inferHeaderName(from lines: [ChatOCRLine]) -> String? {
        let ignored: Set<String> = [
            "微信", "返回", "消息", "聊天", "QQ", "小红书", "抖音", "对方正在输入...", "对方正在输入"
        ]
        let candidates = lines.compactMap { line -> (cleaned: String, centerX: Double)? in
            let raw = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = GoutouContactNameSanitizer.clean(raw)
            guard text.count >= 1, text.count <= 16 else { return nil }
            guard !ignored.contains(text) else { return nil }
            // 排除独立被识别成单字符免打扰图标的窄框（如单独的 "A" / "Δ" / "4"）
            if text.count == 1 && !GoutouContactNameSanitizer.containsCJK(text) { return nil }
            // 排除状态栏时间（例如 09:41 / 22:30）和纯数字电量
            if text.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil { return nil }
            if text.allSatisfy({ $0.isNumber || $0 == "%" || $0 == "+" || $0 == "." }) { return nil }
            let cy = line.box.centerY
            let cx = line.box.centerX
            guard cy >= 0.045 && cy <= 0.125 && cx >= 0.22 && cx <= 0.78 else { return nil }
            return (cleaned: text, centerX: cx)
        }
        let sorted = candidates.sorted { abs($0.centerX - 0.5) < abs($1.centerX - 0.5) }
        return sorted.first?.cleaned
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
