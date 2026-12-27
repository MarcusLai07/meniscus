#!/bin/sh
# Packs Meniscus as a real app in .build/app, signed. As a bare program it belongs, for
# macOS, to the terminal it was started from: that one is listed for its sound and asked for its
# permissions. Signed the same way each time, the app keeps what it was allowed across builds.
#
#   scripts/app.sh && open .build/app/Meniscus.app --args --music card
#
# MENISCUS_IDENTITY names the certificate; without one the app is signed for this build only, and
# macOS asks again after the next.
set -eu
cd "$(dirname "$0")/.."

version=$(cat VERSION)
swift build -c release --product meniscus
app=.build/app/Meniscus.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/meniscus" "$app/Contents/MacOS/Meniscus"
# Without most names of its own functions, which were more than half of it: only a crash report needs them (docs/DEVELOPING.md, Release).
strip -x "$app/Contents/MacOS/Meniscus" 2> .build/strip.log || { cat .build/strip.log >&2; exit 1; }
# The icon's layers are in Icon/AppIcon.icon, which Icon Composer opens. Compiling them needs Xcode.
xcrun actool Icon/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 15.0 --output-partial-info-plist .build/icon.plist > .build/icon.log \
    || { cat .build/icon.log >&2; exit 1; }
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.marcuslai.Meniscus</string>
    <key>CFBundleName</key><string>Meniscus</string>
    <key>CFBundleExecutable</key><string>Meniscus</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppSleepDisabled</key><true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>The panel under the clock lists your events and what comes next. Nothing is changed, and nothing leaves this Mac.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>The Visualizer’s light moves to what your Mac plays, and the equalizer shapes the music player’s own sound. Nothing is recorded or kept.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>The Tools widget records a voice memo when you start one, and stops when you do. The recording stays on this Mac.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>The Mail and Notes widgets read what those apps show and do what you click, only while they are open. Nothing leaves this Mac.</string>
    <key>NSRemindersFullAccessUsageDescription</key>
    <string>The Reminders widget lists what is due, ticks it off and adds what you type. Nothing leaves this Mac.</string>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>The Photos widget shows the album you choose. Nothing is changed, and nothing leaves this Mac.</string>
</dict>
</plist>
PLIST

identity=${MENISCUS_IDENTITY:-$(security find-identity -v -p codesigning | grep -o '"Apple Development[^"]*"' | head -1 | tr -d '"')}
codesign --force --timestamp=none --sign "${identity:--}" "$app" 2> .build/sign.log || { cat .build/sign.log >&2; exit 1; }
codesign --verify --strict "$app"
echo "Packed $app"
