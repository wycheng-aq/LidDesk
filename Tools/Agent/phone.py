"""A foreground, single-phone status view. Only an explicit command opens a port."""

import hashlib
import ipaddress
import json
import math
import secrets
import ssl
import subprocess
import tempfile
import threading
import time
from http.cookies import CookieError, SimpleCookie
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from socketserver import ThreadingMixIn

PRIVATE = tuple(ipaddress.ip_network(v) for v in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
PHASES = ("starting", "armed", "closing", "closed", "restoring", "waiting", "stopping", "off")
COOKIE = "__Host-liddesk"
HTML = Path(__file__).with_name("phone.html")


def valid_address(value):
    try:
        address = ipaddress.IPv4Address(value)
    except ValueError:
        return False
    return str(address) == value and (
        value == "127.0.0.1" or any(address in subnet for subnet in PRIVATE)
    )


def snapshot(state):
    """Rebuild a tiny response. Never forward identifiers, arbitrary strings or task details."""
    if not isinstance(state, dict) or not state.get("ok") or state.get("phase") not in PHASES:
        return {"phase": "offline"}

    def number(key, low, high):
        v = state.get(key)
        return v if type(v) in (float, int) and low <= v <= high and math.isfinite(v) else None

    jobs = state.get("tasks", [])
    if not isinstance(jobs, list):
        jobs = []
    counts = {
        k: sum(isinstance(j, dict) and j.get("state") == k for j in jobs[:96])
        for k in ("working", "waiting", "unknown")
    }
    return dict(
        phase=state["phase"],
        mode=state["mode"] if state.get("mode") in ("desktop", "open", "background") else None,
        ready=state.get("ready") is True,
        lid=number("lid", 0, 1),
        battery=number("battery", 0, 100),
        ac=state["ac"] if type(state.get("ac")) is bool else None,
        batteryC=number("batteryC", 1, 100),
        closedSeconds=number("closedSeconds", 0, 31536000),
        warning=bool(state.get("warning") or state.get("recoveryPending")),
        **counts,
    )


def certificate(bind):
    # The temporary key is loaded into this process and removed before listening.
    with tempfile.TemporaryDirectory(prefix="liddesk-view-") as folder:
        folder = Path(folder)
        cert, key, config = (folder / name for name in ("cert.pem", "key.pem", "cert.cnf"))
        ca, ca_key, csr = (folder / name for name in ("ca.pem", "ca-key.pem", "cert.csr"))
        config.write_text(
            "[req]\nprompt=no\ndistinguished_name=dn\n"
            "[dn]\nCN=LidDesk local status\n"
            "[issuer]\nbasicConstraints=critical,CA:TRUE,pathlen:0\n"
            "keyUsage=critical,keyCertSign\nsubjectKeyIdentifier=hash\n"
            "[server]\nbasicConstraints=critical,CA:FALSE\n"
            "subjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid,issuer\n"
            "keyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n"
            f"subjectAltName=IP:{bind}\n"
        )

        def openssl(*args):
            result = subprocess.run(
                ["/usr/bin/openssl", *args],
                capture_output=True,
                check=False,
                timeout=12,
                env={"PATH": "/usr/bin:/bin"},
            )
            if result.returncode:
                raise OSError("Could not create the temporary HTTPS certificate")

        options = ["req", "-newkey", "rsa:2048", "-nodes", "-sha256", "-config", config]
        openssl(
            *options,
            "-x509",
            "-days",
            "1",
            "-extensions",
            "issuer",
            "-subj",
            "/CN=LidDesk temporary issuer",
            "-keyout",
            ca_key,
            "-out",
            ca,
        )
        openssl(*options, "-new", "-keyout", key, "-out", csr)
        openssl(
            "x509",
            "-req",
            "-in",
            csr,
            "-out",
            cert,
            "-days",
            "1",
            "-sha256",
            "-set_serial",
            str(secrets.randbits(120) + 1),
            "-CA",
            ca,
            "-CAkey",
            ca_key,
            "-extfile",
            config,
            "-extensions",
            "server",
        )
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(str(cert), str(key))
        pem = cert.read_text()
        fp = hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).hexdigest().upper()
        return context, ca.read_text(), ":".join(fp[i : i + 2] for i in range(0, len(fp), 2))


class Phone(ThreadingMixIn, HTTPServer):
    daemon_threads = True
    allow_reuse_address = False

    def __init__(self, bind, minutes, read):
        if not valid_address(bind) or type(minutes) != int or not 1 <= minutes <= 60:
            raise ValueError("Use one local RFC 1918 IPv4 address or 127.0.0.1, for 1 to 60 minutes")
        self.context, self.pem, self.fingerprint = certificate(bind)
        self.read = read
        self.page = HTML.read_text()
        self.attempts = 6
        self.pin = f"{secrets.randbelow(10**10):010d}"
        self.token = secrets.token_urlsafe(32)
        self.paired = None
        self.guard = threading.Lock()
        self.slots = threading.BoundedSemaphore(6)
        self.last = 0
        self.cached = None
        super().__init__((bind, 0), Handler)
        self.host = f"{bind}:{self.server_port}"
        self.url = "https://" + self.host
        self.timeout = 0.5
        self.end = time.monotonic() + minutes * 60
        self.wall = time.time() + minutes * 60

    def remaining(self):
        return max(0, math.ceil(min(self.end - time.monotonic(), self.wall - time.time())))

    def pair(self, ip, code):
        with self.guard:
            if self.paired or self.attempts <= 0 or not self.remaining():
                return False
            self.attempts -= 1
            if not secrets.compare_digest(code, self.pin.encode("ascii")):
                return False
            self.paired = ip
            self.pin = ""
            return True

    def status(self):
        with self.guard:
            if self.cached is None or time.monotonic() - self.last >= 1:
                try:
                    self.cached = snapshot(self.read("status", timeout=2))
                except (OSError, ValueError, subprocess.TimeoutExpired):
                    self.cached = {"phase": "offline"}
                self.last = time.monotonic()
            return dict(self.cached, expiresIn=self.remaining())

    def verify_request(self, request, address):
        return valid_address(address[0]) and self.remaining() > 0

    def process_request(self, request, address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, address)
        except Exception:
            self.slots.release()
            raise

    def process_request_thread(self, request, address):
        try:
            request.settimeout(4)
            with self.context.wrap_socket(request, server_side=True) as conn:
                self.finish_request(conn, address)
        except (OSError, ssl.SSLError):
            pass
        finally:
            request.close()
            self.slots.release()

    def handle_error(self, request, address):
        # No peer addresses, cookies, request lines or payloads in a log.
        pass


class Handler(BaseHTTPRequestHandler):
    server_version = "LidDesk"
    sys_version = ""

    def log_message(self, *args):
        pass

    def send_error(self, code, *args, **kwargs):
        self.reply(code, b"")

    def reply(self, code, content=b"", mime="text/plain", cookie=None, nonce=None):
        self.close_connection = True
        self.send_response(code)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        policy = "default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'"
        if nonce:
            policy += f"; script-src 'nonce-{nonce}'; style-src 'nonce-{nonce}'; connect-src 'self'"
        self.send_header("Content-Security-Policy", policy)
        if cookie:
            self.send_header("Set-Cookie", cookie)
        self.end_headers()
        if content:
            self.wfile.write(content)

    def valid(self):
        return (
            self.headers.get_all("Host") == [self.server.host]
            and self.headers.get("Sec-Fetch-Site", "none") in ("none", "same-origin")
            and self.headers.get("Origin", self.server.url) == self.server.url
            and self.server.remaining() > 0
        )

    def authorized(self):
        if self.server.paired != self.client_address[0]:
            return False
        cookies = SimpleCookie()
        try:
            cookies.load(self.headers.get("Cookie", ""))
            return secrets.compare_digest(cookies[COOKIE].value, self.server.token)
        except (KeyError, CookieError, TypeError):
            return False

    def do_GET(self):
        if not self.valid():
            return self.reply(403)
        if self.path == "/":
            nonce = secrets.token_urlsafe(18)
            return self.reply(
                200, self.server.page.replace("__NONCE__", nonce).encode(), "text/html", nonce=nonce
            )
        if self.path != "/status":
            return self.reply(404)
        if not self.authorized():
            return self.reply(401)
        data = self.server.status()
        if not self.server.remaining():
            return self.reply(410)
        self.reply(200, json.dumps(data).encode(), "application/json")

    def do_POST(self):
        if (
            not self.valid()
            or self.headers.get_all("Origin") != [self.server.url]
            or self.path != "/pair"
            or self.headers.get("Transfer-Encoding")
            or self.headers.get_all("Content-Length") != ["10"]
            or self.headers.get("X-LidDesk") != "pair"
        ):
            return self.reply(403)
        if not self.server.pair(self.client_address[0], self.rfile.read(10)):
            return self.reply(403)
        age = self.server.remaining()
        self.reply(
            204,
            cookie=f"{COOKIE}={self.server.token}; Secure; HttpOnly; SameSite=Strict; Path=/; Max-Age={age}",
        )


def serve(bind, minutes, call):
    with Phone(bind, minutes, call) as server:
        print(f"Local read-only view · {minutes} min · Ctrl-C to end\n{server.url}")
        print("Compare the certificate SHA-256 fingerprint on the phone before entering this code.")
        print("If you cannot verify it, stop. Never install this certificate as a trusted root.")
        print(server.fingerprint)
        print(f"Single-use code   {server.pin[:5]} {server.pin[5:]}", flush=True)
        try:
            while server.remaining() and (server.paired or server.attempts > 0):
                server.handle_request()
        except KeyboardInterrupt:
            pass
        finally:
            server.end = 0
    return 0
