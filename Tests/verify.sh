#!/bin/sh
# Non-interactive verification. No real lid control or login actions.
# The network test binds an ephemeral port on 127.0.0.1 only.
set -eu
cd "$(dirname "$0")/.."
sh build.sh
python3 Tests/validate_bundle.py
python3 Tests/localization.py
python3 Compatibility/index.py --check
sh Tests/trials.sh
sh Tests/tasks.sh
sh Tests/policy.sh
sh Tests/replay.sh
sh Tests/appearance.sh
sh test.sh
sh Tests/integration.sh
/usr/bin/python3 -I -B Tests/phone.py
codesign --verify --strict --deep .build/LidDesk.app
