"""点开聊天：手机上正跟谁聊，电脑微信就点开谁。

只做一件事：在会话列表里点那一行。不打字、不发送、不动你的鼠标、不把微信弹到最前面。
点之前重新看一眼那行还在不在原位，点完核对开的是不是 TA；对不上就算没点成，不连着乱点。
你正在用微信、正在全屏看片或打游戏时，不点。
"""

from __future__ import annotations

import ctypes as C
import os
import time
from contextlib import contextmanager
from typing import Any, Callable, Dict, Iterator, List, Optional, Tuple

try:
    import numpy as np
except ImportError:  # 没装就没有这个功能，别的照常
    np = None  # type: ignore[assignment]

try:
    from server import window_eyes
except ImportError:
    import window_eyes  # type: ignore[no-redef]

OPENED, ALREADY = "opened", "already"
IN_USE_SECONDS = 20.0  # 微信在最前面、键鼠又刚动过：你正在用它


def name_shape(a: Any, row: Dict[str, Any]) -> Any:
    """名字那几个字的形状。底色会变（选中、悬停），笔画不会。"""
    x0, y0, x1, y1 = row["name"]
    return window_eyes._dist(a[y0:y1, x0:x1], row["bg"]) > 60


def same_shape(a: Any, b: Any, slack: float = 0.08) -> bool:
    """两个名字是不是同一个。`slack`：笔画允许差多少；选中那行是白字绿底，笔画粗细会变，得放宽些。"""
    if a.shape[0] != b.shape[0] or abs(a.shape[1] - b.shape[1]) > (2 if slack < 0.1 else 6):
        return False
    w = max(a.shape[1], b.shape[1]) + 8
    wide = np.zeros((a.shape[0], w), dtype=bool)
    wide[:, 4 : 4 + a.shape[1]] = a
    best = 1.0
    for dx in range(0, w - b.shape[1] + 1):  # 细笔画的边缘有时认不出来，整条会错开一两个像素：左右挪一挪再比
        other = np.zeros_like(wide)
        other[:, dx : dx + b.shape[1]] = b
        best = min(best, float((wide ^ other).sum()) / max(1, int((wide | other).sum())))
    return best <= slack


class ChatOpener:
    """`read`：认一批小字条；`desk`：抓图、点击、看谁在最前面（单测里换成假的）。"""

    def __init__(self, read: Callable[[List[Any]], List[Tuple[str, float]]], desk: Optional[Any] = None) -> None:
        self.read = read
        self.desk = desk if desk is not None else Desk()

    def _rows(self, a: Any) -> List[Dict[str, Any]]:
        a = np.asarray(a)[..., :3].astype("int32")
        return window_eyes.find_rows(a, window_eyes.Layout(a))

    def open(self, hwnd: int, wanted: Callable[[str, bool], bool], allow_group: bool = False) -> str:
        """`wanted(名字, 名字是不是被省略了)` 说哪一行是要找的人。返回 opened / already，或没点成的原因。"""
        if np is None or not hwnd:
            return "no_window"
        with self.desk.real_pixels():
            if not self.desk.is_open(hwnd):
                return "no_window"
            if self.desk.in_use(hwnd):
                return "busy"
            if self.desk.is_fullscreen():
                return "fullscreen"
            shot = self.desk.capture(hwnd)
            if shot is None:
                return "no_window"
            a = np.asarray(shot)[..., :3].astype("int32")
            rows = window_eyes.read_rows(a, self.read)
            hits = [r for r in rows if r["text"] and (allow_group or not r["group"]) and wanted(r["text"], r["truncated"])]
            if len(hits) != 1:
                return "ambiguous" if hits else "not_listed"
            if hits[0]["selected"]:
                return ALREADY
            face = name_shape(a, hits[0])
            # 认字要一会儿，列表可能刚好挪了一行：点之前再看一眼
            fresh = np.asarray(self.desk.capture(hwnd))[..., :3].astype("int32")
            now = [r for r in self._rows(fresh) if same_shape(name_shape(fresh, r), face)]
            if len(now) != 1:
                return "moved"
            x = now[0]["name"][0] + 6
            y = (now[0]["avatar"][1] + now[0]["avatar"][3]) // 2
            with self.desk.quietly(hwnd):
                if not self.desk.click(hwnd, x, y, (fresh.shape[1], fresh.shape[0])):
                    return "refused"
                for _ in range(8):
                    self.desk.sleep(0.12)
                    seen = self.desk.capture(hwnd)
                    if seen is None:
                        break
                    after = np.asarray(seen)[..., :3].astype("int32")
                    if any(r["selected"] and same_shape(name_shape(after, r), face, 0.3) for r in self._rows(after)):
                        return OPENED
            return "missed"


    def browse(self, hwnd: int, far_enough: Callable[[List[Dict[str, Any]]], bool], screens: int = 12) -> List[List[Dict[str, Any]]]:
        """把会话列表从上往下翻一遍，认出每一屏的人，翻完回到顶上。

        平时只看得到列表最上面那一屏，滤掉群和品牌就没几个人了。`far_enough(这一屏)` 说翻到这儿够不够。
        """
        if np is None or not hwnd:
            return []
        out: List[List[Dict[str, Any]]] = []
        with self.desk.real_pixels():
            if not self.desk.is_open(hwnd) or self.desk.in_use(hwnd) or self.desk.is_fullscreen():
                return []
            shot = self.desk.capture(hwnd)
            if shot is None:
                return []
            a = np.asarray(shot)[..., :3].astype("int32")
            lay = window_eyes.Layout(a)
            size = (a.shape[1], a.shape[0])
            at = ((lay.list_left + lay.list_right) // 2, (lay.header_bottom + lay.h) // 2)
            seen: set = set()
            try:
                self.desk.wheel(hwnd, at, 80, size)
                self.desk.sleep(0.25)
                for _ in range(screens):
                    shot = self.desk.capture(hwnd)
                    people = window_eyes.read_list(shot, self.read) if shot is not None else []
                    names = {p["name"] for p in people if p["name"]}
                    if not names - seen:  # 翻不动了：到底了
                        break
                    seen |= names
                    out.append(people)
                    if far_enough(people) or not self.desk.wheel(hwnd, at, -max(1, len(people) - 1), size):
                        break
                    self.desk.sleep(0.2)
            finally:
                self.desk.wheel(hwnd, at, 120, size)
        return out


def is_immersed(state: int, front: str, window: Tuple[int, int, int, int], screen: Tuple[int, int, int, int]) -> bool:
    """你是不是正在全屏看片、打游戏、放演示。

    `state` 是系统自己的判断：3 全屏游戏、4 演示模式，信它；2 是「有程序铺满了屏幕」，
    但录屏、助手光标那种看不见的浮层也会让它一直报 2，所以再看最前面的窗口是不是真的盖满了。
    """
    if state != 2:
        return state in (3, 4)
    covers = window[0] <= screen[0] and window[1] <= screen[1] and window[2] >= screen[2] and window[3] >= screen[3]
    return covers and front not in ("Progman", "WorkerW", "Shell_TrayWnd", "")


class Desk:
    """Windows 桌面：抓窗口、往窗口里投一次点击、记住并还原谁在最前面。"""

    def __init__(self) -> None:
        self.ok = os.name == "nt"
        self._own_input = 0
        if not self.ok:
            return
        from ctypes import wintypes as W

        self.W = W
        self.u = u = C.WinDLL("user32", use_last_error=True)
        self.g = g = C.WinDLL("gdi32")
        self.k = C.WinDLL("kernel32")
        for name in ("GetForegroundWindow", "GetWindow"):
            getattr(u, name).restype = W.HWND
        u.GetWindow.argtypes = [W.HWND, W.UINT]
        u.GetDC.restype, u.GetDC.argtypes = W.HDC, [W.HWND]
        u.ReleaseDC.argtypes = [W.HWND, W.HDC]
        u.PrintWindow.argtypes = [W.HWND, W.HDC, W.UINT]
        u.PostMessageW.argtypes = [W.HWND, W.UINT, W.WPARAM, W.LPARAM]
        u.GetWindowRect.argtypes = u.GetClientRect.argtypes = [W.HWND, C.POINTER(W.RECT)]
        u.ClientToScreen.argtypes = [W.HWND, C.POINTER(W.POINT)]
        u.SetWindowPos.argtypes = [W.HWND, W.HWND, C.c_int, C.c_int, C.c_int, C.c_int, W.UINT]
        u.GetClassNameW.argtypes = [W.HWND, W.LPWSTR, C.c_int]
        u.GetWindowLongW.argtypes = [W.HWND, C.c_int]
        for name in ("SetForegroundWindow", "IsWindow", "IsWindowVisible", "IsIconic", "GetWindowTextLengthW"):
            getattr(u, name).argtypes = [W.HWND]
        g.CreateCompatibleDC.restype, g.CreateCompatibleDC.argtypes = W.HDC, [W.HDC]
        g.CreateDIBSection.restype = W.HBITMAP
        g.CreateDIBSection.argtypes = [W.HDC, C.c_void_p, W.UINT, C.POINTER(C.c_void_p), W.HANDLE, W.DWORD]
        g.SelectObject.restype, g.SelectObject.argtypes = W.HGDIOBJ, [W.HDC, W.HGDIOBJ]
        g.DeleteObject.argtypes, g.DeleteDC.argtypes = [W.HGDIOBJ], [W.HDC]

    sleep = staticmethod(time.sleep)

    @contextmanager
    def real_pixels(self) -> Iterator[None]:
        """按真实像素量窗口；屏幕放大到 125%、150% 时也点得准。"""
        set_dpi = getattr(self.u, "SetThreadDpiAwarenessContext", None) if self.ok else None
        if set_dpi is None:
            yield
            return
        set_dpi.restype, set_dpi.argtypes = C.c_void_p, [C.c_void_p]
        before = set_dpi(C.c_void_p(-4))
        try:
            yield
        finally:
            if before:
                set_dpi(C.c_void_p(before))

    def is_open(self, hwnd: int) -> bool:
        return bool(self.ok and self.u.IsWindow(hwnd) and self.u.IsWindowVisible(hwnd) and not self.u.IsIconic(hwnd))

    def idle_seconds(self) -> float:
        class Info(C.Structure):
            _fields_ = [("size", self.W.UINT), ("tick", self.W.DWORD)]

        info = Info(C.sizeof(Info), 0)
        self.u.GetLastInputInfo(C.byref(info))
        if self._own_input and abs(info.tick - self._own_input) < 60:  # 是我们自己发的那个空输入，不是你动了
            return 1e9
        return ((self.k.GetTickCount() - info.tick) & 0xFFFFFFFF) / 1000.0

    def in_use(self, hwnd: int) -> bool:
        if any(self.u.GetAsyncKeyState(vk) & 0x8000 for vk in (1, 2)):  # 鼠标正按着
            return True
        return self.u.GetForegroundWindow() == hwnd and self.idle_seconds() < IN_USE_SECONDS

    def is_fullscreen(self) -> bool:
        state, W, u = C.c_int(0), self.W, self.u
        try:
            C.windll.shell32.SHQueryUserNotificationState(C.byref(state))
            if state.value != 2:
                return is_immersed(state.value, "", (0, 0, 0, 0), (0, 0, 1, 1))
            front, name, r = u.GetForegroundWindow(), C.create_unicode_buffer(64), W.RECT()
            u.GetClassNameW(W.HWND(front), name, 64)
            u.GetWindowRect(W.HWND(front), C.byref(r))

            class Screen(C.Structure):
                _fields_ = [("size", W.DWORD), ("whole", W.RECT), ("work", W.RECT), ("flags", W.DWORD)]

            screen = Screen(C.sizeof(Screen))
            u.MonitorFromWindow.restype, u.MonitorFromWindow.argtypes = W.HMONITOR, [W.HWND, W.DWORD]
            u.GetMonitorInfoW(W.HMONITOR(u.MonitorFromWindow(front, 2)), C.byref(screen))
            s = screen.whole
            return is_immersed(2, name.value, (r.left, r.top, r.right, r.bottom), (s.left, s.top, s.right, s.bottom))
        except Exception:
            return False

    def capture(self, hwnd: int) -> Any:
        """抓窗口的样子；被别的窗口挡着也抓得到。只在内存里，不落盘。"""
        W, u, g = self.W, self.u, self.g
        r = W.RECT()
        if not u.GetWindowRect(hwnd, C.byref(r)):
            return None
        w, h = r.right - r.left, r.bottom - r.top
        if w < 300 or h < 300:
            return None

        class Head(C.Structure):
            _fields_ = [
                ("size", W.DWORD), ("w", W.LONG), ("h", W.LONG), ("planes", W.WORD), ("bits", W.WORD), ("compression", W.DWORD),
                ("image", W.DWORD), ("xppm", W.LONG), ("yppm", W.LONG), ("used", W.DWORD), ("important", W.DWORD),
            ]

        head = Head(C.sizeof(Head), w, -h, 1, 32, 0, 0, 0, 0, 0, 0)
        screen = u.GetDC(None)
        mem = g.CreateCompatibleDC(screen)
        bits = C.c_void_p()
        bmp = g.CreateDIBSection(screen, C.byref(head), 0, C.byref(bits), None, 0)
        try:
            if not bmp or not bits.value:
                return None
            old = g.SelectObject(mem, bmp)
            drawn = u.PrintWindow(hwnd, mem, 2)
            g.GdiFlush()
            shot = np.frombuffer((C.c_ubyte * (w * h * 4)).from_address(bits.value), dtype="uint8").reshape(h, w, 4)[..., 2::-1].copy() if drawn else None
            g.SelectObject(mem, old)
            return shot
        finally:
            if bmp:
                g.DeleteObject(bmp)
            g.DeleteDC(mem)
            u.ReleaseDC(None, screen)

    def click(self, hwnd: int, x: int, y: int, size: Tuple[int, int]) -> bool:
        """往窗口里投一次左键。坐标是抓到的图上的位置；窗口四周有一圈看不见的边，要减掉。"""
        W, u = self.W, self.u
        r, origin = W.RECT(), W.POINT(0, 0)
        if not u.GetWindowRect(hwnd, C.byref(r)) or not u.ClientToScreen(hwnd, C.byref(origin)) or (r.right - r.left, r.bottom - r.top) != size:
            return False  # 刚好改了大小，位置对不上了
        cx, cy = x - (origin.x - r.left), y - (origin.y - r.top)
        spot = ((cy & 0xFFFF) << 16) | (cx & 0xFFFF)
        for message, held in ((0x0200, 0), (0x0201, 1), (0x0202, 0)):  # 移过去、按下、松开
            if not u.PostMessageW(hwnd, message, held, spot):
                return False
            time.sleep(0.02)
        return True

    def wheel(self, hwnd: int, at: Tuple[int, int], notches: int, size: Tuple[int, int]) -> bool:
        """在窗口里滚几格（正数往上），一格大约一行。"""
        W, u, r = self.W, self.u, self.W.RECT()
        if not u.GetWindowRect(hwnd, C.byref(r)) or (r.right - r.left, r.bottom - r.top) != size:
            return False
        spot = (((r.top + at[1]) & 0xFFFF) << 16) | ((r.left + at[0]) & 0xFFFF)
        left = abs(notches)
        while left > 0:  # 一条消息最多带 20 格，不用一格一格地发
            step = min(20, left)
            left -= step
            if not u.PostMessageW(hwnd, 0x020A, ((120 * step * (1 if notches > 0 else -1)) & 0xFFFF) << 16, spot):
                return False
            time.sleep(0.01)
        return True

    def _put_front(self, hwnd: int) -> None:
        """系统不许后台程序随便换最前面的窗口；先发一个什么都不做的鼠标输入，就让换了。"""
        W = self.W

        class Mouse(C.Structure):
            _fields_ = [("dx", W.LONG), ("dy", W.LONG), ("data", W.DWORD), ("flags", W.DWORD), ("time", W.DWORD), ("extra", C.c_void_p)]

        class Input(C.Structure):
            _fields_ = [("type", W.DWORD), ("mouse", Mouse)]

        nothing = Input(0, Mouse(0, 0, 0, 0, 0, None))
        self.u.SendInput(1, C.byref(nothing), C.sizeof(Input))
        self._own_input = self.k.GetTickCount()
        self.u.SetForegroundWindow(hwnd)

    def _top_window(self, skip: int) -> int:
        """桌面上看得见的最上面那个普通窗口。"""
        W, found = self.W, []

        def look(h: int, _: int) -> bool:
            if h == skip or not self.u.IsWindowVisible(h) or self.u.IsIconic(h) or not self.u.GetWindowTextLengthW(h):
                return True
            hidden = W.DWORD()
            C.windll.dwmapi.DwmGetWindowAttribute(W.HWND(h), 14, C.byref(hidden), 4)
            name = C.create_unicode_buffer(64)
            self.u.GetClassNameW(h, name, 64)
            if hidden.value or self.u.GetWindowLongW(h, -20) & 0x88 or name.value in ("Progman", "WorkerW", "Shell_TrayWnd"):
                return True  # 在别的虚拟桌面、置顶的小条、任务栏
            found.append(h)
            return False

        self.u.EnumWindows(C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)(look), 0)
        return int(found[0]) if found else 0

    @contextmanager
    def quietly(self, hwnd: int) -> Iterator[None]:
        """点的时候谁在最前面，点完还是谁在最前面。

        桌面上没有任何窗口占着最前面时，微信被点一下会自己冒出来，所以先让别的窗口占住。
        """
        u = self.u
        front = u.GetForegroundWindow() or 0
        if not front:
            front = self._top_window(hwnd)
            if front:
                self._put_front(front)
        above = u.GetWindow(hwnd, 3) or 0
        try:
            yield
        finally:
            if front and front != hwnd:
                if u.GetForegroundWindow() == hwnd:
                    self._put_front(front)
                if above and (u.GetWindow(hwnd, 3) or 0) != above and u.IsWindow(above):  # 放回原来那一层，不挡住你的窗口
                    u.SetWindowPos(hwnd, above, 0, 0, 0, 0, 0x0013)
