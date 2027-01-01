import Foundation

/// 用户随口说的一段话拆出来的一条记忆。App 和键盘共用，规则和电脑端 `server/memory_notes.py` 一致。
struct GoutouMemoryNote: Codable, Equatable {
    var content: String
    var isAboutMe: Bool
    /// 与 `VaultMemoryCategory` 的名字一致；空字符串 = 没分类
    var category: String
    var expiresAt: Date?

    init(content: String, isAboutMe: Bool = false, category: String = "", expiresAt: Date? = nil) {
        self.content = content
        self.isAboutMe = isAboutMe
        self.category = category
        self.expiresAt = expiresAt
    }

    static let maxItems = 8
    static let categories = ["事实", "偏好", "关系", "沟通", "事件", "近况", "其他"]

    private static func dayFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    // MARK: 存成一行

    /// 会过期的在末尾带上日期，到期后 `activeLines` 会滤掉
    var storedLine: String {
        guard let expiresAt else { return content }
        return "\(content)〔至\(Self.dayFormatter().string(from: expiresAt))〕"
    }

    static func activeLines(_ lines: [String], now: Date = Date()) -> [String] {
        lines.filter { line in
            guard line.hasSuffix("〕"), let mark = line.range(of: "〔至", options: .backwards),
                  let day = dayFormatter().date(from: String(line[mark.upperBound...].dropLast())) else { return true }
            return day > now
        }
    }

    // MARK: 不用模型时

    /// 去掉「记住」「记一下」这类开头，剩下的原话存成一条
    static func verbatim(_ raw: String) -> GoutouMemoryNote? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["帮我记住", "帮我记一下", "记住", "记一下", "记一条"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ：:，,。\n"))
        guard text.count >= 2 else { return nil }
        // 「我最近很忙」是说自己；「我和他是室友」「我妈血压高」说的是别人
        let mentionsOthers = ["他", "她", "TA", "ta", "我们", "我妈", "我爸", "我和", "我跟", "我对象", "我老板", "我同事"]
            .contains { text.contains($0) }
        return GoutouMemoryNote(content: text, isAboutMe: text.hasPrefix("我") && !mentionsOthers)
    }

    static func isRememberCommand(_ text: String) -> Bool {
        ["记住", "记一下", "帮我记住", "帮我记一下"].contains { text.hasPrefix($0) }
    }

    // MARK: 模型结果

    /// 解析并过滤模型给的 `items`：过期的、重复的、原话里没有依据的都不要
    static func parse(_ raw: Any?, source: String, person: String, now: Date = Date()) -> [GoutouMemoryNote] {
        guard let rows = raw as? [[String: Any]] else { return [] }
        let formatter = dayFormatter()
        var out: [GoutouMemoryNote] = []
        for row in rows {
            let content = String(((row["content"] as? String) ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ，。；"))
                .prefix(48))
            guard content.count >= 2, !out.contains(where: { $0.content == content }),
                  isGrounded(content, source: source, person: person) else { continue }
            let expires = formatter.date(from: ((row["expires"] as? String) ?? "").trimmingCharacters(in: .whitespaces))
            if let expires, expires <= now { continue }
            let category = (row["category"] as? String) ?? ""
            out.append(GoutouMemoryNote(
                content: content,
                isAboutMe: (row["about"] as? String) == "me",
                category: categories.contains(category) ? category : "事实",
                expiresAt: expires
            ))
        }
        return Array(out.prefix(maxItems))
    }

    private static func isGrounded(_ content: String, source: String, person: String) -> Bool {
        var body = content
        if !person.isEmpty { body = body.replacingOccurrences(of: person, with: "") }
        let datePattern = "\\d{4}\\s*[年/-]\\s*\\d{1,2}\\s*[月/-]\\s*\\d{1,2}\\s*[日号]?|\\d{1,2}\\s*月\\s*\\d{1,2}\\s*[日号]?|(?:星期|周)[一二三四五六日天]"
        let undated = body.replacingOccurrences(of: datePattern, with: "", options: .regularExpression)
        let filler = Set("的了是在有和与跟他她它这那个人我你不要会用户对方自己")
        let chars = undated.filter { ($0.isLetter || $0.isNumber) && !filler.contains($0) }
        guard !chars.isEmpty else { return undated != body }
        let known = Set(source)
        return Double(chars.filter { known.contains($0) }.count) / Double(chars.count) >= 0.6
    }

    /// 没连电脑、手机自己配了模型时用
    static func prompt(text: String, person: String, now: Date = Date()) -> (system: String, user: String) {
        let formatter = dayFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let names = ["一", "二", "三", "四", "五", "六", "日"]
        let today = calendar.startOfDay(for: now)
        let offset = (calendar.component(.weekday, from: today) + 5) % 7
        let days = (0..<14).compactMap { i -> String? in
            guard let day = calendar.date(byAdding: .day, value: i - offset, to: today) else { return nil }
            return "\(i < 7 ? "这" : "下")周\(names[i % 7])=\(formatter.string(from: day))"
        }.joined(separator: "；")
        let system = """
        你负责整理记忆。把用户说的一段话拆成几条，一条只说一件事，用词尽量照原话，10~30 字。
        只写用户说过的，不推测、不补充、不评价。口头禅和废话不记。
        相对日期换成具体日期（只写月日）。
        about：说的是对方或两人关系写 them，说的是用户自己写 me。
        category 只能是：\(categories.joined(separator: "、"))。吃喝玩乐的喜好和忌口归「偏好」，别做什么、怎么跟 TA 说话归「沟通」。同一件事别拆成两条。
        expires：会过去的事写失效日期 YYYY-MM-DD（有日期的事写那天的后一天；「最近、这阵子」写 30 天后）；长期有效的写空字符串。每年都有的日子（生日、纪念日）是长期的。
        只输出 JSON：{"items":[{"content":"","about":"them","category":"","expires":""}]}
        """
        let user = "今天 \(formatter.string(from: today))（周\(names[offset])）。\(days)\n对方：\(person.isEmpty ? "（没说名字）" : person)\n用户说：\(text.prefix(600))"
        return (system, user)
    }
}

extension GoutouSovereignBrainClient {
    /// 让电脑把一段大白话拆成几条。`save` = 电脑同时存一份，下一次出候选就能用上。拆不出来返回空数组。
    @available(iOS 15.0, macOS 12.0, *)
    static func parseMemoryNotes(
        config: GoutouConfig,
        text: String,
        person: String,
        save: Bool,
        timeoutSeconds: TimeInterval = 30
    ) async -> [GoutouMemoryNote] {
        guard let dict = await postJSON(
            config: config,
            path: "v1/memory/parse",
            body: ["text": String(text.prefix(600)), "person_name": person, "save": save],
            timeout: timeoutSeconds
        ), (dict["ok"] as? Bool) == true else { return [] }
        return GoutouMemoryNote.parse(dict["items"], source: text, person: person)
    }
}
