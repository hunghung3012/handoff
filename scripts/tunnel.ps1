# G4: mở đường hầm ngrok từ internet vào gateway (:8080) để SePay gửi webhook "có tiền vào".
#   ./scripts/tunnel.ps1            (hoặc ./scripts/dev.ps1 -Tunnel để mở cùng backend)
# Cần: ngrok đã cài + đã add-authtoken (1 lần), NGROK_DOMAIN trong .secrets/local.env (tên miền cố định miễn phí của ngrok).
# Hướng dẫn đầy đủ: docs/setup/sepay-webhook.md
$root = Split-Path -Parent $PSScriptRoot
$localEnv = Join-Path $root '.secrets/local.env'
if (-not $env:NGROK_DOMAIN -and (Test-Path $localEnv)) {
  foreach ($line in Get-Content $localEnv -Encoding UTF8) {
    if ($line -match '^\s*NGROK_DOMAIN\s*=\s*(.*?)\s*$') { $env:NGROK_DOMAIN = $Matches[1] }
  }
}
if (-not $env:NGROK_DOMAIN) { throw 'Thiếu NGROK_DOMAIN (vd. ten-gi-do.ngrok-free.dev) trong .secrets/local.env. Xem docs/setup/sepay-webhook.md' }

$ngrok = (Get-Command ngrok -ErrorAction SilentlyContinue).Source
if (-not $ngrok) {
  $ngrok = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Ngrok.Ngrok*\ngrok.exe" -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
}
if (-not $ngrok) { throw 'Chưa cài ngrok: winget install --id Ngrok.Ngrok (xem docs/setup/sepay-webhook.md)' }

Write-Host "Webhook SePay: https://$($env:NGROK_DOMAIN)/v1/webhooks/sepay"
# 127.0.0.1 chứ không phải localhost: gateway nghe IPv4, 'localhost' trên Windows có thể ra ::1 → ngrok báo ERR_NGROK_8012.
& $ngrok http 127.0.0.1:8080 "--url=https://$($env:NGROK_DOMAIN)"
