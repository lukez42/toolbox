#!/bin/zsh
# Compiles the native macOS Swift app (/Applications/Siphon.app) from this folder.
# Usage:
#   ./build_app.sh                   # Uses ~/Siphon as runtime data directory (default)
#   ./build_app.sh --data-dir PATH   # Override runtime data directory
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP="/Applications/Siphon.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
DATA_DIR="${SIPHON_HOME:-$HOME/Siphon}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --data-dir)
      DATA_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

# Stop running Siphon instance cleanly before replacing bundle
pkill -x "Siphon" 2>/dev/null || true
sleep 0.4

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Siphon</string>
    <key>CFBundleDisplayName</key>
    <string>Siphon</string>
    <key>CFBundleIdentifier</key>
    <string>local.toolbox.siphon</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>Siphon</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>SiphonDataDir</key>
    <string>${DATA_DIR}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist"
cp "$SCRIPT_DIR/assets/SiphonIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$SCRIPT_DIR/assets/providers/"*.png "$APP/Contents/Resources/"
cp "$SCRIPT_DIR/config/siphon_feed_hook.js" "$APP/Contents/Resources/siphon_feed_hook.js"
cp "$SCRIPT_DIR/scripts/fetch_link.py" "$APP/Contents/Resources/fetch_link.py"
chmod +x "$APP/Contents/Resources/fetch_link.py"

swiftc -swift-version 5 -O \
  -framework Cocoa \
  "$SCRIPT_DIR/Siphon.swift" \
  -o "$APP/Contents/MacOS/Siphon"

find "$APP" -exec xattr -c {} + 2>/dev/null || true
codesign --force --deep --sign - "$APP"
touch "$APP"
"$LSREG" -f "$APP"

echo "Built native Swift app: $APP (data dir: $DATA_DIR)"
