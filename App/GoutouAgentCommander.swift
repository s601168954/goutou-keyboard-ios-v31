import Foundation
import UserNotifications

// MARK: - 狗头军师 · ReAct 工具调用超级智能体总参谋 + 全盘主动巡检引擎（v4.0.15）

struct GoutouAgentToolTrace: Codable, Equatable, Identifiable {
    let id: UUID
    var toolName: String
    var displayTitle: String
    var inputSummary: String
    var outputSummary: String
    var icon: String

    init(
        id: UUID = UUID(),
        toolName: String,
        displayTitle: String,
        inputSummary: String,
        outputSummary: String,
        icon: String
    ) {
        self.id = id
        self.toolName = toolName
        self.displayTitle = displayTitle
        self.inputSummary = inputSummary
        self.outputSummary = outputSummary
        self.icon = icon
    }
}

struct GoutouAgentChatMessage: Codable, Equatable, Identifiable {
    enum Role: String, Codable {
        case user
        case agent
    }

    let id: UUID
    var role: Role
    var content: String
    var traces: [GoutouAgentToolTrace]
    var quickReplies: [String]
    var createdMissionID: UUID?
    var timestamp: Date

    init(
        id: UUID = UUID(),
        role: Role,
        content: String,
        traces: [GoutouAgentToolTrace] = [],
        quickReplies: [String] = [],
        createdMissionID: UUID? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.traces = traces
        self.quickReplies = quickReplies
        self.createdMissionID = createdMissionID
        self.timestamp = timestamp
    }
}

struct GoutouGlobalPatrolItem: Codable, Equatable, Identifiable {
    let id: UUID
    var personName: String
    var urgencyBadge: String    // "🔥 黄金窗口" | "⏳ 控节奏延迟" | "🎯 朋友圈狙击" | "🛑 防内耗止损"
    var actionType: String
    var headline: String
    var actionDetail: String
    var waitMinutes: Int
    var readyScript: String
    var expectedOutcome: String

    init(
        id: UUID = UUID(),
        personName: String,
        urgencyBadge: String,
        actionType: String,
        headline: String,
        actionDetail: String,
        waitMinutes: Int,
        readyScript: String,
        expectedOutcome: String
    ) {
        self.id = id
        self.personName = personName
        self.urgencyBadge = urgencyBadge
        self.actionType = actionType
        self.headline = headline
        self.actionDetail = actionDetail
        self.waitMinutes = waitMinutes
        self.readyScript = readyScript
        self.expectedOutcome = expectedOutcome
    }
}

struct GoutouGlobalPatrolReport: Codable, Equatable {
    var generatedAt: Date
    var overallBrief: String
    var items: [GoutouGlobalPatrolItem]
}

private struct AgentCommanderPersistence: Codable {
    var messages: [GoutouAgentChatMessage]
    var lastPatrol: GoutouGlobalPatrolReport?
}

@MainActor
final class GoutouAgentCommander: ObservableObject {

    static let shared = GoutouAgentCommander()

    @Published private(set) var messages: [GoutouAgentChatMessage] = []
    @Published private(set) var lastPatrol: GoutouGlobalPatrolReport?
    @Published private(set) var isThinking: Bool = false
    @Published private(set) var liveStatusText: String = ""
    @Published private(set) var liveTraces: [GoutouAgentToolTrace] = []
    @Published private(set) var isPatrolling: Bool = false
    @Published var errorMessage: String?

    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("GoutouVault", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("agent_commander_v1.json")
        load()
    }

    private func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? dec.decode(AgentCommanderPersistence.self, from: data) {
            self.messages = saved.messages
            self.lastPatrol = saved.lastPatrol
        }
        if messages.isEmpty {
            messages = [
                GoutouAgentChatMessage(
                    role: .agent,
                    content: "🐶 狗头超级智能体已就位。我能自主调阅你所有人物档案、跨回合自学经验与聊天记录，还可以**直接帮你模拟对方反应、写入记忆、修改操盘方针、设节奏定时提醒，甚至把精修回复直接推送到你的微信键盘**。\n\n直接像吩咐私人军师总参谋一样对我下指令就行！"
                )
            ]
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let snap = AgentCommanderPersistence(messages: Array(messages.suffix(40)), lastPatrol: lastPatrol)
        if let data = try? enc.encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clearConversation() {
        messages = [
            GoutouAgentChatMessage(
                role: .agent,
                content: "🐶 已开启全新作战沙盘。告诉我你想攻略谁、复盘哪段聊天，或直接点上方「一键全盘关系巡检」！"
            )
        ]
        save()
    }

    // MARK: - 1. 一键全盘关系主动巡检（全面大模型统筹所有联系人，排定今日最高价值 3 大行动）

    func runGlobalPatrol() async {
        guard !isPatrolling else { return }
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            errorMessage = "请先在「设置 → AI 模型接口」配置大模型后再启动智能体巡检"
            return
        }
        isPatrolling = true
        errorMessage = nil
        defer { isPatrolling = false }

        let vault = GoutouMemoryVault.shared
        let rosterJSON = buildAllContactsDigest(vault: vault)
        let activeMissions = vault.agentMissions.filter { !$0.isCompleted }
            .map { "- [\($0.personName)] \($0.title)（\($0.countdownText())）" }
            .joined(separator: "\n")

        let system = """
        你是「狗头军师 · 顶级自主恋爱操盘总参谋」。你现在要执行【全盘关系主动巡检】：
        审视用户本地记忆库中的**全部联系人**（亲密度、阶段、沉默时长、框架主导权、最新聊天、自学复盘与止损状态），像顶级私教统筹全局一样，选出**今天最值得立刻执行或刻意忍住的 1~3 个最高价值操盘行动**！
        原则：
        1. 绝不只是“每天都要发微信”——如果某人正需要控节奏、冷冻拉扯或用朋友圈诱饵反向吸引，必须果断给出「战略留白 / 朋友圈狙击」指令；
        2. 如果某人正处黄金窗口（例如刚结束高热度对话 24~48h、或刚提到回家/出行/美食锚点），精准指出现在出手的切入话术；
        3. 如果某人呈现单向消耗/养鱼特征，明确亮红牌提示收手；
        4. 所有 `ready_script` 必须严格零 AI 味、短口语、像真人随手打的微信或极简朋友圈文案。

        只返回严格合法 JSON（不要 Markdown 围栏）：
        {
          "overall_brief": "40字以内今日全盘感情局势总评与精力分配建议",
          "items": [
            {
              "person_name": "联系人准确姓名",
              "urgency_badge": "🔥 黄金窗口|⏳ 控节奏延迟|🎯 朋友圈狙击|🛑 防内耗止损",
              "action_type": "黄金破冰|延迟回复|朋友圈狙击|邀约落地|战略冷冻",
              "headline": "18字以内行动标题",
              "action_detail": "为什么今天这么操盘、怎么做与绝不能做什么(<=60字)",
              "wait_minutes": 整数(0代表立刻执行，20代表20分钟后，180代表3小时后),
              "ready_script": "可直接发微信或发朋友圈的零AI味成品原话",
              "expected_outcome": "执行后预期达到什么心理效果(<=34字)"
            }
          ]
        }
        """

        let selfBlock = vault.selfProfile.promptBlock()
        let tasteBlock = vault.tasteMemory.promptBlock()
        let realTimeCtx = GoutouAgentWebTools.currentRealTimeContext(city: vault.selfProfile.city)
        let user = """
        【实时时空】\(realTimeCtx)（精确时间：\(Self.formattedNow())）
        \(selfBlock.isEmpty ? "" : "\(selfBlock)\n")\(tasteBlock.isEmpty ? "" : "\(tasteBlock)\n")【全部联系人实时情报汇总】
        \(rosterJSON)
        【当前进行中的定时战术任务】
        \(activeMissions.isEmpty ? "（暂无）" : activeMissions)
        """

        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user, temperature: 0.4)
            let jsonStr = Self.extractJSON(from: raw)
            guard let data = jsonStr.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                errorMessage = "巡检结果解析异常，请重试"
                return
            }
            let brief = ((dict["overall_brief"] as? String) ?? "已完成全盘关系扫描，按优先级稳步控场。").trimmingCharacters(in: .whitespacesAndNewlines)
            var parsedItems: [GoutouGlobalPatrolItem] = []
            if let rawItems = dict["items"] as? [[String: Any]] {
                for obj in rawItems.prefix(4) {
                    let name = ((obj["person_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let headline = ((obj["headline"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, !headline.isEmpty else { continue }
                    let wait: Int = {
                        if let i = obj["wait_minutes"] as? Int { return max(0, i) }
                        if let s = obj["wait_minutes"] as? String, let i = Int(s) { return max(0, i) }
                        return 0
                    }()
                    parsedItems.append(GoutouGlobalPatrolItem(
                        personName: name,
                        urgencyBadge: ((obj["urgency_badge"] as? String) ?? "🔥 黄金窗口").trimmingCharacters(in: .whitespacesAndNewlines),
                        actionType: ((obj["action_type"] as? String) ?? "黄金破冰").trimmingCharacters(in: .whitespacesAndNewlines),
                        headline: headline,
                        actionDetail: ((obj["action_detail"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        waitMinutes: wait,
                        readyScript: ((obj["ready_script"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        expectedOutcome: ((obj["expected_outcome"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    ))
                }
            }
            lastPatrol = GoutouGlobalPatrolReport(generatedAt: Date(), overallBrief: brief, items: parsedItems)
            save()
        } catch {
            errorMessage = "全盘巡检失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 2. 真正的 ReAct 自主工具调用智能体对话循环（最多 4 轮 思考→调工具→观察→精修，支持多模态图片输入 + 联网搜索）

    func sendCommand(_ rawInput: String, focusedPersonID: UUID? = nil, attachedImageJPEG: Data? = nil) async {
        let instruction = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!instruction.isEmpty || attachedImageJPEG != nil), !isThinking else { return }
        let finalInstruction = instruction.isEmpty ? "结合我附带的这张图片和人物档案，帮我拆解隐藏细节并给出最稳的实战回复方案。" : instruction
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            errorMessage = "请先在「设置 → AI 模型接口」配置大模型后再和智能体对话"
            return
        }

        let vault = GoutouMemoryVault.shared
        errorMessage = nil
        let displayUserText = attachedImageJPEG != nil ? "📷 [附带图片]\n\(finalInstruction)" : finalInstruction
        messages.append(GoutouAgentChatMessage(role: .user, content: displayUserText))
        save()

        isThinking = true
        liveTraces = []
        liveStatusText = attachedImageJPEG != nil ? "👁️ 狗头超级智能体正在看图并规划工具链…" : "🧠 狗头超级智能体正在分析局势与规划工具链…"
        defer {
            isThinking = false
            liveStatusText = ""
        }

        let focusedPerson = focusedPersonID.flatMap { id in vault.people.first(where: { $0.id == id }) } ?? vault.activePerson
        let recentHistory = messages.suffix(6).dropLast().map { msg in
            "\(msg.role == .user ? "用户" : "狗头智能体")：\(String(msg.content.prefix(240)))"
        }.joined(separator: "\n")

        let systemPrompt = """
        你是「狗头军师超级智能体 5.0（Goutou Autonomous Super-Agent）」——拥有多模态直读看图、真实本地读写、联网查现实梗/地点、对抗模拟沙盘、键盘直推与定时任务调度能力的顶级恋爱操盘总参谋。
        你不是普通问答机器人！你可以自主决定调用下列本地与联网工具（每轮最多调 1 个工具，最多连续执行 4 轮），掌握完整事实、做完对抗预演或落盘动作后再给出最终终极操盘答复！

        【你拥有的 9 项真实可执行工具】
        1. `inspect_all_contacts` — 参数 `{}`：扫描全部联系人的阶段、亲密度、沉默时长、框架主导权与止损风险。
        2. `get_contact_dossier` — 参数 `{"person_name": "姓名"}`：深度调阅某人的全部记忆、跨天剧情时间线、跨屏差分战果、最新聊天记录、自学有效招数/雷区黑名单与操盘方案。
        3. `save_memory` — 参数 `{"person_name": "姓名", "content": "具体事实/偏好/雷区", "category": "事实|偏好|关系|沟通|事件|近况", "importance": 1到5}`：真实写入该人物的本地长期记忆库。
        4. `update_operating_strategy` — 参数 `{"person_name": "姓名", "operating_thesis": "长期操盘总方针", "effective_tactic": "有效招数(可选)", "failed_tactic": "雷区打法(可选)", "emotional_hook": "情绪钩子(可选)", "frame_status": "我方主导牵引|势均力敌拉扯|我方追赶失衡·需回撤"}`：直接更新该人物的持续自学操盘大脑并同步键盘。
        5. `run_adversarial_simulation` — 参数 `{"person_name": "姓名", "draft_reply": "准备测试的微信原话"}`：启动第二大模型 1:1 克隆对方，模拟她的真实回复、内心 OS、心动/防备变化并给出必杀精修版！
        6. `push_replies_to_keyboard` — 参数 `{"person_name": "姓名", "replies": ["原话1", "原话2", "原话3"], "timing_action": "立刻回|延迟回|先晾着不回", "timing_window": "如晾20分钟再回", "subtext": "潜台词总结"}`：直接把最终成品回复推送到用户的微信键盘（用户切微信立刻多行弹出点选）！
        7. `create_timed_mission` — 参数 `{"person_name": "姓名", "title": "任务标题", "action_type": "延迟回复|朋友圈狙击|黄金破冰|邀约落地|战略冷冻", "delay_minutes": 整数分钟, "script": "到点直接发送的原话或文案", "reason": "为什么此时出手"}`：创建真实定时任务并注册 iOS 本地推送提醒，同步到键盘倒计时！
        8. `search_skill_kb` — 参数 `{"query": "心理或场景关键词"}`：检索内置 73 篇军师典籍（含 30 篇全网严选恋爱高手实战招式与正反对话库 + 43 篇心理实战指南）。
        9. `search_live_world` — 参数 `{"query": "要查的电影/餐厅/地标/热梗/节日/展览关键词"}`：实时联网查询现实世界百科/地点/热点，避免胡编乱造，让约会建议与接梗真实接地气！

        【输出协议（严格合法 JSON，绝不加 Markdown 代码块）】
        - 当你需要调用工具时，返回：
          {"mode": "tool", "thought": "简短思考为什么调用这个工具", "tool": "工具名", "args": { ...参数... }}
        - 当你已掌握充分情报并完成必要动作、准备给出最终答复时，返回：
          {"mode": "final", "answer": "结构清晰、一针见血、可直接落地的超级军师总参谋答复（含节奏/潜台词/必做禁做/预期推演）", "quick_replies": ["可直接复制或发送的零AI味原话1", "原话2", "原话3"]}

        【智能体黄金准则】
        - 提到某位具体人物或要给回复/改策略时，优先先调用 `get_contact_dossier` 或 `inspect_all_contacts` 拿真实数据，绝不瞎编！
        - 涉及真实约会去处、电影、展览、品牌、网络热梗时，善用 `search_live_world` 查实后再输出！
        - 如果用户给了想发的话或让你挑最稳的一句，主动调用 `run_adversarial_simulation` 做对抗压力测试！
        - 如果用户说「帮我推到键盘 / 记下来 / 提醒我几点发 / 改方针」，必须真正调用对应写入/推送/定时工具执行！
        - 所有输出给对方的微信原话严格零 AI 味、短口语、贴合用户的「我方人设」和「品味铁律」、绝不带客服腔与油腻词！
        """

        var scratchpad: [String] = []
        scratchpad.append("【实时时空】\(GoutouAgentWebTools.currentRealTimeContext(city: vault.selfProfile.city))（\(Self.formattedNow())）")
        let selfBlock = vault.selfProfile.promptBlock()
        if !selfBlock.isEmpty { scratchpad.append(selfBlock) }
        let tasteBlock = vault.tasteMemory.promptBlock()
        if !tasteBlock.isEmpty { scratchpad.append(tasteBlock) }
        if let fp = focusedPerson {
            scratchpad.append("【当前焦点人物】\(fp.name)（关系：\(fp.relationship.rawValue)，亲密度 \(fp.latestWarmthScore)°，记忆 \(fp.activeMemories.count) 条）")
        }
        scratchpad.append("【记忆库已有联系人】\(vault.people.map(\.name).joined(separator: "、"))")
        if !recentHistory.isEmpty {
            scratchpad.append("【近期对话上下文】\n\(recentHistory)")
        }
        scratchpad.append("【用户本次指令】\n\(finalInstruction)")

        var traces: [GoutouAgentToolTrace] = []
        var createdMissionID: UUID? = nil
        var finalAnswer: String? = nil
        var finalQuickReplies: [String] = []

        do {
            for step in 1...4 {
                let stepPrompt = scratchpad.joined(separator: "\n\n") + (
                    step == 4
                        ? "\n\n【系统提示】这是最后一轮推理，请直接返回 `{\"mode\": \"final\", ...}` 给出完整终极操盘答复。"
                        : ""
                )
                let stepImage: Data? = (step == 1 && cfg.visionEnabled) ? attachedImageJPEG : nil
                let raw = try await vault.rawQuickChat(config: cfg, system: systemPrompt, user: stepPrompt, temperature: 0.35, imageJPEGData: stepImage)
                let jsonText = Self.extractJSON(from: raw)
                guard let data = jsonText.data(using: .utf8),
                      let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    finalAnswer = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }

                let mode = ((dict["mode"] as? String) ?? "final").lowercased()
                if mode == "tool", step < 4, let toolName = dict["tool"] as? String {
                    let args = (dict["args"] as? [String: Any]) ?? [:]
                    let thought = (dict["thought"] as? String) ?? ""
                    liveStatusText = Self.liveStatusLabel(forTool: toolName, thought: thought)
                    let (trace, observation, missionID) = await executeTool(
                        name: toolName,
                        args: args,
                        vault: vault,
                        config: cfg
                    )
                    traces.append(trace)
                    liveTraces = traces
                    if let mid = missionID { createdMissionID = mid }
                    scratchpad.append("【第 \(step) 步工具调用】\(toolName)\n思考：\(thought)\n返回观测结果：\n\(observation)")
                    continue
                }

                finalAnswer = ((dict["answer"] as? String) ?? (dict["reply"] as? String) ?? raw)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let qr = dict["quick_replies"] as? [String] {
                    finalQuickReplies = qr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                }
                break
            }

            let agentReply = GoutouAgentChatMessage(
                role: .agent,
                content: finalAnswer?.isEmpty == false ? finalAnswer! : "已完成分析，请查看上方工具执行轨迹。",
                traces: traces,
                quickReplies: Array(finalQuickReplies.prefix(4)),
                createdMissionID: createdMissionID
            )
            messages.append(agentReply)
            save()
        } catch {
            errorMessage = "智能体思考中断：\(error.localizedDescription)"
        }
    }

    // MARK: - 3. 真实本地工具执行器

    private func executeTool(
        name: String,
        args: [String: Any],
        vault: GoutouMemoryVault,
        config: GoutouConfig
    ) async -> (trace: GoutouAgentToolTrace, observation: String, missionID: UUID?) {
        func str(_ key: String) -> String {
            (args[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        switch name {
        case "inspect_all_contacts":
            let digest = buildAllContactsDigest(vault: vault)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "全盘扫描全部联系人档案",
                inputSummary: "共 \(vault.people.count) 位人物",
                outputSummary: "已读取各人物亲密度、阶段、沉默时长与框架状态",
                icon: "person.3.sequence.fill"
            )
            return (trace, digest, nil)

        case "get_contact_dossier":
            let targetName = str("person_name")
            let person = resolvePerson(named: targetName, in: vault)
            guard let p = person else {
                let trace = GoutouAgentToolTrace(
                    toolName: name,
                    displayTitle: "调阅人物档案",
                    inputSummary: targetName,
                    outputSummary: "未找到「\(targetName)」，现有：\(vault.people.map(\.name).joined(separator: "、"))",
                    icon: "doc.text.magnifyingglass"
                )
                return (trace, "未找到名为「\(targetName)」的联系人。可用联系人：\(vault.people.map(\.name).joined(separator: "、"))", nil)
            }
            let dossier = buildContactDossier(p)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "深度调阅「\(p.name)」情报大脑",
                inputSummary: "\(p.activeMemories.count) 条记忆 · \(p.sessions.count) 次聊天",
                outputSummary: "亲密度 \(p.latestWarmthScore)° · \(p.lovePlaybook?.stage.rawValue ?? "S1 破冰")",
                icon: "brain.head.profile"
            )
            return (trace, dossier, nil)

        case "save_memory":
            let targetName = str("person_name")
            let content = str("content")
            let cat = VaultMemoryCategory.parse(str("category"))
            let imp = (args["importance"] as? Int) ?? 4
            let person = resolvePerson(named: targetName, in: vault) ?? vault.findOrCreatePerson(named: targetName)
            guard !content.isEmpty else {
                return (
                    GoutouAgentToolTrace(toolName: name, displayTitle: "写入长期记忆", inputSummary: targetName, outputSummary: "内容为空已跳过", icon: "tray.and.arrow.down"),
                    "内容为空未写入", nil
                )
            }
            _ = vault.addMemory(to: person.id, content: content, category: cat, importance: imp, source: .aiAuto)
            vault.syncPrefsAndPersonToKeyboard(person: vault.people.first(where: { $0.id == person.id }))
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "写入「\(person.name)」长期记忆",
                inputSummary: "[\(cat.rawValue)] \(content)",
                outputSummary: "已持久落盘并同步键盘",
                icon: "square.and.arrow.down.fill"
            )
            return (trace, "成功将「\(content)」写入「\(person.name)」的本地记忆库（分类：\(cat.rawValue)）。", nil)

        case "update_operating_strategy":
            let targetName = str("person_name")
            guard let person = resolvePerson(named: targetName, in: vault),
                  let idx = vault.people.firstIndex(where: { $0.id == person.id }) else {
                return (
                    GoutouAgentToolTrace(toolName: name, displayTitle: "更新操盘大脑", inputSummary: targetName, outputSummary: "未找到联系人", icon: "slider.horizontal.3"),
                    "未找到名为「\(targetName)」的联系人。", nil
                )
            }
            var updated = vault.people[idx]
            var pb = updated.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
                personName: updated.name,
                memories: updated.activeMemories.map(\.content),
                warmthScore: updated.latestWarmthScore
            )
            var plan = pb.agentPlan ?? GoutouAgentOperationPlan()
            let addEff = str("effective_tactic")
            let addFail = str("failed_tactic")
            let addHook = str("emotional_hook")
            let incomingSL = GoutouAgentSelfLearning(
                frameStatus: str("frame_status"),
                operatingThesis: str("operating_thesis"),
                lastTurnReview: "总参谋智能体已主动校准操盘方针",
                effectiveTactics: addEff.isEmpty ? [] : [addEff],
                failedTactics: addFail.isEmpty ? [] : [addFail],
                emotionalHooks: addHook.isEmpty ? [] : [addHook]
            )
            plan.selfLearning = plan.selfLearning.merged(with: incomingSL)
            pb.agentPlan = plan
            updated.lovePlaybook = pb
            vault.updatePerson(updated)
            vault.syncPrefsAndPersonToKeyboard(person: updated)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "进化「\(updated.name)」自学操盘大脑",
                inputSummary: str("operating_thesis").isEmpty ? "更新招数/雷区经验" : str("operating_thesis"),
                outputSummary: "已落盘并同步至微信键盘「操盘」页",
                icon: "cpu.fill"
            )
            return (trace, "已更新「\(updated.name)」的持续运营大脑（框架：\(plan.selfLearning.frameStatus)，方针：\(plan.selfLearning.operatingThesis)）。", nil)

        case "run_adversarial_simulation":
            let targetName = str("person_name")
            let draft = str("draft_reply")
            let person = resolvePerson(named: targetName, in: vault)
            let pName = person?.name ?? (targetName.isEmpty ? "对方" : targetName)
            let mems = person?.activeMemories.map(\.content) ?? []
            let recentMsgs = person?.sessions.first?.messages.suffix(12) ?? []
            let recentChat = recentMsgs.map { "\($0.role == .me ? "我" : "对方"): \($0.text)" }.joined(separator: "\n")
            let myTexts = recentMsgs.filter { $0.role == .me }.map(\.text)
            let prompts = GoutouAdversarialSimulation.buildPrompt(
                personName: pName,
                relationship: person?.relationship.rawValue ?? "重点对象",
                memories: mems,
                recentChat: recentChat,
                selfLearning: person?.lovePlaybook?.agentPlan?.selfLearning,
                voiceMirror: GoutouToneDNA.liveVoiceMirrorBlock(fromMyRecentMessages: myTexts),
                dnaBlock: vault.toneDNA.promptInjectionBlock(forContext: draft, multiBubbleEnabled: vault.keyboardPrefs.multiBubbleEnabled),
                draft: draft
            )
            do {
                let raw = try await vault.rawQuickChat(config: config, system: prompts.system, user: prompts.user, temperature: 0.45)
                let jsonStr = Self.extractJSON(from: raw)
                if let data = jsonStr.data(using: .utf8),
                   let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let sim = GoutouAdversarialSimulation.parse(from: d, draft: draft) {
                    let summary = "\(sim.verdictBadge) · 心动\(sim.attractionDelta >= 0 ? "+" : "")\(sim.attractionDelta) / 防备\(sim.defenseDelta >= 0 ? "+" : "")\(sim.defenseDelta)"
                    let trace = GoutouAgentToolTrace(
                        toolName: name,
                        displayTitle: "⚔️ 对抗克隆「\(pName)」压力测试",
                        inputSummary: "试发：「\(draft)」",
                        outputSummary: summary,
                        icon: "bolt.shield.fill"
                    )
                    let obs = """
                    【对抗模拟结果】
                    - 判定：\(sim.verdictBadge)（心动变化 \(sim.attractionDelta)，防备变化 \(sim.defenseDelta)）
                    - 模拟她大概率回复：「\(sim.predictedReply)」
                    - 她真实内心 OS：「\(sim.innerMonologue)」
                    - 质检诊断：\(sim.critique)
                    - 推荐必杀精修版：「\(sim.upgradedReply)」
                    """
                    return (trace, obs, nil)
                }
            } catch {
                // fall through to failure observation
            }
            return (
                GoutouAgentToolTrace(toolName: name, displayTitle: "对抗克隆预演", inputSummary: draft, outputSummary: "模拟请求波动，已退回主推理", icon: "bolt.shield"),
                "对抗模拟暂时超时，请直接依据档案和心理学规律评估。", nil
            )

        case "push_replies_to_keyboard":
            let targetName = str("person_name")
            let rawReplies = (args["replies"] as? [String])?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } ?? []
            let person = resolvePerson(named: targetName, in: vault)
            let pName = person?.name ?? (targetName.isEmpty ? "狗头军师" : targetName)
            let timingAction = str("timing_action")
            let timingWindow = str("timing_window")
            let subtext = str("subtext")

            var syncedPerson = person
            if var p = syncedPerson {
                var pb = p.lovePlaybook ?? GoutouLovePlaybookEngine.localBaseline(
                    personName: p.name, memories: p.activeMemories.map(\.content), warmthScore: p.latestWarmthScore
                )
                var plan = pb.agentPlan ?? GoutouAgentOperationPlan()
                if !timingAction.isEmpty || !timingWindow.isEmpty {
                    plan.timing = GoutouAgentTimingVerdict(
                        action: timingAction.isEmpty ? plan.timing.action : timingAction,
                        waitWindow: timingWindow.isEmpty ? plan.timing.waitWindow : timingWindow,
                        shouldReplyNow: !timingAction.contains("不回"),
                        reason: plan.timing.reason.isEmpty ? "总参谋智能体已推送实时节奏指令" : plan.timing.reason
                    )
                }
                if !subtext.isEmpty {
                    plan.subtextRead.hiddenThought = subtext
                }
                pb.agentPlan = plan
                p.lovePlaybook = pb
                vault.updatePerson(p)
                syncedPerson = p
            }

            let opts = GoutouLovePlaybookEngine.parseReplyOptions(from: [:], fallbackReplies: rawReplies)
            let packet = GoutouSmartReplyPacket(
                personName: pName,
                analysis: "狗头超级智能体已定制 \(rawReplies.count) 行方案",
                tone: timingAction.isEmpty ? "总参谋直推" : timingAction,
                replies: Array(rawReplies.prefix(6)),
                messages: syncedPerson?.sessions.first?.messages ?? [],
                generatedAt: Date(),
                fingerprint: UUID().uuidString,
                subtext: subtext.isEmpty ? nil : subtext,
                replyOptions: opts
            )
            vault.syncPrefsAndPersonToKeyboard(person: syncedPerson, smartReply: packet)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "⌨️ 直推 \(rawReplies.count) 条方案到微信键盘",
                inputSummary: "对象：\(pName)",
                outputSummary: "切回微信即可自动弹出多行点选",
                icon: "keyboard.badge.ellipsis"
            )
            return (trace, "已成功把 \(rawReplies.count) 条回复与节奏指令推送到「\(pName)」的微信键盘！", nil)

        case "create_timed_mission":
            let targetName = str("person_name")
            let title = str("title").isEmpty ? "节奏出手提醒" : str("title")
            let actionType = str("action_type").isEmpty ? "延迟回复" : str("action_type")
            let delayMins: Int = {
                if let i = args["delay_minutes"] as? Int { return max(1, min(10080, i)) }
                if let s = args["delay_minutes"] as? String, let i = Int(s) { return max(1, min(10080, i)) }
                return 20
            }()
            let script = str("script")
            let reason = str("reason")
            let mission = GoutouAgentMission(
                personName: targetName.isEmpty ? (vault.activePerson?.name ?? "对方") : targetName,
                title: title,
                actionType: actionType,
                scheduledAt: Date().addingTimeInterval(TimeInterval(delayMins * 60)),
                script: script,
                reason: reason
            )
            vault.addAgentMission(mission)
            Self.scheduleLocalNotification(for: mission)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "⏰ 注册定时战术提醒（\(delayMins) 分钟后）",
                inputSummary: "[\(mission.personName)] \(title)",
                outputSummary: "已写入定时任务并注册系统通知 + 同步键盘",
                icon: "bell.badge.fill"
            )
            return (trace, "已创建定时战术任务：\(delayMins) 分钟后系统推送提醒你对「\(mission.personName)」执行「\(title)」，备好话术：「\(script)」。", mission.id)

        case "search_skill_kb":
            let query = str("query")
            let routed = GoutouSkillRouter.shared.routedPromptSupplement(for: query, maxDocs: 2)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "📚 检索 73 篇军师实战典籍",
                inputSummary: query,
                outputSummary: routed.titles.isEmpty ? "无强匹配专题" : "命中：\(routed.titles.joined(separator: " / "))",
                icon: "books.vertical.fill"
            )
            return (trace, routed.promptBlock.isEmpty ? "未命中特定专题，可结合通用两性心理框架推理。" : routed.promptBlock, nil)

        case "search_live_world":
            let query = str("query")
            let snippet = await GoutouAgentWebTools.fetchLiveSnippet(query: query, timeoutSeconds: 2.5)
            let trace = GoutouAgentToolTrace(
                toolName: name,
                displayTitle: "🌐 实时联网查询现实世界情报",
                inputSummary: query,
                outputSummary: snippet == nil ? "暂未查到精确条目（将结合常识作答）" : String(snippet!.prefix(55)),
                icon: "globe.asia.australia.fill"
            )
            return (trace, snippet ?? "未查到直接百科结果，请结合用户城市与现实常识自然建议，不要编造假店名。", nil)

        default:
            return (
                GoutouAgentToolTrace(toolName: name, displayTitle: "未知工具", inputSummary: name, outputSummary: "已忽略", icon: "questionmark.circle"),
                "不支持的工具名：\(name)", nil
            )
        }
    }

    // MARK: - 4. 将巡检条目一键转为定时任务 / 推键盘 + iOS 本地通知调度

    func adoptPatrolItemAsMission(_ item: GoutouGlobalPatrolItem) -> GoutouAgentMission {
        let mission = GoutouAgentMission(
            personName: item.personName,
            title: item.headline,
            actionType: item.actionType,
            scheduledAt: Date().addingTimeInterval(TimeInterval(item.waitMinutes * 60)),
            script: item.readyScript,
            reason: item.actionDetail
        )
        GoutouMemoryVault.shared.addAgentMission(mission)
        if item.waitMinutes >= 1 {
            Self.scheduleLocalNotification(for: mission)
        }
        return mission
    }

    func pushPatrolItemToKeyboard(_ item: GoutouGlobalPatrolItem) {
        let vault = GoutouMemoryVault.shared
        let person = resolvePerson(named: item.personName, in: vault)
        let packet = GoutouSmartReplyPacket(
            personName: person?.name ?? item.personName,
            analysis: item.headline,
            tone: item.urgencyBadge,
            replies: [item.readyScript],
            messages: person?.sessions.first?.messages ?? [],
            generatedAt: Date(),
            fingerprint: UUID().uuidString,
            subtext: item.actionDetail,
            replyOptions: [GoutouAgentReplyOption(tag: item.actionType, text: item.readyScript, expectedReaction: item.expectedOutcome)]
        )
        vault.syncPrefsAndPersonToKeyboard(person: person, smartReply: packet)
    }

    static func scheduleLocalNotification(for mission: GoutouAgentMission) {
        let interval = mission.scheduledAt.timeIntervalSinceNow
        guard interval >= 30 else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "🐶 狗头智能体出手提醒 · \(mission.personName)"
            content.subtitle = "\(mission.actionType) · \(mission.title)"
            content.body = mission.script.isEmpty ? mission.reason : "建议直接发送：「\(mission.script)」"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(identifier: "goutou.mission.\(mission.id.uuidString)", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }
    }

    // MARK: - 辅助工具

    private func resolvePerson(named raw: String, in vault: GoutouMemoryVault) -> VaultPerson? {
        let clean = GoutouContactNameSanitizer.clean(raw).lowercased()
        guard !clean.isEmpty else { return vault.activePerson }
        if let exact = vault.people.first(where: { GoutouContactNameSanitizer.clean($0.name).lowercased() == clean }) {
            return exact
        }
        return vault.people.first(where: { $0.name.lowercased().contains(clean) || clean.contains($0.name.lowercased()) })
    }

    private func buildAllContactsDigest(vault: GoutouMemoryVault) -> String {
        let now = Date()
        return vault.people.prefix(12).map { p in
            let hoursSince = Int(max(0, now.timeIntervalSince(p.updatedAt)) / 3600)
            let stage = p.lovePlaybook?.stage.rawValue ?? "S1 破冰"
            let frame = p.lovePlaybook?.agentPlan?.selfLearning.frameStatus ?? "待评估"
            let sl = p.lovePlaybook?.stopLoss.badge ?? "推进健康"
            let lastMsg = p.latestChatSession?.messages.last.map { "\($0.role == .me ? "我" : "对方"):\($0.text)" } ?? "暂无聊天"
            let memSample = p.activeMemories.prefix(3).map(\.content).joined(separator: "；")
            return "• \(p.name)（\(p.relationship.rawValue)）| 亲密度 \(p.latestWarmthScore)°(\(stage)) | 距上次互动 \(hoursSince)小时 | 框架：\(frame) | 状态：\(sl) | 最新一句：\(lastMsg) | 关键记忆：\(memSample.isEmpty ? "无" : memSample)"
        }.joined(separator: "\n")
    }

    private func buildContactDossier(_ p: VaultPerson) -> String {
        var lines: [String] = [
            "姓名：\(p.name)（关系：\(p.relationship.rawValue)，风格：\(p.toneStyle.rawValue)，亲密度：\(p.latestWarmthScore)°）",
        ]
        if !p.note.isEmpty { lines.append("备注：\(p.note)") }
        let mems = p.activeMemories.prefix(15).map { "- [\($0.category.rawValue)] \($0.content)" }.joined(separator: "\n")
        lines.append("长期记忆：\n\(mems.isEmpty ? "（暂无）" : mems)")
        if let sl = p.lovePlaybook?.agentPlan?.selfLearning {
            lines.append("自学运营大脑：框架=\(sl.frameStatus) | 总方针=\(sl.operatingThesis) | 上轮复盘=\(sl.lastTurnReview) | 有效招数=\(sl.effectiveTactics.joined(separator: "、")) | 雷区打法=\(sl.failedTactics.joined(separator: "、")) | 情绪钩子=\(sl.emotionalHooks.joined(separator: "、"))")
        }
        if let story = p.storyline?.promptBlock(), !story.isEmpty {
            lines.append(story)
        }
        if let diff = p.lastTurnDiff?.promptBlock(), !diff.isEmpty {
            lines.append(diff)
        }
        if let latest = p.latestChatSession {
            let transcript = latest.messages.suffix(12).map { "\($0.role == .me ? "我" : "对方"): \($0.text)" }.joined(separator: "\n")
            lines.append("最近一次聊天（按时间从旧到新）：\n\(transcript)")
        }
        return lines.joined(separator: "\n")
    }

    private static func liveStatusLabel(forTool name: String, thought: String) -> String {
        switch name {
        case "inspect_all_contacts": return "🛰️ 正在扫描全部联系人局势…"
        case "get_contact_dossier": return "🧠 正在深度调阅人物记忆与自学大脑…"
        case "save_memory": return "💾 正在把新情报错位去重写入本地记忆库…"
        case "update_operating_strategy": return "🧬 正在迭代升级人物持续运营方针…"
        case "run_adversarial_simulation": return "⚔️ 正在克隆对方启动双核对抗压力测试…"
        case "push_replies_to_keyboard": return "⌨️ 正在把精修回复直推到微信键盘…"
        case "create_timed_mission": return "⏰ 正在设定节奏倒计时与系统出手提醒…"
        case "search_skill_kb": return "📚 正在检索 73 篇军师实战典籍…"
        case "search_live_world": return "🌐 正在实时联网检索现实世界地点与热梗…"
        default: return thought.isEmpty ? "🧠 智能体正在深度推理…" : "🧠 \(String(thought.prefix(24)))…"
        }
    }

    private static func formattedNow() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd HH:mm (EEEE)"
        return fmt.string(from: Date())
    }

    private static func extractJSON(from raw: String) -> String {
        var text = raw
        if let start = text.range(of: "<think>"), let end = text.range(of: "</think>") {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        if let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") {
            return String(text[first...last])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
