#!/usr/bin/env bash
# Sample battery power (mW) while running a command, using ioreg + plutil + python3.
# No sudo needed. The Mac must be on battery (charger unplugged).
# Usage: ./scripts/energy_probe.sh [--interval S] -- <command...>
set -euo pipefail

INTERVAL=0.5
if [ "${1:-}" = "--interval" ]; then INTERVAL="$2"; shift 2; fi
[ "${1:-}" = "--" ] && shift
[ $# -gt 0 ] || { echo "usage: $0 [--interval S] -- <command...>" >&2; exit 1; }

if pmset -g batt | grep -q "AC Power"; then
  echo "error: Mac is on AC power; unplug the charger to measure battery energy" >&2
  exit 2
fi

read_power_mw() {
  ioreg -rn AppleSmartBattery | python3 -c '
import re, sys
text = sys.stdin.read()
def signed(v):
    v = int(v)
    return v - (1 << 64) if v >= (1 << 63) else v
def first(pattern):
    m = re.search(pattern, text)
    return int(m.group(1)) if m else None
# BatteryPower appears in nested dicts as "BatteryPower"=N
for v in re.findall(r"\"BatteryPower\"\s*=\s*(\d+)", text):
    p = signed(v)
    if p != 0:
        print(abs(p)); sys.exit(0)
amp = signed(first(r"\"InstantAmperage\"\s*=\s*(\d+)") or 0)
volt = first(r"\"Voltage\"\s*=\s*(\d+)") or 0
print(abs(amp * volt) // 1000)
'
}

"$@" & CMD_PID=$!
samples=0; total=0
while kill -0 "$CMD_PID" 2>/dev/null; do
  p=$(read_power_mw 2>/dev/null || echo "")
  if [ -n "$p" ]; then total=$((total + p)); samples=$((samples + 1)); fi
  sleep "$INTERVAL"
done
wait "$CMD_PID" || true
[ "$samples" -gt 0 ] || { echo "no power samples"; exit 1; }
avg=$((total / samples))
echo "samples=$samples avg_power_w=$(awk -v a="$avg" 'BEGIN{printf "%.2f", a/1000}')"
