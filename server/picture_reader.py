"""看懂对方发来的图：在这台电脑上跑一个小的看图模型，图片不出电脑，也不落盘。

用到才启动，闲 3 分钟自己退出；显卡空着就用显卡（约 1 秒一张），在打游戏就改用 CPU（约 4 秒），不抢显存。
没装模型时 `ready()` 是 False，图片就还是「[图片]」，军师会知道自己没看见，不会装懂。
安装：python server/picture_reader.py --install
"""

from __future__ import annotations

import base64
import ctypes
import difflib
import io
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

HOME = Path(os.environ.get("GOUTOU_VISION_HOME") or (Path.home() / ".goutou_brain" / "vision"))
MODEL, EYES = "look.gguf", "look-eyes.gguf"
KEEP_SECONDS = 180.0
GPU_FREE_MB, GPU_BUSY = 4600, 60  # 显存剩这么多、占用低于这个百分比，才算显卡闲着

_HF = "https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/main/"
_MS = "https://modelscope.cn/models/unsloth/Qwen3.5-4B-GGUF/resolve/master/"
DOWNLOADS = (
    (MODEL, ("Qwen3.5-4B-Q4_K_M.gguf",), 2740937888),
    (EYES, ("mmproj-F16.gguf",), 672423616),
)
RUNTIME = "https://github.com/ggml-org/llama.cpp/releases/download/b13895/llama-b13895-bin-win-vulkan-x64.zip"

KINDS = ("照片", "聊天截图", "截图", "表情包", "链接", "文件", "视频", "红包", "转账", "位置", "语音", "名片")
ASK_WHAT = (
    "这是微信聊天里发来的一张图。\n"
    "第一行只写类型，从这些里选一个：照片、聊天截图、截图、表情包、链接、文件、视频、红包、转账、位置。\n"
    "（一左一右两排头像和气泡的是聊天截图；卡通人物、熊猫头、配字的猫狗、大号表情这类用来表达心情的是表情包；实拍的才是照片。）\n"
    "第二行用一句大白话说清楚画面里有什么、最显眼的是什么，30 个字以内；是表情包就说它在表达什么情绪；是链接或文件就照抄标题。\n"
    "看不清的不要猜，不要评价好不好看。"
)
ASK_CHAT = "把这张聊天截图里的每一句话按从上到下抄出来，一行一句，前面标“左”或“右”（气泡在哪边）。"


def _tidy(text: str, limit: int) -> str:
    s = re.sub(r"<think>.*?</think>", "", str(text or ""), flags=re.S)
    s = re.sub(r"[*#`]+", "", s)
    s = re.sub(r"\s+", " ", s).strip(" 。.：:-")
    return s[:limit]


def parse_what(raw: str) -> Tuple[str, str]:
    """模型的两行答案 → （类型，一句话）。"""
    lines = [x.strip(" -*：:") for x in re.sub(r"<think>.*?</think>", "", str(raw or ""), flags=re.S).splitlines() if x.strip()]
    if not lines:
        return "", ""
    first = lines[0]
    kind = next((k for k in sorted(KINDS, key=len, reverse=True) if k in first[:12]), "")
    rest = " ".join(lines[1:]) if kind and len(first) <= 12 else re.sub(r"^.{0,4}?(?:%s)[：:，,。\s]*" % "|".join(KINDS), "", " ".join(lines))
    return kind or "照片", _tidy(re.sub(r"^(?:第二行|画面|内容)[：:]\s*", "", rest), 70)


def parse_chat(raw: str, keep: int = 6) -> List[Tuple[str, str]]:
    """抄出来的聊天截图 → [(左/右, 原话)]，只留最后几句。"""
    out: List[Tuple[str, str]] = []
    for line in str(raw or "").splitlines():
        m = re.match(r"^[\s\-*\d.]*[“\"]?(左|右)[”\"]?\s*[：:、,，]?\s*(.+)$", line.strip())
        if not m:
            continue
        text = _tidy(m.group(2), 40).strip("“”\"")
        if not text or re.fullmatch(r"[（(\[【].{0,8}(?:图|表情|表情包|空|无)[）)\]】]|[\d:：\s□]+", text) or "□" in text:
            continue
        if out and out[-1] == (m.group(1), text):
            continue  # 小模型偶尔会把同一句抄两遍
        out.append((m.group(1), text))
    return out[-keep:]


def agreed(a: List[Tuple[str, str]], b: List[Tuple[str, str]]) -> List[Tuple[str, str]]:
    """同一张图抄两遍，两遍都认成一样的才算数。字太小时小模型会自己编，编的两遍对不上。"""
    out: List[Tuple[str, str]] = []
    at = 0
    for side, text in a:
        for j in range(at, len(b)):
            if b[j][0] == side and difflib.SequenceMatcher(None, text, b[j][1]).ratio() >= (0.8 if len(text) > 3 else 0.99):
                out.append((side, text))
                at = j + 1
                break
    return out


def chat_note(lines: List[Tuple[str, str]]) -> str:
    """截图里右边是发图的人自己，左边是跟 TA 聊天的那个人。"""
    parts: List[str] = []
    prev = ""
    for side, text in lines:
        who = "TA自己" if side == "右" else "那个人"
        parts.append(text if who == prev else f"{who}说：{text}")
        prev = who
    return "；".join(parts)


class _DieWithMe:
    """主程序一没，看图进程跟着没，不留孤儿（Windows 作业对象）。"""

    def __init__(self) -> None:
        self.job = None
        if os.name != "nt":
            return
        try:
            k32 = ctypes.WinDLL("kernel32", use_last_error=True)
            k32.CreateJobObjectW.restype = ctypes.c_void_p
            job = k32.CreateJobObjectW(None, None)

            class Basic(ctypes.Structure):
                _fields_ = [("a", ctypes.c_int64), ("b", ctypes.c_int64), ("flags", ctypes.c_uint32), ("c", ctypes.c_size_t), ("d", ctypes.c_size_t),
                            ("e", ctypes.c_uint32), ("f", ctypes.c_size_t), ("g", ctypes.c_uint32), ("h", ctypes.c_uint32)]

            class Extended(ctypes.Structure):
                _fields_ = [("basic", Basic), ("io", ctypes.c_uint64 * 6), ("m", ctypes.c_size_t * 4)]

            info = Extended()
            info.basic.flags = 0x2000  # KILL_ON_JOB_CLOSE
            if k32.SetInformationJobObject(ctypes.c_void_p(job), 9, ctypes.byref(info), ctypes.sizeof(info)):
                self.job, self.k32 = job, k32
        except Exception:
            self.job = None

    def adopt(self, proc: subprocess.Popen) -> None:
        if self.job:
            try:
                self.k32.AssignProcessToJobObject(ctypes.c_void_p(self.job), ctypes.c_void_p(int(proc._handle)))  # type: ignore[attr-defined]
            except Exception:
                pass


class PictureReader:
    """一张图进，一句话出。同一张图只看一次。"""

    def __init__(
        self,
        home: Path = HOME,
        ask: Optional[Callable[[bytes, str, int], Optional[str]]] = None,
        keep_seconds: float = KEEP_SECONDS,
    ) -> None:
        self.home = Path(home)
        self._ask = ask  # 单测里换成假的
        self.keep_seconds = keep_seconds
        self._lock = threading.Lock()
        self._proc: Optional[subprocess.Popen] = None
        self._port = 0
        self._last_used = 0.0
        self._notes: Dict[str, str] = {}
        self._leash: Optional[_DieWithMe] = None
        self.where = ""  # 这次用的是显卡还是 CPU
        self.last_error = ""

    def ready(self) -> bool:
        if self._ask is not None:
            return True
        return all((self.home / p).exists() for p in (MODEL, EYES, "llama/llama-server.exe"))

    def describe(self, image: Any, key: str = "", wait: float = -1) -> str:
        """看一张图，返回「[类型] 说明」；看不了返回空。会等，别在主线程里叫。`wait`：别人正在看时最多等几秒。"""
        if image is None or not self.ready():
            return ""
        key = key or picture_key(image)
        if key in self._notes:
            return self._notes[key]
        if not self._lock.acquire(timeout=wait):
            return ""
        try:  # 一次只看一张
            if key in self._notes:
                return self._notes[key]
            try:
                note = self._look(image)
                self.last_error = ""
            except Exception as exc:
                self.last_error = f"{type(exc).__name__}: {exc}"[:120]
                self._stop_locked()
                return ""
            if note:
                self._notes[key] = note
                while len(self._notes) > 400:
                    self._notes.pop(next(iter(self._notes)))
            return note
        finally:
            self._lock.release()

    def _look(self, image: Any) -> str:
        ask = self._ask or self._ask_local
        png = blow_up(image, 3.0)
        kind, what = parse_what(ask(png, ASK_WHAT, 120) or "")
        if not kind:
            return ""
        if kind == "聊天截图" or (kind in ("照片", "截图") and re.search(r"聊天|对话|气泡", what)):
            lines = parse_chat(ask(png, ASK_CHAT, 260) or "", 8)
            if self.where != "CPU":  # CPU 上再抄一遍要多等近十秒，不值
                lines = agreed(lines, parse_chat(ask(blow_up(image, 4.2), ASK_CHAT, 260) or "", 12))
            if lines:
                return f"[聊天截图] {chat_note(lines[-6:])}"
            return "[聊天截图] 字太小，看不清聊了什么"
        return f"[{kind}] {what}".strip()

    # ---------------------------------------------------------------- 本机模型

    def _gpu_is_free(self) -> bool:
        try:
            out = subprocess.run(
                ["nvidia-smi", "--query-gpu=memory.free,utilization.gpu", "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=3, creationflags=0x08000000 if os.name == "nt" else 0,
            ).stdout.splitlines()
            free, busy = (int(x) for x in out[0].split(","))
            return free >= GPU_FREE_MB and busy <= GPU_BUSY
        except Exception:
            return False

    def _gpu_name(self, exe: Path) -> str:
        try:
            out = subprocess.run([str(exe), "--list-devices"], capture_output=True, text=True, timeout=12, cwd=str(exe.parent),
                                 creationflags=0x08000000 if os.name == "nt" else 0)
            m = re.search(r"(\w+\d+):\s*NVIDIA", out.stdout + out.stderr)
            return m.group(1) if m else ""
        except Exception:
            return ""

    def _start_locked(self) -> None:
        if self._proc is not None and self._proc.poll() is None:
            return
        exe = self.home / "llama" / "llama-server.exe"
        device = self._gpu_name(exe) if self._gpu_is_free() else ""
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self._port = s.getsockname()[1]
        cmd = [str(exe), "-m", str(self.home / MODEL), "--mmproj", str(self.home / EYES), "--host", "127.0.0.1", "--port", str(self._port),
               "-c", "6144", "-np", "1", "--no-webui"]
        cmd += ["-ngl", "99", "--device", device] if device else ["-ngl", "0", "--device", "none", "-t", str(max(2, (os.cpu_count() or 4) // 2))]
        self.where = "显卡" if device else "CPU"
        # 优先级调低一档：你在用电脑时别卡
        flags = (0x08000000 | 0x00004000) if os.name == "nt" else 0
        self._proc = subprocess.Popen(cmd, cwd=str(exe.parent), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=flags)
        self._leash = self._leash or _DieWithMe()
        self._leash.adopt(self._proc)
        deadline = time.monotonic() + 40
        while time.monotonic() < deadline:
            if self._proc.poll() is not None:
                raise RuntimeError("看图进程没起来")
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{self._port}/health", timeout=1) as r:
                    if json.loads(r.read()).get("status") == "ok":
                        threading.Thread(target=self._watch_idle, args=(self._proc,), name="goutou-look-idle", daemon=True).start()
                        return
            except Exception:
                time.sleep(0.15)
        raise TimeoutError("看图进程启动太慢")

    def _ask_local(self, png: bytes, prompt: str, max_tokens: int) -> Optional[str]:
        self._start_locked()
        self._last_used = time.monotonic()
        body = {
            "max_tokens": max_tokens, "temperature": 0.0, "chat_template_kwargs": {"enable_thinking": False},
            "messages": [{"role": "user", "content": [
                {"type": "image_url", "image_url": {"url": "data:image/png;base64," + base64.b64encode(png).decode("ascii")}},
                {"type": "text", "text": prompt},
            ]}],
        }
        req = urllib.request.Request(f"http://127.0.0.1:{self._port}/v1/chat/completions", data=json.dumps(body).encode("utf-8"),
                                     headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=45) as r:
            out = json.loads(r.read().decode("utf-8", errors="replace"))
        self._last_used = time.monotonic()
        return str(out["choices"][0]["message"].get("content") or "")

    def _watch_idle(self, proc: subprocess.Popen) -> None:
        while proc.poll() is None:
            time.sleep(5)
            with self._lock:
                if self._proc is proc and time.monotonic() - self._last_used > self.keep_seconds:
                    self._stop_locked()
                    return

    def _stop_locked(self) -> None:
        if self._proc is not None:
            try:
                self._proc.kill()
                self._proc.wait(timeout=5)
            except Exception:
                pass
            self._proc = None

    def close(self) -> None:
        with self._lock:
            self._stop_locked()


def blow_up(image: Any, times: float = 3.0, longest: int = 1040) -> bytes:
    """缩略图放大几倍再看，小字才认得出来；本来就大的不动。"""
    from PIL import Image

    im = image.convert("RGB")
    scale = min(times, longest / max(im.size))
    if scale > 1.05:
        im = im.resize((int(im.width * scale), int(im.height * scale)), getattr(Image, "Resampling", Image).LANCZOS)
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def picture_key(image: Any) -> str:
    """同一张图的指纹：挪个位置、重画一遍都不变。"""
    im = image.convert("L").resize((9, 8))
    px = im.tobytes()
    bits = "".join("1" if px[r * 9 + c] > px[r * 9 + c + 1] else "0" for r in range(8) for c in range(8))
    w, h = image.size
    return f"{int(bits, 2):016x}-{round(w / 8)}x{round(h / 8)}"


def _install() -> int:
    """下载运行程序和模型（约 3.5 GB），核对大小。有代理就用环境变量 HTTPS_PROXY。"""
    import zipfile

    HOME.mkdir(parents=True, exist_ok=True)

    def fetch(urls: Tuple[str, ...], dest: Path, size: int) -> None:
        if dest.exists() and (not size or dest.stat().st_size == size):
            print("已经有了", dest.name)
            return
        for url in urls:
            try:
                print("下载", dest.name)
                subprocess.run(["curl", "-sS", "-L", "--ssl-no-revoke", "-C", "-", "--retry", "5", url, "-o", str(dest)], check=True)
                if not size or dest.stat().st_size == size:
                    return
            except Exception as exc:
                print("这个源不行，换一个", type(exc).__name__)
        raise SystemExit(f"{dest.name} 没下载完整，再跑一次会接着下")

    for name, files, size in DOWNLOADS:
        fetch(tuple(base + files[0] for base in (_MS, _HF)), HOME / name, size)
    if not (HOME / "llama" / "llama-server.exe").exists():
        pack = HOME / "llama.zip"
        fetch((RUNTIME,), pack, 0)
        with zipfile.ZipFile(pack) as z:
            z.extractall(HOME / "llama")
        pack.unlink()
    print("装好了，看图不用联网。位置：", HOME)
    return 0


if __name__ == "__main__":
    if "--install" in sys.argv:
        raise SystemExit(_install())
    print("看图模型：", "已装好" if PictureReader().ready() else "没装，运行 python server/picture_reader.py --install")
