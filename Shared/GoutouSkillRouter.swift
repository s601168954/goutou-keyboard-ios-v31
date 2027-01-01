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

    /// v5.0.21 (3.8)：判断关系是否为恋爱/暧昧（未知/空/普通熟人一律按非恋爱处理，绝不塞恋爱秘籍）
    static func isRomanticRelationship(_ relationship: String?) -> Bool {
        guard let raw = relationship?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return false
        }
        return ["恋爱", "暧昧", "对象", "女友", "男友", "恋人", "伴侣", "dating", "crush", "partner"].contains { raw.contains($0) }
    }

    /// v5.0.21 (3.8)：识别恋爱专属秘籍（对同事/老板/客户/朋友/家人/普通熟人必须过滤）
    static func isRomanticOnlyDocument(_ doc: GoutouSkillDocument) -> Bool {
        if doc.category == "custom" { return false }
        let generalSafeIDPrefixes = [
            "combat/15-", // 冲突与情绪降噪修复
            "combat/20-", // 去 AI 味活人口语闸门
        ]
        if generalSafeIDPrefixes.contains(where: { doc.id.hasPrefix($0) }) { return false }
        let generalTitleKeywords = ["拒绝", "边界", "高情商", "接话", "倾听", "情绪", "冲突", "法律", "防操控", "活人"]
        let romanticKeywords = ["恋爱", "暧昧", "撩", "约会", "表白", "脱单", "前任", "海王", "异性", "女生", "男生", "牵手", "调情", "心动", "冷战", "朋友区", "展示面", "亲密", "追", "彩礼", "见家长", "社交软件", "请客", "爆金币"]
        let titleAndSummary = doc.title + " " + doc.summary
        if romanticKeywords.contains(where: { titleAndSummary.contains($0) }) {
            return true
        }
        if doc.id.hasPrefix("combat/") {
            return !generalTitleKeywords.contains(where: { doc.title.contains($0) })
        }
        return false
    }

    /// 按最近多轮聊天内容 + 可选亲密度 + 关系先过滤，再精准匹配相关 Skill；没命中直接返回空数组，绝不硬塞不相关秘籍（v5.0.21 3.8）。
    func route(for chatText: String, warmthScore: Int? = nil, relationship: String? = nil, limit: Int = 2) -> [GoutouSkillDocument] {
        let allDocs = documents
        guard !allDocs.isEmpty, limit > 0 else { return [] }
        // 优先覆盖最近 6 行对话上下文，而不只看最后一句
        let lines = chatText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let recentText = lines.isEmpty ? chatText : lines.suffix(6).joined(separator: "\n")
        let normalized = recentText.lowercased()
        let microSignals = Self.detectMicroSignals(in: recentText)
        let stageTag = Self.stageTag(forWarmthScore: warmthScore)

        let filterOutRomantic: Bool = {
            if let rel = relationship?.trimmingCharacters(in: .whitespacesAndNewlines), !rel.isEmpty {
                return !Self.isRomanticRelationship(rel)
            }
            return false
        }()

        var scored: [(doc: GoutouSkillDocument, score: Int)] = []
        scored.reserveCapacity(allDocs.count)

        for doc in allDocs {
            if filterOutRomantic && Self.isRomanticOnlyDocument(doc) {
                continue
            }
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

        // v5.0.21 (3.8)：没命中就不塞秘籍，绝不再默认塞恋爱/推拉兜底卡！
        guard !scored.isEmpty else { return [] }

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

    /// 组装要注入到 System Prompt 的按需参考上下文（零拦腰截断，先按关系过滤，没命中就不塞）。
    func routedPromptSupplement(
        for chatText: String,
        warmthScore: Int? = nil,
        relationship: String? = nil,
        maxDocs: Int = 2,
        includeStyleGate: Bool = true
    ) -> (titles: [String], promptBlock: String) {
        let matched = route(for: chatText, warmthScore: warmthScore, relationship: relationship, limit: maxDocs)
        guard !matched.isEmpty else { return ([], "") }

        let titles = matched.map(\.title)
        let blocks = matched.map { doc -> String in
            let budget = (doc.category == "combat" || doc.category == "custom") ? 640 : 520
            let snippet = Self.clipAtLineBoundary(doc.promptExcerpt, maxLength: budget)
            return "【参考：\(doc.title)（\(doc.categoryLabel)）】\n\(snippet)"
        }.joined(separator: "\n\n")

        let alreadyHasStyleDoc = matched.contains(where: { $0.id.hasPrefix("combat/20-") })
        let styleGateLine = (includeStyleGate && !alreadyHasStyleDoc)
            ? "\n\n【表达闸门（必守）】微信活人短句优先（8~24字，删除多余句末句号），单条只做1个主动作，严禁「我理解你的感受/对齐预期/尊重你的边界/期待回复」等AI客服腔；三条备选必须策略真正拉开，严禁替用户编造未给过的时间、地点、金额或已做过的事。"
            : ""

        let header = """
        【狗头军师精选实战 Skill 按需挂载（已智能命中 \(matched.count) 篇，请自然融会贯通到判断与回复中，绝不生硬背术语）】
        \(blocks)\(styleGateLine)
        """
        return (titles, header)
    }

    /// 专供键盘 0.3s 极速 SSE 流式润色 / 换批链路使用的超紧凑招式提示（<= 190 字，按关系过滤，没命中就不塞）。
    func routedCompactStyleCue(for chatText: String, warmthScore: Int? = nil, relationship: String? = nil) -> String {
        let matched = route(for: chatText, warmthScore: warmthScore, relationship: relationship, limit: 1)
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
