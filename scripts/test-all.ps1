# Chạy toàn bộ test. ./scripts/test-all.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$failed = @()
function Run($name, $dir, [scriptblock]$cmd) {
  Write-Host "== $name ==" -ForegroundColor Cyan
  Push-Location $dir
  # stderr của pnpm/uv (vd. dòng "$ tsc") không phải lỗi khi output bị chuyển hướng; chỉ xét exit code.
  $ErrorActionPreference = 'Continue'
  try { & $cmd; if ($LASTEXITCODE -ne 0) { $script:failed += $name } } catch { $script:failed += $name }
  Pop-Location
}
Run 'estimator' "$root/services/estimator" { uv run pytest -q }
Run 'vision'    "$root/services/vision"    { uv run pytest -q }
Run 'assistant' "$root/services/assistant" { uv run pytest -q }
Run 'ai-bridge' "$root/services/ai-bridge" { uv run pytest -q; if ($LASTEXITCODE -eq 0) { uv run ruff check } }
Run 'gateway'   "$root/services/gateway"   { pnpm typecheck; if ($LASTEXITCODE -eq 0) { pnpm test } }
# Máy có Postgres (STORAGE_MODE=postgres trong .env): chạy lại cả bộ test gateway trên Postgres.
if (Select-String -Path "$root/services/gateway/.env" -Pattern '^STORAGE_MODE=postgres' -Quiet -ErrorAction SilentlyContinue) {
  Run 'gateway (postgres)' "$root/services/gateway" { pnpm test:pg }
}
Run 'mobile'    "$root/apps/mobile"        { flutter analyze; if ($LASTEXITCODE -eq 0) { flutter test } }
if ($failed.Count) { Write-Host "FAIL: $($failed -join ', ')" -ForegroundColor Red; exit 1 }
Write-Host 'Tất cả test xanh.' -ForegroundColor Green
