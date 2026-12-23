# Install llama.cpp (Windows) and the Hy-MT3 GGUF model. Idempotent.
# NOTE: written for Windows 10/11; not verifiable on the macOS machine used for this deployment.
param(
  [string]$HfEndpoint = "https://huggingface.co",
  [string]$CudaVersion = "12.4",
  [switch]$CpuOnly
)
$ErrorActionPreference = "Stop"
$BaseDir = Split-Path -Parent $PSScriptRoot
$BinDir = Join-Path $BaseDir "bin"
$ModelDir = Join-Path $BaseDir "models"
$ModelFile = Join-Path $ModelDir "Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf"
$ModelSha = "39878e0776e5623776f0f323fab73929db590e5ca580cd11ff3d11e5829cc948"
$ModelSize = 808062368
$Build = "b13409"
$ServerExe = Join-Path $BinDir "llama-server.exe"

New-Item -ItemType Directory -Force -Path $BinDir, $ModelDir | Out-Null

function Get-FileWithRetry([string]$Url, [string]$Dest) {
  for ($i = 1; $i -le 5; $i++) {
    try {
      Write-Host "downloading $Url (attempt $i)"
      & curl.exe -L --retry 3 --retry-all-errors -C - -o $Dest $Url
      if ($LASTEXITCODE -eq 0) { return }
    } catch { Start-Sleep -Seconds 3 }
  }
  throw "download failed: $Url"
}

if (-not (Test-Path $ServerExe)) {
  $arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
  if ($CpuOnly) {
    $zipName = "llama-$Build-bin-win-cpu-$arch.zip"
  } else {
    $zipName = "llama-$Build-bin-win-cuda-$CudaVersion-$arch.zip"
  }
  $zip = Join-Path $env:TEMP $zipName
  Get-FileWithRetry "https://github.com/ggml-org/llama.cpp/releases/download/$Build/$zipName" $zip
  Expand-Archive -Path $zip -DestinationPath $BinDir -Force
  if (-not $CpuOnly) {
    $cudart = Join-Path $env:TEMP "cudart-llama-bin-win-cuda-$CudaVersion-$arch.zip"
    Get-FileWithRetry "https://github.com/ggml-org/llama.cpp/releases/download/$Build/cudart-llama-bin-win-cuda-$CudaVersion-$arch.zip" $cudart
    Expand-Archive -Path $cudart -DestinationPath $BinDir -Force
  }
  # release zips unpack into a versioned subfolder; flatten
  Get-ChildItem -Path $BinDir -Recurse -Filter "llama-server.exe" | Select-Object -First 1 |
    ForEach-Object { Copy-Item $_.FullName $ServerExe -Force }
  Write-Host "llama.cpp $Build installed."
} else {
  Write-Host "llama-server.exe already present - skipping."
}

if ((Test-Path $ModelFile) -and ((Get-Item $ModelFile).Length -eq $ModelSize)) {
  Write-Host "model already present - verifying hash..."
} else {
  Get-FileWithRetry "$HfEndpoint/bloo-i/Hy-MT3-1.8B-GGUF/resolve/main/Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf" "$ModelFile.part"
  Move-Item "$ModelFile.part" $ModelFile -Force
}
$hash = (Get-FileHash -Algorithm SHA256 $ModelFile).Hash.ToLower()
if ($hash -ne $ModelSha) { throw "model SHA256 mismatch: $hash" }
Write-Host "model OK ($ModelSize bytes, SHA256 $ModelSha)"
