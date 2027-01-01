#!/bin/bash
# Builds "build/Day Dot.app".
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
if [ ! -f build/now-playing.dylib ] || [ Sources/NowPlaying/helper.swift -nt build/now-playing.dylib ]; then
  swiftc -O -target "$(uname -m)-apple-macos14.0" -emit-library -o build/now-playing.dylib Sources/NowPlaying/helper.swift &
fi
swift build -c release --product DayDot
wait
app="build/Day Dot.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/icon.iconset
cp "$(swift build -c release --show-bin-path)/DayDot" "$app/Contents/MacOS/DayDot"
[ -f build/AppIcon.icns ] || { swift scripts/icon.swift build/icon.iconset; iconutil -c icns build/icon.iconset -o build/AppIcon.icns; }
cp build/AppIcon.icns build/now-playing.dylib Sources/NowPlaying/now-playing.pl Sources/Logos/*.svg "$app/Contents/Resources/"
codesign --force --sign - "$app/Contents/Resources/now-playing.dylib"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.himrossi.daydot</string>
<key>CFBundleName</key><string>Day Dot</string>
<key>CFBundleExecutable</key><string>DayDot</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
# The hardened runtime stops other programs loading code into the app.
codesign --force --options runtime --sign - "$app"
echo "Built $app"
