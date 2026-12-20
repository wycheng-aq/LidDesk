"""Opt-in live test. Keep the Mac open. Launch the installed pair via Launch Services."""
import json
from pathlib import Path
import subprocess
import time

folder = Path.home() / "Applications"
helper = folder / "LidDesk Switch.app"
host = folder / "LidDesk.app/Contents/MacOS/LidDesk"
record = Path.home() / "Library/Application Support/LidDesk/pending.json"


def status():
    return json.loads(subprocess.check_output([host, "--status"]))


def check(value, why):
    if not value:
        raise RuntimeError(why)


def launch():
    subprocess.run(["/usr/bin/open", "-W", helper], check=True, timeout=10)


def wait_for(predicate, message):
    end = time.monotonic() + 6
    while time.monotonic() < end:
        if predicate():
            return
        time.sleep(0.15)
    raise RuntimeError(message)


initial = status()
check(initial["preflight"] == "ok" and not initial["pending"], "Not ready or another session is active")
launch()
wait_for(lambda: record.exists() and status()["controlOn"], "Could not confirm active session")
token = json.loads(record.read_text())["token"]
active = status()
check(active["pending"] and active["sameBoot"], "Missing active journal")
check(active["device"]["lid"] == 0, "Test requires open lid")
print("PASS started using the installed switch")
launch()
wait_for(lambda: not record.exists() and not status()["controlOn"] and
         status()["last"].get("token") == token, "Check restoration")
ended = status()
check(not ended["pending"] and ended["last"]["message"] == "手动结束", "Expected manual stop")
check(ended["last"]["clearCode"] == 0 and not ended["last"]["warning"], "Unexpected cleanup result")
check(ended["device"]["sleepDisabled"] == 0, "Unexpected power settings")
assertions = subprocess.check_output(["/usr/bin/pmset", "-g", "assertions"])
check(b"(LidDesk):" not in assertions, "Unreleased idle assertion")
check(ended["lastClosed"] == initial["lastClosed"], "An open-lid switch changed the physical trial")
print("PASS stopped same session, released assertions, no pending recovery")
