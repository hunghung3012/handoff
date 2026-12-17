# Cài phụ thuộc cho cả monorepo. Chạy ở thư mục gốc: ./scripts/setup.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

function Need($cmd, $hint) {
  if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "Thiếu '$cmd'. $hint" }
}
Need node   'Cài Node 20+: https://nodejs.org'
Need uv     'Cài uv: powershell -c "irm https://astral.sh/uv/install.ps1 | iex"'
Need flutter 'Cài Flutter 3.41+: https://docs.flutter.dev/get-started/install/windows'
if (-not (Get-Command pnpm -ErrorAction SilentlyContinue)) { corepack enable; corepack prepare pnpm@latest --activate }

foreach ($svc in 'estimator', 'vision', 'assistant') {
  Write-Host "== services/$svc ==" -ForegroundColor Cyan
  Push-Location "$root/services/$svc"
  # vision đo thật (MEASURER=moge) hoặc model tường (WALL_ASSESSOR=vit, B6) cần torch: uv sync --extra ml
  $ml = ($svc -eq 'vision') -and (Test-Path .env) -and (Select-String -Path .env -Pattern '^(MEASURER=moge|WALL_ASSESSOR=vit)' -Quiet)
  if ($ml) { uv sync --extra ml } else { uv sync }
  Pop-Location
}
Write-Host '== services/gateway ==' -ForegroundColor Cyan
Push-Location "$root/services/gateway"; pnpm install; Pop-Location
Write-Host '== apps/mobile ==' -ForegroundColor Cyan
Push-Location "$root/apps/mobile"; flutter pub get; Pop-Location

foreach ($svc in 'gateway', 'estimator', 'vision', 'assistant') {
  $envFile = "$root/services/$svc/.env"
  if (-not (Test-Path $envFile)) { Copy-Item "$root/services/$svc/.env.example" $envFile }
}
Write-Host 'Xong. Chạy ./scripts/dev.ps1 để bật hệ thống.' -ForegroundColor Green
