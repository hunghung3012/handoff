# PostgreSQL cục bộ (bản zip, không phải dịch vụ Windows). ./scripts/db.ps1 start | stop | status
# Đường dẫn đổi được bằng biến môi trường PG_HOME / PG_DATA. Xem docs/setup/local-environment.md
param([ValidateSet('start', 'stop', 'status')][string]$Action = 'status')
$pgHome = if ($env:PG_HOME) { $env:PG_HOME } else { 'D:\GraduationProject\DATN\tools\pgsql' }
$pgData = if ($env:PG_DATA) { $env:PG_DATA } else { 'D:\GraduationProject\DATN\tools\pgdata' }
$pgCtl = Join-Path $pgHome 'bin\pg_ctl.exe'
if (-not (Test-Path $pgCtl)) { throw "Không thấy $pgCtl. Cài theo docs/setup/local-environment.md" }
$listening = [bool](Get-NetTCPConnection -LocalPort 5432 -State Listen -ErrorAction SilentlyContinue)
switch ($Action) {
  'status' { if ($listening) { 'PostgreSQL đang chạy (5432)' } else { 'PostgreSQL chưa chạy' } }
  'start' {
    if ($listening) { 'PostgreSQL đã chạy'; return }
    # Start-Process: pg_ctl không giữ cửa sổ/ống output của terminal hiện tại.
    Start-Process $pgCtl -ArgumentList 'start', '-D', "`"$pgData`"", '-l', "`"$pgData\postgresql.log`"" -WindowStyle Hidden
    for ($i = 0; $i -lt 20; $i++) {
      Start-Sleep 1
      if (Get-NetTCPConnection -LocalPort 5432 -State Listen -ErrorAction SilentlyContinue) { 'PostgreSQL đã bật'; return }
    }
    throw "PostgreSQL không bật được, xem $pgData\postgresql.log"
  }
  'stop' { & $pgCtl stop -D $pgData -m fast }
}