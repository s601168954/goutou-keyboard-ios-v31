"""你俩现在怎样：走到哪一步、下一步做什么、先别做什么。只用在追求和恋爱关系里。

- 信号在本地算（谁先开口、有没有连着追问、TA 回没回），不花模型；
- 走到哪一步、TA 提过哪些值得之后问一嘴的事，聊天停下来以后才在后台让模型看一遍，不拖慢出候选；
- 模型说的每件事都要在聊天记录里有依据，没依据的丢掉。
不做忽冷忽热、让人吃醋内疚这类主意；对方明确拒绝就到此为止。
"""

from __future__ import annotations

import datetime as _dt
import re
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server import voice
    from server.memory_notes import _is_grounded
except ImportError:
    import voice
    from memory_notes import _is_grounded

# 步骤：名字、这一步要做到的、怎么做、先别做
STEPS: Dict[int, Tuple[str, str, str, str]] = {
    1: ("破冰", "TA 愿意回你", "从 TA 的话和朋友圈里找话题", "别查户口，别急着约"),
    2: ("有趣", "跟你聊不累", "接梗、轻松逗 TA，攒你俩自己的梗", "别每句都问问题"),
    3: ("懂 TA", "觉得你跟别人不一样", "记住 TA 随口说的小事，过几天提起", "别讲道理，别急着表白"),
    4: ("见面", "从网上聊变成真人见", "顺着 TA 喜欢的事约，时间说具体", "TA 没空就先放放，别追着约"),
    5: ("确认", "把关系说清楚", "挑个见面聊得好的时候坦诚说", "别在微信上长篇表白"),
    6: ("在一起", "一直有新鲜劲", "接住 TA 分享的小事，答应的事记得做", "别拿以前的套路试探"),
}
TOGETHER = 6

_ASK_TAIL_RE = re.compile(r"[?？]\s*$|(?:吗|呢|没|不)[~～。.!！ ]*$|干嘛|咋|怎么|什么|啥|几点|哪|谁|多久|多少")
_GAP_SECONDS = 4 * 3600
OPEN_AGAIN_HOURS = 6.0  # 我说完 TA 没回，隔这么久再换个话头才不算追
REFRESH_MIN_MESSAGES = 4
REFRESH_STALE_SECONDS = 20 * 3600.0  # 隔了大半天，只多一句也重看，免得建议还停在昨天
REFRESH_PAUSE_SECONDS = 120.0
REFRESH_MIN_INTERVAL = 20 * 60.0


# 开场白不能替用户说已经做完的事（票买好了、到楼下了）
_CLAIMS_DONE_RE = re.compile(r"(?:买|订|约|定|弄|搞|做|发|寄|修|送|到|来|去|看|吃|考|写)(?:好|完|到|过)?了(?![吗没么])")
_VAGUE_HOOK_RE = re.compile(r"^(?:TA|她|他)?(?:上班|工作|吃饭|睡觉|周末|天气|最近|今天)(?:的事|的情况)?$")
_HOOK_TAIL_RE = re.compile(r"(?:的)?(?:检查)?(?:结果|情况|怎么样|如何|进展|的事)$")


def _content(text: str) -> set:
    return {c for c in re.sub(r"\W", "", str(text or "")) if c not in voice._FUNCTION_CHARS and not c.isdigit()}


def _same_thing(a: str, b: str) -> bool:
    """「想养猫但租房不让」和「她想养猫，但租房不让」是一件事。"""
    x, y = _content(a), _content(b)
    return bool(x and y) and len(x & y) >= 0.7 * min(len(x), len(y))


def _hook_ok(text: str, transcript: str, name: str) -> bool:
    core = _HOOK_TAIL_RE.sub("", text)
    return len(core) >= 2 and not _VAGUE_HOOK_RE.search(text) and _is_grounded(core, transcript, name)


def _ts(value: Any) -> float:
    try:
        d = _dt.datetime.fromisoformat(str(value))
        return (d if d.tzinfo else d.replace(tzinfo=_dt.timezone.utc)).timestamp()
    except (TypeError, ValueError):
        return 0.0


def signals(messages: Sequence[Dict[str, Any]], now: Optional[float] = None) -> Dict[str, int]:
    """从聊天记录里数出来的事实，按时间从旧到新传入。"""
    now = time.time() if now is None else now
    rows = [m for m in messages if str(m.get("text") or "").strip()]
    week = [m for m in rows if now - _ts(m.get("created_at")) <= 7 * 86400]
    quiet = (now - _ts(rows[-1].get("created_at"))) / 3600 if rows else 0.0
    out = {"total": len(rows), "quiet_hours": int(max(0.0, quiet)), "hers": 0, "mine": 0, "she_started": 0, "i_started": 0, "my_ask_streak": 0, "unanswered": 0, "she_short": 0}
    prev = 0.0
    for m in week:
        at, me = _ts(m.get("created_at")), m.get("role") == "me"
        out["mine" if me else "hers"] += 1
        if at - prev > _GAP_SECONDS:
            out["i_started" if me else "she_started"] += 1
        prev = at
    for m in reversed(rows):
        if m.get("role") != "me":
            break
        out["unanswered"] += 1
    for m in reversed(rows):
        if m.get("role") == "me":
            if not _ASK_TAIL_RE.search(str(m["text"])):
                break
            out["my_ask_streak"] += 1
    for m in reversed([m for m in rows if m.get("role") != "me"]):
        if len(re.sub(r"\W", "", str(m["text"]))) > 3:
            break
        out["she_short"] += 1
    return out


def hint(sig: Dict[str, int]) -> str:
    """眼下最该注意的一件事，压过长期建议。没有就返回空。"""
    if sig["unanswered"] >= 2:
        return f"你连发了 {sig['unanswered']} 条 TA 还没回，先等等"
    if sig["she_short"] >= 3:
        return "TA 这几句都很短，先缓一缓，别追问"
    if sig["my_ask_streak"] >= 3:
        return f"你连着问了 {sig['my_ask_streak']} 个问题，换成说点自己的"
    return ""


def evidence(sig: Dict[str, int]) -> str:
    if sig["she_started"] >= 2:
        return f"这周 TA 主动找过你 {sig['she_started']} 次"
    if sig["hers"] and sig["mine"] and sig["i_started"] and not sig["she_started"]:
        return "这周都是你先开口"
    return ""


def build_prompt(name: str, transcript: str, facts: Sequence[str], sig: Dict[str, int], previous: Optional[Dict[str, Any]], together: bool, today: _dt.date) -> Tuple[str, str]:
    steps = "；".join(f"{n} {s[0]}（{s[1]}）" for n, s in STEPS.items() if n != TOGETHER)
    system = (
        "你是他的朋友，帮他看看跟对方聊到哪一步了。只说聊天记录里真有的，不猜、不夸、不安慰。\n"
        + (
            "他俩已经在一起了，step 固定写 6，重点看最近热不热、有没有答应了还没做的事。\n"
            if together
            else f"一共五步：{steps}。一步一步来，证据不够就停在前一步；对方冷下来就退一步。\n"
        )
        + "对方明确拒绝继续联系时 stop 写 true，其他时候 false。\n"
        "不许出这类主意：忽冷忽热、故意不回、让对方吃醋或内疚、试探底线、撒谎。\n"
        "都用大白话，越短越好：\n"
        "why 依据，15 字内；next 下一步具体做什么，要用上对方提过的事，20 字内；avoid 现在先别做什么，12 字内；\n"
        "openers 他想主动找对方时可以直接发的 3 句，各问一件对方提过的事，像随手打的，8 字内；别编他自己的近况；\n"
        "hooks 对方提过、值得之后问一嘴的事（考试、面试、出门、生病、想去想吃的），最多 4 件，due 写该问的日子，没有日子写空；\n"
        "jokes 你俩之间才懂的梗，最多 3 个，没有就空着。\n"
        '只输出 JSON：{"step":1,"why":"","next":"","avoid":"","openers":["","",""],"stop":false,"hooks":[{"text":"","due":""}],"jokes":[]}'
    )
    week = "一二三四五六日"[today.weekday()]
    lines = [f"今天 {today.isoformat()}（周{week}）", f"对方：{name}"]
    if facts:
        lines.append("已经知道的：" + "；".join(facts[:8]))
    lines.append(f"这周：对方先开口 {sig['she_started']} 次，他先开口 {sig['i_started']} 次")
    if previous and previous.get("step"):
        lines.append(f"上次判断：第 {previous['step']} 步")
    lines.append("聊天记录（我 = 他）：\n" + transcript)
    return system, "\n".join(lines)


def clean(raw: Any, transcript: str, name: str, previous: Optional[Dict[str, Any]], together: bool, today: _dt.date) -> Optional[Dict[str, Any]]:
    """只留有依据、说得像人话的。步子一次最多动一格。"""
    if not isinstance(raw, dict):
        return None
    try:
        step = int(raw.get("step") or 0)
    except (TypeError, ValueError):
        return None
    if together:
        step = TOGETHER
    else:
        before = int((previous or {}).get("step") or 0)
        step = max(1, min(5, step))
        if 1 <= before <= 5:
            step = max(before - 1, min(before + 1, step))

    def short(key: str, limit: int) -> str:
        return re.sub(r"\s+", " ", str(raw.get(key) or "")).strip(" 。，；")[:limit]

    hooks: List[Dict[str, str]] = []
    for h in raw.get("hooks") if isinstance(raw.get("hooks"), list) else []:
        text = str((h or {}).get("text") or "").strip(" 。，；")[:24] if isinstance(h, dict) else ""
        if not _hook_ok(text, transcript, name) or any(_same_thing(x["text"], text) for x in hooks):
            continue
        due = ""
        try:
            day = _dt.date.fromisoformat(str(h.get("due") or "").strip())
            if (today - day).days > 3:
                continue  # 早就过去了，再问就怪了
            due = day.isoformat()
        except ValueError:
            pass
        hooks.append({"text": text, "due": due})
    jokes: List[str] = []
    for x in raw.get("jokes") if isinstance(raw.get("jokes"), list) else []:
        joke = str(x or "").strip(" 。，；")[:12]
        if len(joke) >= 2 and _is_grounded(joke, transcript, name) and not any(_same_thing(joke, j) for j in jokes):
            jokes.append(joke)
    # 开场白只能问 TA 的事：说自己近况的（猫刚踩我键盘、票买好了）都是替用户编的
    openers: List[str] = []
    for x in raw.get("openers") if isinstance(raw.get("openers"), list) else []:
        line = voice.polish(str(x or "").strip()[:20])
        made_up = _CLAIMS_DONE_RE.search(line) or "刚" in line or not voice._has("question", line)
        if line and not made_up and voice.smell(line)[0] < voice.TOO_AI and not any(_same_thing(line, o) for o in openers):
            openers.append(line)
    return {
        "step": step,
        "why": short("why", 24),
        "next": short("next", 30),
        "avoid": short("avoid", 20),
        "openers": openers[:3],
        "stop": raw.get("stop") is True,
        "hooks": hooks[:4],
        "jokes": jokes[:3],
    }


def _asked_since(text: str, mine_after: Sequence[str]) -> bool:
    chars = _content(text)
    return any(len(chars & set(m)) >= min(2, max(1, len(chars))) for m in mine_after)


def things_to_bring_up(plan: Optional[Dict[str, Any]], messages: Sequence[Dict[str, Any]], today: Optional[_dt.date] = None) -> List[str]:
    """现在提起正合适的事：到日子了、而且你还没问过。"""
    if not plan:
        return []
    today = today or _dt.date.today()
    since = _ts(plan.get("at"))
    mine = [str(m.get("text") or "") for m in messages if m.get("role") == "me" and _ts(m.get("created_at")) > since]
    out: List[str] = []
    for h in plan.get("hooks") or []:
        if _asked_since(h["text"], mine):
            continue
        if not h.get("due"):
            out.append(f"提过{h['text']}")
            continue
        days = (today - _dt.date.fromisoformat(h["due"])).days
        if 0 <= days <= 3:
            out.append(f"{h['text']}（{'就是今天' if days == 0 else f'{days} 天前'}，你还没问过结果）")
    return out


def card(plan: Optional[Dict[str, Any]], sig: Dict[str, int], messages: Sequence[Dict[str, Any]], together: bool) -> Dict[str, Any]:
    """给手机看的三行：现在、下一步、先别做。没让模型看过时，用这一步的通用做法。"""
    if plan and plan.get("stop"):
        return {"step": 0, "name": "到此为止", "now": "对方说得很清楚了", "next": "不再主动联系", "avoid": "别解释，别挽留", "opener": "", "openers": []}
    step = TOGETHER if together else int((plan or {}).get("step") or 1)
    name, goal, how, dont = STEPS[step]
    warn = hint(sig)
    openers: List[str] = []
    # 刚说完 TA 还没回，就别再递话头；隔了大半天换个话题可以
    if plan and (not sig["unanswered"] or (sig["unanswered"] == 1 and sig["quiet_hours"] >= OPEN_AGAIN_HOURS)):
        since = _ts(plan.get("at"))
        later = [str(m.get("text") or "") for m in messages if _ts(m.get("created_at")) > since]
        openers = [o for o in plan.get("openers") or [] if not _asked_since(o, later)]  # 之后聊过的就不再提
    return {
        "step": step,
        "name": name,
        "now": (plan or {}).get("why") or evidence(sig) or goal,
        "next": (plan or {}).get("next") or how,
        "avoid": warn or (plan or {}).get("avoid") or dont,
        "opener": openers[0] if openers else "",
        "openers": openers,
    }


class RapportKeeper:
    """聊天停下来以后，后台重新看一遍走到哪了。同一时间只看一个人，同一个人 20 分钟内不重看。"""

    def __init__(self, store: Any, llm: Callable[[str, str], Optional[Dict[str, Any]]], is_romantic: Callable[[str], Tuple[bool, bool, List[str]]]) -> None:
        self.store = store
        self.llm = llm
        self.is_romantic = is_romantic  # 名字 → (是不是追求/恋爱关系, 是不是已经在一起, 已知的事)
        self._lock = threading.Lock()
        self._dirty: Dict[str, float] = {}
        self._last_try: Dict[str, float] = {}
        self._busy = False

    def touch(self, name: str, now: Optional[float] = None) -> None:
        with self._lock:
            self._dirty[name] = time.time() if now is None else now

    def tick(self, now: Optional[float] = None, sync: bool = False) -> Optional[str]:
        """随时可以调；该看谁就看谁，没有就立刻返回。"""
        now = time.time() if now is None else now
        with self._lock:
            if self._busy:
                return None
            ready = [
                n for n, at in self._dirty.items()
                if now - at >= REFRESH_PAUSE_SECONDS and now - self._last_try.get(n, 0.0) >= REFRESH_MIN_INTERVAL
            ]
            if not ready:
                return None
            name = ready[0]
            self._dirty.pop(name, None)
            self._last_try[name] = now
            self._busy = True
        if sync:
            self._run(name)
        else:
            threading.Thread(target=self._run, args=(name,), name="goutou-rapport", daemon=True).start()
        return name

    def _run(self, name: str) -> None:
        try:
            self.refresh(name)
        except Exception:
            pass
        finally:
            with self._lock:
                self._busy = False

    def refresh(self, name: str, today: Optional[_dt.date] = None) -> Optional[Dict[str, Any]]:
        romantic, together, facts = self.is_romantic(name)
        if not romantic:
            return None
        messages = self.store.list_recent_messages(name, limit=60)
        previous = self.store.get_rapport(name)
        since = _ts((previous or {}).get("at"))
        fresh = sum(_ts(m.get("created_at")) > since for m in messages)
        stale = previous is not None and time.time() - since >= REFRESH_STALE_SECONDS
        if fresh < (1 if stale else REFRESH_MIN_MESSAGES):
            return None
        try:
            from server.reply_engine import render_context
        except ImportError:
            from reply_engine import render_context
        transcript = render_context(messages[-40:])
        day = today or _dt.date.today()
        system, user = build_prompt(name, transcript, facts, signals(messages), previous, together, day)
        plan = clean(self.llm(system, user), transcript + "\n" + "\n".join(facts), name, previous, together, day)
        if plan is None:
            return None
        # 还没到日子的事，这次没提也接着记；别的以这次看到的为准
        for h in (previous or {}).get("hooks") or []:
            if h.get("due", "") >= day.isoformat() and not any(_same_thing(h["text"], x["text"]) for x in plan["hooks"]):
                plan["hooks"].append(h)
        for j in (previous or {}).get("jokes") or []:
            if len(plan["jokes"]) < 4 and not any(_same_thing(j, x) for x in plan["jokes"]):
                plan["jokes"].append(j)
        plan["at"] = _dt.datetime.now(_dt.timezone.utc).isoformat()
        self.store.save_rapport(name, plan)
        return plan
