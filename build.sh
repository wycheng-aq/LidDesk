#!/bin/sh
set -eu
cd "$(dirname "$0")"
copy_localizations() {
    mkdir -p "$1/Contents/Resources"
    cp LICENSE "$1/Contents/Resources/"
    for locale in Resources/*.lproj; do
        plutil -lint -s "$locale/Localizable.strings"
        cp -R "$locale" "$1/Contents/Resources/"
    done
}
app=.build/LidDesk.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/LidDesk.iconset
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wycheng-aq.LidDesk</string>
<key>CFBundleExecutable</key><string>LidDesk</string>
<key>CFBundleName</key><string>LidDesk</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIconFile</key><string>LidDesk</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ ! -f "$app/Contents/Resources/LidDesk.icns" ] || [ Tools/Icon.swift -nt "$app/Contents/Resources/LidDesk.icns" ]; then
    swift Tools/Icon.swift .build/LidDesk.iconset
    iconutil -c icns .build/LidDesk.iconset -o "$app/Contents/Resources/LidDesk.icns"
fi
widget="$app/Contents/PlugIns/LidControl.appex"
mkdir -p "$widget/Contents/MacOS"
cat > "$widget/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wycheng-aq.LidDesk.Widget</string>
<key>CFBundleExecutable</key><string>LidControl</string>
<key>CFBundleName</key><string>LidControl</string>
<key>CFBundleDisplayName</key><string>LidDesk</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
PLIST
swiftc -parse-as-library -module-name LidControl -application-extension -target arm64-apple-macosx26.0 \
    -warnings-as-errors -Xcc -DLD_WIDGET -import-objc-header Control/LiveState.h Widget/Control.swift \
    -Xlinker -e -Xlinker _NSExtensionMain -o .build/Widget.bin
mv .build/Widget.bin "$widget/Contents/MacOS/LidControl"
python3 Widget/metadata.py "$widget"
copy_localizations "$widget"
codesign --force --sign - --entitlements Widget/Control.entitlements "$widget"

set --
for file in Sources/*.m Common/*.m; do
    set -- "$@" ".build/$(basename "$file" .m).o"
    clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -O2 -ICommon -arch arm64 \
        -mmacosx-version-min=26.0 -c "$file" -o ".build/$(basename "$file" .m).o"
done
swiftc -warnings-as-errors -target arm64-apple-macosx26.0 -parse-as-library Control/Reload.swift \
    -framework Cocoa -framework IOKit -framework CoreGraphics \
    -framework UniformTypeIdentifiers -framework CoreWLAN -framework CoreAudio "$@" -o .build/LidDesk.bin
mv .build/LidDesk.bin "$app/Contents/MacOS/LidDesk"
copy_localizations "$app"
mkdir -p "$app/Contents/Resources/liddesk" "$app/Contents/Resources/Agent"
cp Agent/Integration.html "$app/Contents/Resources/"
cp -R Agent/liddesk "$app/Contents/Resources/Agent/"
cp bin/liddesk Tools/Agent/*.py Tools/Agent/phone.html "$app/Contents/Resources/liddesk"/
chmod 755 "$app/Contents/Resources/liddesk"/liddesk
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

control=".build/LidDesk Switch.app"
mkdir -p "$control/Contents/MacOS" "$control/Contents/Resources" .build/Switch.iconset
cat > "$control/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.wycheng-aq.LidDesk.Switch</string>
<key>CFBundleExecutable</key><string>LidDeskSwitch</string>
<key>CFBundleName</key><string>LidDesk Switch</string>
<key>CFBundleDisplayName</key><string>LidDesk Switch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIconFile</key><string>Switch</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ ! -f "$control/Contents/Resources/Switch.icns" ] || [ Tools/Icon.swift -nt "$control/Contents/Resources/Switch.icns" ]; then
    swift Tools/Icon.swift .build/Switch.iconset --switch
    iconutil -c icns .build/Switch.iconset -o "$control/Contents/Resources/Switch.icns"
fi
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -O2 -arch arm64 -mmacosx-version-min=26.0 \
    -framework Cocoa Control/Switch.m -o .build/Switch.bin
mv .build/Switch.bin "$control/Contents/MacOS/LidDeskSwitch"
copy_localizations "$control"
codesign --force --sign - "$control"
codesign --verify --strict "$control"
sh Check/build.sh
