#!/usr/bin/env python3
"""Flight replay: turn an autopilot run's flight recorder into one self-contained HTML page.

    python tools/replay.py [PROJECT] [--out FILE] [--all] [--include-paths] [--seconds N] [--git DIR]

Reads PROJECT/.claude/autopilot/flight.1.jsonl and flight.jsonl (written by the Stop hook, one JSON line per stop)
and the project's git history, and writes ONE HTML file (default PROJECT/.claude/autopilot/replay.html, printed on
stdout) with no external assets: a scrubbable timeline that plays the run back in --seconds (default 90), the
readiness curve, commits over time, the subscription-limit burn, and every slice of work (the rounds between two
HEADs) with its commits and their diff stats. Light and dark; works offline; no network access.

Privacy: by default the page carries no absolute path, user name or e-mail address: commit authors are left out,
and paths, the user's name and addresses in plan items and commit subjects are masked. --include-paths keeps them.

Standard library only. Git runs read-only (no external diff or textconv, core.fsmonitor off, no optional locks).
Exit code: 0 written, 1 no flight data, 2 bad arguments or output not writable.
"""

from __future__ import annotations

import argparse
import getpass
import html
import json
import os
import re
import subprocess
import sys
import tempfile
import time

HEX = re.compile(r"^[0-9a-f]{7,64}$")
RUNTAG = re.compile(r"^autopilot-start-[A-Za-z0-9_.-]{1,64}$")
MAX_LINES = 20000          # flight lines read (the hook keeps two files of 4000)
MAX_COMMITS_PER_SLICE = 200
MAX_FILES_PER_COMMIT = 60
MAX_TEXT = 300


# --- input -------------------------------------------------------------------------------------------------------

def read_flight(state_dir: str) -> list[dict]:
    """All well-formed lines of flight.1.jsonl then flight.jsonl, oldest first; anything else is skipped."""
    out: list[dict] = []
    for name in ("flight.1.jsonl", "flight.jsonl"):
        p = os.path.join(state_dir, name)
        if not os.path.isfile(p) or os.path.islink(p):
            continue
        with open(p, "rb") as f:
            for raw in f:
                if len(out) >= MAX_LINES:
                    break
                try:
                    rec = json.loads(raw.decode("utf-8", "replace"))
                except ValueError:
                    continue
                if not isinstance(rec, dict) or not isinstance(rec.get("t"), int):
                    continue
                if rec.get("ev") in ("anchor", "stopfailure"):
                    continue   # hook events between stops (SessionStart, StopFailure), not rounds
                out.append(rec)
    out.sort(key=lambda r: r["t"])   # stable: lines of one second keep their order
    return out


def num(v, lo=0, hi=None):
    """An int within bounds, else None."""
    if isinstance(v, bool) or not isinstance(v, (int, float)):
        return None
    v = int(v)
    if v < lo or (hi is not None and v > hi):
        return None
    return v


def normalise(rec: dict) -> dict:
    head = rec.get("head") if isinstance(rec.get("head"), str) else ""
    run = rec.get("run") if isinstance(rec.get("run"), str) else ""
    return {
        "t": rec["t"],
        "round": num(rec.get("round"), 1) or 0,
        "ev": "off" if rec.get("ev") == "off" else "round",
        "why": str(rec.get("why") or "")[:20],
        "progress": rec.get("progress") if isinstance(rec.get("progress"), bool) else None,
        "idle": num(rec.get("idle")),
        "head": head if HEX.match(head) else "",
        "ready": num(rec.get("ready"), 0, 100),
        "item": str(rec.get("item") or "")[:MAX_TEXT],
        "five": num(rec.get("five"), 0, 1000),
        "week": num(rec.get("week"), 0, 1000),
        "lim_age": num(rec.get("lim_age")),
        "run": run if RUNTAG.match(run) else "",   # only a start tag reaches git, never an option
        "wt": rec.get("wt") is True,
    }


def segments(lines: list[dict]) -> list[list[dict]]:
    """Split into runs: a new run starts at round 1, when the round number falls, or when the run tag changes."""
    segs: list[list[dict]] = []
    for r in lines:
        prev = segs[-1][-1] if segs else None
        if (prev is None or r["round"] <= 1 or r["round"] <= prev["round"]
                or (r["run"] and prev["run"] and r["run"] != prev["run"])):
            segs.append([r])
        else:
            segs[-1].append(r)
    return segs


# --- git ---------------------------------------------------------------------------------------------------------

class Git:
    def __init__(self, repo: str):
        self.repo = repo
        self.ok = self._run("rev-parse", "--git-dir") is not None

    def _run(self, *args: str, stdin: str | None = None) -> str | None:
        try:
            p = subprocess.run(
                ["git", "-c", "core.fsmonitor=false", "-c", "color.ui=false", "--no-optional-locks",
                 "-C", self.repo, *args],
                input=stdin.encode() if stdin is not None else None, stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL, timeout=60, check=False)
        except (OSError, subprocess.SubprocessError):
            return None
        if p.returncode != 0:
            return None
        return p.stdout.decode("utf-8", "replace")

    def existing(self, names: list[str]) -> set[str]:
        """Which of the given revisions name a commit (one cat-file call)."""
        if not self.ok or not names:
            return set()
        out = self._run("cat-file", "--batch-check=%(objecttype)",
                        stdin="".join(n + "^{commit}\n" for n in names)) or ""
        found = set()
        for n, line in zip(names, out.splitlines()):
            if line.strip() == "commit":
                found.add(n)
        return found

    def log(self, base: str | None, head: str) -> list[dict]:
        """Commits in base..head (or just head when there is no base), oldest first, with numstat."""
        rng = [f"{base}..{head}"] if base else ["-n", "1", head]
        out = self._run("log", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--reverse",
                        f"--max-count={MAX_COMMITS_PER_SLICE}", "--numstat",
                        "--format=%x1e%H%x1f%ct%x1f%an%x1f%ae%x1f%s", *rng, "--")
        if out is None:
            return []
        commits = []
        for block in out.split("\x1e")[1:]:
            head_line, _, rest = block.partition("\n")
            parts = head_line.split("\x1f")
            if len(parts) < 5:
                continue
            files = []
            add = dele = 0
            for fl in rest.splitlines():
                cols = fl.split("\t", 2)
                if len(cols) != 3:
                    continue
                a = int(cols[0]) if cols[0].isdigit() else None
                d = int(cols[1]) if cols[1].isdigit() else None
                add += a or 0
                dele += d or 0
                if len(files) < MAX_FILES_PER_COMMIT:
                    files.append({"path": cols[2], "add": a, "del": d})
            commits.append({"sha": parts[0], "t": int(parts[1]) if parts[1].isdigit() else 0,
                            "author": parts[2], "email": parts[3], "subject": parts[4],
                            "add": add, "del": dele, "files": files,
                            "nfiles": len(rest.splitlines())})
        return commits


# --- privacy -----------------------------------------------------------------------------------------------------

class Scrubber:
    """Masks absolute paths, the user's name and e-mail addresses in free text (plan items, commit subjects)."""

    WIN = re.compile(r"(?<![\w])[A-Za-z]:[\\/][^\s\"'<>|`]*")
    UNC = re.compile(r"\\\\[^\s\\\"'<>|`]+\\[^\s\"'<>|`]*")
    POSIX = re.compile(r"(?<![\w.~:/\\-])/(?:[^\s/\"'<>`]+/)+[^\s\"'<>`]*")   # /a/b…: two segments at least
    EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")

    def __init__(self, enabled: bool, project: str, extra_names: list[str]):
        self.enabled = enabled
        self.literals: list[tuple[str, str]] = []
        home = os.path.expanduser("~")
        for p, label in ((project, "<project>"), (home, "~")):
            for v in variants(p):
                self.literals.append((v, label))
        self.literals.sort(key=lambda x: -len(x[0]))
        names = set()
        for n in [getpass_user(), os.path.basename(home.rstrip("/\\")), *extra_names]:
            if n and len(n) >= 3:
                names.add(n)
        self.names = [re.compile(r"(?<![\w])" + re.escape(n) + r"(?![\w])", re.I) for n in sorted(names, key=len, reverse=True)]

    def __call__(self, s: str) -> str:
        if not self.enabled or not s:
            return s
        for v, label in self.literals:
            s = re.sub(re.escape(v), lambda _m, lb=label: lb, s, flags=re.I)
        s = self.EMAIL.sub("<email>", s)
        s = self.UNC.sub("<path>", s)
        s = self.WIN.sub("<path>", s)
        s = self.POSIX.sub("<path>", s)
        for rx in self.names:
            s = rx.sub("<user>", s)
        return s


def getpass_user() -> str:
    try:
        return getpass.getuser()
    except Exception:   # noqa: BLE001 — no user name is fine
        return ""


def variants(p: str) -> list[str]:
    """A path as Windows, forward-slash and Git Bash (/c/...) spellings."""
    if not p:
        return []
    p = os.path.abspath(p)
    fwd = p.replace("\\", "/")
    out = {p, fwd}
    m = re.match(r"^([A-Za-z]):/(.*)$", fwd)
    if m:
        out.add(f"/{m.group(1).lower()}/{m.group(2)}")
        out.add(f"/{m.group(1).upper()}/{m.group(2)}")
    return [v.rstrip("/\\") for v in out if len(v.rstrip('/\\')) > 3]


# --- model -------------------------------------------------------------------------------------------------------

def build(lines: list[dict], git: Git, scrub: Scrubber, include_paths: bool, project: str,
          seconds: int, all_runs: bool, nsegs: int) -> dict:
    heads = sorted({r["head"] for r in lines if r["head"]})
    tags = sorted({r["run"] for r in lines if r["run"]})
    known = git.existing(heads + tags)

    # Slices: consecutive lines with the same HEAD. A slice's commits are prev_head..head; the first HEAD of a run
    # counts from the run's start tag when git still knows it (commits made before the run's first stop).
    slices = []
    prev_head = None
    prev_run = None
    cur = None
    for i, r in enumerate(lines):
        if r["run"] != prev_run or (i and r["round"] <= lines[i - 1]["round"]):
            prev_head = r["run"] if r["run"] in known else None
            prev_run = r["run"]
        h = r["head"]
        if cur is None or (h and h != cur["head"]):
            working_on = lines[i - 1]["item"] if i else r["item"]
            commits = []
            if h and h in known:
                if prev_head and prev_head != h:
                    commits = git.log(prev_head, h)
            cur = {"head": h, "from": i, "to": i, "t0": r["t"], "item": scrub(working_on), "commits": commits}
            slices.append(cur)
            if h:
                prev_head = h if h in known else prev_head
        else:
            cur["to"] = i

    for s in slices:
        for c in s["commits"]:
            c["subject"] = scrub(c["subject"][:MAX_TEXT])
            if not include_paths:
                c.pop("author", None)
                c.pop("email", None)
            for f in c["files"]:
                f["path"] = scrub(f["path"][:MAX_TEXT])

    rounds = []
    for r in lines:
        rounds.append({"t": r["t"], "round": r["round"], "ev": r["ev"], "why": r["why"], "progress": r["progress"],
                       "idle": r["idle"], "head": r["head"][:12], "ready": r["ready"], "item": scrub(r["item"]),
                       "five": r["five"], "week": r["week"], "lim_age": r["lim_age"], "run": r["run"]})
    name = os.path.basename(os.path.abspath(project).rstrip("/\\")) or "project"
    data = {
        "v": 1,
        "project": name if include_paths else scrub(name),
        "projectPath": os.path.abspath(project) if include_paths else None,
        "generated": int(time.time()),
        "seconds": seconds,
        "allRuns": all_runs,
        "runsInFile": nsegs,
        "git": git.ok,
        "rounds": rounds,
        "slices": [s for s in slices if s["commits"] or s is slices[0]],
    }
    return data


# --- page --------------------------------------------------------------------------------------------------------

PAGE = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:">
<title>Autopilot replay</title>
<style>
:root{color-scheme:light;--page:#f9f9f7;--surface:#fcfcfb;--ink:#0b0b0b;--ink2:#52514e;--muted:#898781;--grid:#e1e0d9;--axis:#c3c2b7;
--border:rgba(11,11,11,.10);--s1:#2a78d6;--s2:#eb6834;--good:#0ca30c;--idle:#c3c2b7;--crit:#d03b3b;--add:#006300;--del:#d03b3b;--wash:rgba(42,120,214,.08)}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){color-scheme:dark;--page:#0d0d0d;--surface:#1a1a19;--ink:#f0efec;--ink2:#c3c2b7;
--muted:#898781;--grid:#2c2c2a;--axis:#383835;--border:rgba(255,255,255,.10);--s1:#3987e5;--s2:#d95926;--good:#0ca30c;--idle:#4a4a46;--crit:#e66767;--add:#0ca30c;--del:#e66767;--wash:rgba(57,135,229,.12)}}
:root[data-theme="dark"]{color-scheme:dark;--page:#0d0d0d;--surface:#1a1a19;--ink:#f0efec;--ink2:#c3c2b7;--muted:#898781;--grid:#2c2c2a;
--axis:#383835;--border:rgba(255,255,255,.10);--s1:#3987e5;--s2:#d95926;--good:#0ca30c;--idle:#4a4a46;--crit:#e66767;--add:#0ca30c;--del:#e66767;--wash:rgba(57,135,229,.12)}
*{box-sizing:border-box}
body{margin:0;background:var(--page);color:var(--ink);font:14px/1.45 -apple-system,"Segoe UI",system-ui,Roboto,"Helvetica Neue",Arial,sans-serif}
main{max-width:1080px;margin:0 auto;padding:24px 16px 64px}
header{display:flex;gap:12px;align-items:baseline;justify-content:space-between;flex-wrap:wrap}
h1{font-size:22px;margin:0}
h2{font-size:15px;margin:0 0 8px}
.sub{color:var(--ink2)}
button{font:inherit;color:var(--ink);background:var(--surface);border:1px solid var(--border);border-radius:8px;padding:6px 12px;cursor:pointer}
button:hover{background:var(--wash)}
.card{background:var(--surface);border:1px solid var(--border);border-radius:12px;padding:16px;margin-top:16px}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:12px;margin-top:16px}
.tile{background:var(--surface);border:1px solid var(--border);border-radius:12px;padding:12px 14px}
.tile b{display:block;font-size:22px;font-variant-numeric:tabular-nums}
.tile span{color:var(--ink2);font-size:12px}
.player{display:flex;gap:12px;align-items:center;flex-wrap:wrap}
.player input[type=range]{flex:1;min-width:200px;accent-color:var(--s1)}
.now{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:8px 16px;margin-top:12px;font-variant-numeric:tabular-nums}
.now div span{display:block;color:var(--muted);font-size:12px}
.now .wide{grid-column:1/-1}
svg{display:block;width:100%;height:auto;overflow:visible}
svg text{fill:var(--muted);font-size:11px;font-family:inherit}
.legend{display:flex;gap:16px;flex-wrap:wrap;color:var(--ink2);font-size:12px;margin-top:6px}
.legend i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-right:6px;vertical-align:-1px}
.tip{position:fixed;pointer-events:none;background:var(--surface);color:var(--ink);border:1px solid var(--border);border-radius:8px;
padding:6px 9px;font-size:12px;box-shadow:0 4px 14px rgba(0,0,0,.15);display:none;max-width:320px;z-index:5;white-space:pre-line}
.slice{border-top:1px solid var(--grid);padding:10px 0}
.slice:first-of-type{border-top:0}
.slice .meta{color:var(--ink2);font-size:12px}
.commit{margin:6px 0 0 0}
.commit code,.sha{font:12px ui-monospace,SFMono-Regular,Consolas,monospace;color:var(--ink2)}
.add{color:var(--add)}.del{color:var(--del)}
details summary{cursor:pointer;color:var(--ink2)}
.files{margin:4px 0 0 18px;padding:0;list-style:none;font:12px ui-monospace,SFMono-Regular,Consolas,monospace;color:var(--ink2)}
.cur{background:var(--wash);border-radius:8px}
table{border-collapse:collapse;width:100%;font-size:12px;font-variant-numeric:tabular-nums}
th,td{text-align:left;padding:4px 6px;border-bottom:1px solid var(--grid);vertical-align:top}
.scroll{overflow-x:auto}
.empty{color:var(--muted)}
footer{color:var(--muted);font-size:12px;margin-top:24px}
</style>
</head>
<body>
<main>
<header>
  <div><h1 id="title">Autopilot replay</h1><div class="sub" id="subtitle"></div></div>
  <button id="theme" type="button" aria-label="Switch light or dark theme">Theme</button>
</header>
<div class="tiles" id="tiles"></div>
<section class="card" aria-label="Timeline">
  <h2 id="playtitle">Replay</h2>
  <div class="player">
    <button id="play" type="button">Play</button>
    <input id="scrub" type="range" min="0" max="1000" value="1000" aria-label="Position in the run">
    <span id="clock" class="sub"></span>
  </div>
  <svg id="strip" viewBox="0 0 1000 64" role="img" aria-label="Every stop of the run on a time axis"></svg>
  <div class="legend"><span><i style="background:var(--good)"></i>progress</span><span><i style="background:var(--idle)"></i>no progress</span><span><i style="background:var(--crit)"></i>switched off</span><span><i style="background:var(--s1);border-radius:50%"></i>commit</span></div>
  <div class="now" id="now"></div>
</section>
<section class="card"><h2>Readiness, %</h2><svg id="ready" viewBox="0 0 1000 200" role="img" aria-label="Readiness over time"></svg></section>
<section class="card"><h2>Commits so far</h2><svg id="commits" viewBox="0 0 1000 160" role="img" aria-label="Cumulative commits over time"></svg></section>
<section class="card"><h2>Limit burn, % used</h2><svg id="limits" viewBox="0 0 1000 200" role="img" aria-label="Subscription limit use over time"></svg>
  <div class="legend"><span><i style="background:var(--s1)"></i>5-hour window</span><span><i style="background:var(--s2)"></i>weekly</span></div></section>
<section class="card"><h2>Slices of work</h2><div id="slices"></div></section>
<section class="card"><details><summary>Every stop as a table</summary><div class="scroll"><table id="table"></table></div></details></section>
<footer id="foot"></footer>
</main>
<div class="tip" id="tip"></div>
<script type="application/json" id="data">__DATA__</script>
<script>
"use strict";
const D = JSON.parse(document.getElementById("data").textContent);
const R = D.rounds, S = D.slices;
const $ = id => document.getElementById(id);
const NS = "http://www.w3.org/2000/svg";
function el(tag, attrs, text) { const e = document.createElementNS(NS, tag); for (const k in attrs || {}) e.setAttribute(k, attrs[k]); if (text != null) e.textContent = text; return e; }
function h(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
const pad = n => String(n).padStart(2, "0");
function hm(t) { const d = new Date(t * 1000); return pad(d.getHours()) + ":" + pad(d.getMinutes()); }
function dhm(t) { const d = new Date(t * 1000); return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + " " + hm(t); }
function dur(s) { s = Math.max(0, Math.round(s)); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60); return h ? h + " h " + pad(m) + " min" : m + " min"; }
const theme = $("theme");
theme.onclick = () => { const r = document.documentElement; const dark = r.dataset.theme ? r.dataset.theme === "dark" : matchMedia("(prefers-color-scheme: dark)").matches; r.dataset.theme = dark ? "light" : "dark"; };

$("title").textContent = "Autopilot replay — " + D.project;
$("foot").textContent = "Generated " + dhm(D.generated) + " by tools/replay.py from .claude/autopilot/flight.jsonl" + (D.git ? " and git" : " (no git history found)") + ". Self-contained: no network, no external files." + (D.projectPath ? " Project: " + D.projectPath : "");
if (!R.length) { $("subtitle").textContent = "No flight data."; throw new Error("no data"); }

const t0 = R[0].t, t1 = Math.max(R[R.length - 1].t, t0 + 1), span = t1 - t0;
const commits = []; S.forEach((s, i) => s.commits.forEach(c => commits.push({ t: R[s.from].t, c, slice: i })));
const W = 1000, L = 40, RG = 12;
const X = t => L + (t - t0) / span * (W - L - RG);
const runsNote = D.allRuns ? (D.runsInFile + " run(s)") : (D.runsInFile > 1 ? "latest of " + D.runsInFile + " runs (--all for every run)" : "one run");
$("subtitle").textContent = dhm(t0) + " → " + dhm(t1) + " · " + runsNote;
$("playtitle").textContent = "Replay: " + dur(span) + " in " + D.seconds + " seconds";

// tiles
const prog = R.filter(r => r.progress === true).length, rr = R.filter(r => r.ready != null);
const adds = commits.reduce((a, x) => a + x.c.add, 0), dels = commits.reduce((a, x) => a + x.c.del, 0);
const lim = R.filter(r => r.five != null);
const tiles = [
  [dur(span), "wall time"], [String(R.length), "stops recorded"], [R.length ? Math.round(prog / R.length * 100) + "%" : "—", "stops with progress"],
  [String(commits.length), "commits (+" + adds + " / −" + dels + ")"],
  [rr.length ? rr[0].ready + "% → " + rr[rr.length - 1].ready + "%" : "—", "readiness"],
  [lim.length ? lim[0].five + "% → " + lim[lim.length - 1].five + "%" : "—", "5-hour limit used"]];
for (const [v, l] of tiles) { const d = h("div", "tile"); d.append(h("b", null, v), h("span", null, l)); $("tiles").append(d); }

// tooltip
const tip = $("tip");
function showTip(ev, text) { tip.textContent = text; tip.style.display = "block"; const x = Math.min(ev.clientX + 14, innerWidth - tip.offsetWidth - 8); tip.style.left = x + "px"; tip.style.top = (ev.clientY + 14) + "px"; }
function hideTip() { tip.style.display = "none"; }
function idxAt(t) { let lo = 0, hi = R.length - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (R[m].t <= t) lo = m; else hi = m - 1; } return lo; }
function describe(r) { return "#" + r.round + " · " + hm(r.t) + (r.ev === "off" ? " · switched off (" + r.why + ")" : r.progress === true ? " · progress" : r.progress === false ? " · no progress" : "") + (r.ready != null ? "\nreadiness " + r.ready + "%" : "") + (r.item ? "\n" + r.item : "") + (r.five != null ? "\n5h " + r.five + "%" + (r.week != null ? " · week " + r.week + "%" : "") : ""); }

// strip: one tick per stop, a dot per commit
const strip = $("strip");
strip.append(el("line", { x1: L, x2: W - RG, y1: 40, y2: 40, stroke: "var(--axis)" }));
R.forEach(r => { const c = r.ev === "off" ? "var(--crit)" : r.progress ? "var(--good)" : "var(--idle)"; strip.append(el("rect", { x: X(r.t) - 1, y: 28, width: 2, height: 24, rx: 1, fill: c })); });
commits.forEach(x => strip.append(el("circle", { cx: X(x.t), cy: 14, r: 4, fill: "var(--s1)", stroke: "var(--surface)", "stroke-width": 2 })));
strip.append(el("text", { x: L, y: 63 }, hm(t0)), el("text", { x: W - RG, y: 63, "text-anchor": "end" }, hm(t1)));

// line charts: one axis each, step lines (a value holds until the next stop)
function chart(svg, Hh, series, ymax, fmt) {
  const top = 10, bot = Hh - 22, Y = v => bot - v / ymax * (bot - top);
  for (const g of [0, .25, .5, .75, 1]) { const y = Y(g * ymax); svg.append(el("line", { x1: L, x2: W - RG, y1: y, y2: y, stroke: g ? "var(--grid)" : "var(--axis)" })); svg.append(el("text", { x: L - 6, y: y + 4, "text-anchor": "end" }, fmt(g * ymax))); }
  svg.append(el("text", { x: L, y: Hh - 4 }, hm(t0)), el("text", { x: W - RG, y: Hh - 4, "text-anchor": "end" }, hm(t1)));
  let any = false;
  for (const s of series) {
    const pts = s.pts; if (!pts.length) continue; any = true;
    let d = "M" + X(pts[0][0]) + " " + Y(pts[0][1]);
    for (let i = 1; i < pts.length; i++) d += "H" + X(pts[i][0]) + "V" + Y(pts[i][1]);
    d += "H" + X(t1);
    svg.append(el("path", { d, fill: "none", stroke: s.color, "stroke-width": 2, "stroke-linejoin": "round" }));
    if (s.label) { const lp = pts[pts.length - 1]; svg.append(el("text", { x: W - RG, y: Y(lp[1]) - 6, "text-anchor": "end", style: "fill:var(--ink2)" }, s.label + " " + fmt(lp[1]))); }
  }
  if (!any) svg.append(el("text", { x: W / 2, y: Hh / 2, "text-anchor": "middle" }, "no data recorded"));
  const cur = el("line", { y1: top, y2: bot, stroke: "var(--ink2)", "stroke-dasharray": "3 3", visibility: "hidden" });
  const hit = el("rect", { x: L, y: 0, width: W - L - RG, height: Hh, fill: "transparent" });
  svg.append(cur, hit);
  hit.addEventListener("mousemove", ev => { const b = svg.getBoundingClientRect(); const x = (ev.clientX - b.left) / b.width * W; const t = t0 + (x - L) / (W - L - RG) * span; const r = R[idxAt(t)]; showTip(ev, describe(r)); });
  hit.addEventListener("mouseleave", hideTip);
  hit.addEventListener("click", ev => { const b = svg.getBoundingClientRect(); const x = (ev.clientX - b.left) / b.width * W; seek(t0 + (x - L) / (W - L - RG) * span); });
  return cur;
}
const pick = k => R.filter(r => r[k] != null).map(r => [r.t, r[k]]);
let n = 0; const cpts = [[t0, 0]]; commits.forEach(x => cpts.push([x.t, ++n]));
const cmax = Math.max(4, Math.ceil(n / 4) * 4);
const lmax = Math.max(100, ...R.map(r => Math.max(r.five || 0, r.week || 0)));
const cursors = [
  chart($("ready"), 200, [{ pts: pick("ready"), color: "var(--s1)" }], 100, v => Math.round(v) + "%"),
  chart($("commits"), 160, [{ pts: cpts, color: "var(--s1)" }], cmax, v => String(Math.round(v))),
  chart($("limits"), 200, [{ pts: pick("five"), color: "var(--s1)", label: "5h" }, { pts: pick("week"), color: "var(--s2)", label: "week" }], lmax, v => Math.round(v) + "%")];
const scur = el("line", { y1: 4, y2: 56, stroke: "var(--ink)", "stroke-width": 2 }); strip.append(scur);
strip.addEventListener("mousemove", ev => { const b = strip.getBoundingClientRect(); const x = (ev.clientX - b.left) / b.width * W; showTip(ev, describe(R[idxAt(t0 + (x - L) / (W - L - RG) * span)])); });
strip.addEventListener("mouseleave", hideTip);
strip.addEventListener("click", ev => { const b = strip.getBoundingClientRect(); seek(t0 + ((ev.clientX - b.left) / b.width * W - L) / (W - L - RG) * span); });

// slices
const sliceEls = [];
if (!S.some(s => s.commits.length)) $("slices").append(h("p", "empty", D.git ? "No commits between the recorded HEADs." : "No git history found."));
S.forEach((s, i) => {
  if (!s.commits.length) { sliceEls.push(null); return; }
  const box = h("div", "slice"); const a = s.commits.reduce((x, c) => x + c.add, 0), d = s.commits.reduce((x, c) => x + c.del, 0);
  const t = R[s.from].t, back = s.from ? R[s.from - 1].t : t;
  const head = h("div"); head.append(h("b", null, hm(back) + "–" + hm(t)), document.createTextNode(" · " + (s.from === s.to ? "stop #" + R[s.from].round : "stops #" + R[s.from].round + "–" + R[s.to].round) + " · "), h("span", "add", "+" + a), document.createTextNode(" "), h("span", "del", "−" + d));
  box.append(head);
  if (s.item) box.append(h("div", "meta", "working on: " + s.item));
  for (const c of s.commits) {
    const cd = h("details", "commit"); const sm = h("summary");
    sm.append(h("code", null, c.sha.slice(0, 8)), document.createTextNode(" " + c.subject + " "), h("span", "add", "+" + c.add), document.createTextNode(" "), h("span", "del", "−" + c.del), document.createTextNode(" · " + c.nfiles + " file(s)" + (c.author ? " · " + c.author : "")));
    cd.append(sm); const ul = h("ul", "files");
    for (const f of c.files) { const li = h("li"); li.append(h("span", "add", f.add == null ? "bin" : "+" + f.add), document.createTextNode(" "), h("span", "del", f.del == null ? "" : "−" + f.del), document.createTextNode(" " + f.path)); ul.append(li); }
    if (c.nfiles > c.files.length) ul.append(h("li", null, "… " + (c.nfiles - c.files.length) + " more"));
    cd.append(ul); box.append(cd);
  }
  box.addEventListener("click", ev => { if (!(ev.target.closest && ev.target.closest("summary"))) seek(t); });
  $("slices").append(box); sliceEls.push(box);
});

// table view
const tb = $("table"); const hr = h("tr"); for (const c of ["#", "time", "event", "readiness", "5h", "week", "HEAD", "plan item"]) hr.append(h("th", null, c)); tb.append(hr);
for (const r of R) { const tr = h("tr"); for (const v of [r.round, hm(r.t), r.ev === "off" ? "off: " + r.why : r.progress ? "progress" : r.progress === false ? "no progress" : "", r.ready == null ? "" : r.ready + "%", r.five == null ? "" : r.five + "%", r.week == null ? "" : r.week + "%", r.head, r.item]) tr.append(h("td", null, String(v))); tb.append(tr); }

// the player
const now = $("now"), scrub = $("scrub"), clock = $("clock"), play = $("play");
let pos = t1, timer = null, last = 0, curSlice = -1;
function field(label, value, wide) { const d = h("div", wide ? "wide" : null); d.append(h("span", null, label), document.createTextNode(value)); return d; }
function render() {
  const i = idxAt(pos), r = R[i];
  const x = X(pos); for (const c of cursors) { c.setAttribute("x1", x); c.setAttribute("x2", x); c.setAttribute("visibility", "visible"); }
  scur.setAttribute("x1", x); scur.setAttribute("x2", x);
  scrub.value = Math.round((pos - t0) / span * 1000);
  clock.textContent = hm(pos) + " · +" + dur(pos - t0);
  const done = commits.filter(c => c.t <= pos);
  now.replaceChildren(field("stop", "#" + r.round + (r.ev === "off" ? " (switched off: " + r.why + ")" : r.progress ? " (progress)" : r.progress === false ? " (no progress)" : "")),
    field("readiness", r.ready == null ? "—" : r.ready + "%"), field("commits so far", String(done.length) + " (+" + done.reduce((a, x) => a + x.c.add, 0) + " / −" + done.reduce((a, x) => a + x.c.del, 0) + ")"),
    field("limits", r.five == null ? "—" : "5h " + r.five + "%" + (r.week != null ? " · week " + r.week + "%" : "") + (r.lim_age != null && r.lim_age > 900 ? " (stale)" : "")),
    field("HEAD", r.head || "—"), field("plan item", r.item || "—", true));
  let si = -1; for (let k = 0; k < S.length; k++) if (S[k].from <= i && sliceEls[k]) si = k;
  if (si !== curSlice) { if (curSlice >= 0 && sliceEls[curSlice]) sliceEls[curSlice].classList.remove("cur"); if (si >= 0) sliceEls[si].classList.add("cur"); curSlice = si; }
}
function seek(t) { pos = Math.min(t1, Math.max(t0, t)); render(); }
function stop() { if (timer) cancelAnimationFrame(timer); timer = null; play.textContent = "Play"; }
function frame(ts) { const dt = last ? (ts - last) / 1000 : 0; last = ts; pos += dt * span / D.seconds; if (pos >= t1) { pos = t1; render(); stop(); return; } render(); timer = requestAnimationFrame(frame); }
play.onclick = () => { if (timer) { stop(); return; } if (pos >= t1) pos = t0; last = 0; play.textContent = "Pause"; timer = requestAnimationFrame(frame); };
scrub.oninput = () => { stop(); seek(t0 + scrub.value / 1000 * span); };
document.addEventListener("keydown", e => { if (e.target.tagName === "INPUT" && e.key !== " ") return; if (e.key === " ") { e.preventDefault(); play.onclick(); } });
render();
</script>
</body>
</html>
"""


def page(data: dict) -> str:
    blob = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    blob = blob.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    blob = blob.replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
    title = "Autopilot replay — " + data["project"]
    # Data first: a title containing the placeholder text must not capture the blob.
    page = PAGE.replace("__DATA__", blob, 1)
    return page.replace("<title>Autopilot replay</title>", "<title>" + html.escape(title) + "</title>", 1)


def write_atomic(path: str, text: str) -> None:
    folder = os.path.dirname(os.path.abspath(path)) or "."
    fd, tmp = tempfile.mkstemp(prefix=".replay.", suffix=".tmp", dir=folder)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.replace(tmp, path)   # replaces a link at the target, never writes through it
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Write a self-contained HTML replay of an autopilot run from its flight recorder.")
    ap.add_argument("project", nargs="?", default=".", help="project folder (default: the current folder)")
    ap.add_argument("--out", help="output file (default: <project>/.claude/autopilot/replay.html)")
    ap.add_argument("--all", action="store_true", help="every run in the flight files (default: the latest run)")
    ap.add_argument("--include-paths", action="store_true",
                    help="keep absolute paths, user names, e-mail addresses and commit authors in the page")
    ap.add_argument("--seconds", type=int, default=90, help="how long the replay plays (default 90)")
    ap.add_argument("--git", help="the git checkout to read commits from (default: the project)")
    a = ap.parse_args(argv)
    if a.seconds < 5 or a.seconds > 3600:
        print("replay: --seconds must be between 5 and 3600", file=sys.stderr)
        return 2
    project = os.path.abspath(a.project)
    state = os.path.join(project, ".claude", "autopilot")
    if os.path.islink(os.path.join(project, ".claude")) or os.path.islink(state):
        print("replay: the state folder is a symbolic link; refusing to read it", file=sys.stderr)
        return 1
    lines = [normalise(r) for r in read_flight(state)]
    if not lines:
        print(f"replay: no flight data in {os.path.join('.claude', 'autopilot', 'flight.jsonl')} "
              "(the Stop hook writes it while autopilot runs)", file=sys.stderr)
        return 1
    segs = segments(lines)
    chosen = lines if a.all else segs[-1]
    git = Git(os.path.abspath(a.git) if a.git else project)
    scrub = Scrubber(not a.include_paths, project, [])
    data = build(chosen, git, scrub, a.include_paths, project, a.seconds, a.all, len(segs))
    out = os.path.abspath(a.out) if a.out else os.path.join(state, "replay.html")
    try:
        write_atomic(out, page(data))
    except OSError as e:
        print(f"replay: cannot write {out}: {e.strerror}", file=sys.stderr)
        return 2
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
