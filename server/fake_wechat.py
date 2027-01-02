"""画一个假的电脑微信窗口，给单测当考场。人名和聊天全是虚构的，尺寸照真窗口量的。

没有中文字体的机器上用小黑块代替字：位置、颜色、大小都一样，只是认不出内容。
"""

from __future__ import annotations

import os
from typing import Any, Dict, List, Optional, Sequence, Tuple

from PIL import Image, ImageDraw, ImageFont

_FONTS = ("C:/Windows/Fonts/msyh.ttc", "/System/Library/Fonts/PingFang.ttc", "/System/Library/Fonts/STHeiti Light.ttc",
          "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
_EMOJI = "C:/Windows/Fonts/seguiemj.ttf"
LIGHT = dict(title=(216, 216, 221), rail=(220, 220, 225), list=(238, 238, 240), pick=(21, 172, 112), chat=(250, 250, 250), line=(236, 236, 236),
             edge=(211, 211, 211), name=(25, 25, 25), dim=(160, 160, 160), other=(238, 238, 240), me=(157, 242, 159), ink=(20, 20, 20), card=(255, 255, 255))
DARK = dict(title=(32, 32, 32), rail=(38, 38, 38), list=(44, 44, 44), pick=(7, 122, 80), chat=(25, 25, 25), line=(52, 52, 52),
            edge=(60, 60, 60), name=(225, 225, 225), dim=(120, 120, 120), other=(52, 52, 52), me=(50, 150, 95), ink=(232, 232, 232), card=(44, 44, 44))


def font(size: float) -> Optional[Any]:
    for p in _FONTS:
        if os.path.exists(p):
            return ImageFont.truetype(p, int(round(size)))
    return None


class FakeWeChat:
    """`sessions`：[{name, preview, time, badge, group, pick}]；`chat`：见 `_message`。"""

    def __init__(self, sessions: Sequence[Dict[str, Any]], title: str, chat: Sequence[Dict[str, Any]], k: float = 1.0, dark: bool = False,
                 size: Tuple[int, int] = (896, 648), scroll: int = 0) -> None:
        self.k, self.c = k, (DARK if dark else LIGHT)
        self.w, self.h = int(size[0] * k), int(size[1] * k)
        self.im = Image.new("RGB", (self.w, self.h), self.c["edge"])
        self.d = ImageDraw.Draw(self.im)
        self.picture_boxes: List[Tuple[int, int, int, int]] = []
        right, bottom = self.w - int(12 * k), self.h - int(11 * k)
        self.pane = (int(309 * k), right)
        self._box(0, 0, right, int(32 * k), self.c["title"])
        self._box(0, int(32 * k), int(68 * k), bottom, self.c["rail"])
        self._box(int(68 * k), int(32 * k), int(309 * k), bottom, self.c["list"])
        self._box(int(309 * k), int(32 * k), right, bottom, self.c["chat"])
        self.input_top = bottom - int(122 * k)
        self._chat(chat, scroll)
        # 标题栏和输入框盖在聊天内容上面
        self._box(int(309 * k), int(32 * k), right, int(79 * k), self.c["chat"])
        self._box(int(309 * k), int(79 * k), right, int(80 * k), self.c["line"])
        self._text(int(326 * k), int(46 * k), title, 15 * k, self.c["name"])
        self._box(int(309 * k), self.input_top, right, bottom, self.c["chat"])
        self._box(int(321 * k), self.input_top, right - int(12 * k), self.input_top + max(2, int(2 * k)), self.c["line"])
        self._sessions(sessions, bottom)

    # ---- 画图小工具

    def _box(self, x0: float, y0: float, x1: float, y1: float, color: Tuple[int, int, int], r: int = 0) -> None:
        box = (int(x0), int(y0), int(x1) - 1, int(y1) - 1)
        self.d.rounded_rectangle(box, r, fill=color) if r else self.d.rectangle(box, fill=color)

    def _text(self, x: float, y: float, s: str, size: float, color: Tuple[int, int, int], limit: float = 1e9) -> int:
        """写一行，返回右边界。`limit` 到头了就省略。"""
        f = font(size)
        out, cut = x, False
        for i, ch in enumerate(s):
            wide = ord(ch) > 0x2E7F
            step = f.getlength(ch) if f and ord(ch) < 0x1F000 else size * (1.25 if ord(ch) >= 0x2600 else 1.0 if wide else 0.55)
            if out + step > x + limit:
                cut = True
                break
            if ord(ch) >= 0x1F000 or ch in "❤♥":
                self.d.ellipse((out + 1, y + 2, out + size, y + size + 1), fill=(240, 70, 90))
            elif f:
                self.d.text((out, y), ch, font=f, fill=color)
            elif not ch.isspace():
                thick = max(1, int(size // 8))
                self.d.rectangle((out + 1, y + size * 0.25, out + step - 2, y + size * 1.1), outline=color, width=thick)
                # 每个字里面的横竖不一样：不认得字，也分得清是不是同一个名字
                a, b = int(out + 2 + (ord(ch) % 7) / 7 * max(1, step - 6)), int(y + size * (0.35 + 0.6 * (ord(ch) // 7 % 5) / 5))
                self.d.rectangle((a, y + size * 0.25, a + thick, y + size * 1.1), fill=color)
                self.d.rectangle((out + 1, b, out + step - 2, b + thick - 1), fill=color)
            out += step
        if cut:
            for j in range(3):
                self.d.rectangle((out + j * size * 0.3, y + size * 0.95, out + j * size * 0.3 + max(1, size // 9), y + size * 1.05), fill=color)
            out += size
        return int(out)

    def _avatar(self, x: int, y: int, size: int, seed: int, group: bool = False) -> None:
        tint = [(150, 90, 70), (90, 120, 160), (70, 140, 110), (180, 150, 60), (120, 80, 150)]
        if group:
            self._box(x, y, x + size, y + size, (220, 221, 223))
            cell = (size - 2) // 3
            for i in range(9 if seed % 2 else 5):
                cx, cy = x + 1 + (i % 3) * cell, y + 1 + (i // 3) * cell + (0 if seed % 2 else cell // 2)
                self._box(cx, cy, cx + cell - 1, cy + cell - 1, tint[(seed + i) % 5])
            return
        base = tint[seed % 5]
        self._box(x, y, x + size, y + size, base, r=max(2, size // 9))
        self.d.ellipse((x + size * 0.3, y + size * 0.2, x + size * 0.7, y + size * 0.6), fill=tuple(min(255, c + 60) for c in base))
        if seed >= 5:  # 人多了要分得清：每个人身上再多一道不一样的
            top = y + size * (0.35 + 0.1 * (seed % 4))
            self.d.rectangle((x + size * 0.15, top, x + size * 0.85, top + size * 0.2), fill=tint[(seed // 5 + seed) % 5])

    # ---- 左边的列表

    def _sessions(self, sessions: Sequence[Dict[str, Any]], bottom: int) -> None:
        k, c = self.k, self.c
        size, x = int(36 * k), int(80 * k)
        for i, s in enumerate(sessions):
            y = int((94 + 65 * i) * k)
            if y + size > bottom:
                break
            if s.get("pick"):
                self._box(int(68 * k), y - int(14 * k), int(308 * k), y + int(51 * k), c["pick"])
            light = (255, 255, 255) if s.get("pick") else None
            self._avatar(x, y, size, int(s.get("face", i + 1)), bool(s.get("group")))
            stamp = str(s.get("time", "09:25"))
            f = font(11 * k)
            tw = f.getlength(stamp) if f else len(stamp) * 6 * k
            self._text(int(298 * k) - tw, y + int(1 * k), stamp, 11 * k, light or c["dim"])
            end = self._text(x + size + int(10 * k), y - int(2 * k), s["name"], 14 * k, light or c["name"], limit=int(298 * k) - tw - x - size - 32 * k)
            if s.get("company"):  # 企业微信的人：名字后面跟着橙色的「@公司」
                self._text(end + int(2 * k), y - int(2 * k), "@" + s["company"], 14 * k, (250, 157, 59), limit=int(298 * k) - tw - end - 14 * k)
            self._text(x + size + int(10 * k), y + int(20 * k), str(s.get("preview", "")), 12 * k, light or c["dim"], limit=168 * k)
            badge = s.get("badge")
            if badge is not None:
                r = int(8 * k) if badge else int(4 * k)
                cx, cy = x + size, y
                self.d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(250, 81, 81))
                if badge:
                    self._text(cx - int(3 * k), cy - int(7 * k), str(badge), 10 * k, (255, 255, 255))

    # ---- 右边的聊天

    def _chat(self, chat: Sequence[Dict[str, Any]], scroll: int) -> None:
        heights = [self._message(m, 0, draw=False) for m in chat]
        y = self.input_top - int(14 * self.k) - sum(heights) + int(scroll * self.k)
        for m, h in zip(chat, heights):
            self._message(m, y, draw=True)
            y += h

    def _message(self, m: Dict[str, Any], y: int, draw: bool) -> int:
        """`{"who": "other|me", "text"|"picture"|"card"|"voice": …, "quote": …}` 或 `{"note": "09:03"}`。返回占多高。"""
        k, c = self.k, self.c
        left, right = self.pane
        if "note" in m:
            if draw:
                f = font(12 * k)
                tw = f.getlength(m["note"]) if f else len(m["note"]) * 8 * k
                self._text((left + right) / 2 - tw / 2, y + int(4 * k), m["note"], 12 * k, c["dim"])
            return int(36 * k)
        mine = m["who"] == "me"
        size = int(36 * k)
        ax = right - int(20 * k) - size if mine else left + int(20 * k)
        edge = ax - int(14 * k) if mine else ax + size + int(14 * k)
        if draw:
            self._avatar(ax, y, size, 2 if mine else 0)
        fill = c["me"] if mine else c["other"]
        if "picture" in m:
            pic = m["picture"]
            pw, ph = pic.size
            if draw:
                x = edge - pw if mine else edge
                self.im.paste(pic, (x, y))
                self.picture_boxes.append((x, y, x + pw, y + ph))
            return max(size, ph) + int(20 * k)
        if "card" in m:
            lines, bw, bh = m["card"], int(246 * k), int(100 * k)
            if draw:
                x = edge - bw if mine else edge
                self.d.rounded_rectangle((x, y, x + bw, y + bh), int(6 * k), fill=c["card"], outline=(228, 228, 228) if c is LIGHT else (70, 70, 70))
                for j, s in enumerate(lines):
                    self._text(x + int(12 * k), y + int((10 + 21 * j) * k), s, 14 * k if j == 0 else 11 * k, c["ink"] if j == 0 else c["dim"], limit=150 * k)
                self._box(x + bw - int(58 * k), y + int(14 * k), x + bw - int(12 * k), y + int(60 * k), (110, 160, 90))
            return bh + int(20 * k)
        text = f"{m['voice']}″" if "voice" in m else m["text"]
        rows: List[str] = [""]
        room = int((right - left) * 0.6)
        f = font(15 * k)
        for ch in text:
            if ch == "\n" or (f.getlength(rows[-1] + ch) if f else len(rows[-1] + ch) * 15 * k) > room:
                rows.append("")
            rows[-1] += "" if ch == "\n" else ch
        tw = max((f.getlength(r) if f else len(r) * 15 * k) for r in rows)
        bw, bh = int(tw + 24 * k) + (int(30 * k) if "voice" in m else 0), int((16 + 20 * len(rows)) * k)
        if draw:
            x = edge - bw if mine else edge
            self._box(x, y, x + bw, y + bh, fill, r=int(5 * k))
            tail = [(x + bw - 1, y + 12 * k), (x + bw + 5 * k, y + 17 * k), (x + bw - 1, y + 22 * k)] if mine else [(x, y + 12 * k), (x - 5 * k, y + 17 * k), (x, y + 22 * k)]
            self.d.polygon(tail, fill=fill)
            for j, r in enumerate(rows):
                self._text(x + int(12 * k), y + int((7 + 20 * j) * k), r, 15 * k, (20, 20, 20) if mine and c is LIGHT else c["ink"])
        used = bh
        if m.get("quote"):
            qw = (f.getlength(m["quote"]) if f else len(m["quote"]) * 15 * k) * 0.8 + 20 * k
            if draw:
                x = edge - qw if mine else edge
                self._box(x, y + bh + int(5 * k), x + qw, y + bh + int(29 * k), (243, 243, 244) if c is LIGHT else (40, 40, 40), r=int(4 * k))
                self._text(x + int(10 * k), y + bh + int(8 * k), m["quote"], 12 * k, c["dim"])
            used += int(29 * k)
        return max(size, used) + int(20 * k)


def chat_picture(width: int = 113, height: int = 246) -> Any:
    """一张聊天截图：里面也有绿气泡。以前图里的字会被当成你说的。"""
    im = Image.new("RGB", (width, height), (17, 17, 17))
    d = ImageDraw.Draw(im)
    y, f = 26, font(8)
    for side, s in (("me", "还疼吗"), ("other", "好多了"), ("me", "那就行"), ("other", "你今天去哪玩"), ("other", "别又玩到半夜")):
        w = int(f.getlength(s) if f else len(s) * 8) + 10
        x = width - 14 - w if side == "me" else 14
        d.rounded_rectangle((x, y, x + w, y + 14), 2, fill=(60, 175, 100) if side == "me" else (44, 44, 44))
        if f:
            d.text((x + 5, y + 1), s, font=f, fill=(10, 10, 10) if side == "me" else (225, 225, 225))
        y += 30
    return im


def photo_picture(width: int = 180, height: int = 130) -> Any:
    """一张像照片的图：上半截天、下半截地。"""
    im = Image.new("RGB", (width, height))
    px = im.load()
    for y in range(height):
        for x in range(width):
            px[x, y] = (120 + y // 3, 170 + (x * y) % 9, 225 - y // 4) if y < height * 0.55 else (90 + (x * 7 + y * 3) % 40, 120 + (x * y) % 30, 60)
    return im
