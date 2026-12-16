#!/bin/sh
# Packs menubar-fluid as a real app in .build/app, signed. As a bare program it belongs, for
# macOS, to the terminal it was started from: that one is listed for its sound and asked for its
# permissions. Signed the same way each time, the app keeps what it was allowed across builds.
#
#   scripts/app.sh && open .build/app/menubar-fluid.app --args --music card
#
# FLUID_IDENTITY names the certificate; without one the app is signed for this build only, and
# macOS asks again after the next.
set -eu
cd "$(dirname "$0")/.."

swift build -c release --product menubar-fluid
app=.build/app/menubar-fluid.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/menubar-fluid" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.marcuslai.menubar-fluid</string>
    <key>CFBundleName</key><string>menubar-fluid</string>
    <key>CFBundleExecutable</key><string>menubar-fluid</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppSleepDisabled</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>The panel under the clock lists your events and what comes next. Nothing is changed, and nothing leaves this Mac.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>The Visualizer’s light moves to what your Mac plays, and the equalizer shapes the music player’s own sound. Nothing is recorded or kept.</string>
</dict>
</plist>
PLIST

identity=${FLUID_IDENTITY:-$(security find-identity -v -p codesigning | grep -o '"Apple Development[^"]*"' | head -1 | tr -d '"')}
codesign --force --timestamp=none --sign "${identity:--}" "$app" 2>/dev/null
codesign --verify --strict "$app"
echo "Packed $app"
