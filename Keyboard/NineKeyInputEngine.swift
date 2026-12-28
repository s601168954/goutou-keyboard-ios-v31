import Foundation

/// 中文九键的输入状态：只维护按过的数字序列。
///
/// 为什么不是字母串：九键的标准做法是按**数字序列**查候选（按 6 4 4 2 6 → 64426 → 你好）。
/// 之前照搬 Android 的"多击生成拼音字母 + 字母精确匹配"，按 6 4 得到的是字母 `mg`，
/// 词库里永远匹配不到，表现出来就是"能打出拼音但不出汉字"。
///
/// 多击循环本身留在 `NineKeyMapper` 里（作为 Android 口径参照），当前输入路径不走它。
final class NineKeyInputEngine {

    private let table: GoutouPinyinTable

    init(table: GoutouPinyinTable = .shared) {
        self.table = table
    }

    /// 按过的数字键序列，例如 `64426`。
    private(set) var digits: String = ""

    /// 人工分词边界：数字串下标，表示「在这个位置之前断开」。
    /// 由「分词」键写入，用于强制音节边界（`64|426` 不许重新组合成别的切法）。
    private(set) var boundaries: Set<Int> = []

    /// 微信输入法九宫格左侧拼音栏手动点选锁定的首音节（例如 64426 里点选 `mi` 锁定首音节为 `mi`）。
    private(set) var lockedSyllable: String?

    /// 实时解码结果缓存：避免同一按键下 `refreshNineKeyView` / `currentComposingInfo` / `commitCandidate` 重复解码 2~4 次造成卡顿！
    private var cachedStateKey: (digits: String, locked: String?, boundaries: Set<Int>, limit: Int)?
    private var cachedStateResult: GoutouPinyinTable.WeTypeNineKeyResult?

    private func invalidateCache() {
        cachedStateKey = nil
        cachedStateResult = nil
    }

    /// 顶部显示的输入串：人工边界处补一个 `'`（`64'426`）。
    var digitsDisplay: String {
        guard !boundaries.isEmpty else { return digits }
        var result = ""
        for (index, character) in digits.enumerated() {
            if boundaries.contains(index), index > 0, index < digits.count { result.append("'") }
            result.append(character)
        }
        return result
    }

    /// 当前数字序列能出的候选词（保留原契约供 NineKeyCheck 回归测试）。
    var candidates: [String] {
        table.candidates(forDigits: digits, boundaries: boundaries)
    }

    /// 顶部那行显示的拼音提示（`64426 · nihao`）。没有能成词的切分就返回空串（保留原契约供 NineKeyCheck）。
    ///
    /// 单音节输入只在毫无歧义时才显示（7484 只有 shui 一种读法 → 显示；
    /// 64 可能是 mi 也可能是 ni → 只显示数字，免得显示的和首选候选对不上）。
    var pinyinHint: String {
        guard !digits.isEmpty else { return "" }
        let splits = table.split(Array(digits), boundaries: boundaries)
        // 能成词的切分优先：人工分词只约束「在哪儿断」，不决定读法
        for segments in splits where segments.count > 1 {
            if table.hasWord(segments.joined()) { return segments.joined(separator: "'") }
        }
        if !boundaries.isEmpty, let first = splits.first {
            return first.joined(separator: "'")
        }
        let singles = Set(splits.filter { $0.count == 1 }.compactMap { $0.first })
        if singles.count == 1 { return singles.first ?? "" }
        return ""
    }

    /// 微信输入法九宫格完整实时状态：永远输出纯字母拼音（绝不暴露数字）、左栏可选拼音音节、纯汉字候选词。
    func weTypeState(limit: Int = 28) -> GoutouPinyinTable.WeTypeNineKeyResult {
        if let key = cachedStateKey,
           let cached = cachedStateResult,
           key.digits == digits,
           key.locked == lockedSyllable,
           key.boundaries == boundaries,
           key.limit >= limit {
            if cached.candidates.count <= limit {
                return cached
            }
            return GoutouPinyinTable.WeTypeNineKeyResult(
                pinyinDisplay: cached.pinyinDisplay,
                candidates: Array(cached.candidates.prefix(limit)),
                syllableOptions: cached.syllableOptions,
                bestSegments: cached.bestSegments
            )
        }
        let result = table.weTypeNineKeyState(
            digits: digits,
            lockedFirstSyllable: lockedSyllable,
            boundaries: boundaries,
            limit: limit
        )
        cachedStateKey = (digits, lockedSyllable, boundaries, limit)
        cachedStateResult = result
        return result
    }

    /// 微信输入法左侧拼音栏点选某个音节：再次点击同一音节可解除锁定。
    func toggleLockedSyllable(_ syllable: String) {
        guard !digits.isEmpty else { return }
        if lockedSyllable == syllable {
            lockedSyllable = nil
        } else {
            lockedSyllable = syllable
        }
        invalidateCache()
    }

    /// 「分词」键：在当前输入末尾钉一条边界；同一个位置再点一次取消。
    func toggleBoundaryAtEnd() {
        guard !digits.isEmpty else { return }
        if boundaries.contains(digits.count) {
            boundaries.remove(digits.count)
        } else {
            boundaries.insert(digits.count)
        }
        invalidateCache()
    }

    /// 只在九键的 2…9 上调用；1 和 0 是独立动作，不进入数字序列。
    func appendDigit(_ key: Character) {
        guard digits.count < 48, !NineKeyMapper.group(for: key).isEmpty else { return }
        digits.append(key)
        invalidateCache()
    }

    /// 有数字序列就吃一位；返回 true 表示被它吃掉了，没轮到删正文。
    @discardableResult
    func deleteBackward() -> Bool {
        guard !digits.isEmpty else { return false }
        digits.removeLast()
        // 越界的边界跟着撤销（删过头就把那条人工分词也去掉）
        boundaries = boundaries.filter { $0 < digits.count }
        if let locked = lockedSyllable, digits.count < locked.count {
            lockedSyllable = nil
        }
        invalidateCache()
        return true
    }

    func clear() {
        digits = ""
        boundaries = []
        lockedSyllable = nil
        invalidateCache()
    }

    /// 微信输入法逐词/逐字上屏：若输入多音节（如 64426 ni'hao）而用户点了单字「你」，只消耗首音节 64，保留 426 继续选「好」！
    func commitCandidate(_ word: String) {
        guard !digits.isEmpty else { return }
        let state = weTypeState(limit: 28)
        let segs = state.bestSegments
        let wordCharCount = word.count

        // 点选词长度覆盖全部音节（或前缀联想整词）→ 整段清空
        if segs.isEmpty || wordCharCount >= segs.count {
            clear()
            return
        }

        // 部分上屏：消耗前 wordCharCount 个音节对应的数字位数
        let consumedDigits = segs.prefix(wordCharCount).reduce(0) { $0 + $1.count }
        if consumedDigits > 0 && consumedDigits < digits.count {
            digits = String(digits.dropFirst(consumedDigits))
            boundaries = Set(boundaries.compactMap { idx in
                let shifted = idx - consumedDigits
                return shifted > 0 && shifted < digits.count ? shifted : nil
            })
            lockedSyllable = nil
            invalidateCache()
        } else {
            clear()
        }
    }

    /// 微信输入法空格/提交上屏：优先取 weType 候选首词，无候选才回退原串。
    func flushWeTypeText() -> String? {
        guard !digits.isEmpty else { return nil }
        let state = weTypeState(limit: 28)
        let text = state.candidates.first ?? (state.pinyinDisplay.isEmpty ? digits : state.pinyinDisplay.replacingOccurrences(of: "'", with: ""))
        clear()
        return text
    }

    /// 把当前数字序列提交出去：有候选取首候选，没有就原样上屏这串数字（保留原契约供 NineKeyCheck）。
    /// 返回 nil 表示本来就没有待上屏的内容。
    func flushText() -> String? {
        guard !digits.isEmpty else { return nil }
        let text = candidates.first ?? digits
        clear()
        return text
    }
}
