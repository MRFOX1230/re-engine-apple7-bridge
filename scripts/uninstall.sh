#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_HOME="${TARGET_USER_HOME:-$HOME}"
NP_DIR="${NOTPROTON_DIR:-$TARGET_HOME/Library/Application Support/notproton}"

GUI_MODE=0
CONFIGURE_STEAM=1

for arg in "$@"; do
  case "$arg" in
    --gui)      GUI_MODE=1 ;;
    --no-steam) CONFIGURE_STEAM=0 ;;
  esac
done

if [ "$GUI_MODE" -eq 1 ]; then
  if ! osascript -e 'display dialog "Uninstall RE Engine Apple7 (M1) D3DMetal Bridge from NotProton?" with title "RE Engine Apple7 Bridge — Uninstaller" buttons {"Cancel", "Uninstall"} default button "Uninstall"' >/dev/null 2>&1; then
    echo "Uninstallation cancelled."
    exit 0
  fi
fi

rm -f "$NP_DIR/plugins/d3dmetal-apple7.dylib" \
      "$NP_DIR/plugins/87-d3dmetal-apple7.conf"

if [ "$CONFIGURE_STEAM" -eq 1 ] && [ -f "$ROOT_DIR/scripts/configure_steam.py" ]; then
  STEAM_WAS_RUNNING=0
  if pgrep -x steam_osx >/dev/null 2>&1; then
    STEAM_WAS_RUNNING=1
    osascript -e 'tell application "Steam" to quit' >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do
      pgrep -x steam_osx >/dev/null 2>&1 || break
      sleep 1
    done
  fi

  if ! pgrep -x steam_osx >/dev/null 2>&1; then
    TARGET_USER_HOME="$TARGET_HOME" python3 "$ROOT_DIR/scripts/configure_steam.py" disable || true
  fi

  if [ "$STEAM_WAS_RUNNING" -eq 1 ]; then
    open -a Steam || true
  fi
fi

echo "[-] Removed RE Engine Apple7 D3DMetal bridge from $NP_DIR/plugins"
if [ "$GUI_MODE" -eq 1 ]; then
  osascript -e 'display dialog "RE Engine Apple7 Bridge has been uninstalled." with title "RE Engine Apple7 Bridge" buttons {"OK"} default button "OK"' >/dev/null 2>&1 || true
fi
