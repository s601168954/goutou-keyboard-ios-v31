"""Goutou OS v5.0.16 · Resident Companion Fast Reply Engine, 73-Skill Router, Contact Canonicalizer & Edit-Feedback Reconciler.

Pure Python 3.9+ stdlib (zero external pip dependencies):
- Loads the same 73-Skill combat KB (`goutou-skill-kb.json`) used by iOS and routes top relevant tactics
- Canonicalizes OCR-jittered contact names against known dossiers/threads without splitting ghost contacts
- Single fast LLM call (~1.2-1.8s) returning 3 distinct, natural, zero-AI-flavor replies + intimacy/stage/stop-loss/probe
- Closed-loop FeedbackReconciler: matches iPhone keyboard adopted/edited drafts against PC-observed `.me` bubbles,
  recording `verbatim` / `edited` / `manual` history and distilling recurring edit deltas into persistent `style_rules`
"""

from __future__ import annotations

import datetime as _dt
import difflib
import hashlib
import itertools
import json
import random
import re
import threading
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server import judge, playbook as coaching, rapport, remember, review, voice
except ImportError:
    import judge  # type: ignore[no-redef]
    import playbook as coaching  # type: ignore[no-redef]
    import rapport
    import remember  # type: ignore[no-redef]
    import review  # type: ignore[no-redef]
    import voice


_STAGE_NAMES = {
    "S1": "破冰",
    "S2": "熟悉",
    "S3": "吸引",
    "S4": "暧昧",
    "S5": "锁定",
    "S6": "确认",
}

_AI_CLICHE_BANLIST = (
    "我非常理解你的感受",
    "我理解你的感受",
    "对齐预期",
    "个人边界",
    "期待你的回复",
    "如果方便的话",
    "希望你能好好休息",
    "听起来你今天经历了很多",
)

# 首轮超过这个耗时就不再补跑第二次（6s + 单次上限 22s = 手机端等待 28s）
RETRY_BUDGET_SECONDS = 6.0

# 这些账号几个请求一起发会被挤掉登录：一句话只问一遍，全程序同一时间也只发一个（见 `_call_one_model`）
ONE_AT_A_TIME = ("workbuddy/",)

# 同一句话同时问好几遍：想得深的、想得快的，配了别的模型就再各问两遍。
# 两千多句盲评过：每一遍的头一句最准（4.1 分），第二句 3.7，第三句 3.4，越写越水。所以多问几遍，把每一遍的头一句排前面。
# 深的那份偶尔会想过头，到点就不等了；差不多到齐了，也只多等剩下的一小会儿。
PATIENCE_SECONDS = 11.0
LINGER_SECONDS = 1.5
QUICK_TIMEOUT_SECONDS = 16.0
# 写完再换到 TA 的位置挑一遍（`judge.py`）：不让它长考、同时投三票，3 秒左右。等不到就照原来的先后
VOTES, VOTE_SECONDS = 3, 7.0
STEADY = 1.0  # 已经上屏的那句，比最好的差不到这么多就不换：质量几乎不丢，六成时候屏上不闪
ALIKE_SHOTS = 6  # 第二份稿子多看几道最像的：它自己写过、裁判给了满分的句子

_NON_ROMANTIC_RELATIONSHIPS = ("同事", "老板", "客户", "朋友", "家人", "其他", "普通熟人", "未知")
_FRESH_RELATIONSHIPS = ("刚认识", "聊得来", "走近了")  # 系统自己看出来的：还没到暧昧
_ROMANTIC_RELATIONSHIPS = ("恋爱", "暧昧", "对象", "女友", "男友", "恋人", "伴侣", "dating", "crush", "partner")

_ROMANTIC_SKILL_TITLE_KWS = (
    "恋爱", "暧昧", "撩", "约会", "表白", "脱单", "前任", "海王", "异性",
    "女生", "男生", "牵手", "调情", "心动", "冷战", "朋友区", "展示面",
    "亲密", "追", "彩礼", "见家长", "社交软件", "请客", "爆金币", "洗澡",
)
_GENERAL_SAFE_SKILL_PREFIXES = ("combat/15-", "combat/20-")
_GENERAL_SAFE_TITLE_KWS = ("拒绝", "边界", "高情商", "接话", "倾听", "情绪", "冲突", "法律", "防操控", "活人", "托人办事", "夸人")


def is_romantic_relationship(relationship: str = "", scene: str = "") -> bool:
    rel = str(relationship or "").strip().lower()
    sc = str(scene or "").strip().lower()
    if rel:
        if any(k in rel for k in _ROMANTIC_RELATIONSHIPS):
            return True
        if any(k in rel for k in _NON_ROMANTIC_RELATIONSHIPS):
            return False
    return sc == "dating"


def normalize_relationship_and_scene(relationship: str = "", scene: str = "") -> Tuple[str, str]:
    rel = str(relationship or "").strip()
    sc = str(scene or "").strip().lower()
    if not rel or rel in ("未知", "其他", "熟悉中"):
        if sc == "dating":
            return "暧昧", "dating"
        if sc == "workplace":
            return "同事", "workplace"
        if sc == "negotiation":
            return "客户", "negotiation"
        if sc == "friendship":
            return "朋友", "friendship"
        if sc == "family":
            return "家人", "family"
        return "普通熟人", "general"
    if any(k in rel for k in ("恋爱", "对象", "女友", "男友", "恋人", "伴侣")):
        return rel, "dating"
    if "暧昧" in rel:
        return "暧昧", "dating"
    if any(k in rel for k in ("同事", "老板", "领导", "上级", "主管")):
        return rel, "workplace"
    if any(k in rel for k in ("客户", "甲方", "商务", "合作方")):
        return rel, "negotiation"
    if "家人" in rel or any(k in rel for k in ("爸", "妈", "哥", "姐", "弟", "妹", "亲戚")):
        return rel, "family"
    if rel in _FRESH_RELATIONSHIPS:
        return rel, "fresh"
    if "朋友" in rel:
        return rel, "friendship"
    return rel, (sc if sc in ("workplace", "negotiation", "friendship", "family", "general") else "general")


def _is_romantic_only_skill(doc: Dict[str, Any]) -> bool:
    if str(doc.get("category") or "") == "custom":
        return False
    did = str(doc.get("id") or "")
    if any(did.startswith(p) for p in _GENERAL_SAFE_SKILL_PREFIXES):
        return False
    title = str(doc.get("title") or "")
    summary = str(doc.get("summary") or "")
    if any(k in title or k in summary for k in _ROMANTIC_SKILL_TITLE_KWS):
        return True
    if did.startswith("combat/"):
        return not any(k in title for k in _GENERAL_SAFE_TITLE_KWS)
    return False


_TONE_HINT_PROMPTS = {
    "shorter": "再短一点：每条 2~6 个字，能一个词说完就一个词。",
    "playful": "皮一点：损一句、耍个赖、故意想歪都行，别写段子，别油。",
    "steady": "稳一点：话少、干脆、有主见，不讨好也不冷。",
    "warm": "暖一点：顺着对方的情绪来，问一句具体的，不讲道理不说套话。",
    "rewrite": "改写草稿：意思一点不能变，改成用户自己随手会发的样子，去掉解释和铺垫。",
}


def _normalize_text_for_match(text: str) -> str:
    s = str(text or "").strip().lower()
    s = re.sub(r"[\s，。！？、；：,.!?;:'\"“”‘’（）()\[\]【】~～…·\-—|]+", "", s)
    return s


def _edit_distance(a: str, b: str) -> int:
    if a == b:
        return 0
    if not a:
        return len(b)
    if not b:
        return len(a)
    if len(a) < len(b):
        a, b = b, a
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        curr = [i]
        for j, cb in enumerate(b, 1):
            cost = 0 if ca == cb else 1
            curr.append(min(curr[-1] + 1, prev[j] + 1, prev[j - 1] + cost))
        prev = curr
    return prev[-1]


_TRAILING_TIME_RE = re.compile(
    r"\s*(?:\d{1,2}\s*[:：]\s*\d{2}|昨天(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|前天(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]|\d{2,4}/\d{1,2}/\d{1,2}|\d{1,2}/\d{1,2}|\d{1,2}月\d{1,2}日|刚刚)\s*$"
)
_TRAILING_ELLIPSIS_RE = re.compile(r"(?:\.{2,}|…+|⋯+|·\.{1,}|。\.{1,})\s*$")


def _strip_contact_decorations(raw_name: str) -> Tuple[str, bool]:
    """Strip trailing timestamps, ellipsis markers, group counts, and unread badges.

    Returns `(cleaned_name, was_truncated_by_ellipsis)`.
    """
    text = re.sub(r"\s+", " ", str(raw_name or "")).strip()
    was_truncated = False
    for _ in range(4):
        prev = text
        text = _TRAILING_TIME_RE.sub("", text).strip()
        if _TRAILING_ELLIPSIS_RE.search(text):
            was_truncated = True
            text = _TRAILING_ELLIPSIS_RE.sub("", text).strip()
        text = re.sub(r"[（(]\s*\d{1,4}\s*[）)]\s*$", "", text).strip()
        text = re.sub(r"\[\d+条\]\s*$", "", text).strip()
        if text == prev:
            break
    return text[:40], was_truncated


# 识字时真的会看混的字。李小明和李小红只差一个字，但绝不是看错
_LOOKALIKE_CHARS = (
    "夏复", "末未", "土士", "日曰", "己已巳", "人入", "天夭", "干千于", "晴睛", "倩情", "佳住", "鸣呜", "免兔", "昊吴", "宇字",
    "贝见", "怡恰", "彤形", "侯候", "莹萤", "雯霎", "陈阵", "崔催", "吕吊", "0Oo", "1lI", "5Ss",
)
_NUMERALS = set("0123456789一二三四五六七八九十")


def _misread_of(a: str, b: str) -> bool:
    """同样长、只差一个字：是识字抖动，还是本来就是两个名字？"""
    diff = [(x, y) for x, y in zip(a, b) if x != y]
    if len(a) != len(b) or len(a) < 3 or len(diff) != 1:
        return False
    x, y = diff[0]
    if x in _NUMERALS and y in _NUMERALS:
        return False  # 1 班和 2 班
    return len(a) >= 6 or any(x in group and y in group for group in _LOOKALIKE_CHARS)


def canonicalize_contact_name(
    raw_name: str,
    known_names: Sequence[str],
    alias_map: Optional[Dict[str, str]] = None,
    on_screen: Sequence[str] = (),
) -> str:
    """把截断的、识字抖动的名字对回已知的人。认错人比多出一个名字严重得多，拿不准就不合并。

    `on_screen`：同一屏里同时出现的名字。两个名字能一起出现，就一定是两个人。
    """
    clean, was_truncated = _strip_contact_decorations(raw_name)
    if not clean:
        return ""

    norm = clean.lower()
    together = {str(n).strip().lower() for n in on_screen} if norm in {str(n).strip().lower() for n in on_screen} else set()
    if alias_map and norm in alias_map and alias_map[norm].lower() not in together:
        return alias_map[norm]

    known_clean: List[str] = []
    seen_k: set = set()
    for k in known_names:
        ks = str(k).strip()
        if ks and ks.lower() not in seen_k:
            seen_k.add(ks.lower())
            known_clean.append(ks)

    for k in known_clean:
        if k.lower() == norm:
            return k

    # Strip spaces for CJK comparison (e.g., "林 知 夏" -> "林知夏")
    compact = re.sub(r"\s+", "", clean)
    for k in known_clean:
        if re.sub(r"\s+", "", k).lower() == compact.lower():
            return k

    # Truncated name (had trailing ellipsis): merge ONLY when prefix matches a UNIQUE longer full name
    if was_truncated and len(compact) >= 2:
        low_c = compact.lower()
        prefix_matches = [
            k for k in known_clean
            if len(re.sub(r"\s+", "", k)) > len(compact)
            and re.sub(r"\s+", "", k).lower().startswith(low_c)
        ]
        if len(prefix_matches) == 1:
            return prefix_matches[0]
        # Ambiguous prefix (0 or >=2 matches): keep clean truncated name without fuzzy mis-merging
        if len(prefix_matches) > 1:
            return clean

    matches = [
        k for k in known_clean if k.lower() not in together and _misread_of(compact.lower(), re.sub(r"\s+", "", k).lower())
    ]
    if len(matches) == 1:
        return matches[0]

    return clean


class SkillKBRouter:
    """Lightweight server-side router over the 73-Skill JSON KB (`goutou-skill-kb.json`)."""

    def __init__(self, kb_path: Optional[Path] = None) -> None:
        self.docs: List[Dict[str, Any]] = []
        self._load(kb_path)

    def _load(self, explicit_path: Optional[Path]) -> None:
        candidates: List[Path] = []
        if explicit_path:
            candidates.append(Path(explicit_path))
        here = Path(__file__).resolve().parent
        repo_root = here.parent
        candidates.extend(
            [
                repo_root / "Keyboard" / "Resources" / "SkillKB" / "goutou-skill-kb.json",
                repo_root / "App" / "Resources" / "SkillKB" / "goutou-skill-kb.json",
                here / "goutou-skill-kb.json",
            ]
        )
        for p in candidates:
            if p.exists():
                try:
                    raw = json.loads(p.read_text(encoding="utf-8"))
                    docs = raw.get("documents") if isinstance(raw, dict) else None
                    if isinstance(docs, list) and docs:
                        self.docs = [d for d in docs if isinstance(d, dict)]
                        return
                except Exception:
                    continue

    def route(
        self,
        last_other: str,
        context_text: str = "",
        stage_code: str = "S2",
        query: str = "",
        top_k: int = 2,
        relationship: str = "",
        scene: str = "",
    ) -> List[Dict[str, str]]:
        """Route skills across recent turns, filtered by relationship FIRST; return [] on no match (v5.0.21 3.8)."""
        if not self.docs:
            return []
        romantic_ok = is_romantic_relationship(relationship, scene)
        # Match across recent turns (last 6 lines of context) rather than only last_other
        ctx_lines = [ln.strip() for ln in str(context_text or "").splitlines() if ln.strip()]
        recent_block = "\n".join(ctx_lines[-6:])
        primary = f"{last_other} {query}".lower()
        secondary = recent_block.lower()
        scored: List[Tuple[float, Dict[str, Any]]] = []

        for d in self.docs:
            if (not romantic_ok) and _is_romantic_only_skill(d):
                continue
            kws = d.get("keywords") or []
            kw_score = 0.0
            for kw in kws:
                k = str(kw).strip().lower()
                if len(k) < 2:
                    continue
                if k in primary:
                    kw_score += 3.2
                elif k in secondary:
                    kw_score += 1.6
            if kw_score < 3.2:
                continue
            score = kw_score
            stages = d.get("stages") or []
            if romantic_ok and stage_code and stage_code in stages:
                score += 0.6
            if d.get("category") == "combat":
                score += 0.5
            scored.append((score, d))

        if not scored:
            return []

        scored.sort(key=lambda x: x[0], reverse=True)
        picked = [d for _, d in scored[:top_k]]

        out: List[Dict[str, str]] = []
        for d in picked[:top_k]:
            cue = str(d.get("streamCue") or d.get("summary") or "").strip()
            excerpt = str(d.get("promptExcerpt") or "").strip()[:320]
            out.append(
                {
                    "id": str(d.get("id", "")),
                    "title": str(d.get("title", "")),
                    "cue": cue[:160],
                    "excerpt": excerpt,
                }
            )
        return out


def classify_feedback_edit(original_candidate: str, final_sent_text: str) -> str:
    """Classify a sent message as `manual`, `verbatim`, or `edited`."""
    orig = str(original_candidate or "").strip()
    final = str(final_sent_text or "").strip()
    if not orig:
        return "manual"
    if _normalize_text_for_match(orig) == _normalize_text_for_match(final):
        return "verbatim"
    return "edited"


def extract_style_signals_from_edit(original_candidate: str, final_sent_text: str) -> List[Tuple[str, str]]:
    """Distill deterministic, zero-hallucination style rules when the user edits an AI candidate before sending."""
    orig = str(original_candidate or "").strip()
    final = str(final_sent_text or "").strip()
    if not orig or not final or _normalize_text_for_match(orig) == _normalize_text_for_match(final):
        return []

    signals: List[Tuple[str, str]] = []
    # 1. User prefers shorter messages
    if len(orig) >= 14 and len(final) <= int(len(orig) * 0.72):
        signals.append(("prefer_shorter", "用户实发习惯偏简短，单条尽量控制在 8~15 字，少废话铺垫"))
    # 2. User strips trailing formal period
    if orig.endswith("。") and not final.endswith("。"):
        signals.append(("no_trailing_period", "句末不要加中文句号「。」"))
    # 3. User removes excessive modal particles (呀/啦/呢/哦/哈)
    modal_chars = "呀啦呢哦喔~"
    orig_modals = sum(orig.count(ch) for ch in modal_chars)
    final_modals = sum(final.count(ch) for ch in modal_chars)
    if orig_modals >= 1 and final_modals == 0:
        signals.append(("less_modal_particles", "克制语气词，尽量少用「呀/啦/呢/哦/~」"))
    # 4. User removes "哈哈"
    if "哈哈" in orig and "哈哈" not in final:
        signals.append(("avoid_haha_filler", "不要动不动加「哈哈」垫话"))
    # 5. User converts formal "您" -> "你"
    if "您" in orig and "您" not in final and "你" in final:
        signals.append(("prefer_casual_ni", "日常聊天用「你」不用「您」"))
    return signals


MAX_CONTEXT_MESSAGES = 20
MIN_EDITS_FOR_STYLE_RULES = 8
_GAP_HOURS = 3.0

_CLOCK_RE = re.compile(
    r"\d{1,2}[:：]\d{2}|[零一二两三四五六七八九十\d]{1,3}点(?:半|[一二三四五\d]{1,2}分)?(?!点|儿|[意心])"
    r"|(?:半个?|[一两二三四五六七八九十\d]{1,3}个?)(?:小时|分钟)"
)
_MONEY_RE = re.compile(r"[\d一二两三四五六七八九十百千万]+(?:块钱|元|万块|折|%)|\d+块|[一二两三四五六七八九十百千万]{2,}块")
_DONE_RE = re.compile(r"(?:已经|刚刚?|都)(?:订|定|约|买|发|转|付|交|改|弄|搞|做|写)(?:好|完|定|过去)?(?:了|你)")
_ASKING_RE = re.compile(r"[?？吗]|行不|好不|可以不|怎么样|如何|呢$|要不")


_COUNT_RE = re.compile(r"(?:\d+(?:\.\d+)?|[零一二两三四五六七八九十]+)[多来]?(?:年|个?月|天|周|岁|度|斤|次|回|遍|个|厘米|公分|平|米|号|级|楼)")
_ASKS_COUNT_RE = re.compile(r"(?<!好)几|多久|多少|多大|多高|多长|多重")
# 问到名字、工作、老家、学校：没填过「我是谁」就不知道，答出来的都是编的。（问句长什么样，编出来的答案长什么样，括号里是编的那几个字）
_WHO_AM_I = [
    (re.compile(r"做(?:什么|啥)(?:的|工作|呢|呀|啊|$)|干(?:什么|啥)的|(?:什么|啥)工作|哪一?行"),
     re.compile(r"(?:做|搞|干)([^…]{1,8})的|(自由职业|程序员|工程师|老师|医生|护士|设计|销售|运营|产品经理|会计|律师|公务员|学生|个体户|创业|开店)")),
    (re.compile(r"叫(?:什么|啥)|怎么称呼|(?:什么|啥)名字|贵姓"), re.compile(r"(?:我叫|叫我|我姓|我是)([^…，,。\s]{1,4}?)(?:就行|就好|吧|$|[…，,。！!\s])")),
    (re.compile(r"(?:哪里?|哪儿|什么地方)(?:的)?人|老家|家(?:是|在)哪"), re.compile(r"([\u4e00-\u9fff]{2})(?:人|的|那边)(?:$|[，,。！!\s])")),
    (re.compile(r"(?:哪个|哪所|什么|啥)(?:大学|学校|学院|专业)|学(?:什么|啥)的"), re.compile(r"([\u4e00-\u9fff]{2,8})(?:大学|学院|专业)|([\u4e00-\u9fff]大)(?:$|[，,。！!\s])|学([^校…]{1,6})的")),
]
_NOT_SPECIFIC = ("本地", "外地", "附近", "周边", "这边", "那边", "普通", "一般", "什么", "啥", "办公", "别的", "不大")
# 「好像是张总」：没提过的人。容易和别的字连着读错的姓（曾经理解、对方总是、谢谢老师）不放进来
_SOMEONE_RE = re.compile(
    r"(?:(?<![一二两三四每这上下本整])周|[王李张刘陈杨赵黄吴徐孙胡朱林郭马罗梁宋郑韩唐冯董萧曹袁邓傅沈彭吕苏卢蒋蔡贾丁魏薛叶潘杜戴汪姜姚谭廖邹熊陆郝孔崔邱秦侯邵孟汤尹黎乔赖龚])"
    r"(?:总(?![是之共体要会觉在算结归有能额数量计])|经理|主任|老师|姐|哥|董)"
)


def find_fabrication(reply: str, known_text: str, question: str = "") -> Optional[str]:
    """Return the concrete claim in `reply` that nobody mentioned (time / money / something already done), else None.

    Proposing a time as a question is fine; asserting one is not.
    `question`：TA 刚问的。问「谈了多久」「多少度的」，真数字只有用户知道，写出来的都是编的。
    """
    txt = str(reply or "")
    known = str(known_text or "")
    who = _SOMEONE_RE.search(txt)
    if who and who.group(0) not in known:
        return who.group(0)
    for asks, claims in _WHO_AM_I if question else ():
        said = claims.search(txt) if asks.search(question) else None
        what = next((g for g in said.groups() if g), "") if said else ""
        if what and what not in known and not any(w in what for w in _NOT_SPECIFIC):
            return said.group(0)
    if question and _ASKS_COUNT_RE.search(question):
        for m in _COUNT_RE.finditer(txt):
            if m.group(0) not in known:
                return m.group(0)
    if not _ASKING_RE.search(txt):
        for m in _CLOCK_RE.finditer(txt):
            tok = m.group(0)
            if tok not in known and tok not in ("一点", "两点", "几点"):
                return tok
    for m in _MONEY_RE.finditer(txt):
        if m.group(0) not in known:
            return m.group(0)
    m = _DONE_RE.search(txt)
    if m and m.group(0) not in known:
        return m.group(0)
    return None


def _parse_iso(value: Any) -> Optional[_dt.datetime]:
    try:
        d = _dt.datetime.fromisoformat(str(value))
        return d if d.tzinfo else d.replace(tzinfo=_dt.timezone.utc)
    except Exception:
        return None


def voice_bursts(talk: Sequence[Dict[str, Any]]) -> List[str]:
    """TA 一口气说的算一段：看 TA 平时一次说多少。"""
    out: List[str] = []
    last = ""
    for m in talk:
        if m.get("role") == "other":
            text = str(m.get("text") or "")
            if last == "other":
                out[-1] += text
            else:
                out.append(text)
        last = str(m.get("role"))
    return out


_MY_WHEREABOUTS_RE = re.compile(r"^我(?:已经|都|刚|正|这会儿|现在)?(?:刚|在|到|来|快到|准备)")


def render_context(messages: List[Dict[str, Any]]) -> str:
    """One line per message; a marker shows where the conversation went quiet, so the model won't pick up a cold topic as live."""
    lines: List[str] = []
    prev: Optional[_dt.datetime] = None
    for m in messages:
        text = str(m.get("text") or "").strip()
        if not text:
            continue
        cur = _parse_iso(m.get("created_at")) if m.get("created_at") else None
        if cur and prev:
            hours = (cur - prev).total_seconds() / 3600.0
            if hours >= 24:
                lines.append(f"（隔了 {int(hours // 24)} 天）")
            elif hours >= _GAP_HOURS:
                lines.append(f"（隔了 {int(hours)} 小时）")
        prev = cur or prev
        lines.append(f"{'我' if m.get('role') == 'me' else '对方'}: {text}")
    return "\n".join(lines)


def about_me(profile: Any) -> str:
    """App 里「我的真实档案」→ 一句话。"""
    if not isinstance(profile, dict):
        return ""
    labels = (("nickname", "叫"), ("city", "在"), ("occupation", "工作："), ("hobbies", "平时："), ("lately", "最近："), ("style", "性格："), ("rules", "底线："))
    bits = [f"{label}{str(profile.get(key) or '').strip()[:60]}" for key, label in labels if str(profile.get(key) or "").strip()]
    return "；".join(bits) or str(profile.get("summary") or profile.get("bio") or "").strip()[:120]


def unanswered(messages: Sequence[Dict[str, Any]]) -> List[str]:
    """TA 最后连着说的、你还没回的那几句。隔了好几个小时以前的不算：那是上一段的事。"""
    out: List[str] = []
    later: Optional[_dt.datetime] = None
    for m in reversed(messages):
        if m.get("role") == "me":
            break
        at = _parse_iso(m.get("created_at")) if m.get("created_at") else None
        if at and later and (later - at).total_seconds() / 3600.0 >= _GAP_HOURS:
            break
        later = at or later
        out.insert(0, str(m.get("text") or "").strip())
    return out[-8:]


def scoped_style_rules(pairs: List[Dict[str, Any]], min_samples: int = MIN_EDITS_FOR_STYLE_RULES) -> List[str]:
    """Habits the user shows with THIS person / relationship. Needs enough edits and a clear pattern (>=3 and >=40%)."""
    if len(pairs) < min_samples:
        return []
    counts: Dict[str, int] = {}
    texts: Dict[str, str] = {}
    for p in pairs:
        for key, text in extract_style_signals_from_edit(p.get("original_candidate", ""), p.get("final_sent_text", "")):
            counts[key] = counts.get(key, 0) + 1
            texts[key] = text
    ranked = sorted((k for k, c in counts.items() if c >= 3 and c / len(pairs) >= 0.4), key=lambda k: -counts[k])
    return [texts[k] for k in ranked[:5]]


def is_full_rewrite(original: str, final: str) -> bool:
    a, b = _normalize_text_for_match(original), _normalize_text_for_match(final)
    return bool(a and b) and difflib.SequenceMatcher(None, a, b).ratio() < 0.35


_REPLY_OBJECT_RE = re.compile(r'\{[^{}]*"text"\s*:\s*"(?:[^"\\]|\\.)*"[^{}]*\}')


def complete_reply_objects(partial: str) -> List[Dict[str, Any]]:
    """Reply objects already finished inside a half-streamed JSON answer (anything inside <think> is skipped)."""
    text = re.sub(r"(?is)<(think|thinking|reasoning)>.*?(?:</\1>|$)", "", str(partial or ""))
    start = text.find('"replies"')
    if start < 0:
        return []
    out: List[Dict[str, Any]] = []
    for m in _REPLY_OBJECT_RE.finditer(text, start):
        try:
            obj = json.loads(m.group(0))
        except ValueError:
            continue
        if isinstance(obj, dict):
            out.append(obj)
    return out


class FeedbackReconciler:
    """Closed-loop tracker binding iPhone keyboard draft edits to PC WeChat ground-truth `.me` bubbles."""

    def __init__(self, store: Any) -> None:
        self.store = store

    def record_keyboard_feedback(
        self,
        contact_name: str,
        final_sent_text: str,
        candidate_id: str = "",
        original_candidate: str = "",
        trigger_source: str = "keyboard",
    ) -> Dict[str, Any]:
        cname = str(contact_name or "").strip()
        final_clean = str(final_sent_text or "").strip()[:400]
        orig_clean = str(original_candidate or "").strip()[:400]
        if not final_clean:
            return {"ok": False, "error": "Empty final_sent_text"}

        edit_type = classify_feedback_edit(orig_clean, final_clean)
        # Check if PC WeChat ALREADY saw this exact `.me` message within last 20 seconds
        recent_me = self.store.list_recent_messages(cname, role="me", limit=5) if cname else []
        already_verified = any(
            self._texts_match(final_clean, m.get("text", "")) for m in recent_me
        )

        rec = self.store.insert_sent_feedback(
            contact_name=cname or "未指定",
            candidate_id=str(candidate_id or "").strip()[:40],
            original_candidate=orig_clean,
            final_sent_text=final_clean,
            edit_type=edit_type,
            trigger_source=str(trigger_source or "keyboard")[:32],
            verified_sent=already_verified,
        )

        promoted_rules: List[str] = []
        if edit_type == "edited":
            for rkey, rtext in extract_style_signals_from_edit(orig_clean, final_clean):
                cnt = self.store.bump_style_rule(rkey, rtext)
                if cnt >= 2:
                    promoted_rules.append(rtext)

        return {
            "ok": True,
            "feedback_id": rec["id"],
            "edit_type": edit_type,
            "verified_sent": already_verified,
            "promoted_rules": promoted_rules,
        }

    def reconcile_pc_me_message(self, contact_name: str, me_text: str) -> Optional[Dict[str, Any]]:
        """Verify a PC-observed `.me` bubble ONLY against pending iPhone keyboard adopted-candidate feedback.

        Manually typed messages and historical bubbles go to `chat_messages` only and never write `sent_feedback`.
        """
        cname = str(contact_name or "").strip()
        txt = str(me_text or "").strip()[:400]
        if not cname or not txt:
            return None

        pending = self.store.list_unverified_feedback(cname, within_seconds=90.0)
        best_row = None
        best_score = 0.0
        for row in pending:
            orig_cand = str(row.get("original_candidate") or "").strip()
            cand_id = str(row.get("candidate_id") or "").strip()
            if not orig_cand and not cand_id:
                continue
            sim = self._text_similarity(txt, row.get("final_sent_text", ""))
            if sim > best_score:
                best_score = sim
                best_row = row

        if best_row is not None and best_score >= 0.72:
            # Ground-truth verified! Re-classify against original candidate using exact PC-observed text
            orig = best_row.get("original_candidate", "")
            edit_type = classify_feedback_edit(orig, txt)
            self.store.mark_feedback_verified(best_row["id"], final_sent_text=txt, edit_type=edit_type)
            # 手机上报时已经为这次改写记过一次偏好；这里只在电脑看到的才是改写时补记，一次改写只算一次
            if edit_type == "edited" and best_row.get("edit_type") != "edited":
                for rkey, rtext in extract_style_signals_from_edit(orig, txt):
                    self.store.bump_style_rule(rkey, rtext)
            return {"matched": True, "feedback_id": best_row["id"], "edit_type": edit_type}

        return {"matched": False}

    @staticmethod
    def _text_similarity(a: str, b: str) -> float:
        na = _normalize_text_for_match(a)
        nb = _normalize_text_for_match(b)
        if not na or not nb:
            return 0.0
        if na == nb:
            return 1.0
        if na in nb or nb in na:
            shorter = min(len(na), len(nb))
            longer = max(len(na), len(nb))
            return shorter / float(longer)
        return difflib.SequenceMatcher(None, na, nb).ratio()

    @classmethod
    def _texts_match(cls, a: str, b: str) -> bool:
        return cls._text_similarity(a, b) >= 0.85


class FastReplyEngine:
    """Single-shot (~1.2-1.8s) Resident Companion reply generator backed by 73 Skills + Edit-Pair Style + Hard Firewall."""

    def __init__(
        self,
        store: Any,
        violates_fn: Callable[[str, List[str]], Optional[str]],
        llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]] = None,
        fast_model: str = "",
        deep_model: str = "",
        skill_router: Optional[SkillKBRouter] = None,
        llm_detailed_fn: Optional[Callable[[str, str, str, float, int], Tuple[Optional[Dict[str, Any]], str, str]]] = None,
        llm_stream_fn: Optional[Callable[..., Tuple[Optional[Dict[str, Any]], str, str]]] = None,
        also_models: Sequence[str] = (),
        playbook: Any = None,
    ) -> None:
        self.memory: Any = None  # TA 以前说过的事；由服务端装上
        self.playbook = playbook  # 活教材：这会儿照谁学、用哪招；没有就用写死的范例
        self.good_lines: Any = None  # 它自己写过的满分句（`good_lines.jsonl`），写第二份稿子时看；由服务端装上
        self.also_models = [m for m in also_models if m]  # 同一句话也顺便问问它们
        self.last_timing_ms: Dict[str, int] = {}
        self.last_error = ""
        self.store = store
        self.violates_fn = violates_fn
        self.llm_json_fn = llm_json_fn
        self.llm_detailed_fn = llm_detailed_fn
        self.llm_stream_fn = llm_stream_fn
        self.fast_model = fast_model
        self.deep_model = deep_model
        self.skill_router = skill_router or SkillKBRouter()

    def is_llm_ready(self) -> bool:
        return bool((self.llm_detailed_fn or self.llm_json_fn) and (self.fast_model or self.deep_model))

    def configure_llm(
        self,
        llm_json_fn: Optional[Callable[[str, str, str, float, int], Optional[Dict[str, Any]]]],
        fast_model: str = "",
        deep_model: str = "",
        llm_detailed_fn: Optional[Callable[[str, str, str, float, int], Tuple[Optional[Dict[str, Any]], str, str]]] = None,
        llm_stream_fn: Optional[Callable[..., Tuple[Optional[Dict[str, Any]], str, str]]] = None,
        also_models: Sequence[str] = (),
    ) -> None:
        self.also_models = [m for m in also_models if m]
        self.llm_json_fn = llm_json_fn
        self.llm_detailed_fn = llm_detailed_fn
        self.llm_stream_fn = llm_stream_fn
        self.fast_model = str(fast_model or "").strip()
        self.deep_model = str(deep_model or "").strip()

    def _ask(
        self,
        sys_prompt: str,
        usr_prompt: str,
        model: str,
        temp: float,
        max_tokens: int,
        on_text: Optional[Callable[[str], None]] = None,
        only_main: bool = False,
        background: bool = False,
        second: Optional[str] = None,
    ) -> List[Tuple[Optional[Dict[str, Any]], str, str]]:
        """问模型，返回一到好几份答案（想得深的在前）。`only_main`：只问首选的那个模型；`second`：换一套范例再写一份。"""
        if self.llm_stream_fn is None and self.llm_detailed_fn is None:
            if self.llm_json_fn is None:
                return [(None, "no_llm", "没配模型")]
            raw = self.llm_json_fn(sys_prompt, usr_prompt, model, temp, max_tokens)
            return [(raw, "", "") if raw is not None else (None, "llm_call_failed", "超时或返回异常")]

        def call(which: str, prompt: str = sys_prompt, **kw: Any) -> Tuple[Optional[Dict[str, Any]], str, str]:
            if on_text is not None and self.llm_stream_fn is not None:
                return self.llm_stream_fn(prompt, usr_prompt, which, temp, max_tokens, on_text, **kw)
            return (self.llm_detailed_fn or self.llm_stream_fn)(prompt, usr_prompt, which, temp, max_tokens, **kw, **({"background": True} if background else {}))

        if self._lighter(model) == model:  # 没写思考强度的、经不起一起问的：就问一遍
            return [call(model)]
        asks = [(model, sys_prompt), *([(model, second)] if second else []), *((m, sys_prompt) for m in ([] if only_main else self.also_models) if m != model)]
        deep = [(f"deep{i}", lambda m=m, p=p: call(m, p)) for i, (m, p) in enumerate(asks)]
        quick = [(f"quick{i}", lambda m=m, p=p: call(re.sub(r"([:#])max\b", r"\1low", m), p, timeout=QUICK_TIMEOUT_SECONDS)) for i, (m, p) in enumerate(asks)]
        return self._ask_all(deep, quick)

    @staticmethod
    def _lighter(model: str) -> str:
        """同一个模型想得浅一点的写法；经不起多问的账号、没写思考强度的，原样返回。"""
        return model if model.startswith(ONE_AT_A_TIME) else re.sub(r"([:#])max\b", r"\1low", model)

    def _by_vote(self, cards: List[Dict[str, Any]], relationship: str, facts: Sequence[str], recent: Sequence[Dict[str, Any]], model: str) -> List[Dict[str, Any]]:
        """站在 TA 的位置挑一遍，好的排前面，每张卡带上 `_mark`。没挑成返回空。"""
        ask = self.llm_detailed_fn or self.llm_stream_fn
        if ask is None or self._lighter(model) == model or len(cards) < 4:
            return []
        quick = re.sub(r"[:#]max\b", "#off", model)
        votes: List[Dict[int, float]] = []

        def vote(seed: int) -> None:
            order = random.Random(seed).sample(range(len(cards)), len(cards))  # 每票都打乱了给它看，不然总偏心排前面的
            try:
                raw, _, _ = ask(judge.RULES, judge.question(relationship, facts, recent, [cards[i]["text"] for i in order]), quick, 0.3, 4096, timeout=VOTE_SECONDS)
            except Exception:
                return
            marks = judge.read(raw, len(cards))
            if marks:
                votes.append(dict(zip(order, marks)))

        voters = [threading.Thread(target=vote, args=(seed,), name=f"goutou-vote-{seed}", daemon=True) for seed in range(VOTES)]
        for v in voters:
            v.start()
        until = time.monotonic() + VOTE_SECONDS
        for v in voters:
            v.join(max(0.0, until - time.monotonic()))
        got = list(votes)
        if not got:
            return []
        ranked = [dict(c, _mark=sum(v[i] for v in got) / len(got) - 0.5 * min(3, int(c.get("_rank") or 0))) for i, c in enumerate(cards)]  # 每份稿子越往后越水
        return sorted(ranked, key=lambda c: -c["_mark"])

    @staticmethod
    def _ask_all(
        deep: Sequence[Tuple[str, Callable[[], Tuple[Optional[Dict[str, Any]], str, str]]]],
        quick: Sequence[Tuple[str, Callable[[], Tuple[Optional[Dict[str, Any]], str, str]]]],
    ) -> List[Tuple[Optional[Dict[str, Any]], str, str]]:
        """一起问，差不多到齐就走。排前面的是想得深的；首选模型那份想得深的永远在最前，出错时也听它的。"""
        asks = [*deep, *quick]
        names = [n for n, _ in asks]
        enough = max(1, len(asks) - 1)  # 四遍里到了三遍就够挑
        changed = threading.Condition()
        results: Dict[str, Any] = {}
        landed: Dict[str, float] = {}
        started = time.monotonic()

        def run(name: str, ask: Callable[[], Any]) -> None:
            try:
                out: Any = ask()
            except BaseException as exc:  # 交给外面原样抛出
                out = exc
            with changed:
                results[name], landed[name] = out, time.monotonic()
                changed.notify_all()

        def good(name: str) -> bool:
            return isinstance(results.get(name), tuple) and results[name][0] is not None

        def patience() -> Optional[float]:
            """还要等多久；0 = 不等了，None = 一直等"""
            if len(results) == len(asks):
                return 0.0
            here = sorted(landed[n] for n in names if good(n))
            if len(here) >= enough and any(good(n) for n, _ in deep):
                return max(0.0, max(here[enough - 1], min(landed[n] for n, _ in deep if good(n))) + LINGER_SECONDS - time.monotonic())
            if here:
                return max(0.0, started + PATIENCE_SECONDS - time.monotonic())
            return None

        for name, ask in asks:
            threading.Thread(target=run, args=(name, ask), name=f"goutou-llm-{name}", daemon=True).start()
        with changed:
            while True:
                left = patience()
                if left == 0.0:
                    break
                changed.wait(left)
            got = [results[n] for n in names if good(n)] or [results[n] for n in names if n in results][:1]
        if isinstance(got[0], BaseException):
            raise got[0]
        return got

    @staticmethod
    def _pick_distinct_cards(cards: List[Dict[str, Any]], limit: int = 3) -> List[Dict[str, Any]]:
        """Keep order, drop near-duplicates: better two different replies than three that say the same thing."""
        out: List[Dict[str, Any]] = []
        for c in cards:
            norm = _normalize_text_for_match(c.get("text", ""))
            if any(
                difflib.SequenceMatcher(None, norm, _normalize_text_for_match(o["text"])).ratio() >= 0.68 for o in out
            ):
                continue
            out.append(c)
            if len(out) >= limit:
                break
        return out

    def generate(
        self,
        contact_name: str,
        messages: List[Dict[str, str]],
        dossier: Optional[Dict[str, Any]] = None,
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = False,
        exclude_replies: Optional[List[str]] = None,
        on_first_card: Optional[Callable[[Dict[str, Any]], None]] = None,
        opening: str = "",
    ) -> Dict[str, Any]:
        """Generate 3 ready-to-send WeChat replies + compact telemetry in ONE fast LLM call (no fake fallback)."""
        _ = allow_offline_fallback  # v5.0.21 (3.2): never fake AI replies with hardcoded sentences!
        cname = str(contact_name or "对方").strip() or "对方"
        raw_scene = str((dossier or {}).get("scene") or "").strip()
        raw_rel = str((dossier or {}).get("relationship") or (dossier or {}).get("relationship_label") or "").strip()
        relationship, scene = normalize_relationship_and_scene(raw_rel, raw_scene)
        romantic_ok = is_romantic_relationship(relationship, scene)
        hard_constraints = [str(c).strip() for c in ((dossier or {}).get("hard_constraints") or []) if str(c).strip()]
        notes = self.store.list_phone_notes(contact_name) if hasattr(self.store, "list_phone_notes") else []
        facts = list(dict.fromkeys([*notes, *(str(f).strip() for f in ((dossier or {}).get("facts") or []) if str(f).strip())]))[:10]
        excluded = [str(x).strip() for x in (exclude_replies or []) if str(x).strip()]

        # 对这个人点过「换一批」的句子，只在本地拦掉原句，不塞进提示词
        refused = self.store.list_refused(cname) if not draft and hasattr(self.store, "list_refused") else []
        # 刚说过的原话也不再给：连着两次「来」就是在敷衍
        refused = refused + [str(m.get("text") or "") for m in (messages or []) if m.get("role") == "me"][-4:]

        recent_msgs = [m for m in (messages or []) if str(m.get("text") or "").strip()][-MAX_CONTEXT_MESSAGES:]
        said = unanswered(recent_msgs)  # TA 刚说的、你还没回的，可能一口气好几条
        last_other = "\n".join(said) or next((m.get("text", "") for m in reversed(recent_msgs) if m.get("role") == "other"), "")
        my_turn_done = bool(recent_msgs) and recent_msgs[-1].get("role") == "me"
        context_text = render_context(recent_msgs)
        if opening:  # 隔了一阵，轮到你先开口：`opening` 是「（第二天早上）」这种时间提示
            said, last_other, my_turn_done, context_text = [], "", False, context_text + "\n" + opening
        known_text = "\n".join([cname, context_text, draft, user_query, *facts, about_me(self.store.get_meta("self_profile"))])

        # TA 说过今天体检、昨天面试：到日子了就带上，能问一嘴才显得上心
        group = voice.scene_group(scene, romantic_ok)
        plan: Optional[Dict[str, Any]] = None
        ask_streak = 0
        if group in ("dating", "fresh", "friendship"):
            ask_streak = rapport.signals(recent_msgs)["my_ask_streak"]
            plan = self.store.get_rapport(cname) if hasattr(self.store, "get_rapport") else None
            due = rapport.things_to_bring_up(plan, self.store.list_recent_messages(cname, limit=60))[:2] if plan else []
            facts = [*due, *facts][:10]
            known_text += "\n" + "\n".join(due)

        remembered: List[str] = []
        if self.memory is not None and said and not draft.strip():
            try:
                remembered = self.memory.recall(cname, "\n".join(said), context_text)
            except Exception:
                remembered = []
            known_text += "\n" + "\n".join(remembered)

        coached: Dict[str, Any] = {}
        if self.playbook is not None and (said or opening) and not (draft.strip() or user_query.strip() or my_turn_done):
            try:
                coached = self.playbook.coach(
                    relationship, context_text.split("\n"), due=len(facts) > 0 and "你还没问过结果" in facts[0],
                    mine=[str(m.get("text") or "") for m in recent_msgs if m.get("role") == "me"],
                    tastes=self.tastes(cname),
                    recalled=bool(remembered),
                    just_used=self._just_used(cname),
                    next_step=str((plan or {}).get("next") or "") if not (plan or {}).get("stop") and not (plan or {}).get("refused") else "",
                )
            except Exception:
                coached = {}

        scoped_pairs = self._scoped_edit_pairs(cname, relationship)
        style_rules = scoped_style_rules(scoped_pairs)
        edit_pairs = scoped_pairs[:3]
        own_phrases = self._own_phrases(cname, recent_msgs)
        self_profile = self.store.get_meta("self_profile")

        stage_code = "S2"
        if romantic_ok:
            if len(recent_msgs) <= 2:
                stage_code = "S1"
            elif any(k in context_text for k in ("想你", "喜欢", "抱", "亲", "宝贝")):
                stage_code = "S4"
        routed_skills = self.skill_router.route(
            last_other=last_other,
            context_text=context_text,
            stage_code=stage_code,
            query=user_query or draft,
            top_k=2,
            relationship=relationship,
            scene=scene,
        )

        model = self.fast_model or self.deep_model
        if not ((self.llm_detailed_fn or self.llm_json_fn) and model):
            return {
                "ok": False,
                "used_llm": False,
                "reason": "no_llm",
                "error": "没生成出来 · 点重试（没配模型）",
                "reply_cards": [],
                "replies": [],
                "intimacy_score": None,
                "stage": "",
                "stop_loss_level": 0,
                "analysis": "没生成出来 · 点重试（没配模型）",
                "probe_question": "",
            }

        sys_prompt = self._build_system_prompt(
            scene=scene,
            relationship=relationship,
            romantic_ok=romantic_ok,
            facts=facts,
            routed_skills=routed_skills,
            style_rules=style_rules,
            edit_pairs=edit_pairs,
            self_profile=self_profile,
            tone_hint=tone_hint,
            own_phrases=own_phrases,
            wants_answer=bool(user_query.strip()),
            habit=self._habit(cname),
            coached=coached,
            remembered=remembered,
        )
        usr_prompt = self._build_user_prompt(
            cname=cname,
            context_text=context_text,
            said=said,
            draft=draft,
            user_query=user_query,
            exclude_replies=excluded,
            my_turn_done=my_turn_done,
            hard_constraints=hard_constraints,
            want_first=group in voice.WANT_FIRST_GROUPS and not draft.strip(),
            mine=next((str(m.get("text") or "") for m in reversed(recent_msgs) if m.get("role") == "me"), ""),
            coached=coached,
            opening=bool(opening),
        )

        # 备注名是用户自己起的，聊天里没出现过就别拿来叫人（「晚安 小雨」）；同事、客户、家人叫一声很正常
        nickname = _strip_contact_decorations(cname)[0]
        calls_by_name = group in ("workplace", "negotiation", "family") or len(nickname) < 2 or nickname in context_text

        habits = self._typing_habits(cname)

        def vet(out: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
            got = self._parse_and_vet_llm_output(out, cname, hard_constraints, exclude_replies=excluded + refused, known_text=known_text, habits=habits, question=last_other)
            if got and not calls_by_name:
                got["reply_cards"] = [c for c in got["reply_cards"] if nickname not in c["text"]]
            return got if got and got["reply_cards"] else None

        def pick(cards: List[Dict[str, Any]], pinned: int = 0) -> List[Dict[str, Any]]:
            """去掉意思重复的，照先后拿 3 条。"""
            return voice.choose(self._pick_distinct_cards(cards, limit=16), last_other, group, pinned=pinned, ask_streak=ask_streak, roomy=bool(coached))

        # 第一条一写完就先送出去，不等三条齐；送出去的那条在最终结果里永远排第一，屏上不会换来换去
        started = time.monotonic()
        first_cards: List[Dict[str, Any]] = []
        first_ms: List[int] = []
        gate = threading.Lock()

        def on_text(partial: str) -> None:
            with gate:  # 两份同时在写，谁先写出像样的就用谁的
                if first_cards:
                    return
                for obj in complete_reply_objects(partial)[:2]:  # 越往后越水，头两句都不行就等写齐
                    early = vet({"replies": [obj]})
                    if early and voice.good_enough_first(early["reply_cards"][0], last_other, group, roomy=bool(coached)):
                        first_cards.append(early["reply_cards"][0])
                        first_ms.append(int((time.monotonic() - started) * 1000))
                        on_first_card(early)
                        return

        def merge(answers: List[Tuple[Optional[Dict[str, Any]], str, str]]) -> Optional[Dict[str, Any]]:
            """两份答案合成一份：局势以想得深的为准；候选一句隔一句，两份的头一句都排在前面。"""
            good = [p for p in (vet(raw) for raw, _, _ in answers) if p]
            if not good:
                return None
            return {**good[0], "reply_cards": [dict(c, _rank=k) for k, row in enumerate(itertools.zip_longest(*(p["reply_cards"] for p in good))) for c in row if c]}

        second: Optional[str] = None
        if self.good_lines is not None and said and not (coached or draft.strip() or user_query.strip()):
            try:
                alike = self.good_lines.nearest(relationship, context_text.split("\n"), ALIKE_SHOTS)
                second = voice.Prompt(str(sys_prompt), [*getattr(sys_prompt, "shots", ()), *(coaching.as_shot(x) for x in reversed(alike))]) if alike else None
            except Exception:
                second = None
        answers = self._ask(sys_prompt, usr_prompt, model, 0.55, 4096, on_text=on_text if on_first_card else None, second=second)
        _, err_code, err_human = answers[0]
        parsed = merge(answers)
        # 手机端最多等 28s、单次模型调用上限 22s：首轮太慢就不再重出，否则手机先超时、结果白跑
        can_retry = time.monotonic() - started <= RETRY_BUDGET_SECONDS

        # 首轮格式坏了或全军覆没（不是密钥/额度/网络问题）时补跑一次
        if parsed is None and can_retry and err_code in ("", "bad_json", "empty", "truncated"):
            can_retry = False
            answers = self._ask(
                sys_prompt, usr_prompt + "\n\n【重出要求】只输出那一个 JSON 对象，严守全部规则。", model, 0.5,
                8192 if err_code == "truncated" else 4096,
            )
            _, err_code, err_human = answers[0]
            parsed = merge(answers)

        # 挑完不够 3 条（撞车、碰雷、编造或太像 AI）：补跑一次
        if parsed and can_retry and len(pick(first_cards + parsed["reply_cards"], len(first_cards))) < 3:
            prev_texts = [c["text"] for c in parsed["reply_cards"]]
            retry_usr = (
                usr_prompt
                + "\n\n【重出要求】上一次这几条不够用，有的太像 AI、有的意思重复、有的编了没说过的事："
                + " / ".join(prev_texts)
                + "。换说法重写 4 条，更短更随口，规则一条都不能破。"
            )
            parsed2 = merge(self._ask(sys_prompt, retry_usr, model, 0.65, 4096))
            if parsed2:
                parsed["reply_cards"] = parsed["reply_cards"] + parsed2["reply_cards"]

        with gate:  # 迟到的那份不能再往屏上塞
            if first_cards:
                if parsed is None:  # 后半截坏了，已经给出去的第一条照样算数
                    parsed = vet({"replies": [first_cards[0]]})
                else:
                    parsed["reply_cards"] = first_cards + parsed["reply_cards"]
            else:
                first_cards.append({})
        first_cards = [c for c in first_cards if c]
        pinned = len(first_cards)
        if parsed and not (draft.strip() or user_query.strip()) and self._lighter(model) != model and len(parsed["reply_cards"]) > 3:
            shown = pick(parsed["reply_cards"], pinned)
            if on_first_card:  # 先摆出来用着，挑好了再换
                on_first_card({**parsed, "reply_cards": shown, "replies": [c["text"] for c in shown]})
            ranked = self._by_vote(self._pick_distinct_cards(parsed["reply_cards"], limit=16), relationship, facts, recent_msgs, model)
            if ranked:
                up = next((c for c in ranked if shown and c["text"] == shown[0]["text"]), None)
                stay = up is not None and ranked[0]["_mark"] - up["_mark"] <= STEADY
                parsed["reply_cards"], pinned = ([up, *(c for c in ranked if c is not up)], 1) if stay else (ranked, 0)
        if parsed:
            parsed["reply_cards"] = pick(parsed["reply_cards"], pinned)
            parsed["replies"] = [c["text"] for c in parsed["reply_cards"]]
            total_ms = int((time.monotonic() - started) * 1000)
            parsed["timing_ms"] = {"first": first_ms[0] if first_ms else total_ms, "total": total_ms}
            self.last_timing_ms, self.last_error = parsed["timing_ms"], ""
            parsed["used_llm"] = True
            parsed["model"] = model
            parsed["skills_used"] = [s["title"] for s in routed_skills]
            return parsed

        reason_code = err_code or "bad_json"
        human_reason = err_human or ("返回格式异常" if answers[0][0] is None else "结果未通过雷区或格式校验")
        self.last_error = human_reason
        return {
            "ok": False,
            "used_llm": False,
            "reason": reason_code,
            "error": f"没生成出来 · 点重试（{human_reason}）",
            "reply_cards": [],
            "replies": [],
            "intimacy_score": None,
            "stage": "",
            "stop_loss_level": 0,
            "analysis": f"没生成出来 · 点重试（{human_reason}）",
            "probe_question": "",
        }

    def _just_used(self, cname: str) -> List[str]:
        """这两个小时里最近用过的两招，新的在前。"""
        if not hasattr(self.store, "list_moves"):
            return []
        now = _dt.datetime.now(_dt.timezone.utc)
        return [r["move"] for r in self.store.list_moves(cname, limit=2) if (_parse_iso(r["sent_at"]) or now) > now - _dt.timedelta(hours=2)]

    def tastes(self, cname: str) -> Dict[str, Tuple[float, int]]:
        """TA 吃哪一套：先把还没下结论的几次看一眼 TA 后来接得怎么样，再算总账。"""
        if not hasattr(self.store, "list_moves"):
            return {}
        rows = self.store.list_moves(cname)
        open_rows = [r for r in rows if r["reward"] is None]
        if open_rows:
            talk = []
            for m in self.store.list_recent_messages(cname, limit=120):
                at = _parse_iso(m.get("created_at"))
                if at:
                    talk.append({**m, "at": at.timestamp()})
            bursts = [len(t) for t in voice_bursts(talk)]
            usual = float(sorted(bursts)[len(bursts) // 2]) if bursts else 8.0
            for r in open_rows:
                sent = _parse_iso(r["sent_at"])
                got = coaching.how_it_landed(sent.timestamp(), talk, usual, time.time()) if sent else -0.0
                if got is not None:
                    r["reward"] = got
                    self.store.set_move_reward(r["id"], got)
        return coaching.taste(rows)

    def open_talk(self, contact_name: str, messages: List[Dict[str, str]], dossier: Optional[Dict[str, Any]], hint: str) -> Dict[str, Any]:
        """隔了一阵没说话，给几句能先开口的。没有教材、没配模型就不写。"""
        if self.playbook is None or not self.playbook.lessons or not self.is_llm_ready():
            return {}
        out = self.generate(contact_name, messages, dossier=dossier, opening=hint)
        # 替你说「票买好了」「我到你楼下了」「我刚吃完」的不要：真发出去就露馅
        cards = [c for c in out.get("reply_cards") or [] if voice._has("question", c["text"]) or not (rapport._CLAIMS_DONE_RE.search(c["text"]) or _MY_WHEREABOUTS_RE.search(c["text"]))]
        return {**out, "reply_cards": cards}

    def review_mine(self, contact_name: str, messages: List[Dict[str, str]], dossier: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        """你自己刚发的那几句，TA 看了会怎么想。两遍看法不一样就当普通话，不出声。"""
        recent = [m for m in (messages or []) if str(m.get("text") or "").strip()][-14:]
        mine = list(itertools.takewhile(lambda m: m.get("role") == "me", reversed(recent)))[::-1]
        said = [str(m["text"]) for m in mine]
        quiet = {"ok": True, "verdict": review.PLAIN, "why": "", "feel": "", "reply_cards": []}
        model = self.fast_model or self.deep_model
        if not said or not review.worth_reviewing(said) or len(mine) == len(recent):  # TA 还没开过口，没有好坏可言
            return quiet
        if not ((self.llm_detailed_fn or self.llm_json_fn) and model):
            return {**quiet, "ok": False}
        relationship, scene = normalize_relationship_and_scene(str((dossier or {}).get("relationship") or ""), str((dossier or {}).get("scene") or ""))
        facts = [str(f).strip() for f in ((dossier or {}).get("facts") or []) if str(f).strip()]
        taboos = [str(c).strip() for c in ((dossier or {}).get("hard_constraints") or []) if str(c).strip()]
        about = about_me(self.store.get_meta("self_profile"))
        context = render_context(recent)
        answers = self._ask(review.system_prompt(relationship, facts, about), review.question(context.split("\n")), model, 0.3, 4096, only_main=True, background=True)
        seen = [review.parse(raw) for raw, _, _ in answers if isinstance(raw, dict)]
        if not seen:
            return {**quiet, "ok": False}
        if seen[0]["verdict"] == review.PLAIN or any(s["verdict"] != seen[0]["verdict"] for s in seen):
            return quiet
        group = voice.scene_group(scene, is_romantic_relationship(relationship, scene))
        known = "\n".join([contact_name, context, *facts, about])
        habits, old = self._typing_habits(contact_name), {_normalize_text_for_match(t) for t in said}
        cards: List[Dict[str, Any]] = []
        for text in (t for row in itertools.zip_longest(*(s["next"] for s in seen)) for t in row if t):
            text = voice.dress(voice.polish(self._clean_reply_text(text)), habits)
            if not text or _normalize_text_for_match(text) in old or any(bad in text for bad in _AI_CLICHE_BANLIST):
                continue
            # 认错要说得出错在哪，长一点没关系；只拦套话、金句、讲道理这些
            stale = set(voice.smell(text, "", group)[1]) & {"金句腔", "安慰套话", "套路话", "书面词", "讲道理", "留了空"}
            if self.violates_fn(text, taboos) or find_fabrication(text, known) or stale or len(text) > 40:
                continue
            cards.append({"id": "", "tag": "救场", "text": text})
        return {"ok": True, **{k: seen[0][k] for k in ("verdict", "why", "feel")}, "reply_cards": self._pick_distinct_cards(cards, limit=3)}

    def generate_for_inbox(self, req: Dict[str, Any]) -> Dict[str, Any]:
        """Adapter matching `LiveInboxManager.reply_generator(req)` signature."""
        cname = str(req.get("person_name") or "对方")
        messages = req.get("messages") if isinstance(req.get("messages"), list) else []
        dossier = req.get("dossier") if isinstance(req.get("dossier"), dict) else None
        if dossier is None:
            dossier = {
                "scene": req.get("scene") or "general",
                "relationship": req.get("relationship") or "普通熟人",
                "hard_constraints": req.get("hard_constraints") or [],
                "facts": req.get("facts") or [],
            }
        return self.generate(
            contact_name=cname,
            messages=messages,
            dossier=dossier,
            tone_hint=str(req.get("tone_hint") or ""),
            draft=str(req.get("draft") or ""),
            user_query=str(req.get("user_query") or ""),
            allow_offline_fallback=False,
            exclude_replies=req.get("exclude_replies") if isinstance(req.get("exclude_replies"), list) else None,
            on_first_card=req.get("on_first_card") if callable(req.get("on_first_card")) else None,
        )

    def _scoped_edit_pairs(self, cname: str, relationship: str) -> List[Dict[str, Any]]:
        """Edits made for this person first, then for people in the same kind of relationship; never borrow across kinds."""
        # 「上次去的是…」是留给他自己填的半句，填完不算改口气
        pairs = [p for p in self.store.list_recent_edit_pairs(limit=60) if not str(p.get("original_candidate") or "").endswith(voice.STARTER)]
        rel_by_name: Dict[str, str] = {}
        if hasattr(self.store, "list_dossiers"):
            for d in self.store.list_dossiers():
                rel_by_name[str(d.get("name") or "").strip()] = normalize_relationship_and_scene(
                    str(d.get("relationship") or ""), str(d.get("scene") or "")
                )[0]
        own = [p for p in pairs if p.get("contact_name") == cname]
        same_kind = [
            p for p in pairs if p.get("contact_name") != cname and rel_by_name.get(p.get("contact_name", "")) == relationship
        ]
        return own + same_kind

    def _own_phrases(self, cname: str, recent_msgs: List[Dict[str, Any]], limit: int = 8) -> List[str]:
        """What the user really typed to this person before. Advisor-written lines do not count as their voice."""
        if not hasattr(self.store, "list_own_phrases"):
            return []
        in_context = {_normalize_text_for_match(m.get("text", "")) for m in recent_msgs}
        out: List[str] = []
        seen: set = set()
        for text in self.store.list_own_phrases(cname, limit=60):
            norm = _normalize_text_for_match(text)
            if not (2 <= len(norm) <= 40) or norm in seen or norm in in_context or "http" in text or text.startswith("["):
                continue
            seen.add(norm)
            out.append(text)
            if len(out) >= limit:
                break
        return out

    def _habit(self, cname: str) -> str:
        """用户怎么打字：先看对这个人的，不够再看对所有人的（那时只看长相）；军师写的不算。"""
        if not hasattr(self.store, "list_own_phrases"):
            return ""
        line = voice.habit_line(self.store.list_own_phrases(cname, limit=120))
        if line or not hasattr(self.store, "list_own_messages_anyone"):
            return line
        return voice.habit_line(self.store.list_own_messages_anyone(), same_person=False)

    def _typing_habits(self, cname: str) -> Dict[str, Any]:
        """标点和用词：对这个人说得够多就看对 TA 的，不够就看平时对所有人的。"""
        if not hasattr(self.store, "list_own_phrases"):
            return {}
        own = self.store.list_own_phrases(cname, limit=120)
        if len(own) < 30 and hasattr(self.store, "list_own_messages_anyone"):
            own = self.store.list_own_messages_anyone()
        return voice.typing_habits(own)

    def _build_system_prompt(
        self,
        scene: str,
        relationship: str,
        romantic_ok: bool,
        facts: List[str],
        routed_skills: List[Dict[str, str]],
        style_rules: List[str],
        edit_pairs: List[Dict[str, str]],
        self_profile: Any,
        tone_hint: str,
        own_phrases: Optional[List[str]] = None,
        wants_answer: bool = False,
        habit: str = "",
        coached: Optional[Dict[str, Any]] = None,
        remembered: Sequence[str] = (),
    ) -> str:
        group = voice.scene_group(scene, romantic_ok)
        aim = [voice.AIM] if group in voice.WANT_FIRST_GROUPS else []
        parts = [voice.INTRO, voice.relation_rule(relationship, group), *aim, voice.STYLE, voice.NO_FABRICATION]
        if coached:
            parts += coaching.system_lines(coached)
        if facts:
            parts.append(f"关于 TA 的事（是 TA 的，不是你的）：{'；'.join(facts[:8])}")
        if remembered:
            parts.append(remember.line(remembered))
        me = about_me(self_profile)
        if me:
            parts.append(f"关于你自己（TA 问到就照实说，没问别硬塞）：{me}")
        if habit:
            parts.append(habit)
        if style_rules:
            parts.append("用户真实口癖规则（务必遵守）：" + "；".join(style_rules))
        if own_phrases:
            parts.append("用户本人对这个人说过的原话（学口气、长短和用词，别照抄内容）：" + " / ".join(own_phrases))
        if edit_pairs:
            ep_str = " | ".join(
                f"原「{e['original_candidate'][:24]}」→用户"
                + ("整句重写成" if is_full_rewrite(e["original_candidate"], e["final_sent_text"]) else "改为")
                + f"「{e['final_sent_text'][:24]}」"
                for e in edit_pairs[:3]
            )
            parts.append(f"用户最近真实改写样本（优先模仿改后口吻）：{ep_str}")
        tactics = [t for t in (voice.tactic_only(s.get("cue", "")) for s in routed_skills) if t]
        if tactics:
            parts.append("这种情况的思路（只借思路，别学它的措辞）：" + "；".join(tactics))
        if tone_hint and tone_hint in _TONE_HINT_PROMPTS:
            parts.append(f"本轮语气指令：{_TONE_HINT_PROMPTS[tone_hint]}")
        elif tone_hint:
            parts.append(f"本轮语气指令：{tone_hint[:60]}")

        parts.append(voice.OUTPUT)
        if wants_answer:
            parts.append('这次多一个字段 "answer"，放在 replies 后面：先正面回答用户的私密诉求，2~4 句大白话，讲清为什么和怎么做。')
        return voice.Prompt("\n".join(parts), [*voice.special_turns(group), *coaching.shots(coached)] if coached else voice.shot_turns(group))

    @staticmethod
    def _build_user_prompt(
        cname: str,
        context_text: str,
        said: Sequence[str],
        draft: str,
        user_query: str,
        exclude_replies: Optional[List[str]] = None,
        my_turn_done: bool = False,
        hard_constraints: Sequence[str] = (),
        want_first: bool = False,
        mine: str = "",
        coached: Optional[Dict[str, Any]] = None,
        opening: bool = False,
    ) -> str:
        lines = [f"聊天对象：{cname}"]
        if context_text:
            lines.append(f"最近微信记录：\n{context_text}")
        if opening:
            lines.append(coaching.OPEN_FIRST)
        elif my_turn_done:
            lines.append(voice.I_SPOKE_LAST)
        elif said:
            lines.append(voice.incoming(said))
            blind = voice.unseen(said)
            if blind:
                lines.append(blind)
            asked = "\n".join(said)
            if voice.is_asking_me(asked) and voice._has("asks_open", asked):
                lines.append(voice.ASKED_OPEN)
            if want_first and voice.is_dodging(said, mine):
                lines.append(voice.DODGED)
            elif want_first and voice.is_asking_me(asked):
                lines.append(voice.ASKED)
            elif want_first and voice.is_lull(said, mine):
                lines.append(voice.LULL)
        if draft.strip():
            lines.append(f"用户输入框当前草稿：{draft.strip()}")
            lines.append("analysis 写 TA 收到这句草稿会怎么想，10 字以内的大白话，比如「有点像审问」「挺好，直接发」。")
        if user_query.strip():
            lines.append(f"用户私密诉求：{user_query.strip()}")
        if exclude_replies:
            lines.append("禁止重复以下旧候选（请换全新角度与表达）：" + " / ".join(exclude_replies[:6]))
        if hard_constraints:  # 放在最后面：隔着一长串范例，写在开头容易被忘
            lines.append(voice.TABOO.replace("{taboo}", "；".join(hard_constraints)))
        if coached:
            lines += [x for x in (coaching.user_line(coached), voice.TAIL_OPENING if opening else voice.TAIL_COACHED) if x]
        else:
            lines.append(voice.TAIL_SOCIAL if want_first and not my_turn_done else voice.TAIL)
        return "\n".join(lines)

    def _parse_and_vet_llm_output(
        self,
        raw: Optional[Dict[str, Any]],
        cname: str,
        hard_constraints: List[str],
        exclude_replies: Optional[List[str]] = None,
        known_text: Optional[str] = None,
        habits: Optional[Dict[str, Any]] = None,
        question: str = "",
    ) -> Optional[Dict[str, Any]]:
        if not isinstance(raw, dict):
            return None
        raw_items = raw.get("replies")
        if not isinstance(raw_items, list) or not raw_items:
            return None

        excluded_norms = {_normalize_text_for_match(x) for x in (exclude_replies or []) if str(x).strip()}
        cards: List[Dict[str, Any]] = []
        seen_norm: set = set()
        for idx, item in enumerate(raw_items[:10]):
            if isinstance(item, str):
                tag = f"方案{idx + 1}"
                txt = item
            elif isinstance(item, dict):
                tag = str(item.get("tag") or f"方案{idx + 1}").strip()[:12]
                txt = str(item.get("text") or "").strip()
            else:
                continue
            txt = voice.dress(voice.polish(self._clean_reply_text(txt)), habits)
            if not txt:
                continue
            if any(bad in txt for bad in _AI_CLICHE_BANLIST):
                continue
            if self.violates_fn(txt, hard_constraints):
                continue
            if known_text is not None and find_fabrication(txt, known_text, question):
                continue
            norm = _normalize_text_for_match(txt)
            if not norm or norm in seen_norm or norm in excluded_norms:
                continue
            seen_norm.add(norm)
            cid = "cand_" + hashlib.sha1(f"{cname}|{txt}".encode("utf-8", errors="ignore")).hexdigest()[:8]
            cards.append({"id": cid, "tag": tag, "text": txt, "twin_predicted_reply": "", "_order": idx})

        if not cards:
            return None

        try:
            score_val = raw.get("intimacy_score")
            intimacy = max(0, min(100, int(score_val))) if score_val is not None else None
        except Exception:
            intimacy = None
        try:
            stop_loss = max(0, min(3, int(raw.get("stop_loss_level") or 0)))
        except Exception:
            stop_loss = 0
        stage = str(raw.get("stage") or "").strip()[:10]
        if stage in _STAGE_NAMES:
            stage = _STAGE_NAMES[stage]

        return {
            "ok": True,
            "reply_cards": cards,
            "replies": [c["text"] for c in cards],
            "intimacy_score": intimacy,
            "stage": stage,
            "stop_loss_level": stop_loss,
            "analysis": str(raw.get("analysis") or "").strip()[:80],
            "probe_question": str(raw.get("probe_question") or "").strip()[:60],
            # 回复里用 || 分气泡，写给用户看的长回答里不该出现
            "answer": re.sub(r"\s*\|\|\s*", "\n", str(raw.get("answer") or raw.get("analysis") or "")).strip()[:600],
        }

    @staticmethod
    def _clean_reply_text(text: str) -> str:
        s = str(text or "").strip()
        s = re.sub(r"^(?:\d+[.、)）]\s*)", "", s).strip()
        s = s.strip('"\'“”「」')
        if len(s) > 1 and s.endswith("。") and not s.endswith("。。"):
            s = s[:-1].strip()
        return s[:120]
