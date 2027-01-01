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
from typing import Any, Dict, List, Optional, Sequence, Tuple

BUBBLE = "||"

# （聊天记录，[(动作, 回复, TA 多想接 1~5)…]，一句话局势，止损级别）；公事和家人不写第三项
# 写的时候只有一个标准：念出来，像不像你会直接点发送的。
Shot = Tuple[List[str], List[Tuple[Any, ...]], str, int]

_SHOTS: Dict[str, List[Shot]] = {
    "dating": [
        (["对方: 刚剪了头发 后悔了"],
         [("态度", "发来 我说实话", 5), ("问", "多短啊", 3), ("逗", "晚了哈哈", 4), ("逗", "先给我看看", 4), ("问", "剪哪了", 2)],
         "在撒娇 想让你看", 0),
        (["对方: 我家猫又把杯子推下去了"],
         [("逗", "惯犯", 4), ("问", "它啥表情", 4), ("态度", "这猫能处", 4), ("逗", "夸它一句", 3), ("逗", "肯定是杯子的错", 5)],
         "分享日常 心情不错", 0),
        (["对方: 面试又没过", "对方: 我是不是很差劲"],
         [("态度", "哪家啊 没眼光", 5), ("约", "出来 吃点好的", 5), ("接住", "差劲个屁", 4), ("问", "他们咋说的", 3), ("态度", "他们亏了", 4)],
         "受挫了 先站她这边", 0),
        (["对方: 明天体检 我最怕抽血了", "我: 闭眼就过去了", "（隔了 1 天）", "对方: 体检完了"],
         [("回扣", "晕针没", 5), ("逗", "哭没哭", 5), ("约", "奖励你顿好的", 4), ("问", "医生咋说", 2), ("回扣", "闭眼管用吧", 4)],
         "办完事第一个来找你", 0),
        (["对方: 今天有人跟我要微信"],
         [("问", "给了？", 5), ("态度", "我不高兴了", 5), ("逗", "让他排队", 5), ("逗", "眼光还行", 4), ("问", "然后呢", 3)],
         "在试探你的反应", 0),
        (["对方: 你在干嘛"],
         [("逗", "等你啊", 5), ("实情", "躺着 你呢", 3), ("实情", "刚忙完", 2), ("实情", "摸鱼呢", 3), ("逗", "你猜", 4)],
         "主动来找你聊", 0),
        (["对方: 公司楼下新开了个猫咖"],
         [("约", "走", 5), ("约", "周末去？", 5), ("逗", "怪不得最近爱上班", 4), ("约", "你请我喝一杯", 4), ("问", "猫让摸吗", 3)],
         "在递话头 可以约", 0),
        (["对方: 哼"],
         [("逗", "我又干啥了", 5), ("态度", "行 我先认错", 5), ("逗", "哼完说", 4), ("问", "谁惹你了", 4), ("问", "咋了", 2)],
         "小脾气 想让你哄", 0),
        (["对方: 今天被主管点名夸了！"],
         [("问", "夸你啥了"), ("逗", "那不得请客"), ("态度", "我就说吧"), ("接住", "让你得意一下午"), ("约", "晚上庆祝一下？")],
         "来报喜 想听你夸", 0),
        (["对方: 你会不会过两天就不理我了"],
         [("态度", "不会"), ("接住", "想啥呢"), ("态度", "你当我什么人"), ("问", "谁让你没安全感了"), ("逗", "那你可得看紧点")],
         "想听句准话 先正面答", 0),
        (["对方: 有时候觉得没人懂我"],
         [("问", "比如呢", 5), ("态度", "我试试？", 5), ("问", "今天跟谁较劲了", 4), ("接住", "你也没给人机会啊", 4), ("约", "出来说", 4)],
         "愿意跟你说心里话", 0),
        (["我: 你周末有空吗", "对方: 最近真的太忙了"],
         [("收", "行 忙完叫我", 3), ("逗", "那你欠我一次", 5), ("逗", "啥时候排到我", 5), ("收", "不急 你先弄", 2)],
         "没松口 先别再约", 1),
        (["对方: 我们以后别联系了吧"],
         [("收", "好", 1), ("收", "知道了 不打扰了", 1), ("收", "行 那你好好的", 1)],
         "说得很清楚了 到此为止", 3),
    ],
    "friendship": [
        (["对方: 晚上打游戏不"],
         [("答应", "来", 5), ("问清楚", "几点", 4), ("改时间", "今天不行 明天", 3), ("问清楚", "打啥", 3), ("逗", "又想被我带飞", 5)], "约你玩", 0),
        (["对方: 我失恋了"],
         [("接情绪", "啊？", 4), ("问清楚", "啥时候的事", 4), ("陪着", "出来喝点", 5), ("接情绪", "你现在在哪", 5), ("问清楚", "咋回事", 4)], "难受 想有人陪", 0),
        (["对方: 他居然放我鸽子"],
         [("站队", "又是他", 5), ("问清楚", "你等了多久", 4), ("站队", "下次别约他了", 4), ("接情绪", "离谱", 4), ("问清楚", "他咋说的", 4)], "在气头上", 0),
        (["对方: 我升职了！"],
         [("恭喜", "可以啊", 4), ("逗", "请客", 5), ("态度", "早该了", 5), ("问清楚", "涨了多少", 4), ("逗", "苟富贵", 5)], "来报喜", 0),
        (["对方: 借我五百 月底还"],
         [("答应", "行 等会转你", 5), ("问清楚", "咋了 急用啊", 4), ("先核对", "我看下还剩多少", 3), ("婉拒", "这次真不行", 2)], "开口借钱", 0),
    ],
    "workplace": [
        (["对方: 会议改到下午了"],
         [("答应", "好"), ("问清楚", "几点"), ("答应", "行 我跟他们说一声"), ("答应", "收到")], "通知改时间", 0),
        (["对方: 这个文件我打不开"],
         [("先核对", "我看下"), ("问清楚", "报什么错"), ("答应", "我重新发你一份"), ("先核对", "换个软件试试")], "要你处理", 0),
        (["对方: 这周能出个初稿吗"],
         [("先核对", "我排一下 晚点跟你说"), ("改时间", "有点赶 下周一行吗"), ("答应", "急的话我先出个大概"), ("问清楚", "你最晚啥时候要")], "在要交付时间", 0),
        (["对方: 你能帮我盯一下这个吗", "对方: 我这边走不开"],
         [("答应", "行 发我"), ("问清楚", "要盯到什么程度"), ("改时间", "我手头有点事 晚点看"), ("婉拒", "今天够呛 明天行不")], "临时求助", 0),
        (["对方: 辛苦啦"],
         [("客气", "没事"), ("客气", "应该的"), ("客气", "你也是")], "客气一句", 0),
    ],
    "negotiation": [
        (["对方: 这个再优化一下吧"],
         [("问清楚", "好的 主要是哪块"), ("答应", "收到 我先改一版"), ("问清楚", "您是觉得哪里不顺"), ("问清楚", "行 有参考的吗")], "要改 但没说清", 0),
        (["对方: 这批货大概啥时候到"],
         [("先核对", "我问下再给您准话"), ("问清楚", "您这边最晚什么时候要"), ("先核对", "我确认下进度"), ("答应", "在催了 有消息马上说")], "催进度", 0),
        (["对方: 上回说的那个事您看行吗"],
         [("先核对", "还在内部走流程"), ("问清楚", "有个地方想再确认下"), ("改时间", "这两天给您答复")], "等你表态", 0),
        (["对方: 上次那批有几个坏的"],
         [("问清楚", "大概几个"), ("先核对", "您拍个照我看看"), ("先核对", "我让那边查一下"), ("态度", "不好意思 这个我来跟")], "来反映问题", 0),
    ],
    "family": [
        (["对方: 天冷了多穿点"],
         [("接住", "知道啦"), ("实情", "穿着呢"), ("关心", "你也是 别光说我")], "惦记你", 0),
        (["对方: 什么时候找对象"],
         [("逗", "又来了"), ("糊弄", "在找了在找了"), ("岔开", "你先吃饭"), ("态度", "急啥")], "老话题", 0),
        (["对方: 我腿又疼了"],
         [("问清楚", "还是那条腿？"), ("问清楚", "去看了没"), ("问清楚", "疼几天了"), ("态度", "别忍着 去拍个片")], "不舒服 在跟你说", 0),
        (["对方: 最近钱够不够花"],
         [("实情", "够的"), ("实情", "够 你别操心"), ("实情", "这个月有点紧")], "担心你", 0),
    ],
    "general": [
        (["对方: 在吗"], [("应声", "在"), ("问清楚", "咋了"), ("应声", "你说")], "有事找你", 0),
        (["对方: 麻烦你了"], [("客气", "没事"), ("客气", "小事"), ("客气", "客气啥")], "客气一句", 0),
        (["对方: 改天一起吃饭"], [("答应", "行啊"), ("答应", "好 你定"), ("问清楚", "哪天")], "客套 也可能是真约", 0),
        (["对方: 那个群你退了吗"], [("实情", "还没"), ("实情", "早退了"), ("问清楚", "咋了")], "随口一问", 0),
        (["对方: 帮我砍一刀呗"], [("答应", "行 发来"), ("逗", "又来了哈哈"), ("婉拒", "这玩意我真没砍成过")], "小忙", 0),
    ],
}

# 规矩越少越好：要求写进提示词，模型就开始推敲、憋金句，又慢又像 AI。该怎么回靠范例教，挑哪句靠本地规则。
INTRO = "你在替用户打字回微信，发出去就是他本人说的，要像他随手打的。"
REL_ROMANTIC = "你俩是「{rel}」，可以有温度、可以逗，但不油腻、不越界。"
REL_OTHER = "你俩是「{rel}」，不是恋爱关系，严禁暧昧、撩人、过度亲昵，守住{rel}的分寸。"
STYLE = (
    "一个气泡只说一件事，不打逗号句号，要停顿就空一格；真有两件事才用 || 隔成两个气泡。"
    "对方难受、生气、拒绝时不开玩笑，报喜时不泼冷水，问你准话时先正面答。"
)
STYLE_SOCIAL = "p 是 TA 看到这句有多想接着聊，1~5，照实打。"
NO_FABRICATION = "没说过的时间、地点、金额、经历严禁编造。问到用户自己在干嘛、有没有空，就写几种不同的实情让他挑。"
OUTPUT = "只输出 JSON，格式和前面的一样。"
TAIL = "（想到就写，别推敲，给 8 条不一样的，越短越好）"
TABOO = (
    "【雷区，8 条里每一条都不许碰】{taboo}。"
    "对方这句话正好碰到时，每条都要说明情况、推掉或换个方案，不许答应，也不许含糊说「行」「都行」。"
)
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
            "replies": [dict(zip(("tag", "text", "p"), r)) for r in replies],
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


def voice_rules(group: str) -> str:
    return STYLE + (STYLE_SOCIAL if group in SOCIAL_GROUPS else "")


def relation_rule(relationship: str, romantic: bool) -> str:
    return (REL_ROMANTIC if romantic else REL_OTHER).replace("{rel}", relationship)


# ---------------------------------------------------------------- 生成后的收拾与把关
# 规则都写成数据：手机端（Shared/GoutouVoice.swift）读 `export()` 出来的同一份，两边挑出来的才一样。
# 只用 Python 和 ICU 都认的正则写法。

PATTERNS: Dict[str, str] = {
    # 安慰套话：只在恋爱、朋友、一般关系里扣。对老板说「辛苦了」、叫爸妈「早点睡」都很正常
    "comfort": r"辛苦了|早点(?:休息|睡)|好好(?:休息|照顾)|注意(?:身体|休息)|多喝(?:热)?水|别太(?:累|晚|拼)|照顾好自己|慢慢来|抱抱|心疼你"
    r"|(?:^| )我(?:一直|都)?在(?:呢|的|这|呀)?(?: |$)|我(?:会|一直)?陪(?:着)?你(?:聊|待|坐|到|说说话| |$)"
    r"|会好(?:起来)?的|一切都会|没关系的|(?:硬|自己|一个人)(?:在)?(?:扛|撑|憋)|互相(?:靠|撑|陪)|说给我听|跟我说说|我听着",
    "bookish": r"犒劳|功不可没|顺其自然|你值得|治愈|满满的|仪式感|一番|不妨|难免|毕竟|可谓|格外|倍感|惬意|奢侈|松弛"
    r"|情绪价值|理解你|尊重你|陪伴|温柔以待|未来可期|名不虚传|也(?:算)?是一种|不失为",
    "lecture": r"说明(?:你|他|她|人家|这)|这证明|意味着|本来就是|生活就是|总会(?:好|过去|有)",
    "either_or": r"(?:是|去|来).{2,6}还是.{2,8}$",
    "body_joke": r"胖|长肉|减肥|体重|[几十百]斤|显老|年纪|大龄|丑|黑了|皱纹|痘",
    "modal": r"[呀呢哦啦喔~～]",
    "hurt": r"难过|难受|想哭|哭了|感冒|发烧|住院|好疼|头疼|头好痛|胃疼|失恋|分手|去世|没考过|没过|被骂|委屈|崩溃|想家|撑不住|不想活|压力好大",
    "care": r"病|感冒|发烧|疼|痛|难受|吐|晕|哭|睡不着|想家|受伤|摔|住院",
    "brush_off": r"^(?:在忙|忙|有事|没空|睡了|先睡了|累了|嗯+|哦+|好的?|行吧?|随便|再说)[。.!！~～ ]*$|太忙|没空|下次吧|再说吧|改天吧|不想动|先这样|先忙",
    "dead_end": r"^(?:(?:好|行|嗯|哦|对|是|收到|知道了|没事|那就好|挺好|不错|真好|我也是|可以)(?:的|啊|呀|吧|嘞)?[ 　]*)+$"
    r"|^.{0,3}(?:就好|就行)$|^总算.{1,5}了$|^(?:好|行|嗯)?[ ]?(?:那)?你(?:先)?(?:忙|睡|歇着|休息|去)吧?$|^那不.{1,3}了$",
    "question": r"[?？吗么呢]$|[没不]$|啥|什么|咋|怎么|哪|几|多久|多少|谁",
    "survey": r"^(?:你)?.{0,3}(?:几|多久|多少|哪|什么|啥|谁).{0,6}$",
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
JOKING_TAGS = ("逗", "调侃", "打趣", "吐槽", "损", "玩笑", "接梗", "反怼", "回嘴")
FUNCTION_CHARS = "的了吗呢吧啊呀哦嗯是在就都也还不没有这那个和跟你我他她它们一么什怎几多大小上下来去到说想要会能可以好真太很再又才把给让被得着过里后前时候天年月日点今明昨现"
# 走到哪一步，就偏向哪种回法（负数 = 往前排）
STEP_LEAN: Dict[int, Dict[str, float]] = {
    1: {"约": 1.0, "问": -0.3},
    2: {"逗": -0.4, "约": 0.4},
    3: {"回扣": -0.6, "接住": -0.3},
    4: {"约": -0.7},
    5: {"态度": -0.3, "约": -0.4},
    6: {"回扣": -0.4, "约": -0.2},
}
WORK_GROUPS = ("workplace", "negotiation")
SOCIAL_GROUPS = ("dating", "friendship")  # 这两种关系要看 TA 想不想接着聊
TOO_AI = 4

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
    """去掉书面标点：逗号变空格或拆成两个气泡。只动标点，不改字。"""
    bubbles: List[str] = []
    for raw in str(text or "").split(BUBBLE):
        parts = [p.strip(" " + _EDGE_PUNCT) for p in re.split(r"[，,。；;]+", raw)]
        parts = [p for p in parts if p]
        if not parts:
            continue
        line = parts[0]
        for p in parts[1:]:
            if len(line) + len(p) <= 11:
                line += " " + p
            else:
                bubbles.append(line)
                line = p
        bubbles.append(line)
    bubbles = [re.sub(r"[!！]{2,}", "！", b) for b in bubbles]
    if len(bubbles) > 2:
        bubbles = [bubbles[0], " ".join(bubbles[1:])]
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
    if any(r.search(flat) for r in _QUIP_RE):
        why.append((4, "金句腔"))
    if _has("either_or", flat):
        why.append((2, "二选一反问"))
    if not work and group != "family" and _has("comfort", flat):
        why.append((4, "安慰套话"))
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


def recalls(text: str, last_other: str, her_past: str) -> bool:
    """提到了 TA 以前说过、这句里没说的事（两个以上实义字对得上）。"""
    last = set(_plain(last_other))
    return len({ch for ch in _plain(text) if ch in her_past and ch not in last and ch not in _FUNCTION_CHARS}) >= 2


def pull_cost(text: str, tag: str, last_other: str, group: str, her_past: str = "", p: Optional[float] = None) -> float:
    """TA 有多不想接这句：越大越靠后。"""
    last, tag = str(last_other or ""), str(tag or "")
    cost = 2.0 if _has("hurt", last) and any(t in tag for t in JOKING_TAGS) else 0.0
    if group not in SOCIAL_GROUPS:
        return cost  # 公事和家人只管一件事：对方难受时别开玩笑
    flat = str(text or "").replace(BUBBLE, " ").strip()
    cost += (5.0 - (p if p is not None else 3.5)) * 0.9
    if recalls(flat, last, her_past):
        # 「手还抖吗」是记得；「咱俩第一次约会听的就是这个」是背档案
        cost += -1.2 if len(_plain(flat)) <= 8 or _has("question", flat) else 0.8
    if is_brush_off(last):
        if _has("question", flat) and tag not in ("收", "逗"):
            cost += 2.0
    elif _has("dead_end", flat):
        cost += 2.5
    elif tag == "问" and _has("survey", flat) and not _has("care", last):
        cost += 1.0  # 哪个沙滩、待了几天：真人会这么问，但像查户口。TA 不舒服时问细一点反而是关心
    return cost


def good_enough_first(card: Dict[str, Any], last_other: str, group: str, her_past: str = "") -> bool:
    text = str(card.get("text") or "")
    if smell(text, last_other, group)[0] > 0:
        return False
    return pull_cost(text, str(card.get("tag") or ""), last_other, group, her_past, card.get("_pull")) <= 0.5


def choose(
    cards: Sequence[Dict[str, Any]],
    last_other: str,
    group: str,
    limit: int = 3,
    pinned: int = 0,
    her_past: str = "",
    step: int = 0,
    ask_streak: int = 0,
) -> List[Dict[str, Any]]:
    """从多写的候选里挑：先像人，再看 TA 想不想接，最后长短和动作错开。`pinned`：前几条已经上屏，不能动。"""
    pool = []
    for i, c in enumerate(cards):
        text, tag = str(c.get("text") or ""), str(c.get("tag") or "")
        bad = smell(text, last_other, group)[0]
        cost = bad + pull_cost(text, tag, last_other, group, her_past, c.get("_pull")) + 0.05 * i
        if group == "dating":
            cost += STEP_LEAN.get(step, {}).get(tag, 0.0)
            if ask_streak >= 2 and tag == "问":
                cost += 1.5  # 已经连着问了，再问就成查户口了
        pool.append(dict(c, _smell=bad, _cost=cost, _size=len(_plain(text))))
    picked, rest = pool[:pinned], pool[pinned:]
    clean = [c for c in rest if c["_smell"] < TOO_AI]
    # 像人的不够 3 条就少给，也不拿 AI 腔凑数；一条都没有时留下最轻的那条
    rest = clean or ([] if picked else sorted(rest, key=lambda c: c["_smell"])[:1])
    while rest and len(picked) < limit:
        tags = {c.get("tag") for c in picked}
        sizes = {c["_size"] for c in picked}
        best = min(rest, key=lambda c: c["_cost"] + (0.8 if c.get("tag") in tags else 0) + (0.3 if c["_size"] in sizes else 0))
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
]


def export() -> Dict[str, Any]:
    cards = [
        {"tag": "问", "text": "哪个沙滩", "p": 4}, {"tag": "逗", "text": "挤瘦了没", "p": 4}, {"tag": "态度", "text": "到家就好", "p": 4},
        {"tag": "回扣", "text": "那只鸭子到家没", "p": 4}, {"tag": "约", "text": "下次带我去", "p": 5}, {"tag": "接住", "text": "累了就瘫着，我隔空给你盖被子", "p": 5},
        {"tag": "回扣", "text": "今天套圈套中的鸭子真可爱", "p": 5},
    ]
    picks = []
    for group, last, past, step, streak in (
        ("dating", "到家啦", "套圈套中一只鸭子", 0, 0), ("dating", "到家啦", "", 4, 2), ("dating", "在忙", "", 2, 0),
        ("dating", "头好痛", "", 0, 0), ("friendship", "到家啦", "", 0, 0), ("workplace", "到家啦", "", 0, 0),
    ):
        rows = [{"tag": c["tag"], "text": polish(c["text"]), "_pull": c["p"]} for c in cards]
        got = choose(rows, last, group, her_past=past, step=step, ask_streak=streak)
        picks.append({"group": group, "last": last, "past": past, "step": step, "ask_streak": streak, "expect": [c["text"] for c in got]})
    return {
        "prompt": {
            "intro": INTRO, "rel_romantic": REL_ROMANTIC, "rel_other": REL_OTHER, "style": STYLE, "style_social": STYLE_SOCIAL,
            "no_fabrication": NO_FABRICATION, "output": OUTPUT, "tail": TAIL, "taboo": TABOO, "i_spoke_last": I_SPOKE_LAST,
        },
        "shots": {group: [list(turn) for turn in shot_turns(group)] for group in _SHOTS},
        "patterns": PATTERNS,
        "quips": QUIPS,
        "joking_tags": list(JOKING_TAGS),
        "function_chars": FUNCTION_CHARS,
        "step_lean": {str(k): v for k, v in STEP_LEAN.items()},
        "work_groups": list(WORK_GROUPS),
        "social_groups": list(SOCIAL_GROUPS),
        "too_ai": TOO_AI,
        "vectors": {
            "lines": [{"text": t, "last": last, "group": g, "polished": polish(t), "smell": smell(polish(t), last, g)[0]} for t, last, g in _VECTOR_TEXTS],
            "cards": cards,
            "picks": picks,
        },
    }
