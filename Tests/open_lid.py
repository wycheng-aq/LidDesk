"""Opt-in three-second IOKit test on a real, open Mac. No lock or dim calls while open."""
import json
import pathlib
import subprocess
import sys
import time

app = pathlib.Path(__file__).resolve().parents[1] / ".build/LidDesk.app/Contents/MacOS/LidDesk"


def read_status():
    return json.loads(subprocess.check_output([app, "--status"]))


def assertions():
    return [line for line in subprocess.check_output(
        ["/usr/bin/pmset", "-g", "assertions"], encoding="utf-8", errors="replace"
    ).splitlines() if "(LidDesk):" in line]


def check(condition, why):
    if not condition:
        raise SystemExit(why)


def exercise(mode):
    before = read_status()
    check(before["preflight"] == "ok" and not before["pending"] and not assertions(),
          "Cancelled: not ready or an existing LidDesk session is running")
    with subprocess.Popen([app, "--probe"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as process:
        line = process.stdout.readline()
        event = json.loads(line)
        check(event["state"] == "armed", line)
        active = assertions()
        check(all(any(k in line for line in active) for k in
                  ("PreventUserIdleSystemSleep", "PreventUserIdleDisplaySleep")),
              "Both assertions must be present")
        record = read_status()
        check(record["pending"] and record["device"]["sleepDisabled"] == 0, "Unexpected power state")
        if mode == "supervisor":
            process.kill()
        if mode == "worker":
            import os
            import signal
            pid = int(subprocess.check_output(["/usr/bin/pgrep", "-P", str(process.pid), "-x", "LidDesk"]))
            cmd = subprocess.check_output(["/bin/ps", "-p", str(pid), "-o", "command="], text=True)
            check("--worker " + event["token"] in cmd, "Worker ID mismatch")
            os.kill(pid, signal.SIGKILL)
        _, detail = process.communicate(timeout=20)
        if mode == "timeout":
            check(process.returncode == 0, "Probe failed: " + detail)
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        after = read_status()
        if not after["pending"] and not assertions() and after["last"].get("token") == event["token"]:
            break
        time.sleep(0.1)
    else:
        raise SystemExit("Unconfirmed restoration: check the app immediately")
    for key in ("screen", "online", "width", "height", "lid", "login", "sleepDisabled", "active"):
        check(before["device"][key] == after["device"][key], "Device state changed: " + key)
    last = after["last"]
    check(not last["pending"] and last["clearCode"] == 0 and not last["warning"], str(last))
    check(last["message"] == {"timeout": "计时结束", "worker": "已尝试异常恢复",
        "supervisor": "主程序退出或连接中断"}[mode], "Unexpected exit reason")
    print(f"PASS {mode} • {last['message']} • same panel, no assertions or pending recovery", flush=True)


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--faults"]):
        raise SystemExit("Usage: python3 Tests/open_lid.py [--faults]")
    exercise("timeout")
    if "--faults" in sys.argv:
        exercise("supervisor")
        exercise("worker")
