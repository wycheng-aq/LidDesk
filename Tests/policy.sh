#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
export LD_TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/ld-policy-XXXXXXXX")"
trap 'rm -rf "$LD_TEST_TMP"' EXIT
clang -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -DLD_TEST -ISources -ICommon \
  -framework Cocoa -framework IOKit -framework CoreGraphics \
  Sources/Device.m Sources/Session.m Common/Report.m Tests/Policy.m -o .build/PolicyTests
.build/PolicyTests
