param(
    [string]$BindHost = "127.0.0.1",
    [int]$Port = 8765,
    [string]$Token = "",
    [switch]$WithWeChatCompanion,
    [switch]$KeepBottom
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$serverPy = Join-Path $scriptDir "goutou_brain_server.py"

if ($Token -ne "") {
    $env:GOUTOU_BRAIN_TOKEN = $Token
}

Write-Host "Starting Goutou OS Ultra Brain Server v5.0.10 (zero pip dependencies)..." -ForegroundColor Yellow
Write-Host "PC Web War-Room Console: http://127.0.0.1:$Port/" -ForegroundColor Green
Write-Host "SakuraFrp Tip: map 127.0.0.1:$Port via domestic HTTPS tunnel and pass -Token <secret>" -ForegroundColor Cyan

$pyArgs = @($serverPy, "--host", $BindHost, "--port", "$Port")
if ($WithWeChatCompanion) { $pyArgs += "--with-wechat-companion" }
if ($KeepBottom) { $pyArgs += "--keep-bottom" }
python @pyArgs
