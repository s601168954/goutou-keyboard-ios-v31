import Foundation

// MARK: - 3. 中国微信语境「潜台词 & 黑话 / 微表情」权威破译词典（离线 0ms，App 与键盘照妖镜共用！）

struct GoutouSubtextEntry: Identifiable, Equatable {
    let id: String
    let phrase: String        // 对方原话/微表情
    let category: String      // 恋爱暧昧 / 敷衍降温 / 微信表情 / 职场暗语 / 边界冲突
    let riskLevel: Int        // 0 绿旗 / 1 观望 / 2 预警 / 3 红旗
    let surface: String       // 表面意思
    let decoded: String       // 真实潜台词破译
    let bestReplies: [String] // 2~3 条高段位接法
}

enum GoutouWeChatSubtextDict {

    static let entries: [GoutouSubtextEntry] = [
        // 恋爱暧昧
        GoutouSubtextEntry(
            id: "haha_short", phrase: "哈哈 / 呵呵", category: "敷衍降温", riskLevel: 2,
            surface: "礼貌笑一下", decoded: "2个「哈」多半是礼貌性结束话题或懒得深聊；真开心一般会发 4 个以上「哈哈哈哈」或加具体评价。",
            bestReplies: ["哈哈行吧那你先忙，晚点再聊", "收到，感觉你今天电量有点告急呀"]
        ),
        GoutouSubtextEntry(
            id: "haha_long", phrase: "哈哈哈哈哈 / 笑死", category: "恋爱暧昧", riskLevel: 0,
            surface: "真的觉得好笑", decoded: "高能量正向反馈信号！对方情绪彻底放松了，这是顺势推进话题或抛轻邀约的黄金窗口。",
            bestReplies: ["笑这么开心，那下次见面必须现场再给你讲个更离谱的", "看来今天成功承包了你的笑点哈哈"]
        ),
        GoutouSubtextEntry(
            id: "shower", phrase: "我去洗澡了 / 先去忙一下", category: "敷衍降温", riskLevel: 1,
            surface: "暂时离开手机", decoded: "如果洗完澡主动回来找你 = 真去洗了；如果一去不复返且隔天装没事 = 礼貌下线信号，切忌追问「洗完了吗」。",
            bestReplies: ["好呀去吧，洗完早点歇着", "OK你先忙，忙完随意"]
        ),
        GoutouSubtextEntry(
            id: "sleep_early", phrase: "早点睡吧 / 晚安", category: "恋爱暧昧", riskLevel: 1,
            surface: "互道晚安", decoded: "主动说「晚安」并带语气词（晚安呀/好梦）= 亲密留念；突然一句干巴巴「你早点睡吧」= TA 想结束今天聊天了。",
            bestReplies: ["好呀，你也别熬太晚，晚安～", "收到，明天见哈哈"]
        ),
        GoutouSubtextEntry(
            id: "busy_lately", phrase: "我最近真的太忙了", category: "敷衍降温", riskLevel: 2,
            surface: "工作或生活很忙", decoded: "如果同时给出明确替代时间（比如“周六晚上有空”）= 真忙；如果只说忙且不给下次时间 = 优先级偏低或礼貌婉拒。",
            bestReplies: ["理解，那你先专心冲这一阵，真闲下来了你来约我", "辛苦啦，那我先不打扰你节奏咯"]
        ),
        GoutouSubtextEntry(
            id: "another_day", phrase: "改天吧 / 下次一定", category: "敷衍降温", riskLevel: 2,
            surface: "以后再约", decoded: "「改天」在中文微信里 80% 等于「不想去但不好意思直说」。体面收下即可，把主动权交还给对方。",
            bestReplies: ["行呀，等你定好时间随时喊我", "没问题，正好我也把这周腾出来歇歇"]
        ),
        GoutouSubtextEntry(
            id: "what_doing", phrase: "在干嘛呢", category: "恋爱暧昧", riskLevel: 0,
            surface: "问你的近况", decoded: "典型「想找你聊但找不到借口」的信号！千万别只干巴巴回「没干嘛/玩手机」，要给有画面感的生活细节 + 反抛钩子。",
            bestReplies: ["刚泡了杯咖啡准备摸会儿鱼，你呢，今天过得怎么样", "正发呆呢你就冒泡了，算不算心有灵犀哈哈"]
        ),
        GoutouSubtextEntry(
            id: "good_person", phrase: "你人真好 / 你挺靠谱的", category: "恋爱暧昧", riskLevel: 1,
            surface: "夸奖人品", decoded: "看语境：日常聊天夸你靠谱 = 信任感加分；表白或试探推进时说“你人真好” = 经典好人卡，需立刻止损保体面。",
            bestReplies: ["哈哈被你发好人卡了，不过靠谱这点我确实认领", "那看来我今天印象分又涨了一点？"]
        ),
        GoutouSubtextEntry(
            id: "whatever", phrase: "随便 / 都行 / 看你", category: "边界冲突", riskLevel: 1,
            surface: "让你决定", decoded: "两种可能：① 真的信任你让你拍板（给 2 选 1 别继续问）；② 心里有点小委屈懒得争（先轻问一句状态）。",
            bestReplies: ["那我直接拍板咯：A 火锅还是 B 咖啡，你闭眼挑一个", "听起来你今天有点累，我来安排你只管人到就行"]
        ),
        GoutouSubtextEntry(
            id: "en_single", phrase: "嗯 / 哦", category: "敷衍降温", riskLevel: 2,
            surface: "知道了", decoded: "单字「嗯/哦」在微信语境里温度明显偏冷（对比「嗯嗯/好哒」）；此刻不要热脸贴冷屁股连发三条。",
            bestReplies: ["行，那你先忙手头的事，晚点聊", "收到，感觉你今天有点累，早点歇着哈"]
        ),
        GoutouSubtextEntry(
            id: "wait_see", phrase: "到时候看吧", category: "敷衍降温", riskLevel: 2,
            surface: "不确定行程", decoded: "还没把你放进优先计划，或者想先留着更好的选项。别傻等，直接安排好你自己的精彩周末。",
            bestReplies: ["好呀，那我先按自己的节奏排这周计划，你定下来提前跟我说一声就行", "OK，随缘最轻松哈哈"]
        ),
        GoutouSubtextEntry(
            id: "who_is_that", phrase: "回消息这么慢，在跟谁聊呢", category: "恋爱暧昧", riskLevel: 0,
            surface: "调侃回得慢", decoded: "轻微吃醋/索取关注的高甜信号！千万别严肃自证“我真没跟别人聊”，笑着顺杆宠一下效果翻倍。",
            bestReplies: ["刚跟老板斗智斗勇呢，这不立马回来向你报到了吗", "哎呀这酸溜溜的语气，是不是想让我哄哄你哈哈"]
        ),
        GoutouSubtextEntry(
            id: "im_fine", phrase: "没事 / 我没生气", category: "边界冲突", riskLevel: 2,
            surface: "声称没情绪", decoded: "90% 情况下就是「有事而且有点委屈，只是不想显得自己太作」。先温柔给台阶，绝不要傻傻信了转身去打游戏！",
            bestReplies: ["嘴上说没事，我怎么觉得你语气有点小委屈呢，跟我说说嘛", "就算真的没生气，我也想顺便哄你开心一下行不行"]
        ),
        GoutouSubtextEntry(
            id: "dont_overthink", phrase: "你想多了 / 别太敏感", category: "边界冲突", riskLevel: 3,
            surface: "让你放松", decoded: "高危煤气灯回避话术：用否定你的感受来逃避沟通责任。温和但坚定守住自己的真实体验。",
            bestReplies: ["我不是敏感，只是把让我不舒服的点直接告诉你，这样相处更透明", "希望我们能就事论事，而不是用「想多了」一笔带过"]
        ),
        // 微信微表情破译
        GoutouSubtextEntry(
            id: "emoji_smile", phrase: "[微笑] / 🙂", category: "微信表情", riskLevel: 2,
            surface: "微笑表情", decoded: "在年轻一代微信语境里基本等于「呵呵/无语/礼貌警告」；若是长辈/领导发来，则大概率只是单纯表达友好！",
            bestReplies: ["（若同龄人）哈哈感觉你这表情有点杀气，展开说说？", "（若长辈/领导）收到，谢谢您的关心/提醒！"]
        ),
        GoutouSubtextEntry(
            id: "emoji_facepalm", phrase: "[捂脸] / 🤦", category: "微信表情", riskLevel: 0,
            surface: "无奈自嘲", decoded: "微信最高情商润滑剂！表示轻松化解尴尬、轻微不好意思或带点俏皮自嘲，氛围整体偏友好。",
            bestReplies: ["哈哈别捂脸啦，挺可爱的其实", "没事没事，谁还没个小迷糊的时候"]
        ),
        GoutouSubtextEntry(
            id: "emoji_doge", phrase: "[旺柴] / [狗头] / 🐶", category: "微信表情", riskLevel: 0,
            surface: "狗头保命", decoded: "「我接下来这句带点调侃/半真半假试探，别当真但也留给你接球空间」——最适合顺势幽默反撩回去！",
            bestReplies: ["狗头一加，说明你心里就是这么想的吧哈哈", "行，看在狗头保命的份上这次放过你"]
        ),
        // 职场高危暗语
        GoutouSubtextEntry(
            id: "work_principle", phrase: "原则上可以 / 总体不错", category: "职场暗语", riskLevel: 2,
            surface: "口头认可", decoded: "「原则上可以」后面通常藏着「但是现在不行/还要改」；立刻追问具体落地前提和卡点，并文字留痕。",
            bestReplies: ["收到，为了确保顺利落地，您看目前最关键的卡点或需要补充的材料是哪几项？", "明白！那我先把核心细节列个清单发您确认一下边界。"]
        ),
        GoutouSubtextEntry(
            id: "work_study", phrase: "我们再研究研究 / 后续再说", category: "职场暗语", riskLevel: 2,
            surface: "继续评估", decoded: "职场委婉否决或无限期搁置。不要傻等，礼貌询问反馈时间点，同时推进自己的 Plan B。",
            bestReplies: ["好的没问题，那我下周三左右再跟您同步一次进展，您先忙！", "收到，需要补充任何数据随时喊我。"]
        ),
        GoutouSubtextEntry(
            id: "work_up_to_you", phrase: "你看着办吧", category: "职场暗语", riskLevel: 2,
            surface: "交给你决定", decoded: "职场高危甩锅句！绝不能真的闷头自己定，必须给出「A/B 两个方案 + 你的推荐项」让对方拍板留痕。",
            bestReplies: ["明白，我整理了两个方案：A 保稳妥、B 提效率，我倾向方案 A，您看没问题我就按 A 推进？", "好的，我按标准流程先出一版初稿发您过目把关。"]
        ),
        GoutouSubtextEntry(
            id: "work_hard", phrase: "辛苦辛苦 / 麻烦尽快", category: "职场暗语", riskLevel: 1,
            surface: "礼貌催促", decoded: "潜台词是「这件事我挺急的，请给我一个明确交付时间」。立刻报出准确完成时间点最显专业。",
            bestReplies: ["不客气！这块我已排进最高优先级，今天下午 4 点前发您复核。", "收到，目前正在推进中，预计今晚 6 点前同步最终版。"]
        ),
    ]

    /// 模糊匹配微信黑话词典（供键盘照妖镜 & 主 App 破译库共用）。
    static func match(_ text: String) -> GoutouSubtextEntry? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        for entry in entries {
            let tokens = entry.phrase.components(separatedBy: " / ")
            if tokens.contains(where: { !($0.isEmpty) && clean.contains($0) }) {
                return entry
            }
        }
        return nil
    }
}
