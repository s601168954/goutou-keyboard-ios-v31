import Foundation

/// 中文 26 键全拼输入状态机，复用 GoutouPinyinTable（纯 Foundation，毫秒级响应）。
/// 支持人工分词（`'`）、前缀即时联想（`nih` → 你好）、简拼（`nh` → 你好）、以及逐字/逐词连续上屏！
final class FullPinyinInputEngine {

    private let table: GoutouPinyinTable

    /// 当前输入的拼音串（可含手动分词符 `'`，例如 `xi'an`）。
    private(set) var letters: String = ""
    private(set) var candidates: [String] = []
    private(set) var composingDisplay: String = ""
    private var bestSegments: [String] = []

    init(table: GoutouPinyinTable = .shared) {
        self.table = table
    }

    var isEmpty: Bool { letters.isEmpty }

    func appendLetter(_ ch: Character) {
        guard letters.count < 32 else { return }
        let lower = Character(String(ch).lowercased())
        guard lower >= "a" && lower <= "z" else { return }
        letters.append(lower)
        refresh()
    }

    /// 微信输入法 26 键「分词」键：在拼音末尾插入分隔符 `'`（如 `xi'an`），连点不重复。
    func appendBoundary() {
        guard !letters.isEmpty, letters.last != "'", letters.count < 32 else { return }
        letters.append("'")
        refresh()
    }

    @discardableResult
    func deleteBackward() -> Bool {
        guard !letters.isEmpty else { return false }
        letters.removeLast()
        refresh()
        return true
    }

    func clear() {
        letters = ""
        candidates = []
        composingDisplay = ""
        bestSegments = []
    }

    /// 逐字/逐词连续上屏：打 `woxiangni` 点「我」只消耗 `wo`，剩下 `xiangni` 继续选！
    func commitCandidate(_ word: String) {
        guard !letters.isEmpty else { return }
        let count = word.count
        if bestSegments.isEmpty || count >= bestSegments.count {
            clear()
            return
        }
        let consumedLetters = bestSegments.prefix(count).reduce(0) { $0 + $1.count }
        // 按字母计数从 letters 头部扣除对应字母（跳过并清理紧邻的 `'`）
        var remaining = letters
        var dropped = 0
        while dropped < consumedLetters && !remaining.isEmpty {
            let first = remaining.removeFirst()
            if first != "'" { dropped += 1 }
        }
        while remaining.first == "'" {
            remaining.removeFirst()
        }
        letters = remaining
        refresh()
    }

    func flushText() -> String? {
        guard !letters.isEmpty else { return nil }
        let clean = letters.replacingOccurrences(of: "'", with: "")
        let text = candidates.first ?? clean
        clear()
        return text
    }

    private func refresh() {
        guard !letters.isEmpty else {
            candidates = []
            composingDisplay = ""
            bestSegments = []
            return
        }
        let state = table.weTypeFullPinyinState(rawPinyin: letters, limit: 28)
        composingDisplay = state.pinyinDisplay
        candidates = state.candidates
        bestSegments = state.bestSegments
    }
}
