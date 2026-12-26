import Foundation

/// 中文 26 键全拼输入状态机，复用 GoutouPinyinTable（纯 Foundation，毫秒级响应）。
final class FullPinyinInputEngine {

    private let table: GoutouPinyinTable

    private(set) var letters: String = ""
    private(set) var candidates: [String] = []

    init(table: GoutouPinyinTable = .shared) {
        self.table = table
    }

    var isEmpty: Bool { letters.isEmpty }

    var composingDisplay: String {
        guard !letters.isEmpty else { return "" }
        let splits = table.splitPinyin(Array(letters), maxResults: 1)
        if let first = splits.first, !first.isEmpty {
            return first.joined(separator: "'")
        }
        return letters
    }

    func appendLetter(_ ch: Character) {
        guard letters.count < 28 else { return }
        let lower = Character(String(ch).lowercased())
        guard lower >= "a" && lower <= "z" else { return }
        letters.append(lower)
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
    }

    func flushText() -> String? {
        guard !letters.isEmpty else { return nil }
        let text = candidates.first ?? letters
        clear()
        return text
    }

    private func refresh() {
        guard !letters.isEmpty else {
            candidates = []
            return
        }
        candidates = table.candidates(forPinyin: letters, limit: 18)
    }
}
