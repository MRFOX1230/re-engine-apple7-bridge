#!/usr/bin/env bash
set -euo pipefail

NP_DIR="${NOTPROTON_DIR:-$HOME/Library/Application Support/notproton}"

rm -f "$NP_DIR/plugins/d3dmetal-apple7.dylib" \
      "$NP_DIR/plugins/87-d3dmetal-apple7.conf"

echo "[-] Removed RE Engine Apple7 D3DMetal bridge from $NP_DIR/plugins"
echo "    Restart Steam to refresh NotProton plugins."
