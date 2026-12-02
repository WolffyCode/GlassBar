#!/bin/bash
# Run only after explicit approval. Builds a separate probe, then creates one temporary status item.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/GlassBarWindowProbe.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.wolffycode.glassbar.windowprobe</string>
<key>CFBundleName</key><string>GlassBarWindowProbe</string>
<key>CFBundleExecutable</key><string>GlassBarWindowProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSAppSleepDisabled</key><true/>
</dict></plist>
PLIST
xcrun swiftc -swift-version 5 -framework AppKit -framework ApplicationServices -framework CoreGraphics \
  "$ROOT/Scripts/probes/StatusWindowProbe.swift" -o "$APP/Contents/MacOS/GlassBarWindowProbe"
codesign --force --sign - "$APP"
exec "$APP/Contents/MacOS/GlassBarWindowProbe"
