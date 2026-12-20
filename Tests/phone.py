"""Loopback only. Test the TLS endpoint using its generated certificate as a pin."""

import http.client
import json
import ssl
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools" / "Agent"))
from phone import Phone, snapshot, valid_address

for bad in (
    "0.0.0.0",
    "::1",
    "224.1.2.3",
    "127.0.0.2",
    "8.8.8.8",
    "10.0.0.1\n",
    "192.0.2.1",
    "172.32.0.1",
):
    assert not valid_address(bad), bad
for good in ("127.0.0.1", "10.0.1.1", "192.168.1.1", "172.31.255.254"):
    assert valid_address(good), good
for bind, minutes in (("0.0.0.0", 1), ("127.0.0.1", 0), ("127.0.0.1", 61)):
    try:
        Phone(bind, minutes, lambda *a: None)
    except ValueError:
        pass
    else:
        raise AssertionError("Unrestricted listener")
calls = []


def read(op, timeout):
    assert op == "status"
    calls.append(op)
    return {
        "ok": True,
        "phase": "closed",
        "ready": True,
        "mode": "desktop",
        "battery": 75,
        "batteryC": 29.75,
        "closedSeconds": 65,
        "lid": 1,
        "ac": True,
        "triggers": ["secret"],
        "lease": "secret",
        "tasks": [{"state": "working", "id": "secret"}, {"state": "waiting"}],
    }


assert snapshot({"phase": "closed", "mode": "secret", "ok": True, "tasks": "secret"})["mode"] is None
assert snapshot({"phase": "secret", "ok": True}) == {"phase": "offline"}
with Phone("127.0.0.1", 1, read) as server:

    def request(path="/", method="GET", headers=None, body=None):
        ctx = ssl.create_default_context(cadata=server.pem)
        conn = http.client.HTTPSConnection("127.0.0.1", server.server_port, context=ctx, timeout=6)
        try:
            conn.request(method, path, headers=headers or {}, body=body)
            r = conn.getresponse()
            return r.status, r.read(), dict(r.getheaders())
        finally:
            conn.close()

    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    try:
        pin = server.pin
        code, body, headers = request()
        assert code == 200 and pin.encode() not in body and b"__NONCE__" not in body
        assert (
            headers["Cache-Control"] == "no-store"
            and "frame-ancestors 'none'" in headers["Content-Security-Policy"]
        )
        assert request("/status")[0] == 401 and not calls
        assert request("/status", headers={"Host": "example.com"})[0] == 403
        assert request("/status?pin=" + pin)[0] == 404
        assert (
            request("/pair", "POST", {"Origin": "https://example.com", "X-LidDesk": "pair"}, pin)[0]
            == 403
        )
        assert request("/pair", "POST", {"Origin": server.url}, pin)[0] == 403
        h = {"Origin": server.url, "X-LidDesk": "pair"}
        assert request("/pair", "POST", h, "xxxxxxxxxx")[0] == 403
        code, _, headers = request("/pair", "POST", h, pin)
        assert code == 204
        cookie = headers["Set-Cookie"]
        assert all(k in cookie for k in ["Secure", "HttpOnly", "SameSite=Strict", "Path=/"])
        assert request("/pair", "POST", h, pin)[0] == 403
        auth = {"Cookie": cookie.split(";")[0]}
        status, data, _ = request("/status", headers=auth)
        assert status == 200 and b"secret" not in data, (status, data)
        state = json.loads(data)
        assert state["working"] == 1 and state["waiting"] == 1 and state["unknown"] == 0
        assert request("/stop", "POST", auth)[0] == 403
        assert request("/timeline", headers=auth)[0] == 404
        assert request("/status", headers={"Cookie": "__Host-liddesk=wrong"})[0] == 401
        assert calls == ["status"]
        server.wall = 0
        assert server.remaining() == 0 and not server.pair("127.0.0.1", pin.encode())
    finally:
        server.shutdown()
        t.join(timeout=2)
print(
    "PASS phone on loopback, verified TLS, single pairing, expiry, host and origin checks, read-only redaction"
)
