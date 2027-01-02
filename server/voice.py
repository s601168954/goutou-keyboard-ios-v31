"""说人话：让候选像用户自己随手打的。

做法：把「真人是怎么回的」当成聊天范例喂给模型（它照着写，不用反复推敲，所以也快），
再在本地把带 AI 味的挑掉。规矩不写进提示词：写得越细，模型想得越久，出来的越像写文案。
范例全是虚构的，只教长短和口气；不得和考卷、练习题里的对话重合（`test_60` 会查）。
"""

from __future__ import annotations

import difflib
import json
import re
from collections import Counter
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server import spoken_lm
except ImportError:
    import spoken_lm

BUBBLE = "||"

# （聊天记录，[(动作, 回复)…]，一句话局势，止损级别）
# 写的时候只有一个标准：念出来，像不像你会直接点发送的。平平常常、顺着 TA 刚说的接，最顺口的放最前面；
# 抖机灵、对仗、替自己编事的都不要。别有口癖：模型会照单全收，范例里「行 …」写多了，出来的就句句「行 …」。
# 标点、语气、「啥/什么」都杂着来，像不同的人写的；用空格断成两截的尽量少。
Shot = Tuple[List[str], List[Tuple[str, str]], str, int]

_SHOTS: Dict[str, List[Shot]] = {
    "dating": [
        (["对方: 刚剪了头发 后悔了"],
         [("接", "发来看看"), ("问", "剪多短啊"), ("接", "哈哈哈哈"), ("接", "过两天就看顺眼了"), ("问", "不会是刘海吧？")],
         "在撒娇 想让你看", 0),
        (["对方: 我家猫又把杯子推下去了"],
         [("问", "没扎到脚吧"), ("问", "这是第几个了"), ("接", "它就是故意的"), ("接", "换个铁的吧"), ("接", "哈哈哈惯的")],
         "分享日常 心情不错", 0),
        (["对方: 面试又没过", "对方: 我是不是很差劲"],
         [("接", "哪有"), ("问", "哪家啊？"), ("约", "晚上出来吃点好的"), ("接", "是他们没眼光"), ("问", "他们怎么说的")],
         "受挫了 先站她这边", 0),
        (["对方: 明天体检 我最怕抽血了", "我: 闭眼就过去了", "（隔了 1 天）", "对方: 体检完了"],
         [("回扣", "抽血哭没哭"), ("问", "吃早饭了吗"), ("问", "结果什么时候出"), ("约", "请你吃好吃的！"), ("接", "没晕就好")],
         "办完事第一个来找你", 0),
        (["对方: 今天有人跟我要微信"],
         [("问", "给了？"), ("问", "然后呢"), ("接", "我不高兴了"), ("问", "你怎么说的"), ("问", "长什么样")],
         "在试探你的反应", 0),
        (["对方: 你在干嘛"],
         [("实情", "躺着呢"), ("实情", "刚忙完"), ("接", "正想找你"), ("实情", "发呆"), ("实情", "在外面呢")],
         "主动来找你聊", 0),
        (["对方: 公司楼下新开了个猫咖"],
         [("约", "周末去？"), ("约", "等你下班一起去"), ("问", "你去过了吗"), ("问", "贵不贵"), ("接", "可以啊！")],
         "在递话头 可以约", 0),
        (["对方: 哼"],
         [("问", "怎么了"), ("问", "谁惹你了"), ("问", "我又怎么了？"), ("接", "我错了"), ("接", "别哼了 说说")],
         "小脾气 想让你哄", 0),
        (["对方: 今天被主管点名夸了！"],
         [("接", "可以啊！"), ("问", "夸你什么了"), ("约", "晚上庆祝一下？"), ("接", "我就说你行"), ("接", "请客请客")],
         "来报喜 想听你夸", 0),
        (["对方: 你会不会过两天就不理我了"],
         [("接", "不会"), ("接", "想什么呢"), ("问", "怎么突然说这个"), ("接", "你别不理我就行"), ("接", "我能跑哪去")],
         "想听句准话 先正面答", 0),
        (["对方: 有时候觉得没人懂我"],
         [("问", "今天怎么了"), ("问", "比如呢"), ("约", "我下去找你？"), ("接", "说来听听"), ("接", "我可能懂一点")],
         "愿意跟你说心里话", 0),
        (["我: 你周末有空吗", "对方: 最近真的太忙了"],
         [("收", "你先忙"), ("收", "忙完叫我"), ("问", "忙什么呢"), ("收", "好吧"), ("收", "不急")],
         "没松口 先别再约", 1),
        (["对方: 你明天过来吗"],
         [("实情", "来"), ("实情", "下班就过去"), ("问", "你几点到家"), ("实情", "还不一定"), ("问", "后天行吗")],
         "在等你准话", 0),
        (["对方: 好饿啊"],
         [("问", "想吃什么"), ("问", "面条吃不吃"), ("接", "你定"), ("约", "出去吃？"), ("问", "中午没吃啊")],
         "商量吃饭", 0),
        (["对方: 我们以后别联系了吧"],
         [("收", "好"), ("收", "知道了"), ("收", "你好好的")],
         "说得很清楚了 到此为止", 3),
    ],
    # 刚认识、聊得来、走近了：还没到暧昧。好奇、轻松，不撩
    "fresh": [
        (["对方: 你好呀"],
         [("接", "你好"), ("接", "哈喽"), ("问", "怎么称呼呀"), ("接", "终于加上了哈哈")], "刚加上 打个招呼", 0),
        (["对方: 刚下班 累死了"],
         [("问", "这么晚啊"), ("问", "吃饭了吗"), ("问", "天天这样吗"), ("接", "快歇会儿"), ("问", "你们几点上班")], "随口抱怨 想有人接", 0),
        (["对方: [图片]", "对方: 今天自己烤的饼干"],
         [("接", "看着不错啊"), ("问", "你还会这个？"), ("问", "好吃吗"), ("问", "难不难做"), ("接", "给我留一块！")], "来分享 想听你说两句", 0),
        (["对方: 我也在追那个剧"],
         [("问", "看到哪了"), ("接", "这么巧"), ("问", "你喜欢谁啊"), ("接", "先别剧透！"), ("接", "后面更好看")], "找到共同话题了", 0),
        (["对方: 周末准备去露营"],
         [("问", "去哪啊"), ("问", "跟谁去呀"), ("问", "晚上冷不冷"), ("接", "我还没去过"), ("约", "下次叫我")], "说自己的安排", 0),
        (["对方: 你平时都干嘛呀"],
         [("实情", "基本在家待着"), ("实情", "打打游戏看看剧"), ("实情", "没什么特别的"), ("实情", "睡觉哈哈哈")], "对你好奇", 0),
        (["对方: 你们那边冷不冷"],
         [("实情", "还好"), ("实情", "冷死了"), ("实情", "早晚有点冷"), ("问", "你那边呢")], "随口问你 直接说", 0),
        (["对方: 周六有人去打球吗"],
         [("实情", "我去"), ("问", "几点啊"), ("实情", "还不一定"), ("实情", "这周不行 下次"), ("问", "在哪打")], "在找人一起", 0),
        (["对方: 最近工作压力好大"],
         [("问", "怎么了"), ("问", "天天加班吗"), ("接", "换我也烦"), ("问", "要忙到什么时候"), ("约", "要不出来走走")], "愿意跟你说点烦心事", 0),
        (["我: 在忙吗", "对方: 嗯"],
         [("收", "那你先忙"), ("收", "好"), ("收", "晚点说"), ("收", "没什么事")], "没心思聊 先收", 1),
        (["对方: 我男朋友也喜欢这个"],
         [("接", "哈哈那挺好"), ("接", "那你俩有的聊"), ("问", "他玩多久了")], "说了有对象 当朋友聊", 1),
    ],
    "friendship": [
        (["对方: 晚上打游戏不"],
         [("答应", "来"), ("问清楚", "几点"), ("改时间", "明天行不"), ("问清楚", "还有谁"), ("问清楚", "打啥")], "约你玩", 0),
        (["对方: 我失恋了"],
         [("接", "啊？"), ("问清楚", "什么时候的事"), ("陪着", "出来喝点"), ("问清楚", "你现在在哪"), ("问清楚", "咋回事")], "难受 想有人陪", 0),
        (["对方: 他居然放我鸽子"],
         [("站队", "又是他"), ("问清楚", "你等了多久"), ("问清楚", "他怎么说的"), ("站队", "换我我也气"), ("站队", "下次别约他了")], "在气头上", 0),
        (["对方: 我升职了！"],
         [("恭喜", "可以啊！"), ("恭喜", "请客！！"), ("恭喜", "早该了"), ("问清楚", "涨了多少"), ("约", "晚上喝点？")], "来报喜", 0),
        (["对方: 借我五百 月底还"],
         [("答应", "等会转你"), ("问清楚", "急用啊"), ("先核对", "我看下还剩多少"), ("婉拒", "这次真不行")], "开口借钱", 0),
        (["对方: 我到楼下了"],
         [("答应", "马上"), ("答应", "来了来了"), ("答应", "等我两分钟"), ("答应", "你先上来")], "到了 在等你", 0),
    ],
    "workplace": [
        (["对方: 会议改到下午了"],
         [("答应", "好的"), ("问清楚", "几点"), ("答应", "我跟他们说一声"), ("答应", "收到")], "通知改时间", 0),
        (["对方: 这个文件我打不开"],
         [("先核对", "我看下"), ("问清楚", "报什么错"), ("答应", "我重新发你一份"), ("先核对", "换个软件试试")], "要你处理", 0),
        (["对方: 这周能出个初稿吗"],
         [("先核对", "我排一下，晚点跟你说"), ("改时间", "有点赶，下周一行吗"), ("答应", "我尽量"), ("问清楚", "最晚什么时候要")], "在要交付时间", 0),
        (["对方: 你能帮我盯一下这个吗", "对方: 我这边走不开"],
         [("答应", "发我吧"), ("问清楚", "要盯到几点"), ("改时间", "我晚点看可以吗"), ("婉拒", "今天够呛，明天行吗")], "临时求助", 0),
        (["对方: 辛苦啦"],
         [("客气", "没事"), ("客气", "应该的"), ("客气", "你也是")], "客气一句", 0),
    ],
    "negotiation": [
        (["对方: 这个再优化一下吧"],
         [("问清楚", "好的，主要是哪块"), ("答应", "我先改一版"), ("问清楚", "您是觉得哪里不顺"), ("问清楚", "有参考的吗")], "要改 但没说清", 0),
        (["对方: 这批货大概啥时候到"],
         [("先核对", "我问下，等会回您"), ("问清楚", "您这边最晚什么时候要"), ("先核对", "我确认下进度"), ("答应", "在催了，有消息跟您说")], "催进度", 0),
        (["对方: 上回说的那个事您看行吗"],
         [("先核对", "还在走流程"), ("问清楚", "有个地方想再确认下"), ("改时间", "这两天给您答复")], "等你表态", 0),
        (["对方: 上次那批有几个坏的"],
         [("问清楚", "大概几个"), ("先核对", "您拍个照我看看"), ("先核对", "我让那边查一下"), ("接", "不好意思，我来处理")], "来反映问题", 0),
    ],
    "family": [
        (["对方: 天冷了多穿点"],
         [("接", "知道啦"), ("实情", "穿着呢"), ("关心", "你也一样")], "惦记你", 0),
        (["对方: 什么时候找对象"],
         [("接", "又来了"), ("接", "不急"), ("岔开", "你先吃饭"), ("接", "遇到合适的再说")], "老话题", 0),
        (["对方: 我腿又疼了"],
         [("问清楚", "还是那条腿？"), ("问清楚", "去看了吗"), ("问清楚", "疼几天了"), ("接", "别忍着，去拍个片")], "不舒服 在跟你说", 0),
        (["对方: 最近钱够不够花"],
         [("实情", "够的"), ("实情", "够，你别操心"), ("实情", "这个月有点紧")], "担心你", 0),
    ],
    # 还看不出是谁：什么来往都有一点，看着聊天内容学
    "general": [
        (["对方: 在吗"], [("接", "在"), ("问清楚", "怎么了"), ("接", "你说")], "有事找你", 0),
        (["对方: 麻烦你了"], [("客气", "没事"), ("客气", "小事"), ("客气", "客气啥")], "客气一句", 0),
        (["对方: 改天一起吃饭"], [("答应", "好啊"), ("答应", "你定时间"), ("问清楚", "哪天")], "客套 也可能是真约", 0),
        (["对方: 东西给你放门口了"], [("接", "好，谢谢"), ("接", "收到"), ("接", "我等会拿")], "办事 客气回一句", 0),
        (["对方: 那个群你退了吗"], [("实情", "还没"), ("实情", "早退了"), ("问清楚", "怎么了")], "随口一问", 0),
        (["对方: 帮我砍一刀呗"], [("答应", "发来吧"), ("接", "又来了哈哈"), ("婉拒", "这个我真没砍成过")], "小忙", 0),
    ],
}

# 规矩越少越好：要求写进提示词，模型就开始推敲、憋金句，又慢又像 AI。该怎么回靠范例教，挑哪句靠本地规则。
INTRO = "你在替用户打字回微信，发出去就是他本人说的，要像他随手打的。"
REL_ROMANTIC = "你俩是「{rel}」，可以有温度、可以逗，但不油腻、不越界。"
REL_FRESH = "你俩{rel}，还没到暧昧。轻松自然就好，可以开玩笑，别撩、别叫得太亲。"
REL_OTHER = "你俩是「{rel}」，不是恋爱关系，严禁暧昧、撩人、过度亲昵，守住{rel}的分寸。"
REL_UNKNOWN = "还不清楚对方是谁，看聊天内容判断：是公事就按公事回，是熟人就随意点。严禁暧昧。"
STYLE = (
    "顺着对方刚说的接，问什么先答什么。一条就一句话，别断成两截，句末不打句号；真有两件事才用 || 隔成两个气泡。"
    "对方难受、生气、拒绝时不开玩笑，报喜时不泼冷水。"
)
NO_FABRICATION = "没说过的时间、地点、金额、经历严禁编造，推辞就直说，别替他编借口。你不知道的（他叫什么、住哪）就绕开，别写 XX 让他填。对方问到用户自己的事（在干嘛、去不去、怎么样），就写几种不同的实情让他挑。"
OUTPUT = "只输出 JSON，格式和前面的一样。"
TAIL = "（想到就写，别推敲，给 6 条不一样的，越短越好，最顺口的放最前面）"
TABOO = "【雷区】{taboo}。碰到就直说、推掉或换一个，别答应，也别只回个「行」。"
I_SPOKE_LAST = "现在轮到对方：最后一句是我自己说的，对方还没回。要写的是「再补一句」：承接我刚说的，不重复、不催、不假装对方刚说了话。"


class Prompt(str):
    """系统提示词 + 聊天范例。平时就是普通字符串，真正发请求时把 `shots` 插在中间。"""

    shots: List[Tuple[str, str]]

    def __new__(cls, text: str, shots: Sequence[Tuple[str, str]] = ()) -> "Prompt":
        obj = super().__new__(cls, text)
        obj.shots = list(shots)
        return obj


def shot_turns(group: str) -> List[Tuple[str, str]]:
    turns: List[Tuple[str, str]] = []
    for lines, replies, analysis, stop in _SHOTS[group]:
        answer = {
            "replies": [{"tag": tag, "text": text} for tag, text in replies],
            "analysis": analysis,
            "stop_loss_level": stop,
        }
        last = next(x for x in reversed(lines) if x.startswith("对方: "))[4:]
        turns.append(("最近微信记录：\n" + "\n".join(lines) + f"\n对方最新一句：{last}", json.dumps(answer, ensure_ascii=False)))
    return turns


def shot_texts() -> List[str]:
    """所有范例里出现过的句子（查重用）。"""
    return [x for shots in _SHOTS.values() for lines, replies, _, _ in shots for x in [*(ln.split(": ", 1)[1] for ln in lines if ": " in ln), *(r[1] for r in replies)]]


def scene_group(scene: str, romantic: bool) -> str:
    if romantic:
        return "dating"
    return scene if scene in _SHOTS and scene != "dating" else "general"


def relation_rule(relationship: str, group: str) -> str:
    rule = {"dating": REL_ROMANTIC, "fresh": REL_FRESH, "general": REL_UNKNOWN}.get(group, REL_OTHER)
    return rule.replace("{rel}", relationship)


# ---------------------------------------------------------------- 生成后的收拾与把关
# 规则都写成数据：手机端（Shared/GoutouVoice.swift）读 `export()` 出来的同一份，两边挑出来的才一样。
# 只用 Python 和 ICU 都认的正则写法。

PATTERNS: Dict[str, str] = {
    # 安慰套话：只在恋爱、朋友、一般关系里扣。对老板说「辛苦了」、叫爸妈「早点睡」都很正常
    "comfort": r"辛苦了|早点(?:休息|睡)|好好(?:休息|照顾)|注意(?:身体|休息)|多喝(?:热)?水|别太(?:累|晚|拼)|照顾好自己|慢慢来|抱抱|心疼你"
    r"|会好(?:起来)?的|一切都会|没关系的|互相(?:靠|撑|陪)|(?:^| )我(?:一直|都)?在(?:呢|的|这|呀)?(?: |$)|我听着",
    # 「我陪你聊会」「跟我说说」真人也会说，只轻轻扣
    "there": r"我(?:会|一直)?陪(?:着)?你(?:聊|待|坐|到|说说话| |$)|(?:硬|自己|一个人)(?:在)?(?:扛|撑|憋)|说给我听|跟我说说",
    "bookish": r"犒劳|功不可没|顺其自然|你值得|治愈|满满的|仪式感|一番|不妨|难免|毕竟|可谓|格外|倍感|惬意|奢侈|松弛"
    r"|情绪价值|理解你|尊重你|陪伴|温柔以待|未来可期|名不虚传|也(?:算)?是一种|不失为",
    "lecture": r"说明(?:你|他|她|人家|这)|这证明|意味着|本来就是|生活就是|总会(?:好|过去|有)",
    "either_or": r"(?:是|去|来).{2,6}还是.{2,8}$",
    "body_joke": r"胖|长肉|减肥|体重|[几十百]斤|显老|年纪|大龄|丑|黑了|皱纹|痘",
    "modal": r"[呀呢哦啦喔~～]",
    # 私聊里的套路话：五千多句标注里反复被认出来、又没有一句得满分的（同事说「我记下了」很正常，所以只管私聊）
    "stock": r"(?:记|收|存)(?:下|着)了?$|账上|[你我]负责|(?:^|[ ，])我认(?:了|罚|输|栽)?$|憋着|不许|不准|批准",
    # 「我叫XX」「我叫【你名字】」：留着空让用户自己填，不能当成品给
    "blank": r"[XxＸ]{2,}|某某|[【】]|[\[［(（](?:你|我|他|她)?的?(?:名字|姓名|称呼|昵称|地点|地址|时间|城市|店名)|你名字",
    "hurt": r"难过|难受|想哭|哭了|感冒|发烧|住院|好疼|头疼|头好痛|胃疼|失恋|分手|去世|没考过|没过|被骂|委屈|崩溃|想家|撑不住|不想活|压力好大",
    "care": r"病|感冒|发烧|疼|痛|难受|吐|晕|哭|睡不着|想家|受伤|摔|住院",
    "brush_off": r"^(?:在忙|忙|有事|没空|睡了|先睡了|累了|嗯+|哦+|好的?|行吧?|随便|再说)[。.!！~～ ]*$|太忙|没空|下次吧|再说吧|改天吧|不想动|先这样|先忙",
    "dead_end": r"^(?:(?:好|行|嗯|哦|对|是|收到|知道了|没事|那就好|挺好|不错|真好|我也是|可以)(?:的|啊|呀|吧|嘞)?[ 　]*)+$"
    r"|^.{0,3}(?:就好|就行)$|^总算.{1,5}了$|^(?:好|行|嗯)?[ ]?(?:那)?你(?:先)?(?:忙|睡|歇着|休息|去)吧?$|^那不.{1,3}了$",
    "question": r"[?？吗么呢]$|[没不]$|啥|什么|咋|怎么|哪|几|多久|多少|谁",
}
QUIPS: List[str] = [
    r"(.{2,4})归\1",
    r"(.{2,3})就(?:说|是|直说)?\1",
    r"(.{2,3}).{1,4}还是\1",
    r"(.{1,2})[^ ]{1,5}不(?:太|怎么)?\1",
    r"不是.{1,8}(?:而是|[ ,，]是|就是)",
    r"(?:没事|不怕|不要紧|无所谓|不重要|没关系).{1,8}就(?:行|好|够了)$",
    r"藏不住的$",
    r"负责(?:逗|哄|陪|让|照顾|开心|貌美)",
]
JOKING_TAGS = ("逗", "调侃", "打趣", "吐槽", "自嘲", "装傻", "损", "玩笑", "接梗", "反怼", "回嘴")
FUNCTION_CHARS = "的了吗呢吧啊呀哦嗯是在就都也还不没有这那个和跟你我他她它们一么什怎几多大小上下来去到说想要会能可以好真太很再又才把给让被得着过里后前时候天年月日点今明昨现"
# 走到哪一步，就偏向哪种回法（负数 = 往前排）
STEP_LEAN: Dict[int, Dict[str, float]] = {
    1: {"约": 0.6},
    3: {"回扣": -0.3, "约": -0.2},
    4: {"约": -0.3},
    5: {"约": -0.3},
    6: {"回扣": -0.3},
}
WORK_GROUPS = ("workplace", "negotiation")
SOCIAL_GROUPS = ("dating", "fresh", "friendship")  # 这几种关系要让 TA 接得下去
TOO_AI = 4
# 哪句更像真人会直接发的：五千多句候选逐句打过「像不像真人、接不接得上、像不像 AI 写的」，回归出来的权重（正数 = 加分）。
# 只留这几项：加几百个字词权重在练习题上更好看，换一批没见过的聊天反而更差。重新拟合见 AGENTS.md「怎么说话」。
WEIGHTS: Dict[str, float] = {
    "order": -0.2,  # 每靠后一位：最顺口的总是先写出来
    "agree": 2.45,  # 两份答案里都冒出类似的说法
    "spoken": 0.8,  # 真人常这么说（spoken_lm）
    "char": -0.2,  # 每个字：越长越像写出来的
    "cut": -0.6,  # 断成两截说
    "joke": -0.65,  # 硬逗
    "echo": -0.7,  # 在重复 TA 的字
}
TYPICAL_SPOKEN, TYPICAL_AGREE = -1.7, 0.3
# 三条别都是问句、别都是接不下去的「好」；TA 没在敷衍的时候，光回一个「好」聊不下去，像归像，往后排（flat）。
# 不强求动作错开：为了错开去挑次一等的，最容易露馅。
# same：换个说法讲同一件事（三条都在说「我海鲜过敏」），等于没给选择。
CROWDED: Dict[str, float] = {"ask": 0.8, "dead": 1.5, "flat": 0.8, "same": 1.2}
FIRST_SCORE = -1.9  # 第一条抢先上屏的门槛

_RE = {name: re.compile(pattern) for name, pattern in PATTERNS.items()}
_QUIP_RE = [re.compile(pattern) for pattern in QUIPS]
_FUNCTION_CHARS = set(FUNCTION_CHARS)
_EDGE_PUNCT = "。，、；：,.;:"


def _has(name: str, text: str) -> bool:
    return bool(_RE[name].search(text))


def _plain(text: str) -> str:
    return re.sub(r"[^\w]", "", str(text or ""))


def _shared_run(a: str, b: str) -> int:
    """最长的一段连续相同文字。"""
    best, prev = 0, [0] * (len(b) + 1)
    for ca in a:
        row = [0] * (len(b) + 1)
        for j, cb in enumerate(b, 1):
            if ca == cb:
                row[j] = prev[j - 1] + 1
                best = max(best, row[j])
        prev = row
    return best


def polish(text: str) -> str:
    """收拾标点：去掉句号和多余的标点，太长的拆成两个气泡。只动标点，不改字；逗号和空格照它写的留着，真人也是混着用。"""
    bubbles: List[str] = []
    for raw in str(text or "").split(BUBBLE):
        line, joint = "", " "
        for piece in re.split(r"([，,。；;]+)", raw):
            if piece and piece[0] in "，,。；;":
                joint = "，" if piece[0] in "，," else " "
                continue
            part = piece.strip(" " + _EDGE_PUNCT)
            if not part:
                continue
            if not line:
                line = part
            elif len(line) + len(part) <= 11:
                line += joint + part
            else:
                bubbles.append(line)
                line = part
        if line:
            bubbles.append(line)
    bubbles = [re.sub(r"[!！]{2,}", "！", b) for b in bubbles]
    if len(bubbles) > 2:
        bubbles = [bubbles[0], " ".join(bubbles[1:])]
    return BUBBLE.join(bubbles)


def typing_habits(own: Sequence[str]) -> Dict[str, Any]:
    """用户自己怎么打标点、说「什么」还是「啥」。军师写的不算；样本不够的那一项就不管。"""
    texts = [t for t in (str(x or "").strip() for x in own) if t and not t.startswith("[")]
    halves = [t for t in texts if re.search(r"[\u4e00-\u9fff][，, ]+[\u4e00-\u9fff]", t)]
    asks = [t for t in texts if _has("question", t)]
    out: Dict[str, Any] = {"swap": []}
    if len(halves) >= 6:
        out["comma"] = sum(bool(re.search(r"[，,]", t)) for t in halves) / len(halves)
    if len(asks) >= 6:
        out["mark"] = sum(bool(re.search(r"[?？]$", t)) for t in asks) / len(asks)
    for formal, casual in (("什么", "啥"), ("怎么", "咋")):
        a, b = sum(formal in t for t in texts), sum(casual in t for t in texts)
        if a + b >= 4 and not (a and b):  # 只用其中一种的人，突然换一种就不像他了
            out["swap"].append((casual, formal) if a else (formal, casual))
    return out


def dress(text: str, habits: Optional[Dict[str, Any]]) -> str:
    """换成用户自己的打字习惯：收到的人看惯了他怎么打标点、怎么说话。"""
    if not habits:
        return text
    for old, new in habits.get("swap") or []:
        text = text.replace(old, new)
    bubbles = text.split(BUBBLE)
    comma, mark = habits.get("comma"), habits.get("mark")
    for i, b in enumerate(bubbles):
        if comma is not None and comma >= 0.7:
            b = re.sub(r"(?<=[\u4e00-\u9fff]) +(?=[\u4e00-\u9fff])", "，", b)
        elif comma is not None and comma <= 0.3:
            b = re.sub(r"[，,]", " ", b)
        if mark is not None and mark >= 0.7 and _has("question", b) and re.search(r"[\u4e00-\u9fff]$", b):
            b += "？"
        elif mark is not None and mark <= 0.3:
            b = re.sub(r"[?？]+$", "", b) or b
        bubbles[i] = b
    return BUBBLE.join(bubbles)


def smell(text: str, last_other: str = "", group: str = "dating") -> Tuple[int, List[str]]:
    """AI 味扣分：0 最像人，到 `TOO_AI` 就不用。返回（扣分，原因）。"""
    bubbles = [b for b in str(text or "").split(BUBBLE) if b.strip()]
    flat = " ".join(bubbles)
    last = str(last_other or "")
    why: List[Tuple[int, str]] = []
    work = group in WORK_GROUPS
    longest = max((len(_plain(b)) for b in bubbles), default=0)
    if longest > (18 if work else 14):
        why.append((3, "单个气泡太长"))
    elif longest > (14 if work else 11):
        why.append((1, "偏长"))
    if len(_plain(flat)) > (26 if work else 20):
        why.append((2, "整条太长"))
    pieces = [len(_plain(c)) for c in re.split(r"[\s，,。；;！!？?]+", flat) if _plain(c)]
    if len(pieces) == 2 and min(pieces) >= 5:
        why.append((3 if max(pieces) - min(pieces) <= 3 else 2, "半句配半句"))
    elif len(pieces) >= 3:
        why.append((2, "一口气三段"))
    if _has("blank", flat):
        why.append((9, "留了空"))
    if any(r.search(flat) for r in _QUIP_RE):
        why.append((4, "金句腔"))
    if _has("either_or", flat):
        why.append((2, "二选一反问"))
    if not work and group != "family":
        if _has("comfort", flat):
            why.append((4, "安慰套话"))
        elif _has("there", flat):
            why.append((1, "陪伴腔"))
    if group in SOCIAL_GROUPS and _has("stock", flat):
        why.append((4, "套路话"))
    if _has("bookish", flat):
        why.append((3, "书面词"))
    if _has("lecture", flat):
        why.append((3, "讲道理"))
    if group == "dating" and _has("body_joke", flat) and not _has("body_joke", last):
        why.append((4, "拿长相体重开玩笑"))
    echo = _shared_run(_plain(flat), _plain(last))
    if echo >= 4 or (echo == 3 and 2 * echo >= len(_plain(flat))):
        why.append((2, "复述对方的话"))
    if len(_RE["modal"].findall(flat)) >= 2:
        why.append((1, "语气词堆着"))
    return sum(points for points, _ in why), [reason for _, reason in why]


def is_brush_off(last_other: str) -> bool:
    """对方在敷衍或推掉：这时候短短收住才对。"""
    return _has("brush_off", str(last_other or "").strip())


def _is_joke(tag: str) -> bool:
    return any(t in str(tag or "") for t in JOKING_TAGS)


def human_score(text: str, tag: str, order: int, last_other: str = "", spoken: Optional[float] = None, agree: Optional[float] = None) -> float:
    """越大越像真人会直接点发送的。`spoken`：真人会不会这么说；`agree`：和另一份答案有多一致。没有就按平平算。"""
    flat = str(text or "").replace(BUBBLE, " ").strip()
    plain, last = _plain(flat).lower(), set(_plain(last_other).lower())
    chars = set(plain)
    return (
        WEIGHTS["char"] * len(plain)
        + WEIGHTS["order"] * min(order, 9)
        + WEIGHTS["spoken"] * (TYPICAL_SPOKEN if spoken is None else spoken)
        + WEIGHTS["joke"] * _is_joke(tag)
        + WEIGHTS["cut"] * bool(re.search(r"\S[ ，,]+\S", flat))
        + WEIGHTS["echo"] * (len(chars & last) / max(1, len(chars)))
        + WEIGHTS["agree"] * (TYPICAL_AGREE if agree is None else agree)
    )


def mood_cost(text: str, tag: str, last_other: str, group: str) -> float:
    """时机不对：TA 难受时开玩笑，TA 在敷衍时还追问。"""
    last, tag = str(last_other or ""), str(tag or "")
    cost = 2.0 if _has("hurt", last) and _is_joke(tag) else 0.0
    if group in SOCIAL_GROUPS and is_brush_off(last) and _has("question", str(text or "")) and tag not in ("收", "逗"):
        cost += 2.0
    return cost


def _gist(text: str) -> set:
    return {ch for ch in _plain(text) if ch not in _FUNCTION_CHARS}


def says_the_same(a: set, b: set) -> bool:
    """实义字大半一样，就是在说同一件事。"""
    return min(len(a), len(b)) >= 2 and len(a & b) >= 0.6 * min(len(a), len(b))


def mark_agreement(a: Sequence[Dict[str, Any]], b: Sequence[Dict[str, Any]]) -> None:
    """同时问了两遍：每条和另一份里最像的三条有多像（0~1）。两边都想到的说法，往往就是真人会说的。"""
    def plain(cards: Sequence[Dict[str, Any]]) -> List[str]:
        return [_plain(c.get("text")).lower() for c in cards]

    for mine, other in ((a, plain(b)), (b, plain(a))):
        for card, text in zip(mine, plain(mine)):
            best = sorted((difflib.SequenceMatcher(None, text, x).ratio() for x in other), reverse=True)[:3]
            card["_agree"] = sum(best) / len(best) if best else 0.0


def good_enough_first(card: Dict[str, Any], last_other: str, group: str, order: int = 0) -> bool:
    """第一条能不能抢先上屏：要比平均水平好一截才行，不然等写齐了再挑。"""
    text = str(card.get("text") or "")
    smelled = smell(text, last_other, group)[0]
    if smelled > 0 or mood_cost(text, str(card.get("tag") or ""), last_other, group) > 0:
        return False
    return human_score(text, str(card.get("tag") or ""), order, last_other, spoken_lm.score(text)) >= FIRST_SCORE


def choose(
    cards: Sequence[Dict[str, Any]],
    last_other: str,
    group: str,
    limit: int = 3,
    pinned: int = 0,
    step: int = 0,
    ask_streak: int = 0,
    spoken: Optional[Callable[[str], Optional[float]]] = None,
) -> List[Dict[str, Any]]:
    """从多写的候选里挑：先像真人，再看时机，最后错开。`pinned`：前几条已经上屏，不能动。"""
    spoken = spoken or spoken_lm.score
    brushed = is_brush_off(last_other)
    pool = []
    for i, c in enumerate(cards):
        text, tag = str(c.get("text") or ""), str(c.get("tag") or "")
        bad = smell(text, last_other, group)[0]
        flat = text.replace(BUBBLE, " ").strip()
        cost = mood_cost(text, tag, last_other, group) - human_score(text, tag, c.get("_order", i), last_other, spoken(text), c.get("_agree"))
        if group in ("dating", "fresh"):
            cost += STEP_LEAN.get(step, {}).get(tag, 0.0)
            if ask_streak >= 2 and _has("question", flat):
                cost += 1.5  # 已经连着问了，再问就成查户口了
        dead = not brushed and group in SOCIAL_GROUPS and _has("dead_end", flat)
        pool.append(dict(c, _smell=bad, _cost=cost + CROWDED["flat"] * dead, _ask=_has("question", flat), _dead=dead, _gist=_gist(text)))
    picked, rest = pool[:pinned], pool[pinned:]
    clean = [c for c in rest if c["_smell"] < TOO_AI]
    # 像人的不够 3 条就少给，也不拿 AI 腔凑数；一条都没有时留下最轻的那条
    rest = clean or ([] if picked else sorted(rest, key=lambda c: c["_smell"])[:1])
    while rest and len(picked) < limit:
        def crowded(c: Dict[str, Any]) -> float:
            more = CROWDED["ask"] if c["_ask"] and sum(x["_ask"] for x in picked) >= 2 else 0.0
            more += CROWDED["dead"] if c["_dead"] and any(x["_dead"] for x in picked) else 0.0
            more += CROWDED["same"] if any(says_the_same(c["_gist"], x["_gist"]) for x in picked) else 0.0
            return c["_cost"] + more

        best = min(rest, key=crowded)
        rest.remove(best)
        picked.append(best)
    return [{k: v for k, v in c.items() if not k.startswith("_")} for c in picked]


def tactic_only(cue: str) -> str:
    """秘籍只借思路：例句、字数要求全去掉，免得把它的书面腔带进来。"""
    s = re.sub(r"「[^」]*」|（[^）]*）|\([^)]*\)", "", str(cue or ""))
    keep = [p for p in re.split(r"[，。；]", s) if p.strip() and not re.search(r"\d+\s*[~～\-]?\s*\d*\s*字|例句|正例", p)]
    return "，".join(keep)[:80]


def habit_line(own_messages: Sequence[str], same_person: bool = True) -> str:
    """用户本人平时怎么打字：长短、语气词、常挂嘴边的短词。样本太少就不说，免得学歪。

    `same_person=False`：这些话是对别人说的，只看长相，口头禅不带——对对象常说的「老婆」绝不能混进给别人的回复。
    """
    texts = [t for t in (str(x or "").strip() for x in own_messages) if t and not t.startswith("[")]
    if len(texts) < 15:
        return ""

    def rate(pattern: str) -> float:
        return sum(bool(re.search(pattern, t)) for t in texts) / len(texts)

    sizes = sorted(len(_plain(t)) for t in texts)
    bits = [f"一条大概 {max(1, sizes[len(sizes) // 2])} 个字"]
    haha, modal = rate("哈哈"), rate("[呀呢哦啦嘛]$")
    bits.append("爱用「哈哈」" if haha >= 0.12 else ("几乎不发「哈哈」" if haha <= 0.02 else ""))
    bits.append("爱带语气词" if modal >= 0.25 else ("很少带语气词" if modal <= 0.06 else ""))
    bits.append("会打句号" if rate("。$") >= 0.3 else "")
    if same_person:
        short = Counter(t for t in texts if len(_plain(t)) <= 3 and not re.search(r"[0-9A-Z]", t))
        pet = [t for t, n in short.most_common(6) if n >= 3]
        bits.append("常说 " + " / ".join(pet) if pet else "")
    return "用户平时：" + "，".join(b for b in bits if b)


# ---------------------------------------------------------------- 给手机端的同一份数据

# 两边都要算出一样结果的样例。改了规则就重新导出：python tools/export-voice.py
_VECTOR_TEXTS: List[Tuple[str, str, str]] = [
    ("没事，陪妈妈要紧，改天再约", "周六我妈突然要来", "dating"),
    ("嘴硬归嘴硬，笑可是藏不住的", "谁要你管", "dating"),
    ("卖相不重要 好吃就行", "卖相有点惨哈哈哈", "dating"),
    ("人麻了说明你使了全力", "人麻了", "dating"),
    ("想家就说想家", "突然有点想家", "dating"),
    ("舍不得睡还是舍不得我", "都一点了", "dating"),
    ("这个行听着不太行", "行 你忙你的吧", "dating"),
    ("你是去看海还是看人头", "国庆去的 人巨多", "dating"),
    ("吃面还是吃饭", "饿了", "dating"),
    ("吃完就躺 不怕长肉", "吃了", "dating"),
    ("我在", "睡不着", "dating"),
    ("我在公司", "你在哪", "dating"),
    ("我陪你去", "没人陪我去", "dating"),
    ("我陪你聊会儿", "睡不着", "friendship"),
    ("早点睡", "我还在收拾", "family"),
    ("辛苦了", "方案改完了", "workplace"),
    ("辛苦了", "今天好累", "dating"),
    ("分人", "你对谁都这么好吗", "dating"),
    ("手还抖吗", "人麻了", "dating"),
    ("行||烤肉先欠着", "周六我妈突然要来", "dating"),
    ("合同我这边改不了 得走流程 我先去问问法务那边的意见再回您", "能改吗", "negotiation"),
    ("好呀好呀 那周六见啦", "周六见", "dating"),
    ("晚上庆祝一下！！！", "我升职了", "friendship"),
    ("行 你先忙", "在忙", "fresh"),
    ("我也想去。下次叫我", "周末去露营", "fresh"),
    ("好，，那你忙；。", "先忙了", "friendship"),
    ("我叫XX 你呢", "怎么称呼", "fresh"),
    ("这句我记下了", "你真好", "dating"),
    ("好 记下了", "周五前给我", "workplace"),
]


def export() -> Dict[str, Any]:
    cards = [
        {"tag": "逗", "text": "挤瘦了没"}, {"tag": "问", "text": "哪个沙滩"}, {"tag": "接", "text": "到家就好"}, {"tag": "收", "text": "好"},
        {"tag": "回扣", "text": "那只鸭子到家没"}, {"tag": "约", "text": "下次带我去"}, {"tag": "接", "text": "累了就瘫着，我隔空给你盖被子"},
        {"tag": "问", "text": "明天几点起"}, {"tag": "接", "text": "快歇会儿"}, {"tag": "约", "text": "下次去也带我"},
    ]
    picks = []
    for group, last, step, streak in (
        ("dating", "到家啦", 0, 0), ("dating", "到家啦", 4, 2), ("fresh", "到家啦", 1, 0), ("dating", "在忙", 2, 0),
        ("dating", "头好痛", 0, 0), ("friendship", "到家啦", 0, 0), ("workplace", "到家啦", 0, 0),
    ):
        rows = [{"tag": c["tag"], "text": polish(c["text"])} for c in cards]
        got = choose(rows, last, group, step=step, ask_streak=streak)
        picks.append({"group": group, "last": last, "step": step, "ask_streak": streak, "expect": [c["text"] for c in got]})
    return {
        "prompt": {
            "intro": INTRO, "rel_romantic": REL_ROMANTIC, "rel_fresh": REL_FRESH, "rel_other": REL_OTHER, "rel_unknown": REL_UNKNOWN,
            "style": STYLE, "no_fabrication": NO_FABRICATION, "output": OUTPUT, "tail": TAIL, "taboo": TABOO, "i_spoke_last": I_SPOKE_LAST,
        },
        "shots": {group: [list(turn) for turn in shot_turns(group)] for group in _SHOTS},
        "patterns": PATTERNS,
        "quips": QUIPS,
        "joking_tags": list(JOKING_TAGS),
        "weights": WEIGHTS,
        "typical": {"spoken": TYPICAL_SPOKEN, "agree": TYPICAL_AGREE},
        "crowded": CROWDED,
        "function_chars": FUNCTION_CHARS,
        "step_lean": {str(k): v for k, v in STEP_LEAN.items()},
        "work_groups": list(WORK_GROUPS),
        "social_groups": list(SOCIAL_GROUPS),
        "too_ai": TOO_AI,
        "vectors": {
            "lines": [{"text": t, "last": last, "group": g, "polished": polish(t), "smell": smell(polish(t), last, g)[0]} for t, last, g in _VECTOR_TEXTS],
            "spoken": [{"text": t, "score": spoken_lm.score(t)} for t in ("然后呢", "数清了 明天晴", "话少 人没跑", "OK 你定", "下次带我去", "喂喂喂?", "哈哈哈哈", "龘靐")],
            "cards": cards,
            "picks": picks,
        },
    }
