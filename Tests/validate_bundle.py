"""Read-only package audit for the CLI build or an installed LidDesk bundle."""
import json
from pathlib import Path
import plistlib
import subprocess
import sys


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def info(bundle):
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(bundle)], check=True)
    plist = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    require((bundle / "Contents/MacOS" / plist["CFBundleExecutable"]).is_file(), "Missing binary")
    return plist


def validate(app):
    widget = app / "Contents/PlugIns/LidControl.appex"
    host = info(app)
    extension = info(widget)
    require(host["CFBundleIdentifier"] == "io.github.wycheng-aq.LidDesk" and host["LSUIElement"], "Host identity")
    require(extension["CFBundleIdentifier"] == host["CFBundleIdentifier"] + ".Widget", "Extension identity")
    require(extension["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
            "WidgetKit extension point")
    for key in ("CFBundleVersion", "CFBundleShortVersionString", "LSMinimumSystemVersion"):
        require(host[key] == extension[key], "Inconsistent " + key)
    entitlements = subprocess.check_output(
        ["/usr/bin/codesign", "-d", "--entitlements", "-", "--xml", str(widget)], stderr=subprocess.DEVNULL)
    require(plistlib.loads(entitlements) == {"com.apple.security.app-sandbox": True},
            "Unexpected widget entitlements")
    executable = widget / "Contents/MacOS" / extension["CFBundleExecutable"]
    symbols = subprocess.check_output(["/usr/bin/nm", str(executable)], text=True)
    require("_NSExtensionMain" in symbols, "Missing extension entry point")
    action_file = widget / "Contents/Resources/Metadata.appintents/extract.actionsdata"
    metadata = json.loads(action_file.read_text())
    require(set(metadata["actions"]) == {"ChangeLidDesk"}, "Unexpected set of intents")
    action = metadata["actions"]["ChangeLidDesk"]
    require(action["mangledTypeName"] + "Mn" in symbols and action["systemProtocols"] ==
            ["com.apple.link.systemProtocol.SetValue"], "Intent metadata out of sync")
    require(not action["isDiscoverable"] and not action["openAppWhenRun"], "Unexpected launch policy")
    parameter, = action["parameters"]
    require(parameter["name"] == "value" and not parameter["isOptional"] and
            parameter["valueType"]["primitive"]["wrapper"]["typeIdentifier"] == 1,
            "Control must set a nonoptional Boolean")
    helper = app.with_name("LidDesk Switch.app")
    if helper.exists():
        require(info(helper)["CFBundleIdentifier"] == host["CFBundleIdentifier"] + ".Switch",
                "Switch identity")
    print("PASS signed LidDesk", host["CFBundleShortVersionString"], "and native sandboxed SetValueIntent")


if __name__ == "__main__":
    validate(Path(sys.argv[1]) if len(sys.argv) > 1 else
             Path(__file__).resolve().parents[1] / ".build/LidDesk.app")
