"""点评你自己发的那句：TA 看了会怎么想。

说砸了马上给能救回来的，说得好告诉你好在哪，普通的话不出声。
（试过说得好时再添一句：盲评十四句里八句是画蛇添足，不做了。）
十句里有七句是普通说话：挑刺比漏掉更招人烦，拿不准一律算普通。
范例全是虚构的；不得和考卷、练习题里的对话重合（`test_60` 会查）。
"""

from __future__ import annotations

import json
import re
from typing import Any, Dict, List, Sequence, Tuple

try:
    from server import voice
except ImportError:
    import voice  # type: ignore[no-redef]

GOOD, BAD, PLAIN = "好", "砸", "行"

SYSTEM = (
    "用户在微信上自己打字聊天，你在旁边帮他看着。他刚发完最后这几句，TA 还没回。\n"
    "先站在 TA 那边：看到这几句，心里第一个念头是什么，写进 feel。再判断 verdict：\n"
    "行：正常说话。说事情、应一声、互相损、打闹、TA 本来就在忙或者要睡了，都是「行」。十句里有七句是这样，拿不准就写「行」，别挑刺。\n"
    "砸：TA 会不舒服、觉得没被听见、被敷衍，或者没法往下接。\n"
    "好：不只是不出错，是 TA 会明显更开心、更想跟他聊。\n"
    "砸了，next 写现在马上补哪句能救回来，3 条不一样的：有的认刚才差在哪，有的直接回到 TA 真正在意的那点。每条说法都不一样，别拿「逗你的」糊弄，别光说别介意，别许没说过的诺。\n"
    "行和好，next 都空着。\n"
    "why 接在「这句」后面念，8 个字以内的大白话，比如「有点像审问」「她爱听」。\n"
    "next 里的话发出去就是他本人说的，要像随手打的：短、平常，不油腻，不长篇道歉。没动身别说马上到，没说过的事别替他编。"
)
REL = "你俩是「{rel}」。"
ASK = "他刚自己发的：\n{mine}\n（只输出 JSON，字段和前面一样）"

# （聊天记录，TA 的第一反应，判断，差在哪/好在哪，接着发什么）
Shot = Tuple[List[str], str, str, str, List[str]]
_SHOTS: List[Shot] = [
    (["对方: 我到站了", "我: 好 我在 B 口"], "往 B 口走就行", PLAIN, "", []),
    (["对方: 今天面试官问我为什么空窗半年", "对方: 我当场就卡住了", "我: 哦"], "我说了这么多就一个哦", BAD, "太敷衍了", ["空窗半年这题换我也卡", "后来你咋接的", "刚在想你当时得多慌"]),
    (["我: 你这头发跟鸡窝似的", "对方: 你才鸡窝！你全家鸡窝", "我: 咯咯哒"], "这人真欠揍哈哈", PLAIN, "", []),
    (["我: 片子拿了吧", "对方: 机器坏了 说下周再去", "对方: 我这半天假算白请了", "我: 拿到给我看看"], "我都说了没拿到啊", BAD, "没看她说啥", ["看岔了 下周还得请假啊", "那你今天去那儿干等了多久"]),
    (["对方: 我小时候最爱吃橘子味的硬糖", "（隔了 6 天）", "我: [照片] 一把橘子味硬糖", "我: 路过看到的 给你留着"], "随口一说他居然记得", GOOD, "她爱听", []),
    (["对方: 先去开会了 晚点说", "我: 嗯嗯"], "行 开会去了", PLAIN, "", []),
    (["对方: [照片] 手工毛毡小熊挂在帆布包上", "对方: 扎到三回手 总算完工", "我: 链接发下"], "我说了半天是自己做的呀", BAD, "没看她写的", ["才反应过来你自己扎的", "耳朵也是一点点戳出来的？", "三回 手还疼不"]),
    (["对方: 我妈今天又催婚", "对方: 烦死了", "我: 你先别回她 出来 我带你吹吹风"], "他知道我现在最想干嘛", GOOD, "接住她了", []),
    (["我: 周六几点", "对方: 两点行不", "我: 行"], "定了 两点", PLAIN, "", []),
    (["对方: 刚跟室友吵了一架", "我: 我跟你说我今天才惨", "我: 车被刮了"], "怎么又变成听他说了", BAD, "抢了她的话", ["车的事回头说 你俩为啥吵的", "你现在还跟她待一屋吗"]),
    (["对方: 你怎么才回", "我: 想我了？"], "臭美 懒得理你", PLAIN, "", []),
    (["对方: 我进去做样了 两小时后出来", "我: 行", "对方: 手机得放外面哦", "我: 喂", "我: 在吗 怎么又不理人"], "我明明提前说过了呀", BAD, "知道她忙还催", ["我看漏了 你出来再聊", "哦对 手机在外面"]),
    (["对方: 嗯 手都是冰的", "对方: 上回就差一分", "我: 紧张有用吗 该学的时候就得学"], "我这几个月白熬了？", BAD, "像在训人", ["我这话说重了 你天天背到半夜我知道", "要我陪你等会儿吗"]),
    (["对方: 这周累得像狗", "我: 辛苦啦"], "嗯 是挺累的", PLAIN, "", []),
    (["我: 试好了？", "对方: 嗯 红裙和黑裙挑一个呗", "我: 黑的吧 显得你腰没那么粗"], "我现在两件都不想穿了", BAD, "嫌她胖似的", ["说错话了 对不起", "我喜欢黑裙那个方领 很衬你"]),
    (["对方: 我画了一下午就画成这样", "对方: [照片] 一张水彩，猫的眼睛一大一小", "我: 大的那只眼睛是看到鱼了吧"], "哈哈他真的认真看了", GOOD, "看得很细", []),
    (["对方: 刚健完身 腿都是软的", "我: 那我来给你按按", "我: 哪都能按"], "说得我有点不自在", BAD, "太油了", ["这玩笑开过了", "快去拉伸 不然明天下不了楼"]),
    (["对方: 我鞠躬假发掉了", "对方: 笑死 你可别往群里说", "我: 我去群里问问谁录了"], "我真怕他发出去", BAD, "反着她来", ["不问不问 就咱俩知道", "你当时先捂头还是先捡"]),
]


def shots() -> List[Tuple[str, str]]:
    out = []
    for lines, feel, verdict, why, following in _SHOTS:
        answer = {"feel": feel, "verdict": verdict, "why": why, "next": following}
        out.append((question(lines), json.dumps(answer, ensure_ascii=False)))
    return out


def question(lines: Sequence[str]) -> str:
    """`lines`：「我: …」「对方: …」，最后连着的几句「我」就是要看的。"""
    mine: List[str] = []
    for line in reversed(lines):
        if not line.startswith("我: "):
            break
        mine.insert(0, line[3:])
    return "最近微信记录：\n" + "\n".join(lines) + "\n" + ASK.replace("{mine}", "\n".join(mine))


def system_prompt(relationship: str, facts: Sequence[str] = (), about_me: str = "") -> voice.Prompt:
    parts = [SYSTEM, REL.replace("{rel}", relationship)]
    if facts:
        parts.append("关于 TA 的事：" + "；".join(facts[:6]))
    if about_me:
        parts.append("关于用户自己：" + about_me)
    return voice.Prompt("\n".join(parts), shots())


def parse(raw: Any) -> Dict[str, Any]:
    """模型的回答 → 判断、差在哪、接着发什么。看不懂就当普通，不出声。"""
    if not isinstance(raw, dict):
        return {"verdict": PLAIN, "why": "", "feel": "", "next": []}
    verdict = str(raw.get("verdict") or "").strip()[:1]
    verdict = verdict if verdict in (GOOD, BAD) else PLAIN
    why = re.sub(r"^这句(?:话)?|[。，,.！!\s]+$", "", str(raw.get("why") or "").strip())
    lines = [str(x.get("text") if isinstance(x, dict) else x or "").strip() for x in raw.get("next") or [] if x]
    return {
        "verdict": verdict,
        "why": why[:10] if verdict != PLAIN else "",
        "feel": str(raw.get("feel") or "").strip()[:30],
        "next": [t for t in lines if t][:6] if verdict == BAD else [],  # 多留几句，后面还要拦掉不能用的
    }


def worth_reviewing(mine: Sequence[str]) -> bool:
    """只有文字才看得出好坏；全是图、表情、语音、通话的不看。"""
    return any(t.strip() and not re.match(r"^\[(?:图片|表情|表情包|动画表情|语音|视频|通话|拍了拍)", t.strip()) for t in mine)
