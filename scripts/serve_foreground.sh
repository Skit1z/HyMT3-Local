#!/usr/bin/env bash
# Run llama-server in the foreground (used by the auto-start LaunchAgent).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG="$BASE_DIR/config/runtime.json"
MODEL_REL="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["model"])' "$CONFIG")"
MODEL="$BASE_DIR/$MODEL_REL"
BIN="$BASE_DIR/bin/llama-server"
[ -x "$BIN" ] || { echo "llama-server missing" >&2; exit 1; }
[ -f "$MODEL" ] || { echo "model missing" >&2; exit 1; }
ARGS=()
while IFS= read -r _line; do ARGS+=("$_line"); done < <(python3 "$SCRIPT_DIR/lib_args.py" "$CONFIG" "$MODEL")
exec "$BIN" "${ARGS[@]}"
