#!/usr/bin/env python3
"""autopilot-remote: watch and steer autopilot runs from your phone.

A small HTTP server that runs on the computer where Claude Code works. It serves a phone app (a PWA,
also wrapped as an Android APK) and a JSON API:

    GET  /api/status            runs, their current step, readiness, limits      (token required)
    GET  /api/log?id=<project>  the run's log.md                                  (token required)
    POST /api/message           {"id", "text"}: an instruction for the run        (token required)
    POST /api/stop              {"id"}: ask the run to stop cleanly               (token required)
    GET  /pair                  pairing page with a QR code — only from this computer

How instructions reach Claude: the server appends them to `<project>/.claude/autopilot/inbox.md`;
autopilot's Stop hook hands them to the owning session at its next step and deletes the file.
Stop writes `<project>/.claude/autopilot/stop`, the same file the autopilot panel's Stop button uses.

Python 3.9+ standard library only. Nothing is sent anywhere: the server only answers requests.
Run `python3 autopilot_remote.py --help`.
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import re
import secrets
import socket
import sys
import threading
import time
from datetime import datetime
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import parse_qs, urlparse

__version__ = "0.1.0"

DEFAULT_PORT = 8787
MAX_BODY = 8 * 1024          # bytes per request body
MAX_MESSAGE = 2000           # characters per instruction
MAX_INBOX = 16 * 1024        # undelivered instructions per project, bytes
MAX_LOG = 64 * 1024          # bytes of log.md returned
AUTH_WINDOW = 600            # seconds
AUTH_MAX_FAILURES = 10       # failed token checks per client address per window
LOG_REQUESTS = True          # one stderr line per request (path and status only)
WEB_DIR = Path(__file__).resolve().parent.parent / "web"
STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
    "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
    "/sw.js": ("sw.js", "text/javascript; charset=utf-8"),
    "/icon.svg": ("icon.svg", "image/svg+xml"),
    "/icon-192.png": ("icon-192.png", "image/png"),
    "/icon-512.png": ("icon-512.png", "image/png"),
    "/pair.html": ("pair.html", "text/html; charset=utf-8"),
    "/pair.js": ("pair.js", "text/javascript; charset=utf-8"),
    "/vendor/qrcode.min.js": ("vendor/qrcode.min.js", "text/javascript; charset=utf-8"),
}
SECURITY_HEADERS = {
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "X-Frame-Options": "DENY",
    "Cache-Control": "no-store",
}
PROXY_HEADERS = ("X-Forwarded-For", "X-Forwarded-Host", "Forwarded", "X-Real-Ip", "Cf-Connecting-Ip",
                 "Tailscale-User-Login", "True-Client-Ip")
CSP = ("default-src 'self'; script-src 'self' https://cdnjs.cloudflare.com; style-src 'self'; "
       "img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")


# ------------------------------------------------------------------------------------------- config
def config_dir() -> Path:
    raw = os.environ.get("CLAUDE_CONFIG_DIR", "").strip()
    return Path(raw).expanduser() if raw else Path.home() / ".claude"


def settings_path() -> Path:
    return config_dir() / "autopilot-remote.json"


def load_settings() -> Dict[str, Any]:
    try:
        data = json.loads(settings_path().read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_settings(data: Dict[str, Any]) -> None:
    path = settings_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
    os.replace(str(tmp), str(path))
    try:
        os.chmod(str(path), 0o600)
    except OSError:
        pass


def ensure_token(settings: Dict[str, Any], rotate: bool = False) -> str:
    token = settings.get("token")
    if rotate or not isinstance(token, str) or len(token) < 32:
        token = secrets.token_urlsafe(32)
        settings["token"] = token
        save_settings(settings)
    return token


def lan_address() -> str:
    """The address other devices on the network reach this computer at (no packet is sent)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 9))   # TEST-NET-1: never routed, only selects the outgoing interface
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


# ------------------------------------------------------------------------------------------ reading
def project_id(path: Path) -> str:
    return hashlib.sha256(str(path).encode("utf-8")).hexdigest()[:12]


def _read_text(path: Path, limit: int) -> Optional[str]:
    """A regular, non-linked file's text (at most `limit` bytes from the end), or None."""
    try:
        if path.is_symlink() or not path.is_file():
            return None
        with open(path, "rb") as fh:
            size = os.fstat(fh.fileno()).st_size
            if size > limit:
                fh.seek(size - limit)
            return fh.read(limit).decode("utf-8", "replace").lstrip("﻿")
    except OSError:
        return None


def parse_flag(text: str) -> Dict[str, Any]:
    owner, until, stop = "", None, False
    for ln in text.lstrip("﻿").splitlines():
        ln = ln.strip()
        if ln.startswith("session="):
            v = ln[8:].strip()
            owner = v if re.fullmatch(r"[A-Za-z0-9_-]{1,128}", v) else ""
        elif ln.startswith("until="):
            m = re.match(r"(\d{1,12})", ln[6:].strip())
            until = int(m.group(1)) if m else None
        elif ln.startswith("stop="):
            stop = True
        elif re.fullmatch(r"\d{1,12}", ln):
            until = int(ln)   # legacy v1: a bare deadline
    return {"owner": owner, "until": until, "stop": stop}


# Whole words: "Планка" (the Russian "Bar" section) must not read as "План" (Plan).
_SECTIONS = (("goal", r"^(goal|цель)\b"), ("plan", r"^(plan|план)\b"), ("done", r"^(done|сделано)\b"),
             ("waiting", r"^(waiting|ждёт|ждет)\b"))


def _clip(s: str, n: int = 200) -> str:
    s = " ".join(s.split())
    return s if len(s) <= n else s[: n - 1] + "…"


def parse_log(text: str) -> Dict[str, Any]:
    """The same view as the autopilot panel: goal, readiness, next item, last done, waiting items."""
    view: Dict[str, Any] = {"goal": None, "readiness": None, "next": None, "last_done": None, "waiting": []}
    section = ""
    for raw in text.splitlines():
        ln = raw.rstrip()
        h = re.match(r"^#\s+(.*)$", ln)
        if h:
            t = h.group(1).lower()
            section = next((name for name, rx in _SECTIONS if re.match(rx, t)), "other")
            continue
        s = ln.strip()
        r = re.match(r"^(readiness|готовность)\s*:\s*(.+)$", s, re.I)
        if r and view["readiness"] is None:
            view["readiness"] = _clip(r.group(2), 160)
        if section == "goal" and view["goal"] is None and s:
            view["goal"] = _clip(s.lstrip("0123456789. "))
        elif section == "plan" and view["next"] is None and re.match(r"^-\s*\[ \]", s):
            view["next"] = _clip(re.sub(r"^-\s*\[ \]\s*", "", s))
        elif section == "done" and view["last_done"] is None and re.match(r"^-\s*\[[xX]\]", s):
            view["last_done"] = _clip(re.sub(r"^-\s*\[[xX]\]\s*", "", s))
        elif section == "waiting" and re.match(r"^-\s+\S", s) and len(view["waiting"]) < 10:
            view["waiting"].append(_clip(s[1:].strip(), 240))
    return view


def parse_usage(text: str, now: int) -> Dict[str, Optional[int]]:
    vals: Dict[str, str] = {}
    for ln in text.splitlines():
        if "=" in ln:
            k, v = ln.split("=", 1)
            vals[k.strip()] = v.strip()

    def num(key: str) -> Optional[int]:
        m = re.match(r"(\d+)", vals.get(key, ""))
        return int(m.group(1)) if m else None

    out = {"five_pct": num("five_pct"), "five_reset": num("five_reset"),
           "week_pct": num("week_pct"), "week_reset": num("week_reset"), "updated": num("updated")}
    # A window whose reset time has passed, or is unknown, does not count (as in the Stop hook).
    for pct, reset in (("five_pct", "five_reset"), ("week_pct", "week_reset")):
        if out[reset] is None or out[reset] <= now:
            out[pct] = None
    return out


class Project:
    def __init__(self, root: Path) -> None:
        self.root = root.resolve()
        self.id = project_id(self.root)
        self.state = self.root / ".claude" / "autopilot"
        self.lock = threading.Lock()

    @property
    def state_ok(self) -> bool:
        """A linked state directory is never ours (same rule as the Stop hook)."""
        return self.state.is_dir() and not self.state.is_symlink()

    def status(self, now: int) -> Dict[str, Any]:
        out: Dict[str, Any] = {"id": self.id, "name": self.root.name or str(self.root), "on": False}
        if not self.state_ok:
            return out
        flag = _read_text(self.state / "on", 4096)
        log_text = _read_text(self.state / "log.md", MAX_LOG) or ""
        out.update(parse_log(log_text))
        if flag is not None:
            f = parse_flag(flag)
            out.update(on=True, owner=f["owner"][:8], until=f["until"],
                       stop_requested=f["stop"] or (self.state / "stop").is_file())
        try:
            out["log_age_s"] = max(0, now - int((self.state / "log.md").stat().st_mtime))
        except OSError:
            out["log_age_s"] = None
        inbox = _read_text(self.state / "inbox.md", MAX_INBOX)
        out["inbox_pending"] = len([ln for ln in (inbox or "").splitlines() if ln.startswith("- ")])
        return out

    def log(self) -> str:
        return (_read_text(self.state / "log.md", MAX_LOG) or "") if self.state_ok else ""

    def _require_on(self) -> None:
        if not self.state_ok or _read_text(self.state / "on", 4096) is None:
            raise ApiError(HTTPStatus.CONFLICT, "autopilot is not running in this project")

    def add_message(self, text: str, now: float) -> None:
        text = " / ".join(part.strip() for part in text.replace("\r", "").split("\n") if part.strip())
        text = "".join(ch if ch.isprintable() else " " for ch in text).strip()
        if not text:
            raise ApiError(HTTPStatus.BAD_REQUEST, "empty message")
        if len(text) > MAX_MESSAGE:
            raise ApiError(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, f"message longer than {MAX_MESSAGE} characters")
        with self.lock:
            self._require_on()
            path = self.state / "inbox.md"
            if path.is_symlink():
                raise ApiError(HTTPStatus.CONFLICT, "inbox is a link; refusing to write")
            try:
                size = path.stat().st_size
            except OSError:
                size = 0
            line = f"- {datetime.fromtimestamp(now).strftime('%Y-%m-%d %H:%M')} · {text}\n"
            if size + len(line.encode("utf-8")) > MAX_INBOX:
                raise ApiError(HTTPStatus.TOO_MANY_REQUESTS, "too many undelivered messages; wait for the next step")
            with open(path, "a", encoding="utf-8", newline="\n") as fh:
                fh.write(line)

    def request_stop(self) -> None:
        with self.lock:
            self._require_on()
            path = self.state / "stop"
            if path.is_symlink():
                raise ApiError(HTTPStatus.CONFLICT, "stop file is a link; refusing to write")
            path.write_text("stop=1\n", encoding="utf-8")


# ------------------------------------------------------------------------------------------- server
class ApiError(Exception):
    def __init__(self, status: HTTPStatus, message: str) -> None:
        super().__init__(message)
        self.status = status
        self.message = message


class Remote:
    def __init__(self, projects: List[Project], token: str, web_dir: Path = WEB_DIR,
                 public_host: Optional[str] = None) -> None:
        self.projects = {p.id: p for p in projects}
        self.order = [p.id for p in projects]
        self.token = token
        self.web_dir = web_dir
        self.public_host = public_host   # e.g. a Tailscale name, for the pairing link
        self.failures: Dict[str, List[float]] = {}
        self.fail_lock = threading.Lock()

    def project(self, pid: Any) -> Project:
        p = self.projects.get(pid) if isinstance(pid, str) else None
        if p is None:
            raise ApiError(HTTPStatus.NOT_FOUND, "unknown project")
        return p

    def status(self) -> Dict[str, Any]:
        now = int(time.time())
        usage = parse_usage(_read_text(config_dir() / "autopilot-usage", 4096) or "", now)
        return {"version": __version__, "now": now, "limits": usage,
                "projects": [self.projects[i].status(now) for i in self.order]}

    # Failed-token throttling per client address.
    def blocked(self, addr: str, now: float) -> bool:
        with self.fail_lock:
            recent = [t for t in self.failures.get(addr, []) if now - t < AUTH_WINDOW]
            self.failures[addr] = recent
            return len(recent) >= AUTH_MAX_FAILURES

    def failed(self, addr: str, now: float) -> None:
        with self.fail_lock:
            self.failures.setdefault(addr, []).append(now)

    def check_token(self, presented: str) -> bool:
        return bool(presented) and hmac.compare_digest(presented.encode("utf-8"), self.token.encode("utf-8"))


def make_handler(remote: Remote):
    class Handler(BaseHTTPRequestHandler):
        server_version = f"autopilot-remote/{__version__}"
        sys_version = ""

        def log_message(self, fmt: str, *args: Any) -> None:   # never log query strings or tokens
            if LOG_REQUESTS:
                sys.stderr.write(f"{self.address_string()} {self.command} {urlparse(self.path).path} {args[1] if len(args) > 1 else ''}\n")

        # ---- helpers
        def _send(self, status: int, body: bytes, ctype: str, extra: Optional[Dict[str, str]] = None) -> None:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            for k, v in SECURITY_HEADERS.items():
                self.send_header(k, v)
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def _json(self, status: int, data: Any) -> None:
            self._send(status, json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

        def _error(self, status: int, message: str) -> None:
            self._json(status, {"error": message})

        def _client(self) -> str:
            return self.client_address[0]

        def _is_local_user(self) -> bool:
            """A browser on this very computer — not a reverse proxy (tailscale serve, cloudflared, nginx)
            that also connects from 127.0.0.1 on behalf of remote clients."""
            if self._client() not in ("127.0.0.1", "::1", "::ffff:127.0.0.1"):
                return False
            if any(self.headers.get(h) for h in PROXY_HEADERS):
                return False
            host = (self.headers.get("Host") or "").lower()
            return re.fullmatch(r"(localhost|127\.0\.0\.1|\[::1\])(:\d+)?", host) is not None

        def _authorized(self) -> bool:
            now = time.time()
            if remote.blocked(self._client(), now):
                self._error(HTTPStatus.TOO_MANY_REQUESTS, "too many failed attempts; try again later")
                return False
            auth = self.headers.get("Authorization", "")
            presented = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
            if remote.check_token(presented):
                return True
            remote.failed(self._client(), now)
            self._error(HTTPStatus.UNAUTHORIZED, "missing or wrong token: pair the app again")
            return False

        def _body(self) -> Dict[str, Any]:
            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                raise ApiError(HTTPStatus.BAD_REQUEST, "bad Content-Length")
            if length > MAX_BODY:
                raise ApiError(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, "request too large")
            if "application/json" not in self.headers.get("Content-Type", ""):
                raise ApiError(HTTPStatus.UNSUPPORTED_MEDIA_TYPE, "send application/json")
            try:
                data = json.loads(self.rfile.read(length).decode("utf-8") or "{}")
            except (ValueError, UnicodeDecodeError):
                raise ApiError(HTTPStatus.BAD_REQUEST, "invalid JSON")
            if not isinstance(data, dict):
                raise ApiError(HTTPStatus.BAD_REQUEST, "expected a JSON object")
            return data

        # ---- routes
        def do_HEAD(self) -> None:  # noqa: N802
            self.do_GET()

        def do_GET(self) -> None:  # noqa: N802
            url = urlparse(self.path)
            try:
                if url.path in ("/pair", "/pair/info"):
                    return self._pair(info=url.path == "/pair/info")
                if url.path in STATIC:
                    return self._static(url.path)
                if url.path == "/api/status":
                    if self._authorized():
                        self._json(HTTPStatus.OK, remote.status())
                    return
                if url.path == "/api/log":
                    if self._authorized():
                        pid = parse_qs(url.query).get("id", [""])[0]
                        self._json(HTTPStatus.OK, {"id": pid, "log": remote.project(pid).log()})
                    return
                self._error(HTTPStatus.NOT_FOUND, "not found")
            except ApiError as e:
                self._error(e.status, e.message)

        def do_POST(self) -> None:  # noqa: N802
            url = urlparse(self.path)
            try:
                if url.path not in ("/api/message", "/api/stop"):
                    return self._error(HTTPStatus.NOT_FOUND, "not found")
                if not self._authorized():
                    return
                data = self._body()
                project = remote.project(data.get("id"))
                if url.path == "/api/message":
                    text = data.get("text")
                    if not isinstance(text, str):
                        raise ApiError(HTTPStatus.BAD_REQUEST, "text must be a string")
                    project.add_message(text, time.time())
                    self._json(HTTPStatus.OK, {"ok": True, "note": "delivered to Claude at the run's next step"})
                else:
                    project.request_stop()
                    self._json(HTTPStatus.OK, {"ok": True, "note": "autopilot will finish the current step and stop"})
            except ApiError as e:
                self._error(e.status, e.message)

        def _static(self, path: str) -> None:
            name, ctype = STATIC[path]
            try:
                body = (remote.web_dir / name).read_bytes()
            except OSError:
                return self._error(HTTPStatus.NOT_FOUND, "not found")
            extra = {"Content-Security-Policy": CSP}
            if name == "sw.js":
                extra["Service-Worker-Allowed"] = "/"
            self._send(HTTPStatus.OK, body, ctype, extra)

        def _pair(self, info: bool) -> None:
            # The pairing page reveals the token: only someone sitting at this computer may open it.
            if not self._is_local_user():
                return self._error(HTTPStatus.FORBIDDEN, "open the pairing page on the computer that runs the server")
            if not info:
                return self._static("/pair.html")
            origin = origin_for(remote.public_host or lan_address(), self.server.server_address[1])
            self._json(HTTPStatus.OK, {"url": pairing_url(origin, remote.token), "origin": origin})

    return Handler


# --------------------------------------------------------------------------------------------- main
def origin_for(host: str, port: int) -> str:
    """`--host` may be a bare name/address (http on our port) or a full origin such as
    https://pc.tailnet.ts.net when a proxy (tailscale serve, a tunnel) fronts the server."""
    if "://" in host:
        return host.rstrip("/")
    return f"http://{host}:{port}"


def pairing_url(origin: str, token: str) -> str:
    # The token travels in the URL fragment: browsers never send it to the server or put it in logs.
    return f"{origin}/#pair={token}"


def serve(projects: List[Project], token: str, bind: str, port: int,
          public_host: Optional[str] = None) -> ThreadingHTTPServer:
    httpd = ThreadingHTTPServer((bind, port), make_handler(Remote(projects, token, public_host=public_host)))
    httpd.daemon_threads = True
    return httpd


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(prog="autopilot-remote", description="Watch and steer autopilot from your phone.")
    ap.add_argument("--project", action="append", default=[], metavar="DIR",
                    help="project folder to watch (repeatable; remembered). Default: remembered list or the current folder")
    ap.add_argument("--port", type=int, default=None, help=f"port (default {DEFAULT_PORT}, remembered)")
    ap.add_argument("--local", action="store_true", help="listen on this computer only (use with Tailscale serve / a tunnel)")
    ap.add_argument("--host", default=None, metavar="NAME",
                    help="address the phone should use in the pairing link (e.g. your Tailscale name; remembered)")
    ap.add_argument("--new-token", action="store_true", help="issue a new token: every paired phone must pair again")
    ap.add_argument("--print-pairing", action="store_true", help="print the pairing link and exit")
    ap.add_argument("--version", action="version", version=__version__)
    args = ap.parse_args(argv)

    settings = load_settings()
    token = ensure_token(settings, rotate=args.new_token)
    if args.project:
        roots = [str(Path(p).expanduser().resolve()) for p in args.project]
        settings["projects"] = roots
    roots = settings.get("projects") or [str(Path.cwd())]
    if args.port is not None:
        settings["port"] = args.port
    port = int(settings.get("port") or DEFAULT_PORT)
    if args.host is not None:
        settings["host"] = args.host.strip() or None
    public_host = settings.get("host") or None
    save_settings(settings)

    projects = []
    for r in roots:
        p = Path(r)
        if not p.is_dir():
            print(f"autopilot-remote: skipping missing folder {r}", file=sys.stderr)
            continue
        projects.append(Project(p))
    if not projects:
        print("autopilot-remote: no project folders to watch (use --project DIR)", file=sys.stderr)
        return 2

    host = public_host or ("127.0.0.1" if args.local else lan_address())
    if args.print_pairing:
        print(pairing_url(origin_for(host, port), token))
        return 0
    bind = "127.0.0.1" if args.local else "0.0.0.0"
    try:
        httpd = serve(projects, token, bind, port, public_host=public_host)
    except OSError as e:
        print(f"autopilot-remote: cannot listen on port {port}: {e}. Try --port 8790.", file=sys.stderr)
        return 1
    print(f"autopilot-remote {__version__} — watching {len(projects)} project(s): "
          + ", ".join(p.root.name for p in projects))
    print(f"Pair your phone: open http://127.0.0.1:{port}/pair on THIS computer and scan the QR code.")
    print(f"(The phone will connect to {origin_for(host, port)}.)")
    if not args.local:
        print("Listening on your local network. Only devices with the token can see or control anything.")
    print("Stop the server with Ctrl+C.")
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
