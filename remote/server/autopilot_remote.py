#!/usr/bin/env python3
"""autopilot-remote: watch and steer autopilot runs from your phone.

A small HTTP server that runs on the computer where Claude Code works. It serves a phone app (a PWA,
also wrapped as an Android APK) and a JSON API, every call signed with the pairing token:

    GET  /api/status            runs, their current step, readiness, limits
    GET  /api/log?id=<project>  the run's log.md
    POST /api/message           {"id", "text"}: an instruction for the run
    POST /api/withdraw          {"id", "msg": "<message id from /api/status inbox>"}: take back a message that is still queued
    POST /api/stop              {"id"}: ask the run to stop cleanly
    POST /api/pause             {"id", "pause": true|false}: pause the run (it ends its turn and waits) or lift the pause
    GET  /api/decisions?id=<project>   the log's "Decisions to review" items (D-1, D-2...)
    POST /api/decisions         {"id", "decision": "D-7", "fp": "<8 hex>", "action": "approve|veto|explain", "note"}: queued
                                as an instruction ("veto D-7: ...") exactly like a message
    GET  /api/permissions?id=<project>  what autopilot may do in that project without asking (issue #120), how many
                                approvals the run used
    POST /api/permissions       {"id", "preset": "careful|normal|full|off"} or {"id", "set": {"edit": true, "web": "all",
                                ...}}: writes the same profile as /autopilot:permissions and the panel's gear

Security model (details in docs/security.md):
- The token never travels over the network. Each request carries X-AR-Time, X-AR-Nonce and
  X-AR-Sig = HMAC-SHA256(token, METHOD \\n PATH \\n TIME \\n NONCE \\n SHA256(BODY)); old timestamps and
  repeated nonces are rejected, so a listener on the Wi-Fi can neither learn the token nor replay calls.
- Pairing happens through a local file (pair.html in the config folder) that this server writes and
  opens in the browser; there is no pairing URL on the server.
- Instructions go to the config folder, not the project: autopilot-remote/inbox/<session id>/*.msg, one
  file per message, written atomically. Autopilot's Stop hook hands them to that session at its next
  stop and renames them to *.sent; it deletes them once that stop's reason is known to have arrived, and
  sends them again (within a day) if Claude Code may have dropped it. A repository can therefore never
  plant an "instruction from the user". Inboxes of sessions inactive for a week are removed here.
- Stop writes <project>/.claude/autopilot/stop, the file the autopilot panel's Stop button uses.
- Pause writes <project>/.claude/autopilot/paused-user: the Stop hook then lets the session end its turn
  instead of continuing; resume removes it (a message typed at the computer lifts it too).

Python 3.9+ standard library only. Nothing is sent anywhere: the server only answers requests.
Run `python3 autopilot_remote.py --help`.
"""

from __future__ import annotations

import argparse
import atexit
import hashlib
import hmac
import ipaddress
import itertools
import json
import os
import re
import secrets
import shlex
import shutil
import signal
import socket
import stat
import subprocess
import sys
import threading
import time
import webbrowser
from collections import OrderedDict
from datetime import datetime
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlparse
from urllib.request import Request, urlopen

__version__ = "0.3.2"

DEFAULT_PORT = 8787
MAX_BODY = 16 * 1024         # bytes per request body (a 2000-character message escaped as \uXXXX is ~12 KB)
MAX_MESSAGE = 2000           # characters per instruction
MAX_PENDING = 20             # undelivered instructions per run
MAX_LOG = 64 * 1024          # bytes of log.md returned / parsed
SIG_WINDOW = 120             # seconds a signed request stays valid after it was signed
FUTURE_SKEW = 10             # seconds a request may be dated ahead of this computer's clock
AUTH_WINDOW = 600            # seconds over which failed signatures are counted
AUTH_MAX_FAILURES = 20       # failed signatures per client address per window before throttling
MAX_CONNECTIONS = 32         # concurrent connections
REQUEST_TIMEOUT = 15         # seconds a connection may stay idle
REQUEST_DEADLINE = 30        # seconds a whole connection may last (slow senders are cut off)
HEADER_DEADLINE = 5          # seconds a new connection has to deliver its request line and headers
BODY_DEADLINE = 5            # seconds an authenticated request has to deliver its (at most MAX_BODY) body
EMPTY_SHA = hashlib.sha256(b"").hexdigest()
EVICT_AFTER = 2              # a connection still without headers after this long may be dropped for a newcomer
MAX_PER_ADDRESS = 8          # concurrent connections from one address
MAX_UNAUTH_PER_ADDRESS = 6   # of those, at most this many that have not (yet) shown a valid signature
STARTED = time.time()        # requests signed before this start are refused (nonces are kept in memory)
ORPHAN_AGE = 7 * 86400       # an inbox untouched this long, of a session that owns no watched run, is removed
CLEAN_EVERY = 3600           # seconds between two inbox clean-ups (one runs at start, then on a status poll)
CLEAN_MAX_DIRS = 256         # inbox folders looked at per clean-up: bounded work
CLEAN_MAX_FILES = 64         # files per inbox folder; a fuller (or unexpected) folder is left alone
MAX_DECISIONS = 50           # decisions returned per project (open ones first, then the newest)
MAX_DECISION_TEXT = 400      # characters of one decision's line
MAX_DECISION_DETAILS = 8     # indented lines kept under one decision ("- Why: ...", "- Veto: ...")
DECISIONS_LOG = 256 * 1024   # bytes of log.md read for decisions (the section sits near the end of the template)
MAX_NOTE = 1000              # characters of the comment sent with approve / veto / explain
LOG_REQUESTS = True          # one stderr line per request (path and status only)
SESSION_RE = re.compile(r"[A-Za-z0-9_-]{8,128}")   # >= 8: never a Windows device name (NUL, COM1...)
WEB_DIR = Path(__file__).resolve().parent.parent / "web"
STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/sign.js": ("sign.js", "text/javascript; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
    "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
    "/sw.js": ("sw.js", "text/javascript; charset=utf-8"),
    "/icon.svg": ("icon.svg", "image/svg+xml"),
    "/icon-192.png": ("icon-192.png", "image/png"),
    "/icon-512.png": ("icon-512.png", "image/png"),
}
SECURITY_HEADERS = {
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "X-Frame-Options": "DENY",
    "Cache-Control": "no-store",
}
CORS_HEADERS = {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST",
    "Access-Control-Allow-Headers": "Content-Type, X-AR-Time, X-AR-Nonce, X-AR-Sig, X-AR-Body",
    "Access-Control-Expose-Headers": "X-AR-Reply-Sig",
    "Access-Control-Max-Age": "600",
}
CSP = ("default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; "
       "frame-ancestors 'none'; base-uri 'none'; form-action 'none'")


# ------------------------------------------------------------------------------------------- config
def config_dir() -> Path:
    raw = os.environ.get("CLAUDE_CONFIG_DIR", "").strip()
    return Path(raw).expanduser() if raw else Path.home() / ".claude"


def settings_path() -> Path:
    return config_dir() / "autopilot-remote.json"


def data_dir() -> Path:
    """Folder for the pairing page and the instruction inboxes."""
    return config_dir() / "autopilot-remote"


def inbox_dir(session: str) -> Path:
    return data_dir() / "inbox" / session


def _write_private(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{secrets.token_hex(4)}.tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text)
        os.replace(str(tmp), str(path))
    except BaseException:
        try:
            os.unlink(str(tmp))   # a failed rename (a file held open on Windows) leaves no .tmp behind
        except OSError:
            pass
        raise


def load_settings() -> Dict[str, Any]:
    try:
        data = json.loads(settings_path().read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_settings(data: Dict[str, Any]) -> None:
    _write_private(settings_path(), json.dumps(data, indent=2))
    try:
        os.chmod(str(settings_path()), 0o600)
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


def origin_for(host: str, port: int) -> str:
    """`--host` may be a bare name/IPv4 address (http on our port) or a full origin such as
    https://pc.tailnet.ts.net when a proxy (tailscale serve, a tunnel) fronts the server. A bare IPv6
    address is refused: the server listens on IPv4 only, so the phone could never connect to it."""
    if "://" in host:
        return host.rstrip("/")
    if ":" in host:
        try:
            ipaddress.IPv6Address(host.strip("[]"))
        except ValueError:
            raise ValueError(f"--host {host}: give a name or address without a port, or a full origin "
                             f"such as http://{host}") from None
        raise ValueError(f"--host {host}: the server listens on IPv4 only; give an IPv4 address or a name, "
                         "or a full origin (https://...) when a proxy fronts it")
    return f"http://{host}:{port}"


def pairing_url(origin: str, token: str) -> str:
    # The token travels in the URL fragment: browsers never send it to the server or put it in logs.
    return f"{origin}/#pair={token}"


def write_pairing_page(origin: str, token: str, web_dir: Path = WEB_DIR) -> Path:
    """A private local HTML file with the QR codes; never served over HTTP."""
    out = data_dir()
    out.mkdir(parents=True, exist_ok=True)
    for name in ("pair.js", "style.css", "icon.svg"):
        shutil.copyfile(str(web_dir / name), str(out / name))
    (out / "vendor").mkdir(exist_ok=True)
    shutil.copyfile(str(web_dir / "vendor" / "qrcode.min.js"), str(out / "vendor" / "qrcode.min.js"))
    data = json.dumps({"url": pairing_url(origin, token), "origin": origin, "token": token})
    data = data.replace("<", "\\u003c")   # cannot close the <script> element
    html = (web_dir / "pair.html").read_text(encoding="utf-8").replace("{{PAIR_DATA}}", data)
    page = out / "pair.html"
    _write_private(page, html)
    return page


def read_thresholds() -> Dict[str, int]:
    """five_hour_limit / weekly_limit from autopilot.conf, read like the Stop hook (first occurrence)."""
    out = {"lim5": 70, "limw": 70}
    keys = {"five_hour_limit": "lim5", "weekly_limit": "limw"}
    seen = set()
    text = _read_head(config_dir() / "autopilot.conf", 16384) or ""
    for ln in text.splitlines():
        ln = ln.split("#", 1)[0]
        if "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        k = re.sub(r"\s", "", k)
        if k not in keys or k in seen:
            continue
        seen.add(k)
        m = re.match(r"\s*(\d+)", v)
        if m:
            out[keys[k]] = int(m.group(1))
    return out


def read_stale_minutes() -> int:
    """stale_minutes from autopilot.conf as the start reads it: the first occurrence counts, default 30, 0 = never stale."""
    text = _read_head(config_dir() / "autopilot.conf", 16384) or ""
    for ln in text.splitlines():
        ln = ln.split("#", 1)[0]
        if "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        if re.sub(r"\s", "", k) != "stale_minutes":
            continue
        digits = re.sub(r"\D", "", re.split(r"[.,]", v, maxsplit=1)[0])[:9]
        return int(digits) if digits else 30
    return 30


# ------------------------------------------------------------------------------------------ reading
def project_id(path: Path) -> str:
    return hashlib.sha256(str(path).encode("utf-8")).hexdigest()[:12]


def _linked(path: Any) -> bool:
    """True for a symlink or, on Windows, a junction / any reparse point (is_symlink() is False for a junction)."""
    try:
        p = str(path)
        if os.path.islink(p):
            return True
        return bool(getattr(os.lstat(p), "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400))
    except FileNotFoundError:
        return False
    except OSError:
        return True


def _regular(path: Path) -> bool:
    try:
        return path.is_file() and not _linked(path)
    except OSError:
        return False


def _read_head(path: Path, limit: int) -> Optional[str]:
    """The first `limit` bytes of a regular, non-linked file, or None."""
    if not _regular(path):
        return None
    try:
        with open(path, "rb") as fh:
            return fh.read(limit).decode("utf-8", "replace").lstrip("﻿")
    except OSError:
        return None


def _read_tail(path: Path, limit: int) -> Optional[str]:
    if not _regular(path):
        return None
    try:
        with open(path, "rb") as fh:
            size = os.fstat(fh.fileno()).st_size
            if size > limit:
                fh.seek(size - limit)
            return fh.read(limit).decode("utf-8", "replace").lstrip("﻿")
    except OSError:
        return None


# ------------------------------------------------------------------------------- permissions (#120)
# The profile scripts/autopilot-permit.sh reads: <config>/autopilot-permits-<FNV-1a of the normalised root>.conf,
# outside the project, applied only to the root it names. Same normalisation, key and format as the hook and the
# panel (panel/hooks/parse.ts); the three test suites share the vectors.
PERM_SWITCHES = ("edit", "tests", "install", "git", "shell")
PERM_PRESETS: Dict[str, Dict[str, Any]] = {
    "careful": {"edit": True, "tests": False, "install": False, "git": False, "shell": False, "web": "off", "outside": "ask"},
    "normal": {"edit": True, "tests": True, "install": False, "git": True, "shell": False, "web": "list", "outside": "ask"},
    "full": {"edit": True, "tests": True, "install": True, "git": True, "shell": True, "web": "all", "outside": "skip"},
    "off": {"edit": False, "tests": False, "install": False, "git": False, "shell": False, "web": "off", "outside": "ask"},
}
MAX_PERMITS_READ = 256 * 1024


def norm_root(raw: str) -> str:
    """/ only, no doubled or trailing /, /c/ and /cygdrive/c/ as c:/, a drive-letter path lowered (ASCII only)."""
    r = re.sub(r"/{2,}", "/", raw.replace("\\", "/"))
    m = re.match(r"/cygdrive/([A-Za-z])/", r)
    if m:
        r = f"{m.group(1)}:{r[11:]}"
    elif re.match(r"/[A-Za-z]/", r):
        r = f"{r[1]}:{r[2:]}"
    if len(r) > 1 and r.endswith("/"):
        r = r[:-1]
    if re.match(r"[A-Za-z]:", r):
        r = re.sub(r"[A-Z]", lambda c: c.group(0).lower(), r)
    return r


def fnv1a(text: str) -> str:
    h = 0x811C9DC5
    for b in text.encode("utf-8"):
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return f"{h:08x}"


def permits_path(root: Path) -> Path:
    return config_dir() / f"autopilot-permits-{fnv1a(norm_root(str(root)))}.conf"


def parse_permits(text: str, root: str) -> Optional[Dict[str, Any]]:
    """The profile, or None when it names another root (the hook ignores it then too). First key wins."""
    p: Dict[str, Any] = dict(PERM_PRESETS["careful"], preset="custom", domains="", mcp="")
    seen: "set[str]" = set()
    file_root = ""
    for line in text.splitlines()[:64]:
        k, eq, v = line.partition("=")
        if not eq or k in seen:
            continue
        seen.add(k)
        if k == "root":
            file_root = v
        elif k == "preset" and v in ("careful", "normal", "full", "off", "custom"):
            p["preset"] = v
        elif k in PERM_SWITCHES:
            p[k] = v in ("on", "yes", "true", "1")
        elif k == "web":
            p["web"] = v if v in ("list", "all") else "off"
        elif k == "outside":
            p["outside"] = "skip" if v == "skip" else "ask"
        elif k in ("domains", "mcp"):
            p[k] = v
    return p if file_root and norm_root(file_root) == norm_root(root) else None


def permits_text(p: Dict[str, Any], root: str) -> str:
    flat = lambda v: re.sub(r"[\r\n]", "", str(v))   # noqa: E731
    lines = ["# Autopilot permissions (issue #120). Change them with /autopilot:permissions or the panel's gear.",
             f"root={norm_root(flat(root))}", f"preset={p['preset']}"]
    lines += [f"{k}={'on' if p[k] else 'off'}" for k in PERM_SWITCHES]
    lines += [f"web={p['web']}", f"domains={flat(p['domains'])}", f"mcp={flat(p['mcp'])}", f"outside={p['outside']}", ""]
    return "\n".join(lines)


def parse_flag(text: str) -> Dict[str, Any]:
    """Read exactly like the Stop hook's readflag: the first session= wins, the last until= wins, bare
    numbers count as a legacy deadline only when there is no key=value line, no whitespace trimming."""
    owner: Optional[str] = None
    until_raw: Optional[str] = None
    legacy = ""
    has_kv = False
    stop = False
    mode: Optional[str] = None
    for ln in text.lstrip("﻿").split("\n")[:16]:
        ln = ln.rstrip("\r")[:256]
        if ln.startswith("stop="):
            stop = True
        elif ln.startswith("mode=") and mode is None:
            mode = re.sub(r"\s", "", ln[5:])
        elif ln.startswith("session=") and owner is None:
            owner = ln[8:]
        elif ln.startswith("until="):
            until_raw = ln[6:]
        if "=" in ln:
            has_kv = True
        else:
            legacy += ln
    raw = until_raw if has_kv else legacy
    digits = re.sub(r"\D", "", re.split(r"[.,]", raw or "", maxsplit=1)[0])[:12]
    until = int(digits) if digits else None
    owner = owner if owner and SESSION_RE.fullmatch(owner) else ""
    return {"owner": owner, "until": until, "stop": stop, "mode": "task" if mode == "task" else "run"}


# Whole words: "Планка" (the Russian "Bar" section) must not read as "План" (Plan).
_SECTIONS = (("goal", r"^(goal|цель)\b"), ("plan", r"^(plan|план)\b"), ("done", r"^(done|сделано)\b"),
             ("waiting", r"^(waiting|ждёт|ждет)\b"))


def _clip(s: str, n: int = 200) -> str:
    s = " ".join(s.split())
    return s if len(s) <= n else s[: n - 1] + "…"


def parse_log(text: str) -> Dict[str, Any]:
    """The same view as the autopilot panel: goal, readiness, next item, last done, waiting items, and the pull request
    the run ended as (deliver=pr: a "PR: <url> (<state>)" line; only a github.com pull request link counts) with its
    state as delivery last saw it (draft or ready; None when the line names none)."""
    view: Dict[str, Any] = {"goal": None, "readiness": None, "next": None, "last_done": None, "waiting": [], "pr": None,
                            "pr_state": None}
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
        pr = re.match(r"^PR:\s*(https://github\.com/[\w.-]+/[\w.-]+/pull/\d{1,9})(?:\s+\((draft|ready)\))?(?:\s|$)", s)
        if pr:
            view["pr"] = pr.group(1)  # the last one wins
            view["pr_state"] = pr.group(2)
        if section == "goal" and view["goal"] is None and s:
            view["goal"] = _clip(s.lstrip("0123456789. "))
        elif section == "plan" and view["next"] is None and re.match(r"^-\s*\[ \]", s):
            view["next"] = _clip(re.sub(r"^-\s*\[ \]\s*", "", s))
        elif section == "done" and view["last_done"] is None and re.match(r"^-\s*\[[xX]\]", s):
            view["last_done"] = _clip(re.sub(r"^-\s*\[[xX]\]\s*", "", s))
        elif section == "waiting" and re.match(r"^-\s+\S", s) and len(view["waiting"]) < 10:
            view["waiting"].append(_clip(s[1:].strip(), 240))
    return view


# "Decisions to review" in the languages the log may be written in (matched inside the lowercased heading).
_DECISION_HEADINGS = ("decision", "décision", "decisi", "decisõ", "entscheidung", "решени", "рішен", "决策", "决定",
                      "決定", "判断", "결정", "karar", "decyzj")
_HEADING_RE = re.compile(r"^#{1,3}\s")
_DECISION_RE = re.compile(r"^ ?[-*+]\s+(?:\[[ xX]\]\s+)?(?:\*\*|__)?D-(\d{1,5})(?:\*\*|__)?(?![\w-])(.*)$")
_DECISION_STATUS = {"approved": "approved", "approve": "approved", "ok": "approved", "vetoed": "vetoed",
                    "veto": "vetoed", "одобрено": "approved", "вето": "vetoed", "отклонено": "vetoed"}
DECISION_ACTIONS = ("approve", "veto", "explain")
DECISION_ID_RE = re.compile(r"D-0{0,4}([1-9]\d{0,4})")
FINGERPRINT_RE = re.compile(r"[0-9a-f]{8}")
_TYPED_DECISION_RE = re.compile(r"^\s*(?:approve|veto|explain)\s+D-\d", re.IGNORECASE)


def _clean(s: str, n: int) -> str:
    """Untrusted log text made safe to show: control, format and bidi characters become spaces, whitespace is
    collapsed, the length is bounded. (The app also only ever sets it as text, never as HTML.)"""
    return _clip("".join(ch if ch.isprintable() else " " for ch in s), n)


def fingerprint(did: str, text: str) -> str:
    """Short hash of what the user saw of a decision (its id and text, not the status or details, which change as
    the run answers). The app sends it back so a tap hits the entry it was shown, not whatever has that id now."""
    norm = " ".join(text.casefold().split())
    return hashlib.sha256(f"{did}\n{norm}".encode("utf-8")).hexdigest()[:8]


def parse_decisions(text: str) -> List[Dict[str, Any]]:
    """The log's "Decisions to review" items that carry an id: `- D-7: text`, `- D-7 [approved]: text`,
    `- **D-7** — text`; indented lines under one are its details (the "- Why:" an explain request adds). Only a
    section whose heading names decisions counts; a log with no such heading is searched whole (headings in a
    language this list misses). The first item with a given id wins. Open items first, then the newest."""
    lines = text.lstrip("﻿").splitlines()
    known = {i for i, ln in enumerate(lines)
             if _HEADING_RE.match(ln) and any(k in ln.lower() for k in _DECISION_HEADINGS)}
    inside = not known
    out: Dict[str, Dict[str, Any]] = {}
    current: Optional[Dict[str, Any]] = None
    for i, raw in enumerate(lines):
        ln = raw.rstrip()
        if _HEADING_RE.match(ln):
            inside = (i in known) if known else True
            current = None
            continue
        if not inside or not ln.strip():
            continue
        m = _DECISION_RE.match(ln)
        if m:
            current = None
            n = int(m.group(1))
            key = f"D-{n}"
            if n == 0 or key in out:
                continue
            rest, status = m.group(2), "open"
            for _ in range(2):   # "[approved]" before or after the separator
                rest = re.sub(r"^\s*[:.—–-]?\s*", "", rest, count=1)
                b = re.match(r"^\[([^\]\n]{1,24})\]", rest)
                if b and b.group(1).strip().lower() in _DECISION_STATUS:
                    status = _DECISION_STATUS[b.group(1).strip().lower()]
                    rest = rest[b.end():]
            shown = _clean(rest, MAX_DECISION_TEXT)
            current = {"id": key, "n": n, "text": shown, "details": [], "status": status,
                       "fp": fingerprint(key, shown)}
            out[key] = current
        elif current is not None and raw[:1] in (" ", "\t") and raw[:2] != " -" and raw[:2] != " *":
            if len(current["details"]) < MAX_DECISION_DETAILS:
                d = _clean(re.sub(r"^\s*[-*+]\s+", "", ln), MAX_DECISION_TEXT)
                if d:
                    current["details"].append(d)
        else:
            current = None
    return sorted(out.values(), key=lambda d: (d["status"] != "open", -d["n"]))


def decision_requests(session: str) -> Dict[str, Dict[str, str]]:
    """approve / veto / explain requests in a session's inbox: "sent" while waiting (.msg), "delivered" once the
    Stop hook handed them over (.sent, kept until Claude is known to have seen them). Bounded reads."""
    found: Dict[str, Dict[str, str]] = {}
    d = inbox_dir(session)
    if not session or not d.is_dir() or _linked(d):
        return found
    sent = sorted(p for p in itertools.islice(d.glob("*.sent"), CLEAN_MAX_FILES) if _regular(p))
    for f in sent + pending_messages(session)[:CLEAN_MAX_FILES]:   # the latest request for an id wins
        m = re.match(r"^[^·\n]{0,40}·\s*(approve|veto|explain) (D-\d{1,5}) #[0-9a-f]{8}\b", _read_head(f, 512) or "")
        if m:
            found[m.group(2)] = {"action": m.group(1), "state": "sent" if f.suffix == ".msg" else "delivered"}
    return found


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


def clean_inboxes(now: float, keep: "set[str]") -> int:
    """Remove the inboxes of sessions that are gone: untouched for ORPHAN_AGE (the folder and every file in
    it) and not the owner of a run this server watches. Bounded; links and unexpected files are left alone.
    Returns the number of folders removed."""
    root = data_dir() / "inbox"
    removed = 0
    try:
        if _linked(root) or not root.is_dir():
            return 0
        with os.scandir(str(root)) as it:
            for i, entry in enumerate(it):
                if i >= CLEAN_MAX_DIRS:
                    break
                if (entry.name in keep or not SESSION_RE.fullmatch(entry.name) or not entry.is_dir(follow_symlinks=False)
                        or _linked(entry.path)):
                    continue
                try:
                    newest = entry.stat(follow_symlinks=False).st_mtime
                    files = []
                    with os.scandir(entry.path) as inner:
                        for j, f in enumerate(inner):
                            if (j >= CLEAN_MAX_FILES or not f.is_file(follow_symlinks=False)
                                    or not f.name.endswith((".msg", ".sent", ".tmp"))):
                                newest = now   # something else lives here: not ours to remove
                                break
                            files.append(f.path)
                            newest = max(newest, f.stat(follow_symlinks=False).st_mtime)
                    if now - newest < ORPHAN_AGE:
                        continue
                    for path in files:
                        os.unlink(path)
                    os.rmdir(entry.path)
                    removed += 1
                except OSError:
                    continue
    except OSError:
        pass
    return removed


MESSAGE_ID_RE = re.compile(r"\d{20}-\d{8}-[0-9a-f]{8}")   # what _enqueue names a message file, without ".msg"


def pending_messages(session: str) -> List[Path]:
    d = inbox_dir(session)
    if not session or not d.is_dir() or _linked(d):
        return []
    return sorted(p for p in d.glob("*.msg") if _regular(p))


# ------------------------------------------------------------------------------------------ session feed
SESSION_TAIL = 2 * 1024 * 1024   # bytes of the transcript read per request (from the end, or from the cursor)
SESSION_ENTRIES = 200            # entries returned per request
SESSION_KEEP = 400               # entries the PWA keeps; a bigger backlog is cut to the newest of them (skipped)
SESSION_TEXT = 4000             # characters of one text
_SYSREM = re.compile(r"<system-reminder>.*?(?:</system-reminder>|\Z)", re.S)
# User-role entries Claude Code writes itself (background-task notices, helper hand-backs, slash-command echoes)
_HARNESS_PREFIXES = ("<task-notification>", "Another Claude session sent a message", "<command-name>", "<local-command",
                     "<command-message>", "Caveat: The messages below were generated",
                     "<bash-input>", "<bash-stdout>", "<bash-stderr>", "<user-prompt-submit-hook>")
# `!` bash mode and hook blocks are command output: cut out of longer texts as well
_HARNESS_BLOCKS = re.compile(r"<(bash-input|bash-stdout|bash-stderr|user-prompt-submit-hook)>.*?(?:</\1>|\Z)", re.S)
_SECRETS = [re.compile(p) for p in (
    r"#pair=[^\s&\"'<>]+",
    r"\bsk-[A-Za-z0-9_-]{16,512}", r"\bgh[pousr]_[A-Za-z0-9]{20,512}", r"\bgithub_pat_[A-Za-z0-9_]{20,512}",
    r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b",
    r"\bglpat-[A-Za-z0-9_-]{16,512}", r"\bxox[abp]-[A-Za-z0-9-]{10,512}", r"\b[sr]k_(?:live|test)_[A-Za-z0-9]{8,512}",
    r"\bAIza[A-Za-z0-9_-]{30,512}", r"\bya29\.[A-Za-z0-9_-]{20,512}", r"\bSG\.[A-Za-z0-9_-]{10,512}\.[A-Za-z0-9_-]{10,512}",
    r"(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(?:-----END [A-Z ]*PRIVATE KEY-----|\Z)",
    r"\b[0-9A-Fa-f]{32,4256}\b",
    r"\beyJ[\w-]{1,1024}\.[\w-]{1,1024}\.[\w-]{1,1024}",              # JWT: all three parts
    r"\b\d{6,20}:[A-Za-z0-9_-]{30,512}\b",            # Telegram bot token
)]
# webhook URLs: the path after the host is the secret
_WEBHOOKS = re.compile(r"(https://(?:hooks\.slack\.com/(?:services|workflows|triggers)|discord(?:app)?\.com/api(?:/v\d+)?/webhooks)/)[\w/.+=-]{1,512}")
# long mixed letter+digit tokens; never a piece of a path (neighbours / or \\) and never plain kebab/snake-case words
_TOK = SESSION_TEXT + 256   # longest run the masks look at: texts are cut to this before masking
# Candidate runs are found by simple linear scans; the boundary and randomness rules are applied per run in Python
# (look-behind regexes with nested ranges were quadratic on inputs like =a=a=a...).
_LONG_RUN = re.compile(r"[A-Za-z0-9+_-]+")      # long tokens: letters+digits, no /; up to two = of padding
_SLASH_RUN = re.compile(r"[A-Za-z0-9+/_=-]+")   # tokens that contain / or + (bare AWS secrets, base64 keys)
_ALNUM = frozenset("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
_PLAIN_WORD = re.compile(r"[A-Z]?[a-z]{3,}(?:[-_][a-z]+)*")
_DATEISH = re.compile(r"[a-z]+(?:-[a-z0-9]+)*-?\d{4}-\d\d(?:-\d\d)?|\d{4}-\d\d-\d\d")
_WORDISH = re.compile(r"[a-z]+[0-9]{0,4}|[0-9]{1,4}")
# values after NAME=value / NAME: value (NAME mentions a secret word), scheme://user:pass@, Bearer tokens
_ASSIGNED = re.compile(r"""(?i)((?:KEY|SECRET|TOKEN|PASSWORD|PASSWD|PWD|CREDENTIAL|(?<![A-Za-z])PASS(?![A-Za-z])"""
                       r"""|(?<![A-Za-z])AUTH(?:ORIZATION)?(?![A-Za-z]))[A-Za-z0-9_.-]{0,64}"""
                       r"""["']?\s{0,8}[=:]\s{0,8})(?:(?:Bearer|Basic|Token|Digest|Negotiate)\s{1,8})?("[^"\n]{0,512}"|'[^'\n]{0,512}'|[^\s"',;&<>]{1,512})""")
_RU_SECRET = re.compile(r"""(?i)\b((?:парол|токен|секрет)\w{0,64}["']?\s{0,8}[=:]\s{0,8})("[^"\n]{0,512}"|'[^'\n]{0,512}'|[^\s"',;&<>]{1,512})""")
_FLAG_SECRET = re.compile(r"""(?i)(--(?:[a-z0-9]{1,32}-){0,4}(?:password|passwd|pass|token|secret|api-?key)\s{1,8})(?!-)("[^"\n]{0,512}"|'[^'\n]{0,512}'|\S{1,512})""")
_CURL_USER = re.compile(r"""(?i)(\bcurl\b[^\n]{0,300}?\s(?:-u|--user)[\s=]{1,8}["']?[^\s:"']{1,128}:)[^\s"']{1,512}""")
_URL_PASS = re.compile(r"(\b[A-Za-z][A-Za-z0-9+.-]{0,31}://[^\s/:@]{0,128}:)[^\s/]{1,512}@")   # up to the LAST @: the password may hold one
_MYSQL_P = re.compile(r"""(\bmysql(?:dump)?\b[^\n|;&]{0,200}?\s-p)("[^"\n]{0,512}"|'[^'\n]{0,512}'|[^\s"'-]\S{0,511})""")
_BEARER = re.compile(r"(?i)\b(Bearer\s{1,8})[A-Za-z0-9._~+/=-]{6,512}")


def redact(text: str) -> str:
    """Mask obvious secrets (best effort): NAME=value pairs, URL passwords, Bearer tokens, pairing fragments, vendor
    keys, private keys, long hex, JWT, Telegram and webhook secrets, and long random-looking tokens."""
    text = _URL_PASS.sub(r"\1***@", text)
    text = _BEARER.sub(r"\1***", text)
    text = _MYSQL_P.sub(r"\1***", text)
    text = _CURL_USER.sub(r"\1***", text)
    text = _FLAG_SECRET.sub(lambda m: m.group(1) + "***", text)
    text = _ASSIGNED.sub(lambda m: m.group(1) + "***", text)
    text = _RU_SECRET.sub(lambda m: m.group(1) + "***", text)
    for rx in _SECRETS:
        text = rx.sub("[hidden]", text)
    text = _WEBHOOKS.sub(r"\1[hidden]", text)
    return _mask_long_runs(_mask_slash_runs(text))


def _mask_slash_runs(text: str) -> str:
    """A run of [A-Za-z0-9+/_=-] of 32.._TOK chars, started at the run start (unless after . or ~) or after an =,
    and not followed by .<alnum>."""
    out: List[str] = []
    last = 0
    for m in _SLASH_RUN.finditer(text):
        s, e = m.span()
        if e - s < 32:
            continue
        lo = e - _TOK
        p = -1
        if s >= lo and not (s > 0 and text[s - 1] in ".~"):
            p = s
        else:
            q = text.find("=", max(s, lo - 1), e)
            if q >= 0:
                p = q + 1
        if p < 0 or e - p < 32 or (text[e:e + 1] == "." and text[e + 1:e + 2] in _ALNUM and e + 1 < len(text)):
            continue
        out.append(text[last:p])
        out.append(_mask_slash(text[p:e], p, text))
        last = e
    out.append(text[last:])
    return "".join(out)


def _mask_long_runs(text: str) -> str:
    """A run of [A-Za-z0-9+_-] of 32.._TOK chars with a letter and a digit, not after /, then up to two = and
    nothing from [A-Za-z0-9+/=_-]."""
    out: List[str] = []
    last = 0
    n = len(text)
    for m in _LONG_RUN.finditer(text):
        s, e = m.span()
        if not 32 <= e - s <= _TOK or (s > 0 and text[s - 1] == "/"):
            continue
        k = e
        while k < n and text[k] == "=":
            k += 1
        if k - e > 2 or (k < n and (text[k] in _ALNUM or text[k] in "+/_-")):
            continue
        tok = text[s:e]
        if not (any(c.isdigit() for c in tok) and any(c.isalpha() for c in tok)):
            continue
        out.append(text[last:s])
        out.append(_mask_long(text[s:k]))
        last = k
    out.append(text[last:])
    return "".join(out)


def _mask_slash(tok: str, i: int, string: str) -> str:
    if not ("/" in tok or "+" in tok) or not (
            any(c.isupper() for c in tok) and any(c.islower() for c in tok) and any(c.isdigit() for c in tok)):
        return tok   # no path signs: _mask_long decides; or not mixed enough to look random
    if tok[0] == "/" and i >= 2 and string[i - 1] == ":" and string[i - 2].isalpha():
        return tok   # X:/ drive path
    if sum(c.islower() or c in "/-" for c in tok) > 0.75 * len(tok):
        return tok   # mostly lowercase words and hyphens: a relative path or an identifier
    plain = sum(1 for p in tok.split("/") if len(p) >= 3 and (
        _PLAIN_WORD.fullmatch(p) or _DATEISH.fullmatch(p)))
    return tok if plain >= 2 else "[hidden]"   # >= 2 ordinary-word pieces: a path or URL path, not random


def _mask_long(tok: str) -> str:
    if ("-" in tok or "_" in tok) and all(_WORDISH.fullmatch(p) for p in re.split(r"[-_]+", tok.strip("-_")) if p):
        return tok   # an ordinary identifier (kebab/snake-case words and short numbers), not a secret
    return "[hidden]"


_TOKCHARS = frozenset("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/_=-")


def _feed_text(text: str) -> str:
    text = text.strip()
    if len(text) > _TOK:
        # cut first (bounded work), then drop the token the cut touches: a secret cut in half must not show its
        # first half; mask only after that
        text = text[:_TOK]
        i = len(text)
        while i and text[i - 1] in _TOKCHARS:
            i -= 1
        text = text[:i] + "…"
    text = redact(text)
    return text if len(text) <= SESSION_TEXT else text[: SESSION_TEXT - 1] + "…"


def session_entries(raw: bytes) -> List[Dict[str, Any]]:
    """Feed entries from transcript lines. Only user text, assistant text and one line per tool call
    (name + description): never tool inputs and never tool results."""
    out: List[Dict[str, Any]] = []
    for line in raw.split(b"\n"):
        if not line.strip():
            continue
        try:
            rec = json.loads(line.decode("utf-8", "replace"))
        except ValueError:
            continue
        if not isinstance(rec, dict) or rec.get("isSidechain") or rec.get("isMeta") \
                or rec.get("isCompactSummary") or rec.get("isVisibleInTranscriptOnly"):
            continue
        kind = rec.get("type")
        msg = rec.get("message")
        ts = rec.get("timestamp")
        ts = ts[:40] if isinstance(ts, str) else None
        if kind == "attachment":
            # what the user typed while Claude was working; other origins (peers, task notices) are not theirs
            att = rec.get("attachment")
            org = att.get("origin") if isinstance(att, dict) else None
            if isinstance(att, dict) and att.get("type") == "queued_command" and isinstance(org, dict) \
                    and org.get("kind") == "human" and isinstance(att.get("prompt"), str):
                text = _HARNESS_BLOCKS.sub("", _SYSREM.sub("", att["prompt"])).strip()
                if text and not text.startswith(_HARNESS_PREFIXES):
                    out.append({"t": ts, "role": "user", "text": _feed_text(text)})
            continue
        if kind not in ("user", "assistant") or not isinstance(msg, dict):
            continue
        content = msg.get("content")
        blocks = [{"type": "text", "text": content}] if isinstance(content, str) else content
        if not isinstance(blocks, list):
            continue
        for b in blocks:
            if not isinstance(b, dict):
                continue
            bt = b.get("type")
            if bt == "text" and isinstance(b.get("text"), str):
                text = _HARNESS_BLOCKS.sub("", _SYSREM.sub("", b["text"])).strip()
                if kind == "user" and text.startswith(_HARNESS_PREFIXES):
                    continue   # background-task notices and helper reports: Claude Code's, not the user's words
                if text:
                    out.append({"t": ts, "role": kind, "text": _feed_text(text)})
            elif bt == "tool_use" and kind == "assistant":
                name = b.get("name")
                inp = b.get("input")
                desc = inp.get("description") if isinstance(inp, dict) else None
                line_ = " ".join(str(name or "tool")[:64].split())
                if isinstance(desc, str) and desc.strip():
                    line_ += ": " + " ".join(desc.split())
                out.append({"t": ts, "role": "tool", "text": _feed_text(line_)})
    return out


def find_transcript(session: str) -> Optional[Path]:
    """<config>/projects/<any folder>/<session>.jsonl: exact file name, one directory level, no links, inside projects."""
    if not session or not SESSION_RE.fullmatch(session):
        return None
    root = config_dir() / "projects"
    try:
        if not root.is_dir() or _linked(root):
            return None
        real_root = os.path.normcase(os.path.realpath(str(root)))
        for d in sorted(root.iterdir()):
            if _linked(d) or not d.is_dir():
                continue
            cand = d / (session + ".jsonl")
            if not _regular(cand):
                continue
            real = os.path.normcase(os.path.realpath(str(cand)))
            if os.path.dirname(os.path.dirname(real)) == real_root:
                return cand
    except OSError:
        return None
    return None


def _file_id(st: os.stat_result) -> str:
    return format(st.st_ino & (2 ** 64 - 1), "x") if st.st_ino else "0"


def read_session(path: Path, cursor: Optional[str], session: str = "") -> Dict[str, Any]:
    """The newest entries of a transcript, or those after `cursor` ("<session>:<file id>:<byte offset>"; the reply's
    `cursor` is the end of the last complete line read). A cursor of another session or file (replaced: another
    inode), or past the end: start over. A first load reads back from the end until it has SESSION_ENTRIES entries
    or SESSION_TAIL bytes, so a user line is usually in it."""
    who = fid = None
    skipped = keep_all = False
    offset: Optional[int] = None
    if cursor is not None:
        parts = cursor.split(":")
        offset = int(parts[-1]) if parts[-1].isdigit() else -1
        if len(parts) == 3:
            who, fid = parts[0], parts[1]
    try:
        with open(path, "rb") as fh:
            st = os.fstat(fh.fileno())
            size, ident = st.st_size, _file_id(st)
            ours = offset is not None and who == session and fid == ident and 0 <= offset <= size
            reset = offset is not None and not ours
            exact = ours and size - offset <= SESSION_TAIL   # the cursor is a line start: nothing to cut off
            if exact:
                start, window = offset, size - offset
            else:
                start, window = max(0, size - SESSION_TAIL), None
                skipped = ours          # ours but too much new data: the feed jumps ahead
                reset = reset or ours
            while True:
                if window is None:
                    window = 256 * 1024
                    start = max(0, size - window)
                fh.seek(start)
                raw = fh.read(size - start)
                cut = raw.rfind(b"\n") + 1            # an unfinished last line waits for the next poll
                raw, end = raw[:cut], start + cut
                avail = end
                if start > 0 and not exact:
                    nl = raw.find(b"\n")               # we landed mid-line: drop the partial first line
                    raw = raw[nl + 1:] if nl >= 0 else b""
                if exact:
                    # the cursor stops after the line that fills SESSION_ENTRIES (one transcript line can carry
                    # several entries, so a page may hold more); the rest comes with the next poll (`more`)
                    lines = raw.split(b"\n")[:-1]
                    per = [session_entries(ln) for ln in lines]
                    if sum(len(x) for x in per) > SESSION_KEEP:
                        # more than the PWA keeps: only the newest SESSION_KEEP, the rest skipped (no pages to discard)
                        entries = [e for x in per for e in x][-SESSION_KEEP:]
                        skipped = keep_all = True
                        break
                    entries, pos = [], 0
                    for ln, x in zip(lines, per):
                        entries += x
                        pos += len(ln) + 1
                        if len(entries) >= SESSION_ENTRIES:
                            break
                    end = start + pos
                    break
                entries = session_entries(raw)
                if exact or len(entries) >= SESSION_ENTRIES or start == 0 or size - start >= SESSION_TAIL:
                    break
                window = min(window * 4, SESSION_TAIL)
                start = max(0, size - window)
    except OSError:
        return {"entries": [], "cursor": cursor or f"{session}:0:0", "reason": "transcript unreadable"}
    out = {"entries": entries if exact or keep_all else entries[-SESSION_ENTRIES:], "cursor": f"{session}:{ident}:{end}"}
    if reset:
        out["reset"] = True
    if skipped:
        out["skipped"] = True      # more than SESSION_TAIL bytes were new: the feed jumped ahead
    if exact and not keep_all and end < avail:
        out["more"] = True         # entries remain after this page: poll again at once
    return out


def _mtime(path: Optional[Path]) -> Optional[int]:
    if path is None or not _regular(path):
        return None
    try:
        return int(path.stat().st_mtime)
    except OSError:
        return None


def watch_state(state: Path, owner: str, mode: str, now: int, stale: int) -> Dict[str, Any]:
    """Is a run alive, silent or dead? The rule of scripts/autopilot-watchdog.sh (and of the doctor, the start and the
    stop skill): alive while the heartbeat — the owner's transcript, or the log of a run not claimed yet — is younger than
    stale_minutes (0: always alive); silent when older but the run recorded a wait (a 5-hour-limit pause whose reset is
    ahead by at most 5 hours, or a task waiting for its user for under 12 hours); dead otherwise. Reporting only."""
    hb = _mtime(find_transcript(owner)) if owner else _mtime(state / "log.md")
    age = None if hb is None else max(0, now - hb)
    last = _mtime(state / ".stamp")
    out: Dict[str, Any] = {"state": "alive", "heartbeat": "transcript" if owner else "log", "heartbeat_age_s": age,
                           "last_stop_age_s": None if last is None else max(0, now - last), "wait": None}
    if stale == 0 or (age is not None and age < stale * 60):
        return out
    if mode != "task":
        fields = (_read_head(state / ".paused", 256) or "").split("\n")[0].split(None, 1)   # "<reset> <threshold>"
        if (len(fields) == 2 and all(re.fullmatch(r"\d{1,12}", f.strip()) for f in fields)
                and now < int(fields[0]) <= now + 18000):
            out["wait"] = "paused"
    else:
        status = ""
        for ln in (_read_head(state / "task.md", 65536) or "").split("\n")[:400]:
            ln = ln.rstrip("\r").lstrip("\ufeff")
            if ln.startswith("#"):
                break
            if ln.startswith("status="):
                status = ln[7:].strip().lower()
                break
        waiting = status in ("waiting", "blocked") or _regular(state / "task-pending")
        ended, wait_at = "", 0
        for ln in (_read_head(state / "task-state", 8192) or "").split("\n")[:30]:
            ln = ln.rstrip("\r")
            if ln.startswith("ended="):
                ended = ln[6:]
            elif ln.startswith("wait_at="):
                d = re.sub(r"\D", "", ln[8:])[:12]
                wait_at = int(d) if d else 0
        if waiting and not ended:
            if wait_at > 0:
                if wait_at <= now and now - wait_at <= 43200:
                    out["wait"] = "task"
            else:
                tm = _mtime(state / "task.md")
                if tm is not None and now - tm < 720 * 60:
                    out["wait"] = "task"
    out["state"] = "silent" if out["wait"] else "dead"
    return out


def bar_counts(state: Path) -> Optional[Dict[str, int]]:
    """The header of bar-status (scripts/autopilot-verify-bar.sh): {"verified", "claimed", "total"}, or None."""
    out: Dict[str, int] = {}
    for ln in (_read_head(state / "bar-status", 4096) or "").split("\n")[:20]:
        m = re.fullmatch(r"(verified|claimed|total)=(\d{1,6})", ln.rstrip("\r"))
        if m:
            out[m.group(1)] = int(m.group(2))
    return out if len(out) == 3 else None


def state_word(p: Dict[str, Any]) -> str:
    """One word for a project's state (#59), from status(): working, waiting (a pause, a pacing pause or a recorded
    wait), blocked (the run's session is gone: only the user can bring it back), stopping, finished (off, with a review
    packet) or off."""
    if not p.get("on"):
        return "finished" if p.get("finished") else "off"
    if p.get("stop_requested"):
        return "stopping"
    w = (p.get("watch") or {}).get("state")
    if w == "dead":
        return "blocked"
    if p.get("paused_state") or w == "silent":
        return "waiting"
    return "working"


def headline(p: Dict[str, Any]) -> Optional[str]:
    """One line under the state word: what the run does next, what it waits for, or how it ended."""
    word = p.get("state")
    if word == "finished":
        return p.get("readiness") or p.get("last_done")
    if word == "blocked":
        return (p.get("waiting") or [None])[0] or p.get("next")
    if word in ("working", "waiting", "stopping"):
        return p.get("next") or p.get("last_done")
    return None


class Project:
    def __init__(self, root: Path) -> None:
        self.root = root.resolve()
        self.id = project_id(self.root)
        self.state = self.root / ".claude" / "autopilot"
        self.lock = threading.Lock()

    @property
    def state_ok(self) -> bool:
        """The state folder is a real folder inside the project: no link anywhere on the way (a cloned
        `.claude -> ../other` must not redirect anything into another project)."""
        try:
            if not self.state.is_dir():
                return False
            real = os.path.normcase(os.path.realpath(str(self.state)))
            expected = os.path.normcase(os.path.join(os.path.realpath(str(self.root)), ".claude", "autopilot"))
            return real == expected
        except OSError:
            return False

    def flag(self) -> Optional[Dict[str, Any]]:
        text = _read_head(self.state / "on", 4096) if self.state_ok else None
        return None if text is None else parse_flag(text)

    def status(self, now: int) -> Dict[str, Any]:
        out: Dict[str, Any] = {"id": self.id, "name": self.root.name or str(self.root), "on": False}
        if not self.state_ok:
            return out
        out.update(parse_log(_read_head(self.state / "log.md", MAX_LOG) or ""))
        f = self.flag()
        dec = self.decisions(f["owner"] if f else "")
        out["paused"] = _regular(self.state / "paused-user")
        # A pacing pause (ADR 0006): the Stop hook's .pace marker "<resume> <five|week|both> <fr> <wr> <told>".
        # Valid only while resume is in the future and within 5 hours, as the hook checks it.
        out["paused_state"] = "paused-user" if out["paused"] else None
        out["pace_resume"] = None
        pace = _read_head(self.state / ".pace", 128)
        if pace is not None:
            first = (pace.split() or [""])[0]
            if first.isdigit() and now < int(first) <= now + 18000:
                out["pace_resume"] = int(first)
                if not out["paused"]:
                    out["paused_state"] = "paused-pace"
        out["decisions_open"] = sum(1 for d in dec if d["status"] == "open")
        out["decisions_total"] = len(dec)
        # Changes whenever a card would change (text, details, status, a request sent or delivered): the app
        # reloads an open decisions list only then.
        out["decisions_rev"] = hashlib.sha256(json.dumps(dec, sort_keys=True).encode("utf-8")).hexdigest()[:12]
        if f is not None:
            out.update(on=True, owner=f["owner"][:8], until=f["until"],
                       stop_requested=f["stop"] or _regular(self.state / "stop"))
            queued = pending_messages(f["owner"]) if f["owner"] else []
            out["inbox_pending"] = len(queued)
            # What the app may withdraw: each queued message's id and its text (one line, already the user's own).
            out["inbox"] = [{"id": m.stem, "text": (_read_head(m, 400) or "").split(" · ", 1)[-1].strip()}
                            for m in queued[:MAX_PENDING]]
            # The watchdog: is the run's session still there (alive), quiet in a recorded wait (silent), or gone (dead)?
            out["watch"] = watch_state(self.state, f["owner"], f["mode"], now, read_stale_minutes())
            # How long a Stop has waited: the hook acts on it only at the owner session's next stop.
            out["stop_age_s"] = None
            if _regular(self.state / "stop"):
                try:
                    out["stop_age_s"] = max(0, now - int((self.state / "stop").stat().st_mtime))
                except OSError:
                    pass
        try:
            out["log_age_s"] = max(0, now - int((self.state / "log.md").stat().st_mtime))
        except OSError:
            out["log_age_s"] = None
        # #59: one state word and a headline; a run that is off and left its review packet counts as finished, with
        # how much of its bar the checks verified against how much it claimed.
        out["finished"] = not out["on"] and _regular(self.state / "report.md")
        out["bar"] = bar_counts(self.state)
        out["state"] = state_word(out)
        out["headline"] = headline(out)
        return out

    def decisions(self, owner: Optional[str] = None) -> List[Dict[str, Any]]:
        """Decision cards: the log's items, each with the approve / veto / explain request still in the inbox."""
        if not self.state_ok:
            return []
        if owner is None:
            f = self.flag()
            owner = f["owner"] if f else ""
        items = parse_decisions(_read_head(self.state / "log.md", DECISIONS_LOG) or "")[:MAX_DECISIONS]
        requests = decision_requests(owner) if owner else {}
        for d in items:
            r = requests.get(d["id"])
            d["request"] = r["action"] if r else None
            d["request_state"] = r["state"] if r else None
        return items

    def session(self, cursor: Optional[str]) -> Dict[str, Any]:
        """Read-only feed of the owning session's transcript (see read_session)."""
        f = self.flag()
        if f is None:
            return {"entries": [], "reason": "autopilot is not running in this project"}
        if not f["owner"]:
            return {"entries": [], "reason": "autopilot is just starting"}
        path = find_transcript(f["owner"])
        if path is None:
            return {"entries": [], "reason": "transcript of the session not found"}
        return read_session(path, cursor, f["owner"])

    def log(self) -> str:
        return (_read_tail(self.state / "log.md", MAX_LOG) or "") if self.state_ok else ""

    def _running_owner(self) -> str:
        f = self.flag()
        if f is None:
            raise ApiError(HTTPStatus.CONFLICT, "autopilot is not running in this project", "not_running")
        return f["owner"]

    @staticmethod
    def _one_line(text: str, limit: int) -> str:
        text = text.replace("\r", "")
        # The limit is on what the person typed (a line break is one character, as in the app's
        # textarea), not on the " / " the lines are joined with below.
        if len(text.strip()) > limit:
            raise ApiError(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, f"message longer than {limit} characters",
                           "too_long")
        text = " / ".join(part.strip() for part in text.split("\n") if part.strip())
        return "".join(ch if ch.isprintable() else " " for ch in text).strip()

    def _owner_for_writing(self) -> str:
        """The running owner whose inbox may take one more message (call with self.lock held)."""
        owner = self._running_owner()
        if not owner:
            raise ApiError(HTTPStatus.CONFLICT, "autopilot is just starting; try again in a minute", "starting")
        if _linked(inbox_dir(owner)):
            raise ApiError(HTTPStatus.CONFLICT, "inbox is a link; refusing to write", "link")
        if len(pending_messages(owner)) >= MAX_PENDING:
            raise ApiError(HTTPStatus.TOO_MANY_REQUESTS, "too many undelivered messages; wait for the next step",
                           "too_many")
        return owner

    @staticmethod
    def _enqueue(owner: str, text: str, now: float) -> None:
        stamp = datetime.fromtimestamp(now).strftime("%Y-%m-%d %H:%M")
        # One file per message, written then renamed: the hook only ever sees complete messages. The
        # counter keeps two messages of the same clock tick in order (Windows clocks tick every ~16 ms).
        _write_private(inbox_dir(owner) / f"{time.time_ns():020d}-{next(_MESSAGE_SEQ):08d}-{secrets.token_hex(4)}.msg",
                       f"{stamp} · {text}\n")

    def add_message(self, text: str, now: float) -> None:
        text = self._one_line(text, MAX_MESSAGE)
        if not text:
            raise ApiError(HTTPStatus.BAD_REQUEST, "empty message", "empty")
        if _TYPED_DECISION_RE.match(text):   # only decide() may write "veto D-7 #fp": typed words are not a request
            text = "message: " + text
        with self.lock:
            self._enqueue(self._owner_for_writing(), text, now)

    def withdraw(self, msg: Any) -> None:
        """Take back a message that is still queued. The Stop hook delivers a message by renaming its file away, so
        deleting it either succeeds (the hook has not taken it) or finds nothing (it did): no half states."""
        if not isinstance(msg, str) or not MESSAGE_ID_RE.fullmatch(msg):   # a plain file name: never a path
            raise ApiError(HTTPStatus.BAD_REQUEST, "msg must be a message id from the status", "bad_message")
        with self.lock:
            owner = self._running_owner()
            if not owner:
                raise ApiError(HTTPStatus.CONFLICT, "autopilot is just starting; try again in a minute", "starting")
            path = inbox_dir(owner) / f"{msg}.msg"
            if _linked(inbox_dir(owner)) or not _regular(path):
                raise ApiError(HTTPStatus.CONFLICT, "already delivered to Claude (or withdrawn)", "delivered")
            try:
                path.unlink()
            except FileNotFoundError:   # the hook took it between the check and now
                raise ApiError(HTTPStatus.CONFLICT, "already delivered to Claude", "delivered")
            except OSError:   # Windows: the hook has the file open right now (it is taking it)
                raise ApiError(HTTPStatus.CONFLICT, "Claude is taking it right now; try again in a moment", "busy")

    def decide(self, decision: Any, action: Any, note: Any, now: float, fp: Any = None) -> bool:
        """Queue "approve D-7" / "veto D-7: <note>" / "explain D-7: <note>" as an instruction for the run, with a
        fixed English explanation of what is asked. Only the id and the user's own note go into it, never text
        from the log (the log is project content: it must not become words "from the user"). Returns False
        when the same request for that decision, without a note, is already waiting (nothing new is written).
        *fp* is the fingerprint the card showed; if the log's entry for that id reads differently now (edited,
        renumbered), nothing is queued (409) and the app reloads the card. The fingerprint, never log text, goes
        into the message."""
        if action not in DECISION_ACTIONS:
            raise ApiError(HTTPStatus.BAD_REQUEST, "action must be approve, veto or explain", "bad_action")
        m = DECISION_ID_RE.fullmatch(decision) if isinstance(decision, str) else None
        if not m:
            raise ApiError(HTTPStatus.BAD_REQUEST, "decision must look like D-7", "bad_decision")
        if not isinstance(fp, str) or not FINGERPRINT_RE.fullmatch(fp):
            raise ApiError(HTTPStatus.BAD_REQUEST, "fingerprint must be 8 hex characters", "bad_fingerprint")
        if note is None:
            note = ""
        if not isinstance(note, str):
            raise ApiError(HTTPStatus.BAD_REQUEST, "note must be a string")
        note = self._one_line(note, MAX_NOTE)
        did = f"D-{int(m.group(1))}"
        with self.lock:
            owner = self._running_owner()
            if not owner:
                raise ApiError(HTTPStatus.CONFLICT, "autopilot is just starting; try again in a minute", "starting")
            current = {d["id"]: d for d in parse_decisions(_read_head(self.state / "log.md", DECISIONS_LOG) or "")}
            if did not in current:
                raise ApiError(HTTPStatus.NOT_FOUND, f"{did} is not in the log's decisions", "decision_unknown")
            if current[did]["fp"] != fp:
                raise ApiError(HTTPStatus.CONFLICT, f"{did} changed in the log since you saw it; nothing was sent",
                               "decision_changed")
            waiting = decision_requests(owner).get(did)
            if waiting and waiting["state"] == "sent" and waiting["action"] == action and not note:
                return False   # a double tap, or a second phone: the request is already waiting
            owner = self._owner_for_writing()
            what = {
                "approve": f"the user approves decision {did} in the log's \"Decisions to review\": mark it "
                           "[approved] there and keep working",
                "veto": f"the user vetoes decision {did} in the log's \"Decisions to review\": undo that choice by "
                        "reverting or re-planning the slice it shaped, as the autopilot skill says (section 4, "
                        "\"Decisions from the phone\"); keep every gate green, then mark it [vetoed] with what you did",
                "explain": f"the user asks why you chose {did} in the log's \"Decisions to review\": write the answer "
                           "under it in the log as indented \"- Why:\" lines in the user's language (the phone shows "
                           "them), change no code for this, and keep working",
            }[action]
            self._enqueue(owner, f"{action} {did} #{fp}{': ' + note if note else ''} ({what})", now)
            return True

    def permissions(self) -> Dict[str, Any]:
        """The project's permissions profile (None: Claude Code asks as usual), whether its path is unsafe to write
        (a link or not a regular file), and the approvals logged in .claude/autopilot/permits.jsonl."""
        path = permits_path(self.root)
        locked = _linked(path) or (path.exists() and not _regular(path))
        text = None if locked else _read_head(path, 65536)
        profile = parse_permits(text, str(self.root)) if text is not None else None
        log = _read_head(self.state / "permits.jsonl", MAX_PERMITS_READ) if self.state_ok else None
        approved = sum(1 for ln in (log or "").splitlines() if ln.startswith("{"))
        return {"id": self.id, "profile": profile, "locked": locked, "approved": approved}

    def set_permissions(self, data: Dict[str, Any]) -> Dict[str, Any]:
        """A preset, or a few switches on top of the current profile (or the careful preset when there is none)."""
        preset, changes = data.get("preset"), data.get("set")
        if (preset is None) == (changes is None):
            raise ApiError(HTTPStatus.BAD_REQUEST, "send either preset or set", "bad_permissions")
        with self.lock:
            path = permits_path(self.root)
            if _linked(path) or (path.exists() and not _regular(path)):
                raise ApiError(HTTPStatus.CONFLICT, "the permissions file is a link or not a regular file; refusing to write", "link")
            text = _read_head(path, 65536)
            cur = (parse_permits(text, str(self.root)) if text is not None else None) \
                or dict(PERM_PRESETS["careful"], preset="custom", domains="", mcp="")
            if preset is not None:
                if preset not in PERM_PRESETS:
                    raise ApiError(HTTPStatus.BAD_REQUEST, "preset must be careful, normal, full or off", "bad_permissions")
                new = dict(cur, **PERM_PRESETS[preset], preset=preset)
            else:
                if not isinstance(changes, dict) or not changes or len(changes) > 8:
                    raise ApiError(HTTPStatus.BAD_REQUEST, "set must be an object of switches", "bad_permissions")
                new = dict(cur, preset="custom")
                for k, v in changes.items():
                    if k in PERM_SWITCHES and isinstance(v, bool):
                        new[k] = v
                    elif k == "web" and v in ("off", "list", "all"):
                        new[k] = v
                    elif k == "outside" and v in ("ask", "skip"):
                        new[k] = v
                    else:
                        raise ApiError(HTTPStatus.BAD_REQUEST, f"bad switch: {_clean(str(k), 40)}", "bad_permissions")
            _write_private(path, permits_text(new, str(self.root)))
        return self.permissions()

    def request_stop(self) -> None:
        with self.lock:
            self._running_owner()
            path = self.state / "stop"
            if _linked(path):
                raise ApiError(HTTPStatus.CONFLICT, "stop file is a link; refusing to write", "link")
            _write_private(path, "stop=1\n")   # a new file renamed over it: never written through a hard link


    def set_paused(self, pause: bool) -> None:
        with self.lock:
            path = self.state / "paused-user"
            if pause:
                self._running_owner()
                if _linked(path):
                    raise ApiError(HTTPStatus.CONFLICT, "pause file is a link; refusing to write", "link")
                _write_private(path, "paused=phone\n")
            elif path.is_symlink() or path.is_file():
                path.unlink()


_MESSAGE_SEQ = itertools.count()


def _printable(text: str) -> str:
    return "".join(ch if ch.isprintable() else f"\\x{ord(ch):02x}" for ch in str(text))


# ------------------------------------------------------------------------------------------- server
def reply_signature(token: str, nonce: str, status: int, body: bytes) -> str:
    """HMAC over the request's nonce, the reply's status and the hash of its body: the phone checks it before
    it shows anything, so a listener on the Wi-Fi cannot rewrite a reply (the nonce ties it to one request)."""
    msg = f"reply\n{nonce}\n{int(status)}\n{hashlib.sha256(body).hexdigest()}"
    return hmac.new(token.encode("utf-8"), msg.encode("utf-8"), hashlib.sha256).hexdigest()


class ApiError(Exception):
    """An error the app shows: *message* in English for logs and old apps, *code* for its translations."""

    def __init__(self, status: HTTPStatus, message: str, code: str = "") -> None:
        super().__init__(message)
        self.status = status
        self.message = message
        self.code = code


def signature(token: str, method: str, path: str, ts: str, nonce: str, body: bytes) -> str:
    return signature_h(token, method, path, ts, nonce, hashlib.sha256(body).hexdigest())


def signature_h(token: str, method: str, path: str, ts: str, nonce: str, body_sha: str) -> str:
    canonical = "\n".join([method.upper(), path, ts, nonce, body_sha])
    return hmac.new(token.encode("utf-8"), canonical.encode("utf-8"), hashlib.sha256).hexdigest()


class Remote:
    def __init__(self, projects: List[Project], token: str, web_dir: Path = WEB_DIR) -> None:
        self.projects = {p.id: p for p in projects}
        self.order = [p.id for p in projects]
        self.token = token
        self.web_dir = web_dir
        self.failures: "OrderedDict[str, List[float]]" = OrderedDict()
        self.nonces: "OrderedDict[str, float]" = OrderedDict()
        self.lock = threading.Lock()
        self.cleaned_at = 0.0

    def project(self, pid: Any) -> Project:
        p = self.projects.get(pid) if isinstance(pid, str) else None
        if p is None:
            raise ApiError(HTTPStatus.NOT_FOUND, "unknown project", "unknown_project")
        return p

    def clean(self, now: float) -> None:
        """Remove gone sessions' inboxes, at most once per CLEAN_EVERY (the first call cleans)."""
        with self.lock:
            if now - self.cleaned_at < CLEAN_EVERY:
                return
            self.cleaned_at = now
        keep = set()
        for p in self.projects.values():
            f = p.flag()
            if f is not None and f["owner"]:
                keep.add(f["owner"])
        clean_inboxes(now, keep)

    def status(self) -> Dict[str, Any]:
        now = int(time.time())
        self.clean(now)
        usage: Dict[str, Any] = parse_usage(_read_head(config_dir() / "autopilot-usage", 4096) or "", now)
        usage.update(read_thresholds())
        return {"version": __version__, "now": now, "limits": usage,
                "projects": [self.projects[i].status(now) for i in self.order]}

    def verify(self, method: str, path: str, headers: Any, body_sha: str, now: float) -> bool:
        """Check a request's signature from its headers alone: `body_sha` is the body's SHA-256 (hex) that the
        signature covers, so a connection is judged before its body is read."""
        ts, nonce, sig = (headers.get(h, "") or "" for h in ("X-AR-Time", "X-AR-Nonce", "X-AR-Sig"))
        if not (re.fullmatch(r"\d{1,12}", ts) and re.fullmatch(r"[0-9a-f]{32}", nonce)
                and re.fullmatch(r"[0-9a-f]{64}", sig)):
            return False
        t = int(ts)
        if t < now - SIG_WINDOW or t > now + FUTURE_SKEW:
            return False   # too old, or from the future (a phone clock ahead corrects itself from the signed 401)
        if t <= STARTED + FUTURE_SKEW:
            return False   # could have been signed before this server started: its nonces were never seen here
        if not hmac.compare_digest(sig, signature_h(self.token, method, path, ts, nonce, body_sha)):
            return False
        with self.lock:   # each nonce once: a recorded request cannot be replayed
            for k in [k for k, t in self.nonces.items() if now - t > 2 * SIG_WINDOW]:
                del self.nonces[k]
            if nonce in self.nonces:
                return False
            self.nonces[nonce] = now
            while len(self.nonces) > 50_000:
                self.nonces.popitem(last=False)
        return True

    def signed_while_starting(self, method: str, path: str, headers: Any, body_sha: str, now: float) -> bool:
        """A correctly signed request refused only because the server has just (re)started: not a pairing problem."""
        ts, nonce, sig = (headers.get(h, "") or "" for h in ("X-AR-Time", "X-AR-Nonce", "X-AR-Sig"))
        if not (re.fullmatch(r"\d{1,12}", ts) and re.fullmatch(r"[0-9a-f]{32}", nonce)
                and re.fullmatch(r"[0-9a-f]{64}", sig)):
            return False
        t = int(ts)
        return (now - SIG_WINDOW <= t <= now + FUTURE_SKEW and t <= STARTED + FUTURE_SKEW
                and hmac.compare_digest(sig, signature_h(self.token, method, path, ts, nonce, body_sha)))

    def throttled(self, addr: str, now: float) -> bool:
        with self.lock:
            recent = [t for t in self.failures.get(addr, []) if now - t < AUTH_WINDOW]
            self.failures[addr] = recent
            return len(recent) >= AUTH_MAX_FAILURES

    def failed(self, addr: str, now: float) -> None:
        with self.lock:
            self.failures.setdefault(addr, []).append(now)
            self.failures.move_to_end(addr)
            while len(self.failures) > 1000:
                self.failures.popitem(last=False)


class BoundedServer(ThreadingHTTPServer):
    """At most MAX_CONNECTIONS connections at a time and MAX_PER_ADDRESS per client address (at most
    MAX_UNAUTH_PER_ADDRESS of them without a valid signature). A new connection must deliver its headers within
    HEADER_DEADLINE seconds; when the server is full a silent unsigned connection is dropped to make room, a paired
    phone's never is. Every connection is cut off REQUEST_DEADLINE seconds after it opened, however slowly it
    trickles bytes."""
    daemon_threads = True
    # On Windows SO_REUSEADDR lets a second server bind the same port while the first keeps answering, so a
    # restart with --new-token would silently not revoke anything. Ask for the port exclusively there.
    allow_reuse_address = os.name != "nt"

    def server_bind(self) -> None:
        if os.name == "nt" and hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
            self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        super().server_bind()

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self.conns: Dict[Any, Dict[str, Any]] = {}   # open connection -> {addr, t, headers, authed}
        self.count_lock = threading.Lock()

    @staticmethod
    def _cut(request: Any) -> None:
        try:
            request.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def _evictable(self, addr: Optional[str], now: float, grace: Optional[float] = None) -> Optional[Any]:
        """The oldest connection that has not shown a valid signature, whatever phase it is in (of `addr` only,
        when given). Signatures are checked as soon as the headers arrive, before any body, so an unsigned
        connection is only ever a slowloris; a paired phone's connection is never chosen.
        Caller holds count_lock."""
        grace = EVICT_AFTER if grace is None else grace
        best, best_t = None, 0.0
        for req, c in self.conns.items():
            if c["authed"] or (addr is not None and c["addr"] != addr):
                continue
            if now - c["t"] < grace:
                continue   # a slow but honest phone gets a moment
            if best is None or c["t"] < best_t:
                best, best_t = req, c["t"]
        return best

    def _take(self, request: Any, addr: str) -> bool:
        now = time.time()
        victims: List[Any] = []
        with self.count_lock:
            mine = [c for c in self.conns.values() if c["addr"] == addr]
            if len(mine) >= MAX_PER_ADDRESS:
                return False
            if sum(1 for c in mine if not c["authed"]) >= MAX_UNAUTH_PER_ADDRESS:
                # one address cannot hold many unauthenticated slots; its oldest goes at once, whatever its age,
                # or a source sharing the phone's address (NAT, forwarder) could recycle sockets and lock it out
                v = self._evictable(addr, now, 0.0)
                if v is None:
                    return False
                victims.append(v)
                self.conns.pop(v, None)
            if len(self.conns) >= MAX_CONNECTIONS:
                v = self._evictable(None, now)   # full: a silent connection makes room, a paired phone never does
                if v is None:
                    return False
                victims.append(v)
                self.conns.pop(v, None)
            self.conns[request] = {"addr": addr, "t": now, "headers": False, "authed": False}
        for v in victims:
            self._cut(v)
        return True

    def handle_error(self, request: Any, client_address: Any) -> None:
        if isinstance(sys.exc_info()[1], OSError):
            return   # a connection we cut (deadline, eviction) or the peer dropped: not worth a traceback
        super().handle_error(request, client_address)

    def mark(self, request: Any, headers: bool = False, authed: bool = False) -> None:
        with self.count_lock:
            c = self.conns.get(request)
            if c:
                c["headers"] = c["headers"] or headers
                c["authed"] = c["authed"] or authed

    def _give(self, request: Any) -> None:
        with self.count_lock:
            self.conns.pop(request, None)

    def process_request(self, request: Any, client_address: Any) -> None:
        if not self._take(request, client_address[0]):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except Exception:
            self._give(request)
            raise

    def process_request_thread(self, request: Any, client_address: Any) -> None:
        def cut_silent() -> None:   # no complete request line and headers yet: a slowloris, not a phone
            with self.count_lock:
                c = self.conns.get(request)
                silent = bool(c) and not c["headers"]
            if silent:
                self._cut(request)
        header_dog = threading.Timer(HEADER_DEADLINE, cut_silent)
        watchdog = threading.Timer(REQUEST_DEADLINE, lambda: self._cut(request))
        for dog in (header_dog, watchdog):
            dog.daemon = True
            dog.start()
        try:
            super().process_request_thread(request, client_address)
        finally:
            header_dog.cancel()
            watchdog.cancel()
            self._give(request)


def make_handler(remote: Remote):
    class Handler(BaseHTTPRequestHandler):
        server_version = f"autopilot-remote/{__version__}"
        sys_version = ""
        timeout = REQUEST_TIMEOUT

        def log_message(self, fmt: str, *args: Any) -> None:   # never log query strings or headers
            if not LOG_REQUESTS:
                return
            try:
                # A malformed request line leaves `path`/`command` unset; whatever the client sent is
                # escaped so control characters (terminal escapes) never reach the console raw.
                path = urlparse(getattr(self, "path", "") or "").path
                status = args[1] if len(args) > 1 else ""
                line = f"{self.address_string()} {getattr(self, 'command', '') or '-'} {path} {status}"
                sys.stderr.write(_printable(line)[:300] + "\n")
            except Exception:   # logging must never break a request
                pass

        # ---- helpers
        def _send(self, status: int, body: bytes, ctype: str, extra: Optional[Dict[str, str]] = None) -> None:
            self.send_response(status)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            for k, v in SECURITY_HEADERS.items():
                self.send_header(k, v)
            if self.path.startswith("/api/"):
                nonce = self.headers.get("X-AR-Nonce", "") or ""
                # Only a request whose signature was accepted gets a signed reply: a signature on an OPTIONS, 401,
                # 404 or 429 would let a man in the middle answer a dropped request with a reply the phone trusts.
                if getattr(self, "_ar_verified", False) and re.fullmatch(r"[0-9a-f]{32}", nonce):
                    self.send_header("X-AR-Reply-Sig", reply_signature(remote.token, nonce, int(status), body))
                # The Android app runs the web app from its own files and calls this API cross-origin. Every
                # API call needs a signature and there are no cookies, so a wildcard origin grants nothing.
                for k, v in CORS_HEADERS.items():
                    self.send_header(k, v)
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def _json(self, status: int, data: Any) -> None:
            self._send(status, json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

        def _error(self, status: int, message: str, code: str = "") -> None:
            # `code` lets the app show the error in its own language; `error` stays for logs and old apps.
            self._json(status, {"error": message, "code": code} if code else {"error": message})

        def _body_length(self) -> int:
            raw = self.headers.get("Content-Length", "0") or "0"
            if not re.fullmatch(r"\d{1,9}", raw.strip()):
                raise ApiError(HTTPStatus.BAD_REQUEST, "bad Content-Length")
            length = int(raw)
            if length > MAX_BODY:
                raise ApiError(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, "request too large")
            return length

        def _read_body(self, length: int, body_sha: str) -> bytes:
            """Read an authenticated body within BODY_DEADLINE seconds in total, and check it is the signed one."""
            if not length:
                body = b""
            else:
                dog = threading.Timer(BODY_DEADLINE, lambda: BoundedServer._cut(self.request))
                dog.daemon = True
                dog.start()
                try:
                    body = self.rfile.read(length)
                finally:
                    dog.cancel()
                if len(body) != length:
                    raise ApiError(HTTPStatus.BAD_REQUEST, "incomplete body")
            if not hmac.compare_digest(hashlib.sha256(body).hexdigest(), body_sha):
                raise ApiError(HTTPStatus.BAD_REQUEST, "body does not match X-AR-Body")
            return body

        def parse_request(self) -> bool:
            ok = super().parse_request()
            mark = getattr(self.server, "mark", None)
            if mark:
                mark(self.request, headers=True)   # the request line and headers arrived in time
            return ok

        def _authorized(self, body_sha: str) -> bool:
            """Judge the request from its headers; on failure answer, read at most 64 KiB of the body for half a second
            (closing with unread data makes Windows send a reset, and the client never sees the 401), and close."""
            now = time.time()
            ok = self._judge(body_sha, now)
            if not ok:
                self.close_connection = True
                self._drain_rejected()
            return ok

        def _drain_rejected(self) -> None:
            raw = (self.headers.get("Content-Length") or "0").strip()
            if not re.fullmatch(r"\d{1,5}", raw) or not 0 < int(raw) <= 65536:
                return
            try:
                self.request.settimeout(0.5)   # bounded: an unsigned client cannot hold the slot any longer
                self.rfile.read(int(raw))
            except OSError:
                pass

        def _judge(self, body_sha: str, now: float) -> bool:
            if remote.verify(self.command, self.path, self.headers, body_sha, now):
                self._ar_verified = True   # from here on, replies to this request are signed (see _send)
                mark = getattr(self.server, "mark", None)
                if mark:
                    mark(self.request, authed=True)   # a paired phone: never dropped for a newcomer
                return True   # a valid signature is never throttled: only an attacker's guesses are
            if remote.signed_while_starting(self.command, self.path, self.headers, body_sha, now):
                self._ar_verified = True   # signed with the token (only too early to accept): the phone may trust "retry"
                self._send(HTTPStatus.SERVICE_UNAVAILABLE,
                           json.dumps({"error": "the server has just started; try again in a few seconds",
                                       "code": "just_started"}).encode(),
                           "application/json; charset=utf-8", {"Retry-After": str(FUTURE_SKEW + 1)})
                return False
            client = self.client_address[0]
            if remote.throttled(client, now):
                self._error(HTTPStatus.TOO_MANY_REQUESTS, "too many failed attempts; try again later", "throttled")
            else:
                remote.failed(client, now)
                reply: Dict[str, Any] = {"error": "not signed with this computer's token: pair the app again",
                                         "code": "unauthorized"}
                # The server time lets a phone with a wrong clock correct itself. It is signed over the
                # request's nonce, so a man in the middle cannot push a false clock onto the phone.
                nonce = self.headers.get("X-AR-Nonce", "") or ""
                if re.fullmatch(r"[0-9a-f]{32}", nonce):
                    reply["now"] = int(now)
                    reply["now_sig"] = hmac.new(remote.token.encode("utf-8"), f"clock\n{nonce}\n{int(now)}".encode(),
                                                hashlib.sha256).hexdigest()
                self._json(HTTPStatus.UNAUTHORIZED, reply)
            return False

        @staticmethod
        def _json_body(body: bytes, ctype: str) -> Dict[str, Any]:
            if "application/json" not in ctype:
                raise ApiError(HTTPStatus.UNSUPPORTED_MEDIA_TYPE, "send application/json")
            try:
                data = json.loads(body.decode("utf-8") or "{}")
            except (ValueError, UnicodeDecodeError, RecursionError):
                raise ApiError(HTTPStatus.BAD_REQUEST, "invalid JSON")
            if not isinstance(data, dict):
                raise ApiError(HTTPStatus.BAD_REQUEST, "expected a JSON object")
            return data

        # ---- routes
        def do_OPTIONS(self) -> None:  # noqa: N802   CORS preflight for the Android app
            self._send(HTTPStatus.NO_CONTENT if self.path.startswith("/api/") else HTTPStatus.NOT_FOUND, b"", "text/plain")

        def do_HEAD(self) -> None:  # noqa: N802
            self.do_GET()

        def do_GET(self) -> None:  # noqa: N802
            url = urlparse(self.path)
            try:
                if url.path in STATIC:
                    return self._static(url.path)
                if url.path not in ("/api/status", "/api/log", "/api/decisions", "/api/session", "/api/permissions"):
                    return self._error(HTTPStatus.NOT_FOUND, "not found")
                if not self._authorized(EMPTY_SHA):
                    return
                if url.path == "/api/status":
                    return self._json(HTTPStatus.OK, remote.status())
                pid = parse_qs(url.query).get("id", [""])[0]
                if url.path == "/api/decisions":
                    project = remote.project(pid)
                    f = project.flag()
                    return self._json(HTTPStatus.OK, {"id": pid, "on": f is not None,
                                                      "decisions": project.decisions(f["owner"] if f else "")})
                if url.path == "/api/permissions":
                    return self._json(HTTPStatus.OK, remote.project(pid).permissions())
                if url.path == "/api/session":
                    raw = parse_qs(url.query).get("after", [""])[0]
                    if raw and not re.fullmatch(r"(?:[A-Za-z0-9_-]{8,128}:[0-9a-f]{1,16}:)?[0-9]{1,15}", raw):
                        raise ApiError(HTTPStatus.BAD_REQUEST, "bad cursor", "bad_cursor")
                    out = remote.project(pid).session(raw or None)
                    return self._json(HTTPStatus.OK, dict(out, id=pid))
                self._json(HTTPStatus.OK, {"id": pid, "log": remote.project(pid).log()})
            except ApiError as e:
                self._error(e.status, e.message, e.code)

        def do_POST(self) -> None:  # noqa: N802
            url = urlparse(self.path)
            try:
                if url.path not in ("/api/message", "/api/withdraw", "/api/stop", "/api/pause", "/api/decisions",
                                    "/api/permissions", "/api/shutdown"):
                    return self._error(HTTPStatus.NOT_FOUND, "not found")
                if url.path == "/api/shutdown" and self.client_address[0] not in ("127.0.0.1", "::1"):
                    return self._error(HTTPStatus.NOT_FOUND, "not found")   # `--stop` on this computer only
                length = self._body_length()
                # The signature covers the body's hash, which a client sends in X-AR-Body: it is checked now,
                # before the body is read, so an unsigned connection never gets to hold a slot with a slow body.
                body_sha = (self.headers.get("X-AR-Body", "") or "").lower()
                if not re.fullmatch(r"[0-9a-f]{64}", body_sha):
                    body_sha = ""   # never verifies: answered 401 below
                if not self._authorized(body_sha):
                    return
                body = self._read_body(length, body_sha)
                data = self._json_body(body, self.headers.get("Content-Type", ""))
                if url.path == "/api/shutdown":
                    self._json(HTTPStatus.OK, {"ok": True})
                    threading.Thread(target=self.server.shutdown, daemon=True).start()
                    return
                project = remote.project(data.get("id"))
                if url.path == "/api/message":
                    text = data.get("text")
                    if not isinstance(text, str):
                        raise ApiError(HTTPStatus.BAD_REQUEST, "text must be a string")
                    project.add_message(text, time.time())
                    self._json(HTTPStatus.OK, {"ok": True, "note": "queued: Claude gets it at the run's next step"})
                elif url.path == "/api/withdraw":
                    project.withdraw(data.get("msg"))
                    self._json(HTTPStatus.OK, {"ok": True, "note": "withdrawn: Claude will not get it"})
                elif url.path == "/api/decisions":
                    queued = project.decide(data.get("decision"), data.get("action"), data.get("note"), time.time(),
                                           data.get("fp"))
                    self._json(HTTPStatus.OK, {"ok": True, "queued": queued,
                                               "note": "queued: Claude gets it at the run's next step" if queued
                                               else "already waiting for the run's next step"})
                elif url.path == "/api/permissions":
                    self._json(HTTPStatus.OK, dict(project.set_permissions(data), ok=True))
                elif url.path == "/api/pause":
                    pause = data.get("pause")
                    if not isinstance(pause, bool):
                        raise ApiError(HTTPStatus.BAD_REQUEST, "pause must be true or false")
                    project.set_paused(pause)
                    self._json(HTTPStatus.OK, {"ok": True, "paused": pause, "note":
                               "autopilot will finish the current step and wait" if pause else
                               "pause lifted; if Claude is already idle, type any message at the computer to continue"})
                else:
                    project.request_stop()
                    self._json(HTTPStatus.OK, {"ok": True, "note": "autopilot will finish the current step and stop"})
            except ApiError as e:
                self._error(e.status, e.message, e.code)
            except OSError as e:   # disk full, antivirus lock...: answer instead of dropping the connection
                self._error(HTTPStatus.INTERNAL_SERVER_ERROR, f"could not write on the computer: {e.strerror or e}",
                            "write_failed")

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

    return Handler


# --------------------------------------------------------------------------------------------- main
def stop_running(port: int, token: str, deadline_s: float = FUTURE_SKEW + 5) -> str:
    """Ask the server on this computer to stop: a signed POST to 127.0.0.1. Returns "stopped",
    "not running" or an error text. Retries while a just-started server still refuses signatures."""
    end = time.time() + deadline_s
    while True:
        body = b"{}"
        ts, nonce = str(int(time.time())), secrets.token_hex(16)
        req = Request(f"http://127.0.0.1:{port}/api/shutdown", data=body, method="POST", headers={
            "Content-Type": "application/json", "X-AR-Time": ts, "X-AR-Nonce": nonce,
            "X-AR-Sig": signature(token, "POST", "/api/shutdown", ts, nonce, body),
            "X-AR-Body": hashlib.sha256(body).hexdigest()})
        try:
            with urlopen(req, timeout=5) as resp:
                return "stopped" if resp.status == 200 else f"unexpected answer {resp.status}"
        except HTTPError as e:
            if e.code == HTTPStatus.SERVICE_UNAVAILABLE and time.time() < end:
                time.sleep(1)
                continue
            if e.code in (HTTPStatus.NO_CONTENT, HTTPStatus.UNAUTHORIZED, HTTPStatus.NOT_FOUND):
                return "a server is running on this port but did not accept this computer's token"
            return f"unexpected answer {e.code}"
        except (URLError, OSError):
            return "not running"


def _port(value: str) -> int:
    try:
        n = int(value)
    except ValueError:
        raise argparse.ArgumentTypeError(f"not a port number: {value}") from None
    if not 1 <= n <= 65535:
        raise argparse.ArgumentTypeError(f"port must be 1-65535, not {n}")
    return n


def serve(projects: List[Project], token: str, bind: str, port: int) -> BoundedServer:
    remote = Remote(projects, token)
    httpd = BoundedServer((bind, port), make_handler(remote))
    remote.clean(time.time())   # once this server owns the port; then at most once per CLEAN_EVERY
    return httpd


# ---------------------------------------------------------------------------------------------------------------- autostart
# "If the PC is on, the phone page works": start the server when the user logs in. Only on the user's own command
# (--autostart on); --autostart off removes every trace; status says where it is registered. No admin rights needed:
# Windows HKCU Run key (pythonw: no console window), macOS a LaunchAgent, Linux a systemd user unit, else an XDG
# autostart entry. The entry runs this file with --no-browser; each server start re-points an existing entry at the
# current file, so a plugin update (a new cache folder) never leaves a dead path behind.
AUTOSTART_NAME = "VobankAutopilotRemote"
AUTOSTART_LABEL = "com.vobank.autopilot-remote"


def _autostart_command(server: Path) -> List[str]:
    exe = Path(sys.executable)
    if os.name == "nt":
        w = exe.with_name("pythonw.exe")
        exe = w if w.is_file() else exe
    return [str(exe), str(server.resolve()), "--no-browser"]


def _quote_windows(args: List[str]) -> str:
    return " ".join('"%s"' % a if (" " in a or not a) else a for a in args)


def _autostart_paths(home: Path) -> Dict[str, Path]:
    return {"launchd": home / "Library" / "LaunchAgents" / f"{AUTOSTART_LABEL}.plist",
            "systemd": home / ".config" / "systemd" / "user" / "autopilot-remote.service",
            "xdg": home / ".config" / "autostart" / "autopilot-remote.desktop"}


def _run_quiet(cmd: List[str]) -> bool:
    try:
        return subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def _winreg():   # imported lazily: the module exists on Windows only (tests replace this function)
    import winreg
    return winreg


def _installed_copy(server: Path) -> bool:
    """True when this server file lies inside Claude Code's plugin folder (<config>/plugins/), i.e. an installed copy."""
    try:
        cfg = Path(os.environ.get("CLAUDE_CONFIG_DIR") or (Path.home() / ".claude")).resolve()
        server.resolve().relative_to(cfg / "plugins")
        return True
    except (ValueError, OSError):
        return False


def autostart(action: str, server: Path, home: Optional[Path] = None, system: Optional[str] = None) -> Tuple[bool, str]:
    """on / off / status / refresh for the login autostart. Returns (ok, message). refresh only re-points an existing
    entry (called at every server start) and is silent when there is none."""
    home = home or Path.home()
    system = system or ("windows" if os.name == "nt" else ("macos" if sys.platform == "darwin" else "linux"))
    cmd = _autostart_command(server)
    paths = _autostart_paths(home)
    if system == "windows":
        wr = _winreg()
        key_path = r"Software\Microsoft\Windows\CurrentVersion\Run"
        try:
            with wr.OpenKey(wr.HKEY_CURRENT_USER, key_path, 0, wr.KEY_READ) as k:
                current = wr.QueryValueEx(k, AUTOSTART_NAME)[0]
        except OSError:
            current = None
        if action == "status":
            return True, (f"on (Windows, at login): {current}" if current else "off")
        if action == "refresh" and current is None:
            return True, ""
        try:
            with wr.CreateKey(wr.HKEY_CURRENT_USER, key_path) as k:
                if action == "off":
                    if current is not None:
                        wr.DeleteValue(k, AUTOSTART_NAME)
                    return True, "off: removed from Windows login startup" if current else "off (was not registered)"
                wr.SetValueEx(k, AUTOSTART_NAME, 0, wr.REG_SZ, _quote_windows(cmd))
        except OSError as e:
            return False, f"cannot change the login startup entry: {e}"
        return True, "on: starts at Windows login (no console window); turn it off with --autostart off"
    if system == "macos":
        p = paths["launchd"]
        if action == "status":
            return True, (f"on (macOS LaunchAgent): {p}" if p.is_file() else "off")
        if action == "refresh" and not p.is_file():
            return True, ""
        if action == "off":
            if not p.is_file():
                return True, "off (was not registered)"
            _run_quiet(["launchctl", "unload", "-w", str(p)])
            p.unlink()
            return True, f"off: removed {p}"
        args = "".join(f"    <string>{a.replace('&', '&amp;').replace('<', '&lt;')}</string>\n" for a in cmd)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                     '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>\n'
                     f"  <key>Label</key><string>{AUTOSTART_LABEL}</string>\n  <key>ProgramArguments</key><array>\n{args}"
                     "  </array>\n  <key>RunAtLoad</key><true/>\n</dict></plist>\n", encoding="utf-8")
        if action == "on":
            _run_quiet(["launchctl", "load", "-w", str(p)])
        return True, f"on: starts at macOS login ({p}); turn it off with --autostart off"
    # Linux and other POSIX: a systemd user unit when systemd runs for the user, else an XDG autostart entry
    unit, desk = paths["systemd"], paths["xdg"]
    if action == "status":
        on = [str(x) for x in (unit, desk) if x.is_file()]
        return True, ("on (at login): " + ", ".join(on)) if on else "off"
    if action == "refresh" and not (unit.is_file() or desk.is_file()):
        return True, ""
    if action == "off":
        gone = []
        if unit.is_file():
            _run_quiet(["systemctl", "--user", "disable", "autopilot-remote.service"])
            unit.unlink(); gone.append(str(unit))
        if desk.is_file():
            desk.unlink(); gone.append(str(desk))
        return True, ("off: removed " + ", ".join(gone)) if gone else "off (was not registered)"
    exec_line = " ".join(shlex.quote(a) for a in cmd)
    use_systemd = unit.is_file() or (action == "on" and _run_quiet(["systemctl", "--user", "show-environment"]))
    if use_systemd:
        unit.parent.mkdir(parents=True, exist_ok=True)
        unit.write_text("[Unit]\nDescription=Autopilot Remote (Vobank): the phone app's server\n\n[Service]\n"
                        f"ExecStart={exec_line}\nRestart=on-failure\n\n[Install]\nWantedBy=default.target\n", encoding="utf-8")
        if action == "on":
            _run_quiet(["systemctl", "--user", "daemon-reload"])
            _run_quiet(["systemctl", "--user", "enable", "autopilot-remote.service"])
        return True, f"on: starts at login (systemd user unit {unit}); turn it off with --autostart off"
    desk.parent.mkdir(parents=True, exist_ok=True)
    desk.write_text("[Desktop Entry]\nType=Application\nName=Autopilot Remote\nComment=The phone app's server (Vobank)\n"
                    f"Exec={exec_line}\nTerminal=false\nX-GNOME-Autostart-enabled=true\n", encoding="utf-8")
    return True, f"on: starts at login ({desk}); turn it off with --autostart off"


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(prog="autopilot-remote", description="Watch and steer autopilot from your phone.")
    ap.add_argument("--project", action="append", default=[], metavar="DIR",
                    help="project folder to watch (repeatable; remembered). Default: remembered list or the current folder")
    ap.add_argument("--add-project", action="append", default=[], metavar="DIR",
                    help="add a project folder to the remembered list (keeps the others)")
    ap.add_argument("--port", type=_port, default=None, help=f"port (default {DEFAULT_PORT}, remembered)")
    ap.add_argument("--local", action="store_true",
                    help="listen on this computer only (use with Tailscale serve / a tunnel; remembered)")
    ap.add_argument("--lan", action="store_true", help="listen on the local network again (undoes a remembered --local)")
    ap.add_argument("--stop", action="store_true",
                    help="stop the server running on this computer (then start it again to add a project)")
    ap.add_argument("--host", default=None, metavar="NAME",
                    help="address the phone should use in the pairing link: a name/IP or a full origin such as "
                         "https://pc.tailnet.ts.net (remembered; empty string to forget)")
    ap.add_argument("--new-token", action="store_true", help="issue a new token: every paired phone must pair again")
    ap.add_argument("--no-browser", action="store_true", help="do not open the pairing page automatically")
    ap.add_argument("--autostart", choices=("on", "off", "status"), default=None,
                    help="start the server when you log in to this computer (on), stop doing so (off), or show it (status)")
    ap.add_argument("--version", action="version", version=__version__)
    args = ap.parse_args(argv)

    # Paths in any language must print even when the output is a pipe (Claude runs the server in the background).
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace", line_buffering=True)   # seen live, not at exit
        except (AttributeError, ValueError):
            pass

    if args.local and args.lan:
        ap.error("--local and --lan contradict each other")
    if args.host:
        try:
            origin_for(args.host.strip(), DEFAULT_PORT)
        except ValueError as e:
            ap.error(str(e))

    if args.autostart:
        if args.autostart == "on" and not load_settings().get("projects"):   # remembered ones only: --autostart saves nothing
            # at login the current folder is the home folder: never watch that by accident
            print("autopilot-remote autostart: no project is remembered yet — start the server once in your project "
                  "(/autopilot-remote:start), then turn autostart on.", file=sys.stderr)
            return 2
        ok, msg = autostart(args.autostart, Path(__file__))
        print(f"autopilot-remote autostart: {msg}")
        return 0 if ok else 1

    settings = load_settings()
    try:
        saved_port = _port(str(settings.get("port") or DEFAULT_PORT))
    except argparse.ArgumentTypeError:
        print(f"autopilot-remote: ignoring the bad port {settings.get('port')!r} in {settings_path()}", file=sys.stderr)
        saved_port = DEFAULT_PORT
    if args.stop:
        token = settings.get("token")
        port = args.port or saved_port
        if not isinstance(token, str):
            print("autopilot-remote: not set up on this computer (no token), nothing to stop.")
            return 0
        outcome = stop_running(port, token)
        print(f"autopilot-remote on port {port}: {outcome}.")
        return 0 if outcome in ("stopped", "not running") else 1
    token = settings.get("token")
    if args.new_token or not isinstance(token, str) or len(token) < 32:
        token = secrets.token_urlsafe(32)   # stored only once this server owns the port (see below)
    if args.project:
        settings["projects"] = [str(Path(p).expanduser().resolve()) for p in args.project]
    for p in args.add_project:
        known = list(settings.get("projects") or [])
        full = str(Path(p).expanduser().resolve())
        if full not in known:
            settings["projects"] = known + [full]
    roots = settings.get("projects") or [str(Path.cwd())]
    if args.port is not None:
        settings["port"] = args.port
    port = args.port or saved_port
    if args.local or args.lan:
        settings["local"] = bool(args.local)   # remembered: a later --add-project must not reopen the LAN
    local = bool(settings.get("local"))
    if args.host is not None:
        settings["host"] = args.host.strip() or None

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

    bind = "127.0.0.1" if local else "0.0.0.0"
    try:
        httpd = serve(projects, token, bind, port)
    except OSError as e:
        # Nothing was saved: a new token or project list only takes effect once a server really runs with it.
        print(f"autopilot-remote: cannot listen on port {port}: {e}. autopilot-remote is probably already "
              "running — stop it first (a second server on another port would keep the old token alive).",
              file=sys.stderr)
        return 1
    settings["token"] = token
    save_settings(settings)
    # An existing login entry follows this file when a plugin update moves it, but only from an installed copy
    # (<config>/plugins/...): a clone, a scratch copy or a test run must never re-point what starts at login.
    if os.environ.get("AUTOPILOT_REMOTE_NO_AUTOSTART") != "1" and _installed_copy(Path(__file__)):
        autostart("refresh", Path(__file__))
    host = settings.get("host") or ("127.0.0.1" if local else lan_address())
    try:
        origin = origin_for(host, port)
    except ValueError as e:   # remembered by an older version (bare IPv6 addresses used to be accepted)
        print(f"autopilot-remote: ignoring the remembered host ({e})", file=sys.stderr)
        host = "127.0.0.1" if local else lan_address()
        origin = origin_for(host, port)
    page = write_pairing_page(origin, token)

    def remove_page(*_: Any) -> None:
        try:
            page.unlink()   # the pairing page holds the token: do not leave it behind
        except OSError:
            pass

    atexit.register(remove_page)
    for name in ("SIGTERM", "SIGBREAK", "SIGHUP"):
        if hasattr(signal, name):
            try:
                signal.signal(getattr(signal, name), lambda *_: (remove_page(), os._exit(0)))
            except (OSError, ValueError):
                pass
    print(f"autopilot-remote {__version__} — watching {len(projects)} project(s): "
          + ", ".join(p.root.name for p in projects))
    print(f"Pair your phone: open {page} on this computer and scan a QR code (the phone connects to {origin}).")
    if local and not settings.get("host"):
        print("Note: --local without --host — only this computer can connect (set --host for Tailscale/tunnels).")
    elif not local:
        print("Listening on your local network. Every request must be signed with the pairing token.")
    print("Stop the server with Ctrl+C, or from another terminal: autopilot-remote --stop.")
    if not args.no_browser:
        try:
            webbrowser.open(page.as_uri())
        except Exception:
            pass
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
        remove_page()
    return 0


if __name__ == "__main__":
    sys.exit(main())
