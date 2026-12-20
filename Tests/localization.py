"""Check bundled UI translations, including messages read from older session journals."""

import json
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
host = Path(sys.argv[1]) if len(sys.argv) > 1 else root / ".build/LidDesk.app"
targets = [host, host / "Contents/PlugIns/LidControl.appex", host.with_name("LidDesk Switch.app")]
if host.with_name("LidDesk Check.app").exists():
    targets.append(host.with_name("LidDesk Check.app"))
keys = {"On", "Off", "Enabled", "。"}
for directory in ["Sources", "Widget", "Control", "Check", "Common"]:
    for path in (root / directory).glob("*"):
        if path.suffix not in {".swift", ".m", ".h"}:
            continue
        # Clang-format may split one Objective-C string literal across lines.
        text = path.read_text()
        if path.suffix in {".m", ".h"}:
            text = re.sub(r'"[ \t]*\n\s*@"', "", text)
        for key in re.findall(r'"([^"\n]*[\u4e00-\u9fff][^"\n]*)"', text):
            if not key.endswith(" (0x"):
                keys.add(key.replace("\\n", "\n"))

for lang in ["en", "zh-Hans"]:
    rel = Path(lang + ".lproj") / "Localizable.strings"
    source = root / "Resources" / rel
    data = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", source]))
    if keys - data.keys():
        sys.exit(f"{lang} missing strings: {keys - data.keys()}")
    for key, value in data.items():
        if not value or (lang == "en" and re.search(r"[\u4e00-\u9fff]", value)):
            sys.exit(f"{lang} missing translation for {key!r}")
        if re.findall(r"%(?:@|08x|%)", key) != re.findall(r"%(?:@|08x|%)", value):
            sys.exit(f"{lang} format mismatch for {key!r}")
    for bundle in targets:
        if (bundle / "Contents/Resources" / rel).read_bytes() != source.read_bytes():
            sys.exit(f"Stale {lang} resources in {bundle}")
    print(f"PASS {lang}: {len(data)} strings in {len(targets)} bundles")
