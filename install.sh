#!/bin/sh
# Builds ScrollLatch.app into ~/Applications and starts it at login via a LaunchAgent.
# Uninstall:
#   launchctl bootout gui/$(id -u)/local.scroll-latch
#   rm -rf ~/Library/LaunchAgents/local.scroll-latch.plist ~/Applications/ScrollLatch.app
set -e
cd "$(dirname "$0")"
GAP="${1:-0.3}"  # seconds between wheel events that still count as one spin
APP="$HOME/Applications/ScrollLatch.app"
PLIST="$HOME/Library/LaunchAgents/local.scroll-latch.plist"
BUILD=build/ScrollLatch.app

rm -rf build
mkdir -p "$BUILD/Contents/MacOS"
xcrun swiftc -O -swift-version 5 scroll-latch.swift -o "$BUILD/Contents/MacOS/scroll-latch"
cat > "$BUILD/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.scroll-latch</string>
  <key>CFBundleName</key><string>ScrollLatch</string>
  <key>CFBundleExecutable</key><string>scroll-latch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSBackgroundOnly</key><true/>
</dict>
</plist>
EOF
# App bundle signed with a stable identity: macOS keeps the Accessibility grant
# across rebuilds. (A bare binary signed this way was refused the grant; an
# ad-hoc one loses it on every rebuild.)
# SIGN_ID overrides; default is the first Apple Development identity, else ad-hoc.
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)}"
if [ -z "$SIGN_ID" ]; then
  echo "warning: no Apple Development identity, signing ad-hoc: re-grant Accessibility after every rebuild" >&2
  SIGN_ID=-
fi
codesign -f -s "$SIGN_ID" "$BUILD"
"$BUILD/Contents/MacOS/scroll-latch" --selftest

launchctl bootout "gui/$(id -u)/local.scroll-latch" 2>/dev/null || true
# Replace, never copy over in place: the kernel caches the old file's signature
# and macOS then refuses the grant.
rm -rf "$APP" "$HOME/.local/bin/scroll-latch"
mkdir -p "$HOME/Applications"
cp -R "$BUILD" "$APP"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.scroll-latch</string>
  <key>ProgramArguments</key>
  <array><string>$APP/Contents/MacOS/scroll-latch</string><string>$GAP</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/tmp/scroll-latch.log</string>
  <key>StandardErrorPath</key><string>/tmp/scroll-latch.log</string>
</dict>
</plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Started. Allow ScrollLatch in System Settings > Privacy & Security > Accessibility,"
echo "then restart it (the running process doesn't see the new grant):"
echo "  launchctl kickstart -k gui/$(id -u)/local.scroll-latch"
