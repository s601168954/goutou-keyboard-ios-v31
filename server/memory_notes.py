"""把用户随口说的一段话拆成几条记忆。只整理用户说过的，不替他补充。"""

from __future__ import annotations

import datetime as _dt
import re
from typing import Any, Callable, Dict, List, Optional, Tuple

CATEGORIES = ("事实", "偏好", "关系", "沟通", "事件", "近况", "其他")
MAX_TEXT = 600
MAX_ITEMS = 8
_WEEK = "一二三四五六日"
# 换算日期时模型必然会新写出来的字，不算编造
_DATE_RE = re.compile(r"\d{4}\s*[年/-]\s*\d{1,2}\s*[月/-]\s*\d{1,2}\s*[日号]?|\d{1,2}\s*月\s*\d{1,2}\s*[日号]?|(?:星期|周)[一二三四五六日天]")
_FILLER = set("的了是在有和与跟他她它这那个人我你不要会用户对方自己")


def build_prompt(text: str, person: str, today: _dt.date) -> Tuple[str, str]:
    week = [today + _dt.timedelta(days=i - today.weekday()) for i in range(14)]
    calendar = "；".join(
        f"{'这' if i < 7 else '下'}周{_WEEK[i % 7]}={d.isoformat()}" for i, d in enumerate(week)
    )
    system = (
        "你负责整理记忆。把用户说的一段话拆成几条，一条只说一件事，用词尽量照原话，10~30 字。\n"
        "只写用户说过的，不推测、不补充、不评价。口头禅和废话不记。\n"
        "相对日期换成具体日期（只写月日）。\n"
        f"about：说的是对方或两人关系写 them，说的是用户自己写 me。\n"
        f"category 只能是：{'、'.join(CATEGORIES)}。吃喝玩乐的喜好和忌口归「偏好」，别做什么、怎么跟 TA 说话归「沟通」。同一件事别拆成两条。\n"
        "expires：会过去的事写失效日期 YYYY-MM-DD（有日期的事写那天的后一天；「最近、这阵子」写 30 天后）；"
        "长期有效的写空字符串。每年都有的日子（生日、纪念日）是长期的。\n"
        '只输出 JSON：{"items":[{"content":"","about":"them","category":"","expires":""}]}'
    )
    user = f"今天 {today.isoformat()}（周{_WEEK[today.weekday()]}）。{calendar}\n对方：{person or '（没说名字）'}\n用户说：{text}"
    return system, user


def _is_grounded(content: str, source: str, person: str) -> bool:
    """内容里至少六成的实义字要在原话里出现过。"""
    body = _DATE_RE.sub("", content).replace(person, "") if person else _DATE_RE.sub("", content)
    chars = [c for c in body if c.isalnum() and c not in _FILLER]
    if not chars:
        return bool(_DATE_RE.search(content))
    return sum(c in source for c in chars) / len(chars) >= 0.6


def clean_items(raw: Any, source: str, person: str, today: _dt.date) -> List[Dict[str, str]]:
    out: List[Dict[str, str]] = []
    seen = set()
    for it in raw if isinstance(raw, list) else []:
        if not isinstance(it, dict):
            continue
        content = re.sub(r"\s+", " ", str(it.get("content") or "")).strip(" ，。；")[:48]
        if len(content) < 2 or content in seen or not _is_grounded(content, source, person):
            continue
        expires = ""
        try:
            day = _dt.date.fromisoformat(str(it.get("expires") or "").strip())
            if day <= today:
                continue  # 已经过去的事，记了也没用
            expires = day.isoformat()
        except ValueError:
            pass
        category = str(it.get("category") or "").strip()
        seen.add(content)
        out.append(
            {
                "content": content,
                "about": "me" if str(it.get("about") or "").strip().lower() == "me" else "them",
                "category": category if category in CATEGORIES else "事实",
                "expires": expires,
            }
        )
    return out[:MAX_ITEMS]


def parse_notes(
    text: str,
    person: str,
    llm: Optional[Callable[[str, str], Tuple[Optional[Dict[str, Any]], str, str]]],
    today: Optional[_dt.date] = None,
) -> Dict[str, Any]:
    source = str(text or "").strip()[:MAX_TEXT]
    who = str(person or "").strip()[:24]
    if len(source) < 2:
        return {"ok": False, "error": "没写内容"}
    if llm is None:
        return {"ok": False, "error": "没配模型"}
    day = today or _dt.date.today()
    data, _code, reason = llm(*build_prompt(source, who, day))
    if not isinstance(data, dict):
        return {"ok": False, "error": reason or "没整理出来"}
    items = clean_items(data.get("items"), source, who, day)
    return {"ok": True, "items": items} if items else {"ok": False, "error": "没整理出来"}
