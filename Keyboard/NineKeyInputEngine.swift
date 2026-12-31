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

    /// 微信输入法九宫格左侧拼音栏多段连续锁定（例如 54268426 先点 `liao`，左栏立刻切出 `8426` 的 `tian/tiao` 继续选后面的拼音和字！）
    private(set) var lockedSyllables: [String] = []
    /// 当前未锁定位置的可选声母/前缀过滤（如先点 `sh` 或 `zh`）
    private(set) var lockedPrefix: String?
    /// 向后兼容单音节锁定属性
    var lockedSyllable: String? { lockedPrefix ?? lockedSyllables.last }
    /// 左侧栏撤回最后一段锁定的特殊指令标记
    static let undoLockToken = "__undo_lock__"

    /// v5.0.12：每次输入状态变更单调递增的修订号，用于绑定顶栏/点选/空格共享候选快照。
    private(set) var inputRevision: UInt64 = 0

    /// 实时解码结果缓存：避免同一按键下 `refreshNineKeyView` / `currentComposingInfo` / `commitCandidate` 重复解码 2~4 次造成卡顿！
    private var cachedStateKey: (digits: String, locked: [String], prefix: String?, boundaries: Set<Int>, limit: Int)?
    private var cachedStateResult: GoutouPinyinTable.WeTypeNineKeyResult?

    private func invalidateCache() {
        cachedStateKey = nil
        cachedStateResult = nil
        inputRevision &+= 1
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

    /// 微信输入法九宫格完整实时状态：永远输出纯字母拼音（绝不暴露数字）、左栏递进可选拼音音节、纯汉字候选词。
    func weTypeState(limit: Int = 28) -> GoutouPinyinTable.WeTypeNineKeyResult {
        if let key = cachedStateKey,
           let cached = cachedStateResult,
           key.digits == digits,
           key.locked == lockedSyllables,
           key.prefix == lockedPrefix,
           key.boundaries == boundaries,
           key.limit >= limit {
            if cached.candidates.count <= limit {
                return cached
            }
            return GoutouPinyinTable.WeTypeNineKeyResult(
                pinyinDisplay: cached.pinyinDisplay,
                candidates: Array(cached.candidates.prefix(limit)),
                syllableOptions: cached.syllableOptions,
                bestSegments: cached.bestSegments,
                candidateItems: Array(cached.candidateItems.prefix(limit))
            )
        }
        let result = table.weTypeNineKeyState(
            digits: digits,
            lockedSyllables: lockedSyllables,
            lockedPrefix: lockedPrefix,
            boundaries: boundaries,
            limit: limit
        )
        cachedStateKey = (digits, lockedSyllables, lockedPrefix, boundaries, limit)
        cachedStateResult = result
        return result
    }

    /// 微信输入法左侧拼音栏多段连续锁音：
    /// - 点完整音节（如 `liao`）：追加锁定并立刻让左栏展示后续剩余数字的拼音选项，方便直接连选后面的拼音和字！
    /// - 点声母前缀（如 `zh`/`sh`）：过滤当前位音节前缀；
    /// - 点顶部「‹ 已锁音节」回退芯片或再点末位已锁音节：撤销最后一段锁定。
    func toggleLockedSyllable(_ syllable: String) {
        guard !digits.isEmpty else { return }
        if syllable == Self.undoLockToken {
            if lockedPrefix != nil {
                lockedPrefix = nil
            } else if !lockedSyllables.isEmpty {
                lockedSyllables.removeLast()
            }
            invalidateCache()
            return
        }

        let lockedDigitCount = lockedSyllables.reduce(0) { $0 + $1.count }
        let remDigits = String(digits.dropFirst(lockedDigitCount))

        // 全部数字已锁定且再次点击末尾备选音节：切换最后一个已锁音节（再次点相同则撤销）
        if remDigits.isEmpty, let last = lockedSyllables.last {
            if last == syllable {
                lockedSyllables.removeLast()
            } else if table.syllableSet.contains(syllable),
                      let lastDigits = GoutouPinyinTable.digits(of: last),
                      GoutouPinyinTable.digits(of: syllable) == lastDigits {
                lockedSyllables[lockedSyllables.count - 1] = syllable
            }
            lockedPrefix = nil
            invalidateCache()
            return
        }

        // 命中当前未锁定数字串前缀的完整合法音节 → 追加锁定，立即递进到下一音节！
        if table.syllableSet.contains(syllable),
           syllable.count <= remDigits.count,
           GoutouPinyinTable.digits(of: syllable) == String(remDigits.prefix(syllable.count)) {
            lockedSyllables.append(syllable)
            lockedPrefix = nil
            invalidateCache()
            return
        }

        // 声母/前缀过滤
        if lockedPrefix == syllable {
            lockedPrefix = nil
        } else if syllable.count <= remDigits.count,
                  GoutouPinyinTable.digits(of: syllable) == String(remDigits.prefix(syllable.count)) {
            lockedPrefix = syllable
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
        trimLocksToFitDigits()
        invalidateCache()
        return true
    }

    private func trimLocksToFitDigits() {
        var total = lockedSyllables.reduce(0) { $0 + $1.count }
        while total > digits.count, let popped = lockedSyllables.popLast() {
            total -= popped.count
        }
        if let p = lockedPrefix, total + p.count > digits.count {
            lockedPrefix = nil
        }
    }

    func clear() {
        digits = ""
        boundaries = []
        lockedSyllables = []
        lockedPrefix = nil
        invalidateCache()
    }

    /// 词库冷加载完成后失效缓存以便立即重算候选（绝不改动用户输入串）。
    func reloadAfterTableReady() {
        guard !digits.isEmpty else { return }
        invalidateCache()
    }

    /// v5.0.12：按候选自身可核验的原始数字跨度精确上屏，绝不套用其他切分的 `bestSegments` 或无条件清尾！
    @discardableResult
    func commitCandidateItem(_ item: GoutouCandidateItem) -> (pinyinKey: String, digitKey: String?, shouldLearn: Bool) {
        guard !digits.isEmpty else { return ("", nil, false) }
        let totalDigits = digits.count
        let consumedDigits = max(0, min(item.consumedInputCount, totalDigits))
        let shouldLearn = item.allowsFrequencyLearning

        // 覆盖全部数字串（或整串替换词/快捷短语/简拼/前缀补全）→ 清空全部缓冲
        if item.consumesAllInput || consumedDigits <= 0 || consumedDigits >= totalDigits {
            let fullDig = item.learnDigitKey ?? "d:\(digits)"
            let fullPy = item.learnPinyinKey
            clear()
            return (shouldLearn ? fullPy : "", shouldLearn ? fullDig : nil, shouldLearn)
        }

        // 部分上屏：严格按本候选自身消费的 `consumedDigits` 扣除数字、平移人工边界并按数字位数精确弹出已锁音节！
        let consumedPrefixDigits = String(digits.prefix(consumedDigits))
        let digKey = item.learnDigitKey ?? "d:\(consumedPrefixDigits)"
        let pyKey = item.learnPinyinKey.isEmpty ? item.consumedSegments.joined() : item.learnPinyinKey

        digits = String(digits.dropFirst(consumedDigits))
        boundaries = Set(boundaries.compactMap { idx in
            let shifted = idx - consumedDigits
            return shifted > 0 && shifted < digits.count ? shifted : nil
        })

        var remToDrop = consumedDigits
        while remToDrop > 0, let firstLock = lockedSyllables.first {
            if firstLock.count <= remToDrop {
                remToDrop -= firstLock.count
                lockedSyllables.removeFirst()
            } else {
                // 若消费跨度落在已锁音节内部，清空失效锁链避免错位
                lockedSyllables.removeAll()
                remToDrop = 0
                break
            }
        }
        if remToDrop > 0 || lockedPrefix != nil {
            if remToDrop > 0 {
                lockedPrefix = nil
            }
        }
        trimLocksToFitDigits()
        invalidateCache()
        return (shouldLearn ? pyKey : "", shouldLearn ? digKey : nil, shouldLearn)
    }

    /// 微信输入法逐词/逐字上屏：优先按当前候选快照中的精确跨度条目提交，兼容旧字符串调用方。
    @discardableResult
    func commitCandidate(_ word: String) -> (pinyinKey: String, digitKey: String?) {
        guard !digits.isEmpty else { return ("", nil) }
        let state = weTypeState(limit: 28)
        if let matched = state.candidateItems.first(where: { $0.text == word }) {
            let res = commitCandidateItem(matched)
            return (res.pinyinKey, res.digitKey)
        }
        let expanded = weTypeState(limit: 120)
        if let matched = expanded.candidateItems.first(where: { $0.text == word }) {
            let res = commitCandidateItem(matched)
            return (res.pinyinKey, res.digitKey)
        }
        // 兜底：若外部传入非候选列表词条，仍按最优切分保守计算
        let segs = state.bestSegments
        let wordCharCount = word.count
        if segs.isEmpty || wordCharCount >= segs.count {
            let fullPy = state.pinyinDisplay.replacingOccurrences(of: "'", with: "")
            let fullDig = "d:\(digits)"
            clear()
            return (fullPy, fullDig)
        }
        let consumedSegs = Array(segs.prefix(wordCharCount))
        let consumedDigits = consumedSegs.reduce(0) { $0 + $1.count }
        let fallbackItem = GoutouCandidateItem(
            text: word,
            consumedInputCount: consumedDigits,
            consumedSegments: consumedSegs,
            source: .prefixPhrase,
            consumesAllInput: consumedDigits >= digits.count,
            allowsFrequencyLearning: true,
            learnPinyinKey: consumedSegs.joined(),
            learnDigitKey: "d:\(digits.prefix(min(consumedDigits, digits.count)))"
        )
        let res = commitCandidateItem(fallbackItem)
        return (res.pinyinKey, res.digitKey)
    }

    /// 微信输入法空格/提交上屏：优先按首候选自身跨度提交（保留未消费尾部），无候选才回退原串。
    func flushWeTypeText() -> String? {
        guard !digits.isEmpty else { return nil }
        let state = weTypeState(limit: 28)
        if let first = state.candidateItems.first {
            _ = commitCandidateItem(first)
            return first.text
        }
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
