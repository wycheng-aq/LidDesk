#!/bin/sh
# Standalone measurement tool. Do not link Sources/Device.m or any power control.
set -eu
cd "$(dirname "$0")/.."
p=".build/LidDesk Check.app/Contents"
mkdir -p "$p/MacOS" "$p/Resources"
cat > "$p/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wycheng-aq.LidDesk.Check</string>
<key>CFBundleExecutable</key><string>LidDeskCheck</string>
<key>CFBundleName</key><string>LidDesk Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleIconFile</key><string>LidDesk</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
PLIST
cp -R Resources/*.lproj "$p/Resources/"
cp LICENSE "$p/Resources/"
if [ -f .build/LidDesk.app/Contents/Resources/LidDesk.icns ]; then cp .build/LidDesk.app/Contents/Resources/LidDesk.icns "$p/Resources/"; fi
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -O2 -arch arm64 -mmacosx-version-min=26.0 \
    -ICommon -framework Cocoa -framework IOKit -framework CoreGraphics -framework UniformTypeIdentifiers \
    Common/Cards.m Common/Report.m Check/Trial.m Check/main.m -o .build/Check.bin
mv .build/Check.bin "$p/MacOS/LidDeskCheck"
codesign --force --sign - ".build/LidDesk Check.app"
codesign --verify --strict --deep ".build/LidDesk Check.app"
