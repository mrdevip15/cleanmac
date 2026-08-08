#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="${HOME}/Applications/CleanMac Menu.app"
RESOURCE_DIR="${APP_DIR}/Contents/Resources"
BIN_DIR="${APP_DIR}/Contents/MacOS"
SUPPORT_DIR="${HOME}/Library/Application Support/CleanMac"
AGENT_DIR="${HOME}/Library/LaunchAgents"
UID_VALUE="$(id -u)"

usage() {
  printf '%s\n' "Usage: $0 [--uninstall]"
}

if [ "${1:-}" = "--uninstall" ]; then
  launchctl bootout "gui/${UID_VALUE}/com.cleanmac.menubar" 2>/dev/null || true
  launchctl bootout "gui/${UID_VALUE}/com.cleanmac.weekly" 2>/dev/null || true
  rm -f "${AGENT_DIR}/com.cleanmac.menubar.plist" "${AGENT_DIR}/com.cleanmac.weekly.plist"
  rm -rf "$APP_DIR" "$SUPPORT_DIR"
  printf '%s\n' 'CleanMac menu bar app and weekly LaunchAgents removed.'
  exit 0
fi

if [ "$(uname -s)" != "Darwin" ]; then
  printf '%s\n' 'CleanMac menu bar installation requires macOS.' >&2
  exit 1
fi

mkdir -p "$RESOURCE_DIR" "$BIN_DIR" "$SUPPORT_DIR" "$AGENT_DIR"
cp "$SCRIPT_DIR/cleanmac_tui.py" "$RESOURCE_DIR/cleanmac_tui.py"
cp "$SCRIPT_DIR/cleanmac-weekly.sh" "$RESOURCE_DIR/cleanmac-weekly.sh"
chmod +x "$RESOURCE_DIR/cleanmac_tui.py" "$RESOURCE_DIR/cleanmac-weekly.sh"

cat > "${APP_DIR}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>CleanMac Menu</string>
  <key>CFBundleDisplayName</key><string>CleanMac Menu</string>
  <key>CFBundleIdentifier</key><string>com.cleanmac.menubar</string>
  <key>CFBundleExecutable</key><string>CleanMacMenuBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

mkdir -p "$SUPPORT_DIR/swift-module-cache"
SWIFT_MODULECACHE_PATH="$SUPPORT_DIR/swift-module-cache" \
CLANG_MODULE_CACHE_PATH="$SUPPORT_DIR/swift-module-cache" \
  swiftc "$SCRIPT_DIR/CleanMacMenuBar.swift" -o "$BIN_DIR/CleanMacMenuBar" -framework Cocoa

cat > "${AGENT_DIR}/com.cleanmac.menubar.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.cleanmac.menubar</string>
  <key>ProgramArguments</key><array><string>${BIN_DIR}/CleanMacMenuBar</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST

cat > "${AGENT_DIR}/com.cleanmac.weekly.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.cleanmac.weekly</string>
  <key>ProgramArguments</key><array><string>${RESOURCE_DIR}/cleanmac-weekly.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>604800</integer>
  <key>StandardOutPath</key><string>${SUPPORT_DIR}/launchd.stdout.log</string>
  <key>StandardErrorPath</key><string>${SUPPORT_DIR}/launchd.stderr.log</string>
</dict></plist>
PLIST

launchctl bootout "gui/${UID_VALUE}/com.cleanmac.menubar" 2>/dev/null || true
launchctl bootout "gui/${UID_VALUE}/com.cleanmac.weekly" 2>/dev/null || true
launchctl bootstrap "gui/${UID_VALUE}" "${AGENT_DIR}/com.cleanmac.menubar.plist"
launchctl bootstrap "gui/${UID_VALUE}" "${AGENT_DIR}/com.cleanmac.weekly.plist"

printf '%s\n' 'CleanMac installed: menu bar app + weekly safe cleanup at login.'
printf '%s\n' "Open TUI from the 🧹 menu bar icon, or run: python3 '${RESOURCE_DIR}/cleanmac_tui.py'"
