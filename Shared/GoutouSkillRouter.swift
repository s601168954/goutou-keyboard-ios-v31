import Foundation

// MARK: - 完整版 shengjidaguai-china/goutoujunshi 43 篇知识库与按需路由引擎

struct GoutouSkillDocument: Codable, Equatable, Identifiable {
    let id: String
    let category: String        // "practical" | "knowledge"
    let categoryLabel: String   // "实战指南" | "专业知识"
    let title: String
    let summary: String
    let keywords: [String]
    let promptExcerpt: String
    let body: String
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

/// 完整版 `goutoujunshi` Skill 路由器（App 与键盘共用，纯 Foundation）。
///
/// 严格遵循上游 `SKILL.md` 的「按需加载」策略：
/// - 绝不把 43 篇文档全量塞进 Prompt 浪费 Token；
/// - 每次分析时根据聊天文本与意图关键词，精准命中 1~2 篇最相关的专业参考，注入核心方法论摘要；
/// - 同时内置 8 套源自 43 篇实战指南的离线速发锦囊（断网/未配 Key 也能在键盘里 1 秒发高情商回复）。
final class GoutouSkillRouter {
    static let shared = GoutouSkillRouter()

    private(set) var documents: [GoutouSkillDocument] = []
    private var isLoaded = false
    private let lock = NSLock()

    private init() {}

    func loadIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !isLoaded else { return }
        isLoaded = true

        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "goutou-skill-kb", withExtension: "json", subdirectory: "SkillKB"),
            Bundle.main.url(forResource: "goutou-skill-kb", withExtension: "json"),
        ]
        for case let url? in candidateURLs {
            if let data = try? Data(contentsOf: url),
               let bundle = try? JSONDecoder().decode(GoutouSkillBundle.self, from: data) {
                documents = bundle.documents
                return
            }
        }
    }

    var practicalDocs: [GoutouSkillDocument] {
        loadIfNeeded()
        return documents.filter { $0.category == "practical" }
    }

    var knowledgeDocs: [GoutouSkillDocument] {
        loadIfNeeded()
        return documents.filter { $0.category == "knowledge" }
    }

    /// 按聊天内容精准匹配 1~2 篇最相关的 `goutoujunshi` 知识库/实战参考。
    func route(for chatText: String, limit: Int = 2) -> [GoutouSkillDocument] {
        loadIfNeeded()
        guard !documents.isEmpty else { return [] }
        let normalized = chatText.lowercased()

        var scored: [(doc: GoutouSkillDocument, score: Int)] = []
        scored.reserveCapacity(documents.count)

        for doc in documents {
            var score = 0
            for kw in doc.keywords {
                let k = kw.lowercased()
                if !k.isEmpty, normalized.contains(k) {
                    score += (k.count >= 3 ? 6 : 4)
                }
            }
            // 安全与危机、PUA 操控边界命中时优先提权
            if score > 0 && (doc.id.contains("17-中国法律") || doc.id.contains("05-PUA操控")) {
                score += 8
            }
            if score > 0 {
                scored.append((doc, score))
            }
        }

        if scored.isEmpty {
            // 默认按 SKILL.md 规则加载「实战话术编排器」+「场景感、松弛感与社交校准」
            let defaults = documents.filter {
                $0.title.contains("实战话术编排器") || $0.title.contains("场景感、松弛感")
            }
            return Array(defaults.prefix(limit))
        }

        return scored
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.doc.category == "practical" && $1.doc.category != "practical"
            }
            .prefix(limit)
            .map(\.doc)
    }

    /// 组装要注入到 System Prompt 的按需参考上下文（约 700~1100 字，兼顾深度与速度）。
    func routedPromptSupplement(for chatText: String, maxDocs: Int = 2) -> (titles: [String], promptBlock: String) {
        let matched = route(for: chatText, limit: maxDocs)
        guard !matched.isEmpty else { return ([], "") }

        let titles = matched.map(\.title)
        let blocks = matched.map { doc -> String in
            let snippet = String(doc.promptExcerpt.prefix(460))
            return "【参考：\(doc.title)（\(doc.categoryLabel)）】\n\(snippet)"
        }.joined(separator: "\n\n")

        let header = """
        【goutoujunshi 完整知识库按需参考（已自动命中 \(matched.count) 篇，请融会贯通到分析与回复中，不要生硬背诵术语）】
        \(blocks)
        """
        return (titles, header)
    }

    /// 本地离线快速风险与潜台词初筛（断网也能立刻给出一句靠谱判断 + 3 条应急回复）。
    func offlineQuickAssist(for text: String) -> (headline: String, guideTitle: String, replies: [String]) {
        let matched = route(for: text, limit: 1).first
        let lower = text.lowercased()

        if lower.contains("忙") || lower.contains("累") || lower.contains("加班") || lower.contains("崩溃") || lower.contains("难过") {
            return (
                "先接住情绪再轻陪伴，别急着讲大道理",
                matched?.title ?? "为他人提供情绪价值",
                [
                    "听着就够折腾的，今天真的辛苦啦，先喘口气别硬撑",
                    "抱抱，这事换谁都得郁闷一会儿，想吐槽我随时在",
                    "先好好歇着，不用急着回我，缓过来了咱们去吃顿好的"
                ]
            )
        }
        if lower.contains("约") || lower.contains("吃饭") || lower.contains("见面") || lower.contains("周末") || lower.contains("有空") {
            return (
                "给具体且低压力的二选一，保留双方退路",
                matched?.title ?? "主动表达、第一次见面与自然接触",
                [
                    "我刚好也想出门透透气，周六下午喝杯咖啡还是晚上吃顿热乎的？",
                    "这周六晚上我刚好有空，附近有家氛围挺舒服的店，要不要一起去试试",
                    "看你时间怎么方便，要是这周太累咱们改下周也完全没关系"
                ]
            )
        }
        if lower.contains("算了") || lower.contains("随便") || lower.contains("哦") || lower.contains("嗯") || lower.contains("不聊了") {
            return (
                "对方情绪偏低或冷淡，先稳住节奏别追问施压",
                matched?.title ?? "关系投入失衡与沟通修复",
                [
                    "感觉你今天有点累了，我不打扰你先好好休息，想聊了随时找我",
                    "刚刚是不是哪句话没说到点子上？你要是有想法可以直接跟我说",
                    "好呀，那你先忙手头的事，晚点状态好了咱们再聊"
                ]
            )
        }
        if lower.contains("借钱") || lower.contains("帮我") || lower.contains("不想") || lower.contains("拒绝") {
            return (
                "态度温和、边界清晰，不必过度解释和内疚",
                matched?.title ?? "高情商拒绝他人",
                [
                    "谢谢你想到我，不过最近我自己安排也比较紧，这次确实帮不上忙啦",
                    "这事我这边不太方便接手，怕耽误你进度，你看看要不要换个方案",
                    "理解你的处境，但我自己也有固定规划，这块实在周转不开哈"
                ]
            )
        }
        if lower.contains("吵") || lower.contains("生气") || lower.contains("烦") || lower.contains("怪你") {
            return (
                "先降温停火，区分感受与事实再谈解决",
                matched?.title ?? "沟通、冲突与修复",
                [
                    "我能感觉到你现在挺委屈的，我们先不翻旧账，把眼前这件事说开好不好",
                    "刚才我语气也有点急，对不起，等我们都缓十分钟再好好聊这件事",
                    "我是想把问题解决掉而不是赢过你，你最介意的那一点是什么？"
                ]
            )
        }

        return (
            "保持松弛自然，一次只做一个主动作，留出好接的钩子",
            matched?.title ?? "实战话术编排器",
            [
                "哈哈你这个角度挺有意思的，展开说说？",
                "懂你意思，换我遇到这事估计也得琢磨半天",
                "刚好我也想到这茬了，你今天过得怎么样？"
            ]
        )
    }

    /// 8 大源自 43 篇 `goutoujunshi` 实战指南的键盘内离线速发锦囊（零网络可用）。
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
