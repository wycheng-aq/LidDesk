"""Stdio MCP transport, restricted to status, observations and server-owned holds."""

import json
import plistlib
import subprocess
import sys
import threading
from pathlib import Path

MODERN = "2026-07-28"
LEGACY = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
VERSIONS = [MODERN, *LEGACY]
PREFIX = "io.modelcontextprotocol/"
try:
    version = plistlib.loads((Path(__file__).resolve().parents[2] / "Info.plist").read_bytes()).get(
        "CFBundleShortVersionString", "dev"
    )
except OSError:
    version = "dev"
INFO = {"name": "liddesk", "version": version}
CAPS = {"tools": {}}
EMPTY = {"type": "object", "properties": {}, "additionalProperties": False}
TOOLS = [
    {
        "name": "liddesk_status",
        "description": "Read local readiness, mode, safety and anonymized task state.",
        "inputSchema": EMPTY,
        "annotations": {"readOnlyHint": True, "openWorldHint": False},
    },
    {
        "name": "liddesk_report",
        "description": "Read the latest sanitized closed-lid report. Does not capture a screen.",
        "inputSchema": EMPTY,
        "annotations": {"readOnlyHint": True, "openWorldHint": False},
    },
    {
        "name": "liddesk_acquire",
        "description": "Hold this Mac awake for an authorized task on a ventilated, supervised desk. Background requests a lock. Desktop can leave the account unlocked. Release the returned lease when done.",
        "inputSchema": dict(
            EMPTY,
            properties={
                "mode": {
                    "type": "string",
                    "enum": ["background", "desktop", "open"],
                    "default": "background",
                },
                "seconds": {"type": "integer", "minimum": 1, "maximum": 14400, "default": 1800},
            },
        ),
    },
    {
        "name": "liddesk_release",
        "description": "Release one lease issued by this MCP process. Other jobs and manual sessions keep their holds.",
        "inputSchema": dict(EMPTY, properties={"lease": {"type": "string"}}, required=["lease"]),
    },
]


class ToolServer:
    def __init__(self, control):
        self.control = control
        self.owned = set()
        self.guard = threading.Lock()
        self.stop = threading.Event()
        self.legacy = False

    def heartbeat(self):
        while not self.stop.wait(12):
            with self.guard:
                snapshot = set(self.owned)
            for key in snapshot:
                if self.stop.is_set():
                    return
                try:
                    if self.control("renew", lease=key).get("error") == "unknown-lease":
                        with self.guard:
                            self.owned.discard(key)
                except (ValueError, OSError):
                    continue

    def cleanup(self):
        self.stop.set()
        with self.guard:
            snapshot = self.owned.copy()
            self.owned.clear()
        for key in snapshot:
            try:
                self.control("release", lease=key)
            except (ValueError, OSError):
                pass

    def tool(self, name, arguments):
        if not isinstance(arguments, dict):
            raise TypeError
        if name in ("liddesk_status", "liddesk_report") and not arguments:
            return self.control(name[len("liddesk_") :])
        if name == "liddesk_acquire" and set(arguments) <= {"mode", "seconds"}:
            mode = arguments.get("mode", "background")
            seconds = arguments.get("seconds", 1800)
            if (
                mode not in ("desktop", "background", "open")
                or type(seconds) != int
                or not 1 <= seconds <= 14400
            ):
                raise ValueError
            response = self.control("acquire", source="mcp", mode=mode, seconds=seconds)
            if response.get("ok"):
                with self.guard:
                    self.owned.add(response["lease"])
            return response
        if name == "liddesk_release" and set(arguments) == {"lease"}:
            token = arguments["lease"]
            if not isinstance(token, str):
                raise ValueError
            with self.guard:
                if token not in self.owned:
                    return {"ok": False, "error": "not-owned"}
            response = self.control("release", lease=token)
            if response.get("ok") or response.get("error") == "unknown-lease":
                with self.guard:
                    self.owned.discard(token)
            return response
        raise ValueError

    def handle(self, msg):
        if not isinstance(msg, dict):
            msg = {}
        base = {"jsonrpc": "2.0", "id": msg.get("id")}

        def error(code, text, **extra):
            return dict(base, error=dict(code=code, message=text, **extra))

        method = msg.get("method")
        if msg.get("jsonrpc") != "2.0" or not isinstance(method, str):
            return error(-32600, "Invalid request")
        if "id" not in msg:
            return None
        if type(msg["id"]) not in (int, str):
            return error(-32600, "Invalid request")
        params = msg.get("params", {})
        if not isinstance(params, dict) or not isinstance(params.get("_meta", {}), dict):
            return error(-32602, "Invalid params")
        meta = params.get("_meta", {})
        protocol = meta.get(PREFIX + "protocolVersion")
        if method == "initialize":
            self.legacy = True
            v = params.get("protocolVersion")
            return dict(
                base,
                result={
                    "protocolVersion": v if v in LEGACY else LEGACY[0],
                    "serverInfo": INFO,
                    "capabilities": CAPS,
                },
            )
        if protocol is not None and protocol != MODERN:
            return error(
                -32022,
                "Unsupported protocol version",
                data={"supported": VERSIONS, "requested": protocol},
            )
        if (protocol or not self.legacy) and (
            not protocol or not isinstance(meta.get(PREFIX + "clientCapabilities"), dict)
        ):
            return error(-32602, "Missing protocol version or client capabilities")
        if method == "ping":
            result = {}
        elif method == "server/discover":
            result = {"supportedVersions": VERSIONS, "capabilities": CAPS}
        elif method == "tools/list":
            result = {"tools": TOOLS}
        elif method == "tools/call":
            try:
                response = self.tool(params.get("name"), params.get("arguments", {}))
            except (TypeError, ValueError):
                return error(-32602, "Unknown tool or invalid arguments")
            result = {
                "content": [{"type": "text", "text": json.dumps(response, ensure_ascii=False)}],
                "isError": not response.get("ok"),
            }
        else:
            return error(-32601, "Method not found")
        if protocol:
            result["_meta"] = {PREFIX + "serverInfo": INFO}
        return dict(base, result=result)


def serve(control):
    server = ToolServer(control)
    threading.Thread(target=server.heartbeat, daemon=True).start()
    try:
        while True:
            line = sys.stdin.buffer.readline(65537)
            if not line:
                break
            try:
                if len(line) > 65536:
                    return 2
                reply = server.handle(json.loads(line))
            except (ValueError, UnicodeError, RecursionError):
                reply = {
                    "jsonrpc": "2.0",
                    "id": None,
                    "error": {"code": -32700, "message": "Parse error"},
                }
            except (
                OSError,
                TypeError,
                KeyError,
                RuntimeError,
                OverflowError,
                subprocess.SubprocessError,
            ):
                reply = {
                    "jsonrpc": "2.0",
                    "id": None,
                    "error": {"code": -32603, "message": "Internal error"},
                }
            if reply is not None:
                print(json.dumps(reply, ensure_ascii=False), flush=True)
    finally:
        server.cleanup()
    return 0
