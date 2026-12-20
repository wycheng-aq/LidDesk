#!/bin/sh
# Run the UI on an isolated fake battery, display, lock and lid. No real power calls.
set -eu
cd "$(dirname "$0")/.."
app=.build/LidDeskLab.app
mkdir -p "$app/Contents/MacOS" .build/lab-data
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wycheng-aq.LidDeskLab</string>
<key>CFBundleExecutable</key><string>LidDeskLab</string>
<key>CFBundleName</key><string>LidDeskLab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -DLD_TEST -ISources -ICommon \
    -framework Cocoa -framework IOKit -framework CoreGraphics -framework UniformTypeIdentifiers -framework CoreWLAN Common/*.m \
    Sources/*.m Tests/Scenario.m -o "$app/Contents/MacOS/LidDeskLab"
mkdir -p "$app/Contents/Resources"
cp -R Resources/*.lproj "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo '{"lid":0}' > .build/lab-data/input.json
open --env LD_TEST_TMP="$PWD/.build/lab-data" "$app"
