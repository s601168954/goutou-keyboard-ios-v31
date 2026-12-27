import Foundation

// MARK: - 高情商离线实战话术库

struct PhraseCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let tintHex: UInt32
    let subtitle: String
}

struct HighEQPhrase: Identifiable, Hashable {
    let id: String
    let categoryID: String
    let scene: String
    let reply: String
    let tip: String
    let tone: ReplyToneStyle
}

enum GoutouPhraseLibrary {

    static let categories: [PhraseCategory] = [
        PhraseCategory(id: "icebreak", title: "破冰开场", symbol: "sun.max.fill", tintHex: 0xF59E0B, subtitle: "自然开启话题不尬聊"),
        PhraseCategory(id: "rescue", title: "冷场救场", symbol: "bolt.heart.fill", tintHex: 0xEF4444, subtitle: "对方只回「嗯/哦/哈哈」"),
        PhraseCategory(id: "invite", title: "自然邀约", symbol: "calendar.badge.plus", tintHex: 0x10B981, subtitle: "低压力高通过率约见面"),
        PhraseCategory(id: "flirt", title: "暧昧推拉", symbol: "sparkles", tintHex: 0xEC4899, subtitle: "轻松拉近距离不油腻"),
        PhraseCategory(id: "comfort", title: "哄人降温", symbol: "heart.circle.fill", tintHex: 0xF97316, subtitle: "情绪价值拉满快速和好"),
        PhraseCategory(id: "decline", title: "高情商拒绝", symbol: "hand.raised.fill", tintHex: 0x6366F1, subtitle: "守住边界又不伤面子"),
        PhraseCategory(id: "workplace", title: "职场应对", symbol: "briefcase.fill", tintHex: 0x0EA5E9, subtitle: "委婉推活与向上汇报"),
        PhraseCategory(id: "moments", title: "朋友圈神评", symbol: "camera.aperture", tintHex: 0x8B5CF6, subtitle: "一句话让对方主动私聊"),
    ]

    static let allPhrases: [HighEQPhrase] = [
        // 破冰开场
        HighEQPhrase(id: "ib1", categoryID: "icebreak", scene: "刚加上好友不知怎么开口", reply: "刚刷到你头像感觉品味很在线，先来混个脸熟", tip: "夸细节比「你好」回复率高 3 倍", tone: .naturalEQ),
        HighEQPhrase(id: "ib2", categoryID: "icebreak", scene: "好久没联系想自然重启", reply: "刚路过一家特别像你会喜欢的店，突然就想到你了，最近忙啥呢", tip: "给联系找一个无压力的触发点", tone: .gentle),
        HighEQPhrase(id: "ib3", categoryID: "icebreak", scene: "周五下班开启周末聊天", reply: "本周打工电量正式清零，你今晚准备怎么奖励自己", tip: "用轻松比喻代替「在干嘛」", tone: .humorous),
        HighEQPhrase(id: "ib4", categoryID: "icebreak", scene: "看到有趣内容想分享", reply: "本来想自己笑完算了，但越看越觉得必须让你也评价一下", tip: "制造专属分享感，自然引入话题", tone: .humorous),
        HighEQPhrase(id: "ib5", categoryID: "icebreak", scene: "相亲对象初次打招呼", reply: "你好呀，介绍人把你夸得天花乱坠，我先来验证一下是不是真的这么好聊", tip: "自嘲幽默化解相亲拘谨感", tone: .humorous),
        HighEQPhrase(id: "ib6", categoryID: "icebreak", scene: "深夜随口聊两句", reply: "抓到一个还没睡的同伙，今晚是什么让你舍不得闭眼", tip: "比「怎么还不睡」更有互动欲", tone: .naturalEQ),

        // 冷场救场
        HighEQPhrase(id: "rs1", categoryID: "rescue", scene: "对方只回了一个「嗯 / 哦」", reply: "听这个「嗯」字的重量，感觉你现在手头正忙或者电量只剩 5% 了", tip: "幽默点破但不质问，给对方台阶", tone: .humorous),
        HighEQPhrase(id: "rs2", categoryID: "rescue", scene: "对方回复「哈哈哈」话题断了", reply: "光笑不打分可不行，这条表现值几杯奶茶", tip: "把句号变成轻互动，顺势延展", tone: .humorous),
        HighEQPhrase(id: "rs3", categoryID: "rescue", scene: "聊完一轮气氛突然安静", reply: "突然想到一个挺好奇的事，刚才差点忘了问你", tip: "留白钩子自然切入新话题", tone: .naturalEQ),
        HighEQPhrase(id: "rs4", categoryID: "rescue", scene: "对方隔了很久才回复", reply: "没事呀，我也刚忙完一阵，感觉咱俩今天都在打怪升级", tip: "大度不追责，保持体面和松弛感", tone: .cool),
        HighEQPhrase(id: "rs5", categoryID: "rescue", scene: "对方说「不知道聊啥」", reply: "那我来出题：如果明天突然多出一天假，你最想去哪偷懒", tip: "接管节奏，抛具体开放选择题", tone: .naturalEQ),
        HighEQPhrase(id: "rs6", categoryID: "rescue", scene: "对方回「还好吧」情绪偏淡", reply: "「还好」在成年人字典里通常等于「其实有点累」，今天是不是被事情折腾了", tip: "精准共情瞬间打开对方话匣子", tone: .gentle),

        // 自然邀约
        HighEQPhrase(id: "iv1", categoryID: "invite", scene: "低压力第一次约吃饭", reply: "这周发现一家口碑超稳的店，一个人点不完菜，周末赏脸帮我分担一下？", tip: "把「约你」包装成「帮忙分担」零压迫", tone: .advance),
        HighEQPhrase(id: "iv2", categoryID: "invite", scene: "用二选一提高答应率", reply: "这周六下午或者周日晚上，你哪边更方便出来喝杯东西顺便吹吹风", tip: "给两个轻松选项替代「有没有空」", tone: .advance),
        HighEQPhrase(id: "iv3", categoryID: "invite", scene: "顺路见面自然过渡", reply: "我明天刚好要去你那边办点事，忙完顺路请你喝杯咖啡，半小时就行", tip: "限定短时长大幅降低对方心理门槛", tone: .naturalEQ),
        HighEQPhrase(id: "iv4", categoryID: "invite", scene: "对方说「改天吧」的接法", reply: "行，那这顿先记在账上，等你哪天心情好随时来兑现", tip: "不纠缠不失态，保留下次主动权", tone: .cool),
        HighEQPhrase(id: "iv5", categoryID: "invite", scene: "约看展/散步/咖啡", reply: "最近天气难得这么舒服，窝在室内有点亏，周末一起出去走走顺便拍两张？", tip: "以天气和体验为理由非常自然", tone: .gentle),
        HighEQPhrase(id: "iv6", categoryID: "invite", scene: "确认见面前的加分消息", reply: "位置我提前看好了，你按自己节奏慢慢过来就行，不用赶", tip: "提前安排且体贴，好感度直接拉满", tone: .gentle),

        // 暧昧推拉
        HighEQPhrase(id: "fl1", categoryID: "flirt", scene: "对方夸你好看/厉害", reply: "被你夸这一下，我今天嘴角可能要加班到半夜了", tip: "大方接住赞美再轻轻反撩回去", tone: .humorous),
        HighEQPhrase(id: "fl2", categoryID: "flirt", scene: "对方问「你觉得我怎么样」", reply: "缺点目前还没找到，唯一的问题是跟你聊天时间过得太快了", tip: "先抑后扬，比直白夸奖更让人心动", tone: .advance),
        HighEQPhrase(id: "fl3", categoryID: "flirt", scene: "表达想念但不卑微", reply: "刚刚看到晚霞特别好看，第一反应居然是想拍给你看", tip: "用细节表达偏爱，高级又克制", tone: .gentle),
        HighEQPhrase(id: "fl4", categoryID: "flirt", scene: "睡前自然收尾留余味", reply: "不耽误你美容觉了，明天醒来记得向我汇报梦里有没有出现好东西", tip: "留一个小期待，明天更好开场", tone: .humorous),
        HighEQPhrase(id: "fl5", categoryID: "flirt", scene: "对方发自拍怎么夸", reply: "本来准备认真评价一下构图，结果注意力全被本人抢走了", tip: "避开俗套的「真好看」，轻松自然", tone: .humorous),
        HighEQPhrase(id: "fl6", categoryID: "flirt", scene: "轻度推拉保持神秘感", reply: "本来想告诉你一个小秘密，算了，留着下次见面当面说", tip: "制造期待感，顺便埋下见面伏笔", tone: .advance),

        // 哄人降温
        HighEQPhrase(id: "cf1", categoryID: "comfort", scene: "对方生气不理人", reply: "我刚刚复盘了一下，确实是我考虑不够周全让你委屈了，先站好挨批评，消消气好不好", tip: "先接情绪再认态度，绝不急着讲道理", tone: .gentle),
        HighEQPhrase(id: "cf2", categoryID: "comfort", scene: "对方说「我没事」但明显不开心", reply: "嘴上说没事，但我怎么隔着屏幕都感觉到你有点委屈呢，想吐槽还是想我静静陪你都行", tip: "给选择权，既懂对方又不逼迫", tone: .gentle),
        HighEQPhrase(id: "cf3", categoryID: "comfort", scene: "吵架后先破冰求和", reply: "刚刚语气太冲了，对不起。问题咱们慢慢解决，但我不想因为这件事伤了你的心", tip: "把「人」和「事」分开，瞬间降温", tone: .gentle),
        HighEQPhrase(id: "cf4", categoryID: "comfort", scene: "对方工作/学习受挫", reply: "听着都替你心疼，今天已经很棒了，剩下的烦恼先扔一边，想吃什么我给你点", tip: "情绪安抚 + 小行动最实用", tone: .gentle),
        HighEQPhrase(id: "cf5", categoryID: "comfort", scene: "自己回复晚了道歉", reply: "刚脱身看到消息，让你久等了真不好意思，这波罚我下次请你喝你最爱的那杯", tip: "诚恳道歉 + 轻承诺化解尴尬", tone: .naturalEQ),

        // 高情商拒绝
        HighEQPhrase(id: "dc1", categoryID: "decline", scene: "不想去的聚会/饭局", reply: "太感谢叫我啦，不过这阵子刚好排得比较满实在抽不开身，祝你们玩得开心，下次有机会我来约", tip: "先感谢 + 客观原因 + 祝福，礼貌体面", tone: .naturalEQ),
        HighEQPhrase(id: "dc2", categoryID: "decline", scene: "不想借钱/超出能力帮忙", reply: "说实话我这边最近资金也锁在固定安排里周转不开，真没法帮上这个忙，希望你能顺利解决", tip: "立场清晰不留模糊空间，态度温和", tone: .workplace),
        HighEQPhrase(id: "dc3", categoryID: "decline", scene: "不感兴趣的相亲/追求者", reply: "这段时间接触下来觉得你人很真诚，但我感觉咱们更适合当普通朋友，不想耽误你的时间，也祝你早点遇到合拍的人", tip: "肯定人品 + 明确界限 + 不吊着对方", tone: .cool),
        HighEQPhrase(id: "dc4", categoryID: "decline", scene: "拒绝临时不合理请求", reply: "我理解这件事比较急，不过我手头这几项今天必须先交付，确实排不出档期，要不看看有没有其他同事能先顶上？", tip: "先共情再摆事实，给替代思路", tone: .workplace),

        // 职场应对
        HighEQPhrase(id: "wp1", categoryID: "workplace", scene: "领导临时加活想确认优先级", reply: "收到，我手头目前正在推进 A 和 B，今天下午需要交付；这项新需求我先插队处理的话，A 的时间往后顺延半天您看可以吗？", tip: "不直接说「做不完」，把优先级选择交回给领导", tone: .workplace),
        HighEQPhrase(id: "wp2", categoryID: "workplace", scene: "催同事进度不显得咄咄逼人", reply: "辛苦同步一下咱们这块目前的进展，我这边提前把下游衔接准备好，免得临近截止赶得太紧", tip: "站在「帮你省事、一起兜底」角度催进度", tone: .workplace),
        HighEQPhrase(id: "wp3", categoryID: "workplace", scene: "向上汇报阶段性成果", reply: "跟您同步下最新进展：目前核心部分已完成，有两个关键细节想听听您的方向建议，方便时我简短给您过一下", tip: "结论先行 + 带着选项请示最加分", tone: .workplace),
        HighEQPhrase(id: "wp4", categoryID: "workplace", scene: "客户砍价如何优雅顶回", reply: "非常理解您的预算考量，我们这套方案的核心价值在交付稳定和售后兜底；如果预算确实卡得很紧，我们可以一起看看哪些非核心模块先做减法", tip: "不硬怼也不白降价，用范围换价格", tone: .workplace),

        // 朋友圈神评
        HighEQPhrase(id: "mm1", categoryID: "moments", scene: "对方发美食照", reply: "深夜刷到这条属于精神伤害，求个店名我要去报复性打卡", tip: "自然引出后续店名私聊甚至约饭", tone: .humorous),
        HighEQPhrase(id: "mm2", categoryID: "moments", scene: "对方发旅行/风景照", reply: "你这镜头自带电影滤镜，感觉下一秒就要出片尾字幕了", tip: "夸审美比夸风景更容易被记住", tone: .naturalEQ),
        HighEQPhrase(id: "mm3", categoryID: "moments", scene: "对方发宠物照", reply: "这位小朋友的颜值已经严重超标，请问接受云吸吗", tip: "爱宠人士对夸自家毛孩子毫无抵抗力", tone: .humorous),
        HighEQPhrase(id: "mm4", categoryID: "moments", scene: "对方发加班/运动打卡", reply: "自律到让人有危机感，看来我今天也不能躺平了", tip: "正向认可带轻松互动，极易获回复", tone: .naturalEQ),
        HighEQPhrase(id: "mm5", categoryID: "moments", scene: "对方发深夜感叹/emo", reply: "深夜情绪容易放大，先抱抱，明天太阳出来又是新的一局", tip: "不追问隐私，只给温暖托底", tone: .gentle),
        HighEQPhrase(id: "mm6", categoryID: "moments", scene: "对方晒咖啡/下午茶", reply: "看起来像是能把打工续命值直接拉满的配置", tip: "轻松幽默引发互动", tone: .humorous),
        HighEQPhrase(id: "ib7", categoryID: "icebreak", scene: "下雨天自然找对方聊天", reply: "外面这雨下得很有氛围，你今天带伞了吗，别被淋成落汤鸡", tip: "天气切入零压力，带一丝小关切", tone: .gentle),
        HighEQPhrase(id: "rs7", categoryID: "rescue", scene: "对方只发一个表情包怎么接", reply: "这表情包攻击性不大但信息量挺强，翻译一下是不是说明你现在挺悠闲？", tip: "把斗图顺滑转回文字聊天", tone: .humorous),
        HighEQPhrase(id: "iv7", categoryID: "invite", scene: "约看电影前的自然铺垫", reply: "最近新上那部片口碑炸了，周末我准备去刷，缺一个散场后一起吐槽剧情的搭子", tip: "把「约会」包装成「搭子」极易答应", tone: .advance),
        HighEQPhrase(id: "fl7", categoryID: "flirt", scene: "对方问「你在干嘛呢」", reply: "本来在发呆，结果手机一亮就把你等来了", tip: "轻甜不腻，瞬间拉升情绪温度", tone: .gentle),
        HighEQPhrase(id: "cf6", categoryID: "comfort", scene: "对方生病/不舒服", reply: "难受就先别硬撑着回消息啦，药和温水放手边，需要跑腿或点外卖随时喊我", tip: "减压 + 实际行动比「多喝热水」强一百倍", tone: .gentle),
        HighEQPhrase(id: "wp5", categoryID: "workplace", scene: "会议上优雅提出不同意见", reply: "前面大方向我非常认同，不过在落地执行上我想到一个潜在风险点，咱们可以顺手补个预案", tip: "先肯定再补充，保护同事面子又显格局", tone: .workplace),
    ]

    static func phrases(for categoryID: String?, query: String) -> [HighEQPhrase] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allPhrases.filter { item in
            let catMatch = (categoryID == nil) || (item.categoryID == categoryID)
            let qMatch = q.isEmpty
                || item.scene.lowercased().contains(q)
                || item.reply.lowercased().contains(q)
                || item.tip.lowercased().contains(q)
            return catMatch && qMatch
        }
    }
}
