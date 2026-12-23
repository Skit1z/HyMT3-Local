#!/usr/bin/env bash
# Reproducible benchmark sweep (macOS/llama.cpp). Writes results/benchmark.csv.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_DIR="$BASE_DIR/bin"
MODEL="$BASE_DIR/models/Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf"
OUT="$BASE_DIR/results/benchmark.csv"
RAW="$BASE_DIR/results/raw"
LLAMA_BENCH="$(find "$BIN_DIR" -maxdepth 3 -type f -name llama-bench | head -1)"
[ -n "$LLAMA_BENCH" ] || { echo "error: llama-bench not found (run scripts/install.sh)" >&2; exit 1; }
mkdir -p "$RAW"

run() {
  local name="$1"; shift
  "$LLAMA_BENCH" -m "$MODEL" -p 512 -n 64 -r 3 -o csv "$@" 2>/dev/null > "$RAW/$name.csv"
  echo "bench $name done"
}

run metal_t4
run ngl99 -ngl 99
run ngl14 -ngl 14
run ngl0  -ngl 0
run cpu_t4 -ngl 0 -t 4
run batch_64_32   -b 64  -ub 32
run batch_128_64  -b 128 -ub 64
run batch_256_128 -b 256 -ub 128
run batch_512_256 -b 512 -ub 256
run kv_f16  -ctk f16  -ctv f16
run kv_q8_0 -ctk q8_0 -ctv q8_0
run kv_q4_0 -ctk q4_0 -ctv q4_0

python3 - "$RAW" "$OUT" <<'PY'
import csv, glob, os, sys
raw, out = sys.argv[1], sys.argv[2]
with open(out, "w", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["config", "test", "avg_ts", "stddev_ts", "threads", "ngl", "kv_type", "batch", "ubatch"])
    for f in sorted(glob.glob(os.path.join(raw, "*.csv"))):
        name = os.path.basename(f)[:-4]
        with open(f) as src:
            for r in csv.DictReader(src):
                test = "pp512" if r["n_prompt"] != "0" else "tg64"
                w.writerow([name, test, r["avg_ts"], r["stddev_ts"], r["n_threads"],
                            r["n_gpu_layers"], r["type_k"], r["n_batch"], r["n_ubatch"]])
PY
echo "wrote $OUT"
