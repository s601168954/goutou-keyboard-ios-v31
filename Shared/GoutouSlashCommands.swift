import Foundation

// MARK: - 键盘内「极速斜杠指令」引擎（手不离键盘：打 `/约 周六晚看电影` 点 ✨ 或 ⚡ 秒变 3 条神句！）

struct GoutouSlashCommandMatch: Equatable {
    let command: String       // 例如 "/约"
    let label: String         // 例如 "低压力邀约"
    let argument: String      // 例如 "周六晚看电影"
    let rawDraftLength: Int   // 原斜杠草稿字数，用于原地整段替换！
    let systemDirective: String
    let offlineTemplates: [String]
}

enum GoutouSlashCommands {

    struct Spec {
        let triggers: [String]
        let label: String
        let example: String
        let directive: String
        let fallbackGenerator: (String) -> [String]
    }

    static let catalog: [Spec] = [
        Spec(
            triggers: ["/约", "/yue", "／约"],
            label: "低压力邀约",
            example: "/约 周六晚吃火锅",
            directive: "把用户给的简短约会想法写成 3 条自然松弛、有具体时间地点且给对方留轻松退路的微信邀约，绝不生硬压迫。",
            fallbackGenerator: { arg in
                let topic = arg.isEmpty ? "一起吃顿饭透透气" : arg
                return [
                    "突然想到好久没放松了，要不咱们安排一下\(topic)？看你时间方便不",
                    "我最近正好想去试试\(topic)，一个人太无聊了，赏脸搭个伙不哈哈",
                    "看你这周忙不忙，要是刚好有空咱们就去\(topic)，累的话改天也完全没事"
                ]
            }
        ),
        Spec(
            triggers: ["/哄", "/hong", "／哄"],
            label: "高段位哄人",
            example: "/哄 刚才忙忘了回消息",
            directive: "把用户给的理亏/惹对方不开心事由，写成 3 条先真诚接住情绪、不找借口甩锅、也不卑微跪舔的高段位安抚/道歉微信。",
            fallbackGenerator: { arg in
                let reason = arg.isEmpty ? "刚才没顾上你的感受" : arg
                return [
                    "刚刚确实是我没处理好（\(reason)），让你不舒服了真对不起，不找借口，下次一定更上心",
                    "能感觉到你有点小委屈，\(reason)这事算我理亏，请你喝杯爱喝的赔罪行不",
                    "别气啦，\(reason)确实是我疏忽了，你想吐槽尽管说，我老老实实听着"
                ]
            }
        ),
        Spec(
            triggers: ["/拒", "/ju", "／拒"],
            label: "体面拒绝",
            example: "/拒 周末不想帮加班",
            directive: "把用户不想答应的事写成 3 条态度温和、边界清晰、不编冗长假借口、让对方体面接受的高情商拒绝微信。",
            fallbackGenerator: { arg in
                let thing = arg.isEmpty ? "这件事" : arg
                return [
                    "谢谢你想到我，不过\(thing)我这边确实抽不开身，先跟你说一声免得耽误你安排",
                    "理解你的情况，但\(thing)确实超出我这阵子的精力范围了，这次只能先婉拒啦",
                    "真不太凑巧，\(thing)我这边已经有固定安排了，实在帮不上忙抱歉哈"
                ]
            }
        ),
        Spec(
            triggers: ["/夸", "/kua", "／夸"],
            label: "高级夸赞",
            example: "/夸 她新换了发型",
            directive: "针对用户提到的细节，生成 3 条抓具体特质、真诚松弛、绝不油腻敷衍的高级夸赞微信，顺手留一个轻松接话钩子。",
            fallbackGenerator: { arg in
                let detail = arg.isEmpty ? "你今天这波状态" : arg
                return [
                    "认真说一句，\(detail)真的挺戳审美点的，怎么这么会选",
                    "平时不太爱彩虹屁，但\(detail)确实让人眼前一亮",
                    "你身上这种把\(detail)拿捏得刚刚好的松弛感真的挺少见"
                ]
            }
        ),
        Spec(
            triggers: ["/撩", "/liao", "／撩"],
            label: "松弛升温",
            example: "/撩 刚聊到下班累",
            directive: "围绕用户给的场景写 3 条带轻度拉扯与偏爱感的松弛升温回复，高级俏皮、绝不油腻土味。",
            fallbackGenerator: { arg in
                let scene = arg.isEmpty ? "聊天" : arg
                return [
                    "本来还有点犯困，一聊到\(scene)瞬间清醒了，你说奇不奇怪",
                    "行吧，关于\(scene)这波算你赢了，下次见面记得让我扳回一城",
                    "发现跟你聊\(scene)特别容易上头，时间莫名其妙就溜走了"
                ]
            }
        ),
        Spec(
            triggers: ["/怼", "/dui", "／怼"],
            label: "体面反击",
            example: "/怼 被阴阳怪气",
            directive: "针对对方阴阳怪气/越界冒犯，写 3 条不带脏字、四两拨千斤、笑着亮出底线把对方噎住的体面反击微信。",
            fallbackGenerator: { arg in
                let ctx = arg.isEmpty ? "这番话" : arg
                return [
                    "哈哈你这话说得挺有意思的，不过关于\(ctx)我有我自己的节奏，就不劳费心啦",
                    "谢谢提醒，但\(ctx)这事我自己心里有数，就不麻烦你替我操心咯",
                    "听出来你挺有想法的，不过咱俩标准不太一样，各自开心就好"
                ]
            }
        ),
        Spec(
            triggers: ["/撤", "/che", "／撤"],
            label: "优雅收尾",
            example: "/撤 先去忙了",
            directive: "生成 3 条在聊天氛围不错时主动优雅收尾、既不突兀又能留下好印象与下次钩子的微信。",
            fallbackGenerator: { arg in
                let reason = arg.isEmpty ? "先忙会儿手头的事" : arg
                return [
                    "跟你聊得太顺差点忘了时间，我先去\(reason)啦，晚点再续上",
                    "我先去处理一下\(reason)，你今天也好好歇着，回头聊呀",
                    "先撤一步去\(reason)咯，留点话题下次接着聊哈哈"
                ]
            }
        ),
        Spec(
            triggers: ["/借", "/jie", "／借"],
            label: "托人办事",
            example: "/借 找学长帮忙内推",
            directive: "生成 3 条高情商托人办事/请教微信：先亮明来意、把对方成本降到最低、给足拒绝退路与真诚感谢。",
            fallbackGenerator: { arg in
                let ask = arg.isEmpty ? "请教一个小问题" : arg
                return [
                    "打扰一下，有件事想向你请教（\(ask)），我已把重点整理好了大概只需两分钟，你方便时看一眼就行，不方便完全没关系！",
                    "一直觉得你在\(ask)这块特别靠谱，想厚着脸皮请教下你的建议，忙的话千万别勉强，改天请你喝咖啡～",
                    "有个关于\(ask)的小忙想问问你方便不，绝不让你为难，顺手就行，先提前谢过啦！"
                ]
            }
        ),
    ]

    /// 检测输入框草稿末尾或整句是否命中极速斜杠指令（如 `/约 周六看电影`）。
    static func parse(_ rawDraft: String) -> GoutouSlashCommandMatch? {
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        for spec in catalog {
            for trig in spec.triggers {
                if trimmed.lowercased().hasPrefix(trig.lowercased()) {
                    let arg = String(trimmed.dropFirst(trig.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    return GoutouSlashCommandMatch(
                        command: spec.triggers[0],
                        label: spec.label,
                        argument: arg,
                        rawDraftLength: trimmed.count,
                        systemDirective: spec.directive,
                        offlineTemplates: spec.fallbackGenerator(arg)
                    )
                }
            }
        }
        return nil
    }
}
