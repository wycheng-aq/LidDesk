#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
export LD_TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/ld-replay-XXXXXXXX")"
trap 'rm -rf "$LD_TEST_TMP"' EXIT
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -DLD_TEST -ISources -ICommon -ITests \
    -framework Cocoa -framework IOKit -framework CoreGraphics Sources/Device.m Sources/Session.m \
    Sources/Link.m Sources/Automation.m Sources/Rules.m Sources/Tasks.m Common/Report.m Tests/Replay.m -o .build/Replay
.build/Replay
