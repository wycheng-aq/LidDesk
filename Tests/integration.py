"""End-to-end tests. Requires the simulated app compiled with LD_TEST."""

import json
import os
import subprocess as sp
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
exe = root / ".build/Lab.app/Contents/MacOS/LidDesk"
assert b"lab-data" in exe.read_bytes()


def rpc(op, **fields):
    result = sp.run(
        [exe, "--bridge"],
        input=json.dumps(dict(fields, op=op)),
        text=True,
        capture_output=True,
        check=False,
        timeout=6,
    )
    if not result.stdout:
        raise AssertionError((op, result.returncode, result.stderr[:200]))
    return json.loads(result.stdout)


def wait_for(condition, n=50):
    status = None
    for _ in range(n):
        status = rpc("status")
        if condition(status):
            return status
        time.sleep(0.15)
    raise AssertionError(status)


def inactive(s):
    return s.get("ok") and s["phase"] == "off"


def ready(s):
    return s.get("ready") and s["phase"] == "armed"


def cli(*args, stdin=None):
    return sp.run(
        [exe.parents[1] / "Resources/liddesk/liddesk", *args],
        input=stdin,
        capture_output=True,
        check=False,
        text=True,
        timeout=16,
    )


def test_power():
    def sample(ac, lid=0, active=True):
        path = folder / "next.json"
        path.write_text(json.dumps(dict(ac=ac, acKnown=True, lid=lid, active=active)))
        path.replace(folder / "input.json")

    sample(True)
    time.sleep(0.4)
    assert inactive(rpc("status"))
    assert rpc("start", mode="desktop", minutes=1)["ok"]
    before = wait_for(ready)
    sample(False)
    wait_for(lambda s: ready(s) and not s["ac"])
    sample(False, lid=1)
    wait_for(lambda s: s["phase"] == "closed" and s["ready"])
    sample(True, lid=1)
    time.sleep(1.4)
    sample(True, lid=1, active=False)
    paused = wait_for(lambda s: s["phase"] == "waiting")
    assert paused["on"] and not paused["ready"] and not (folder / "pending.json").exists()
    sample(True)
    resumed = wait_for(ready)
    assert resumed["owner"] == "manual" and 0 < resumed["secondsLeft"] < before["secondsLeft"]
    assert rpc("stop")["ok"]
    wait_for(inactive)
    sample(False)
    time.sleep(0.4)
    assert inactive(rpc("status"))
    print("PASS power transitions keep off, armed, paused and resumed states with original timer")


def test_watch():
    launcher = exe.parents[1] / "Resources/liddesk/liddesk"
    assert cli("watch", "0").returncode != 0
    assert inactive(rpc("status"))
    for cancel in [False, True]:
        child = sp.Popen(["/bin/sleep", "30"])
        watcher = sp.Popen([launcher, "watch", str(child.pid)], stderr=sp.PIPE, text=True)
        try:
            state = wait_for(ready)
            assert state["tasks"][0]["source"] == "watch"
            assert state["mode"] == "background"
            time.sleep(0.4)
            if cancel:
                watcher.terminate()
                assert watcher.wait(timeout=10) == 130
                assert child.poll() is None
            else:
                child.terminate()
                child.wait(timeout=3)
                assert watcher.wait(timeout=10) == 0
            wait_for(inactive)
        finally:
            for proc in (watcher, child):
                if proc.poll() is None:
                    proc.terminate()
                    proc.wait(timeout=6)
    print("PASS existing-process watch, kernel exit event and cancellation without terminating the job")


def test_tools():
    p = cli("run", "--", "/bin/sh", "-c", "echo hello; exit 7")
    assert (p.returncode, p.stdout) == (7, "hello\n"), (p.returncode, p.stdout, p.stderr)
    wait_for(inactive)
    p = cli("run", "--", "/not-a-liddesk-test-binary")
    assert p.returncode == 127, p
    wait_for(inactive)
    client = sp.Popen(
        [exe.parents[1] / "Resources/liddesk/liddesk", "mcp"], stdin=sp.PIPE, stdout=sp.PIPE, text=True
    )

    def request(method, **params):
        msg = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
        print(json.dumps(msg), file=client.stdin, flush=True)
        return json.loads(client.stdout.readline())

    def invoke(name, **arguments):
        data = request("tools/call", name="liddesk_" + name, arguments=arguments)
        return json.loads(data["result"]["content"][0]["text"])

    try:
        meta = {
            "io.modelcontextprotocol/protocolVersion": "2026-07-28",
            "io.modelcontextprotocol/clientCapabilities": {},
        }
        reply = request("server/discover", _meta=meta)
        assert "2026-07-28" in reply["result"]["supportedVersions"]
        assert (
            request("initialize", protocolVersion="2025-11-25")["result"]["protocolVersion"]
            == "2025-11-25"
        )
        assert len(request("tools/list")["result"]["tools"]) == 4
        assert not invoke("status")["on"]
        assert invoke("report")["ok"]
        assert not invoke("release", lease="not-mine")["ok"]
        a = invoke("acquire", mode="background", seconds=180)
        assert a.get("ready"), a
        b = invoke("acquire", seconds=90)
        assert b.get("ready"), b
        assert invoke("release", lease=a["lease"])["ok"]
        assert len(invoke("status")["tasks"]) == 1
    finally:
        client.stdin.close()
        client.wait(timeout=12)
    wait_for(inactive)
    print(
        "PASS CLI forwards return codes, failed exec cleanup, MCP legacy + modern, owner isolation, release on EOF"
    )


def run():
    assert rpc("status").get("error") == "offline"
    proc = sp.Popen([exe, "--control-launch"])
    try:
        wait_for(inactive)
        assert not rpc("start", mode="invalid")["ok"]
        assert not rpc("start", acOnly=True)["ok"]
        assert rpc("start", mode="desktop")["ok"]
        wait_for(ready)
        assert rpc("start")["ok"]
        p = cli("run", "--", "/usr/bin/true")
        assert p.returncode == 0, p
        assert ready(rpc("status")) and rpc("status")["owner"] == "manual"
        p = cli("run", "--mode", "background", "--", "/usr/bin/true")
        assert p.returncode != 0 and "mode-conflict" in p.stderr, p
        assert ready(rpc("status"))
        a = rpc("acquire", source="run", seconds=120)
        assert a["owner"] == "manual"
        assert rpc("release", lease=a["lease"])["ok"]
        assert ready(rpc("status"))
        assert rpc("stop")["ok"]
        wait_for(inactive)
        a = rpc("acquire", source="cli", mode="background", seconds=20)
        wait_for(ready)
        b = rpc("acquire", source="mcp", seconds=20)
        assert rpc("renew", lease=b["lease"])["ok"]
        assert not rpc("acquire", source="cli", mode="desktop", seconds=20)["ok"]
        assert len(rpc("status")["tasks"]) == 2
        assert rpc("release", lease=a["lease"])["ok"]
        assert not rpc("release", lease=a["lease"])["ok"]
        assert ready(rpc("status"))
        assert rpc("release", lease=b["lease"])["ok"]
        wait_for(inactive)
        assert "lease" not in rpc("status") and b["lease"] not in json.dumps(rpc("status"))
        assert rpc("start", mode="open")["ok"]
        wait_for(ready)
        (folder / "input.json").write_text('{"lid":1}')
        wait_for(inactive)
        (folder / "input.json").write_text('{"lid":0}')
        assert not (folder / "pending.json").exists()
        assert not rpc("observe", source="codex", session="f" * 32, event="start")["ok"]
        result = json.loads(cli("doctor").stdout)
        assert result["canStart"] and all(result["checks"].values()), result
        test_power()
        test_watch()
        test_tools()
        events = rpc("timeline")["events"]
        assert any(r["event"] == "manualStop" for r in events)
        assert a["lease"] not in json.dumps(events)
        print(
            "PASS local IPC, two leases, repeated release, manual priority, mode conflicts, open-lid stop, timeline"
        )
    finally:
        proc.terminate()
        proc.wait(timeout=8)


def test_hooks():
    # This fixture is only read in the LD_TEST host.
    (folder / "options.json").write_text(json.dumps({"observe": True}))
    proc = sp.Popen([exe, "--control-launch"])
    try:
        state = wait_for(inactive)
        assert state["agentInput"] == "enabled"
        sensitive = "NEVER-WRITE-THIS-PROMPT"

        def hook(source, event, session, **extra):
            data = {
                "hook_event_name": event,
                "session_id": session,
                "prompt": sensitive,
                "cwd": "/private/" + sensitive,
                "transcript_path": sensitive,
                **extra,
            }
            p = cli("hook", source, stdin=json.dumps(data))
            expected = "{}" if source == "codex" and event in ("Stop", "SubagentStop") else ""
            assert p.returncode == 0 and p.stdout.strip() == expected and not p.stderr, p
            return rpc("status")

        a, b = "session-one-private", "session-two-private"
        assert rpc("start")["ok"]
        wait_for(ready)
        s = hook("codex", "UserPromptSubmit", a, turn_id="new")
        assert s["tasks"][0]["state"] == "working", s
        hook("claude", "UserPromptSubmit", b)
        hook("codex", "SubagentStart", a, turn_id="new", agent_id="child")
        assert rpc("follow")["following"]
        s = hook("codex", "Stop", a, turn_id="new")
        assert len(s["tasks"]) == 2 and s["tasks"][0]["children"] == 1
        hook("claude", "Notification", b, notification_type="permission_prompt")
        s = hook("codex", "SubagentStop", a, turn_id="new", agent_id="child")
        assert s["tasks"][0]["state"] == "done" and s["tasks"][1]["state"] == "waiting", s
        assert s["releaseIn"] == -1 and s["on"]
        s = hook("claude", "StopFailure", b, error="rate_limit")
        assert 110 < s["releaseIn"] <= 120 and s["tasks"][1]["state"] == "failed", s
        s = hook("codex", "UserPromptSubmit", a, turn_id="next")
        assert s["releaseIn"] == -1
        s = hook("codex", "Stop", a, turn_id="new")
        assert s["releaseIn"] == -1 and s["tasks"][0]["state"] == "working"
        assert rpc("stop")["ok"]
        wait_for(inactive)
        s = hook("codex", "PreToolUse", a, turn_id="next")
        assert not s["on"] and not s["automatic"]
        raw = json.dumps(s) + json.dumps(rpc("timeline"))
        raw += "".join(p.read_text() for p in folder.glob("*.json"))
        for text in (a, b, sensitive, "child-private"):
            assert text not in raw
        assert not (folder / "pending.json").exists()
        assert cli("hook", "codex", stdin="malformed").returncode == 0
        print(
            "PASS opt-in Codex and Claude event adapters, children, redaction, waiting, cancellation, grace reset"
        )
    finally:
        proc.terminate()
        proc.wait(timeout=8)


with tempfile.TemporaryDirectory(prefix="ld-", dir="/tmp") as temp:
    folder = Path(temp) / "lab-data"
    folder.mkdir()
    os.environ["LD_TEST_TMP"] = str(folder)
    (folder / "input.json").write_text('{"lid":0}')
    run()
    test_hooks()
