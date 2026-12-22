# Mở 4 cửa sổ backend + Flutter web. ./scripts/dev.ps1
#   -NoApp       không chạy Flutter
#   -WebPort N   Flutter chạy dạng web-server ở cổng cố định (mở bằng trình duyệt bất kỳ), mặc định 5173
#   -Chrome      Flutter tự mở Chrome (cổng ngẫu nhiên, có hot reload)
#   -Auth firebase|dev   Firebase thật (mặc định, docs/setup/firebase.md) hoặc chỉ đăng nhập ảo; firebase vẫn có nút
#                        đăng nhập ảo trừ khi thêm -NoDevLogin. Phiên đăng nhập giữ 10 giờ (SESSION_HOURS / SESSION_MAX_HOURS).
#   -DebugBuild  Flutter chạy bản debug (hot reload, nhưng tải ~27 MB / ~250 file JS, mở trang ~12 s, mọi màn dựng chậm).
#                Mặc định chạy bản release: nhanh, không hot reload (sửa code xong chạy lại script).
#   -Tunnel      mở thêm cửa sổ ngrok (scripts/tunnel.ps1) để SePay gửi webhook chuyển khoản thật, xem docs/setup/sepay-webhook.md
#   -Bridge      C5 [5] mở thêm ai-bridge trên 127.0.0.1:8004. Chọn LLM_PROVIDER=bridge riêng ở assistant.
#   Bản đồ nhỏ trong thẻ địa chỉ (chi tiết dự án, hồ sơ) tắt mặc định; bật: MAP_PREVIEW=true trong .secrets/local.env.
param([switch]$NoApp, [int]$WebPort = 5173, [switch]$Chrome, [ValidateSet('dev', 'firebase')][string]$Auth = 'firebase', [switch]$NoDevLogin, [switch]$DebugBuild, [switch]$Tunnel, [switch]$Bridge)
$root = Split-Path -Parent $PSScriptRoot
# Cấu hình riêng của máy (gitignored): .secrets/local.env dạng KEY=VALUE, ví dụ PG_HOME, MAPBOX_PUBLIC_TOKEN.
# Biến môi trường đã đặt sẵn được ưu tiên hơn file.
$localEnv = Join-Path $root '.secrets/local.env'
if (Test-Path $localEnv) {
  foreach ($line in Get-Content $localEnv -Encoding UTF8) {
    if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$' -and -not [Environment]::GetEnvironmentVariable($Matches[1])) {
      [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
    }
  }
}
# Postgres (STORAGE_MODE=postgres): bật nếu chưa chạy.
try { & "$PSScriptRoot/db.ps1" start } catch { Write-Warning "Không bật được PostgreSQL: $_ (STORAGE_MODE=postgres sẽ lỗi)" }
# Cửa sổ con kế thừa biến môi trường: gateway đọc AUTH_MODE/ALLOW_DEV_LOGIN (ưu tiên hơn .env).
$env:AUTH_MODE = $Auth
# Phiên đăng nhập (giờ): app (SESSION_HOURS) và gateway (SESSION_MAX_HOURS) dùng chung 1 số, mặc định 10.
if ($env:SESSION_HOURS) { $env:SESSION_MAX_HOURS = $env:SESSION_HOURS }
$env:ALLOW_DEV_LOGIN = if ($Auth -eq 'firebase' -and $NoDevLogin) { 'false' } else { 'true' }
$sa = Join-Path $root '.secrets/firebase-admin.json'
if ($Auth -eq 'firebase') {
  if (Test-Path $sa) { $env:GOOGLE_APPLICATION_CREDENTIALS = $sa } else { Write-Warning "Thiếu $sa (service account): gateway không kiểm được ID token" }
}
$shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh' } else { 'powershell' }

function Open($title, $dir, $cmd) {
  Start-Process $shell -ArgumentList '-NoExit', '-Command', "`$host.UI.RawUI.WindowTitle='$title'; Set-Location '$dir'; $cmd"
}
Open 'estimator :8001' "$root/services/estimator" 'uv run uvicorn estimator.main:app --reload --port 8001'
Open 'vision :8002'    "$root/services/vision"    'uv run uvicorn vision.main:app --reload --port 8002'
if ($Bridge) { Open 'ai-bridge :8004' "$root/services/ai-bridge" 'uv run python -m ai_bridge.main' }
Open 'assistant :8003' "$root/services/assistant" 'uv run uvicorn assistant.main:app --reload --port 8003'
Open 'gateway :8080'   "$root/services/gateway"   'pnpm dev'
# G4: đường hầm ngrok cho webhook SePay (NGROK_DOMAIN trong .secrets/local.env).
if ($Tunnel) { Open 'ngrok (webhook SePay)' $root "& '$PSScriptRoot/tunnel.ps1'" }
# Token Mapbox công khai cho ảnh nền bản đồ (ADR-0008), đọc từ biến môi trường nếu có.
$defines = " --dart-define AUTH_MODE=$Auth"
if ($env:MAPBOX_PUBLIC_TOKEN) { $defines += " --dart-define MAPBOX_PUBLIC_TOKEN=$($env:MAPBOX_PUBLIC_TOKEN)" }
if ($env:MAP_PREVIEW -eq 'true') { $defines += ' --dart-define MAP_PREVIEW=true' }
if ($env:SESSION_HOURS) { $defines += " --dart-define SESSION_HOURS=$($env:SESSION_HOURS)" }
if (-not $DebugBuild -and -not $Chrome) { $defines += ' --release' }
if (-not $NoApp) {
  if ($Chrome) { Open 'flutter web' "$root/apps/mobile" "flutter run -d chrome$defines" }
  else { Open "flutter web :$WebPort" "$root/apps/mobile" "flutter run -d web-server --web-port $WebPort --web-hostname localhost$defines" }
}
Write-Host 'Kiểm tra: http://localhost:8080/health'
if (-not $NoApp -and -not $Chrome) { Write-Host "App: http://localhost:$WebPort (Flutter biên dịch ~1-2 phút$(if (-not $DebugBuild) { ', bản release' }))" }
