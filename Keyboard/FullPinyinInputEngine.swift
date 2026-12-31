import Foundation

/// 中文 26 键全拼输入状态机，复用 GoutouPinyinTable（纯 Foundation，毫秒级响应）。
/// 支持人工分词（`'`）、前缀即时联想（`nih` → 你好）、简拼（`nh` → 你好）、以及逐字/逐词连续上屏！
final class FullPinyinInputEngine {

    private let table: GoutouPinyinTable

    /// 当前输入的拼音串（可含手动分词符 `'`，例如 `xi'an`）。
    private(set) var letters: String = ""
    private(set) var candidates: [String] = []
    private(set) var candidateItems: [GoutouCandidateItem] = []
    private(set) var composingDisplay: String = ""
    /// v5.0.12：每次输入状态变更单调递增的修订号，用于绑定顶栏/点选/空格共享候选快照。
    private(set) var inputRevision: UInt64 = 0
    private var bestSegments: [String] = []
    private var fullConsumeCandidates: Set<String> = []

    init(table: GoutouPinyinTable = .shared) {
        self.table = table
    }

    var isEmpty: Bool { letters.isEmpty }

    /// 去除人工分词符 `'` 后的纯字母数量（与 `GoutouCandidateItem.consumedInputCount` 同口径）。
    var pureLetterCount: Int {
        letters.reduce(0) { $0 + ($1 == "'" ? 0 : 1) }
    }

    func appendLetter(_ ch: Character) {
        guard letters.count < 64 else { return }
        let lower = Character(String(ch).lowercased())
        guard lower >= "a" && lower <= "z" else { return }
        letters.append(lower)
        refresh()
    }

    /// 微信输入法 26 键「分词」键：在拼音末尾插入分隔符 `'`（如 `xi'an`），连点不重复。
    func appendBoundary() {
        guard !letters.isEmpty, letters.last != "'", letters.count < 64 else { return }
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
        candidateItems = []
        composingDisplay = ""
        bestSegments = []
        fullConsumeCandidates = []
        inputRevision &+= 1
    }

    /// 词库冷加载完成后重算当前拼音候选（绝不改动用户输入串）。
    func reloadAfterTableReady() {
        guard !letters.isEmpty else { return }
        refresh()
    }

    /// 按需展开全量候选（点击 ⌄ 展开网格时返回最多 120 个候选，彻底消灭生僻同音字翻不到的痛点）。
    func expandedCandidates(limit: Int = 120) -> [String] {
        expandedCandidateItems(limit: limit).map(\.text)
    }

    /// 按需展开全量带跨度元数据的候选列表。
    func expandedCandidateItems(limit: Int = 120) -> [GoutouCandidateItem] {
        guard !letters.isEmpty else { return [] }
        return table.weTypeFullPinyinState(rawPinyin: letters, limit: limit).candidateItems
    }

    /// v5.0.12：按候选自身可核验的字母跨度精确上屏，绝不套用另一切分的 `bestSegments` 或无条件清尾！
    @discardableResult
    func commitCandidateItem(_ item: GoutouCandidateItem) -> (pinyinKey: String, shouldLearn: Bool) {
        guard !letters.isEmpty else { return ("", false) }
        let totalLetters = pureLetterCount
        let consumedLetters = max(0, min(item.consumedInputCount, totalLetters))
        let shouldLearn = item.allowsFrequencyLearning

        if item.consumesAllInput || consumedLetters <= 0 || consumedLetters >= totalLetters || item.text.allSatisfy({ $0.isASCII }) {
            let fullPy = item.learnPinyinKey.isEmpty ? letters.replacingOccurrences(of: "'", with: "") : item.learnPinyinKey
            clear()
            return (shouldLearn ? fullPy : "", shouldLearn)
        }

        // 部分上屏：按本候选精确消费的字母数从 `letters` 头部扣除（跳过并清理紧邻的 `'`），完整保留未消费尾部！
        let consumedPy = item.learnPinyinKey.isEmpty ? item.consumedSegments.joined() : item.learnPinyinKey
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
        return (shouldLearn ? consumedPy : "", shouldLearn)
    }

    /// 逐字/逐词连续上屏：优先按当前候选快照中的精确跨度条目提交，兼容旧字符串调用方。
    @discardableResult
    func commitCandidate(_ word: String) -> String {
        guard !letters.isEmpty else { return "" }
        if let matched = candidateItems.first(where: { $0.text == word }) {
            let res = commitCandidateItem(matched)
            return res.shouldLearn ? res.pinyinKey : ""
        }
        if let matched = expandedCandidateItems(limit: 120).first(where: { $0.text == word }) {
            let res = commitCandidateItem(matched)
            return res.shouldLearn ? res.pinyinKey : ""
        }
        // 兜底：若外部传入非候选词条
        if word.allSatisfy({ $0.isASCII }) || fullConsumeCandidates.contains(word) {
            clear()
            return ""
        }
        let count = word.count
        if bestSegments.isEmpty || count >= bestSegments.count {
            let fullPy = letters.replacingOccurrences(of: "'", with: "")
            clear()
            return fullPy
        }
        let consumedSegs = Array(bestSegments.prefix(count))
        let consumedLetters = consumedSegs.reduce(0) { $0 + $1.count }
        let fallbackItem = GoutouCandidateItem(
            text: word,
            consumedInputCount: consumedLetters,
            consumedSegments: consumedSegs,
            source: .prefixPhrase,
            consumesAllInput: consumedLetters >= pureLetterCount,
            allowsFrequencyLearning: true,
            learnPinyinKey: consumedSegs.joined(),
            learnDigitKey: nil
        )
        let res = commitCandidateItem(fallbackItem)
        return res.shouldLearn ? res.pinyinKey : ""
    }

    func flushText() -> String? {
        guard !letters.isEmpty else { return nil }
        if let first = candidateItems.first {
            _ = commitCandidateItem(first)
            return first.text
        }
        let clean = letters.replacingOccurrences(of: "'", with: "")
        let text = candidates.first ?? clean
        clear()
        return text
    }

    private func refresh() {
        inputRevision &+= 1
        guard !letters.isEmpty else {
            candidates = []
            candidateItems = []
            composingDisplay = ""
            bestSegments = []
            fullConsumeCandidates = []
            return
        }
        let state = table.weTypeFullPinyinState(rawPinyin: letters, limit: 28)
        composingDisplay = state.pinyinDisplay
        candidates = state.candidates
        candidateItems = state.candidateItems
        bestSegments = state.bestSegments
        fullConsumeCandidates = state.fullConsumeCandidates
    }
}
