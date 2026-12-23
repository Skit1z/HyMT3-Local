# Stop only the llama-server started by this project.
$BaseDir = Split-Path -Parent $PSScriptRoot
$PidFile = Join-Path $BaseDir "run\server.pid"
$Expected = Join-Path $BaseDir "bin\llama-server.exe"
if (-not (Test-Path $PidFile)) { Write-Host "not running"; exit 0 }
$pidValue = [int](Get-Content $PidFile)
$proc = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
if (-not $proc) { Remove-Item $PidFile -Force; Write-Host "not running (stale pid)"; exit 0 }
if ($proc.Path -ne $Expected) {
  Write-Host "pid $pidValue does not belong to this project ($($proc.Path)) - refusing to kill"
  exit 1
}
Stop-Process -Id $pidValue -Force
Remove-Item $PidFile -Force
Write-Host "stopped (pid $pidValue)"
