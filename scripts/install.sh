#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NP_DIR="${NOTPROTON_DIR:-$HOME/Library/Application Support/notproton}"

if [ ! -d "$NP_DIR" ]; then
  echo "Error: NotProton support directory not found at: $NP_DIR" >&2
  exit 1
fi

make -C "$ROOT_DIR" all

mkdir -p "$NP_DIR/plugins"
cp -f "$ROOT_DIR/build/d3dmetal-apple7.dylib" "$NP_DIR/plugins/d3dmetal-apple7.dylib"
codesign -f -s - "$NP_DIR/plugins/d3dmetal-apple7.dylib"
cp -f "$ROOT_DIR/notproton/plugins/87-d3dmetal-apple7.conf" "$NP_DIR/plugins/87-d3dmetal-apple7.conf"

echo "[+] Installed RE Engine Apple7 D3DMetal bridge into $NP_DIR/plugins"
echo "    Restart Steam to reload NotProton plugin definitions."
