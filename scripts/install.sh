#!/usr/bin/env bash
# Install llama.cpp and the Hy-MT3 GGUF model for macOS/Linux. Idempotent.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_DIR="$BASE_DIR/bin"
MODEL_DIR="$BASE_DIR/models"
MODEL_FILE="$MODEL_DIR/Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf"
MODEL_SHA="39878e0776e5623776f0f323fab73929db590e5ca580cd11ff3d11e5829cc948"
MODEL_SIZE=808062368
BUILD="b13409"
HF_ENDPOINT="${HF_ENDPOINT:-https://huggingface.co}"

mkdir -p "$BIN_DIR" "$MODEL_DIR"

OS="$(uname -s)"
ARCH="$(uname -m)"
if [ "$OS" = "Darwin" ] && [ "$ARCH" = "arm64" ]; then
  ASSET="llama-$BUILD-bin-macos-arm64.tar.gz"
elif [ "$OS" = "Darwin" ]; then
  echo "error: unsupported macOS architecture: $ARCH" >&2; exit 1
else
  echo "note: this installer was tested on macOS arm64; for Linux use the matching release asset." >&2
  ASSET="llama-$BUILD-bin-ubuntu-x64.tar.gz"
fi

if [ ! -e "$BIN_DIR/llama-server" ]; then
  echo "downloading llama.cpp $BUILD ($ASSET)"
  TMP="$BIN_DIR/llama-download.tar.gz"
  for i in 1 2 3 4 5; do
    curl -L --connect-timeout 30 --retry 3 --retry-all-errors -C -       -o "$TMP" "https://github.com/ggml-org/llama.cpp/releases/download/$BUILD/$ASSET" && break
    sleep 3
  done
  tar xzf "$TMP" -C "$BIN_DIR"
  rm -f "$TMP"
  SERVER="$(find "$BIN_DIR" -maxdepth 3 -type f -name llama-server | head -1)"
  [ -n "$SERVER" ] || { echo "error: llama-server not found after extraction" >&2; exit 1; }
  ln -sfn "${SERVER#$BIN_DIR/}" "$BIN_DIR/llama-server"
  chmod +x "$SERVER" 2>/dev/null || true
  echo "llama.cpp installed: $("$BIN_DIR/llama-server" --version 2>&1 | head -1)"
else
  echo "llama-server already present - skipping"
fi

if [ -f "$MODEL_FILE" ] && [ "$(stat -f%z "$MODEL_FILE" 2>/dev/null || stat -c%s "$MODEL_FILE")" = "$MODEL_SIZE" ]; then
  echo "model already present - verifying hash"
else
  echo "downloading model from $HF_ENDPOINT"
  PART="$MODEL_FILE.part"
  for i in 1 2 3 4 5; do
    curl -L --connect-timeout 30 --retry 3 --retry-all-errors -C - -o "$PART"       "$HF_ENDPOINT/bloo-i/Hy-MT3-1.8B-GGUF/resolve/main/Hy-MT3-1.8B-Q3_K_S-embQ4K.gguf" && break
    sleep 3
  done
  mv "$PART" "$MODEL_FILE"
fi

ACTUAL="$(shasum -a 256 "$MODEL_FILE" | awk '{print $1}')"
if [ "$ACTUAL" != "$MODEL_SHA" ]; then
  echo "error: SHA256 mismatch: $ACTUAL" >&2
  exit 1
fi
echo "model OK: $MODEL_FILE ($MODEL_SIZE bytes, SHA256 $MODEL_SHA)"
