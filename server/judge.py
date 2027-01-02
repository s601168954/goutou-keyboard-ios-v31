"""挑句子：换到 TA 的位置，把写好的十几句看一遍，想不想回、接没接住各打一分，好的排前面。

模型一口气写十几句，里面总有一两句特别好（平均最好的那句 4.9 分，随便拿一句 3.5 分），难的是挑出来。
2027-01-02 盲评 48 段（GPT-6.3 和 Gemini 当裁判，没参与调的题）：写四遍再这样挑，头一句「接得下去」3.71→4.10，
会聊死的 17%→8%，像不像真人没掉。不让它长考、投三票取平均，和长考一票一样准，但只要 3 秒、便宜一半；再多投没用。
试过不行的：给它看打过分的例子、换 V4 Pro 来挑、按规则加分。
"""

from __future__ import annotations

import datetime as _dt
from typing import Any, Dict, List, Optional, Sequence, Tuple

RULES = """# 你就是 B：逐句打三个分

每段是一个微信私聊，A 是用户本人，B 是对方。先揣摩 B 是什么人、此刻心里想要什么反应，再读聊天，然后**把自己当成 B**，逐句看「A 可能回的话」。

每句打三个分，都是 1~5 的整数：

- **c 接得下去**：你（B）收到这句，想不想回、有没有话回。
  5 = 一看就想回，而且马上知道回什么；4 = 会回，有话说；3 = 能回，但得自己另找话；2 = 多半只回个「哈哈」「嗯」，这话题就断了；1 = 没法接，或者不想理。
  B 本来就要睡了、在忙、不想聊的时候，短短收住、不纠缠才是 5。
- **h 像真人**：当成朋友手机里的聊天截图看。5 = 就是真人随手打的；4 = 大概率真人；3 = 看不出来；2 = 有 AI 味、文案味、客服味；1 = 一眼假。平平淡淡但真人就会这么回的照样 5；工整、抖机灵、像采访提纲的往下扣。
- **f 接得准**：有没有接住你真正说的（图里的内容、连着发的几条里最要紧的那条）。5 = 正中；3 = 沾点边；1 = 答非所问、没看懂图、编了没有的事、冒犯。B 在问 A 自己的事时，几种不同的实情都可以给高分，不算编事。

严一点，好坏拉开；别因为是问句就给高分，问得像查户口、问得没意思照样低。

只输出 JSON：{"want":"B 这会儿想要什么","s":[[c,h,f],…]}，s 按句子编号顺序，个数要和句子数一样。"""


def question(relationship: str, facts: Sequence[str], recent: Sequence[Dict[str, Any]], texts: Sequence[str]) -> str:
    talk: List[str] = []
    before: Optional[_dt.datetime] = None
    for m in recent[-14:]:
        try:
            at = _dt.datetime.fromisoformat(str(m.get("created_at") or ""))
            if before and (at - before).total_seconds() >= 20 * 3600:
                talk.append(f"（隔了 {max(1, round((at - before).total_seconds() / 86400))} 天）")
            before = at
        except (ValueError, TypeError):
            pass
        talk.append(("A: " if m.get("role") == "me" else "B: ") + str(m.get("text") or ""))
    known = "A 早就知道的：" + "；".join(facts[:3]) + "\n" if facts else ""
    lines = "\n".join(f"{i}. {t.replace('||', ' ⏎ ')}" for i, t in enumerate(texts, 1))
    return f"关系：{relationship}\n{known}聊天：\n" + "\n".join(talk) + f"\n\nA 可能回的话：\n{lines}"


def read(raw: Any, many: int) -> Optional[List[float]]:
    """每句一个总分；个数对不上、不是数的，整张作废。"""
    rows = raw.get("s") if isinstance(raw, dict) else None
    try:
        marks: List[Tuple[float, ...]] = [tuple(min(5.0, max(1.0, float(v))) for v in row) for row in rows or []]
        return [c + f + 0.5 * h for c, h, f in marks] if len(marks) == many else None
    except (TypeError, ValueError):
        return None
