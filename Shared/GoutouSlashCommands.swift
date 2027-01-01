import Foundation

// MARK: - 键盘内「极速斜杠指令」引擎（手不离键盘：打 `/约 周六晚看电影` 点 ✨ 或 ⚡ 秒变 3 条神句！）

struct GoutouSlashCommandMatch: Equatable {
    let command: String       // 例如 "/约"
    let label: String         // 例如 "低压力邀约"
    let argument: String      // 例如 "周六晚看电影"
    let rawDraftLength: Int   // 原斜杠草稿字数，用于原地整段替换！
    let systemDirective: String
}

enum GoutouSlashCommands {

    struct Spec {
        let triggers: [String]
        let label: String
        let example: String
        let directive: String
    }

    static let catalog: [Spec] = [
        Spec(
            triggers: ["/约", "/yue", "／约"],
            label: "低压力邀约",
            example: "/约 周六晚吃火锅",
            directive: "把用户给的简短约会想法写成 3 条自然松弛、有具体时间地点且给对方留轻松退路的微信邀约，绝不生硬压迫。"
        ),
        Spec(
            triggers: ["/哄", "/hong", "／哄"],
            label: "高段位哄人",
            example: "/哄 刚才忙忘了回消息",
            directive: "把用户给的理亏/惹对方不开心事由，写成 3 条先真诚接住情绪、不找借口甩锅、也不卑微跪舔的高段位安抚/道歉微信。"
        ),
        Spec(
            triggers: ["/拒", "/ju", "／拒"],
            label: "体面拒绝",
            example: "/拒 周末不想帮加班",
            directive: "把用户不想答应的事写成 3 条态度温和、边界清晰、不编冗长假借口、让对方体面接受的高情商拒绝微信。"
        ),
        Spec(
            triggers: ["/夸", "/kua", "／夸"],
            label: "高级夸赞",
            example: "/夸 她新换了发型",
            directive: "针对用户提到的细节，生成 3 条抓具体特质、真诚松弛、绝不油腻敷衍的高级夸赞微信，顺手留一个轻松接话钩子。"
        ),
        Spec(
            triggers: ["/撩", "/liao", "／撩"],
            label: "松弛升温",
            example: "/撩 刚聊到下班累",
            directive: "围绕用户给的场景写 3 条带轻度拉扯与偏爱感的松弛升温回复，高级俏皮、绝不油腻土味。"
        ),
        Spec(
            triggers: ["/怼", "/dui", "／怼"],
            label: "体面反击",
            example: "/怼 被阴阳怪气",
            directive: "针对对方阴阳怪气/越界冒犯，写 3 条不带脏字、四两拨千斤、笑着亮出底线把对方噎住的体面反击微信。"
        ),
        Spec(
            triggers: ["/撤", "/che", "／撤"],
            label: "优雅收尾",
            example: "/撤 先去忙了",
            directive: "生成 3 条在聊天氛围不错时主动优雅收尾、既不突兀又能留下好印象与下次钩子的微信。"
        ),
        Spec(
            triggers: ["/借", "/jie", "／借"],
            label: "托人办事",
            example: "/借 找学长帮忙内推",
            directive: "生成 3 条高情商托人办事/请教微信：先亮明来意、把对方成本降到最低、给足拒绝退路与真诚感谢。"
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
                        systemDirective: spec.directive
                    )
                }
            }
        }
        return nil
    }
}
