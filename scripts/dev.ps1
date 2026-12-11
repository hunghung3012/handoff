# Mở 3 cửa sổ backend + Flutter web. ./scripts/dev.ps1   (thêm -NoApp để không mở Flutter)
param([switch]$NoApp)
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
if (-not $NoApp) { Open 'flutter web' "$root/apps/mobile" 'flutter run -d chrome' }
Write-Host 'Kiểm tra: http://localhost:8080/health'
