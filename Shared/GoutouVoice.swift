import Foundation

/// 说人话：和电脑端 `server/voice.py` 用同一份范例和把关规则（`Shared/Voice/voice.json`，由 `tools/export-voice.py` 导出）。
/// 想改怎么说话，改电脑端那份再导出，这里不写规则。
enum GoutouVoice {

    struct Card: Equatable {
        var tag: String
        var text: String
        /// 模型自己估的「TA 有多想接」，1~5
        var pull: Double?
    }

    struct Rules {
        let prompt: [String: String]
        let shots: [String: [(user: String, assistant: String)]]
        let patterns: [String: NSRegularExpression]
        let quips: [NSRegularExpression]
        let jokingTags: [String]
        let functionChars: Set<Character>
        let stepLean: [Int: [String: Double]]
        let workGroups: Set<String>
        let socialGroups: Set<String>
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
        var lean: [Int: [String: Double]] = [:]
        for (key, value) in (root["step_lean"] as? [String: [String: Double]]) ?? [:] {
            if let step = Int(key) { lean[step] = value }
        }
        return Rules(
            prompt: prompt,
            shots: rawShots.mapValues { rows in rows.compactMap { $0.count == 2 ? (user: $0[0], assistant: $0[1]) : nil } },
            patterns: patterns,
            quips: quips,
            jokingTags: (root["joking_tags"] as? [String]) ?? [],
            functionChars: Set((root["function_chars"] as? String) ?? ""),
            stepLean: lean,
            workGroups: Set((root["work_groups"] as? [String]) ?? []),
            socialGroups: Set((root["social_groups"] as? [String]) ?? []),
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
        let herPast: String
        let askStreak: Int
    }

    static func groupFor(relationship: String, romantic: Bool) -> String {
        if romantic { return "dating" }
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
        var system = [
            line("intro"),
            line(romantic ? "rel_romantic" : "rel_other").replacingOccurrences(of: "{rel}", with: relationship),
            line("style") + (rules.socialGroups.contains(group) ? line("style_social") : ""),
            line("no_fabrication"),
        ]
        system += extras.filter { !$0.isEmpty }
        if !facts.isEmpty { system.append("对方已知事实：" + facts.prefix(8).joined(separator: "；")) }
        system.append(line("output"))
        let recent = messages.suffix(20)
        let iSpokeLast = recent.last?.isMe == true
        let user = [
            "最近微信记录：\n" + recent.map { "\($0.isMe ? "我" : "对方"): \($0.text)" }.joined(separator: "\n"),
            iSpokeLast ? line("i_spoke_last") : "对方最新一句：\(last)",
            taboos.isEmpty ? "" : line("taboo").replacingOccurrences(of: "{taboo}", with: taboos.joined(separator: "；")),
            line("tail"),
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
            lastOther: last,
            herPast: (messages.filter { !$0.isMe && $0.text != last }.map(\.text) + facts).joined(separator: "\n"),
            askStreak: streak
        )
    }

    static func cards(from raw: Any?) -> [Card] {
        ((raw as? [[String: Any]]) ?? []).prefix(10).compactMap { item in
            guard let text = (item["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return Card(tag: (item["tag"] as? String) ?? "", text: text, pull: (item["p"] as? NSNumber)?.doubleValue)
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

    /// 去掉书面标点：逗号变空格或拆成两个气泡。只动标点，不改字。
    static func polish(_ text: String) -> String {
        var bubbles: [String] = []
        for raw in text.components(separatedBy: "||") {
            let parts = pieces(raw, "，,。；;")
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " 。，、；：,.;:")) }
                .filter { !$0.isEmpty }
            guard var line = parts.first else { continue }
            for part in parts.dropFirst() {
                if line.count + part.count <= 11 {
                    line += " " + part
                } else {
                    bubbles.append(line)
                    line = part
                }
            }
            bubbles.append(line)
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
        if sizes.count == 2, let low = sizes.min(), let high = sizes.max(), low >= 5 {
            score += high - low <= 3 ? 3 : 2
        } else if sizes.count >= 3 {
            score += 2
        }
        if rules.quips.contains(where: { matches($0, flat) }) { score += 4 }
        if matches("either_or", flat) { score += 2 }
        if !work && group != "family" && matches("comfort", flat) { score += 4 }
        if matches("bookish", flat) { score += 3 }
        if matches("lecture", flat) { score += 3 }
        if group == "dating" && matches("body_joke", flat) && !matches("body_joke", last) { score += 4 }
        let echo = sharedRun(total, plain(last))
        if echo >= 4 || (echo == 3 && 2 * echo >= total.count) { score += 2 }
        if let modal = rules.patterns["modal"], modal.numberOfMatches(in: flat, range: NSRange(flat.startIndex..., in: flat)) >= 2 { score += 1 }
        return score
    }

    private static func recalls(_ text: String, last: String, herPast: String) -> Bool {
        guard let rules else { return false }
        let past = Set(herPast), now = Set(plain(last))
        return Set(plain(text).filter { past.contains($0) && !now.contains($0) && !rules.functionChars.contains($0) }).count >= 2
    }

    /// TA 有多不想接这句：越大越靠后
    static func pullCost(_ card: Card, last: String, group: String, herPast: String = "") -> Double {
        guard let rules else { return 0 }
        var cost = matches("hurt", last) && rules.jokingTags.contains(where: { card.tag.contains($0) }) ? 2.0 : 0.0
        guard rules.socialGroups.contains(group) else { return cost }
        let flat = card.text.replacingOccurrences(of: "||", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        cost += (5.0 - min(5, max(1, card.pull ?? 3.5))) * 0.9
        if recalls(flat, last: last, herPast: herPast) {
            cost += plain(flat).count <= 8 || matches("question", flat) ? -1.2 : 0.8
        }
        if matches("brush_off", last.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if matches("question", flat) && card.tag != "收" && card.tag != "逗" { cost += 2.0 }
        } else if matches("dead_end", flat) {
            cost += 2.5
        } else if card.tag == "问" && matches("survey", flat) && !matches("care", last) {
            cost += 1.0
        }
        return cost
    }

    /// 从多写的候选里挑：先像人，再看 TA 想不想接，最后长短和动作错开。不够 3 条就少给，不拿 AI 腔凑数。
    static func choose(
        _ cards: [Card], last: String, group: String, limit: Int = 3, herPast: String = "", step: Int = 0, askStreak: Int = 0
    ) -> [Card] {
        guard let rules else { return Array(cards.prefix(limit)) }
        struct Entry { let card: Card; let smell: Int; let cost: Double; let size: Int }
        let pool = cards.enumerated().map { index, card -> Entry in
            let bad = smell(card.text, last: last, group: group)
            var cost = Double(bad) + pullCost(card, last: last, group: group, herPast: herPast) + 0.05 * Double(index)
            if group == "dating" {
                cost += rules.stepLean[step]?[card.tag] ?? 0
                if askStreak >= 2 && card.tag == "问" { cost += 1.5 }
            }
            return Entry(card: card, smell: bad, cost: cost, size: plain(card.text).count)
        }
        var rest = pool.filter { $0.smell < rules.tooAI }
        if rest.isEmpty, let lightest = pool.min(by: { $0.smell < $1.smell }) { rest = [lightest] }
        var picked: [Entry] = []
        while !rest.isEmpty && picked.count < limit {
            let weight: (Entry) -> Double = { e in
                e.cost + (picked.contains { $0.card.tag == e.card.tag } ? 0.8 : 0) + (picked.contains { $0.size == e.size } ? 0.3 : 0)
            }
            guard let best = rest.indices.min(by: { weight(rest[$0]) < weight(rest[$1]) }) else { break }
            picked.append(rest.remove(at: best))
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
            guard let dict = (try? JSONSerialization.jsonObject(with: Data(shot.assistant.utf8))) as? [String: Any],
                  let said = shot.user.components(separatedBy: "对方最新一句：").last else { return nil }
            return "对方：\(said) → " + cards(from: dict["replies"]).prefix(4).map(\.text).joined(separator: " / ")
        }
        return "【回复就照这个长短和口气写，内容不许抄】\n" + rows.joined(separator: "\n") + "\n" + (rules.prompt["style"] ?? "")
    }
}

/// 你俩现在怎样：走到哪一步、下一步、先别做什么（电脑端 `server/rapport.py` 算好发过来）
struct GoutouRapportPlan: Equatable {
    let step: Int
    let name: String
    let now: String
    let next: String
    let avoid: String
    let opener: String

    /// 1~5 步；6 = 已经在一起；0 = 对方明确拒绝，到此为止
    var title: String {
        (1...5).contains(step) ? "第 \(step) 步 · \(name)" : name
    }

    static func parse(_ raw: Any?) -> GoutouRapportPlan? {
        guard let dict = raw as? [String: Any], let step = dict["step"] as? Int, let name = dict["name"] as? String, !name.isEmpty else { return nil }
        let text: (String) -> String = { ((dict[$0] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return GoutouRapportPlan(step: step, name: name, now: text("now"), next: text("next"), avoid: text("avoid"), opener: text("opener"))
    }
}
