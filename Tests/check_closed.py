"""Check the last physical trial in read-only mode. No power or UI calls."""
import json
from pathlib import Path
import sys

folder = Path.home() / "Library/Application Support/LidDesk"


def check(condition, message):
    if not condition:
        raise SystemExit("INCOMPLETE " + message)


def read(name):
    path = folder / name
    check(path.exists(), "Missing " + name)
    return json.loads(path.read_text())


def verify():
    last = read("last-closed.json")
    verification = read("verification.json")
    check(last["closed"] and last["state"] == "ended" and last["message"] == "已开盖",
          "No complete close and reopen cycle")
    check(verification["token"] == last["token"], "Trial does not match interaction record")
    check(30 <= verification["closedSeconds"] <= last["closedSeconds"], "Interaction outside trial")
    check(last["finished"] - last["closedSeconds"] - 1 <= verification["at"] <= last["finished"],
          "Timestamp outside trial")
    check(last["lockConfirmed"] and last["device"]["login"] == 3, "Lock not confirmed")
    check(last["device"]["brightness"] > 0 and last["device"]["lid"] == 0, "Panel still dark or closed")
    check(last["device"]["active"] and last["device"]["online"] == 1 and
          last["device"]["screen"] == verification["screen"], "Display changed")
    check(not last["pending"] and last["clearCode"] == 0 and not last["warning"], "Restoration incomplete")
    print("PASS same session and internal panel, closed for", last["closedSeconds"],
          "s, UI accepted input at", verification["closedSeconds"], "s, lock and cleanup confirmed.")
    print("The record complements the Agent's visual check. It cannot verify screenshot content by itself.")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        raise SystemExit("Usage: python3 Tests/check_closed.py")
    verify()
