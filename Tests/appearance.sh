#!/bin/sh
# Run after build.sh. No real window is shown and no power settings are touched.
set -eu
cd "$(dirname "$0")/.."
p=.build/AppearanceTests.app/Contents
mkdir -p "$p/MacOS" .build/previews
cp -R .build/LidDesk.app/Contents/Resources "$p/"
cp .build/LidDesk.app/Contents/Info.plist "$p/"
plutil -replace CFBundleIdentifier -string test.LidDesk.Offscreen "$p/Info.plist"
clang -Wall -Werror -fobjc-arc -DLD_TEST -ISources -ICommon -ITests -framework Cocoa -framework IOKit \
    -framework CoreGraphics -framework UniformTypeIdentifiers -framework CoreWLAN Common/*.m $(find Sources -maxdepth 1 -name '*.m' ! -name 'App.m' ! -name 'main.m') Tests/Appearance.m \
    -o "$p/MacOS/LidDesk"
for lang in en zh-Hans; do
    LD_TEST_TMP="$PWD/.build/previews" "$p/MacOS/LidDesk" "$PWD/.build/previews/$lang" -AppleLanguages "($lang)"
done
