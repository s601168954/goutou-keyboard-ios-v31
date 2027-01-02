"""长期记忆：TA 随口说过的、以后用得上的事。

- 聊天停下来以后，后台挑一遍 TA 自己说过的话，抄原话当证据，对不上的不记；
- 聊天只留三十天，这些一直在；App 里能看，能一条条删；你删掉 TA，就一起删；
- 出句时只拿和眼前这句沾边的一两条。别的不塞：硬把旧事塞进回复里最像 AI。
"""

from __future__ import annotations

import datetime as _dt
import re
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server import rapport, voice
except ImportError:
    import rapport  # type: ignore[no-redef]
    import voice  # type: ignore[no-redef]

LEARN_EVERY = 2 * 3600.0  # 同一个人两小时内不重看
LEARN_AFTER = 6  # TA 又说了这么多句才值得再看一遍
KEEP = 80  # 一个人最多记这么多件
NEAR = 0.52  # 向量多近算沾边（真话和虚构聊天上量过：无关的大多在 0.45 以下）

_ASK = (
    "你帮用户记住对方说过的事，以后聊天用得上。只记对方自己说的、关于 TA 自己的："
    "喜欢什么讨厌什么、家人朋友宠物、在哪上班上学、作息、身体、怕什么、想去想吃想学的、重要的日子、以前的经历。\n"
    "过几天就没意义的不记（今天吃了什么、刚到家、好困）；别人的事不记；猜的不记；已经记过的不重复。\n"
    "每条 t 用 14 个字以内的大白话说清楚，q 抄 TA 的原话，一字不改。最多 6 条，没有就空着。\n"
    '只输出 JSON：{"know":[{"t":"养了只猫叫团子","q":"我家猫团子又把杯子推下去了"}]}'
)


def build_prompt(transcript: str, known: Sequence[str]) -> Tuple[str, str]:
    lines = ["已经记过的：" + "；".join(known[:30])] if known else []
    return _ASK, "\n".join([*lines, "聊天记录（「我」是用户）：\n" + transcript])


def clean(raw: Any, messages: Sequence[Dict[str, Any]], known: Sequence[str]) -> List[Dict[str, str]]:
    """原话真是 TA 说的才算；换个说法的老事不再记。"""
    out: List[Dict[str, str]] = []
    hers = "\n".join(str(m.get("text") or "") for m in messages if m.get("role") != "me")
    for it in (raw or {}).get("know") or [] if isinstance(raw, dict) else []:
        if not isinstance(it, dict):
            continue
        text = re.sub(r"\s+", " ", str(it.get("t") or "")).strip(" 。，；、")[:20]
        said = rapport.find_quote(str(it.get("q") or ""), messages, "other")
        if len(text) < 3 or said is None:
            continue
        letters = [c for c in voice._plain(text) if c not in voice._FUNCTION_CHARS]
        if letters and sum(c in hers for c in letters) / len(letters) < 0.5:
            continue  # 说的事聊天里没影
        if any(_same(text, k) for k in [*known, *(x["text"] for x in out)]):
            continue
        out.append({"text": text, "quote": str(said.get("text") or "")[:60], "said_at": str(said.get("created_at") or "")})
    return out[:6]


def _same(a: str, b: str) -> bool:
    x, y = ({c for c in voice._plain(t) if c not in voice._FUNCTION_CHARS} for t in (a, b))
    return bool(x and y) and len(x & y) >= 0.7 * min(len(x), len(y))


def _pairs(text: str) -> set:
    flat = voice._plain(text)
    return {flat[i : i + 2] for i in range(len(flat) - 1) if not set(flat[i : i + 2]) <= voice._FUNCTION_CHARS}


class Memory:
    """`llm(系统, 用户)` 在后台慢慢问；`embed` 没装就只看有没有说到同一个词。"""

    def __init__(self, store: Any, llm: Callable[[str, str], Optional[Dict[str, Any]]], embed: Optional[Callable[[Sequence[str]], Any]] = None) -> None:
        self.store, self.llm, self.embed = store, llm, embed

    def learn(self, name: str, now: Optional[float] = None) -> int:
        """看看 TA 又说了什么值得记的。返回新记了几件。"""
        now = time.time() if now is None else now
        last = float((self.store.get_meta("memory_read_v1") or {}).get(name) or 0.0)
        messages = self.store.list_recent_messages(name, limit=60)
        fresh = [m for m in messages if m.get("role") != "me" and rapport._ts(m.get("created_at")) > last]
        if now - last < LEARN_EVERY or len(fresh) < LEARN_AFTER:
            return 0
        known = [m["text"] for m in self.store.list_memories(name)]
        raw = self.llm(*build_prompt(rapport.dated_transcript(messages), known))
        if not isinstance(raw, dict):
            return 0  # 没问成，下次再来
        self.store.set_meta("memory_read_v1", {**(self.store.get_meta("memory_read_v1") or {}), name: now})
        found = [x for x in clean(raw, messages, known) if not self.store.is_dropped_memory(name, x["quote"])]
        for item in found:
            self.store.add_memory(name, item["text"], item["quote"], item["said_at"], keep=KEEP)
        return len(found)

    def recall(self, name: str, said: str, recent: str, many: int = 2) -> List[str]:
        """和眼前这句沾边的旧事，最沾边的在前。刚聊过的不算旧事。"""
        rows = [m for m in self.store.list_memories(name) if voice._plain(m["quote"]) not in voice._plain(recent)]
        if not rows or not said.strip():
            return []
        here, scores = _pairs(said), []
        vectors = None
        if self.embed is not None:
            vectors = self.embed([said, *(f"{m['text']} {m['quote']}" for m in rows)])
        for i, m in enumerate(rows):
            near = float(vectors[i + 1] @ vectors[0]) if vectors is not None else 0.0
            if here & _pairs(m["text"]):  # 说到了同一个词：团子、打雷、面试
                near = max(near, 0.6) + 0.05
            scores.append((near, m))
        scores.sort(key=lambda x: -x[0])
        return [m["text"] + (f"（{said_when(m['said_at'])}）" if said_when(m["said_at"]) else "") for near, m in scores[:many] if near >= NEAR]


def said_when(stamp: str) -> str:
    try:
        day = _dt.datetime.fromisoformat(stamp).astimezone().date()
    except ValueError:
        return ""
    gone = (_dt.date.today() - day).days
    return "" if gone <= 0 else f"{gone} 天前说的" if gone <= 30 else f"{day.month} 月说的"


def line(remembered: Sequence[str]) -> str:
    """加进系统提示词的一句。"""
    return "TA 以前跟你说过：" + "；".join(remembered) + "。跟这几句真沾边才提，提了 TA 会觉得被放在心上；不沾边就别硬塞。" if remembered else ""
