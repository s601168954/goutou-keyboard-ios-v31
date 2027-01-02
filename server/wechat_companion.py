"""Goutou OS Ultra (v5.0.10) · Read-Only Windows WeChat Companion (Hybrid UIA + Native Windows OCR, Desktop 1 On-Demand).

Pure Python 3.9+ stdlib + built-in Windows .NET UIAutomationClient & WinRT Windows.Media.Ocr (zero pip installs):
- 100% read-only official Windows APIs (never patches WeChat, never hooks memory, never decrypts DB, zero ban risk!)
- Dual-engine automatic architecture:
    1. Native Windows UI Automation (instant ~15ms on WeChat 3.9 & UIA-enabled WeChat 4.x)
    2. Automatic In-RAM `PrintWindow(PW_RENDERFULLCONTENT)` + Windows Built-In `zh-Hans-CN` OCR (~320ms on WeChat 4.2+
       where Qt 5.15 hides UIA descendants) — works EVEN WHEN covered by other windows on Desktop 1, ZERO disk files!
- Persistent warm PowerShell worker (compiles Win32/UIA/WinRT OCR helpers ONCE at startup)
- Desktop 1 On-Demand Auto-Wake & Auto-Restore:
    * Idle: WeChat stays cleanly minimized or in system tray (zero clutter on Desktop 1, zero idle polling)
    * On iPhone `/v1/live/inbox`: silently wakes at Desktop 1 `HWND_BOTTOM` (`SW_SHOWNOACTIVATE`, zero focus steal),
      reads session list + open chat bubbles, and auto-restores after idle timeout (`--auto-hide-seconds`, default 30s)
"""

from __future__ import annotations

import argparse
import base64
import datetime as _dt
import hashlib
import inspect
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

try:
    from server import window_eyes
    from server.picture_reader import picture_key
    from server.reply_engine import _strip_contact_decorations
except ImportError:
    import window_eyes  # type: ignore
    from picture_reader import picture_key  # type: ignore
    from reply_engine import _strip_contact_decorations


_DROP_STATS_LOCK = threading.Lock()
_DROP_COUNTS: Dict[str, int] = {}


def _record_drop(
    event: str,
    reason: str,
    class_name: str = "",
    width: int = 0,
    height: int = 0,
    extra: str = "",
) -> None:
    """Record privacy-safe frame/window drop stats (NEVER logs titles, contact names, or message text)."""
    rkey = str(reason or "unknown").strip()[:40] or "unknown"
    with _DROP_STATS_LOCK:
        _DROP_COUNTS[rkey] = _DROP_COUNTS.get(rkey, 0) + 1
    if "unittest" in sys.modules:
        return
    try:
        log_dir = Path.home() / ".goutou_brain"
        log_dir.mkdir(parents=True, exist_ok=True)
        ts = _dt.datetime.now(_dt.timezone.utc).isoformat()
        cls_clean = re.sub(r"[^A-Za-z0-9_.\-]", "", str(class_name or ""))[:64]
        ext_clean = re.sub(r"[^A-Za-z0-9_=,:.\- ]", "", str(extra or ""))[:80]
        line = f"{ts} event={event} reason={rkey} class={cls_clean or '-'} size={int(width)}x{int(height)}"
        if ext_clean:
            line += f" {ext_clean}"
        with open(log_dir / "companion_frames.log", "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except Exception:
        pass


def get_companion_drop_stats() -> Dict[str, int]:
    """Return a thread-safe snapshot of dropped window/frame counts by reason."""
    with _DROP_STATS_LOCK:
        return dict(_DROP_COUNTS)


_RAPIDOCR_LOCK = threading.Lock()
_RAPIDOCR_INSTANCE: Any = None
_RAPIDOCR_CHECKED: bool = False


def _get_rapidocr() -> Any:
    """Lazily initialize offline RapidOCR (ONNX) if installed; returns None cleanly in zero-pip environments."""
    global _RAPIDOCR_INSTANCE, _RAPIDOCR_CHECKED
    with _RAPIDOCR_LOCK:
        if _RAPIDOCR_CHECKED:
            return _RAPIDOCR_INSTANCE
        _RAPIDOCR_CHECKED = True
        try:
            from rapidocr_onnxruntime import RapidOCR  # type: ignore
            from PIL import Image  # noqa: F401
            import numpy as np  # noqa: F401

            _RAPIDOCR_INSTANCE = RapidOCR()
        except Exception:
            _RAPIDOCR_INSTANCE = None
        return _RAPIDOCR_INSTANCE


def detect_ocr_engine_name() -> str:
    """Report active OCR backend (`rapidocr` when installed, else `winrt_ocr`)."""
    if _get_rapidocr() is not None:
        return "rapidocr"
    return "winrt_ocr"


def _sample_green_bubble_np(arr: Any, x: int, y: int, w: int, h: int) -> bool:
    H, W = arr.shape[:2]
    x0 = max(0, x - 8)
    x1 = min(W, x + w + 8)
    y0 = max(0, y - 5)
    y1 = min(H, y + h + 5)
    if x1 <= x0 or y1 <= y0:
        return False
    patch = arr[y0:y1:max(1, (y1 - y0) // 6), x0:x1:max(1, (x1 - x0) // 8)]
    if patch.size == 0:
        return False
    r = patch[:, :, 0].astype("int16")
    g = patch[:, :, 1].astype("int16")
    b = patch[:, :, 2].astype("int16")
    hits = int(((g > r + 20) & (g > b + 20) & (g > 110)).sum())
    total = int(r.size)
    return total > 0 and (hits * 4 >= total)


def _sample_red_badge_np(arr: Any, rail_x: int, text_x: int, y: int) -> bool:
    H, W = arr.shape[:2]
    x0 = max(rail_x, text_x - 62)
    x1 = max(x0, min(W, text_x - 3))
    y0 = max(0, y - 12)
    y1 = min(H, y + 20)
    if x1 <= x0 or y1 <= y0:
        return False
    patch = arr[y0:y1:2, x0:x1:2]
    if patch.size == 0:
        return False
    r = patch[:, :, 0]
    g = patch[:, :, 1]
    b = patch[:, :, 2]
    hits = int(((r > 205) & (g < 85) & (b < 85)).sum())
    return hits >= 4


def run_rapidocr_on_raw_window(raw_win: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """Run dual-zone high-DPI ROI RapidOCR (left sessions 2.5x + right chat 2.0x) on an in-RAM WeChat PNG."""
    engine = _get_rapidocr()
    if engine is None:
        return None
    b64 = str(raw_win.get("png_b64") or "").strip()
    if not b64:
        return None
    try:
        from PIL import Image, ImageEnhance
        import numpy as np

        img = Image.open(io.BytesIO(base64.b64decode(b64))).convert("RGB")
        arr = np.asarray(img)
        win_w, win_h = img.size
        div_x = int(raw_win.get("div_x") or int(win_w * 0.34))
        input_y = int(raw_win.get("input_y") or int(win_h * 0.72))
        rail_x = max(46, int(win_w * 0.055))
        header_y = max(44, min(68, int(win_h * 0.09)))
        bicubic = getattr(getattr(Image, "Resampling", Image), "BICUBIC")

        lines_out: List[Dict[str, Any]] = []

        def _ocr_zone(crop_box: Tuple[int, int, int, int], scale: float, is_left: bool) -> None:
            x0, y0, x1, y1 = crop_box
            if x1 - x0 < 20 or y1 - y0 < 20:
                return
            sub = img.crop((x0, y0, x1, y1))
            if scale > 1.01:
                sub = sub.resize((int((x1 - x0) * scale), int((y1 - y0) * scale)), bicubic)
            sub = ImageEnhance.Contrast(sub).enhance(1.14)
            sub = ImageEnhance.Sharpness(sub).enhance(1.28)
            res, _ = engine(np.asarray(sub))
            if not res:
                return
            inv = 1.0 / scale
            for item in res:
                if not item or len(item) < 3:
                    continue
                pts, txt, conf = item[0], str(item[1] or "").strip(), float(item[2] or 0.0)
                if not txt or conf < 0.48:
                    continue
                xs = [float(p[0]) for p in pts]
                ys = [float(p[1]) for p in pts]
                bx = x0 + min(xs) * inv
                by = y0 + min(ys) * inv
                bw = max(1.0, (max(xs) - min(xs)) * inv)
                bh = max(1.0, (max(ys) - min(ys)) * inv)
                is_green = False
                has_red = False
                if is_left:
                    has_red = _sample_red_badge_np(arr, rail_x, int(bx), int(by))
                elif by >= header_y:
                    is_green = _sample_green_bubble_np(arr, int(bx), int(by), int(bw), int(bh))
                lines_out.append(
                    {
                        "text": txt,
                        "x": bx,
                        "y": by,
                        "w": bw,
                        "h": bh,
                        "is_green": is_green,
                        "has_red_badge": has_red,
                    }
                )

        # Zone 1: Left session list (smaller gray preview text -> 2.5x upscale!)
        _ocr_zone((rail_x, max(0, header_y - 8), min(win_w, div_x), win_h), scale=2.5, is_left=True)
        # Zone 2: Right header + chat bubbles (2.0x upscale)
        _ocr_zone((max(0, div_x), 0, win_w, min(win_h, input_y)), scale=2.0, is_left=False)

        return {
            "width": win_w,
            "height": win_h,
            "div_x": div_x,
            "input_y": input_y,
            "is_foreground": bool(raw_win.get("is_foreground", False)),
            "lines": lines_out,
        }
    except Exception:
        return None


# MARK: - Pure Cross-Platform Parsers (100% unit-testable on macOS / Linux / Windows)

_TIME_TOKEN_RE = re.compile(
    r"^(?:\d{1,2}\s*[:：]\s*\d{2}|(?:昨天|前天)(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]|\d{2,4}/\d{1,2}/\d{1,2}|\d{1,2}/\d{1,2}|\d{1,2}月\d{1,2}日(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|刚刚)$"
)
# 聊天窗口中间的时间：21:30 / 昨天 21:30 / 星期三 21:30 / 12月28日 21:30 / 2026年12月28日 21:30
_CHAT_TIME_RE = re.compile(
    r"^(?:(?:\d{4}年)?\d{1,2}月\d{1,2}日|\d{2,4}/\d{1,2}/\d{1,2}|昨天|前天|(?:星期|周)[一二三四五六日天])?\s*(?:凌晨|早上|上午|中午|下午|晚上)?\s*\d{1,2}\s*[:：]\s*\d{2}$"
)
_UNREAD_RE = re.compile(r"(\d+)\s*条未读|未读\s*(\d+)")
_ME_PREFIXES = ("你:", "你：", "我:", "我：", "[我]", "You:")
_CJK_SPACE_RE = re.compile(
    r"(?<=[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef])\s+(?=[\u4e00-\u9fff\u3000-\u303f\uff00-\uffef])"
)
_CJK_PUNCT_SPACE_RE = re.compile(
    r"\s+(?=[，。！？、；：）》】])|(?<=[（《【])\s+"
)
_SYSTEM_NOISE_NAMES = frozenset(
    {
        "折叠置顶聊天",
        "订阅号消息",
        "微信团队",
        "服务通知",
        "微信运动",
        "微信支付",
        "腾讯新闻",
        "公众号",
        "搜索",
        "文件传输助手",
    }
)
_SERVICE_EXACT_NAMES = _SYSTEM_NOISE_NAMES | frozenset(
    {
        "订阅号",
        "服务号",
        "腾讯客服",
        "微信安全中心",
        "QQ邮箱提醒",
        "微信公众平台",
        "微信游戏",
        "微信收款助手",
        "商家收款",
        "企业微信通知",
        "小程序客服消息",
    }
)
_SERVICE_SUFFIX_RE = re.compile(r"(?:服务号|订阅号|公众号|官方账号|官方客服|客服中心|通知中心|小助手|助手)$")
_GROUP_COUNT_SUFFIX_RE = re.compile(r"[（(]\s*\d{1,4}\s*[）)]\s*$")
# Muted chats prefix the preview with an unread count, e.g. `[99条] 昵称: ...` (the closing bracket may be lost in OCR).
_PREVIEW_COUNT_PREFIX_RE = re.compile(r"^[\[【]\s*(\d{1,4})\s*\+?\s*条\s*[\]】)）]?\s*")
# Nicknames may contain spaces, brackets and `[@所有人]`, but never sentence punctuation.
_GROUP_PREVIEW_SENDER_RE = re.compile(r"^([^:：，。！？、,!?；;\n]{1,24}?)\s*[:：]\s*\S")
_NON_SENDER_LABEL_RE = re.compile(
    r"(?:https?|草稿|提醒|引用|有人@我|时间|地点|地址|电话|手机号?|账号|密码|链接|备注|价格|金额|验证码|单号|主题|内容|日期|姓名)$", re.I
)
_GROUP_NAME_KEYWORD_RE = re.compile(r"(?:群聊|交流群|工作群|开黑群|通知群|家人群|校友群|项目群|讨论群)$")
_UNKNOWN_NAME_NOISE_RE = re.compile(r"(?:https?://|://|\.(?:com|cn|net|org|io|py|swift|js|ts|json)\b|[{}<>\\]|^\s*[\d\W_]+\s*$)", re.I)


def classify_contact_kind(raw_name: str, latest_preview: str = "", extra_hint: str = "") -> str:
    """Classify contact into `person / group / service / unknown` BEFORE stripping `(member_count)` suffix."""
    raw_clean = clean_win_ocr_cjk_spaces(raw_name)
    # Strip trailing time/ellipsis first, while KEEPING `(count)` for group detection
    no_time = re.sub(
        r"\s*(?:\d{1,2}\s*[:：]\s*\d{2}|(?:昨天|前天)(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]|\d{2,4}/\d{1,2}/\d{1,2}|\d{1,2}/\d{1,2}|刚刚)\s*$",
        "",
        raw_clean,
    ).strip()
    no_time = re.sub(r"\[\d+条\]\s*$", "", no_time).strip()
    has_group_count = bool(_GROUP_COUNT_SUFFIX_RE.search(no_time))

    base_name, _ = _strip_contact_decorations(raw_clean)
    hint = str(extra_hint or "").strip().lower()
    if hint in ("group", "service"):
        return hint

    if not base_name or len(base_name) > 24 or _UNKNOWN_NAME_NOISE_RE.search(base_name):
        return "unknown"

    if base_name in _SERVICE_EXACT_NAMES or _SERVICE_SUFFIX_RE.search(base_name):
        return "service"

    if has_group_count:
        return "group"

    preview_s = _PREVIEW_COUNT_PREFIX_RE.sub("", str(latest_preview or "").strip())
    if preview_s and not preview_s.startswith("[") and not any(preview_s.startswith(p) for p in _ME_PREFIXES):
        m_sender = _GROUP_PREVIEW_SENDER_RE.match(preview_s)
        if m_sender:
            if not _NON_SENDER_LABEL_RE.search(m_sender.group(1).strip()):
                return "group"

    if len(base_name) >= 3 and (base_name.endswith("群") or _GROUP_NAME_KEYWORD_RE.search(base_name)):
        return "group"

    if hint in ("person", "unknown"):
        return hint
    return "person"


def clean_win_ocr_cjk_spaces(text: str) -> str:
    """Remove spurious inter-character spaces emitted by Windows.Media.Ocr for Chinese while preserving English spaces."""
    s = str(text or "").strip()
    if not s:
        return ""
    s = _CJK_SPACE_RE.sub("", s)
    s = _CJK_PUNCT_SPACE_RE.sub("", s)
    # Collapse spaces between CJK and single digits/punctuation occasionally split by OCR
    s = re.sub(r"\s{2,}", " ", s)
    return s.strip()


def parse_session_item_text(raw_name: str, child_texts: Optional[List[str]] = None) -> Optional[Dict[str, Any]]:
    """Parse a WeChat 3.9 / 4.x left-session-list ListItem into structured contact metadata."""
    parts: List[str] = []
    if child_texts:
        for t in child_texts:
            s = clean_win_ocr_cjk_spaces(t)
            if s:
                parts.append(s)
    if not parts and raw_name:
        for line in re.split(r"[\r\n]+", str(raw_name)):
            s = clean_win_ocr_cjk_spaces(line)
            if s:
                parts.append(s)

    if not parts:
        return None

    unread = 0
    time_label = ""
    filtered: List[str] = []

    for p in parts:
        m_un = _UNREAD_RE.search(p)
        if m_un:
            num = m_un.group(1) or m_un.group(2)
            unread = max(unread, int(num))
            cleaned = _UNREAD_RE.sub("", p).strip()
            if cleaned and not _TIME_TOKEN_RE.match(cleaned):
                filtered.append(cleaned)
            continue
        if p.isdigit() and len(p) <= 3 and len(filtered) >= 1:
            unread = max(unread, int(p))
            continue
        if _TIME_TOKEN_RE.match(p):
            time_label = p
            continue
        if p in ("消息免打扰", "已置顶", "置顶"):
            continue
        filtered.append(p)

    if not filtered:
        return None

    raw_title = filtered[0]
    preview = " ".join(filtered[1:]).strip() if len(filtered) > 1 else ""
    m_count = _PREVIEW_COUNT_PREFIX_RE.match(preview)
    if m_count:
        unread = max(unread, int(m_count.group(1)))
        preview = preview[m_count.end() :].strip()
    latest_role = "other"
    for prefix in _ME_PREFIXES:
        if preview.startswith(prefix):
            latest_role = "me"
            preview = preview[len(prefix) :].strip()
            break

    if preview.startswith("[草稿]") or preview.startswith("草稿:"):
        return None

    # Classify contact kind BEFORE stripping `(count)` suffix!
    kind = classify_contact_kind(raw_title, preview)
    contact_name, was_truncated = _strip_contact_decorations(raw_title)
    if not contact_name or contact_name in _SYSTEM_NOISE_NAMES:
        return None

    return {
        "contact_name": contact_name[:40],
        "raw_contact_name": raw_title[:48],
        "was_truncated": was_truncated,
        "kind": kind,
        "latest_preview": preview[:120],
        "latest_role": latest_role,
        "unread_count": unread,
        "time_label": time_label,
    }


def classify_bubble_role(
    bubble_x: float,
    bubble_width: float,
    pane_x: float,
    pane_width: float,
    sender_hint: str = "",
    is_green: bool = False,
) -> str:
    """Classify a chat bubble as `me` or `other` from WeChat green bubble color, horizontal geometry, or hint."""
    if is_green:
        return "me"
    hint = str(sender_hint or "").strip().lower()
    if hint in ("me", "我", "self"):
        return "me"
    if pane_width > 40 and bubble_width > 0:
        center_ratio = ((bubble_x + bubble_width / 2.0) - pane_x) / pane_width
        if center_ratio >= 0.56:
            return "me"
        if center_ratio <= 0.44:
            return "other"
        right_gap = (pane_x + pane_width) - (bubble_x + bubble_width)
        left_gap = bubble_x - pane_x
        if right_gap + 18 < left_gap:
            return "me"
    return "other"


def is_chat_timestamp_or_noise(text: str) -> bool:
    s = clean_win_ocr_cjk_spaces(text)
    if not s:
        return True
    if _TIME_TOKEN_RE.match(s) or _CHAT_TIME_RE.match(s):
        return True
    if re.match(r"^(?:查看更多消息|以下为新消息|你撤回了一条消息|对方撤回了一条消息|已添加.+现在可以开始聊天了|发送\(S\)|发送)$", s):
        return True
    return False


def parse_ocr_window_snapshot(win: Dict[str, Any]) -> Dict[str, Any]:
    """Parse an OCR-captured WeChat 4.x main window into structured `sessions` and `open_chat`."""
    win_w = float(win.get("width") or 0)
    win_h = float(win.get("height") or 0)
    div_x = float(win.get("div_x") or (win_w * 0.34))
    input_y = float(win.get("input_y") or (win_h * 0.72))
    is_fg = bool(win.get("is_foreground", False))
    raw_lines = win.get("lines") or []

    left_rail_x = max(46.0, win_w * 0.055)
    header_bottom_y = max(56.0, min(72.0, win_h * 0.10))

    left_lines: List[Dict[str, Any]] = []
    header_lines: List[Dict[str, Any]] = []
    chat_lines: List[Dict[str, Any]] = []

    for item in raw_lines:
        if not isinstance(item, dict):
            continue
        txt = clean_win_ocr_cjk_spaces(item.get("text", ""))
        if not txt:
            continue
        x = float(item.get("x", 0.0) or 0.0)
        y = float(item.get("y", 0.0) or 0.0)
        w = float(item.get("w", 0.0) or 0.0)
        h = float(item.get("h", 0.0) or 0.0)
        entry = {
            "text": txt,
            "x": x,
            "y": y,
            "w": w,
            "h": h,
            "is_green": bool(item.get("is_green", False)),
            "has_red_badge": bool(item.get("has_red_badge", False)),
        }
        if x + w * 0.5 < div_x:
            if x >= left_rail_x and y >= header_bottom_y - 8:
                left_lines.append(entry)
        else:
            if y < header_bottom_y:
                if txt not in ("...", "…", "—", "×", "□", "○"):
                    header_lines.append(entry)
            elif y < input_y - 6:
                chat_lines.append(entry)

    # 1. Parse Left Session List by grouping OCR lines into ~64px contact rows
    left_lines.sort(key=lambda r: (r["y"], r["x"]))
    row_groups: List[List[Dict[str, Any]]] = []
    for ln in left_lines:
        if not row_groups:
            row_groups.append([ln])
            continue
        prev_group = row_groups[-1]
        group_top_y = prev_group[0]["y"]
        last_y = prev_group[-1]["y"]
        # Same session row: either same visual row (name + time) or preview ~18-32px below name
        if (ln["y"] - last_y) <= 28.0 and (ln["y"] - group_top_y) <= 44.0:
            prev_group.append(ln)
        else:
            row_groups.append([ln])

    parsed_sessions: List[Dict[str, Any]] = []
    for grp in row_groups[:16]:
        # Order within group: merge adjacent non-time name fragments on top_row (RapidOCR splits truncated titles)
        top_y = grp[0]["y"]
        top_row = sorted([g for g in grp if abs(g["y"] - top_y) <= 10.0], key=lambda r: r["x"])
        bot_row = sorted([g for g in grp if abs(g["y"] - top_y) > 10.0], key=lambda r: (r["y"], r["x"]))
        top_name_parts: List[str] = []
        top_time_parts: List[str] = []
        for g in top_row:
            if _TIME_TOKEN_RE.match(g["text"]):
                top_time_parts.append(g["text"])
            else:
                top_name_parts.append(g["text"])
        merged_top = (["".join(top_name_parts)] if top_name_parts else []) + top_time_parts
        ordered_texts = merged_top + [g["text"] for g in bot_row]
        item = parse_session_item_text("", ordered_texts)
        if item:
            if any(g["has_red_badge"] for g in grp) and item["unread_count"] == 0:
                item["unread_count"] = 1
            parsed_sessions.append(item)

    # Layout gate (v5.0.20 1.1): require >= 2 left session rows WITH time labels before parsing right chat pane
    timed_sessions_count = sum(1 for s in parsed_sessions if str(s.get("time_label") or "").strip())
    if len(parsed_sessions) < 2 or timed_sessions_count < 2:
        return {
            "valid_chat_view": False,
            "drop_reason": "not_chat_view",
            "left_sessions": len(parsed_sessions),
            "timed_sessions": timed_sessions_count,
            "sessions": [],
            "open_chat": None,
        }

    # 2. Parse Right Chat Pane Header + Bubbles (merge multi-line wrapped bubbles of same role)
    header_lines.sort(key=lambda r: r["x"])
    raw_chat_title = header_lines[0]["text"] if header_lines else ""
    chat_kind = classify_contact_kind(raw_chat_title) if raw_chat_title else "unknown"
    chat_title, _ = _strip_contact_decorations(raw_chat_title)
    if not chat_title and parsed_sessions:
        chat_title = parsed_sessions[0]["contact_name"]
        chat_kind = parsed_sessions[0].get("kind", "person")
    elif chat_title:
        for s_item in parsed_sessions:
            if s_item["contact_name"] == chat_title:
                s_kind = s_item.get("kind", "person")
                if s_kind in ("group", "service") and chat_kind == "person":
                    chat_kind = s_kind
                break

    pane_x = div_x
    pane_w = max(100.0, win_w - div_x)
    chat_lines.sort(key=lambda r: (r["y"], r["x"]))

    merged_bubbles: List[Dict[str, Any]] = []
    time_label = ""  # 聊天中间那行小字（昨天 21:30），后面的气泡都是那之后发的
    added_label: Optional[str] = None  # 看到「已添加…可以开始聊天了」：哪天加的好友
    for ln in chat_lines:
        txt = ln["text"]
        if is_chat_timestamp_or_noise(txt):
            if _CHAT_TIME_RE.match(txt):
                time_label = txt
            elif txt.startswith("已添加"):
                added_label = time_label
            continue
        # Centered timestamp / system banner detection (narrow text centered around pane middle, not green)
        center_ratio = ((ln["x"] + ln["w"] / 2.0) - pane_x) / pane_w
        if not ln["is_green"] and 0.42 <= center_ratio <= 0.58 and ln["w"] < pane_w * 0.45 and len(txt) <= 18:
            if re.search(r"\d{1,2}\s*[:：]\s*\d{2}|撤回|拍了拍|语音通话|视频通话|以下为新消息", txt):
                if _CHAT_TIME_RE.match(txt):
                    time_label = txt
                continue

        role = classify_bubble_role(
            bubble_x=ln["x"],
            bubble_width=ln["w"],
            pane_x=pane_x,
            pane_width=pane_w,
            is_green=ln["is_green"],
        )
        if merged_bubbles:
            prev = merged_bubbles[-1]
            v_gap = ln["y"] - prev["_bottom_y"]
            if prev["role"] == role and 0 <= v_gap <= 14.0:
                # Continuation line inside the same multi-line speech bubble
                joiner = "" if re.search(r"[\u4e00-\u9fff]$", prev["text"]) else " "
                prev["text"] = (prev["text"] + joiner + txt)[:400]
                prev["_bottom_y"] = max(prev["_bottom_y"], ln["y"] + ln["h"])
                continue
        merged_bubbles.append(
            {
                "role": role,
                "text": txt[:400],
                "time_label": time_label,
                "_bottom_y": ln["y"] + ln["h"],
            }
        )

    messages = [{"role": b["role"], "text": b["text"], "time_label": b["time_label"]} for b in merged_bubbles]
    open_chat = (
        {
            "contact_name": chat_title,
            "raw_contact_name": raw_chat_title[:48],
            "kind": chat_kind,
            "is_foreground": is_fg,
            "messages": messages,
            **({"added_label": added_label} if added_label is not None else {}),
        }
        if chat_title and messages
        else None
    )
    return {
        "valid_chat_view": True,
        "drop_reason": "",
        "left_sessions": len(parsed_sessions),
        "timed_sessions": timed_sessions_count,
        "sessions": parsed_sessions,
        "open_chat": open_chat,
    }


# MARK: - 按头像切开再认字（见 window_eyes.py）；切不开才走上面的旧办法

# 刚抠下来的图，只放内存，看图模块按指纹来取
_PICTURES: Dict[str, Any] = {}
_PICTURES_LOCK = threading.Lock()


def keep_picture(image: Any) -> str:
    key = picture_key(image)
    with _PICTURES_LOCK:
        _PICTURES.pop(key, None)
        _PICTURES[key] = image
        while len(_PICTURES) > 60:
            _PICTURES.pop(next(iter(_PICTURES)))
    return key


def get_picture(key: str) -> Any:
    with _PICTURES_LOCK:
        return _PICTURES.get(str(key or ""))


def _session_from_row(p: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """列表里的一行。名字原样用；是不是群看头像，不看预览里有没有冒号。"""
    name = str(p.get("name") or "").strip()
    preview = clean_win_ocr_cjk_spaces(p.get("preview", ""))
    unread = int(p.get("unread") or 0)
    if not name or name in _SYSTEM_NOISE_NAMES:
        return None
    m = _PREVIEW_COUNT_PREFIX_RE.match(preview)
    if m:
        unread = max(unread, int(m.group(1)))
        preview = preview[m.end() :].strip()
    if re.match(r"^\[?草稿[\]:：]", preview):
        preview = ""
    role = "other"
    for prefix in _ME_PREFIXES:
        if preview.startswith(prefix):
            role, preview = "me", preview[len(prefix) :].strip()
            break
    if p.get("group"):
        kind = "group"
    elif p.get("company"):  # 「@瑞幸咖啡」这种企业微信客服
        kind = "service"
    elif name in _SERVICE_EXACT_NAMES or _SERVICE_SUFFIX_RE.search(name):
        kind = "service"
    else:
        kind = "person"
    # 认字时「[图片」常丢掉右半边括号
    preview = re.sub(r"^\[(图片|视频|语音|表情|动画表情|链接|文件|位置|红包|转账|聊天记录|小程序|名片)(?!\])", r"[\1]", preview)
    return {
        "contact_name": name[:40],
        "raw_contact_name": (name + "…" if p.get("truncated") else name)[:48],
        "was_truncated": bool(p.get("truncated")),
        "kind": kind,
        "kind_sure": True,
        "latest_preview": preview[:120],
        "latest_role": role,
        "unread_count": unread,
        "time_label": str(p.get("time_label") or ""),
        "face": str(p.get("face") or ""),
    }


def _message_from_note(text: str) -> Optional[Dict[str, str]]:
    """中间那行灰字里，撤回和拍一拍也算 TA 的动作。"""
    if "撤回了一条消息" in text:
        return None if text.startswith("你") else {"role": "other", "text": "[撤回了一条消息]"}
    if "拍了拍" in text:
        return {"role": "me", "text": "[拍了拍对方]"} if re.match(r"^(?:我|你)拍了拍", text) else {"role": "other", "text": "[拍了拍你]"}
    return None


def snapshot_from_view(view: Dict[str, Any], image: Any = None, is_foreground: bool = False) -> Dict[str, Any]:
    """`window_eyes.read_window` 的结果 → 和旧解析一样的格式，多了图片和「正在输入」。"""
    sessions = [s for s in (_session_from_row(p) for p in view["people"]) if s]
    timed = sum(1 for p in view["people"] if p["time_label"])
    if timed < 2 or timed * 2 < len(view["people"]):  # 聊天列表每行右边都有时间；通讯录、搜索结果没有
        return {"valid_chat_view": False, "drop_reason": "not_chat_view", "left_sessions": len(view["people"]), "timed_sessions": timed, "sessions": [], "open_chat": None}
    picked = next((p for p in view["people"] if p["selected"]), None)
    raw_title = clean_win_ocr_cjk_spaces(view["title"]) or str((picked or {}).get("name") or "")
    counted = bool(_GROUP_COUNT_SUFFIX_RE.search(raw_title))
    title = _GROUP_COUNT_SUFFIX_RE.sub("", raw_title).strip() if counted else raw_title
    if counted or (picked or {}).get("group"):
        kind = "group"
    elif (picked or {}).get("company") or re.search(r"[@＠]", raw_title) or title in _SERVICE_EXACT_NAMES or _SERVICE_SUFFIX_RE.search(title):
        kind = "service"
    else:
        kind = "person"
    messages: List[Dict[str, Any]] = []
    time_label, added_label = "", None
    for m in view["messages"] if kind == "person" else []:
        text = clean_win_ocr_cjk_spaces(m["text"])
        if m["role"] == "note":
            if _CHAT_TIME_RE.match(text):
                time_label = text
            elif text.startswith("已添加") or "现在可以开始聊天了" in text:
                added_label = time_label
            else:
                extra = _message_from_note(text)
                if extra:
                    messages.append({**extra, "time_label": time_label})
            continue
        item: Dict[str, Any] = {"role": m["role"], "text": text[:400], "time_label": time_label}
        if m.get("quote"):
            item["quote"] = clean_win_ocr_cjk_spaces(m["quote"])[:80]
        if m["kind"] == "image":
            item["kind"] = "image"
            if image is not None:
                x0, y0, x1, y1 = m["box"]
                item["image"] = keep_picture(image.crop((x0, y0, x1, y1)))
                item["cut"] = y1 >= view["layout"].input_top - 3
        messages.append(item)
    return {
        "valid_chat_view": True,
        "drop_reason": "",
        "left_sessions": len(sessions),
        "timed_sessions": timed,
        "sessions": sessions,
        "open_chat": {
            "contact_name": title,
            "raw_contact_name": raw_title[:48],
            "kind": kind,
            "kind_sure": True,
            "is_foreground": is_foreground,
            "typing": bool(view["typing"]),
            "face": str((picked or {}).get("face") or ""),
            "messages": messages,
            **({"added_label": added_label} if added_label is not None else {}),
        }
        if title and title not in _SYSTEM_NOISE_NAMES
        else None,
    }


def read_window_by_avatars(raw_win: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """抓到的窗口图 → 会话和聊天内容。没装识字引擎、切不开都返回 None。"""
    engine = _get_rapidocr()
    b64 = str(raw_win.get("png_b64") or "").strip()
    if engine is None or not b64 or not callable(getattr(engine, "text_rec", None)):
        return None
    try:
        from PIL import Image
        import numpy as np

        image = Image.open(io.BytesIO(base64.b64decode(b64))).convert("RGB")

        def read(strips: List[Any]) -> List[Tuple[str, float]]:
            return [(str(t or ""), float(c or 0.0)) for t, c in engine.text_rec(strips)[0]]

        view = window_eyes.read_window(np.asarray(image), read, int(raw_win.get("div_x") or 0), int(raw_win.get("input_y") or 0))
        return snapshot_from_view(view, image, bool(raw_win.get("is_foreground", False))) if view else None
    except Exception:
        return None


# MARK: - Persistent Warm Windows Hybrid Worker (UIA + Native In-RAM PrintWindow + WinRT zh-Hans OCR)

_PS_UIA_WORKER_SCRIPT = r'''
$ErrorActionPreference = "SilentlyContinue"
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Collections.Generic;
public class GoutouWinHelper {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct WINDOWPLACEMENT {
        public int length;
        public int flags;
        public int showCmd;
        public POINT ptMinPosition;
        public POINT ptMaxPosition;
        public RECT rcNormalPosition;
    }
    [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO {
        public int cbSize;
        public RECT rcMonitor;
        public RECT rcWork;
        public uint dwFlags;
    }
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint dwFlags);
    [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr hMonitor, ref MONITORINFO lpmi);
    [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr hWnd, ref WINDOWPLACEMENT lpwndpl);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);

    // Pure testable main-window filter (v5.0.20 1.1)
    public static bool IsWeChatMainWindowCandidate(
        string cls, string title, int width, int height, int style, int monW, int monH, out string dropReason
    ) {
        dropReason = "";
        string c = cls ?? "";
        string t = (title ?? "").Trim();
        bool isLegacyMain = c.Contains("WeChatMainWndForPC");
        bool isQt = c.Contains("Qt515");
        if (!isQt && !isLegacyMain) {
            dropReason = "unsupported_class";
            return false;
        }
        if (c.IndexOf("ToolSaveBits", StringComparison.OrdinalIgnoreCase) >= 0) {
            dropReason = "tool_save_bits";
            return false;
        }
        bool isMainTitle = (t == "微信" || t == "WeChat" || t == "Weixin");
        if (!isLegacyMain && !isMainTitle) {
            dropReason = "non_main_title";
            return false;
        }
        if (width < 420 || height < 360) {
            dropReason = "too_small";
            return false;
        }
        // Reject borderless windows covering an entire monitor (e.g. screenshot overlay)
        bool hasCaptionOrThickFrame = ((style & 0x00C00000) != 0) || ((style & 0x00040000) != 0);
        bool coversFullMonitor = (monW > 0 && monH > 0 && width >= monW - 2 && height >= monH - 2);
        if (!hasCaptionOrThickFrame && coversFullMonitor) {
            dropReason = "fullscreen_borderless";
            return false;
        }
        return true;
    }

    public static List<long[]> FindWeChatWindows(HashSet<uint> pids) {
        return FindWeChatWindows(pids, null);
    }

    // Returns [hwnd, isVisible(0/1), isMin(0/1), isMain(0/1), normalArea]; droppedLog records ONLY class|w|h|reason (no titles)
    public static List<long[]> FindWeChatWindows(HashSet<uint> pids, List<string> droppedLog) {
        var res = new List<long[]>();
        EnumWindows((h, l) => {
            uint p; GetWindowThreadProcessId(h, out p);
            if (!pids.Contains(p)) return true;
            var csb = new StringBuilder(128); GetClassName(h, csb, csb.Capacity);
            string cls = csb.ToString();
            bool vis = IsWindowVisible(h);
            bool min = IsIconic(h);

            var wp = new WINDOWPLACEMENT();
            wp.length = Marshal.SizeOf(typeof(WINDOWPLACEMENT));
            GetWindowPlacement(h, ref wp);
            int nw = Math.Max(0, wp.rcNormalPosition.Right - wp.rcNormalPosition.Left);
            int nh = Math.Max(0, wp.rcNormalPosition.Bottom - wp.rcNormalPosition.Top);
            int rw = nw, rh = nh;
            if (vis && !min) {
                RECT wr;
                if (GetWindowRect(h, out wr)) {
                    int cw = Math.Max(0, wr.Right - wr.Left);
                    int ch = Math.Max(0, wr.Bottom - wr.Top);
                    if (cw > 0 && ch > 0) { rw = cw; rh = ch; }
                }
            }
            int style = GetWindowLong(h, -16); // GWL_STYLE
            int monW = 0, monH = 0;
            IntPtr hMon = MonitorFromWindow(h, 2); // MONITOR_DEFAULTTONEAREST
            if (hMon != IntPtr.Zero) {
                var mi = new MONITORINFO();
                mi.cbSize = Marshal.SizeOf(typeof(MONITORINFO));
                if (GetMonitorInfo(hMon, ref mi)) {
                    monW = Math.Max(0, mi.rcMonitor.Right - mi.rcMonitor.Left);
                    monH = Math.Max(0, mi.rcMonitor.Bottom - mi.rcMonitor.Top);
                }
            }

            var tsb = new StringBuilder(128); GetWindowText(h, tsb, tsb.Capacity);
            string ttl = tsb.ToString().Trim();
            string reason;
            if (IsWeChatMainWindowCandidate(cls, ttl, rw, rh, style, monW, monH, out reason)) {
                long area = (long)rw * (long)rh;
                res.Add(new long[] { h.ToInt64(), vis ? 1 : 0, min ? 1 : 0, 1, area });
            } else if (droppedLog != null && vis && !min && rw >= 100 && rh >= 100) {
                droppedLog.Add(cls + "|" + rw + "|" + rh + "|" + reason);
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }

    public static void WakeBottomNoActivate(long hwndVal) {
        IntPtr h = new IntPtr(hwndVal);
        ShowWindow(h, 4); // SW_SHOWNOACTIVATE
        SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0053); // HWND_BOTTOM | NOACTIVATE | SHOWWINDOW
    }

    public static void SendToBottom(long hwndVal) {
        IntPtr h = new IntPtr(hwndVal);
        if (GetForegroundWindow() == h) return;
        SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0013);
    }

    public static bool RestoreIfNotForeground(long hwndVal, string origin) {
        IntPtr h = new IntPtr(hwndVal);
        if (GetForegroundWindow() == h) return false;
        if (origin == "tray") return ShowWindow(h, 0);      // SW_HIDE
        if (origin == "minimized") return ShowWindow(h, 7); // SW_SHOWMINNOACTIVE
        return false;
    }

    public static Bitmap CaptureWindowBitmap(long hwndVal) {
        RECT r;
        if (!GetWindowRect(new IntPtr(hwndVal), out r)) return null;
        int w = r.Right - r.Left, h = r.Bottom - r.Top;
        if (w < 260 || h < 220) return null;
        var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr hdc = g.GetHdc();
            bool ok = PrintWindow(new IntPtr(hwndVal), hdc, 2); // PW_RENDERFULLCONTENT (works behind other windows!)
            g.ReleaseHdc(hdc);
            if (!ok) { bmp.Dispose(); return null; }
        }
        return bmp;
    }

    public static int FindVerticalDivider(Bitmap bmp) {
        int w = bmp.Width, h = bmp.Height;
        int bestX = (int)(w * 0.34);
        double bestScore = -1;
        for (int x = (int)(w * 0.22); x <= (int)(w * 0.45); x++) {
            double score = 0;
            for (int y = 70; y < h - 40; y += 8) {
                Color l = bmp.GetPixel(x - 1, y);
                Color c = bmp.GetPixel(x, y);
                Color r = bmp.GetPixel(x + 1, y);
                int dl = Math.Abs(c.R - l.R) + Math.Abs(c.G - l.G) + Math.Abs(c.B - l.B);
                int dr = Math.Abs(c.R - r.R) + Math.Abs(c.G - r.G) + Math.Abs(c.B - r.B);
                if (dl > 8 && dr > 8) score += 1.0;
            }
            if (score > bestScore) { bestScore = score; bestX = x; }
        }
        return bestScore >= 12 ? bestX : (int)(w * 0.34);
    }

    public static int FindInputDividerY(Bitmap bmp, int paneX) {
        int w = bmp.Width, h = bmp.Height;
        int bestY = (int)(h * 0.72);
        double bestScore = -1;
        for (int y = (int)(h * 0.55); y <= (int)(h * 0.88); y++) {
            double score = 0;
            for (int x = paneX + 20; x < w - 20; x += 12) {
                Color u = bmp.GetPixel(x, y - 1);
                Color c = bmp.GetPixel(x, y);
                Color d = bmp.GetPixel(x, y + 1);
                Color e = bmp.GetPixel(x, Math.Min(h - 1, y + 2)); // the line may be 2px thick
                int du = Math.Abs(c.R - u.R) + Math.Abs(c.G - u.G) + Math.Abs(c.B - u.B);
                int dd = Math.Abs(c.R - d.R) + Math.Abs(c.G - d.G) + Math.Abs(c.B - d.B);
                int de = Math.Abs(c.R - e.R) + Math.Abs(c.G - e.G) + Math.Abs(c.B - e.B);
                if (du > 8 && (dd > 8 || de > 8)) score += 1.0;
            }
            if (score > bestScore) { bestScore = score; bestY = y; }
        }
        return bestScore >= 12 ? bestY : (int)(h * 0.72);
    }

    public static bool IsGreenBubble(Bitmap bmp, int x, int y, int w, int h) {
        int greenHits = 0, samples = 0;
        int x0 = Math.Max(0, x - 6), x1 = Math.Min(bmp.Width - 1, x + w + 6);
        int y0 = Math.Max(0, y - 4), y1 = Math.Min(bmp.Height - 1, y + h + 4);
        for (int yy = y0; yy <= y1; yy += Math.Max(1, (y1 - y0) / 4)) {
            for (int xx = x0; xx <= x1; xx += Math.Max(1, (x1 - x0) / 6)) {
                Color c = bmp.GetPixel(xx, yy);
                samples++;
                if (c.G > c.R + 22 && c.G > c.B + 22 && c.G > 110) greenHits++;
            }
        }
        return samples > 0 && (greenHits * 4 >= samples);
    }

    public static bool HasRedBadgeLeftOf(Bitmap bmp, int railX, int textX, int y) {
        int x0 = Math.Max(railX, textX - 58);
        int x1 = Math.Max(x0, textX - 4);
        int y0 = Math.Max(0, y - 10);
        int y1 = Math.Min(bmp.Height - 1, y + 18);
        int redHits = 0;
        for (int yy = y0; yy <= y1; yy += 2) {
            for (int xx = x0; xx <= x1; xx += 2) {
                Color c = bmp.GetPixel(xx, yy);
                if (c.R > 210 && c.G < 85 && c.B < 85) {
                    redHits++;
                    if (redHits >= 4) return true;
                }
            }
        }
        return false;
    }

    public static string ComputeFrameHash(Bitmap bmp) {
        int divX = FindVerticalDivider(bmp);
        int inputY = FindInputDividerY(bmp, divX);
        return ComputeFrameHash(bmp, divX, inputY);
    }

    // Exact full-pixel LockBits + SHA-256 over [Session List] + [Chat Pane], strictly excluding input box (y >= inputY)
    public static string ComputeFrameHash(Bitmap bmp, int divX, int inputY) {
        int w = bmp.Width, h = bmp.Height;
        if (w <= 0 || h <= 0) return "";
        int railX = (w >= 100) ? Math.Max(46, (int)(w * 0.055)) : 0;
        if (railX >= w - 1) railX = 0;
        int dX = (divX > railX && divX < w) ? divX : Math.Max(railX + 1, (int)(w * 0.34));
        if (dX >= w) dX = w - 1;
        int inY = (inputY > 0 && inputY <= h) ? inputY : Math.Max(1, (int)(h * 0.72));
        if (inY > h) inY = h;

        var rect = new Rectangle(0, 0, w, h);
        BitmapData data = bmp.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        try {
            int stride = Math.Abs(data.Stride);
            int totalBytes = stride * h;
            byte[] pixels = new byte[totalBytes];
            Marshal.Copy(data.Scan0, pixels, 0, totalBytes);

            using (var sha = SHA256.Create()) {
                byte[] header = Encoding.ASCII.GetBytes(w + ":" + h + ":" + railX + ":" + dX + ":" + inY + "|");
                sha.TransformBlock(header, 0, header.Length, null, 0);

                // Region 1: Left session list [railX, dX) x [0, h)
                int leftOffset = railX * 3;
                int leftLen = (dX - railX) * 3;
                if (leftLen > 0) {
                    for (int y = 0; y < h; y++) {
                        sha.TransformBlock(pixels, y * stride + leftOffset, leftLen, null, 0);
                    }
                }

                // Region 2: Right chat pane [dX, w) x [0, inY) — excludes input box below inY (cursor blink)
                int rightOffset = dX * 3;
                int rightLen = (w - dX) * 3;
                if (rightLen > 0 && inY > 0) {
                    for (int y = 0; y < inY; y++) {
                        sha.TransformBlock(pixels, y * stride + rightOffset, rightLen, null, 0);
                    }
                }

                sha.TransformFinalBlock(new byte[0], 0, 0);
                byte[] digest = sha.Hash;
                var sb = new StringBuilder(32);
                for (int i = 0; i < 16 && i < digest.Length; i++) {
                    sb.Append(digest[i].ToString("x2"));
                }
                return sb.ToString();
            }
        } finally {
            bmp.UnlockBits(data);
        }
    }

    public static byte[] EncodePngBytes(Bitmap bmp, int scale) {
        if (scale <= 1) {
            using (var ms = new MemoryStream()) {
                bmp.Save(ms, ImageFormat.Png);
                return ms.ToArray();
            }
        }
        int sw = bmp.Width * scale, sh = bmp.Height * scale;
        using (var up = new Bitmap(sw, sh, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(up)) {
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.HighQuality;
                g.DrawImage(bmp, 0, 0, sw, sh);
            }
            using (var ms = new MemoryStream()) {
                up.Save(ms, ImageFormat.Png);
                return ms.ToArray();
            }
        }
    }
}
"@

$listCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::List)
$itemCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem)
$textCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)

# Pre-load Windows built-in zh-Hans-CN WinRT OCR engine ONCE at startup
$script:OcrEngine = $null
$script:AsTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
try {
    [void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
    [void][Windows.Storage.Streams.DataWriter, Windows.Storage.Streams, ContentType=WindowsRuntime]
    [void][Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
    [void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
    [void][Windows.Media.Ocr.OcrEngine, Windows.Media.Ocr, ContentType=WindowsRuntime]
    [void][Windows.Globalization.Language, Windows.Globalization, ContentType=WindowsRuntime]
    $lang = New-Object Windows.Globalization.Language("zh-Hans-CN")
    $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
    if ($null -eq $script:OcrEngine) {
        $script:OcrEngine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    }
} catch {}

function Await-GoutouRT($op, $resultType) {
    $netTask = $script:AsTaskGeneric.MakeGenericMethod($resultType).Invoke($null, @($op))
    $netTask.Wait(-1) | Out-Null
    return $netTask.Result
}

function Invoke-GoutouWindowOcr([long]$hwndVal, [bool]$isFg) {
    if ($null -eq $script:OcrEngine) { return $null }
    $bmp = [GoutouWinHelper]::CaptureWindowBitmap($hwndVal)
    if ($null -eq $bmp) { return $null }
    try {
        $winW = $bmp.Width
        $winH = $bmp.Height
        $divX = [GoutouWinHelper]::FindVerticalDivider($bmp)
        $inputY = [GoutouWinHelper]::FindInputDividerY($bmp, $divX)
        $railX = [int]([Math]::Max(46, $winW * 0.055))
        $ocrScale = if ($winW -le 1400) { 2 } else { 1 }
        $pngBytes = [GoutouWinHelper]::EncodePngBytes($bmp, $ocrScale)

        $stream = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        $writer = New-Object Windows.Storage.Streams.DataWriter($stream.GetOutputStreamAt(0))
        $writer.WriteBytes($pngBytes)
        [void](Await-GoutouRT ($writer.StoreAsync()) ([UInt32]))
        $stream.Seek(0)
        $dec = Await-GoutouRT ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $sbmp = Await-GoutouRT ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $ocrRes = Await-GoutouRT ($script:OcrEngine.RecognizeAsync($sbmp)) ([Windows.Media.Ocr.OcrResult])

        $invScale = 1.0 / [double]$ocrScale
        $linesOut = @()
        foreach ($ln in $ocrRes.Lines) {
            $txt = ($ln.Text + "").Trim()
            if ($txt.Length -eq 0) { continue }
            $minX = 99999.0; $minY = 99999.0; $maxX = 0.0; $maxY = 0.0
            foreach ($wd in $ln.Words) {
                $r = $wd.BoundingRect
                if ($r.X -lt $minX) { $minX = $r.X }
                if ($r.Y -lt $minY) { $minY = $r.Y }
                if (($r.X + $r.Width) -gt $maxX) { $maxX = $r.X + $r.Width }
                if (($r.Y + $r.Height) -gt $maxY) { $maxY = $r.Y + $r.Height }
            }
            $minX = $minX * $invScale
            $minY = $minY * $invScale
            $maxX = $maxX * $invScale
            $maxY = $maxY * $invScale
            $bw = [Math]::Max(1.0, $maxX - $minX)
            $bh = [Math]::Max(1.0, $maxY - $minY)
            $isGreen = $false
            $hasRed = $false
            if ($minX -ge $divX -and $minY -ge 54 -and $minY -lt $inputY) {
                $isGreen = [GoutouWinHelper]::IsGreenBubble($bmp, [int]$minX, [int]$minY, [int]$bw, [int]$bh)
            } elseif ($minX -lt $divX -and $minX -ge $railX -and $minY -ge 48) {
                $hasRed = [GoutouWinHelper]::HasRedBadgeLeftOf($bmp, $railX, [int]$minX, [int]$minY)
            }
            $linesOut += @{
                text = $txt
                x = [double]$minX
                y = [double]$minY
                w = [double]$bw
                h = [double]$bh
                is_green = $isGreen
                has_red_badge = $hasRed
            }
        }
        return @{
            width = $winW
            height = $winH
            div_x = $divX
            input_y = $inputY
            is_foreground = $isFg
            lines = @($linesOut)
        }
    } finally {
        $bmp.Dispose()
    }
}

function Invoke-GoutouWindowRawCapture([long]$hwndVal, [bool]$isFg, [string]$lastHash) {
    $bmp = [GoutouWinHelper]::CaptureWindowBitmap($hwndVal)
    if ($null -eq $bmp) { return $null }
    try {
        $winW = $bmp.Width
        $winH = $bmp.Height
        $divX = [GoutouWinHelper]::FindVerticalDivider($bmp)
        $inputY = [GoutouWinHelper]::FindInputDividerY($bmp, $divX)
        $fh = [GoutouWinHelper]::ComputeFrameHash($bmp, $divX, $inputY)
        if ($lastHash -ne "" -and $fh -eq $lastHash) {
            return @{ hwnd = $hwndVal; unchanged = $true; frame_hash = $fh }
        }
        $pngBytes = [GoutouWinHelper]::EncodePngBytes($bmp, 1)
        return @{
            hwnd = $hwndVal
            unchanged = $false
            frame_hash = $fh
            width = $winW
            height = $winH
            div_x = $divX
            input_y = $inputY
            is_foreground = $isFg
            png_b64 = [Convert]::ToBase64String($pngBytes)
        }
    } finally {
        $bmp.Dispose()
    }
}

function Invoke-GoutouProbe([int]$KeepBottom, [int]$AutoWake, [int]$RawPngMode, [string]$LastFrameHashMap) {
    $procs = @()
    $procs += Get-Process -Name "Weixin" -ErrorAction SilentlyContinue
    $procs += Get-Process -Name "WeChat" -ErrorAction SilentlyContinue
    if ($procs.Count -eq 0) {
        return (@{ status = "wechat_not_running"; detail = "未检测到运行中的 PC 微信进程（Weixin.exe / WeChat.exe）"; wechat_version = ""; woke_hwnd = 0; woke_origin = ""; window_hashes = @{}; dropped_windows = @(); sessions = @(); open_chats = @(); ocr_windows = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    $ver = ""
    foreach ($p in $procs) {
        if ($p.Path) {
            try { $ver = (Get-Item $p.Path).VersionInfo.FileVersion; break } catch {}
        }
    }

    $pidSet = New-Object 'System.Collections.Generic.HashSet[uint32]'
    foreach ($p in $procs) { [void]$pidSet.Add([uint32]$p.Id) }
    $droppedList = New-Object 'System.Collections.Generic.List[string]'
    $wins = [GoutouWinHelper]::FindWeChatWindows($pidSet, $droppedList)
    $droppedOut = @()
    foreach ($dl in $droppedList) {
        $segs = $dl.Split("|")
        if ($segs.Count -ge 4) {
            $droppedOut += @{ class_name = $segs[0]; width = [int]$segs[1]; height = [int]$segs[2]; reason = $segs[3] }
        }
    }
    if ($wins.Count -eq 0) {
        return (@{ status = "wechat_minimized_to_tray"; detail = "PC 微信已缩进托盘，请点托盘图标在桌面 1 展开主窗口"; wechat_version = $ver; woke_hwnd = 0; woke_origin = ""; window_hashes = @{}; dropped_windows = @($droppedOut); sessions = @(); open_chats = @(); ocr_windows = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    $lastHashByHwnd = @{}
    if ($LastFrameHashMap -ne "") {
        foreach ($pair in $LastFrameHashMap.Split(",")) {
            $kv = $pair.Split("=")
            if ($kv.Count -eq 2 -and $kv[0] -ne "" -and $kv[1] -ne "") {
                $lastHashByHwnd[$kv[0]] = $kv[1]
            }
        }
    }

    $hasActiveVisible = $false
    foreach ($w in $wins) {
        if ($w[1] -eq 1 -and $w[2] -eq 0) { $hasActiveVisible = $true; break }
    }

    $wokeHwnd = [long]0
    $wokeOrigin = ""
    if (-not $hasActiveVisible -and $AutoWake -eq 1) {
        $bestMain = $null
        foreach ($w in $wins) {
            if ($w[3] -eq 1) {
                if ($null -eq $bestMain -or $w[4] -gt $bestMain[4]) { $bestMain = $w }
            }
        }
        if ($null -ne $bestMain) {
            $wokeHwnd = [long]$bestMain[0]
            $wokeOrigin = if ($bestMain[1] -eq 0) { "tray" } else { "minimized" }
            [GoutouWinHelper]::WakeBottomNoActivate($wokeHwnd)
            Start-Sleep -Milliseconds 220
            $wins = [GoutouWinHelper]::FindWeChatWindows($pidSet, $null)
        }
    }

    $fgHwnd = [GoutouWinHelper]::GetForegroundWindow().ToInt64()
    $allInactive = $true
    $sessionsOut = @()
    $openChatsOut = @()
    $ocrWindowsOut = @()
    $sawRichTree = $false
    $visibleHandles = @()

    foreach ($w in $wins) {
        $hwndVal = [long]$w[0]
        $isVis = ($w[1] -eq 1)
        $isMin = ($w[2] -eq 1)
        if (-not $isVis -or $isMin) { continue }
        $allInactive = $false
        $visibleHandles += ,@($hwndVal, ($hwndVal -eq $fgHwnd))
        $hPtr = [IntPtr]$hwndVal
        if (($KeepBottom -eq 1 -or $hwndVal -eq $wokeHwnd) -and $hwndVal -ne $fgHwnd) {
            [GoutouWinHelper]::SendToBottom($hwndVal)
        }

        $el = [System.Windows.Automation.AutomationElement]::FromHandle($hPtr)
        if ($null -eq $el) { continue }
        $winRect = $el.Current.BoundingRectangle
        if ($winRect.IsEmpty -or $winRect.Width -lt 100) { continue }

        $lists = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, $listCond)
        if ($lists.Count -gt 0) { $sawRichTree = $true }

        $sessionList = $null
        $msgList = $null
        for ($i = 0; $i -lt $lists.Count; $i++) {
            $lst = $lists.Item($i)
            $lname = ($lst.Current.Name + "")
            $lrect = $lst.Current.BoundingRectangle
            if ($lname -match "会话|Chats|Session") {
                $sessionList = $lst
            } elseif ($lname -match "消息|Messages|聊天") {
                $msgList = $lst
            } elseif (-not $lrect.IsEmpty -and $lrect.Width -gt 120 -and $lrect.Height -gt 180) {
                if ($lrect.X -lt ($winRect.X + $winRect.Width * 0.42) -and $null -eq $sessionList) {
                    $sessionList = $lst
                } elseif ($lrect.X -ge ($winRect.X + $winRect.Width * 0.25) -and $null -eq $msgList) {
                    $msgList = $lst
                }
            }
        }

        if ($null -ne $sessionList) {
            $items = $sessionList.FindAll([System.Windows.Automation.TreeScope]::Children, $itemCond)
            $maxS = [Math]::Min($items.Count, 18)
            for ($j = 0; $j -lt $maxS; $j++) {
                $it = $items.Item($j)
                $txts = @()
                $tNodes = $it.FindAll([System.Windows.Automation.TreeScope]::Descendants, $textCond)
                for ($k = 0; $k -lt [Math]::Min($tNodes.Count, 8); $k++) {
                    $tn = ($tNodes.Item($k).Current.Name + "").Trim()
                    if ($tn.Length -gt 0) { $txts += $tn }
                }
                $sessionsOut += @{ raw_name = ($it.Current.Name + ""); child_texts = @($txts) }
            }
        }

        if ($null -ne $msgList) {
            $paneRect = $msgList.Current.BoundingRectangle
            $chatTitle = ($el.Current.Name + "").Trim()
            if ($chatTitle -eq "微信" -or $chatTitle -eq "WeChat" -or $chatTitle -eq "Weixin") { $chatTitle = "" }
            $headerTexts = $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, $textCond)
            for ($hIdx = 0; $hIdx -lt [Math]::Min($headerTexts.Count, 60); $hIdx++) {
                $ht = $headerTexts.Item($hIdx)
                $hr = $ht.Current.BoundingRectangle
                $hn = ($ht.Current.Name + "").Trim()
                if ($hn.Length -gt 0 -and -not $hr.IsEmpty -and $hr.X -ge ($paneRect.X - 20) -and $hr.Y -lt $paneRect.Y -and $hr.Y -ge $winRect.Y) {
                    $chatTitle = $hn
                    break
                }
            }
            $mItems = $msgList.FindAll([System.Windows.Automation.TreeScope]::Children, $itemCond)
            $startIdx = [Math]::Max(0, $mItems.Count - 20)
            $bubbles = @()
            for ($m = $startIdx; $m -lt $mItems.Count; $m++) {
                $mi = $mItems.Item($m)
                $mName = ($mi.Current.Name + "").Trim()
                $tNodes = $mi.FindAll([System.Windows.Automation.TreeScope]::Descendants, $textCond)
                $bText = $mName
                $bRect = $mi.Current.BoundingRectangle
                if ($tNodes.Count -gt 0) {
                    $parts = @()
                    for ($k = 0; $k -lt [Math]::Min($tNodes.Count, 6); $k++) {
                        $tn = ($tNodes.Item($k).Current.Name + "").Trim()
                        if ($tn.Length -gt 0) {
                            $parts += $tn
                            $tr = $tNodes.Item($k).Current.BoundingRectangle
                            if (-not $tr.IsEmpty -and $tr.Width -gt 4) { $bRect = $tr }
                        }
                    }
                    if ($parts.Count -gt 0) { $bText = ($parts -join " ") }
                }
                if ($bText.Length -gt 0) {
                    $bubbles += @{ text = $bText; x = [double]$bRect.X; w = [double]$bRect.Width }
                }
            }
            $openChatsOut += @{
                title = $chatTitle
                is_foreground = ($hwndVal -eq $fgHwnd)
                pane_x = [double]$paneRect.X
                pane_w = [double]$paneRect.Width
                bubbles = @($bubbles)
            }
        }
    }

    if ($allInactive) {
        return (@{ status = "wechat_minimized_to_tray"; detail = "PC 微信已最小化或缩进托盘（手机一呼自动在桌面 1 底层展开直读）"; wechat_version = $ver; woke_hwnd = $wokeHwnd; woke_origin = $wokeOrigin; sessions = @(); open_chats = @(); ocr_windows = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    # Automatic Fallback for WeChat 4.2+:
    # - RawPngMode=1: return lightweight frame-hash + 1x PNG for Python Dual-Zone RapidOCR (0% CPU when unchanged!)
    # - RawPngMode=0: built-in Windows zh-Hans WinRT OCR fallback (zero pip dependencies)
    if (-not $sawRichTree) {
        if ($RawPngMode -eq 1) {
            $rawWindowsOut = @()
            $winHashesOut = @{}
            $allUnchanged = ($visibleHandles.Count -gt 0)
            foreach ($vh in $visibleHandles) {
                $hwKey = ([long]$vh[0]).ToString()
                $prevH = if ($lastHashByHwnd.ContainsKey($hwKey)) { [string]$lastHashByHwnd[$hwKey] } else { "" }
                $cap = Invoke-GoutouWindowRawCapture -hwndVal ([long]$vh[0]) -isFg ([bool]$vh[1]) -lastHash $prevH
                if ($null -ne $cap) {
                    $winHashesOut[$hwKey] = ($cap.frame_hash + "")
                    if (-not $cap.unchanged) {
                        $allUnchanged = $false
                        $rawWindowsOut += $cap
                    }
                } else {
                    $allUnchanged = $false
                }
            }
            if ($allUnchanged -and $winHashesOut.Count -gt 0) {
                return (@{
                    status = "unchanged"
                    detail = "PC 微信 $ver 常驻静默监听中（画面未变化，0 耗时跳过）"
                    wechat_version = $ver
                    window_hashes = $winHashesOut
                    dropped_windows = @($droppedOut)
                    woke_hwnd = $wokeHwnd
                    woke_origin = $wokeOrigin
                    sessions = @()
                    open_chats = @()
                    ocr_windows = @()
                    raw_windows = @()
                } | ConvertTo-Json -Depth 6 -Compress)
            }
            if ($rawWindowsOut.Count -gt 0) {
                return (@{
                    status = "ok"
                    detail = "PC 微信 $ver 桌面 1 后台无感直读在线（RapidOCR 高清分区识别，零手机截屏）"
                    wechat_version = $ver
                    window_hashes = $winHashesOut
                    dropped_windows = @($droppedOut)
                    woke_hwnd = $wokeHwnd
                    woke_origin = $wokeOrigin
                    sessions = @()
                    open_chats = @()
                    ocr_windows = @()
                    raw_windows = @($rawWindowsOut)
                } | ConvertTo-Json -Depth 6 -Compress)
            }
        }
        foreach ($vh in $visibleHandles) {
            $ocrWin = Invoke-GoutouWindowOcr -hwndVal ([long]$vh[0]) -isFg ([bool]$vh[1])
            if ($null -ne $ocrWin -and $ocrWin.lines.Count -gt 0) {
                $ocrWindowsOut += $ocrWin
            }
        }
        if ($ocrWindowsOut.Count -gt 0) {
            return (@{
                status = "ok"
                detail = "PC 微信 $ver 桌面 1 后台无感直读在线（Windows 原生离线识别，零手机截屏）"
                wechat_version = $ver
                window_hashes = @{}
                dropped_windows = @($droppedOut)
                woke_hwnd = $wokeHwnd
                woke_origin = $wokeOrigin
                sessions = @()
                open_chats = @()
                ocr_windows = @($ocrWindowsOut)
                raw_windows = @()
            } | ConvertTo-Json -Depth 6 -Compress)
        }
        return (@{ status = "uia_tree_hidden_need_accessibility_launch"; detail = "未能从微信 $ver 读取到控件或画面，请确认微信已完成登录且桌面 1 主界面正常显示"; wechat_version = $ver; window_hashes = @{}; dropped_windows = @($droppedOut); woke_hwnd = $wokeHwnd; woke_origin = $wokeOrigin; sessions = @(); open_chats = @(); ocr_windows = @(); raw_windows = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    return (@{
        status = "ok"
        detail = "PC 微信 $ver 桌面 1 无感直读在线（$($sessionsOut.Count) 个会话 / $($openChatsOut.Count) 个窗口）"
        wechat_version = $ver
        window_hashes = @{}
        dropped_windows = @($droppedOut)
        woke_hwnd = $wokeHwnd
        woke_origin = $wokeOrigin
        sessions = @($sessionsOut)
        open_chats = @($openChatsOut)
        ocr_windows = @()
    } | ConvertTo-Json -Depth 6 -Compress)
}

Write-Output '{"ready":true}'
while ($true) {
    $line = [Console]::In.ReadLine()
    if ($null -eq $line) { break }
    $cmd = $line.Trim()
    if ($cmd -eq "" -or $cmd -eq "QUIT") { break }
    $parts = $cmd.Split(" ")
    if ($parts[0] -eq "PROBE") {
        $kb = if ($parts.Count -gt 1) { [int]$parts[1] } else { 0 }
        $aw = if ($parts.Count -gt 2) { [int]$parts[2] } else { 0 }
        $rawMode = if ($parts.Count -gt 3) { [int]$parts[3] } else { 0 }
        $lastH = if ($parts.Count -gt 4) { $parts[4] } else { "" }
        Write-Output (Invoke-GoutouProbe -KeepBottom $kb -AutoWake $aw -RawPngMode $rawMode -LastFrameHashMap $lastH)
    } elseif ($parts[0] -eq "RESTORE" -and $parts.Count -ge 3) {
        $hw = [long]$parts[1]
        $org = $parts[2]
        $did = [GoutouWinHelper]::RestoreIfNotForeground($hw, $org)
        Write-Output (@{ ok = $true; restored = $did } | ConvertTo-Json -Compress)
    } else {
        Write-Output '{"ok":false,"error":"unknown_cmd"}'
    }
}
'''


def _extract_json_object_line(raw: str) -> Optional[Dict[str, Any]]:
    """Extract the last complete JSON object line from PowerShell stdout safely (handles nested braces)."""
    for line in reversed(raw.splitlines()):
        s = line.strip().lstrip("\ufeff")
        if s.startswith("{") and s.endswith("}"):
            try:
                parsed = json.loads(s)
                if isinstance(parsed, dict):
                    return parsed
            except Exception:
                continue
    return None


class _PersistentWindowsUIAWorker:
    """Warm PowerShell Hybrid UIA + Native WinRT OCR worker (loads helpers ONCE at startup)."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._proc: Optional[subprocess.Popen[bytes]] = None
        script_hash = hashlib.sha256(_PS_UIA_WORKER_SCRIPT.encode("utf-8")).hexdigest()[:12]
        self._script_path = Path(tempfile.gettempdir()) / f"goutou_uia_worker_{script_hash}.ps1"

    def _ensure_script_file_locked(self) -> Path:
        if not self._script_path.exists():
            self._script_path.write_text(_PS_UIA_WORKER_SCRIPT, encoding="utf-8-sig")
        return self._script_path

    def _ensure_started_locked(self, timeout: float = 10.0) -> None:
        if self._proc is not None and self._proc.poll() is None:
            return
        self._kill_locked()
        script_file = self._ensure_script_file_locked()
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0x08000000) if os.name == "nt" else 0
        self._proc = subprocess.Popen(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script_file)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            creationflags=creationflags,
        )
        ready_line = self._readline_with_timeout_locked(timeout=timeout)
        if not ready_line or '"ready":true' not in ready_line:
            self._kill_locked()
            raise RuntimeError("Windows WeChat hybrid worker failed to initialize")

    def _readline_with_timeout_locked(self, timeout: float) -> str:
        proc = self._proc
        if proc is None or proc.stdout is None:
            return ""
        result: List[str] = []

        def _reader() -> None:
            try:
                raw_line = proc.stdout.readline()  # type: ignore[union-attr]
                if raw_line:
                    result.append(raw_line.decode("utf-8", errors="replace").strip())
            except Exception:
                pass

        t = threading.Thread(target=_reader, daemon=True)
        t.start()
        t.join(timeout=timeout)
        if t.is_alive():
            self._kill_locked()
            raise TimeoutError(f"WeChat worker timed out after {timeout:.1f}s")
        return result[0] if result else ""

    def _send_cmd(self, cmd: str, timeout: float = 8.0) -> Optional[Dict[str, Any]]:
        with self._lock:
            self._ensure_started_locked(timeout=max(timeout, 10.0))
            assert self._proc is not None and self._proc.stdin is not None
            self._proc.stdin.write((cmd + "\n").encode("utf-8"))
            self._proc.stdin.flush()
            line = self._readline_with_timeout_locked(timeout=timeout)
            return _extract_json_object_line(line)

    def probe(
        self,
        keep_bottom: bool = False,
        auto_wake: bool = False,
        raw_png_mode: bool = False,
        last_frame_hashes: Optional[Dict[int, str]] = None,
        timeout: float = 8.0,
    ) -> Dict[str, Any]:
        pairs: List[str] = []
        if isinstance(last_frame_hashes, dict):
            for hw, fh in list(last_frame_hashes.items())[:8]:
                try:
                    hw_i = int(hw)
                except Exception:
                    continue
                fh_clean = re.sub(r"[^0-9a-fA-F]", "", str(fh or ""))[:64]
                if hw_i and fh_clean:
                    pairs.append(f"{hw_i}={fh_clean}")
        h_arg = ",".join(pairs)[:512]
        cmd = f"PROBE {1 if keep_bottom else 0} {1 if auto_wake else 0} {1 if raw_png_mode else 0}"
        if h_arg:
            cmd += f" {h_arg}"
        data = self._send_cmd(cmd, timeout=timeout)
        if data is None:
            return {
                "status": "probe_empty",
                "detail": "微信伴侣探测未返回数据",
                "wechat_version": "",
                "window_hashes": {},
                "dropped_windows": [],
                "woke_hwnd": 0,
                "woke_origin": "",
                "sessions": [],
                "open_chats": [],
                "ocr_windows": [],
                "raw_windows": [],
            }
        return data

    def restore_window(self, hwnd: int, origin: str, timeout: float = 3.0) -> bool:
        if not hwnd or origin not in ("tray", "minimized"):
            return False
        try:
            res = self._send_cmd(f"RESTORE {int(hwnd)} {origin}", timeout=timeout)
            return bool(res and res.get("restored"))
        except Exception:
            return False

    def close(self) -> None:
        with self._lock:
            if self._proc is not None and self._proc.poll() is None and self._proc.stdin is not None:
                try:
                    self._proc.stdin.write(b"QUIT\n")
                    self._proc.stdin.flush()
                    self._proc.wait(timeout=1.0)
                except Exception:
                    pass
            self._kill_locked()

    def _kill_locked(self) -> None:
        if self._proc is not None:
            try:
                self._proc.kill()
            except Exception:
                pass
            self._proc = None


_GLOBAL_WORKER: Optional[_PersistentWindowsUIAWorker] = None
_GLOBAL_WORKER_LOCK = threading.Lock()


def _get_worker() -> _PersistentWindowsUIAWorker:
    global _GLOBAL_WORKER
    with _GLOBAL_WORKER_LOCK:
        if _GLOBAL_WORKER is None:
            _GLOBAL_WORKER = _PersistentWindowsUIAWorker()
        return _GLOBAL_WORKER


def restore_windows_wechat_window(hwnd: int, origin: str) -> bool:
    """Silently return an auto-woken WeChat window to its original tray/minimized state (if not foreground)."""
    if os.name != "nt" or not hwnd or origin not in ("tray", "minimized"):
        return False
    return _get_worker().restore_window(hwnd, origin)


_LAST_FRAME_HASHES: Dict[int, str] = {}
_LAST_FRAME_HASHES_LOCK = threading.Lock()


def commit_frame_hashes(frame_hashes: Optional[Dict[int, str]]) -> None:
    """Commit per-hwnd frame hashes ONLY after ingest succeeds."""
    if not isinstance(frame_hashes, dict) or not frame_hashes:
        return
    with _LAST_FRAME_HASHES_LOCK:
        for hw, fh in frame_hashes.items():
            try:
                hw_i = int(hw)
            except Exception:
                continue
            fh_s = str(fh or "").strip()
            if hw_i and fh_s:
                _LAST_FRAME_HASHES[hw_i] = fh_s


def reset_frame_hashes() -> None:
    with _LAST_FRAME_HASHES_LOCK:
        _LAST_FRAME_HASHES.clear()


def probe_windows_wechat_uia(
    keep_bottom: bool = False,
    auto_wake: bool = False,
    timeout: float = 8.0,
    skip_unchanged: bool = True,
    last_frame_hashes: Optional[Dict[int, str]] = None,
) -> Dict[str, Any]:
    """Capture a single read-only UIA (or RapidOCR / WinRT OCR fallback) snapshot of PC WeChat on Windows.

    Note: per-hwnd frame hashes are returned in `frame_hashes` and MUST be committed only after ingest succeeds.
    """
    if os.name != "nt":
        return {
            "companion_status": {
                "running": False,
                "state": "unsupported_os",
                "detail": "WeChat companion requires Windows",
                "wechat_version": "",
            },
            "woke_hwnd": 0,
            "woke_origin": "",
            "frame_hashes": {},
            "sessions": [],
            "open_chats": [],
        }

    use_rapid = _get_rapidocr() is not None
    if last_frame_hashes is not None:
        active_hashes = dict(last_frame_hashes) if (use_rapid and skip_unchanged) else {}
    else:
        with _LAST_FRAME_HASHES_LOCK:
            active_hashes = dict(_LAST_FRAME_HASHES) if (use_rapid and skip_unchanged) else {}

    try:
        data = _get_worker().probe(
            keep_bottom=keep_bottom,
            auto_wake=auto_wake,
            raw_png_mode=use_rapid,
            last_frame_hashes=active_hashes,
            timeout=timeout,
        )
    except Exception as exc:
        return {
            "companion_status": {
                "running": True,
                "state": "probe_error",
                "detail": f"微信探测异常: {exc}",
                "wechat_version": "",
            },
            "woke_hwnd": 0,
            "woke_origin": "",
            "frame_hashes": {},
            "sessions": [],
            "open_chats": [],
        }

    return convert_raw_uia_probe(data)


def make_chat_opener() -> Any:
    """替你点开聊天的那只手：只有 Windows、装了认字引擎才有；没有就只看不点。"""
    if os.name != "nt":
        return None
    try:
        from server.chat_opener import ChatOpener
    except ImportError:
        from chat_opener import ChatOpener  # type: ignore[no-redef]

    def read(strips: List[Any]) -> List[Tuple[str, float]]:
        engine = _get_rapidocr()
        return [(str(t or ""), float(c or 0.0)) for t, c in engine.text_rec(strips)[0]] if engine is not None and strips else []

    return ChatOpener(read)


def _repeated_names(sessions: List[Dict[str, Any]]) -> List[str]:
    """同一屏里出现两次的名字：光看名字分不出是谁，宁可不认也不能混成一个人。"""
    names = [str(s.get("contact_name") or "") for s in sessions]
    return sorted({n for n in names if n and names.count(n) > 1})


def convert_raw_uia_probe(data: Dict[str, Any]) -> Dict[str, Any]:
    """Convert raw UIA / RapidOCR / Native-OCR JSON output into normalized `LiveInboxManager.ingest_snapshot` payload."""
    status = str(data.get("status", "idle"))
    detail = str(data.get("detail", ""))
    ver = str(data.get("wechat_version", ""))
    woke_hwnd = int(data.get("woke_hwnd") or 0)
    woke_origin = str(data.get("woke_origin") or "")

    # Log privacy-safe dropped window metadata (class_name, size, reason ONLY)
    for dw in data.get("dropped_windows") or []:
        if isinstance(dw, dict):
            _record_drop(
                event="drop_window",
                reason=str(dw.get("reason", "window_filtered")),
                class_name=str(dw.get("class_name", "")),
                width=int(dw.get("width", 0) or 0),
                height=int(dw.get("height", 0) or 0),
            )

    frame_hashes: Dict[int, str] = {}
    raw_wh = data.get("window_hashes")
    if isinstance(raw_wh, dict):
        for k, v in raw_wh.items():
            try:
                hw_i = int(k)
            except Exception:
                continue
            vs = str(v or "").strip()
            if hw_i and vs:
                frame_hashes[hw_i] = vs

    if status == "unchanged":
        return {
            "frame_unchanged": True,
            "frame_hashes": frame_hashes,
            "companion_status": {
                "running": True,
                "state": "ok",
                "detail": detail or f"PC 微信 {ver} 常驻静默监听中",
                "wechat_version": ver,
            },
            "woke_hwnd": woke_hwnd,
            "woke_origin": woke_origin,
            "sessions": [],
            "open_chats": [],
        }

    parsed_sessions: List[Dict[str, Any]] = []
    for raw_s in data.get("sessions") or []:
        if not isinstance(raw_s, dict):
            continue
        item = parse_session_item_text(raw_s.get("raw_name", ""), raw_s.get("child_texts"))
        if item:
            parsed_sessions.append(item)

    parsed_open_chats: List[Dict[str, Any]] = []
    for raw_oc in data.get("open_chats") or []:
        if not isinstance(raw_oc, dict):
            continue
        raw_title = str(raw_oc.get("title", "")).strip()
        kind = classify_contact_kind(raw_title) if raw_title else "unknown"
        title, _ = _strip_contact_decorations(raw_title)
        if not title and parsed_sessions:
            title = parsed_sessions[0]["contact_name"]
            kind = parsed_sessions[0].get("kind", "person")
        if not title:
            continue
        pane_x = float(raw_oc.get("pane_x", 0.0) or 0.0)
        pane_w = float(raw_oc.get("pane_w", 0.0) or 0.0)
        messages: List[Dict[str, str]] = []
        time_label = ""
        for b in raw_oc.get("bubbles") or []:
            if not isinstance(b, dict):
                continue
            txt = clean_win_ocr_cjk_spaces(b.get("text", ""))
            if is_chat_timestamp_or_noise(txt):
                time_label = txt if _CHAT_TIME_RE.match(txt) else time_label
                continue
            role = classify_bubble_role(
                bubble_x=float(b.get("x", 0.0) or 0.0),
                bubble_width=float(b.get("w", 0.0) or 0.0),
                pane_x=pane_x,
                pane_width=pane_w,
                is_green=bool(b.get("is_green", False)),
            )
            messages.append({"role": role, "text": txt[:400], "time_label": time_label})
        if messages:
            parsed_open_chats.append(
                {
                    "contact_name": title,
                    "raw_contact_name": raw_title[:48],
                    "kind": kind,
                    "is_foreground": bool(raw_oc.get("is_foreground", True)),
                    "messages": messages,
                }
            )

    duplicate_names: set = set()

    # Parse WeChat 4.2+ Raw PNG windows using Python Dual-Zone RapidOCR (when installed)
    used_rapidocr = False
    ocr_attempted = 0
    ocr_accepted = 0
    for raw_win in data.get("raw_windows") or []:
        if not isinstance(raw_win, dict):
            continue
        ocr_attempted += 1
        if raw_win.get("hwnd") and raw_win.get("frame_hash"):
            try:
                frame_hashes[int(raw_win["hwnd"])] = str(raw_win["frame_hash"]).strip()
            except Exception:
                pass
        by_eyes = read_window_by_avatars(raw_win)
        ocr_win = None if by_eyes else run_rapidocr_on_raw_window(raw_win)
        if not ocr_win and not by_eyes:
            _record_drop(
                event="drop_frame",
                reason="ocr_empty",
                width=int(raw_win.get("width", 0) or 0),
                height=int(raw_win.get("height", 0) or 0),
            )
            continue
        used_rapidocr = True
        parsed_ocr = by_eyes or parse_ocr_window_snapshot(ocr_win or {})
        if not parsed_ocr.get("valid_chat_view", True):
            _record_drop(
                event="drop_frame",
                reason=str(parsed_ocr.get("drop_reason") or "not_chat_view"),
                width=int((ocr_win or {}).get("width", 0) or 0),
                height=int((ocr_win or {}).get("height", 0) or 0),
                extra=f"left={parsed_ocr.get('left_sessions', 0)},timed={parsed_ocr.get('timed_sessions', 0)}",
            )
            continue
        ocr_accepted += 1
        duplicate_names.update(_repeated_names(parsed_ocr.get("sessions") or []))
        for s_item in parsed_ocr.get("sessions") or []:
            if not any(x["contact_name"] == s_item["contact_name"] for x in parsed_sessions):
                parsed_sessions.append(s_item)
        if parsed_ocr.get("open_chat"):
            parsed_open_chats.append(parsed_ocr["open_chat"])

    # Parse WeChat 4.2+ Native Windows OCR windows if UIA & RapidOCR were empty
    for ocr_win in data.get("ocr_windows") or []:
        if not isinstance(ocr_win, dict):
            continue
        ocr_attempted += 1
        parsed_ocr = parse_ocr_window_snapshot(ocr_win)
        if not parsed_ocr.get("valid_chat_view", True):
            _record_drop(
                event="drop_frame",
                reason=str(parsed_ocr.get("drop_reason") or "not_chat_view"),
                width=int(ocr_win.get("width", 0) or 0),
                height=int(ocr_win.get("height", 0) or 0),
                extra=f"left={parsed_ocr.get('left_sessions', 0)},timed={parsed_ocr.get('timed_sessions', 0)}",
            )
            continue
        ocr_accepted += 1
        duplicate_names.update(_repeated_names(parsed_ocr.get("sessions") or []))
        for s_item in parsed_ocr.get("sessions") or []:
            if not any(x["contact_name"] == s_item["contact_name"] for x in parsed_sessions):
                parsed_sessions.append(s_item)
        if parsed_ocr.get("open_chat"):
            parsed_open_chats.append(parsed_ocr["open_chat"])

    # If OCR windows were inspected and NONE passed chat layout validation -> discard entire frame!
    if ocr_attempted > 0 and ocr_accepted == 0 and not parsed_sessions and not parsed_open_chats:
        status = "not_chat_view"
        detail = f"PC 微信 {ver} 当前非聊天主视图，已丢弃整帧（not_chat_view）"
    elif status == "ok" and (parsed_sessions or parsed_open_chats):
        engine_tag = "RapidOCR" if used_rapidocr else "WinRT/UIA"
        detail = f"PC 微信 {ver} 常驻无感直读在线（{engine_tag} · {len(parsed_sessions)} 会话 / {len(parsed_open_chats)} 窗口）"

    if duplicate_names:
        detail = f"有两个人都叫「{'」「'.join(sorted(duplicate_names)[:2])}」，在微信里改个备注才分得清"
    return {
        "duplicate_names": sorted(duplicate_names),
        "companion_status": {
            "running": True,
            "state": status,
            "detail": detail,
            "wechat_version": ver,
        },
        "woke_hwnd": woke_hwnd,
        "woke_origin": woke_origin,
        "frame_hashes": frame_hashes,
        "sessions": parsed_sessions,
        "open_chats": parsed_open_chats,
    }


class WeChatCompanionLoop:
    """Desktop-1 On-Demand (or Always-On) Hybrid WeChat companion feeding snapshots into `LiveInboxManager`."""

    def __init__(
        self,
        ingest_fn: Callable[[Dict[str, Any]], Dict[str, Any]],
        interval_seconds: float = 1.8,
        keep_bottom: bool = True,
        on_demand: bool = True,
        auto_hide_seconds: float = 30.0,
        probe_fn: Optional[Callable[..., Dict[str, Any]]] = None,
        restore_fn: Optional[Callable[[int, str], bool]] = None,
        guide: Any = None,
        opener: Any = None,
    ) -> None:
        self.ingest_fn = ingest_fn
        self.guide, self.opener = guide, opener  # 该点开谁的聊天；谁来点
        self._hwnd = 0
        self._nudge = threading.Event()
        if guide is not None and opener is not None:
            guide.can_open = lambda: bool(self._hwnd)
            guide.on_phone_moved = self._nudge.set
        self.interval_seconds = max(0.5, float(interval_seconds))
        self.keep_bottom = keep_bottom
        self.on_demand = on_demand
        self.auto_hide_seconds = float(auto_hide_seconds)
        self._probe_fn = probe_fn or probe_windows_wechat_uia
        self._restore_fn = restore_fn or restore_windows_wechat_window

        self._stop_ev = threading.Event()
        self._probe_lock = threading.Lock()
        self._thread: Optional[threading.Thread] = None
        self._last_demand_ts: float = 0.0
        self._last_probe_ts: float = 0.0
        self._last_probe_ms: int = 0
        self._woke_hwnd: int = 0
        self._woke_origin: str = ""
        self._committed_frame_hashes: Dict[int, str] = {}
        self._lively_until = 0.0  # 刚有新消息：看勤一点，TA 连着发的几句才接得上

    def _call_probe_locked(self, keep_bottom: bool, auto_wake: bool) -> Dict[str, Any]:
        """Invoke `_probe_fn`, passing per-hwnd `last_frame_hashes` when supported."""
        try:
            sig = inspect.signature(self._probe_fn)
            accepts_hashes = "last_frame_hashes" in sig.parameters or any(
                p.kind == inspect.Parameter.VAR_KEYWORD for p in sig.parameters.values()
            )
        except Exception:
            accepts_hashes = False
        if accepts_hashes:
            return self._probe_fn(
                keep_bottom=keep_bottom,
                auto_wake=auto_wake,
                last_frame_hashes={} if getattr(self.guide, "look_again_until", 0.0) > time.time() else dict(self._committed_frame_hashes),
            )
        return self._probe_fn(keep_bottom=keep_bottom, auto_wake=auto_wake)

    def _ingest_and_commit_hashes_locked(self, snap: Dict[str, Any]) -> bool:
        """Ingest snapshot and commit per-hwnd frame hashes ONLY if ingest succeeds."""
        st = str((snap.get("companion_status") or {}).get("state", ""))
        try:
            res = self.ingest_fn(snap)
        except Exception:
            return False
        if isinstance(res, dict) and res.get("ok") is False:
            return False
        if isinstance(res, dict) and res.get("changed_contacts"):
            self._lively_until = time.time() + 15.0
        self._hwnd = next((int(h) for h in snap.get("frame_hashes") or {}), 0) if st in ("ok", "not_chat_view") else 0
        if st in ("wechat_not_running", "wechat_minimized_to_tray", "probe_error"):
            self._committed_frame_hashes.clear()
        else:
            fh_map = snap.get("frame_hashes")
            if isinstance(fh_map, dict) and fh_map:
                self._committed_frame_hashes = {int(k): str(v) for k, v in fh_map.items() if str(v).strip()}
        return True

    def _open_chat_locked(self) -> None:
        """手机停在谁的聊天里，电脑就点开谁，再看一眼。图和连发的前几句只有点开了才看得到。"""
        if self.opener is None or self.guide is None or not self._hwnd:
            return
        job = self.guide.chat_to_open()
        if not job:
            return
        try:
            result = self.opener.open(self._hwnd, job["is_it"], allow_group=job["home"])
        except Exception as exc:
            result = f"error:{type(exc).__name__}"
        self.guide.note_opened(job, result)
        if result == "opened":
            time.sleep(0.25)  # 聊天内容比选中那行晚一点画出来
            self._ingest_and_commit_hashes_locked(self._call_probe_locked(keep_bottom=self.keep_bottom, auto_wake=False))

    def _gather_people_locked(self) -> None:
        """隔一阵把会话列表翻一遍：最近聊过的人都收进名单，不只最上面那一屏。"""
        browse = getattr(self.opener, "browse", None)
        if browse is None or self.guide is None or not self._hwnd:
            return
        if not self.guide.wants_people(self.opener.desk.idle_seconds()):
            return
        days, ago = self.guide.PEOPLE_DAYS, self.guide.days_ago
        # 手机那边换人了就不翻了，先去点开 TA
        pages = browse(self._hwnd, lambda people: self._nudge.is_set() or min((ago(p["time_label"]) for p in people if p["time_label"]), default=0) > days)
        rows = [s for s in (_session_from_row(p) for page in pages for p in page) if s]
        if rows:
            self.guide.remember_people(rows, finished=not self._nudge.is_set())

    def _pause(self, seconds: float) -> None:
        """歇一会儿；手机换人了就提前起来。"""
        self._nudge.wait(seconds)
        self._nudge.clear()

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop_ev.clear()
        self._thread = threading.Thread(target=self._run, name="goutou-wechat-companion", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop_ev.set()
        self._nudge.set()
        self._restore_woken_if_any()
        if self._thread and self._thread.is_alive():
            self._thread.join(timeout=2.0)

    def get_runtime_state(self) -> Dict[str, Any]:
        return {
            "on_demand": self.on_demand,
            "auto_hide_seconds": self.auto_hide_seconds,
            "auto_woken": bool(self._woke_hwnd),
            "woke_origin": self._woke_origin,
            "last_probe_ms": self._last_probe_ms,
        }

    def trigger_on_demand_probe(self, force: bool = False, min_interval: float = 1.0) -> Optional[Dict[str, Any]]:
        """Synchronously wake (if hidden/minimized) and capture a fresh WeChat snapshot for an incoming iPhone request."""
        now = time.time()
        self._last_demand_ts = now
        if not force and (now - self._last_probe_ts) < min_interval:
            return None

        with self._probe_lock:
            now2 = time.time()
            if not force and (now2 - self._last_probe_ts) < min_interval:
                return None
            t0 = time.monotonic()
            snap = self._call_probe_locked(keep_bottom=self.keep_bottom, auto_wake=True)
            self._last_probe_ms = int((time.monotonic() - t0) * 1000)
            self._last_probe_ts = time.time()

            woke_hw = int(snap.get("woke_hwnd") or 0)
            woke_org = str(snap.get("woke_origin") or "")
            if woke_hw and woke_org in ("tray", "minimized"):
                self._woke_hwnd = woke_hw
                self._woke_origin = woke_org

            self._ingest_and_commit_hashes_locked(snap)
            self._open_chat_locked()

            if self.auto_hide_seconds == 0 and self._woke_hwnd:
                self._restore_woken_if_any_locked()
            return snap

    def _restore_woken_if_any(self) -> None:
        with self._probe_lock:
            self._restore_woken_if_any_locked()

    def _restore_woken_if_any_locked(self) -> None:
        hw = self._woke_hwnd
        org = self._woke_origin
        if hw and org in ("tray", "minimized"):
            try:
                self._restore_fn(hw, org)
            except Exception:
                pass
        self._woke_hwnd = 0
        self._woke_origin = ""

    def _run(self) -> None:
        while not self._stop_ev.is_set():
            try:
                if not self.on_demand:
                    with self._probe_lock:
                        t0 = time.monotonic()
                        snap = self._call_probe_locked(keep_bottom=self.keep_bottom, auto_wake=False)
                        self._last_probe_ms = int((time.monotonic() - t0) * 1000)
                        self._last_probe_ts = time.time()
                        self._ingest_and_commit_hashes_locked(snap)
                        self._open_chat_locked()
                        self._gather_people_locked()
                    self._pause(min(0.7, self.interval_seconds) if time.time() < self._lively_until else self.interval_seconds)
                    continue

                now = time.time()
                idle = now - self._last_demand_ts if self._last_demand_ts > 0 else 1e9
                if self.auto_hide_seconds > 0 and idle < self.auto_hide_seconds:
                    if (now - self._last_probe_ts) >= self.interval_seconds:
                        with self._probe_lock:
                            t0 = time.monotonic()
                            snap = self._call_probe_locked(keep_bottom=self.keep_bottom, auto_wake=False)
                            self._last_probe_ms = int((time.monotonic() - t0) * 1000)
                            self._last_probe_ts = time.time()
                            self._ingest_and_commit_hashes_locked(snap)
                            self._open_chat_locked()
                            self._gather_people_locked()
                elif self.auto_hide_seconds >= 0 and self._woke_hwnd and idle >= self.auto_hide_seconds:
                    self._restore_woken_if_any()
            except Exception:
                pass
            self._pause(min(self.interval_seconds, 0.8))


def _post_to_server(base_url: str, token: str, payload: Dict[str, Any]) -> Dict[str, Any]:
    url = base_url.rstrip("/") + "/v1/live/ingest"
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(
        url,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=8.0) as resp:
        return json.loads(resp.read().decode("utf-8", errors="replace"))


def main() -> None:
    parser = argparse.ArgumentParser(description="Goutou OS Ultra PC WeChat Zero-Screenshot Companion (v5.0.10)")
    parser.add_argument("--server", default=os.environ.get("GOUTOU_BRAIN_URL", "http://127.0.0.1:8765"))
    parser.add_argument("--token", default=os.environ.get("GOUTOU_BRAIN_TOKEN", ""))
    parser.add_argument("--interval", type=float, default=1.8)
    parser.add_argument("--keep-bottom", action="store_true")
    parser.add_argument("--auto-wake", action="store_true")
    parser.add_argument("--once", action="store_true", help="Run one probe and print privacy-safe status counts")
    args = parser.parse_args()

    if args.once:
        t0 = time.monotonic()
        snap = probe_windows_wechat_uia(keep_bottom=args.keep_bottom, auto_wake=args.auto_wake)
        ms = int((time.monotonic() - t0) * 1000)
        if snap.get("woke_hwnd") and snap.get("woke_origin"):
            restore_windows_wechat_window(int(snap["woke_hwnd"]), str(snap["woke_origin"]))
        print(json.dumps({**snap["companion_status"], "probe_ms": ms, "woke_origin": snap.get("woke_origin", "")}, ensure_ascii=False, indent=2))
        print(f"sessions={len(snap['sessions'])} open_chats={len(snap['open_chats'])}")
        if _GLOBAL_WORKER is not None:
            _GLOBAL_WORKER.close()
        return

    print(f"📡 Goutou WeChat Companion v5.0.10 -> {args.server} (interval={args.interval}s)")
    loop = WeChatCompanionLoop(
        ingest_fn=lambda snap: _post_to_server(args.server, args.token, snap),
        interval_seconds=args.interval,
        keep_bottom=args.keep_bottom,
        on_demand=False,
    )
    loop.start()
    try:
        while True:
            time.sleep(1.0)
    except KeyboardInterrupt:
        loop.stop()
        if _GLOBAL_WORKER is not None:
            _GLOBAL_WORKER.close()


if __name__ == "__main__":
    main()
