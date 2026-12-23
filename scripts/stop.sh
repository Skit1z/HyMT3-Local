#!/usr/bin/env bash
# Stop only the llama-server process started by this project.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PID_FILE="$BASE_DIR/run/server.pid"
EXPECTED="$BASE_DIR/bin/llama-server"
LABEL="com.hymt3.translate"

# Auto-start agent owns the process? unload it (otherwise launchd restarts the server)
if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "gui/$(id -u)/$LABEL"
  echo "stopped auto-start agent ($LABEL); re-enable with scripts/autostart.sh install"
  exit 0
fi

if [ ! -f "$PID_FILE" ]; then
  echo "not running (no pid file)"
  exit 0
fi

PID="$(cat "$PID_FILE")"
if ! kill -0 "$PID" 2>/dev/null; then
  echo "not running (stale pid $PID)"
  rm -f "$PID_FILE"
  exit 0
fi

CMD="$(ps -p "$PID" -o command= 2>/dev/null || true)"
case "$CMD" in
  *"$EXPECTED"*|*"llama-b13409/llama-server"*) ;;
  *)
    echo "error: pid $PID does not belong to this project; refusing to kill it:" >&2
    echo "$CMD" >&2
    exit 1
    ;;
esac

kill "$PID" 2>/dev/null || true
for _ in $(seq 1 40); do
  kill -0 "$PID" 2>/dev/null || { rm -f "$PID_FILE"; echo "stopped (pid $PID)"; exit 0; }
  sleep 0.1
done
kill -9 "$PID" 2>/dev/null || true
rm -f "$PID_FILE"
echo "force-stopped (pid $PID)"
