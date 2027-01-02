"""看懂电脑微信的窗口：先按头像切开，再认字。

一行头像一个人，一个头像一条消息：
- 名字只认名字那一条。未读数字、表情、时间都在外面，备注是什么就是什么；
- 谁说的看头像在哪边，发了几条数头像，不靠猜；
- 图片单独抠出来，图里的字不会混进聊天内容；
- 群头像有一圈灰边，不用靠名字猜是不是群。

只用坐标和颜色，不写死微信版本、缩放和深浅色；切不开就返回 None，交给旧办法兜底。
"""

from __future__ import annotations

import re
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

try:
    import numpy as np
except ImportError:  # 没装识字引擎的电脑也没有 numpy
    np = None  # type: ignore

Run = Tuple[int, int]
Box = Tuple[int, int, int, int]  # x0, y0, x1, y1
# 给一批小图，返回一批（文字，把握）。真机上是 RapidOCR 的识别部分，单测里换成假的
ReadLines = Callable[[List[Any]], List[Tuple[str, float]]]

LIST_TIME_RE = re.compile(
    r"^(?:\d{1,2}\s*[:：]\s*\d{2}|(?:昨天|前天)(?:\s*\d{1,2}\s*[:：]\s*\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]"
    r"|\d{2,4}/\d{1,2}/\d{1,2}|\d{1,2}/\d{1,2}|\d{1,2}月\d{1,2}日|刚刚)$"
)
TYPING_RE = re.compile(r"正在(?:输入|讲话|说话)")
_VOICE_RE = re.compile(r"^(\d{1,2})\s*[\"'″′”’`＂]{1,2}$")
_TAIL_DOTS_RE = re.compile(r"[\s.．｡。…⋯‥·:：,，、~～\-_【\[（(「『]+$")  # 省略号认出来的各种样子，和截断时剩下的半个括号
_MONEY_RE = re.compile(r"[¥￥]\s*([\d,.]+)")


def _runs(flags: Any, gap: int = 0, least: int = 1) -> List[Run]:
    """连续为真的区间 [起, 止)，中间断开不超过 `gap` 的算一段。"""
    idx = np.flatnonzero(flags)
    if idx.size == 0:
        return []
    cuts = np.flatnonzero(np.diff(idx) > gap + 1)
    starts, ends = np.r_[idx[0], idx[cuts + 1]], np.r_[idx[cuts], idx[-1]] + 1
    return [(int(s), int(e)) for s, e in zip(starts, ends) if e - s >= least]


def _main_color(px: Any) -> Tuple[Any, float]:
    """最多的那个颜色，和它占了多少。"""
    flat = px.reshape(-1, 3)
    if flat.shape[0] == 0:
        return np.zeros(3, dtype="int32"), 0.0
    code = (flat[:, 0].astype("int64") << 16) | (flat[:, 1].astype("int64") << 8) | flat[:, 2].astype("int64")
    values, counts = np.unique(code, return_counts=True)
    top = int(values[counts.argmax()])
    color = np.array([top >> 16, (top >> 8) & 255, top & 255], dtype="int32")
    return color, float((np.abs(flat - color).max(1) <= 6).mean())


def _dist(px: Any, color: Any) -> Any:
    return np.abs(px - color).sum(-1)


def _colored(px: Any, bg: Any) -> Any:
    """哪些像素是彩色的（表情、企业微信的橙色后缀），不是普通文字。

    文字只在「底色 → 字色」这条线上深浅变化；离开这条线就是彩色。字边上的彩色毛边很细，先抹平再看。
    """
    diff = (px - bg).astype("float32")
    base = np.asarray(bg, dtype="float32")
    # 灰白底上的字只变深浅；彩色底（选中的那行、绿气泡）上的字不是黑就是白，两条线都算
    axes = [np.ones(3, dtype="float32")] if float(base.max() - base.min()) < 16 else [255.0 - base, -base]
    off_line = None
    for axis in axes:
        axis = axis / max(1e-6, float(np.linalg.norm(axis)))
        off = diff - (diff @ axis)[..., None] * axis
        pad = np.pad(off, ((1, 1), (1, 1), (0, 0)))
        smooth = sum(pad[1 + dy : pad.shape[0] - 1 + dy, 1 + dx : pad.shape[1] - 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)) / 9.0
        far = np.linalg.norm(smooth, axis=-1)
        off_line = far if off_line is None else np.minimum(off_line, far)
    return off_line > 26


def _ink(px: Any, bg: Any, drop_colored: bool = True) -> Tuple[Any, Any]:
    """把任意底色的一条文字变成白底黑字。返回（灰度图，彩色的地方）。"""
    d = np.abs(px - bg).max(-1).astype("float32")
    color = _colored(px, bg)
    if drop_colored and color.any():
        grown = color.copy()
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            grown |= np.roll(np.roll(color, dy, 0), dx, 1)
        d = np.where(grown, 0.0, d)
    top = max(60.0, float(np.percentile(d, 99.5)) if d.size else 60.0)
    return (255.0 - np.clip(d / top, 0, 1) * 255.0).astype("uint8"), color


def _strip(px: Any, bg: Any, drop_colored: bool = True) -> Any:
    """给识字引擎的一行字：白底黑字，四周留点白，放大到它喜欢的高度。"""
    gray, _ = _ink(px, bg, drop_colored)
    gray = np.pad(gray, ((3, 3), (6, 6)), constant_values=255)
    return enlarge(gray, max(1.0, 46.0 / gray.shape[0]))


def enlarge(gray: Any, scale: float) -> Any:
    if scale <= 1.01:
        return np.repeat(gray[..., None], 3, axis=2) if gray.ndim == 2 else gray
    from PIL import Image

    im = Image.fromarray(gray)
    im = im.resize((max(1, int(round(im.width * scale))), max(1, int(round(im.height * scale)))), getattr(Image, "Resampling", Image).BICUBIC)
    return np.asarray(im.convert("RGB"))


# ---------------------------------------------------------------- 版面


class Layout:
    """窗口分成几块：会话列表、标题、聊天区。"""

    def __init__(self, a: Any, hint_div: int = 0, hint_input: int = 0) -> None:
        H, W = a.shape[:2]
        self.h, self.w = H, W
        self.chat_bg, _ = _main_color(a[int(H * 0.16) : int(H * 0.72), int(W * 0.5) : int(W * 0.94)])
        body = a[int(H * 0.16) : int(H * 0.78)]
        is_chat = (_dist(body, self.chat_bg) <= 9).mean(0)
        # 聊天区最左边有一条干净的空白
        left = [r for r in _runs(is_chat[int(W * 0.16) :] > 0.93, least=max(6, W // 120))]
        self.pane_left = (left[0][0] + int(W * 0.16)) if left else (hint_div + 1 or int(W * 0.34))
        solid = np.flatnonzero(is_chat > 0.5)
        self.pane_right = int(solid[-1]) + 1 if solid.size else W - 8
        inner = a[:, self.pane_left + 12 : max(self.pane_left + 40, self.pane_right - 16)]
        across = (_dist(inner, self.chat_bg) > 12).mean(1) > 0.8
        lines = _runs(across)
        head = [r for r in lines if H * 0.05 < r[0] < H * 0.2 and r[1] - r[0] <= 4]
        self.header_bottom = head[-1][1] if head else max(56, int(H * 0.1))
        above = [r for r in lines if r[0] < self.header_bottom - 20]
        self.header_top = min(self.header_bottom - 20, above[-1][1] if above else int(H * 0.05))
        # 输入框的上沿：一条横贯的细线
        foot = [r for r in lines if r[0] > max(self.header_bottom + 60, H * 0.35) and r[1] - r[0] <= 4]
        self.input_top = foot[0][0] if foot else (hint_input or int(H * 0.8))
        listing = a[self.header_bottom : H - 12, int(W * 0.1) : self.pane_left - 2]
        self.list_bg, _ = _main_color(listing)
        is_list = (_dist(a[self.header_bottom : H - 12, : self.pane_left], self.list_bg) <= 9).mean(0)
        cols = np.flatnonzero(is_list > 0.55)
        cols = cols[cols > 24]
        self.list_left = int(cols[0]) if cols.size else max(46, int(W * 0.055))
        self.list_right = self.pane_left - 2


# ---------------------------------------------------------------- 左边的会话列表


def _avatar_columns(diff: Any) -> Optional[Run]:
    """头像那几列：一行行头像叠起来，几乎每行都有东西。"""
    share = diff.mean(0)
    zone = share[: max(10, int(share.size * 0.45))]
    if zone.size == 0 or zone.max() < 0.08:
        return None
    runs = [r for r in _runs(zone > zone.max() * 0.55, gap=2) if 22 <= r[1] - r[0] <= 120]
    return max(runs, key=lambda r: r[1] - r[0]) if runs else None


def _avatar_rows(filled: Any, size: int) -> List[Run]:
    """一个个头像的上下边。白边头像会断开或缺一块，按固定行距补齐。"""
    rows = [r for r in _runs(filled > 0.3, gap=max(3, size // 8)) if r[1] - r[0] >= size * 0.55]
    full = [r for r in rows if 0.9 * size <= r[1] - r[0] <= 1.12 * size]
    if len(full) < 2:
        return full or rows
    gaps = [b[0] - a[0] for a, b in zip(full, full[1:])]
    pitch = min(gaps)
    if not size * 1.3 <= pitch <= size * 2.6:
        return full
    same = [g for g in gaps if abs(g - round(g / pitch) * pitch) <= 2]
    if len(same) < len(gaps) * 0.6:
        return full
    out, y = [], full[0][0]
    while y - pitch > 0 and filled[max(0, y - pitch) : y - pitch + size].size and filled[max(0, y - pitch) : y - pitch + size].mean() > 0.12:
        y -= pitch
    while y + size * 0.9 <= filled.size:
        near = next((r for r in full if abs(r[0] - y) <= 3), None)
        if near:
            y = near[0]
        out.append((int(y), int(y + size)))
        y += pitch
    return out


def is_group_avatar(patch: Any) -> bool:
    """群头像是几个人的头像拼的：最外面一圈是同一种灰，往里一点就是小头像。单人头像四边不会都是同一种灰。"""
    n = min(patch.shape[:2])
    if n < 20:
        return False
    corner, deep = max(3, n // 7), max(2, n // 14)  # 四个角是圆的，不看
    mid = slice(corner, n - corner)
    near, far = slice(corner, int(n * 0.6)), slice(int(n * 0.4), n - corner)  # 右上角可能压着未读数字

    def sides(offset: int) -> List[Any]:
        return [patch[offset, near], patch[n - 1 - offset, mid], patch[mid, offset], patch[far, n - 1 - offset]]

    frame = [_main_color(side[None])[0] for side in sides(0)]
    gray = np.median(np.stack(frame), axis=0).astype("int32")
    if int(gray.max() - gray.min()) > 12:
        return False
    same = np.abs(patch[:n, :n] - gray).max(-1) <= 12
    if min(float((np.abs(side - gray).max(-1) <= 12).mean()) for side in sides(0)) < 0.85 or float(same.mean()) > 0.85:
        return False
    inner = float(np.mean([(np.abs(side - gray).max(-1) <= 12).mean() for side in sides(deep)]))
    # 人少的群头像周围空得多，但两排小头像之间一定有一整条缝；灰底单人头像的中间是人，不会整行都灰
    seam = bool((same[int(n * 0.28) : int(n * 0.72)].mean(1) > 0.93).any())
    return inner < 0.6 or seam


_FACE = 5  # 头像缩成 5×5 格
SAME_FACE = 10.0  # 真窗口上量的：同一个头像错开一像素、换缩放最多差 6，不同的人至少差 17


def face_of(patch: Any) -> str:
    """头像的指纹。备注改了、位置换了，头像还是那张，靠它认出是同一个人。

    右上角会压着未读数字，另外三个角是圆的，都不算。糊成一片的头像谁都可能有，返回空。
    """
    n = min(patch.shape[:2])
    if n < 20:
        return ""
    middle, at = (np.arange(_FACE) + 0.5) * n / _FACE, np.arange(n) + 0.5
    weight = np.clip(1 - np.abs(at[None] - middle[:, None]) / (1.5 * n / _FACE), 0, None)  # 取样窗口比格子宽，错开一点也差不多
    weight /= weight.sum(1, keepdims=True)
    cells = np.einsum("ra,cb,abk->rck", weight, weight, patch[:n, :n].astype("float64"))
    use = np.ones((_FACE, _FACE), dtype=bool)
    use[:2, _FACE - 2 :] = use[0, 0] = use[-1, 0] = use[-1, -1] = False
    seen = cells[use]
    return "" if float(seen.std(0).max()) < 7 else "".join(f"{int(round(v)):02x}" for v in seen.ravel())


def face_gap(a: str, b: str) -> float:
    """两个头像差多少，0 是一模一样；有一个没看清就当完全不同。"""
    if not a or len(a) != len(b):
        return 255.0
    return sum(abs(x - y) for x, y in zip(bytes.fromhex(a), bytes.fromhex(b))) / (len(a) // 2)


def _badge(a: Any, box: Box, size: int) -> Optional[Box]:
    """头像右上角的红点 / 红圈数字。"""
    x0, y0, x1, _ = box
    r = max(4, size // 3)
    zx0, zx1, zy0, zy1 = x1 - r - 2, x1 + r, max(0, y0 - r), y0 + r
    zone = a[zy0:zy1, zx0:zx1]
    red = (zone[..., 0] > 205) & (zone[..., 1] < 110) & (zone[..., 2] < 110)
    if int(red.sum()) < 12:
        return None
    ys, xs = np.flatnonzero(red.any(1)), np.flatnonzero(red.any(0))
    bx = (zx0 + int(xs[0]), zy0 + int(ys[0]), zx0 + int(xs[-1]) + 1, zy0 + int(ys[-1]) + 1)
    # 真的红点压在头像角上、往外冒；头像自己右上角有红色的不算
    return bx if bx[1] < y0 or bx[2] > x1 else None


def find_rows(a: Any, lay: Layout) -> List[Dict[str, Any]]:
    """会话列表里每一行的名字、时间、预览各在哪。"""
    bg = a[:, lay.list_left + 3 : lay.list_left + 4]
    diff = _dist(a[:, lay.list_left : lay.list_right], bg) > 30
    top = lay.header_bottom
    cols = _avatar_columns(diff[top : lay.h - 12])
    if not cols:
        return []
    ax0, ax1 = lay.list_left + cols[0], lay.list_left + cols[1]
    size = ax1 - ax0
    filled = diff[:, cols[0] : cols[1]].mean(1)
    filled[:top] = 0
    filled[lay.h - 10 :] = 0
    spans = _avatar_rows(filled, size)
    tall = sorted(y1 - y0 for y0, y1 in spans)
    if tall:  # 头像是正方形，竖着量更准（右边会沾上一点红点）
        size = tall[len(tall) // 2]
        ax1 = ax0 + size
    k = size / 36.0
    text_left = ax1 + int(5 * k)
    right_edge = lay.list_right - int(4 * k)
    rows: List[Dict[str, Any]] = []
    for y0, y1 in spans:
        if y0 < top:  # 滚到搜索框下面去的那半行，名字已经看不全了
            continue
        row_bg = a[min(lay.h - 1, (y0 + y1) // 2), lay.list_left + 3]
        mid = y0 + int(round(size * 0.5))
        upper = (max(top, y0 - int(4 * k)), mid)
        lower = (mid, min(lay.h, y1 + int(4 * k)))
        badge = _badge(a, (ax0, y0, ax1, y1), size)
        x_from = max(text_left, (badge[2] + 1) if badge else 0)
        line = a[upper[0] : upper[1], x_from:right_edge]
        ink = _dist(line, row_bg) > 60
        parts = _runs(ink.any(0), gap=int(5 * k))
        if not parts:
            continue
        # 时间贴着右边，和名字之间一定空着一截
        time_box = None
        if len(parts) > 1 and x_from + parts[-1][1] >= right_edge - int(12 * k) and parts[-1][1] - parts[-1][0] <= 90 * k:
            n = len(parts) - 1
            # 「星期三」的「三」笔画太细时，时间自己会断成两截；和名字空得明显更远，就都算时间，别让半截混进名字
            while n >= 2 and parts[n][0] - parts[n - 1][1] <= 9 * k and parts[-1][1] - parts[n - 1][0] <= 42 * k and (
                parts[n - 1][0] - parts[n - 2][1] >= 2.5 * (parts[n][0] - parts[n - 1][1])
            ):
                n -= 1
            time_box = (x_from + parts[n][0], upper[0], x_from + parts[-1][1], upper[1])
            parts = parts[:n]
        name_box = (x_from + parts[0][0], upper[0], x_from + parts[-1][1], upper[1])
        below = _dist(a[lower[0] : lower[1], text_left:right_edge], row_bg) > 45
        under = _runs(below.any(0), gap=int(12 * k))
        # 右下角的免打扰小铃铛不是文字
        if len(under) > 1 and under[-1][1] - under[-1][0] <= 16 * k and text_left + under[-1][1] >= right_edge - int(12 * k):
            under = under[:-1]
        preview_box = (text_left + under[0][0], lower[0], text_left + under[-1][1], lower[1]) if under else None
        limit = time_box[0] if time_box else right_edge
        rows.append(
            {
                "avatar": (ax0, y0, ax1, y1),
                "bg": row_bg,
                "selected": bool(_dist(row_bg, lay.list_bg) > 60),
                "group": is_group_avatar(a[y0:y1, ax0 : ax0 + size]),
                "face": face_of(a[y0:y1, ax0 : ax0 + size]) if y1 <= lay.h - 11 and y1 - y0 >= size - 1 else "",  # 最底下那行常被切掉一截
                "badge": badge,
                "name": name_box,
                "time": time_box,
                "preview": preview_box,
                "tinted": bool(_colored(a[upper[0] : upper[1], name_box[0] : name_box[2]], row_bg).sum() > 90 * k * k),
                "cut": limit - name_box[2] < 16 * k,  # 名字一直顶到时间：后面被省略了
                "preview_cut": bool(preview_box and right_edge - preview_box[2] < 22 * k),
            }
        )
    return rows


# ---------------------------------------------------------------- 右边的聊天区


def _trim(mask: Any, x0: int, y0: int) -> Optional[Box]:
    ys, xs = np.flatnonzero(mask.any(1)), np.flatnonzero(mask.any(0))
    if not ys.size:
        return None
    return x0 + int(xs[0]), y0 + int(ys[0]), x0 + int(xs[-1]) + 1, y0 + int(ys[-1]) + 1


def find_messages(a: Any, lay: Layout, size: int) -> List[Dict[str, Any]]:
    """聊天区里从上到下：谁的头像、内容在哪、是气泡还是图；中间那行小字单独列出来。"""
    k = size / 36.0
    y_top, y_end = lay.header_bottom + 2, lay.input_top - 1
    if y_end - y_top < 40:
        return []
    region = a[y_top:y_end]
    on = _dist(region, lay.chat_bg) > 18
    margin = int(round(20 * k))
    bands = {
        "other": (lay.pane_left + margin - int(6 * k), lay.pane_left + margin + size + int(4 * k)),
        "me": (lay.pane_right - margin - size - int(4 * k), lay.pane_right - margin + int(4 * k)),
    }
    heads: List[Tuple[int, str, Run]] = []
    for side, (bx0, bx1) in bands.items():
        band = on[:, bx0:bx1]
        for r in _runs(band.mean(1) > 0.28, gap=max(3, size // 8)):
            tall = r[1] - r[0]
            cut_off = r[0] <= 1  # 顶上滚出去一半的那条，内容不全，不要
            if size * 0.7 <= tall <= size * 1.15 and not cut_off:
                heads.append((r[0], side, (bx0, bx1)))
    heads.sort()
    items: List[Dict[str, Any]] = []
    left_in, right_in = bands["other"][1] + 1, bands["me"][0] - 1
    for i, (y, side, _) in enumerate(heads):
        y_next = heads[i + 1][0] if i + 1 < len(heads) else on.shape[0]
        zone = on[max(0, y - 2) : y_next, left_in:right_in]
        blocks = _runs(zone.any(1), gap=int(3 * k))
        if not blocks:
            continue
        pieces: List[Box] = []
        for b0, b1 in blocks:
            box = _trim(zone[b0:b1], left_in, max(0, y - 2) + b0)
            if not box:
                continue
            centre = (box[0] + box[2]) / 2.0
            leaning = box[0] - left_in < 14 * k if side == "other" else right_in - box[2] < 14 * k
            if pieces and not leaning and abs(centre - (lay.pane_left + lay.pane_right) / 2.0) < 24 * k:
                break  # 已经是下面那行居中的时间了
            pieces.append((box[0], box[1] + y_top, box[2], box[3] + y_top))
        if pieces:
            items.append({"y": y + y_top, "role": side, "pieces": pieces})
    # 居中的小字：时间、撤回、拍一拍
    busy = np.zeros(on.shape[0], dtype=bool)
    for it in items:
        for p in it["pieces"]:
            busy[max(0, p[1] - y_top - 2) : p[3] - y_top + 2] = True
    for y, _, _ in heads:
        busy[y : y + size] = True
    middle = on[:, left_in:right_in].copy()
    middle[busy] = False
    for r in _runs(middle.any(1), gap=1, least=int(7 * k)):
        box = _trim(middle[r[0] : r[1]], left_in, r[0])
        if box and r[1] - r[0] <= 40 * k and abs((box[0] + box[2]) / 2.0 - (lay.pane_left + lay.pane_right) / 2.0) < 30 * k:
            items.append({"y": r[0] + y_top, "role": "note", "pieces": [(box[0], box[1] + y_top, box[2], box[3] + y_top)]})
    return sorted(items, key=lambda it: it["y"])


def bubble_fill(a: Any, box: Box, chat_bg: Any) -> Optional[Any]:
    """是气泡（一整片同色）就返回底色；是图就返回 None。"""
    x0, y0, x1, y1 = box
    px = a[y0:y1, x0:x1]
    if px.size == 0:
        return None
    fill, share = _main_color(px)
    spread = int(fill.max() - fill.min())
    green = fill[1] > fill[0] + 20 and fill[1] > fill[2] + 20
    plain = spread <= 12 and int(_dist(fill, chat_bg)) <= 150
    if not (green or plain):
        return None
    # 气泡的底色从上到下、从左到右都在；照片里的一块天不会这样
    same = np.abs(px - fill).max(-1) <= 8
    rows, cols = same.mean(1), same.mean(0)
    if share >= 0.42 and float((rows > 0.25).mean()) > 0.9 and float((cols > 0.2).mean()) > 0.86:
        return fill
    return None


def text_lines(a: Any, box: Box, fill: Any, k: float = 1.0) -> Optional[List[Box]]:
    """气泡里一行一行的字。字号不对、左边对不齐的，说明这不是气泡，是一张截图或卡片：返回 None。"""
    x0, y0, x1, y1 = box
    pad_x, pad_y = int(9 * k), int(4 * k)  # 气泡的圆角和尖角不是字
    x0, x1, y0, y1 = x0 + pad_x, x1 - pad_x, y0 + pad_y, y1 - pad_y
    if x1 - x0 < 4 or y1 - y0 < 6:
        return []
    ink = _dist(a[y0:y1, x0:x1], fill) > 70
    found: List[Box] = []
    for r in _runs(ink.any(1), gap=1, least=2):
        b = _trim(ink[r[0] : r[1]], x0, y0 + r[0])
        if b and b[2] - b[0] >= 2:
            found.append(b)
    # 「三」「…」这种字上下是断开的，挨得近的并回一行
    lines: List[Box] = []
    for b in found:
        if lines and b[3] - lines[-1][1] <= 19 * k and b[1] - lines[-1][3] <= 6 * k:
            p = lines[-1]
            lines[-1] = (min(p[0], b[0]), p[1], max(p[2], b[2]), b[3])
        else:
            lines.append(b)
    if box[3] - box[1] > 46 * k:
        tall = sorted(b[3] - b[1] for b in lines)
        if not lines or tall[-1] > 25 * k or tall[len(tall) // 2] < 9 * k:
            return None
        lefts = [b[0] for b in lines]
        if max(lefts) - min(lefts) > 11 * k:
            return None
    return [(b[0] - 3, b[1] - 2, b[2] + 3, b[3] + 2) for b in lines if b[3] - b[1] >= 5 * k or b[2] - b[0] >= 5 * k]


# ---------------------------------------------------------------- 合在一起


def _join(lines: Sequence[str]) -> str:
    out = ""
    for s in lines:
        s = s.strip()
        if not s:
            continue
        out += s if not out or re.search(r"[\u4e00-\u9fff，。！？、~…]$", out) or re.match(r"[\u4e00-\u9fff，。！？、]", s) else " " + s
    return out


def tidy_name(text: str, cut: bool) -> Tuple[str, bool]:
    """认出来的名字。顶到时间被省略的，去掉尾巴上的点。"""
    s = re.sub(r"\s+", " ", str(text or "")).strip()
    s = re.sub(r"(?<=[\u4e00-\u9fff])\s+(?=[\u4e00-\u9fff])", "", s)
    if cut and _TAIL_DOTS_RE.search(s):
        return _TAIL_DOTS_RE.sub("", s).strip(), True
    if re.search(r"(?:[…⋯‥]|[.．｡。·]{2,})$", s):  # 省略号常被认成半个点加一个全角点
        return _TAIL_DOTS_RE.sub("", s).strip(), True
    return s, False


def describe_bubble(lines: Sequence[str], colored: bool, side: str, green_card: bool = False) -> Tuple[str, str]:
    """气泡里的字 → （类型，写进聊天记录的话）。"""
    text = _join(lines)
    m = _VOICE_RE.match(text)
    if m:
        return "voice", f"[语音 {int(m.group(1))} 秒]"
    if re.match(r"^(?:通话时长|已取消|对方已取消|已拒绝|对方已拒绝|对方无应答|忙线未接听|未接听|对方忙|聊天时长)", text) and len(text) <= 16:
        return "call", f"[通话] {text}"
    if not text and colored:
        return "emoji", "[表情]"
    if colored and text:
        return "text", text + "[表情]"
    return "text", text


def read_rows(a: Any, read: ReadLines) -> List[Dict[str, Any]]:
    """只认会话列表里每一行的名字，写进 `text`。要点开谁的聊天时用，比读整个窗口快得多。"""
    if np is None:
        return []
    a = np.asarray(a)[..., :3].astype("int32")
    rows = find_rows(a, Layout(a))
    words = read([_strip(a[r["name"][1] : r["name"][3], r["name"][0] : r["name"][2]], r["bg"]) for r in rows]) if rows else []
    for r, (text, sure) in zip(rows, words):
        r["text"], r["truncated"] = tidy_name(text if float(sure) >= 0.4 else "", r["cut"])
    return [r for r in rows if "text" in r]


class _Strips:
    """把要认的小条攒齐，一次认完。"""

    def __init__(self, a: Any) -> None:
        self.a, self.cut, self.words = a, [], []  # type: Any, List[Any], List[Tuple[str, float]]

    def ask(self, box: Optional[Box], bg: Any, drop_colored: bool = True) -> int:
        if not box or box[2] - box[0] < 3 or box[3] - box[1] < 5:
            return -1
        self.cut.append(_strip(self.a[box[1] : box[3], box[0] : box[2]], bg, drop_colored))
        return len(self.cut) - 1

    def read(self, read: ReadLines) -> None:
        self.words = read(self.cut) if self.cut else []

    def said(self, i: int) -> str:
        return str(self.words[i][0]).strip() if 0 <= i < len(self.words) and self.words[i] and float(self.words[i][1]) >= 0.4 else ""


def _ask_people(a: Any, rows: List[Dict[str, Any]], strips: _Strips) -> None:
    for r in rows:
        r["_name"], r["_time"] = strips.ask(r["name"], r["bg"]), strips.ask(r["time"], r["bg"])
        r["_preview"] = strips.ask(r["preview"], r["bg"])
        r["_tinted"] = strips.ask(r["name"], r["bg"], drop_colored=False) if r["tinted"] else -1
        r["_badge"] = -1
        b, size = r["badge"], r["avatar"][2] - r["avatar"][0]
        if b and b[2] - b[0] >= size * 0.3:
            px = a[b[1] : b[3], b[0] : b[2]]
            white = np.clip((px[..., 1].astype("float32") - 90) / 165.0, 0, 1)
            strips.cut.append(enlarge(np.pad((255 - white * 255).astype("uint8"), ((4, 4), (12, 12)), constant_values=255), 46.0 / (b[3] - b[1] + 8)))
            r["_badge"] = len(strips.cut) - 1


def _tell_people(rows: List[Dict[str, Any]], strips: _Strips) -> List[Dict[str, Any]]:
    people: List[Dict[str, Any]] = []
    said = strips.said
    for r in rows:
        name, cut = tidy_name(said(r["_name"]), r["cut"])
        stamp = re.sub(r"\s+", "", said(r["_time"]))
        digits = re.sub(r"\D", "", said(r["_badge"]))
        preview = said(r["_preview"])
        people.append(
            {
                "name": name,
                "truncated": cut,
                "time_label": stamp if LIST_TIME_RE.match(stamp) else "",
                "preview": _TAIL_DOTS_RE.sub("", preview) + "…" if r["preview_cut"] and _TAIL_DOTS_RE.search(preview) else preview,
                "unread": (int(digits[:3]) if digits else 1) if r["badge"] else 0,
                "group": r["group"],
                # 名字后面跟着彩色的「@瑞幸咖啡」：企业微信的品牌、客服，不是你的联系人
                "company": bool(re.search(r"[@＠]", said(r["_tinted"]))),
                "selected": r["selected"],
                "face": "" if r["group"] else r["face"],
            }
        )
    return people


def read_list(a: Any, read: ReadLines) -> List[Dict[str, Any]]:
    """只读会话列表这一屏：翻着找最近聊过的人时用。"""
    if np is None:
        return []
    a = np.asarray(a)[..., :3].astype("int32")
    rows = find_rows(a, Layout(a))
    strips = _Strips(a)
    _ask_people(a, rows, strips)
    strips.read(read)
    return _tell_people(rows, strips)


def read_window(a: Any, read: ReadLines, hint_div: int = 0, hint_input: int = 0) -> Optional[Dict[str, Any]]:
    """整个窗口读一遍。切不出至少两行会话就当没看懂。"""
    if np is None:
        return None
    a = np.asarray(a)[..., :3].astype("int32")
    if a.ndim != 3 or a.shape[0] < 300 or a.shape[1] < 360:
        return None
    lay = Layout(a, hint_div, hint_input)
    rows = find_rows(a, lay)
    if len(rows) < 2:
        return None
    size = rows[0]["avatar"][2] - rows[0]["avatar"][0]
    items = find_messages(a, lay, size)

    strips = _Strips(a)
    ask, said = strips.ask, strips.said
    _ask_people(a, rows, strips)

    k = size / 36.0
    head = a[lay.header_top : lay.header_bottom - 2, lay.pane_left + int(8 * k) : lay.pane_left + int((lay.pane_right - lay.pane_left) * 0.72)]
    head_ink = _dist(head, lay.chat_bg) > 90
    head_lines = [r for r in _runs(head_ink.any(1), gap=2, least=int(7 * k))]
    title_at = -1
    if head_lines:
        y0, y1 = max(head_lines, key=lambda r: int(head_ink[r[0] : r[1]].sum()))
        spans = _runs(head_ink[y0:y1].any(0), gap=int(14 * k))
        if spans:
            ox, oy = lay.pane_left + int(8 * k), lay.header_top
            title_at = ask((ox + spans[0][0] - 2, oy + max(0, y0 - 2), ox + spans[0][1] + 2, oy + y1 + 2), lay.chat_bg)

    for it in items:
        it["parts"] = []
        for box in it["pieces"]:
            if it["role"] == "note":
                it["parts"].append({"kind": "note", "at": [ask((box[0] - 3, box[1] - 3, box[2] + 3, box[3] + 3), lay.chat_bg)]})
                continue
            fill = bubble_fill(a, box, lay.chat_bg)
            spots = text_lines(a, box, fill, k) if fill is not None else None
            if fill is None or spots is None:
                it["parts"].append({"kind": "image", "box": box})
                continue
            inside = a[box[1] + 2 : box[3] - 2, box[0] + 2 : box[2] - 2]
            it["parts"].append({"kind": "bubble", "box": box, "fill": fill, "at": [ask(s, fill) for s in spots], "colored": bool(_colored(inside, fill).sum() > 40 * k)})

    strips.read(read)
    people = _tell_people(rows, strips)

    messages: List[Dict[str, Any]] = []
    for it in items:
        if it["role"] == "note":
            note = said(it["parts"][0]["at"][0])
            if note:
                messages.append({"role": "note", "kind": "note", "text": note})
            continue
        out: Optional[Dict[str, Any]] = None
        for part in it["parts"]:
            if part["kind"] == "image":
                if out is None:
                    out = {"role": it["role"], "kind": "image", "text": "[图片]", "box": part["box"]}
                elif out["kind"] == "image":  # 表情中间是空的，会断成几块：拼回一张
                    a0, b0 = out["box"], part["box"]
                    out["box"] = (min(a0[0], b0[0]), min(a0[1], b0[1]), max(a0[2], b0[2]), max(a0[3], b0[3]))
                continue
            lines = [said(i) for i in part["at"]]
            kind, text = describe_bubble(lines, part["colored"], it["role"])
            if not text:
                continue
            if out is None:
                out = {"role": it["role"], "kind": kind, "text": text, "box": part["box"]}
            else:  # 气泡下面那块灰的：引用了哪句话，或语音转出来的字
                out["text"] = f"{out['text']} {text}" if out["kind"] == "voice" else out["text"]
                if out["kind"] != "voice":
                    out["quote"] = text
        if out:
            messages.append(out)

    title = said(title_at)
    return {
        "layout": lay,
        "size": size,
        "title": "" if TYPING_RE.search(title) else title,
        "typing": bool(TYPING_RE.search(title)),
        "people": people,
        "messages": messages,
    }
