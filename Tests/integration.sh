#!/bin/sh
# Run IPC and agent integration tests only with a simulated isolated app.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
p=.build/Lab.app/Contents
mkdir -p "$p/MacOS" "$p/Resources"
cp -R Resources/*.lproj "$p/Resources/"
python3 - <<'GEN'
import plistlib
from pathlib import Path
x=Path('.build/Lab.app/Contents/Info.plist')
x.write_bytes(plistlib.dumps({'CFBundleIdentifier':'test.liddesk.Lab','CFBundleName':'LidDesk Lab','CFBundleExecutable':'LidDesk','CFBundlePackageType':'APPL','CFBundleDevelopmentRegion':'en','LSUIElement':True}))
GEN
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -DLD_TEST -ISources -ICommon -IControl -ITests \
    -framework Cocoa -framework IOKit -framework CoreGraphics -framework UniformTypeIdentifiers -framework CoreWLAN \
    Sources/*.m Common/*.m Tests/Scenario.m -o "$p/MacOS/LidDesk"

mkdir -p "$p/Resources/liddesk"
cp bin/liddesk Tools/Agent/*.py Tools/Agent/phone.html "$p/Resources/liddesk"/
chmod 755 "$p/Resources/liddesk"/liddesk
python3 Tests/integration.py
