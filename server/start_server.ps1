param(
    [string]$BindHost = "0.0.0.0",
    [int]$Port = 8765,
    [string]$Token = ""
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$serverPy = Join-Path $scriptDir "goutou_brain_server.py"

if ($Token -ne "") {
    $env:GOUTOU_BRAIN_TOKEN = $Token
}

Write-Host "Starting Goutou OS Ultra Brain Server v5.0.7 (zero pip dependencies)..." -ForegroundColor Yellow
Write-Host "PC Web War-Room Console: http://127.0.0.1:$Port/" -ForegroundColor Green
python $serverPy --host $BindHost --port $Port
