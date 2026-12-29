import Foundation
import CoreGraphics

/// 识屏区域智能裁剪器：自动剔除屏幕下半区的键盘本体、输入框、底部工具栏以及顶部状态栏，
/// 确保「即使弹出键盘时直接识屏，也只识别键盘以外的微信/QQ聊天区域」。
enum ChatScreenCropper {

    /// 常见九宫格 / 26 键 / 系统键盘 + 狗头军师工作台特征词（一旦在中下部出现，立即精准定位键盘/工作台顶边界，绝不把旧回复扫进聊天气泡！）。
    private static let keyboardTokens: Set<String> = [
        "分词", "abc", "def", "ghi", "jkl", "mno", "pqrs", "tuv", "wxyz",
        "空格", "space", "换行", "发送", "重输", "中/英", "英/中", "123", "符",
        "return", "search", "done", "next", "go", "send", "qwerty", "asdf", "zxcv",
        "识屏回复", "换一批", "重新分析关系", "回复设置", "点选即填入输入框", "更多回复",
        "节奏控场", "操盘", "回复", "润色", "关系", "话题", "档案",
        "出句", "问军师", "局势", "预演", "更短", "更撩", "别油", "私密问军师",
    ]

    /// 基于 OCR 行坐标自动检测「键盘 + 输入框」的上沿位置，只保留严格位于键盘以外的聊天区。
    ///
    /// 返回 `(filteredLines, detectedKeyboardTopY)`：
    /// - 顶部状态栏（`centerY < 0.052`）被过滤；
    /// - 若检测到键盘特征键（`centerY >= 0.45`）则将截断线设在键盘上方再留出 6.5% 输入框安全带；
    /// - 即使没有弹出键盘，也会把屏幕最底部的微信输入栏（`centerY > 0.885`）裁掉，避免误识别草稿。
    static func filterOutsideKeyboard(lines: [ChatOCRLine]) -> (lines: [ChatOCRLine], keyboardTopY: Double?) {
        guard !lines.isEmpty else { return ([], nil) }

        // 1. 寻找位于屏幕下半区（y >= 0.45）的键盘或军师工作台特征文本行
        var keyboardHitsY: [Double] = []
        for line in lines {
            let cy = line.box.centerY
            guard cy >= 0.45 else { continue }
            let raw = line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if keyboardTokens.contains(raw) || raw.contains("识屏回复") || raw.contains("点选即填入") || raw.contains("重新分析关系") {
                keyboardHitsY.append(line.box.minY)
                continue
            }
            // 单字母密集行（26键字母键帽）
            if raw.count == 1, let ch = raw.first, ch >= "a" && ch <= "z", cy >= 0.56 {
                keyboardHitsY.append(line.box.minY)
            }
        }

        // 至少命中 2 个键盘特征键（避免正文中刚好出现“发送”或“空格”导致误裁）
        let detectedKeyboardTopY: Double?
        if keyboardHitsY.count >= 2, let minY = keyboardHitsY.min() {
            // 键盘顶部上方往往还有 5.5%~7.5% 的工具栏与微信输入框，一并裁掉
            detectedKeyboardTopY = max(0.36, minY - 0.075)
        } else {
            detectedKeyboardTopY = nil
        }

        let lowerCutoff = detectedKeyboardTopY ?? 0.885
        let upperCutoff = 0.050

        let filtered = lines.filter { line in
            let cy = line.box.centerY
            return cy >= upperCutoff && cy <= lowerCutoff
        }
        return (filtered, detectedKeyboardTopY)
    }

    /// 针对整屏截图，在送入 Vision OCR 前先安全裁掉最底部的 Home 指示条（可选）或指定区域。
    static func croppedChatImage(_ image: CGImage, bottomFractionToKeep: Double = 1.0) -> CGImage {
        let clamped = min(1.0, max(0.35, bottomFractionToKeep))
        guard clamped < 0.995 else { return image }
        let targetHeight = max(1, Int((Double(image.height) * clamped).rounded()))
        let rect = CGRect(x: 0, y: 0, width: image.width, height: targetHeight)
        return image.cropping(to: rect) ?? image
    }
}
