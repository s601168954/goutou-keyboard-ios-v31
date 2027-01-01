import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// 九键拼音词库：两份打进 bundle 的 TSV（见 `tools/fetch-pinyin-data.py`）。
///
/// - `pinyin-chars.tsv`：`ni\t你呢尼泥拟逆…` —— 单个音节 → 候选汉字（按词频排序）
/// - `pinyin-words.tsv`：`nihao\t你好` —— 整串拼音 → 候选词（按词频排序）
///
/// 九键的匹配过程：**按键数字串 → 切成所有可能的拼音组合 → 查表出候选**。
/// 比如 64426 能切成 ni+hao，于是出「你好」；切不出来就没有候选。
/// 这是九键输入法的标准做法，比按单字拼音精确匹配可用的多。
/// v5.0.12：候选词来源标记（用于在显示层与提交层之间保持统一语义、精确跨度及避免污染词频）。
enum GoutouCandidateSource: String, Equatable {
    case exactSingleSyllable
    case exactWord
    case latticeSentence
    case prefixPhrase
    case leadingChar
    case prefixCompletion
    case jianpin
    case mixedPinyin
    case typoCorrection
    case englishHotword
    case rawFallback
    case userHabit
    case userCustomPhrase
    case builtInTemplate
}

/// v5.0.12：携带可核验原始输入跨度与 UI 重排元数据的统一候选条目。
struct GoutouCandidateItem: Equatable {
    /// 上屏文本
    let text: String
    /// 本候选消费的原始输入单元数（九键：digits 位数；26 键：不含 `'` 的字母数）。
    let consumedInputCount: Int
    /// 本候选对应的切分音节链（供精确扣除多段锁音与记账）。
    let consumedSegments: [String]
    /// 候选来源
    let source: GoutouCandidateSource
    /// 是否覆盖并清空全部当前输入串（例如整句/纠错/简拼/混拼/前缀补全/快捷短语）。
    let consumesAllInput: Bool
    /// 是否允许写入个人词频库（纠错/简拼/混拼/英文/快捷短语/内置模板/兜底不污染词频）。
    let allowsFrequencyLearning: Bool
    /// 允许学频时的规范拼音键
    let learnPinyinKey: String
    /// 允许学频时的九键数字键（如 `d:5426`）
    let learnDigitKey: String?
    /// UI 层联系人上下文词库提权标记（保留重排元数据）
    var uiBoostedByContext: Bool = false
    /// 个人习惯词频提权标记（保留重排元数据）
    var uiBoostedByHabit: Bool = false
    /// 命中的快捷短语/内置模板缩写
    var matchedShortcut: String? = nil

    /// 是否属于合法精确中文词/字（内置默认模板需让位于合法精确词，避免劫持如 `wa` → `哇`）。
    var isLegitimateExactMatch: Bool {
        switch source {
        case .exactSingleSyllable, .exactWord, .latticeSentence, .userHabit:
            return true
        case .prefixPhrase, .leadingChar, .prefixCompletion, .jianpin, .mixedPinyin,
             .typoCorrection, .englishHotword, .rawFallback, .userCustomPhrase, .builtInTemplate:
            return false
        }
    }

    /// 是否属于有效中文词/简拼候选（包含高频简拼，用于保护日常输入不被内置模板抢占首选）。
    var isLegitimateChineseMatch: Bool {
        isLegitimateExactMatch || source == .jianpin
    }
}

final class GoutouPinyinTable {

    /// 键盘里用的那一份（0ms 零阻塞初始化，后台队列异步预热，首击无卡顿；自动挂载 GoutouLexiconPro.shared）。
    static let shared: GoutouPinyinTable = {
        let t = GoutouPinyinTable()
        t.externalLexiconPro = .shared
        return t
    }()

    /// v5.0.21：统一对数概率解码超参数（全部通过独立开发集校准，严禁针对公开集调参）。
    struct LMDecodingParams: Equatable {
        /// 每增加一个词（词边界）的对数概率微惩罚（Q16 刻度，2000 = 1.0 log10 单位）
        var wordStepPenaltyQ16: Int = -1000
        /// 非句首单字母音节（a/e/o 等）防误切微惩罚（Q16 刻度）
        var singleLetterMidPenaltyQ16: Int = -1100
        /// 句尾 `</s>` 转移权重（仅在最终提取完整句时叠加，绝不污染增量 DP 状态）
        var eosWeight: Double = 1.0
        /// 前文语境首词衔接权重（0.0...1.0）
        var precedingContextWeight: Double = 0.45
        /// 26 键音节级模糊音对数概率惩罚（Q16 刻度）
        var fuzzyPenaltyQ16: Int = -2400
        /// 九键/26 键 Viterbi Beam 宽度
        var nineKeyBeamWidth: Int = 18
        var fullPinyinBeamWidth: Int = 14
        /// 单音节展开最大单字数
        var nineKeyMaxCharsPerSpan: Int = 18
        var fullPinyinMaxCharsPerSpan: Int = 12
        /// 多字词每跨度最大展开词数
        var nineKeyMaxWordsPerSpan: Int = 10
        var fullPinyinMaxWordsPerSpan: Int = 8
        /// 是否启用 GoutouChineseGrammarScorer（供开发集消融实验与最终配置）
        var grammarBonusScale: Int = 0
    }

    var lmDecodingParams = LMDecodingParams()

    /// v5.0.21：直连零拷贝 2/3-gram 量化对数概率语言模型与 16 位词频表（纯 Foundation，无需改动控制器）。
    var externalLexiconPro: GoutouLexiconPro? {
        didSet {
            lmRuntimeLock.lock()
            v2PreparedLMIdentity = nil
            v2SpokenCharsBySyllable = [:]
            v2TopCharsByDigits = [:]
            incrementalDPCache.removeAll()
            lmRuntimeLock.unlock()
        }
    }

    private let lmRuntimeLock = NSLock()
    private var v2PreparedLMIdentity: ObjectIdentifier?
    private var v2SpokenCharsBySyllable: [String: [(ch: Character, wordId: UInt32, uniLogP: Int)]] = [:]
    private var v2TopCharsByDigits: [String: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)]] = [:]

    /// 线程安全有界增量 DP 缓存（满容淘汰最旧会话，绝不整表清空；支持追加 O(1) 与删除 O(1) 回退复用）。
    private struct IncrementalDPKey: Hashable {
        let isNineKey: Bool
        let lockedSyllables: [String]
        let lockedPrefix: String?
        let precedingContext: String
        let beamWidth: Int
        let allowFuzzy: Bool
        let useV2LM: Bool
        let wordStepPenaltyQ16: Int
        let singleLetterMidPenaltyQ16: Int
        let precedingContextWeightBits: UInt64
        let fuzzyPenaltyQ16: Int
        let maxCharsPerSpan: Int
        let maxWordsPerSpan: Int
        let grammarBonusScale: Int
        let userLexiconRevision: Int
    }

    private struct IncrementalDPSession {
        let chars: [Character]
        let cuts: [Int]
        let dp: [[LatticeHypothesis]]
    }

    private let incrementalDPCache = GoutouBoundedLRUCache<IncrementalDPKey, IncrementalDPSession>(capacity: 8)

    /// 清空增量解码缓存（供随机对拍测试对比「增量解码 vs 从头全量解码」的严格一致性）。
    func clearIncrementalDecodeCache() {
        incrementalDPCache.removeAll()
    }

    /// 微秒级状态发布锁：仅保护 `_isLoaded` 读取与最终原子发布，严禁在解析 TSV / 建网格索引期间持有！
    private let stateLock = NSLock()
    /// 序列化加载构建锁：避免多线程重复解析磁盘文件，但不阻塞 `isLoaded` 查询。
    private let buildLock = NSLock()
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
    private var _isLoaded = false
    var isLoaded: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isLoaded
    }

    /// 联合 Viterbi 网格 O(1) 高速词条索引（一次加载构建，打字期零二分、零组合爆炸）
    private struct LatticeWordEntry {
        let bucket: Int
        let word: String
        let syllables: [String]
    }
    private var latticeWordsByPinyin: [String: [LatticeWordEntry]] = [:]
    private var latticeWordsByDigits: [String: [LatticeWordEntry]] = [:]
    private var topCharsByDigits: [String: [(ch: Character, syllable: String)]] = [:]
    private var spokenPrimaryCache: [String: [Character]] = [:]
    /// 按首字母分桶的口语高频短语索引（用于 <0.15ms O(1) 分桶混拼匹配：woxni → 我想你、nizaigm → 你在干嘛）
    private var mixedSpokenByFirstChar: [Character: [(word: String, syllables: [String])]] = [:]
    /// 音节级模糊音 O(1) 查找表（z↔zh, c↔ch, s↔sh, n↔l, an↔ang, en↔eng, in↔ing）
    private var fuzzySyllableMap: [String: [String]] = [:]
    /// 不应参与多音节连打切分的叹词/极生僻单字母音节（杜绝 xi+a+mi / fa+n / ga+n 拆碎正常句子）
    private static let nonCompositionalSyllables: Set<String> = [
        "m", "n", "ng", "hm", "hng", "fiao", "den", "kei", "nou", "nun", "tei"
    ]

    /// 可选挂载的 30 万 Pro 词库 & 原生 T9 索引 & 统计 2-gram 语言模型 & Bigram & 模糊音 & 个人打字高频自学习钩子（保持纯 Foundation 零外部依赖）
    var externalExactLookup: ((String) -> [(bucket: Int, word: String)])?
    var externalPrefixLookup: ((String, Int) -> [(bucket: Int, word: String)])?
    var externalNextWordLookup: ((String, Int) -> [String])?
    var externalT9Lookup: ((String) -> [(bucket: Int, word: String, syllables: [String])])?
    var externalLMTransitionScore: ((String, String) -> Int)?
    var externalPrecedingContextProvider: (() -> String)?
    var externalFuzzyVariants: ((String) -> [String])?
    var externalUserBoostLookup: ((String, [String]) -> [String])?
    /// 个人词库快照：你的词在整句解码里加分，不只是事后置顶
    var externalUserLexicon: (() -> GoutouUserLexicon?)?
    /// 控制 Viterbi 网格内是否启用音节级模糊音（默认开启，精确拼音始终优先于模糊音）
    var fuzzyPinyinEnabled: Bool = true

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

    /// 后台高优队列异步预热词库与网格索引，消除键盘冷启动主线程卡顿；建索引全程锁外构建、最后微秒级原子发布。
    func preloadAsync(onReady: (@MainActor @Sendable () -> Void)? = nil) {
        if isLoaded {
            if let onReady {
                DispatchQueue.main.async(execute: onReady)
            }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.loadIfNeeded()
            if let onReady {
                DispatchQueue.main.async(execute: onReady)
            }
        }
    }

    /// 没显式 `load` 过就自己去 bundle 里读（`init()` 出来的实例走这条路，线程安全，避免重复磁盘读取）。
    func loadIfNeeded() {
        if isLoaded { return }
        buildLock.lock()
        defer { buildLock.unlock() }
        if isLoaded { return }
        loadUnlocked(
            charsText: GoutouPinyinTable.bundleText(resource: "pinyin-chars"),
            wordsText: GoutouPinyinTable.bundleText(resource: "pinyin-words")
        )
    }

    func load(charsText: String?, wordsText: String?) {
        if isLoaded { return }
        buildLock.lock()
        defer { buildLock.unlock() }
        if isLoaded { return }
        loadUnlocked(charsText: charsText, wordsText: wordsText)
    }

    /// 在 `stateLock` 之外完成全部解析与网格索引构建，避免任何 `isLoaded` 查询被建索引过程阻塞；最后微秒级原子发布。
    private func loadUnlocked(charsText: String?, wordsText: String?) {
        var localSyllableSet = Set<String>()
        var localSyllablesByDigits: [String: [String]] = [:]
        var localSyllablesByDigitPrefix: [String: [String]] = [:]
        var localSyllableRank: [String: Int] = [:]
        var localCharsTextBySyllable: [String: String] = [:]
        var localSecondaryCharsBySyllable: [String: String] = [:]
        var localWordsByPinyin: [String: [String]] = [:]
        var localJianpinWords: [String: [(bucket: Int, word: String)]] = [:]
        var localCharRank: [Character: Int] = [:]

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
                        if localCharRank[character] == nil { localCharRank[character] = index }
                        index += 1
                    }
                    continue
                }
                localSyllableSet.insert(syllable)
                let groups = parts[1].split(separator: "|", omittingEmptySubsequences: false)
                localCharsTextBySyllable[syllable] = groups.first.map(String.init) ?? ""
                localSecondaryCharsBySyllable[syllable] = groups.count > 1 ? String(groups[1]) : ""
                if let digits = GoutouPinyinTable.digits(of: syllable) {
                    localSyllablesByDigits[digits, default: []].append(syllable)
                }
            }
        }

        // 补齐 ü -> v 规范音节（lv/nv/lve/nve），修复 26 键在 lv/nv 处截断的问题；
        // 不修改 localSyllablesByDigits（九键 58/68/583/683 已有 lu/nu/lue/nue），严格保持 syllablesByDigits 原语义。
        let supplementalVChars: [(String, String)] = [
            ("lv", "虑绿旅率律吕履滤驴铝侣缕氯屡榈闾捋褛"),
            ("nv", "女钕衄恧"),
            ("lve", "略掠锊"),
            ("nve", "虐疟"),
        ]
        for (syl, chars) in supplementalVChars {
            localSyllableSet.insert(syl)
            if localCharsTextBySyllable[syl]?.isEmpty ?? true {
                localCharsTextBySyllable[syl] = chars
            }
        }

        // 构建音节常用度名次 & 九键数字前缀索引（不改动 syllablesByDigits 原顺序，保证既有测试 100% 兼容）
        // 一律按键名固定次序遍历：Swift 字典/集合的遍历次序每个实例都不同，同分候选会因此每次启动顺序不一样
        for syl in localSyllableSet.sorted() {
            var best = Int.max
            if let chars = localCharsTextBySyllable[syl] {
                for ch in chars.prefix(4) {
                    if let r = localCharRank[ch], r < best { best = r }
                }
            }
            localSyllableRank[syl] = best
            if let digits = GoutouPinyinTable.digits(of: syl) {
                var pref = ""
                for d in digits {
                    pref.append(d)
                    localSyllablesByDigitPrefix[pref, default: []].append(syl)
                }
            }
        }
        for (pref, list) in localSyllablesByDigitPrefix {
            localSyllablesByDigitPrefix[pref] = list.sorted {
                (localSyllableRank[$0] ?? Int.max) < (localSyllableRank[$1] ?? Int.max)
            }
        }

        if let wordsText = wordsText {
            for line in wordsText.split(separator: "\n") {
                let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { continue }
                let key = String(parts[0])
                guard !key.isEmpty else { continue }
                let words = parts[1].split(separator: "|").map(String.init).filter { !$0.isEmpty }
                if !words.isEmpty { localWordsByPinyin[key] = words }
            }
        }
        let localSortedWordKeys = Set(localWordsByPinyin.keys).union(Self.spokenHighFreqWords.keys).sorted()

        // 局部精确切分与贪心切分辅助（不读取尚未发布的实例属性）
        func localExactSyllables(of pinyin: String, targetCount: Int) -> [String]? {
            Self.exactSyllables(of: pinyin, targetCount: targetCount, in: localSyllableSet)
        }
        func localGreedySyllables(of pinyin: String) -> [String] {
            Self.greedySyllables(of: pinyin, in: localSyllableSet)
        }

        // 为高频词（口语核心词 2~5 字 + 内置词库 bucket >= 2 的 2~5 字词）建立轻量简拼索引
        for (py, words) in Self.spokenHighFreqWords.sorted(by: { $0.key < $1.key }) {
            for word in words where word.count >= 2 && word.count <= 5 {
                guard let segs = localExactSyllables(of: py, targetCount: word.count) else { continue }
                let abbr = String(segs.compactMap(\.first))
                guard abbr.count == segs.count else { continue }
                localJianpinWords[abbr, default: []].append((10, word))
            }
        }
        for key in localSortedWordKeys {
            guard let tokens = localWordsByPinyin[key] else { continue }
            var highTokens: [(bucket: Int, word: String)] = []
            for tok in tokens {
                if let decoded = GoutouPinyinTable.decode(tok), decoded.bucket >= 2 {
                    highTokens.append(decoded)
                }
            }
            guard !highTokens.isEmpty else { continue }
            let segs = localGreedySyllables(of: key)
            guard segs.count >= 2 && segs.count <= 5 else { continue }
            let abbr = String(segs.compactMap(\.first))
            guard abbr.count == segs.count else { continue }
            localJianpinWords[abbr, default: []].append(contentsOf: highTokens)
        }
        for (abbr, list) in localJianpinWords {
            let sorted = list.sorted { $0.bucket > $1.bucket }
            var dedup: [(bucket: Int, word: String)] = []
            var seen = Set<String>()
            for item in sorted where !seen.contains(item.word) {
                seen.insert(item.word)
                dedup.append(item)
                if dedup.count >= 12 { break }
            }
            localJianpinWords[abbr] = dedup
        }

        // 构建 O(1) 联合 Viterbi 网格索引（全量锁外构建）
        let lattice = Self.buildLatticeIndices(
            syllableSet: localSyllableSet,
            syllablesByDigits: localSyllablesByDigits,
            syllableRank: localSyllableRank,
            charsTextBySyllable: localCharsTextBySyllable,
            wordsByPinyin: localWordsByPinyin,
            charRank: localCharRank
        )

        // 微秒级原子发布（建索引全程零阻塞 `isLoaded`）
        stateLock.lock()
        syllableSet = localSyllableSet
        syllablesByDigits = localSyllablesByDigits
        syllablesByDigitPrefix = localSyllablesByDigitPrefix
        syllableRank = localSyllableRank
        charsTextBySyllable = localCharsTextBySyllable
        secondaryCharsBySyllable = localSecondaryCharsBySyllable
        wordsByPinyin = localWordsByPinyin
        sortedWordKeys = localSortedWordKeys
        jianpinWords = localJianpinWords
        charRank = localCharRank
        syllableCount = localSyllableSet.count
        wordKeyCount = localWordsByPinyin.count
        spokenPrimaryCache = lattice.spokenPrimaryCache
        topCharsByDigits = lattice.topCharsByDigits
        latticeWordsByPinyin = lattice.latticeWordsByPinyin
        latticeWordsByDigits = lattice.latticeWordsByDigits
        mixedSpokenByFirstChar = lattice.mixedSpokenByFirstChar
        fuzzySyllableMap = lattice.fuzzySyllableMap
        _isLoaded = true
        stateLock.unlock()
    }

    private struct BuiltLatticeIndices {
        var spokenPrimaryCache: [String: [Character]]
        var topCharsByDigits: [String: [(ch: Character, syllable: String)]]
        var latticeWordsByPinyin: [String: [LatticeWordEntry]]
        var latticeWordsByDigits: [String: [LatticeWordEntry]]
        var mixedSpokenByFirstChar: [Character: [(word: String, syllables: [String])]]
        var fuzzySyllableMap: [String: [String]]
    }

    private static func buildLatticeIndices(
        syllableSet: Set<String>,
        syllablesByDigits: [String: [String]],
        syllableRank: [String: Int],
        charsTextBySyllable: [String: String],
        wordsByPinyin: [String: [String]],
        charRank: [Character: Int]
    ) -> BuiltLatticeIndices {
        var spokenPrimaryCache: [String: [Character]] = [:]
        var topCharsByDigits: [String: [(ch: Character, syllable: String)]] = [:]
        var latticeWordsByPinyin: [String: [LatticeWordEntry]] = [:]
        var latticeWordsByDigits: [String: [LatticeWordEntry]] = [:]
        var mixedSpokenByFirstChar: [Character: [(word: String, syllables: [String])]] = [:]
        var fuzzySyllableMap: [String: [String]] = [:]

        func effectiveCharRank(_ ch: Character) -> Int {
            if let spoken = spokenCharPriorityRank[ch] { return spoken }
            return 300 + (charRank[ch] ?? 50000)
        }

        // 1. 缓存每个音节的口语优化单字表
        for syl in syllableSet {
            var out: [Character] = []
            var seen = Set<Character>()
            if let top = spokenTopCharsBySyllable[syl] {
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
            spokenPrimaryCache[syl] = out
        }

        func effectiveSylRank(_ syl: String) -> Int {
            if let first = spokenPrimaryCache[syl]?.first {
                return effectiveCharRank(first)
            }
            return syllableRank[syl] ?? Int.max
        }

        // 2. 九键数字串（1..6 位）→ 按音节轮询保底入选（每个合法音节至少保留前 2 字，杜绝 74 只出 shi 而丢掉起/气/日导致连打断字！）
        for (dig, syls) in syllablesByDigits {
            let valid = syls
                .filter { !nonCompositionalSyllables.contains($0) }
                .sorted { effectiveSylRank($0) < effectiveSylRank($1) }
            guard !valid.isEmpty else { continue }
            var chosen: [(ch: Character, syllable: String)] = []
            var seen = Set<Character>()
            for depth in 0..<3 {
                for syl in valid {
                    let chars = spokenPrimaryCache[syl] ?? []
                    guard depth < chars.count else { continue }
                    let ch = chars[depth]
                    if !seen.contains(ch) {
                        seen.insert(ch)
                        chosen.append((ch, syl))
                        if chosen.count >= 10 { break }
                    }
                }
                if chosen.count >= 10 { break }
            }
            chosen.sort { effectiveCharRank($0.ch) < effectiveCharRank($1.ch) }
            topCharsByDigits[dig] = chosen
        }

        // 3. 合并口语核心短语（bucket 10）与内置 21k 词库，建立 O(1) 拼音与九键数字词表（严格保证 word.count == syllables.count）
        func registerLatticeWord(pinyin: String, bucket: Int, word: String, cachedSegs: [String]?) {
            let targetCount = word.count
            guard targetCount >= 2, targetCount <= 6 else { return }
            let segs: [String]
            if let c = cachedSegs, c.count == targetCount {
                segs = c
            } else if let exact = exactSyllables(of: pinyin, targetCount: targetCount, in: syllableSet) {
                segs = exact
            } else {
                return
            }
            let entry = LatticeWordEntry(bucket: bucket, word: word, syllables: segs)
            var pyList = latticeWordsByPinyin[pinyin] ?? []
            if !pyList.contains(where: { $0.word == word }) {
                pyList.append(entry)
                latticeWordsByPinyin[pinyin] = pyList
            }
            if let dig = GoutouPinyinTable.digits(of: pinyin) {
                var digList = latticeWordsByDigits[dig] ?? []
                if !digList.contains(where: { $0.word == word }) {
                    digList.append(entry)
                    latticeWordsByDigits[dig] = digList
                }
            }
        }

        let orderedSpoken = spokenHighFreqWords.sorted { $0.key < $1.key }
        for (py, words) in orderedSpoken {
            for word in words {
                registerLatticeWord(pinyin: py, bucket: 10, word: word, cachedSegs: nil)
            }
        }
        for (py, tokens) in wordsByPinyin.sorted(by: { $0.key < $1.key }) {
            let greedy = greedySyllables(of: py, in: syllableSet)
            for tok in tokens {
                guard let decoded = GoutouPinyinTable.decode(tok) else { continue }
                registerLatticeWord(
                    pinyin: py,
                    bucket: decoded.bucket,
                    word: decoded.word,
                    cachedSegs: greedy.count == decoded.word.count ? greedy : nil
                )
            }
        }

        for (py, list) in latticeWordsByPinyin {
            latticeWordsByPinyin[py] = list.sorted { $0.bucket > $1.bucket }
        }
        for (dig, list) in latticeWordsByDigits {
            let sorted = list.sorted { $0.bucket > $1.bucket }
            latticeWordsByDigits[dig] = sorted.count > 10 ? Array(sorted.prefix(10)) : sorted
        }

        // 4. 构建首字母分桶的口语高频短语混拼索引
        for (py, words) in orderedSpoken {
            for word in words where word.count >= 2 && word.count <= 5 {
                guard let segs = exactSyllables(of: py, targetCount: word.count, in: syllableSet),
                      let firstCh = segs.first?.first else { continue }
                mixedSpokenByFirstChar[firstCh, default: []].append((word, segs))
            }
        }

        // 5. 构建音节级模糊音 O(1) 查找表
        for syl in syllableSet where !nonCompositionalSyllables.contains(syl) {
            var alts: [String] = []
            var seen = Set<String>([syl])
            func tryAlt(_ candidate: String) {
                if candidate != syl && syllableSet.contains(candidate) && !seen.contains(candidate) {
                    seen.insert(candidate)
                    alts.append(candidate)
                }
            }
            let initialPairs: [(String, String)] = [
                ("zh", "z"), ("ch", "c"), ("sh", "s"),
                ("z", "zh"), ("c", "ch"), ("s", "sh"),
                ("n", "l"), ("l", "n"),
            ]
            for (src, dst) in initialPairs where syl.hasPrefix(src) {
                tryAlt(dst + syl.dropFirst(src.count))
            }
            let finalPairs: [(String, String)] = [
                ("ang", "an"), ("an", "ang"),
                ("eng", "en"), ("en", "eng"),
                ("ing", "in"), ("in", "ing"),
            ]
            for (src, dst) in finalPairs where syl.hasSuffix(src) {
                tryAlt(String(syl.dropLast(src.count)) + dst)
            }
            if !alts.isEmpty {
                fuzzySyllableMap[syl] = alts
            }
        }

        return BuiltLatticeIndices(
            spokenPrimaryCache: spokenPrimaryCache,
            topCharsByDigits: topCharsByDigits,
            latticeWordsByPinyin: latticeWordsByPinyin,
            latticeWordsByDigits: latticeWordsByDigits,
            mixedSpokenByFirstChar: mixedSpokenByFirstChar,
            fuzzySyllableMap: fuzzySyllableMap
        )
    }

    /// 将整串拼音切分成恰好 `targetCount` 个合法音节（优先较长音节，保证每个汉字与一个音节严格 1 对 1 对齐）。
    private func exactSyllables(of pinyin: String, targetCount: Int) -> [String]? {
        Self.exactSyllables(of: pinyin, targetCount: targetCount, in: syllableSet)
    }

    private static func exactSyllables(of pinyin: String, targetCount: Int, in syllableSet: Set<String>) -> [String]? {
        let chars = Array(pinyin)
        let n = chars.count
        guard targetCount >= 1, n >= targetCount else { return nil }
        var result: [String]?
        var stack: [String] = []
        stack.reserveCapacity(targetCount)

        func dfs(_ idx: Int, _ rem: Int) {
            if result != nil { return }
            let left = n - idx
            if rem == 0 {
                if left == 0 { result = stack }
                return
            }
            if left < rem || left > rem * 6 { return }
            let maxLen = min(6, left - (rem - 1))
            for len in stride(from: maxLen, through: 1, by: -1) {
                let sub = String(chars[idx..<(idx + len)])
                guard syllableSet.contains(sub), !nonCompositionalSyllables.contains(sub) else { continue }
                stack.append(sub)
                dfs(idx + len, rem - 1)
                stack.removeLast()
                if result != nil { return }
            }
        }
        dfs(0, targetCount)
        return result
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
            for key in sortedWordKeys where key.hasPrefix(pinyin) {
                if let first = wordsByPinyin[key]?.first, let d = GoutouPinyinTable.decode(first) {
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
        /// v5.0.12：与 `candidates` 严格一一对应的候选元数据（精确消费跨度与来源）。
        let candidateItems: [GoutouCandidateItem]

        init(
            pinyinDisplay: String,
            candidates: [String],
            syllableOptions: [String],
            bestSegments: [String],
            candidateItems: [GoutouCandidateItem] = []
        ) {
            self.pinyinDisplay = pinyinDisplay
            self.candidates = candidates
            self.syllableOptions = syllableOptions
            self.bestSegments = bestSegments
            self.candidateItems = candidateItems
        }
    }

    struct WeTypeFullPinyinResult {
        let pinyinDisplay: String
        let candidates: [String]
        let bestSegments: [String]
        /// v5.0.9：来自纠错/简拼/混拼/前缀补全的整串替换词，点选后应清空整段拼音且不污染习惯词频。
        var fullConsumeCandidates: Set<String> = []
        /// v5.0.12：与 `candidates` 严格一一对应的候选元数据（精确消费跨度与来源）。
        var candidateItems: [GoutouCandidateItem] = []
    }

    /// 贪心最长音节切分（用于构建轻量简拼索引）。
    func greedySyllables(of pinyin: String) -> [String] {
        Self.greedySyllables(of: pinyin, in: syllableSet)
    }

    private static func greedySyllables(of pinyin: String, in syllableSet: Set<String>) -> [String] {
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
            if let spoken = Self.spokenHighFreqWords[key] {
                for w in spoken where !seen.contains(w) {
                    seen.insert(w)
                    found.append((10, key.count, w))
                }
            }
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

    /// 九宫格左侧拼音栏：O(1) 列出当前数字串首音节的所有合法拼音（按口语常用度排序，绝不做长串回溯卡顿）。
    func leadingSyllableOptions(
        forDigits digits: String,
        boundaries: Set<Int> = [],
        preferredFirstSyllables: [String] = []
    ) -> [String] {
        loadIfNeeded()
        guard isLoaded, !digits.isEmpty else { return [] }

        let chars = Array(digits)
        let firstCut = boundaries.filter { $0 > 0 && $0 < chars.count }.min() ?? chars.count
        let maxLen = min(firstCut, chars.count, 6)
        let preferredSet = Set(preferredFirstSyllables)

        var scored: [(priority: Int, rank: Int, syl: String)] = []
        var seen = Set<String>()

        // 1. 完整合法首音节（优先出现在最优整句路径中的音节，按口语常用度排序）
        for len in stride(from: maxLen, through: 1, by: -1) {
            let subDigits = String(chars[0..<len])
            if let exactList = syllablesByDigits[subDigits] {
                let sortedExact = exactList
                    .filter { len == chars.count || !Self.nonCompositionalSyllables.contains($0) }
                    .sorted { effectiveSyllableRank($0) < effectiveSyllableRank($1) }
                for syl in sortedExact where !seen.contains(syl) {
                    seen.insert(syl)
                    let inBest = preferredSet.contains(syl)
                    let prio = inBest ? 0 : (len >= 2 ? 1 : 3)
                    scored.append((prio, effectiveSyllableRank(syl), syl))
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
                    let r = effectiveSyllableRank(syl)
                    if let cur = prefBestRank[p] {
                        if r < cur { prefBestRank[p] = r }
                    } else {
                        prefBestRank[p] = r
                    }
                }
                let sortedPrefs = prefBestRank.sorted { $0.value < $1.value }
                for (p, r) in sortedPrefs where !seen.contains(p) {
                    seen.insert(p)
                    scored.append((len == 2 ? 2 : 4, r, p))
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
        "chuan": "穿传船串喘", "bei": "杯被北备倍背",
        "lv": "虑绿旅率律吕履滤驴铝侣缕", "nv": "女", "lve": "略掠", "nve": "虐",
        "yue": "越月约乐悦阅", "xue": "学雪血靴穴", "shun": "顺瞬吮",
    ]

    /// 26 键中文模式下高频中英混输热词表（不用切英文键盘即可直出 OK / WiFi / App / PPT / AI / MBTI / emo 等）
    private static let englishHotwords: [String: String] = [
        "ok": "OK", "wifi": "WiFi", "app": "App", "ppt": "PPT", "pdf": "PDF",
        "ai": "AI", "ios": "iOS", "iphone": "iPhone", "ipad": "iPad", "mac": "Mac",
        "bug": "bug", "vip": "VIP", "ktv": "KTV", "mbti": "MBTI", "pua": "PUA",
        "bgm": "BGM", "diy": "DIY", "emo": "emo", "citywalk": "Citywalk", "coffee": "coffee",
        "hi": "hi", "hello": "hello", "bye": "bye", "good": "good", "nice": "nice",
        "sorry": "sorry", "thanks": "thanks", "love": "love", "yes": "yes", "no": "no",
        "lol": "lol", "omg": "OMG", "cool": "cool", "cute": "cute", "busy": "busy",
    ]

    /// 26 键物理 QWERTY 邻键表（用于 <0.25ms 高速盲打误触自动纠错：woxiqng → woxiang、nihso → nihao、haodw → haode）
    private static let qwertyNeighbors: [Character: [Character]] = [
        "q": ["w", "a"], "w": ["q", "e", "s", "a"], "e": ["w", "r", "d", "s"], "r": ["e", "t", "f", "d"],
        "t": ["r", "y", "g", "f"], "y": ["t", "u", "h", "g"], "u": ["y", "i", "j", "h"], "i": ["u", "o", "k", "j"],
        "o": ["i", "p", "l", "k"], "p": ["o", "l"],
        "a": ["q", "w", "s", "z"], "s": ["a", "w", "e", "d", "x", "z"], "d": ["s", "e", "r", "f", "c", "x"],
        "f": ["d", "r", "t", "g", "v", "c"], "g": ["f", "t", "y", "h", "b", "v"], "h": ["g", "y", "u", "j", "n", "b"],
        "j": ["h", "u", "i", "k", "m", "n"], "k": ["j", "i", "o", "l", "m"], "l": ["k", "o", "p"],
        "z": ["a", "s", "x"], "x": ["z", "s", "d", "c"], "c": ["x", "d", "f", "v"], "v": ["c", "f", "g", "b"],
        "b": ["v", "g", "h", "n"], "n": ["b", "h", "j", "m"], "m": ["n", "j", "k"],
    ]

    /// 九键物理 3×3 键盘正交邻键表（6.5 九键邻键纠错：仅在原串无好结果时触发，永不排第一，受控预算不拖慢）。
    private static let t9Neighbors: [Character: [Character]] = [
        "2": ["3", "5"],
        "3": ["2", "6"],
        "4": ["5", "7"],
        "5": ["2", "4", "6", "8"],
        "6": ["3", "5", "9"],
        "7": ["4", "8"],
        "8": ["5", "7", "9"],
        "9": ["6", "8"],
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
        // 核心口语主谓 / 动补 / 疑问 / 日常高频短语（杜绝「卧室>我是」「相去>想去」「泰勒>太累」等反直觉错词）
        "woshi": ["我是"], "nishi": ["你是"], "tashi": ["他是", "她是"],
        "woxiang": ["我想"], "woxiangqu": ["我想去"], "xiangqu": ["想去"], "yaoqu": ["要去"],
        "woyao": ["我要"], "woyaoqu": ["我要去"], "woqu": ["我去"], "wozai": ["我在"],
        "woyou": ["我有"], "womei": ["我没"], "wobu": ["我不"], "wohui": ["我会"],
        "woshuo": ["我说"], "wokan": ["我看"], "woneng": ["我能"], "woye": ["我也"],
        "wohai": ["我还"], "wojiu": ["我就"], "wode": ["我的"], "wogang": ["我刚"],
        "woxian": ["我先"], "wodou": ["我都"], "wohen": ["我很"], "wozhen": ["我真"],
        "woxiangchi": ["我想吃"], "wobuxiang": ["我不想"], "wobuxiangqu": ["我不想去"],
        "nizai": ["你在"], "niyao": ["你要"], "niqu": ["你去"], "niyou": ["你有"],
        "nimei": ["你没"], "nibu": ["你不"], "nihui": ["你会"], "nishuo": ["你说"],
        "nikan": ["你看"], "nineng": ["你能"], "niye": ["你也"], "nibie": ["你别"],
        "nikuai": ["你快"], "nide": ["你的"], "nihen": ["你很"], "nishishei": ["你是谁"],
        "tade": ["她的", "他的"], "women": ["我们"], "nimen": ["你们"], "tamen": ["他们", "她们"],
        "shide": ["是的"], "duide": ["对的"], "xingde": ["行的"], "haole": ["好了"],
        "xingle": ["行了", "醒了"], "daole": ["到了"], "laile": ["来了"], "zoule": ["走了"],
        "chile": ["吃了"], "shuile": ["睡了"], "wanle": ["完了"], "leile": ["累了"], "mangle": ["忙了"],
        "buxing": ["不行"], "buxiang": ["不想"], "buqu": ["不去"], "meikong": ["没空"],
        "meisha": ["没啥"], "quna": ["去哪"], "zaina": ["在哪"], "zheli": ["这里"],
        "nali": ["哪里", "那里"], "yige": ["一个"], "zhege": ["这个"], "nage": ["那个"],
        "yixia": ["一下"], "yihui": ["一会"], "zheyang": ["这样"], "nayang": ["那样"],
        "chulai": ["出来"], "huilai": ["回来"], "guolai": ["过来"], "guoqu": ["过去"],
        "chuqu": ["出去"], "huiqu": ["回去"], "jinqu": ["进去"], "qilai": ["起来"],
        "shanglai": ["上来"], "xialai": ["下来"], "youkong": ["有空"], "youkongma": ["有空吗"],
        "zaimang": ["在忙"], "zaimangma": ["在忙吗"], "daojia": ["到家"], "daojialema": ["到家了吗"],
        "xiabanlema": ["下班了吗"], "shuixing": ["睡醒"], "shuixingle": ["睡醒了"],
        "shibushi": ["是不是"], "haobuhao": ["好不好"], "xingbuxing": ["行不行"],
        "duibudui": ["对不对"], "youmeiyou": ["有没有"], "nengbuneng": ["能不能"],
        "huibuhui": ["会不会"], "yaobuyao": ["要不要"], "xiangbuxiang": ["想不想"],
        "qubuqu": ["去不去"], "mangbumang": ["忙不忙"], "leibulei": ["累不累"],
        "chihuoguo": ["吃火锅"], "huoguo": ["火锅"], "shaokao": ["烧烤"], "waimai": ["外卖"],
        "dianwaimai": ["点外卖"], "chiwaimai": ["吃外卖"], "dayouxi": ["打游戏"],
        "xizao": ["洗澡"], "xizaole": ["洗澡了"], "qichuang": ["起床"], "zhoumo": ["周末"],
        "mingwan": ["明晚"], "jinwan": ["今晚"], "yiqi": ["一起"], "yihou": ["以后"],
        "yiqian": ["以前"], "shihou": ["时候"], "shenmeshihou": ["什么时候"],
        "zenmeyang": ["怎么样"], "zenmeban": ["怎么办"], "naicha": ["奶茶"], "kafei": ["咖啡"],
        "yibei": ["一杯"], "dianying": ["电影"], "shouji": ["手机"], "weixin": ["微信"],
        "faweixin": ["发微信"], "pengyou": ["朋友"], "pengyouquan": ["朋友圈"], "tongshi": ["同事"],
        "gongsi": ["公司"], "ditie": ["地铁"], "dache": ["打车"], "kaiche": ["开车"],
        "xiayu": ["下雨"], "tianqi": ["天气"], "zaodian": ["早点"], "zaodianshui": ["早点睡"],
        "zaodianxiuxi": ["早点休息"], "lushangxiaoxin": ["路上小心"], "gaosuwo": ["告诉我"],
        "siwole": ["死我了"], "xiaosiwole": ["笑死我了"], "keshuisiwole": ["瞌睡死我了"],
        "leisiwole": ["累死我了"], "leisile": ["累死了"], "esiwole": ["饿死我了"], "qisiwole": ["气死我了"],
        "kankan": ["看看"], "dengwo": ["等我"], "daihui": ["待会"], "zhunbei": ["准备"],
        "jianmian": ["见面"], "nane": ["哪呢"], "shishei": ["是谁"], "ganmane": ["干嘛呢"],
        "zainane": ["在哪呢"], "lema": ["了吗"], "buhaochi": ["不好吃"], "buhaowan": ["不好玩"],
        "zhemeduo": ["这么多"], "zhemewan": ["这么晚"], "zhemezao": ["这么早"],
        "duoshao": ["多少"], "duoshaoqian": ["多少钱"], "jiandao": ["见到"], "shijian": ["时间"],
        "difang": ["地方"], "shiqing": ["事情"], "dongxi": ["东西"], "wenti": ["问题"],
        "yisi": ["意思"], "qishi": ["其实"], "danshi": ["但是"], "keshi": ["可是"],
        "yinwei": ["因为"], "suoyi": ["所以"], "ruguo": ["如果"], "ranhou": ["然后"],
        "fanzheng": ["反正"], "shunbian": ["顺便"], "zhenghao": ["正好"], "ganghao": ["刚好"],
        "fangjia": ["放假"], "tailei": ["太累"], "taimang": ["太忙"], "xiaoxi": ["消息"],
        "jide": ["记得"], "zhuyi": ["注意"], "anquan": ["安全"], "daisan": ["带伞"],
        "xiaci": ["下次"], "zaiyue": ["再约"], "haohaokan": ["好好看"], "kaiwanhui": ["开完会"],
        "kandao": ["看到"], "dadianhua": ["打电话"], "geini": ["给你"], "geiwo": ["给我"],
        "chufa": ["出发"], "xialou": ["下楼"], "bucuo": ["不错"], "anpai": ["安排"],
        // v4.0.14 扩展微信日常/约会高频连打词组（覆盖含起/气/日/喝/聊/约/看/玩等易断连打场景）
        "yiqiqu": ["一起去"], "yiqichi": ["一起吃"], "yiqiwan": ["一起玩"], "shengqi": ["生气"],
        "bieshengqi": ["别生气"], "qichuangla": ["起床啦"], "qichuangle": ["起床了"],
        "xingqi": ["星期"], "xingqiyi": ["星期一"], "xingqier": ["星期二"], "xingqisan": ["星期三"],
        "xingqisi": ["星期四"], "xingqiwu": ["星期五"], "xingqiliu": ["星期六"], "xingqitian": ["星期天"],
        "shengri": ["生日"], "shengrikuaile": ["生日快乐"], "shurufa": ["输入法"], "dazi": ["打字"],
        "chifanlemei": ["吃饭了没"], "chidian": ["吃点"], "hedian": ["喝点"], "qunali": ["去哪里"],
        "qunawan": ["去哪玩"], "mingtianxiawu": ["明天下午"], "jintianwanshang": ["今天晚上"],
        "mingtianwanshang": ["明天晚上"], "fageini": ["发给你"], "geinifa": ["给你发"],
        "kanyixia": ["看一下"], "chabuduo": ["差不多"], "taihaole": ["太好了"], "zenmehuishi": ["怎么回事"],
        "gangcaizaimang": ["刚才在忙"], "dengwoyixia": ["等我一下"], "mashangdao": ["马上到"],
        "chulaichifan": ["出来吃饭"], "wandianliao": ["晚点聊"], "xianquxizao": ["先去洗澡"],
        "ganggangkandao": ["刚刚看到"], "shuizhaole": ["睡着了"], "xinglema": ["醒了吗"],
        "esile": ["饿死了"], "xiaosile": ["笑死了"], "bietaileile": ["别太累了"], "haohaoxiuxi": ["好好休息"],
        "honghongni": ["哄哄你"], "baoyixia": ["抱一下"], "qinyige": ["亲一个"], "xihuanni": ["喜欢你"],
        "haoxiangni": ["好想你"], "xiangjianni": ["想见你"], "yuegefan": ["约个饭"], "kangedianying": ["看个电影"],
        "hebeinaicha": ["喝杯奶茶"], "chidunhaode": ["吃顿好的"], "maidiandongxi": ["买点东西"],
        "paizhangzhao": ["拍张照"], "diangezan": ["点个赞"], "yuyin": ["语音"], "shipin": ["视频"],
        "buhuiba": ["不会吧"], "haojiahuo": ["好家伙"], "meishashi": ["没啥事"], "youdiankun": ["有点困"],
        "youdiane": ["有点饿"], "youdianlei": ["有点累"], "youdianleng": ["有点冷"], "youdianre": ["有点热"],
        "tainanle": ["太难了"], "gaodingle": ["搞定了"], "nonghaole": ["弄好了"], "facuole": ["发错了"],
        "chehuile": ["撤回了"], "denghuishuo": ["等会说"], "huitoujian": ["回头见"],
        "zaodianhuijia": ["早点回家"], "daojiagaosuwo": ["到家告诉我"], "wananhaomeng": ["晚安好梦"],
        "zaoshanghao": ["早上好"], "zhongwuhao": ["中午好"], "wanshanghao": ["晚上好"], "bukeqi": ["不客气"],
        "xiela": ["谢啦"], "xinkula": ["辛苦啦"], "nizhenhao": ["你真好"], "wofale": ["我发了"],
        "wojuede": ["我觉得"], "woganjue": ["我感觉"], "womingbai": ["我明白"], "wodongni": ["我懂你"],
        "wozhidao": ["我知道"], "wowangle": ["我忘了"], "wocuole": ["我错了"], "bieduoxiang": ["别多想"],
        "biedanxin": ["别担心"], "fangxinba": ["放心吧"], "jiaogeiwo": ["交给我"], "doukeyi": ["都可以"],
        "tingnide": ["听你的"], "kannianpai": ["看你安排"], "nijueding": ["你决定"], "suishidouxing": ["随时都行"],
        "woqingke": ["我请客"], "qingnichifan": ["请你吃饭"], "chishaokao": ["吃烧烤"], "chiyexiao": ["吃夜宵"],
        "sansanbu": ["散散步"], "kanriluo": ["看日落"], "quhaibian": ["去海边"], "guanggongyuan": ["逛公园"],
        "mainaicha": ["买奶茶"], "chitianpin": ["吃甜品"], "chiriliao": ["吃日料"], "chikaorou": ["吃烤肉"],
        "haidilao": ["海底捞"], "xingbake": ["星巴克"], "ruixing": ["瑞幸"], "jubensha": ["剧本杀"],
        "tuokouxiu": ["脱口秀"], "yanchanghui": ["演唱会"], "youlechang": ["游乐场"], "yinyuejie": ["音乐节"],
        "gaoqingshang": ["高情商"], "qingxujiazhi": ["情绪价值"], "shuangxiangbenfu": ["双向奔赴"],
        // v5.0.1 补齐微信最高频主谓整句（确保简拼 nzgm/wxn/wqcf 与混拼 woxni/nizaigm/woqchifan 一步直出！）
        "woxiangni": ["我想你"], "wohenxiangni": ["我很想你"], "nizaiganma": ["你在干嘛"],
        "nizaiganmane": ["你在干嘛呢"], "woquchifan": ["我去吃饭"], "woxiangquchifan": ["我想去吃饭"],
        "woyoudiane": ["我有点饿"], "haojiubujian": ["好久不见"], "meishiba": ["没事吧"],
        "zenmela": ["怎么啦"], "wananla": ["晚安啦"], "chifanle": ["吃饭了"], "daojiale": ["到家了"],
        "woquxizao": ["我去洗澡"], "woxianshuile": ["我先睡了"], "nihao": ["你好"],
    ]

    /// 计算口语优化后的单字排名（日常高频微信字稳居 0...199，其余按原有词库词频顺排）。
    private func effectiveSpokenCharRank(_ ch: Character) -> Int {
        if let spoken = Self.spokenCharPriorityRank[ch] {
            return spoken
        }
        let base = charRank[ch] ?? 50000
        return 300 + base
    }

    private func effectiveSyllableRank(_ syl: String) -> Int {
        if let first = spokenPrimaryChars(forSyllable: syl).first {
            return effectiveSpokenCharRank(first)
        }
        return syllableRank[syl] ?? Int.max
    }

    /// 获取音节的口语优化单字序列（O(1) 查预构建缓存，零堆分配）。
    private func spokenPrimaryChars(forSyllable syl: String) -> [Character] {
        if let cached = spokenPrimaryCache[syl] {
            return cached
        }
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

    /// 微信输入法九宫格统一实时计算（v4.0.14 联合非重叠 Viterbi + 多段音节锁定 + 30万 Pro 词库网格引擎）：
    /// 1. 单音节保护：7484=水/睡/谁、8426=天、3426=点/电/掉、9426=小/先/笑/找/现、5426=见/叫/聊/连、6264=忙；
    /// 2. 多音节整句：严格单调对数概率 + 30 万 Pro 词库接入网格转移，打 `969426478` 一步出「我想去」，长句连打毫秒级不卡顿；
    /// 3. 多段音节锁定：点左栏锁定第 1 音节后，左栏立刻切换为后续剩余数字的拼音选项，可连续定音并直接选后面拼音的字！
    func weTypeNineKeyState(
        digits: String,
        lockedFirstSyllable: String? = nil,
        boundaries: Set<Int> = [],
        limit: Int = 28
    ) -> WeTypeNineKeyResult {
        if let locked = lockedFirstSyllable, !locked.isEmpty {
            if syllableSet.contains(locked), digits.count >= locked.count,
               GoutouPinyinTable.digits(of: locked) == String(digits.prefix(locked.count)) {
                return weTypeNineKeyState(
                    digits: digits,
                    lockedSyllables: [locked],
                    lockedPrefix: nil,
                    boundaries: boundaries,
                    limit: limit
                )
            }
            return weTypeNineKeyState(
                digits: digits,
                lockedSyllables: [],
                lockedPrefix: locked,
                boundaries: boundaries,
                limit: limit
            )
        }
        return weTypeNineKeyState(
            digits: digits,
            lockedSyllables: [],
            lockedPrefix: nil,
            boundaries: boundaries,
            limit: limit
        )
    }

    func weTypeNineKeyState(
        digits: String,
        lockedSyllables: [String],
        lockedPrefix: String? = nil,
        boundaries: Set<Int> = [],
        limit: Int = 28,
        precedingContextOverride: String? = nil
    ) -> WeTypeNineKeyResult {
        loadIfNeeded()
        guard isLoaded, !digits.isEmpty else {
            return WeTypeNineKeyResult(pinyinDisplay: "", candidates: [], syllableOptions: [], bestSegments: [])
        }

        let chars = Array(digits)
        let n = chars.count

        // 校验已锁定音节链是否仍与当前数字前缀一致
        var validLocked: [String] = []
        var lockedDigitCount = 0
        for syl in lockedSyllables {
            let len = syl.count
            guard lockedDigitCount + len <= n else { break }
            let subDigits = String(chars[lockedDigitCount..<(lockedDigitCount + len)])
            guard syllableSet.contains(syl), GoutouPinyinTable.digits(of: syl) == subDigits else { break }
            validLocked.append(syl)
            lockedDigitCount += len
        }
        let activePrefix: String? = {
            guard let p = lockedPrefix, !p.isEmpty, lockedDigitCount < n else { return nil }
            let remLen = n - lockedDigitCount
            guard p.count <= remLen else { return nil }
            let sub = String(chars[lockedDigitCount..<(lockedDigitCount + p.count)])
            return GoutouPinyinTable.digits(of: p) == sub ? p : nil
        }()

        // 检查整个数字串是否本身对应合法单音节（单音节强保护）
        let isSingleLockedMatch = validLocked.count == 1 && lockedDigitCount == n
        let rawDirectSingles = (boundaries.isEmpty && validLocked.count <= 1 && (validLocked.isEmpty || isSingleLockedMatch))
            ? (syllablesByDigits[digits] ?? [])
            : []
        let directSingleSyllables: [String] = rawDirectSingles
            .filter { syl in
                if let only = validLocked.first { return syl == only }
                if let p = activePrefix { return syl.hasPrefix(p) }
                return true
            }
            .sorted { a, b in
                let ra = effectiveSyllableRank(a)
                let rb = effectiveSyllableRank(b)
                if ra != rb { return ra < rb }
                return (syllableRank[a] ?? Int.max) < (syllableRank[b] ?? Int.max)
            }
        let hasDirectSingleSyllable = !directSingleSyllables.isEmpty

        var resultItems: [GoutouCandidateItem] = []
        var seen = Set<String>()
        func addItem(_ item: GoutouCandidateItem) {
            guard resultItems.count < limit, !seen.contains(item.text) else { return }
            guard !item.text.isEmpty, !item.text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "'") }) else { return }
            seen.insert(item.text)
            resultItems.append(item)
        }
        func addWords(
            _ words: [String],
            consumedInputCount: Int,
            consumedSegments: [String],
            source: GoutouCandidateSource,
            consumesAllInput: Bool,
            allowsFrequencyLearning: Bool,
            learnPinyinKey: String,
            learnDigitKey: String?
        ) {
            let clamped = max(0, min(consumedInputCount, n))
            for word in words {
                addItem(GoutouCandidateItem(
                    text: word,
                    consumedInputCount: clamped,
                    consumedSegments: consumedSegments,
                    source: source,
                    consumesAllInput: consumesAllInput,
                    allowsFrequencyLearning: allowsFrequencyLearning,
                    learnPinyinKey: learnPinyinKey,
                    learnDigitKey: learnDigitKey
                ))
            }
        }

        // 1. 单音节快路径（1..6 位且本身是合法单音节，如 64=ni, 7484=shui, 8426=tian, 9426=xiao/xian/zhao, 5426=jian/jiao/liao）
        if hasDirectSingleSyllable {
            let primarySyl = directSingleSyllables[0]
            let bestSegments = [primarySyl]
            let pinyinDisplay = primarySyl
            let options = leadingSyllableOptions(
                forDigits: digits,
                boundaries: boundaries,
                preferredFirstSyllables: directSingleSyllables
            )

            // 收集单音节单字池（口语高频单字稳居前排，且逐字保留对应音节）
            let orderedCharsWithSyl = collectOrderedCharsWithSyllable(forSyllables: directSingleSyllables)
            let fullDigKey = "d:\(digits)"

            // 同数字 2 字碰撞词（如 7484=气体、8426=提案、3426=迪奥）放到常用单字后面
            let collisionEntries = (latticeWordsByDigits[digits] ?? [])
                .filter { entry in
                    if let only = validLocked.first { return entry.syllables.first == only }
                    if let p = activePrefix { return (entry.syllables.first ?? "").hasPrefix(p) }
                    return true
                }

            func appendSingleChars(_ slice: ArraySlice<(word: String, syllable: String)>) {
                for entry in slice {
                    addItem(GoutouCandidateItem(
                        text: entry.word,
                        consumedInputCount: n,
                        consumedSegments: [entry.syllable],
                        source: .exactSingleSyllable,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: entry.syllable,
                        learnDigitKey: fullDigKey
                    ))
                }
            }

            if n == 1 {
                appendSingleChars(orderedCharsWithSyl[...])
            } else {
                appendSingleChars(orderedCharsWithSyl.prefix(8))
                for entry in collisionEntries.prefix(4) {
                    addItem(GoutouCandidateItem(
                        text: entry.word,
                        consumedInputCount: n,
                        consumedSegments: entry.syllables,
                        source: .exactWord,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: entry.syllables.joined(),
                        learnDigitKey: fullDigKey
                    ))
                }
                // 2~4 位单音节允许少量前缀联想词垫后（不污染单音节习惯词频）
                if n >= 2 {
                    let prefWords = wordsWithPrefix(primarySyl, limit: 6).map(\.word)
                    addWords(
                        Array(prefWords.prefix(4)),
                        consumedInputCount: n,
                        consumedSegments: bestSegments,
                        source: .prefixCompletion,
                        consumesAllInput: true,
                        allowsFrequencyLearning: false,
                        learnPinyinKey: "",
                        learnDigitKey: nil
                    )
                }
                appendSingleChars(orderedCharsWithSyl[...])
            }

            let finalItems = Array(applyHabitBoost(
                digits: digits,
                pinyinKey: primarySyl,
                totalDigits: n,
                fallbackSegments: bestSegments,
                items: resultItems
            ).prefix(limit))
            return WeTypeNineKeyResult(
                pinyinDisplay: pinyinDisplay,
                candidates: finalItems.map(\.text),
                syllableOptions: options,
                bestSegments: bestSegments,
                candidateItems: finalItems
            )
        }

        // 2. 多音节 / 多段锁定 / 未打完前缀快路径：一次 O(N) 联合非重叠 Viterbi + 2/3-gram 量化对数概率模型 + 增量 DP 复用
        // 前文语境每轮解码只读取一次
        let rawPrecedingContext = precedingContextOverride ?? externalPrecedingContextProvider?()
        let precedingContext = GoutouIMEInvariantGuard.extractPrecedingChineseContext(from: rawPrecedingContext)
        let useV2LM = externalLexiconPro?.hasV2LanguageModel == true
        let lattice = decodeNineKeyLattice(
            digits: chars,
            lockedSyllables: validLocked,
            lockedPrefix: activePrefix,
            boundaries: boundaries,
            beamWidth: useV2LM ? lmDecodingParams.nineKeyBeamWidth : 20,
            precedingContext: precedingContext
        )

        let bestHyp = lattice.hypotheses.first
        let bestCompleteSegs = bestHyp?.segments ?? validLocked
        let bestPos = max(lattice.bestPos, lockedDigitCount)
        let tailDigits = bestPos < n ? String(chars[bestPos..<n]) : ""
        let tailPinyin: String
        if !tailDigits.isEmpty {
            if let ap = activePrefix, bestPos == lockedDigitCount, tailDigits.count >= ap.count {
                let rest = String(tailDigits.dropFirst(ap.count))
                tailPinyin = rest.isEmpty ? ap : (ap + "'" + bestPartialPinyin(forDigits: rest))
            } else {
                tailPinyin = bestPartialPinyin(forDigits: tailDigits)
            }
        } else {
            tailPinyin = ""
        }

        let bestSegments: [String]
        let pinyinDisplay: String
        if !bestCompleteSegs.isEmpty {
            if tailPinyin.isEmpty {
                bestSegments = bestCompleteSegs
                pinyinDisplay = bestCompleteSegs.joined(separator: "'")
            } else {
                bestSegments = bestCompleteSegs + [tailPinyin]
                pinyinDisplay = (bestCompleteSegs + [tailPinyin]).joined(separator: "'")
            }
        } else {
            let chosenPrefix = activePrefix ?? bestPartialPinyin(forDigits: digits)
            bestSegments = [chosenPrefix]
            pinyinDisplay = chosenPrefix
        }

        // 左侧拼音栏智能递进：若用户已经锁定了前 k 个音节（lockedDigitCount < n），左栏立刻展示「后续未锁定数字串」的可选拼音！
        let options: [String]
        if lockedDigitCount < n {
            let remainingDigits = String(chars[lockedDigitCount..<n])
            let shiftedBounds = Set(boundaries.compactMap { b -> Int? in
                let s = b - lockedDigitCount
                return s > 0 && s < remainingDigits.count ? s : nil
            })
            let preferredNext: [String] = lattice.hypotheses.compactMap { h in
                h.segments.count > validLocked.count ? h.segments[validLocked.count] : nil
            }
            var rawOpts = leadingSyllableOptions(
                forDigits: remainingDigits,
                boundaries: shiftedBounds,
                preferredFirstSyllables: preferredNext
            )
            if let ap = activePrefix {
                let filtered = rawOpts.filter { $0.hasPrefix(ap) || $0 == ap }
                if !filtered.isEmpty { rawOpts = filtered }
            }
            options = rawOpts
        } else {
            // 全部数字已锁定完时，展示末位音节备选，方便随时微调
            let lastLen = validLocked.last?.count ?? 0
            let lastStart = max(0, n - lastLen)
            let lastDigits = String(chars[lastStart..<n])
            options = leadingSyllableOptions(
                forDigits: lastDigits,
                boundaries: [],
                preferredFirstSyllables: validLocked.last.map { [$0] } ?? []
            )
        }

        let fullDigKey = "d:\(digits)"

        // 2a. 若整串完整命中（无残尾数字）：v2 模式下以统一 2/3-gram 对数概率整句居首，再补充精确整词与前缀词
        if tailDigits.isEmpty && bestCompleteSegs.count >= 2 {
            var topPaths: [[String]] = []
            var pathSeen = Set<String>()
            for h in lattice.hypotheses.prefix(4) {
                let k = h.segments.joined()
                if !pathSeen.contains(k) {
                    pathSeen.insert(k)
                    topPaths.append(h.segments)
                }
            }
            if !useV2LM {
                for path in topPaths.prefix(2) {
                    let joined = path.joined()
                    if let spoken = Self.spokenHighFreqWords[joined] {
                        addWords(
                            spoken.filter { $0.count == path.count },
                            consumedInputCount: n,
                            consumedSegments: path,
                            source: .exactWord,
                            consumesAllInput: true,
                            allowsFrequencyLearning: true,
                            learnPinyinKey: joined,
                            learnDigitKey: fullDigKey
                        )
                    }
                }
            }
            for h in lattice.hypotheses.prefix(6) {
                let hDigits = h.segments.reduce(0) { $0 + $1.count }
                addItem(GoutouCandidateItem(
                    text: h.text,
                    consumedInputCount: min(hDigits, n),
                    consumedSegments: h.segments,
                    source: .latticeSentence,
                    consumesAllInput: hDigits >= n,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: h.segments.joined(),
                    learnDigitKey: hDigits >= n ? fullDigKey : "d:\(String(chars[0..<min(hDigits, n)]))"
                ))
            }
            if useV2LM {
                for path in topPaths.prefix(2) {
                    let joined = path.joined()
                    if let spoken = Self.spokenHighFreqWords[joined] {
                        addWords(
                            spoken.filter { $0.count == path.count },
                            consumedInputCount: n,
                            consumedSegments: path,
                            source: .exactWord,
                            consumesAllInput: true,
                            allowsFrequencyLearning: true,
                            learnPinyinKey: joined,
                            learnDigitKey: fullDigKey
                        )
                    }
                }
            }

            for path in topPaths.prefix(2) where path.count <= 6 {
                let joined = path.joined()
                if let ext = externalExactLookup?(joined) {
                    let matched = ext.filter { $0.word.count == path.count && $0.bucket >= 2 }.map(\.word)
                    addWords(
                        Array(matched.prefix(4)),
                        consumedInputCount: n,
                        consumedSegments: path,
                        source: .exactWord,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: joined,
                        learnDigitKey: fullDigKey
                    )
                }
            }

            if let directWords = latticeWordsByDigits[digits] {
                let matched = directWords
                    .filter { Self.segmentsMatchLocks($0.syllables, lockedSyllables: validLocked, lockedPrefix: activePrefix) }
                for entry in matched.prefix(6) {
                    addItem(GoutouCandidateItem(
                        text: entry.word,
                        consumedInputCount: n,
                        consumedSegments: entry.syllables,
                        source: .exactWord,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: entry.syllables.joined(),
                        learnDigitKey: fullDigKey
                    ))
                }
            }

            // 分段前缀高频词（每条精确携带自身前缀音节与数字跨度，绝不套用其他候选的切分）
            var prefixSourcePaths: [[String]] = []
            if bestCompleteSegs.count >= 3 {
                prefixSourcePaths.append(bestCompleteSegs)
            }
            for path in topPaths.dropFirst().prefix(2) where path.count >= 3 {
                prefixSourcePaths.append(path)
            }
            for segPath in prefixSourcePaths {
                for pref in collectPrefixPhrasesWithSegments(segments: segPath, maxPerLength: 2) {
                    let prefDigits = pref.segments.reduce(0) { $0 + $1.count }
                    guard prefDigits > 0, prefDigits < n else { continue }
                    addItem(GoutouCandidateItem(
                        text: pref.word,
                        consumedInputCount: prefDigits,
                        consumedSegments: pref.segments,
                        source: .prefixPhrase,
                        consumesAllInput: false,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: pref.segments.joined(),
                        learnDigitKey: "d:\(String(chars[0..<prefDigits]))"
                    ))
                }
            }
        } else {
            // 2b. 未打完尾键（例如 96942647 = wo'xiang'q 或 644 = ni'h）：先给前缀联想整词 + 实时补全整句，再给保留尾部的已完成前半整句！
            if !bestCompleteSegs.isEmpty {
                let cleanTail = tailPinyin.replacingOccurrences(of: "'", with: "")
                let prefixKey = bestCompleteSegs.joined() + cleanTail
                if prefixKey.count >= 2 {
                    var prefAll: [(bucket: Int, word: String)] = wordsWithPrefix(prefixKey, limit: 8)
                    if let extPref = externalPrefixLookup?(prefixKey, 8) {
                        prefAll.append(contentsOf: extPref)
                    }
                    prefAll.sort { $0.bucket > $1.bucket }
                    addWords(
                        Array(prefAll.prefix(6).map(\.word)),
                        consumedInputCount: n,
                        consumedSegments: bestSegments,
                        source: .prefixCompletion,
                        consumesAllInput: true,
                        allowsFrequencyLearning: false,
                        learnPinyinKey: "",
                        learnDigitKey: nil
                    )
                }
                // 若尾段是合法数字前缀，实时拼接「已完成前半 + 尾段最常用字」让打字过程始终连贯不断裂
                if let firstHyp = lattice.hypotheses.first, !tailDigits.isEmpty,
                   let tailSyl = (syllablesByDigitPrefix[tailDigits] ?? []).first(where: { !Self.nonCompositionalSyllables.contains($0) }),
                   let tailChar = spokenPrimaryChars(forSyllable: tailSyl).first {
                    addItem(GoutouCandidateItem(
                        text: firstHyp.text + String(tailChar),
                        consumedInputCount: n,
                        consumedSegments: bestSegments,
                        source: .prefixCompletion,
                        consumesAllInput: true,
                        allowsFrequencyLearning: false,
                        learnPinyinKey: "",
                        learnDigitKey: nil
                    ))
                }
                for h in lattice.hypotheses.prefix(4) {
                    let hypDigits = h.segments.reduce(0) { $0 + $1.count }
                    let clamped = max(1, min(hypDigits, n))
                    let isFull = (clamped >= n)
                    addItem(GoutouCandidateItem(
                        text: h.text,
                        consumedInputCount: clamped,
                        consumedSegments: h.segments,
                        source: isFull ? .latticeSentence : .prefixPhrase,
                        consumesAllInput: isFull,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: h.segments.joined(),
                        learnDigitKey: "d:\(String(chars[0..<clamped]))"
                    ))
                }
            }
        }

        // 2c. 短串九键简拼联想（2~5 位数字，如 76=sm→什么、969=zmy→怎么样、2497=bhys→不好意思）
        if n >= 2 && n <= 5 && validLocked.isEmpty && activePrefix == nil {
            let abbrs = digitJianpinCombinations(chars, maxCount: 20)
            var jpWords: [(bucket: Int, word: String)] = []
            var jpSeen = Set<String>()
            for abbr in abbrs {
                for item in jianpinWords[abbr] ?? [] where !jpSeen.contains(item.word) {
                    jpSeen.insert(item.word)
                    jpWords.append(item)
                }
            }
            jpWords.sort { $0.bucket > $1.bucket }
            addWords(
                Array(jpWords.prefix(4).map(\.word)),
                consumedInputCount: n,
                consumedSegments: bestSegments,
                source: .jianpin,
                consumesAllInput: true,
                allowsFrequencyLearning: false,
                learnPinyinKey: "",
                learnDigitKey: nil
            )
        }

        // 2d. 若已锁多段音节且处于完整匹配态，也优先补充「已锁前缀词」（精确消费 lockedDigitCount，保留未锁尾部！）
        if validLocked.count >= 2 && lockedDigitCount > 0 {
            let lockedKey = validLocked.joined()
            let lockedFull = (lockedDigitCount >= n)
            let lockedDigKey = "d:\(String(chars[0..<min(lockedDigitCount, n)]))"
            if let spoken = Self.spokenHighFreqWords[lockedKey] {
                addWords(
                    spoken.filter { $0.count == validLocked.count },
                    consumedInputCount: lockedDigitCount,
                    consumedSegments: validLocked,
                    source: lockedFull ? .exactWord : .prefixPhrase,
                    consumesAllInput: lockedFull,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: lockedKey,
                    learnDigitKey: lockedDigKey
                )
            }
            if let ext = externalExactLookup?(lockedKey) {
                addWords(
                    Array(ext.filter { $0.word.count == validLocked.count && $0.bucket >= 2 }.prefix(3).map(\.word)),
                    consumedInputCount: lockedDigitCount,
                    consumedSegments: validLocked,
                    source: lockedFull ? .exactWord : .prefixPhrase,
                    consumesAllInput: lockedFull,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: lockedKey,
                    learnDigitKey: lockedDigKey
                )
            }
        }

        // 2e. 首音节单字兜底（每个单字精确绑定自身所属音节与数字长度，如 54268426 里「聊」消 4 位留 8426，「里」消 2 位留 268426！）
        var firstSyls: [String] = []
        var fsSeen = Set<String>()
        if let firstLocked = validLocked.first {
            firstSyls = [firstLocked]
            fsSeen.insert(firstLocked)
        } else {
            for h in lattice.hypotheses {
                if let s = h.segments.first, !fsSeen.contains(s) {
                    fsSeen.insert(s)
                    firstSyls.append(s)
                }
            }
            // 也补齐数字串开头存在的其他合法首音节（例如 54268426 同时涵盖 liao(4) 与 li(2)），确保按不同切分选单字时扣位准确
            let firstCut = boundaries.filter { $0 > 0 && $0 < n }.min() ?? n
            let maxLeadLen = min(firstCut, n, 6)
            if activePrefix == nil {
                for len in stride(from: maxLeadLen, through: 2, by: -1) {
                    let subDig = String(chars[0..<len])
                    if let exactList = syllablesByDigits[subDig] {
                        let sortedExact = exactList
                            .filter { !Self.nonCompositionalSyllables.contains($0) }
                            .sorted { effectiveSyllableRank($0) < effectiveSyllableRank($1) }
                        for s in sortedExact.prefix(2) where !fsSeen.contains(s) {
                            fsSeen.insert(s)
                            firstSyls.append(s)
                        }
                    }
                }
            }
            if firstSyls.isEmpty {
                if let p = activePrefix {
                    firstSyls = (syllablesByDigitPrefix[digits] ?? []).filter { $0.hasPrefix(p) }
                } else {
                    firstSyls = Array((syllablesByDigitPrefix[digits] ?? []).prefix(8))
                }
            }
        }
        let orderedLeading = collectOrderedCharsWithSyllable(forSyllables: firstSyls)
        for entry in orderedLeading {
            let syl = entry.syllable
            let exactMatchPrefix = syl.count <= n && GoutouPinyinTable.digits(of: syl) == String(chars[0..<syl.count])
            if exactMatchPrefix {
                let isFull = (syl.count == n)
                addItem(GoutouCandidateItem(
                    text: entry.word,
                    consumedInputCount: syl.count,
                    consumedSegments: [syl],
                    source: isFull ? .exactSingleSyllable : .leadingChar,
                    consumesAllInput: isFull,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: syl,
                    learnDigitKey: "d:\(String(chars[0..<syl.count]))"
                ))
            } else {
                addItem(GoutouCandidateItem(
                    text: entry.word,
                    consumedInputCount: n,
                    consumedSegments: [syl],
                    source: .prefixCompletion,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: "",
                    learnDigitKey: nil
                ))
            }
        }

        // 2e-2. 九键邻键纠错（6.5）：仅在原串无好结果（未完整切分或置信度极低）时触发，永不排第 1，预算受控不拖慢。
        if validLocked.isEmpty && activePrefix == nil && boundaries.isEmpty && n >= 4 && n <= 16 && !resultItems.isEmpty {
            let needsTypoHelp: Bool
            if !tailDigits.isEmpty {
                needsTypoHelp = true
            } else if useV2LM, let top = bestHyp {
                let avgPerSeg = top.score / max(1, bestCompleteSegs.count)
                let hasExactWord = (externalLexiconPro?.t9WordsWithLogProb(forDigits: digits).first?.logProbQ16 ?? -30000) >= -11000
                needsTypoHelp = !hasExactWord && avgPerSeg < -9200
            } else if !useV2LM, let top = bestHyp {
                needsTypoHelp = top.score < -145 * max(1, bestCompleteSegs.count)
            } else {
                needsTypoHelp = true
            }
            if needsTypoHelp {
                let typoHits = resolveNineKeyTypoCorrection(
                    digits: chars,
                    failPos: bestPos < n ? bestPos : max(0, n - 2),
                    precedingContext: precedingContext
                )
                if !typoHits.isEmpty {
                    // 严格插入第 1 位之后（绝不排第 1），不污染习惯词频
                    var insertIdx = min(1, resultItems.count)
                    for word in typoHits.prefix(2) where !seen.contains(word) {
                        seen.insert(word)
                        let typoItem = GoutouCandidateItem(
                            text: word,
                            consumedInputCount: n,
                            consumedSegments: [],
                            source: .typoCorrection,
                            consumesAllInput: true,
                            allowsFrequencyLearning: false,
                            learnPinyinKey: "",
                            learnDigitKey: nil
                        )
                        if resultItems.count < limit {
                            resultItems.insert(typoItem, at: insertIdx)
                            insertIdx += 1
                        } else if insertIdx < limit {
                            resultItems.insert(typoItem, at: insertIdx)
                            resultItems.removeLast()
                            insertIdx += 1
                        }
                    }
                }
            }
        }

        let pyKey = pinyinDisplay.replacingOccurrences(of: "'", with: "")
        let finalItems = Array(applyHabitBoost(
            digits: digits,
            pinyinKey: pyKey,
            totalDigits: n,
            fallbackSegments: bestSegments,
            items: resultItems
        ).prefix(limit))

        return WeTypeNineKeyResult(
            pinyinDisplay: pinyinDisplay,
            candidates: finalItems.map(\.text),
            syllableOptions: options,
            bestSegments: bestSegments,
            candidateItems: finalItems
        )
    }

    private static func segmentsMatchLocks(
        _ segments: [String],
        lockedSyllables: [String],
        lockedPrefix: String?
    ) -> Bool {
        for (idx, lock) in lockedSyllables.enumerated() {
            guard idx < segments.count, segments[idx] == lock else { return false }
        }
        if let p = lockedPrefix, !p.isEmpty {
            let nextIdx = lockedSyllables.count
            guard nextIdx < segments.count, segments[nextIdx].hasPrefix(p) else { return false }
        }
        return true
    }

    private func collectOrderedCharsWithSyllable(forSyllables syls: [String]) -> [(word: String, syllable: String)] {
        var charPool: [(secondary: Int, ch: Character, syllable: String)] = []
        var charSeen = Set<Character>()
        for syl in syls {
            let primary = spokenPrimaryChars(forSyllable: syl)
            let secondary = Array(secondaryCharsBySyllable[syl] ?? "")
            for ch in primary where !charSeen.contains(ch) {
                charSeen.insert(ch)
                charPool.append((0, ch, syl))
            }
            for ch in secondary where !charSeen.contains(ch) {
                charSeen.insert(ch)
                charPool.append((1, ch, syl))
            }
        }
        charPool.sort {
            $0.secondary == $1.secondary
                ? effectiveSpokenCharRank($0.ch) < effectiveSpokenCharRank($1.ch)
                : $0.secondary < $1.secondary
        }
        return charPool.map { (String($0.ch), $0.syllable) }
    }

    private func applyHabitBoost(
        digits: String,
        pinyinKey: String,
        totalDigits: Int,
        fallbackSegments: [String],
        items: [GoutouCandidateItem]
    ) -> [GoutouCandidateItem] {
        guard !items.isEmpty else { return items }
        let baseTexts = items.map(\.text)
        // 先按拼音继承跨键盘习惯，再按九宫格精确数字键 d:<digits> 优胜覆盖，选过一次立刻记住并置顶！
        let boostedByPinyin = externalUserBoostLookup?(pinyinKey, baseTexts) ?? baseTexts
        let habitKey = "d:\(digits)"
        let boostedTexts = externalUserBoostLookup?(habitKey, boostedByPinyin) ?? boostedByPinyin
        return Self.reorderItemsPreservingMetadata(
            items: items,
            orderedTexts: withoutBlocked(boostedTexts),
            totalInputUnits: totalDigits,
            fallbackSegments: fallbackSegments,
            learnPinyinKey: pinyinKey,
            learnDigitKey: habitKey
        )
    }

    /// 你长按选了「不再出现」的词；全被拉黑时保留原样，不能让候选栏空掉
    private func withoutBlocked(_ texts: [String]) -> [String] {
        guard let blocked = externalUserLexicon?()?.blocked, !blocked.isEmpty else { return texts }
        let kept = texts.filter { !blocked.contains($0) }
        return kept.isEmpty ? texts : kept
    }

    /// 汉字串的拼音读法（联系人名字进词库用）。多音字最多取 2 种读法、总共 4 种组合；有生僻字读不出来就返回空。
    func readings(of word: String) -> [[String]] {
        var combos: [[String]] = [[]]
        for ch in word {
            let syls = syllableSet
                .filter { syl in
                    !Self.nonCompositionalSyllables.contains(syl)
                        && (charsTextBySyllable[syl]?.contains(ch) == true || secondaryCharsBySyllable[syl]?.contains(ch) == true)
                }
                .sorted { lhs, rhs in
                    let l = secondaryCharsBySyllable[lhs]?.contains(ch) == true
                    let r = secondaryCharsBySyllable[rhs]?.contains(ch) == true
                    return l == r ? lhs < rhs : !l
                }
                .prefix(2)
            guard !syls.isEmpty else { return [] }
            combos = Array(combos.flatMap { head in syls.map { head + [$0] } }.prefix(4))
        }
        return combos
    }

    private static func reorderItemsPreservingMetadata(
        items: [GoutouCandidateItem],
        orderedTexts: [String],
        totalInputUnits: Int,
        fallbackSegments: [String],
        learnPinyinKey: String,
        learnDigitKey: String?
    ) -> [GoutouCandidateItem] {
        var lookup: [String: (index: Int, item: GoutouCandidateItem)] = [:]
        for (idx, item) in items.enumerated() where lookup[item.text] == nil {
            lookup[item.text] = (idx, item)
        }
        var out: [GoutouCandidateItem] = []
        var seen = Set<String>()
        for (newIdx, word) in orderedTexts.enumerated() where !seen.contains(word) {
            seen.insert(word)
            if var hit = lookup[word] {
                if newIdx < hit.index {
                    hit.item.uiBoostedByHabit = true
                }
                out.append(hit.item)
            } else {
                out.append(GoutouCandidateItem(
                    text: word,
                    consumedInputCount: totalInputUnits,
                    consumedSegments: fallbackSegments,
                    source: .userHabit,
                    consumesAllInput: true,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: learnPinyinKey,
                    learnDigitKey: learnDigitKey,
                    uiBoostedByHabit: true
                ))
            }
        }
        return out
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

    /// 微信输入法 26 键全拼统一实时计算（v4.0.13 联合非重叠 Viterbi 网格引擎）：
    /// 支持人工 `'` 分词（`xi'an` → 西安，`xian` → 先）、整句连打（`woxiangqu` → 我想去）、前缀联想与简拼，0.1ms 极速响应！
    func weTypeFullPinyinState(
        rawPinyin: String,
        limit: Int = 28,
        precedingContextOverride: String? = nil
    ) -> WeTypeFullPinyinResult {
        loadIfNeeded()
        let cleaned = rawPinyin.lowercased().filter { ($0 >= "a" && $0 <= "z") || $0 == "'" }
        guard isLoaded, !cleaned.isEmpty else {
            return WeTypeFullPinyinResult(pinyinDisplay: "", candidates: [], bestSegments: [])
        }

        // 提取纯净字母串和人工 `'` 分词边界下标
        var lettersArr: [Character] = []
        var letterBoundaries = Set<Int>()
        for ch in cleaned {
            if ch == "'" {
                if !lettersArr.isEmpty {
                    letterBoundaries.insert(lettersArr.count)
                }
            } else {
                lettersArr.append(ch)
            }
        }
        guard !lettersArr.isEmpty else {
            return WeTypeFullPinyinResult(pinyinDisplay: cleaned, candidates: [], bestSegments: [])
        }

        let joinedLetters = String(lettersArr)
        let n = lettersArr.count

        var resultItems: [GoutouCandidateItem] = []
        var seen = Set<String>()
        var fullConsumeSet = Set<String>()
        func addItem(_ item: GoutouCandidateItem) {
            guard resultItems.count < limit, !seen.contains(item.text) else { return }
            guard !item.text.isEmpty, !item.text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "'") }) else { return }
            seen.insert(item.text)
            resultItems.append(item)
            if item.consumesAllInput && !item.allowsFrequencyLearning {
                fullConsumeSet.insert(item.text)
            }
        }
        func addWords(
            _ words: [String],
            consumedInputCount: Int,
            consumedSegments: [String],
            source: GoutouCandidateSource,
            consumesAllInput: Bool,
            allowsFrequencyLearning: Bool,
            learnPinyinKey: String
        ) {
            let clamped = max(0, min(consumedInputCount, n))
            for word in words {
                addItem(GoutouCandidateItem(
                    text: word,
                    consumedInputCount: clamped,
                    consumedSegments: consumedSegments,
                    source: source,
                    consumesAllInput: consumesAllInput,
                    allowsFrequencyLearning: allowsFrequencyLearning,
                    learnPinyinKey: learnPinyinKey,
                    learnDigitKey: nil
                ))
            }
        }

        // 1. 纯净单音节保护（未加手动分词符 `'`，且整体就是一个合法单音节，如 xian / tian / jian / diao / xiang / en / shei）
        if letterBoundaries.isEmpty && syllableSet.contains(joinedLetters) {
            let primary = spokenPrimaryChars(forSyllable: joinedLetters).map(String.init)
            let secondary = (secondaryCharsBySyllable[joinedLetters] ?? "").map(String.init)
            addWords(
                Array(primary.prefix(8)),
                consumedInputCount: n,
                consumedSegments: [joinedLetters],
                source: .exactSingleSyllable,
                consumesAllInput: true,
                allowsFrequencyLearning: true,
                learnPinyinKey: joinedLetters
            )
            if let hotEn = Self.englishHotwords[joinedLetters] {
                addWords(
                    [hotEn],
                    consumedInputCount: n,
                    consumedSegments: [],
                    source: .englishHotword,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            if let collision = latticeWordsByPinyin[joinedLetters] {
                for entry in collision.prefix(3) {
                    addItem(GoutouCandidateItem(
                        text: entry.word,
                        consumedInputCount: n,
                        consumedSegments: entry.syllables,
                        source: .exactWord,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: joinedLetters,
                        learnDigitKey: nil
                    ))
                }
            }
            addWords(
                primary,
                consumedInputCount: n,
                consumedSegments: [joinedLetters],
                source: .exactSingleSyllable,
                consumesAllInput: true,
                allowsFrequencyLearning: true,
                learnPinyinKey: joinedLetters
            )
            addWords(
                secondary,
                consumedInputCount: n,
                consumedSegments: [joinedLetters],
                source: .exactSingleSyllable,
                consumesAllInput: true,
                allowsFrequencyLearning: true,
                learnPinyinKey: joinedLetters
            )

            // 声母/单音节也能顺带补少量高频前缀词（如输入 xiang 时在单字后面补「想你」等，绝不抢单字前排）
            if resultItems.count < limit && n >= 2 {
                let pref = wordsWithPrefix(joinedLetters, limit: 6).map(\.word)
                addWords(
                    Array(pref.prefix(4)),
                    consumedInputCount: n,
                    consumedSegments: [joinedLetters],
                    source: .prefixCompletion,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }

            let boostedTexts = externalUserBoostLookup?(joinedLetters, resultItems.map(\.text)) ?? resultItems.map(\.text)
            let finalItems = Array(Self.reorderItemsPreservingMetadata(
                items: resultItems,
                orderedTexts: withoutBlocked(boostedTexts),
                totalInputUnits: n,
                fallbackSegments: [joinedLetters],
                learnPinyinKey: joinedLetters,
                learnDigitKey: nil
            ).prefix(limit))
            return WeTypeFullPinyinResult(
                pinyinDisplay: joinedLetters,
                candidates: finalItems.map(\.text),
                bestSegments: [joinedLetters],
                fullConsumeCandidates: fullConsumeSet,
                candidateItems: finalItems
            )
        }

        // 2. 多音节 / 带人工分词 / 未打完前缀：联合非重叠 Viterbi + 2/3-gram 量化对数概率模型 + 增量 DP 复用
        // 前文语境每轮解码只读取一次
        let rawPrecedingContext = precedingContextOverride ?? externalPrecedingContextProvider?()
        let precedingContext = GoutouIMEInvariantGuard.extractPrecedingChineseContext(from: rawPrecedingContext)
        let useV2LM = externalLexiconPro?.hasV2LanguageModel == true
        let lattice = decodeFullPinyinLattice(
            letters: lettersArr,
            boundaries: letterBoundaries,
            beamWidth: useV2LM ? lmDecodingParams.fullPinyinBeamWidth : 14,
            precedingContext: precedingContext
        )

        let bestHyp = lattice.hypotheses.first
        let bestCompleteSegs = bestHyp?.segments ?? []
        let bestPos = lattice.bestPos
        let tailStr = bestPos < n ? String(lettersArr[bestPos..<n]) : ""

        let displaySegments: [String]
        if !bestCompleteSegs.isEmpty {
            displaySegments = tailStr.isEmpty ? bestCompleteSegs : (bestCompleteSegs + [tailStr])
        } else {
            displaySegments = [joinedLetters]
        }
        let pinyinDisplay = displaySegments.joined(separator: "'")

        // 2a. 完整多音节命中
        if tailStr.isEmpty && bestCompleteSegs.count >= 2 {
            let hasExactHighWord = (Self.spokenHighFreqWords[joinedLetters] != nil)
                || (latticeWordsByPinyin[joinedLetters]?.first.map { $0.bucket >= 4 } ?? false)
            // v5.0.21：修复跨音节合法双字母（如 zhongguo 的 gg、diannao 的 nn）误触发纠错与 Q16 刻度适配
            if !hasExactHighWord && letterBoundaries.isEmpty && n >= 4 && n <= 18 {
                let hasIntraSyllableDup = bestCompleteSegs.contains { seg in
                    let arr = Array(seg)
                    guard arr.count >= 2 else { return false }
                    return (0..<(arr.count - 1)).contains { arr[$0] == arr[$0 + 1] }
                }
                let hasSingleLetterInnerSeg = bestCompleteSegs.dropFirst().contains { $0.count == 1 }
                let lowAvgScore: Bool = {
                    guard let h = bestHyp else { return false }
                    if useV2LM {
                        return h.score < -9200 * max(1, bestCompleteSegs.count)
                    }
                    return h.score < -135 * max(1, bestCompleteSegs.count)
                }()
                if hasIntraSyllableDup || hasSingleLetterInnerSeg || lowAvgScore {
                    let typoHits = resolveFullPinyinTypoCorrection(letters: lettersArr, failPos: max(0, n - 3))
                    if !typoHits.isEmpty {
                        addWords(
                            typoHits,
                            consumedInputCount: n,
                            consumedSegments: [],
                            source: .typoCorrection,
                            consumesAllInput: true,
                            allowsFrequencyLearning: false,
                            learnPinyinKey: ""
                        )
                    }
                }
            }
            if !useV2LM, let spoken = Self.spokenHighFreqWords[joinedLetters] {
                addWords(
                    spoken.filter { $0.count == bestCompleteSegs.count },
                    consumedInputCount: n,
                    consumedSegments: bestCompleteSegs,
                    source: .exactWord,
                    consumesAllInput: true,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: joinedLetters
                )
            }
            // 联合 Viterbi 最优整句（Top 5，每条保留自身切分 segments）
            for h in lattice.hypotheses.prefix(5) {
                let hLetters = h.segments.reduce(0) { $0 + $1.count }
                addItem(GoutouCandidateItem(
                    text: h.text,
                    consumedInputCount: min(hLetters, n),
                    consumedSegments: h.segments,
                    source: .latticeSentence,
                    consumesAllInput: hLetters >= n,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: h.segments.joined(),
                    learnDigitKey: nil
                ))
            }
            if useV2LM, let spoken = Self.spokenHighFreqWords[joinedLetters] {
                addWords(
                    spoken.filter { $0.count == bestCompleteSegs.count },
                    consumedInputCount: n,
                    consumedSegments: bestCompleteSegs,
                    source: .exactWord,
                    consumesAllInput: true,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: joinedLetters
                )
            }

            // 30 万 Pro 词库精确整词 + 模糊音补齐
            if bestCompleteSegs.count <= 6 {
                if let ext = externalExactLookup?(joinedLetters) {
                    let matched = ext.filter { $0.word.count == bestCompleteSegs.count && $0.bucket >= 2 }.map(\.word)
                    addWords(
                        Array(matched.prefix(4)),
                        consumedInputCount: n,
                        consumedSegments: bestCompleteSegs,
                        source: .exactWord,
                        consumesAllInput: true,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: joinedLetters
                    )
                }
                if bestCompleteSegs.count <= 4, let variants = externalFuzzyVariants?(joinedLetters) {
                    for v in variants.prefix(3) {
                        if let spokenV = Self.spokenHighFreqWords[v] {
                            addWords(
                                spokenV.filter { $0.count == bestCompleteSegs.count },
                                consumedInputCount: n,
                                consumedSegments: bestCompleteSegs,
                                source: .exactWord,
                                consumesAllInput: true,
                                allowsFrequencyLearning: true,
                                learnPinyinKey: joinedLetters
                            )
                        }
                        if let extV = externalExactLookup?(v) {
                            let matched = extV.filter { $0.word.count == bestCompleteSegs.count && $0.bucket >= 3 }.map(\.word)
                            addWords(
                                Array(matched.prefix(2)),
                                consumedInputCount: n,
                                consumedSegments: bestCompleteSegs,
                                source: .exactWord,
                                consumesAllInput: true,
                                allowsFrequencyLearning: true,
                                learnPinyinKey: joinedLetters
                            )
                        }
                    }
                }
            }

            // 多字前缀词（含不同切分的前缀词：如 xianzai 里的「西安」精确消费 xi'an=4 字母并保留 zai！）
            var prefixPaths: [[String]] = []
            var seenPathKeys = Set<String>()
            for h in lattice.hypotheses.prefix(4) where h.segments.count >= 3 {
                let k = h.segments.joined(separator: "'")
                if seenPathKeys.insert(k).inserted {
                    prefixPaths.append(h.segments)
                }
            }
            for segPath in prefixPaths {
                for pref in collectPrefixPhrasesWithSegments(segments: segPath, maxPerLength: 2) {
                    let prefLen = pref.segments.reduce(0) { $0 + $1.count }
                    guard prefLen > 0, prefLen < n else { continue }
                    addItem(GoutouCandidateItem(
                        text: pref.word,
                        consumedInputCount: prefLen,
                        consumedSegments: pref.segments,
                        source: .prefixPhrase,
                        consumesAllInput: false,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: pref.segments.joined(),
                        learnDigitKey: nil
                    ))
                }
            }
            // 首音节本身也可拆作双字词的前缀候选（如 xianzai 首段 xian → 「西安」消费 4 字母保留 zai）
            if let firstSeg = bestCompleteSegs.first, firstSeg.count < n,
               let firstCollision = latticeWordsByPinyin[firstSeg] {
                let firstCuts = letterBoundaries.filter { $0 > 0 && $0 < firstSeg.count }.sorted()
                for entry in firstCollision.prefix(2) {
                    let span = entry.syllables.reduce(0) { $0 + $1.count }
                    guard span == firstSeg.count else { continue }
                    if !firstCuts.isEmpty && !Self.wordRespectsBoundaries(syllables: entry.syllables, start: 0, end: span, cuts: firstCuts) {
                        continue
                    }
                    addItem(GoutouCandidateItem(
                        text: entry.word,
                        consumedInputCount: span,
                        consumedSegments: entry.syllables,
                        source: .prefixPhrase,
                        consumesAllInput: false,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: entry.syllables.joined(),
                        learnDigitKey: nil
                    ))
                }
            }
        } else {
            // 2b. 非完整常规全拼：优先识别中英混输热词 / 纯简拼 / 全拼+简拼混打 / QWERTY 误触与换位自动纠错！
            if letterBoundaries.isEmpty, let hotEn = Self.englishHotwords[joinedLetters] {
                addWords(
                    [hotEn],
                    consumedInputCount: n,
                    consumedSegments: [],
                    source: .englishHotword,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            // 纯简拼高优置顶（用户快打 wxq / nzgm / bzd / bhys / smsh / cflm 时一步直出！）
            if letterBoundaries.isEmpty && n >= 2 && n <= 5, let jp = jianpinWords[joinedLetters] {
                addWords(
                    Array(jp.prefix(6).map(\.word)),
                    consumedInputCount: n,
                    consumedSegments: displaySegments,
                    source: .jianpin,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            // 全拼 + 首字母混拼（如 woxni → 我想你、nizaigm → 你在干嘛）
            if letterBoundaries.isEmpty && n >= 3 && n <= 16 {
                let mixedHits = matchMixedSpokenPhrases(for: joinedLetters, limit: 5)
                addWords(
                    mixedHits,
                    consumedInputCount: n,
                    consumedSegments: displaySegments,
                    source: .mixedPinyin,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            // QWERTY 邻键误触 + 相邻换位 + 手抖双按自动纠错
            if letterBoundaries.isEmpty && n >= 3 && n <= 18 {
                let corrected = resolveFullPinyinTypoCorrection(letters: lettersArr, failPos: bestPos)
                addWords(
                    corrected,
                    consumedInputCount: n,
                    consumedSegments: [],
                    source: .typoCorrection,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            // 常规前缀联想整词 + 实时补全整句（例如 nih / woxiangq / gaoqingsh）
            if n >= 2 {
                var prefAll: [(bucket: Int, word: String)] = wordsWithPrefix(joinedLetters, limit: 10)
                if let extPref = externalPrefixLookup?(joinedLetters, 10) {
                    prefAll.append(contentsOf: extPref)
                }
                prefAll.sort { $0.bucket > $1.bucket }
                addWords(
                    Array(prefAll.prefix(8).map(\.word)),
                    consumedInputCount: n,
                    consumedSegments: displaySegments,
                    source: .prefixCompletion,
                    consumesAllInput: true,
                    allowsFrequencyLearning: false,
                    learnPinyinKey: ""
                )
            }
            if let firstHyp = lattice.hypotheses.first, !tailStr.isEmpty {
                // 实时把未拼完的声母补全为最高频单字（如 woxiangq → 我想去），保证每按一个键都顺滑连贯！
                var bestTailChar: Character?
                var bestRank = Int.max
                for syl in syllableSet where syl.hasPrefix(tailStr) && !Self.nonCompositionalSyllables.contains(syl) {
                    if let ch = spokenPrimaryChars(forSyllable: syl).first {
                        let r = effectiveSpokenCharRank(ch)
                        if r < bestRank {
                            bestRank = r
                            bestTailChar = ch
                        }
                    }
                }
                if let ch = bestTailChar {
                    addItem(GoutouCandidateItem(
                        text: firstHyp.text + String(ch),
                        consumedInputCount: n,
                        consumedSegments: displaySegments,
                        source: .prefixCompletion,
                        consumesAllInput: true,
                        allowsFrequencyLearning: false,
                        learnPinyinKey: "",
                        learnDigitKey: nil
                    ))
                }
            }
            // 已完成前半切分（精确记录消费长度 bestPos，选中后完整保留未完成尾部 tailStr！）
            for h in lattice.hypotheses.prefix(4) {
                let hypLetters = h.segments.reduce(0) { $0 + $1.count }
                let clamped = max(1, min(hypLetters, n))
                let isFull = (clamped >= n)
                addItem(GoutouCandidateItem(
                    text: h.text,
                    consumedInputCount: clamped,
                    consumedSegments: h.segments,
                    source: isFull ? .latticeSentence : .prefixPhrase,
                    consumesAllInput: isFull,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: h.segments.joined(),
                    learnDigitKey: nil
                ))
            }
            if bestCompleteSegs.count >= 3 {
                for pref in collectPrefixPhrasesWithSegments(segments: bestCompleteSegs, maxPerLength: 2) {
                    let prefLen = pref.segments.reduce(0) { $0 + $1.count }
                    guard prefLen > 0, prefLen < n else { continue }
                    addItem(GoutouCandidateItem(
                        text: pref.word,
                        consumedInputCount: prefLen,
                        consumedSegments: pref.segments,
                        source: .prefixPhrase,
                        consumesAllInput: false,
                        allowsFrequencyLearning: true,
                        learnPinyinKey: pref.segments.joined(),
                        learnDigitKey: nil
                    ))
                }
            }
        }

        // 3. 简拼联想补位（例如同时也是合法音节串时的简拼候选）
        if letterBoundaries.isEmpty && n >= 2 && n <= 6, let jp = jianpinWords[joinedLetters] {
            addWords(
                Array(jp.prefix(6).map(\.word)),
                consumedInputCount: n,
                consumedSegments: displaySegments,
                source: .jianpin,
                consumesAllInput: true,
                allowsFrequencyLearning: false,
                learnPinyinKey: ""
            )
        }
        // 中英混输热词补位（避免英文热词在中文全拼下漏出）
        if letterBoundaries.isEmpty, let hotEn = Self.englishHotwords[joinedLetters] {
            addWords(
                [hotEn],
                consumedInputCount: n,
                consumedSegments: [],
                source: .englishHotword,
                consumesAllInput: true,
                allowsFrequencyLearning: false,
                learnPinyinKey: ""
            )
        }

        // 4. 首音节单字（支持多切分首音节：例如 fangan 同时给出 fang(4) 的「方」与 fan(3) 的「反」，各自精确扣字母！）
        var leadingSyls: [String] = []
        var leadingSeen = Set<String>()
        let firstManualCut = letterBoundaries.filter { $0 > 0 && $0 < n }.min() ?? n
        func appendLeadingSyl(_ syl: String) {
            guard syllableSet.contains(syl),
                  syl.count <= n,
                  syl.count <= firstManualCut,
                  joinedLetters.hasPrefix(syl),
                  !leadingSeen.contains(syl) else { return }
            leadingSeen.insert(syl)
            leadingSyls.append(syl)
        }
        if let firstSyl = displaySegments.first {
            appendLeadingSyl(firstSyl)
        }
        for h in lattice.hypotheses.prefix(6) {
            if let s = h.segments.first {
                appendLeadingSyl(s)
            }
        }
        // 确定性补齐其他合法首音节（例如 fangan 里的 fan(3)+gan、xianzai 里的 xi(2)+anzai），要求剩余串以合法音节或音节前缀开头
        let altLeadMax = min(firstManualCut, n - 1, 6)
        if altLeadMax >= 1 {
            for len in stride(from: altLeadMax, through: 1, by: -1) {
                let candidateSyl = String(lettersArr[0..<len])
                guard syllableSet.contains(candidateSyl),
                      !Self.nonCompositionalSyllables.contains(candidateSyl),
                      !leadingSeen.contains(candidateSyl) else { continue }
                let remStart = len
                let remMax = min(n - remStart, 6)
                var remLooksValid = false
                for rLen in 1...remMax {
                    let sub = String(lettersArr[remStart..<(remStart + rLen)])
                    if syllableSet.contains(sub) && !Self.nonCompositionalSyllables.contains(sub) {
                        remLooksValid = true
                        break
                    }
                }
                if !remLooksValid && (n - remStart) <= 3 {
                    let remTail = String(lettersArr[remStart..<n])
                    remLooksValid = syllableSet.contains { $0.hasPrefix(remTail) && !Self.nonCompositionalSyllables.contains($0) }
                }
                if remLooksValid {
                    appendLeadingSyl(candidateSyl)
                }
            }
        }
        for syl in leadingSyls {
            let primary = spokenPrimaryChars(forSyllable: syl).map(String.init)
            let secondary = (secondaryCharsBySyllable[syl] ?? "").map(String.init)
            let isFull = (syl.count == n)
            let maxPrimary = (syl == leadingSyls.first) ? primary.count : min(primary.count, 6)
            addWords(
                Array(primary.prefix(maxPrimary)),
                consumedInputCount: syl.count,
                consumedSegments: [syl],
                source: isFull ? .exactSingleSyllable : .leadingChar,
                consumesAllInput: isFull,
                allowsFrequencyLearning: true,
                learnPinyinKey: syl
            )
            if syl == leadingSyls.first {
                addWords(
                    secondary,
                    consumedInputCount: syl.count,
                    consumedSegments: [syl],
                    source: isFull ? .exactSingleSyllable : .leadingChar,
                    consumesAllInput: isFull,
                    allowsFrequencyLearning: true,
                    learnPinyinKey: syl
                )
            }
        }

        // 5. 声母/单音节前缀单字（如打 zh、sh、n 时即时给高频单字）
        if resultItems.count < limit {
            let target = displaySegments.first ?? joinedLetters
            let consumesTargetAll = (target.count >= n)
            var prefixChars: [(rank: Int, ch: Character)] = []
            var chSeen = Set<Character>()
            for syl in syllableSet where syl.hasPrefix(target) && !Self.nonCompositionalSyllables.contains(syl) {
                for ch in spokenPrimaryChars(forSyllable: syl).prefix(6) where !chSeen.contains(ch) {
                    chSeen.insert(ch)
                    prefixChars.append((effectiveSpokenCharRank(ch), ch))
                }
            }
            prefixChars.sort { $0.rank < $1.rank }
            addWords(
                prefixChars.map { String($0.ch) },
                consumedInputCount: min(target.count, n),
                consumedSegments: [target],
                source: .prefixCompletion,
                consumesAllInput: consumesTargetAll,
                allowsFrequencyLearning: false,
                learnPinyinKey: ""
            )
        }

        // 6. 中英混输兜底：输入 2~16 位纯字母时在末尾附带原英文串，免切英文键盘即可打任意英文名/型号/代码
        if letterBoundaries.isEmpty && n >= 2 && n <= 16 && resultItems.count < limit {
            addItem(GoutouCandidateItem(
                text: joinedLetters,
                consumedInputCount: n,
                consumedSegments: [],
                source: .rawFallback,
                consumesAllInput: true,
                allowsFrequencyLearning: false,
                learnPinyinKey: "",
                learnDigitKey: nil
            ))
        }

        let boostedTexts = externalUserBoostLookup?(joinedLetters, resultItems.map(\.text)) ?? resultItems.map(\.text)
        let finalItems = Array(Self.reorderItemsPreservingMetadata(
            items: resultItems,
            orderedTexts: withoutBlocked(boostedTexts),
            totalInputUnits: n,
            fallbackSegments: displaySegments,
            learnPinyinKey: joinedLetters,
            learnDigitKey: nil
        ).prefix(limit))
        return WeTypeFullPinyinResult(
            pinyinDisplay: pinyinDisplay,
            candidates: finalItems.map(\.text),
            bestSegments: displaySegments,
            fullConsumeCandidates: fullConsumeSet,
            candidateItems: finalItems
        )
    }

    /// 全拼 + 简拼混打匹配器（例如 woxni → 我想你、nizaigm → 你在干嘛、woqchifan → 我去吃饭、mingtjian → 明天见）。
    /// 按首字母分桶 O(1) 过滤，单次匹配 < 0.15ms。
    private func matchMixedSpokenPhrases(for raw: String, limit: Int) -> [String] {
        guard let first = raw.first, let bucket = mixedSpokenByFirstChar[first] else { return [] }
        let input = Array(raw)
        let n = input.count
        var matches: [(word: String, exactRatio: Int)] = []
        var seen = Set<String>()

        func matchesSyllables(_ segs: [String], segIdx: Int, pos: Int, fullMatches: Int) -> Int? {
            if segIdx == segs.count {
                return pos == n ? fullMatches : nil
            }
            guard pos < n else { return nil }
            let syl = Array(segs[segIdx])
            guard input[pos] == syl[0] else { return nil }
            // 1. 优先尝试完整音节匹配
            if pos + syl.count <= n && Array(input[pos..<(pos + syl.count)]) == syl {
                if let res = matchesSyllables(segs, segIdx: segIdx + 1, pos: pos + syl.count, fullMatches: fullMatches + 1) {
                    return res
                }
            }
            // 2. 允许双字母声母（zh/ch/sh）匹配
            if syl.count >= 2 && (syl[1] == "h") && (syl[0] == "z" || syl[0] == "c" || syl[0] == "s"),
               pos + 2 <= n && input[pos + 1] == "h" {
                if let res = matchesSyllables(segs, segIdx: segIdx + 1, pos: pos + 2, fullMatches: fullMatches) {
                    return res
                }
            }
            // 3. 允许单声母简拼匹配
            return matchesSyllables(segs, segIdx: segIdx + 1, pos: pos + 1, fullMatches: fullMatches)
        }

        for item in bucket where !seen.contains(item.word) {
            let fullLen = item.syllables.reduce(0) { $0 + $1.count }
            // 仅在长度介于纯简拼与完整全拼之间时匹配
            guard n >= item.syllables.count && n <= fullLen else { continue }
            if let fullCount = matchesSyllables(item.syllables, segIdx: 0, pos: 0, fullMatches: 0) {
                seen.insert(item.word)
                matches.append((item.word, fullCount * 10 + item.word.count))
            }
        }
        matches.sort { $0.exactRatio > $1.exactRatio }
        return Array(matches.prefix(limit).map(\.word))
    }

    /// 26 键高速打字纠错器（< 0.25ms）：处理手抖双按（niihao）、相邻换位（nihoa/woxaing/jintain）与 QWERTY 邻键误触（woxiqng/nihso/haodw）。
    private func resolveFullPinyinTypoCorrection(letters: [Character], failPos: Int) -> [String] {
        let n = letters.count
        guard n >= 3 && n <= 18 else { return [] }
        var candidatesToTry: [[Character]] = []
        var triedKeys = Set<String>()
        func enqueue(_ arr: [Character]) {
            let key = String(arr)
            if !triedKeys.contains(key) {
                triedKeys.insert(key)
                candidatesToTry.append(arr)
            }
        }

        // 1. 连续重复字母去重（手抖连按两次：niihao → nihao、woxxiang → woxiang、haoode → haode）
        for i in 0..<(n - 1) where letters[i] == letters[i + 1] {
            var copy = letters
            copy.remove(at: i + 1)
            enqueue(copy)
            if candidatesToTry.count >= 4 { break }
        }

        // 2. 相邻字母换位（双拇指快打最常见：nihoa → nihao、woxaing → woxiang、jintain → jintian、xihuna → xihuan）
        let swapStart = max(0, failPos - 2)
        let swapEnd = min(n - 2, failPos + 5)
        if swapStart <= swapEnd {
            for i in swapStart...swapEnd where letters[i] != letters[i + 1] {
                var copy = letters
                copy.swapAt(i, i + 1)
                enqueue(copy)
            }
        }
        if failPos > 2 {
            for i in max(0, n - 4)..<(n - 1) where letters[i] != letters[i + 1] {
                var copy = letters
                copy.swapAt(i, i + 1)
                enqueue(copy)
            }
        }

        // 3. 覆盖整个失败音节窗口（failPos..failPos+5 及 failPos-1）的 QWERTY 物理邻键替换：
        // 例如 woxiqng(q→a) / shwnme(w→e) / jintiqn(q→a) / nihso(s→a) / haodw(w→e)
        let subOffsets = [0, 1, 2, 3, -1, 4, 5]
        let subIndices = subOffsets.map { failPos + $0 }.filter { $0 >= 0 && $0 < n }
        for idx in subIndices {
            let orig = letters[idx]
            for neighbor in Self.qwertyNeighbors[orig] ?? [] {
                var copy = letters
                copy[idx] = neighbor
                enqueue(copy)
                if candidatesToTry.count >= 40 { break }
            }
            if candidatesToTry.count >= 40 { break }
        }

        // 第一遍：O(1) 瞬查高频口语整词与内置高分词（零延迟命中绝大多数日常纠错）
        for variant in candidatesToTry {
            let joined = String(variant)
            if let spoken = Self.spokenHighFreqWords[joined], !spoken.isEmpty {
                return Array(spoken.prefix(3))
            }
            if let exact = latticeWordsByPinyin[joined], let top = exact.first, top.bucket >= 4 {
                return Array(exact.prefix(3).map(\.word))
            }
        }

        // 第二遍：对多词长句抽样跑轻量 Viterbi 校验（上限 16 个变体，< 0.35ms）
        var bestScore = Int.min
        var bestResults: [String] = []
        for variant in candidatesToTry.prefix(16) {
            let lat = decodeFullPinyinLattice(letters: variant, boundaries: [], beamWidth: 4, allowFuzzy: false)
            if lat.bestPos == variant.count, let top = lat.hypotheses.first, top.score > bestScore {
                bestScore = top.score
                bestResults = Array(lat.hypotheses.prefix(2).map(\.text))
            }
        }
        return bestResults
    }

    /// 前缀感知 26 键切分（供辅助工具或单测复用）。
    func splitPinyinFlexible(_ letters: [Character]) -> (complete: [String], partial: String) {
        guard isLoaded, !letters.isEmpty else { return ([], "") }
        let n = letters.count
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
                if syllableSet.contains(chunk), !Self.nonCompositionalSyllables.contains(chunk) {
                    let sr = effectiveSyllableRank(chunk)
                    let uni = sr < 180 ? (120 - sr / 3) : max(0, 45 - min(sr, 4500) / 100)
                    let singlePen = (chunk.count == 1 && i > 0) ? 140 : 0
                    let nextScore = curScore - 260 - singlePen + uni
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
        for prefixLen in stride(from: n - 1, through: 1, by: -1) {
            if let pre = bestSegs[prefixLen] {
                return (pre, String(letters[prefixLen..<n]))
            }
        }
        return ([], String(letters))
    }

    // MARK: - v5.0.21 统一 2/3-Gram 量化对数概率 Pull-Style 增量 Viterbi 网格解码引擎（九宫格 + 26 键）

    private struct LatticeHypothesis {
        let score: Int
        let text: String
        let lastWord: String
        let lastWordId: UInt32
        let bgIdx: Int32
        let bgBowQ16: Int
        let segments: [String]
    }

    private struct V2SpanWord {
        let word: String
        let wordId: UInt32
        let uniLogP: Int
        let syllables: [String]
        let penalty: Int
    }

    /// 懒加载并按真实口语 16 位一元对数概率预排单音节单字表与九键数字单字表（每个 lm 实例仅执行一次，线程安全）。
    private func ensureV2SingleCharIndex(lm: GoutouLexiconPro) -> (
        spokenBySyl: [String: [(ch: Character, wordId: UInt32, uniLogP: Int)]],
        topByDigits: [String: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)]]
    ) {
        let lmID = ObjectIdentifier(lm)
        lmRuntimeLock.lock()
        if v2PreparedLMIdentity == lmID && !v2SpokenCharsBySyllable.isEmpty {
            let s = v2SpokenCharsBySyllable
            let d = v2TopCharsByDigits
            lmRuntimeLock.unlock()
            return (s, d)
        }
        lmRuntimeLock.unlock()

        var localBySyl: [String: [(ch: Character, wordId: UInt32, uniLogP: Int)]] = [:]
        localBySyl.reserveCapacity(syllableSet.count)
        for syl in syllableSet {
            let chars = spokenPrimaryChars(forSyllable: syl)
            var list: [(ch: Character, wordId: UInt32, uniLogP: Int)] = []
            list.reserveCapacity(chars.count)
            for ch in chars {
                let wid = lm.wordId(for: String(ch))
                let lp: Int
                if wid != GoutouLexiconPro.oovWordId {
                    lp = lm.unigramLogProbQ16(wordId: wid)
                } else {
                    lp = -15000 - min(effectiveSpokenCharRank(ch), 9000)
                }
                list.append((ch, wid, lp))
            }
            list.sort {
                if $0.uniLogP != $1.uniLogP { return $0.uniLogP > $1.uniLogP }
                return effectiveSpokenCharRank($0.ch) < effectiveSpokenCharRank($1.ch)
            }
            localBySyl[syl] = list
        }

        // 九键数字串 -> 保证每个合法音节至少保留前 3 个最高口语概率字，总容量 22 字，彻底消灭多音节碰撞漏字
        var localByDigits: [String: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)]] = [:]
        localByDigits.reserveCapacity(syllablesByDigits.count)
        for (dig, syls) in syllablesByDigits {
            let valid = syls.filter { !Self.nonCompositionalSyllables.contains($0) }
            guard !valid.isEmpty else { continue }
            var chosen: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)] = []
            var seen = Set<Character>()
            for depth in 0..<3 {
                for syl in valid {
                    guard let arr = localBySyl[syl], depth < arr.count else { continue }
                    let item = arr[depth]
                    if seen.insert(item.ch).inserted {
                        chosen.append((item.ch, syl, item.wordId, item.uniLogP))
                    }
                }
            }
            var extra: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)] = []
            for syl in valid {
                guard let arr = localBySyl[syl] else { continue }
                for item in arr.prefix(8) where !seen.contains(item.ch) {
                    extra.append((item.ch, syl, item.wordId, item.uniLogP))
                }
            }
            extra.sort {
                if $0.uniLogP != $1.uniLogP { return $0.uniLogP > $1.uniLogP }
                return effectiveSpokenCharRank($0.ch) < effectiveSpokenCharRank($1.ch)
            }
            for item in extra where chosen.count < 22 {
                if seen.insert(item.ch).inserted {
                    chosen.append(item)
                }
            }
            chosen.sort {
                if $0.uniLogP != $1.uniLogP { return $0.uniLogP > $1.uniLogP }
                return effectiveSpokenCharRank($0.ch) < effectiveSpokenCharRank($1.ch)
            }
            if chosen.count > 22 {
                chosen = Array(chosen.prefix(22))
            }
            localByDigits[dig] = chosen
        }

        lmRuntimeLock.lock()
        v2SpokenCharsBySyllable = localBySyl
        v2TopCharsByDigits = localByDigits
        v2PreparedLMIdentity = lmID
        lmRuntimeLock.unlock()
        return (localBySyl, localByDigits)
    }

    /// 计算增量 DP 可安全复用的最长前缀长度（考虑字符前缀与人工分词边界变更，保证与从头算 100% 等价）。
    private static func computeReusablePrefixLength(
        cachedChars: [Character],
        cachedCuts: [Int],
        newChars: [Character],
        newCuts: [Int]
    ) -> Int {
        let minLen = min(cachedChars.count, newChars.count)
        var lcp = 0
        while lcp < minLen && cachedChars[lcp] == newChars[lcp] {
            lcp += 1
        }
        if cachedCuts != newCuts {
            let setA = Set(cachedCuts)
            let setB = Set(newCuts)
            if let firstDiff = setA.symmetricDifference(setB).min() {
                lcp = min(lcp, firstDiff)
            }
        }
        return lcp
    }

    /// 严格单调对数概率词分（仅在未挂载 v2 语言模型时的兼容兜底路径使用）。
    private static func latticeWordScore(wordLen: Int, bucket: Int) -> Int {
        let perCharCost: Int
        if bucket >= 10 {
            perCharCost = wordLen == 2 ? 82 : (wordLen == 3 ? 74 : 68)
        } else if bucket >= 5 {
            perCharCost = wordLen == 2 ? 92 : (wordLen == 3 ? 84 : 78)
        } else if bucket == 4 {
            perCharCost = wordLen == 2 ? 97 : (wordLen == 3 ? 89 : 82)
        } else if bucket == 3 {
            perCharCost = wordLen == 2 ? 107 : (wordLen == 3 ? 98 : 90)
        } else if bucket == 2 {
            perCharCost = wordLen == 2 ? 122 : (wordLen == 3 ? 112 : 104)
        } else {
            perCharCost = 142
        }
        return -perCharCost * wordLen
    }

    private func latticeCharScore(ch: Character, syllableLen: Int, atStart: Bool) -> Int {
        let r = effectiveSpokenCharRank(ch)
        var cost = r < 180 ? (120 + r / 4) : (165 + min(r - 180, 4500) / 65)
        if syllableLen == 1 && !atStart {
            cost += 95
        }
        return -cost
    }

    /// 检查从 `start` 开始、长度为 `totalLen` 的词条是否满足所有落在 `(start, start+totalLen)` 区间内的人工分词边界。
    private static func wordRespectsBoundaries(
        syllables: [String],
        start: Int,
        end: Int,
        cuts: [Int]
    ) -> Bool {
        guard !cuts.isEmpty else { return true }
        var internalCuts: [Int] = []
        for c in cuts where c > start && c < end {
            internalCuts.append(c - start)
        }
        guard !internalCuts.isEmpty else { return true }
        var validOffsets = Set<Int>()
        var acc = 0
        for syl in syllables.dropLast() {
            acc += syl.count
            validOffsets.insert(acc)
        }
        return internalCuts.allSatisfy { validOffsets.contains($0) }
    }

    private static func pruneLatticeBucket(_ bucket: inout [LatticeHypothesis], beamWidth: Int) {
        guard !bucket.isEmpty else { return }
        bucket.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.text != $1.text { return $0.text < $1.text }
            return $0.segments.count < $1.segments.count
        }
        var pruned: [LatticeHypothesis] = []
        pruned.reserveCapacity(min(bucket.count, beamWidth))
        var seenText = Set<String>()
        for h in bucket where seenText.insert(h.text).inserted {
            pruned.append(h)
            if pruned.count >= beamWidth { break }
        }
        bucket = pruned
    }

    private static func resolveContextStartWordId(precedingContext: String, lm: GoutouLexiconPro) -> UInt32 {
        guard !precedingContext.isEmpty else { return GoutouLexiconPro.oovWordId }
        if precedingContext.count >= 2 {
            let w2 = lm.wordId(for: String(precedingContext.suffix(2)))
            if w2 != GoutouLexiconPro.oovWordId { return w2 }
        }
        if let lastCh = precedingContext.last {
            return lm.wordId(for: String(lastCh))
        }
        return GoutouLexiconPro.oovWordId
    }

    /// 把个人词库并进这一段的候选词：已有的词加分，词库里没有的（人名、店名）补进来，被你拉黑的去掉。
    private static func applyUserLexicon(
        _ user: GoutouUserLexicon,
        entries: [GoutouUserLexicon.Entry],
        lm: GoutouLexiconPro,
        to merged: inout [V2SpanWord],
        accepts: ([String]) -> Bool
    ) {
        if !user.blocked.isEmpty {
            merged.removeAll { user.blocked.contains($0.word) }
        }
        merged = merged.map { item in
            let bonus = user.bonus(for: item.word)
            guard bonus != 0 else { return item }
            return V2SpanWord(word: item.word, wordId: item.wordId, uniLogP: item.uniLogP, syllables: item.syllables, penalty: item.penalty + bonus)
        }
        for entry in entries where accepts(entry.syllables) && !merged.contains(where: { $0.word == entry.word }) {
            var wid = lm.wordId(for: entry.word)
            var penalty = user.bonus(for: entry.word)
            if wid == GoutouLexiconPro.oovWordId {
                // 词库外的词多半是人名：前后搭配借用「妈妈」的（跟/叫/陪/约 后面常接，很/恨 后面不接），自身频率仍按生僻词算。
                // 不用「他」：「跟他」在语料里是一个整词，「恨他」反而是高频搭配。
                wid = lm.wordId(for: "妈妈")
                penalty += GoutouUserLexicon.unknownWordLogProbQ16
                if wid != GoutouLexiconPro.oovWordId { penalty -= lm.unigramLogProbQ16(wordId: wid) }
            }
            let lp = (wid != GoutouLexiconPro.oovWordId) ? lm.unigramLogProbQ16(wordId: wid) : 0
            merged.append(V2SpanWord(word: entry.word, wordId: wid, uniLogP: lp, syllables: entry.syllables, penalty: penalty))
        }
    }

    /// 统一 2/3-gram 量化对数概率转移（支持 BOS、前文语境混合、3-gram -> 2-gram -> 1-gram ARPA 回退与可选语法规则）。
    @inline(__always)
    private static func v2ScoreTransition(
        lm: GoutouLexiconPro,
        params: LMDecodingParams,
        prev: LatticeHypothesis,
        nextWord: String,
        nextWordId: UInt32,
        fallbackUniLogP: Int,
        ctxStartWordId: UInt32,
        precedingContext: String,
        extraPenalty: Int
    ) -> (score: Int, nextBgIdx: Int32, nextBgBowQ16: Int) {
        let stepLP: Int
        let nextBgIdx: Int32
        let nextBgBow: Int
        if prev.text.isEmpty {
            let bosStep = lm.bigramStep(
                from: GoutouLexiconPro.bosWordId,
                to: nextWordId,
                fallbackUniLogProb: fallbackUniLogP
            )
            if ctxStartWordId != GoutouLexiconPro.oovWordId && params.precedingContextWeight > 0 {
                let ctxStep = lm.bigramStep(
                    from: ctxStartWordId,
                    to: nextWordId,
                    fallbackUniLogProb: fallbackUniLogP
                )
                let w = params.precedingContextWeight
                stepLP = Int(Double(ctxStep.logProbQ16) * w + Double(bosStep.logProbQ16) * (1.0 - w))
            } else {
                stepLP = bosStep.logProbQ16
            }
            nextBgIdx = bosStep.bgIdx
            nextBgBow = bosStep.bgBowQ16
        } else {
            let tri = lm.trigramStep(
                prevBgIdx: prev.bgIdx,
                prevBgBowQ16: prev.bgBowQ16,
                prevWordId: prev.lastWordId,
                nextWordId: nextWordId,
                fallbackUniLogProb: fallbackUniLogP
            )
            stepLP = tri.logProbQ16
            nextBgIdx = tri.nextBgIdx
            nextBgBow = tri.nextBgBowQ16
        }

        var nextScore = prev.score + stepLP + params.wordStepPenaltyQ16 + extraPenalty
        if params.grammarBonusScale > 0 {
            nextScore += GoutouChineseGrammarScorer.patternBonus(
                prefixText: prev.text,
                nextToken: nextWord,
                precedingContext: precedingContext
            ) * params.grammarBonusScale
        }
        return (nextScore, nextBgIdx, nextBgBow)
    }

    private static func extractFinalHypotheses(
        dp: [[LatticeHypothesis]],
        n: Int,
        lm: GoutouLexiconPro?,
        params: LMDecodingParams
    ) -> (hypotheses: [LatticeHypothesis], bestPos: Int) {
        var bestPos = n
        while bestPos > 0 && dp[bestPos].isEmpty {
            bestPos -= 1
        }
        guard bestPos > 0 else { return ([], 0) }
        var ranked: [(finalScore: Int, hyp: LatticeHypothesis)] = dp[bestPos].map { h in
            var fs = h.score
            if let lm, bestPos == n, params.eosWeight > 0 {
                let eosLP = lm.eosLogProbQ16(
                    prevBgIdx: h.bgIdx,
                    prevBgBowQ16: h.bgBowQ16,
                    prevWordId: h.lastWordId
                )
                fs += Int(Double(eosLP) * params.eosWeight)
            }
            return (fs, h)
        }
        ranked.sort {
            if $0.finalScore != $1.finalScore { return $0.finalScore > $1.finalScore }
            if $0.hyp.text != $1.hyp.text { return $0.hyp.text < $1.hyp.text }
            return $0.hyp.segments.count < $1.hyp.segments.count
        }
        var out: [LatticeHypothesis] = []
        var seenText = Set<String>()
        for item in ranked where !item.hyp.text.isEmpty && seenText.insert(item.hyp.text).inserted {
            out.append(item.hyp)
            if out.count >= 8 { break }
        }
        return (out, bestPos)
    }

    /// 九宫格联合非重叠 Pull-Style 增量 Viterbi + 2/3-gram 量化对数概率网格解码。
    /// 多打 1 键只算新增末位，删除回退直接复用已算 DP，与从头全量解码 100% 严格等价。
    private func decodeNineKeyLattice(
        digits: [Character],
        lockedSyllables: [String],
        lockedPrefix: String?,
        boundaries: Set<Int>,
        beamWidth: Int,
        precedingContext: String = "",
        useCache: Bool = true
    ) -> (hypotheses: [LatticeHypothesis], bestPos: Int) {
        let n = min(digits.count, 36)
        guard n > 0 else { return ([], 0) }
        let clippedDigits = n == digits.count ? digits : Array(digits.prefix(n))
        let params = lmDecodingParams
        let activeV2LM: GoutouLexiconPro? = (externalLexiconPro?.hasV2LanguageModel == true) ? externalLexiconPro : nil
        let userLexicon = externalUserLexicon?()

        // 构建已锁定音节的精确边界映射
        var lockedBoundarySet = Set<Int>()
        var lockedIndexByStart: [Int: Int] = [:]
        var lockCursor = 0
        for (idx, syl) in lockedSyllables.enumerated() {
            lockedIndexByStart[lockCursor] = idx
            lockCursor += syl.count
            if lockCursor > 0 {
                lockedBoundarySet.insert(lockCursor)
            }
        }
        let lockedDigitCount = lockCursor
        let effectiveBounds = boundaries.union(lockedBoundarySet)
        let cuts = effectiveBounds.filter { $0 > 0 && $0 < n }.sorted()

        func matchesLocks(syllables: [String], start: Int) -> Bool {
            var pos = start
            for syl in syllables {
                let end = pos + syl.count
                if pos < lockedDigitCount {
                    guard let lockIdx = lockedIndexByStart[pos],
                          lockedSyllables[lockIdx] == syl else { return false }
                } else if pos == lockedDigitCount, let p = lockedPrefix, !p.isEmpty {
                    guard syl.hasPrefix(p) else { return false }
                }
                pos = end
            }
            return true
        }

        let cacheKey = IncrementalDPKey(
            isNineKey: true,
            lockedSyllables: lockedSyllables,
            lockedPrefix: lockedPrefix,
            precedingContext: precedingContext,
            beamWidth: beamWidth,
            allowFuzzy: false,
            useV2LM: activeV2LM != nil,
            wordStepPenaltyQ16: params.wordStepPenaltyQ16,
            singleLetterMidPenaltyQ16: params.singleLetterMidPenaltyQ16,
            precedingContextWeightBits: params.precedingContextWeight.bitPattern,
            fuzzyPenaltyQ16: params.fuzzyPenaltyQ16,
            maxCharsPerSpan: params.nineKeyMaxCharsPerSpan,
            maxWordsPerSpan: params.nineKeyMaxWordsPerSpan,
            grammarBonusScale: params.grammarBonusScale,
            userLexiconRevision: userLexicon?.revision ?? 0
        )

        var dp: [[LatticeHypothesis]] = Array(repeating: [], count: n + 1)
        var reuseLen = 0
        var cachedSessionForKeep: IncrementalDPSession?

        if useCache, let cached = incrementalDPCache.get(cacheKey) {
            let lcp = Self.computeReusablePrefixLength(
                cachedChars: cached.chars,
                cachedCuts: cached.cuts,
                newChars: clippedDigits,
                newCuts: cuts
            )
            reuseLen = min(lcp, n)
            if reuseLen > 0 && reuseLen < cached.dp.count {
                for pos in 0...reuseLen {
                    dp[pos] = cached.dp[pos]
                }
                if reuseLen == n && cached.chars.count >= n && cached.cuts.filter({ $0 < n }) == cuts {
                    cachedSessionForKeep = cached
                }
            } else {
                reuseLen = 0
            }
        }

        if reuseLen == 0 {
            let initialContextWord: String = {
                if precedingContext.count >= 2 { return String(precedingContext.suffix(2)) }
                return precedingContext
            }()
            dp[0] = [LatticeHypothesis(
                score: 0,
                text: "",
                lastWord: initialContextWord,
                lastWordId: GoutouLexiconPro.bosWordId,
                bgIdx: -1,
                bgBowQ16: 0,
                segments: []
            )]
        }

        if reuseLen < n {
            if let lm = activeV2LM {
                let v2Idx = ensureV2SingleCharIndex(lm: lm)
                let ctxStartWordId = Self.resolveContextStartWordId(precedingContext: precedingContext, lm: lm)
                let maxChars = params.nineKeyMaxCharsPerSpan
                let maxWords = params.nineKeyMaxWordsPerSpan

                for end in (reuseLen + 1)...n {
                    var bucket: [LatticeHypothesis] = []

                    // 1. 单音节汉字转移（长度 1..6，不得跨越人工/已锁边界）
                    let minSingleStart = max(0, end - 6)
                    for start in minSingleStart..<end {
                        let states = dp[start]
                        guard !states.isEmpty else { continue }
                        if start < lockedDigitCount && lockedIndexByStart[start] == nil { continue }
                        if cuts.contains(where: { $0 > start && $0 < end }) { continue }

                        let sub = String(clippedDigits[start..<end])
                        let opts: [(ch: Character, syllable: String, wordId: UInt32, uniLogP: Int)]
                        if let lockIdx = lockedIndexByStart[start] {
                            let lockedSyl = lockedSyllables[lockIdx]
                            guard end == start + lockedSyl.count else { continue }
                            opts = (v2Idx.spokenBySyl[lockedSyl] ?? []).prefix(8).map {
                                ($0.ch, lockedSyl, $0.wordId, $0.uniLogP)
                            }
                        } else {
                            guard let rawOpts = v2Idx.topByDigits[sub], !rawOpts.isEmpty else { continue }
                            if start == lockedDigitCount, let p = lockedPrefix, !p.isEmpty {
                                opts = rawOpts.filter { $0.syllable.hasPrefix(p) }
                            } else {
                                opts = rawOpts
                            }
                        }
                        guard !opts.isEmpty else { continue }
                        let singleLetterPen = (end - start == 1 && start > 0) ? params.singleLetterMidPenaltyQ16 : 0
                        for opt in opts.prefix(maxChars) {
                            let s = String(opt.ch)
                            for prev in states {
                                let res = Self.v2ScoreTransition(
                                    lm: lm,
                                    params: params,
                                    prev: prev,
                                    nextWord: s,
                                    nextWordId: opt.wordId,
                                    fallbackUniLogP: opt.uniLogP,
                                    ctxStartWordId: ctxStartWordId,
                                    precedingContext: precedingContext,
                                    extraPenalty: singleLetterPen
                                )
                                bucket.append(LatticeHypothesis(
                                    score: res.score,
                                    text: prev.text + s,
                                    lastWord: s,
                                    lastWordId: opt.wordId,
                                    bgIdx: res.nextBgIdx,
                                    bgBowQ16: res.nextBgBowQ16,
                                    segments: prev.segments + [opt.syllable]
                                ))
                            }
                        }
                    }

                    // 2. 多音节词组转移（融合 GTD9 v2 16 位量化词库 + 内置高频词，统一对数概率打分）
                    let minWordStart = max(0, end - 24)
                    if end >= 2 {
                        for start in minWordStart...(end - 2) {
                            let states = dp[start]
                            guard !states.isEmpty else { continue }
                            if start < lockedDigitCount && lockedIndexByStart[start] == nil { continue }

                            let sub = String(clippedDigits[start..<end])
                            var merged: [V2SpanWord] = []
                            var seenW = Set<String>()

                            if sub.count >= 4 {
                                for hit in lm.t9WordsWithLogProb(forDigits: sub) {
                                    guard matchesLocks(syllables: hit.syllables, start: start) else { continue }
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: hit.syllables, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    if seenW.insert(hit.word).inserted {
                                        let wid = lm.wordId(for: hit.word)
                                        let lp = (wid != GoutouLexiconPro.oovWordId) ? lm.unigramLogProbQ16(wordId: wid) : hit.logProbQ16
                                        merged.append(V2SpanWord(word: hit.word, wordId: wid, uniLogP: lp, syllables: hit.syllables, penalty: 0))
                                    }
                                }
                            }
                            if let rawWords = latticeWordsByDigits[sub] {
                                for entry in rawWords {
                                    guard matchesLocks(syllables: entry.syllables, start: start) else { continue }
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: entry.syllables, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    if seenW.insert(entry.word).inserted {
                                        let wid = lm.wordId(for: entry.word)
                                        let lp = (wid != GoutouLexiconPro.oovWordId)
                                            ? lm.unigramLogProbQ16(wordId: wid)
                                            : GoutouLexiconPro.bucketToLogProbQ16(entry.bucket)
                                        merged.append(V2SpanWord(word: entry.word, wordId: wid, uniLogP: lp, syllables: entry.syllables, penalty: 0))
                                    }
                                }
                            }
                            if let user = userLexicon {
                                Self.applyUserLexicon(user, entries: user.entries(forDigits: sub), lm: lm, to: &merged) { syls in
                                    matchesLocks(syllables: syls, start: start)
                                        && (cuts.isEmpty || Self.wordRespectsBoundaries(syllables: syls, start: start, end: end, cuts: cuts))
                                }
                            }
                            guard !merged.isEmpty else { continue }
                            if merged.count > maxWords {
                                merged.sort { ($0.uniLogP + $0.penalty) > ($1.uniLogP + $1.penalty) }
                                merged = Array(merged.prefix(maxWords))
                            }

                            for entry in merged {
                                for prev in states {
                                    let res = Self.v2ScoreTransition(
                                        lm: lm,
                                        params: params,
                                        prev: prev,
                                        nextWord: entry.word,
                                        nextWordId: entry.wordId,
                                        fallbackUniLogP: entry.uniLogP,
                                        ctxStartWordId: ctxStartWordId,
                                        precedingContext: precedingContext,
                                        extraPenalty: entry.penalty
                                    )
                                    bucket.append(LatticeHypothesis(
                                        score: res.score,
                                        text: prev.text + entry.word,
                                        lastWord: entry.word,
                                        lastWordId: entry.wordId,
                                        bgIdx: res.nextBgIdx,
                                        bgBowQ16: res.nextBgBowQ16,
                                        segments: prev.segments + entry.syllables
                                    ))
                                }
                            }
                        }
                    }

                    Self.pruneLatticeBucket(&bucket, beamWidth: beamWidth)
                    dp[end] = bucket
                }
            } else {
                // 兼容路径（无 GTLM v2，例如单元测试合成词表）：同样采用 Pull-Style 增量 DP，保证 100% 增量等价
                var bgCache: [String: Set<String>] = [:]
                func bigramSet(after word: String) -> Set<String> {
                    if let hit = bgCache[word] { return hit }
                    let preds = Set(externalNextWordLookup?(word, 12) ?? [])
                    bgCache[word] = preds
                    return preds
                }
                func legacyTransitionBonus(prevLastWord: String, prevText: String, nextToken: String, isMultiCharWord: Bool) -> Int {
                    var total = 0
                    if !prevLastWord.isEmpty {
                        if let lmScore = externalLMTransitionScore?(prevLastWord, nextToken), lmScore > 0 {
                            total += prevText.isEmpty ? (lmScore / 2) : lmScore
                        } else if bigramSet(after: prevLastWord).contains(nextToken) {
                            total += isMultiCharWord ? 55 : 45
                        }
                    }
                    total += GoutouChineseGrammarScorer.patternBonus(
                        prefixText: prevText,
                        nextToken: nextToken,
                        precedingContext: precedingContext
                    )
                    return total
                }

                var proSpanCache: [String: [LatticeWordEntry]] = [:]
                func legacyProWords(_ subDigits: String, start: Int, end: Int) -> [LatticeWordEntry] {
                    if let t9Lookup = externalT9Lookup {
                        let m = subDigits.count
                        guard m >= 4 && m <= 24 else { return [] }
                        let cachedAll: [LatticeWordEntry]
                        if let hit = proSpanCache[subDigits] {
                            cachedAll = hit
                        } else {
                            let mapped = t9Lookup(subDigits).map { LatticeWordEntry(bucket: $0.bucket, word: $0.word, syllables: $0.syllables) }
                            proSpanCache[subDigits] = mapped
                            cachedAll = mapped
                        }
                        return cachedAll.filter {
                            matchesLocks(syllables: $0.syllables, start: start)
                                && (cuts.isEmpty || Self.wordRespectsBoundaries(syllables: $0.syllables, start: start, end: end, cuts: cuts))
                        }
                    }
                    guard externalExactLookup != nil else { return [] }
                    let m = subDigits.count
                    guard m >= 4 && m <= 10 else { return [] }
                    let cachedAll: [LatticeWordEntry]
                    if let hit = proSpanCache[subDigits] {
                        cachedAll = hit
                    } else {
                        let arr = Array(subDigits)
                        var found: [LatticeWordEntry] = []
                        var seenWord = Set<String>()
                        for splitAt in 2...(m - 2) {
                            let leftDig = String(arr[0..<splitAt])
                            let rightDig = String(arr[splitAt..<m])
                            guard let leftSyls = syllablesByDigits[leftDig],
                                  let rightSyls = syllablesByDigits[rightDig] else { continue }
                            let topLeft = leftSyls.filter { !Self.nonCompositionalSyllables.contains($0) }
                                .sorted { effectiveSyllableRank($0) < effectiveSyllableRank($1) }.prefix(4)
                            let topRight = rightSyls.filter { !Self.nonCompositionalSyllables.contains($0) }
                                .sorted { effectiveSyllableRank($0) < effectiveSyllableRank($1) }.prefix(4)
                            for ls in topLeft {
                                for rs in topRight {
                                    if let ext = externalExactLookup?(ls + rs) {
                                        for item in ext where item.word.count == 2 && item.bucket >= 3 && seenWord.insert(item.word).inserted {
                                            found.append(LatticeWordEntry(bucket: item.bucket, word: item.word, syllables: [ls, rs]))
                                            if found.count >= 4 { break }
                                        }
                                    }
                                    if found.count >= 4 { break }
                                }
                                if found.count >= 4 { break }
                            }
                            if found.count >= 4 { break }
                        }
                        proSpanCache[subDigits] = found
                        cachedAll = found
                    }
                    return cachedAll.filter {
                        matchesLocks(syllables: $0.syllables, start: start)
                            && (cuts.isEmpty || Self.wordRespectsBoundaries(syllables: $0.syllables, start: start, end: end, cuts: cuts))
                    }
                }

                let maxWordSpan = externalT9Lookup != nil ? 24 : 18
                for end in (reuseLen + 1)...n {
                    var bucket: [LatticeHypothesis] = []
                    let minSingleStart = max(0, end - 6)
                    for start in minSingleStart..<end {
                        let states = dp[start]
                        guard !states.isEmpty else { continue }
                        if start < lockedDigitCount && lockedIndexByStart[start] == nil { continue }
                        if cuts.contains(where: { $0 > start && $0 < end }) { continue }
                        let sub = String(clippedDigits[start..<end])
                        let opts: [(ch: Character, syllable: String)]
                        if let lockIdx = lockedIndexByStart[start] {
                            let lockedSyl = lockedSyllables[lockIdx]
                            guard end == start + lockedSyl.count else { continue }
                            opts = spokenPrimaryChars(forSyllable: lockedSyl).prefix(6).map { ($0, lockedSyl) }
                        } else {
                            guard let rawOpts = topCharsByDigits[sub], !rawOpts.isEmpty else { continue }
                            if start == lockedDigitCount, let p = lockedPrefix, !p.isEmpty {
                                opts = rawOpts.filter { $0.syllable.hasPrefix(p) }
                            } else {
                                opts = rawOpts
                            }
                        }
                        guard !opts.isEmpty else { continue }
                        for prev in states {
                            for (idx, opt) in opts.prefix(10).enumerated() {
                                let s = String(opt.ch)
                                let lmBonus = legacyTransitionBonus(prevLastWord: prev.lastWord, prevText: prev.text, nextToken: s, isMultiCharWord: false)
                                let nextScore = prev.score
                                    + latticeCharScore(ch: opt.ch, syllableLen: opt.syllable.count, atStart: start == 0)
                                    - idx * 4
                                    + lmBonus
                                bucket.append(LatticeHypothesis(
                                    score: nextScore,
                                    text: prev.text + s,
                                    lastWord: s,
                                    lastWordId: GoutouLexiconPro.oovWordId,
                                    bgIdx: -1,
                                    bgBowQ16: 0,
                                    segments: prev.segments + [opt.syllable]
                                ))
                            }
                        }
                    }

                    let minWordStart = max(0, end - maxWordSpan)
                    if end >= 2 {
                        for start in minWordStart...(end - 2) {
                            let states = dp[start]
                            guard !states.isEmpty else { continue }
                            if start < lockedDigitCount && lockedIndexByStart[start] == nil { continue }
                            let sub = String(clippedDigits[start..<end])
                            var matchedWords: [LatticeWordEntry] = []
                            if let rawWords = latticeWordsByDigits[sub] {
                                for entry in rawWords {
                                    guard matchesLocks(syllables: entry.syllables, start: start) else { continue }
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: entry.syllables, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    matchedWords.append(entry)
                                    if matchedWords.count >= 4 { break }
                                }
                            }
                            if externalT9Lookup != nil || (!matchedWords.contains(where: { $0.bucket >= 5 }) && matchedWords.count < 3) {
                                for hit in legacyProWords(sub, start: start, end: end) {
                                    if let existIdx = matchedWords.firstIndex(where: { $0.word == hit.word }) {
                                        if hit.bucket > matchedWords[existIdx].bucket { matchedWords[existIdx] = hit }
                                    } else {
                                        matchedWords.append(hit)
                                    }
                                }
                                if matchedWords.count > 1 { matchedWords.sort { $0.bucket > $1.bucket } }
                                if matchedWords.count > 6 { matchedWords = Array(matchedWords.prefix(6)) }
                            }
                            guard !matchedWords.isEmpty else { continue }
                            for prev in states {
                                for (idx, entry) in matchedWords.enumerated() {
                                    let lmBonus = legacyTransitionBonus(prevLastWord: prev.lastWord, prevText: prev.text, nextToken: entry.word, isMultiCharWord: true)
                                    let nextScore = prev.score
                                        + Self.latticeWordScore(wordLen: entry.word.count, bucket: entry.bucket)
                                        - idx * 6
                                        + lmBonus
                                    bucket.append(LatticeHypothesis(
                                        score: nextScore,
                                        text: prev.text + entry.word,
                                        lastWord: entry.word,
                                        lastWordId: GoutouLexiconPro.oovWordId,
                                        bgIdx: -1,
                                        bgBowQ16: 0,
                                        segments: prev.segments + entry.syllables
                                    ))
                                }
                            }
                        }
                    }

                    Self.pruneLatticeBucket(&bucket, beamWidth: beamWidth)
                    dp[end] = bucket
                }
            }

            if useCache {
                incrementalDPCache.set(cacheKey, value: IncrementalDPSession(chars: clippedDigits, cuts: cuts, dp: dp))
            }
        } else if useCache, let keep = cachedSessionForKeep {
            incrementalDPCache.set(cacheKey, value: keep)
        }

        return Self.extractFinalHypotheses(dp: dp, n: n, lm: activeV2LM, params: params)
    }

    /// 26 键全拼联合非重叠 Pull-Style 增量 Viterbi + 2/3-gram 量化对数概率网格解码。
    private func decodeFullPinyinLattice(
        letters: [Character],
        boundaries: Set<Int>,
        beamWidth: Int,
        allowFuzzy: Bool? = nil,
        precedingContext: String = "",
        useCache: Bool = true
    ) -> (hypotheses: [LatticeHypothesis], bestPos: Int) {
        let useFuzzy = allowFuzzy ?? fuzzyPinyinEnabled
        let n = min(letters.count, 48)
        guard n > 0 else { return ([], 0) }
        let clippedLetters = n == letters.count ? letters : Array(letters.prefix(n))
        let cuts = boundaries.filter { $0 > 0 && $0 < n }.sorted()
        let params = lmDecodingParams
        let activeV2LM: GoutouLexiconPro? = (externalLexiconPro?.hasV2LanguageModel == true) ? externalLexiconPro : nil
        let userLexicon = externalUserLexicon?()

        let cacheKey = IncrementalDPKey(
            isNineKey: false,
            lockedSyllables: [],
            lockedPrefix: nil,
            precedingContext: precedingContext,
            beamWidth: beamWidth,
            allowFuzzy: useFuzzy,
            useV2LM: activeV2LM != nil,
            wordStepPenaltyQ16: params.wordStepPenaltyQ16,
            singleLetterMidPenaltyQ16: params.singleLetterMidPenaltyQ16,
            precedingContextWeightBits: params.precedingContextWeight.bitPattern,
            fuzzyPenaltyQ16: params.fuzzyPenaltyQ16,
            maxCharsPerSpan: params.fullPinyinMaxCharsPerSpan,
            maxWordsPerSpan: params.fullPinyinMaxWordsPerSpan,
            grammarBonusScale: params.grammarBonusScale,
            userLexiconRevision: userLexicon?.revision ?? 0
        )

        var dp: [[LatticeHypothesis]] = Array(repeating: [], count: n + 1)
        var reuseLen = 0
        var cachedSessionForKeep: IncrementalDPSession?

        if useCache, let cached = incrementalDPCache.get(cacheKey) {
            let lcp = Self.computeReusablePrefixLength(
                cachedChars: cached.chars,
                cachedCuts: cached.cuts,
                newChars: clippedLetters,
                newCuts: cuts
            )
            reuseLen = min(lcp, n)
            if reuseLen > 0 && reuseLen < cached.dp.count {
                for pos in 0...reuseLen {
                    dp[pos] = cached.dp[pos]
                }
                if reuseLen == n && cached.chars.count >= n && cached.cuts.filter({ $0 < n }) == cuts {
                    cachedSessionForKeep = cached
                }
            } else {
                reuseLen = 0
            }
        }

        if reuseLen == 0 {
            let initialContextWord: String = {
                if precedingContext.count >= 2 { return String(precedingContext.suffix(2)) }
                return precedingContext
            }()
            dp[0] = [LatticeHypothesis(
                score: 0,
                text: "",
                lastWord: initialContextWord,
                lastWordId: GoutouLexiconPro.bosWordId,
                bgIdx: -1,
                bgBowQ16: 0,
                segments: []
            )]
        }

        if reuseLen < n {
            if let lm = activeV2LM {
                let v2Idx = ensureV2SingleCharIndex(lm: lm)
                let ctxStartWordId = Self.resolveContextStartWordId(precedingContext: precedingContext, lm: lm)
                let maxChars = params.fullPinyinMaxCharsPerSpan
                let maxWords = params.fullPinyinMaxWordsPerSpan

                for end in (reuseLen + 1)...n {
                    var bucket: [LatticeHypothesis] = []

                    // 1. 单音节汉字转移（含音节级模糊音对数概率惩罚扩展）
                    let minSingleStart = max(0, end - 6)
                    for start in minSingleStart..<end {
                        let states = dp[start]
                        guard !states.isEmpty else { continue }
                        if cuts.contains(where: { $0 > start && $0 < end }) { continue }
                        let sub = String(clippedLetters[start..<end])
                        guard syllableSet.contains(sub), !Self.nonCompositionalSyllables.contains(sub) else { continue }
                        guard let chars = v2Idx.spokenBySyl[sub], !chars.isEmpty else { continue }
                        let singleLetterPen = (end - start == 1 && start > 0) ? params.singleLetterMidPenaltyQ16 : 0

                        for item in chars.prefix(maxChars) {
                            let s = String(item.ch)
                            for prev in states {
                                let res = Self.v2ScoreTransition(
                                    lm: lm,
                                    params: params,
                                    prev: prev,
                                    nextWord: s,
                                    nextWordId: item.wordId,
                                    fallbackUniLogP: item.uniLogP,
                                    ctxStartWordId: ctxStartWordId,
                                    precedingContext: precedingContext,
                                    extraPenalty: singleLetterPen
                                )
                                bucket.append(LatticeHypothesis(
                                    score: res.score,
                                    text: prev.text + s,
                                    lastWord: s,
                                    lastWordId: item.wordId,
                                    bgIdx: res.nextBgIdx,
                                    bgBowQ16: res.nextBgBowQ16,
                                    segments: prev.segments + [sub]
                                ))
                            }
                        }

                        if useFuzzy, let fuzzyAlts = fuzzySyllableMap[sub] {
                            for altSyl in fuzzyAlts.prefix(2) {
                                guard let topFuzzy = v2Idx.spokenBySyl[altSyl]?.first else { continue }
                                let s = String(topFuzzy.ch)
                                for prev in states {
                                    let res = Self.v2ScoreTransition(
                                        lm: lm,
                                        params: params,
                                        prev: prev,
                                        nextWord: s,
                                        nextWordId: topFuzzy.wordId,
                                        fallbackUniLogP: topFuzzy.uniLogP,
                                        ctxStartWordId: ctxStartWordId,
                                        precedingContext: precedingContext,
                                        extraPenalty: singleLetterPen + params.fuzzyPenaltyQ16
                                    )
                                    bucket.append(LatticeHypothesis(
                                        score: res.score,
                                        text: prev.text + s,
                                        lastWord: s,
                                        lastWordId: topFuzzy.wordId,
                                        bgIdx: res.nextBgIdx,
                                        bgBowQ16: res.nextBgBowQ16,
                                        segments: prev.segments + [sub]
                                    ))
                                }
                            }
                        }
                    }

                    // 2. 多音节词组转移（融合 GTLX v2 16 位量化词库 + 内置高频词 + 模糊音词组）
                    let minWordStart = max(0, end - 18)
                    if end >= 2 {
                        for start in minWordStart...(end - 2) {
                            let states = dp[start]
                            guard !states.isEmpty else { continue }
                            let sub = String(clippedLetters[start..<end])
                            var merged: [V2SpanWord] = []
                            var seenW = Set<String>()

                            if sub.count >= 3 {
                                for item in lm.exactWordsWithLogProb(forPinyin: sub).prefix(maxWords) where item.word.count >= 2 && item.word.count <= 5 {
                                    guard let segs = exactSyllables(of: sub, targetCount: item.word.count) else { continue }
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: segs, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    if seenW.insert(item.word).inserted {
                                        let wid = lm.wordId(for: item.word)
                                        let lp = (wid != GoutouLexiconPro.oovWordId) ? lm.unigramLogProbQ16(wordId: wid) : item.logProbQ16
                                        merged.append(V2SpanWord(word: item.word, wordId: wid, uniLogP: lp, syllables: segs, penalty: 0))
                                    }
                                }
                            }
                            if let rawWords = latticeWordsByPinyin[sub] {
                                for entry in rawWords {
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: entry.syllables, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    if seenW.insert(entry.word).inserted {
                                        let wid = lm.wordId(for: entry.word)
                                        let lp = (wid != GoutouLexiconPro.oovWordId)
                                            ? lm.unigramLogProbQ16(wordId: wid)
                                            : GoutouLexiconPro.bucketToLogProbQ16(entry.bucket)
                                        merged.append(V2SpanWord(word: entry.word, wordId: wid, uniLogP: lp, syllables: entry.syllables, penalty: 0))
                                    }
                                }
                            }
                            if useFuzzy && merged.isEmpty && sub.count >= 4 && sub.count <= 10,
                               let segs2 = exactSyllables(of: sub, targetCount: 2) {
                                let s0Alts = [segs2[0]] + (fuzzySyllableMap[segs2[0]]?.prefix(2) ?? [])
                                let s1Alts = [segs2[1]] + (fuzzySyllableMap[segs2[1]]?.prefix(2) ?? [])
                                outerFuzzyV2: for a0 in s0Alts {
                                    for a1 in s1Alts where !(a0 == segs2[0] && a1 == segs2[1]) {
                                        let altKey = a0 + a1
                                        for item in lm.exactWordsWithLogProb(forPinyin: altKey).prefix(2) where item.word.count == 2 && item.logProbQ16 >= -11200 {
                                            if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: segs2, start: start, end: end, cuts: cuts) {
                                                continue
                                            }
                                            if seenW.insert(item.word).inserted {
                                                let wid = lm.wordId(for: item.word)
                                                let lp = (wid != GoutouLexiconPro.oovWordId) ? lm.unigramLogProbQ16(wordId: wid) : item.logProbQ16
                                                merged.append(V2SpanWord(word: item.word, wordId: wid, uniLogP: lp, syllables: segs2, penalty: params.fuzzyPenaltyQ16))
                                                if merged.count >= 2 { break outerFuzzyV2 }
                                            }
                                        }
                                    }
                                }
                            }
                            if let user = userLexicon {
                                Self.applyUserLexicon(user, entries: user.entries(forPinyin: sub), lm: lm, to: &merged) { syls in
                                    cuts.isEmpty || Self.wordRespectsBoundaries(syllables: syls, start: start, end: end, cuts: cuts)
                                }
                            }
                            guard !merged.isEmpty else { continue }
                            if merged.count > maxWords {
                                merged.sort { ($0.uniLogP + $0.penalty) > ($1.uniLogP + $1.penalty) }
                                merged = Array(merged.prefix(maxWords))
                            }

                            for entry in merged {
                                for prev in states {
                                    let res = Self.v2ScoreTransition(
                                        lm: lm,
                                        params: params,
                                        prev: prev,
                                        nextWord: entry.word,
                                        nextWordId: entry.wordId,
                                        fallbackUniLogP: entry.uniLogP,
                                        ctxStartWordId: ctxStartWordId,
                                        precedingContext: precedingContext,
                                        extraPenalty: entry.penalty
                                    )
                                    bucket.append(LatticeHypothesis(
                                        score: res.score,
                                        text: prev.text + entry.word,
                                        lastWord: entry.word,
                                        lastWordId: entry.wordId,
                                        bgIdx: res.nextBgIdx,
                                        bgBowQ16: res.nextBgBowQ16,
                                        segments: prev.segments + entry.syllables
                                    ))
                                }
                            }
                        }
                    }

                    Self.pruneLatticeBucket(&bucket, beamWidth: beamWidth)
                    dp[end] = bucket
                }
            } else {
                // 兼容路径（无 GTLM v2）：同样采用 Pull-Style 增量 DP
                var bgCache: [String: Set<String>] = [:]
                func bigramSet(after word: String) -> Set<String> {
                    if let hit = bgCache[word] { return hit }
                    let preds = Set(externalNextWordLookup?(word, 12) ?? [])
                    bgCache[word] = preds
                    return preds
                }
                func legacyTransitionBonus(prevLastWord: String, prevText: String, nextToken: String, isMultiCharWord: Bool) -> Int {
                    var total = 0
                    if !prevLastWord.isEmpty {
                        if let lmScore = externalLMTransitionScore?(prevLastWord, nextToken), lmScore > 0 {
                            total += prevText.isEmpty ? (lmScore / 2) : lmScore
                        } else if bigramSet(after: prevLastWord).contains(nextToken) {
                            total += isMultiCharWord ? 55 : 45
                        }
                    }
                    total += GoutouChineseGrammarScorer.patternBonus(
                        prefixText: prevText,
                        nextToken: nextToken,
                        precedingContext: precedingContext
                    )
                    return total
                }

                for end in (reuseLen + 1)...n {
                    var bucket: [LatticeHypothesis] = []
                    let minSingleStart = max(0, end - 6)
                    for start in minSingleStart..<end {
                        let states = dp[start]
                        guard !states.isEmpty else { continue }
                        if cuts.contains(where: { $0 > start && $0 < end }) { continue }
                        let sub = String(clippedLetters[start..<end])
                        guard syllableSet.contains(sub), !Self.nonCompositionalSyllables.contains(sub) else { continue }
                        let chars = spokenPrimaryChars(forSyllable: sub)
                        guard !chars.isEmpty else { continue }
                        for prev in states {
                            for (idx, ch) in chars.prefix(5).enumerated() {
                                let s = String(ch)
                                let lmBonus = legacyTransitionBonus(prevLastWord: prev.lastWord, prevText: prev.text, nextToken: s, isMultiCharWord: false)
                                let nextScore = prev.score
                                    + latticeCharScore(ch: ch, syllableLen: sub.count, atStart: start == 0)
                                    - idx * 14
                                    + lmBonus
                                bucket.append(LatticeHypothesis(
                                    score: nextScore,
                                    text: prev.text + s,
                                    lastWord: s,
                                    lastWordId: GoutouLexiconPro.oovWordId,
                                    bgIdx: -1,
                                    bgBowQ16: 0,
                                    segments: prev.segments + [sub]
                                ))
                            }
                            if useFuzzy, let fuzzyAlts = fuzzySyllableMap[sub] {
                                for altSyl in fuzzyAlts.prefix(2) {
                                    guard let topFuzzyCh = spokenPrimaryChars(forSyllable: altSyl).first else { continue }
                                    let s = String(topFuzzyCh)
                                    let lmBonus = legacyTransitionBonus(prevLastWord: prev.lastWord, prevText: prev.text, nextToken: s, isMultiCharWord: false)
                                    let nextScore = prev.score
                                        + latticeCharScore(ch: topFuzzyCh, syllableLen: sub.count, atStart: start == 0)
                                        - 36
                                        + lmBonus
                                    bucket.append(LatticeHypothesis(
                                        score: nextScore,
                                        text: prev.text + s,
                                        lastWord: s,
                                        lastWordId: GoutouLexiconPro.oovWordId,
                                        bgIdx: -1,
                                        bgBowQ16: 0,
                                        segments: prev.segments + [sub]
                                    ))
                                }
                            }
                        }
                    }

                    let minWordStart = max(0, end - 18)
                    if end >= 2 {
                        for start in minWordStart...(end - 2) {
                            let states = dp[start]
                            guard !states.isEmpty else { continue }
                            let sub = String(clippedLetters[start..<end])
                            var matchedWords: [(entry: LatticeWordEntry, penalty: Int)] = []
                            if let rawWords = latticeWordsByPinyin[sub] {
                                for entry in rawWords {
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: entry.syllables, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    matchedWords.append((entry, 0))
                                    if matchedWords.count >= 4 { break }
                                }
                            }
                            if sub.count >= 3 && sub.count <= 18,
                               let ext = externalExactLookup?(sub), !ext.isEmpty {
                                for item in ext.prefix(4) where item.bucket >= 2 && item.word.count >= 2 && item.word.count <= 5 {
                                    if let existIdx = matchedWords.firstIndex(where: { $0.entry.word == item.word }) {
                                        if item.bucket > matchedWords[existIdx].entry.bucket {
                                            let old = matchedWords[existIdx]
                                            matchedWords[existIdx] = (LatticeWordEntry(bucket: item.bucket, word: old.entry.word, syllables: old.entry.syllables), old.penalty)
                                        }
                                        continue
                                    }
                                    guard let segs = exactSyllables(of: sub, targetCount: item.word.count) else { continue }
                                    if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: segs, start: start, end: end, cuts: cuts) {
                                        continue
                                    }
                                    matchedWords.append((LatticeWordEntry(bucket: item.bucket, word: item.word, syllables: segs), 0))
                                }
                                if matchedWords.count > 1 { matchedWords.sort { $0.entry.bucket > $1.entry.bucket } }
                                if matchedWords.count > 6 { matchedWords = Array(matchedWords.prefix(6)) }
                            }
                            if useFuzzy && matchedWords.isEmpty && sub.count >= 4 && sub.count <= 10,
                               let segs2 = exactSyllables(of: sub, targetCount: 2) {
                                let s0Alts = [segs2[0]] + (fuzzySyllableMap[segs2[0]]?.prefix(2) ?? [])
                                let s1Alts = [segs2[1]] + (fuzzySyllableMap[segs2[1]]?.prefix(2) ?? [])
                                outerFuzzyLegacy: for a0 in s0Alts {
                                    for a1 in s1Alts where !(a0 == segs2[0] && a1 == segs2[1]) {
                                        let altKey = a0 + a1
                                        if let altEntries = latticeWordsByPinyin[altKey] {
                                            for entry in altEntries.prefix(2) where entry.word.count == 2 && entry.bucket >= 4 {
                                                guard !matchedWords.contains(where: { $0.entry.word == entry.word }) else { continue }
                                                if !cuts.isEmpty && !Self.wordRespectsBoundaries(syllables: segs2, start: start, end: end, cuts: cuts) {
                                                    continue
                                                }
                                                matchedWords.append((LatticeWordEntry(bucket: entry.bucket, word: entry.word, syllables: segs2), 34))
                                                if matchedWords.count >= 2 { break outerFuzzyLegacy }
                                            }
                                        }
                                    }
                                }
                            }
                            guard !matchedWords.isEmpty else { continue }
                            for prev in states {
                                for (idx, item) in matchedWords.enumerated() {
                                    let entry = item.entry
                                    let lmBonus = legacyTransitionBonus(prevLastWord: prev.lastWord, prevText: prev.text, nextToken: entry.word, isMultiCharWord: true)
                                    let nextScore = prev.score
                                        + Self.latticeWordScore(wordLen: entry.word.count, bucket: entry.bucket)
                                        - idx * 6
                                        - item.penalty
                                        + lmBonus
                                    bucket.append(LatticeHypothesis(
                                        score: nextScore,
                                        text: prev.text + entry.word,
                                        lastWord: entry.word,
                                        lastWordId: GoutouLexiconPro.oovWordId,
                                        bgIdx: -1,
                                        bgBowQ16: 0,
                                        segments: prev.segments + entry.syllables
                                    ))
                                }
                            }
                        }
                    }

                    Self.pruneLatticeBucket(&bucket, beamWidth: beamWidth)
                    dp[end] = bucket
                }
            }

            if useCache {
                incrementalDPCache.set(cacheKey, value: IncrementalDPSession(chars: clippedLetters, cuts: cuts, dp: dp))
            }
        } else if useCache, let keep = cachedSessionForKeep {
            incrementalDPCache.set(cacheKey, value: keep)
        }

        return Self.extractFinalHypotheses(dp: dp, n: n, lm: activeV2LM, params: params)
    }

    /// 6.5 九键物理邻键纠错器：仅在原串无好结果时调用，绝不排第 1，严格控制查询预算（<0.4ms）不拖慢常规打字。
    private func resolveNineKeyTypoCorrection(
        digits: [Character],
        failPos: Int,
        precedingContext: String
    ) -> [String] {
        let n = digits.count
        guard n >= 4 && n <= 16 else { return [] }
        var variants: [[Character]] = []
        var tried = Set<String>([String(digits)])

        let offsets = [0, -1, 1, -2, 2, -3]
        var probeIndices: [Int] = []
        var idxSeen = Set<Int>()
        for off in offsets {
            let p = failPos + off
            if p >= 0 && p < n && idxSeen.insert(p).inserted {
                probeIndices.append(p)
            }
        }
        for p in stride(from: n - 1, through: max(0, n - 4), by: -1) {
            if idxSeen.insert(p).inserted {
                probeIndices.append(p)
            }
        }

        for idx in probeIndices {
            let orig = digits[idx]
            for nb in Self.t9Neighbors[orig] ?? [] {
                var copy = digits
                copy[idx] = nb
                let key = String(copy)
                if tried.insert(key).inserted {
                    variants.append(copy)
                    if variants.count >= 16 { break }
                }
            }
            if variants.count >= 16 { break }
        }

        var directHits: [(score: Int, word: String)] = []
        var hitSeen = Set<String>()
        for v in variants {
            let key = String(v)
            if let lm = externalLexiconPro, lm.hasV2LanguageModel {
                for item in lm.t9WordsWithLogProb(forDigits: key).prefix(2) where item.logProbQ16 >= -11600 {
                    if hitSeen.insert(item.word).inserted {
                        directHits.append((item.logProbQ16, item.word))
                    }
                }
            }
            if let local = latticeWordsByDigits[key] {
                for entry in local.prefix(2) where entry.bucket >= 4 {
                    if hitSeen.insert(entry.word).inserted {
                        directHits.append((GoutouLexiconPro.bucketToLogProbQ16(entry.bucket), entry.word))
                    }
                }
            }
        }
        if !directHits.isEmpty {
            directHits.sort { $0.score > $1.score }
            return Array(directHits.prefix(2).map(\.word))
        }

        var bestScore = Int.min
        var bestWords: [String] = []
        for v in variants.prefix(4) {
            let lat = decodeNineKeyLattice(
                digits: v,
                lockedSyllables: [],
                lockedPrefix: nil,
                boundaries: [],
                beamWidth: 4,
                precedingContext: precedingContext,
                useCache: false
            )
            if lat.bestPos == v.count, let top = lat.hypotheses.first, top.score > bestScore {
                bestScore = top.score
                bestWords = Array(lat.hypotheses.prefix(2).map(\.text))
            }
        }
        return bestWords
    }

    /// 收集多字前缀高频词（每条附带自身真实音节切片，供部分上屏精确扣位）。
    private func collectPrefixPhrasesWithSegments(segments: [String], maxPerLength: Int = 2) -> [(word: String, segments: [String])] {
        guard segments.count >= 3 else { return [] }
        var out: [(word: String, segments: [String])] = []
        var seen = Set<String>()
        let maxLen = min(segments.count - 1, 4)
        for len in stride(from: maxLen, through: 2, by: -1) {
            let prefixSegs = Array(segments.prefix(len))
            let key = prefixSegs.joined()
            if let entries = latticeWordsByPinyin[key] {
                for entry in entries.prefix(maxPerLength) where entry.word.count == len && !seen.contains(entry.word) {
                    seen.insert(entry.word)
                    out.append((entry.word, prefixSegs))
                }
            }
        }
        return out
    }
}

/// v5.0.15 默认统计语言模型 IMEProvider 实现（对标系统级优化方案 §4.3 可替换引擎边界）。
final class GoutouStatisticalIMEProvider: GoutouIMEProvider {
    let providerID: String = "goutou.statistical-lm.v1"
    let supportsWholeSentenceLM: Bool = true
    private let table: GoutouPinyinTable

    init(table: GoutouPinyinTable = .shared) {
        self.table = table
    }

    func decodeNineKey(
        digits: String,
        lockedSyllables: [String],
        lockedPrefix: String?,
        boundaries: Set<Int>,
        precedingContext: String,
        limit: Int
    ) -> GoutouIMENineKeyOutput {
        let cleanDigits = GoutouIMEInvariantGuard.sanitizeNineKeyDigits(digits)
        let res = table.weTypeNineKeyState(
            digits: cleanDigits,
            lockedSyllables: lockedSyllables,
            lockedPrefix: lockedPrefix,
            boundaries: boundaries,
            limit: limit,
            precedingContextOverride: precedingContext.isEmpty ? nil : precedingContext
        )
        return GoutouIMENineKeyOutput(
            pinyinDisplay: GoutouIMEInvariantGuard.sanitizePinyinPreview(res.pinyinDisplay),
            candidates: res.candidates.filter { GoutouIMEInvariantGuard.isValidChineseCandidate($0) },
            syllableOptions: res.syllableOptions,
            bestSegments: res.bestSegments
        )
    }

    func decodeFullPinyin(
        rawPinyin: String,
        precedingContext: String,
        limit: Int
    ) -> GoutouIMEFullPinyinOutput {
        let res = table.weTypeFullPinyinState(
            rawPinyin: rawPinyin,
            limit: limit,
            precedingContextOverride: precedingContext.isEmpty ? nil : precedingContext
        )
        return GoutouIMEFullPinyinOutput(
            pinyinDisplay: GoutouIMEInvariantGuard.sanitizePinyinPreview(res.pinyinDisplay),
            candidates: res.candidates.filter { GoutouIMEInvariantGuard.isValidChineseCandidate($0) },
            bestSegments: res.bestSegments
        )
    }
}
