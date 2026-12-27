import Foundation

// MARK: - 2. 无限自定义军师技能工坊 & 人设插件市场（App 与键盘实时同步，彻底无上限！）

struct GoutouCustomSkill: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String            // 如 "反内耗清醒教练"
    var icon: String            // SF Symbol
    var category: String        // 恋爱 / 职场 / 防坑 / 幽默 / 自定义
    var tagline: String         // 一句话简介
    var systemRule: String      // 核心策略指令（直接注入 AI System Prompt）
    var slashTrigger: String    // 可选斜杠指令（如 "/清醒"）
    var isEnabled: Bool
    var isBuiltIn: Bool

    init(
        id: UUID = UUID(),
        name: String,
        icon: String = "sparkles",
        category: String = "自定义",
        tagline: String,
        systemRule: String,
        slashTrigger: String = "",
        isEnabled: Bool = true,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.category = category
        self.tagline = tagline
        self.systemRule = systemRule
        self.slashTrigger = slashTrigger
        self.isEnabled = isEnabled
        self.isBuiltIn = isBuiltIn
    }
}

enum GoutouSkillStudioStore {
    static let storageKey = "goutou.skill.studio.v1"

    /// 12 套开箱即用的高阶专业插件包（用户还可无限新建自己的 Skill 并一键同步到键盘！）
    static let builtInPlugins: [GoutouCustomSkill] = [
        GoutouCustomSkill(
            name: "反内耗清醒教练",
            icon: "brain.head.profile",
            category: "防坑",
            tagline: "治好恋爱脑与过度解读，守住主体性",
            systemRule: "优先帮用户稳住主体性与自尊，看清对方实际行动而非嘴上承诺；绝不鼓励讨好、猜忌和内耗，给出松弛体面且保留退路的回复。",
            slashTrigger: "/清醒",
            isEnabled: true,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "高段位拉扯大师",
            icon: "flame.fill",
            category: "恋爱",
            tagline: "进退有度、夸人藏半句、情绪张力拉满",
            systemRule: "采用轻推拉与反差夸赞：先肯定细节再轻调侃半句，绝不暴露过度需求感，留出让对方主动追问或接茬的钩子。",
            slashTrigger: "/拉扯",
            isEnabled: true,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "脱口秀接梗机",
            icon: "theatermasks.fill",
            category: "幽默",
            tagline: "出其不意神反转，专治干巴尬聊",
            systemRule: "用脱口秀式轻幽默与温和自嘲接话，意料之外情理之中，短平快有画面感，绝不低俗不尬笑。",
            slashTrigger: "/接梗",
            isEnabled: true,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "相亲高效筛选官",
            icon: "magnifyingglass.circle.fill",
            category: "恋爱",
            tagline: "体面聊三观/规划/诚意，不浪费彼此时间",
            systemRule: "以轻松自然的生活化切口高效考察对方价值观、生活习惯与诚意，既不显得像面试查户口，又能快速分辨是否值得继续投入。",
            slashTrigger: "/相亲",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "异地恋升温引擎",
            icon: "airplane.circle.fill",
            category: "恋爱",
            tagline: "制造跨越距离的画面感、仪式感与下次见面盼头",
            systemRule: "通过具象生活画面分享、轻量共同仪式（如云干杯/同看一幕）和具体下次见面倒计时来抵消异地焦虑，温和安抚不施压。",
            slashTrigger: "/异地",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "体面挽回军师",
            icon: "arrow.uturn.backward.circle.fill",
            category: "恋爱",
            tagline: "不纠缠、不写小作文，高价值二次吸引破冰",
            systemRule: "严禁卑微乞求、长篇忏悔和道德绑架；以情绪稳定、接纳分手事实后的轻松低压力近况切入，展示真实成长并尊重对方边界。",
            slashTrigger: "/破冰",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "高情商讨债/催款",
            icon: "yensign.circle.fill",
            category: "防坑",
            tagline: "既要回钱又不撕破脸，让对方不好意思再拖",
            systemRule: "用客观具体理由（如账单日/周转需要）温和但明确提出还款时间点，把拒绝成本转回对方，礼貌且坚定。",
            slashTrigger: "/催款",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "职场向上管理外挂",
            icon: "chart.line.uptrend.xyaxis",
            category: "职场",
            tagline: "汇报拿结果、遇事带方案、巧妙露功劳",
            systemRule: "结构采用「结论先行 + 2个备选方案 + 明确时间节点」，替领导省心力并自然体现自己的思考深度与担当。",
            slashTrigger: "/汇报",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "商务谈判压价师",
            icon: "handshake.fill",
            category: "职场",
            tagline: "微笑控锚点、优雅还价、保留合作共赢面子",
            systemRule: "先肯定对方价值，再给出有理有据的预算边界与置换条件（如长期合作/爽快付款），温和而坚定地把条件谈下来。",
            slashTrigger: "/谈价",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "发疯文学抗压包",
            icon: "bolt.heart.fill",
            category: "幽默",
            tagline: "用可爱抽象幽默化解催促/尴尬/压力",
            systemRule: "带一点恰到好处的可爱抽象与轻松吐槽，把沉重或尴尬气氛瞬间变成好笑的松弛氛围，仅限熟人/同频对象使用。",
            slashTrigger: "/抽象",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "长辈亲戚端水大师",
            icon: "cup.and.saucer.fill",
            category: "防坑",
            tagline: "微笑化解催婚/催生/比收入，零内耗保体面",
            systemRule: "先顺着长辈关心表达感谢，再用幽默或模糊积极的话术轻轻把话题转回长辈自身近况或美食健康，绝不正面顶撞也不妥协边界。",
            slashTrigger: "/亲戚",
            isEnabled: false,
            isBuiltIn: true
        ),
        GoutouCustomSkill(
            name: "深度灵魂对话官",
            icon: "moon.stars.fill",
            category: "恋爱",
            tagline: "深夜 11 点专攻走心共鸣与精神契合",
            systemRule: "避开浅层寒暄，捕捉对方话语背后的真实渴望与脆弱点，给出有温度、有洞察但不说教的深度回应。",
            slashTrigger: "/走心",
            isEnabled: false,
            isBuiltIn: true
        ),
    ]

    static func load(from defaults: UserDefaults = .standard) -> [GoutouCustomSkill] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([GoutouCustomSkill].self, from: data),
              !decoded.isEmpty
        else { return builtInPlugins }
        return decoded
    }

    static func save(_ skills: [GoutouCustomSkill], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(skills) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// 匹配用户自定义的斜杠指令（例如 `/催款 朋友借了2000半年没还`）！
    static func matchCustomSlash(_ rawDraft: String, in skills: [GoutouCustomSkill]) -> GoutouSlashCommandMatch? {
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") || trimmed.hasPrefix("／") else { return nil }
        for skill in skills where !skill.slashTrigger.trimmingCharacters(in: .whitespaces).isEmpty {
            let trig = skill.slashTrigger.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix(trig.lowercased()) {
                let arg = String(trimmed.dropFirst(trig.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return GoutouSlashCommandMatch(
                    command: trig,
                    label: skill.name,
                    argument: arg,
                    rawDraftLength: trimmed.count,
                    systemDirective: skill.systemRule,
                    offlineTemplates: [
                        "（\(skill.name)思路）先稳住节奏，围绕「\(arg.isEmpty ? skill.tagline : arg)」用轻松体面的口语表达核心诉求",
                        "懂你意思，关于「\(arg.isEmpty ? "这件事" : arg)」咱们一步步来，既护边界也留余地",
                        "不急，先按「\(skill.name)」策略说清重点，把选择权留给对方"
                    ]
                )
            }
        }
        return nil
    }
}
