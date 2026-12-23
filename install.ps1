# One-click install + configure + start for HyMT3-Local (Windows).
#
# After cloning:
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 [-NoStart] [-CpuOnly]
#
# Or as a one-liner (clones into $HOME\HyMT3-Local if needed, then installs):
#   irm https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.ps1 | iex
#
# Idempotent: existing llama.cpp binary, model and config are kept.
# A fresh config\runtime.json gets a randomly generated API key.
# Environment: HYMT3_API_KEY, HYMT3_PORT override the generated config.
param(
  [switch]$NoStart,
  [switch]$CpuOnly
)
$ErrorActionPreference = "Stop"

# --- standalone bootstrap: piped via irm|iex, so $PSScriptRoot is empty
if (-not $PSScriptRoot -or -not (Test-Path (Join-Path $PSScriptRoot "scripts\lib_args.py"))) {
  $target = if ($env:HYMT3_HOME) { $env:HYMT3_HOME } else { Join-Path $HOME "HyMT3-Local" }
  if (Test-Path (Join-Path $target "install.ps1")) {
    Write-Host "using existing clone at $target"
  } else {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "git is required for the one-liner install" }
    Write-Host "cloning https://github.com/Skit1z/HyMT3-Local.git -> $target"
    git clone --depth 1 "https://github.com/Skit1z/HyMT3-Local.git" $target
  }
  $forward = @()
  if ($NoStart) { $forward += "-NoStart" }
  if ($CpuOnly) { $forward += "-CpuOnly" }
  & (Join-Path $target "install.ps1") @forward
  return
}

$BaseDir = $PSScriptRoot
Write-Host "==> downloading llama.cpp + model (scripts\install.ps1)"
$installArgs = @{}
if ($CpuOnly) { $installArgs["CpuOnly"] = $true }
& (Join-Path $BaseDir "scripts\install.ps1") @installArgs

Write-Host "==> ensuring config\runtime.json"
$ConfigPath = Join-Path $BaseDir "config\runtime.json"
if (Test-Path $ConfigPath) {
  $cfg = Get-Content $ConfigPath -Raw | ConvertFrom-Json
  Write-Host "config exists - keeping current values"
} else {
  $cfg = Get-Content (Join-Path $BaseDir "config\runtime.example.json") -Raw | ConvertFrom-Json
  Write-Host "config created from config\runtime.example.json"
}
if (-not $cfg.api_key) {
  if ($env:HYMT3_API_KEY) { $cfg.api_key = $env:HYMT3_API_KEY }
  else {
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $cfg.api_key = ($bytes | ForEach-Object { $_.ToString("x2") }) -join ""
  }
  Write-Host "api_key generated (stored only in config\runtime.json)"
} elseif ($env:HYMT3_API_KEY -and $cfg.api_key -ne $env:HYMT3_API_KEY) {
  $cfg.api_key = $env:HYMT3_API_KEY
  Write-Host "api_key updated from HYMT3_API_KEY"
}
if ($env:HYMT3_PORT) { $cfg.port = [int]$env:HYMT3_PORT; Write-Host "port set to $env:HYMT3_PORT from HYMT3_PORT" }
$cfg | ConvertTo-Json | Set-Content $ConfigPath -Encoding UTF8

if (-not $NoStart) {
  Write-Host "==> starting server"
  & (Join-Path $BaseDir "scripts\start.ps1")
}

Write-Host "==> regenerating CONNECTION.md from live server (/v1/models)"
python3 (Join-Path $BaseDir "scripts\write_connection_doc.py")
if ((Test-Path (Join-Path $BaseDir ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)) {
  git -C $BaseDir update-index --skip-worktree CONNECTION.md 2>$null | Out-Null
}

Write-Host ""
Write-Host "HyMT3-Local installed. Connection info (also in CONNECTION.md):"
Write-Host "  address : http://$($cfg.host):$($cfg.port)"
Write-Host "  details : $(Join-Path $BaseDir 'CONNECTION.md')"
