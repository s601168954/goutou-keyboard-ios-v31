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

$tokenDir = Join-Path $env:USERPROFILE ".goutou_brain"
$tokenFile = Join-Path $tokenDir "brain_token.txt"

if ($Token -ne "") {
    $env:GOUTOU_BRAIN_TOKEN = $Token
} elseif (-not $env:GOUTOU_BRAIN_TOKEN) {
    if (Test-Path $tokenFile) {
        $saved = (Get-Content -Path $tokenFile -Raw -Encoding UTF8).Trim()
        if ($saved.Length -ge 12) {
            $env:GOUTOU_BRAIN_TOKEN = $saved
            Write-Host "[SECURITY] 已加载本机永久连接密码（电脑重启也不用重新填手机）：" -ForegroundColor Cyan
            Write-Host "           $env:GOUTOU_BRAIN_TOKEN" -ForegroundColor Yellow
        }
    }
    if (-not $env:GOUTOU_BRAIN_TOKEN) {
        # 首次启动自动生成强随机永久连接密码并保存在本地 ~/.goutou_brain/brain_token.txt（不入 Git）
        if (-not (Test-Path $tokenDir)) { New-Item -ItemType Directory -Path $tokenDir -Force | Out-Null }
        $bytes = New-Object byte[] 18
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $env:GOUTOU_BRAIN_TOKEN = [Convert]::ToBase64String($bytes).Replace('+','-').Replace('/','_').TrimEnd('=')
        [System.IO.File]::WriteAllText($tokenFile, $env:GOUTOU_BRAIN_TOKEN, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "[SECURITY] 已生成并保存永久连接密码（请在手机端 狗头军师 -> AI接口 -> 私有大脑 粘贴，以后电脑重启也不用改）：" -ForegroundColor Cyan
        Write-Host "           $env:GOUTOU_BRAIN_TOKEN" -ForegroundColor Yellow
    }
}

# 1. 检测 PC 微信（微信 3.9 自动走极速 UIA，微信 4.2+ 自动切换 Windows 原生离线直读，无需任何特殊重启！）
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
            Write-Host "已检测到运行中的 PC 微信（无需重启，桌面 1 按需直读已就绪）" -ForegroundColor Green
        } else {
            Write-Host "正在启动 PC 微信：$wechatExe" -ForegroundColor Green
            $env:QT_ACCESSIBILITY = "1"
            Start-Process -FilePath "explorer.exe" -ArgumentList "`"$wechatExe`""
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
