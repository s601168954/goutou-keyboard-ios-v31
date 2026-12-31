param(
    [int]$Port = 8765,
    [string]$Token = "",
    [string]$BindHost = "127.0.0.1",
    [double]$AutoHideSeconds = 30,
    [switch]$AlwaysPoll,
    [switch]$KeepBottom,
    [switch]$SkipWeChatRestart
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$serverPy = Join-Path $scriptDir "goutou_brain_server.py"

if ($Token -ne "") {
    $env:GOUTOU_BRAIN_TOKEN = $Token
} elseif (-not $env:GOUTOU_BRAIN_TOKEN) {
    # 为樱花内网穿透公网入口自动生成强随机 Bearer Token（可自行通过 -Token 固定）
    $bytes = New-Object byte[] 18
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $env:GOUTOU_BRAIN_TOKEN = [Convert]::ToBase64String($bytes).Replace('+','-').Replace('/','_').TrimEnd('=')
    Write-Host "[SECURITY] 已自动生成私有大脑 Bearer Token（请在手机端 狗头军师 -> AI接口 -> 私有大脑 粘贴）：" -ForegroundColor Cyan
    Write-Host "           $env:GOUTOU_BRAIN_TOKEN" -ForegroundColor Yellow
}

# 1. 官方 Windows 无障碍标志唤醒微信 4.x Qt UIA 树（零注入、零改文件、零封号风险）
if (-not $SkipWeChatRestart) {
    $weixinCandidates = @(
        "C:\Program Files\Tencent\Weixin\Weixin.exe",
        "C:\Program Files (x86)\Tencent\WeChat\WeChat.exe",
        "C:\Program Files\Tencent\WeChat\WeChat.exe"
    )
    $wechatExe = $weixinCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($wechatExe) {
        $existing = Get-Process -Name "Weixin","WeChat" -ErrorAction SilentlyContinue
        if ($existing) {
            Write-Host "提示：检测到微信已在运行。若需激活微信 4.x 原生 UIA 控件树，请先右键托盘退出微信再重新运行本脚本，或加 -SkipWeChatRestart 直接启动大脑。" -ForegroundColor Yellow
        } else {
            Write-Host "正在以官方 Qt 无障碍模式在桌面 1 启动 PC 微信：$wechatExe" -ForegroundColor Green
            $env:QT_ACCESSIBILITY = "1"
            Add-Type @"
using System;
using System.Runtime.InteropServices;
public class GoutouA11yWake {
    [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);
}
"@
            [void][GoutouA11yWake]::SystemParametersInfo(0x0047, 1, [IntPtr]::Zero, 0x0002)
            Start-Process -FilePath $wechatExe
            Start-Sleep -Seconds 3
            # 微信启动初始化 UIA 桥接后立即恢复全局系统参数，不干扰其他程序
            [void][GoutouA11yWake]::SystemParametersInfo(0x0047, 0, [IntPtr]::Zero, 0x0002)
        }
    }
}

Write-Host ""
Write-Host "=== Goutou OS Ultra v5.0.10 · PC 微信桌面 1 按需无感伴侣 + 私有大脑 ===" -ForegroundColor Green
Write-Host "1. 本机监听地址  : http://$BindHost`:$Port" -ForegroundColor White
Write-Host "2. 樱花内网穿透  : 请将本机 $BindHost`:$Port 映射到国内同省/邻省 HTTPS 隧道" -ForegroundColor White
Write-Host "3. 手机端填写    : AI 接口 -> 进阶 -> 私有大脑地址填樱花 https://... 域名，Token 填上方密钥" -ForegroundColor White
if ($AlwaysPoll) {
    Write-Host "4. 运行模式      : 常驻轮询模式（桌面 1 展开即可）" -ForegroundColor Cyan
} elseif ($AutoHideSeconds -eq 0) {
    Write-Host "4. 运行模式      : 桌面 1 瞬时按需唤醒（平时可缩进托盘/最小化；手机一呼底层静默展开 0.3s 读完即刻收回，不抢焦点）" -ForegroundColor Cyan
} elseif ($AutoHideSeconds -lt 0) {
    Write-Host "4. 运行模式      : 桌面 1 按需唤醒常驻（平时可缩进托盘/最小化；手机一呼自动在桌面 1 底层展开垫底）" -ForegroundColor Cyan
} else {
    Write-Host "4. 运行模式      : 桌面 1 智能按需唤醒（平时可缩进托盘/最小化；手机一呼底层静默展开不抢焦点，聊完 $AutoHideSeconds 秒无请求自动收回原状）" -ForegroundColor Cyan
}
Write-Host ""

$pyArgs = @($serverPy, "--host", $BindHost, "--port", "$Port", "--with-wechat-companion", "--keep-bottom", "--auto-hide-seconds", "$AutoHideSeconds")
if ($AlwaysPoll) {
    $pyArgs += "--always-poll"
}
python @pyArgs
