"""Goutou OS Ultra (v5.0.10) · Read-Only Windows UIA WeChat Companion (Zero Screenshots, Zero Injection).

Pure Python 3.9+ stdlib + built-in Windows PowerShell/.NET UIAutomationClient (zero pip installs):
- 100% read-only UI Automation (official Windows accessibility interface — never patches WeChat, never hooks memory, zero ban risk!)
- Dual-architecture support:
    * WeChat 4.x (`Weixin.exe` / `Qt51514QWindowIcon`) — including popped-out standalone chat windows
    * WeChat 3.9 (`WeChat.exe` / `WeChatMainWndForPC`)
- Reads BOTH:
    1. Left Session List (`会话`) -> tracks ALL contacts' latest message & unread badge WITHOUT clicking (never clears phone unread red dots!)
    2. Open Chat Window(s) (`消息`) -> extracts full multi-turn `me` / `other` bubbles using left/right horizontal geometry
- Self-diagnosing status: `ok`, `wechat_not_running`, `wechat_minimized_to_tray`, `uia_tree_hidden_need_accessibility_launch`
- Optional `--keep-bottom` gently keeps WeChat at HWND_BOTTOM so it never blocks work windows
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import threading
import time
import urllib.request
from typing import Any, Callable, Dict, List, Optional, Tuple


# MARK: - Pure Cross-Platform Parsers (100% unit-testable on macOS / Linux / Windows)

_TIME_TOKEN_RE = re.compile(
    r"^(?:\d{1,2}:\d{2}|昨天(?:\s*\d{1,2}:\d{2})?|星期[一二三四五六日天]|周[一二三四五六日天]|\d{2,4}/\d{1,2}/\d{1,2}|刚刚)$"
)
_UNREAD_RE = re.compile(r"(\d+)\s*条未读|未读\s*(\d+)")
_ME_PREFIXES = ("你:", "你：", "我:", "我：", "[我]", "You:")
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
    }
)


def parse_session_item_text(raw_name: str, child_texts: Optional[List[str]] = None) -> Optional[Dict[str, Any]]:
    """Parse a WeChat 3.9 / 4.x left-session-list ListItem into structured contact metadata.

    Handles both multi-line joined Name attributes (`"林夏\\n15:30\\n今晚吃啥\\n2条未读"`)
    and split child Text elements (`["林夏", "15:30", "今晚吃啥"]`).
    """
    parts: List[str] = []
    if child_texts:
        for t in child_texts:
            s = str(t or "").strip()
            if s:
                parts.append(s)
    if not parts and raw_name:
        for line in re.split(r"[\r\n]+", str(raw_name)):
            s = line.strip()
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
            # Standalone numeric badge pill in Qt session row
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

    contact_name = re.sub(r"\s*\(\d+\)\s*$", "", filtered[0]).strip()
    if not contact_name or contact_name in _SYSTEM_NOISE_NAMES:
        return None

    preview = " ".join(filtered[1:]).strip() if len(filtered) > 1 else ""
    latest_role = "other"
    for prefix in _ME_PREFIXES:
        if preview.startswith(prefix):
            latest_role = "me"
            preview = preview[len(prefix) :].strip()
            break

    # Strip "[草稿]" prefix without treating unsent draft as incoming other message
    if preview.startswith("[草稿]") or preview.startswith("草稿:"):
        return None

    return {
        "contact_name": contact_name[:40],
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
) -> str:
    """Classify a chat bubble as `me` or `other` from horizontal layout geometry or explicit hint."""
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
    s = str(text or "").strip()
    if not s:
        return True
    if _TIME_TOKEN_RE.match(s):
        return True
    if re.match(r"^(?:查看更多消息|以下为新消息|你撤回了一条消息|对方撤回了一条消息|已添加.+现在可以开始聊天了)$", s):
        return True
    return False


# MARK: - Windows Built-in Read-Only UIA Snapshot Probe (Zero pip dependencies)

_PS_UIA_SNAPSHOT_SCRIPT = r'''
$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Generic;
public class GoutouWinHelper {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
    public static List<long[]> FindWindowsForPids(HashSet<uint> pids) {
        var res = new List<long[]>();
        EnumWindows((h, l) => {
            uint p; GetWindowThreadProcessId(h, out p);
            if (pids.Contains(p) && IsWindowVisible(h)) {
                var sb = new StringBuilder(128);
                GetClassName(h, sb, sb.Capacity);
                string cls = sb.ToString();
                if (cls.Contains("Qt515") || cls.Contains("WeChatMainWndForPC") || cls.Contains("ChatWnd")) {
                    res.Add(new long[] { h.ToInt64(), IsIconic(h) ? 1 : 0 });
                }
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }
}
"@

$procs = @()
$procs += Get-Process -Name "Weixin" -ErrorAction SilentlyContinue
$procs += Get-Process -Name "WeChat" -ErrorAction SilentlyContinue
if ($procs.Count -eq 0) {
    @{ status = "wechat_not_running"; detail = "未检测到运行中的 PC 微信进程（Weixin.exe / WeChat.exe）"; wechat_version = ""; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress
    exit 0
}

$ver = ""
foreach ($p in $procs) {
    if ($p.Path) {
        try { $ver = (Get-Item $p.Path).VersionInfo.FileVersion; break } catch {}
    }
}

$pidSet = New-Object 'System.Collections.Generic.HashSet[uint32]'
foreach ($p in $procs) { [void]$pidSet.Add([uint32]$p.Id) }
$wins = [GoutouWinHelper]::FindWindowsForPids($pidSet)
if ($wins.Count -eq 0) {
    @{ status = "wechat_minimized_to_tray"; detail = "PC 微信已缩进托盘，请点托盘图标在桌面 1 展开主窗口（被其他窗口盖住也能正常直读）"; wechat_version = $ver; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress
    exit 0
}

$fgHwnd = [GoutouWinHelper]::GetForegroundWindow().ToInt64()
$allMinimized = $true
$sessionsOut = @()
$openChatsOut = @()
$sawRichTree = $false

$listCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::List)
$itemCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem)
$textCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)

foreach ($w in $wins) {
    $hwndVal = $w[0]
    $isMin = ($w[1] -eq 1)
    if ($isMin) { continue }
    $allMinimized = $false
    $hPtr = [IntPtr]$hwndVal
    if ($KeepBottom -eq 1 -and $hwndVal -ne $fgHwnd) {
        [void][GoutouWinHelper]::SetWindowPos($hPtr, [IntPtr]1, 0, 0, 0, 0, 0x0013)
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
        # Infer chat title from top text/button above message list or window name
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
                $bubbles += @{
                    text = $bText
                    x = [double]$bRect.X
                    w = [double]$bRect.Width
                }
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

if ($allMinimized) {
    @{ status = "wechat_minimized_to_tray"; detail = "PC 微信已最小化到任务栏，请在桌面 1 恢复展开态（不用置顶，被其他窗口挡住也能正常读取）"; wechat_version = $ver; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress
    exit 0
}
if (-not $sawRichTree) {
    @{ status = "uia_tree_hidden_need_accessibility_launch"; detail = "微信 $ver 处于非无障碍模式，请使用 start_wechat_uia.ps1 一键以无障碍模式启动微信即可开启零截屏直读"; wechat_version = $ver; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress
    exit 0
}

@{
    status = "ok"
    detail = "PC 微信 UIA 纯文字无感监听中（$($sessionsOut.Count) 个会话 / $($openChatsOut.Count) 个窗口）"
    wechat_version = $ver
    sessions = @($sessionsOut)
    open_chats = @($openChatsOut)
} | ConvertTo-Json -Depth 6 -Compress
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


def probe_windows_wechat_uia(keep_bottom: bool = False, timeout: float = 8.0) -> Dict[str, Any]:
    """Capture a single read-only UIA snapshot of PC WeChat on Windows (returns parsed LiveInbox ingest payload)."""
    if os.name != "nt":
        return {
            "companion_status": {
                "running": False,
                "state": "unsupported_os",
                "detail": "WeChat UIA companion requires Windows",
                "wechat_version": "",
            },
            "sessions": [],
            "open_chats": [],
        }

    try:
        full_script = f"$KeepBottom = {1 if keep_bottom else 0}\n" + _PS_UIA_SNAPSHOT_SCRIPT
        encoded = base64.b64encode(full_script.encode("utf-16le")).decode("ascii")
        proc = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", encoded],
            capture_output=True,
            timeout=timeout,
            check=False,
        )
        raw = proc.stdout.decode("utf-8", errors="replace").strip()
        data = _extract_json_object_line(raw)
        if data is None:
            err_text = proc.stderr.decode("utf-8", errors="replace").strip()
            if not err_text:
                err_text = proc.stderr.decode("mbcs", errors="replace").strip()
            return {
                "companion_status": {
                    "running": True,
                    "state": "probe_empty",
                    "detail": err_text[:180] or "UIA 探测未返回数据",
                    "wechat_version": "",
                },
                "sessions": [],
                "open_chats": [],
            }
    except Exception as exc:
        return {
            "companion_status": {
                "running": True,
                "state": "probe_error",
                "detail": f"UIA 探测异常: {exc}",
                "wechat_version": "",
            },
            "sessions": [],
            "open_chats": [],
        }

    return convert_raw_uia_probe(data)


def convert_raw_uia_probe(data: Dict[str, Any]) -> Dict[str, Any]:
    """Convert raw UIA JSON output into normalized `LiveInboxManager.ingest_snapshot` payload."""
    status = str(data.get("status", "idle"))
    detail = str(data.get("detail", ""))
    ver = str(data.get("wechat_version", ""))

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
        title = str(raw_oc.get("title", "")).strip()
        if not title and parsed_sessions:
            title = parsed_sessions[0]["contact_name"]
        if not title:
            continue
        pane_x = float(raw_oc.get("pane_x", 0.0) or 0.0)
        pane_w = float(raw_oc.get("pane_w", 0.0) or 0.0)
        messages: List[Dict[str, str]] = []
        for b in raw_oc.get("bubbles") or []:
            if not isinstance(b, dict):
                continue
            txt = str(b.get("text", "")).strip()
            if is_chat_timestamp_or_noise(txt):
                continue
            role = classify_bubble_role(
                bubble_x=float(b.get("x", 0.0) or 0.0),
                bubble_width=float(b.get("w", 0.0) or 0.0),
                pane_x=pane_x,
                pane_width=pane_w,
            )
            messages.append({"role": role, "text": txt[:400]})
        if messages:
            parsed_open_chats.append(
                {
                    "contact_name": title,
                    "is_foreground": bool(raw_oc.get("is_foreground", True)),
                    "messages": messages,
                }
            )

    return {
        "companion_status": {
            "running": True,
            "state": status,
            "detail": detail,
            "wechat_version": ver,
        },
        "sessions": parsed_sessions,
        "open_chats": parsed_open_chats,
    }


class WeChatCompanionLoop:
    """Background polling loop feeding UIA snapshots directly into `LiveInboxManager` (in-process or HTTP)."""

    def __init__(
        self,
        ingest_fn: Callable[[Dict[str, Any]], Dict[str, Any]],
        interval_seconds: float = 1.8,
        keep_bottom: bool = False,
    ) -> None:
        self.ingest_fn = ingest_fn
        self.interval_seconds = max(0.8, float(interval_seconds))
        self.keep_bottom = keep_bottom
        self._stop_ev = threading.Event()
        self._thread: Optional[threading.Thread] = None

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop_ev.clear()
        self._thread = threading.Thread(target=self._run, name="goutou-wechat-companion", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop_ev.set()
        if self._thread and self._thread.is_alive():
            self._thread.join(timeout=2.0)

    def _run(self) -> None:
        while not self._stop_ev.is_set():
            try:
                snap = probe_windows_wechat_uia(keep_bottom=self.keep_bottom)
                self.ingest_fn(snap)
            except Exception:
                pass
            self._stop_ev.wait(self.interval_seconds)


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
    parser = argparse.ArgumentParser(description="Goutou OS Ultra PC WeChat Zero-Screenshot UIA Companion (v5.0.10)")
    parser.add_argument("--server", default=os.environ.get("GOUTOU_BRAIN_URL", "http://127.0.0.1:8765"))
    parser.add_argument("--token", default=os.environ.get("GOUTOU_BRAIN_TOKEN", ""))
    parser.add_argument("--interval", type=float, default=1.8)
    parser.add_argument("--keep-bottom", action="store_true")
    parser.add_argument("--once", action="store_true", help="Run one UIA probe and print status without looping")
    args = parser.parse_args()

    if args.once:
        snap = probe_windows_wechat_uia(keep_bottom=args.keep_bottom)
        print(json.dumps(snap["companion_status"], ensure_ascii=False, indent=2))
        print(f"sessions={len(snap['sessions'])} open_chats={len(snap['open_chats'])}")
        return

    print(f"📡 Goutou WeChat UIA Companion v5.0.10 -> {args.server} (interval={args.interval}s)")
    loop = WeChatCompanionLoop(
        ingest_fn=lambda snap: _post_to_server(args.server, args.token, snap),
        interval_seconds=args.interval,
        keep_bottom=args.keep_bottom,
    )
    loop.start()
    try:
        while True:
            time.sleep(1.0)
    except KeyboardInterrupt:
        loop.stop()


if __name__ == "__main__":
    main()
