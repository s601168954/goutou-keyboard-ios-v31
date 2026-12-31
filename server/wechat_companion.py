"""Goutou OS Ultra (v5.0.10) · Read-Only Windows UIA WeChat Companion (Desktop 1 On-Demand Auto-Wake).

Pure Python 3.9+ stdlib + built-in Windows PowerShell/.NET UIAutomationClient (zero pip installs):
- 100% read-only UI Automation (official Windows accessibility interface — never patches WeChat, never hooks memory, zero ban risk!)
- Dual-architecture support:
    * WeChat 4.x (`Weixin.exe` / `Qt51514QWindowIcon`) — including popped-out standalone chat windows
    * WeChat 3.9 (`WeChat.exe` / `WeChatMainWndForPC`)
- Persistent warm PowerShell UIA worker (loads `UIAutomationClient` & `GoutouWinHelper` ONCE -> ~100ms warm probe!)
- Desktop 1 On-Demand Auto-Wake & Auto-Restore:
    * Normally WeChat can stay minimized to taskbar or hidden in tray (zero clutter on Desktop 1, zero idle polling)
    * The instant iPhone requests `/v1/live/inbox`, silently restores WeChat at Desktop 1 `HWND_BOTTOM` (`SW_SHOWNOACTIVATE`, zero focus steal!), reads UIA in ~0.3s, and automatically folds it back to its original tray/minimized state once idle (or immediately when `--auto-hide-seconds 0`)
    * If WeChat was ALREADY open on Desktop 1 (or if you click into it), it NEVER hides or disturbs your window!
"""

from __future__ import annotations

import argparse
import hashlib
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
from typing import Any, Callable, Dict, List, Optional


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


# MARK: - Persistent Warm Windows UIA Worker (Desktop 1 Silent Auto-Wake & Auto-Restore)

_PS_UIA_WORKER_SCRIPT = r'''
$ErrorActionPreference = "SilentlyContinue"
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type @"
using System;
using System.Runtime.InteropServices;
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
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr hWnd, ref WINDOWPLACEMENT lpwndpl);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    // Returns [hwnd, isVisible(0/1), isMin(0/1), isMain(0/1), normalArea]
    public static List<long[]> FindWeChatWindows(HashSet<uint> pids) {
        var res = new List<long[]>();
        EnumWindows((h, l) => {
            uint p; GetWindowThreadProcessId(h, out p);
            if (!pids.Contains(p)) return true;
            var csb = new StringBuilder(128); GetClassName(h, csb, csb.Capacity);
            string cls = csb.ToString();
            bool isCandidate = cls.Contains("Qt515") || cls.Contains("WeChatMainWndForPC") || cls.Contains("ChatWnd");
            if (!isCandidate) return true;

            bool vis = IsWindowVisible(h);
            bool min = IsIconic(h);
            var wp = new WINDOWPLACEMENT();
            wp.length = Marshal.SizeOf(typeof(WINDOWPLACEMENT));
            GetWindowPlacement(h, ref wp);
            long nw = Math.Max(0, wp.rcNormalPosition.Right - wp.rcNormalPosition.Left);
            long nh = Math.Max(0, wp.rcNormalPosition.Bottom - wp.rcNormalPosition.Top);
            long area = nw * nh;

            var tsb = new StringBuilder(128); GetWindowText(h, tsb, tsb.Capacity);
            string ttl = tsb.ToString().Trim();
            bool isMainTitle = (ttl == "微信" || ttl == "WeChat" || ttl == "Weixin" || cls.Contains("WeChatMainWndForPC"));
            bool isMain = isMainTitle && nw >= 420 && nh >= 360;

            if (vis || isMain) {
                res.Add(new long[] { h.ToInt64(), vis ? 1 : 0, min ? 1 : 0, isMain ? 1 : 0, area });
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }

    public static void WakeBottomNoActivate(long hwndVal) {
        IntPtr h = new IntPtr(hwndVal);
        // SW_SHOWNOACTIVATE (4): restores minimized or hidden window on Desktop 1 without stealing focus
        ShowWindow(h, 4);
        // HWND_BOTTOM (1), SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_SHOWWINDOW (0x0053)
        SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0053);
    }

    public static void SendToBottom(long hwndVal) {
        IntPtr h = new IntPtr(hwndVal);
        if (GetForegroundWindow() == h) return;
        SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0013);
    }

    public static bool RestoreIfNotForeground(long hwndVal, string origin) {
        IntPtr h = new IntPtr(hwndVal);
        if (GetForegroundWindow() == h) return false;
        if (origin == "tray") {
            return ShowWindow(h, 0); // SW_HIDE
        }
        if (origin == "minimized") {
            return ShowWindow(h, 7); // SW_SHOWMINNOACTIVE
        }
        return false;
    }
}
"@

$listCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::List)
$itemCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem)
$textCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)

function Invoke-GoutouProbe([int]$KeepBottom, [int]$AutoWake) {
    $procs = @()
    $procs += Get-Process -Name "Weixin" -ErrorAction SilentlyContinue
    $procs += Get-Process -Name "WeChat" -ErrorAction SilentlyContinue
    if ($procs.Count -eq 0) {
        return (@{ status = "wechat_not_running"; detail = "未检测到运行中的 PC 微信进程（Weixin.exe / WeChat.exe）"; wechat_version = ""; woke_hwnd = 0; woke_origin = ""; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    $ver = ""
    foreach ($p in $procs) {
        if ($p.Path) {
            try { $ver = (Get-Item $p.Path).VersionInfo.FileVersion; break } catch {}
        }
    }

    $pidSet = New-Object 'System.Collections.Generic.HashSet[uint32]'
    foreach ($p in $procs) { [void]$pidSet.Add([uint32]$p.Id) }
    $wins = [GoutouWinHelper]::FindWeChatWindows($pidSet)
    if ($wins.Count -eq 0) {
        return (@{ status = "wechat_minimized_to_tray"; detail = "PC 微信已缩进托盘，请点托盘图标在桌面 1 展开主窗口（被其他窗口盖住也能正常直读）"; wechat_version = $ver; woke_hwnd = 0; woke_origin = ""; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress)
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
            $wins = [GoutouWinHelper]::FindWeChatWindows($pidSet)
        }
    }

    $fgHwnd = [GoutouWinHelper]::GetForegroundWindow().ToInt64()
    $allInactive = $true
    $sessionsOut = @()
    $openChatsOut = @()
    $sawRichTree = $false

    foreach ($w in $wins) {
        $hwndVal = [long]$w[0]
        $isVis = ($w[1] -eq 1)
        $isMin = ($w[2] -eq 1)
        if (-not $isVis -or $isMin) { continue }
        $allInactive = $false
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
        return (@{ status = "wechat_minimized_to_tray"; detail = "PC 微信已最小化或缩进托盘（开启按需唤醒后，手机一呼即自动在桌面 1 底层展开直读）"; wechat_version = $ver; woke_hwnd = $wokeHwnd; woke_origin = $wokeOrigin; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress)
    }
    if (-not $sawRichTree) {
        return (@{ status = "uia_tree_hidden_need_accessibility_launch"; detail = "微信 $ver 处于非无障碍模式，请先退出微信再用 start_wechat_uia.ps1 一键启动即可开启零截屏直读"; wechat_version = $ver; woke_hwnd = $wokeHwnd; woke_origin = $wokeOrigin; sessions = @(); open_chats = @() } | ConvertTo-Json -Depth 6 -Compress)
    }

    return (@{
        status = "ok"
        detail = "PC 微信桌面 1 无感直读在线（$($sessionsOut.Count) 个会话 / $($openChatsOut.Count) 个窗口）"
        wechat_version = $ver
        woke_hwnd = $wokeHwnd
        woke_origin = $wokeOrigin
        sessions = @($sessionsOut)
        open_chats = @($openChatsOut)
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
        Write-Output (Invoke-GoutouProbe -KeepBottom $kb -AutoWake $aw)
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
    """Warm PowerShell UIA subprocess: compiles Win32/UIA helper ONCE -> ~100ms per probe."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._proc: Optional[subprocess.Popen[bytes]] = None
        script_hash = hashlib.sha256(_PS_UIA_WORKER_SCRIPT.encode("utf-8")).hexdigest()[:12]
        self._script_path = Path(tempfile.gettempdir()) / f"goutou_uia_worker_{script_hash}.ps1"

    def _ensure_script_file_locked(self) -> Path:
        if not self._script_path.exists():
            # UTF-8 BOM guarantees Windows PowerShell 5.1 reads Chinese strings cleanly on CP936/GBK locales
            self._script_path.write_text(_PS_UIA_WORKER_SCRIPT, encoding="utf-8-sig")
        return self._script_path

    def _ensure_started_locked(self, timeout: float = 8.0) -> None:
        if self._proc is not None and self._proc.poll() is None:
            return
        self._kill_locked()
        script_file = self._ensure_script_file_locked()
        self._proc = subprocess.Popen(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script_file)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        # Wait for {"ready":true}
        ready_line = self._readline_with_timeout_locked(timeout=timeout)
        if not ready_line or '"ready":true' not in ready_line:
            self._kill_locked()
            raise RuntimeError("Windows UIA worker failed to initialize")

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
            raise TimeoutError(f"UIA worker timed out after {timeout:.1f}s")
        return result[0] if result else ""

    def _send_cmd(self, cmd: str, timeout: float = 6.0) -> Optional[Dict[str, Any]]:
        with self._lock:
            self._ensure_started_locked(timeout=max(timeout, 8.0))
            assert self._proc is not None and self._proc.stdin is not None
            self._proc.stdin.write((cmd + "\n").encode("utf-8"))
            self._proc.stdin.flush()
            line = self._readline_with_timeout_locked(timeout=timeout)
            return _extract_json_object_line(line)

    def probe(self, keep_bottom: bool = False, auto_wake: bool = False, timeout: float = 6.0) -> Dict[str, Any]:
        data = self._send_cmd(f"PROBE {1 if keep_bottom else 0} {1 if auto_wake else 0}", timeout=timeout)
        if data is None:
            return {
                "status": "probe_empty",
                "detail": "UIA 探测未返回数据",
                "wechat_version": "",
                "woke_hwnd": 0,
                "woke_origin": "",
                "sessions": [],
                "open_chats": [],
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


def probe_windows_wechat_uia(
    keep_bottom: bool = False,
    auto_wake: bool = False,
    timeout: float = 8.0,
) -> Dict[str, Any]:
    """Capture a single read-only UIA snapshot of PC WeChat on Windows (with optional silent Desktop-1 auto-wake)."""
    if os.name != "nt":
        return {
            "companion_status": {
                "running": False,
                "state": "unsupported_os",
                "detail": "WeChat UIA companion requires Windows",
                "wechat_version": "",
            },
            "woke_hwnd": 0,
            "woke_origin": "",
            "sessions": [],
            "open_chats": [],
        }

    try:
        data = _get_worker().probe(keep_bottom=keep_bottom, auto_wake=auto_wake, timeout=timeout)
    except Exception as exc:
        return {
            "companion_status": {
                "running": True,
                "state": "probe_error",
                "detail": f"UIA 探测异常: {exc}",
                "wechat_version": "",
            },
            "woke_hwnd": 0,
            "woke_origin": "",
            "sessions": [],
            "open_chats": [],
        }

    return convert_raw_uia_probe(data)


def convert_raw_uia_probe(data: Dict[str, Any]) -> Dict[str, Any]:
    """Convert raw UIA JSON output into normalized `LiveInboxManager.ingest_snapshot` payload."""
    status = str(data.get("status", "idle"))
    detail = str(data.get("detail", ""))
    ver = str(data.get("wechat_version", ""))
    woke_hwnd = int(data.get("woke_hwnd") or 0)
    woke_origin = str(data.get("woke_origin") or "")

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
        "woke_hwnd": woke_hwnd,
        "woke_origin": woke_origin,
        "sessions": parsed_sessions,
        "open_chats": parsed_open_chats,
    }


class WeChatCompanionLoop:
    """Desktop-1 On-Demand (or Always-On) UIA companion feeding snapshots into `LiveInboxManager`.

    When `on_demand=True` (default):
    - Idle: zero polling, WeChat stays cleanly minimized or in system tray on Desktop 1.
    - On iPhone request (`/v1/live/inbox`): silently wakes WeChat at Desktop 1 `HWND_BOTTOM` (zero focus steal),
      reads UIA in ~0.3s, updates `LiveInboxManager` before the HTTP response returns, and keeps syncing during
      the active chat burst.
    - Auto-Restore: after `auto_hide_seconds` of iPhone inactivity (`0` = immediately after each read, `< 0` = keep
      open at Desktop 1 bottom), automatically folds ONLY auto-woken windows right back to tray/minimized!
    """

    def __init__(
        self,
        ingest_fn: Callable[[Dict[str, Any]], Dict[str, Any]],
        interval_seconds: float = 1.8,
        keep_bottom: bool = True,
        on_demand: bool = True,
        auto_hide_seconds: float = 30.0,
        probe_fn: Optional[Callable[..., Dict[str, Any]]] = None,
        restore_fn: Optional[Callable[[int, str], bool]] = None,
    ) -> None:
        self.ingest_fn = ingest_fn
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

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop_ev.clear()
        self._thread = threading.Thread(target=self._run, name="goutou-wechat-companion", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop_ev.set()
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
        """Synchronously wake (if hidden/minimized) and capture a fresh UIA snapshot for an incoming iPhone request."""
        now = time.time()
        self._last_demand_ts = now
        if not force and (now - self._last_probe_ts) < min_interval:
            return None

        with self._probe_lock:
            now2 = time.time()
            if not force and (now2 - self._last_probe_ts) < min_interval:
                return None
            t0 = time.monotonic()
            snap = self._probe_fn(keep_bottom=self.keep_bottom, auto_wake=True)
            self._last_probe_ms = int((time.monotonic() - t0) * 1000)
            self._last_probe_ts = time.time()

            woke_hw = int(snap.get("woke_hwnd") or 0)
            woke_org = str(snap.get("woke_origin") or "")
            if woke_hw and woke_org in ("tray", "minimized"):
                self._woke_hwnd = woke_hw
                self._woke_origin = woke_org

            try:
                self.ingest_fn(snap)
            except Exception:
                pass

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
                        snap = self._probe_fn(keep_bottom=self.keep_bottom, auto_wake=False)
                        self._last_probe_ms = int((time.monotonic() - t0) * 1000)
                        self._last_probe_ts = time.time()
                        self.ingest_fn(snap)
                    self._stop_ev.wait(self.interval_seconds)
                    continue

                # On-demand mode: stay completely quiet when idle; poll gently only during active chat burst
                now = time.time()
                idle = now - self._last_demand_ts if self._last_demand_ts > 0 else 1e9
                if self.auto_hide_seconds > 0 and idle < self.auto_hide_seconds:
                    if (now - self._last_probe_ts) >= self.interval_seconds:
                        with self._probe_lock:
                            t0 = time.monotonic()
                            snap = self._probe_fn(keep_bottom=self.keep_bottom, auto_wake=False)
                            self._last_probe_ms = int((time.monotonic() - t0) * 1000)
                            self._last_probe_ts = time.time()
                            self.ingest_fn(snap)
                elif self.auto_hide_seconds >= 0 and self._woke_hwnd and idle >= self.auto_hide_seconds:
                    self._restore_woken_if_any()
            except Exception:
                pass
            self._stop_ev.wait(min(self.interval_seconds, 0.8))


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
    parser.add_argument("--auto-wake", action="store_true", help="Silently restore minimized/tray WeChat at Desktop 1 bottom during --once")
    parser.add_argument("--once", action="store_true", help="Run one UIA probe and print status without looping")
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

    print(f"📡 Goutou WeChat UIA Companion v5.0.10 -> {args.server} (interval={args.interval}s)")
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
