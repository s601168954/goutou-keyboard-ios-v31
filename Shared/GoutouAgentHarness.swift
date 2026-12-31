import Foundation

// MARK: - 狗头军师 v5.0.6 · Goutou Code 真正多轮 Tool-Calling 自主智能体引擎 + 双子智能体（纯 Foundation，0 UIKit）
//
// 核心变革（从「写死步骤的管道」进化为「Claude Code 级自主循环」）：
// 1. 原生 OpenAI Function-Calling (`tools` -> `tool_calls` -> `role: "tool"`) 有界多轮循环（max 5 hops），
//    并自带 HTTP 400 自动降级为结构化 JSON-Action 多轮工具协议，兼容任意中转站与本地 Ollama；
// 2. 10 个真实可执行工具：
//    - read_person_dossier     读取 GoutouOS 活体档案、硬约束与近期对话
//    - update_person_dossier   自主写回核实事实/硬约束/共享经历（自动建快照支持一键撤销）
//    - search_chat_history     跨周检索 SESSIONS.jsonl 历史对话回调旧梗
//    - read_skill              Claude-Code 式按需加载 6 套通用社交/职场/谈判/恋爱技能 + 43 篇典籍
//    - search_real_world       实时联网查天气/百科/POI 实景情报
//    - solve_third_way         调用 GoutouConstraintSolver 求解保硬松软「第三条路」
//    - vet_hard_constraints    硬约束 + 雷区记忆 + AI 套话确定性防火墙
//    - spawn_digital_twin      子智能体 1：1:1 数字孪生预演（基于对方真实 SESSIONS.jsonl 语料压测草稿）
//    - spawn_voice_cloner      子智能体 2：去 AI 味口癖克隆（按 SELF.md + Tone DNA + TASTE.md 重写）
//    - schedule_open_loop      写入跨天未完闭环到 OPEN_LOOPS.json（可触发 Time-Sensitive 提醒）
// 3. 实时流式轨迹回调 (`onStepUpdate`)，键盘端实时看到每一步工具执行状态；
// 4. 铁律兜底：任何模型输出最终都必须经过确定性硬约束与停联熔断防火墙。

// MARK: - 1. 原生 OpenAI Function-Calling 传输层、轨迹事件、卡片结果与协议模型

struct GoutouNativeToolCall: Equatable {
    let id: String
    let name: String
    let argumentsJSON: String

    func decodedArguments() -> [String: Any] {
        let trimmed = argumentsJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return [:]
        }
        return dict
    }
}

enum GoutouAgentTurnOutcome {
    case ok(content: String, toolCalls: [GoutouNativeToolCall], rawAssistantMessage: [String: Any])
    case toolsUnsupported(String)
    case failure(String)
}

/// 纯 Foundation、App 与键盘双端通用的 OpenAI Function-Calling 多轮客户端（零依赖 `GoutouAIClient`）。
enum GoutouHarnessLLMClient {

    static func stripThinking(_ raw: String) -> String {
        var result = raw
        for (open, close) in [("thinking", "thinking"), ("think", "think"), ("reasoning", "reasoning")] {
            while let s = result.range(of: "<\(open)>"),
                  let e = result.range(of: "</\(close)>", range: s.upperBound..<result.endIndex) {
                result.removeSubrange(s.lowerBound..<e.upperBound)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractMessageText(_ message: [String: Any]) -> String {
        if let text = message["content"] as? String { return text }
        if let parts = message["content"] as? [[String: Any]] {
            return parts.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }

    static func decodeLooseJSONObject(_ raw: String) -> [String: Any]? {
        var cleaned = stripThinking(raw)
        if cleaned.hasPrefix("```") {
            if let nl = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: nl)...])
            }
            if let endFence = cleaned.range(of: "```", options: .backwards) {
                cleaned = String(cleaned[..<endFence.lowerBound])
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let d = cleaned.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            return obj
        }
        guard let first = cleaned.firstIndex(of: "{"),
              let last = cleaned.lastIndex(of: "}"),
              first <= last else { return nil }
        let slice = String(cleaned[first...last])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func performAgentTurn(
        config: GoutouConfig,
        messages: [[String: Any]],
        tools: [[String: Any]]? = nil,
        temperature overrideTemperature: Double = 0.42,
        maxTokens overrideMaxTokens: Int = 2048,
        timeoutSeconds: TimeInterval = 22
    ) async -> GoutouAgentTurnOutcome {
        guard config.isReady else { return .failure("还没配置 AI 接口") }
        guard let url = config.chatCompletionsURL else { return .failure("Base URL 不合法") }
        let scheme = url.scheme?.lowercased()
        guard scheme == "https" || scheme == "http" else { return .failure("Base URL 须为 http/https") }

        var activeConfig = config
        var retriedReasoning = false

        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = timeoutSeconds
        sessionCfg.timeoutIntervalForResource = timeoutSeconds + 4
        sessionCfg.waitsForConnectivity = false
        sessionCfg.allowsCellularAccess = true
        sessionCfg.allowsExpensiveNetworkAccess = true
        sessionCfg.allowsConstrainedNetworkAccess = true
        let session = URLSession(configuration: sessionCfg)
        defer { session.finishTasksAndInvalidate() }

        while true {
            var body: [String: Any] = [
                "model": activeConfig.model.trimmingCharacters(in: .whitespacesAndNewlines),
                "messages": messages,
                "temperature": overrideTemperature,
                "max_tokens": overrideMaxTokens,
                "stream": false
            ]
            if let tools, !tools.isEmpty {
                body["tools"] = tools
                body["tool_choice"] = "auto"
            }
            activeConfig.applyReasoningParameters(to: &body)

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = timeoutSeconds
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let key = activeConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
                return .failure("多轮工具请求序列化失败")
            }
            req.httpBody = bodyData

            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    return .failure("没有收到响应")
                }
                if !(200...299).contains(http.statusCode) {
                    let rawErr = String(data: data, encoding: .utf8) ?? ""
                    let lowerErr = rawErr.lowercased()
                    if http.statusCode == 400 && !retriedReasoning && activeConfig.reasoningEffort != .auto &&
                        (lowerErr.contains("reason") || lowerErr.contains("think") || lowerErr.contains("effort")) {
                        retriedReasoning = true
                        activeConfig.reasoningEffort = .auto
                        continue
                    }
                    if (http.statusCode == 400 || http.statusCode == 422),
                       tools != nil,
                       (lowerErr.contains("tool") || lowerErr.contains("function") || lowerErr.contains("unsupported") || lowerErr.contains("unknown parameter")) {
                        return .toolsUnsupported(String(rawErr.replacingOccurrences(of: "\n", with: " ").prefix(80)))
                    }
                    let errMsg: String = {
                        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                           let err = obj["error"] as? [String: Any],
                           let m = err["message"] as? String, !m.isEmpty {
                            return m
                        }
                        return "HTTP \(http.statusCode)"
                    }()
                    return .failure(errMsg)
                }

                guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let first = choices.first,
                      let message = first["message"] as? [String: Any] else {
                    return .failure("模型返回格式为空")
                }

                let content = stripThinking(extractMessageText(message))
                var parsedCalls: [GoutouNativeToolCall] = []
                if let rawCalls = message["tool_calls"] as? [[String: Any]] {
                    for (idx, item) in rawCalls.enumerated() {
                        let callID = (item["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fn = item["function"] as? [String: Any] ?? [:]
                        let name = (fn["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        guard !name.isEmpty else { continue }
                        let argsStr: String
                        if let s = fn["arguments"] as? String {
                            argsStr = s
                        } else if let obj = fn["arguments"],
                                  JSONSerialization.isValidJSONObject(obj),
                                  let d = try? JSONSerialization.data(withJSONObject: obj),
                                  let s = String(data: d, encoding: .utf8) {
                            argsStr = s
                        } else {
                            argsStr = "{}"
                        }
                        parsedCalls.append(GoutouNativeToolCall(
                            id: (callID?.isEmpty == false) ? callID! : "call_\(idx)_\(UUID().uuidString.prefix(6))",
                            name: name,
                            argumentsJSON: argsStr
                        ))
                    }
                }
                return .ok(content: content, toolCalls: parsedCalls, rawAssistantMessage: message)
            } catch is CancellationError {
                return .failure("已取消")
            } catch {
                return .failure(error.localizedDescription)
            }
        }
    }
}

struct GoutouHarnessTraceItem: Codable, Equatable, Identifiable {
    enum Status: String, Codable, Equatable {
        case running
        case done
        case warning
        case blocked
    }

    let id: UUID
    let toolName: String
    let displayTitle: String
    let detail: String
    let status: Status
    let hop: Int

    init(
        id: UUID = UUID(),
        toolName: String,
        displayTitle: String,
        detail: String,
        status: Status = .done,
        hop: Int = 1
    ) {
        self.id = id
        self.toolName = toolName
        self.displayTitle = displayTitle
        self.detail = detail
        self.status = status
        self.hop = hop
    }

    var compactLine: String {
        let icon: String
        switch status {
        case .running: icon = "⏳"
        case .done: icon = "●"
        case .warning: icon = "▲"
        case .blocked: icon = "🛑"
        }
        return "\(icon) \(displayTitle)：\(detail)"
    }
}

struct GoutouHarnessReplyCard: Codable, Equatable {
    var tag: String
    var text: String
    var twinVerdict: String?
    var twinPredictedReply: String?
    var scoreDelta: Int?

    init(
        tag: String,
        text: String,
        twinVerdict: String? = nil,
        twinPredictedReply: String? = nil,
        scoreDelta: Int? = nil
    ) {
        self.tag = tag
        self.text = text
        self.twinVerdict = twinVerdict
        self.twinPredictedReply = twinPredictedReply
        self.scoreDelta = scoreDelta
    }
}

struct GoutouDigitalTwinReport: Codable, Equatable {
    var draftTested: String
    var predictedReply: String
    var innerOS: String
    var scoreDelta: Int
    var verdict: String
    var riskNote: String?
    var betterRewrite: String?
}

struct GoutouVoiceCloneReport: Codable, Equatable {
    var originalDraft: String
    var clonedDraft: String
    var removedCliches: [String]
    var styleApplied: String
}

struct GoutouHarnessTurnRequest {
    let messages: [[String: Any]]
    let tools: [[String: Any]]?
    let temperature: Double
    let maxTokens: Int
}

struct GoutouHarnessInput {
    var query: String
    var personID: UUID?
    var personName: String
    var isSuppressed: Bool
    var currentScore: Int
    var sceneHint: String?
    var publicContext: String
    var memories: [String]
    var constraints: [GTPlanConstraintSummary]
    var insight: GTAgentInsightCapsule?
    var activeSignal: GTAgentSignal?
    var selfProfile: GoutouSelfProfile
    var tasteRules: [String]
    var toneDNA: GoutouToneDNA?
    var recentChatTurns: [GoutouKeyboardAgentMessage]
    var enableWebSearch: Bool
    var webSearchProvider: String
    var webSearchAPIKey: String
    var workspace: GoutouOSWorkspace
    var maxHops: Int
    var now: Date

    init(
        query: String,
        personID: UUID? = nil,
        personName: String = "对方",
        isSuppressed: Bool = false,
        currentScore: Int = 20,
        sceneHint: String? = nil,
        publicContext: String = "",
        memories: [String] = [],
        constraints: [GTPlanConstraintSummary] = [],
        insight: GTAgentInsightCapsule? = nil,
        activeSignal: GTAgentSignal? = nil,
        selfProfile: GoutouSelfProfile = GoutouSelfProfile(),
        tasteRules: [String] = [],
        toneDNA: GoutouToneDNA? = nil,
        recentChatTurns: [GoutouKeyboardAgentMessage] = [],
        enableWebSearch: Bool = false,
        webSearchProvider: String = "auto",
        webSearchAPIKey: String = "",
        workspace: GoutouOSWorkspace = .shared,
        maxHops: Int = 5,
        now: Date = Date()
    ) {
        self.query = query
        self.personID = personID
        self.personName = personName
        self.isSuppressed = isSuppressed
        self.currentScore = currentScore
        self.sceneHint = sceneHint
        self.publicContext = publicContext
        self.memories = memories
        self.constraints = constraints
        self.insight = insight
        self.activeSignal = activeSignal
        self.selfProfile = selfProfile
        self.tasteRules = tasteRules
        self.toneDNA = toneDNA
        self.recentChatTurns = recentChatTurns
        self.enableWebSearch = enableWebSearch
        self.webSearchProvider = webSearchProvider
        self.webSearchAPIKey = webSearchAPIKey
        self.workspace = workspace
        self.maxHops = max(1, min(5, maxHops))
        self.now = now
    }
}

struct GoutouHarnessResult: Equatable {
    var answer: String
    var trace: [GoutouHarnessTraceItem]
    var replyCards: [GoutouHarnessReplyCard]
    var sandboxBranches: [String]
    var suggestedGoal: String?
    var worldContextNote: String?
    var dossierUpdated: Bool
    var canUndoDossier: Bool
    var scheduledLoop: GoutouOpenLoopItem?
    var usedNativeTools: Bool
    var hopCount: Int
    var filteredUnsafeCount: Int
    var blockedReasons: [String]

    var suggestedLines: [String] {
        replyCards.map(\.text)
    }
}

// MARK: - 2. 子智能体 1：1:1 数字孪生压测器（Grounded in SESSIONS.jsonl + DOSSIER）

enum GoutouDigitalTwinSubagent {

    /// 提取对方真实说话风格基线（平均字数、表情频率、最近 10 句真实发言），拒绝拍脑袋扮演。
    static func extractPersonaStyleSummary(
        personName: String,
        dossier: GoutouPersonDossier?,
        sessionHistory: [GoutouSessionLogEntry]
    ) -> (avgOtherLen: Int, emojiRatio: Double, recentHerLines: [String], summaryBlock: String) {
        let herMsgs = sessionHistory.filter { $0.role == .other }.map(\.text)
        let recentHer = Array(herMsgs.suffix(10))
        let avgLen: Int = {
            guard !recentHer.isEmpty else { return 14 }
            let sum = recentHer.reduce(0) { $0 + $1.count }
            return max(3, sum / recentHer.count)
        }()
        let emojiCount = recentHer.filter { line in
            line.unicodeScalars.contains { $0.properties.isEmojiPresentation || (0x1F300...0x1FAFF).contains($0.value) }
        }.count
        let emojiRatio = recentHer.isEmpty ? 0.0 : Double(emojiCount) / Double(recentHer.count)

        var lines: [String] = [
            "对象称呼：\(personName)",
            "真实历史回复均长：约 \(avgLen) 字（表情使用率 \(Int((emojiRatio * 100).rounded()))%）"
        ]
        if let d = dossier {
            if !d.toneNotes.isEmpty { lines.append("语气特征：\(d.toneNotes)") }
            let hards = d.activeConstraints().filter(\.isHard).map(\.label)
            if !hards.isEmpty { lines.append("绝对硬雷区：\(hards.joined(separator: "、"))") }
            if !d.facts.isEmpty { lines.append("已知事实：\(d.facts.prefix(6).joined(separator: "；"))") }
        }
        if !recentHer.isEmpty {
            lines.append("她最近真实发过的原话样本：\n" + recentHer.suffix(6).map { "  - 「\($0)」" }.joined(separator: "\n"))
        }
        return (avgLen, emojiRatio, recentHer, lines.joined(separator: "\n"))
    }

    /// 本地确定性孪生压测（离线可用，也作为在线孪生子代理的兜底校准）。
    static func simulateLocally(
        draft rawDraft: String,
        personName: String,
        dossier: GoutouPersonDossier?,
        sessionHistory: [GoutouSessionLogEntry],
        constraints: [GTPlanConstraintSummary],
        now: Date = Date()
    ) -> GoutouDigitalTwinReport {
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let style = extractPersonaStyleSummary(personName: personName, dossier: dossier, sessionHistory: sessionHistory)
        let allConstraints = (dossier?.activeConstraints(at: now) ?? []) + constraints

        if let conflict = GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: draft, constraints: allConstraints, now: now) {
            return GoutouDigitalTwinReport(
                draftTested: draft,
                predictedReply: "啊我之前说过\(conflict.constraint.label)呀，算了改天吧",
                innerOS: "怎么我说过最基本的事他都没记住，有点下头",
                scoreDelta: -3,
                verdict: "🔴 踩硬雷区 · 必须重写",
                riskNote: conflict.reason,
                betterRewrite: nil
            )
        }

        let needyNeedles = ["怎么不回", "为什么不回", "回我一下", "还在吗", "我错了别生气", "求你了", "做我女朋友"]
        if needyNeedles.contains(where: { draft.contains($0) }) {
            return GoutouDigitalTwinReport(
                draftTested: draft,
                predictedReply: "刚在忙，晚点再说吧",
                innerOS: "压迫感有点重，不太想立刻回",
                scoreDelta: -2,
                verdict: "🟠 需求感偏高 · 建议降压",
                riskNote: "追问或施压会触发对方回避本能",
                betterRewrite: "刚忙完瞄一眼手机，你忙完再回我就行"
            )
        }

        let dryNeedles = ["在干嘛", "吃了吗", "睡了吗", "多喝热水", "哈哈确实", "理解你的感受"]
        if dryNeedles.contains(where: { draft.contains($0) }) {
            return GoutouDigitalTwinReport(
                draftTested: draft,
                predictedReply: "没干嘛，刚歇会",
                innerOS: "好客套像模板，不知道怎么往下接",
                scoreDelta: -1,
                verdict: "🟡 偏干/有 AI 味 · 建议换具体切口",
                riskNote: "空洞模板句容易终结话题",
                betterRewrite: nil
            )
        }

        // 字数投入比压测（对照对方真实均长）
        if draft.count > max(38, style.avgOtherLen * 3) {
            return GoutouDigitalTwinReport(
                draftTested: draft,
                predictedReply: "哈哈好呀，听着不错",
                innerOS: "他发这么一大段，我得想好怎么回才不失礼，有点压力",
                scoreDelta: 0,
                verdict: "🟡 略长于对方节奏（均长 \(style.avgOtherLen) 字）",
                riskNote: "建议压短到 15~24 字更显松弛",
                betterRewrite: String(draft.prefix(24))
            )
        }

        let hasChoiceOrCare = ["两家", "二选一", "我来", "不用排队", "清静", "无乳糖", "不辣", "省心", "方便"].contains(where: { draft.contains($0) })
        if hasChoiceOrCare {
            return GoutouDigitalTwinReport(
                draftTested: draft,
                predictedReply: "哈哈那行呀，你挑好发我看下",
                innerOS: "还挺细心省事的，不用我操心，好感加分",
                scoreDelta: 2,
                verdict: "🟢 高胜率 · 省心自然",
                riskNote: nil,
                betterRewrite: nil
            )
        }

        return GoutouDigitalTwinReport(
            draftTested: draft,
            predictedReply: "好呀，听着挺轻松的",
            innerOS: "语气挺自然的，没啥压迫感，愿意继续聊",
            scoreDelta: 1,
            verdict: "🟢 稳健自然",
            riskNote: nil,
            betterRewrite: nil
        )
    }

    /// 在线调用隔离的 1:1 数字孪生子智能体（失败/离线自动平滑回退本地压测）。
    static func simulate(
        draft: String,
        personName: String,
        dossier: GoutouPersonDossier?,
        sessionHistory: [GoutouSessionLogEntry],
        constraints: [GTPlanConstraintSummary],
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)?,
        now: Date = Date()
    ) async -> GoutouDigitalTwinReport {
        // 先跑硬约束防火墙：踩硬雷区的句子直接红牌毙掉，无需白花 token！
        let localBaseline = simulateLocally(
            draft: draft,
            personName: personName,
            dossier: dossier,
            sessionHistory: sessionHistory,
            constraints: constraints,
            now: now
        )
        if localBaseline.scoreDelta <= -3 {
            return localBaseline
        }

        guard let transport else { return localBaseline }
        let style = extractPersonaStyleSummary(personName: personName, dossier: dossier, sessionHistory: sessionHistory)
        let system = """
        你是 1:1 聊天对象数字孪生模拟器。请严格代入下方真实人物性格、历史回复长度和禁忌，客观推演对方收到候选消息后的真实第一反应。不要讨好用户，有问题直接判负分。
        只输出严格合法 JSON：
        {"predicted_reply":"对方最可能回的微信原话","inner_os":"对方真实潜台词/内心活动(≤28字)","score_delta":-3到+3整数,"verdict":"🟢/🟡/🔴 一句简评","risk_flag":"若有风险写明，无则空串","better_rewrite":"若score_delta<=0给一句更自然的改写，否则空串"}
        """
        let user = """
        \(style.summaryBlock)
        【准备发给 TA 的候选消息】
        「\(draft)」
        """
        let req = GoutouHarnessTurnRequest(
            messages: [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            tools: nil,
            temperature: 0.35,
            maxTokens: 512
        )
        if case .ok(let content, _, _) = await transport(req),
           let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content) {
            let reply = (dict["predicted_reply"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let os = (dict["inner_os"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !reply.isEmpty || !os.isEmpty {
                let rawDelta = (dict["score_delta"] as? Int)
                    ?? (dict["score_delta"] as? String).flatMap(Int.init)
                    ?? localBaseline.scoreDelta
                let delta = max(-5, min(5, rawDelta))
                let verdict = (dict["verdict"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let risk = (dict["risk_flag"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rewrite = (dict["better_rewrite"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return GoutouDigitalTwinReport(
                    draftTested: draft,
                    predictedReply: reply.isEmpty ? localBaseline.predictedReply : reply,
                    innerOS: os.isEmpty ? localBaseline.innerOS : os,
                    scoreDelta: delta,
                    verdict: (verdict?.isEmpty == false) ? verdict! : (delta >= 2 ? "🟢 孪生压测高胜率" : (delta <= -1 ? "🔴 孪生压测易翻车" : "🟡 孪生压测平稳")),
                    riskNote: (risk?.isEmpty == false) ? risk : nil,
                    betterRewrite: (rewrite?.isEmpty == false) ? rewrite : nil
                )
            }
        }
        return localBaseline
    }
}

// MARK: - 3. 子智能体 2：去 AI 味口癖克隆器（Voice Cloner）

enum GoutouVoiceClonerSubagent {

    private static let aiSmellReplacements: [(bad: String, replacement: String)] = [
        ("我理解你的感受", "懂你意思"),
        ("保持松弛感", "轻松点来"),
        ("别暴露需求感", "别太着急"),
        ("尊重你的边界", "按你舒服的来"),
        ("对齐预期", "说好就行"),
        ("之前没把话说清楚", "刚刚没说明白"),
        ("商量双方方便的时间", "看咱们啥时候都空"),
        ("哈哈确实", "还真是"),
        ("辛苦啦宝贝", "今天折腾坏了吧"),
        ("抱抱你", "摸摸头"),
        ("加油哦", "稳住"),
        ("多喝热水", "记得缓口气"),
    ]

    /// 离线确定性去 AI 味 & 贴合用户品味长度裁剪。
    static func cloneLocally(
        draft rawDraft: String,
        tasteRules: [String],
        toneDNA: GoutouToneDNA?
    ) -> GoutouVoiceCloneReport {
        var text = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        var removed: [String] = []
        for rule in aiSmellReplacements where text.contains(rule.bad) {
            text = text.replacingOccurrences(of: rule.bad, with: rule.replacement)
            removed.append(rule.bad)
        }
        // 去掉机械序号或引号包裹
        if text.hasPrefix("「") && text.hasSuffix("」") && text.count >= 4 {
            text = String(text.dropFirst().dropLast())
        }
        let prefersShort = tasteRules.contains { $0.contains("极简") || $0.contains("短句") }
            || ((toneDNA?.avgLength ?? 20) <= 12 && (toneDNA?.sampleCount ?? 0) >= 6)
        if prefersShort && text.count > 26 {
            let parts = text.split(whereSeparator: { $0 == "，" || $0 == "。" || $0 == "；" })
            if let first = parts.first, first.count >= 6 {
                text = String(first)
            }
        }
        let styleNote = prefersShort ? "已按短句品味精简并清洗 AI 套话" : "已清洗 AI 模板腔并贴近微信口语"
        return GoutouVoiceCloneReport(
            originalDraft: rawDraft,
            clonedDraft: text.trimmingCharacters(in: .whitespacesAndNewlines),
            removedCliches: removed,
            styleApplied: styleNote
        )
    }

    static func clone(
        draft: String,
        selfProfile: GoutouSelfProfile,
        tasteRules: [String],
        toneDNA: GoutouToneDNA?,
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)?
    ) async -> GoutouVoiceCloneReport {
        let local = cloneLocally(draft: draft, tasteRules: tasteRules, toneDNA: toneDNA)
        guard let transport else { return local }

        let dnaBlock = toneDNA?.promptInjectionBlock(forContext: draft, multiBubbleEnabled: false) ?? ""
        let tasteBlock = tasteRules.isEmpty ? "" : "用户品味铁律：" + tasteRules.prefix(5).joined(separator: "；")
        let system = """
        你是「去 AI 味口癖克隆子智能体」。把候选微信消息改写成完全像用户本人随手发出的真人短句，绝不改核心意图、绝不触碰硬约束、彻底删除一切鸡汤/客服/AI套话。
        只返回严格合法 JSON：{"cloned":"改写后的单句微信原话","note":"改动点(≤16字)"}
        \(selfProfile.promptBlock())
        \(tasteBlock)
        \(dnaBlock)
        """
        let req = GoutouHarnessTurnRequest(
            messages: [
                ["role": "system", "content": system],
                ["role": "user", "content": "原候选：「\(local.clonedDraft)」"]
            ],
            tools: nil,
            temperature: 0.35,
            maxTokens: 256
        )
        if case .ok(let content, _, _) = await transport(req),
           let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content),
           let cloned = (dict["cloned"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cloned.isEmpty {
            let finalClean = cloneLocally(draft: cloned, tasteRules: tasteRules, toneDNA: toneDNA)
            let note = (dict["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? local.styleApplied
            return GoutouVoiceCloneReport(
                originalDraft: draft,
                clonedDraft: finalClean.clonedDraft,
                removedCliches: Array(Set(local.removedCliches + finalClean.removedCliches)),
                styleApplied: note
            )
        }
        return local
    }
}

// MARK: - 4. GoutouAgentHarness 真正多轮 Function-Calling 自主引擎

enum GoutouAgentHarness {

    /// OpenAI 标准 `tools` Schema 定义（10 个真实可执行工具，让大模型自己决定调用顺序与深度）。
    static var openAIToolDefinitions: [[String: Any]] {
        [
            toolSchema(
                name: "read_person_dossier",
                description: "读取当前联系人的活体档案 DOSSIER（核实事实、硬约束红线、共享经历、场景分类、未完事项与近期对话）。",
                properties: [:],
                required: []
            ),
            toolSchema(
                name: "update_person_dossier",
                description: "当对话或用户指示中出现新的确定事实、忌口/时间硬约束、共享经历或语气观察时，写入人物活体档案（系统自动生成可撤销快照）。",
                properties: [
                    "reason": ["type": "string", "description": "简短更新原因"],
                    "add_facts": ["type": "array", "items": ["type": "string"], "description": "新增核实事实列表"],
                    "add_hard_constraint_label": ["type": "string", "description": "可选：新增硬约束短标签，如 乳糖不耐受/周五晚不行"],
                    "add_hard_constraint_dimension": ["type": "string", "description": "可选：diet/time/place/topic/budget/energy"],
                    "add_shared_moments": ["type": "array", "items": ["type": "string"], "description": "新增双方共享经历"],
                    "tone_notes": ["type": "string", "description": "可选：更新对方语气节奏观察"],
                    "scene": ["type": "string", "description": "可选：dating/workplace/negotiation/friendship/general"]
                ],
                required: ["reason"]
            ),
            toolSchema(
                name: "search_chat_history",
                description: "按关键词跨周检索当前联系人的 SESSIONS.jsonl 历史聊天记录，用于回调旧梗或核实对方曾说过的话。",
                properties: [
                    "query": ["type": "string", "description": "检索关键词或短语"],
                    "limit": ["type": "integer", "description": "最多返回条数，默认 6"]
                ],
                required: ["query"]
            ),
            toolSchema(
                name: "read_skill",
                description: "按需加载场景技能方法论（恋爱推拉、职场向上管理、商务谈判谈薪、高情商拒绝、冲突降噪、自然破冰或 43 篇典籍）。",
                properties: [
                    "topic": ["type": "string", "description": "当前场景或问题关键词，如 职场延期/谈薪/拒绝借钱/暧昧邀约"],
                    "domain": ["type": "string", "description": "可选：dating/workplace/negotiation/boundaries/general"]
                ],
                required: ["topic"]
            ),
            toolSchema(
                name: "search_real_world",
                description: "联网检索现实世界信息（实时城市天气、百科、电影/展讯/餐厅 POI 建议）。",
                properties: [
                    "query": ["type": "string", "description": "精简中文搜索词（尽量含城市名）"]
                ],
                required: ["query"]
            ),
            toolSchema(
                name: "solve_third_way",
                description: "当时间、地点、口味或预算发生冲突时，调用约束求解器计算「守住所有硬约束、只松开软偏好」的第三条路破局方案。",
                properties: [
                    "conflicting_dimensions": [
                        "type": "array",
                        "items": ["type": "string"],
                        "description": "冲突维度数组，例如 [\"place\", \"diet\"] 或 [\"time\"]"
                    ]
                ],
                required: ["conflicting_dimensions"]
            ),
            toolSchema(
                name: "vet_hard_constraints",
                description: "对拟发出的候选微信句执行确定性硬约束、雷区记忆与 AI 套话体检。",
                properties: [
                    "candidates": ["type": "array", "items": ["type": "string"], "description": "待体检的候选回复数组"]
                ],
                required: ["candidates"]
            ),
            toolSchema(
                name: "spawn_digital_twin",
                description: "派发 1:1 数字孪生子智能体：基于对方真实历史语料与档案，预演 TA 收到该草稿后的真实回复、内心 OS 与好感分变化。",
                properties: [
                    "draft": ["type": "string", "description": "要压测的候选回复原话"]
                ],
                required: ["draft"]
            ),
            toolSchema(
                name: "spawn_voice_cloner",
                description: "派发去 AI 味口癖克隆子智能体：把草稿改写成符合用户 SELF.md、Tone DNA 与 TASTE.md 的真人短句。",
                properties: [
                    "draft": ["type": "string", "description": "需要去 AI 味和口癖对齐的候选句"]
                ],
                required: ["draft"]
            ),
            toolSchema(
                name: "schedule_open_loop",
                description: "当策略建议延迟联系或跨天跟进某件事时，写入持久化的跨天闭环任务 OPEN_LOOPS（支持到点提醒与键盘浮现）。",
                properties: [
                    "title": ["type": "string", "description": "跟进事项标题（≤30字）"],
                    "suggested_line": ["type": "string", "description": "到点建议发出的开场原话"],
                    "delay_minutes": ["type": "integer", "description": "延迟多少分钟后提醒（例如 30 / 120 / 1440）"],
                    "reason": ["type": "string", "description": "简短节奏理由"]
                ],
                required: ["title", "delay_minutes"]
            )
        ]
    }

    private static func toolSchema(
        name: String,
        description: String,
        properties: [String: Any],
        required: [String]
    ) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required
                ]
            ]
        ]
    }

    static func toolDisplayTitle(for name: String) -> String {
        switch name {
        case "read_person_dossier": return "Read(DOSSIER)"
        case "update_person_dossier": return "Patch(DOSSIER)"
        case "search_chat_history": return "Grep(SESSIONS)"
        case "read_skill": return "Load(SKILL)"
        case "search_real_world": return "Web(Live)"
        case "solve_third_way": return "Solve(3rdWay)"
        case "vet_hard_constraints": return "Vet(Guard)"
        case "spawn_digital_twin": return "Subagent(Twin)"
        case "spawn_voice_cloner": return "Subagent(Voice)"
        case "schedule_open_loop": return "Schedule(Loop)"
        default: return name
        }
    }

    // MARK: - 主入口：真正的多轮自主工具循环

    /// 执行 Goutou Code 多轮自主智能体循环。
    /// - `transport == nil`：全离线执行本地工具链 + 数字孪生 + 口癖克隆 + 硬约束自审；
    /// - `transport != nil`：执行真正的 OpenAI `tools` → `tool_calls` → `role: "tool"` 多轮自主调用（不支持 `tools` 时自动降级 JSON-Action 多轮工具协议）。
    static func run(
        input: GoutouHarnessInput,
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        webFetcher: ((String) async -> String?)? = nil,
        onStepUpdate: ((GoutouHarnessTraceItem) -> Void)? = nil
    ) async -> GoutouHarnessResult {
        // 0. 停联边界绝对熔断：绝不调用任何外部工具、绝不改动档案、绝不产出对外话术！
        if input.isSuppressed {
            let blockedStep = GoutouHarnessTraceItem(
                toolName: "stop_boundary",
                displayTitle: "Guard(Stop)",
                detail: "命中停联保护边界，已熔断外联、写入与出句",
                status: .blocked,
                hop: 0
            )
            onStepUpdate?(blockedStep)
            return GoutouHarnessResult(
                answer: "当前对象处于停联保护态，已停止全部对外建议与档案变动，尊重对方边界。你仍可自由手动打字。",
                trace: [blockedStep],
                replyCards: [],
                sandboxBranches: [],
                suggestedGoal: nil,
                worldContextNote: nil,
                dossierUpdated: false,
                canUndoDossier: input.personID.map { input.workspace.canRevertDossier(personID: $0) } ?? false,
                scheduledLoop: nil,
                usedNativeTools: false,
                hopCount: 0,
                filteredUnsafeCount: 0,
                blockedReasons: ["停联保护态"]
            )
        }

        // 离线 / 无配置直走本地完整自主工具链（同样流式产出真实工具轨迹 + 数字孪生 + 去 AI 味 + 硬约束防火墙）
        guard let transport else {
            return await runOfflineToolchain(input: input, onStepUpdate: onStepUpdate)
        }

        return await runOnlineAgentLoop(
            input: input,
            transport: transport,
            webFetcher: webFetcher,
            onStepUpdate: onStepUpdate
        )
    }

    /// 便捷线上绑定（直接连接 `GoutouAIClient.performAgentTurn`）。
    @available(iOS 15.0, macOS 12.0, *)
    static func runOnline(
        config: GoutouConfig,
        input: GoutouHarnessInput,
        onStepUpdate: ((GoutouHarnessTraceItem) -> Void)? = nil
    ) async -> GoutouHarnessResult {
        guard config.isReady else {
            return await runOfflineToolchain(input: input, onStepUpdate: onStepUpdate)
        }
        return await run(
            input: input,
            transport: { req in
                await GoutouHarnessLLMClient.performAgentTurn(
                    config: config,
                    messages: req.messages,
                    tools: req.tools,
                    temperature: req.temperature,
                    maxTokens: req.maxTokens,
                    timeoutSeconds: 22
                )
            },
            webFetcher: { query in
                await GoutouAgentWebTools.fetchLiveSnippet(
                    query: query,
                    provider: input.webSearchProvider,
                    apiKey: input.webSearchAPIKey,
                    timeoutSeconds: 2.2
                )
            },
            onStepUpdate: onStepUpdate
        )
    }

    // MARK: - 在线真正多轮 Tool-Calling 主循环

    private static func runOnlineAgentLoop(
        input: GoutouHarnessInput,
        transport: @escaping (GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome,
        webFetcher: ((String) async -> String?)?,
        onStepUpdate: ((GoutouHarnessTraceItem) -> Void)?
    ) async -> GoutouHarnessResult {
        var trace: [GoutouHarnessTraceItem] = []
        var dossierUpdated = false
        var scheduledLoop: GoutouOpenLoopItem? = nil
        var latestWorldNote: String? = nil
        var twinReportsByDraft: [String: GoutouDigitalTwinReport] = [:]
        var usedNativeTools = true
        var jsonActionMode = false

        var messages: [[String: Any]] = [
            ["role": "system", "content": buildHarnessSystemPrompt(input: input, jsonActionFallback: false)],
            ["role": "user", "content": buildHarnessUserPrompt(input: input)]
        ]

        var finalRawContent: String = ""
        var hopsExecuted = 0

        hopLoop: for hop in 1...input.maxHops {
            if Task.isCancelled { break hopLoop }
            hopsExecuted = hop
            let allowToolsThisHop = (hop < input.maxHops)
            let req = GoutouHarnessTurnRequest(
                messages: messages,
                tools: (!jsonActionMode && allowToolsThisHop) ? openAIToolDefinitions : nil,
                temperature: 0.42,
                maxTokens: 2048
            )

            let outcome = await transport(req)
            switch outcome {
            case .toolsUnsupported(let detail):
                usedNativeTools = false
                jsonActionMode = true
                let step = GoutouHarnessTraceItem(
                    toolName: "protocol_switch",
                    displayTitle: "Mode(JSON-Tools)",
                    detail: "当前接口不支持原生 tools，自动切换 JSON 工具协议（\(String(detail.prefix(24)))）",
                    status: .warning,
                    hop: hop
                )
                trace.append(step)
                onStepUpdate?(step)
                // 更新 system prompt 为 JSON-Action 协议后立即继续下一跳
                messages[0] = ["role": "system", "content": buildHarnessSystemPrompt(input: input, jsonActionFallback: true)]
                continue hopLoop

            case .failure(let errMsg):
                let failStep = GoutouHarnessTraceItem(
                    toolName: "llm_error",
                    displayTitle: "Fallback(Local)",
                    detail: "在线请求暂不可用（\(String(errMsg.prefix(32)))），切本地完整工具链",
                    status: .warning,
                    hop: hop
                )
                trace.append(failStep)
                onStepUpdate?(failStep)
                var offline = await runOfflineToolchain(input: input, onStepUpdate: onStepUpdate)
                offline.trace = trace + offline.trace
                offline.usedNativeTools = false
                return offline

            case .ok(let content, let nativeCalls, let rawAssistantMsg):
                var callsToExecute = allowToolsThisHop ? nativeCalls : []
                if allowToolsThisHop && callsToExecute.isEmpty && jsonActionMode {
                    callsToExecute = parseJSONActionToolCalls(from: content)
                }

                if callsToExecute.isEmpty {
                    finalRawContent = content
                    break hopLoop
                }

                // 记录 assistant 发起的工具调用消息
                if !jsonActionMode {
                    var assistantRecord = rawAssistantMsg
                    if assistantRecord["role"] == nil { assistantRecord["role"] = "assistant" }
                    messages.append(assistantRecord)
                } else {
                    messages.append(["role": "assistant", "content": content])
                }

                // 依次执行模型自主决策的每一个工具调用（单跳最多 4 个防滥用）
                var fallbackObservations: [String] = []
                for call in callsToExecute.prefix(4) {
                    let runningStep = GoutouHarnessTraceItem(
                        toolName: call.name,
                        displayTitle: toolDisplayTitle(for: call.name),
                        detail: "执行中…",
                        status: .running,
                        hop: hop
                    )
                    onStepUpdate?(runningStep)

                    let exec = await executeSingleTool(
                        call: call,
                        input: input,
                        transport: transport,
                        webFetcher: webFetcher,
                        hop: hop
                    )
                    trace.append(exec.traceItem)
                    onStepUpdate?(exec.traceItem)
                    if exec.dossierUpdated { dossierUpdated = true }
                    if let loop = exec.scheduledLoop { scheduledLoop = loop }
                    if let note = exec.worldNote, !note.isEmpty { latestWorldNote = note }
                    if let twin = exec.twinReport { twinReportsByDraft[twin.draftTested] = twin }

                    if !jsonActionMode {
                        messages.append([
                            "role": "tool",
                            "tool_call_id": call.id,
                            "name": call.name,
                            "content": exec.toolResultJSON
                        ])
                    } else {
                        fallbackObservations.append("[\(call.name) 结果] \(exec.toolResultJSON)")
                    }
                }

                if jsonActionMode {
                    messages.append([
                        "role": "user",
                        "content": "工具执行结果如下：\n" + fallbackObservations.joined(separator: "\n") + "\n请继续调用下一个工具或直接输出最终 JSON 结论。"
                    ])
                }

                if hop == input.maxHops {
                    finalRawContent = content
                }
                continue hopLoop
            }
        }

        return finalizeOnlineOutput(
            rawContent: finalRawContent,
            input: input,
            trace: trace,
            twinReportsByDraft: twinReportsByDraft,
            dossierUpdated: dossierUpdated,
            scheduledLoop: scheduledLoop,
            worldContextNote: latestWorldNote,
            usedNativeTools: usedNativeTools,
            hopCount: hopsExecuted,
            onStepUpdate: onStepUpdate
        )
    }

    // MARK: - 10 大真实工具执行分发器

    private struct ToolExecutionResult {
        let toolResultJSON: String
        let traceItem: GoutouHarnessTraceItem
        var dossierUpdated: Bool = false
        var scheduledLoop: GoutouOpenLoopItem? = nil
        var worldNote: String? = nil
        var twinReport: GoutouDigitalTwinReport? = nil
    }

    private static func executeSingleTool(
        call: GoutouNativeToolCall,
        input: GoutouHarnessInput,
        transport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)?,
        webFetcher: ((String) async -> String?)?,
        hop: Int
    ) async -> ToolExecutionResult {
        let args = call.decodedArguments()
        let activeConstraints = mergedActiveConstraints(input: input)
        let title = toolDisplayTitle(for: call.name)

        switch call.name {
        case "read_person_dossier":
            let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
            let loops = input.workspace.loadOpenLoops(personID: input.personID)
            let recentSess = input.personID.map { input.workspace.loadSessionMessages(for: $0, limit: 12) } ?? []
            let payload: [String: Any] = [
                "person_name": dossier?.name ?? input.personName,
                "scene": dossier?.scene ?? (input.sceneHint ?? "dating"),
                "warmth_score": dossier?.warmthScore ?? input.currentScore,
                "facts": Array(((dossier?.facts ?? []) + input.memories).prefix(14)),
                "hard_constraints": activeConstraints.filter(\.isHard).map(\.label),
                "soft_constraints": activeConstraints.filter { !$0.isHard }.map(\.label),
                "shared_moments": Array((dossier?.sharedMoments ?? []).prefix(6)),
                "open_loops": loops.prefix(4).map { "\($0.title)（\($0.countdownLabel(now: input.now))）" },
                "recent_history_count": recentSess.count,
                "recent_turns": recentSess.suffix(6).map { "\($0.role == .me ? "我" : "TA"): \($0.text)" }
            ]
            let hardCount = activeConstraints.filter(\.isHard).count
            let detail = "\(dossier?.name ?? input.personName) · \(hardCount) 硬约束 · \(recentSess.count) 条历史"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(payload),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop)
            )

        case "update_person_dossier":
            guard let pid = input.personID else {
                return ToolExecutionResult(
                    toolResultJSON: encodeJSONString(["ok": false, "error": "当前联系人未绑定 UUID，暂无法写入档案"]),
                    traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: "未绑定联系人，跳过写入", status: .warning, hop: hop)
                )
            }
            let reason = (args["reason"] as? String) ?? "智能体自主补充档案"
            let addFacts = (args["add_facts"] as? [String]) ?? []
            let addMoments = (args["add_shared_moments"] as? [String]) ?? []
            let toneNotes = args["tone_notes"] as? String
            let scene = args["scene"] as? String
            var addConstraints: [GTPlanConstraintSummary] = []
            if let cLabel = (args["add_hard_constraint_label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !cLabel.isEmpty {
                let dim = (args["add_hard_constraint_dimension"] as? String) ?? "diet"
                if let dyn = GTInsightSynthesizer.extractDynamicConstraint(fromMemory: cLabel, now: input.now) {
                    addConstraints.append(dyn)
                } else {
                    addConstraints.append(GTPlanConstraintSummary(dimension: dim, label: cLabel, isHard: true))
                }
            }
            let patched = input.workspace.patchDossier(
                personID: pid,
                fallbackName: input.personName,
                reason: reason,
                addFacts: addFacts,
                addConstraints: addConstraints,
                addSharedMoments: addMoments,
                toneNotes: toneNotes,
                scene: scene,
                now: input.now
            )
            let detail = patched.changed ? "已更新「\(patched.dossier.name)」档案（可一键撤销）" : "档案已是最新，无需重复写入"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString([
                    "ok": true,
                    "changed": patched.changed,
                    "undo_available": !patched.dossier.snapshots.isEmpty,
                    "facts_count": patched.dossier.facts.count,
                    "constraints_count": patched.dossier.activeConstraints(at: input.now).count
                ]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop),
                dossierUpdated: patched.changed
            )

        case "search_chat_history":
            let q = (args["query"] as? String) ?? input.query
            let limit = (args["limit"] as? Int) ?? 6
            let hits = input.personID.map { input.workspace.searchSessionHistory(for: $0, query: q, limit: limit) } ?? []
            let lines = hits.map { "\($0.role == .me ? "我" : "TA"): \($0.text)" }
            let detail = hits.isEmpty ? "「\(String(q.prefix(10)))」无历史命中" : "命中 \(hits.count) 条跨周对话记录"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(["query": q, "hits": lines]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop)
            )

        case "read_skill":
            let topic = (args["topic"] as? String) ?? input.query
            let domain = (args["domain"] as? String) ?? input.sceneHint
            let wsSkills = input.workspace.resolveSkills(matching: topic, domainHint: domain, limit: 2)
            let routerHits = GoutouSkillRouter.shared.route(for: topic, warmthScore: input.currentScore, limit: 2)
            var blocks: [[String: Any]] = wsSkills.map { s in
                ["id": s.id, "name": s.name, "domain": s.domainLabel, "guidance": String(s.markdownBody.prefix(460))]
            }
            for doc in routerHits {
                let clipped = GoutouSkillRouter.clipAtLineBoundary(doc.promptExcerpt, maxLength: 580)
                blocks.append(["id": doc.id, "name": doc.title, "domain": doc.categoryLabel, "guidance": clipped])
            }
            let names = blocks.compactMap { $0["name"] as? String }.prefix(3).joined(separator: " + ")
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(["skills": blocks]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: names.isEmpty ? "已载入通用策略" : "按需加载：\(names)", status: .done, hop: hop)
            )

        case "search_real_world":
            let rawQ = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let effectiveQ = rawQ.isEmpty ? (GoutouAgentWebTools.extractSearchQuery(from: input.query, city: input.selfProfile.city) ?? input.query) : rawQ
            var snippet: String? = nil
            if input.enableWebSearch {
                if let webFetcher {
                    snippet = await webFetcher(effectiveQ)
                } else {
                    snippet = await GoutouAgentWebTools.fetchLiveSnippet(
                        query: effectiveQ,
                        provider: input.webSearchProvider,
                        apiKey: input.webSearchAPIKey,
                        timeoutSeconds: 2.2
                    )
                }
            }
            let ok = (snippet?.isEmpty == false)
            let detail = ok ? String(snippet!.prefix(28)) : (input.enableWebSearch ? "联网暂无结果，改用本地知识" : "未开启联网检索")
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(["query": effectiveQ, "ok": ok, "snippet": snippet ?? ""]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: ok ? .done : .warning, hop: hop),
                worldNote: snippet
            )

        case "solve_third_way":
            let dims = Set((args["conflicting_dimensions"] as? [String]) ?? ["place", "time"])
            let solved = GoutouConstraintSolver.solve(
                constraints: activeConstraints.map { $0.toPlanConstraint() },
                conflictingDimensions: dims
            )
            let resultDict: [String: Any] = [
                "stop_and_hold": solved.stopAndHold,
                "relax_dimension": solved.suggestedRelaxDimension ?? "",
                "single_question": solved.singleQuestionToAsk ?? "",
                "hard_kept": activeConstraints.filter(\.isHard).map(\.label)
            ]
            let detail = solved.stopAndHold
                ? "硬条件全撞车，建议体面缓一步"
                : "保硬松「\(solved.suggestedRelaxDimension ?? "软偏好")」"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(resultDict),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop)
            )

        case "vet_hard_constraints":
            let cands = (args["candidates"] as? [String]) ?? []
            let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
                cands,
                constraints: activeConstraints,
                memories: input.memories,
                isSuppressed: false,
                now: input.now
            )
            let report: [String: Any] = [
                "accepted": vet.accepted,
                "filtered_count": vet.filteredCount,
                "blocked_reasons": vet.vetted.compactMap(\.blockedReason)
            ]
            let detail = vet.filteredCount > 0 ? "拦截 \(vet.filteredCount) 条踩雷，放行 \(vet.accepted.count) 条" : "\(vet.accepted.count) 条全绿通过"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(report),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: vet.filteredCount > 0 ? .warning : .done, hop: hop)
            )

        case "spawn_digital_twin":
            let draft = (args["draft"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
            let history = input.personID.map { input.workspace.loadSessionMessages(for: $0, limit: 40) } ?? []
            let sim = await GoutouDigitalTwinSubagent.simulate(
                draft: draft,
                personName: input.personName,
                dossier: dossier,
                sessionHistory: history,
                constraints: activeConstraints,
                transport: transport,
                now: input.now
            )
            let deltaStr = sim.scoreDelta >= 0 ? "+\(sim.scoreDelta)" : "\(sim.scoreDelta)"
            let detail = "\(sim.verdict)（\(deltaStr)）· 她会回「\(String(sim.predictedReply.prefix(16)))」"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString([
                    "draft": sim.draftTested,
                    "predicted_reply": sim.predictedReply,
                    "inner_os": sim.innerOS,
                    "score_delta": sim.scoreDelta,
                    "verdict": sim.verdict,
                    "risk_note": sim.riskNote ?? "",
                    "better_rewrite": sim.betterRewrite ?? ""
                ]),
                traceItem: GoutouHarnessTraceItem(
                    toolName: call.name,
                    displayTitle: title,
                    detail: detail,
                    status: sim.scoreDelta < 0 ? .warning : .done,
                    hop: hop
                ),
                twinReport: sim
            )

        case "spawn_voice_cloner":
            let draft = (args["draft"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let cloned = await GoutouVoiceClonerSubagent.clone(
                draft: draft,
                selfProfile: input.selfProfile,
                tasteRules: input.tasteRules,
                toneDNA: input.toneDNA,
                transport: transport
            )
            let detail = cloned.removedCliches.isEmpty ? cloned.styleApplied : "剔除 AI 味：\(cloned.removedCliches.joined(separator: "/"))"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString([
                    "cloned_draft": cloned.clonedDraft,
                    "removed_cliches": cloned.removedCliches,
                    "style_applied": cloned.styleApplied
                ]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop)
            )

        case "schedule_open_loop":
            let loopTitle = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "跟进当前事项"
            let suggestedLine = (args["suggested_line"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let delayMins = max(1, min(14 * 1440, (args["delay_minutes"] as? Int) ?? 60))
            let reason = (args["reason"] as? String) ?? "智能体排定的黄金跟进窗口"
            let item = GoutouOpenLoopItem(
                personID: input.personID,
                personName: input.personName,
                title: loopTitle,
                suggestedLine: suggestedLine,
                triggerAt: input.now.addingTimeInterval(TimeInterval(delayMins * 60)),
                reason: reason,
                completed: false,
                createdAt: input.now,
                timeSensitive: true
            )
            input.workspace.upsertOpenLoop(item)
            let detail = "已排程「\(String(loopTitle.prefix(14)))」（\(item.countdownLabel(now: input.now))）"
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString([
                    "ok": true,
                    "loop_id": item.id.uuidString,
                    "countdown": item.countdownLabel(now: input.now)
                ]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: detail, status: .done, hop: hop),
                scheduledLoop: item
            )

        default:
            return ToolExecutionResult(
                toolResultJSON: encodeJSONString(["ok": false, "error": "未知工具 \(call.name)"]),
                traceItem: GoutouHarnessTraceItem(toolName: call.name, displayTitle: title, detail: "未知工具已忽略", status: .warning, hop: hop)
            )
        }
    }

    // MARK: - 离线完整自主工具链（无 Key / 断网同样全工具可用）

    private static func runOfflineToolchain(
        input: GoutouHarnessInput,
        onStepUpdate: ((GoutouHarnessTraceItem) -> Void)?
    ) async -> GoutouHarnessResult {
        var trace: [GoutouHarnessTraceItem] = []
        let activeConstraints = mergedActiveConstraints(input: input)
        let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
        let history = input.personID.map { input.workspace.loadSessionMessages(for: $0, limit: 40) } ?? []

        // Step 1: Read Dossier
        let readStep = GoutouHarnessTraceItem(
            toolName: "read_person_dossier",
            displayTitle: toolDisplayTitle(for: "read_person_dossier"),
            detail: "\(input.personName) · \(activeConstraints.filter(\.isHard).count) 硬约束 · \(history.count) 条历史",
            status: .done,
            hop: 1
        )
        trace.append(readStep)
        onStepUpdate?(readStep)

        // Step 2: Load Universal Skill on demand
        let matchedSkills = input.workspace.resolveSkills(matching: input.query + " " + input.publicContext, domainHint: input.sceneHint, limit: 1)
        let primarySkill = matchedSkills.first
        let skillStep = GoutouHarnessTraceItem(
            toolName: "read_skill",
            displayTitle: toolDisplayTitle(for: "read_skill"),
            detail: primarySkill.map { "按需加载：\($0.name)（\($0.domainLabel)）" } ?? "常规沟通策略",
            status: .done,
            hop: 1
        )
        trace.append(skillStep)
        onStepUpdate?(skillStep)

        // Step 3: Base ReAct Offline Synthesis + Universal Non-Dating Skill Support
        let reactInput = GTKeyboardReActInput(
            query: input.query,
            personID: input.personID,
            personName: input.personName,
            isSuppressed: false,
            currentScore: input.currentScore,
            publicContext: input.publicContext,
            memories: input.memories + (dossier?.facts ?? []),
            sharedExperiences: [],
            insight: input.insight ?? (activeConstraints.isEmpty ? nil : GTAgentInsightCapsule(constraints: activeConstraints)),
            activeSignal: input.activeSignal,
            city: input.selfProfile.city,
            tasteRules: input.tasteRules,
            selfProfileBlock: input.selfProfile.promptBlock(),
            enableWebSearch: false,
            now: input.now
        )
        let offlineReAct = GoutouKeyboardReActEngine.runOffline(input: reactInput)

        var rawCandidates = offlineReAct.suggestedLines
        var answer = offlineReAct.answer
        if let skill = primarySkill, ["workplace", "negotiation", "boundaries"].contains(skill.domain) {
            switch skill.domain {
            case "workplace":
                answer = "💼 已启用「\(skill.name)」：先给结论和影响范围，直接递上两个可执行方案让领导拍板。"
                rawCandidates = [
                    "目前核心功能已就绪，若追加这项需求预计多 2 天；方案A 先按原期上线、下版补，方案B 顺延两天一次上齐，您看优先哪边？",
                    "收到，我先评估了排期影响，今晚前把两个折中方案发您定夺"
                ]
            case "negotiation":
                answer = "🤝 已启用「\(skill.name)」：守住价格锚点，任何优惠必须绑定对方对等条件。"
                rawCandidates = [
                    "理解您的预算考量，如果能锁定长期合作或简化这两项交付，我这边可以帮您申请一个更有诚意的打包价",
                    "这个报价已经按标准交付压到很实在了，您看咱们是按原范围走，还是先聚焦最核心的两块来控预算？"
                ]
            case "boundaries":
                answer = "🛡️ 已启用「\(skill.name)」：肯定关系 + 干净利落给短理由 + 不留模糊口子。"
                rawCandidates = [
                    "挺理解你的，不过这阵子我自己的安排/资金确实都卡死了，这次实在帮不上忙，见谅哈",
                    "感谢想到我，但这块确实不太方便接手，就不耽误你进度啦"
                ]
            default:
                break
            }
        }

        // Step 4: Voice Cloner + Digital Twin + Final Hard-Constraint Firewall
        var cards: [GoutouHarnessReplyCard] = []
        let clonedLines = rawCandidates.map {
            GoutouVoiceClonerSubagent.cloneLocally(draft: $0, tasteRules: input.tasteRules, toneDNA: input.toneDNA).clonedDraft
        }
        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            clonedLines,
            constraints: activeConstraints,
            memories: input.memories + (dossier?.facts ?? []),
            isSuppressed: false,
            now: input.now
        )
        let vetStep = GoutouHarnessTraceItem(
            toolName: "vet_hard_constraints",
            displayTitle: toolDisplayTitle(for: "vet_hard_constraints"),
            detail: vet.filteredCount > 0 ? "拦截 \(vet.filteredCount) 条踩雷，放行 \(vet.accepted.count) 条" : "\(vet.accepted.count) 条均避开硬约束与套话",
            status: vet.filteredCount > 0 ? .warning : .done,
            hop: 2
        )
        trace.append(vetStep)
        onStepUpdate?(vetStep)

        for (idx, line) in vet.accepted.prefix(3).enumerated() {
            let sim = GoutouDigitalTwinSubagent.simulateLocally(
                draft: line,
                personName: input.personName,
                dossier: dossier,
                sessionHistory: history,
                constraints: activeConstraints,
                now: input.now
            )
            if idx == 0 {
                let deltaStr = sim.scoreDelta >= 0 ? "+\(sim.scoreDelta)" : "\(sim.scoreDelta)"
                let twinStep = GoutouHarnessTraceItem(
                    toolName: "spawn_digital_twin",
                    displayTitle: toolDisplayTitle(for: "spawn_digital_twin"),
                    detail: "\(sim.verdict)（\(deltaStr)）· 预计回「\(String(sim.predictedReply.prefix(14)))」",
                    status: sim.scoreDelta < 0 ? .warning : .done,
                    hop: 2
                )
                trace.append(twinStep)
                onStepUpdate?(twinStep)
            }
            cards.append(GoutouHarnessReplyCard(
                tag: idx == 0 ? "首选推荐" : "稳健备选",
                text: line,
                twinVerdict: sim.verdict,
                twinPredictedReply: sim.predictedReply,
                scoreDelta: sim.scoreDelta
            ))
        }

        return GoutouHarnessResult(
            answer: answer,
            trace: trace,
            replyCards: cards,
            sandboxBranches: offlineReAct.sandboxBranches,
            suggestedGoal: offlineReAct.suggestedGoal,
            worldContextNote: nil,
            dossierUpdated: false,
            canUndoDossier: input.personID.map { input.workspace.canRevertDossier(personID: $0) } ?? false,
            scheduledLoop: nil,
            usedNativeTools: false,
            hopCount: 2,
            filteredUnsafeCount: vet.filteredCount,
            blockedReasons: vet.vetted.compactMap(\.blockedReason)
        )
    }

    // MARK: - 最终结果解析 + 不可绕过硬约束防火墙

    private static func finalizeOnlineOutput(
        rawContent: String,
        input: GoutouHarnessInput,
        trace initialTrace: [GoutouHarnessTraceItem],
        twinReportsByDraft: [String: GoutouDigitalTwinReport],
        dossierUpdated: Bool,
        scheduledLoop: GoutouOpenLoopItem?,
        worldContextNote: String?,
        usedNativeTools: Bool,
        hopCount: Int,
        onStepUpdate: ((GoutouHarnessTraceItem) -> Void)?
    ) -> GoutouHarnessResult {
        var trace = initialTrace
        let activeConstraints = mergedActiveConstraints(input: input)
        let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
        let allMemories = input.memories + (dossier?.facts ?? [])

        var answer = ""
        var rawPairs: [(tag: String, text: String)] = []
        var branches: [String] = []
        var suggestedGoal: String? = nil

        if let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(rawContent) {
            let root = (dict["final"] as? [String: Any]) ?? dict
            answer = (root["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let cardsArr = root["reply_cards"] as? [[String: Any]] {
                for c in cardsArr {
                    let text = ((c["text"] as? String) ?? (c["reply"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let tag = ((c["tag"] as? String) ?? "推荐").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { rawPairs.append((tag.isEmpty ? "推荐" : tag, text)) }
                }
            }
            if rawPairs.isEmpty, let lines = root["suggested_lines"] as? [String] {
                for (idx, line) in lines.enumerated() {
                    let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        rawPairs.append((idx == 0 ? "首选推荐" : "备选", clean))
                    }
                }
            }
            branches = ((root["sandbox_branches"] as? [String]) ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if let g = (root["suggested_goal"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty {
                suggestedGoal = String(g.prefix(26))
            }
        }
        if answer.isEmpty {
            let stripped = GoutouHarnessLLMClient.stripThinking(rawContent).trimmingCharacters(in: .whitespacesAndNewlines)
            answer = stripped.isEmpty ? "已完成多轮工具排查与策略分析。" : String(stripped.prefix(160))
        }

        // 强制最终确定性硬约束 & 去 AI 味防火墙（即使模型忽略工具结果，也绝不能放出踩雷句！）
        let candidateTexts = rawPairs.map {
            GoutouVoiceClonerSubagent.cloneLocally(draft: $0.text, tasteRules: input.tasteRules, toneDNA: input.toneDNA).clonedDraft
        }
        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            candidateTexts,
            constraints: activeConstraints,
            memories: allMemories,
            isSuppressed: false,
            now: input.now
        )
        let acceptedSet = Set(vet.accepted)
        var finalCards: [GoutouHarnessReplyCard] = []
        for (pair, cloned) in zip(rawPairs, candidateTexts) where acceptedSet.contains(cloned) {
            let twin = twinReportsByDraft[pair.text] ?? twinReportsByDraft[cloned]
            finalCards.append(GoutouHarnessReplyCard(
                tag: pair.tag,
                text: cloned,
                twinVerdict: twin?.verdict,
                twinPredictedReply: twin?.predictedReply,
                scoreDelta: twin?.scoreDelta
            ))
            if finalCards.count >= 3 { break }
        }

        let guardStep = GoutouHarnessTraceItem(
            toolName: "final_firewall",
            displayTitle: "Vet(Firewall)",
            detail: vet.filteredCount > 0 ? "拦截 \(vet.filteredCount) 条踩雷候选，安全放行 \(finalCards.count) 条" : "最终校验全绿通过（\(finalCards.count) 条）",
            status: vet.filteredCount > 0 ? .warning : .done,
            hop: hopCount
        )
        trace.append(guardStep)
        onStepUpdate?(guardStep)

        return GoutouHarnessResult(
            answer: answer,
            trace: trace,
            replyCards: finalCards,
            sandboxBranches: Array(branches.prefix(2)),
            suggestedGoal: suggestedGoal,
            worldContextNote: worldContextNote,
            dossierUpdated: dossierUpdated,
            canUndoDossier: input.personID.map { input.workspace.canRevertDossier(personID: $0) } ?? false,
            scheduledLoop: scheduledLoop,
            usedNativeTools: usedNativeTools,
            hopCount: hopCount,
            filteredUnsafeCount: vet.filteredCount,
            blockedReasons: vet.vetted.compactMap(\.blockedReason)
        )
    }

    // MARK: - Prompt 构造 & JSON-Action 回退解析器

    private static func buildHarnessSystemPrompt(input: GoutouHarnessInput, jsonActionFallback: Bool) -> String {
        let constraints = mergedActiveConstraints(input: input)
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(constraints, now: input.now)
        let tasteBlock = input.tasteRules.isEmpty ? "" : "【用户长期品味铁律】\n" + input.tasteRules.prefix(5).map { "- \($0)" }.joined(separator: "\n")
        let dnaBlock = input.toneDNA?.promptInjectionBlock(forContext: input.query, multiBubbleEnabled: false) ?? ""

        let protocolSection: String
        if jsonActionFallback {
            protocolSection = """
            【JSON-Action 多轮工具调用协议】
            你可以通过输出严格 JSON 调用工具：
            {"tool_call":{"name":"工具名","arguments":{...}}}
            可用工具：read_person_dossier, update_person_dossier, search_chat_history, read_skill, search_real_world, solve_third_way, vet_hard_constraints, spawn_digital_twin, spawn_voice_cloner, schedule_open_loop。
            拿到足够证据后，直接输出最终严格 JSON（不要再包 tool_call）：
            {"answer":"≤110字一针见血判断与执行策略","reply_cards":[{"tag":"策略标签","text":"可直接发微信的零AI味原话"}],"sandbox_branches":["若对方积极：...","若对方推脱：..."],"suggested_goal":"若值得跨天跟进给≤18字短目标，否则空串"}
            """
        } else {
            protocolSection = """
            【自主工具调度原则（像 Claude Code 一样思考）】
            1. 需要了解人物过往/硬约束时调用 `read_person_dossier` 或 `search_chat_history`；
            2. 涉及职场/谈判/拒绝/冲突/恋爱专项策略时按需调用 `read_skill`；
            3. 用户告知新事实时主动 `update_person_dossier` 持久化；涉及延迟跟进/跨天事项时调用 `schedule_open_loop`；
            4. 关键高风险回复可派发 `spawn_digital_twin` 预演对方真实反应，不满意自行改写后再给用户；
            5. 拿到充分依据后结束工具调用，只返回最终严格 JSON（不要 Markdown 代码围栏）：
            {"answer":"≤110字一针见血判断与执行策略","reply_cards":[{"tag":"策略标签","text":"可直接发微信的零AI味原话"}],"sandbox_branches":["若对方积极：...","若对方推脱：..."],"suggested_goal":"若值得跨天跟进给≤18字短目标，否则空串"}
            """
        }

        return """
        你是「Goutou Code · 全场景自主沟通智能体」（支持恋爱、职场向上管理、商务谈判、高情商拒绝与冲突降噪）。
        铁律：绝不违背任何硬约束；绝不编造虚假事实；绝不输出油腻 AI 套话。
        \(protocolSection)
        \(constraintBlock)
        \(input.selfProfile.promptBlock())
        \(tasteBlock)
        \(dnaBlock)
        """
    }

    private static func buildHarnessUserPrompt(input: GoutouHarnessInput) -> String {
        let rt = GoutouAgentWebTools.currentRealTimeContext(city: input.selfProfile.city, now: input.now)
        let recentTurns = input.recentChatTurns.suffix(4).map { ($0.isUser ? "用户：" : "军师：") + $0.text }.joined(separator: "\n")
        return """
        当前对象：\(input.personName)（当前 \(input.currentScore)°\(input.sceneHint.map { " · 场景：\($0)" } ?? "")）
        \(rt)
        当前上下文：\(input.publicContext.isEmpty ? "（无）" : String(input.publicContext.prefix(400)))
        \(recentTurns.isEmpty ? "" : "最近私密对话：\n\(recentTurns)")
        用户指令：\(input.query)
        """
    }

    private static func parseJSONActionToolCalls(from content: String) -> [GoutouNativeToolCall] {
        guard let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content) else { return [] }
        var result: [GoutouNativeToolCall] = []

        func parseOne(_ obj: [String: Any], idx: Int) -> GoutouNativeToolCall? {
            guard let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            let argsStr: String
            if let s = obj["arguments"] as? String {
                argsStr = s
            } else if let aObj = obj["arguments"],
                      JSONSerialization.isValidJSONObject(aObj),
                      let d = try? JSONSerialization.data(withJSONObject: aObj),
                      let s = String(data: d, encoding: .utf8) {
                argsStr = s
            } else {
                argsStr = "{}"
            }
            return GoutouNativeToolCall(id: "json_call_\(idx)", name: name, argumentsJSON: argsStr)
        }

        if let single = dict["tool_call"] as? [String: Any], let call = parseOne(single, idx: 0) {
            result.append(call)
        } else if let list = dict["tool_calls"] as? [[String: Any]] {
            for (idx, item) in list.enumerated() {
                if let call = parseOne(item, idx: idx) {
                    result.append(call)
                }
            }
        }
        return result
    }

    private static func mergedActiveConstraints(input: GoutouHarnessInput) -> [GTPlanConstraintSummary] {
        let dossier = input.personID.map {
            input.workspace.loadDossier(personID: $0, fallbackName: input.personName)
        }
        let dossierConstraints = dossier?.activeConstraints(at: input.now) ?? []
        let dossierFacts = dossier?.facts ?? []
        let insightConstraints = input.insight?.constraints ?? []
        return GTInsightSynthesizer.extractVerifiableConstraints(
            messages: [],
            memories: input.memories + dossierFacts,
            modelConstraints: dossierConstraints + input.constraints + insightConstraints,
            now: input.now
        )
    }

    private static func encodeJSONString(_ dict: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
