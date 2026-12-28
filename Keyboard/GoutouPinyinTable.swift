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

    /// 可选挂载的 30 万 Pro 词库 & Bigram & 模糊音 & 个人打字高频自学习钩子（保持纯 Foundation 零外部依赖）
    var externalExactLookup: ((String) -> [(bucket: Int, word: String)])?
    var externalPrefixLookup: ((String, Int) -> [(bucket: Int, word: String)])?
    var externalNextWordLookup: ((String, Int) -> [String])?
    var externalFuzzyVariants: ((String) -> [String])?
    var externalUserBoostLookup: ((String, [String]) -> [String])?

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

    /// 日常微信口语高频单字优先表（修正新闻/百科语料中「相>想」「区>去」「持>吃」「马>吗」「亚>呀」「恩缺嗯」「shei缺谁」等反直觉排序）。
    /// 仅作用于实时输入引擎（weTypeNineKeyState / weTypeFullPinyinState），保持既有 NineKeyCheck 契约 100% 兼容。
    private static let spokenTopCharsBySyllable: [String: String] = [
        "de": "的得地", "le": "了乐", "wo": "我握窝", "ni": "你呢拟泥", "ta": "他她它",
        "shi": "是时事十试", "bu": "不部步补", "zai": "在再载", "you": "有又友游右", "hao": "好号豪",
        "xiang": "想相像向香", "qu": "去取趣区", "chi": "吃迟池持", "he": "喝和合河何",
        "shui": "睡水谁税", "shei": "谁", "shuo": "说硕", "kan": "看砍刊", "wan": "玩晚完万碗",
        "zao": "早造糟澡", "tian": "天甜田添填", "dian": "点电店典", "xian": "先现线显闲",
        "jian": "见件简建间", "liao": "聊料辽疗", "jiao": "叫交教脚觉", "xiao": "小笑校消",
        "diao": "掉调钓吊", "zhao": "找照招召", "yao": "要药摇咬", "ba": "吧把爸八巴",
        "ma": "吗妈嘛马麻", "na": "那哪拿纳", "ne": "呢", "ya": "呀压牙亚雅", "wa": "哇挖娃瓦",
        "la": "啦拉辣落", "ha": "哈蛤", "a": "啊阿", "o": "哦噢喔", "en": "嗯恩摁",
        "dei": "得嘚", "lo": "咯囖", "yo": "哟唷", "ei": "诶欸",
        "zhe": "这着者折", "xie": "些写谢协鞋", "ge": "个哥歌各格", "hen": "很恨狠", "gen": "跟根", "dou": "都豆斗抖",
        "hai": "还海害孩嗨", "mei": "没美每妹眉", "jiu": "就久九酒旧救", "dui": "对队堆",
        "hui": "会回灰惠", "neng": "能", "gei": "给", "lai": "来赖", "jia": "家加假架嫁",
        "lei": "累泪雷类", "mang": "忙盲茫", "kun": "困昆捆", "e": "饿恶鹅额", "ai": "爱哎唉矮挨",
        "zuo": "做坐左昨作座", "hua": "话花画化划", "ren": "人认忍任", "men": "们门闷",
        "shen": "什身深神审", "me": "么麽", "zen": "怎", "wen": "问文闻温稳", "zhi": "知只之直值指", "dao": "到道倒刀岛",
        "guo": "过果国锅", "zheng": "正整政挣证", "jie": "接姐结解借街", "bie": "别憋",
        "kuai": "快块筷", "jue": "觉决绝", "qing": "请情清轻青", "ming": "明名命",
        "nian": "年念粘", "mian": "面免棉眠", "gang": "刚港钢岗", "guan": "关管惯馆官",
        "huan": "换还欢环缓", "fang": "放房方防访", "dang": "当党挡档", "shao": "少烧稍勺",
        "qian": "钱前千签欠", "shan": "山删闪善衫", "nong": "弄农浓", "leng": "冷愣",
        "sha": "啥傻杀沙纱", "za": "咋杂砸扎", "zan": "咱赞暂", "zui": "最嘴醉罪",
        "zhen": "真枕阵针镇", "tai": "太台抬态泰", "duo": "多躲朵夺", "ting": "挺听停厅",
        "deng": "等灯瞪", "bang": "帮棒绑旁", "pao": "跑泡抛炮", "zou": "走奏揍",
        "mai": "买卖麦迈", "dai": "带待戴代袋呆", "pa": "怕爬趴啪", "xi": "喜洗系细息习",
        "dong": "懂动东冬冻", "song": "送松宋耸", "pang": "胖旁庞", "shou": "手收受首瘦",
        "shu": "书熟输数树叔", "cha": "茶差查插擦", "fan": "饭烦翻反范", "cai": "才菜猜采彩",
        "ji": "几记急机己极鸡", "bi": "比必闭逼笔鼻", "ci": "次词磁刺", "suan": "算酸蒜",
        "guang": "逛光广", "tang": "躺糖汤趟堂", "shuang": "爽双霜", "ga": "尬嘎噶",
        "chan": "馋产缠颤", "meng": "懵梦萌猛蒙", "ke": "可客刻课科渴", "xin": "心新信辛",
        "xing": "行醒星性兴", "shua": "刷耍", "shuai": "帅衰甩", "que": "却确缺",
        "chui": "吹垂锤", "chuang": "床窗创闯", "bing": "病并冰饼兵", "ding": "定顶订盯",
        "duan": "断短段端", "cong": "从聪葱", "chou": "抽丑愁臭", "lian": "连脸练联恋",
        "liang": "两亮凉量辆", "jiang": "讲将江奖酱", "ling": "领零灵另铃", "jing": "经静精竟景",
        "da": "大打达答搭", "fa": "发法罚乏", "qi": "起气期其奇骑", "si": "四思死司私",
        "zhou": "周粥洲州舟", "jin": "今进近金尽紧", "gan": "干感敢赶甘", "gao": "高告搞糕",
        "yi": "一以已意衣医", "zi": "子自字紫仔", "li": "里理力立离礼", "di": "地第底低弟",
        "kai": "开凯慨", "yong": "用永拥泳勇", "zhong": "中种重终钟", "chu": "出除初处厨",
    ]

    /// 日常微信口语单字全局排名（用于九宫格同数字多音节混排：例如 926 优先「要玩晚早」、5426 优先「见叫聊连」、9426 优先「小先笑找现」、43 优先「个和喝」）。
    private static let spokenCharPriorityRank: [Character: Int] = {
        let ordered = Array(
            "的我你了是不在有他她一好想这就也都会说看去要能来大个和跟很给吧吗那哪呀哈哦嗯啊嘛呢啦哇" +
            "小先笑找现见叫聊连点电掉天水睡谁吃喝做话玩晚早忙累困饿爱太真多挺等帮懂买带走跑怕手收" +
            "人打发开机起气四问今进近周写谢妈爸比次别快觉请明刚关换放少钱弄冷啥咋咱最正接姐结过知" +
            "到道还回出上下来没对把被让再又才只几记急里理地第可喜送瘦胖饭菜猜算逛躺爽尬馋懵心行刷" +
            "帅却确床病定短两讲领静花画们门什怎么家里外面年干感高用以子自用中出"
        )
        var map: [Character: Int] = [:]
        for (idx, ch) in ordered.enumerated() where map[ch] == nil {
            map[ch] = idx
        }
        return map
    }()

    /// 日常高频口语词组优先表（bucket = 10，稳居最高优先级，一打即出）。
    private static let spokenHighFreqWords: [String: [String]] = [
        "enen": ["嗯嗯"], "haha": ["哈哈"], "hahaha": ["哈哈哈"], "oo": ["哦哦"],
        "haode": ["好的"], "haoya": ["好呀"], "haoba": ["好吧"], "haolei": ["好累", "好嘞"],
        "xingba": ["行吧"], "xinga": ["行啊"], "keyi": ["可以"], "keyia": ["可以啊"], "keyide": ["可以的"],
        "ganma": ["干嘛"], "zaiganma": ["在干嘛"], "zenme": ["怎么"], "zenmele": ["怎么了"],
        "shenme": ["什么"], "weishenme": ["为什么"], "meishi": ["没事"], "meiguanxi": ["没关系"],
        "buhaoyisi": ["不好意思"], "duibuqi": ["对不起"], "xiexie": ["谢谢"], "meiwenti": ["没问题"],
        "wanan": ["晚安"], "zaoan": ["早安"], "baibai": ["拜拜"], "xianshuile": ["先睡了"],
        "kuaishuiba": ["快睡吧"], "shuilema": ["睡了吗"], "shuijiao": ["睡觉"], "chifan": ["吃饭"],
        "chifanlema": ["吃饭了吗"], "chisha": ["吃啥"], "henaicha": ["喝奶茶"], "hekafei": ["喝咖啡"],
        "liaotian": ["聊天"], "guangjie": ["逛街"], "huijia": ["回家"], "huijiale": ["回家了"],
        "huilaiwan": ["回来玩"], "chulaiwan": ["出来玩"], "kandianying": ["看电影"], "shangban": ["上班"],
        "xiaban": ["下班"], "xiabanle": ["下班了"], "jiaban": ["加班"], "bushangban": ["不上班"],
        "keshui": ["瞌睡"], "dahaqian": ["打哈欠"], "haokun": ["好困"], "haoe": ["好饿"],
        "xiangni": ["想你"], "xiangnile": ["想你了"], "aini": ["爱你"], "baobao": ["抱抱", "宝宝"],
        "baobei": ["宝贝"], "xihuan": ["喜欢"], "kaixin": ["开心"], "wuyu": ["无语"], "xiaosi": ["笑死"],
        "lipu": ["离谱"], "juele": ["绝了"], "zhende": ["真的"], "zhendema": ["真的吗"],
        "zhendejiade": ["真的假的"], "duiya": ["对呀"], "duia": ["对啊"], "shia": ["是啊"],
        "shiya": ["是呀"], "shiba": ["是吧"], "bushiba": ["不是吧"], "nahaoba": ["那好吧"],
        "suanleba": ["算了吧"], "dengyixia": ["等一下"], "denghui": ["等会"], "mashang": ["马上"],
        "yihuier": ["一会儿"], "youdian": ["有点"], "haihao": ["还好"], "haixing": ["还行"],
        "buzhidao": ["不知道"], "woyeshi": ["我也是"], "woyexiang": ["我也想"], "nizaina": ["你在哪"],
        "jidian": ["几点"], "mingtianjian": ["明天见"], "huitouliao": ["回头聊"], "xinkule": ["辛苦了"],
        "jiayou": ["加油"], "haokeai": ["好可爱"], "haokan": ["好看"], "haochi": ["好吃"],
        "haowan": ["好玩"], "haohe": ["好喝"], "wuliao": ["无聊"], "suibian": ["随便"],
        "queshi": ["确实"], "ganjue": ["感觉"], "haoxiang": ["好像"], "juede": ["觉得"],
        "zhidao": ["知道"], "yijing": ["已经"], "haishi": ["还是"], "jiushi": ["就是"],
        "meiyou": ["没有"], "buyao": ["不要"], "buyong": ["不用"], "buneng": ["不能"],
        "buhui": ["不会"], "bushi": ["不是"], "jintian": ["今天"], "mingtian": ["明天"],
        "zuotian": ["昨天"], "wanshang": ["晚上"], "zaoshang": ["早上"], "zhongwu": ["中午"],
        "xiawu": ["下午"], "xianzai": ["现在"], "ganggang": ["刚刚"], "gangcai": ["刚才"],
    ]

    /// 计算口语优化后的单字排名（日常高频微信字稳居 0...199，其余按原有词库词频顺排）。
    private func effectiveSpokenCharRank(_ ch: Character) -> Int {
        if let spoken = Self.spokenCharPriorityRank[ch] {
            return spoken
        }
        let base = charRank[ch] ?? 50000
        return 300 + base
    }

    /// 获取音节的口语优化单字序列（把高频口语字置顶，同时保留原表全部生僻字不丢失）。
    private func spokenPrimaryChars(forSyllable syl: String) -> [Character] {
        var out: [Character] = []
        var seen = Set<Character>()
        if let top = Self.spokenTopCharsBySyllable[syl] {
            for ch in top where !seen.contains(ch) {
                seen.insert(ch)
                out.append(ch)
            }
        }
        if let base = charsTextBySyllable[syl] {
            for ch in base where !seen.contains(ch) {
                seen.insert(ch)
                out.append(ch)
            }
        }
        return out
    }

    /// 微信输入法九宫格统一实时计算：始终展示清晰拼音、左栏音节、纯汉字候选（绝无数字）。
    /// 关键体验保障：
    /// 1. 单音节保护：当数字串本身就是合法单音节（如 7484=shui、8426=tian、9426=xiao/xian/zhao、5426=jian/jiao/liao、3426=dian/diao）
    ///    且未手动加分词符时，绝不让「气体/提案/议案/吉安/迪奥/纳米」等 2 字词劫持首选并挤掉常用单字！
    /// 2. 日常微信口语高频单字与口语词组优先，告别逐页翻拼音找常见字。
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

        // 检查整个数字串是否本身对应合法单音节（例如 7484=shui, 8426=tian/tiao, 5426=jian/jiao/lian/liao, 9426=xian/xiao/zhan/zhao）
        let rawDirectSingles = boundaries.isEmpty ? (syllablesByDigits[digits] ?? []) : []
        let directSingleSyllables: [String] = rawDirectSingles
            .filter { matchesLock($0) }
            .sorted { a, b in
                let ra = spokenPrimaryChars(forSyllable: a).first.map { effectiveSpokenCharRank($0) } ?? 99999
                let rb = spokenPrimaryChars(forSyllable: b).first.map { effectiveSpokenCharRank($0) } ?? 99999
                if ra != rb { return ra < rb }
                return (syllableRank[a] ?? Int.max) < (syllableRank[b] ?? Int.max)
            }
        let hasDirectSingleSyllable = !directSingleSyllables.isEmpty

        // 1. 先求完整切分（长数字串走 Beam Search，彻底解决九宫格连打 3~12 字卡死或搜不到正确切分的问题）
        var fullSplits: [[String]]
        if chars.count <= 7 {
            fullSplits = split(chars, maxResults: 56, boundaries: boundaries)
            if let locked = lockedFirstSyllable, !locked.isEmpty {
                fullSplits = fullSplits.filter { segs in
                    guard let first = segs.first else { return false }
                    return matchesLock(first)
                }
            }
        } else {
            fullSplits = weTypeNineKeyBeamSplits(
                chars,
                lockedFirstSyllable: lockedFirstSyllable,
                boundaries: boundaries,
                beamWidth: 16
            )
            if fullSplits.isEmpty {
                fullSplits = split(chars, maxResults: 40, boundaries: boundaries)
                if let locked = lockedFirstSyllable, !locked.isEmpty {
                    fullSplits = fullSplits.filter { segs in
                        guard let first = segs.first else { return false }
                        return matchesLock(first)
                    }
                }
            }
        }

        // 为完整切分打分：综合整词命中、多字子词命中、音节紧凑度与常用度
        func scoreSplit(_ segs: [String]) -> (wordScore: Int, segCount: Int, rankSum: Int) {
            let joined = segs.joined()
            var score = 0
            // 单音节保护：单音节本身不是多字词，不因碰撞 2 字词（如 tian vs 提案）而加假词分
            if segs.count >= 2, let top = lookupCombinedExactWords(forPinyin: joined, allowFuzzy: false).first {
                score += segs.count * segs.count * 200 + top.bucket * 25
            } else if segs.count >= 2 {
                // 检查前 2~4 音节是否成高频词
                let maxSpan = min(4, segs.count)
                for span in stride(from: maxSpan, through: 2, by: -1) {
                    let prefixKey = segs.prefix(span).joined()
                    if let top = lookupCombinedExactWords(forPinyin: prefixKey, allowFuzzy: false).first {
                        score += span * span * 80 + top.bucket * 12
                        break
                    }
                }
            }
            let rankSum = segs.reduce(0) { acc, syl in
                let topRank = spokenPrimaryChars(forSyllable: syl).first.map { effectiveSpokenCharRank($0) } ?? 15000
                return acc + min(topRank, 15000)
            }
            return (score, segs.count, rankSum)
        }

        let sortedFull = fullSplits.sorted { a, b in
            let sa = scoreSplit(a)
            let sb = scoreSplit(b)
            if sa.wordScore != sb.wordScore { return sa.wordScore > sb.wordScore }
            if sa.segCount != sb.segCount { return sa.segCount < sb.segCount }
            return sa.rankSum < sb.rankSum
        }

        var pinyinDisplay = ""
        var bestSegments: [String] = []
        var prefixJoinedPaths: [String] = []
        var firstSyllablesForChars: [String] = []

        if hasDirectSingleSyllable {
            // 单音节强保护：首选拼音与单字池优先归属合法单音节，同时保留多音节精确词作后排候选！
            let primarySyl = directSingleSyllables[0]
            bestSegments = [primarySyl]
            pinyinDisplay = primarySyl
            firstSyllablesForChars.append(contentsOf: directSingleSyllables)
            for s in directSingleSyllables {
                prefixJoinedPaths.append(s)
            }
            for segs in sortedFull.prefix(8) where segs.count >= 2 {
                prefixJoinedPaths.append(segs.joined())
            }
        } else if let best = sortedFull.first {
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
                            if sa.wordScore != sb.wordScore { return sa.wordScore > sb.wordScore }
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

        // 2a. 精确整词（内置 + 口语高频 + 30 万 Pro 词库 + 模糊音，按频次降序；仅对多音节切分查多字词）
        var exactWords: [(bucket: Int, word: String)] = []
        var wordSeen = Set<String>()
        for segs in sortedFull.prefix(12) where segs.count >= 2 {
            let allowFuzzy = segs.count <= 4
            for item in lookupCombinedExactWords(forPinyin: segs.joined(), allowFuzzy: allowFuzzy) where !wordSeen.contains(item.word) {
                wordSeen.insert(item.word)
                exactWords.append(item)
            }
        }
        exactWords.sort { $0.bucket > $1.bucket }

        // 2a+. 多字长句 Viterbi DP 连打候选 + 多字前缀词（彻底打破只能连打 2 个字的瓶颈！）
        var sentenceCandidates: [String] = []
        var prefixPhraseCandidates: [String] = []
        let completeBestSegs = bestSegments.filter { syllableSet.contains($0) }
        if completeBestSegs.count >= 2 {
            // 对最优的几条多音节切分分别做 DP 整句拼装
            let topPaths: [[String]] = sortedFull.isEmpty ? [completeBestSegs] : Array(sortedFull.prefix(3))
            var sentSeen = Set<String>()
            for path in topPaths where path.count >= 2 {
                for sentence in composeSentences(segments: path, maxResults: 2) where !sentSeen.contains(sentence) {
                    sentSeen.insert(sentence)
                    sentenceCandidates.append(sentence)
                }
            }
            // 多字前缀词（例如打 5 个字时，同时给出前 4/3/2 字词方便分段点选）
            prefixPhraseCandidates = collectPrefixPhrases(segments: completeBestSegs, maxPerLength: 3)
        }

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
            let primaryChars = spokenPrimaryChars(forSyllable: syl)
            let secondaryChars = Array(secondaryCharsBySyllable[syl] ?? "")
            for ch in primaryChars where !charSeen.contains(ch) {
                charSeen.insert(ch)
                charPool.append((0, ch))
            }
            for ch in secondaryChars where !charSeen.contains(ch) {
                charSeen.insert(ch)
                charPool.append((1, ch))
            }
        }
        charPool.sort {
            $0.secondary == $1.secondary
                ? effectiveSpokenCharRank($0.ch) < effectiveSpokenCharRank($1.ch)
                : $0.secondary < $1.secondary
        }
        let orderedChars = charPool.map { String($0.ch) }

        // 2c. 前缀联想整词（内置 + 30 万 Pro 词库，例如 644 -> nih -> 你好，74366 -> shenm -> 什么）
        var prefixWords: [(bucket: Int, word: String)] = []
        var pWordSeen = Set<String>()
        for path in prefixJoinedPaths.prefix(6) where path.count >= 2 {
            for item in wordsWithPrefix(path, limit: 10) where !pWordSeen.contains(item.word) {
                pWordSeen.insert(item.word)
                prefixWords.append(item)
            }
            if let extPrefix = externalPrefixLookup?(path, 10) {
                for item in extPrefix where !pWordSeen.contains(item.word) {
                    pWordSeen.insert(item.word)
                    prefixWords.append(item)
                }
            }
        }
        prefixWords.sort { $0.bucket > $1.bucket }

        // 2d. 九键简拼联想（2~6 位数字时，如 76=sm → 什么、969=zmy → 怎么样、2497=bhys → 不好意思）
        var jpWords: [(bucket: Int, word: String)] = []
        if digits.count >= 2 && digits.count <= 6 && lockedFirstSyllable == nil {
            let abbrs = digitJianpinCombinations(chars, maxCount: 28)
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
        let isSingleSyllableExact = hasDirectSingleSyllable || (sortedFull.first?.count == 1)
        let isSingleDigit = (digits.count == 1)
        if isSingleDigit {
            add(orderedChars)
            add(prefixWords.map(\.word))
        } else if isSingleSyllableExact {
            // 单音节（如 64=ni, 7484=shui, 8426=tian, 5426=jian/jiao/liao, 9426=xiao/xian/zhao）：
            // 先稳稳摆出最常用的日常单字（前 8 个），再放同数字 2 字词（如 气体/提案/秘密）和前缀联想，最后补齐其余单字！
            add(Array(orderedChars.prefix(8)))
            add(Array(exactWords.prefix(4).map(\.word)))
            add(Array(jpWords.prefix(3).map(\.word)))
            add(Array(prefixWords.prefix(5).map(\.word)))
            add(orderedChars)
        } else {
            // 多音节连打（2~12+ 字）：精确整词 → DP 整句连打 → 前缀联想整词 → 多字前缀词 → 简拼 → 首音节单字
            add(exactWords.map(\.word))
            add(sentenceCandidates)
            add(Array(prefixWords.prefix(8).map(\.word)))
            add(prefixPhraseCandidates)
            add(Array(jpWords.prefix(4).map(\.word)))
            add(orderedChars)
        }

        // 个人打字习惯置顶：先按拼音继承跨键盘习惯，再按九宫格精确数字键 d:<digits> 优胜覆盖，选过一次立刻记住并置顶！
        let pyKey = pinyinDisplay.replacingOccurrences(of: "'", with: "")
        let boostedByPinyin = externalUserBoostLookup?(pyKey, result) ?? result
        let habitKey = "d:\(digits)"
        let finalCandidates = externalUserBoostLookup?(habitKey, boostedByPinyin) ?? boostedByPinyin

        return WeTypeNineKeyResult(
            pinyinDisplay: pinyinDisplay,
            candidates: Array(finalCandidates.prefix(limit)),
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

        // 判断是否是「纯净单音节」（未加手动分词符 `'`，且整体就是一个合法音节，例如 xian / tian / jian / diao / xiang / en / shei）
        let isPureSingleSyllable = !hasTrailingPartial
            && rawChunks.count == 1
            && displaySegments.count == 1
            && syllableSet.contains(joinedLetters)

        if isPureSingleSyllable {
            // 单音节优先放口语高频单字（先放前 8 个最常用字，避免被「西安/提案/吉安/迪奥」2字词挤走！）
            let primary = spokenPrimaryChars(forSyllable: joinedLetters).map(String.init)
            let secondary = (secondaryCharsBySyllable[joinedLetters] ?? "").map(String.init)
            add(Array(primary.prefix(8)))
            let exactCollision = lookupCombinedExactWords(forPinyin: joinedLetters, allowFuzzy: false)
            add(Array(exactCollision.prefix(3).map(\.word)))
            add(primary)
            add(secondary)
        } else {
            // 1. 精确整词匹配（日常口语词 + 内置 + 30 万 Pro 词库 + 模糊音）
            let combinedExact = lookupCombinedExactWords(forPinyin: joinedLetters, allowFuzzy: displaySegments.count <= 4)
            add(combinedExact.map(\.word))
        }

        // 3. 多音节长句 Viterbi DP 连打 + 多字前缀词（支持 3~16 字一口气连打上屏！）
        let completeSegs = displaySegments.filter { syllableSet.contains($0) }
        if completeSegs.count >= 2 {
            // 3a. 完整多音节先补齐所有切分的精确词 + DP 整句拼装
            if !hasTrailingPartial {
                let multiSplits = splitPinyin(Array(joinedLetters), maxResults: 12)
                var exactMulti: [(bucket: Int, word: String)] = []
                var wSeen = Set<String>()
                for segs in multiSplits {
                    for item in lookupCombinedExactWords(forPinyin: segs.joined(), allowFuzzy: false) where !wSeen.contains(item.word) {
                        wSeen.insert(item.word)
                        exactMulti.append(item)
                    }
                }
                exactMulti.sort { $0.bucket > $1.bucket }
                add(exactMulti.map(\.word))

                let candidatePaths = multiSplits.isEmpty ? [completeSegs] : Array(multiSplits.prefix(3))
                for path in candidatePaths where path.count >= 2 {
                    add(composeSentences(segments: path, maxResults: 3))
                }
            } else {
                // 带未打完尾字母（例如 woxiangquc → 我想去 + c前缀）也立即给出前半整句！
                add(composeSentences(segments: completeSegs, maxResults: 2))
            }
        }

        // 4. 前缀词联想（内置 + 30 万 Pro 词库 O(log N)，例如 nih → 你好、gaoqingsh → 高情商）
        if joinedLetters.count >= 2 {
            var prefAll: [(bucket: Int, word: String)] = wordsWithPrefix(joinedLetters, limit: 12)
            if let extPref = externalPrefixLookup?(joinedLetters, 12) {
                prefAll.append(contentsOf: extPref)
            }
            prefAll.sort { $0.bucket > $1.bucket }
            add(prefAll.map(\.word))
        }

        // 4b. 多字前缀词（打 5 字时同时在候选栏给出前 4/3/2 字高频词，支持逐词连续上屏）
        if completeSegs.count >= 3 {
            add(collectPrefixPhrases(segments: completeSegs, maxPerLength: 3))
        }

        // 5. 简拼联想（如 nh → 你好、wm → 我们、wsm → 为什么、bhys → 不好意思）
        if joinedLetters.count >= 2 && joinedLetters.count <= 6,
           let jp = jianpinWords[joinedLetters] {
            add(jp.map(\.word))
        }

        // 6. 首音节单字（便于逐字上屏：打 woxiangni 点「我」只消 wo，留 xiangni）
        if let firstSyl = displaySegments.first, syllableSet.contains(firstSyl) {
            let primary = spokenPrimaryChars(forSyllable: firstSyl).map(String.init)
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
                for ch in spokenPrimaryChars(forSyllable: syl).prefix(6) where !chSeen.contains(ch) {
                    chSeen.insert(ch)
                    prefixChars.append((effectiveSpokenCharRank(ch), ch))
                }
            }
            prefixChars.sort { $0.rank < $1.rank }
            add(prefixChars.map { String($0.ch) })
        }

        // 个人打字习惯置顶：把用户高频/最近常选字词稳定放到第 1、第 2 位
        let finalCandidates = externalUserBoostLookup?(joinedLetters, result) ?? result

        return WeTypeFullPinyinResult(
            pinyinDisplay: pinyinDisplay,
            candidates: Array(finalCandidates.prefix(limit)),
            bestSegments: displaySegments
        )
    }

    /// 前缀感知 26 键切分：例如 `"nih"` → `(["ni"], "h")`，`"woxiangquchif"` → `(["wo", "xiang", "qu", "chi"], "f")`。
    /// 使用 DP 最优切分，避免长串拼音回溯爆栈，支持 3~16+ 字一口气连打！
    func splitPinyinFlexible(_ letters: [Character]) -> (complete: [String], partial: String) {
        guard isLoaded, !letters.isEmpty else { return ([], "") }
        let n = letters.count
        // DP 求最长可完整切分的前缀（以及最优切分路径：音节越少、越高频越好）
        var bestSegs: [[String]?] = Array(repeating: nil, count: n + 1)
        var bestScore: [Int] = Array(repeating: Int.min, count: n + 1)
        bestSegs[0] = []
        bestScore[0] = 0

        for i in 0..<n {
            guard let curSegs = bestSegs[i] else { continue }
            let curScore = bestScore[i]
            var chunk = ""
            let maxEnd = min(n, i + 6)
            for end in (i + 1)...maxEnd {
                chunk.append(letters[end - 1])
                if syllableSet.contains(chunk) {
                    let rankPenalty = min(syllableRank[chunk] ?? 12000, 12000) / 100
                    let lenBonus = (end - i) * 60
                    let nextScore = curScore + lenBonus - 40 - rankPenalty
                    if nextScore > bestScore[end] {
                        bestScore[end] = nextScore
                        bestSegs[end] = curSegs + [chunk]
                    }
                }
            }
        }

        if let full = bestSegs[n] {
            return (full, "")
        }
        // 从最长合法前缀向短回退，拆出已完成音节 + 未完成尾段
        for prefixLen in stride(from: n - 1, through: 1, by: -1) {
            if let pre = bestSegs[prefixLen] {
                let tail = String(letters[prefixLen..<n])
                return (pre, tail)
            }
        }
        return ([], String(letters))
    }

    // MARK: - v4.0.7 长句多字连打引擎（Viterbi DP 整句拼装 + 九宫格 Beam Search + 30 万 Pro 词库融合）

    /// 合并查询日常口语高频词 + 内置高频词库 + 30 万 Pro 词库 + 模糊音精确词。
    private func lookupCombinedExactWords(forPinyin pinyin: String, allowFuzzy: Bool) -> [(bucket: Int, word: String)] {
        guard !pinyin.isEmpty else { return [] }
        var out: [(bucket: Int, word: String)] = []
        var seen = Set<String>()

        if let spoken = Self.spokenHighFreqWords[pinyin] {
            for w in spoken where !seen.contains(w) {
                seen.insert(w)
                out.append((10, w))
            }
        }
        if let tokens = wordsByPinyin[pinyin] {
            for tok in tokens {
                if let d = GoutouPinyinTable.decode(tok), !seen.contains(d.word) {
                    seen.insert(d.word)
                    out.append(d)
                }
            }
        }
        if let ext = externalExactLookup?(pinyin) {
            for item in ext where !seen.contains(item.word) {
                seen.insert(item.word)
                out.append(item)
            }
        }
        if allowFuzzy, let variants = externalFuzzyVariants?(pinyin) {
            for v in variants.prefix(4) {
                if let tokens = wordsByPinyin[v] {
                    for tok in tokens.prefix(3) {
                        if let d = GoutouPinyinTable.decode(tok), !seen.contains(d.word) {
                            seen.insert(d.word)
                            out.append((max(1, d.bucket - 1), d.word))
                        }
                    }
                }
                if let ext = externalExactLookup?(v) {
                    for item in ext.prefix(3) where !seen.contains(item.word) {
                        seen.insert(item.word)
                        out.append((max(1, item.bucket - 1), item.word))
                    }
                }
            }
        }
        out.sort { $0.bucket > $1.bucket }
        return out
    }

    /// Viterbi DP 整句连打引擎：将 2~20 个音节（例如 `wo'xiang'qu'chi'huo'guo`）毫秒级拼装为最自然的整句候选！
    private func composeSentences(segments: [String], maxResults: Int = 3) -> [String] {
        let n = min(segments.count, 20)
        guard n >= 2 else { return [] }
        let segs = Array(segments.prefix(n))

        struct Hyp {
            let text: String
            let lastWord: String
            let score: Int
        }

        var dp: [[Hyp]] = Array(repeating: [], count: n + 1)
        dp[0] = [Hyp(text: "", lastWord: "", score: 0)]
        var bigramCache: [String: Set<String>] = [:]

        func bigramSet(after word: String) -> Set<String> {
            if let cached = bigramCache[word] { return cached }
            let preds = Set(externalNextWordLookup?(word, 12) ?? [])
            bigramCache[word] = preds
            return preds
        }

        for i in 0..<n {
            let states = dp[i]
            guard !states.isEmpty else { continue }
            let maxSpan = min(6, n - i)
            for span in 1...maxSpan {
                let end = i + span
                var spanOptions: [(word: String, baseScore: Int)] = []

                if span >= 2 {
                    let key = segs[i..<end].joined()
                    let matches = lookupCombinedExactWords(forPinyin: key, allowFuzzy: span <= 3)
                    for (idx, m) in matches.prefix(2).enumerated() {
                        let s = span * span * 155 + m.bucket * 24 - idx * 18
                        spanOptions.append((m.word, s))
                    }
                } else {
                    let syl = segs[i]
                    let chars = Array(spokenPrimaryChars(forSyllable: syl).prefix(3))
                    for (idx, ch) in chars.enumerated() {
                        let globalBonus = max(0, 45 - min(effectiveSpokenCharRank(ch), 4500) / 100)
                        let s = max(12, 85 - idx * 22 + globalBonus)
                        spanOptions.append((String(ch), s))
                    }
                }

                guard !spanOptions.isEmpty else { continue }

                for prev in states {
                    let nextPreds = prev.lastWord.isEmpty ? Set<String>() : bigramSet(after: prev.lastWord)
                    for opt in spanOptions {
                        let bgBonus = nextPreds.contains(opt.word) ? 75 : 0
                        let nextText = prev.text + opt.word
                        let nextScore = prev.score + opt.baseScore + bgBonus
                        dp[end].append(Hyp(text: nextText, lastWord: opt.word, score: nextScore))
                    }
                }

                // 剪枝：每个位置只保留最优 3 条不同文本假设，保 O(n) 毫秒级速度
                if dp[end].count > 6 {
                    dp[end].sort { $0.score > $1.score }
                    var pruned: [Hyp] = []
                    var seenText = Set<String>()
                    for h in dp[end] where !seenText.contains(h.text) {
                        seenText.insert(h.text)
                        pruned.append(h)
                        if pruned.count >= 3 { break }
                    }
                    dp[end] = pruned
                }
            }
        }

        let finalHyps = dp[n].sorted { $0.score > $1.score }
        var out: [String] = []
        var seen = Set<String>()
        for h in finalHyps where !h.text.isEmpty && !seen.contains(h.text) {
            seen.insert(h.text)
            out.append(h.text)
            if out.count >= maxResults { break }
        }
        return out
    }

    /// 收集多字前缀高频词（例如输入 5 音节时，补充前 4/3/2 音节成词，支持分段选词连打）。
    private func collectPrefixPhrases(segments: [String], maxPerLength: Int = 3) -> [String] {
        guard segments.count >= 3 else { return [] }
        var out: [String] = []
        var seen = Set<String>()
        let maxLen = min(segments.count - 1, 5)
        for len in stride(from: maxLen, through: 2, by: -1) {
            let key = segments.prefix(len).joined()
            for item in lookupCombinedExactWords(forPinyin: key, allowFuzzy: false).prefix(maxPerLength) {
                if !seen.contains(item.word) {
                    seen.insert(item.word)
                    out.append(item.word)
                }
            }
        }
        return out
    }

    /// 九宫格长数字串 Beam Search 切分器：支持 3~12+ 字连续九键输入（如 16~30 位数字）毫秒级输出最优拼音切分。
    private func weTypeNineKeyBeamSplits(
        _ digits: [Character],
        lockedFirstSyllable: String?,
        boundaries: Set<Int>,
        beamWidth: Int = 16
    ) -> [[String]] {
        let n = digits.count
        guard n > 0 else { return [] }
        let cuts = boundaries.filter { $0 > 0 && $0 < n }.sorted()

        struct BeamState {
            let segs: [String]
            let score: Int
        }

        var dp: [[BeamState]] = Array(repeating: [], count: n + 1)
        dp[0] = [BeamState(segs: [], score: 0)]

        for i in 0..<n {
            let states = dp[i]
            guard !states.isEmpty else { continue }
            let limit = cuts.first(where: { $0 > i }) ?? n
            let maxEnd = min(n, limit, i + 6)
            var chunk = ""

            for end in (i + 1)...maxEnd {
                chunk.append(digits[end - 1])
                guard let options = syllablesByDigits[chunk], !options.isEmpty else { continue }

                // 按音节常用度只保留前 4 个最常见音节（长数字串避免组合爆炸）
                let sortedOpts = options.sorted { (syllableRank[$0] ?? Int.max) < (syllableRank[$1] ?? Int.max) }
                let pickedOpts: [String]
                if i == 0, let locked = lockedFirstSyllable, !locked.isEmpty {
                    pickedOpts = sortedOpts.filter { syllableSet.contains(locked) ? ($0 == locked) : $0.hasPrefix(locked) }
                } else {
                    pickedOpts = Array(sortedOpts.prefix(4))
                }
                guard !pickedOpts.isEmpty else { continue }

                for prev in states {
                    for syl in pickedOpts {
                        let nextSegs = prev.segs + [syl]
                        let lenBonus = (end - i) * 55
                        let rankPenalty = min(syllableRank[syl] ?? 14000, 14000) / 120
                        var wordBonus = 0
                        // 若与前 1~2 个音节组成高频词，给予强力加分，让最优真实语义路径胜出！
                        if nextSegs.count >= 2 {
                            let pairKey = nextSegs[nextSegs.count - 2] + syl
                            if let top = lookupCombinedExactWords(forPinyin: pairKey, allowFuzzy: false).first {
                                wordBonus += 180 + top.bucket * 20
                            }
                        }
                        if nextSegs.count >= 3 {
                            let triKey = nextSegs.suffix(3).joined()
                            if let top = lookupCombinedExactWords(forPinyin: triKey, allowFuzzy: false).first {
                                wordBonus += 320 + top.bucket * 25
                            }
                        }
                        let nextScore = prev.score + lenBonus + wordBonus - 35 - rankPenalty
                        dp[end].append(BeamState(segs: nextSegs, score: nextScore))
                    }
                }
            }

            // 对后续刚更新的节点进行 Beam 剪枝
            for end in (i + 1)...maxEnd where dp[end].count > beamWidth * 2 {
                dp[end].sort { $0.score > $1.score }
                dp[end] = Array(dp[end].prefix(beamWidth))
            }
        }

        let finished = dp[n].sorted { $0.score > $1.score }
        return Array(finished.prefix(beamWidth).map(\.segs))
    }
}
