#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/previews
clang -Wall -Werror -fobjc-arc -ICommon -ICheck -framework Cocoa -framework UniformTypeIdentifiers \
    Common/*.m Check/Trial.m Tests/Trials.m -o .build/TrialTests
.build/TrialTests .build/previews/trial.png
if nm -u ".build/LidDesk Check.app/Contents/MacOS/LidDeskCheck" | grep -E 'IOPMAssertion|IOConnectCall|CGEventPost|CGDisplayCreateImage'; then
    echo "Unexpected power or input API in standalone checker" >&2
    exit 1
fi
