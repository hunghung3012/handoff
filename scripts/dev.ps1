# Mở 3 cửa sổ backend + Flutter web. ./scripts/dev.ps1
#   -NoApp       không chạy Flutter
#   -WebPort N   Flutter chạy dạng web-server ở cổng cố định (mở bằng trình duyệt bất kỳ), mặc định 5173
#   -Chrome      Flutter tự mở Chrome (cổng ngẫu nhiên, có hot reload)
param([switch]$NoApp, [int]$WebPort = 5173, [switch]$Chrome)
$root = Split-Path -Parent $PSScriptRoot
# Postgres (STORAGE_MODE=postgres): bật nếu chưa chạy.
try { & "$PSScriptRoot/db.ps1" start } catch { Write-Warning "Không bật được PostgreSQL: $_ (STORAGE_MODE=postgres sẽ lỗi)" }
$shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) { 'pwsh' } else { 'powershell' }

function Open($title, $dir, $cmd) {
  Start-Process $shell -ArgumentList '-NoExit', '-Command', "`$host.UI.RawUI.WindowTitle='$title'; Set-Location '$dir'; $cmd"
}
Open 'estimator :8001' "$root/services/estimator" 'uv run uvicorn estimator.main:app --reload --port 8001'
Open 'vision :8002'    "$root/services/vision"    'uv run uvicorn vision.main:app --reload --port 8002'
Open 'gateway :8080'   "$root/services/gateway"   'pnpm dev'
# Token Mapbox công khai cho ảnh nền bản đồ (ADR-0008), đọc từ biến môi trường nếu có.
$defines = if ($env:MAPBOX_PUBLIC_TOKEN) { " --dart-define MAPBOX_PUBLIC_TOKEN=$($env:MAPBOX_PUBLIC_TOKEN)" } else { '' }
if (-not $NoApp) {
  if ($Chrome) { Open 'flutter web' "$root/apps/mobile" "flutter run -d chrome$defines" }
  else { Open "flutter web :$WebPort" "$root/apps/mobile" "flutter run -d web-server --web-port $WebPort --web-hostname localhost$defines" }
}
Write-Host 'Kiểm tra: http://localhost:8080/health'
if (-not $NoApp -and -not $Chrome) { Write-Host "App: http://localhost:$WebPort (Flutter biên dịch lần đầu ~1 phút)" }
