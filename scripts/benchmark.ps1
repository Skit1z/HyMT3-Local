# Reproducible benchmark sweep on Windows (CUDA / CPU) writing results\benchmark.csv
param([string]$Out = "")
$ErrorActionPreference = "Stop"
$BaseDir = Split-Path -Parent $PSScriptRoot
$Bin = Join-Path $BaseDir "bin"
$Model = Join-Path $BaseDir "models\Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf"
$Out = if ($Out) { $Out } else { Join-Path $BaseDir "results\benchmark.csv" }
$Raw = Join-Path $BaseDir "results\raw"; New-Item -ItemType Directory -Force -Path $Raw | Out-Null

function Run-Bench([string]$Name, [string[]]$Extra) {
  $args = @("-m", $Model, "-p", "512", "-n", "64", "-r", "3", "-o", "csv") + $Extra
  & (Join-Path $Bin "llama-bench.exe") @args 2>$null | Set-Content (Join-Path $Raw "$Name.csv")
  Write-Host "bench $Name done"
}

Run-Bench "cuda_full"         @("-ngl", "99")
Run-Bench "cuda_partial"      @("-ngl", "14")
Run-Bench "cpu_only"          @("-ngl", "0")
Run-Bench "cpu_t4"            @("-ngl", "0", "-t", "4")
Run-Bench "batch_64_32"       @("-ngl", "99", "-b", "64", "-ub", "32")
Run-Bench "batch_128_64"      @("-ngl", "99", "-b", "128", "-ub", "64")
Run-Bench "batch_256_128"     @("-ngl", "99", "-b", "256", "-ub", "128")
Run-Bench "batch_512_256"     @("-ngl", "99", "-b", "512", "-ub", "256")
Run-Bench "kv_f16"            @("-ngl", "99", "-ctk", "f16", "-ctv", "f16")
Run-Bench "kv_q8_0"           @("-ngl", "99", "-ctk", "q8_0", "-ctv", "q8_0")
Run-Bench "kv_q4_0"           @("-ngl", "99", "-ctk", "q4_0", "-ctv", "q4_0")
Write-Host "raw CSVs in $Raw"
