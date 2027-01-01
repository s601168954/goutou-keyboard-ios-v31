import Foundation

/// 军师返回给面板的东西。
struct GoutouResult: Equatable {
    /// relationship 的第一句，≤20 字。
    let headline: String
    /// 2～3 条可直接发送的话术。
    let replies: [String]
}

enum GoutouAIError: Error, Equatable {
    case notConfigured
    case badURL
    case timeout
    case network(String)
    case http(Int, String)
    case empty
    /// 返回的内容不是约定 JSON；带上开头一小段，方便定位到底是什么
    case badJSON(String)
    /// 只回了思考（reasoning），没有正文；参数表示是不是被 max_tokens 截断了
    case reasoningOnly(Bool)
    /// 正文被截断（max_tokens 用完），拿不到完整 JSON
    case truncated

    var message: String {
        switch self {
        case .notConfigured:
            return "还没配置 AI 接口"
        case .badURL:
            return "Base URL 不合法，要带 https:// 那种完整地址"
        case .timeout:
            return "请求超时（\(Int(GoutouAIClient.timeout)) 秒）"
        case .network(let detail):
            return "网络请求失败：\(detail)"
        case .http(let code, let detail):
            return "接口返回 HTTP \(code)\(detail.isEmpty ? "" : "：\(detail)")"
        case .empty:
            return "接口返回的是空内容"
        case .badJSON(let snippet):
            return snippet.isEmpty
                ? "接口返回的不是约定格式的 JSON"
                : "接口返回的不是约定格式的 JSON（开头是：\(snippet)）"
        case .reasoningOnly(let truncated):
            return truncated
                ? "模型把 token 都花在思考上了，正文被截断。把 Model 换成非推理的（例如 deepseek-reasoner → deepseek-chat），或把上下文缩短再试"
                : "模型只返回了思考内容、没有正文。把 Model 换成非推理的（例如 deepseek-reasoner → deepseek-chat）再试"
        case .truncated:
            return "模型输出被截断（token 用完了），没能给完整的 JSON。把上下文缩短、或换输出更短的模型再试"
        }
    }
}

/// OpenAI 兼容 `chat/completions` 的最小客户端。
///
/// 纯 Foundation，不碰 UIKit —— 这样 CI 上 `swiftc` 能直接把它编进冒烟测试，
/// 连请求体长什么样都能在 macOS 上验，不用真机、不用模拟器。
enum GoutouAIClient {

    static let timeout: TimeInterval = 60
    static let temperature = 0.6
    /// 与 Android 面板一致：推理模型会把思考也算进这个预算，给小了可能只剩思考没有正文。
    /// 提到 8192：推理模型的思考很容易吃掉几千 token，留给正文的余量要够。
    static let maxTokens = 8192

    /// v5.0.9：零依赖外发脱敏钩子（由主 App / 键盘入口绑定到 `GoutouPrivacyVault`，保持纯 Foundation 可独立 `swiftc` 编译）。
    static var outboundPrivacyMasker: (([String]) -> (masked: [String], unmask: (String) -> String))? = nil

    /// v5.0.9：复用 HTTP/2 连接池，消除每次键盘直连 200-450ms 的冷 TLS 握手耗时。
    private static let sharedAPISession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 5
        cfg.waitsForConnectivity = false
        cfg.allowsCellularAccess = true
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    private static func maskOutboundPrompts(_ systemPrompt: String, _ userMessage: String) -> (system: String, user: String, unmask: (String) -> String) {
        guard let masker = outboundPrivacyMasker else {
            return (systemPrompt, userMessage, { $0 })
        }
        let res = masker([systemPrompt, userMessage])
        guard res.masked.count == 2 else {
            return (systemPrompt, userMessage, res.unmask)
        }
        return (res.masked[0], res.masked[1], res.unmask)
    }

    private static func unmaskJSONObject(_ value: Any, unmask: (String) -> String) -> Any {
        if let s = value as? String {
            return unmask(s)
        }
        if let arr = value as? [Any] {
            return arr.map { unmaskJSONObject($0, unmask: unmask) }
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                out[k] = unmaskJSONObject(v, unmask: unmask)
            }
            return out
        }
        return value
    }

    private static func unmaskJSONData(_ data: Data?, unmask: (String) -> String) -> Data? {
        guard outboundPrivacyMasker != nil,
              let data, !data.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return data
        }
        let unmasked = unmaskJSONObject(obj, unmask: unmask)
        return (try? JSONSerialization.data(withJSONObject: unmasked)) ?? data
    }

    // MARK: - 请求

    static func buildURLRequest(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        temperature overrideTemperature: Double? = nil,
        stream: Bool = false,
        maxTokens overrideMaxTokens: Int? = nil,
        shots: [(user: String, assistant: String)] = []
    ) throws -> URLRequest {
        guard config.isReady else { throw GoutouAIError.notConfigured }
        guard let url = config.chatCompletionsURL else { throw GoutouAIError.badURL }
        let scheme = url.scheme?.lowercased()
        guard scheme == "https" || scheme == "http" else { throw GoutouAIError.badURL }

        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for shot in shots {
            messages.append(["role": "user", "content": shot.user])
            messages.append(["role": "assistant", "content": shot.assistant])
        }
        messages.append(["role": "user", "content": userMessage])
        var body: [String: Any] = [
            "model": config.model.trimmed,
            "messages": messages,
            "temperature": overrideTemperature ?? temperature,
            "max_tokens": overrideMaxTokens ?? maxTokens,
            "stream": stream,
        ]
        config.applyReasoningParameters(to: &body)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(stream ? "text/event-stream, application/json" : "application/json", forHTTPHeaderField: "Accept")
        if !config.apiKey.trimmed.isEmpty {
            request.setValue("Bearer \(config.apiKey.trimmed)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - 响应

    static func parseResponse(data: Data) throws -> GoutouResult {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw GoutouAIError.badJSON(snippet(String(data: data, encoding: .utf8) ?? ""))
        }
        if let error = root["error"] as? [String: Any] {
            let detail = (error["message"] as? String) ?? (error["code"] as? String) ?? ""
            throw GoutouAIError.http(0, detail)
        }
        guard let choices = root["choices"] as? [[String: Any]], let first = choices.first else {
            throw GoutouAIError.empty
        }
        guard let message = first["message"] as? [String: Any] else { throw GoutouAIError.empty }
        let truncated = (first["finish_reason"] as? String) == "length"

        // content 可能是字符串，也可能是 [{"type":"text","text":"…"}] 这种分片
        let text = stripThinking(extractText(from: message)).trimmed
        // 推理模型（deepseek-reasoner 这类）会把过程写在 reasoning_content 里
        let reasoning = stripThinking(
            (message["reasoning_content"] as? String) ?? (message["reasoning"] as? String) ?? ""
        ).trimmed

        // 正文优先；正文捞不出来时，退一步从思考里捞（有些推理模型会把结论也写在思考里）
        if let result = buildResult(fromText: text) { return result }
        if !reasoning.isEmpty, let result = buildResult(fromText: reasoning) { return result }

        if !reasoning.isEmpty { throw GoutouAIError.reasoningOnly(truncated) }
        if text.isEmpty { throw GoutouAIError.empty }
        throw truncated ? GoutouAIError.truncated : GoutouAIError.badJSON(snippet(text))
    }

    /// 从一段文本里组装结果；返回 nil 表示这段文本里没有能用的字段（调用方再决定报什么错）。
    static func buildResult(fromText text: String) -> GoutouResult? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return nil }
        // 严格 JSON 读不出来时，退到「按字段切片」的宽松解析：
        // 未转义引号、字符串里混进裸换行、甚至被截断的 JSON，它都能把认得的字段捞出来。
        guard let payload = decodePayload(trimmed) ?? lenientFields(in: trimmed) else { return nil }

        let unwrapped = unwrapPayload(payload)
        let relationship = firstString(
            in: unwrapped,
            keys: ["relationship", "关系", "关系分析", "关系与氛围", "headline", "判断", "总结"]
        ) ?? ""
        let replies = normalizedReplies(from: unwrapped)

        let headline = GoutouPrompt.headline(fromRelationship: relationship)
        guard !headline.isEmpty || !replies.isEmpty else { return nil }
        return GoutouResult(headline: headline, replies: Array(replies.prefix(GoutouPrompt.maxReplies)))
    }

    // MARK: - 宽容解析

    /// `content` 取字符串；数组形式（OpenAI 新格式）把 text 片段拼起来。
    static func extractText(from message: [String: Any]) -> String {
        if let text = message["content"] as? String { return text }
        if let parts = message["content"] as? [[String: Any]] {
            return parts.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }

    /// 去掉 ` thinking…<｜end▁of▁thinking｜>`、`<thinking>`、`【思考】…` 这类推理片段。
    static func stripThinking(_ text: String) -> String {
        var result = text
        let pairs = [
            ("thinking", "thinking"),
            ("think", "think"),
            ("reasoning", "reasoning"),
        ]
        for (open, close) in pairs {
            while let start = result.range(of: "<\(open)>"), let end = result.range(of: "</\(close)>", range: start.upperBound..<result.endIndex) {
                result.removeSubrange(start.lowerBound..<end.upperBound)
            }
        }
        return result
    }

    /// 从模型返回里挖出那个约定 JSON。故意做得很宽：
    /// 直接就是 JSON / 包在代码围栏里 / 前后有废话 / 尾逗号 / 外面又套了一层。
    static func decodePayload(_ text: String) -> [String: Any]? {
        if let object = jsonObject(text) { return object }

        let unfenced = stripCodeFence(text)
        if unfenced != text, let object = jsonObject(unfenced) { return object }

        for candidate in jsonCandidates(in: unfenced) {
            if let object = jsonObject(candidate) { return object }
            let repaired = repairTrailingCommas(candidate)
            if repaired != candidate, let object = jsonObject(repaired) { return object }
        }
        return nil
    }

    static func jsonObject(_ text: String) -> [String: Any]? {
        let trimmed = text.trimmed
        guard trimmed.hasPrefix("{") else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) as? [String: Any]
    }

    /// 抠出正文里每一个「括号配平」的 JSON 对象（按出现顺序）。
    static func jsonCandidates(in text: String, limit: Int = 3) -> [String] {
        var results: [String] = []
        let characters = Array(text)
        var start: Int?
        var depth = 0
        var inString = false
        var escaped = false

        for (index, character) in characters.enumerated() {
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }
            switch character {
            case "\"":
                if depth > 0 { inString = true }
            case "{":
                if depth == 0 { start = index }
                depth += 1
            case "}":
                guard depth > 0 else { continue }
                depth -= 1
                if depth == 0, let begin = start {
                    results.append(String(characters[begin...index]))
                    if results.count >= limit { return results }
                    start = nil
                }
            default:
                break
            }
        }
        return results
    }

    // MARK: - 按字段切片（对付未转义引号 / 裸换行 / 被截断的 JSON）

    static let lenientStringKeys = ["meaning", "relationship", "reason", "headline", "summary", "判断", "关系", "总结", "理由"]
    static let lenientListKeys = ["replies", "reply", "回复", "话术", "候选"]

    /// 严格 JSON 之外的最后一道网：按已知字段名找「键 → 值」的区间，各取各的。
    /// 值里有没转义的引号、有裸换行、甚至对象被截断，都还能把认得的字段捞出来。
    static func lenientFields(in text: String) -> [String: Any]? {
        struct Anchor {
            let key: String
            let keyStart: String.Index
            let valueStart: String.Index
        }
        var anchors: [Anchor] = []

        for key in lenientStringKeys + lenientListKeys {
            var searchStart = text.startIndex
            while let keyRange = text.range(of: "\"\(key)\"", range: searchStart..<text.endIndex) {
                var cursor = keyRange.upperBound
                while cursor < text.endIndex, text[cursor].isWhitespace { cursor = text.index(after: cursor) }
                guard cursor < text.endIndex, text[cursor] == ":" else {
                    searchStart = keyRange.upperBound
                    continue
                }
                cursor = text.index(after: cursor)
                while cursor < text.endIndex, text[cursor].isWhitespace { cursor = text.index(after: cursor) }
                anchors.append(Anchor(key: key, keyStart: keyRange.lowerBound, valueStart: cursor))
                break
            }
        }
        guard !anchors.isEmpty else { return nil }
        anchors.sort { $0.valueStart < $1.valueStart }

        var payload: [String: Any] = [:]
        for (index, anchor) in anchors.enumerated() {
            // 这一段值一直取到下一个字段名开始之前，所以值里多几个引号也不会串
            let end = index + 1 < anchors.count ? anchors[index + 1].keyStart : text.endIndex
            if anchor.valueStart < end, let value = lenientValue(for: anchor.key, slice: text[anchor.valueStart..<end]) {
                payload[normalizedFieldKey(anchor.key)] = value
            }
        }
        return payload.isEmpty ? nil : payload
    }

    static func normalizedFieldKey(_ key: String) -> String {
        switch key {
        case "回复", "话术", "候选", "reply": return "replies"
        case "关系", "关系分析", "判断", "总结": return "relationship"
        case "理由", "summary": return "reason"
        default: return key
        }
    }

    static func lenientValue(for key: String, slice: Substring) -> Any? {
        let text = String(slice)
        if lenientListKeys.contains(key) {
            let items = quotedStrings(in: text)
            return items.isEmpty ? nil : items
        }
        guard let open = text.firstIndex(of: "\"") else { return nil }
        var body = String(text[text.index(after: open)...])
        if let close = body.lastIndex(of: "\"") {
            body = String(body[body.startIndex..<close])
        } else {
            // 截断了，没有收尾引号：把尾巴上的 , } 和空白去掉
            body = body.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t\r,}"))
        }
        let value = unescape(body).trimmed
        return value.isEmpty ? nil : value
    }

    /// 按引号切字符串；`\"` 不算切断；最后一段没有收尾引号（被截断）也留下。
    static func quotedStrings(in text: String) -> [String] {
        var results: [String] = []
        var current = ""
        var inside = false
        var escaped = false
        for character in text {
            guard inside else {
                if character == "\"" {
                    inside = true
                    current = ""
                }
                continue
            }
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                current.append(character)
                escaped = true
            } else if character == "\"" {
                let value = unescape(current).trimmed
                if !value.isEmpty { results.append(value) }
                current = ""
                inside = false
            } else {
                current.append(character)
            }
        }
        if inside {
            let value = unescape(current).trimmed
            if !value.isEmpty { results.append(value) }
        }
        return results
    }

    static func unescape(_ text: String) -> String {
        var result = ""
        var iterator = text.makeIterator()
        while let character = iterator.next() {
            guard character == "\\" else {
                result.append(character)
                continue
            }
            guard let next = iterator.next() else { break }
            switch next {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "r": result.append("\r")
            case "u":
                var digits = ""
                for _ in 0..<4 {
                    guard let digit = iterator.next() else { break }
                    digits.append(digit)
                }
                if let code = UInt32(digits, radix: 16), let scalar = Unicode.Scalar(code) {
                    result.append(Character(scalar))
                }
            default:
                result.append(next)
            }
        }
        return result
    }

    /// 只补最常见的坏 JSON：对象/数组尾部的多余逗号。
    static func repairTrailingCommas(_ text: String) -> String {
        var result = ""
        let characters = Array(text)
        var inString = false
        var escaped = false

        for (index, character) in characters.enumerated() {
            if inString {
                result.append(character)
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }
            if character == "\"" {
                inString = true
                result.append(character)
                continue
            }
            if character == "," {
                let rest = characters[(index + 1)...]
                let nextMeaningful = rest.first { !$0.isWhitespace }
                if nextMeaningful == "}" || nextMeaningful == "]" {
                    continue    // 丢掉尾逗号
                }
            }
            result.append(character)
        }
        return result
    }

    /// 有些中转会把结果再包一层：`{"data": {...}}` / `{"result": {...}}`。
    static func unwrapPayload(_ payload: [String: Any]) -> [String: Any] {
        let wrappers = ["data", "result", "output", "answer", "json"]
        for key in wrappers {
            if let nested = payload[key] as? [String: Any],
               nested["relationship"] != nil || nested["replies"] != nil || nested["关系"] != nil {
                return nested
            }
        }
        return payload
    }

    static func firstString(in payload: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = payload[key] as? String, !value.trimmed.isEmpty { return value }
            if let value = payload[key] as? [String], let first = value.first { return first }
        }
        return nil
    }

    /// `replies` 可能是数组、数组里套对象、也可能是换行分隔的一整段。
    static func normalizedReplies(from payload: [String: Any]) -> [String] {
        let keys = ["replies", "reply", "回复", "话术", "候选", "suggestions", "responses"]
        for key in keys {
            guard let value = payload[key] else { continue }
            if let text = value as? String {
                return text
                    .split(whereSeparator: { $0 == "\n" || $0 == "；" })
                    .map { String($0).trimmed }
                    .filter { !$0.isEmpty }
            }
            if let items = value as? [Any] {
                return items.compactMap { item -> String? in
                    if let text = item as? String { return text.trimmed }
                    if let dict = item as? [String: Any] {
                        return firstString(in: dict, keys: ["text", "content", "reply", "回复", "话术"])?.trimmed
                    }
                    return nil
                }.filter { !$0.isEmpty }
            }
        }
        return []
    }

    /// 错误信息里带一小段原文（换行压平、最多 40 字）。
    static func snippet(_ text: String, limit: Int = 40) -> String {
        let flattened = text.trimmed.replacingOccurrences(of: "\n", with: " ")
        return String(flattened.prefix(limit))
    }

    static func stripCodeFence(_ text: String) -> String {
        var result = text.trimmed
        if result.hasPrefix("```") {
            if let firstBreak = result.firstIndex(of: "\n") {
                result = String(result[result.index(after: firstBreak)...])
            }
            if let fence = result.range(of: "```", options: .backwards) {
                result = String(result[result.startIndex..<fence.lowerBound])
            }
            result = result.trimmed
        }
        return result
    }

    // MARK: - 识别聊天：宽容拆字段（严格归一化在 RecognizedChatResult 里）

    /// 聊天分析的字段名；其余是兼容旧返回格式的容错。
    static let analysisKeys = ["analysis", "分析", "聊天分析", "分析结果", "relationship", "关系", "总结", "summary", "meaning"]
    /// 阶段 10：对方语气 / 态度 / 意图的字段名。
    static let toneKeys = ["tone", "attitude", "intent", "语气", "态度", "意图", "对方状态", "状态", "mood"]
    /// 键盘面板里一份分析的展示上限（和单条消息一样是 2000 字），超了截断加省略号。
    static let maxAnalysisLength = 2000

    /// 模型返回里「已经认出来、但还没校验」的字段。
    /// 归一化（恰好 3 条回复、非空、去重、长度上限）在 `RecognizedChatResult` 里做。
    struct RecognizedChatFields: Equatable {
        var analysis: String?
        var tone: String?
        var replies: [String]
    }

    /// 从响应里宽容地拆字段。
    ///
    /// 和 `parseResponse` 共用同一套宽容工具（代码围栏、字段切片、思考片段剥离）；
    /// 认得出 JSON 就按字段名取，认不出就把正文整段当分析——严格校验交给模型层。
    static func parseRecognizedChatFields(data: Data) throws -> RecognizedChatFields {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw GoutouAIError.badJSON(snippet(String(data: data, encoding: .utf8) ?? ""))
        }
        if let error = root["error"] as? [String: Any] {
            let detail = (error["message"] as? String) ?? (error["code"] as? String) ?? ""
            throw GoutouAIError.http(0, detail)
        }
        guard let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else { throw GoutouAIError.empty }
        let truncated = (first["finish_reason"] as? String) == "length"

        let text = stripThinking(extractText(from: message)).trimmed
        let reasoning = stripThinking(
            (message["reasoning_content"] as? String) ?? (message["reasoning"] as? String) ?? ""
        ).trimmed

        if let fields = recognizedChatFields(in: text) { return fields }
        if !reasoning.isEmpty, let fields = recognizedChatFields(in: reasoning) { return fields }
        if !reasoning.isEmpty { throw GoutouAIError.reasoningOnly(truncated) }
        if truncated { throw GoutouAIError.truncated }
        throw GoutouAIError.empty
    }

    /// 一段正文里能不能拆出字段；空正文返回 nil。不是 JSON 时把整段当分析。
    static func recognizedChatFields(in text: String) -> RecognizedChatFields? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return nil }
        guard let payload = decodePayload(trimmed) ?? lenientFields(in: trimmed) else {
            let prose = stripCodeFence(trimmed).trimmed
            // 模型没给 JSON、直接写了一段话：当分析收下，缺 tone / 三条回复由模型层拦。
            return prose.isEmpty ? nil : RecognizedChatFields(analysis: prose, tone: nil, replies: [])
        }
        let unwrapped = unwrapPayload(payload)
        return RecognizedChatFields(
            analysis: firstString(in: unwrapped, keys: analysisKeys),
            tone: firstString(in: unwrapped, keys: toneKeys),
            replies: normalizedReplies(from: unwrapped)
        )
    }

    // MARK: - 发送（60 秒超时，可取消）

    @discardableResult
    static func analyze(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        completion: @escaping (Result<GoutouResult, GoutouAIError>) -> Void
    ) -> URLSessionTask? {
        return send(
            config: config,
            systemPrompt: systemPrompt,
            userMessage: userMessage,
            parse: { try parseResponse(data: $0) },
            unmaskResult: { res, unmask in
                GoutouResult(headline: unmask(res.headline), replies: res.replies.map(unmask))
            },
            completion: completion
        )
    }

    /// 阶段 9 / 10：识别聊天分析。复用与 `analyze` 完全相同的请求组装、超时、取消与 HTTP 错误处理，
    /// 只是把返回解析成结构化字段（严格校验由 `RecognizedChatResult` 负责）。
    @discardableResult
    static func analyzeChat(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        completion: @escaping (Result<RecognizedChatFields, GoutouAIError>) -> Void
    ) -> URLSessionTask? {
        return send(
            config: config,
            systemPrompt: systemPrompt,
            userMessage: userMessage,
            parse: { try parseRecognizedChatFields(data: $0) },
            unmaskResult: { fields, unmask in
                RecognizedChatFields(
                    analysis: fields.analysis.map(unmask),
                    tone: fields.tone.map(unmask),
                    replies: fields.replies.map(unmask)
                )
            },
            completion: completion
        )
    }

    /// 两个入口共用的网络骨架（v5.0.9：复用 HTTP/2 连接池 + 统一外发隐私脱敏/回包还原 + 1 次 502/503/504 瞬断重试）。
    private static func send<T>(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        parse: @escaping (Data) throws -> T,
        unmaskResult: @escaping (T, (String) -> String) -> T,
        retryTransient: Bool = true,
        existingUnmask: ((String) -> String)? = nil,
        completion: @escaping (Result<T, GoutouAIError>) -> Void
    ) -> URLSessionTask? {
        let maskedSystem: String
        let maskedUser: String
        let unmask: (String) -> String
        if let existingUnmask {
            maskedSystem = systemPrompt
            maskedUser = userMessage
            unmask = existingUnmask
        } else {
            let masked = maskOutboundPrompts(systemPrompt, userMessage)
            maskedSystem = masked.system
            maskedUser = masked.user
            unmask = masked.unmask
        }

        let request: URLRequest
        do {
            request = try buildURLRequest(config: config, systemPrompt: maskedSystem, userMessage: maskedUser)
        } catch let error as GoutouAIError {
            completion(.failure(error))
            return nil
        } catch {
            completion(.failure(.badURL))
            return nil
        }

        let task = sharedAPISession.dataTask(with: request) { data, response, error in
            if let error = error as NSError? {
                if error.domain == NSURLErrorDomain, error.code == NSURLErrorTimedOut {
                    completion(.failure(.timeout))
                } else if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled {
                    completion(.failure(.network("已取消")))
                } else {
                    completion(.failure(.network(error.localizedDescription)))
                }
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(.network("没有收到响应")))
                return
            }
            let body = data ?? Data()
            guard (200...299).contains(http.statusCode) else {
                // v4.0.16：如果自定义思考强度参数触发 HTTP 400（部分老中转站/模型不支持），自动回退不带思考参数重试一次！
                if http.statusCode == 400 && config.reasoningEffort != .auto {
                    var fallbackConfig = config
                    fallbackConfig.reasoningEffort = .auto
                    _ = send(
                        config: fallbackConfig,
                        systemPrompt: maskedSystem,
                        userMessage: maskedUser,
                        parse: parse,
                        unmaskResult: unmaskResult,
                        retryTransient: retryTransient,
                        existingUnmask: unmask,
                        completion: completion
                    )
                    return
                }
                if retryTransient && (http.statusCode == 502 || http.statusCode == 503 || http.statusCode == 504) {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.35) {
                        _ = send(
                            config: config,
                            systemPrompt: maskedSystem,
                            userMessage: maskedUser,
                            parse: parse,
                            unmaskResult: unmaskResult,
                            retryTransient: false,
                            existingUnmask: unmask,
                            completion: completion
                        )
                    }
                    return
                }
                let detail = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
                let errorObject = detail?["error"] as? [String: Any]
                let message = (errorObject?["message"] as? String) ?? ""
                completion(.failure(.http(http.statusCode, message)))
                return
            }
            do {
                let parsed = try parse(body)
                completion(.success(unmaskResult(parsed, unmask)))
            } catch let error as GoutouAIError {
                completion(.failure(error))
            } catch {
                completion(.failure(.badJSON("")))
            }
        }
        task.resume()
        return task
    }

    /// v4.0.16 / v5.0.9：给键盘直接消费原始 OpenAI JSON 的入口（快捷下一句 / 对抗模拟 / AI 深度操盘）复用：
    /// 复用 HTTP/2 连接池 + 全程外发隐私脱敏与回包还原 + HTTP 400 思考参数降级 + 1 次 502/503/504 瞬断重试！
    @discardableResult
    static func performRaw(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        temperature overrideTemperature: Double? = nil,
        shots: [(user: String, assistant: String)] = [],
        timeoutSeconds: TimeInterval = 35,
        retryTransient: Bool = true,
        existingUnmask: ((String) -> String)? = nil,
        completion: @escaping (Data?, URLResponse?, Error?) -> Void
    ) -> URLSessionTask? {
        let maskedSystem: String
        let maskedUser: String
        let unmask: (String) -> String
        if let existingUnmask {
            maskedSystem = systemPrompt
            maskedUser = userMessage
            unmask = existingUnmask
        } else {
            let masked = maskOutboundPrompts(systemPrompt, userMessage)
            maskedSystem = masked.system
            maskedUser = masked.user
            unmask = masked.unmask
        }

        guard var request = try? buildURLRequest(
            config: config,
            systemPrompt: maskedSystem,
            userMessage: maskedUser,
            temperature: overrideTemperature,
            shots: shots
        ) else {
            completion(nil, nil, GoutouAIError.badURL)
            return nil
        }
        request.timeoutInterval = timeoutSeconds
        let task = sharedAPISession.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 400, config.reasoningEffort != .auto {
                    let errText = String(data: data ?? Data(), encoding: .utf8)?.lowercased() ?? ""
                    var fallback = config
                    fallback.reasoningEffort = (config.reasoningEffort == .none && errText.contains("none")) ? .low : .auto
                    _ = performRaw(
                        config: fallback,
                        systemPrompt: maskedSystem,
                        userMessage: maskedUser,
                        temperature: overrideTemperature,
                        shots: shots,
                        timeoutSeconds: timeoutSeconds,
                        retryTransient: retryTransient,
                        existingUnmask: unmask,
                        completion: completion
                    )
                    return
                }
                if retryTransient && (http.statusCode == 502 || http.statusCode == 503 || http.statusCode == 504) {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.35) {
                        _ = performRaw(
                            config: config,
                            systemPrompt: maskedSystem,
                            userMessage: maskedUser,
                            temperature: overrideTemperature,
                            shots: shots,
                            timeoutSeconds: timeoutSeconds,
                            retryTransient: false,
                            existingUnmask: unmask,
                            completion: completion
                        )
                    }
                    return
                }
            }
            completion(unmaskJSONData(data, unmask: unmask), response, error)
        }
        task.resume()
        return task
    }
}

// MARK: - v5.0.2 键盘直连真 SSE 流式候选引擎（纯 Foundation、字节级 UTF-8 重组、行协议守卫、有界重试与全子任务取消）

enum GoutouStreamLifecycleState: String, Codable, Equatable {
    case idle
    case waiting
    case receiving
    case usable
    case finished
    case held
    case cancelled
    case failed
}

enum GoutouDirectProtocolRoute: String, Codable, Equatable {
    case candidateStream
    case fullAnalysis
}

/// 路由判决（G08-11 / G08-12）：
/// - 首次含新增对方核实证据且需更新关系分值时走单次完整 JSON 分析；
/// - 已有上下文的换批、润色、微调直接走键盘 SSE 候选行协议（0 分值写入、0 自动学习）。
enum GoutouRequestProtocolRouter {
    static func choose(
        newVerifiedIncoming: Bool,
        updateRelationship: Bool,
        sseEnabled: Bool
    ) -> GoutouDirectProtocolRoute {
        if newVerifiedIncoming && updateRelationship {
            return .fullAnalysis
        }
        return sseEnabled ? .candidateStream : .candidateStream
    }
}

/// 可取消复合句柄：取消时同步取消当前与任何递归回退子任务（G08-09）。
final class GoutouCancellableHandle {
    private let lock = NSLock()
    private var cancelled = false
    private var cancelClosures: [() -> Void] = []

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func register(_ onCancel: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            onCancel()
            return
        }
        cancelClosures.append(onCancel)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let list = cancelClosures
        cancelClosures.removeAll()
        lock.unlock()
        for fn in list { fn() }
    }
}

/// 严格遵循 WHATWG SSE 标准与 Gemini 候选行协议的增量解析器（支持任意单字节切分 UTF-8 表情！G08-01..07）。
final class GoutouCandidateSSEParser {

    static let maxStreamBufferBytes = 64 * 1024
    static let maxLogicalLineBytes = 4 * 1024

    private static let forbiddenOutputPrefixes = [
        "WHISPER:", "PRIVATE:", "DEBUG:", "THOUGHT:", "REASONING:", "SYSTEM:"
    ]
    private static let therapistForbiddenPhrases = [
        "对齐预期", "尊重你的边界", "之前没把话说清楚", "商量双方方便的时间", "我理解你的感受"
    ]

    private var rawByteBuffer = Data()
    private var sseDataLines: [String] = []
    private var contentBuffer = ""
    private var inThinkBlock = false
    private var seenProtocolViolation = false
    private var seenReplyNone = false
    private var seenDoneMarker = false

    private(set) var state: GoutouStreamLifecycleState = .waiting
    private(set) var candidates: [String] = []
    private(set) var sawReasoningOnly = false
    private(set) var totalBytesBuffered = 0

    /// 喂入任意字节块（包括 1 byte 拆开的 UTF-8 4 字节表情），返回本次新闭合并通过审核的完整候选列表。
    @discardableResult
    func feedSSEBytes(_ chunk: Data) -> [String] {
        guard !isTerminal else { return [] }
        if state == .waiting { state = .receiving }

        rawByteBuffer.append(chunk)
        totalBytesBuffered += chunk.count
        if rawByteBuffer.count > Self.maxStreamBufferBytes {
            // 超 64 KiB 缓冲硬帽：直接丢弃未验证部分并停流
            rawByteBuffer.removeAll(keepingCapacity: false)
            return []
        }

        var newlyEmitted: [String] = []
        // 按 SSE 规范拆分行（支持 \r\n、\n、\r）
        while let (lineBytes, consumedCount) = extractNextRawLine(from: rawByteBuffer) {
            rawByteBuffer.removeFirst(consumedCount)
            guard lineBytes.count <= Self.maxLogicalLineBytes,
                  let line = String(data: lineBytes, encoding: .utf8) else {
                continue
            }
            let emitted = processSSELine(line)
            newlyEmitted.append(contentsOf: emitted)
            if isTerminal { break }
        }
        return newlyEmitted
    }

    /// 也可直接喂入非流式完整正文（回退 `stream: false` 或 HTTP 200 JSON 就地解析时复用同一行协议守卫！G08-04）。
    @discardableResult
    func feedPlainContentText(_ fullText: String, treatAsComplete: Bool = true) -> [String] {
        guard !isTerminal else { return [] }
        if state == .waiting { state = .receiving }
        var text = fullText
        if treatAsComplete && !text.hasSuffix("\n") {
            text.append("\n")
        }
        let emitted = appendVisibleContent(text)
        if treatAsComplete && !isTerminal {
            finishStream(cleanEOF: true)
        }
        return emitted
    }

    /// 结束流：
    /// - 异常断流（`cleanEOF == false`）的未闭合尾部残句一律丢弃（绝不渲染半句！G08-02 / G08-03）；
    /// - 正常干净闭合（`cleanEOF == true`，如收到 `[DONE]` 或 HTTP EOF）时，若模型最后一句 `REPLY:` 忘记带尾换行且不在思考块内，正常落盘不丢句；
    /// - 若出现协议违规 / 私话外漏 / `REPLY_NONE`，终态为 `.held` 且清空候选（G08-06 / G08-07）。
    @discardableResult
    func finishStream(cleanEOF: Bool) -> [String] {
        guard !isTerminal else { return [] }
        var newlyEmitted: [String] = []
        // 处理挂起中的最后一个 SSE event
        if cleanEOF && !sseDataLines.isEmpty {
            newlyEmitted.append(contentsOf: flushSSEEvent())
            if isTerminal { return newlyEmitted }
        }
        if cleanEOF && !inThinkBlock {
            stripCompletedThinkBlocks()
            let tail = contentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !inThinkBlock && !tail.isEmpty, let accepted = evaluateLogicalLine(tail) {
                newlyEmitted.append(accepted)
            }
        }
        // 清理残余缓冲
        contentBuffer = ""

        if seenProtocolViolation || seenReplyNone {
            candidates = []
            state = .held
            return []
        }
        if !candidates.isEmpty {
            state = cleanEOF ? .finished : .usable
        } else {
            state = .failed
        }
        return newlyEmitted
    }

    var isTerminal: Bool {
        state == .finished || state == .held || state == .cancelled || state == .failed
    }

    func markCancelled() {
        state = .cancelled
        contentBuffer = ""
        rawByteBuffer.removeAll(keepingCapacity: false)
    }

    // MARK: - SSE 底层切行与 JSON delta 解析

    private func extractNextRawLine(from data: Data) -> (Data, Int)? {
        let bytes = Array(data)
        for i in 0..<bytes.count {
            if bytes[i] == 0x0A { // \n
                return (Data(bytes[0..<i]), i + 1)
            }
            if bytes[i] == 0x0D { // \r or \r\n
                if i + 1 < bytes.count {
                    if bytes[i + 1] == 0x0A {
                        return (Data(bytes[0..<i]), i + 2)
                    } else {
                        return (Data(bytes[0..<i]), i + 1)
                    }
                } else {
                    // \r 恰好在包尾，等待下一字节确认是否是 \r\n
                    return nil
                }
            }
        }
        return nil
    }

    private func processSSELine(_ line: String) -> [String] {
        // 空行 = 一个 SSE 事件结束
        if line.isEmpty {
            return flushSSEEvent()
        }
        // 注释行忽略
        if line.hasPrefix(":") {
            return []
        }
        if line.hasPrefix("data:") {
            var val = String(line.dropFirst(5))
            if val.hasPrefix(" ") { val.removeFirst() }
            sseDataLines.append(val)
        }
        return []
    }

    private func flushSSEEvent() -> [String] {
        guard !sseDataLines.isEmpty else { return [] }
        let payload = sseDataLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        sseDataLines.removeAll(keepingCapacity: true)
        guard !payload.isEmpty else { return [] }
        if payload == "[DONE]" {
            seenDoneMarker = true
            return finishStream(cleanEOF: true)
        }
        guard let data = payload.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return []
        }
        if root["error"] != nil {
            state = .failed
            return []
        }
        guard let choices = root["choices"] as? [[String: Any]], let first = choices.first else {
            return []
        }
        let container = (first["delta"] as? [String: Any]) ?? (first["message"] as? [String: Any]) ?? [:]
        // 忽略工具调用、reasoning_content 与 reasoning
        if container["tool_calls"] != nil { return [] }
        if let rc = (container["reasoning_content"] as? String) ?? (container["reasoning"] as? String), !rc.isEmpty {
            sawReasoningOnly = candidates.isEmpty
        }
        let deltaText = GoutouAIClient.extractText(from: container)
        guard !deltaText.isEmpty else { return [] }
        return appendVisibleContent(deltaText)
    }

    private func appendVisibleContent(_ delta: String) -> [String] {
        contentBuffer.append(delta)
        if contentBuffer.utf8.count > Self.maxStreamBufferBytes {
            seenProtocolViolation = true
            candidates = []
            state = .held
            return []
        }

        // 剥离 <think>...</think> / <thinking>...</thinking> 块
        stripCompletedThinkBlocks()
        if inThinkBlock { return [] }

        var newlyAccepted: [String] = []
        while let newlineIdx = contentBuffer.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
            let line = String(contentBuffer[..<newlineIdx])
            var nextIdx = contentBuffer.index(after: newlineIdx)
            if contentBuffer[newlineIdx] == "\r", nextIdx < contentBuffer.endIndex, contentBuffer[nextIdx] == "\n" {
                nextIdx = contentBuffer.index(after: nextIdx)
            }
            contentBuffer.removeSubrange(..<nextIdx)

            if let accepted = evaluateLogicalLine(line) {
                newlyAccepted.append(accepted)
            }
            if isTerminal { break }
        }
        return newlyAccepted
    }

    private func stripCompletedThinkBlocks() {
        let openTags = ["<think>", "<thinking>", "<reasoning>"]
        let closeTags = ["</think>", "</thinking>", "</reasoning>"]
        for (o, c) in zip(openTags, closeTags) {
            while let start = contentBuffer.range(of: o) {
                if let end = contentBuffer.range(of: c, range: start.upperBound..<contentBuffer.endIndex) {
                    contentBuffer.removeSubrange(start.lowerBound..<end.upperBound)
                    inThinkBlock = false
                } else {
                    contentBuffer.removeSubrange(start.lowerBound..<contentBuffer.endIndex)
                    inThinkBlock = true
                    break
                }
            }
            if inThinkBlock, let end = contentBuffer.range(of: c) {
                contentBuffer.removeSubrange(..<end.upperBound)
                inThinkBlock = false
            }
        }
    }

    private func evaluateLogicalLine(_ rawLine: String) -> String? {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.utf8.count <= Self.maxLogicalLineBytes else { return nil }

        // 代码围栏直接跳过
        if trimmed.hasPrefix("```") { return nil }

        // 检测到私密外泄前缀（如 WHISPER: PRIVATE_SAMPLE）→ 立刻置 .held 并清零全部可见候选！（G08-06）
        let upper = trimmed.uppercased()
        if Self.forbiddenOutputPrefixes.contains(where: { upper.hasPrefix($0) }) {
            seenProtocolViolation = true
            candidates = []
            state = .held
            return nil
        }

        // 合法空结果协议：REPLY_NONE → 立刻 .held，清空旧候选且禁止走离线兜底（G08-07）
        if trimmed == "REPLY_NONE" {
            seenReplyNone = true
            candidates = []
            state = .held
            return nil
        }

        // 只接纳严格 `REPLY: <单行非空文本>`
        guard trimmed.hasPrefix("REPLY:") else {
            return nil
        }
        let body = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }

        // 过滤咨询师硬套话
        if Self.therapistForbiddenPhrases.contains(where: { body.contains($0) }) {
            return nil
        }

        // 去重，最多 4 条
        guard !candidates.contains(body), candidates.count < 4 else { return nil }
        candidates.append(body)
        sawReasoningOnly = false
        if state == .waiting || state == .receiving {
            state = .usable
        }
        return body
    }
}

// MARK: - 键盘直连候选专用 System 1 Prompt 构造与原生 URLSession.bytes 流式执行器

extension GoutouAIClient {

    /// Gemini 内容稿 v5.0.2 对外候选专用 Prompt：
    /// 源头剥离私密原文（绝无 `{{private_constraints}}`），强制 UTF-8 可见纯文本 `REPLY:` / `REPLY_NONE` 完整行协议。
    static func buildCandidateStreamPrompts(
        scopedVisibleEvidence: String,
        verifiedSentState: String,
        approvedAbstractBounds: String,
        ephemeralTweak: String,
        requestedDraft: String,
        requestMode: String
    ) -> (system: String, user: String) {
        let system = """
        你是「狗头军师」键盘对外候选生成器，只生成可发给当前聊天对象的微信口语候选。

        [生成规则]
        1. 只依据公开范围证据与抽象禁令起草，不猜测私人原因，不编造已订位、刚好路过或未经确认的空余时间，不擅自替用户许诺后续安排。未见发出证据的排队片段不算已说出口。
        2. 对方明确拒绝联系或当前联系人身份不明时，只输出一行 REPLY_NONE。
        3. 触发方式为 passive_check 且草稿已自然清楚、改写无明显增益时，只输出一行 REPLY_NONE。触发方式为 user_requested 且不触犯第 2 条时，在不改原意的前提下给出 1 至 2 条自然备选。
        4. 像用户自己随手打的：一条只说一件事，短，不打逗号句号，要停顿就空一格。不凑对仗、不说安慰套话，禁用「对齐预期」「尊重你的边界」「之前没把话说清楚」「商量双方方便的时间」「我理解你的感受」。

        [输出协议]
        只输出 UTF-8 可见纯文本的完整逻辑行，严禁输出私下提醒、思考过程、序号、解释或任何其他标签。
        无候选时仅单独输出一行
        REPLY_NONE
        有候选时每行一条（1 至 2 行，单条内不换行）
        REPLY: <可直接发送的单条候选>
        """
        let user = """
        [公开范围输入]
        当前 scope 可见证据：\(scopedVisibleEvidence.isEmpty ? "（无）" : scopedVisibleEvidence)
        已核实发送状态：\(verifiedSentState.isEmpty ? "（无）" : verifiedSentState)
        本地审批抽象禁令与意图：\(approvedAbstractBounds.isEmpty ? "（无）" : approvedAbstractBounds)
        本轮临时微调：\(ephemeralTweak.isEmpty ? "（无）" : ephemeralTweak)
        用户请求处理的草稿：\(requestedDraft.isEmpty ? "（无）" : requestedDraft)
        触发方式：\(requestMode)
        """
        return (system, user)
    }

    /// 键盘直连真 SSE 流式出句（原生 `URLSession.bytes(for:)`，含统一 3 次重试上限与单次非流式降级，G08-01..12）。
    @available(iOS 15.0, macOS 12.0, *)
    @discardableResult
    static func streamCandidates(
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        sseEnabled: Bool = true,
        temperature overrideTemperature: Double? = 0.45,
        maxTokens overrideMaxTokens: Int = 1024,
        timeoutSeconds: TimeInterval = 30,
        onCandidate: @escaping (_ candidate: String, _ allCandidates: [String]) -> Void,
        onComplete: @escaping (_ state: GoutouStreamLifecycleState, _ candidates: [String], _ errorMessage: String?) -> Void
    ) -> GoutouCancellableHandle {
        let handle = GoutouCancellableHandle()
        let task = Task {
            await runStreamCandidatesAsync(
                handle: handle,
                config: config,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                sseEnabled: sseEnabled,
                temperature: overrideTemperature,
                maxTokens: overrideMaxTokens,
                timeoutSeconds: timeoutSeconds,
                onCandidate: onCandidate,
                onComplete: onComplete
            )
        }
        handle.register { task.cancel() }
        return handle
    }

    @available(iOS 15.0, macOS 12.0, *)
    private static func runStreamCandidatesAsync(
        handle: GoutouCancellableHandle,
        config: GoutouConfig,
        systemPrompt: String,
        userMessage: String,
        sseEnabled: Bool,
        temperature: Double?,
        maxTokens: Int,
        timeoutSeconds: TimeInterval,
        onCandidate: @escaping (String, [String]) -> Void,
        onComplete: @escaping (GoutouStreamLifecycleState, [String], String?) -> Void
    ) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        let masked = maskOutboundPrompts(systemPrompt, userMessage)
        let maskedSystem = masked.system
        let maskedUser = masked.user
        let unmask = masked.unmask
        let emitCandidate: (String, [String]) -> Void = { c, all in
            onCandidate(unmask(c), all.map(unmask))
        }
        let finishComplete: (GoutouStreamLifecycleState, [String], String?) -> Void = { st, all, err in
            onComplete(st, all.map(unmask), err)
        }

        var currentConfig = config
        var useStream = sseEnabled
        var strippedStreamOnce = false
        var strippedReasoningOnce = false
        var retriedTransientOnce = false
        var attempts = 0
        let maxAttempts = 3
        let session = sharedAPISession

        while attempts < maxAttempts {
            if handle.isCancelled || Task.isCancelled {
                finishComplete(.cancelled, [], nil)
                return
            }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0.2 {
                finishComplete(.failed, [], "请求超时")
                return
            }
            attempts += 1

            var req: URLRequest
            do {
                req = try buildURLRequest(
                    config: currentConfig,
                    systemPrompt: maskedSystem,
                    userMessage: maskedUser,
                    temperature: temperature,
                    stream: useStream,
                    maxTokens: maxTokens
                )
                req.timeoutInterval = max(1, remaining)
            } catch let err as GoutouAIError {
                finishComplete(.failed, [], err.message)
                return
            } catch {
                finishComplete(.failed, [], "请求构造失败")
                return
            }

            let parser = GoutouCandidateSSEParser()
            do {
                if useStream {
                    let (asyncBytes, response) = try await session.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        finishComplete(.failed, [], "没有收到响应")
                        return
                    }
                    if !(200...299).contains(http.statusCode) {
                        var errData = Data()
                        for try await byte in asyncBytes {
                            errData.append(byte)
                            if errData.count >= 4096 { break }
                        }
                        if handle.isCancelled || Task.isCancelled {
                            finishComplete(.cancelled, [], nil)
                            return
                        }
                        let errBody = String(data: errData, encoding: .utf8)?.lowercased() ?? ""
                        // HTTP 401/403/429 绝不自动重试，不重置凭据（G08-05）
                        if http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 429 {
                            finishComplete(.failed, [], http.statusCode == 401 ? "API Key 无效 (HTTP 401)" : "接口受限 (HTTP \(http.statusCode))")
                            return
                        }
                        // HTTP 502/503/504 有界瞬断重试一次
                        if (http.statusCode == 502 || http.statusCode == 503 || http.statusCode == 504) && !retriedTransientOnce && attempts < maxAttempts {
                            retriedTransientOnce = true
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            continue
                        }
                        // HTTP 400：优先剥离 reasoning_effort（避免先误杀 SSE 流式！），仅当错误指向 stream 或已无 reasoning 参数时再降级 stream: false
                        if http.statusCode == 400 {
                            if !strippedReasoningOnce && currentConfig.reasoningEffort != .auto && !errBody.contains("stream") {
                                strippedReasoningOnce = true
                                currentConfig.reasoningEffort = .auto
                                continue
                            }
                            if !strippedStreamOnce {
                                strippedStreamOnce = true
                                useStream = false
                                continue
                            }
                        }
                        finishComplete(.failed, [], "模型接口异常 (HTTP \(http.statusCode))")
                        return
                    }

                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    // 网关返回 HTTP 200 JSON 整包而非 SSE 时就地解析，不补发第二次请求！
                    if contentType.contains("application/json") {
                        var bodyData = Data()
                        for try await b in asyncBytes {
                            bodyData.append(b)
                            if bodyData.count >= 128 * 1024 { break }
                        }
                        if handle.isCancelled || Task.isCancelled {
                            finishComplete(.cancelled, [], nil)
                            return
                        }
                        if let text = extractVisibleContentFromCompleteJSON(bodyData) {
                            let emitted = parser.feedPlainContentText(text, treatAsComplete: true)
                            for c in emitted { emitCandidate(c, parser.candidates) }
                            finishComplete(parser.state, parser.candidates, parser.state == .failed ? "未生成有效候选" : nil)
                            return
                        }
                        finishComplete(.failed, [], "模型返回格式异常")
                        return
                    }

                    // 真 SSE 逐块读取（按字节批处理，兼容跨包 UTF-8 多字节字符）
                    var chunk = Data()
                    chunk.reserveCapacity(256)
                    for try await byte in asyncBytes {
                        if handle.isCancelled || Task.isCancelled {
                            parser.markCancelled()
                            finishComplete(.cancelled, [], nil)
                            return
                        }
                        chunk.append(byte)
                        if byte == 0x0A || chunk.count >= 128 {
                            let emitted = parser.feedSSEBytes(chunk)
                            chunk.removeAll(keepingCapacity: true)
                            for c in emitted {
                                if handle.isCancelled || Task.isCancelled {
                                    parser.markCancelled()
                                    finishComplete(.cancelled, [], nil)
                                    return
                                }
                                emitCandidate(c, parser.candidates)
                            }
                            if parser.isTerminal { break }
                        }
                    }
                    if !chunk.isEmpty && !parser.isTerminal {
                        let emitted = parser.feedSSEBytes(chunk)
                        for c in emitted { emitCandidate(c, parser.candidates) }
                    }
                    if handle.isCancelled || Task.isCancelled {
                        parser.markCancelled()
                        finishComplete(.cancelled, [], nil)
                        return
                    }
                    let tailEmitted = parser.finishStream(cleanEOF: true)
                    for c in tailEmitted { emitCandidate(c, parser.candidates) }
                    finishComplete(parser.state, parser.candidates, parser.state == .failed ? "未生成有效候选" : nil)
                    return
                } else {
                    // 非流式路径（主动关闭流式或 HTTP 400 单次降级后）
                    let (data, response) = try await session.data(for: req)
                    if handle.isCancelled || Task.isCancelled {
                        finishComplete(.cancelled, [], nil)
                        return
                    }
                    guard let http = response as? HTTPURLResponse else {
                        finishComplete(.failed, [], "没有收到响应")
                        return
                    }
                    if !(200...299).contains(http.statusCode) {
                        if (http.statusCode == 502 || http.statusCode == 503 || http.statusCode == 504) && !retriedTransientOnce && attempts < maxAttempts {
                            retriedTransientOnce = true
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            continue
                        }
                        if http.statusCode == 400 && !strippedReasoningOnce && currentConfig.reasoningEffort != .auto {
                            strippedReasoningOnce = true
                            currentConfig.reasoningEffort = .auto
                            continue
                        }
                        finishComplete(.failed, [], http.statusCode == 401 ? "API Key 无效 (HTTP 401)" : "模型接口异常 (HTTP \(http.statusCode))")
                        return
                    }
                    if let text = extractVisibleContentFromCompleteJSON(data) {
                        let emitted = parser.feedPlainContentText(text, treatAsComplete: true)
                        for c in emitted { emitCandidate(c, parser.candidates) }
                        finishComplete(parser.state, parser.candidates, parser.state == .failed ? "未生成有效候选" : nil)
                        return
                    }
                    finishComplete(.failed, [], "模型返回为空")
                    return
                }
            } catch is CancellationError {
                parser.markCancelled()
                finishComplete(.cancelled, [], nil)
                return
            } catch {
                if handle.isCancelled || Task.isCancelled {
                    parser.markCancelled()
                    finishComplete(.cancelled, [], nil)
                    return
                }
                // 已产出至少 1 条有效候选后断流：只保留已完整验证的候选，绝不自动重发！（G08-03）
                parser.finishStream(cleanEOF: false)
                if !parser.candidates.isEmpty {
                    finishComplete(.usable, parser.candidates, nil)
                } else {
                    finishComplete(.failed, [], error.localizedDescription)
                }
                return
            }
        }
        finishComplete(.failed, [], "重试达到上限")
    }

    private static func extractVisibleContentFromCompleteJSON(_ data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            return nil
        }
        let raw = stripThinking(extractText(from: message)).trimmed
        if !raw.isEmpty { return raw }
        return nil
    }
}
