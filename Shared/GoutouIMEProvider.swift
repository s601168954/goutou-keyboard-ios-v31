import Foundation

// MARK: - v5.0.15 系统级 IME 边界抽象（纯 Foundation · 零 UIKit / 零网络依赖）

/// 统一输入法引擎抽象（对标系统级优化方案 §4.3 `IMEProvider`）：
/// - 允许自研统计语言模型引擎与未来第三方引擎（如 librime）实现同一协议、零成本 A/B 切换；
/// - 输入/输出全为不可变值类型，保证确定性回放与模糊测试。
protocol GoutouIMEProvider {
    var providerID: String { get }
    var supportsWholeSentenceLM: Bool { get }
    func decodeNineKey(
        digits: String,
        lockedSyllables: [String],
        lockedPrefix: String?,
        boundaries: Set<Int>,
        precedingContext: String,
        limit: Int
    ) -> GoutouIMENineKeyOutput
    func decodeFullPinyin(
        rawPinyin: String,
        precedingContext: String,
        limit: Int
    ) -> GoutouIMEFullPinyinOutput
}

struct GoutouIMENineKeyOutput: Equatable {
    let pinyinDisplay: String
    let candidates: [String]
    let syllableOptions: [String]
    let bestSegments: [String]
}

struct GoutouIMEFullPinyinOutput: Equatable {
    let pinyinDisplay: String
    let candidates: [String]
    let bestSegments: [String]
}

// MARK: - 输入边界硬不变量守卫（绝不把裸数字/脏字符送进 setMarkedText 或空联想）

enum GoutouIMEInvariantGuard {
    /// 清洗送入宿主 `setMarkedText` 的内联拼音预览：
    /// 仅允许 ASCII 小写字母 `a-z`、空格与分词符 `'`（转换为空格展示），任何数字或非法字符一律拦截！
    static func sanitizePinyinPreview(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        var out = ""
        out.reserveCapacity(raw.count)
        var lastWasSpace = true
        for scalar in raw.lowercased().unicodeScalars {
            let v = scalar.value
            if v >= 97 && v <= 122 { // a-z
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if v == 39 || v == 32 { // ' or space
                if !lastWasSpace {
                    out.append(" ")
                    lastWasSpace = true
                }
            }
            // 所有数字 (0-9)、汉字、控制字符一律丢弃，彻底阻断 `8e` / `9mo` 污染 markedText！
        }
        while out.last == " " { out.removeLast() }
        return out
    }

    /// 校验九键数字缓冲只包含合法 `2...9` 且长度受控（0..48）。
    static func sanitizeNineKeyDigits(_ raw: String) -> String {
        String(raw.filter { $0 >= "2" && $0 <= "9" }.prefix(48))
    }

    /// 判断待提交候选是否安全（绝不把纯数字残串或空串塞入中文正文）。
    static func isValidChineseCandidate(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "'") }) {
            return false
        }
        return true
    }

    /// 从宿主 `documentContextBeforeInput` 提取最近 1..4 个连续中文字符，作为句级语言模型的前文语境种子。
    static func extractPrecedingChineseContext(from beforeInput: String?, maxChars: Int = 4) -> String {
        guard let raw = beforeInput, !raw.isEmpty else { return "" }
        var reversed: [Character] = []
        reversed.reserveCapacity(maxChars)
        for ch in raw.reversed() {
            guard let scalar = ch.unicodeScalars.first,
                  ch.unicodeScalars.count == 1,
                  (0x4E00...0x9FFF).contains(scalar.value) else {
                // 跳过紧贴光标的单个中文标点（如「越用越顺手，」继续打），但遇到换行或其它边界停止
                if reversed.isEmpty && (ch == "，" || ch == "," || ch == " ") {
                    continue
                }
                break
            }
            reversed.append(ch)
            if reversed.count >= maxChars { break }
        }
        return String(reversed.reversed())
    }
}

// MARK: - 中文高频语法构式与语境连贯打分器（让 Viterbi 天然识别「越X越Y / 又X又Y / 一X就Y / A不A」等整句结构）

enum GoutouChineseGrammarScorer {
    /// 计算在已有前缀 `prefixText` 后面接上 `nextToken` 时的中文语法构式加分（与统计 2-gram 叠加，不依赖死记单句）。
    static func patternBonus(prefixText: String, nextToken: String, precedingContext: String = "") -> Int {
        guard !nextToken.isEmpty else { return 0 }
        let full = prefixText + nextToken
        let chars = Array(full)
        let n = chars.count
        var bonus = 0

        // 1. 「越 X 越 Y」高频关联构式（越用越顺手、越看越喜欢、越聊越开心、越来越好、越走越远、越想越气…）
        if n >= 3 {
            // 刚完成「越 X 越」（长度 3 尾段）
            if chars[n - 1] == "越" && chars[n - 3] == "越" && chars[n - 2] != "越" {
                bonus += 95
            }
            // 刚完成「越 X 越 Y」（4 字或 5 字：越用越顺手 / 越看越喜欢 / 越来越好）
            if n >= 4 && chars[n - 4] == "越" && chars[n - 2] == "越" && chars[n - 3] != "越" {
                bonus += 105
            }
            if n >= 5 && chars[n - 5] == "越" && chars[n - 3] == "越" && chars[n - 4] != "越" && nextToken.count >= 2 {
                bonus += 135
            }
        }

        // 2. 「又 X 又 Y」「不 X 不 Y」「一 X 就 Y」「先 X 再 Y」「有 X 有 Y」「好 X 好 Y」
        if n >= 4 {
            let c0 = chars[n - 4], c2 = chars[n - 2]
            if (c0 == "又" && c2 == "又")
                || (c0 == "不" && c2 == "不")
                || (c0 == "一" && c2 == "就")
                || (c0 == "先" && c2 == "再")
                || (c0 == "有" && c2 == "有")
                || (c0 == "没" && c2 == "没") {
                bonus += 72
            }
        }

        // 3. 「A 不 A / A 没 A」口语疑问构式（好不好、能不能、要不要、想不想、忙不忙、有没有、行不行、对不对）
        if n >= 3 && (chars[n - 2] == "不" || chars[n - 2] == "没") && chars[n - 3] == chars[n - 1] {
            bonus += 65
        }

        // 4. 「一边 X 一边 Y」平行构式
        if n >= 6 && full.contains("一边") {
            let parts = full.components(separatedBy: "一边")
            if parts.count >= 3 {
                bonus += 85
            }
        }

        // 5. 「…了吗 / …了没 / …一下 / …一会儿 / …一点」自然口语句尾
        if nextToken == "了吗" || nextToken == "了没" || nextToken == "一下" || nextToken == "一点" {
            if !prefixText.isEmpty { bonus += 32 }
        } else if (nextToken == "吗" || nextToken == "呢" || nextToken == "吧" || nextToken == "呀" || nextToken == "啦" || nextToken == "啊"),
                  let prevLast = prefixText.last, prevLast == "了" || prevLast == "嘛" || prevLast == "空" || prevLast == "好" {
            bonus += 24
        }

        // 6. 同句/前文词汇复现连贯加分（若用户在宿主前文刚打过「越用越顺手，」，再打同词前缀直接倾向该词）
        if !precedingContext.isEmpty && nextToken.count >= 2 && precedingContext.contains(nextToken) {
            bonus += 45
        } else if prefixText.isEmpty && !precedingContext.isEmpty,
                  let ctxFirst = precedingContext.first, let tokFirst = nextToken.first,
                  ctxFirst == tokFirst, precedingContext.count >= 2 {
            bonus += 28
        }

        return bonus
    }
}

// MARK: - 个人词库快照（参与整句解码）

/// 不可变快照：你常用的词、联系人名字、对方刚说过的词。解码器每轮只取一次，`revision` 变了就作废增量缓存。
final class GoutouUserLexicon {

    struct Entry: Equatable {
        let word: String
        let syllables: [String]
        let bonusQ16: Int
    }

    /// 词库里没有的词（人名、店名）给的底分，约等于一个不常用的普通词
    static let unknownWordLogProbQ16 = -9000
    /// 对方刚说过的词小幅加分（2000 = 10 倍概率）
    static let contextBonusQ16 = 900
    static let maxBonusQ16 = 3600

    let revision: Int
    let blocked: Set<String>
    private let byPinyin: [String: [Entry]]
    private let byDigits: [String: [Entry]]
    private let bonusByWord: [String: Int]
    private let contextGrams: Set<String>

    init(revision: Int, entries: [Entry], blocked: Set<String> = [], contextText: String = "") {
        self.revision = revision
        self.blocked = blocked
        var py: [String: [Entry]] = [:]
        var dg: [String: [Entry]] = [:]
        var bonus: [String: Int] = [:]
        for e in entries where !blocked.contains(e.word) {
            bonus[e.word] = max(bonus[e.word] ?? 0, e.bonusQ16)
            guard !e.syllables.isEmpty else { continue }
            let joined = e.syllables.joined()
            py[joined, default: []].append(e)
            dg[GoutouUserLexicon.digits(of: joined), default: []].append(e)
        }
        byPinyin = py
        byDigits = dg
        bonusByWord = bonus
        contextGrams = GoutouUserLexicon.grams(of: contextText)
    }

    func entries(forPinyin key: String) -> [Entry] { byPinyin[key] ?? [] }
    func entries(forDigits key: String) -> [Entry] { byDigits[key] ?? [] }

    func bonus(for word: String) -> Int {
        let habit = bonusByWord[word] ?? 0
        guard !contextGrams.isEmpty, contextGrams.contains(word) else { return habit }
        return min(Self.maxBonusQ16, habit + Self.contextBonusQ16)
    }

    /// 选 1 次只是轻轻推一下，2～3 次才真正靠前；长时间不用会淡下去。
    static func bonusQ16(count: Int, ageDays: Double) -> Int {
        let base: Int
        switch count {
        case ..<1: return 0
        case 1: base = 250
        case 2: base = 1500
        case 3: base = 2300
        case 4: base = 2800
        default: base = 3200
        }
        return ageDays > 45 ? base / 2 : base
    }

    private static func grams(of text: String) -> Set<String> {
        var out = Set<String>()
        var run: [Character] = []
        func flush() {
            if run.count >= 2 {
                for start in 0..<(run.count - 1) {
                    for len in 2...4 where start + len <= run.count {
                        out.insert(String(run[start..<(start + len)]))
                    }
                }
            }
            run.removeAll(keepingCapacity: true)
        }
        for ch in text.suffix(400) {
            if let v = ch.unicodeScalars.first?.value, v >= 0x4E00, v <= 0x9FFF { run.append(ch) } else { flush() }
        }
        flush()
        return out
    }

    private static let letterDigits: [Character: Character] = [
        "a": "2", "b": "2", "c": "2", "d": "3", "e": "3", "f": "3", "g": "4", "h": "4", "i": "4",
        "j": "5", "k": "5", "l": "5", "m": "6", "n": "6", "o": "6", "p": "7", "q": "7", "r": "7", "s": "7",
        "t": "8", "u": "8", "v": "8", "w": "9", "x": "9", "y": "9", "z": "9",
    ]

    private static func digits(of pinyin: String) -> String {
        String(pinyin.compactMap { letterDigits[$0] })
    }
}
