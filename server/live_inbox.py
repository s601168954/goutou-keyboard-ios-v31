"""Goutou OS v5.0.20 · Zero-Screenshot Multi-Contact Live Inbox, Contact Canonicalization & Resident Reply Engine.

Pure Python 3.9+ stdlib implementation (zero pip dependencies):
- Tracks active WeChat contacts simultaneously with fuzzy sequence-aligned incremental merging
- Contact kind classification (`person / group / service / unknown`) before stripping `(count)` suffixes
- Strict auto-generation gate (`person` only + dossier or persisted user focus)
- Strict focus priority: user pin > followed contact new message > desktop open chat (never steals active pin)
- Fingerprint-verified candidate validity with mid-flight discard & single reschedule + `reply_state`
"""

from __future__ import annotations

import collections
import datetime as _dt
import difflib
import hashlib
import itertools
import re
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    from server.reply_engine import _strip_contact_decorations, canonicalize_contact_name
    from server.wechat_companion import classify_contact_kind
    from server.playbook import MOVES, time_hint
    from server.window_eyes import SAME_FACE, face_gap
except ImportError:
    from playbook import MOVES, time_hint
    from reply_engine import _strip_contact_decorations, canonicalize_contact_name
    from wechat_companion import classify_contact_kind
    from window_eyes import SAME_FACE, face_gap


_MSG_NORM_RE = re.compile(r"[\s，。！？、；：,.!?;:'\"“”‘’（）()\[\]【】~～…·\-—]+")
_PREVIEW_ELLIPSIS_RE = re.compile(r"(?:\.{2,}|…+|⋯+|·\.{1,}|。\.{1,})\s*$")


AUTO_RELATION = "自动判断"  # 你在键盘里点了「自动判断」：之前手动标的作废，App 里的旧标签也不算
DEFAULT_RELATIONS = ("", "普通熟人", "其他", "未知", "熟悉中", AUTO_RELATION)


def _plain_relation(dossier: Optional[Dict[str, Any]]) -> str:
    rel = str((dossier or {}).get("relationship") or "").strip()
    return "" if rel in DEFAULT_RELATIONS else rel


def normalize_contact_name(raw: str) -> str:
    """Strip trailing timestamps, ellipsis markers, unread counts, and group counts."""
    cleaned, _ = _strip_contact_decorations(raw)
    return cleaned


def _normalize_msg_text(text: str) -> str:
    s = str(text or "").strip().lower()
    norm = _MSG_NORM_RE.sub("", s)
    if norm:
        return norm
    return re.sub(r"\s+", "", s)


# 列表里只写「[图片]」，窗口里抠得到图：说的是同一条
_MEDIA_RE = re.compile(r"^\[(?:图片|动画表情|表情包?|照片|截图|聊天截图|视频|链接|小程序|文件|位置|红包|转账|聊天记录|名片|音乐|视频号|直播)\]")
_KEEP_FIELDS = ("created_at", "kind", "image", "note", "quote", "cut", "clip", "unsaved")
UNKNOWN = "unknown"  # 列表里看到一句新话，说不准是谁说的


def is_picture(m: Dict[str, Any]) -> bool:
    return m.get("kind") == "image" or bool(_MEDIA_RE.match(str(m.get("text") or "")))


def same_picture(a: str, b: str, cut: bool = False) -> bool:
    """两张图的指纹是不是同一张。露出一半的图下半截会变，只比宽度。"""
    if a == b:
        return True
    try:
        (ha, sa), (hb, sb) = a.split("-"), b.split("-")
        if cut:
            return abs(int(sa.split("x")[0]) - int(sb.split("x")[0])) <= 1
        near = all(abs(int(x) - int(y)) <= 1 for x, y in zip(sa.split("x"), sb.split("x")))
        return near and bin(int(ha, 16) ^ int(hb, 16)).count("1") <= 8
    except ValueError:
        return False


def _role_of(m: Dict[str, Any]) -> str:
    role = str(m.get("role", "other")).lower()
    return role if role in ("me", UNKNOWN) else "other"


def _as_message(m: Dict[str, Any]) -> Dict[str, Any]:
    item = {"role": _role_of(m), "text": str(m.get("text", "")).strip()[:400]}
    item.update({k: m[k] for k in _KEEP_FIELDS if m.get(k)})
    return item


def shown_text(m: Dict[str, Any]) -> str:
    """给军师和手机看的文字：图片换成看到的内容，引用了哪句也带上。"""
    text = str(m.get("note") or m.get("text") or "").strip()
    return f"{text}（在回：{m['quote']}）" if m.get("quote") else text


def _messages_similar(a: Dict[str, Any], b: Dict[str, Any], threshold: float = 0.85, any_picture: bool = False) -> bool:
    ra, rb = _role_of(a), _role_of(b)
    if ra != rb and UNKNOWN not in (ra, rb):
        return False
    pa, pb = is_picture(a), is_picture(b)
    if pa or pb:
        if any_picture:  # 动图每一帧都不一样：位置对得上就算同一张
            return pa and pb
        ka, kb = str(a.get("image") or ""), str(b.get("image") or "")
        return pa and pb and (not ka or not kb or same_picture(ka, kb, bool(a.get("cut") or b.get("cut"))))
    na = _normalize_msg_text(a.get("text", ""))
    nb = _normalize_msg_text(b.get("text", ""))
    if not na or not nb:
        return False
    if na == nb:
        return True
    if a.get("clip") or b.get("clip"):  # 列表里只露出前半句
        short, full = sorted((na, nb), key=len)
        if len(short) >= 4 and difflib.SequenceMatcher(None, short, full[: len(short)]).ratio() >= threshold:
            return True
    return difflib.SequenceMatcher(None, na, nb).ratio() >= threshold


def _absorb(old: Dict[str, Any], new: Dict[str, Any]) -> None:
    """同一条消息又看到一次：留更全的字、更清楚的图，说不准是谁说的这下也知道了。"""
    if is_picture(old):
        seen = old.get("note") or (old["text"] if re.match(r"^\[(?!图片\]|动画表情\]|表情\])", old["text"]) else "")
        if new.get("image") and (not old.get("image") or (old.get("cut") and not new.get("cut"))):
            old.pop("cut", None)
            old.pop("note", None)
            old.update({k: new[k] for k in ("image", "kind", "cut", "text") if new.get(k)})
        if new.get("note") or seen:
            old["note"] = new.get("note") or seen
    else:
        old["text"] = _pick_better_text(old["text"], new["text"])
        if old.get("clip") and not new.get("clip"):
            old.pop("clip")
    if _role_of(old) == UNKNOWN:
        old["role"] = _role_of(new)
    for k in ("quote", "created_at"):
        if new.get(k) and not old.get(k):
            old[k] = new[k]


def _pick_better_text(old_text: str, new_text: str) -> str:
    old_s = str(old_text or "").strip()
    new_s = str(new_text or "").strip()
    if not old_s:
        return new_s
    if not new_s:
        return old_s
    n_old = _normalize_msg_text(old_s)
    n_new = _normalize_msg_text(new_s)
    if len(n_new) != len(n_old):
        return new_s if len(n_new) > len(n_old) else old_s
    if len(new_s) != len(old_s):
        return new_s if len(new_s) > len(old_s) else old_s
    return old_s


def _is_preview_redundant_with_last(
    preview: str,
    role: str,
    last_msg: Optional[Dict[str, str]],
) -> bool:
    """Return True if a left-pane preview duplicates or is a truncated prefix of the last chat message."""
    prev_raw = str(preview or "").strip()
    if not prev_raw:
        return True
    if not last_msg:
        return False
    last_text = str(last_msg.get("text", "")).strip()
    if not last_text:
        return False

    prev_stripped = _PREVIEW_ELLIPSIS_RE.sub("", prev_raw).strip()
    np = _normalize_msg_text(prev_stripped)
    nl = _normalize_msg_text(last_text)
    if not np:
        return True
    if np == nl:
        return True
    if len(np) >= 2 and nl.startswith(np):
        return True
    if _messages_similar({"role": role, "text": prev_stripped}, last_msg):
        return True
    # Left session previews often omit "你:" for self messages; if text matches with >=0.85, treat as same
    if len(np) >= 4 and difflib.SequenceMatcher(None, np, nl).ratio() >= 0.85:
        return True
    return False


# 加好友时微信自动带的话，谁的聊天里都有，不能拿来认人
_STOCK_LINE_RE = re.compile(r"朋友验证|以上是打招呼|开始聊天|^(?:你好|您好|在吗|嗯+|好的?|哈+)$")


def _tells_apart(text: str) -> bool:
    """这句话够不够特别，能拿来认人。「好的」「[图片]」谁都会发。"""
    return len(_normalize_msg_text(text)) >= 4 and not _MEDIA_RE.match(str(text)) and not _STOCK_LINE_RE.search(str(text).strip())


def same_talk(old: Sequence[Dict[str, Any]], new: Sequence[Dict[str, Any]]) -> Tuple[int, int]:
    """两段聊天里有几句是同一句（谁说的也一样）、一共多少字。"""
    def lines(ms: Sequence[Dict[str, Any]]) -> "collections.Counter[Tuple[str, str]]":
        return collections.Counter(
            (_role_of(m), _normalize_msg_text(m.get("text", "")))
            for m in ms
            if _role_of(m) != UNKNOWN and not is_picture(m) and not _STOCK_LINE_RE.search(str(m.get("text") or "").strip())
        )

    both = lines(old) & lines(new)
    return sum(both.values()), sum(len(text) * n for (_, text), n in both.items())


def merge_incremental_messages(
    existing: List[Dict[str, str]],
    incoming: List[Dict[str, str]],
    max_messages: int = 30,
) -> Tuple[List[Dict[str, str]], int]:
    """Fuzzy sequence-aligned incremental message merge (similarity >= 0.85).

    Properties:
    - Normalizes punctuation/whitespace and aligns sequences with >= 0.85 similarity, keeping the longer/more complete text.
    - Never appends when the incoming screen lands in the middle of history (user scrolling up).
    - Preserves genuine consecutive duplicate messages (e.g. two separate "哈哈").
    Returns `(merged_messages, newly_added_count)`.
    """
    clean_in = [_as_message(m) for m in incoming or [] if isinstance(m, dict) and str(m.get("text", "")).strip()]

    if not clean_in:
        return [dict(m) for m in existing][-max_messages:], 0
    if not existing:
        trimmed = clean_in[-max_messages:]
        return trimmed, len(trimmed)

    got = _line_up(existing, clean_in, max_messages, any_picture=False)
    if got is None and any(is_picture(m) for m in clean_in):
        got = _line_up(existing, clean_in, max_messages, any_picture=True)
    if got is not None:
        return got
    merged = ([_as_message(m) for m in existing] + clean_in)[-max_messages:]
    return merged, len(clean_in)


def _line_up(
    existing: List[Dict[str, Any]], clean_in: List[Dict[str, Any]], max_messages: int, any_picture: bool
) -> Optional[Tuple[List[Dict[str, Any]], int]]:
    """这一屏和记着的聊天对上头，只把新的接在后面。一句都对不上返回 None。"""
    def alike(a: Dict[str, Any], b: Dict[str, Any]) -> bool:
        return _messages_similar(a, b, any_picture=any_picture)

    out = [_as_message(m) for m in existing]  # 时间也留着，军师才看得出隔了多久
    m_len = len(out)
    n_len = len(clean_in)

    # 1. Contiguous fuzzy match anywhere inside existing (covers unchanged screen AND scrolling up inside history)
    if n_len <= m_len:
        for start in range(m_len - n_len, -1, -1):
            if all(alike(out[start + j], clean_in[j]) for j in range(n_len)):
                for j in range(n_len):
                    _absorb(out[start + j], clean_in[j])
                return out[-max_messages:], 0

    # 2. Longest suffix(existing) == prefix(incoming) fuzzy overlap
    max_k = min(m_len, n_len)
    for k in range(max_k, 0, -1):
        if all(alike(out[m_len - k + j], clean_in[j]) for j in range(k)):
            for j in range(k):
                _absorb(out[m_len - k + j], clean_in[j])
            to_append = clean_in[k:]
            if not to_append:
                return out[-max_messages:], 0
            merged = (out + to_append)[-max_messages:]
            return merged, len(to_append)

    # 3. Scrollback showing earlier history + overlapping middle of existing (tail lands strictly before existing[-1])
    if n_len >= 2:
        for k in range(min(m_len, n_len), 1, -1):
            tail_in = clean_in[n_len - k :]
            for pos in range(0, m_len - k):  # strictly pos + k < m_len
                if all(alike(out[pos + j], tail_in[j]) for j in range(k)):
                    for j in range(k):
                        _absorb(out[pos + j], tail_in[j])
                    return out[-max_messages:], 0

    # 4. Monotonic subsequence alignment (handles occasional single OCR dropped line without breaking consecutive duplicates)
    if n_len >= 2:
        matched_pairs: List[Tuple[int, int]] = []  # (out_idx, in_idx)
        search_from = 0
        for j, inc in enumerate(clean_in):
            for i in range(search_from, m_len):
                if alike(out[i], inc):
                    matched_pairs.append((i, j))
                    search_from = i + 1
                    break
        if len(matched_pairs) >= 2:
            last_out_i, last_in_j = matched_pairs[-1]
            for oi, ij in matched_pairs:
                _absorb(out[oi], clean_in[ij])
            # If the last incoming item aligned strictly before the tail of history, user scrolled up -> do not append
            if last_in_j == n_len - 1 and last_out_i < m_len - 1:
                return out[-max_messages:], 0
            if last_out_i == m_len - 1:
                to_append = clean_in[last_in_j + 1 :]
                if not to_append:
                    return out[-max_messages:], 0
                merged = (out + to_append)[-max_messages:]
                return merged, len(to_append)

    return None


_CHAT_TIME_RE = re.compile(
    r"^(?:(?:(\d{4})年)?(\d{1,2})月(\d{1,2})日|(\d{2,4})/(\d{1,2})/(\d{1,2})|(昨天|前天)|(?:星期|周)([一二三四五六日天]))?\s*(凌晨|早上|上午|中午|下午|晚上)?\s*(\d{1,2})\s*[:：]\s*(\d{2})$"
)


def parse_chat_time(label: Any, now: float) -> Optional[float]:
    """聊天窗口中间那行时间（昨天 21:30、星期三 08:05、12月28日 21:30）→ 时间戳。看不懂返回 None。"""
    m = _CHAT_TIME_RE.match(str(label or "").strip())
    if not m:
        return None
    year, month, day, y2, mo2, d2, near, week, part, hour, minute = m.groups()
    today = _dt.datetime.fromtimestamp(now)
    h, mi = int(hour), int(minute)
    if part in ("下午", "晚上") and h < 12:
        h += 12
    if h > 23 or mi > 59:
        return None
    base = today
    try:
        if month:
            base = today.replace(month=int(month), day=int(day), year=int(year or today.year))
        elif y2:
            base = today.replace(month=int(mo2), day=int(d2), year=int(y2) + (2000 if len(y2) == 2 else 0))
        elif near:
            base = today - _dt.timedelta(days={"昨天": 1, "前天": 2}[near])
        elif week:
            base = today - _dt.timedelta(days=(today.weekday() - "一二三四五六日".index(week.replace("天", "日"))) % 7 or 7)
        at = base.replace(hour=h, minute=mi, second=0, microsecond=0)
        if at.timestamp() > now + 60:  # 没写年份的去年日期；刚过零点时窗口里还是昨天的钟点
            at = at.replace(year=at.year - 1) if month and not year else at - _dt.timedelta(days=1)
    except ValueError:
        return None
    return at.timestamp()


def stamp_messages(messages: Sequence[Dict[str, Any]], now: float) -> List[Dict[str, Any]]:
    """给每句话补上它真正的时间：窗口里写着 10 分钟以前的，就不能算成刚刚说的。"""
    out: List[Dict[str, Any]] = []
    for i, m in enumerate(messages):
        item = {k: v for k, v in m.items() if k != "time_label"}
        at = parse_chat_time(m.get("time_label"), now)
        if at is not None and now - at > 600:
            item["created_at"] = _dt.datetime.fromtimestamp(at + min(i, 59) * 0.5, _dt.timezone.utc).isoformat()
        out.append(item)
    return out


def parse_iso_time(value: Any) -> Optional[float]:
    try:
        return _dt.datetime.fromisoformat(str(value)).timestamp() if value else None
    except ValueError:
        return None


def list_age_days(label: Any, now: float) -> int:
    """会话列表右上角的时间是几天前：09:25 → 0，昨天 → 1，星期三、12/20 按日子算。看不懂当今天。"""
    text = re.sub(r"\s+", "", str(label or ""))
    today = _dt.date.fromtimestamp(now)
    for word, days in (("昨天", 1), ("前天", 2)):
        if word in text:
            return days
    m = re.search(r"(?:星期|周)([一二三四五六日天])", text)
    if m:
        return (today.weekday() - "一二三四五六日".index(m.group(1).replace("天", "日"))) % 7 or 7
    m = re.search(r"(?:(\d{2,4})[/年-])?(\d{1,2})[/月-](\d{1,2})", text)
    if m:
        year = int(m.group(1)) + (2000 if len(m.group(1)) == 2 else 0) if m.group(1) else today.year
        try:
            day = _dt.date(year, int(m.group(2)), int(m.group(3)))
            if day > today and not m.group(1):
                day = day.replace(year=year - 1)
            return max(0, (today - day).days)
        except ValueError:
            return 0
    return 0


def parse_list_time(label: Any, now: float) -> float:
    """会话列表右上角的时间 → 时间戳（只精确到分钟，取那一分钟的末尾）。看不懂就当是刚刚。"""
    text = re.sub(r"\s+", "", str(label or "")).replace("：", ":")
    if not text or text == "刚刚":
        return now
    m = re.fullmatch(r"(昨天|前天)?(\d{1,2}):(\d{2})", text)
    if m and int(m.group(2)) < 24 and int(m.group(3)) < 60:
        day = _dt.datetime.fromtimestamp(now) - _dt.timedelta(days={"昨天": 1, "前天": 2}.get(m.group(1) or "", 0))
        ts = day.replace(hour=int(m.group(2)), minute=int(m.group(3)), second=59, microsecond=0).timestamp()
        # 列表上的时间比现在还晚：刚过零点，列表还没刷新
        return ts if ts <= now + 60 else ts - 86400
    return now - 2 * 86400 if re.search(r"昨天|前天|星期|周|/|月", text) else now


def compute_thread_fingerprint(contact_name: str, messages: List[Dict[str, str]]) -> str:
    payload = contact_name + "\n" + "\n".join(
        f"{m.get('role', 'other')}:{_normalize_msg_text(m.get('text', ''))}{m.get('image') or ''}" for m in messages[-12:]
    )
    return hashlib.sha1(payload.encode("utf-8", errors="ignore")).hexdigest()[:16]


def _merge_contact_kind(existing_kind: str, incoming_kind: str, has_dossier: bool, raw_name: str = "") -> str:
    # A contact with a dossier is a person unless the NAME itself says group; a `xxx: yyy` preview is not enough.
    if has_dossier and classify_contact_kind(raw_name) != "group":
        return "person"
    if "group" in (existing_kind, incoming_kind):
        return "group"
    if "service" in (existing_kind, incoming_kind):
        return "service"
    if "person" in (existing_kind, incoming_kind):
        return "person"
    return incoming_kind or existing_kind or "unknown"


class LiveInboxManager:
    """Thread-safe multi-contact live inbox with strict focus rules, contact classification, and valid reply prefetch."""

    def __init__(
        self,
        store: Any,
        reply_generator: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        feedback_reconciler: Optional[Any] = None,
        max_contacts: int = 60,
    ) -> None:
        self.store = store
        self.reply_generator = reply_generator
        self.feedback_reconciler = feedback_reconciler
        self.max_contacts = max_contacts
        self._lock = threading.Lock()
        self._revision: int = 0
        self._threads: Dict[str, Dict[str, Any]] = {}
        self._active_contact: Optional[str] = None
        self._pinned_contact: Optional[str] = None
        self._pinned_until: float = 0.0
        self._user_focused_contacts: set = set()
        self._in_flight_reply_fps: set = set()
        self._partial_reply_fps: set = set()  # 第一条已到、其余还在写；只在内存里，重启后不会卡在“生成中”
        self._companion_status: Dict[str, Any] = {
            "running": False,
            "state": "idle",
            "detail": "尚未收到 PC 微信伴侣心跳（启动伴侣后即可零截屏自动追焦）",
            "wechat_version": "",
            "last_seen_at": "",
            "tracked_contacts": 0,
        }
        self._unread_cleared_log: List[Dict[str, Any]] = []
        # 手机刚读过谁（电脑上 TA 的红点自己消失了）：(名字, 时刻)。准不准由后台自己对答案，见 `_confirm_contact_locked`
        self._read_on_phone: Optional[Tuple[str, float]] = None
        self._read_signal_score: Dict[str, int] = {"hit": 0, "miss": 0}
        self._last_watch_ts: float = 0.0
        self._expect_mine: Dict[str, Tuple[str, float]] = {}
        self._phone_in: Tuple[str, float, float] = ("", 0.0, 0.0)  # 手机键盘停在谁的聊天里、从什么时候起、最近一次来问
        self._seen_unknown: Dict[str, float] = {}  # 说不准是谁说的那句，什么时候看到的
        self._typing: Dict[str, float] = {}  # 电脑窗口标题写着「对方正在输入」
        self.auto_open = True  # 电脑自动点开你在手机上正聊的人；App 里能关
        self.can_open: Callable[[], bool] = lambda: False  # 电脑这会儿点不点得了，由伴侣告诉
        self.on_phone_moved: Callable[[], None] = lambda: None  # 手机换人了：叫醒伴侣，别等下一轮
        self._pc_open = ("", "")  # 电脑上开着谁的聊天：（名字，窗口上写的原名）
        self._picked: Tuple[str, float] = ("", 0.0)  # 你亲手选的、或用键盘回过的人
        self._opened: Tuple[str, float, float] = ("", 0.0, 0.0)  # 替你点开过谁：（名字，那次手机会话，点的时刻）
        self._open_wait: Dict[str, Tuple[int, float]] = {}  # 没点成：（几次，到什么时候再试）
        self._home = ""  # 替你点开之前，电脑上开着的是谁
        self._last_open_result = ""
        self._people_at = 0.0  # 上次翻完会话列表是什么时候
        self._people_again = 0.0  # 翻到一半被打断，到这时候再来
        self._phone_seen = 0.0  # 手机键盘最近一次来问
        self._began = time.time()
        self._phone_came = 0.0  # 这次是什么时候打开键盘的
        self.reviewer: Optional[Callable[..., Dict[str, Any]]] = None  # 点评你自己发的那句；由服务端装上
        self.review_on = True  # App 里能关
        self.opener_writer: Optional[Callable[..., Dict[str, Any]]] = None  # 隔了一阵没说话，写几句能先开口的；由服务端装上
        self._opening_now: set = set()
        self._reviewing: set = set()
        self.pictures: Any = None  # 看图模块，由服务端装上；没有就当看不见图
        self.get_picture: Callable[[str], Any] = lambda key: None
        self._last_incoming: Dict[str, float] = {}
        self._healed: set = set()  # 已经把历史里的脏名字并回来的真名
        self._duplicate_names: Dict[str, float] = {}
        self._renamed: Dict[str, str] = {}  # 你改过备注的人：老名字（小写）→ 现在叫什么
        self.look_again_until = 0.0  # 画面没变也要再看，看到这时候
        self.rapport: Any = None  # 你俩走到哪一步；由服务端装上，单测里可以没有
        self._restore_from_store()

    def _restore_from_store(self) -> None:
        try:
            log = self.store.get_meta("unread_cleared_log_v1")
            if isinstance(log, list):
                self._unread_cleared_log = [x for x in log if isinstance(x, dict)][-200:]
            score = self.store.get_meta(self._READ_SIGNAL_KEY)
            if isinstance(score, dict):
                self._read_signal_score = {k: int(score.get(k) or 0) for k in ("hit", "miss")}
        except Exception:
            pass
        try:
            self._renamed = {str(k): str(v) for k, v in (self.store.get_meta(self.RENAMED_KEY) or {}).items()}
        except Exception:
            pass
        try:
            self.auto_open = self.store.get_meta(self.AUTO_OPEN_KEY) is not False
            self.review_on = self.store.get_meta(self.REVIEW_KEY) is not False
        except Exception:
            pass
        try:
            saved = self.store.get_meta("live_inbox_v1")
            if isinstance(saved, dict):
                self._revision = int(saved.get("revision", 0) or 0)
                self._active_contact = saved.get("active_contact")
                for fc in saved.get("user_focused_contacts") or []:
                    fs = str(fc or "").strip()
                    if fs:
                        self._user_focused_contacts.add(fs)
                raw_threads = saved.get("threads") or {}
                if isinstance(raw_threads, dict):
                    for k, v in raw_threads.items():
                        if isinstance(v, dict) and v.get("contact_name"):
                            v.setdefault("kind", classify_contact_kind(str(v.get("contact_name", "")), str(v.get("latest_preview", ""))))
                            v.setdefault("user_focused", str(k) in self._user_focused_contacts)
                            v.setdefault("last_reply_error_fp", "")
                            v.setdefault("last_reply_error", "")
                            v.setdefault("born", 0.0)  # 早就认识
                            if v.get("user_focused"):
                                self._user_focused_contacts.add(str(k))
                            self._threads[str(k)] = v
        except Exception:
            pass

    def _persist_locked(self) -> None:
        try:
            ordered = sorted(  # 群再吵，也不能把你跟进的人挤掉
                self._threads.items(),
                key=lambda kv: (kv[0] in self._user_focused_contacts, kv[1].get("kind") == "person", float(kv[1].get("last_activity_ts", 0.0))),
                reverse=True,
            )[: self.max_contacts]
            self._threads = dict(ordered)
            self.store.set_meta(
                "live_inbox_v1",
                {
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "user_focused_contacts": sorted(self._user_focused_contacts),
                    "threads": self._threads,
                },
            )
        except Exception:
            pass

    def _resolve_contact_name_locked(self, raw: str, on_screen: Sequence[str] = (), on_window: bool = False) -> str:
        """名字对回是谁。手机、档案里可能还是老备注，要换成现在的；窗口上写的（`on_window`）就是现在的。"""
        raw_str = str(raw or "").strip()
        base = normalize_contact_name(raw_str)
        if not base:
            return ""
        if not on_window and base not in self._threads and self._renamed.get(base.lower()) in self._threads:
            return self._renamed[base.lower()]
        known_names: List[str] = []
        try:
            for d in self.store.list_dossiers():
                n = normalize_contact_name(d.get("name", ""))
                if n:
                    known_names.append(n)
        except Exception:
            pass
        known_names.extend(self._threads.keys())
        alias_map = {}
        try:
            if hasattr(self.store, "list_contact_aliases"):
                alias_map = self.store.list_contact_aliases()
        except Exception:
            pass
        # Pass raw_str so trailing ellipsis truncation can merge onto a unique full known name
        resolved = canonicalize_contact_name(raw_str, known_names, alias_map=alias_map, on_screen=on_screen)
        if resolved and resolved.lower() != base.lower() and hasattr(self.store, "upsert_contact_alias"):
            try:
                self.store.upsert_contact_alias(base, resolved)
            except Exception:
                pass
        return resolved

    # ---- 改了备注，还是同一个人

    RENAMED_KEY = "renamed_people_v1"
    JUST_GONE = 30.0  # 老名字刚刚还在列表里，眨眼变成了新名字

    def _seen_as_locked(
        self, raw_name: str, on_screen: Sequence[str], face: str = "", preview: str = "", messages: Sequence[Dict[str, Any]] = (), now: float = 0.0
    ) -> str:
        """窗口上这个名字是谁。冒出没见过的名字时，先看是不是老朋友改了备注；是就把 TA 的一切挪到新名字下面。"""
        cname = self._resolve_contact_name_locked(raw_name, on_screen, on_window=True)
        if not cname:
            return ""
        now = now or time.time()
        old = self._who_was_it_locked(cname, on_screen, face, preview, messages, now)
        if old:
            self._rename_person_locked(old, cname)
        self._note_face_locked(self._threads.get(cname), face, now)
        return cname

    def _note_face_locked(self, thread: Optional[Dict[str, Any]], face: str, now: float) -> None:
        if thread is not None:
            thread.setdefault("born", now)
            thread["seen"] = now
            thread.pop("gone", None)
            if face:
                thread["face"] = face
            if now - thread["born"] > 60 and self._renamed.pop(thread["contact_name"].lower(), ""):
                self.store.set_meta(self.RENAMED_KEY, self._renamed)  # 老备注给了别人：以后说这个名字就是指新的这位

    def _who_was_it_locked(
        self, new: str, on_screen: Sequence[str], face: str, preview: str, messages: Sequence[Dict[str, Any]], now: float
    ) -> str:
        """这个新名字以前叫什么；真是新的人、或者拿不准，返回空。认错人比多出一个名字严重得多。"""
        fresh = self._threads.get(new)
        born = float(fresh.get("born") or 0.0) if fresh else now
        if fresh and (not born or now - born > 7 * 86400 or fresh.get("kind") != "person"):
            return ""  # 一直就认识的人，不会是谁改的名
        shown = {str(n).lower() for n in on_screen}
        talk = messages or (fresh or {}).get("messages") or []
        likely: List[Tuple[int, str]] = []
        for old, th in self._threads.items():
            if old == new or old.lower() in shown or th.get("kind") != "person":
                continue
            if float(th.get("seen") or 0.0) >= born:
                continue  # 有了新名字以后老名字还出现过，或者同屏出现过：是两个人
            if len(old) == len(new) and sum(a != b for a, b in zip(old, new)) <= max(1, len(new) // 3) and now - born < 3:
                self.look_again_until = max(self.look_again_until, now + 6)  # 只差一个字，可能是这一眼认错了：过三秒再看
                continue
            said, size = same_talk(th.get("messages") or [], talk)
            same_line = bool(preview) and _is_preview_redundant_with_last(preview, "other", {"role": "other", "text": str(th.get("latest_preview") or "")})
            just_gone = now - float(th.get("seen") or 0.0) <= self.JUST_GONE
            telling = same_line and _tells_apart(preview)
            if face and th.get("face"):
                if face_gap(face, th["face"]) <= SAME_FACE:
                    sure = said >= 2 or telling or (same_line and just_gone) or bool(th.get("gone"))
                else:
                    sure = said >= 4 and size >= 16  # 头像也一起换了：聊过的话总还在
            else:
                sure = (said >= 3 and size >= 10) or (telling and just_gone)
            if sure:
                likely.append((said, old))
        likely.sort(reverse=True)
        return likely[0][1] if likely and (len(likely) == 1 or likely[0][0] > likely[1][0]) else ""

    def _gather_scattered_locked(self, listed: Sequence[str]) -> None:
        """备注太长时，微信有时多露两个字、有时少露两个字，同一个人曾被记成好几个。

        老名字是名单上某个人名字的开头（或反过来）、又聊过同一句特别的话，就并过去。
        """
        try:
            stored, aliases = self.store.list_contact_names(), self.store.list_contact_aliases()
        except Exception:
            return

        def said(name: str) -> set:
            rows = [*((self._threads.get(name) or {}).get("messages") or []), *self.store.list_recent_messages(name, limit=80)]
            return {_normalize_msg_text(m["text"]) for m in rows if _tells_apart(m.get("text", ""))}

        def at_the_same_minute(old: str, name: str) -> bool:
            """最后一句是表情、「好的」这种谁都会发的，就再对时间：同一分钟、同一句，不会是两个人。"""
            th = self._threads.get(old) or {}
            last, when = _normalize_msg_text(th.get("latest_preview") or ""), float(th.get("last_activity_ts") or 0.0)
            return bool(last) and any(
                _normalize_msg_text(m["text"]) == last and abs(_dt.datetime.fromisoformat(m["created_at"]).timestamp() - when) <= 90
                for m in self.store.list_recent_messages(name, limit=80)
            )

        left = [n for n in dict.fromkeys([*stored, *self._threads]) if n not in listed and (n not in self._threads or self._threads[n].get("gone"))]
        for by_alias in (True, False):  # 先搬早就认定是同一个人的，再靠聊过的话认剩下的
            for old in left[:200]:
                if by_alias:
                    target = aliases.get(old.lower(), "")
                else:
                    near = [n for n in listed if min(len(n), len(old)) >= 4 and (n.startswith(old) or old.startswith(n))]
                    target = near[0] if len(near) == 1 and (said(near[0]) & said(old) or at_the_same_minute(old, near[0])) else ""
                if target not in listed or target == old:
                    continue
                if old in self._threads:
                    self._rename_person_locked(old, target)
                else:
                    self.store.rename_contact(old, target)

    def _rename_person_locked(self, old: str, new: str) -> None:
        """同一个人换了备注：聊天、走到哪一步、记过的事、手机正停在谁那儿，全跟着走。"""
        thread, fresh = self._threads.pop(old), self._threads.get(new)
        if fresh:
            thread["messages"], _ = merge_incremental_messages(thread.get("messages") or [], fresh.get("messages") or [])
            thread.update({k: fresh[k] for k in ("latest_preview", "latest_role", "unread_count", "updated_at", "last_activity_ts", "source") if k in fresh})
        thread.update(
            contact_name=new, kind="person", sure=True, replies=[], reply_options=[], replies_fingerprint="", replies_explicit_for_fp="",
            last_reply_error="", last_reply_error_fp="",
        )
        self._threads[new] = thread

        def now_called(name: Any) -> Any:
            return new if name == old else name

        if old in self._user_focused_contacts:
            self._user_focused_contacts.discard(old)
            self._user_focused_contacts.add(new)
        self._active_contact, self._pinned_contact, self._home = now_called(self._active_contact), now_called(self._pinned_contact), now_called(self._home)
        self._phone_in, self._picked = (now_called(self._phone_in[0]), *self._phone_in[1:]), (now_called(self._picked[0]), *self._picked[1:])
        self._opened, self._pc_open = (now_called(self._opened[0]), *self._opened[1:]), (now_called(self._pc_open[0]), *self._pc_open[1:])
        if self._read_on_phone:
            self._read_on_phone = (now_called(self._read_on_phone[0]), self._read_on_phone[1])
        for table in (self._expect_mine, self._seen_unknown, self._typing, self._open_wait, self._last_incoming):
            if old in table:
                table[new] = table.pop(old)  # type: ignore[index]
        self._renamed = {k: now_called(v) for k, v in self._renamed.items() if k != new.lower()}
        self._renamed[old.lower()] = new
        try:
            self.store.rename_contact(old, new)
            self.store.set_meta(self.RENAMED_KEY, dict(list(self._renamed.items())[-80:]))
        except Exception:
            pass
        if self.rapport is not None and hasattr(self.rapport, "rename"):
            self.rapport.rename(old, new)
        self._revision += 1
        self._persist_locked()

    def _heal_old_names_locked(self, on_screen: Sequence[str]) -> None:
        """旧版把未读数字、表情认进了名字（「3小雨」「小雨..：」）。现在名字认准了：并回真名，其余没跟进过的丢掉重来。"""
        real = {re.sub(r"\s+", "", n).lower(): n for n in on_screen if n}
        fresh = set(real) - self._healed
        self._healed |= fresh
        stored: List[str] = []
        if fresh and hasattr(self.store, "list_contact_names"):
            try:
                stored = self.store.list_contact_names()
            except Exception:
                stored = []
        for old in dict.fromkeys([*self._threads, *self._user_focused_contacts, *stored]):
            thread = self._threads.get(old)
            if old in on_screen or (thread and thread.get("sure")):
                continue
            core = re.sub(r"^[\d.·•●○✨\s]+|[\s.．｡。…⋯‥·:：,，~～_\-【\[（(]+$", "", old)
            target = real.get(re.sub(r"\s+", "", core).lower())
            if target and target != old:
                if old in self._user_focused_contacts:
                    self._user_focused_contacts.discard(old)
                    self._user_focused_contacts.add(target)
                if hasattr(self.store, "rename_contact"):
                    try:
                        self.store.rename_contact(old, target)
                    except Exception:
                        pass
            elif old in self._user_focused_contacts or self._find_matching_dossier(old) is not None:
                continue
            if not thread:
                continue
            del self._threads[old]
            if self._active_contact == old:
                self._active_contact = target
            if self._pinned_contact == old:
                self._pinned_contact = target

    def _who_said_locked(self, cname: str, preview: str, unread: int, role: str, now: float) -> str:
        """列表预览不写是谁说的。有未读的一定是 TA；手机报过的一定是你；其余先记「说不准」，绝不当成 TA。"""
        if role == "me":
            return "me"
        if unread > 0:
            return "other"
        return "me" if self._is_expected_mine_locked(cname, preview, now) else UNKNOWN

    SETTLE_SECONDS = 2.5

    def _settle_unknown_locked(self, now: float) -> List[str]:
        """手机键盘正开着 TA 的聊天，眼看着来了一句，过了两三秒也没报「这句是我发的」：那就是 TA 说的。

        用别的输入法、键盘没开着、或键盘打开之前就有的：没人能作证，一直算说不准。图片、表情、语音不经过键盘，也作不了证。
        """
        who, since, asked = self._phone_in
        out: List[str] = []
        for cname, seen in list(self._seen_unknown.items()):
            thread = self._threads.get(cname)
            last = (thread or {}).get("messages", [])[-1:]
            if not thread or not last or _role_of(last[0]) != UNKNOWN:
                self._seen_unknown.pop(cname, None)
                continue
            if cname == who and now - asked <= 30 and seen >= since and now - seen >= self.SETTLE_SECONDS and not is_picture(last[0]):
                last[0]["role"] = thread["latest_role"] = "other"
                self._seen_unknown.pop(cname, None)
                out.append(cname)
        return out

    def _find_matching_dossier(self, contact_name: str) -> Optional[Dict[str, Any]]:
        norm = normalize_contact_name(contact_name).lower()
        if not norm:
            return None
        found: Optional[Dict[str, Any]] = None
        marked = ""
        try:
            names = [(normalize_contact_name(d.get("name", "")).lower(), d) for d in self.store.list_dossiers()]
            found = next((d for n, d in names if n == norm), None) or next((d for n, d in names if self._renamed.get(n, "").lower() == norm), None)
            marked = self.store.get_phone_relation(contact_name) if hasattr(self.store, "get_phone_relation") else ""
        except Exception:
            pass
        if marked:  # 键盘里刚标的关系，App 还没同步过来之前以它为准
            found = {**(found or {"name": contact_name, "facts": [], "hard_constraints": []}), "relationship": marked, "scene": ""}
        return found

    def dossier_for_reply(self, cname: str) -> Optional[Dict[str, Any]]:
        """出候选用的档案：你没手动改过关系，就用系统从聊天里看出来的。"""
        dossier = self._find_matching_dossier(cname)
        if self.rapport is None or _plain_relation(dossier):
            return dossier
        try:
            relation = self.rapport.view(cname)["relation"]
        except Exception:
            relation = ""
        if not relation:
            return dossier
        return {**(dossier or {"name": cname, "facts": [], "hard_constraints": []}), "relationship": relation, "scene": ""}

    def set_relation(self, contact_name: str, relation: str, wait_for_replies: bool = False) -> Dict[str, Any]:
        """你在键盘里标了 TA 是谁：记下来，并按新关系重写这一轮候选。"""
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name)
            thread = self._threads.get(cname)
            if not thread:
                return {"ok": False, "error": f"未找到活跃联系人「{normalize_contact_name(contact_name)}」"}
            before = _plain_relation(self._find_matching_dossier(cname))
            self.store.set_phone_relation(cname, AUTO_RELATION if relation in DEFAULT_RELATIONS else relation)
            changed = _plain_relation(self._find_matching_dossier(cname)) != before
            self._revision += 1
        if not changed:  # 本来就是这样：正在写的候选照用
            return self.get_inbox(since_rev=0, preferred_contact=cname)
        with self._lock:
            thread.update(replies=[], reply_options=[], replies_fingerprint="", last_reply_error="", last_reply_error_fp="")
            # 按旧关系正在写的那一批不等了，写完会因为关系对不上被丢掉
            self._in_flight_reply_fps.discard(compute_thread_fingerprint(cname, thread.get("messages") or []))
        return self.set_focus(cname, wait_for_replies=wait_for_replies)

    def dossier_of(self, contact_name: str) -> Optional[Dict[str, Any]]:
        return self._find_matching_dossier(contact_name)

    def note_rapport_changed(self, cname: str) -> None:
        """军师刚看完一遍：叫醒正在等的键盘来取新状态，不用等下一条消息。"""
        with self._lock:
            if cname in self._threads:
                self._revision += 1  # 只动总版本号；TA 自己的版本号要留给「最新那句是我发的」用

    def _rapport_card_locked(self, cname: str, thread: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        """你俩现在怎样：是什么关系、走到哪、凭什么、下一步、先别做。"""
        if self.rapport is None or thread.get("kind", "unknown") in ("group", "service"):
            return None
        try:
            return self.rapport.card(cname)
        except Exception:
            return None

    def _stage_locked(self, cname: str, thread: Dict[str, Any]) -> str:
        """名单里跟在名字后面的两三个字；还没看出来就空着。"""
        if self.rapport is None or thread.get("kind", "unknown") in ("group", "service"):
            return ""
        try:
            return self.rapport.label(cname)
        except Exception:
            return ""

    def _note_unread_cleared_locked(self, cname: str, prev_unread: int, opened_on_pc: bool) -> None:
        """Log of badges that went away on their own (usually: read on the phone). No names or text are kept."""
        self._unread_cleared_log.append(
            {
                "at": _dt.datetime.now(_dt.timezone.utc).isoformat(timespec="seconds"),
                "who": hashlib.sha256(cname.encode("utf-8")).hexdigest()[:8],
                "prev": int(prev_unread),
                "opened_on_pc": bool(opened_on_pc),
            }
        )
        del self._unread_cleared_log[:-200]
        try:
            self.store.set_meta("unread_cleared_log_v1", list(self._unread_cleared_log))
        except Exception:
            pass

    def _is_followed_person_locked(self, cname: str, thread: Optional[Dict[str, Any]]) -> bool:
        """Return True iff contact is a `person` AND (has a dossier OR was explicitly focused by the user)."""
        if not cname or not thread:
            return False
        if thread.get("kind", "unknown") != "person":
            return False
        if cname in self._user_focused_contacts or bool(thread.get("user_focused")):
            return True
        return self._find_matching_dossier(cname) is not None

    def followed_people(self) -> List[str]:
        with self._lock:
            return [name for name, thread in self._threads.items() if self._is_followed_person_locked(name, thread)]

    def _compute_reply_state_locked(self, cname: str, thread: Dict[str, Any]) -> Tuple[str, str]:
        """Compute `(reply_state, reply_error)` for a thread without mutating it."""
        msgs = thread.get("messages") or []
        if not msgs:
            return "not_needed", ""
        cur_fp = compute_thread_fingerprint(cname, msgs)
        has_valid_replies = bool(thread.get("replies_fingerprint") == cur_fp and thread.get("replies"))
        last_role = str(msgs[-1].get("role", "other")).lower()
        if has_valid_replies and cur_fp in self._partial_reply_fps:
            return "generating", ""
        if last_role == "me":
            # Only return ready if user explicitly generated replies for this exact fingerprint
            if has_valid_replies and thread.get("replies_explicit_for_fp") == cur_fp:
                return "ready", ""
            return "not_needed", ""
        if has_valid_replies:
            return "ready", ""
        if cur_fp in self._in_flight_reply_fps:
            return "generating", ""
        if self.reply_generator is None:
            return "no_llm", ""
        if thread.get("last_reply_error_fp") == cur_fp and str(thread.get("last_reply_error") or "").strip():
            return "error", str(thread["last_reply_error"]).strip()[:80]
        return "not_needed", ""

    def update_companion_status(
        self,
        state: str,
        detail: str = "",
        wechat_version: str = "",
        running: bool = True,
    ) -> Dict[str, Any]:
        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        with self._lock:
            self._companion_status = {
                "running": bool(running),
                "state": str(state or "idle"),
                "detail": str(detail or ""),
                "wechat_version": str(wechat_version or self._companion_status.get("wechat_version", "")),
                "last_seen_at": now_iso,
                "tracked_contacts": len(self._threads),
            }
            return dict(self._companion_status)

    def get_status(self) -> Dict[str, Any]:
        with self._lock:
            st = dict(self._companion_status)
            st["revision"] = self._revision
            st["active_contact"] = self._active_contact
            st["tracked_contacts"] = len(self._threads)
            st["llm_reply_ready"] = self.reply_generator is not None
            st["auto_open"], st["last_open_result"] = self.auto_open, self._last_open_result
            st["review_mine"] = self.review_on
            return st

    def ingest_snapshot(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        """Ingest a snapshot from PC WeChat UIA/RapidOCR companion or manual/simulator push."""
        now_ts = time.time()
        now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        auto_gen = bool(payload.get("auto_generate_replies", True))

        if payload.get("frame_unchanged"):
            if isinstance(payload.get("companion_status"), dict):
                cs = payload["companion_status"]
                self.update_companion_status(
                    state=str(cs.get("state", "ok")),
                    detail=str(cs.get("detail", "")),
                    wechat_version=str(cs.get("wechat_version", "")),
                    running=bool(cs.get("running", True)),
                )
            with self._lock:
                settled = self._settle_unknown_locked(now_ts)
            if settled:
                self._after_settled(settled)
            with self._lock:
                return {
                    "ok": True,
                    "unchanged": True,
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "changed_contacts": settled,
                    "tracked_contacts": len(self._threads),
                }

        comp_state = ""
        if isinstance(payload.get("companion_status"), dict):
            cs = payload["companion_status"]
            comp_state = str(cs.get("state", "ok"))
            self.update_companion_status(
                state=comp_state,
                detail=str(cs.get("detail", "")),
                wechat_version=str(cs.get("wechat_version", "")),
                running=bool(cs.get("running", True)),
            )

        if comp_state == "not_chat_view":
            with self._lock:
                return {
                    "ok": True,
                    "dropped": True,
                    "drop_reason": "not_chat_view",
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "changed_contacts": [],
                    "tracked_contacts": len(self._threads),
                }

        jobs_to_generate: List[Tuple[str, str, Dict[str, Any]]] = []
        cleared_by_phone: List[str] = []
        changed_contacts: List[str] = []
        newly_observed_me: List[Tuple[str, str]] = []
        newly_persisted_msgs: List[Tuple[str, List[Dict[str, str]], str]] = []
        followed_incoming_contact: Optional[str] = None
        followed_outgoing_contact: Optional[str] = None
        foreground_open_contact: Optional[str] = None
        open_chat_contacts: set = set()
        hold_on: set = set()

        with self._lock:
            # 一直盯着窗口时红点消失才算数；缩在托盘里过了半天再看，红点没了说明不了什么
            was_watching = now_ts - self._last_watch_ts <= 10.0
            if comp_state not in ("wechat_not_running", "wechat_minimized_to_tray", "probe_error"):
                self._last_watch_ts = now_ts
            for dup in payload.get("duplicate_names") or []:
                name = normalize_contact_name(str(dup))
                if name:
                    self._duplicate_names[name] = now_ts

            on_screen = [
                normalize_contact_name(str(s.get("raw_contact_name") or s.get("contact_name") or ""))
                for s in (payload.get("sessions") if isinstance(payload.get("sessions"), list) else [])
                if isinstance(s, dict)
            ]
            if any(isinstance(s, dict) and s.get("kind_sure") for s in payload.get("sessions") or []):
                self._heal_old_names_locked(on_screen)

            # 1. Process all open chat windows
            open_list: List[Dict[str, Any]] = []
            if isinstance(payload.get("open_chat"), dict):
                open_list.append(payload["open_chat"])
            if isinstance(payload.get("open_chats"), list):
                open_list.extend(x for x in payload["open_chats"] if isinstance(x, dict))

            for oc in open_list:
                raw_name = str(oc.get("raw_contact_name") or oc.get("contact_name") or "")
                msgs = stamp_messages([m for m in oc["messages"] if isinstance(m, dict)], now_ts) if isinstance(oc.get("messages"), list) else []
                if oc.get("kind_sure") and oc.get("kind") == "person":
                    cname = self._seen_as_locked(raw_name, on_screen, str(oc.get("face") or ""), "", msgs, now_ts)
                else:
                    cname = self._resolve_contact_name_locked(raw_name, on_screen, on_window=True)
                if not cname or self._is_duplicate_name_locked(cname):
                    continue
                open_chat_contacts.add(cname)
                if oc is open_list[0]:
                    self._pc_open = (cname, normalize_contact_name(raw_name))
                if oc.get("added_label") is not None and self.rapport is not None:
                    self.rapport.note_met(cname, parse_chat_time(oc["added_label"], now_ts) or now_ts)
                dossier = self._find_matching_dossier(cname)
                in_kind = str(oc.get("kind") or "").strip().lower() or classify_contact_kind(raw_name)
                if oc.get("is_foreground", True) and foreground_open_contact is None:
                    foreground_open_contact = cname

                is_new_thread = cname not in self._threads or not (self._threads[cname].get("messages"))
                thread = self._threads.get(cname) or self._new_thread(cname, now_ts, now_iso, kind=in_kind)
                self._note_face_locked(thread, str(oc.get("face") or ""), now_ts)
                if oc.get("kind_sure"):  # 看过头像和标题，不用再猜
                    thread["kind"], thread["sure"] = in_kind, True
                else:
                    thread["kind"] = _merge_contact_kind(thread.get("kind", "unknown"), in_kind, dossier is not None, raw_name)
                if oc.get("typing"):
                    self._typing[cname] = now_ts
                else:
                    self._typing.pop(cname, None)
                if dossier and dossier.get("person_id"):
                    thread["person_id"] = dossier["person_id"]
                if cname in self._user_focused_contacts:
                    thread["user_focused"] = True
                if oc.get("kind_sure") and thread["kind"] != "person":
                    thread.update(messages=[], latest_preview="", replies=[], reply_options=[], replies_fingerprint="")
                    self._threads[cname] = thread  # 群和服务号：只知道有这么个聊天，内容不留
                    continue

                old_fp = compute_thread_fingerprint(cname, thread.get("messages") or []) if thread.get("messages") else ""
                merged, added = merge_incremental_messages(thread["messages"], msgs)
                new_fp = compute_thread_fingerprint(cname, merged) if merged else ""

                if added > 0 or merged != thread["messages"] or thread.get("source") != "uia_window":
                    new_slice = merged[-added:] if added > 0 else []
                    # 之前说不准是谁说的，现在看清了：补记下来
                    cleared_up = [m for m in merged[: len(merged) - added] if m.get("unsaved") and _role_of(m) != UNKNOWN]
                    for m in cleared_up:
                        m.pop("unsaved", None)
                    if cleared_up:
                        newly_persisted_msgs.append((cname, [dict(m) for m in cleared_up], "pc_window"))
                    thread["messages"] = merged
                    thread.pop("missed", None)
                    if merged:
                        thread["latest_preview"] = merged[-1]["text"][:80]
                        thread["latest_role"] = merged[-1]["role"]
                    thread["source"] = "uia_window"
                    if new_fp != old_fp:
                        # Invalidate stale candidates immediately when messages change
                        if thread.get("replies_fingerprint") != new_fp:
                            thread["replies"] = []
                            thread["reply_options"] = []
                            thread["replies_fingerprint"] = ""
                            thread["replies_explicit_for_fp"] = ""
                        thread["last_reply_error_fp"] = ""
                        thread["last_reply_error"] = ""
                    if added > 0:
                        thread["updated_at"] = now_iso
                        thread["last_activity_ts"] = now_ts
                        changed_contacts.append(cname)
                        newly_persisted_msgs.append((cname, new_slice, "pc_window"))
                        # For initial historical screen load, only attempt reconciling the final bubble if it's `.me`;
                        # subsequent incremental bubbles check newly added `.me` messages (verify-only, never writes manual).
                        if is_new_thread:
                            if new_slice and new_slice[-1].get("role") == "me" and new_slice[-1].get("text"):
                                newly_observed_me.append((cname, new_slice[-1]["text"]))
                        else:
                            for nm in new_slice:
                                if nm.get("role") == "me" and nm.get("text"):
                                    newly_observed_me.append((cname, nm["text"]))
                        if self._is_followed_person_locked(cname, thread):
                            if merged and merged[-1]["role"] == "other" and followed_incoming_contact is None:
                                followed_incoming_contact = cname
                            elif merged and merged[-1]["role"] == "me" and followed_outgoing_contact is None:
                                followed_outgoing_contact = cname
                    self._threads[cname] = thread

            # 2. Process left session list items (updates preview & unread; never appends truncated/prefix preview of last msg)
            sessions = payload.get("sessions") if isinstance(payload.get("sessions"), list) else []
            for idx, item in enumerate(sessions[:20]):
                if not isinstance(item, dict):
                    continue
                raw_name = str(item.get("raw_contact_name") or item.get("contact_name") or "")
                preview = str(item.get("latest_preview", "")).strip()
                role = "me" if str(item.get("latest_role", "other")).lower() == "me" else "other"
                unread = max(0, int(item.get("unread_count", 0) or 0))
                if item.get("kind_sure") and item.get("kind") == "person":
                    cname = self._seen_as_locked(raw_name, on_screen, str(item.get("face") or ""), preview, (), now_ts)
                else:
                    cname = self._resolve_contact_name_locked(raw_name, on_screen, on_window=True)
                if not cname or self._is_duplicate_name_locked(cname):
                    continue
                if item.get("kind_sure"):
                    role = self._who_said_locked(cname, preview, unread, role, now_ts)
                elif role == "other" and self._is_expected_mine_locked(cname, preview, now_ts):
                    role = "me"  # 手机刚告诉过我们你发了什么，对得上就是你自己那句
                clip = bool(_PREVIEW_ELLIPSIS_RE.search(preview))

                dossier = self._find_matching_dossier(cname)
                in_kind = str(item.get("kind") or "").strip().lower() or classify_contact_kind(raw_name, preview)
                thread = self._threads.get(cname) or self._new_thread(cname, now_ts - idx * 0.001, now_iso, kind=in_kind)
                self._note_face_locked(thread, str(item.get("face") or ""), now_ts)
                if item.get("kind_sure"):
                    thread["kind"], thread["sure"] = in_kind, True
                else:
                    thread["kind"] = _merge_contact_kind(thread.get("kind", "unknown"), in_kind, dossier is not None, raw_name)
                if dossier and dossier.get("person_id"):
                    thread["person_id"] = dossier["person_id"]
                if cname in self._user_focused_contacts:
                    thread["user_focused"] = True

                prev_unread = int(thread.get("unread_count", 0) or 0)
                unread_increased = unread > prev_unread
                thread["unread_count"] = unread
                if prev_unread > 0 and unread == 0:
                    self._note_unread_cleared_locked(cname, prev_unread, opened_on_pc=cname in open_chat_contacts)
                    if cname not in open_chat_contacts:
                        cleared_by_phone.append(cname)
                if item.get("kind_sure") and thread["kind"] != "person":
                    thread.update(messages=[], latest_preview="", replies=[], reply_options=[], replies_fingerprint="")
                    self._threads[cname] = thread
                    continue

                # If this contact's full open chat window was already processed in this same snapshot,
                # left pane ONLY updates unread_count and kind (never appends/overwrites with truncated preview).
                if cname in open_chat_contacts:
                    if unread_increased and cname not in changed_contacts:
                        changed_contacts.append(cname)
                    self._threads[cname] = thread
                    continue

                last_msg = thread["messages"][-1] if thread.get("messages") else None
                if unread > 0 and last_msg and _role_of(last_msg) == UNKNOWN and _is_preview_redundant_with_last(preview, "other", last_msg):
                    # 红点比预览晚一步出来：这下知道是 TA 说的了
                    last_msg["role"] = thread["latest_role"] = "other"
                    self._seen_unknown.pop(cname, None)
                    if last_msg.pop("unsaved", None):
                        newly_persisted_msgs.append((cname, [dict(last_msg)], "pc_session"))
                    unread_increased = True
                if unread == 0:
                    thread.pop("missed", None)
                redundant_preview = _is_preview_redundant_with_last(preview, role, last_msg)
                prev_preview = str(thread.get("latest_preview", "")).strip()
                preview_changed = bool(preview and preview != prev_preview and not redundant_preview)

                if preview_changed:
                    old_fp = compute_thread_fingerprint(cname, thread.get("messages") or []) if thread.get("messages") else ""
                    said = {"role": role, "text": _PREVIEW_ELLIPSIS_RE.sub("", preview).strip() if clip else preview}
                    if clip:
                        said["clip"] = True
                    if role == UNKNOWN:
                        said["unsaved"] = True  # 弄清是谁说的再记进历史
                    merged, added = merge_incremental_messages(thread["messages"], [said])
                    new_fp = compute_thread_fingerprint(cname, merged) if merged else ""
                    thread["messages"] = merged
                    thread["latest_preview"] = preview[:80]
                    thread["latest_role"] = role
                    thread["updated_at"] = now_iso
                    # 刚从托盘里展开时，几小时前的旧消息也是「第一次看到」，以列表上写的时间为准
                    thread["last_activity_ts"] = min(now_ts, parse_list_time(item.get("time_label"), now_ts)) - idx * 0.001
                    if new_fp != old_fp:
                        thread["replies"] = []
                        thread["reply_options"] = []
                        thread["replies_fingerprint"] = ""
                        thread["replies_explicit_for_fp"] = ""
                        thread["last_reply_error_fp"] = ""
                        thread["last_reply_error"] = ""
                    if unread - prev_unread > max(added, 0) and prev_preview:  # 一下多了三条，列表只露出最后一条
                        thread["missed"] = int(thread.get("missed") or 0) + unread - prev_unread - added
                    if added > 0 and role == UNKNOWN:
                        self._seen_unknown[cname] = now_ts
                    elif added > 0:
                        self._seen_unknown.pop(cname, None)
                        newly_persisted_msgs.append((cname, [{"role": role, "text": said["text"]}], "pc_session"))
                        if role == "me":
                            newly_observed_me.append((cname, preview))
                    if added > 0 or unread_increased:
                        changed_contacts.append(cname)
                        if self._is_followed_person_locked(cname, thread):
                            if role == "other" and followed_incoming_contact is None:
                                followed_incoming_contact = cname
                            elif role == "me" and followed_outgoing_contact is None:
                                followed_outgoing_contact = cname
                elif unread_increased:
                    thread["updated_at"] = now_iso
                    thread["last_activity_ts"] = now_ts - idx * 0.001
                    changed_contacts.append(cname)
                    if self._is_followed_person_locked(cname, thread) and followed_incoming_contact is None:
                        followed_incoming_contact = cname

                self._threads[cname] = thread

            if was_watching and len(cleared_by_phone) == 1:
                self._read_on_phone = (cleared_by_phone[0], now_ts)
                self._revision += 1  # 叫醒正在等的键盘

            # 3. Strict Focus Priority (v5.0.20 1.5):
            #    User Pin > Followed Person New Message > Desktop Foreground Open Chat
            pin_active = bool(self._pinned_contact and now_ts < self._pinned_until and self._pinned_contact in self._threads)
            prev_active = self._active_contact

            if pin_active:
                self._active_contact = self._pinned_contact
            else:
                if self._pinned_contact and now_ts >= self._pinned_until:
                    self._pinned_contact = None
                if followed_incoming_contact:
                    self._active_contact = followed_incoming_contact
                elif followed_outgoing_contact:
                    self._active_contact = followed_outgoing_contact
                elif foreground_open_contact and foreground_open_contact in self._threads:
                    self._active_contact = foreground_open_contact
                elif not self._active_contact and self._threads:
                    person_threads = [t for t in self._threads.values() if t.get("kind") == "person"]
                    pool = person_threads or list(self._threads.values())
                    self._active_contact = max(pool, key=lambda t: float(t.get("last_activity_ts", 0.0)))["contact_name"]

            if changed_contacts or self._active_contact != prev_active:
                self._revision += 1
                for cname in changed_contacts:
                    if cname in self._threads:
                        self._threads[cname]["revision"] = self._revision

            # 4. Schedule async pre-generation ONLY for eligible `person` contacts (has dossier OR user_focused)
            if auto_gen and self.reply_generator:
                targets_for_gen = list(
                    dict.fromkeys(
                        ([followed_incoming_contact] if followed_incoming_contact else [])
                        + [c for c in changed_contacts if self._threads.get(c, {}).get("latest_role") == "other"]
                    )
                )
                for cname in targets_for_gen[:3]:
                    th = self._threads.get(cname)
                    if not th or not th.get("messages"):
                        continue
                    if not self._is_followed_person_locked(cname, th):
                        continue
                    if th["messages"][-1].get("role") != "other" or self._only_voice(th["messages"]):
                        continue
                    fp = compute_thread_fingerprint(cname, th["messages"])
                    if th.get("replies_fingerprint") == fp or fp in self._in_flight_reply_fps:
                        continue
                    if self._left_unread_locked(th, now_ts):
                        th["owed"] = fp
                        continue
                    self._in_flight_reply_fps.add(fp)
                    jobs_to_generate.append((cname, fp, dict(th)))
                    in_a_row = now_ts - self._last_incoming.get(cname, 0.0) < self.BURST_GAP
                    self._last_incoming[cname] = now_ts
                    if in_a_row or cname in self._typing:
                        hold_on.add(fp)

            settled = self._settle_unknown_locked(now_ts)
            self._companion_status["tracked_contacts"] = len(self._threads)
            if changed_contacts or self._active_contact != prev_active:
                self._persist_locked()
            # 只看你跟进的人（有档案、点开过、用键盘回过）；别人的聊天不送去分析
            to_read = [c for c in dict.fromkeys(name for name, _, _ in newly_persisted_msgs) if self._is_followed_person_locked(c, self._threads.get(c))]
            to_look = [(c, [dict(m) for m in self._threads[c]["messages"][-4:]]) for c in to_read]
            to_look = [(c, msgs) for c, msgs in to_look if any(m.get("image") and not m.get("note") for m in msgs)]

            snapshot_summary = {
                "ok": True,
                "revision": self._revision,
                "active_contact": self._active_contact,
                "changed_contacts": list(dict.fromkeys(changed_contacts)),
                "tracked_contacts": len(self._threads),
            }

        # Persist messages to normalized SQLite table & verify PC-observed `.me` feedback OUTSIDE lock
        if hasattr(self.store, "append_chat_messages"):
            for cname, msgs_slice, src in newly_persisted_msgs:
                try:
                    self.store.append_chat_messages(cname, msgs_slice, source=src)
                except Exception:
                    pass
        if self.feedback_reconciler:
            for cname, me_text in newly_observed_me:
                try:
                    self.feedback_reconciler.reconcile_pc_me_message(cname, me_text)
                except Exception:
                    pass

        if self.rapport is not None:
            for cname in to_read:
                self.rapport.touch(cname)
        if not payload.get("sync_generate_replies"):
            for cname, msgs in to_look:  # 一看到图就去看，不等 TA 说完；出句时多半已经看好了
                threading.Thread(target=self._look_at_pictures, args=(cname, msgs, 60.0), name="goutou-look", daemon=True).start()

        # Run reply prefetch OUTSIDE lock (fast background LLM thread)
        for cname, fp, th_copy in jobs_to_generate:
            if payload.get("sync_generate_replies"):
                self._run_reply_prefetch(cname, fp, th_copy)
            else:
                threading.Thread(
                    target=self._run_reply_prefetch,
                    args=(cname, fp, th_copy),
                    kwargs={"hold_on": fp in hold_on},
                    name=f"goutou-live-gen-{fp[:6]}",
                    daemon=True,
                ).start()
        if settled:
            self._after_settled(settled)
        for cname in dict.fromkeys(name for name, _ in newly_observed_me):
            self._review_later(cname)

        return snapshot_summary

    # 隔这么近又来一句：TA 在连着说。停够 `QUIET_SECONDS` 再想；标题写着「正在输入」就再等等
    BURST_GAP, QUIET_SECONDS, TYPING_PATIENCE = 12.0, 1.6, 6.0

    def _left_unread_locked(self, thread: Dict[str, Any], now: float) -> bool:
        """你不在手机前，上次替你写好的还没人看过，TA 又说了新的：先欠着，你来了再写，别白问模型。"""
        here = max(self._phone_seen, self._began)
        return now - here > self.PHONE_STAYS and (parse_iso_time(thread.get("replies_generated_at")) or 0.0) > here

    def _write_owed_locked(self, names: Sequence[Optional[str]]) -> None:
        """你来了：把欠着的补上。"""
        for name in names:
            th = self._threads.get(name or "")
            fp = th.pop("owed", "") if th else ""
            if not fp or not self.reply_generator or fp in self._in_flight_reply_fps or fp != compute_thread_fingerprint(name, th["messages"]):
                continue
            self._in_flight_reply_fps.add(fp)
            threading.Thread(target=self._run_reply_prefetch, args=(name, fp, dict(th)), name=f"goutou-live-owed-{fp[:6]}", daemon=True).start()

    def _wait_until_quiet(self, cname: str, fp: str) -> bool:
        """等 TA 说完。返回 False：又来了新的，这次不用想了，让后面那次去想。"""
        began = time.monotonic()
        while True:
            with self._lock:
                th = self._threads.get(cname)
                if not th or compute_thread_fingerprint(cname, th.get("messages") or []) != fp:
                    return False
                typing = time.time() - self._typing.get(cname, 0.0) < 30
            waited = time.monotonic() - began
            if waited >= (self.TYPING_PATIENCE if typing else self.QUIET_SECONDS):
                return True
            time.sleep(0.1)

    # ---- 手机上正跟谁聊，电脑就点开谁

    AUTO_OPEN_KEY = "auto_open_chat"
    PHONE_STAYS = 30.0  # 键盘隔这么久没来问，就当收起来了（一次长轮询最多挂 20 秒）
    PHONE_GONE = 75.0  # 收起这么久，把电脑点回原来的聊天，免得 TA 后面发来的被当成已读
    OPEN_PATIENCE = 2.5  # 电脑正要点开：出句前最多等这么久，看全了再想

    def set_auto_open(self, on: bool) -> bool:
        with self._lock:
            self.auto_open = bool(on)
            self._open_wait.clear()
            self.store.set_meta(self.AUTO_OPEN_KEY, self.auto_open)
        self.on_phone_moved()
        return self.auto_open

    def chat_to_open(self) -> Optional[Dict[str, Any]]:
        """电脑现在该点开谁的聊天；不用点就是 None。

        你没亲手选过、TA 又还有没读的，就不点：点开等于替你读了，手机上的红点会没掉。
        """
        now = time.time()
        with self._lock:
            who, since, asked = self._phone_in
            if not self.auto_open or not who:
                return None
            if now - asked > self.PHONE_STAYS:
                home = self._home
                if not home or now - asked < self.PHONE_GONE or self._pc_open[0] != self._opened[0]:
                    return None
                # 列表里放不下的长名字会被截断，标题上是全的
                return {"name": home, "home": True, "is_it": lambda raw, cut: normalize_contact_name(raw) == home or ((cut or len(raw) >= 4) and home.startswith(raw))}
            th = self._threads.get(who)
            if not th or th.get("kind") != "person" or not th.get("sure") or self._is_duplicate_name_locked(who) or self._pc_open[0] == who:
                return None
            unread = int(th.get("unread_count") or 0) > 0
            mine = self._picked[0] == who and now - self._picked[1] < 1800
            if unread and not mine:
                return None
            if self._opened[:2] == (who, since) and not unread:
                return None  # 点开过，你又在电脑上换走了：听你的
            if now < self._open_wait.get(who, (0, 0.0))[1]:
                return None
        return {"name": who, "home": False, "is_it": lambda raw, cut: self._is_chat_of(raw, cut, who)}

    def _is_chat_of(self, raw: str, cut: bool, who: str) -> bool:
        with self._lock:
            return self._resolve_contact_name_locked(raw + ("…" if cut else ""), on_window=True) == who

    def note_opened(self, job: Dict[str, Any], result: str) -> None:
        """伴侣点完回来报：点成没有。没点成的隔一会儿再试，越试越少。"""
        now = time.time()
        with self._lock:
            self._last_open_result = result
            if job.get("home"):
                if result not in ("busy", "fullscreen"):
                    self._home = ""
                return
            who = job["name"]
            if result in ("opened", "already"):
                if result == "opened" and (not self._home or self._pc_open[0] != self._opened[0]):
                    self._home = self._pc_open[1]
                self._opened = (who, self._phone_in[1], now)
                self._open_wait.pop(who, None)
                return
            tries = self._open_wait.get(who, (0, 0.0))[0] + 1
            self._open_wait[who] = (tries, now + (8.0 if result in ("busy", "fullscreen") else min(120.0, 3.0 * 3 ** (tries - 1))))

    def _wait_until_opened(self, cname: str) -> None:
        """电脑正要点开 TA 的聊天：等一下，图和连发的前几句就都看得到了。"""
        began = time.monotonic()
        while time.monotonic() - began < self.OPEN_PATIENCE:
            job = self.chat_to_open() if self.can_open() else None
            with self._lock:
                landing = self._opened[0] == cname and self._pc_open[0] != cname and time.time() - self._opened[2] < 2.0
            if not landing and not (job and job["name"] == cname):
                return
            time.sleep(0.08)

    # ---- 你自己打的那句，TA 看了会怎么想

    REVIEW_KEY = "review_mine"
    REVIEW_QUIET = 2.5  # 你可能连着发几句，停这么久再看
    REVIEW_FRESH = 600.0  # 只看刚发的；隔了这么久，补什么都晚了

    def set_review(self, on: bool) -> bool:
        with self._lock:
            self.review_on = bool(on)
            self.store.set_meta(self.REVIEW_KEY, self.review_on)
            if not self.review_on:
                for th in self._threads.values():
                    th.pop("review", None)
                self._revision += 1
        return self.review_on

    def _wants_review_locked(self, cname: str) -> str:
        """值得看一眼就返回这段聊天的指纹；军师写的、早就发了的、TA 已经回了的都不看。"""
        th = self._threads.get(cname)
        msgs = (th or {}).get("messages") or []
        if not self.review_on or self.reviewer is None or not msgs or _role_of(msgs[-1]) != "me" or not self._is_followed_person_locked(cname, th):
            return ""
        now = time.time()
        here = (self._phone_in[0] == cname and now - self._phone_in[2] < self.REVIEW_FRESH) or (self._picked[0] == cname and now - self._picked[1] < self.REVIEW_FRESH)
        sent = parse_iso_time(msgs[-1].get("created_at"))
        if not here or (sent and now - sent > self.REVIEW_FRESH) or now - float(th.get("last_activity_ts") or 0.0) > self.REVIEW_FRESH:
            return ""
        fp = compute_thread_fingerprint(cname, msgs)
        return "" if (th.get("review") or {}).get("fp") == fp else fp

    def _review_later(self, cname: str) -> None:
        with self._lock:
            fp = self._wants_review_locked(cname)
            if not fp or fp in self._reviewing:
                return
            self._reviewing.add(fp)
        threading.Thread(target=self._review_mine, args=(cname, fp), name="goutou-review", daemon=True).start()

    def _review_mine(self, cname: str, fp: str) -> None:
        try:
            time.sleep(self.REVIEW_QUIET)
            with self._lock:
                if self._wants_review_locked(cname) != fp:
                    return  # 你又说了新的，或者 TA 已经回了
                messages = [_as_message(m) for m in self._threads[cname]["messages"]]
            mine = [m["text"] for m in itertools.takewhile(lambda m: _role_of(m) == "me", reversed(messages))]
            if all(self._is_from_advisor(cname, t) for t in mine):
                return
            if len(messages) < 14 and hasattr(self.store, "list_recent_messages"):
                messages, _ = merge_incremental_messages(self.store.list_recent_messages(cname, limit=14), messages, max_messages=14)
            self._look_at_pictures(cname, messages, 4.0)
            rows = [{"role": _role_of(m), "text": shown_text(m), **({"created_at": m["created_at"]} if m.get("created_at") else {})} for m in messages if _role_of(m) != UNKNOWN]
            got = self.reviewer(cname, rows, self.dossier_for_reply(cname)) if self.reviewer else {}
            if not got.get("ok"):
                return
            with self._lock:
                th = self._threads.get(cname)
                if not th or compute_thread_fingerprint(cname, th.get("messages") or []) != fp:
                    return
                th["review"] = {"fp": fp, **{k: got.get(k) or "" for k in ("verdict", "why", "feel")}, "cards": got.get("reply_cards") or []}
                if th["review"]["verdict"] in ("好", "砸"):  # 普通的话不出声，也不吵醒手机
                    self._revision += 1
                    th["revision"] = self._revision
                self._persist_locked()
        except Exception:
            pass
        finally:
            with self._lock:
                self._reviewing.discard(fp)

    def _is_from_advisor(self, cname: str, text: str) -> bool:
        """这句是不是点候选发出去的（改过几个字也算）：自己写的不自己夸。"""
        got = _normalize_msg_text(text)
        recent = self.store.list_recent_feedback(cname, limit=6) if hasattr(self.store, "list_recent_feedback") else []
        return any(got and got in (_normalize_msg_text(str(r.get("final_sent_text") or "")), _normalize_msg_text(str(r.get("original_candidate") or ""))) for r in recent)

    @staticmethod
    def _show_review(out: Dict[str, Any], review: Dict[str, Any]) -> None:
        """「这句有点像审问」跟在名字后面，能补救的那几句当候选摆出来。"""
        line = "这句" + str(review.get("why") or ("说得好" if review["verdict"] == "好" else "不太合适"))
        out["review"] = {"verdict": "good" if review["verdict"] == "好" else "bad", "why": line, "feel": str(review.get("feel") or "")}
        cards = review.get("cards") or []
        out["analysis"], out["hint"] = line, "" if cards else line
        if cards:
            out["replies"] = [c["text"] for c in cards]
            out["reply_options"] = [{"id": "", "tag": c.get("tag") or "", "text": c["text"], "expected_reaction": ""} for c in cards]
            out["replies_fingerprint"], out["reply_state"] = "review:" + str(review["fp"])[:12], "ready"

    # ---- 最近聊过的人：不只列表最上面那一屏

    PEOPLE_DAYS = 7

    @staticmethod
    def days_ago(label: str) -> int:
        return list_age_days(label, time.time())

    def wants_people(self, idle_seconds: float) -> bool:
        """该不该翻一遍列表：平时一小时一次，等你离开电脑；手机在用时半小时一次，你刚打开键盘、刚换人那会儿不翻，别挡着出句。"""
        now = time.time()
        with self._lock:
            age = now - self._people_at
            if not self.auto_open or now < self._people_again:
                return False
            if now - self._phone_seen >= 30:
                return age > 3600 and idle_seconds > 60
            return age > 1800 and now - max(self._phone_in[1], self._phone_came) > 12

    def remember_people(self, sessions: Sequence[Dict[str, Any]], finished: bool = True) -> int:
        """翻列表看到的人记进名单。只记人：不出候选、不切换正在聊的人、不算新消息。`finished`：没翻完就过一分钟再来。"""
        now = time.time()
        iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
        names = [normalize_contact_name(str(s.get("raw_contact_name") or "")) for s in sessions]
        # 翻到了几天前：看最底下几行（最上面可能是好久没说话的置顶）
        new, reach, people = 0, min((list_age_days(s.get("time_label"), now) for s in sessions[-5:]), default=0), {}
        with self._lock:
            if finished:
                self._people_at = now
            self._people_again = now + 60
            for s, name in zip(sessions, names):
                days = list_age_days(s.get("time_label"), now)
                raw, face = str(s.get("raw_contact_name") or ""), str(s.get("face") or "")
                if s.get("kind") == "person":
                    cname = self._seen_as_locked(raw, names, face, str(s.get("latest_preview") or "").strip(), (), now)
                else:
                    cname = self._resolve_contact_name_locked(raw, names, on_window=True)
                if not cname or self._is_duplicate_name_locked(cname):
                    continue
                known = self._threads.get(cname)
                if s.get("kind") != "person":
                    if known:
                        known["kind"], known["sure"] = s["kind"], True
                    continue
                if days > self.PEOPLE_DAYS and not known:
                    continue
                th = known or self._new_thread(cname, now - days * 86400 - len(self._threads) * 0.001, iso)
                self._note_face_locked(th, face, now)
                th["kind"], th["sure"] = "person", True
                preview, unread = str(s.get("latest_preview") or "").strip(), int(s.get("unread_count") or 0)
                if not th.get("messages") and preview:
                    role = self._who_said_locked(cname, preview, unread, str(s.get("latest_role") or "other"), now)
                    at = _dt.datetime.fromtimestamp(now - max(days * 86400, 601), _dt.timezone.utc).isoformat()
                    th["messages"] = [{"role": role, "text": _PREVIEW_ELLIPSIS_RE.sub("", preview).strip() or preview, "created_at": at, "unsaved": True}]
                    th.update(latest_preview=preview[:80], latest_role=role, unread_count=unread)
                new += not known
                self._threads[cname] = th
                people[cname] = face
            if finished:
                # 整个列表翻完了，该在里面的老名字却没有：多半改了备注。头像一样的新名字就是 TA
                for name, th in self._threads.items():
                    if th.get("kind") == "person" and name not in people and (now - float(th.get("last_activity_ts") or 0.0)) / 86400 < reach - 1:
                        th["gone"] = now
                for cname, face in people.items():
                    old = self._who_was_it_locked(cname, names, face, "", (), now) if cname in self._threads else ""
                    if old:
                        self._rename_person_locked(old, cname)
                self._gather_scattered_locked([n for n in people if n in self._threads])
            if new:
                self._revision += 1
            self._persist_locked()
        return new

    def _after_settled(self, names: Sequence[str]) -> None:
        """刚弄清「这句是 TA 说的」：补记历史，给跟进的人出候选。"""
        for cname in names:
            with self._lock:
                th = self._threads.get(cname)
                if not th or not th.get("messages"):
                    continue
                last = th["messages"][-1]
                fresh = bool(last.pop("unsaved", None))
                row = {k: last[k] for k in ("role", "text", "image") if last.get(k)}
                self._revision += 1
                th["revision"] = self._revision
                fp = compute_thread_fingerprint(cname, th["messages"])
                followed = self._is_followed_person_locked(cname, th)
                go = bool(self.reply_generator and followed and fp not in self._in_flight_reply_fps and th.get("replies_fingerprint") != fp)
                if go and self._left_unread_locked(th, time.time()):
                    th["owed"], go = fp, False
                if go:
                    self._in_flight_reply_fps.add(fp)
                copy = dict(th)
                self._persist_locked()
            if fresh and hasattr(self.store, "append_chat_messages"):
                try:
                    self.store.append_chat_messages(cname, [row], source="pc_session")
                except Exception:
                    pass
            if followed and self.rapport is not None:
                self.rapport.touch(cname)
            if go:
                threading.Thread(target=self._run_reply_prefetch, args=(cname, fp, copy), name=f"goutou-live-gen-{fp[:6]}", daemon=True).start()

    def _look_at_pictures(self, cname: str, messages: List[Dict[str, Any]], seconds: float = 12.0) -> None:
        """把图看懂，写回聊天记录，只看一次。从最新的往回看，最多 4 张；出句前最多等这么久，等不到就当看不见。"""
        if self.pictures is None or not self.pictures.ready():
            return
        began = time.monotonic()
        for m in [x for x in reversed(messages[-12:]) if x.get("image") and not x.get("note")][:4]:
            left = seconds - (time.monotonic() - began)
            if left <= 0:
                return
            note = self.pictures.describe(self.get_picture(m["image"]), m["image"], wait=left)
            if not note:
                continue
            m["note"] = note
            with self._lock:
                th = self._threads.get(cname)
                for kept in (th or {}).get("messages") or []:
                    if kept.get("image") == m["image"]:
                        kept["note"] = note
                        self._revision += 1
            if hasattr(self.store, "set_picture_note"):
                try:
                    self.store.set_picture_note(cname, m["image"], note)
                except Exception:
                    pass

    def warm_active_contact(self, sync: bool = False) -> bool:
        """Trigger pre-generation for the active contact if eligible (e.g. right after iPhone pushes LLM config)."""
        if not self.reply_generator:
            return False
        job: Optional[Tuple[str, str, Dict[str, Any]]] = None
        with self._lock:
            cname = self._active_contact
            if not cname or cname not in self._threads:
                return False
            th = self._threads[cname]
            msgs = th.get("messages") or []
            if not msgs or msgs[-1].get("role") != "other":
                return False
            if not self._is_followed_person_locked(cname, th) and self._pinned_contact != cname:
                return False
            fp = compute_thread_fingerprint(cname, msgs)
            if th.get("replies_fingerprint") == fp and th.get("replies"):
                return False
            if fp in self._in_flight_reply_fps:
                return True
            self._in_flight_reply_fps.add(fp)
            job = (cname, fp, dict(th))
        if not job:
            return False
        cname, fp, th_copy = job
        if sync:
            self._run_reply_prefetch(cname, fp, th_copy)
        else:
            threading.Thread(
                target=self._run_reply_prefetch,
                args=(cname, fp, th_copy),
                name=f"goutou-live-warm-{fp[:6]}",
                daemon=True,
            ).start()
        return True

    def _apply_generation_result(
        self,
        cname: str,
        fp: str,
        res: Dict[str, Any],
        dossier: Optional[Dict[str, Any]],
        explicit_request: bool = False,
        answered_query: bool = False,
        for_draft: bool = False,
    ) -> Optional[Dict[str, Any]]:
        if not isinstance(res, dict):
            return None
        cards = res.get("reply_cards") or []
        replies = [str(c.get("text", "")).strip() for c in cards if isinstance(c, dict) and str(c.get("text", "")).strip()]
        with self._lock:
            th = self._threads.get(cname)
            if th is None:
                if not explicit_request:
                    return None  # 刚被删掉的人，迟到的候选不能把 TA 带回来
                now_ts = time.time()
                now_iso = _dt.datetime.now(_dt.timezone.utc).isoformat()
                th = self._new_thread(cname, now_ts, now_iso)
                self._threads[cname] = th
            cur_fp = compute_thread_fingerprint(cname, th.get("messages") or []) if th.get("messages") else ""
            # 写到一半你改了 TA 的关系：按旧关系写的不能用
            if _plain_relation(self._find_matching_dossier(cname)) != _plain_relation(dossier):
                return None
            # Strict fingerprint check (v5.0.20 1.6): discard stale generation if messages changed!
            if cur_fp and fp != cur_fp:
                return {"stale": True, "current_fp": cur_fp}

            if not replies:
                reason = str(res.get("reason") or "")
                if reason != "llm_not_configured":
                    err_brief = str(res.get("error") or res.get("analysis") or "生成失败").strip()[:80]
                    th["last_reply_error_fp"] = fp
                    th["last_reply_error"] = err_brief
                    self._revision += 1
                    th["revision"] = self._revision
                    self._persist_locked()
                return None

            th["replies"] = replies[:4]
            th["reply_options"] = [
                {
                    "id": str(c.get("id", ""))[:32],
                    "tag": str(c.get("tag", "军师精选"))[:20],
                    "text": str(c.get("text", "")).strip(),
                    "expected_reaction": str(c.get("twin_predicted_reply", ""))[:40],
                }
                for c in cards[:4]
                if isinstance(c, dict) and str(c.get("text", "")).strip()
            ]
            th["analysis"] = str(res.get("analysis") or res.get("answer") or "")[:120]
            th["draft_note"] = str(res.get("analysis") or "")[:16] if for_draft else ""  # 你这句草稿，TA 看了会怎么想
            # 「问军师」的正面回答；自动出句时清空，避免上一次的回答挂在新候选上
            th["answer"] = str(res.get("answer") or "")[:600] if answered_query else ""
            if res.get("intimacy_score") is not None:
                th["intimacy_score"] = int(res["intimacy_score"])
            if res.get("stage"):
                th["stage"] = str(res["stage"])[:12]
            th["stop_loss_level"] = int(res.get("stop_loss_level") or 0)
            if res.get("probe_question"):
                th["probe_question"] = str(res["probe_question"])[:80]
            th["replies_fingerprint"] = fp
            th["replies_explicit_for_fp"] = fp if explicit_request else ""
            th["replies_generated_at"] = _dt.datetime.now(_dt.timezone.utc).isoformat()
            th["last_reply_error_fp"] = ""
            th["last_reply_error"] = ""
            if dossier and dossier.get("person_id"):
                th["person_id"] = dossier["person_id"]
            self._revision += 1
            th["revision"] = self._revision
            self._persist_locked()
            return dict(th)

    def _run_reply_prefetch(
        self,
        cname: str,
        fp: str,
        th_copy: Dict[str, Any],
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = False,
        generator_override: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        explicit_request: bool = False,
        retry_count: int = 0,
        exclude_replies: Optional[List[str]] = None,
        hold_on: bool = False,
    ) -> Optional[Dict[str, Any]]:
        reschedule_job: Optional[Tuple[str, str, Dict[str, Any]]] = None
        applied: Optional[Dict[str, Any]] = None
        self._wait_until_opened(cname)
        if hold_on and not self._wait_until_quiet(cname, fp):
            with self._lock:
                self._in_flight_reply_fps.discard(fp)
            return None
        with self._lock:  # 等的这一会儿看到了更多：按最新的想
            th_now = self._threads.get(cname)
            fp_now = compute_thread_fingerprint(cname, th_now["messages"]) if th_now and th_now.get("messages") else fp
            if fp_now != fp and th_copy.get("messages"):
                self._in_flight_reply_fps.discard(fp)
                thought = th_now.get("replies_fingerprint") == fp_now and th_now.get("replies")
                if _role_of(th_now["messages"][-1]) == "me" or fp_now in self._in_flight_reply_fps or thought:
                    return None  # 你已经回了，或者那边已经有人在想、已经想好了
                self._in_flight_reply_fps.add(fp_now)
                fp, th_copy = fp_now, dict(th_now)
        try:
            dossier = self._find_matching_dossier(cname)
            for_reply = self.dossier_for_reply(cname)
            messages = list(th_copy.get("messages") or [])
            if len(messages) < 20 and hasattr(self.store, "list_recent_messages"):
                try:
                    db_msgs = self.store.list_recent_messages(cname, limit=20)
                    if db_msgs:
                        messages, _ = merge_incremental_messages(db_msgs, messages, max_messages=20)
                except Exception:
                    pass
            messages = [_as_message(m) for m in messages]
            self._look_at_pictures(cname, messages)
            if explicit_request:  # 你自己点了要回：最后那句说不准的就是 TA 说的
                for m in reversed(messages):
                    if _role_of(m) != UNKNOWN:
                        break
                    m["role"] = "other"
            messages = [{"role": m["role"], "text": shown_text(m), "raw": m["text"], **({"created_at": m["created_at"]} if m.get("created_at") else {})} for m in messages]
            if th_copy.get("missed") and messages and messages[-1]["role"] == "other":
                messages.insert(-1, {**messages[-1], "text": f"（前面还有 {int(th_copy['missed'])} 条没看到）"})
            last_other = next((m["text"] for m in reversed(messages) if m.get("role") == "other"), "")
            public_ctx = "\n".join(
                f"{'我' if m.get('role') == 'me' else '对方'}: {m.get('text', '')}" for m in messages[-10:]
            )
            req = {
                "query": user_query or f"对方刚发来：「{last_other}」，结合最近聊天直接给出自然、零 AI 味的高情商微信回复",
                "user_query": user_query,
                "person_name": cname,
                "scene": (for_reply or {}).get("scene") or "general",
                "relationship": (for_reply or {}).get("relationship") or "普通熟人",
                "hard_constraints": list((for_reply or {}).get("hard_constraints") or []),
                "facts": list((for_reply or {}).get("facts") or []),
                "dossier": for_reply,
                "messages": messages,
                "public_context": public_ctx,
                "tone_hint": tone_hint,
                "draft": draft,
                "exclude_replies": list(exclude_replies or []),
                "allow_offline_fallback": False,
            }
            gen = generator_override or self.reply_generator
            # 换一批 / 问军师是手机在原地等整包结果，不走提前显示，免得点了第一条之后又被整包盖回来
            if generator_override is None and not draft and not user_query:
                def _show_first(early: Dict[str, Any]) -> None:
                    with self._lock:
                        self._partial_reply_fps.add(fp)
                    self._apply_generation_result(cname, fp, early, dossier, explicit_request=explicit_request)

                req["on_first_card"] = _show_first
            res = gen(req) if gen else None
            with self._lock:
                self._partial_reply_fps.discard(fp)
            if isinstance(res, dict):
                applied = self._apply_generation_result(
                    cname, fp, res, dossier, explicit_request=explicit_request, answered_query=bool(user_query.strip()), for_draft=bool(draft.strip())
                )
                if isinstance(applied, dict) and applied.get("stale"):
                    applied = None
                    if retry_count < 1:
                        with self._lock:
                            th_latest = self._threads.get(cname)
                            msgs_latest = (th_latest or {}).get("messages") or []
                            if th_latest and msgs_latest and (explicit_request or msgs_latest[-1].get("role") == "other"):
                                latest_fp = compute_thread_fingerprint(cname, msgs_latest)
                                if latest_fp != fp and latest_fp not in self._in_flight_reply_fps:
                                    self._in_flight_reply_fps.add(latest_fp)
                                    reschedule_job = (cname, latest_fp, dict(th_latest))
            elif gen is not None:
                with self._lock:
                    th = self._threads.get(cname)
                    if th:
                        cur_fp = compute_thread_fingerprint(cname, th.get("messages") or [])
                        if cur_fp == fp:
                            th["last_reply_error_fp"] = fp
                            th["last_reply_error"] = "模型未返回有效结果"
                            self._revision += 1
                            th["revision"] = self._revision
                            self._persist_locked()
        except Exception as exc:
            with self._lock:
                th = self._threads.get(cname)
                if th:
                    cur_fp = compute_thread_fingerprint(cname, th.get("messages") or [])
                    if cur_fp == fp:
                        th["last_reply_error_fp"] = fp
                        th["last_reply_error"] = f"生成异常: {type(exc).__name__}"[:80]
                        self._revision += 1
                        th["revision"] = self._revision
                        self._persist_locked()
        finally:
            with self._lock:
                self._in_flight_reply_fps.discard(fp)
                if fp in self._partial_reply_fps:
                    self._partial_reply_fps.discard(fp)
                    self._revision += 1

        if reschedule_job is not None:
            r_cname, r_fp, r_th = reschedule_job
            threading.Thread(
                target=self._run_reply_prefetch,
                args=(r_cname, r_fp, r_th),
                kwargs={
                    "tone_hint": tone_hint,
                    "draft": draft,
                    "user_query": user_query,
                    "allow_offline_fallback": allow_offline_fallback,
                    "generator_override": generator_override,
                    "explicit_request": explicit_request,
                    "retry_count": retry_count + 1,
                },
                name=f"goutou-live-retry-{r_fp[:6]}",
                daemon=True,
            ).start()
        return applied

    def resolve_contact_name(self, contact_name: str = "") -> str:
        with self._lock:
            return self._resolve_contact_name_locked(contact_name) if contact_name else (self._active_contact or "")

    def regenerate_for_contact(
        self,
        contact_name: str = "",
        tone_hint: str = "",
        draft: str = "",
        user_query: str = "",
        allow_offline_fallback: bool = False,
        generator_override: Optional[Callable[[Dict[str, Any]], Dict[str, Any]]] = None,
        exclude_replies: Optional[List[str]] = None,
    ) -> Dict[str, Any]:
        """Synchronously regenerate 3 fresh replies (explicit user action, permitted for any contact; never fakes AI)."""
        _ = allow_offline_fallback
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name) if contact_name else (self._active_contact or "")
            if not cname:
                return {"ok": False, "error": "没生成出来 · 点重试（当前暂无活跃联系人）"}
            th_copy = dict(self._threads.get(cname) or self._new_thread(cname, time.time(), _dt.datetime.now(_dt.timezone.utc).isoformat()))
            fp = compute_thread_fingerprint(cname, th_copy.get("messages") or [])

        gen = generator_override or self.reply_generator
        if not gen:
            return {"ok": False, "reason": "no_llm", "error": "没生成出来 · 点重试（没配模型）"}

        updated = self._run_reply_prefetch(
            cname,
            fp,
            th_copy,
            tone_hint=tone_hint,
            draft=draft,
            user_query=user_query,
            allow_offline_fallback=False,
            generator_override=gen,
            explicit_request=True,
            exclude_replies=exclude_replies,
        )
        if not updated:
            with self._lock:
                th = self._threads.get(cname) or {}
                err = str(th.get("last_reply_error") or "").strip()
            if not err:
                err = "没生成出来 · 点重试（没配模型）" if not self.reply_generator else "没生成出来 · 点重试（模型未返回有效结果）"
            return {"ok": False, "error": err}
        return self.get_inbox(since_rev=0, preferred_contact=cname)

    def set_focus(self, contact_name: str, pin_seconds: float = 180.0, wait_for_replies: bool = False) -> Dict[str, Any]:
        """Explicitly switch and pin active contact; persists user_focused and allows manual generation."""
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name)
            matched = cname if cname in self._threads else next(
                (k for k in self._threads if k.lower() == cname.lower()), None
            )
            if not matched:
                return {"ok": False, "error": f"未找到活跃联系人「{normalize_contact_name(contact_name)}」"}
            self._confirm_contact_locked(matched)
            self._active_contact = matched
            self._picked = (matched, time.time())
            self._phone_in = (matched, self._phone_in[1] if self._phone_in[0] == matched else time.time(), time.time())
            self.on_phone_moved()
            self._pinned_contact = matched
            self._pinned_until = time.time() + max(10.0, pin_seconds)
            self._user_focused_contacts.add(matched)
            if self.rapport is not None:
                self.rapport.touch(matched, eager=True)  # 刚开始跟进的人，之前聊过的也看一遍
            self._revision += 1
            th = self._threads[matched]
            th["user_focused"] = True
            msgs = th.get("messages") or []
            fp = compute_thread_fingerprint(matched, msgs) if msgs else ""
            needs_gen = bool(
                self.reply_generator
                and msgs
                and (th.get("replies_fingerprint") != fp or not th.get("replies"))
                and fp not in self._in_flight_reply_fps
            )
            th_copy = dict(th) if needs_gen else None
            if needs_gen:
                self._in_flight_reply_fps.add(fp)
            self._persist_locked()

        if needs_gen and th_copy is not None:
            worker = threading.Thread(
                target=self._run_reply_prefetch,
                args=(matched, fp, th_copy),
                kwargs={"explicit_request": True},
                name=f"goutou-live-focus-{fp[:6]}",
                daemon=True,
            )
            worker.start()
            while wait_for_replies and worker.is_alive():  # 三句摆出来就先给你用，不让你干等后面再挑一遍
                worker.join(0.05)
                with self._lock:
                    now = self._threads.get(matched) or {}
                    if now.get("replies_fingerprint") == fp and len(now.get("replies") or []) >= 3:
                        break

        return self.get_inbox(since_rev=0, preferred_contact=matched)

    def _serialize_thread_locked(self, cname: str, thread: Dict[str, Any], chosen: bool = False) -> Dict[str, Any]:
        """`chosen`：你明确选了 TA。没有要回的消息时，顺手给几句开场白。"""
        out = dict(thread)
        msgs = out.get("messages") or []
        out["messages"] = [
            {"role": m["role"], "text": shown_text(m), **({"created_at": m["created_at"]} if m.get("created_at") else {})}
            for m in msgs if _role_of(m) != UNKNOWN
        ]
        out["hint"] = self._hint_locked(thread)
        cur_fp = compute_thread_fingerprint(cname, msgs) if msgs else ""
        r_state, r_err = self._compute_reply_state_locked(cname, thread)
        is_partial = r_state == "generating" and cur_fp in self._partial_reply_fps
        if not cur_fp or out.get("replies_fingerprint") != cur_fp or (r_state != "ready" and not is_partial):
            out["replies"] = []
            out["reply_options"] = []
            out["answer"] = ""
        out["kind"] = out.get("kind") or "person"
        out["reply_state"] = r_state
        out["reply_error"] = r_err
        noted = thread.get("review") or {}
        out.pop("review", None)
        if self.review_on and noted.get("fp") == cur_fp and noted.get("verdict") in ("好", "砸") and r_state == "not_needed":
            self._show_review(out, noted)
            r_state = out["reply_state"]
        plan = self._rapport_card_locked(cname, thread)
        if plan:
            out["plan"] = plan
            out["stage"] = plan["name"] if plan["who"] or plan["step"] else ""
        if chosen and r_state == "not_needed" and not out["replies"]:
            fresh = self._opening_locked(cname, thread, plan or {}, cur_fp)
            cards = (fresh or {}).get("cards") or [{"tag": "开场", "text": t} for t in (plan or {}).get("openers") or []]
            if cards:
                lines = [c["text"] for c in cards]
                out["replies"] = lines
                out["reply_options"] = [{"id": "", "tag": c["tag"], "text": c["text"], "expected_reaction": ""} for c in cards]
                out["replies_fingerprint"] = "open:" + hashlib.sha1("|".join(lines).encode("utf-8")).hexdigest()[:12]
                out["reply_state"] = "ready"
        for inside in ("face", "seen", "born", "gone", "opening", "owed"):  # 电脑自己认人、记事用的，手机用不着
            out.pop(inside, None)
        return out

    OPEN_AFTER_HOURS = 5.0
    CHASE_AFTER_HOURS = 18.0  # 最后一句是你说的、TA 没回：隔久一点再换个由头，不追

    def _opening_locked(self, cname: str, thread: Dict[str, Any], plan: Dict[str, Any], fp: str) -> Optional[Dict[str, Any]]:
        """隔了大半天、没话要回：今天想好的开场。还没想过就在后台想一次，一天只想一次。"""
        today = _dt.date.today().isoformat()
        had = thread.get("opening") or {}
        if had.get("fp") == fp and had.get("day") == today:
            return had
        messages, now = thread.get("messages") or [], _dt.datetime.now()
        idle = (now.timestamp() - float(thread.get("last_activity_ts") or 0.0)) / 3600
        mine_last = bool(messages) and _role_of(messages[-1]) == "me"
        twice = mine_last and len(messages) > 1 and _role_of(messages[-2]) == "me"
        if (
            self.opener_writer is None or cname in self._opening_now or len(messages) < 4 or now.hour < 8
            or idle < (self.CHASE_AFTER_HOURS if mine_last else self.OPEN_AFTER_HOURS) or (twice and idle < 72)
            or plan.get("name") == "到此为止" or _role_of(messages[-1]) == UNKNOWN or not self._is_followed_person_locked(cname, thread)
        ):
            return None
        self._opening_now.add(cname)
        talk = [_as_message(m) for m in messages]
        threading.Thread(target=self._write_opening, args=(cname, fp, today, time_hint(idle, now), talk), name="goutou-opening", daemon=True).start()
        return None

    def _write_opening(self, cname: str, fp: str, day: str, hint: str, talk: List[Dict[str, Any]]) -> None:
        cards: List[Dict[str, str]] = []
        try:
            if len(talk) < 20:
                talk, _ = merge_incremental_messages(self.store.list_recent_messages(cname, limit=20), talk, max_messages=20)
            said = [{"role": m["role"], "text": shown_text(m), **({"created_at": m["created_at"]} if m.get("created_at") else {})} for m in talk if _role_of(m) != UNKNOWN]
            got = self.opener_writer(cname, said, self.dossier_for_reply(cname), hint) if self.opener_writer else {}
            cards = [{"tag": str(c.get("tag") or "开场"), "text": str(c["text"])} for c in (got or {}).get("reply_cards") or []][:3]
        except Exception:
            pass
        with self._lock:
            self._opening_now.discard(cname)
            thread = self._threads.get(cname)
            if thread is None or compute_thread_fingerprint(cname, thread.get("messages") or []) != fp:
                return  # 这会儿又聊起来了
            thread["opening"] = {"fp": fp, "day": day, "cards": cards}  # 没写出来也记着，今天不反复试
            if cards:
                self._revision += 1
            self._persist_locked()

    @staticmethod
    def _only_voice(messages: Sequence[Dict[str, Any]]) -> bool:
        """你还没回的全是语音：听不到就别瞎出主意，等你自己点了再想。"""
        said = []
        for m in reversed(messages):
            if _role_of(m) != "other":
                break
            said.append(str(m.get("text") or ""))
        return bool(said) and all(t.startswith("[语音") for t in said)

    def _hint_locked(self, thread: Dict[str, Any]) -> str:
        """出不了候选的时候说清楚为什么，别让人干等。"""
        last = (thread.get("messages") or [{}])[-1]
        if _role_of(last) != "other" or last.get("note"):
            return ""
        text = str(last.get("text") or "")
        if text.startswith("[语音"):
            return "发了语音，我听不到"
        if is_picture(last) and not last.get("image"):
            return "发了图，电脑点开才看得到"
        if thread.get("missed"):
            return "连发了几条，电脑点开看得全"
        return ""

    def forget(self, contact_name: str, everyone: bool = False) -> str:
        """Drop one thread (or all) from memory and disk; returns the resolved contact name."""
        with self._lock:
            cname = "" if everyone else self._resolve_contact_name_locked(contact_name)
            names = list(self._threads) if everyone else [cname]
            for n in names:
                self._threads.pop(n, None)
                self._user_focused_contacts.discard(n)
            if everyone or self._active_contact == cname:
                self._active_contact = None
            if everyone or self._pinned_contact == cname:
                self._pinned_contact = None
                self._pinned_until = 0.0
            self._companion_status["tracked_contacts"] = len(self._threads)
            self._revision += 1
            self._persist_locked()
            if everyone:
                self._unread_cleared_log = []
        return cname

    def wait_for_change(
        self,
        since_rev: int,
        timeout: float,
        tick: Optional[Callable[[], None]] = None,
        is_gone: Optional[Callable[[], bool]] = None,
        interval: float = 0.2,
    ) -> bool:
        """Long-poll helper (4.1): block until revision > since_rev, timeout, or the client hangs up.

        `tick` runs outside the lock so an on-demand WeChat probe can surface new messages while we wait.
        """
        deadline = time.monotonic() + max(0.0, min(25.0, float(timeout)))
        while True:
            with self._lock:
                if self._revision != since_rev:
                    return True
            if time.monotonic() >= deadline or (is_gone is not None and is_gone()):
                return False
            if tick is not None:
                tick()
                with self._lock:
                    if self._revision > since_rev:
                        return True
            time.sleep(max(0.02, min(interval, deadline - time.monotonic())) if deadline > time.monotonic() else 0)

    def get_inbox(
        self, since_rev: int = 0, preferred_contact: str = "", delta_only: bool = False
    ) -> Dict[str, Any]:
        """Return compact delta-aware inbox snapshot for iPhone Keyboard polling (strictly additive schema)."""
        with self._lock:
            moved = False
            if time.time() - self._phone_seen > 60:
                self._phone_came = time.time()
            self._phone_seen = time.time()
            pref = self._resolve_contact_name_locked(preferred_contact) if preferred_contact else ""
            if pref:
                who, since, asked = self._phone_in
                now = time.time()
                stays = who == pref and now - asked <= 35
                self._phone_in = (pref, since if stays else now, now)
                moved = moved or not stays
            if moved:
                self.on_phone_moved()
            # Long-pollers already hold the full state for their locked contact: same revision means nothing to send.
            # A client ahead of us (data dir reset) must get the full state, not "unchanged" forever.
            same_rev = since_rev > 0 and since_rev == self._revision
            if same_rev and (delta_only or not pref):
                return {
                    "ok": True,
                    "unchanged": True,
                    "revision": self._revision,
                    "active_contact": self._active_contact,
                    "llm_configured": self.reply_generator is not None,
                    "companion_status": dict(self._companion_status),
                }

            # 只有真人：服务号、公众号、群都不摆出来；等你回的排前面
            now = time.time()
            ordered = sorted(
                (
                    t for t in self._threads.values()
                    if t.get("kind", "unknown") not in ("group", "service")
                    and not (t.get("gone") and t["contact_name"] not in self._user_focused_contacts)  # 微信列表里已经没有的
                    and (now - float(t.get("last_activity_ts", 0.0)) <= (self.PEOPLE_DAYS + 1) * 86400 or t["contact_name"] in self._user_focused_contacts)
                ),
                key=lambda t: (self._is_waiting_for_me(t, now, 1800), float(t.get("last_activity_ts", 0.0))),
                reverse=True,
            )
            read_now = None if pref else self._trusted_read_contact_locked()
            selected_name = pref if (pref and pref in self._threads) else (read_now or self._active_contact)
            if selected_name not in self._threads or (not pref and self._threads[selected_name].get("kind") in ("group", "service")):
                selected_name = None  # 早就不在名单里的人；群和服务号不用回
            if not selected_name and ordered:
                selected_name = ordered[0]["contact_name"]
            self._write_owed_locked([selected_name])
            active_thread = (
                self._serialize_thread_locked(selected_name, self._threads[selected_name], chosen=bool(pref) and selected_name == pref)
                if (selected_name and selected_name in self._threads)
                else None
            )

            certain = bool(pref and selected_name == pref) or bool(read_now) or self._is_contact_certain_locked(selected_name)
            suggested = [] if certain else self._suggested_contacts_locked()
            self._write_owed_locked(suggested)
            active_contacts = []
            for t in ordered[:24]:
                t_name = t["contact_name"]
                t_state, _ = self._compute_reply_state_locked(t_name, t)
                active_contacts.append(
                    {
                        "contact_name": t_name,
                        "kind": t.get("kind") or "person",
                        "person_id": t.get("person_id") or "",
                        "unread_count": int(t.get("unread_count", 0) or 0),
                        "latest_preview": str(t.get("latest_preview", ""))[:60],
                        "latest_role": str(t.get("latest_role", "other")),
                        "needs_relation": False,  # 老版本键盘看到 false 就不会再问「TA 是你的？」
                        "updated_at": str(t.get("updated_at", "")),
                        "has_replies": t_state == "ready",
                        "reply_state": t_state,
                        "intimacy_score": t.get("intimacy_score"),
                        "stage": self._stage_locked(t_name, t),
                        "stop_loss_level": int(t.get("stop_loss_level") or 0),
                        "revision": int(t.get("revision", 0) or 0),
                    }
                )

            return {
                "ok": True,
                "unchanged": False,
                "revision": self._revision,
                "active_contact": selected_name,
                "contact_certain": certain,
                "suggested_contacts": suggested,
                "suggested_threads": [self._serialize_thread_locked(n, self._threads[n]) for n in suggested],
                "llm_configured": self.reply_generator is not None,
                "reply_state": active_thread["reply_state"] if active_thread else "not_needed",
                "reply_error": active_thread["reply_error"] if active_thread else "",
                "active_contacts": active_contacts,
                "renamed": {old: now for old, now in self._renamed.items() if not any(old == n.lower() for n in self._threads)},  # 手机上还按老备注记着的，跟着改
                "active_thread": active_thread,
                "companion_status": dict(self._companion_status),
            }

    @staticmethod
    def _is_waiting_for_me(thread: Dict[str, Any], now: float, quiet_seconds: float) -> bool:
        """TA 说了话我还没回：有未读的算 12 小时，没未读的只算 `quiet_seconds`。"""
        if thread.get("kind", "unknown") in ("group", "service") or thread.get("latest_role") != "other":
            return False
        last = float(thread.get("last_activity_ts", 0.0) or 0.0)
        if float(thread.get("answered_ts", 0.0) or 0.0) >= last:
            return False
        age = now - last
        return age <= (12 * 3600 if int(thread.get("unread_count", 0) or 0) > 0 else quiet_seconds)

    _READ_SIGNAL_KEY = "read_signal_v1"

    def _is_read_signal_trusted(self) -> bool:
        hit, miss = self._read_signal_score["hit"], self._read_signal_score["miss"]
        return hit >= 3 and hit >= 4 * miss

    def _trusted_read_contact_locked(self) -> Optional[str]:
        """手机刚点开的那个人；信号没被验证过就不用。"""
        if not self._read_on_phone or not self._is_read_signal_trusted():
            return None
        name, at = self._read_on_phone
        now = time.time()
        thread = self._threads.get(name)
        return name if thread and now - at <= 60 and self._is_waiting_for_me(thread, now, 12 * 3600) else None

    def _confirm_contact_locked(self, cname: str) -> None:
        """你点了 TA、或发出去的话出现在 TA 的聊天里 = 标准答案。拿它给红点信号打分。"""
        if not self._read_on_phone:
            return
        name, at = self._read_on_phone
        self._read_on_phone = None
        if time.time() - at > 120:
            return
        score = self._read_signal_score
        score["hit" if name == cname else "miss"] += 1
        if score["hit"] + score["miss"] > 40:  # 只看近况，微信改版后能自己变回不信任
            score["hit"], score["miss"] = score["hit"] // 2, (score["miss"] + 1) // 2
        try:
            self.store.set_meta(self._READ_SIGNAL_KEY, dict(score))
        except Exception:
            pass

    def _is_duplicate_name_locked(self, cname: str) -> bool:
        return time.time() - self._duplicate_names.get(cname, 0.0) < 86400

    def _is_expected_mine_locked(self, cname: str, preview: str, now: float) -> bool:
        text, at = self._expect_mine.get(cname, ("", 0.0))
        got = _normalize_msg_text(preview)
        return bool(text and got and now - at <= 90 and (got == text or (len(got) >= 4 and text.startswith(got))))

    def _note_move_locked(self, cname: str, thread: Dict[str, Any], sent_text: str) -> None:
        """发出去的是哪条候选、用的哪一招：记下来，看 TA 吃不吃这一套。你自己打的不记。"""
        said = _normalize_msg_text(sent_text)
        offered = [*(thread.get("reply_options") or []), *((thread.get("opening") or {}).get("cards") or [])]
        for card in offered:
            if card.get("tag") in MOVES and difflib.SequenceMatcher(None, said, _normalize_msg_text(str(card.get("text") or "").replace("||", ""))).ratio() >= 0.75:
                try:
                    self.store.log_move(cname, card["tag"])
                except Exception:
                    pass
                return

    def mark_answered(self, contact_name: str, sent_text: str = "", revision: int = 0) -> Dict[str, Any]:
        """手机确认刚给 TA 回过话。

        `sent_text`：采用候选时手机本来就会上报的那句，用来认出列表里哪句是你说的。
        `revision`：手机在本地比对出「TA 最新那句就是我发的」时带上，不带原文。
        """
        with self._lock:
            cname = self._resolve_contact_name_locked(contact_name)
            th = self._threads.get(cname)
            if not th:
                return {"ok": False, "error": "没有这个会话"}
            now = time.time()
            self._confirm_contact_locked(cname)
            self._picked = (cname, now)
            th["answered_ts"] = now
            if th.get("kind", "unknown") not in ("group", "service"):  # 用键盘回过的人，以后自动跟进，不用先点一下
                self._user_focused_contacts.add(cname)
                th["user_focused"] = True
                if self.rapport is not None:
                    self.rapport.touch(cname)
            if sent_text:
                self._expect_mine[cname] = (_normalize_msg_text(sent_text), now)
                self._note_move_locked(cname, th, sent_text)
            mine = ""
            last = th["messages"][-1] if th.get("messages") else None
            is_mine = bool(last) and (
                (revision > 0 and int(th.get("revision", 0) or 0) == revision)
                or self._is_expected_mine_locked(cname, str(last.get("text") or ""), now)
            )
            if is_mine and last.get("role") != "me":
                if last.pop("unsaved", None) and hasattr(self.store, "append_chat_messages"):
                    self.store.append_chat_messages(cname, [{"role": "me", "text": last["text"]}], source="pc_session")
                self._seen_unknown.pop(cname, None)
                last["role"] = "me"
                mine = str(last.get("text") or "")
                th.update(latest_role="me", replies=[], reply_options=[], replies_fingerprint="", last_reply_error="", last_reply_error_fp="")
            self._active_contact = cname
            self._revision += 1
            th["revision"] = self._revision
            self._persist_locked()
        if mine and hasattr(self.store, "relabel_as_mine"):
            self.store.relabel_as_mine(cname, mine)
        self._review_later(cname)
        return {"ok": True, "relabelled": bool(mine)}

    def _is_contact_certain_locked(self, name: Optional[str]) -> bool:
        """手机上打开的是谁，没人告诉我们。只有「就这一个人在等回复」才敢直接认定。"""
        thread = self._threads.get(name or "")
        now = time.time()
        if not thread:
            return not any(self._is_waiting_for_me(t, now, 600) for t in self._threads.values())
        # 已经验证过「手机点开，红点就消失」：TA 的红点还在，说明你没打开 TA
        if self._is_read_signal_trusted() and int(thread.get("unread_count", 0) or 0) > 0:
            return False
        if any(t is not thread and self._is_waiting_for_me(t, now, 600) for t in self._threads.values()):
            return False
        pinned = self._pinned_contact == name and now < self._pinned_until
        return pinned or self._is_waiting_for_me(thread, now, 1800)

    def _suggested_contacts_locked(self) -> List[str]:
        """拿不准时给手机选的 3 个人；没人在等回复就不打扰。"""
        now = time.time()
        people = [t for t in self._threads.values() if t.get("kind", "unknown") not in ("group", "service")]
        waiting = {id(t) for t in people if self._is_waiting_for_me(t, now, 12 * 3600)}
        if not waiting:
            return []
        just_read = self._read_on_phone[0] if self._read_on_phone and now - self._read_on_phone[1] <= 60 else ""
        people.sort(
            key=lambda t: (t["contact_name"] == just_read and id(t) in waiting, id(t) in waiting, int(t.get("unread_count", 0) or 0) > 0, float(t.get("last_activity_ts", 0.0) or 0.0)),
            reverse=True,
        )
        return [t["contact_name"] for t in people[:3]]

    @staticmethod
    def _new_thread(contact_name: str, ts: float, iso: str, kind: str = "person") -> Dict[str, Any]:
        return {
            "contact_name": contact_name,
            "kind": kind or "person",
            "person_id": "",
            "user_focused": False,
            "messages": [],
            "latest_preview": "",
            "latest_role": "other",
            "unread_count": 0,
            "source": "uia_session_list",
            "replies": [],
            "reply_options": [],
            "analysis": "",
            "intimacy_score": None,
            "stage": "",
            "stop_loss_level": 0,
            "probe_question": "",
            "replies_fingerprint": "",
            "replies_explicit_for_fp": "",
            "replies_generated_at": "",
            "last_reply_error_fp": "",
            "last_reply_error": "",
            "updated_at": iso,
            "last_activity_ts": ts,
            "revision": 0,
        }
