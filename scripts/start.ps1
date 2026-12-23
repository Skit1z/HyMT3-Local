# Start the local Hy-MT3 translation server on Windows.
$ErrorActionPreference = "Stop"
$BaseDir = Split-Path -Parent $PSScriptRoot
$Config = Get-Content (Join-Path $BaseDir "config\runtime.json") -Raw | ConvertFrom-Json
$RunDir = Join-Path $BaseDir "run"; New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
$LogDir = Join-Path $BaseDir "logs"; New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$PidFile = Join-Path $RunDir "server.pid"
$Exe = Join-Path $BaseDir "bin\llama-server.exe"
$Model = Join-Path $BaseDir $Config.model

if (-not (Test-Path $Exe)) { throw "llama-server.exe not found - run scripts\install.ps1" }
if (-not (Test-Path $Model)) { throw "model not found - run scripts\install.ps1" }

if (Test-Path $PidFile) {
  $old = [int](Get-Content $PidFile)
  if (Get-Process -Id $old -ErrorAction SilentlyContinue) { Write-Host "already running (pid $old)"; exit 0 }
  Remove-Item $PidFile -Force
}

$listener = Get-NetTCPConnection -LocalPort $Config.port -State Listen -ErrorAction SilentlyContinue
if ($listener) { throw "port $($Config.port) already in use by PID $($listener.OwningProcess)" }

$args = @(
  "-m", $Model, "--host", $Config.host, "--port", "$($Config.port)",
  "-ngl", "$($Config.n_gpu_layers)", "-c", "$($Config.ctx_size)",
  "-b", "$($Config.batch_size)", "-ub", "$($Config.ubatch_size)",
  "-np", "$($Config.parallel)", "-t", "$($Config.threads)",
  "-fa", $Config.flash_attn, "-ctk", $Config.cache_type_k, "-ctv", $Config.cache_type_v,
  "--cache-ram", "$($Config.cache_ram_mb)", "--sleep-idle-seconds", "$($Config.sleep_idle_seconds)",
  "--load-mode", $(if ($Config.mmap) { "mmap" } else { "none" })
)
if ($Config.mlock) { $args += "--mlock" }
if ($Config.api_key) { $args += @("--api-key", $Config.api_key) }
if ($Config.extra_args) { $args += $Config.extra_args }

Write-Host "starting llama-server on $($Config.host):$($Config.port) ..."
$log = Join-Path $LogDir "server.log"
$proc = Start-Process -FilePath $Exe -ArgumentList $args -RedirectStandardOutput $log -RedirectStandardError "$log.err" -WindowStyle Hidden -PassThru
$proc.Id | Set-Content $PidFile

for ($i = 0; $i -lt 120; $i++) {
  try {
    Invoke-RestMethod -Uri "http://$($Config.host):$($Config.port)/health" -TimeoutSec 2 | Out-Null
    Write-Host "ready: http://$($Config.host):$($Config.port) (pid $($proc.Id))"
    exit 0
  } catch {
    if ($proc.HasExited) { Remove-Item $PidFile -Force; throw "server exited during startup - see $log" }
    Start-Sleep -Milliseconds 500
  }
}
throw "server did not become ready in 60s"
