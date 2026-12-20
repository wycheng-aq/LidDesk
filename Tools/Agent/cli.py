"""Local LidDesk control. Python 3.9+ and the standard library only."""

import argparse
import errno
import fcntl
import hashlib
import json
import os
import shlex
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONTENTS = HERE.parent.parent
APP = CONTENTS.parent
EXE = CONTENTS / "MacOS" / "LidDesk"
# Isolated interpreter, local modules only. Bytecode must not change the signed app.
sys.path.insert(0, str(HERE))
MODES = ("desktop", "background", "open")
HOOKS = {
    "UserPromptSubmit": "start",
    "PreToolUse": "busy",
    "PostToolUse": "busy",
    "PermissionRequest": "wait",
    "SubagentStart": "childStart",
    "SubagentStop": "childEnd",
    "Stop": "done",
    "Interrupt": "cancel",
    "SessionEnd": "end",
}
CLAUDE = dict(HOOKS, StopFailure="failed", Notification="wait")


def fail(reason):
    return {"ok": False, "error": reason}


def call(op, timeout=5, **fields):
    try:
        p = subprocess.run(
            [EXE, "--bridge"],
            input=json.dumps(dict(fields, op=op)),
            capture_output=True,
            check=False,
            text=True,
            timeout=timeout,
        )
        reply = json.loads(p.stdout)
        if isinstance(reply, dict):
            return reply
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return fail("bridge-unavailable")


def ensure_running():
    # Concurrent launches must not send a reopen event to a running app, since
    # reopening from Finder means "start a manual session".
    state = call("status")
    if state.get("error") != "offline":
        return state
    if APP.name != "LidDesk.app":
        return state
    root = Path.home() / "Library/Application Support/LidDesk"
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    if root.is_symlink() or root.stat().st_uid != os.getuid() or root.stat().st_mode & 0o022:
        return fail("unsafe-directory")
    with os.fdopen(
        os.open(root / "launch.lock", os.O_WRONLY | os.O_CREAT | os.O_NOFOLLOW, 0o600), "wb"
    ) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = call("status")
        if state.get("error") != "offline":
            return state
        p = subprocess.run(
            ["/usr/bin/open", "-g", APP, "--args", "--control-launch"],
            capture_output=True,
            check=False,
            timeout=10,
        )
        if p.returncode:
            return fail("cannot-open-app")
        for _ in range(50):
            time.sleep(0.1)
            state = call("status")
            if state.get("error") != "offline":
                return state
    return fail("launch-timeout")


def control(op, **fields):
    if op == "doctor":
        p = subprocess.run([EXE, "--doctor"], capture_output=True, check=False, text=True, timeout=3)
        return json.loads(p.stdout)
    if op in {"start", "acquire"}:
        host = ensure_running()
        if not host.get("ok"):
            return host
    result = call(op, **fields)
    if result.get("error") == "offline" and op in {"stop", "status"}:
        return {"ok": True, "phase": "offline", "on": False, "ready": False, "recoveryPending": None}
    if op == "report" and result.get("error") == "offline":
        p = subprocess.run(
            [EXE, "--public-report"], text=True, capture_output=True, check=False, timeout=3
        )
        return json.loads(p.stdout)
    if not result.get("ok") or op not in {"start", "acquire", "stop", "release"}:
        return result
    if op == "release" and result.get("active"):
        return result
    stopping = op in {"stop", "release"}
    confirmed = False
    try:
        end = time.monotonic() + 9
        while time.monotonic() < end:
            state = call("status")
            if not state.get("ok"):
                return state
            if stopping:
                if not state.get("on"):
                    if state.get("warning") or state.get("recoveryPending"):
                        return dict(state, ok=False, error="check-recovery")
                    return state
                if op == "release" and state.get("phase") != "stopping":
                    return state
            else:
                if state["ready"]:
                    if op == "acquire":
                        if not call("renew", lease=result["lease"]).get("ok"):
                            return fail("lease-cancelled")
                        confirmed = True
                        return dict(result, mode=state["mode"], ready=True)
                    return state
                if state["phase"] in {"off", "waiting", "stopping"}:
                    return dict(state, ok=False, error="session-unavailable")
            time.sleep(0.12)
        return fail("confirmation-timeout")
    finally:
        if op == "acquire" and not confirmed:
            call("release", lease=result["lease"])


def digest(value):
    if not isinstance(value, str) or not (0 < len(value) <= 512):
        return None
    return hashlib.sha256(value.encode()).hexdigest()[:32]


def hook_fields(source, payload):
    if not isinstance(payload, dict) or source not in ("claude", "codex"):
        return None
    name = payload.get("hook_event_name")
    if not isinstance(name, str):
        return None
    kind = (CLAUDE if source == "claude" else HOOKS).get(name)
    session = digest(payload.get("session_id"))
    if name == "Notification" and payload.get("notification_type") not in (
        "permission_prompt",
        "elicitation_dialog",
    ):
        return None
    if payload.get("tool_name") in ("AskUserQuestion", "ExitPlanMode") and name == "PreToolUse":
        kind = "wait"
    if not session or not kind:
        return None
    clean = {"source": source, "event": kind, "session": session}
    turn = digest(payload.get("turn_id"))
    if turn:
        clean["turn"] = turn
    child = digest(payload.get("agent_id") or payload.get("subagent_id"))
    if child:
        clean["child"] = child
    if kind.startswith("child") and not child:
        return None
    return clean


def hook(source):
    # Never return a decision or model-visible text. Never launch the app.
    event = None
    try:
        raw = sys.stdin.buffer.read(1024 * 1024 + 1)
        payload = json.loads(raw) if len(raw) <= 1024 * 1024 else None
        if isinstance(payload, dict):
            event = payload.get("hook_event_name")
        fields = hook_fields(source, payload)
        if fields:
            call("observe", timeout=0.8, **fields)
    except (ValueError, TypeError, UnicodeError, RecursionError, OSError):
        pass
    if source == "codex" and event in ("Stop", "SubagentStop"):
        print("{}")
    return 0


def config(source):
    # Print a fragment for review. Do not append to a user's unrelated configuration.
    command = shlex.quote(str(HERE / "liddesk"))
    if source == "mcp":
        return {"mcpServers": {"liddesk": {"command": str(HERE / "liddesk"), "args": ["mcp"]}}}
    hooks = CLAUDE if source == "claude" else HOOKS
    return {
        "hooks": {
            name: [
                {"hooks": [{"type": "command", "command": command + " hook " + source, "timeout": 2}]}
            ]
            for name in hooks
        }
    }


def run_job(args):
    job = args.command
    if job and job[0] == "--":
        job = job[1:]
    if not job:
        print("Expected a command after --", file=sys.stderr)
        return 2
    options = {"mode": args.mode} if args.mode else {}
    hold = control("acquire", source="run", seconds=args.seconds, **options)
    if not hold.get("ok"):
        print(json.dumps(hold), file=sys.stderr)
        return 1
    key = hold["lease"]
    old = {}
    child = None

    def relay(signum, frame):
        if child and child.poll() is None:
            child.send_signal(signum)

    try:
        child = subprocess.Popen(job)
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            old[sig] = signal.signal(sig, relay)
        renewed = True
        while True:
            try:
                rc = child.wait(timeout=12)
                return rc if rc >= 0 else 128 - rc
            except subprocess.TimeoutExpired:
                if renewed and not call("renew", lease=key).get("ok"):
                    renewed = False
                    print(
                        "LidDesk hold ended. The job continues under normal power rules.",
                        file=sys.stderr,
                    )
    except OSError as e:
        print(e, file=sys.stderr)
        return 127 if e.errno == errno.ENOENT else 126
    finally:
        for sig, previous in old.items():
            signal.signal(sig, previous)
        reply = control("release", lease=key)
        if not reply.get("ok") and reply.get("error") != "unknown-lease":
            print("Check LidDesk recovery status.", file=sys.stderr)


def watch_job(args):
    # Subscribe to the original process before requesting a hold. No process
    # arguments are read, no signal is sent and a recycled PID is never polled.
    import select
    from contextlib import closing

    pid = args.pid
    if not 1 < pid <= 2147483647 or pid == os.getpid():
        raise ValueError("Choose an existing job from the current account")
    with closing(select.kqueue()) as queue:
        note = select.kevent(
            pid,
            filter=select.KQ_FILTER_PROC,
            flags=select.KQ_EV_ADD | select.KQ_EV_ENABLE | select.KQ_EV_ONESHOT,
            fflags=select.KQ_NOTE_EXIT,
        )
        queue.control([note], 0, 0)
        result = subprocess.run(
            ["/bin/ps", "-p", str(pid), "-o", "uid=,state="],
            text=True,
            capture_output=True,
            check=False,
            timeout=3,
        )
        state = result.stdout.strip().split()
        if (
            len(state) != 2
            or state[0] != str(os.getuid())
            or "Z" in state[1]
            or queue.control(None, 1, 0)
        ):
            raise ValueError("Choose a running job from the current account")
        options = {"mode": args.mode} if args.mode else {}
        hold = control("acquire", source="watch", seconds=args.seconds, **options)
        if not hold.get("ok"):
            print(json.dumps(hold), file=sys.stderr)
            return 1
        token = hold["lease"]

        def end(signum, frame):
            raise KeyboardInterrupt

        old = {sig: signal.signal(sig, end) for sig in (signal.SIGTERM, signal.SIGHUP)}
        try:
            while not queue.control(None, 1, 12):
                if not call("renew", lease=token).get("ok"):
                    print("LidDesk hold ended. The watched job was left alone.", file=sys.stderr)
                    return 1
            return 0
        except KeyboardInterrupt:
            return 130
        finally:
            for sig, previous in old.items():
                signal.signal(sig, previous)
            reply = control("release", lease=token)
            if not reply.get("ok") and reply.get("error") != "unknown-lease":
                print("Check LidDesk recovery status.", file=sys.stderr)


def parser():
    p = argparse.ArgumentParser(
        prog="liddesk",
        description="Manage local MacBook sessions. Only use on a supervised ventilated desk.",
    )
    sub = p.add_subparsers(dest="op", required=True)
    for op, message in [
        ("doctor", "Check this Mac without starting a session"),
        ("status", "Read current state"),
        ("stop", "Stop all sessions and automation"),
        ("report", "Last closed-lid report"),
        ("timeline", "Redacted local activity"),
        ("start", "Start a manual session"),
        ("follow", "End this session after tracked jobs finish"),
        ("acquire", "Request a bounded task hold"),
        ("release", "Release one task hold"),
    ]:
        q = sub.add_parser(op, help=message)
        q.add_argument("--json", action="store_true", help="JSON is also the default")
        if op == "start":
            q.add_argument("--mode", choices=MODES)
            q.add_argument("--minutes", type=int, help="0 for continuous, up to 1440")
            q.add_argument("--idle", type=int, help="Optional input idle limit in minutes")
            q.add_argument("--ac-only", action="store_true", default=None, dest="acOnly")
            q.add_argument("--budget", type=int, help="Battery percentage points, 0–70")
        if op == "acquire":
            q.add_argument(
                "--mode", choices=MODES, help="Use the current session mode or start in background mode"
            )
            q.add_argument("--seconds", type=int, default=1800)
        if op == "release":
            q.add_argument("lease")
    job = sub.add_parser("run", help="Hold while a local command runs, preserving its exit code")
    job.add_argument(
        "--mode", choices=MODES, help="Use the current session mode or start in background mode"
    )
    job.add_argument("--seconds", type=int, default=14400)
    job.add_argument("command", nargs=argparse.REMAINDER)
    watch = sub.add_parser(
        "watch", help="Hold for an existing process until it exits, without changing it"
    )
    watch.add_argument("pid", type=int, help="PID belonging to your current account")
    watch.add_argument(
        "--mode", choices=MODES, help="Use the current session or start in background mode"
    )
    watch.add_argument("--seconds", type=int, default=14400, help="Hard limit in seconds, 1–14400")
    sub.add_parser("mcp", help="Run local stdio MCP tools")
    sub.add_parser("hook", help="Accept a local lifecycle event on stdin").add_argument(
        "source", choices=("codex", "claude")
    )
    sub.add_parser("config", help="Print a fragment without installing it").add_argument(
        "source", choices=("mcp", "codex", "claude")
    )
    phone = sub.add_parser("phone", help="Start a temporary, read-only HTTPS status page")
    phone.add_argument("--bind", required=True, help="Private IPv4 address on this Mac")
    phone.add_argument("--minutes", type=int, default=15)
    return p


def main():
    args = parser().parse_args()
    if args.op == "watch":
        return watch_job(args)
    if args.op == "run":
        return run_job(args)
    if args.op == "mcp":
        from mcp_stdio import serve

        return serve(control)
    if args.op == "phone":
        from phone import serve

        return serve(args.bind, args.minutes, call)
    if args.op == "hook":
        return hook(args.source)
    if args.op == "config":
        print(json.dumps(config(args.source), indent=2))
        return 0
    fields = {k: v for k, v in vars(args).items() if k not in ("op", "json") and v is not None}
    if args.op == "acquire":
        fields["source"] = "cli"
    response = control(args.op, **fields)
    print(json.dumps(response, ensure_ascii=False))
    return 0 if response.get("ok") else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(json.dumps(fail(str(error))), file=sys.stderr)
        raise SystemExit(1)
