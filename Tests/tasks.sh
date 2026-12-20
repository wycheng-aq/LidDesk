#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
clang -fobjc-arc -Wall -Werror -DLD_TEST -ISources -framework Cocoa \
  Sources/Rules.m Sources/Tasks.m Tests/TaskTests.m -o .build/TaskTests
.build/TaskTests
