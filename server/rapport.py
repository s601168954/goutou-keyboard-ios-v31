"""你俩现在怎样：TA 是你的谁、走到哪一步、凭什么这么说、离下一步差什么。全自动，不用你选。

- 聊天停下来以后，后台让模型看一遍，抄出能说明关系的原话；
- 原话必须真在聊天里、而且是那个人说的，对不上就不算；走到哪一步由原话撑着，撑不住就往回收；
- 「有意思」以上只认 TA 的原话。同事、客户、家人、哥们嘴再甜也不算，宁可慢一步，不误撩；
- TA 明确拒绝就到此为止；TA 有对象就只当朋友；
- 你在键盘里手动改过关系，就以你改的为准。
不做忽冷忽热、让人吃醋内疚这类主意。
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

# 步骤：名字、到下一步还差什么、这一步怎么做、先别做
STEPS: Dict[int, Tuple[str, str, str, str]] = {
    1: ("刚认识", "TA 也来找你、问你的事", "从 TA 说的话里找话题，也说点自己的", "别查户口，别急着约"),
    2: ("聊得来", "TA 愿意跟你说点心里话", "接 TA 的梗，也说点自己的糗事", "别每句都问问题"),
    3: ("走近了", "TA 有超出朋友的表示", "TA 随口说的小事记住，过两天提起", "别讲道理，别急着表白"),
    4: ("有意思", "单独见一面", "顺着 TA 喜欢的事约，时间说具体", "TA 没空就先放放，别追着约"),
    5: ("就差说开", "当面把话说开", "挑个见面聊得好的时候说", "别在微信上长篇表白"),
    6: ("在一起", "", "接住 TA 分享的小事，答应的事记得做", "别拿以前的套路试探"),
}
FOND, TOGETHER = 4, 6

# 模型判断的「是谁」→ 出候选时用的关系名
WHO: Dict[str, str] = {"新认识": "刚认识", "朋友": "朋友", "恋人": "恋爱", "家人": "家人", "工作": "同事", "生意": "客户"}
PRIVATE = ("新认识", "朋友")  # 只有这两种可能往「有意思」走

# 表现：该是谁说的、给用户看的说法。排在前面的更能说明问题
SIGNS: Dict[str, Tuple[str, str]] = {
    "当哥们": ("other", "TA 拿你当哥们"),
    "好感": ("other", "TA 对你有意思"),
    "见过": ("", "你俩单独见过面"),
    "约他": ("other", "TA 主动约过你"),
    "心事": ("other", "TA 跟你说过心里话"),
    "惦记": ("other", "TA 会惦记你"),
    "玩笑": ("other", "TA 跟你开得起玩笑"),
    "反问": ("other", "TA 会反过来问你"),
    "分享": ("other", "TA 会跟你说日常"),
    "他有意": ("me", ""),
    "在一起": ("", ""),
    "有对象": ("other", ""),
    "拒绝": ("other", ""),
    "敷衍": ("other", ""),
}
_WARM = ("反问", "分享", "玩笑", "约他")
_CLOSE = ("心事", "惦记")
# 说得明明白白才算拒绝；「没空」是敷衍，「你这么好一哥们」是没往那边想
_REFUSE_RE = re.compile(
    r"没(?:有)?.{0,6}感觉|(?:做|当|是).{0,4}朋友|不(?:太)?合适|不(?:太)?想.{0,6}(?:谈|恋爱|发展|开始)|不(?:太)?喜欢你|没(?:往|想).{0,6}(?:那|这|方面|过)"
    r"|别(?:再)?.{0,3}(?:追|喜欢|等)我|对不起|抱歉|好人"
)
_BUDDY_RE = re.compile(r"哥们|兄弟|姐妹|闺蜜|介绍给|给你介绍|红娘")
_BREAK_UP_RE = re.compile(r"分手|离婚|到此为止")  # 在一起的人吵架说「别烦我」是气话，说这几个字才当真
_CUT_OFF_RE = re.compile(r"(?:别|不要|不用|不想|不会|没必要).{0,4}(?:联系|找我|发|聊|打扰|烦)|删(?:了|掉|除)|拉黑|到此为止")

# 还没看过聊天时，先从备注名猜个大概
_NAME_HINTS = (
    ("恋人", re.compile(r"^(?:我?(?:老婆|老公|媳妇|对象|女朋友|男朋友)|亲爱的)")),
    ("家人", re.compile(r"^(?:我?(?:老?[爸妈]|[爸妈]{2}|爷爷|奶奶|姥姥|姥爷|外公|外婆|[大二三小]?(?:姨|姑|舅|叔|伯)[妈父]?)|[表堂][哥姐弟妹].{0,2})$")),
    ("生意", re.compile(r"客户|甲方|房东|中介|快递|外卖|师傅|客服|销售|顾问|供应商|装修|4S|驾校")),
    ("工作", re.compile(r"(?:总|经理|主任|主管|老板|领导|总监|组长|同事|HR|人事)(?:$|[ \-—(（])")),
)
_ADDED_RE = re.compile(r"通过了你的(?:朋友验证|好友)|已添加.{0,20}(?:可以)?开始聊天|以上是打招呼的内容")

_ASK_TAIL_RE = re.compile(r"[?？]\s*$|(?:吗|呢|没|不)[~～。.!！ ]*$|干嘛|咋|怎么|什么|啥|几点|哪|谁|多久|多少")
_GAP_SECONDS = 4 * 3600
OPEN_AGAIN_HOURS = 6.0  # 我说完 TA 没回，隔这么久再换个话头才不算追
FIRST_MIN_MESSAGES = 4
REFRESH_MIN_MESSAGES = 4
REFRESH_STALE_SECONDS = 20 * 3600.0  # 隔了大半天，只多一句也重看，免得建议还停在昨天
FIRST_PAUSE_SECONDS = 45.0  # 新认识的人，头一次看得快一点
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


def _day(value: Any) -> Optional[_dt.date]:
    at = _ts(value)
    return _dt.datetime.fromtimestamp(at).date() if at else None


def _iso_date(value: Any) -> Optional[_dt.date]:
    try:
        return _dt.date.fromisoformat(str(value or ""))
    except ValueError:
        return None


# ---------------------------------------------------------------- 本地数得出来的事实


def signals(messages: Sequence[Dict[str, Any]], now: Optional[float] = None) -> Dict[str, int]:
    """从聊天记录里数出来的事实，按时间从旧到新传入。"""
    now = time.time() if now is None else now
    rows = [m for m in messages if str(m.get("text") or "").strip()]
    week = [m for m in rows if now - _ts(m.get("created_at")) <= 7 * 86400]
    quiet = (now - _ts(rows[-1].get("created_at"))) / 3600 if rows else 0.0
    out = {"total": len(rows), "quiet_hours": int(max(0.0, quiet)), "hers": 0, "mine": 0, "she_started": 0, "i_started": 0, "my_ask_streak": 0, "unanswered": 0, "she_short": 0}
    out["days"] = len({_day(m.get("created_at")) for m in rows if _ts(m.get("created_at"))})
    prev, asked = 0.0, {True: False, False: False}  # asked：这个人问的话，对方还没接
    for m in week:
        at, me = _ts(m.get("created_at")), m.get("role") == "me"
        out["mine" if me else "hers"] += 1
        # 隔了半天才回你的问题，是回话，不算主动找你
        if at - prev > _GAP_SECONDS and not asked[not me]:
            out["i_started" if me else "she_started"] += 1
        asked[not me] = False
        asked[me] = asked[me] or bool(_ASK_TAIL_RE.search(str(m["text"])))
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
        return f"TA 这周主动找过你 {sig['she_started']} 次"
    if sig["hers"] and sig["mine"] and sig["i_started"] >= 2 and not sig["she_started"]:
        return "这周都是你先开口"
    return ""


def who_by_name(name: str) -> str:
    clean = re.sub(r"[^\w\u4e00-\u9fff]", "", str(name or ""))
    return next((who for who, rule in _NAME_HINTS if rule.search(clean)), "")


def added_on(messages: Sequence[Dict[str, Any]]) -> Optional[_dt.date]:
    """聊天里还留着「我通过了你的朋友验证请求」，就知道哪天加的。"""
    return next((_day(m.get("created_at")) for m in messages if _ADDED_RE.search(str(m.get("text") or ""))), None)


# ---------------------------------------------------------------- 让模型看一遍


def dated_transcript(messages: Sequence[Dict[str, Any]]) -> str:
    """按天分开写，模型才看得出谁隔几天又来找谁。"""
    lines: List[str] = []
    day: Optional[_dt.date] = None
    prev = 0.0
    for m in messages:
        text = str(m.get("text") or "").strip()
        if not text or _ADDED_RE.search(text):
            continue
        at, today = _ts(m.get("created_at")), _day(m.get("created_at"))
        if today and today != day:
            lines.append(f"【{today.month}月{today.day}日】")
        elif at - prev >= _GAP_SECONDS:
            lines.append("（隔了几个小时）")
        day, prev = today or day, at or prev
        lines.append(f"{'我' if m.get('role') == 'me' else '对方'}: {text}")
    return "\n".join(lines)


_READ = (
    "你帮用户看看，他和对方是什么关系、走到哪一步了。聊天里的「我」就是他。只看聊天里真有的，不猜，也别往好处想。\n"
    "who 对方是谁，选一个：新认识（私人来往、不是老熟人、还没在一起，相亲和交友软件认识的也算）、朋友（老朋友、同学、哥们、亲戚邻居）、"
    "恋人（已经在一起，包括夫妻）、家人（父母、兄弟姐妹、孩子）、工作（同事、上级、下属）、生意（客户、商家、中介、房东）。\n"
    "step 走到哪：0 不适用（朋友、家人、工作、生意，没有超出的意思）；1 刚认识（还在客套，或者对方一直很淡）；2 聊得来（有来有回，对方也会找话、反问、开玩笑）；"
    "3 走近了（对方会说心里话、会惦记他）；4 有意思（对方有看得出来的好感）；5 就差说开（单独见过面而且两边都有意思，或者有人表白了、对方没拒绝）；6 在一起。"
    "对方冷下来就往回退。\n"
    "signs 抄原话当证据，一字不改，每种最多 2 句，没有就不写：\n"
    "反问、分享、玩笑、惦记、心事、约他——都是对方说的；"
    "好感——对方超出朋友的表示：想他、吃醋、打听他单不单身、叫得亲、说喜欢、想单独见他。感谢、客套、哥们和家人的玩笑不算；"
    "他有意——他自己说的：夸好看、说想、约单独见、表白；"
    "见过——看得出两个人单独见过面；在一起——看得出已经是男女朋友或夫妻；"
    "有对象——对方说起自己的男朋友、女朋友、老公、老婆，而且不是他；拒绝——对方说不想发展、只做朋友或别再联系；敷衍——对方爱答不理。\n"
    "下面几样用大白话，越短越好：\n"
    "next 下一步具体做什么，用上对方提过的事，20 字内；avoid 现在先别做什么，12 字内；\n"
    "openers 聊完过了大半天，他想主动找对方，可以直接发的第一句，最多 3 句，8 字内，像随手打的。只写真有下文的：对方那件事该有结果了（脚好点没、面试咋样）、"
    "约好的事要定一下（周日几点走）。已经说清楚的、没人在意的小事别拿来硬找话，没有就空着；别编他自己的近况；\n"
    "hooks 对方提过、值得之后问一嘴的事（考试、面试、出门、生病、想去想吃的），最多 4 件，due 写该问的日子，没有日子写空；\n"
    "不许出这类主意：忽冷忽热、故意不回、让对方吃醋或内疚、试探底线、撒谎。\n"
    '只输出 JSON：{"who":"","step":1,"signs":[{"k":"反问","q":"原话"}],"next":"","avoid":"","openers":["","",""],"hooks":[{"text":"","due":""}]}'
)


def build_prompt(name: str, transcript: str, facts: Sequence[str], sig: Dict[str, int], previous: Optional[Dict[str, Any]], fixed: str, today: _dt.date) -> Tuple[str, str]:
    week = "一二三四五六日"[today.weekday()]
    lines = [f"今天 {today.isoformat()}（周{week}）", f"对方的备注名：{name}"]
    if fixed:
        lines.append(f"用户自己说过：对方是他的「{fixed}」，以这个为准。")
    if facts:
        lines.append("已经知道的：" + "；".join(facts[:8]))
    known = [f"{k}「{rows[-1]['q']}」" for k, rows in ((previous or {}).get("signs") or {}).items() if rows]
    if known:
        lines.append("以前见过的：" + "；".join(known[:10]))
    lines.append(f"这周：对方先开口 {sig['she_started']} 次，他先开口 {sig['i_started']} 次")
    lines.append("聊天记录：\n" + transcript)
    return _READ, "\n".join(lines)


def _flat(text: str) -> str:
    return re.sub(r"\W", "", str(text or "")).lower()


def find_quote(quote: str, messages: Sequence[Dict[str, Any]], role: str) -> Optional[Dict[str, Any]]:
    """这句话真有人说过吗？返回那条消息。"""
    want = _flat(quote)
    if len(want) < 2:
        return None
    for m in reversed(list(messages)):
        if role and ("me" if m.get("role") == "me" else "other") != role:
            continue
        said = _flat(m.get("text"))
        if want in said or (len(said) >= 4 and said in want):
            return m
    return None


def read_signs(raw: Any, messages: Sequence[Dict[str, Any]], previous: Optional[Dict[str, Any]]) -> Dict[str, List[Dict[str, str]]]:
    """模型抄来的原话逐句核对；以前见过的接着留。每种留最近 3 句。"""
    out: Dict[str, List[Dict[str, str]]] = {k: list(rows) for k, rows in ((previous or {}).get("signs") or {}).items() if k in SIGNS}
    for item in raw if isinstance(raw, list) else []:
        if not isinstance(item, dict) or item.get("k") not in SIGNS:
            continue
        kind = item["k"]
        hit = find_quote(item.get("q"), messages, SIGNS[kind][0])
        if hit is None:
            continue
        if kind == "拒绝" and not any(rule.search(str(item["q"])) for rule in (_REFUSE_RE, _CUT_OFF_RE, _BREAK_UP_RE)):
            kind = "当哥们" if _BUDDY_RE.search(str(item["q"])) else "敷衍"
        text, on = str(hit.get("text") or "").strip()[:40], (_day(hit.get("created_at")) or _dt.date.today()).isoformat()
        rows = [r for r in out.get(kind, []) if r["q"] != text]
        out[kind] = sorted([*rows, {"q": text, "on": on}], key=lambda r: r["on"])[-3:]
    return out


def judge(who: str, step: int, signs: Dict[str, List[Dict[str, str]]], sig: Dict[str, int]) -> Dict[str, Any]:
    """原话撑得住哪一步就是哪一步。"""
    last = lambda kind: (signs.get(kind) or [{"on": ""}])[-1]["on"]
    fond, met, together = bool(signs.get("好感")), bool(signs.get("见过")), bool(signs.get("在一起"))
    warm = sum(bool(signs.get(k)) for k in _WARM) + (1 if sig["she_started"] >= 2 else 0)
    close = sum(bool(signs.get(k)) for k in _CLOSE)
    # 拒绝之后又有好感，说明翻篇了
    refused = bool(signs.get("拒绝")) and last("拒绝") >= last("好感")
    cut_off = refused and any(_CUT_OFF_RE.search(r["q"]) for r in signs["拒绝"])
    taken = bool(signs.get("有对象")) and who != "恋人"
    if who == "恋人" and not together:
        who, step = "新认识", min(step, 5)
    if who == "恋人":
        step = TOGETHER
        refused = cut_off = refused and any(_BREAK_UP_RE.search(r["q"]) for r in signs["拒绝"])
    elif who not in PRIVATE:
        step = 0  # 同事、客户、家人：再热情也不往那边想
    else:
        if who == "朋友" and not fond:
            step = 0
        elif fond:
            step = max(FOND, step)
        if step >= 5 and not (fond and (met or signs.get("他有意"))):
            step = FOND
        if step >= FOND and not fond:
            step = 3
        if step == 3 and not (close or signs.get("当哥们")):
            step = 2
        if step == 2 and not (warm or close):
            step = 1
        if who == "新认识":
            step = max(1, min(5, step))
    return {"who": who, "step": step, "stop": cut_off, "refused": refused, "taken": taken}


def clean(raw: Any, messages: Sequence[Dict[str, Any]], facts: Sequence[str], name: str, previous: Optional[Dict[str, Any]], fixed: str, today: _dt.date, sig: Optional[Dict[str, int]] = None) -> Optional[Dict[str, Any]]:
    """模型的回答 → 存下来的判断。只留有依据、说得像人话的。"""
    if not isinstance(raw, dict):
        return None
    who = str(raw.get("who") or "").strip()
    try:
        step = int(raw.get("step") or 0)
    except (TypeError, ValueError):
        step = 0
    if who not in WHO:
        return None
    before = str((previous or {}).get("who") or "")
    doubt = ""
    if before and who != before and not fixed and (before not in PRIVATE or who not in (*PRIVATE, "恋人")):
        # 昨天还是同事今天成了朋友：连着两次都这么看才改口
        if (previous or {}).get("doubt") != who:
            doubt, who = who, before
    signs = read_signs(raw.get("signs"), messages, previous)
    verdict = judge(who, step, signs, sig or signals(messages))
    transcript = "\n".join([*(str(m.get("text") or "") for m in messages), *facts])

    def short(key: str, limit: int) -> str:
        return re.sub(r"\s+", " ", str(raw.get(key) or "")).strip(" 。，；")[:limit]

    hooks: List[Dict[str, str]] = []
    for h in raw.get("hooks") if isinstance(raw.get("hooks"), list) else []:
        text = str((h or {}).get("text") or "").strip(" 。，；")[:24] if isinstance(h, dict) else ""
        if not _hook_ok(text, transcript, name) or any(_same_thing(x["text"], text) for x in hooks):
            continue
        day = _iso_date(str(h.get("due") or "").strip())
        if day and (today - day).days > 3:
            continue  # 早就过去了，再问就怪了
        hooks.append({"text": text, "due": day.isoformat() if day else ""})
    # 开场白只能问 TA 的事：说自己近况的（猫刚踩我键盘、票买好了）都是替用户编的
    openers: List[str] = []
    for x in raw.get("openers") if isinstance(raw.get("openers"), list) else []:
        line = voice.polish(str(x or "").strip()[:20])
        made_up = _CLAIMS_DONE_RE.search(line) or "刚" in line or not voice._has("question", line)
        if line and not made_up and voice.smell(line)[0] < voice.TOO_AI and not any(_same_thing(line, o) for o in openers):
            openers.append(line)
    return {
        **verdict,
        "doubt": doubt,
        "signs": signs,
        "next": short("next", 30),
        "avoid": short("avoid", 20),
        "openers": openers[:3],
        "hooks": hooks[:4],
    }


# ---------------------------------------------------------------- 给出候选和给手机看


def _asked_since(text: str, mine_after: Sequence[str]) -> bool:
    chars = _content(text)
    return any(len(chars & set(m)) >= min(2, max(1, len(chars))) for m in mine_after)


def things_to_bring_up(plan: Optional[Dict[str, Any]], messages: Sequence[Dict[str, Any]], today: Optional[_dt.date] = None) -> List[str]:
    """现在问一嘴正合适的事：到日子了、而且你还没问过。没日子的不带：硬把旧事塞进回复里最像 AI。"""
    if not plan:
        return []
    today = today or _dt.date.today()
    since = _ts(plan.get("at"))
    mine = [str(m.get("text") or "") for m in messages if m.get("role") == "me" and _ts(m.get("created_at")) > since]
    out: List[str] = []
    for h in plan.get("hooks") or []:
        if not h.get("due") or _asked_since(h["text"], mine):
            continue
        days = (today - _dt.date.fromisoformat(h["due"])).days
        if 0 <= days <= 3:
            out.append(f"{h['text']}（{'就是今天' if days == 0 else f'{days} 天前'}，你还没问过结果）")
    return out


# 你手动改过的关系 → 是谁
_FIXED = (("恋人", ("恋爱", "对象", "女友", "男友", "恋人", "伴侣")), ("工作", ("同事", "老板", "领导", "上级", "主管")), ("生意", ("客户", "甲方", "商务", "合作方")), ("家人", ("家人", "亲戚")), ("朋友", ("朋友",)))


def view(plan: Optional[Dict[str, Any]], name: str, fixed: str = "", met: Optional[_dt.date] = None) -> Dict[str, Any]:
    """现在该按什么关系说话。`fixed`：你手动改过的，永远优先。返回 who / step / relation（出候选用的关系名）/ flirt。"""
    plan = plan or {}
    who, step = str(plan.get("who") or ""), int(plan.get("step") or 0)
    if fixed:
        who = next((w for w, words in _FIXED if any(x in fixed for x in words)), "新认识")
        step = TOGETHER if who == "恋人" else max(FOND, step) if "暧昧" in fixed else 0 if who != "新认识" else step
        relation = fixed
    elif who:
        relation = WHO[who]
    else:
        who = who_by_name(name) or ("新认识" if met else "")
        step = {"恋人": TOGETHER, "新认识": 1}.get(who, 0)
        relation = WHO.get(who, "")
    off = bool(plan.get("refused") or plan.get("taken") or plan.get("stop"))
    if off and not fixed:
        relation = "朋友"
    elif not fixed and who in PRIVATE and step:
        relation = "暧昧" if step >= FOND else STEPS[step][0]
    return {"who": who, "step": step, "relation": relation, "flirt": step >= FOND and not off}


def _said(row: Dict[str, str]) -> str:
    text = row["q"]
    return f"「{text if len(text) <= 14 else text[:13] + '…'}」"


def reasons(plan: Dict[str, Any], sig: Dict[str, int]) -> str:
    """凭什么这么说：最能说明问题的那条带上 TA 的原话。"""
    signs = plan.get("signs") or {}
    found = [(text, signs[k][-1]) for k, (_, text) in SIGNS.items() if text and signs.get(k)]
    bits = [f"{text}：{_said(row)}" if i == 0 else text for i, (text, row) in enumerate(found[:3])]
    if evidence(sig):
        bits.insert(1, evidence(sig))
    line = "，".join(bits[:3])
    return line[:3] + line[3:].replace("TA ", "")  # 只在开头说一次 TA


def is_cold(plan: Dict[str, Any], sig: Dict[str, int], messages: Sequence[Dict[str, Any]], together: bool = False) -> str:
    """TA 在冷下来或一直很淡：返回一句依据，没有就返回空。过日子的人回「好」「嗯」很正常，不算。"""
    if sig["unanswered"] >= (3 if together else 2) and sig["quiet_hours"] >= (12 if together else 3):
        return f"你连发了 {sig['unanswered']} 条，TA 还没回"
    if together:
        return ""
    hers = [str(m.get("text") or "") for m in messages if m.get("role") != "me"]
    if sig["she_short"] >= 3:
        return "TA 回得越来越短：" + "".join(f"「{t}」" for t in hers[-3:])
    signs = plan.get("signs") or {}
    dull = signs.get("敷衍") or []
    last = _day(messages[-1].get("created_at")) if messages else None
    if dull and last and dull[-1]["on"] == last.isoformat():
        if not any(row["on"] == last.isoformat() for k in (*_WARM, *_CLOSE, "好感") for row in signs.get(k) or []):
            return "都是你在找话，TA 回得很淡：" + _said(dull[-1])
    return ""


def since(met: Optional[_dt.date], sig: Dict[str, int], today: Optional[_dt.date] = None) -> str:
    today = today or _dt.date.today()
    if met and met <= today:
        return f"认识第 {(today - met).days + 1} 天"
    return f"聊了 {sig['days']} 天" if sig.get("days") else ""


def card(
    plan: Optional[Dict[str, Any]], sig: Dict[str, int], messages: Sequence[Dict[str, Any]], name: str = "", fixed: str = "", met: Optional[_dt.date] = None
) -> Dict[str, Any]:
    """给手机看：走到哪、凭什么、还差什么、下一步、先别。"""
    plan, now = plan or {}, view(plan, name, fixed, met)
    out: Dict[str, Any] = {
        "step": now["step"], "name": "", "who": now["who"], "relation": now["relation"], "since": since(met, sig), "trend": "",
        "now": "", "need": "", "next": "", "avoid": "", "opener": "", "openers": [], "fixed": bool(fixed),
    }
    if plan.get("stop"):
        return {**out, "step": 0, "name": "到此为止", "now": "TA 说得很清楚了", "next": "不再主动联系", "avoid": "别解释，别挽留"}
    why = reasons(plan, sig)
    openers: List[str] = []
    # 刚说完 TA 还没回，就别再递话头；隔了大半天换个话题可以
    if plan and (not sig["unanswered"] or (sig["unanswered"] == 1 and sig["quiet_hours"] >= OPEN_AGAIN_HOURS)):
        at = _ts(plan.get("at"))
        later = [str(m.get("text") or "") for m in messages if _ts(m.get("created_at")) > at]
        openers = [o for o in plan.get("openers") or [] if not _asked_since(o, later)]  # 之后聊过的就不再提
    out.update(opener=openers[0] if openers else "", openers=openers, next=plan.get("next") or "", avoid=(hint(sig) if 0 < now["step"] < TOGETHER else "") or plan.get("avoid") or "")
    if plan.get("refused") and not fixed:
        return {**out, "step": 0, "name": "只做朋友", "now": "TA 说过：" + _said(plan["signs"]["拒绝"][-1]), "next": "当朋友聊，别再提", "avoid": "别追问为什么"}
    if plan.get("taken") and not fixed:
        return {**out, "step": 0, "name": "有对象了", "now": "TA 提过：" + _said(plan["signs"]["有对象"][-1]), "next": "当朋友聊就好", "avoid": "别撩，别单独约"}
    if not now["who"]:
        return {**out, "name": "还在看", "now": "再聊几句就看得出来"}
    if not now["step"]:
        return {**out, "name": now["relation"], "now": why}
    label, need, how, dont = STEPS[now["step"]]
    cold = is_cold(plan, sig, messages, now["step"] == TOGETHER)
    if cold:
        label = "淡下来了" if plan.get("moved") == "down" or plan.get("peak", 0) > now["step"] else label
        return {**out, "name": label, "trend": "淡了", "now": cold, "need": "TA 重新来找你", "next": out["next"] or "缓两天，换个 TA 感兴趣的话头", "avoid": plan.get("avoid") or "别连着追问"}
    return {
        **out, "name": label, "trend": "近了" if plan.get("moved") == "up" else "",
        "now": why or "刚开始聊，还看不出什么", "need": need, "next": out["next"] or how, "avoid": out["avoid"] or dont,
    }


class RapportKeeper:
    """聊天停下来以后，后台重新看一遍。同一时间只看一个人，同一个人 20 分钟内不重看。"""

    def __init__(self, store: Any, llm: Callable[[str, str], Optional[Dict[str, Any]]], known: Callable[[str], Tuple[str, List[str]]]) -> None:
        self.store = store
        self.llm = llm
        self.known = known  # 名字 → (你手动改过的关系，没改过为空；已知的事)
        self.on_update: Callable[[str], None] = lambda _name: None  # 看完一遍：叫手机来取
        self.then: Callable[[str], Any] = lambda _name: None  # 顺便记一记 TA 说过的事
        self._lock = threading.Lock()
        self._dirty: Dict[str, float] = {}
        self._last_try: Dict[str, float] = {}
        self._busy = False
        self._stopped = threading.Event()

    def start(self, every: float = 15.0) -> None:
        """自己走表：聊天停下来以后画面不再变，没人会来叫醒它。"""
        def loop() -> None:
            while not self._stopped.wait(every):
                self.tick()

        self._stopped.clear()
        threading.Thread(target=loop, name="goutou-rapport-clock", daemon=True).start()

    def stop(self) -> None:
        self._stopped.set()

    def view(self, name: str) -> Dict[str, Any]:
        plan = self.store.get_rapport(name)
        return view(plan, name, self.known(name)[0], self.met(name, plan))

    def label(self, name: str) -> str:
        """名单里跟在名字后面的两三个字：聊得来、客户……还没看出来就空着。"""
        plan, now = self.store.get_rapport(name) or {}, self.view(name)
        if plan.get("stop") or plan.get("refused") or plan.get("taken"):
            return card(plan, signals([]), [], name, self.known(name)[0])["name"]
        return STEPS[now["step"]][0] if now["step"] else now["relation"]

    def note_met(self, name: str, at: float) -> None:
        """微信窗口里看到「已添加 TA」：记下哪天认识的。只记第一次。"""
        plan = self.store.get_rapport(name) or {}
        if not plan.get("met"):
            self.store.save_rapport(name, {**plan, "met": _dt.datetime.fromtimestamp(at).date().isoformat()})

    def card(self, name: str) -> Dict[str, Any]:
        history = self.store.list_recent_messages(name, limit=60)
        plan = self.store.get_rapport(name)
        out = card(plan, signals(history), history, name, self.known(name)[0], self.met(name, plan, history))
        if out["openers"] and hasattr(self.store, "list_own_messages_anyone"):  # 开场白也照用户自己的打字习惯
            habits = voice.typing_habits(self.store.list_own_messages_anyone())
            out["openers"] = [voice.dress(o, habits) for o in out["openers"]]
            out["opener"] = out["openers"][0]
        return out

    def met(self, name: str, plan: Optional[Dict[str, Any]] = None, history: Optional[Sequence[Dict[str, Any]]] = None) -> Optional[_dt.date]:
        """哪天加的好友。聊天只留 30 天，所以看到过一次就记在判断里。"""
        found = _iso_date((plan or {}).get("met"))
        return found or added_on(history if history is not None else self.store.list_recent_messages(name, limit=60))

    def rename(self, old: str, new: str) -> None:
        """TA 的备注改了，排着队要看的也跟着改名。"""
        with self._lock:
            for table in (self._dirty, self._last_try):
                if old in table:
                    table[new] = table.pop(old)

    def touch(self, name: str, now: Optional[float] = None, eager: bool = False) -> None:
        """`eager`：你刚点开 TA，而且从没看过：不用等聊天停下来。"""
        at = time.time() if now is None else now
        if eager and not self._seen(name):
            at -= FIRST_PAUSE_SECONDS
        with self._lock:
            self._dirty[name] = at

    def tick(self, now: Optional[float] = None, sync: bool = False) -> Optional[str]:
        """随时可以调；该看谁就看谁，没有就立刻返回。"""
        now = time.time() if now is None else now
        with self._lock:
            if self._busy or not self._dirty:
                return None
            quiet = [
                n for n, at in self._dirty.items()
                if now - at >= FIRST_PAUSE_SECONDS and now - self._last_try.get(n, 0.0) >= REFRESH_MIN_INTERVAL
            ]
            name = next((n for n in quiet if now - self._dirty[n] >= REFRESH_PAUSE_SECONDS or not self._seen(n)), None)
            if name is None:
                return None
            self._dirty.pop(name, None)
            self._busy = True
        if sync:
            self._run(name, now)
        else:
            threading.Thread(target=self._run, args=(name, now), name="goutou-rapport", daemon=True).start()
        return name

    def _run(self, name: str, now: float) -> None:
        try:
            if self.is_due(name):
                self._last_try[name] = now
                self.refresh(name)
        except Exception:
            pass
        finally:
            with self._lock:
                self._busy = False

    def _seen(self, name: str) -> Optional[Dict[str, Any]]:
        """看过一遍才有 who；只记了哪天加的不算。"""
        plan = self.store.get_rapport(name)
        return plan if plan and plan.get("who") else None

    def is_due(self, name: str) -> bool:
        """攒够了新内容才值得再看一遍。"""
        messages = self.store.list_recent_messages(name, limit=60)
        previous = self._seen(name)
        if previous is None:
            return len(messages) >= FIRST_MIN_MESSAGES and len({m.get("role") for m in messages}) == 2
        at = _ts(previous.get("at"))
        stale = time.time() - at >= REFRESH_STALE_SECONDS
        return sum(_ts(m.get("created_at")) > at for m in messages) >= (1 if stale else REFRESH_MIN_MESSAGES)

    def refresh(self, name: str, now: Optional[float] = None) -> Optional[Dict[str, Any]]:
        now = time.time() if now is None else now
        day = _dt.datetime.fromtimestamp(now).date()
        fixed, facts = self.known(name)
        messages = self.store.list_recent_messages(name, limit=60)
        previous = self.store.get_rapport(name)
        sig = signals(messages, now)
        system, user = build_prompt(name, dated_transcript(messages), facts, sig, previous, fixed, day)
        plan = clean(self.llm(system, user), messages, facts, name, previous, fixed, day, sig)
        if plan is None:
            return None
        # 还没到日子的事，这次没提也接着记；别的以这次看到的为准
        for h in (previous or {}).get("hooks") or []:
            if h.get("due", "") >= day.isoformat() and not any(_same_thing(h["text"], x["text"]) for x in plan["hooks"]):
                plan["hooks"].append(h)
        met = self.met(name, previous, messages)
        plan["met"] = met.isoformat() if met else ""
        was = int((previous or {}).get("step") or 0)
        plan["moved"] = "up" if was and plan["step"] > was else "down" if plan["step"] and plan["step"] < was else ""
        plan["peak"] = max(plan["step"], int((previous or {}).get("peak") or 0))
        plan["at"] = _dt.datetime.fromtimestamp(now, _dt.timezone.utc).isoformat()
        self.store.save_rapport(name, plan)
        self.on_update(name)
        try:
            self.then(name)
        except Exception:
            pass
        return plan
