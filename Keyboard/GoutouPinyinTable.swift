import Foundation

/// 九键拼音词库：两份打进 bundle 的 TSV（见 `tools/fetch-pinyin-data.py`）。
///
/// - `pinyin-chars.tsv`：`ni\t你呢尼泥拟逆…` —— 单个音节 → 候选汉字（按词频排序）
/// - `pinyin-words.tsv`：`nihao\t你好` —— 整串拼音 → 候选词（按词频排序）
///
/// 九键的匹配过程：**按键数字串 → 切成所有可能的拼音组合 → 查表出候选**。
/// 比如 64426 能切成 ni+hao，于是出「你好」；切不出来就没有候选。
/// 这是九键输入法的标准做法，比按单字拼音精确匹配可用的多。
final class GoutouPinyinTable {

    /// 键盘里用的那一份（懒加载，第一次访问时读 bundle）。
    static let shared = GoutouPinyinTable.loadFromBundle()

    private(set) var syllableSet: Set<String> = []
    /// 数字串 → 可能对应的音节（26 既可能是 an 也可能是 ao）
    private(set) var syllablesByDigits: [String: [String]] = [:]
    /// 数字前缀 → 所有数字串以此开头的合法音节（供微信输入法九宫格实时拼音前缀与左栏音节选择）
    private(set) var syllablesByDigitPrefix: [String: [String]] = [:]
    /// 音节常用度名次（取该音节最常用单字的全局名次，越小越常用）
    private(set) var syllableRank: [String: Int] = [:]
    private(set) var charsTextBySyllable: [String: String] = [:]
    /// 多音字里非首选读法的字（打 shui 时「说 shuì」要排在「水」后面）
    private(set) var secondaryCharsBySyllable: [String: String] = [:]
    private(set) var wordsByPinyin: [String: [String]] = [:]
    /// 有序词库拼音键，用于 O(log N) 前缀二分查找（例如打 nih 即出「你好」）
    private(set) var sortedWordKeys: [String] = []
    /// 高频词简拼索引（声母缩写 → 常见词，例如 nh → 你好、wm → 我们、sm → 什么）
    private(set) var jianpinWords: [String: [(bucket: Int, word: String)]] = [:]
    /// 全局常用度：字 → 名次（越小越常用），用来把不同音节的候选字混排。
    private(set) var charRank: [Character: Int] = [:]
    private(set) var isLoaded = false

    private(set) var syllableCount = 0
    private(set) var wordKeyCount = 0

    init() {}

    static func loadFromBundle() -> GoutouPinyinTable {
        let table = GoutouPinyinTable()
        table.load(
            charsText: bundleText(resource: "pinyin-chars"),
            wordsText: bundleText(resource: "pinyin-words")
        )
        return table
    }

    private static func bundleText(resource: String) -> String? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "tsv") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - 加载

    /// 没显式 `load` 过就自己去 bundle 里读（`init()` 出来的实例走这条路）。
    func loadIfNeeded() {
        guard !isLoaded else { return }
        load(
            charsText: GoutouPinyinTable.bundleText(resource: "pinyin-chars"),
            wordsText: GoutouPinyinTable.bundleText(resource: "pinyin-words")
        )
    }

    func load(charsText: String?, wordsText: String?) {
        guard !isLoaded else { return }
        isLoaded = true

        if let charsText = charsText {
            for line in charsText.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { continue }
                let syllable = String(parts[0])
                guard !syllable.isEmpty else { continue }
                if syllable.hasPrefix("#") {
                    // `#rank` 行：全局常用度排序，不参与音节索引
                    var index = 0
                    for character in parts[1] {
                        if charRank[character] == nil { charRank[character] = index }
                        index += 1
                    }
                    continue
                }
                syllableSet.insert(syllable)
                let groups = parts[1].split(separator: "|", omittingEmptySubsequences: false)
                charsTextBySyllable[syllable] = groups.first.map(String.init) ?? ""
                secondaryCharsBySyllable[syllable] = groups.count > 1 ? String(groups[1]) : ""
                if let digits = GoutouPinyinTable.digits(of: syllable) {
                    syllablesByDigits[digits, default: []].append(syllable)
                }
            }
        }
        syllableCount = syllableSet.count

        // 构建音节常用度名次 & 九键数字前缀索引（不改动 syllablesByDigits 原顺序，保证既有测试 100% 兼容）
        for syl in syllableSet {
            var best = Int.max
            if let chars = charsTextBySyllable[syl] {
                for ch in chars.prefix(4) {
                    if let r = charRank[ch], r < best { best = r }
                }
            }
            syllableRank[syl] = best
            if let digits = GoutouPinyinTable.digits(of: syl) {
                var pref = ""
                for d in digits {
                    pref.append(d)
                    syllablesByDigitPrefix[pref, default: []].append(syl)
                }
            }
        }
        for (pref, list) in syllablesByDigitPrefix {
            syllablesByDigitPrefix[pref] = list.sorted {
                (syllableRank[$0] ?? Int.max) < (syllableRank[$1] ?? Int.max)
            }
        }

        if let wordsText = wordsText {
            for line in wordsText.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { continue }
                let key = String(parts[0])
                guard !key.isEmpty else { continue }
                let words = parts[1].split(separator: "|").map(String.init).filter { !$0.isEmpty }
                if !words.isEmpty { wordsByPinyin[key] = words }
            }
        }
        wordKeyCount = wordsByPinyin.count
        sortedWordKeys = wordsByPinyin.keys.sorted()

        // 为高频词（bucket >= 3）建立轻量简拼索引（例如 nh → 你好，wm → 我们，sm → 什么）
        for key in sortedWordKeys {
            guard let tokens = wordsByPinyin[key] else { continue }
            var highTokens: [(bucket: Int, word: String)] = []
            for tok in tokens {
                if let decoded = GoutouPinyinTable.decode(tok), decoded.bucket >= 3 {
                    highTokens.append(decoded)
                }
            }
            guard !highTokens.isEmpty else { continue }
            let segs = greedySyllables(of: key)
            guard segs.count >= 2 && segs.count <= 4 else { continue }
            let abbr = String(segs.compactMap(\.first))
            guard abbr.count == segs.count else { continue }
            jianpinWords[abbr, default: []].append(contentsOf: highTokens)
        }
        for (abbr, list) in jianpinWords {
            let sorted = list.sorted { $0.bucket > $1.bucket }
            jianpinWords[abbr] = Array(sorted.prefix(12))
        }
    }

    // MARK: - 候选

    /// 按键数字串 → 候选词/字。词优先，然后是最后一个音节的单字（方便一个字一个字打）。
    /// `boundaries` 是用户用「分词」键强制指定的音节边界（数字串下标），切分不许跨过它。
    func candidates(forDigits digits: String, boundaries: Set<Int> = [], limit: Int = 12) -> [String] {
        loadIfNeeded()
        guard isLoaded, !digits.isEmpty, limit > 0 else { return [] }

        let splits = split(Array(digits), boundaries: boundaries)
        guard !splits.isEmpty else { return [] }

        var result: [String] = []
        var seen = Set<String>()
        func add(_ items: [String]) {
            for item in items where result.count < limit && !seen.contains(item) {
                seen.insert(item)
                result.append(item)
            }
        }

        // 词：跨切分汇总后按「频次档位」排。不这样排，打 244326 会因为先切出
        // chi+dao 而把「赤道」摆在「吃饭」前面。
        var words: [(bucket: Int, word: String)] = []
        var wordSeen = Set<String>()
        for segments in splits {
            for token in wordsByPinyin[segments.joined()] ?? [] {
                guard let decoded = GoutouPinyinTable.decode(token), !wordSeen.contains(decoded.word) else { continue }
                wordSeen.insert(decoded.word)
                words.append(decoded)
            }
        }
        words.sort { $0.bucket > $1.bucket }

        // 单字：把每种切分的末音节候选字汇到一起，按**全局常用度**排序。
        // 这样 64（mi / ni 都成立）先出「你」而不是先出一串「米密秘」。
        var pool: [(secondary: Int, character: Character)] = []
        var poolSeen = Set<Character>()
        for segments in splits {
            let syllable = segments.count == 1 ? segments[0] : (segments.last ?? "")
            let groups = [(0, charsTextBySyllable[syllable] ?? ""), (1, secondaryCharsBySyllable[syllable] ?? "")]
            for (flag, text) in groups {
                for character in text where !poolSeen.contains(character) {
                    poolSeen.insert(character)
                    pool.append((flag, character))
                }
            }
        }
        pool.sort {
            $0.secondary == $1.secondary
                ? (charRank[$0.character] ?? Int.max) < (charRank[$1.character] ?? Int.max)
                : $0.secondary < $1.secondary
        }
        let poolChars = pool.map { String($0.character) }

        // 单音节输入（64、426）先把字摆出来——用户这时候要的是单字；
        // 多音节输入（64426）先摆词——这时候要的是「你好」。
        if (splits.first?.count ?? 0) == 1 {
            add(poolChars)
            add(words.map(\.word))
        } else {
            add(words.map(\.word))
            add(poolChars)
        }
        return result
    }

    /// 中文 26 键全拼候选：支持完整词条、多音节切分、声母前缀联想与单字常用度排序。
    func candidates(forPinyin rawPinyin: String, limit: Int = 18) -> [String] {
        loadIfNeeded()
        let pinyin = rawPinyin.lowercased().filter { $0 >= "a" && $0 <= "z" }
        guard isLoaded, !pinyin.isEmpty, limit > 0 else { return [] }

        var result: [String] = []
        var seen = Set<String>()
        func add(_ items: [String]) {
            for item in items where result.count < limit && !seen.contains(item) {
                seen.insert(item)
                result.append(item)
            }
        }

        // 1. 精确整串拼音词匹配（优先按词频降序）
        if let tokens = wordsByPinyin[pinyin] {
            let decoded = tokens.compactMap(GoutouPinyinTable.decode).sorted { $0.bucket > $1.bucket }
            add(decoded.map(\.word))
        }

        // 2. 精确单音节单字（按常用度）
        if syllableSet.contains(pinyin) {
            let primary = (charsTextBySyllable[pinyin] ?? "").map(String.init)
            let secondary = (secondaryCharsBySyllable[pinyin] ?? "").map(String.init)
            add(primary)
            add(secondary)
        }

        // 3. 多音节切分（例如 "nihao" -> ["ni","hao"] 或 "woxiangni" -> ["wo","xiang","ni"]）
        let splits = splitPinyin(Array(pinyin))
        if !splits.isEmpty {
            var words: [(bucket: Int, word: String)] = []
            var wordSeen = Set<String>()
            for segs in splits {
                for token in wordsByPinyin[segs.joined()] ?? [] {
                    guard let d = GoutouPinyinTable.decode(token), !wordSeen.contains(d.word) else { continue }
                    wordSeen.insert(d.word)
                    words.append(d)
                }
            }
            words.sort { $0.bucket > $1.bucket }
            add(words.map(\.word))

            // 末音节单字兜底
            if let lastSyllable = splits.first?.last {
                add((charsTextBySyllable[lastSyllable] ?? "").map(String.init))
            }
        }

        // 4. 声母/前缀联想（例如打 "zh"、"sh"、"n" 时即时给高频单字，打字不空栏）
        if result.count < limit {
            var prefixChars: [(rank: Int, ch: Character)] = []
            var chSeen = Set<Character>()
            for syl in syllableSet where syl.hasPrefix(pinyin) {
                for ch in (charsTextBySyllable[syl] ?? "").prefix(6) where !chSeen.contains(ch) {
                    chSeen.insert(ch)
                    prefixChars.append((charRank[ch] ?? Int.max, ch))
                }
            }
            prefixChars.sort { $0.rank < $1.rank }
            add(prefixChars.map { String($0.ch) })
        }

        // 5. 词条前缀联想（例如打 "niha" 联想 "nihao"）
        if result.count < limit && pinyin.count >= 2 {
            var prefixWords: [(bucket: Int, word: String)] = []
            for (key, tokens) in wordsByPinyin where key.hasPrefix(pinyin) {
                if let first = tokens.first, let d = GoutouPinyinTable.decode(first) {
                    prefixWords.append(d)
                }
                if prefixWords.count >= 24 { break }
            }
            prefixWords.sort { $0.bucket > $1.bucket }
            add(prefixWords.map(\.word))
        }

        return result
    }

    /// 把拉丁拼音字母串切成所有合法音节组合（长音节优先）。
    func splitPinyin(_ letters: [Character], maxResults: Int = 24) -> [[String]] {
        guard isLoaded, !letters.isEmpty else { return [] }
        var results: [[String]] = []
        var stack: [String] = []

        func walk(_ index: Int) {
            guard results.count < maxResults else { return }
            guard index < letters.count else {
                results.append(stack)
                return
            }
            var chunk = ""
            var cursor = index
            var matches: [(end: Int, syl: String)] = []
            while cursor < letters.count, cursor - index < 6 {
                chunk.append(letters[cursor])
                cursor += 1
                if syllableSet.contains(chunk) {
                    matches.append((cursor, chunk))
                }
            }
            for entry in matches.reversed() {
                stack.append(entry.syl)
                walk(entry.end)
                stack.removeLast()
                if results.count >= maxResults { return }
            }
        }
        walk(0)
        return results
    }

    /// 词条存的是「词 + 一位频次档位」，这里拆开。
    static func decode(_ token: String) -> (bucket: Int, word: String)? {
        guard token.count > 1, let last = token.last, let bucket = last.wholeNumberValue else { return nil }
        return (bucket, String(token.dropLast()))
    }

    /// 给测试和调试用：这个音节有没有候选字。
    func hasSyllable(_ syllable: String) -> Bool {
        loadIfNeeded()
        return syllableSet.contains(syllable)
    }

    /// 这个整串拼音有没有对应词。
    func hasWord(_ pinyin: String) -> Bool {
        loadIfNeeded()
        return wordsByPinyin[pinyin] != nil
    }

    /// 把一个数字串切成所有可能的拼音组合（最多 maxResults 种，够用且不会爆）。
    ///
    /// 例：`64426` → `["ni", "hao"]`；`26` 既可以切成 `an` 也可以切成 `ao`，两种都算。
    /// **长的音节优先**：不这样排，`嗯/呣` 这种单字母音节（m/n/o）会把
    /// `meiguanxi` 切成 `m+di+gu+a+m+xi`，把结果额度用光，真正的分段反而排不进来。
    func split(_ digits: [Character], maxResults: Int = 64, boundaries: Set<Int> = []) -> [[String]] {
        guard isLoaded else { return [] }
        var results: [[String]] = []
        var stack: [String] = []
        let cuts = boundaries.filter { $0 > 0 && $0 < digits.count }.sorted()

        func walk(_ index: Int) {
            guard results.count < maxResults else { return }
            guard index < digits.count else {
                results.append(stack)
                return
            }
            // 人工分词边界：这个音节最多只能长到下一个边界
            let limit = cuts.first(where: { $0 > index }) ?? digits.count
            var chunk = ""
            var cursor = index
            var reachable: [(end: Int, options: [String])] = []
            // 拼音音节最长 6 个字母（zhuang / chuang）
            while cursor < digits.count, cursor < limit, cursor - index < 7 {
                chunk.append(digits[cursor])
                cursor += 1
                if let options = syllablesByDigits[chunk] {
                    reachable.append((cursor, options))
                }
            }
            for entry in reachable.reversed() {
                for option in entry.options {
                    stack.append(option)
                    walk(entry.end)
                    stack.removeLast()
                    if results.count >= maxResults { return }
                }
            }
        }
        walk(0)
        return results
    }

    /// 拼音 → 九键数字（和 Android 那份 group 表一致，ü 写作 v 走 8 键）。
    static func digits(of pinyin: String) -> String? {
        var result = ""
        for character in pinyin.lowercased() {
            guard let digit = digitMap[character] else { return nil }
            result.append(digit)
        }
        return result.isEmpty ? nil : result
    }

    private static let digitMap: [Character: Character] = [
        "a": "2", "b": "2", "c": "2",
        "d": "3", "e": "3", "f": "3",
        "g": "4", "h": "4", "i": "4",
        "j": "5", "k": "5", "l": "5",
        "m": "6", "n": "6", "o": "6",
        "p": "7", "q": "7", "r": "7", "s": "7",
        "t": "8", "u": "8", "v": "8",
        "w": "9", "x": "9", "y": "9", "z": "9",
    ]

    private static let digitFallbackLetter: [Character: String] = [
        "2": "a", "3": "d", "4": "h", "5": "j",
        "6": "n", "7": "s", "8": "t", "9": "w",
    ]

    // MARK: - 微信输入法（WeType）实时拼音、左栏音节选择与前缀联想

    struct WeTypeNineKeyResult {
        /// 永远为纯拼音字母（含 `'` 分隔），绝不回落成原始数字串。
        let pinyinDisplay: String
        /// 纯汉字候选列表（绝不含数字）。
        let candidates: [String]
        /// 九宫格左侧拼音栏可选音节（如 `64` → `["ni", "mi", "n", "m", "o"]`）。
        let syllableOptions: [String]
        /// 最优切分音节（供部分上屏时精确扣除数字位数）。
        let bestSegments: [String]
    }

    struct WeTypeFullPinyinResult {
        let pinyinDisplay: String
        let candidates: [String]
        let bestSegments: [String]
    }

    /// 贪心最长音节切分（用于构建轻量简拼索引）。
    func greedySyllables(of pinyin: String) -> [String] {
        let chars = Array(pinyin)
        var out: [String] = []
        var i = 0
        while i < chars.count {
            var matchedLen = 0
            var matchedSyl = ""
            let maxLen = min(6, chars.count - i)
            var len = maxLen
            while len >= 1 {
                let sub = String(chars[i..<(i + len)])
                if syllableSet.contains(sub) {
                    matchedLen = len
                    matchedSyl = sub
                    break
                }
                len -= 1
            }
            if matchedLen > 0 {
                out.append(matchedSyl)
                i += matchedLen
            } else {
                return []
            }
        }
        return out
    }

    /// O(log N) 二分前缀查词（例如 `"nih"` → `你好`、`"shenm"` → `什么`）。
    func wordsWithPrefix(_ prefix: String, limit: Int = 24) -> [(bucket: Int, word: String)] {
        guard !prefix.isEmpty, !sortedWordKeys.isEmpty else { return [] }
        var lo = 0
        var hi = sortedWordKeys.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if sortedWordKeys[mid] < prefix {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var found: [(bucket: Int, keyLen: Int, word: String)] = []
        var seen = Set<String>()
        var idx = lo
        var scanned = 0
        while idx < sortedWordKeys.count && scanned < 96 {
            let key = sortedWordKeys[idx]
            if !key.hasPrefix(prefix) { break }
            if let tokens = wordsByPinyin[key] {
                for tok in tokens.prefix(4) {
                    if let d = GoutouPinyinTable.decode(tok), !seen.contains(d.word) {
                        seen.insert(d.word)
                        found.append((d.bucket, key.count, d.word))
                    }
                }
            }
            idx += 1
            scanned += 1
        }
        found.sort {
            if $0.bucket != $1.bucket { return $0.bucket > $1.bucket }
            return $0.keyLen < $1.keyLen
        }
        return found.prefix(limit).map { ($0.bucket, $0.word) }
    }

    /// 九宫格左侧拼音栏：列出当前数字串首音节的所有合法拼音（按常用度排序，绝无数字）。
    func leadingSyllableOptions(forDigits digits: String, boundaries: Set<Int> = []) -> [String] {
        loadIfNeeded()
        guard isLoaded, !digits.isEmpty else { return [] }

        let chars = Array(digits)
        let firstCut = boundaries.filter { $0 > 0 && $0 < chars.count }.min() ?? chars.count
        let maxLen = min(firstCut, chars.count, 6)

        var scored: [(priority: Int, rank: Int, syl: String)] = []
        var seen = Set<String>()

        // 1. 完整合法音节（优先能匹配多音节词或更长音节的，按常用度排）
        let fullSplits = split(chars, maxResults: 40, boundaries: boundaries)
        let fullFirstSet = Set(fullSplits.compactMap(\.first))

        for len in stride(from: maxLen, through: 1, by: -1) {
            let subDigits = String(chars[0..<len])
            if let exactList = syllablesByDigits[subDigits] {
                let sortedExact = exactList.sorted { (syllableRank[$0] ?? Int.max) < (syllableRank[$1] ?? Int.max) }
                for syl in sortedExact where !seen.contains(syl) {
                    seen.insert(syl)
                    let inFull = fullFirstSet.contains(syl)
                    let prio = inFull ? (len >= 2 ? 0 : 1) : (len >= 2 ? 2 : 3)
                    scored.append((prio, syllableRank[syl] ?? Int.max, syl))
                }
            }
        }

        // 2. 合法声母/前缀（例如按 4 出 h/g，按 74 补 sh，按 94 补 zh，按 24 补 ch，按 6 补 n/m）
        let prefixMax = min(maxLen, 3)
        for len in stride(from: prefixMax, through: 1, by: -1) {
            let subDigits = String(chars[0..<len])
            if let matchingSyls = syllablesByDigitPrefix[subDigits] {
                var prefBestRank: [String: Int] = [:]
                for syl in matchingSyls {
                    let p = String(syl.prefix(len))
                    let r = syllableRank[syl] ?? Int.max
                    if let cur = prefBestRank[p] {
                        if r < cur { prefBestRank[p] = r }
                    } else {
                        prefBestRank[p] = r
                    }
                }
                let sortedPrefs = prefBestRank.sorted { $0.value < $1.value }
                for (p, r) in sortedPrefs where !seen.contains(p) {
                    seen.insert(p)
                    scored.append((len == 2 ? 1 : 4, r, p))
                }
            }
        }

        scored.sort {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            return $0.syl < $1.syl
        }
        return Array(scored.prefix(12).map(\.syl))
    }

    /// 将任意未拼完的尾段数字（如 `4`、`74`、`42`）转为最常用的合法拼音前缀（纯字母，绝不出数字）。
    private func bestPartialPinyin(forDigits tail: String) -> String {
        guard !tail.isEmpty else { return "" }
        if let list = syllablesByDigitPrefix[tail], let top = list.first {
            return String(top.prefix(tail.count))
        }
        // 拆成多段合法前缀兜底
        var out: [String] = []
        let chars = Array(tail)
        var i = 0
        while i < chars.count {
            var matched = false
            let maxLen = min(4, chars.count - i)
            var len = maxLen
            while len >= 1 {
                let sub = String(chars[i..<(i + len)])
                if let list = syllablesByDigitPrefix[sub], let top = list.first {
                    out.append(String(top.prefix(len)))
                    i += len
                    matched = true
                    break
                }
                len -= 1
            }
            if !matched {
                out.append(GoutouPinyinTable.digitFallbackLetter[chars[i]] ?? "a")
                i += 1
            }
        }
        return out.joined(separator: "'")
    }

    /// 微信输入法九宫格统一实时计算：始终展示清晰拼音、左栏音节、纯汉字候选（绝无数字）。
    func weTypeNineKeyState(
        digits: String,
        lockedFirstSyllable: String? = nil,
        boundaries: Set<Int> = [],
        limit: Int = 28
    ) -> WeTypeNineKeyResult {
        loadIfNeeded()
        guard isLoaded, !digits.isEmpty else {
            return WeTypeNineKeyResult(pinyinDisplay: "", candidates: [], syllableOptions: [], bestSegments: [])
        }

        let chars = Array(digits)
        let options = leadingSyllableOptions(forDigits: digits, boundaries: boundaries)

        func matchesLock(_ firstSeg: String) -> Bool {
            guard let locked = lockedFirstSyllable, !locked.isEmpty else { return true }
            if syllableSet.contains(locked) {
                return firstSeg == locked
            }
            return firstSeg.hasPrefix(locked)
        }

        // 1. 先求完整切分
        var fullSplits = split(chars, maxResults: 56, boundaries: boundaries)
        if let locked = lockedFirstSyllable, !locked.isEmpty {
            fullSplits = fullSplits.filter { segs in
                guard let first = segs.first else { return false }
                return matchesLock(first)
            }
        }

        // 为完整切分打分：命中高频词优先，其次音节更紧凑 + 单字更常用
        func scoreSplit(_ segs: [String]) -> (wordBucket: Int, segCount: Int, rankSum: Int) {
            let joined = segs.joined()
            var maxBucket = 0
            if let tokens = wordsByPinyin[joined] {
                for tok in tokens {
                    if let d = GoutouPinyinTable.decode(tok), d.bucket > maxBucket {
                        maxBucket = d.bucket
                    }
                }
            }
            let rankSum = segs.reduce(0) { $0 + min(syllableRank[$1] ?? 15000, 15000) }
            return (maxBucket, segs.count, rankSum)
        }

        let sortedFull = fullSplits.sorted { a, b in
            let sa = scoreSplit(a)
            let sb = scoreSplit(b)
            if sa.wordBucket != sb.wordBucket { return sa.wordBucket > sb.wordBucket }
            if sa.segCount != sb.segCount { return sa.segCount < sb.segCount }
            return sa.rankSum < sb.rankSum
        }

        var pinyinDisplay = ""
        var bestSegments: [String] = []
        var prefixJoinedPaths: [String] = []
        var firstSyllablesForChars: [String] = []

        if let best = sortedFull.first {
            bestSegments = best
            pinyinDisplay = best.joined(separator: "'")
            for segs in sortedFull.prefix(12) {
                prefixJoinedPaths.append(segs.joined())
                if let f = segs.first { firstSyllablesForChars.append(f) }
            }
        } else {
            // 没有完整切分（例如刚打 `644` = ni'h、`74366` = shen'm、`4` = h）：
            // 从最长合法完整前缀 + 尾段合法拼音前缀拼接！
            var foundPrefixSplits: [[String]] = []
            var matchedPrefixLen = 0
            if chars.count > 1 {
                for prefixLen in stride(from: chars.count - 1, through: 1, by: -1) {
                    let subChars = Array(chars[0..<prefixLen])
                    let subBounds = boundaries.filter { $0 < prefixLen }
                    var subSplits = split(subChars, maxResults: 24, boundaries: subBounds)
                    if let locked = lockedFirstSyllable, !locked.isEmpty {
                        subSplits = subSplits.filter { segs in
                            guard let first = segs.first else { return false }
                            return matchesLock(first)
                        }
                    }
                    if !subSplits.isEmpty {
                        foundPrefixSplits = subSplits.sorted { a, b in
                            let sa = scoreSplit(a)
                            let sb = scoreSplit(b)
                            if sa.wordBucket != sb.wordBucket { return sa.wordBucket > sb.wordBucket }
                            if sa.segCount != sb.segCount { return sa.segCount < sb.segCount }
                            return sa.rankSum < sb.rankSum
                        }
                        matchedPrefixLen = prefixLen
                        break
                    }
                }
            }

            if !foundPrefixSplits.isEmpty {
                let tailDigits = String(chars[matchedPrefixLen..<chars.count])
                let tailPinyin = bestPartialPinyin(forDigits: tailDigits)
                let bestPre = foundPrefixSplits[0]
                bestSegments = bestPre + [tailPinyin]
                pinyinDisplay = (bestPre + [tailPinyin]).joined(separator: "'")

                // 用前几个前缀切分 × 尾段候选拼音前缀做词库联想（例如 644 -> nih -> 你好！）
                let tailPrefixes: [String]
                if let list = syllablesByDigitPrefix[tailDigits] {
                    var seenTail = Set<String>()
                    var arr: [String] = []
                    for syl in list {
                        let p = String(syl.prefix(tailDigits.count))
                        if !seenTail.contains(p) {
                            seenTail.insert(p)
                            arr.append(p)
                            if arr.count >= 4 { break }
                        }
                    }
                    tailPrefixes = arr
                } else {
                    tailPrefixes = [tailPinyin.replacingOccurrences(of: "'", with: "")]
                }

                for segs in foundPrefixSplits.prefix(6) {
                    if let f = segs.first { firstSyllablesForChars.append(f) }
                    let base = segs.joined()
                    for tp in tailPrefixes {
                        prefixJoinedPaths.append(base + tp)
                    }
                }
            } else {
                // 纯前缀（例如单按 `4`、`7`、`9` 或锁了 `sh`）：
                let chosenPrefix: String
                if let locked = lockedFirstSyllable, !locked.isEmpty {
                    chosenPrefix = locked
                } else {
                    chosenPrefix = bestPartialPinyin(forDigits: digits)
                }
                pinyinDisplay = chosenPrefix
                bestSegments = [chosenPrefix]
                prefixJoinedPaths.append(chosenPrefix.replacingOccurrences(of: "'", with: ""))
            }
        }

        // 2. 汇总纯汉字候选（严格屏蔽数字字符）
        var result: [String] = []
        var seen = Set<String>()
        func add(_ items: [String]) {
            for item in items where result.count < limit && !seen.contains(item) {
                guard !item.isEmpty, !item.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "'") }) else { continue }
                seen.insert(item)
                result.append(item)
            }
        }

        // 2a. 精确整词（按频次降序）
        var exactWords: [(bucket: Int, word: String)] = []
        var wordSeen = Set<String>()
        for segs in sortedFull {
            for tok in wordsByPinyin[segs.joined()] ?? [] {
                if let d = GoutouPinyinTable.decode(tok), !wordSeen.contains(d.word) {
                    wordSeen.insert(d.word)
                    exactWords.append(d)
                }
            }
        }
        exactWords.sort { $0.bucket > $1.bucket }

        // 2b. 单字池（按常用度排序：单音节输入取当前音节，多音节输入取首音节以便逐字上屏）
        var charPool: [(secondary: Int, ch: Character)] = []
        var charSeen = Set<Character>()
        var targetSyllables = firstSyllablesForChars
        if targetSyllables.isEmpty {
            if let locked = lockedFirstSyllable, !locked.isEmpty {
                if syllableSet.contains(locked) {
                    targetSyllables = [locked]
                } else {
                    targetSyllables = (syllablesByDigitPrefix[digits] ?? []).filter { $0.hasPrefix(locked) }
                }
            } else {
                targetSyllables = Array((syllablesByDigitPrefix[digits] ?? []).prefix(12))
            }
        }
        var uniqueSyls: [String] = []
        var sylSeen = Set<String>()
        for s in targetSyllables where !sylSeen.contains(s) {
            sylSeen.insert(s)
            uniqueSyls.append(s)
        }
        for syl in uniqueSyls {
            let groups = [(0, charsTextBySyllable[syl] ?? ""), (1, secondaryCharsBySyllable[syl] ?? "")]
            for (flag, text) in groups {
                for ch in text where !charSeen.contains(ch) {
                    charSeen.insert(ch)
                    charPool.append((flag, ch))
                }
            }
        }
        charPool.sort {
            $0.secondary == $1.secondary
                ? (charRank[$0.ch] ?? Int.max) < (charRank[$1.ch] ?? Int.max)
                : $0.secondary < $1.secondary
        }
        let orderedChars = charPool.map { String($0.ch) }

        // 2c. 前缀联想整词（例如 644 -> nih -> 你好，74366 -> shenm -> 什么）
        var prefixWords: [(bucket: Int, word: String)] = []
        var pWordSeen = Set<String>()
        for path in prefixJoinedPaths.prefix(6) where path.count >= 2 {
            for item in wordsWithPrefix(path, limit: 10) where !pWordSeen.contains(item.word) {
                pWordSeen.insert(item.word)
                prefixWords.append(item)
            }
        }
        prefixWords.sort { $0.bucket > $1.bucket }

        // 2d. 九键简拼联想（2~4 位数字时，如 76=sm → 什么、969=zmy → 怎么样）
        var jpWords: [(bucket: Int, word: String)] = []
        if digits.count >= 2 && digits.count <= 4 && lockedFirstSyllable == nil {
            let abbrs = digitJianpinCombinations(chars, maxCount: 24)
            var jpSeen = Set<String>()
            for abbr in abbrs {
                for item in jianpinWords[abbr] ?? [] where !jpSeen.contains(item.word) {
                    jpSeen.insert(item.word)
                    jpWords.append(item)
                }
            }
            jpWords.sort { $0.bucket > $1.bucket }
        }

        // 按输入形态排最优顺序
        let isSingleSyllableExact = (sortedFull.first?.count == 1)
        let isSingleDigit = (digits.count == 1)
        if isSingleDigit {
            add(orderedChars)
            add(prefixWords.map(\.word))
        } else if isSingleSyllableExact {
            // 单音节（如 64=ni）：先出最常用单字（你、呢…），再出同音词、简拼词、前缀联想词
            add(Array(orderedChars.prefix(8)))
            add(exactWords.map(\.word))
            add(Array(jpWords.prefix(4).map(\.word)))
            add(Array(prefixWords.prefix(6).map(\.word)))
            add(orderedChars)
        } else {
            // 多音节或带尾段前缀（如 64426=ni'hao、644=ni'h）：先出整词，再出前缀联想词，再出简拼与首音节单字
            add(exactWords.map(\.word))
            add(prefixWords.map(\.word))
            add(Array(jpWords.prefix(4).map(\.word)))
            add(orderedChars)
        }

        return WeTypeNineKeyResult(
            pinyinDisplay: pinyinDisplay,
            candidates: result,
            syllableOptions: options,
            bestSegments: bestSegments
        )
    }

    private func digitJianpinCombinations(_ digits: [Character], maxCount: Int) -> [String] {
        var acc: [String] = [""]
        for d in digits {
            let letters = NineKeyMapper.group(for: d)
            guard !letters.isEmpty else { return [] }
            var next: [String] = []
            for prefix in acc {
                for ch in letters {
                    next.append(prefix + String(ch))
                    if next.count >= maxCount { break }
                }
                if next.count >= maxCount { break }
            }
            acc = next
        }
        return acc
    }

    /// 微信输入法 26 键全拼统一实时计算：支持 `'` 人工分词、前缀切分显示（`ni'h`）、前缀词联想与简拼！
    func weTypeFullPinyinState(rawPinyin: String, limit: Int = 28) -> WeTypeFullPinyinResult {
        loadIfNeeded()
        let cleaned = rawPinyin.lowercased().filter { ($0 >= "a" && $0 <= "z") || $0 == "'" }
        guard isLoaded, !cleaned.isEmpty else {
            return WeTypeFullPinyinResult(pinyinDisplay: "", candidates: [], bestSegments: [])
        }

        // 按人工分词 `'` 拆成段，各自做前缀感知切分
        let rawChunks = cleaned.split(separator: "'", omittingEmptySubsequences: true).map(String.init)
        guard !rawChunks.isEmpty else {
            return WeTypeFullPinyinResult(pinyinDisplay: cleaned, candidates: [], bestSegments: [])
        }

        var displaySegments: [String] = []
        var hasTrailingPartial = false

        for (idx, chunk) in rawChunks.enumerated() {
            let flex = splitPinyinFlexible(Array(chunk))
            displaySegments.append(contentsOf: flex.complete)
            if !flex.partial.isEmpty {
                displaySegments.append(flex.partial)
                if idx == rawChunks.count - 1 {
                    hasTrailingPartial = true
                }
            }
        }

        let joinedLetters = rawChunks.joined()
        let pinyinDisplay = displaySegments.joined(separator: "'")

        var result: [String] = []
        var seen = Set<String>()
        func add(_ items: [String]) {
            for item in items where result.count < limit && !seen.contains(item) {
                guard !item.isEmpty, !item.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "'") }) else { continue }
                seen.insert(item)
                result.append(item)
            }
        }

        // 1. 精确整词匹配（含多音节切分）
        if let tokens = wordsByPinyin[joinedLetters] {
            let decoded = tokens.compactMap(GoutouPinyinTable.decode).sorted { $0.bucket > $1.bucket }
            add(decoded.map(\.word))
        }

        // 2. 完整单音节单字（如打 ni、hao）
        if !hasTrailingPartial && displaySegments.count == 1 && syllableSet.contains(joinedLetters) {
            let primary = (charsTextBySyllable[joinedLetters] ?? "").map(String.init)
            let secondary = (secondaryCharsBySyllable[joinedLetters] ?? "").map(String.init)
            add(primary)
            add(secondary)
        }

        // 3. 多音节词组（非单音节时）
        if !hasTrailingPartial && displaySegments.count > 1 {
            let multiSplits = splitPinyin(Array(joinedLetters), maxResults: 16)
            var words: [(bucket: Int, word: String)] = []
            var wSeen = Set<String>()
            for segs in multiSplits {
                for tok in wordsByPinyin[segs.joined()] ?? [] {
                    if let d = GoutouPinyinTable.decode(tok), !wSeen.contains(d.word) {
                        wSeen.insert(d.word)
                        words.append(d)
                    }
                }
            }
            words.sort { $0.bucket > $1.bucket }
            add(words.map(\.word))
        }

        // 4. 前缀词联想（O(log N)，例如 nih → 你好、wox → 我想、nihaom → 你好吗）
        if joinedLetters.count >= 2 {
            let prefWords = wordsWithPrefix(joinedLetters, limit: 14)
            add(prefWords.map(\.word))
        }

        // 5. 简拼联想（如 nh → 你好、wm → 我们、sm → 什么、zmy → 怎么样）
        if joinedLetters.count >= 2 && joinedLetters.count <= 4,
           let jp = jianpinWords[joinedLetters] {
            add(jp.map(\.word))
        }

        // 6. 首音节单字（便于逐字上屏：打 woxiangni 点「我」只消 wo，留 xiangni）
        if let firstSyl = displaySegments.first, syllableSet.contains(firstSyl) {
            let primary = (charsTextBySyllable[firstSyl] ?? "").map(String.init)
            let secondary = (secondaryCharsBySyllable[firstSyl] ?? "").map(String.init)
            add(primary)
            add(secondary)
        }

        // 7. 声母/单音节前缀单字（如打 zh、sh、n 时即时给高频单字）
        if result.count < limit {
            let target = displaySegments.first ?? joinedLetters
            var prefixChars: [(rank: Int, ch: Character)] = []
            var chSeen = Set<Character>()
            for syl in syllableSet where syl.hasPrefix(target) {
                for ch in (charsTextBySyllable[syl] ?? "").prefix(6) where !chSeen.contains(ch) {
                    chSeen.insert(ch)
                    prefixChars.append((charRank[ch] ?? Int.max, ch))
                }
            }
            prefixChars.sort { $0.rank < $1.rank }
            add(prefixChars.map { String($0.ch) })
        }

        return WeTypeFullPinyinResult(
            pinyinDisplay: pinyinDisplay,
            candidates: result,
            bestSegments: displaySegments
        )
    }

    /// 前缀感知 26 键切分：例如 `"nih"` → `(["ni"], "h")`，`"woxiangn"` → `(["wo", "xiang"], "n")`。
    func splitPinyinFlexible(_ letters: [Character]) -> (complete: [String], partial: String) {
        guard isLoaded, !letters.isEmpty else { return ([], "") }
        if let exact = splitPinyin(letters, maxResults: 1).first {
            return (exact, "")
        }
        // 从最长合法前缀向短回退，拆出已完成音节 + 未完成尾段
        for prefixLen in stride(from: letters.count - 1, through: 1, by: -1) {
            if let exact = splitPinyin(Array(letters[0..<prefixLen]), maxResults: 1).first {
                let tail = String(letters[prefixLen..<letters.count])
                return (exact, tail)
            }
        }
        return ([], String(letters))
    }
}
