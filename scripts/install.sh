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

notify_gui() {
  local title="$1"
  local msg="$2"
  if [ "$GUI_MODE" -eq 1 ]; then
    osascript -e "display dialog \"$msg\" with title \"$title\" buttons {\"OK\"} default button \"OK\"" >/dev/null 2>&1 || true
  fi
}

# Remove quarantine attributes if downloaded from browser
xattr -cr "$ROOT_DIR" 2>/dev/null || true

if [ ! -d "$NP_DIR" ]; then
  msg="NotProton directory was not found at:\n$NP_DIR\n\nPlease install NotProton / CrossOver first."
  echo "Error: NotProton support directory not found at: $NP_DIR" >&2
  notify_gui "RE Engine Apple7 Bridge" "$msg"
  exit 1
fi

if [ "$GUI_MODE" -eq 1 ]; then
  if ! osascript -e 'display dialog "Install RE Engine Apple7 (M1) D3DMetal Bridge into NotProton and auto-configure Steam (Steam will restart if currently open)?" with title "RE Engine Apple7 Bridge — One-Click Installer" buttons {"Cancel", "Install"} default button "Install"' >/dev/null 2>&1; then
    echo "Installation cancelled by user."
    exit 0
  fi
fi

# Use prebuilt universal binary if bundled in a release archive; otherwise build from source
PREBUILT=""
if [ -f "$ROOT_DIR/d3dmetal-apple7.dylib" ]; then
  PREBUILT="$ROOT_DIR/d3dmetal-apple7.dylib"
elif [ -f "$ROOT_DIR/src/d3dmetal_apple7.mm" ]; then
  if ! xcrun --find clang++ >/dev/null 2>&1; then
    echo "Xcode Command Line Tools not found; requesting installation..." >&2
    xcode-select --install 2>/dev/null || true
    notify_gui "Xcode Command Line Tools Required" "Please complete the Xcode Command Line Tools installation prompt, then double-click Install.command again."
    exit 1
  fi
  make -C "$ROOT_DIR" all
  PREBUILT="$ROOT_DIR/build/d3dmetal-apple7.dylib"
elif [ -f "$ROOT_DIR/build/d3dmetal-apple7.dylib" ]; then
  PREBUILT="$ROOT_DIR/build/d3dmetal-apple7.dylib"
else
  echo "Error: Neither prebuilt d3dmetal-apple7.dylib nor source files found." >&2
  exit 1
fi

mkdir -p "$NP_DIR/plugins"
cp -f "$PREBUILT" "$NP_DIR/plugins/d3dmetal-apple7.dylib"
xattr -cr "$NP_DIR/plugins/d3dmetal-apple7.dylib" 2>/dev/null || true
codesign -f -s - "$NP_DIR/plugins/d3dmetal-apple7.dylib"

CONF_SRC="$ROOT_DIR/notproton/plugins/87-d3dmetal-apple7.conf"
[ -f "$CONF_SRC" ] || CONF_SRC="$ROOT_DIR/87-d3dmetal-apple7.conf"
cp -f "$CONF_SRC" "$NP_DIR/plugins/87-d3dmetal-apple7.conf"

echo "[+] Installed d3dmetal-apple7.dylib and 87-d3dmetal-apple7.conf into $NP_DIR/plugins"

if [ "$CONFIGURE_STEAM" -eq 1 ] && [ -f "$ROOT_DIR/scripts/configure_steam.py" ]; then
  STEAM_WAS_RUNNING=0
  if pgrep -x steam_osx >/dev/null 2>&1; then
    STEAM_WAS_RUNNING=1
    echo "[*] Closing Steam cleanly to apply game configuration..."
    osascript -e 'tell application "Steam" to quit' >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do
      pgrep -x steam_osx >/dev/null 2>&1 || break
      sleep 1
    done
  fi

  if ! pgrep -x steam_osx >/dev/null 2>&1; then
    TARGET_USER_HOME="$TARGET_HOME" python3 "$ROOT_DIR/scripts/configure_steam.py" enable || true
  else
    echo "[!] Steam is still running; skipped VDF auto-patch (restart Steam and toggle the plugin in NotProton UI)."
  fi

  if [ "$STEAM_WAS_RUNNING" -eq 1 ]; then
    echo "[*] Relaunching Steam..."
    open -a Steam || true
  fi
fi

echo "[+] Installation complete!"
notify_gui "RE Engine Apple7 Bridge" "Installation complete! The RE Engine / D3DMetal Apple7 (M1) Bridge is installed and ready in Steam."
