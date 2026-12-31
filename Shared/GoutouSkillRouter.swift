import Foundation

// MARK: - v5.0.13 全网严选 30 篇恋爱高手实战 Skill + 43 篇 goutoujunshi 完整知识库与四维智能路由引擎

struct GoutouSkillDocument: Codable, Equatable, Identifiable {
    let id: String
    let category: String        // "combat" | "practical" | "knowledge" | "custom"
    let categoryLabel: String   // "高手实战" | "实战指南" | "专业知识" | "我的秘籍"
    let title: String
    let summary: String
    let keywords: [String]
    let promptExcerpt: String
    let body: String
    /// 可选：适用关系阶段标签（S1~S6）
    let stages: [String]?
    /// 可选：供 0.3s 极速流式润色注入的超紧凑 1 行招式提示（<= 90 字）
    let streamCue: String?

    init(
        id: String,
        category: String,
        categoryLabel: String,
        title: String,
        summary: String,
        keywords: [String],
        promptExcerpt: String,
        body: String,
        stages: [String]? = nil,
        streamCue: String? = nil
    ) {
        self.id = id
        self.category = category
        self.categoryLabel = categoryLabel
        self.title = title
        self.summary = summary
        self.keywords = keywords
        self.promptExcerpt = promptExcerpt
        self.body = body
        self.stages = stages
        self.streamCue = streamCue
    }
}

struct GoutouSkillBundle: Codable {
    let version: String
    let source: String
    let count: Int
    let documents: [GoutouSkillDocument]
}

struct GoutouOfflineTacticDeck: Identifiable, Equatable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String
    let principle: String
    let lines: [String]
}

/// 狗头军师全栈 Skill 智能路由引擎（App 与键盘共用，纯 Foundation）。
///
/// v5.0.13 深度升级：
/// 1. 内置 73 篇典籍 = **30 篇全网深度严选「高手实战」Skill**（融合 Grice 语用学、Spence 信号博弈论、
///    Gottman 连接/修复、Chris Voss 战术共情、Vanessa Van Edwards 多线话题、Arthur Aron 36问、
///    Mark Manson 低需求感、Matthew Hussey 故意曲解/反选、主导式语言与6级调情梯、防爆金币双向投资、
///    反朋友区、翻车急救、三级量化止损、展示面、长期关系脱钝化、已读不回重启与双闸门去 AI 味口语铁律）
///    + **43 篇完整 `goutoujunshi` 参考指南** + **用户自定义秘籍持久化同步**；
/// 2. 四维按需路由：**真实微信微信号意图检测 + 关键词匹配 + 亲密度阶段(S1–S6)校准 + 高手实战/安全红线提权**；
/// 3. 按整行边界注入（绝不拦腰截断半句话），并新增超紧凑 `routedCompactStyleCue` 赋能 0.3s 极速流式润色。
final class GoutouSkillRouter {
    static let shared = GoutouSkillRouter()
    static let customDocsStorageKey = "goutou.skill_router.custom_docs.v1"

    private var bundledDocuments: [GoutouSkillDocument] = []
    private var customDocuments: [GoutouSkillDocument] = []
    private var isLoaded = false
    private let lock = NSLock()

    /// 供主 App 典籍页与 AI 路由访问的全部文档（用户自建置顶 → 高手实战 → 实战指南 → 专业知识）。
    var documents: [GoutouSkillDocument] {
        loadIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        return customDocuments + bundledDocuments
    }

    init() {}

    private static var defaultStore: UserDefaults {
        SharedConstants.sharedDefaults ?? .standard
    }

    func loadIfNeeded() {
        lock.lock()
        let alreadyLoaded = isLoaded
        lock.unlock()
        if alreadyLoaded { return }

        var loadedBundled: [GoutouSkillDocument] = []
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "goutou-skill-kb", withExtension: "json", subdirectory: "SkillKB"),
            Bundle.main.url(forResource: "goutou-skill-kb", withExtension: "json"),
        ]
        for case let url? in candidateURLs {
            if let data = try? Data(contentsOf: url),
               let bundle = try? JSONDecoder().decode(GoutouSkillBundle.self, from: data) {
                loadedBundled = bundle.documents
                break
            }
        }
        let loadedCustom = Self.readCustomDocuments(from: Self.defaultStore)

        lock.lock()
        if !isLoaded {
            bundledDocuments = loadedBundled
            customDocuments = loadedCustom
            isLoaded = true
        }
        lock.unlock()
    }

    /// 供纯 Foundation 离线验收测试或热重载显式加载指定 JSON 数据（线程安全）。
    @discardableResult
    func loadFromBundleData(_ data: Data, customDefaults: UserDefaults? = nil) -> Int {
        guard let bundle = try? JSONDecoder().decode(GoutouSkillBundle.self, from: data) else {
            return 0
        }
        let customs = customDefaults.map { Self.readCustomDocuments(from: $0) } ?? []
        lock.lock()
        bundledDocuments = bundle.documents
        customDocuments = customs
        isLoaded = true
        lock.unlock()
        return bundle.documents.count
    }

    private static func readCustomDocuments(from defaults: UserDefaults) -> [GoutouSkillDocument] {
        guard let data = defaults.data(forKey: customDocsStorageKey),
              let decoded = try? JSONDecoder().decode([GoutouSkillDocument].self, from: data) else {
            return []
        }
        return decoded
    }

    /// 重新从共享容器读取用户自定义秘籍（主 App 新增后键盘秒级同步）。
    func reloadCustomDocuments(defaults: UserDefaults? = nil) {
        let store = defaults ?? Self.defaultStore
        let loaded = Self.readCustomDocuments(from: store)
        lock.lock()
        customDocuments = loaded
        lock.unlock()
    }

    /// 保存或更新一条用户自定义秘籍（App 与键盘共享，自动进入 AI 按需路由）。
    @discardableResult
    func saveCustomDocument(
        title: String,
        keywords: [String],
        body: String,
        stages: [String] = ["S1", "S2", "S3", "S4", "S5", "S6"],
        defaults: UserDefaults? = nil
    ) -> GoutouSkillDocument? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanBody.isEmpty else { return nil }

        let cleanKeywords = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let finalKeywords = cleanKeywords.isEmpty ? [cleanTitle] : cleanKeywords
        let excerpt = Self.clipAtLineBoundary(cleanBody, maxLength: 580)
        let summary = String(cleanBody.replacingOccurrences(of: "\n", with: " ").prefix(96))
        let cue = String(cleanBody.replacingOccurrences(of: "\n", with: " ").prefix(76))

        let doc = GoutouSkillDocument(
            id: "custom/\(UUID().uuidString.prefix(8))",
            category: "custom",
            categoryLabel: "我的秘籍",
            title: cleanTitle,
            summary: summary,
            keywords: finalKeywords,
            promptExcerpt: excerpt,
            body: cleanBody,
            stages: stages,
            streamCue: cue
        )

        loadIfNeeded()
        lock.lock()
        customDocuments.removeAll { $0.title == cleanTitle }
        customDocuments.insert(doc, at: 0)
        if customDocuments.count > 40 {
            customDocuments = Array(customDocuments.prefix(40))
        }
        let snapshot = customDocuments
        lock.unlock()

        persistCustomDocuments(snapshot, defaults: defaults)
        return doc
    }

    func deleteCustomDocument(id: String, defaults: UserDefaults? = nil) {
        loadIfNeeded()
        lock.lock()
        customDocuments.removeAll { $0.id == id }
        let snapshot = customDocuments
        lock.unlock()
        persistCustomDocuments(snapshot, defaults: defaults)
    }

    private func persistCustomDocuments(_ docs: [GoutouSkillDocument], defaults: UserDefaults?) {
        guard let data = try? JSONEncoder().encode(docs) else { return }
        if let explicit = defaults {
            explicit.set(data, forKey: Self.customDocsStorageKey)
            return
        }
        Self.defaultStore.set(data, forKey: Self.customDocsStorageKey)
        if SharedConstants.sharedDefaults != nil {
            UserDefaults.standard.set(data, forKey: Self.customDocsStorageKey)
        }
    }

    var combatDocs: [GoutouSkillDocument] {
        documents.filter { $0.category == "combat" }
    }

    var customDocs: [GoutouSkillDocument] {
        documents.filter { $0.category == "custom" }
    }

    var practicalDocs: [GoutouSkillDocument] {
        documents.filter { $0.category == "practical" }
    }

    var knowledgeDocs: [GoutouSkillDocument] {
        documents.filter { $0.category == "knowledge" }
    }

    // MARK: - 四维智能路由（微信号意图 + 关键词 + 亲密度阶段 + 实战提权）

    static func stageTag(forWarmthScore score: Int?) -> String? {
        guard let score else { return nil }
        switch score {
        case ..<25: return "S1"
        case 25..<45: return "S2"
        case 45..<65: return "S3"
        case 65..<82: return "S4"
        case 82..<93: return "S5"
        default: return "S6"
        }
    }

    /// 识别真实微信里「不含字面关键词」的隐性微信号，返回 (docID前缀, 权重加分)。
    private static func detectMicroSignals(in text: String) -> [(idPrefix: String, bonus: Int)] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let lastLine = trimmed.split(whereSeparator: \.isNewline).last.map(String.init) ?? trimmed
        let lastClean = lastLine
            .replacingOccurrences(of: "对方:", with: "")
            .replacingOccurrences(of: "对方：", with: "")
            .replacingOccurrences(of: "TA:", with: "")
            .replacingOccurrences(of: "TA：", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lastLower = lastClean.lowercased()

        var hits: [(String, Int)] = []

        // 1. 冲突/冷战 repairing 最高优先覆盖（安全止血高于一切推进）
        let conflictCues = ["吵架", "冷战", "生气", "别理我", "拉黑", "翻旧账", "对不起", "误会", "滚", "烦死", "分手", "受够了"]
        if conflictCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/15-", 18))
            hits.append(("knowledge/07-", 8))
        }

        // 2. 高危红旗 / 煤气灯 / 未来饼 / 止损
        let riskCues = ["你记错了", "太敏感", "想太多", "借钱", "养鱼", "煤气灯", "画饼", "骗", "止损", "不合适", "值得吗", "删好友"]
        if riskCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/18-", 16))
            hits.append(("combat/02-", 8))
        }

        // 3. 中文反语陷阱 & 模糊语意图光谱
        let trapCues = ["再说吧", "看情况", "有空再约", "可能吧", "考虑一下", "随便你", "我习惯了", "我没事", "大忙人", "你是不是忘了", "你人挺好的", "你人很好", "呵呵"]
        if trapCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/01-", 16))
        }

        // 4. 废物测试 & 高频送命题
        let shitTestCues = ["海王", "每个女生", "很多女生", "中央空调", "好会撩", "真会说", "套路", "自恋", "我是不是胖", "胖了吗", "觉得我怎么样", "你猜", "前女友", "拍照", "直男"]
        if shitTestCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/08-", 18))
        }

        // 5. 自拍 / 穿搭 / 选照片 / 晒生活（Gottman Bid）
        let bidCues = ["自拍", "照片", "好看吗", "选哪张", "帮我选", "新发型", "剪了头发", "穿搭", "口红", "[图片]", "晚霞", "小猫", "奶茶", "自己做的"]
        if bidCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/05-", 16))
        }

        // 6. 敷衍短句 / 去洗澡了 / 社死救场
        let shortPerfunctorySet: Set<String> = ["哈哈", "哈哈哈", "嗯", "嗯嗯", "哦", "哦哦", "好吧", "行吧", "好", "嗯哼", "这样啊"]
        let bathOrAwkward = ["去洗澡", "先洗个澡", "先忙了", "说错话", "发错", "撤回", "社死", "好尴尬"]
        if shortPerfunctorySet.contains(lastLower) || bathOrAwkward.contains(where: { lower.contains($0) }) {
            hits.append(("combat/06-", 17))
        }

        // 7. 嘴硬心软 / 回避型依恋
        let avoidantCues = ["不用你管", "我自己可以", "转你", "多少钱", "别麻烦", "还好吧", "挺闲的", "需要空间", "别管我", "见外"]
        if avoidantCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/13-", 16))
        }

        // 8. 被鸽子 / 改期 / 冷淡吊着
        let flakeCues = ["鸽子", "爽约", "临时有事", "去不了", "改天", "下次吧", "加班去不了", "很久没回", "不回消息", "吊着", "忽冷忽热"]
        if flakeCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/11-", 16))
            hits.append(("combat/02-", 6))
        }

        // 9. 确认关系 / 表白 / 先做朋友
        let dtrCues = ["在一起", "确认关系", "女朋友", "男朋友", "转正", "表白", "算什么关系", "先做朋友", "不想谈恋爱", "官宣"]
        if dtrCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/17-", 18))
        }

        // 10. 邀约 & 约会前中后
        let inviteCues = ["周末", "有空吗", "一起吃", "喝咖啡", "看展", "看电影", "约会", "见面", "到家了", "明天见", "探店", "约出来"]
        if inviteCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/10-", 15))
        }

        // 11. 情绪吐槽 / 加班累 / 难过 emo
        let empathyCues = ["好累", "累死", "加班", "委屈", "难过", "崩溃", "压力大", "烦死了", "奇葩", "老板", "头疼", "不舒服", "emo"]
        if empathyCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/14-", 15))
        }

        // 12. 深夜走心
        let lateNightCues = ["睡不着", "失眠", "深夜", "孤单", "心事", "感情观", "安全感", "睡了吗"]
        if lateNightCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/16-", 15))
        }

        // 13. 刚加破冰 / 朋友圈 / 相亲 / 社交软件
        let icebreakCues = ["刚加", "通过了", "朋友圈", "你好", "在吗", "在干嘛", "相亲", "介绍", "探探", "soul", "第一句", "怎么开头"]
        if icebreakCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/03-", 15))
        }

        // 14. 异地 / 送礼 / 群聊转私聊
        let specialCues = ["异地", "生日", "送礼", "礼物", "七夕", "情人节", "群里", "群聊"]
        if specialCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/19-", 15))
        }

        // 15. 高冷 / 慢热 / 理性女生
        let coldRationalCues = ["高冷", "慢热", "理性", "御姐", "社恐", "内向", "话少"]
        if coldRationalCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/12-", 15))
        }

        // 16. 推拉 / 曲解 / 没话聊 / 节奏晚安
        let banterCues = ["推拉", "暧昧", "调侃", "曲解", "太正经", "像朋友", "好无聊"]
        if banterCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/07-", 14))
        }
        let threadCues = ["没话聊", "冷场", "词穷", "接不住", "怎么接", "干巴巴"]
        if threadCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/04-", 15))
        }
        let paceCues = ["晚安", "早点睡", "不早了", "聊太久", "流水账", "拆条", "发语音"]
        if paceCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/09-", 14))
        }

        // 17. 主导式语言 & 6级调情升级梯（进攻推进）
        let leadEscalateCues = ["怎么推进", "太被动", "再直接", "进攻", "梭哈", "调情", "想追", "不够主动"]
        if leadEscalateCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/21-", 17))
        }

        // 18. 女方主动开口要请客 / 发红包 / 双向投资
        let treatCues = ["请我喝", "请我吃", "请客", "你约我", "发红包", "给我买", "帮我买", "爆金币", "谁付钱"]
        if treatCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/22-", 18))
        }

        // 19. 防滑入朋友区 / 树洞 / 聊工作太正经
        let friendzoneCues = ["朋友区", "好哥们", "树洞", "男闺蜜", "没火花", "像朋友", "聊工作"]
        if friendzoneCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/23-", 17))
        }

        // 20. 搞砸翻车急救 / 表白被拒后同事同学见面尴尬
        let damageCues = ["搞砸", "翻车", "表白被拒", "太急了", "还不熟", "发长文", "说重了", "怎么救", "补救"]
        if damageCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/24-", 18))
        }

        // 21. 三级量化止损 & 自我踩坑复盘
        let stopLossCues = ["该放弃吗", "还有机会吗", "要不要继续", "没戏", "我错在哪", "复盘", "自我诊断"]
        if stopLossCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/25-", 17))
        }

        // 22. 线下约会流程 / 牵手进挪 / 转场 / 二约张力
        let irlDateCues = ["第一次约会", "约会流程", "见面聊什么", "牵手", "肢体接触", "进挪", "转场", "约会冷场", "二约"]
        if irlDateCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/26-", 17))
        }

        // 23. 朋友圈高价值展示面怎么发
        let showcaseCues = ["展示面", "怎么发朋友圈", "发动态", "配文", "换头像", "拍照"]
        if showcaseCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/27-", 17))
        }

        // 24. 长期关系保鲜 / 钝化 / 彩礼家务见家长
        let ltrCues = ["在一起久", "长期关系", "平淡", "钝化", "倦怠", "老夫老妻", "见家长", "同居", "家务", "彩礼", "纪念日"]
        if ltrCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/28-", 17))
        }

        // 25. 已读不回 / 断联复联重启
        let reviveCues = ["已读不回", "没回我", "断联", "复联", "隔了几天", "好久没聊", "重新联系", "冷掉了"]
        if reviveCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/29-", 17))
        }

        // 26. 六层卡点诊断 & 聊天四步法
        let bottleneckCues = ["卡点", "瓶颈", "为什么聊不动", "聊不下去", "接话方法", "总是冷场", "提高聊天"]
        if bottleneckCues.contains(where: { lower.contains($0) }) {
            hits.append(("combat/30-", 17))
        }

        return hits
    }

    /// 按聊天内容 + 可选亲密度分值，四维智能匹配最相关的 1~N 篇实战 Skill。
    func route(for chatText: String, warmthScore: Int? = nil, limit: Int = 2) -> [GoutouSkillDocument] {
        let allDocs = documents
        guard !allDocs.isEmpty, limit > 0 else { return [] }
        let normalized = chatText.lowercased()
        let microSignals = Self.detectMicroSignals(in: chatText)
        let stageTag = Self.stageTag(forWarmthScore: warmthScore)

        var scored: [(doc: GoutouSkillDocument, score: Int)] = []
        scored.reserveCapacity(allDocs.count)

        for doc in allDocs {
            var score = 0

            // 1. 关键词命中打分
            for kw in doc.keywords {
                let k = kw.lowercased()
                if !k.isEmpty, normalized.contains(k) {
                    score += (k.count >= 3 ? 6 : 4)
                }
            }

            // 2. 隐性微信微信号意图加权
            for sig in microSignals where doc.id.hasPrefix(sig.idPrefix) {
                score += sig.bonus
            }

            guard score > 0 else { continue }

            // 3. 类别实战优先权（命中关键词的用户自建秘籍最高优先 > 高手实战 > 实战指南 > 专业知识）
            switch doc.category {
            case "custom": score += 40
            case "combat": score += 5
            case "practical": score += 2
            default: break
            }

            // 4. 亲密度阶段匹配微加权（如 S1 破冰 / S4 暧昧 / S5 确认）
            if let stageTag, let docStages = doc.stages, docStages.contains(stageTag) {
                // 仅对专属少数阶段的精准卡加权（全阶段通用卡不额外膨胀分值）
                if docStages.count <= 4 {
                    score += 3
                }
            }

            // 5. 安全与法律红线最高提权
            if doc.id.contains("17-中国法律") || doc.id.contains("05-PUA操控") {
                score += 10
            }

            scored.append((doc, score))
        }

        if scored.isEmpty {
            // 智能默认兜底：按阶段给最实用高手实战卡 + 去 AI 味铁律
            var defaults: [GoutouSkillDocument] = []
            let preferredIDs: [String]
            switch stageTag {
            case "S1":
                preferredIDs = ["combat/03-", "combat/04-", "combat/20-"]
            case "S5", "S6":
                preferredIDs = ["combat/17-", "combat/09-", "combat/20-"]
            default:
                preferredIDs = ["combat/07-", "combat/20-", "combat/04-"]
            }
            for prefix in preferredIDs {
                if let hit = allDocs.first(where: { $0.id.hasPrefix(prefix) }) {
                    defaults.append(hit)
                }
                if defaults.count >= limit { break }
            }
            if defaults.isEmpty {
                defaults = allDocs.filter {
                    $0.title.contains("实战话术编排器") || $0.title.contains("场景感、松弛感")
                }
            }
            return Array(defaults.prefix(limit))
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return Self.categoryPriority(lhs.doc.category) > Self.categoryPriority(rhs.doc.category)
            }
            .prefix(limit)
            .map(\.doc)
    }

    private static func categoryPriority(_ category: String) -> Int {
        switch category {
        case "custom": return 4
        case "combat": return 3
        case "practical": return 2
        default: return 1
        }
    }

    /// 按整行边界安全裁切，绝不拦腰截断半句话。
    static func clipAtLineBoundary(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        var resultLines: [String] = []
        var total = 0
        for line in trimmed.components(separatedBy: .newlines) {
            let addLen = line.count + (resultLines.isEmpty ? 0 : 1)
            if total + addLen > maxLength {
                if resultLines.isEmpty {
                    return String(line.prefix(maxLength))
                }
                break
            }
            resultLines.append(line)
            total += addLen
        }
        return resultLines.joined(separator: "\n")
    }

    /// 组装要注入到 System Prompt 的按需参考上下文（零拦腰截断，自动附带去 AI 味口语闸门）。
    func routedPromptSupplement(
        for chatText: String,
        warmthScore: Int? = nil,
        maxDocs: Int = 2,
        includeStyleGate: Bool = true
    ) -> (titles: [String], promptBlock: String) {
        let matched = route(for: chatText, warmthScore: warmthScore, limit: maxDocs)
        guard !matched.isEmpty else { return ([], "") }

        let titles = matched.map(\.title)
        let blocks = matched.map { doc -> String in
            let budget = (doc.category == "combat" || doc.category == "custom") ? 640 : 520
            let snippet = Self.clipAtLineBoundary(doc.promptExcerpt, maxLength: budget)
            return "【参考：\(doc.title)（\(doc.categoryLabel)）】\n\(snippet)"
        }.joined(separator: "\n\n")

        let alreadyHasStyleDoc = matched.contains(where: { $0.id.hasPrefix("combat/20-") })
        let styleGateLine = (includeStyleGate && !alreadyHasStyleDoc)
            ? "\n\n【表达闸门（必守）】微信活人短句优先（8~24字，删除多余句末句号），单条只做1个主动作，严禁「我理解你的感受/对齐预期/尊重你的边界/期待回复」等AI客服腔；三条备选必须策略真正拉开，严禁替用户编造未确认空档或位置。"
            : ""

        let header = """
        【狗头军师精选实战 Skill 按需挂载（已智能命中 \(matched.count) 篇，请自然融会贯通到判断与回复中，绝不生硬背术语）】
        \(blocks)\(styleGateLine)
        """
        return (titles, header)
    }

    /// 专供键盘 0.3s 极速 SSE 流式润色 / 换批链路使用的超紧凑招式提示（<= 190 字，零延迟拖累）。
    func routedCompactStyleCue(for chatText: String, warmthScore: Int? = nil) -> String {
        let matched = route(for: chatText, warmthScore: warmthScore, limit: 1)
        let primaryCue: String = {
            guard let doc = matched.first else { return "" }
            if let cue = doc.streamCue, !cue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "[\(doc.title)] \(cue)"
            }
            if !doc.summary.isEmpty {
                return "[\(doc.title)] \(doc.summary.prefix(72))"
            }
            return ""
        }()
        let deAIGate = "表达要求：微信真人口语8~22字、少用句末句号、单条单动作、禁AI客服腔。"
        if primaryCue.isEmpty { return deAIGate }
        return "实战招式：\(primaryCue)\n\(deAIGate)"
    }

    /// 本地离线快速风险与潜台词初筛（断网也能立刻给出一句靠谱判断 + 3 条应急回复）。
    func offlineQuickAssist(for text: String) -> (headline: String, guideTitle: String, replies: [String]) {
        let matched = route(for: text, limit: 1).first
        let lower = text.lowercased()

        if lower.contains("忙") || lower.contains("累") || lower.contains("加班") || lower.contains("崩溃") || lower.contains("难过") {
            return (
                "先接住情绪再轻陪伴，别急着讲大道理",
                matched?.title ?? "战术共情、情绪价值与非暴力深度安抚",
                [
                    "听着今天够折腾的，先喘口气别硬撑着回工作消息了",
                    "换我遇到这事估计也得郁闷半天，想吐槽我随时在",
                    "今晚就当合法摆烂夜，缓过来再吃顿热乎的回血"
                ]
            )
        }
        if lower.contains("约") || lower.contains("吃饭") || lower.contains("见面") || lower.contains("周末") || lower.contains("有空") {
            return (
                "给具体且低压力的二选一，保留双方退路",
                matched?.title ?? "事件驱动低压力邀约与约会前中后黄金闭环",
                [
                    "周六下午喝杯咖啡还是晚上吃顿热乎的？要是这周太累改下周也完全没事",
                    "附近有家氛围挺舒服不用排队的小馆，周末挑个你轻松的时间一起去试试？",
                    "看你这周安排紧不紧，有空咱就出来透透气，累了就在家好好充电"
                ]
            )
        }
        if lower.contains("算了") || lower.contains("随便") || lower.contains("哦") || lower.contains("嗯") || lower.contains("不聊了") || lower.contains("哈哈") {
            return (
                "对方情绪偏低或冷淡，先稳住节奏别追问施压",
                matched?.title ?? "敷衍短句、去洗澡了与冷场救场破局",
                [
                    "感觉你今天有点累了，我不打扰你先好好休息，缓过来随时找我",
                    "刚刚是不是哪句话没说到点子上？有想法直接跟我说就行",
                    "行那你先忙手头的事，明儿我挖个更好玩的再来逗你"
                ]
            )
        }
        if lower.contains("借钱") || lower.contains("帮我") || lower.contains("不想") || lower.contains("拒绝") {
            return (
                "态度温和、边界清晰，不必过度解释和内疚",
                matched?.title ?? "高情商拒绝他人",
                [
                    "谢谢你想到我，不过最近我自己安排也挺紧，这次确实帮不上忙啦",
                    "这事我这边不太方便接手，怕耽误你进度，你看看要不要换个方案",
                    "理解你的处境，但我自己也有固定规划，这块实在周转不开哈"
                ]
            )
        }
        if lower.contains("吵") || lower.contains("生气") || lower.contains("烦") || lower.contains("怪你") {
            return (
                "先降温停火，区分感受与事实再谈解决",
                matched?.title ?? "微信吵架冷战修复与危险度分档止血（Gottman修复术）",
                [
                    "刚才那句确实是我没考虑周全，让你心里不舒服了，这事怪我",
                    "不想咱俩憋着气过夜，等你稍微消点气我认真听你把委屈说完",
                    "我先缓 20 分钟冷静下，不想情绪上头说伤人的话，晚点回来好好聊"
                ]
            )
        }

        return (
            "保持松弛自然，一次只做一个主动作，留出好接的钩子",
            matched?.title ?? "高段位推拉张力、故意曲解与角色扮演小剧场",
            [
                "哈哈你这个角度挺有意思的，展开说说？",
                "懂你意思，换我遇到这事估计也得琢磨半天",
                "刚看到个特好玩的事一下想到你，今天过得怎么样？"
            ]
        )
    }

    /// 8 大源自实战指南的键盘内离线速发锦囊（零网络可用）。
    static let offlineDecks: [GoutouOfflineTacticDeck] = [
        GoutouOfflineTacticDeck(
            id: "icebreak",
            icon: "sparkles",
            title: "轻松破冰",
            subtitle: "不查户口、带画面感自然开场",
            principle: "用现场细节 + 低压力分享开场，绝不连环发问。",
            lines: [
                "刚才路过一家店突然想到你之前提过这个，笑死",
                "今日份随机刷新：你现在是在摸鱼还是在认真拯救世界？",
                "刚看到一个特别离谱的冷知识，第一反应居然是想发给你看",
                "忙完这一阵没？感觉再不冒泡我都快被你移出好友列表了哈哈",
                "刚喝到一杯还不错的咖啡，突然好奇你平时最常点什么"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "flirt",
            icon: "flame.fill",
            title: "氛围升温",
            subtitle: "松弛会撩、真诚欣赏不油腻",
            principle: "具体夸特质而非泛泛夸漂亮，留一点俏皮留白。",
            lines: [
                "你刚才那句话说得挺戳人的，怎么这么会抓重点",
                "发现跟你聊天有个副作用，时间过得莫名其妙快",
                "认真说一句，你身上这种又清醒又温柔的感觉挺难得的",
                "行吧，今天这波算你赢了，下次换我请回来",
                "你要是再这么会说话，我可就要把你排进今日最佳了"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "invite",
            icon: "calendar.badge.plus",
            title: "自然邀约",
            subtitle: "低压力二选一、可退出更体面",
            principle: "给明确时间地点 + 轻松退路，把同意门槛降到最低。",
            lines: [
                "周六下午我刚好去那片办事，顺路请你喝杯咖啡呀，看你方便不",
                "最近发现一家特别适合聊天的馆子，周五晚或者周日下午你有空吗？",
                "感觉光在微信上聊不够过瘾，什么时候约出来边吃边聊？",
                "要是这周安排满了完全没关系，你定个轻松的时间就行",
                "吃完饭还能顺便逛逛吹吹风，全程无压力，随时想回都可以"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "empathy",
            icon: "heart.fill",
            title: "情绪价值",
            subtitle: "先接住感受、再给稳稳的托底",
            principle: "先共情情绪本身，不急着分析对错和说教。",
            lines: [
                "听完我都替你觉得累，今天能扛下来已经很厉害了",
                "别急着责怪自己，换谁处在这个位置都很难一次做完美",
                "想发泄就尽管说，我负责站在你这边听着，不讲大道理",
                "你现在最需要的是先喘口气，天塌不下来，慢慢来",
                "能把这些告诉我挺好的，至少不用一个人憋着消化"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "rescue",
            icon: "wand.and.stars",
            title: "化解冷场",
            subtitle: "接住「哦/哈哈/嗯」、反客为主",
            principle: "不追着问「怎么了」，轻轻转场或自嘲接球。",
            lines: [
                "哈哈看来这波话题成功把天聊进了死胡同，换个频道！",
                "收到你的简短回复，我猜你现在大概率正忙或者放空中",
                "行，那我先收队啦，等你充完电满血复活咱们再续上",
                "突然想到个好玩的，问你个二选一……",
                "我发现咱俩刚刚默契地陷入了沉默，这算不算一种心有灵犀"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "conflict",
            icon: "bolt.shield.fill",
            title: "理性修复",
            subtitle: "降温停火、护边界不内耗",
            principle: "先表达在意关系，再陈述自己的具体感受，不贴标签。",
            lines: [
                "我想好好解决这件事，不想在情绪上头的时候说伤人的话",
                "刚刚那句话让我有点不舒服，但我知道你可能不是那个意思",
                "我需要一点时间冷静一下，不是冷暴力，晚点整理好了我来找你聊",
                "这件事我也有没沟通到位的地方，咱们对一下彼此真实的期待吧",
                "我可以接受不同意见，但希望我们表达的时候都能留点尊重"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "refuse",
            icon: "hand.raised.fill",
            title: "高情商拒绝",
            subtitle: "体面护边界、温和且坚定",
            principle: "先肯定心意，再明确说不，减少冗长借口以免被反攻。",
            lines: [
                "谢谢你想到我，不过这事确实超出我目前的精力范围，这次就婉拒啦",
                "我这边有自己的安排，实在抽不开身，先提前跟你说一声免得耽误你",
                "理解你的想法，不过这个方式我不太舒服，咱们换个双方都自在的做法吧",
                "这笔钱我确实周转不开，帮不上忙挺抱歉的，希望你早点顺利解决",
                "挺感谢你的好意，但我现在更想按自己的节奏来"
            ]
        ),
        GoutouOfflineTacticDeck(
            id: "work",
            icon: "briefcase.fill",
            title: "职场体面",
            subtitle: "向上汇报、托人办事、优雅推活",
            principle: "结论先行 + 给方案选项 + 明确时间节点。",
            lines: [
                "收到，这块我先梳理两个备选方案，今天下午 5 点前发您定夺",
                "麻烦您百忙之中抽两分钟帮看下这个关键点，我已把重点标出来了，非常感谢！",
                "目前手头 A 项目节点较紧，如果这个需求优先级更高，您看我先暂停哪一块？",
                "感谢提醒，这部分细节我马上复核一遍，确认无误后同步到群里",
                "上次按您的思路调整后效果很明显，这次有个新进展想请教下您的看法"
            ]
        ),
    ]
}
