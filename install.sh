#!/usr/bin/env bash
# One-click install + configure + start for HyMT3-Local (macOS/Linux).
#
# After cloning:
#   ./install.sh [--no-start] [--no-autostart]
#
# Or as a one-liner (clones into ~/HyMT3-Local if needed, then installs):
#   curl -fsSL https://raw.githubusercontent.com/Skit1z/HyMT3-Local/main/install.sh | bash
#
# Idempotent: existing llama.cpp binary, model and config are kept.
# A fresh config/runtime.json gets a randomly generated API key.
# Environment: HF_ENDPOINT (model mirror, default huggingface.co),
#              HYMT3_HOME (clone target for the one-liner), HYMT3_API_KEY,
#              HYMT3_PORT (override port when generating/updating config)
set -euo pipefail

# --- standalone bootstrap: this file was piped via curl, not run from a clone
SRC_FILE="${BASH_SOURCE[0]:-}"
SRC_DIR=""
[ -n "$SRC_FILE" ] && [ -f "$SRC_FILE" ] && SRC_DIR="$(cd "$(dirname "$SRC_FILE")" && pwd)"
if [ -z "$SRC_DIR" ] || [ ! -f "$SRC_DIR/scripts/lib_args.py" ]; then
  command -v git >/dev/null 2>&1 || { echo "error: git is required for the one-liner install" >&2; exit 1; }
  TARGET="${HYMT3_HOME:-$HOME/HyMT3-Local}"
  REPO_URL="https://github.com/Skit1z/HyMT3-Local.git"
  if [ -f "$TARGET/install.sh" ]; then
    echo "using existing clone at $TARGET"
  else
    echo "cloning $REPO_URL -> $TARGET"
    git clone --depth 1 "$REPO_URL" "$TARGET"
  fi
  exec bash "$TARGET/install.sh" "$@"
fi

# --- in-repo install
BASE_DIR="$SRC_DIR"
NO_START=0; NO_AUTOSTART=0
for a in "$@"; do
  case "$a" in
    --no-start) NO_START=1 ;;
    --no-autostart) NO_AUTOSTART=1 ;;
    *) echo "error: unknown argument: $a (usage: install.sh [--no-start] [--no-autostart])" >&2; exit 1 ;;
  esac
done

for cmd in python3 curl; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "error: $cmd is required but not found in PATH" >&2; exit 1; }
done

echo "==> downloading llama.cpp + model (scripts/install.sh)"
bash "$BASE_DIR/scripts/install.sh"

echo "==> ensuring config/runtime.json"
python3 - "$BASE_DIR" "${HYMT3_API_KEY:-}" "${HYMT3_PORT:-}" <<'PY'
import json, os, secrets, sys
base, want_key, want_port = sys.argv[1], sys.argv[2], sys.argv[3]
path = os.path.join(base, "config", "runtime.json")
example = os.path.join(base, "config", "runtime.example.json")
if os.path.isfile(path):
    cfg = json.load(open(path, encoding="utf-8"))
    print("config exists - keeping current values")
else:
    cfg = json.load(open(example, encoding="utf-8"))
    print("config created from config/runtime.example.json")
if not cfg.get("api_key"):
    cfg["api_key"] = want_key or secrets.token_hex(32)
    print("api_key generated (stored only in config/runtime.json)")
elif want_key and cfg["api_key"] != want_key:
    cfg["api_key"] = want_key
    print("api_key updated from HYMT3_API_KEY")
if want_port:
    cfg["port"] = int(want_port)
    print(f"port set to {want_port} from HYMT3_PORT")
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as fh:
    json.dump(cfg, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PY

HOST_PORT="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(str(d["host"]) + ":" + str(d["port"]))' "$BASE_DIR/config/runtime.json")"

if [ "$NO_START" = 0 ]; then
  echo "==> starting server"
  bash "$BASE_DIR/scripts/start.sh"

  if [ "$(uname -s)" = "Darwin" ] && [ "$NO_AUTOSTART" = 0 ]; then
    echo "==> installing login auto-start (LaunchAgent com.hymt3.translate)"
    bash "$BASE_DIR/scripts/autostart.sh" install
    # launchd restarts the server under the agent; wait for health again
    HOST="${HOST_PORT%%:*}"; PORT="${HOST_PORT##*:}"
    for _ in $(seq 1 120); do
      curl -fsS "http://$HOST:$PORT/health" >/dev/null 2>&1 && break
      sleep 0.5
    done
  fi
fi

echo "==> regenerating CONNECTION.md from live server (/v1/models)"
python3 "$BASE_DIR/scripts/write_connection_doc.py"

# CONNECTION.md gets machine-local values (above all: the API key) on every
# run; keep git from ever showing/staging those local edits.
if [ -d "$BASE_DIR/.git" ] && [ -f "$BASE_DIR/CONNECTION.md" ]; then
  git -C "$BASE_DIR" update-index --skip-worktree CONNECTION.md 2>/dev/null || true
fi

echo
echo "HyMT3-Local installed. Connection info (also in CONNECTION.md):"
echo "  address : http://$HOST_PORT"
echo "  details : $BASE_DIR/CONNECTION.md"
