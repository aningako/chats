#!/bin/bash
# Build Chats.app and install it to ~/Applications.  Created by aning with the help of Claude.
set -e; cd "$(dirname "$0")"
APP=build/Chats.app; rm -rf build; mkdir -p $APP/Contents/{MacOS,Resources}
swift icon.swift && mv icon-1024.png ../assets/icon-1024.png
swift gen-sounds.swift && cp receive.wav send.wav ../assets/ && mv receive.wav send.wav $APP/Contents/Resources/ && python3 ../tools/gen-theme.py && cp ../assets/panic.js ../assets/crt.js ../assets/theme.js ../assets/crt-off.wav ../assets/crt-on.wav ../assets/panic-on.wav ../assets/panic-off.wav $APP/Contents/Resources/
mkdir -p build/Chats.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s ../assets/icon-1024.png --out build/Chats.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) ../assets/icon-1024.png --out build/Chats.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/Chats.iconset -o $APP/Contents/Resources/Chats.icns
# universal binary: Intel + Apple Silicon
swiftc -O -target x86_64-apple-macos12 main.swift -o build/Chats-x86_64
swiftc -O -target arm64-apple-macos12 main.swift -o build/Chats-arm64
lipo -create build/Chats-x86_64 build/Chats-arm64 -output $APP/Contents/MacOS/Chats
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Chats</string>
  <key>CFBundleDisplayName</key><string>Chats</string>
  <key>CFBundleIdentifier</key><string>com.aning.chats</string>
  <key>CFBundleExecutable</key><string>Chats</string>
  <key>CFBundleIconFile</key><string>Chats</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.4.10</string>
  <key>CFBundleVersion</key><string>11</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>For video calls.</string>
  <key>NSMicrophoneUsageDescription</key><string>For voice and video calls.</string>
  <key>NSHumanReadableCopyright</key><string>Created by aning with the help of Claude</string>
</dict></plist>
PL
codesign --force --deep -s - $APP
mkdir -p ~/Applications; rm -rf ~/Applications/Chats.app; cp -R $APP ~/Applications/
echo "installed ~/Applications/Chats.app"
VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" $APP/Contents/Info.plist)
ditto -c -k --keepParent $APP build/Chats-mac-v$VER.zip && echo "release zip: mac/build/Chats-mac-v$VER.zip"
