import Foundation

/// 说人话：和电脑端 `server/voice.py` 用同一份范例和把关规则（`Shared/Voice/voice.json`，由 `tools/export-voice.py` 导出）。
/// 想改怎么说话，改电脑端那份再导出，这里不写规则。
enum GoutouVoice {

    struct Card: Equatable {
        var tag: String
        var text: String
    }

    struct Rules {
        let prompt: [String: String]
        let shots: [String: [(user: String, assistant: String)]]
        let patterns: [String: NSRegularExpression]
        let quips: [NSRegularExpression]
        let jokingTags: [String]
        /// 已经连着问了两句，问句往后挪几位
        let askedEnough: Double
        /// 光反问的、替你猜的，排到最后
        let lastResort: Double
        let functionChars: Set<Character>
        let workGroups: Set<String>
        let socialGroups: Set<String>
        /// 先写 TA 想要什么再回的
        let wantFirstGroups: Set<String>
        let tooAI: Int
        let vectors: [String: Any]
    }

    private final class BundleToken {}

    /// 读不到就是 nil：调用方退回老办法，不崩
    static let rules: Rules? = {
        let bundles = [Bundle(for: BundleToken.self), Bundle.main]
        guard let url = bundles.lazy.compactMap({ $0.url(forResource: "voice", withExtension: "json") }).first,
              let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }()

    static func parse(_ data: Data) -> Rules? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let prompt = root["prompt"] as? [String: String],
              let rawShots = root["shots"] as? [String: [[String]]],
              let rawPatterns = root["patterns"] as? [String: String],
              let rawQuips = root["quips"] as? [String],
              let tooAI = root["too_ai"] as? Int else { return nil }
        let regex: (String) -> NSRegularExpression? = { try? NSRegularExpression(pattern: $0) }
        let patterns = rawPatterns.compactMapValues(regex)
        let quips = rawQuips.compactMap(regex)
        guard patterns.count == rawPatterns.count, quips.count == rawQuips.count else { return nil }
        return Rules(
            prompt: prompt,
            shots: rawShots.mapValues { rows in rows.compactMap { $0.count == 2 ? (user: $0[0], assistant: $0[1]) : nil } },
            patterns: patterns,
            quips: quips,
            jokingTags: (root["joking_tags"] as? [String]) ?? [],
            askedEnough: (root["asked_enough"] as? Double) ?? 3,
            lastResort: (root["last_resort"] as? Double) ?? 10,
            functionChars: Set((root["function_chars"] as? String) ?? ""),
            workGroups: Set((root["work_groups"] as? [String]) ?? []),
            socialGroups: Set((root["social_groups"] as? [String]) ?? []),
            wantFirstGroups: Set((root["want_first_groups"] as? [String]) ?? []),
            tooAI: tooAI,
            vectors: (root["vectors"] as? [String: Any]) ?? [:]
        )
    }

    // MARK: - 组请求

    struct Request {
        let system: String
        let shots: [(user: String, assistant: String)]
        let user: String
        let group: String
        let lastOther: String
        let askStreak: Int
    }

    static func groupFor(relationship: String, romantic: Bool) -> String {
        if romantic { return "dating" }
        if ["刚认识", "聊得来", "走近了"].contains(relationship) { return "fresh" }
        let has: ([String]) -> Bool = { $0.contains { relationship.contains($0) } }
        if has(["同事", "老板", "领导", "上级", "主管"]) { return "workplace" }
        if has(["客户", "甲方", "商务", "合作方"]) { return "negotiation" }
        if has(["家人", "爸", "妈", "哥", "姐", "弟", "妹", "亲戚"]) { return "family" }
        return relationship.contains("朋友") ? "friendship" : "general"
    }

    /// `messages` 从旧到新。`taboos`：雷区；`extras`：用户自己的指令这类必须带上的话。
    static func request(
        messages: [(isMe: Bool, text: String)],
        relationship: String,
        romantic: Bool,
        facts: [String] = [],
        taboos: [String] = [],
        extras: [String] = []
    ) -> Request? {
        guard let rules, let last = messages.last(where: { !$0.isMe })?.text else { return nil }
        let line: (String) -> String = { rules.prompt[$0] ?? "" }
        let group = groupFor(relationship: relationship, romantic: romantic)
        guard let shots = rules.shots[group], !shots.isEmpty else { return nil }
        let relation = ["dating": "rel_romantic", "fresh": "rel_fresh", "general": "rel_unknown"][group] ?? "rel_other"
        let wantFirst = rules.wantFirstGroups.contains(group)
        var system = [
            line("intro"),
            line(relation).replacingOccurrences(of: "{rel}", with: relationship),
            wantFirst ? line("aim") : "",
            line("style"),
            line("no_fabrication"),
        ].filter { !$0.isEmpty }
        system += extras.filter { !$0.isEmpty }
        if !facts.isEmpty { system.append("关于 TA 的事（是 TA 的，不是你的）：" + facts.prefix(8).joined(separator: "；")) }
        system.append(line("output"))
        let recent = messages.suffix(20)
        let said = unanswered(messages)
        let user = [
            "最近微信记录：\n" + recent.map { "\($0.isMe ? "我" : "对方"): \($0.text)" }.joined(separator: "\n"),
            said.isEmpty ? line("i_spoke_last") : incoming(said),
            said.isEmpty ? "" : unseen(said),
            nudge(said, mine: messages.last(where: { $0.isMe })?.text ?? "", wantFirst: wantFirst),
            taboos.isEmpty ? "" : line("taboo").replacingOccurrences(of: "{taboo}", with: taboos.joined(separator: "；")),
            wantFirst && !said.isEmpty ? line("tail_social") : line("tail"),
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        var streak = 0
        for m in messages.reversed() where m.isMe {
            guard matches("question", m.text) else { break }
            streak += 1
        }
        return Request(
            system: system.joined(separator: "\n"),
            shots: shots,
            user: user,
            group: group,
            lastOther: said.isEmpty ? last : said.joined(separator: "\n"),
            askStreak: streak
        )
    }

    /// TA 最后连着说的、你还没回的那几句；最后一句是你说的就是空
    static func unanswered(_ messages: [(isMe: Bool, text: String)]) -> [String] {
        Array(messages.reversed().prefix { !$0.isMe }.map(\.text).reversed().suffix(8))
    }

    /// 一条就一句话，连着好几条就排出来，当一口气说的
    private static func incoming(_ said: [String]) -> String {
        let prompt = rules?.prompt ?? [:]
        guard said.count > 1 else {
            return (prompt["incoming_one"] ?? "").replacingOccurrences(of: "{text}", with: said.last ?? "")
        }
        let head = (prompt["incoming_many"] ?? "").replacingOccurrences(of: "{n}", with: "\(said.count)")
        return ([head] + said.enumerated().map { "\($0.offset + 1). \($0.element)" }).joined(separator: "\n")
    }

    /// 有看不到的图、听不到的语音就说清楚，别让模型装懂
    private static func unseen(_ said: [String]) -> String {
        for text in said {
            let what = matches("unheard", text) ? "语音" : (matches("unseen", text) ? "图" : "")
            if !what.isEmpty { return (rules?.prompt["blind"] ?? "").replacingOccurrences(of: "{what}", with: what) }
        }
        return ""
    }

    /// 碰上了才说的那一句：TA 在问你就先答上（没说过的事别替他编）；TA 只应了一声（又不是在答你、在道别）就换个话头
    private static func nudge(_ said: [String], mine: String, wantFirst: Bool) -> String {
        guard let first = said.first, let prompt = rules?.prompt else { return "" }
        let asked = said.joined(separator: "\n")
        if isAskingMe(asked) {
            return [matches("asks_open", asked) ? prompt["asked_open"] : nil, wantFirst ? prompt["asked"] : nil].compactMap { $0 }.joined(separator: "\n")
        }
        guard wantFirst else { return "" }
        let isLull = said.count == 1 && matches("lull", first.trimmingCharacters(in: .whitespacesAndNewlines))
            && !matches("question", mine.trimmingCharacters(in: .whitespacesAndNewlines)) && !matches("bye", mine)
        return isLull ? (prompt["lull"] ?? "") : ""
    }

    static func cards(from raw: Any?) -> [Card] {
        ((raw as? [[String: Any]]) ?? []).prefix(10).compactMap { item in
            guard let text = (item["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return Card(tag: (item["tag"] as? String) ?? "", text: text)
        }
    }

    // MARK: - 生成后的收拾与把关（算法和 voice.py 一致，单测用导出的样例逐条对）

    private static func matches(_ name: String, _ text: String) -> Bool {
        guard let regex = rules?.patterns[name] else { return false }
        return matches(regex, text)
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func plain(_ text: String) -> [Character] {
        text.filter { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private static func sharedRun(_ a: [Character], _ b: [Character]) -> Int {
        var best = 0
        var previous = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var row = [Int](repeating: 0, count: b.count + 1)
            for (j, y) in b.enumerated() where x == y {
                row[j + 1] = previous[j] + 1
                best = max(best, row[j + 1])
            }
            previous = row
        }
        return best
    }

    private static func pieces(_ text: String, _ separators: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: separators)).filter { !$0.isEmpty }
    }

    /// 收拾标点：去掉句号和多余的标点，太长的拆成两个气泡。只动标点，不改字；逗号和空格照它写的留着，真人也是混着用。
    static func polish(_ text: String) -> String {
        let breaks: Set<Character> = ["，", ",", "。", "；", ";"]
        let edges = CharacterSet(charactersIn: " 。，、；：,.;:")
        var bubbles: [String] = []
        let text = text.replacingOccurrences(of: "[.。]{3,}|…+", with: "…", options: .regularExpression)
        for raw in text.components(separatedBy: "||") {
            var line = "", joint = " ", part = ""
            var isInBreak = false
            func flush() {
                let clean = part.trimmingCharacters(in: edges)
                part = ""
                guard !clean.isEmpty else { return }
                if line.isEmpty {
                    line = clean
                } else if line.count + clean.count <= 11 {
                    line += joint + clean
                } else {
                    bubbles.append(line)
                    line = clean
                }
            }
            for character in raw {
                if breaks.contains(character) {
                    if !isInBreak {
                        flush()
                        joint = character == "，" || character == "," ? "，" : " "
                    }
                    isInBreak = true
                } else {
                    isInBreak = false
                    part.append(character)
                }
            }
            flush()
            if !line.isEmpty { bubbles.append(line) }
        }
        bubbles = bubbles.map { $0.replacingOccurrences(of: "[!！]{2,}", with: "！", options: .regularExpression) }
        if bubbles.count > 2 { bubbles = [bubbles[0], bubbles.dropFirst().joined(separator: " ")] }
        return bubbles.joined(separator: "||")
    }

    /// AI 味扣分：0 最像人，到 `tooAI` 就不用
    static func smell(_ text: String, last: String = "", group: String = "general") -> Int {
        guard let rules else { return 0 }
        let bubbles = text.components(separatedBy: "||").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let flat = bubbles.joined(separator: " ")
        let work = rules.workGroups.contains(group)
        let total = plain(flat)
        var score = 0
        let longest = bubbles.map { plain($0).count }.max() ?? 0
        if longest > (work ? 18 : 14) { score += 3 } else if longest > (work ? 14 : 11) { score += 1 }
        if total.count > (work ? 26 : 20) { score += 2 }
        let sizes = pieces(flat, " \u{3000}\n\t，,。；;！!？?").map { plain($0).count }.filter { $0 > 0 }
        if sizes.count == 2, let low = sizes.min(), let high = sizes.max(), low >= 5, !matches("question", flat) {
            score += high - low <= 3 ? 3 : 2
        } else if sizes.count >= 3 {
            score += 2
        }
        if matches("blank", flat) { score += 9 }
        if rules.quips.contains(where: { matches($0, flat) }) { score += 4 }
        if matches("either_or", flat) { score += 2 }
        if !work && group != "family" {
            if matches("comfort", flat) { score += 4 } else if matches("there", flat) { score += 1 }
        }
        if rules.socialGroups.contains(group) && matches("stock", flat) { score += 4 }
        if matches("bookish", flat) { score += 3 }
        if matches("lecture", flat) { score += 3 }
        if group == "dating" && matches("body_joke", flat) && !matches("body_joke", last) { score += 4 }
        let echo = sharedRun(total, plain(last))
        if echo >= 4 || (echo == 3 && 2 * echo >= total.count) { score += 2 }
        if let modal = rules.patterns["modal"], modal.numberOfMatches(in: flat, range: NSRange(flat.startIndex..., in: flat)) >= 2 { score += 1 }
        return score
    }

    /// 时机不对：TA 难受时开玩笑，TA 在敷衍时还追问
    private static func moodCost(_ text: String, tag: String, last: String, group: String, isBrushedOff: Bool, rules: Rules) -> Double {
        var cost = matches("hurt", last) && rules.jokingTags.contains(where: { tag.contains($0) }) ? 2.0 : 0.0
        if rules.socialGroups.contains(group), isBrushedOff, matches("question", text), tag != "收", tag != "逗" { cost += 2.0 }
        return cost
    }

    /// 实义字大半一样，就是在说同一件事
    private static func saysTheSame(_ a: Set<Character>, _ b: Set<Character>) -> Bool {
        let least = min(a.count, b.count)
        return least >= 2 && Double(a.intersection(b).count) >= 0.6 * Double(least)
    }

    /// TA 刚说的几句里有没有在问我
    static func isAskingMe(_ last: String) -> Bool {
        last.components(separatedBy: "\n").contains {
            let line = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !line.hasPrefix("[") && matches("asks_me", line)
        }
    }

    /// 「上次去的是…」：留给你自己填完的半句开头，不能直接发
    static func isStarter(_ text: String) -> Bool { text.hasSuffix("…") }

    /// 填进输入框的样子：半句开头去掉「…」，光标停在后面接着打
    static func insertable(_ text: String) -> String { isStarter(text) ? String(text.dropLast()) : text }

    /// 光反问、没回答：「你都带啥」。「还没，你呢」是答完再问，不算
    private static func onlyAsksBack(_ text: String) -> Bool {
        let flat = text.replacingOccurrences(of: "||", with: "，").trimmingCharacters(in: .whitespacesAndNewlines)
        guard pieces(flat, " \u{3000}\n\t，,。；;！!").filter({ !plain($0).isEmpty }).count == 1 else { return false }
        return matches("question", flat) && !matches("answer_start", flat)
    }

    /// 从写好的候选里拿三条：照先后来（模型自己排的先后最准），拦掉 AI 腔和时机不对的，同一个意思只留一条。
    static func choose(_ cards: [Card], last: String, group: String, limit: Int = 3, askStreak: Int = 0) -> [Card] {
        guard let rules else { return Array(cards.prefix(limit)) }
        struct Entry { let card: Card; let smell: Int; let cost: Double; let order: Int; let gist: Set<Character>; let letters: String }
        let isBrushedOff = matches("brush_off", last.trimmingCharacters(in: .whitespacesAndNewlines))
        let isAsked = rules.wantFirstGroups.contains(group) && isAskingMe(last)
        let pool = cards.enumerated().map { index, card -> Entry in
            let flat = card.text.replacingOccurrences(of: "||", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            var cost = Double(index) + 2 * moodCost(card.text, tag: card.tag, last: last, group: group, isBrushedOff: isBrushedOff, rules: rules)
            if rules.socialGroups.contains(group), askStreak >= 2, matches("question", flat) { cost += rules.askedEnough }
            // 光反问的、替你猜的（模型自己标的）：别的都用完了才轮到
            if card.tag.contains("猜") || (isAsked && onlyAsksBack(card.text)) { cost += rules.lastResort }
            let letters = plain(card.text)
            return Entry(
                card: card, smell: smell(card.text, last: last, group: group), cost: cost, order: index,
                gist: Set(letters).subtracting(rules.functionChars), letters: String(letters)
            )
        }
        var clean = pool.filter { $0.smell < rules.tooAI }
        if clean.isEmpty, let lightest = pool.min(by: { $0.smell < $1.smell }) { clean = [lightest] }
        var picked: [Entry] = [], alike: [Entry] = []
        for entry in clean.sorted(by: { ($0.cost, $0.order) < ($1.cost, $1.order) }) where picked.count < limit {
            let isRepeat = picked.contains { other in
                if isStarter(entry.card.text) && isStarter(other.card.text) { return true }
                let (short, full) = entry.letters.count <= other.letters.count ? (entry.letters, other.letters) : (other.letters, entry.letters)
                return saysTheSame(entry.gist, other.gist) || (short.count >= 2 && full.contains(short))
            }
            if isRepeat { alike.append(entry) } else { picked.append(entry) }
        }
        // 意思不一样的凑不满三条，才拿换个说法的补
        picked += alike.prefix(max(0, limit - picked.count))
        // 半句开头不能直接发，不摆第一个
        if let head = picked.first, isStarter(head.card.text),
           let whole = picked.firstIndex(where: { !isStarter($0.card.text) && $0.cost < rules.lastResort }) {
            picked.insert(picked.remove(at: whole), at: 0)
        }
        return picked.map(\.card)
    }

    /// 别的入口（截图识别、润色、斜杠指令）出的句子：收拾标点，AI 味重的去掉。顺序不变，至少留一条。
    static func tidy(_ lines: [String], last: String = "", group: String = "general") -> [String] {
        let polished = lines.map(polish).filter { !$0.isEmpty }
        guard let rules, polished.count > 1 else { return polished }
        let scored = polished.map { ($0, smell($0, last: last, group: group)) }
        let good = scored.filter { $0.1 < rules.tooAI }.map(\.0)
        if good.isEmpty, let lightest = scored.min(by: { $0.1 < $1.1 }) { return [lightest.0] }
        return good
    }

    /// 给那些一次要很多字段的大提示词用：把范例写成几行文字贴进去
    static func examplesBlock(relationship: String, romantic: Bool) -> String {
        guard let rules, let shots = rules.shots[groupFor(relationship: relationship, romantic: romantic)] else { return "" }
        let rows = shots.prefix(8).compactMap { shot -> String? in
            guard let dict = (try? JSONSerialization.jsonObject(with: Data(shot.assistant.utf8))) as? [String: Any] else { return nil }
            let said = shot.user.components(separatedBy: "\n").filter { $0.hasPrefix("对方: ") }.map { String($0.dropFirst(4)) }.joined(separator: " / ")
            return "对方：\(said) → " + cards(from: dict["replies"]).prefix(4).map(\.text).joined(separator: " / ")
        }
        return "【回复就照这个长短和口气写，内容不许抄】\n" + rows.joined(separator: "\n") + "\n" + (rules.prompt["style"] ?? "")
    }
}

/// 你俩现在怎样：是什么关系、走到哪一步、凭什么、还差什么、下一步（电脑端 `server/rapport.py` 从聊天里看出来的，不用你选）
struct GoutouRapportPlan: Equatable {
    let step: Int
    let name: String
    /// 出候选用的关系名：刚认识 / 聊得来 / 暧昧 / 同事 / 客户…
    var relation = ""
    /// 认识第 3 天
    var since = ""
    /// 近了 / 淡了，没变化为空
    var trend = ""
    let now: String
    var need = ""
    let next: String
    let avoid: String
    let opener: String
    /// 你手动改过关系
    var isFixed = false

    /// 聊得来 ↑ · 认识第 3 天
    var title: String {
        [name + arrow, since].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 跟在名字后面的几个字；还没看出来就空着
    var badge: String { step == 0 && relation.isEmpty ? "" : name + arrow }

    private var arrow: String { ["近了": " ↑", "淡了": " ↓"][trend] ?? "" }

    static func parse(_ raw: Any?) -> GoutouRapportPlan? {
        guard let dict = raw as? [String: Any], let step = dict["step"] as? Int, let name = dict["name"] as? String, !name.isEmpty else { return nil }
        let text: (String) -> String = { ((dict[$0] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return GoutouRapportPlan(
            step: step, name: name, relation: text("relation"), since: text("since"), trend: text("trend"), now: text("now"),
            need: text("need"), next: text("next"), avoid: text("avoid"), opener: text("opener"), isFixed: (dict["fixed"] as? Bool) ?? false
        )
    }
}
