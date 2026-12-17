#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$ROOT_DIR/build/release-stage"
PKG_SCRIPTS="$ROOT_DIR/build/pkg-scripts"

make -C "$ROOT_DIR" all

rm -rf "$DIST_DIR" "$STAGE_DIR" "$PKG_SCRIPTS"
mkdir -p "$DIST_DIR" "$STAGE_DIR/RE-Engine-Apple7-Bridge/notproton/plugins" \
         "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts" "$PKG_SCRIPTS"

# 1. Stage prebuilt portable One-Click folder (.zip)
cp -f "$ROOT_DIR/build/d3dmetal-apple7.dylib" "$STAGE_DIR/RE-Engine-Apple7-Bridge/d3dmetal-apple7.dylib"
cp -f "$ROOT_DIR/notproton/plugins/87-d3dmetal-apple7.conf" "$STAGE_DIR/RE-Engine-Apple7-Bridge/notproton/plugins/87-d3dmetal-apple7.conf"
cp -f "$ROOT_DIR/scripts/install.sh" "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/install.sh"
cp -f "$ROOT_DIR/scripts/uninstall.sh" "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/uninstall.sh"
cp -f "$ROOT_DIR/scripts/configure_steam.py" "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/configure_steam.py"
cp -f "$ROOT_DIR/Install.command" "$STAGE_DIR/RE-Engine-Apple7-Bridge/Install.command"
cp -f "$ROOT_DIR/Uninstall.command" "$STAGE_DIR/RE-Engine-Apple7-Bridge/Uninstall.sh_tmp"
mv "$STAGE_DIR/RE-Engine-Apple7-Bridge/Uninstall.sh_tmp" "$STAGE_DIR/RE-Engine-Apple7-Bridge/Uninstall.command"
cp -f "$ROOT_DIR/README.md" "$STAGE_DIR/RE-Engine-Apple7-Bridge/README.md"
cp -f "$ROOT_DIR/LICENSE" "$STAGE_DIR/RE-Engine-Apple7-Bridge/LICENSE"

chmod +x "$STAGE_DIR/RE-Engine-Apple7-Bridge/Install.command" \
         "$STAGE_DIR/RE-Engine-Apple7-Bridge/Uninstall.command" \
         "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/install.sh" \
         "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/uninstall.sh" \
         "$STAGE_DIR/RE-Engine-Apple7-Bridge/scripts/configure_steam.py"

(cd "$STAGE_DIR" && ditto -c -k --sequesterRsrc --keepParent "RE-Engine-Apple7-Bridge" "$DIST_DIR/RE-Engine-Apple7-Bridge-macOS.zip")

# 2. Build native macOS .pkg installer (embeds prebuilt dylib + conf + Steam auto-config)
cp -f "$ROOT_DIR/build/d3dmetal-apple7.dylib" "$PKG_SCRIPTS/d3dmetal-apple7.dylib"
cp -f "$ROOT_DIR/notproton/plugins/87-d3dmetal-apple7.conf" "$PKG_SCRIPTS/87-d3dmetal-apple7.conf"
cp -f "$ROOT_DIR/scripts/configure_steam.py" "$PKG_SCRIPTS/configure_steam.py"

cat > "$PKG_SCRIPTS/postinstall" <<'POST'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONSOLE_USER="$(stat -f "%Su" /dev/console 2>/dev/null || true)"
if [ -z "$CONSOLE_USER" ] || [ "$CONSOLE_USER" = "root" ]; then
  CONSOLE_USER="${USER:-}"
fi
USER_HOME="$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
[ -n "$USER_HOME" ] || USER_HOME="/Users/$CONSOLE_USER"

NP_PLUGINS="$USER_HOME/Library/Application Support/notproton/plugins"
mkdir -p "$NP_PLUGINS"

cp -f "$SCRIPT_DIR/d3dmetal-apple7.dylib" "$NP_PLUGINS/d3dmetal-apple7.dylib"
cp -f "$SCRIPT_DIR/87-d3dmetal-apple7.conf" "$NP_PLUGINS/87-d3dmetal-apple7.conf"
xattr -cr "$NP_PLUGINS/d3dmetal-apple7.dylib" "$NP_PLUGINS/87-d3dmetal-apple7.conf" 2>/dev/null || true
codesign -f -s - "$NP_PLUGINS/d3dmetal-apple7.dylib"
chown -R "$CONSOLE_USER":staff "$USER_HOME/Library/Application Support/notproton"

STEAM_WAS_RUNNING=0
if pgrep -u "$CONSOLE_USER" -x steam_osx >/dev/null 2>&1; then
  STEAM_WAS_RUNNING=1
  sudo -u "$CONSOLE_USER" osascript -e 'tell application "Steam" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 20); do
    pgrep -u "$CONSOLE_USER" -x steam_osx >/dev/null 2>&1 || break
    sleep 1
  done
fi

if ! pgrep -u "$CONSOLE_USER" -x steam_osx >/dev/null 2>&1; then
  sudo -u "$CONSOLE_USER" TARGET_USER_HOME="$USER_HOME" /usr/bin/python3 "$SCRIPT_DIR/configure_steam.py" enable || true
fi

if [ "$STEAM_WAS_RUNNING" -eq 1 ]; then
  sudo -u "$CONSOLE_USER" open -a Steam || true
fi
exit 0
POST
chmod +x "$PKG_SCRIPTS/postinstall"

pkgbuild \
  --identifier "io.github.re-engine-apple7-bridge.pkg" \
  --version "$VERSION" \
  --nopayload \
  --scripts "$PKG_SCRIPTS" \
  "$DIST_DIR/RE-Engine-Apple7-Bridge.pkg"

echo "[+] Built 1-click artifacts in $DIST_DIR:"
ls -lh "$DIST_DIR"
