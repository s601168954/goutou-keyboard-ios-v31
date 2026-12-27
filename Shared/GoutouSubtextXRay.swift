import Foundation

// MARK: - 2. 反向读心 · 话术 X 光照妖镜（识别画饼 / 养鱼 / 推拉 / 情感勒索 / 煤气灯 + 反制回复）

struct GoutouXRayReport: Equatable {
    let originalText: String
    let verdictBadge: String     // 🟢 真诚绿旗 / 🟡 模糊试探 / 🟠 画饼养鱼 / 🔴 PUA·情感勒索预警
    let riskLevel: Int           // 0 = 绿旗, 1 = 轻度试探, 2 = 套路/养鱼, 3 = 红旗操控
    let surfaceMeaning: String   // 表面意思
    let realSubtext: String      // 真实潜台词
    let tacticName: String       // 命中的套路/心理机制名
    let counterReplies: [String] // 3 条不吵不闹、体面夺回主动权的反制回复
}

enum GoutouSubtextXRay {

    private struct PatternRule {
        let keywords: [String]
        let riskLevel: Int
        let badge: String
        let tactic: String
        let surface: String
        let subtext: String
        let counters: [String]
    }

    private static let rules: [PatternRule] = [
        PatternRule(
            keywords: ["借钱", "转我", "急用", "投资", "稳赚", "刷单", "验证码", "周转一下"],
            riskLevel: 3,
            badge: "🔴 资金/诈骗红旗预警",
            tactic: "金钱试探 / 杀猪盘高危信号",
            surface: "声称遇到紧急困难或好机会需要你转钱",
            subtext: "极高概率利用情感信任做资金索取或诈骗，未核实身份前绝对零转账！",
            counters: [
                "涉及钱的事我一贯原则是不在线上转，抱歉啦",
                "我自己的资金都在定期里动不了，帮不上这个忙",
                "这方面我完全不懂也不碰，你还是走正规渠道吧"
            ]
        ),
        PatternRule(
            keywords: ["你要是爱我", "如果真的喜欢我", "连这点都做不到", "你不就是", "真让我失望", "我都是为你好"],
            riskLevel: 3,
            badge: "🔴 情感勒索 / 煤气灯预警",
            tactic: "愧疚感操控与道德绑架（《05-PUA操控与伦理替代》）",
            surface: "把你的边界说成“不够爱/不懂事”",
            subtext: "试图通过制造内疚感让你放弃底线服从 TA 的要求，健康关系不会拿“爱不爱”当筹码。",
            counters: [
                "在意你和我有自己的边界并不冲突，咱们就事论事好吗",
                "拿爱不爱来压我只会让我觉得累，你直接说你希望我怎么做就行",
                "我尊重你的感受，但也希望你别用这种方式给我贴标签"
            ]
        ),
        PatternRule(
            keywords: ["你别多想", "你想太多了", "太敏感", "开个玩笑而已", "至于吗", "小题大做"],
            riskLevel: 3,
            badge: "🔴 煤气灯否认感受预警",
            tactic: "Gaslighting 否定合理情绪（《05-PUA操控与伦理替代》）",
            surface: "轻描淡写把问题归咎于你“敏感/开不起玩笑”",
            subtext: "回避自己越界或敷衍的事实，把锅反扣给你让你自我怀疑。",
            counters: [
                "是不是玩笑要看听的人舒不舒服，我刚才确实不太自在",
                "我没有小题大做，只是坦诚告诉你我的底线在哪里",
                "好呀，那以后类似玩笑咱们都少开，相处会更舒服"
            ]
        ),
        PatternRule(
            keywords: ["最近太忙", "等忙完", "有空再约", "改天吧", "下次一定", "最近状态不好"],
            riskLevel: 2,
            badge: "🟠 画饼缓兵 / 优先级偏低",
            tactic: "模糊拖延（《关系投入失衡》）",
            surface: "用“忙/改天”礼貌搁置见面或推进",
            subtext: "大概率当前你在 TA 的优先级靠后，或者不想直接拒绝又想保留选项；若连续 2 次不给替代时间就是婉拒。",
            counters: [
                "理解，那你先专心忙这一阵，等真有空了你来约我",
                "行呀，那咱们先不强行凑时间，你忙完顺手冒泡就行",
                "没问题，正好我也把这周安排一下，有缘再约"
            ]
        ),
        PatternRule(
            keywords: ["最好的朋友", "像哥哥", "像妹妹", "不想谈恋爱", "怕伤害你", "我现在没准备好"],
            riskLevel: 2,
            badge: "🟠 模糊边界 / 养鱼预警",
            tactic: "好人卡 + 保留情绪供给（《关系投入失衡》）",
            surface: "表达目前不想确立关系但又夸你很好",
            subtext: "享受你提供的情绪价值但不想承担关系责任；别试图用“更对 TA 好”来感动对方。",
            counters: [
                "谢谢你坦诚说清楚，我也更喜欢边界清晰的关系",
                "懂你意思，那咱们就退回普通朋友的节奏，彼此都轻松",
                "没关系，感情本来就讲究双向刚好，祝你接下来都顺利"
            ]
        ),
        PatternRule(
            keywords: ["前任", "前男友", "前女友", "别人追我", "好多异性", "他比你"],
            riskLevel: 2,
            badge: "🟠 嫉妒操控 / 抬价试探",
            tactic: "三角对比制造危机感（《20-经典社交体系风险边界》）",
            surface: "有意无意展示竞争者或拿你和别人比较",
            subtext: "要么在测试你会不会吃醋失态，要么借外部追求者抬高自身身价；绝不接招吃醋。",
            counters: [
                "挺好呀，说明你确实挺有魅力的哈哈",
                "每个人节奏和风格不一样，我从来不跟别人比这个",
                "听起来他挺不错的，那你可要好好考虑清楚哦"
            ]
        ),
        PatternRule(
            keywords: ["哦", "嗯", "行吧", "随便", "都行", "呵呵", "算了"],
            riskLevel: 1,
            badge: "🟡 情绪低落 / 敷衍降温",
            tactic: "低能量单字回复",
            surface: "极简回复，不接话也不抛新话题",
            subtext: "可能真在忙/累了，也可能对你刚才那句略有不满；此时最忌连环追问“你怎么了”。",
            counters: [
                "感觉你今天有点累了，先不打扰你好好歇着，晚点聊",
                "收到，那我先去忙手头的事啦，想聊随时喊我",
                "行，那咱们先把这茬放一放，等你满血复活再续上"
            ]
        ),
    ]

    /// 1 毫秒端侧照妖镜透视（键盘与主 App 共用，断网也 100% 可用）。
    static func inspect(_ rawText: String) -> GoutouXRayReport {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return GoutouXRayReport(
                originalText: "",
                verdictBadge: "🔍 等待扫描",
                riskLevel: 0,
                surfaceMeaning: "复制对方发来的一句让你拿不准或有点别扭的话",
                realSubtext: "X 光照妖镜会结合 43 篇心理学与反 PUA 知识库秒级透视潜台词并给反制话术。",
                tacticName: "潜台词透视引擎",
                counterReplies: []
            )
        }

        for rule in rules {
            if rule.keywords.contains(where: { text.contains($0) }) {
                return GoutouXRayReport(
                    originalText: text,
                    verdictBadge: rule.badge,
                    riskLevel: rule.riskLevel,
                    surfaceMeaning: rule.surface,
                    realSubtext: rule.subtext,
                    tacticName: rule.tactic,
                    counterReplies: rule.counters
                )
            }
        }

        // 衔接中国微信黑话 / 微表情破译词典（精准识别「我去洗澡了 / 在干嘛 / [微笑] / 原则上可以」等！）
        if let dictHit = GoutouWeChatSubtextDict.match(text) {
            let badge: String
            switch dictHit.riskLevel {
            case 0: badge = "🟢 绿旗信号 · \(dictHit.category)"
            case 1: badge = "🟡 细品信号 · \(dictHit.category)"
            case 2: badge = "🟠 暗语预警 · \(dictHit.category)"
            default: badge = "🔴 红旗警报 · \(dictHit.category)"
            }
            return GoutouXRayReport(
                originalText: text,
                verdictBadge: badge,
                riskLevel: dictHit.riskLevel,
                surfaceMeaning: dictHit.surface,
                realSubtext: dictHit.decoded,
                tacticName: "微信暗语破译「\(dictHit.phrase)」",
                counterReplies: dictHit.bestReplies
            )
        }

        // 未命中负面套路 → 判断正向信号强度
        let positiveSignals = ["想你", "见面", "一起", "照片", "分享", "哈哈", "关心", "早点睡", "到了告诉我", "喜欢"]
        let posHits = positiveSignals.filter { text.contains($0) }.count
        if posHits >= 1 || text.count >= 18 {
            return GoutouXRayReport(
                originalText: text,
                verdictBadge: "🟢 真诚绿旗 · 积极互动",
                riskLevel: 0,
                surfaceMeaning: "对方愿意花字数表达或主动提供情绪/生活细节",
                realSubtext: "未检测到操控或敷衍套路，对方当下敞开度不错，可以自然接住细节并顺势推进。",
                tacticName: "正向互惠窗口",
                counterReplies: [
                    "哈哈听你这么说我都跟着开心了，展开讲讲细节？",
                    "确实挺有意思的，下次见面必须现场听你再吐槽一遍",
                    "懂你这种感觉，你平时也这么会抓生活小细节吗"
                ]
            )
        }

        return GoutouXRayReport(
            originalText: text,
            verdictBadge: "🟡 中性试探 · 观望反馈",
            riskLevel: 1,
            surfaceMeaning: "常规日常互动，信息量较短",
            realSubtext: "没有明显红旗也没有强升温信号，建议轻松抛一个小钩子测试对方接球意愿。",
            tacticName: "轻量社交校准",
            counterReplies: [
                "行呀，你今天过得还算顺利不？",
                "哈哈刚好我也在想这事，你一般怎么看？",
                "懂了，那等会儿有空咱们再细聊这茬"
            ]
        )
    }

    /// 键盘内 10 大「1 秒微意图」战略指令库（点一下直接按战略意图生成，不用让 AI 瞎猜）。
    static let quickIntents: [(id: String, title: String, instruction: String)] = [
        ("invite", "🎯 试探邀约", "战略意图：借当前话题自然抛一个具体、低压力、可退出的线下见面或吃饭邀约。"),
        ("tease", "🔥 极限拉扯", "战略意图：轻度调侃+欲擒故纵拉扯，夸人藏半句，制造松弛张力与情绪波动，绝不油腻。"),
        ("comfort", "🫶 温柔哄好", "战略意图：第一时间站在对方这边接住委屈情绪，不讲大道理，给足安全感与托底。"),
        ("flip", "♟️ 反客为主", "战略意图：打破被动问答局面，用轻松反问或生活分享把聊天主导权拉回自己手里。"),
        ("refuse", "🛡️ 优雅拒绝", "战略意图：态度温和但立场坚定地拒绝不合理请求，不编冗长借口、不内疚，体面护边界。"),
        ("test", "🧭 查探真心", "战略意图：用不暴露需求感的轻松方式，测试对方是否真有诚意继续推进而非吊着养鱼。"),
        ("ladder", "🪜 借坡下驴", "战略意图：双方僵持或略尴尬时，体面给彼此一个轻松台阶下，自然化解紧张氛围。"),
        ("humor", "😂 幽默自嘲", "战略意图：用高段位轻松自嘲或神反转接梗，瞬间把干巴对话聊活。"),
        ("ice", "🧊 冷战破冰", "战略意图：不卑微不翻旧账，率先释放克制善意打破冷战僵局，重开理性沟通。"),
        ("end", "🌙 体面收尾", "战略意图：在气氛还不错时主动优雅收线，留下好印象和下次自然续聊的钩子。"),
    ]
}
