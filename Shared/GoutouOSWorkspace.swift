import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif

// MARK: - 狗头军师 v5.0.6 · GoutouOS App Group 共享工作区 + <5ms Darwin 跨进程通知总线（纯 Foundation，0 UIKit）
//
// 让宿主 App、后台识屏 AppIntent 与微信键盘扩展彻底告别 8KB/300s 剪贴板瓶颈，
// 共享同一套透明、可审计、可一键撤回（Snapshot Undo）的文件系统大脑：
//   GoutouOS/
//   ├── SELF.md                          // 用户真实档案 + Tone DNA 摘要
//   ├── TASTE.md                         // 长期沟通品味铁律
//   ├── OPEN_LOOPS.json                  // 跨天未完闭环 & 时效提醒任务
//   ├── LIVE_STATE.json                  // <5ms App Group 零剪贴板直连实时状态
//   ├── SKILLS/<id>.json + .md           // 通用社交/职场/谈判/恋爱可插拔技能库
//   └── people/<uuid>/
//       ├── DOSSIER.json                 // 结构化人物活体档案（含快照栈支持一键撤销）
//       ├── DOSSIER.md                   // 人类可读可编辑的 Markdown 镜像
//       └── SESSIONS.jsonl               // 跨周全量对话日志（支持语义/词面检索与数字孪生采样）
//
// 安全红线：任何 API Key、Bearer Token 或私有凭据绝不写入 GoutouOS/（密钥严格留存共享 Keychain）。

// MARK: - 1. <5ms Darwin 跨进程通知总线（无轮询、无剪贴板污染、自动注销防泄漏）

enum GoutouDarwinIPC {
    enum Event: String, CaseIterable {
        case liveStateChanged = "com.goutou.os.live_state_changed"
        case dossierChanged = "com.goutou.os.dossier_changed"
        case openLoopsChanged = "com.goutou.os.open_loops_changed"
        case deltaChanged = "com.goutou.os.delta_changed"
    }

    final class ObserverToken {
        private let event: Event
        private let id: UUID
        private var invalidated = false

        fileprivate init(event: Event, id: UUID) {
            self.event = event
            self.id = id
        }

        func invalidate() {
            guard !invalidated else { return }
            invalidated = true
            GoutouDarwinIPC.removeObserver(event: event, id: id)
        }

        deinit {
            invalidate()
        }
    }

    private static let lock = NSLock()
    private static var handlers: [String: [UUID: () -> Void]] = [:]
    private static var registeredNames: Set<String> = []

    static func post(_ event: Event) {
        #if canImport(CoreFoundation)
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(event.rawValue as CFString),
            nil,
            nil,
            true
        )
        #endif
    }

    static func observe(_ event: Event, handler: @escaping () -> Void) -> ObserverToken {
        let id = UUID()
        let name = event.rawValue
        var shouldRegisterCF = false

        lock.lock()
        var bucket = handlers[name] ?? [:]
        bucket[id] = handler
        handlers[name] = bucket
        if !registeredNames.contains(name) {
            registeredNames.insert(name)
            shouldRegisterCF = true
        }
        lock.unlock()

        #if canImport(CoreFoundation)
        if shouldRegisterCF {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(
                center,
                nil,
                { _, _, rawName, _, _ in
                    guard let rawName else { return }
                    let key = rawName.rawValue as String
                    GoutouDarwinIPC.dispatch(name: key)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        #endif

        return ObserverToken(event: event, id: id)
    }

    private static func removeObserver(event: Event, id: UUID) {
        let name = event.rawValue
        lock.lock()
        handlers[name]?[id] = nil
        if handlers[name]?.isEmpty == true {
            handlers.removeValue(forKey: name)
        }
        lock.unlock()
    }

    fileprivate static func dispatch(name: String) {
        lock.lock()
        let callbacks = Array((handlers[name] ?? [:]).values)
        lock.unlock()
        guard !callbacks.isEmpty else { return }
        DispatchQueue.main.async {
            for cb in callbacks {
                cb()
            }
        }
    }
}

// MARK: - 2. 活体数据结构（人物档案 + 撤销快照 + 全量会话日志 + 跨天闭环 + 通用场景技能）

struct GoutouDossierSnapshot: Codable, Equatable, Identifiable {
    let id: UUID
    let savedAt: Date
    let reason: String
    let facts: [String]
    let constraints: [GTPlanConstraintSummary]
    let sharedMoments: [String]
    let toneNotes: String
    let scene: String

    init(
        id: UUID = UUID(),
        savedAt: Date = Date(),
        reason: String,
        facts: [String],
        constraints: [GTPlanConstraintSummary],
        sharedMoments: [String],
        toneNotes: String,
        scene: String
    ) {
        self.id = id
        self.savedAt = savedAt
        self.reason = reason
        self.facts = facts
        self.constraints = constraints
        self.sharedMoments = sharedMoments
        self.toneNotes = toneNotes
        self.scene = scene
    }
}

struct GoutouPersonDossier: Codable, Equatable, Identifiable {
    var id: UUID { personID }
    let personID: UUID
    var name: String
    /// 场景分类："general" | "dating" | "workplace" | "negotiation" | "friendship" | "family"
    var scene: String
    var relationshipLabel: String
    var warmthScore: Int
    var facts: [String]
    var constraints: [GTPlanConstraintSummary]
    var sharedMoments: [String]
    var toneNotes: String
    var updatedAt: Date
    var snapshots: [GoutouDossierSnapshot]

    init(
        personID: UUID,
        name: String,
        scene: String = "general",
        relationshipLabel: String = "普通熟人",
        warmthScore: Int = 20,
        facts: [String] = [],
        constraints: [GTPlanConstraintSummary] = [],
        sharedMoments: [String] = [],
        toneNotes: String = "",
        updatedAt: Date = Date(),
        snapshots: [GoutouDossierSnapshot] = []
    ) {
        self.personID = personID
        self.name = name
        self.scene = scene
        self.relationshipLabel = relationshipLabel
        self.warmthScore = warmthScore
        self.facts = facts
        self.constraints = constraints
        self.sharedMoments = sharedMoments
        self.toneNotes = toneNotes
        self.updatedAt = updatedAt
        self.snapshots = snapshots
    }

    var sceneDisplayTitle: String {
        switch scene {
        case "dating": return "恋爱推进"
        case "workplace": return "职场沟通"
        case "negotiation": return "谈判报价"
        case "friendship": return "朋友熟人"
        case "family": return "家人亲友"
        default: return "普通熟人"
        }
    }

    func activeConstraints(at now: Date = Date()) -> [GTPlanConstraintSummary] {
        constraints.filter { !$0.isExpired(at: now) }
    }

    /// 渲染人类可读可检查的 `DOSSIER.md` 镜像。
    func renderMarkdown(now: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"

        var lines: [String] = [
            "# \(name) — 活体档案（DOSSIER）",
            "",
            "- 场景：\(sceneDisplayTitle)（`\(scene)`）",
            "- 关系状态：\(relationshipLabel) · 亲密/信任度 \(warmthScore)°",
            "- 最后更新：\(fmt.string(from: updatedAt))",
            "- 可撤回快照：\(snapshots.count) 个",
            ""
        ]

        let activeC = activeConstraints(at: now)
        lines.append("## 约束与红线（Constraints）")
        if activeC.isEmpty {
            lines.append("- （暂无记录）")
        } else {
            for c in activeC {
                let tag = c.isHard ? "🔒 硬约束" : "💡 软偏好"
                let trig = (c.triggerTerms?.isEmpty == false) ? "（触发词：\(c.triggerTerms!.joined(separator: "/"))）" : ""
                lines.append("- [\(tag)] (\(c.dimension)) \(c.label)\(trig)")
            }
        }
        lines.append("")

        lines.append("## 核实事实与偏好（Facts）")
        if facts.isEmpty {
            lines.append("- （暂无记录）")
        } else {
            for f in facts {
                lines.append("- \(f)")
            }
        }
        lines.append("")

        lines.append("## 双方共享经历（Shared Moments）")
        if sharedMoments.isEmpty {
            lines.append("- （暂无记录）")
        } else {
            for m in sharedMoments {
                lines.append("- \(m)")
            }
        }
        lines.append("")

        lines.append("## 对方语气与节奏观察（Tone Notes）")
        lines.append(toneNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（待积累更多对话样本）" : toneNotes)
        return lines.joined(separator: "\n")
    }
}

struct GoutouSessionLogEntry: Codable, Equatable, Identifiable {
    let id: UUID
    let timestamp: Date
    let role: GoutouChatRole
    let text: String
    let source: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        role: GoutouChatRole,
        text: String,
        source: String = "scan"
    ) {
        self.id = id
        self.timestamp = timestamp
        self.role = role
        self.text = text
        self.source = source
    }
}

struct GoutouOpenLoopItem: Codable, Equatable, Identifiable {
    let id: UUID
    var personID: UUID?
    var personName: String
    var title: String
    var suggestedLine: String
    var triggerAt: Date
    var reason: String
    var completed: Bool
    var createdAt: Date
    var timeSensitive: Bool

    init(
        id: UUID = UUID(),
        personID: UUID? = nil,
        personName: String,
        title: String,
        suggestedLine: String = "",
        triggerAt: Date,
        reason: String = "",
        completed: Bool = false,
        createdAt: Date = Date(),
        timeSensitive: Bool = true
    ) {
        self.id = id
        self.personID = personID
        self.personName = personName
        self.title = title
        self.suggestedLine = suggestedLine
        self.triggerAt = triggerAt
        self.reason = reason
        self.completed = completed
        self.createdAt = createdAt
        self.timeSensitive = timeSensitive
    }

    func isDue(at now: Date = Date()) -> Bool {
        !completed && triggerAt <= now
    }

    func countdownLabel(now: Date = Date()) -> String {
        if completed { return "已完成" }
        let sec = Int(triggerAt.timeIntervalSince(now))
        if sec <= 0 { return "已到点 · 建议跟进" }
        if sec < 3600 {
            return "\(max(1, (sec + 59) / 60)) 分钟后"
        }
        let hours = sec / 3600
        if hours < 24 {
            return "\(hours) 小时后"
        }
        return "\(hours / 24) 天后"
    }
}

struct GoutouWorkspaceSkill: Codable, Equatable, Identifiable {
    let id: String
    var name: String
    /// "dating" | "workplace" | "negotiation" | "boundaries" | "general"
    var domain: String
    var triggers: [String]
    var summary: String
    var markdownBody: String
    var isBuiltIn: Bool
    var enabled: Bool

    init(
        id: String,
        name: String,
        domain: String,
        triggers: [String],
        summary: String,
        markdownBody: String,
        isBuiltIn: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.domain = domain
        self.triggers = triggers
        self.summary = summary
        self.markdownBody = markdownBody
        self.isBuiltIn = isBuiltIn
        self.enabled = enabled
    }

    var domainLabel: String {
        switch domain {
        case "dating": return "恋爱推进"
        case "workplace": return "职场沟通"
        case "negotiation": return "谈判报价"
        case "boundaries": return "体面拒绝"
        default: return "通用社交"
        }
    }

    static let builtInUniversalSkills: [GoutouWorkspaceSkill] = [
        GoutouWorkspaceSkill(
            id: "builtin.dating.push_pull",
            name: "暧昧拉扯与低压力邀约",
            domain: "dating",
            triggers: ["暧昧", "推拉", "约", "见面", "升温", "冷淡", "约会", "吃什么"],
            summary: "稳住低需求感，用具体省心的二选一代替抽象追问。",
            markdownBody: """
            # 暧昧拉扯与低压力邀约
            1. 绝不连环反问（一次最多抛 1 个轻量钩子）。
            2. 邀约优先给「省心二选一」+ 退路台阶，避免把做决定的负担丢给对方。
            3. 先守住所有饮食/作息硬约束，再用 1 句轻松带画面感的话收尾。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.workplace.upward",
            name: "职场向上管理与汇报",
            domain: "workplace",
            triggers: ["老板", "领导", "上级", "汇报", "需求", "延期", "加班", "项目", "同事", "甲方", "对齐"],
            summary: "结论先行 + 风险前置 + 带两个可执行方案让领导做选择题。",
            markdownBody: """
            # 职场向上管理与汇报
            1. 禁止空泛甩锅或情绪化抱怨，第一句先给明确状态结论。
            2. 若遇延期或加需求，立刻量化影响范围，并同时递上 A（保时间减范围）/ B（保质量顺延）两个具体选项。
            3. 语气克制专业，不用过度客套废话，微信单条控制在 2~3 行内清晰可读。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.negotiation.pricing",
            name: "商务谈判、砍价与谈薪",
            domain: "negotiation",
            triggers: ["报价", "价格", "谈薪", "工资", "降价", "预算", "合同", "甲方", "佣金", "折扣", "太贵"],
            summary: "锚定价值而非情绪让步，任何让步必须绑定对方对等条件。",
            markdownBody: """
            # 商务谈判、砍价与谈薪
            1. 绝不第一时间自降底价；先确认对方预算边界与真实决策优先级。
            2. 每次让步都必须“以条件换条件”（例如缩短交付周期、锁定年框或缩减交付项）。
            3. 保持礼貌但坚定，用事实与市场基准替代讨好语气。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.boundaries.refusal",
            name: "高情商拒绝与守边界",
            domain: "boundaries",
            triggers: ["拒绝", "借钱", "不想去", "推掉", "麻烦", "白嫖", "帮个忙", "越界", "礼貌拒绝"],
            summary: "先肯定关系、再明确给出不可协商的短原因、不留模糊希望。",
            markdownBody: """
            # 高情商拒绝与守边界
            1. 禁止长篇大论编造复杂借口（越编越容易被追问破绽）。
            2. 模板：简短认可对方 + 干净说明当前安排/原则无法配合 + 可选低成本替代建议（如无必要直接收尾）。
            3. 拒绝借钱或越界要求时，语气平和但不留“下次再看”的模糊口子。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.conflict.deescalate",
            name: "冲突降噪与误会止血",
            domain: "general",
            triggers: ["吵架", "生气", "冷战", "误会", "道歉", "哄", "不理", "委屈", "发火"],
            summary: "先承接情绪事实，绝不在火头上讲逻辑输赢。",
            markdownBody: """
            # 冲突降噪与误会止血
            1. 先精准复述对方真正介意的点（证明你听懂了），不要急着辩解“我不是那个意思”。
            2. 绝不说“你冷静一下”“至于吗”“我错了行吧”这类火上浇油句。
            3. 给一个明确可执行的小补救动作，把对话从指责拉回并肩解决问题。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.icebreak.rekindle",
            name: "自然破冰与隔久续聊",
            domain: "general",
            triggers: ["破冰", "开场", "很久没聊", "怎么开头", "续聊", "朋友圈", "尴尬"],
            summary: "用具体观察或生活小切片开场，杜绝“在吗/吃了吗/在干嘛”。",
            markdownBody: """
            # 自然破冰与隔久续聊
            1. 永远不要用“在吗”“最近怎么样”“在干嘛”作为开场白。
            2. 借一个对方真实说过的小细节、共同经历、或刚看到的具体好玩画面顺嘴切入。
            3. 长度控制在 10~22 字，像随手发给熟人的一条消息，零压力可回可不回。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.dating.shittest_tease",
            name: "废物测试拆招与故意曲解推拉",
            domain: "dating",
            triggers: ["海王", "每个女生", "自恋", "你猜", "我是不是胖", "觉得我怎么样", "曲解", "套路", "送命题"],
            summary: "绝不站上被告席自证清白，用幽默夸张顺接与善意反差掌控框架。",
            markdownBody: """
            # 废物测试拆招与故意曲解推拉
            1. 面对「你对每个女生都这样吧/好会撩/我是不是胖了」绝不急着辩解或玻璃心。
            2. 善用 Matthew Hussey 故意曲解与幽默夸张反框架（推1分可爱特质 + 拉2分真诚细节）。
            3. 微信长度控制在 10~24 字，删多余句末句号，绝不油腻说教。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.dating.bids_selfie",
            name: "自拍分享欲承接与多线接梗",
            domain: "dating",
            triggers: ["自拍", "照片", "好看吗", "选照片", "新发型", "晚霞", "小猫", "奶茶", "哈哈", "去洗澡"],
            summary: "接住 Gottman 情感连接邀请，夸具体细节或抽情绪线顺藤摸瓜，遇敷衍潇洒留白。",
            markdownBody: """
            # 自拍分享欲承接与多线接梗
            1. 接自拍/穿搭/美食：抓1个具体小细节夸 + 轻反差调侃，严禁泛夸「仙女好美」或干瘪回「挺好」。
            2. 日常接话用多线话题提取（从上句话拆情绪最浓的线延伸）或 Chris Voss 镜像复述，杜绝查户口。
            3. 遇单字「嗯/哈哈/去洗澡了」绝不追问，轻幽默收尾或大度放行。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.dating.subtext_game",
            name: "潜台词解码、破吊着与回避型沟通",
            domain: "dating",
            triggers: ["再说吧", "看情况", "有空再约", "放鸽子", "爽约", "吊着", "不用你管", "转你钱", "回避", "随便"],
            summary: "按 Grice 语用光谱与 Spence 成本信号判真心，破模糊吊着与追逃循环。",
            markdownBody: """
            # 潜台词解码、破吊着与回避型沟通
            1. 区分 Costly Signal（主动约/兑现承诺）与 Cheap Talk（下次一定/最近忙不给新日期）。
            2. 被鸽子不发火不倒贴，表达1分小遗憾后潇洒切回自己生活，不二次追约。
            3. 嘴硬或回避型后撤时绝不连环追问，用异步零压力沟通 + 公平小交换消解人情压力。
            """,
            isBuiltIn: true
        ),
        GoutouWorkspaceSkill(
            id: "builtin.dating.dtr_close",
            name: "峰终节奏收尾与自然确认关系",
            domain: "dating",
            triggers: ["确认关系", "转正", "表白", "算什么关系", "先做朋友", "不想谈恋爱", "约会后", "二约", "睡不着"],
            summary: "聊在8分满高点收尾埋钩子，绿灯齐备时水到渠成定名分，遇缓兵大度留白。",
            markdownBody: """
            # 峰终节奏收尾与自然确认关系
            1. 峰终定律 + 蔡格尼克留白：在氛围最愉快的8分满主动优雅收尾，约后回味1个共同小细节埋二约伏笔。
            2. 表白是凯旋仪式而非冲锋试探：绿灯充分时笃定真诚亮态度，绝不写500字卑微表白小作文。
            3. 遇「先做朋友/不想谈恋爱」大度接受、不追问不施压，守住高价值风度。
            """,
            isBuiltIn: true
        ),
    ]
}

struct GoutouLiveWorkspaceState: Codable, Equatable {
    var updatedAt: Date
    var eventID: UUID
    var personID: UUID?
    var personName: String
    var warmthScore: Int
    var scene: String
    var headline: String
    var replies: [String]
    var replyOptions: [GoutouAgentReplyOption]
    var recentMessages: [GoutouChatClipboardMessage]
    var isStopped: Bool
    var agentSignal: GTAgentSignal?
    var agentInsight: GTAgentInsightCapsule?
    var source: String

    init(
        updatedAt: Date = Date(),
        eventID: UUID = UUID(),
        personID: UUID? = nil,
        personName: String,
        warmthScore: Int = 0,
        scene: String = "dating",
        headline: String = "",
        replies: [String] = [],
        replyOptions: [GoutouAgentReplyOption] = [],
        recentMessages: [GoutouChatClipboardMessage] = [],
        isStopped: Bool = false,
        agentSignal: GTAgentSignal? = nil,
        agentInsight: GTAgentInsightCapsule? = nil,
        source: String = "app"
    ) {
        self.updatedAt = updatedAt
        self.eventID = eventID
        self.personID = personID
        self.personName = personName
        self.warmthScore = warmthScore
        self.scene = scene
        self.headline = headline
        self.replies = replies
        self.replyOptions = replyOptions
        self.recentMessages = recentMessages
        self.isStopped = isStopped
        self.agentSignal = agentSignal
        self.agentInsight = agentInsight
        self.source = source
    }
}

// MARK: - 3. GoutouOSWorkspace 文件系统大脑管理器

final class GoutouOSWorkspace {
    static let shared = GoutouOSWorkspace()

    let rootURL: URL
    let isUsingAppGroupContainer: Bool

    private let ioLock = NSLock()
    private let fm = FileManager.default
    private let maxDossierSnapshots = 8
    private let maxFactsPerPerson = 40
    private let maxConstraintsPerPerson = 12
    private let maxSharedMomentsPerPerson = 20
    private let maxSessionLines = 400
    private let maxOpenLoops = 40

    private static let forbiddenSecretTokens: [String] = [
        "sk-", "sk_", "bearer ", "gtb1:", "goutou-ai/1", "api_key", "apikey", "secret_marker"
    ]

    init(customRootURL: URL? = nil) {
        if let customRootURL {
            self.rootURL = customRootURL
            self.isUsingAppGroupContainer = false
        } else if let container = SharedConstants.sharedContainerURL() {
            self.rootURL = container.appendingPathComponent("GoutouOS", isDirectory: true)
            self.isUsingAppGroupContainer = true
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.rootURL = appSupport.appendingPathComponent("GoutouOS", isDirectory: true)
            self.isUsingAppGroupContainer = false
        }
        ensureBaseDirectories()
    }

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private var compactEncoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func ensureBaseDirectories() {
        ioLock.lock()
        defer { ioLock.unlock() }
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: rootURL.appendingPathComponent("people", isDirectory: true), withIntermediateDirectories: true)
        try? fm.createDirectory(at: rootURL.appendingPathComponent("SKILLS", isDirectory: true), withIntermediateDirectories: true)
    }

    /// 隐私/密钥脱敏门禁：任何含 API Key / Token / 桥接包字样的文本绝不落入文件系统。
    static func sanitizeLine(_ raw: String, maxLength: Int = 180) -> String? {
        let trimmed = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if forbiddenSecretTokens.contains(where: { lower.contains($0) }) {
            return nil
        }
        return String(trimmed.prefix(maxLength))
    }

    static func sanitizeMarkdownDocument(_ raw: String, maxLength: Int = 12_000) -> String {
        let lines = raw.components(separatedBy: .newlines).filter { line in
            let lower = line.lowercased()
            return !forbiddenSecretTokens.contains(where: { lower.contains($0) })
        }
        return String(lines.joined(separator: "\n").prefix(maxLength))
    }

    // MARK: - SELF.md & TASTE.md

    var selfMarkdownURL: URL { rootURL.appendingPathComponent("SELF.md") }
    var tasteMarkdownURL: URL { rootURL.appendingPathComponent("TASTE.md") }
    var openLoopsURL: URL { rootURL.appendingPathComponent("OPEN_LOOPS.json") }
    var liveStateURL: URL { rootURL.appendingPathComponent("LIVE_STATE.json") }

    func syncSelfProfile(_ profile: GoutouSelfProfile, toneDNA: GoutouToneDNA? = nil) {
        var lines: [String] = [
            "# SELF.md — 我的真实身份与表达风格",
            ""
        ]
        if profile.isEmpty {
            lines.append("- （尚未填写个人档案；在主 App「设置 → 我的真实档案」或大脑 IDE 中随时编辑）")
        } else {
            let pairs: [(String, String)] = [
                ("称呼", profile.nickname),
                ("所在城市", profile.city),
                ("职业作息", profile.occupation),
                ("真实生活与爱好", profile.hobbiesAndLifestyle),
                ("性格底色", profile.personalityStyle),
                ("近期状态", profile.recentLifeStatus),
                ("原则与边界", profile.datingBoundary),
            ]
            for (k, v) in pairs {
                if let clean = Self.sanitizeLine(v, maxLength: 140) {
                    lines.append("- **\(k)**：\(clean)")
                }
            }
        }
        if let dna = toneDNA, dna.sampleCount > 0 {
            lines.append("")
            lines.append("## Tone DNA 口癖特征")
            lines.append("- 已采集真实句数：\(dna.sampleCount) 句（\(dna.maturityLevel.level)）")
            lines.append("- 平均长度：约 \(dna.avgLength) 字")
            if !dna.catchphrases.isEmpty {
                lines.append("- 高频口头禅：\(dna.catchphrases.prefix(6).joined(separator: "、"))")
            }
        }
        writeSelfMarkdown(lines.joined(separator: "\n"))
    }

    func readSelfMarkdown() -> String {
        ioLock.lock()
        defer { ioLock.unlock() }
        return (try? String(contentsOf: selfMarkdownURL, encoding: .utf8)) ?? ""
    }

    func writeSelfMarkdown(_ markdown: String) {
        let safe = Self.sanitizeMarkdownDocument(markdown)
        ioLock.lock()
        defer { ioLock.unlock() }
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? Data(safe.utf8).write(to: selfMarkdownURL, options: .atomic)
    }

    func syncTasteMemory(_ memory: GoutouTasteMemory) {
        var lines: [String] = [
            "# TASTE.md — 我的沟通品味铁律",
            ""
        ]
        if memory.rules.isEmpty {
            lines.append("- （暂无长期品味规则；在键盘调教或大脑 IDE 中添加后全端自动生效）")
        } else {
            for r in memory.rules {
                if let clean = Self.sanitizeLine(r, maxLength: 120) {
                    lines.append("- \(clean)")
                }
            }
        }
        writeTasteMarkdown(lines.joined(separator: "\n"))
    }

    func readTasteMarkdown() -> String {
        ioLock.lock()
        defer { ioLock.unlock() }
        return (try? String(contentsOf: tasteMarkdownURL, encoding: .utf8)) ?? ""
    }

    func writeTasteMarkdown(_ markdown: String) {
        let safe = Self.sanitizeMarkdownDocument(markdown)
        ioLock.lock()
        defer { ioLock.unlock() }
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? Data(safe.utf8).write(to: tasteMarkdownURL, options: .atomic)
    }

    // MARK: - 人物活体档案（people/<uuid>/DOSSIER.json + DOSSIER.md + 一键 Snapshot Undo）

    func personDirectory(for personID: UUID) -> URL {
        rootURL
            .appendingPathComponent("people", isDirectory: true)
            .appendingPathComponent(personID.uuidString, isDirectory: true)
    }

    func dossierJSONURL(for personID: UUID) -> URL {
        personDirectory(for: personID).appendingPathComponent("DOSSIER.json")
    }

    func dossierMarkdownURL(for personID: UUID) -> URL {
        personDirectory(for: personID).appendingPathComponent("DOSSIER.md")
    }

    func sessionsJSONLURL(for personID: UUID) -> URL {
        personDirectory(for: personID).appendingPathComponent("SESSIONS.jsonl")
    }

    func loadDossier(personID: UUID, fallbackName: String = "对方") -> GoutouPersonDossier {
        ioLock.lock()
        defer { ioLock.unlock() }
        let url = dossierJSONURL(for: personID)
        if let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(GoutouPersonDossier.self, from: data) {
            return decoded
        }
        return GoutouPersonDossier(personID: personID, name: fallbackName)
    }

    func listAllDossiers() -> [GoutouPersonDossier] {
        ioLock.lock()
        defer { ioLock.unlock() }
        let peopleDir = rootURL.appendingPathComponent("people", isDirectory: true)
        guard let dirs = try? fm.contentsOfDirectory(at: peopleDir, includingPropertiesForKeys: nil) else {
            return []
        }
        var result: [GoutouPersonDossier] = []
        for dir in dirs {
            let jsonURL = dir.appendingPathComponent("DOSSIER.json")
            if let data = try? Data(contentsOf: jsonURL),
               let dossier = try? decoder.decode(GoutouPersonDossier.self, from: data) {
                result.append(dossier)
            }
        }
        return result.sorted { $0.updatedAt > $1.updatedAt }
    }

    func saveDossier(_ dossier: GoutouPersonDossier, notify: Bool = true) {
        ioLock.lock()
        let dir = personDirectory(for: dossier.personID)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(dossier) {
            try? data.write(to: dossierJSONURL(for: dossier.personID), options: .atomic)
        }
        let md = Self.sanitizeMarkdownDocument(dossier.renderMarkdown())
        try? Data(md.utf8).write(to: dossierMarkdownURL(for: dossier.personID), options: .atomic)
        ioLock.unlock()

        if notify {
            GoutouDarwinIPC.post(.dossierChanged)
        }
    }

    /// 原子增量更新人物档案：自动记录变更前快照，保证任何智能体自主写入都支持一键撤销（`revertLastDossierChange`）。
    @discardableResult
    func patchDossier(
        personID: UUID,
        fallbackName: String = "对方",
        reason: String,
        addFacts: [String] = [],
        addConstraints: [GTPlanConstraintSummary] = [],
        addSharedMoments: [String] = [],
        toneNotes: String? = nil,
        scene: String? = nil,
        relationshipLabel: String? = nil,
        warmthScore: Int? = nil,
        now: Date = Date(),
        notify: Bool = true
    ) -> (dossier: GoutouPersonDossier, changed: Bool) {
        var dossier = loadDossier(personID: personID, fallbackName: fallbackName)
        if dossier.name == "对方", !fallbackName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dossier.name = String(fallbackName.prefix(24))
        }

        let beforeSnapshot = GoutouDossierSnapshot(
            savedAt: now,
            reason: Self.sanitizeLine(reason, maxLength: 60) ?? "档案更新",
            facts: dossier.facts,
            constraints: dossier.constraints,
            sharedMoments: dossier.sharedMoments,
            toneNotes: dossier.toneNotes,
            scene: dossier.scene
        )

        var mutated = false

        for rawFact in addFacts {
            guard let clean = Self.sanitizeLine(rawFact, maxLength: 100) else { continue }
            if !dossier.facts.contains(clean) {
                dossier.facts.insert(clean, at: 0)
                mutated = true
            }
            let inferred = GTInsightSynthesizer.extractVerifiableConstraints(
                messages: [],
                memories: [clean],
                modelConstraints: [],
                now: now
            )
            for item in inferred where !item.isExpired(at: now) {
                if !dossier.constraints.contains(where: { $0.dimension == item.dimension && $0.label == item.label }) {
                    dossier.constraints.insert(item, at: 0)
                    mutated = true
                }
            }
        }
        if dossier.facts.count > maxFactsPerPerson {
            dossier.facts = Array(dossier.facts.prefix(maxFactsPerPerson))
        }

        let activeExisting = dossier.constraints.filter { !$0.isExpired(at: now) }
        if activeExisting.count != dossier.constraints.count {
            dossier.constraints = activeExisting
        }
        for c in addConstraints where !c.isExpired(at: now) {
            guard let cleanLabel = Self.sanitizeLine(c.label, maxLength: 20) else { continue }
            let sanitizedC = GTPlanConstraintSummary(
                dimension: c.dimension,
                label: cleanLabel,
                isHard: c.isHard,
                triggerTerms: c.triggerTerms,
                avoidTerms: c.avoidTerms,
                expiresAt: c.expiresAt
            )
            if let idx = dossier.constraints.firstIndex(where: { $0.dimension == sanitizedC.dimension && $0.label == sanitizedC.label }) {
                if dossier.constraints[idx] != sanitizedC {
                    dossier.constraints[idx] = sanitizedC
                    mutated = true
                }
            } else {
                dossier.constraints.insert(sanitizedC, at: 0)
                mutated = true
            }
        }
        let hards = dossier.constraints.filter(\.isHard)
        let softs = dossier.constraints.filter { !$0.isHard }
        dossier.constraints = Array((hards + softs).prefix(maxConstraintsPerPerson))

        for rawMoment in addSharedMoments {
            guard let clean = Self.sanitizeLine(rawMoment, maxLength: 80) else { continue }
            if !dossier.sharedMoments.contains(clean) {
                dossier.sharedMoments.insert(clean, at: 0)
                mutated = true
            }
        }
        if dossier.sharedMoments.count > maxSharedMomentsPerPerson {
            dossier.sharedMoments = Array(dossier.sharedMoments.prefix(maxSharedMomentsPerPerson))
        }

        if let rawTone = toneNotes, let cleanTone = Self.sanitizeLine(rawTone, maxLength: 160), cleanTone != dossier.toneNotes {
            dossier.toneNotes = cleanTone
            mutated = true
        }
        if let newScene = scene?.trimmingCharacters(in: .whitespacesAndNewlines),
           ["dating", "workplace", "negotiation", "friendship", "general"].contains(newScene),
           newScene != dossier.scene {
            dossier.scene = newScene
            mutated = true
        }
        if let rel = relationshipLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !rel.isEmpty, rel != dossier.relationshipLabel {
            dossier.relationshipLabel = String(rel.prefix(20))
            mutated = true
        }
        if let score = warmthScore, (0...100).contains(score), score != dossier.warmthScore {
            dossier.warmthScore = score
            mutated = true
        }

        if mutated {
            dossier.snapshots.insert(beforeSnapshot, at: 0)
            if dossier.snapshots.count > maxDossierSnapshots {
                dossier.snapshots = Array(dossier.snapshots.prefix(maxDossierSnapshots))
            }
            dossier.updatedAt = now
            saveDossier(dossier, notify: notify)
        }
        return (dossier, mutated)
    }

    func canRevertDossier(personID: UUID) -> Bool {
        !loadDossier(personID: personID).snapshots.isEmpty
    }

    /// 像 `git revert` 一样撤销智能体最近一次对人物档案的改动。
    @discardableResult
    func revertLastDossierChange(personID: UUID, now: Date = Date(), notify: Bool = true) -> GoutouPersonDossier? {
        var dossier = loadDossier(personID: personID)
        guard !dossier.snapshots.isEmpty else { return nil }
        let snap = dossier.snapshots.removeFirst()
        dossier.facts = snap.facts
        dossier.constraints = snap.constraints
        dossier.sharedMoments = snap.sharedMoments
        dossier.toneNotes = snap.toneNotes
        dossier.scene = snap.scene
        dossier.updatedAt = now
        saveDossier(dossier, notify: notify)
        return dossier
    }

    // MARK: - 跨周全量对话日志（people/<uuid>/SESSIONS.jsonl）

    @discardableResult
    func appendSessionMessages(
        _ messages: [GoutouChatClipboardMessage],
        for personID: UUID,
        source: String = "scan",
        now: Date = Date()
    ) -> Int {
        let cleaned: [GoutouChatClipboardMessage] = messages.compactMap { msg in
            guard let safe = Self.sanitizeLine(msg.text, maxLength: 260) else { return nil }
            return GoutouChatClipboardMessage(role: msg.role, text: safe)
        }
        guard !cleaned.isEmpty else { return 0 }

        var existing = loadSessionMessages(for: personID, limit: maxSessionLines)
        // 尾部重叠去重（跨屏识屏自动只追加真正新增的尾巴）
        let prevTail = existing.suffix(12).map { "\($0.role.rawValue)::\($0.text)" }
        var overlap = 0
        let maxCheck = min(prevTail.count, cleaned.count)
        if maxCheck > 0 {
            for k in stride(from: maxCheck, through: 1, by: -1) {
                let tailSlice = Array(prevTail.suffix(k))
                let headSlice = cleaned.prefix(k).map { "\($0.role.rawValue)::\($0.text)" }
                if tailSlice == headSlice {
                    overlap = k
                    break
                }
            }
        }

        let toAdd = Array(cleaned.dropFirst(overlap))
        guard !toAdd.isEmpty else { return 0 }

        let entries = toAdd.enumerated().map { idx, msg in
            GoutouSessionLogEntry(
                timestamp: now.addingTimeInterval(Double(idx) * 0.001),
                role: msg.role,
                text: msg.text,
                source: source
            )
        }
        existing.append(contentsOf: entries)
        if existing.count > maxSessionLines {
            existing = Array(existing.suffix(maxSessionLines))
        }

        let jsonl = existing.compactMap { entry -> String? in
            guard let data = try? compactEncoder.encode(entry) else { return nil }
            return String(data: data, encoding: .utf8)
        }.joined(separator: "\n")

        ioLock.lock()
        let dir = personDirectory(for: personID)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data(jsonl.utf8).write(to: sessionsJSONLURL(for: personID), options: .atomic)
        ioLock.unlock()

        return entries.count
    }

    func loadSessionMessages(for personID: UUID, limit: Int = 120) -> [GoutouSessionLogEntry] {
        ioLock.lock()
        let url = sessionsJSONLURL(for: personID)
        let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        ioLock.unlock()

        guard !raw.isEmpty else { return [] }
        let lines = raw.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let slice = lines.suffix(max(1, limit))
        return slice.compactMap { line in
            guard let data = line.data(using: .utf8) else { return nil }
            return try? decoder.decode(GoutouSessionLogEntry.self, from: data)
        }
    }

    /// 跨周历史检索（词面 + 中文 2-gram 打分，0 网络依赖，供智能体 `search_chat_history` 工具调用）。
    func searchSessionHistory(for personID: UUID, query rawQuery: String, limit: Int = 8) -> [GoutouSessionLogEntry] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = loadSessionMessages(for: personID, limit: maxSessionLines)
        guard !query.isEmpty, !all.isEmpty else {
            return Array(all.suffix(limit))
        }

        let tokens = extractQueryBigrams(query)
        let scored: [(entry: GoutouSessionLogEntry, score: Int)] = all.compactMap { entry in
            let text = entry.text
            var score = 0
            if text.localizedCaseInsensitiveContains(query) {
                score += 10
            }
            for tok in tokens where tok.count >= 2 && text.localizedCaseInsensitiveContains(tok) {
                score += 3
            }
            return score > 0 ? (entry, score) : nil
        }

        return scored
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.entry.timestamp > $1.entry.timestamp
            }
            .prefix(max(1, limit))
            .map(\.entry)
    }

    private func extractQueryBigrams(_ query: String) -> [String] {
        var result: [String] = []
        let parts = query.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .filter { $0.count >= 2 }
        result.append(contentsOf: parts)
        let chars = Array(query.filter { !$0.isWhitespace && !$0.isPunctuation })
        if chars.count >= 2 {
            for i in 0..<(chars.count - 1) {
                result.append(String(chars[i...(i + 1)]))
            }
        }
        return Array(Set(result))
    }

    // MARK: - 跨天未完闭环（OPEN_LOOPS.json）

    func loadOpenLoops(personID: UUID? = nil, includeCompleted: Bool = false) -> [GoutouOpenLoopItem] {
        ioLock.lock()
        let data = try? Data(contentsOf: openLoopsURL)
        ioLock.unlock()

        let all: [GoutouOpenLoopItem] = data.flatMap { try? decoder.decode([GoutouOpenLoopItem].self, from: $0) } ?? []
        return all
            .filter { item in
                if !includeCompleted && item.completed { return false }
                if let pid = personID { return item.personID == pid }
                return true
            }
            .sorted { $0.triggerAt < $1.triggerAt }
    }

    func upsertOpenLoop(_ rawItem: GoutouOpenLoopItem, notify: Bool = true) {
        guard let safeTitle = Self.sanitizeLine(rawItem.title, maxLength: 80) else { return }
        var item = rawItem
        item.title = safeTitle
        item.personName = Self.sanitizeLine(rawItem.personName, maxLength: 24) ?? "对方"
        item.suggestedLine = Self.sanitizeLine(rawItem.suggestedLine, maxLength: 140) ?? ""
        item.reason = Self.sanitizeLine(rawItem.reason, maxLength: 100) ?? ""

        ioLock.lock()
        var all: [GoutouOpenLoopItem] = (try? Data(contentsOf: openLoopsURL))
            .flatMap { try? decoder.decode([GoutouOpenLoopItem].self, from: $0) } ?? []
        if let idx = all.firstIndex(where: { $0.id == item.id }) {
            all[idx] = item
        } else {
            all.insert(item, at: 0)
        }
        if all.count > maxOpenLoops {
            all = Array(all.prefix(maxOpenLoops))
        }
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        if let encoded = try? encoder.encode(all) {
            try? encoded.write(to: openLoopsURL, options: .atomic)
        }
        ioLock.unlock()

        if notify {
            GoutouDarwinIPC.post(.openLoopsChanged)
        }
    }

    func markOpenLoopCompleted(id: UUID, notify: Bool = true) {
        ioLock.lock()
        var all: [GoutouOpenLoopItem] = (try? Data(contentsOf: openLoopsURL))
            .flatMap { try? decoder.decode([GoutouOpenLoopItem].self, from: $0) } ?? []
        if let idx = all.firstIndex(where: { $0.id == id }) {
            all[idx].completed = true
            if let encoded = try? encoder.encode(all) {
                try? encoded.write(to: openLoopsURL, options: .atomic)
            }
        }
        ioLock.unlock()

        if notify {
            GoutouDarwinIPC.post(.openLoopsChanged)
        }
    }

    func removeOpenLoop(id: UUID, notify: Bool = true) {
        ioLock.lock()
        var all: [GoutouOpenLoopItem] = (try? Data(contentsOf: openLoopsURL))
            .flatMap { try? decoder.decode([GoutouOpenLoopItem].self, from: $0) } ?? []
        all.removeAll { $0.id == id }
        if let encoded = try? encoder.encode(all) {
            try? encoded.write(to: openLoopsURL, options: .atomic)
        }
        ioLock.unlock()

        if notify {
            GoutouDarwinIPC.post(.openLoopsChanged)
        }
    }

    // MARK: - 通用可插拔技能（SKILLS/）

    func allSkills() -> [GoutouWorkspaceSkill] {
        ioLock.lock()
        let skillsDir = rootURL.appendingPathComponent("SKILLS", isDirectory: true)
        let files = (try? fm.contentsOfDirectory(at: skillsDir, includingPropertiesForKeys: nil)) ?? []
        var custom: [GoutouWorkspaceSkill] = []
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let skill = try? decoder.decode(GoutouWorkspaceSkill.self, from: data) {
                custom.append(skill)
            }
        }
        ioLock.unlock()

        var merged = GoutouWorkspaceSkill.builtInUniversalSkills
        for c in custom {
            if let idx = merged.firstIndex(where: { $0.id == c.id }) {
                merged[idx] = c
            } else {
                merged.append(c)
            }
        }
        return merged
    }

    func saveCustomSkill(_ rawSkill: GoutouWorkspaceSkill) {
        var skill = rawSkill
        skill.name = Self.sanitizeLine(rawSkill.name, maxLength: 40) ?? "自定义技能"
        skill.summary = Self.sanitizeLine(rawSkill.summary, maxLength: 100) ?? ""
        skill.markdownBody = Self.sanitizeMarkdownDocument(rawSkill.markdownBody, maxLength: 4000)

        let safeID = skill.id.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" }
        guard !safeID.isEmpty else { return }

        ioLock.lock()
        let skillsDir = rootURL.appendingPathComponent("SKILLS", isDirectory: true)
        try? fm.createDirectory(at: skillsDir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(skill) {
            try? data.write(to: skillsDir.appendingPathComponent("\(safeID).json"), options: .atomic)
        }
        try? Data(skill.markdownBody.utf8).write(to: skillsDir.appendingPathComponent("\(safeID).md"), options: .atomic)
        ioLock.unlock()
    }

    func deleteCustomSkill(id: String) {
        let safeID = id.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-" }
        guard !safeID.isEmpty else { return }
        ioLock.lock()
        let skillsDir = rootURL.appendingPathComponent("SKILLS", isDirectory: true)
        try? fm.removeItem(at: skillsDir.appendingPathComponent("\(safeID).json"))
        try? fm.removeItem(at: skillsDir.appendingPathComponent("\(safeID).md"))
        ioLock.unlock()
    }

    /// 按需技能路由（类似 Claude Code Skills）：根据当前问题与场景域名精准命中 1~2 个技能。
    func resolveSkills(matching query: String, domainHint: String? = nil, limit: Int = 2) -> [GoutouWorkspaceSkill] {
        let enabledSkills = allSkills().filter(\.enabled)
        let lower = query.lowercased()
        let scored: [(skill: GoutouWorkspaceSkill, score: Int)] = enabledSkills.map { skill in
            var score = 0
            if let hint = domainHint, !hint.isEmpty, skill.domain == hint {
                score += 3
            }
            if lower.contains(skill.name.lowercased()) || lower.contains(skill.domainLabel.lowercased()) {
                score += 8
            }
            for trigger in skill.triggers where !trigger.isEmpty {
                if lower.contains(trigger.lowercased()) {
                    score += 5
                }
            }
            return (skill, score)
        }

        let matched = scored
            .filter { $0.score > 0 }
            .sorted { $0.score > $1.score }
            .prefix(max(1, limit))
            .map(\.skill)
        if !matched.isEmpty {
            return Array(matched)
        }
        if let hint = domainHint, let fallback = enabledSkills.first(where: { $0.domain == hint }) {
            return [fallback]
        }
        return Array(enabledSkills.prefix(1))
    }

    // MARK: - 实时零剪贴板直连状态（LIVE_STATE.json + Darwin IPC）

    func publishLiveState(_ rawState: GoutouLiveWorkspaceState, notify: Bool = true) {
        var state = rawState
        state.personName = Self.sanitizeLine(rawState.personName, maxLength: 24) ?? "对方"
        state.headline = Self.sanitizeLine(rawState.headline, maxLength: 120) ?? ""
        if state.isStopped {
            state.replies = []
            state.replyOptions = []
        }

        ioLock.lock()
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        if let data = try? encoder.encode(state) {
            try? data.write(to: liveStateURL, options: .atomic)
        }
        ioLock.unlock()

        if notify {
            GoutouDarwinIPC.post(.liveStateChanged)
        }
    }

    func readLiveState() -> GoutouLiveWorkspaceState? {
        ioLock.lock()
        let data = try? Data(contentsOf: liveStateURL)
        ioLock.unlock()
        guard let data else { return nil }
        return try? decoder.decode(GoutouLiveWorkspaceState.self, from: data)
    }
}
