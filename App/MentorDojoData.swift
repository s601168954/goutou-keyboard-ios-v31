import Foundation

// MARK: - 狗头军师实战训练营：交互式多轮剧本数据模型

struct DojoChoice: Identifiable {
    let id: String
    let text: String
    let styleTag: String
    let eqScore: Int          // 本回合得分 0...100
    let warmthDelta: Int      // 关系温度变化 -20...+25
    let opponentReaction: String
    let mentorFeedback: String
}

struct DojoRound: Identifiable {
    let id: String
    let opponentMessage: String
    let sceneHint: String
    let choices: [DojoChoice]
}

struct DojoScenario: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let category: String
    let difficulty: String
    let accentHex: UInt32
    let symbol: String
    let rounds: [DojoRound]
}

// MARK: - 约会 & 破冰方案策划数据模型

struct DatePlanBlueprint: Identifiable {
    let id: String
    let stage: String
    let budget: String
    let vibe: String
    let title: String
    let inviteMessage: String
    let schedule: [String]
    let sparkTopics: [String]
    let pitfalls: [String]
    let followUpMessage: String
}

enum MentorDojoRepository {

    static let scenarios: [DojoScenario] = [
        DojoScenario(
            id: "read_no_reply",
            title: "发消息隔了 6 小时才回「刚看到」",
            subtitle: "稳住心态不质问，反手拿回聊天节奏",
            category: "冷场救场",
            difficulty: "进阶",
            accentHex: 0xF59E0B,
            symbol: "clock.badge.exclamationmark",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "不好意思刚看到，今天实在太忙了",
                    sceneHint: "对方 6 小时后才回，且之前发了朋友圈",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "没事呀，我也刚忙完一阵，感觉咱俩今天都在打怪升级",
                            styleTag: "松弛高情商",
                            eqScore: 94,
                            warmthDelta: 12,
                            opponentReaction: "哈哈真的！我今天差点在工位灵魂出窍，你忙啥呢",
                            mentorFeedback: "不追责不拆穿，顺手把「你冷落我」转化成「咱俩都很忙的同频共鸣」，对方瞬间卸下愧疚感并主动反问！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "我看你下午还发朋友圈了，连回我一句的时间都没有吗？",
                            styleTag: "质问施压",
                            eqScore: 28,
                            warmthDelta: -18,
                            opponentReaction: "那时候顺手发的，后来真忙忘了……",
                            mentorFeedback: "最容易掉价的回复：暴露你在盯对方动态，同时把聊天气氛拉进审讯室，对方只会更想逃。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "哦没事，你忙吧",
                            styleTag: "冷漠赌气",
                            eqScore: 52,
                            warmthDelta: -6,
                            opponentReaction: "嗯嗯那早点休息",
                            mentorFeedback: "表面大度实则带着情绪堵死了对话，除非对方极度上头，否则这段聊天直接原地结束。"
                        ),
                    ]
                ),
                DojoRound(
                    id: "r2",
                    opponentMessage: "哈哈真的！今天差点在工位灵魂出窍，感觉电量归零了",
                    sceneHint: "对方开始吐露疲惫，情绪窗口打开",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "辛苦打工人！今晚必须吃顿好的回回血，你准备怎么奖励自己？",
                            styleTag: "共情延展",
                            eqScore: 95,
                            warmthDelta: 15,
                            opponentReaction: "想喝杯热的再点个烧烤，但一个人懒得折腾",
                            mentorFeedback: "先给情绪肯定，再抛具体轻松的画面感问题，完美引导对方说出当下的小需求！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "多喝热水早点睡，明天就好了",
                            styleTag: "直男终结",
                            eqScore: 40,
                            warmthDelta: -8,
                            opponentReaction: "好吧，晚安",
                            mentorFeedback: "标准「话题终结句」，没有接住对方的分享欲。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "我也好累啊，我们公司今天更离谱……（发 200 字吐槽）",
                            styleTag: "抢麦倒苦水",
                            eqScore: 58,
                            warmthDelta: -2,
                            opponentReaction: "哈哈都不容易啊",
                            mentorFeedback: "对方刚想被安慰，你立刻抢过话筒比谁更惨，情绪价值瞬间变负。"
                        ),
                    ]
                ),
            ]
        ),

        DojoScenario(
            id: "flirt_test",
            title: "暧昧期废物测试：「你对每个人都这么会说吗？」",
            subtitle: "四两拨千斤化解试探，顺势拉满专属感",
            category: "暧昧推拉",
            difficulty: "高阶",
            accentHex: 0xEC4899,
            symbol: "sparkles",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "你嘴这么甜，平时是不是对每个人都这么会说呀？",
                    sceneHint: "对方其实挺受用，但在测试你的真诚度和边界",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "哪有，平时在别人面前我都是惜字如金的高冷人设，也就对着你容易破功",
                            styleTag: "反差专属感",
                            eqScore: 96,
                            warmthDelta: 18,
                            opponentReaction: "少来哈哈，不过听着还挺顺耳的",
                            mentorFeedback: "既没有急着自证清白（自证就会掉进下位），又用俏皮反差给出「只对你破例」的偏爱，满分！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "真没有！我平时根本不和别人聊天的，我发誓只对你这样",
                            styleTag: "急于自证",
                            eqScore: 45,
                            warmthDelta: -5,
                            opponentReaction: "哈哈不用这么紧张啦",
                            mentorFeedback: "太认真自证反而显得低价值、没松弛感，暧昧张力瞬间泄气。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "还好吧，我平时人缘确实不错",
                            styleTag: "过度装酷",
                            eqScore: 38,
                            warmthDelta: -12,
                            opponentReaction: "哦，那怪不得呢",
                            mentorFeedback: "把对方的撒娇试探当真话接，直接踩雷「中央空调」标签。"
                        ),
                    ]
                ),
                DojoRound(
                    id: "r2",
                    opponentMessage: "少来哈哈，那你倒是说说看我哪一点让你破功了",
                    sceneHint: "对方顺着你的台阶继续拉近，机会来了！",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "线上说太便宜你了，周末出来喝杯东西我当面列个三点清单给你听",
                            styleTag: "留白转邀约",
                            eqScore: 95,
                            warmthDelta: 20,
                            opponentReaction: "行啊，那我倒要听听你能说出什么花来",
                            mentorFeedback: "绝妙！趁情绪最高点把线上暧昧顺滑转成线下见面邀约，既有期待感又零压迫！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "你长得好看性格又温柔，反正哪里都好",
                            styleTag: "泛泛夸奖",
                            eqScore: 68,
                            warmthDelta: 5,
                            opponentReaction: "谢谢夸奖哈哈",
                            mentorFeedback: "虽然安全但太模板化，没有细节也没有推进节奏。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "其实也没啥，就是顺眼",
                            styleTag: "敷衍回退",
                            eqScore: 48,
                            warmthDelta: -8,
                            opponentReaction: "好吧……",
                            mentorFeedback: "在对方递球的时候突然收手，容易让对方觉得你不够走心。"
                        ),
                    ]
                ),
            ]
        ),

        DojoScenario(
            id: "cancel_date",
            title: "约好周末见面，对方临时说「可能有事去不了」",
            subtitle: "体面给台阶，同时不卑微守住下次主动权",
            category: "自然邀约",
            difficulty: "高阶",
            accentHex: 0x10B981,
            symbol: "calendar.badge.minus",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "哎呀不好意思，周末临时有点事，可能没办法出来吃饭了",
                    sceneHint: "临时爽约，关键是既不舔也不发火",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "没事呀，正事要紧！那这顿先记在账上，下次轮到你请我喝杯奶茶抵利息啦",
                            styleTag: "优雅留钩子",
                            eqScore: 95,
                            warmthDelta: 14,
                            opponentReaction: "哈哈成交！那我下周三晚上补给你怎么样？",
                            mentorFeedback: "大度体面 + 轻幽默立下「下次补偿」的心理契约，对方只要不是真拒绝，往往会主动提出新时间！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "啊？我都提前排开时间订好位置了，你能不能抽两小时出来呀？",
                            styleTag: "道德绑架",
                            eqScore: 30,
                            warmthDelta: -16,
                            opponentReaction: "真的不好意思，这次确实走不开……",
                            mentorFeedback: "强调自己的付出只会让对方压力山大，产生愧疚和疏离感。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "行，知道了",
                            styleTag: "生硬冷脸",
                            eqScore: 50,
                            warmthDelta: -10,
                            opponentReaction: "抱歉啦",
                            mentorFeedback: "冷冰冰三个字让对方知道你生气了，但又不给台阶，很容易从此渐行渐远。"
                        ),
                    ]
                ),
            ]
        ),

        DojoScenario(
            id: "angry_comfort",
            title: "对方说「我没事」，但语气明显委屈生气",
            subtitle: "绕过「讲道理」陷阱，3 句话瞬间哄回暖",
            category: "哄人降温",
            difficulty: "必学",
            accentHex: 0xF97316,
            symbol: "heart.circle.fill",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "我没事，你去忙你的吧，不用管我",
                    sceneHint: "高危信号！说「没事」= 非常有事，正在等你态度",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "嘴上说没事，但我隔着屏幕都能感觉到你委屈啦。刚刚确实是我考虑不够周全，我先站好挨批评，你骂两句消消气好不好？",
                            styleTag: "先接情绪再认态度",
                            eqScore: 97,
                            warmthDelta: 22,
                            opponentReaction: "哼，你刚才根本没认真听我说话！",
                            mentorFeedback: "直接跳过对错辩论，先看见情绪 + 放低姿态给安全感，成功让对方说出真正委屈的点！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "那行，你先冷静一下，等你气消了咱们再聊",
                            styleTag: "冷处理雷区",
                            eqScore: 22,
                            warmthDelta: -22,
                            opponentReaction: "（已读不回）",
                            mentorFeedback: "在对方委屈时说「你冷静一下」等于火上浇油，直接拉黑预警。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "我刚才真不是故意的，按理说那件事本来就是因为……",
                            styleTag: "急着讲道理",
                            eqScore: 35,
                            warmthDelta: -14,
                            opponentReaction: "对对对都是你的理，我无理取闹行了吧",
                            mentorFeedback: "情绪上头时讲逻辑，对方听到的不是解释而是「你在推卸责任」。"
                        ),
                    ]
                ),
            ]
        ),

        DojoScenario(
            id: "workplace_overload",
            title: "周五下午 5 点，老板临时甩来一个急活",
            subtitle: "不硬顶也不当冤大头，用优先级反推把选择交回老板",
            category: "职场应对",
            difficulty: "实用",
            accentHex: 0x0EA5E9,
            symbol: "briefcase.fill",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "小王，刚客户临时要一份对比方案，你顺手弄一下，今晚发我",
                    sceneHint: "你手里还有两份今天必须交的报表",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "收到老板！我手头目前正在赶 A 报表和 B 汇总，今晚如果优先保客户这份对比方案，A 报表顺延到周一上午 10 点交您看可以吗？",
                            styleTag: "专业优先级对齐",
                            eqScore: 96,
                            warmthDelta: 15,
                            opponentReaction: "行，那先出客户这份框架版就行，A 报表周一上午发我",
                            mentorFeedback: "态度积极（收到）+ 亮出工作量 + 给出清晰置换方案，把取舍权优雅交回领导，既显专业又保护了周末！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "好的收到，我今晚加班全做完",
                            styleTag: "老实人硬扛",
                            eqScore: 55,
                            warmthDelta: 2,
                            opponentReaction: "好，辛苦了",
                            mentorFeedback: "看似乖巧，实则悄悄拉低了你的时间成本边界，以后周五 5 点加活都会第一个找你。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "马上要下班了，我手里活太多了做不完",
                            styleTag: "生硬顶撞",
                            eqScore: 30,
                            warmthDelta: -18,
                            opponentReaction: "那你先看看能做多少吧",
                            mentorFeedback: "只说困难不给方案，容易被贴上「缺乏大局观/配合度低」标签。"
                        ),
                    ]
                ),
            ]
        ),

        DojoScenario(
            id: "first_icebreak",
            title: "刚通过好友申请，对方冷淡发来「你好」",
            subtitle: "3 秒跳出查户口循环，制造轻松记忆点",
            category: "破冰开场",
            difficulty: "基础",
            accentHex: 0x6366F1,
            symbol: "sun.max.fill",
            rounds: [
                DojoRound(
                    id: "r1",
                    opponentMessage: "你好",
                    sceneHint: "对方头像是一只橘猫在海边，朋友圈三天可见",
                    choices: [
                        DojoChoice(
                            id: "a",
                            text: "你好呀！第一眼就被你头像那只看海的橘猫吸走了注意力，它是你的老板吗？",
                            styleTag: "细节切入+轻幽默",
                            eqScore: 95,
                            warmthDelta: 16,
                            opponentReaction: "哈哈是的，这位老板每天只负责吃和睡，你也有养宠物吗？",
                            mentorFeedback: "夸具体细节 + 拟人化幽默提问，回复率比「你好，很高兴认识你」高 3 倍以上！"
                        ),
                        DojoChoice(
                            id: "b",
                            text: "你好，你是哪里人呀？做什么工作的？今年多大啦？",
                            styleTag: "查户口三连",
                            eqScore: 26,
                            warmthDelta: -14,
                            opponentReaction: "嗯，本地的，做行政",
                            mentorFeedback: "像 HR 面试的连环盘问，瞬间耗光对方所有聊天欲望。"
                        ),
                        DojoChoice(
                            id: "c",
                            text: "你好，很高兴认识你",
                            styleTag: "平庸礼貌",
                            eqScore: 54,
                            warmthDelta: 0,
                            opponentReaction: "我也是",
                            mentorFeedback: "没有错，但把继续找话题的负担全抛给了对方，极易沉默收场。"
                        ),
                    ]
                ),
            ]
        ),
    ]

    static let datePlans: [DatePlanBlueprint] = [
        DatePlanBlueprint(
            id: "dp1",
            stage: "刚认识/破冰",
            budget: "100~200 元",
            vibe: "轻松低压力",
            title: "精品咖啡 + 城市漫步（1.5 小时黄金局）",
            inviteMessage: "最近刷到一家评价很稳的社区咖啡馆，据说手冲和提拉米苏都很绝，周六下午有空一起去踩个点吗？一两个小时轻松坐坐~",
            schedule: [
                "14:30 选安静有窗景的咖啡馆，坐 90 度邻座（比正对面更自然）",
                "15:30 顺路在附近老街/公园散步 20 分钟，边走边聊消除紧张",
                "16:15 见好就收优雅送别，把意犹未尽留给下一次见面"
            ],
            sparkTopics: [
                "最近一次让你觉得「生活真不错」的小瞬间是什么？",
                "如果突然有一周带薪假，你会去海边发呆还是逛吃一座新城市？",
                "手机里最近拍的一张最喜欢的照片背后的故事"
            ],
            pitfalls: [
                "初次见面切忌直接约 3 小时电影（全程不能说话很尴尬）",
                "别在咖啡馆全程低头看手机，进门前顺手调静音",
                "见好就收，不要在对方显露疲惫时硬拖下一场"
            ],
            followUpMessage: "今天下午聊得特别轻松，感觉时间一下就溜走了，到家记得早点休息呀"
        ),
        DatePlanBlueprint(
            id: "dp2",
            stage: "暧昧升温",
            budget: "300~500 元",
            vibe: "浪漫氛围感",
            title: "小众艺术展 + 氛围小酒馆/创意料理",
            inviteMessage: "听说这周末有个光影展超好拍，逛完刚好附近有一家氛围很绝的小馆子，周六下午赏脸一起去充个电？",
            schedule: [
                "16:00 一起逛小众展，天然有共同讨论对象，顺手帮对方拍 2 张好看照片",
                "18:00 提前订好暖光半私密卡座餐厅，记得提前避开对方忌口",
                "20:00 晚风散步顺路送对方打车/上地铁，轻微肢体边界试探"
            ],
            sparkTopics: [
                "挑一幅展品互猜对方为什么喜欢它，极易擦出灵魂共鸣",
                "聊聊彼此小时候最离谱的糗事，瞬间拉近心理距离",
                "「你理想中周末最舒服的打开方式是什么？」"
            ],
            pitfalls: [
                "拍照别敷衍，蹲低半步拍显高，出片率直接加 30 分好感",
                "提前确认对方是否吃辣/海鲜/香菜（翻翻狗头记忆库！）",
                "别在暧昧期炫耀收入或评价前任"
            ],
            followUpMessage: "刚才翻相册发现今天帮你拍的那张光影太绝了，发你原图！下次换你当我的摄影师"
        ),
        DatePlanBlueprint(
            id: "dp3",
            stage: "稳定恋爱",
            budget: "200~400 元",
            vibe: "烟火治愈感",
            title: "手作体验 + 深夜热气腾腾火锅/糖水局",
            inviteMessage: "这周咱俩都辛苦啦，周末把烦恼打包扔掉，一起去做个双人手作再吃顿热乎的犒劳自己！",
            schedule: [
                "15:00 双人陶艺 / 银戒 / 烘焙手作，共同完成一件专属纪念品",
                "18:30 吃对方心心念念的火锅或粤式糖水，慢节奏聊近况",
                "20:30 顺手买一束小花或对方喜欢的零食带回家，细节拉满"
            ],
            sparkTopics: [
                "一起计划下个月或下个小长假最想去的一个地方",
                "复盘最近彼此最开心和最希望对方多陪陪自己的时刻"
            ],
            pitfalls: [
                "恋爱久了最怕「随便/都行」，提前做好 2 个备选方案最加分",
                "手作过程中多夸对方的创意，别因为做歪了互相埋怨"
            ],
            followUpMessage: "今天一起做的小东西摆在桌上越看越喜欢，有你在连普通周末都闪闪发光"
        ),
    ]
}
