#!/usr/bin/env bash
# Start the local Hy-MT3 translation server (llama.cpp).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG="$BASE_DIR/config/runtime.json"
RUN_DIR="$BASE_DIR/run"
LOG_DIR="$BASE_DIR/logs"
PID_FILE="$RUN_DIR/server.pid"
LOG_FILE="$LOG_DIR/server.log"
BIN="$BASE_DIR/bin/llama-server"

mkdir -p "$RUN_DIR" "$LOG_DIR"

cfg() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d[sys.argv[2]])' "$CONFIG" "$1"; }

MODEL="$BASE_DIR/$(cfg model)"
HOST="$(cfg host)"
PORT="$(cfg port)"

[ -x "$BIN" ] || { echo "error: llama-server not found at $BIN (run scripts/install.sh)" >&2; exit 1; }
[ -f "$MODEL" ] || { echo "error: model not found at $MODEL (run scripts/install.sh)" >&2; exit 1; }

# Already running under the auto-start agent?
if launchctl print "gui/$(id -u)/com.hymt3.translate" >/dev/null 2>&1; then
  echo "already running under the auto-start agent (com.hymt3.translate) on http://$HOST:$PORT"
  exit 0
fi

# Already running?
if [ -f "$PID_FILE" ]; then
  OLD_PID="$(cat "$PID_FILE")"
  if kill -0 "$OLD_PID" 2>/dev/null; then
    echo "already running (pid $OLD_PID) on http://$HOST:$PORT"
    exit 0
  fi
  rm -f "$PID_FILE"
fi

# Port conflict detection
if command -v lsof >/dev/null 2>&1 && lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "error: port $PORT is already in use by another process:" >&2
  lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >&2
  exit 1
fi

ARGS=()
while IFS= read -r _line; do ARGS+=("$_line"); done < <(python3 "$SCRIPT_DIR/lib_args.py" "$CONFIG" "$MODEL")

if [ ${#ARGS[@]} -eq 0 ]; then
  echo "error: failed to build server arguments from $CONFIG" >&2
  exit 1
fi

echo "starting llama-server on $HOST:$PORT ..."
nohup "$BIN" "${ARGS[@]}" >>"$LOG_FILE" 2>&1 &
NEW_PID=$!
echo "$NEW_PID" > "$PID_FILE"

# Wait for readiness (startup only; no periodic health checks afterwards)
for _ in $(seq 1 120); do
  if curl -fsS "http://$HOST:$PORT/health" >/dev/null 2>&1; then
    echo "ready: http://$HOST:$PORT (pid $NEW_PID)"
    exit 0
  fi
  if ! kill -0 "$NEW_PID" 2>/dev/null; then
    echo "error: server exited during startup; last log lines:" >&2
    tail -n 20 "$LOG_FILE" >&2
    rm -f "$PID_FILE"
    exit 1
  fi
  sleep 0.5
done
echo "error: server did not become ready in 60s" >&2
exit 1
