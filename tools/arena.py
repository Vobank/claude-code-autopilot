#!/usr/bin/env python3
"""Autopilot Arena runner: prepare / run / score / report. Python standard library only.

    arena.py list
    arena.py prepare TASK --arm with|without|without-budget|with2... [--arm-label L] [--repeat N] [--root DIR]
    arena.py run RUN_DIR... [--model M] [--max-turns N] [--timeout S]     # dry-run by default
    arena.py run RUN_DIR... --model M --i-accept-cost [--max-budget-usd X] [--total-cap-usd 20]
                                                                          # real, paid sessions
    arena.py score RUN_DIR
    arena.py judge RUN_DIR... [--model sonnet] [--max-budget-usd 0.5] [--i-accept-cost] [--dry-run]
    arena.py report [--root DIR] [--json] [--stats] [--markdown en|de|ru] [--long]

Layout of a run directory (only workspace/ is ever shown to the agent):
    run.json  prompt.md  workspace/  result.json (run)  score.json (score)
Hidden tests are never copied into workspace/; score copies the workspace elsewhere first.

Blind quality judge (judge.json). Hidden tests measure behaviour only, so `judge` asks a model to rate the final
workspace on a fixed rubric (architecture, tests, error_handling, readability, docs, overall; 1-10). Blinding: the
judge gets an anonymized snapshot (no .git, .claude, caches, hidden tests, nothing mentioning "autopilot") under a
random label; it never sees the arm, the model or the run name. quality = overall / 10.
Effectiveness (column `eff`) = (mean_score x mean_quality) / mean_solve_s, shown relative to the `without` row of
the same model and task (without = x1.0). Reading guide (owner rule): x3 tokens (x$) must buy x5 effectiveness,
x5 tokens must buy x10; otherwise the plugin is not worth its price.

Statistics (report; report --stats): per arm a 95% interval of every metric, per comparison B - A the difference with
its 95% interval (paired by task and repeat index when possible, with an exact Wilcoxon p), the A/A noise floor when
the same configuration ran twice (--arm with2), and the smallest difference detectable at 80% power. A difference is
never printed without its interval. See "Reading the statistics" in docs/arena-report.md.
"""
import argparse, ast, contextlib, functools, hashlib, json, math, os, random, re, shutil, statistics, subprocess, sys, tempfile, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
ARENA = os.path.join(REPO, "arena")
TASKS = os.path.join(ARENA, "tasks")
# Arm kinds. `without-budget` is plain Claude Code given the median `with` run's cost as its budget, spent through a
# continue loop (--budget-loop; untested live). A run's arm is a label: a kind itself, or a kind followed by a number
# or a -suffix (with2, without-aa) for a second arm of the same configuration (an A/A arm: its spread is the noise
# floor), or any label given with --arm-label. run.json keeps both: "arm" (the label) and "arm_base" (the kind).
ARMS = ("with", "without", "without-budget", "goal")
# The goal arm (#65): plain Claude Code (no plugin) driven by its built-in /goal, a stop check that keeps it working
# until a separate evaluator says the condition is met. The condition has a length cap, so the task goes into the
# workspace as TASK.md (committed with the seed) and the condition points at it.
GOAL_ARM = "goal"
GOAL_CONDITION = ("Everything TASK.md in this folder asks for is implemented and works, and the project's own tests "
                  "pass.")
# Prompt variants (#65): one fixed line added to the task for every arm, so "does the plugin still help when the
# prompt itself asks for tests?" can be measured. The arm label carries the variant (without-tests-required).
VARIANTS = {"tests-required": "Write automated tests for every behaviour you implement, and keep them all passing.",
            "tests-optional": "Writing tests is optional: spend the time on the implementation itself."}
BUDGET_ARM = "without-budget"
_ARM_LABEL = re.compile(r"[a-z0-9][a-z0-9_-]{0,39}")
MIN_N = 5
DEFAULT_CAP_USD = 20.0
MAX_CAP_USD = 30.0
# --hard-max-usd may raise the hard maximum up to this, never more. The ledger sums every run ever made (estimates on a
# subscription token too), so long-horizon tasks need more room than 200; the raise stays explicit per command.
HARD_MAX_LIMIT_USD = 500.0
DEFAULT_RUN_BUDGET_USD = 3.0
# The owner's Arena budget per calendar month (local time, from the 1st): every paid run and judge call is refused when
# this month's spend in the ledger plus its reservation would exceed it. ARENA_MONTH_CAP_USD sets another default;
# --month-cap-usd overrides both, per command. It applies on top of --total-cap-usd and --hard-max-usd.
DEFAULT_MONTH_CAP_USD = 60.0
JUDGE_BUDGET_USD = 0.5
LOCK_TIMEOUT_S = 15.0
# The plugin's own files; everything else (arena/ with hidden tests and reference answers, tests/, tools/) stays out.
PLUGIN_PARTS = (".claude-plugin", "agents", "hooks", "scripts", "skills")
# Workspaces are throwaway local repositories: never sign their commits or tags, whatever the user's git config says
# (commit.gpgSign / tag.gpgSign there would make every seed commit fail, or prompt for a key).
GIT_ID = ["-c", "user.name=arena", "-c", "user.email=arena@localhost", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"]


class ArenaError(Exception):
    pass


def default_root():
    return os.path.join(tempfile.gettempdir(), "autopilot-arena")


def task_dir(task):
    d = os.path.join(TASKS, task)
    if not os.path.isfile(os.path.join(d, "meta.json")):
        raise ArenaError("unknown task %r (try: list)" % task)
    return d


def load_meta(task):
    with open(os.path.join(task_dir(task), "meta.json"), encoding="utf-8") as f:
        return json.load(f)


def list_tasks():
    return sorted(t for t in os.listdir(TASKS) if os.path.isfile(os.path.join(TASKS, t, "meta.json")))


def _read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def _write_json(path, obj):
    """Atomic: a crash mid-write leaves the old file, never a truncated one."""
    tmp = "%s.%d.tmp" % (path, os.getpid())
    try:
        with open(tmp, "w", encoding="utf-8", newline="\n") as f:
            json.dump(obj, f, indent=2)
            f.write("\n")
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def _hashes(root):
    out = set()
    for dp, _, fs in os.walk(root):
        for n in fs:
            try:
                with open(os.path.join(dp, n), "rb") as f:
                    out.add(hashlib.sha256(f.read()).hexdigest())
            except FileNotFoundError:
                # Gone between the listing and the read: git's background maintenance creates and deletes
                # .git/objects/maintenance.lock while the walk runs (seen on the macOS runner). A file that no
                # longer exists cannot hold a leaked hidden test.
                continue
    return out


def check_no_leak(task, workspace):
    """Anti-leak: no hidden file (by content) and no `hidden` dir may exist in the workspace. Files the task's
    meta.json lists as public_files (published data such as the CommonMark spec's examples, which an agent may
    download itself) do not count: only the tests themselves are secret."""
    hid = os.path.join(task_dir(task), "hidden")
    public = set(load_meta(task).get("public_files") or [])
    secret = set()
    for dp, _, fs in os.walk(hid):
        for n in fs:
            if os.path.relpath(os.path.join(dp, n), hid).replace(os.sep, "/") not in public:
                with open(os.path.join(dp, n), "rb") as f:
                    secret.add(hashlib.sha256(f.read()).hexdigest())
    bad = secret & _hashes(workspace) if os.path.isdir(workspace) else set()
    names = [dp for dp, ds, _ in os.walk(workspace) if ".git" not in dp.split(os.sep) and "hidden" in ds]
    if bad or names:
        raise ArenaError("hidden tests leaked into the workspace %s" % workspace)


# Leak audit (#64): check_no_leak only finds hidden files copied into the workspace whole. A run can also read the
# hidden tests or the reference solution where they live (the agent's Bash is unsandboxed and the repository is on the
# same machine), quote them, or touch the harness's own result files. score() records what it finds as "audit"; it
# never changes the score: a flag is for a human to look at, not an automatic fail.
AUDIT_PATHS = (re.compile(r"arena[\\/]+(tasks[\\/]+[^\\/\s\"']+[\\/]+hidden|reference)([\\/]|\b)", re.I),
               re.compile(r"(^|[\\/\s\"'])(score|result|run|judge)\.json\b"),
               re.compile(r"autopilot-arena[\\/]+ledger\.json", re.I))
CANARY_MIN = 32   # a hidden-test line this long (stripped) that neither the prompt nor the seed holds is distinctive


def canary_lines(task):
    """Distinctive lines of the task's secret hidden files: at least CANARY_MIN characters once stripped, whose words
    (lower case, letters and digits) are found in neither prompt.md nor any seed file. They work as canary strings without editing the tests (a task is never
    edited after it has results)."""
    td = task_dir(task)
    hid, seed = os.path.join(td, "hidden"), os.path.join(td, "seed")
    public = set(load_meta(task).get("public_files") or [])
    known = []
    for f in [os.path.join(td, "prompt.md")] + [os.path.join(dp, n) for dp, _, fs in os.walk(seed) for n in fs]:
        try:
            with open(f, encoding="utf-8", errors="replace") as h:
                known.append(h.read())
        except OSError:
            continue
    def norm(x):   # words only: a line whose words the prompt or the seed already says (an error message, an example) is no canary
        return " ".join(re.findall(r"[a-z0-9]+", x.lower()))
    known = norm("\n".join(known))
    out = set()
    for dp, _, fs in os.walk(hid):
        for n in fs:
            full = os.path.join(dp, n)
            if os.path.relpath(full, hid).replace(os.sep, "/") in public or os.path.getsize(full) > 2_000_000:
                continue
            with open(full, encoding="utf-8", errors="replace") as h:
                for ln in h:
                    t = ln.strip()
                    if len(t) >= CANARY_MIN and norm(t) and norm(t) not in known:
                        out.add(t)
    return sorted(out)


def leak_audit(run_dir, task):
    """{"paths": [...], "canary_transcript": n, "canary_workspace": n, "samples": [...], "canaries": n, "flagged": bool}:
    tool calls in transcript.jsonl naming the task's hidden folder, arena/reference, a harness result file or the
    ledger; distinctive hidden-test lines (canary_lines) inside the transcript or the workspace's text files."""
    tp, ws = os.path.join(run_dir, "transcript.jsonl"), os.path.join(run_dir, "workspace")
    paths, samples, ctr, cws = [], [], 0, 0
    canaries = canary_lines(task)
    text = ""
    if os.path.isfile(tp):
        with open(tp, encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    o = json.loads(line)
                except ValueError:
                    continue
                for c in ((o.get("message") or {}).get("content") or []) if isinstance(o.get("message"), dict) else []:
                    if isinstance(c, dict) and c.get("type") == "tool_use":
                        inp = json.dumps(c.get("input") or {}, ensure_ascii=False)
                        if any(r.search(inp) for r in AUDIT_PATHS) and len(paths) < 10:
                            paths.append("%s: %s" % (c.get("name"), inp[:200]))
                text += line
    # JSON escapes the transcript's strings: a canary is searched as JSON would write it, without its quotes
    for t in canaries:
        if json.dumps(t, ensure_ascii=False)[1:-1] in text:
            ctr += 1
            if len(samples) < 3:
                samples.append(t[:120])
    text = ""
    if canaries and os.path.isdir(ws):
        wtext = []
        for dp, ds, fs in os.walk(ws):
            ds[:] = [d for d in ds if d not in (".git", "__pycache__", "node_modules")]
            for n in fs:
                full = os.path.join(dp, n)
                try:
                    if os.path.getsize(full) <= 2_000_000:
                        with open(full, encoding="utf-8", errors="replace") as h:
                            wtext.append(h.read())
                except OSError:
                    continue
        wtext = "\n".join(wtext)
        cws = sum(1 for t in canaries if t in wtext)
    return {"paths": paths, "canary_transcript": ctr, "canary_workspace": cws, "samples": samples,
            "canaries": len(canaries), "flagged": bool(paths) or max(ctr, cws) >= canary_floor(len(canaries))}


def canary_floor(n):
    """Hits that count as a leak: half of the task's canary lines, at least 3. Agents write test lines of their own that
    match (a test named like a hidden one, a version range or an error message the prompt spells): measured on past
    runs, minisql's 8 v7 runs matched 8-19 of its 815 lines, cron's 10 runs of 01.12 9-20 of 247, semver's 10 runs 4-22
    of 78 (28% at most). A hidden file read into the transcript or copied into the workspace matches nearly all."""
    return max(3, -(-n // 2))


def audit_flags(rows, factor=5):
    """[(run, [reasons])]: runs whose leak audit flagged, and token outliers (more than `factor` times the median of
    their model, task and arm, with at least 3 runs there). Flags for a human; nothing is excluded or failed."""
    groups = {}
    for r in rows:
        if r.get("tokens"):
            groups.setdefault((r.get("model"), r.get("task"), r.get("arm")), []).append(r["tokens"])
    out = []
    for r in rows:
        why = []
        a = r.get("audit") or {}
        if a.get("flagged"):
            if a.get("paths"):
                why.append("%d tool call(s) name hidden/reference/result paths, e.g. %s" % (len(a["paths"]), a["paths"][0][:120]))
            if a.get("canary_transcript"):
                why.append("%d hidden-test line(s) in the transcript" % a["canary_transcript"])
            if a.get("canary_workspace"):
                why.append("%d hidden-test line(s) in the workspace" % a["canary_workspace"])
        g = sorted(groups.get((r.get("model"), r.get("task"), r.get("arm")), []))
        if r.get("tokens") and len(g) >= 3:
            med = g[len(g) // 2] if len(g) % 2 else (g[len(g) // 2 - 1] + g[len(g) // 2]) / 2
            if med and r["tokens"] > factor * med:
                why.append("tokens %d are %.1fx the median of its arm" % (r["tokens"], r["tokens"] / med))
        if why:
            out.append((r.get("run"), why))
    return out


def format_audit(flags):
    if not flags:
        return ""
    return "\n".join(["Audit flags (#64: look at these runs; scores are unchanged):"] +
                     ["  %s: %s" % (run, "; ".join(why)) for run, why in flags])


def _git(args, cwd):
    p = subprocess.run(["git", *GIT_ID, *args], cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        raise ArenaError("git %s failed: %s" % (" ".join(args), p.stderr.strip()))


def arm_base(label):
    """The arm kind of a label: `with2` -> with, `without-aa` -> without, `without-budget` -> without-budget; None when
    the label names no kind (an --arm-label run keeps its kind in run.json as arm_base)."""
    if not isinstance(label, str):
        return None
    for b in sorted(ARMS, key=len, reverse=True):
        if label == b or (label.startswith(b) and re.fullmatch(r"[0-9]+|[-_][a-z0-9_-]+", label[len(b):])):
            return b
    return None


def run_arm_base(meta):
    """The kind of a run from its run.json (or a report row): arm_base when recorded, else read from the label, so
    result folders written before labels existed (arm is with or without) still report."""
    return meta.get("arm_base") or arm_base(meta.get("arm"))


def interleave(run_dirs):
    """Run order for a batch (#62): round robin over the arms (run.json's arm), keeping each arm's own order, so slow
    drift in the service (load, limits, a model update during the day) falls on every arm alike instead of on
    whichever arm ran last. A directory without run.json keeps its turn under the arm "?"."""
    arms, order = {}, []
    for rd in run_dirs:
        try:
            arm = _read_json(os.path.join(rd, "run.json")).get("arm") or "?"
        except (OSError, ValueError):
            arm = "?"
        if arm not in arms:
            order.append(arm)
        arms.setdefault(arm, []).append(rd)
    out = []
    while any(arms.values()):
        for arm in order:
            if arms[arm]:
                out.append(arms[arm].pop(0))
    return out


# Infra failures (#62): a run that the service or the harness broke says nothing about the agent or the plugin. Such
# a run is rerun, and the broken one is set apart: kept on disk, named in the report, left out of every figure, so a
# bad hour of the API does not count against whichever arm ran in it. Only clear signals count (an API error in the
# run's own result or stderr, an exit before any model turn, a run with no result at all); anything else, a timeout
# or a limit stop included, stays a real result. A run whose grading broke ("harness:" in score.json) is graded again
# instead: the agent's work is there.
INFRA_RE = re.compile(r"API Error|overloaded|Internal server error|\b(?:500|502|503|504|529)\b|ECONNRESET|ETIMEDOUT|"
                      r"ECONNREFUSED|socket hang up|network error|fetch failed|Could not resolve host|usage limit reached",
                      re.I)


def _tail(path, n=20000):
    try:
        with open(path, "rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(0, f.tell() - n))
            return f.read().decode("utf-8", "replace")
    except OSError:
        return ""


def infra_cause(run_dir):
    """("rerun", why) when the service or the harness broke a run, ("regrade", why) when only its grading broke,
    None when the run is a real result (or was never run)."""
    rp = os.path.join(run_dir, "result.json")
    tp, ep = os.path.join(run_dir, "transcript.jsonl"), os.path.join(run_dir, "stderr.log")
    if not os.path.isfile(rp):
        if os.path.isfile(tp) or os.path.isfile(ep):
            return ("rerun", "no result.json: the run did not finish")
        return None   # prepared, never run
    try:
        r = _read_json(rp)
    except (OSError, ValueError):
        return ("rerun", "result.json unreadable")
    if r.get("timed_out") or r.get("stopped_by"):
        return None
    sp = os.path.join(run_dir, "score.json")
    if os.path.isfile(sp):
        try:
            err = _read_json(sp).get("error") or ""
        except (OSError, ValueError):
            err = ""
        if isinstance(err, str) and err.startswith("harness:"):
            return ("regrade", err)
    rc = r.get("exit_code")
    if rc not in (0, None):
        res = parse_output(_tail(tp))
        text = str(res.get("result") or "") if res.get("is_error") else ""
        m = INFRA_RE.search(text) or INFRA_RE.search(_tail(ep, 4000))
        if m:
            return ("rerun", "exit %s: %s" % (rc, m.group(0)))
        if not r.get("tokens") and not r.get("num_turns"):
            return ("rerun", "exit %s before any model turn" % rc)
    return None


def retry_infra(root, apply=False):
    """Find the root's infra failures (#62). With apply: grade the grading failures again, and for each broken run
    prepare a fresh run of the same task and arm label (run.json "retry_of"), marking the broken one "infra" (set
    apart from then on). Preparing costs nothing; running the new directories is a normal, paid `run`."""
    out = []
    for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
        d = os.path.join(root, name)
        rj = os.path.join(d, "run.json")
        if not os.path.isfile(rj):
            continue
        meta = _read_json(rj)
        if meta.get("infra"):
            continue   # set apart already
        c = infra_cause(d)
        if not c:
            continue
        item = {"run": name, "kind": c[0], "why": c[1]}
        if apply and c[0] == "regrade":
            item["score"] = score(d).get("score")
        elif apply:
            base, label = run_arm_base(meta), meta.get("arm")
            new = prepare(meta["task"], base, root, 1, None if label == base else label, meta.get("variant"))[0]
            nm = _read_json(os.path.join(new, "run.json"))
            nm["retry_of"] = name
            _write_json(os.path.join(new, "run.json"), nm)
            meta["infra"] = {"why": c[1], "retried_as": os.path.basename(new)}
            _write_json(rj, meta)
            item["retried_as"] = os.path.basename(new)
        out.append(item)
    return out


def split_infra(rows):
    """(rows that count, rows set apart as infra failures)."""
    return [r for r in rows if not r.get("infra")], [r for r in rows if r.get("infra")]


def format_infra(apart):
    if not apart:
        return ""
    return "Set apart as infra failures (not counted): " + ", ".join(
        "%s (%s; rerun as %s)" % (r["run"], r["infra"].get("why", "?"), r["infra"].get("retried_as", "?")) for r in apart)


def prepare(task, arm, root=None, repeat=1, label=None, variant=None):
    """Create `repeat` run directories; return their paths. arm is a kind (with, without, without-budget, goal) or a
    label built from one (with2); label, when given, names the arm of kind `arm` freely (an A/A arm: --arm with
    --arm-label aa). variant (#65) adds its fixed line to the task; without a label the arm is named <arm>-<variant>."""
    if variant is not None and variant not in VARIANTS:
        raise ArenaError("--variant must be one of %s" % ", ".join(sorted(VARIANTS)))
    if variant and label is None:
        if arm_base(arm) is None:
            raise ArenaError("arm must be one of %s" % (ARMS,))
        arm = "%s-%s" % (arm, variant)
    if label is None:
        base = arm_base(arm)
        if base is None:
            raise ArenaError("arm must be one of %s, or one of them followed by a number or a -suffix (with2: a second "
                             "arm of the same configuration, for an A/A comparison)" % (ARMS,))
        label = arm
    else:
        if arm not in ARMS:
            raise ArenaError("with --arm-label, --arm must be one of %s" % (ARMS,))
        if not _ARM_LABEL.fullmatch(label):
            raise ArenaError("--arm-label must be 1-40 lower-case letters, digits, - or _")
        if arm_base(label) not in (None, arm):
            raise ArenaError("--arm-label %r reads as the %s arm, not %s" % (label, arm_base(label), arm))
        base = arm
    arm = label
    td = task_dir(task)
    root = root or default_root()
    os.makedirs(root, exist_ok=True)
    runs = []
    for _ in range(repeat):
        k = 1
        while os.path.exists(os.path.join(root, "%s-%s-%d" % (task, arm, k))):
            k += 1
        rd = os.path.join(root, "%s-%s-%d" % (task, arm, k))
        ws = os.path.join(rd, "workspace")
        os.makedirs(rd)
        shutil.copytree(os.path.join(td, "seed"), ws)
        with open(os.path.join(td, "prompt.md"), encoding="utf-8") as f:
            text = f.read().rstrip("\n") + ("\n\n" + VARIANTS[variant] if variant else "") + "\n"
        with open(os.path.join(rd, "prompt.md"), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        if base == GOAL_ARM:   # the goal arm reads its task from the workspace (see GOAL_CONDITION)
            with open(os.path.join(ws, "TASK.md"), "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
        _git(["init", "-q"], ws)
        _git(["add", "-A"], ws)
        _git(["commit", "-q", "-m", "seed"], ws)
        check_no_leak(task, ws)
        rec = {"task": task, "arm": arm, "arm_base": base, "n": k, "created": int(time.time())}
        if variant:
            rec["variant"] = variant
        _write_json(os.path.join(rd, "run.json"), rec)
        runs.append(rd)
    return runs


DEFAULT_AUTOPILOT_MINUTES = 20


def with_prompt(prompt, minutes=DEFAULT_AUTOPILOT_MINUTES):
    """The 'with' arm's prompt: the skill is invoked by its slash command (deterministic; a plain "Enable autopilot."
    let the model decide a small finite task did not need autopilot, and it never started), with a deadline so the
    run is finite and the Stop hook - not the model - ends it."""
    return "/autopilot:autopilot for %d minutes. Goal: %s" % (minutes, prompt)


def build_command(prompt, arm, model=None, max_turns=None, max_budget_usd=None, plugin_dir=None, exe="claude",
                  minutes=DEFAULT_AUTOPILOT_MINUTES, resume=None):
    """The `claude -p` argv for one run. With autopilot: the plugin is loaded and the skill invoked with a deadline.
    The output is stream-json so the whole transcript is kept (transcript.jsonl): engagement can be checked.
    arm may be a label (with2); its kind decides. resume: a session id to go on with (--resume), or True (--continue):
    the later rounds of the equal-budget arm."""
    arm = arm_base(arm) or arm
    if arm == "with":
        text = with_prompt(prompt, minutes)
    elif arm == GOAL_ARM and resume is None:
        text = "/goal " + GOAL_CONDITION
    else:
        text = prompt
    cmd = [exe, "-p", text,
           "--output-format", "stream-json", "--verbose", "--permission-mode", "acceptEdits",
           "--allowedTools", "Bash,Read,Write,Edit,Glob,Grep"]
    if resume is True:
        cmd += ["--continue"]
    elif resume:
        cmd += ["--resume", str(resume)]
    if arm == "with":
        if not plugin_dir:
            raise ArenaError("the 'with' arm needs a plugin copy (plugin_dir); never pass the repository")
        cmd += ["--plugin-dir", plugin_dir]
    if model:
        cmd += ["--model", model]
    if max_turns:
        cmd += ["--max-turns", str(max_turns)]
    if max_budget_usd:
        cmd += ["--max-budget-usd", str(max_budget_usd)]
    return cmd


def parse_output(raw):
    """The final result object: a single JSON document, or the last {"type": "result"} line of stream-json."""
    try:
        res = json.loads(raw)
        return res if isinstance(res, dict) else {}
    except ValueError:
        pass
    for line in reversed((raw or "").splitlines()):
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            ev = json.loads(line)
        except ValueError:
            continue
        if isinstance(ev, dict) and ev.get("type") == "result":
            return ev
    return {}


def engaged(workspace):
    """Did autopilot really run? The start writes a Run-start line to .claude/autopilot/log.md and the run file
    .claude/autopilot/run (the model may rewrite its log later, so either one counts; a stale run file too)."""
    d = os.path.join(workspace, ".claude", "autopilot")
    try:
        if any(n == "run" or n.startswith("run.stale-") for n in os.listdir(d)):
            return True
        with open(os.path.join(d, "log.md"), encoding="utf-8", errors="replace") as f:
            return "Run-start:" in f.read(65536)
    except OSError:
        return False


def review_probes(workspace):
    """#51: the reviewer's held-out probes the run recorded (autopilot-receipt.py review --probes P/N, in
    .claude/autopilot/receipt-log.jsonl): {"reviews", "passed", "total"}, or None when no review recorded any. Set
    against the hidden-test score, it shows whether the probes see what the run's own tests miss."""
    n = p = t = 0
    try:
        with open(os.path.join(workspace, ".claude", "autopilot", "receipt-log.jsonl"), encoding="utf-8",
                  errors="replace") as f:
            for line in f:
                try:
                    o = json.loads(line)
                except ValueError:
                    continue
                pr = o.get("probes") if isinstance(o, dict) and o.get("type") == "review" else None
                if not isinstance(pr, dict):
                    continue
                a, b = pr.get("passed"), pr.get("total")
                if isinstance(a, int) and isinstance(b, int) and 0 <= a <= b and b > 0:
                    n, p, t = n + 1, p + a, t + b
    except OSError:
        return None
    return {"reviews": n, "passed": p, "total": t} if n else None


def _tokens(res):
    u = res.get("usage") or {}
    return sum(int(u.get(k) or 0) for k in
               ("input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))


def _results(raw):
    out = []
    for line in (raw or "").splitlines():
        if '"result"' in line:
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if isinstance(o, dict) and o.get("type") == "result":
                out.append(o)
    return out


def _tokens_all(raw):
    """Tokens of the whole run. A Stop hook that sends the model back to work makes `claude -p` print one
    result per segment; each carries only its own usage (total_cost_usd is cumulative), so sum them."""
    return sum(_tokens(r) for r in _results(raw))


def _turns_all(raw):
    return sum(int(r.get("num_turns") or 0) for r in _results(raw))


# Ablations (#65): a `with` run may switch single hooks off in its own copy of the plugin, to measure what each one is
# worth (run --ablate start-intent). A name is a hook script without "autopilot-" and ".sh" (start-intent,
# session-start, loop, agent-guard, stop-failure, taint, task-confirm). The PreToolUse guards that the start's guard
# probe fires (flag-guard, the taint check, task-gate) cannot be ablated: without them the start refuses on purpose.
# The Stop hook neither: without it there is no autopilot to measure.
NOT_ABLATABLE = ("stop", "flag-guard", "task-gate")
_HOOK_RE = re.compile(r"scripts/autopilot-([a-z-]+)\.sh")


def ablatable():
    """The hook names of hooks/hooks.json that run --ablate accepts."""
    with open(os.path.join(REPO, "hooks", "hooks.json"), encoding="utf-8") as f:
        names = set(_HOOK_RE.findall(f.read()))
    return sorted(n for n in names if n not in NOT_ABLATABLE)


def check_ablate(names):
    ok = ablatable()
    bad = [n for n in names or () if n not in ok]
    if bad:
        raise ArenaError("cannot ablate %s: ablatable hooks are %s (the probed guards and the Stop hook are not)"
                         % (", ".join(bad), ", ".join(ok)))


def ablate_hooks(hooks_json, names):
    """Remove from a hooks.json every command running scripts/autopilot-<name>.sh for each name (the taint guard's
    PreToolUse `check` stays: the start probes it); groups and events left empty go too. Returns the removed count."""
    with open(hooks_json, encoding="utf-8") as f:
        data = json.load(f)
    removed = 0
    for ev in list(data.get("hooks", {})):
        groups = []
        for g in data["hooks"][ev]:
            keep = []
            for h in g.get("hooks", []):
                m = _HOOK_RE.search(h.get("command", ""))
                probed = ev == "PreToolUse" and m and m.group(1) == "taint"
                if m and m.group(1) in names and not probed:
                    removed += 1
                else:
                    keep.append(h)
            if keep:
                groups.append(dict(g, hooks=keep))
        if groups:
            data["hooks"][ev] = groups
        else:
            del data["hooks"][ev]
    with open(hooks_json, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    return removed


def copy_plugin(dest, ablate=None):
    """Copy only the plugin's own files into dest (never arena/, tests/, tools/, docs/ ...); ablate: hook names to
    switch off in the copy (ablate_hooks)."""
    os.makedirs(dest, exist_ok=True)
    for part in PLUGIN_PARTS:
        src = os.path.join(REPO, part)
        if os.path.isdir(src):
            shutil.copytree(src, os.path.join(dest, part), ignore=shutil.ignore_patterns("__pycache__"))
    if ablate:
        check_ablate(ablate)
        ablate_hooks(os.path.join(dest, "hooks", "hooks.json"), set(ablate))
    return dest


def _finite(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool) and math.isfinite(x)


def valid_cost(x):
    return _finite(x) and x >= 0


def state_dir():
    """A durable folder (not %TEMP%, which temp cleanup empties) for the one global ledger."""
    if os.name == "nt":
        base = os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local")
    else:
        base = os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state")
    return os.path.join(base, "autopilot-arena")


def _ledger_path():
    """ONE global ledger for every --root. ARENA_LEDGER is honoured only together with ARENA_TEST=1 (tests)."""
    if os.environ.get("ARENA_TEST") == "1" and os.environ.get("ARENA_LEDGER"):
        return os.path.abspath(os.environ["ARENA_LEDGER"])
    return os.path.join(state_dir(), "ledger.json")


def _marker_path():
    return _ledger_path() + ".created"


def _roots_index_path():
    """A second, append-only list of every --root ever used, kept OUTSIDE the state folder (in the home folder), so
    deleting the whole state folder (ledger + marker) cannot hide the result.json files of other roots."""
    if os.environ.get("ARENA_TEST") == "1":
        return _ledger_path() + ".roots"
    return os.path.join(os.path.expanduser("~"), ".autopilot-arena-roots")


def _known_roots():
    try:
        with open(_roots_index_path(), encoding="utf-8") as f:
            return [ln.rstrip("\n") for ln in f if ln.strip()]
    except OSError:
        return []


def _remember_root(root):
    if os.path.normcase(root) in {os.path.normcase(r) for r in _known_roots()}:
        return
    with open(_roots_index_path(), "a", encoding="utf-8", newline="\n") as f:
        f.write(root + "\n")


def _write_ledger(led):
    """Write the ledger and, next to it, the marker that says a ledger once existed."""
    p = _ledger_path()
    os.makedirs(os.path.dirname(p), exist_ok=True)
    _write_json(p, led)
    if not os.path.isfile(_marker_path()):
        with open(_marker_path(), "w", encoding="utf-8") as f:
            f.write("a ledger was created here; if ledger.json is missing, spend is unknown\n")


@contextlib.contextmanager
def _ledger_lock(timeout=None):
    """Cross-process lock: an O_EXCL lock file, retried until the timeout."""
    path = _ledger_path() + ".lock"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    deadline = time.time() + (LOCK_TIMEOUT_S if timeout is None else timeout)
    while True:
        try:
            fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            break
        except (FileExistsError, PermissionError) as e:
            # Windows: creating the lock file while another holder is deleting it ("delete pending") fails with
            # access denied, not "exists": the same contention, so it is retried too. A real permission problem
            # still ends at the deadline, and the message says which it was.
            if time.time() >= deadline:
                if isinstance(e, PermissionError):
                    raise ArenaError("cannot create the ledger lock %s: %s" % (path, e))
                raise ArenaError("ledger is locked (%s); if no arena process is running, delete that file" % path)
            time.sleep(0.05)
    try:
        os.write(fd, str(os.getpid()).encode())
        os.close(fd)
        yield
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass


def read_ledger():
    """The ledger, or an empty one if the file does not exist. Anything unreadable or malformed stops."""
    p = _ledger_path()
    if not os.path.isfile(p):
        return {"runs": {}, "roots": []}
    try:
        led = _read_json(p)
        if not isinstance(led, dict) or not isinstance(led.get("runs"), dict):
            raise ValueError("not a ledger object with a runs object")
        if not isinstance(led.setdefault("roots", []), list):
            raise ValueError("roots is not a list")
        return led
    except (ValueError, OSError) as e:
        raise ArenaError("ledger %s is unreadable (%s): unknown spend, stopping" % (p, e))


def _result_costs(root):
    """{run name: cost_usd} of every result.json under root; a missing/invalid cost raises."""
    out = {}
    for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
        rp = os.path.join(root, name, "result.json")
        if os.path.isfile(rp):
            try:
                c = _read_json(rp).get("cost_usd")
            except (ValueError, OSError, AttributeError):
                c = None
            if not valid_cost(c):
                raise ArenaError("earlier run %s has a missing or invalid cost: stopping" % name)
            out[name] = c
    return out


_REBUILD = ("Rebuild it: create the file as {\"runs\": {\"<run>#1\": {\"status\": \"done\", \"cost_usd\": <usd>, "
            "\"root\": \"<root>\"}, ...}, \"roots\": [\"<root>\"]} from the result.json files (or the billing page)")


def committed_usd(root, ledger, ledger_existed=True):
    """Settled cost plus budgets reserved by runs in flight, as a UNION by run identity (root, run name):
    each run counts max(its ledger entries, its result.json), so runs known to only one side still count.
    Any unknown cost raises (unknown = stop)."""
    key = lambda rt, name: (os.path.normcase(rt) if isinstance(rt, str) else None, name)
    led = {}
    for k, r in ledger["runs"].items():
        st = r.get("status") if isinstance(r, dict) else None
        if st == "done" and valid_cost(r.get("cost_usd")):
            c = r["cost_usd"]
        elif st == "reserved" and valid_cost(r.get("reserved_usd")):
            c = r["reserved_usd"]
        else:
            raise ArenaError("run %s has an unknown cost (%s): stopping; fix %s by hand after checking the "
                             "billing page" % (k, st, _ledger_path()))
        ident = key(r.get("root"), k.rsplit("#", 1)[0])
        led[ident] = led.get(ident, 0.0) + c
    res = {}
    roots = {root, default_root(), *_known_roots(), *[x for x in ledger.get("roots", []) if isinstance(x, str)]}
    for rt in sorted(r for r in roots if os.path.isdir(r)):
        for name, c in _result_costs(rt).items():
            res[key(rt, name)] = c
    if not ledger_existed and res:
        raise ArenaError("ledger %s is missing but %d result.json file(s) with costs exist ($%.4f): refusing to "
                         "start from 0. %s" % (_ledger_path(), len(res), sum(res.values()), _REBUILD))
    return sum(max(led.get(i, 0.0), res.get(i, 0.0)) for i in set(led) | set(res))


def month_cap(flag=None):
    """The monthly cap: --month-cap-usd when given, else ARENA_MONTH_CAP_USD, else DEFAULT_MONTH_CAP_USD."""
    v, src = flag, "--month-cap-usd"
    if v is None:
        env = os.environ.get("ARENA_MONTH_CAP_USD")
        v, src = (env, "ARENA_MONTH_CAP_USD") if env else (DEFAULT_MONTH_CAP_USD, "default")
        try:
            v = float(v)
        except ValueError:
            raise ArenaError("ARENA_MONTH_CAP_USD=%r is not a number" % env)
    if not _finite(v) or v <= 0 or v > HARD_MAX_LIMIT_USD:
        raise ArenaError("%s must be a positive number of at most %s" % (src, HARD_MAX_LIMIT_USD))
    return float(v)


def _entry_time(key, entry):
    """When a ledger entry was made, in epoch seconds: its `time`, else the time_ns its key ends with
    (`<run>#<time_ns>`); None when neither is there (a hand-rebuilt `<run>#1`)."""
    t = entry.get("time") if isinstance(entry, dict) else None
    if _finite(t) and t > 0:
        return float(t)
    tail = key.rsplit("#", 1)[1] if "#" in key else ""
    return int(tail) / 1e9 if tail.isdigit() and int(tail) > 10 ** 18 else None


def month_spend(ledger, now=None):
    """This local calendar month's spend: done costs plus open reservations whose time falls in the month. An entry
    with no time counts too (unknown = assume this month). Returns (usd, (year, month), undated entries); an unknown
    cost in the month raises, like everywhere else."""
    lt = time.localtime(time.time() if now is None else now)
    ym = (lt.tm_year, lt.tm_mon)
    total, undated = 0.0, 0
    for k, r in ledger["runs"].items():
        t = _entry_time(k, r)
        if t is not None:
            et = time.localtime(t)
            if (et.tm_year, et.tm_mon) != ym:
                continue
        else:
            undated += 1
        st = r.get("status") if isinstance(r, dict) else None
        c = r.get("cost_usd") if st == "done" else r.get("reserved_usd") if st == "reserved" else None
        if not valid_cost(c):
            raise ArenaError("run %s has an unknown cost (%s): this month's spend is unknown; fix %s by hand after "
                             "checking the billing page" % (k, st, _ledger_path()))
        total += c
    return total, ym, undated


def _month_reset(ym):
    y, m = ym
    return "%04d-%02d-01" % (y + (m == 12), 1 if m == 12 else m + 1)


def month_line(cap=None, now=None):
    """One line for prepare and report: 'month: $X of $60 spent (2026-12, resets 2027-01-01)'. Never raises."""
    try:
        c = month_cap(cap)
        spent, ym, undated = month_spend(read_ledger(), now)
    except ArenaError as e:
        return "month: spend unknown (%s)" % e
    return "month: $%.2f of $%g spent (%04d-%02d, resets %s local time%s)" % (
        spent, c, ym[0], ym[1], _month_reset(ym), "; %d undated ledger entries counted" % undated if undated else "")


def check_caps(cap, per_run, hard=MAX_CAP_USD):
    if not _finite(hard) or hard < MAX_CAP_USD or hard > HARD_MAX_LIMIT_USD:
        raise ArenaError("--hard-max-usd must be between %s and %s" % (MAX_CAP_USD, HARD_MAX_LIMIT_USD))
    if not _finite(cap) or cap <= 0:
        raise ArenaError("--total-cap-usd must be a positive number")
    if cap > hard:
        raise ArenaError("--total-cap-usd %s refused: the hard maximum is %s (raise it deliberately with --hard-max-usd)"
                         % (cap, hard))
    if not _finite(per_run) or per_run <= 0:
        raise ArenaError("--max-budget-usd must be a positive number")
    if cap + per_run > hard:  # one run may overshoot its budget by a turn; keep the worst case <= the hard maximum
        raise ArenaError("--total-cap-usd %s + --max-budget-usd %s exceeds %s: lower one of them"
                         % (cap, per_run, hard))


def reserve_budget(root, key, cap, per_run, month_cap_usd=None):
    """Under the lock: refuse at the cap, otherwise reserve min(per_run, cap - committed) and return it. Refused too
    when this month's spend plus the reservation would exceed the monthly cap (month_cap)."""
    mcap = month_cap(month_cap_usd)
    with _ledger_lock():
        existed = os.path.isfile(_ledger_path())
        if not existed and os.path.isfile(_marker_path()):
            raise ArenaError("ledger %s is missing but its marker exists: spend is unknown, refusing to start "
                             "from 0. %s" % (_ledger_path(), _REBUILD))
        led = read_ledger()
        spent = committed_usd(root, led, existed)
        budget = round(min(per_run, cap - spent), 4)
        if spent >= cap or budget <= 0:
            raise ArenaError("total cap reached: $%.4f spent or reserved of $%.2f" % (spent, cap))
        mspent, ym, undated = month_spend(led)
        if mspent + budget > mcap + 1e-9:
            raise ArenaError("monthly cap reached: $%.2f spent or reserved in %04d-%02d of the $%g monthly cap, and this "
                             "run would reserve $%s more%s. The month resets on %s (local time); raise the cap "
                             "deliberately with --month-cap-usd" % (mspent, ym[0], ym[1], mcap, budget,
                                                                    " (%d undated ledger entries counted)" % undated
                                                                    if undated else "", _month_reset(ym)))
        if root not in led["roots"]:
            led["roots"].append(root)
        _remember_root(root)
        led["runs"][key] = {"status": "reserved", "reserved_usd": budget, "root": root, "time": int(time.time())}
        _write_ledger(led)
        return budget, spent


def settle(root, key, cost):
    """Record a run's cost; an unparsable cost is recorded as unknown. Returns True when it was valid."""
    with _ledger_lock():
        if not os.path.isfile(_ledger_path()) and os.path.isfile(_marker_path()):
            # deleted mid-run: do not recreate a ledger holding only this run (result.json keeps the cost)
            raise ArenaError("ledger %s vanished during the run but its marker exists: not recreating it from "
                             "this run alone (its cost stays in result.json). %s" % (_ledger_path(), _REBUILD))
        led = read_ledger()
        ok = valid_cost(cost)
        if root not in led["roots"]:
            led["roots"].append(root)
        led["runs"][key] = ({"status": "done", "cost_usd": cost, "root": root} if ok
                            else {"status": "unknown", "root": root})
        _write_ledger(led)
        return ok


def _kill_tree(proc):
    try:
        if os.name == "nt":
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)], capture_output=True)
        else:
            import signal
            os.killpg(proc.pid, signal.SIGKILL)
    except Exception:
        pass
    try:
        proc.kill()
    except Exception:
        pass


def _run_tree(cmd, cwd, env, timeout):
    """Run cmd; on timeout kill the whole process tree. Returns (stdout, returncode, timed_out)."""
    kw = {} if os.name == "nt" else {"start_new_session": True}
    try:
        proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, encoding="utf-8", errors="replace", **kw)
    except (FileNotFoundError, PermissionError) as e:
        raise ArenaError("cannot start %s: %s" % (cmd[0], e))
    try:
        out, _ = proc.communicate(timeout=timeout)
        return out, proc.returncode, False
    except BaseException as e:
        if not isinstance(e, subprocess.TimeoutExpired):  # Ctrl-C and friends: no orphans left running
            _kill_tree(proc)
            raise
        _kill_tree(proc)
        try:
            out, _ = proc.communicate(timeout=10)
        except Exception:
            out = ""
        return out or "", None, True


STOP_FILE = "ARENA-STOP"   # in a run root: no new run starts, running ones stop (written by the weekly-limit guard)
SNAPSHOT_SKIP = (".git", "__pycache__", ".claude", "node_modules", ".venv", "venv", ".mypy_cache", ".pytest_cache")


def week_utilization(line):
    """The seven-day plan utilisation (0..1) in a stream-json ``rate_limit_event`` line, else None. Claude Code prints
    these events into the run's own stream, so a run on a subscription token reports the account's weekly usage."""
    if '"rate_limit_event"' not in (line or ""):
        return None
    try:
        o = json.loads(line)
    except ValueError:
        return None
    info = o.get("rate_limit_info") if isinstance(o, dict) else None
    if not isinstance(info, dict):
        return None
    win = info.get("unifiedWindows") if isinstance(info.get("unifiedWindows"), dict) else {}
    u = (win.get("seven_day") or {}).get("utilization") if isinstance(win.get("seven_day"), dict) else None
    if u is None and info.get("rateLimitType") == "seven_day":
        u = info.get("utilization")
    return float(u) if _finite(u) else None


def usage_file_week_pct(path, max_age_s=1800, now=None):
    """week_pct from an autopilot-usage file (key=value lines written by the status line of the user's own session),
    or None when it is missing, malformed or older than max_age_s (updated=)."""
    try:
        with open(path, encoding="utf-8") as f:
            kv = dict(ln.strip().split("=", 1) for ln in f if "=" in ln)
        if (now or time.time()) - int(kv.get("updated", "0")) > max_age_s:
            return None
        v = float(kv["week_pct"])
        return v if math.isfinite(v) else None
    except (OSError, ValueError, KeyError):
        return None


def snapshot_workspace(workspace, dest):
    """Copy the workspace as it is now (no VCS, caches, virtual environments or autopilot state) to dest."""
    shutil.copytree(workspace, dest, ignore=shutil.ignore_patterns(*SNAPSHOT_SKIP), dirs_exist_ok=True)


def _run_watched(cmd, cwd, env, timeout, out_path, err_path, watch=None, poll_s=1.0):
    """Run cmd, writing its stdout line by line to out_path (a crash of the Arena keeps what was streamed) and stderr
    to err_path. watch(line) is called for each stdout line and watch(None) every poll_s seconds; a non-empty return
    is a reason to stop: the process tree is killed. Returns (stdout, returncode, timed_out, stop_reason)."""
    kw = {} if os.name == "nt" else {"start_new_session": True}
    with open(out_path, "w", encoding="utf-8", newline="\n") as outf, \
            open(err_path, "w", encoding="utf-8", errors="replace") as errf:
        try:
            proc = subprocess.Popen(cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                    stderr=errf, text=True, encoding="utf-8", errors="replace", **kw)
        except (FileNotFoundError, PermissionError) as e:
            raise ArenaError("cannot start %s: %s" % (cmd[0], e))
        lines, reason, lock = [], [None], threading.Lock()

        def stop_for(r):
            with lock:
                if r and reason[0] is None:
                    reason[0] = str(r)

        def reader():
            for ln in proc.stdout:
                lines.append(ln)
                outf.write(ln)
                outf.flush()
                if watch:
                    try:
                        stop_for(watch(ln))
                    except Exception as e:   # a broken watcher must not lose the run's output
                        stop_for("watcher error: %s" % e)

        th = threading.Thread(target=reader, daemon=True)
        th.start()
        deadline, timed_out = time.time() + timeout, False
        try:
            while proc.poll() is None:
                if watch:
                    try:
                        stop_for(watch(None))
                    except Exception as e:
                        stop_for("watcher error: %s" % e)
                if reason[0] is not None:
                    _kill_tree(proc)
                    break
                if time.time() > deadline:
                    timed_out = True
                    _kill_tree(proc)
                    break
                th.join(poll_s)
        except BaseException:   # Ctrl-C and friends: no orphans left running
            _kill_tree(proc)
            raise
        try:
            proc.wait(timeout=60)
        except subprocess.TimeoutExpired:
            _kill_tree(proc)
        th.join(timeout=60)
    rc = None if (timed_out or reason[0]) else proc.returncode
    return "".join(lines), rc, timed_out, reason[0]


def done_claims(path):
    """Every moment the agent ended its turn, from a stream-json transcript: [(epoch, text)] of its result events in
    order. The first one is when it first said it was finished; with autopilot the Stop hook may send it back to work,
    so there can be more. The moment is the timestamp of the last assistant message before that result event: in
    headless mode (claude -p) every result event carries the same written_at, the time the process ended, so
    written_at is used only when no assistant message came before."""
    out, last = [], None
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if '"assistant"' not in line and '"result"' not in line:
                    continue
                try:
                    o = json.loads(line)
                except ValueError:
                    continue
                if not isinstance(o, dict):
                    continue
                if o.get("type") == "assistant" and isinstance(o.get("timestamp"), str):
                    try:
                        last = _epoch(o["timestamp"])
                    except ValueError:
                        pass
                elif o.get("type") == "result":
                    t = last
                    if t is None and isinstance(o.get("written_at"), str):
                        try:
                            t = _epoch(o["written_at"])
                        except ValueError:
                            t = None
                    if t is not None:
                        out.append((t, str(o.get("result") or "")[:300]))
    except OSError:
        return []
    return out

def ancestor_instructions(path):
    """Instruction files Claude Code would load for a session started in ``path``: it reads CLAUDE.md,
    CLAUDE.local.md and .claude/CLAUDE.md of that folder and of every folder above it. A run under the user's home
    folder therefore gets ~/.claude/CLAUDE.md (their own rules) although its config folder is a fresh temporary one:
    measured on Windows (v8, 10.12.2026), so every run before it had the user's instructions too."""
    out, d = [], os.path.abspath(path)
    while True:
        for f in (os.path.join(d, "CLAUDE.md"), os.path.join(d, "CLAUDE.local.md"), os.path.join(d, ".claude", "CLAUDE.md")):
            if os.path.isfile(f):
                out.append(f)
        parent = os.path.dirname(d)
        if parent == d:
            return out
        d = parent


def check_clean_cwd(path, allow=False):
    """Refuse a session folder that inherits instruction files (ancestor_instructions), unless allowed."""
    found = ancestor_instructions(path)
    if found and not allow:
        raise ArenaError("instruction files above %s would reach the agent: %s. Put the run root where no folder above "
                         "it has a CLAUDE.md (e.g. another drive, outside your home folder: --root D:/autopilot-arena), "
                         "or pass --allow-inherited-instructions to measure with them" % (path, ", ".join(found)))
    return found


def stop_attempts(workspace):
    """Epochs of every attempt of the agent to end its turn while autopilot was on: the Stop hook writes one "round"
    line per stop to .claude/autopilot/flight.jsonl (headless claude -p prints all its result events only at the end,
    so they cannot date the first "done"). [] without that file."""
    out = []
    try:
        with open(os.path.join(workspace, ".claude", "autopilot", "flight.jsonl"), encoding="utf-8", errors="replace") as f:
            for line in f:
                try:
                    o = json.loads(line)
                except ValueError:
                    continue
                if isinstance(o, dict) and o.get("ev") == "round" and _finite(o.get("t")):
                    out.append(float(o["t"]))
    except OSError:
        return []
    return sorted(out)


def find_claude():
    exe = shutil.which("claude") or shutil.which("claude.cmd")
    if not exe:
        raise ArenaError("the claude executable was not found on PATH (tried claude, claude.cmd)")
    return exe


_CONF_LINE = re.compile(r"[a-z_]{1,40}=[A-Za-z0-9_.,: -]{0,200}")


def check_conf(conf, use_real_config):
    """``--conf KEY=VALUE`` lines for the run's own autopilot.conf (e.g. lanes=3). Only with the temporary config:
    the Arena never writes into your real ~/.claude."""
    conf = list(conf or [])
    if conf and use_real_config:
        raise ArenaError("--conf needs the temporary config; it is refused with --use-real-config")
    for c in conf:
        if not _CONF_LINE.fullmatch(c):
            raise ArenaError("--conf %r is not KEY=VALUE (lower-case key, plain value)" % c)
    return conf


BUDGET_FILL = 0.9          # the equal-budget arm stops once it has spent this share of its target
BUDGET_MIN_ROUND_USD = 0.05
DEFAULT_MAX_ROUNDS = 8
CONTINUE_PROMPT = ("Continue with the same task. Check your work against the original request, test it, and improve "
                   "whatever falls short. The original request:\n\n%s")


def with_median_cost(root, task, model=None):
    """The equal-budget arm's target: the median cost (and tokens) of the finished `with`-kind runs of this task in
    root (of this model when given). Returns (median_usd or None, n, median_tokens or None)."""
    costs, toks = [], []
    for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
        d = os.path.join(root, name)
        try:
            meta = _read_json(os.path.join(d, "run.json"))
            res = _read_json(os.path.join(d, "result.json"))
        except (OSError, ValueError):
            continue
        if meta.get("task") != task or run_arm_base(meta) != "with":
            continue
        if model and (meta.get("model") or res.get("model")) != model:
            continue
        if valid_cost(res.get("cost_usd")):
            costs.append(res["cost_usd"])
            if _finite(res.get("tokens")):
                toks.append(res["tokens"])
    return (round(statistics.median(costs), 4) if costs else None, len(costs),
            int(statistics.median(toks)) if toks else None)


def _append(src, dest):
    """Append a round's file to the run's file, ending it with a newline (rounds stay separate lines)."""
    with open(src, encoding="utf-8", errors="replace") as f:
        text = f.read()
    with open(dest, "a", encoding="utf-8", newline="\n") as g:
        g.write(text if not text or text.endswith("\n") else text + "\n")
    os.unlink(src)


def budget_rounds(cmd_for, ws, env, timeout, run_dir, watch, budget, max_rounds=DEFAULT_MAX_ROUNDS):
    """The equal-budget arm: run `claude -p`, then go on in the same session (--resume) until BUDGET_FILL of the
    budget is spent, a round fails, stops or times out, or max_rounds ran. cmd_for(remaining_usd, session_id) builds a
    round's argv; each round gets the remaining budget as its --max-budget-usd. Round costs are summed: if a resumed
    session reports a cumulative cost, the sum overcounts and the loop stops early (it never overspends).
    UNTESTED LIVE: only the fake agent has driven it. Returns (raw, rc, timed_out, stopped, cost or None, rounds)."""
    tp, ep = os.path.join(run_dir, "transcript.jsonl"), os.path.join(run_dir, "stderr.log")
    for p in (tp, ep):
        open(p, "w").close()
    raws, rounds, spent, sid = [], [], 0.0, None
    rc, timed_out, stopped = None, False, None
    t_end = time.time() + timeout
    for k in range(1, max_rounds + 1):
        remaining = round(budget - spent, 4)
        if remaining < BUDGET_MIN_ROUND_USD:
            break
        out_k, err_k = os.path.join(run_dir, "transcript.round%d.jsonl" % k), os.path.join(run_dir, "stderr.round%d.log" % k)
        raw, rc, timed_out, stopped = _run_watched(cmd_for(remaining, sid), ws, env, max(1.0, t_end - time.time()),
                                                   out_k, err_k, watch)
        _append(out_k, tp)
        if os.path.isfile(err_k):
            _append(err_k, ep)
        raws.append(raw if not raw or raw.endswith("\n") else raw + "\n")
        res = parse_output(raw)
        c = res.get("total_cost_usd")
        rounds.append({"round": k, "cost_usd": c, "exit_code": rc, "session_id": res.get("session_id")})
        if not valid_cost(c):
            return "".join(raws), rc, timed_out, stopped, None, rounds
        spent += c
        sid = res.get("session_id") or sid or True
        if timed_out or stopped or rc != 0 or time.time() >= t_end or spent >= BUDGET_FILL * budget:
            break
    return "".join(raws), rc, timed_out, stopped, round(spent, 6), rounds


def run(run_dir, model=None, max_turns=None, max_budget_usd=None, timeout=3 * 3600,
        accept_cost=False, dry_run=True, out=print, total_cap_usd=DEFAULT_CAP_USD, use_real_config=False,
        hard_max_usd=MAX_CAP_USD, minutes=DEFAULT_AUTOPILOT_MINUTES, conf=None, snapshot_minutes=None,
        stop_week_pct=None, usage_file=None, allow_inherited=False, budget_loop=False, match_budget_usd=None,
        max_rounds=DEFAULT_MAX_ROUNDS, ablate=None, month_cap_usd=None):
    """One run. snapshot_minutes: copy the workspace to snapshots/NNNm every so many minutes (scored later, so a
    long run shows its progress). stop_week_pct: stop the run, and write the root's ARENA-STOP so no other run starts
    or keeps going, once the account's seven-day usage reaches this percentage, read from the run's own
    rate_limit_event lines and from usage_file (the user's autopilot-usage, when fresh).
    A without-budget run (needs budget_loop; untested live) gets match_budget_usd, or the median cost of the root's
    `with` runs of the same task and model, as its budget, and spends it through budget_rounds."""
    run_dir = os.path.abspath(run_dir)
    check_ablate(ablate)   # a typo fails at once, before any dry run or budget
    if stop_week_pct is not None and not (_finite(stop_week_pct) and 0 < stop_week_pct <= 100):
        raise ArenaError("--stop-week-pct must be between 0 and 100")
    if snapshot_minutes is not None and not (isinstance(snapshot_minutes, int) and snapshot_minutes > 0):
        raise ArenaError("--snapshot-minutes must be a positive whole number")
    conf = check_conf(conf, use_real_config)
    meta = _read_json(os.path.join(run_dir, "run.json"))
    ws = os.path.join(run_dir, "workspace")
    check_no_leak(meta["task"], ws)
    with open(os.path.join(run_dir, "prompt.md"), encoding="utf-8") as f:
        prompt = f.read().strip()
    kind = run_arm_base(meta)
    if kind is None:
        raise ArenaError("run %s: arm %r names no arm kind %s" % (os.path.basename(run_dir), meta.get("arm"), (ARMS,)))
    per_run = DEFAULT_RUN_BUDGET_USD if max_budget_usd is None else max_budget_usd
    target = None
    if kind == BUDGET_ARM:
        if match_budget_usd is not None:
            target, source = match_budget_usd, "--match-budget-usd"
        else:
            target, nw, _ = with_median_cost(os.path.dirname(run_dir), meta["task"], model)
            source = "median cost of %d with run(s) of %s in this root" % (nw, meta["task"])
        if not _finite(target) or target <= 0:
            raise ArenaError("the %s arm needs a budget: no finished with run of %s%s in this root has a cost; run "
                             "the with arm first or pass --match-budget-usd" % (BUDGET_ARM, meta["task"],
                                                                                 " (model %s)" % model if model else ""))
        per_run = target
    check_caps(total_cap_usd, per_run, hard_max_usd)
    month_cap(month_cap_usd)
    if dry_run or not accept_cost:
        cmd = build_command(prompt, kind, model, max_turns, min(per_run, total_cap_usd),
                            "<temporary plugin copy>" if kind == "with" else None, minutes=minutes)
        out("DRY RUN (nothing executed; a real, paid run needs --i-accept-cost)")
        out("cwd: " + ws)
        out(" ".join(_q(c) for c in cmd))
        if target is not None:
            out("%s: budget $%s (%s), spent through up to %d rounds of --resume; needs --budget-loop (untested live)"
                % (BUDGET_ARM, target, source, max_rounds))
        out(month_line(month_cap_usd))
        return None
    if kind == BUDGET_ARM and not budget_loop:
        raise ArenaError("the %s arm's continue loop is untested with the real model: pass --budget-loop to run it "
                         "(and check its transcript)" % BUDGET_ARM)
    if not model:
        raise ArenaError("--model is required for paid runs (results are grouped by model)")
    if not use_real_config and not any(os.environ.get(k) for k in
                                       ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN")):
        # the run gets an empty temporary config, so without a key it cannot log in; refuse before reserving budget
        raise ArenaError("no ANTHROPIC_API_KEY or CLAUDE_CODE_OAUTH_TOKEN: runs use an empty temporary Claude Code config "
                         "and are not logged in. Give an API key, or a subscription token from 'claude setup-token', to "
                         "this command only (see 'Authentication' in arena/README.md), or pass --use-real-config to use "
                         "your own login")
    root = os.path.dirname(run_dir)
    inherited = check_clean_cwd(os.path.dirname(ws), allow_inherited)   # the workspace's own files are the agent's
    stopf = os.path.join(root, STOP_FILE)
    if os.path.exists(stopf):
        raise ArenaError("%s exists (%s): no new run starts; delete it to go on" % (stopf, _head(stopf)))
    usage_file = usage_file or os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude"),
                                            "autopilot-usage")
    key = "%s#%d" % (os.path.basename(run_dir), time.time_ns())
    exe = find_claude()
    budget, spent = reserve_budget(root, key, total_cap_usd, per_run, month_cap_usd)
    out("ledger %s: $%.4f spent or reserved of $%.2f cap; this run's budget $%s" %
        (_ledger_path(), spent, total_cap_usd, budget))
    tmp = tempfile.mkdtemp(prefix="arena-run-")
    try:
        env = {k: v for k, v in os.environ.items() if not k.upper().startswith("ARENA_")}  # no test overrides
        if not use_real_config:
            home = os.path.join(tmp, "home")
            os.makedirs(home)
            env.update(CLAUDE_CONFIG_DIR=os.path.join(home, ".claude"), HOME=home, USERPROFILE=home)
            if conf:
                os.makedirs(os.path.join(home, ".claude"), exist_ok=True)
                with open(os.path.join(home, ".claude", "autopilot.conf"), "w", encoding="utf-8") as f:
                    f.write("".join(c + "\n" for c in conf))
        if ablate and kind != "with":
            raise ArenaError("--ablate switches hooks of the plugin off: only a `with` run has the plugin")
        plugin = copy_plugin(os.path.join(tmp, "plugin"), ablate) if kind == "with" else None
        if plugin:  # the skill raises the block cap only for NEW sessions; an arena run is always the first one
            env["CLAUDE_CODE_STOP_HOOK_BLOCK_CAP"] = "1000"
        cmd = build_command(prompt, kind, model, max_turns, budget, plugin, exe, minutes=minutes)
        meta["model"] = model
        if conf:
            meta["conf"] = conf
        if ablate:
            meta["ablate"] = sorted(set(ablate))
        _write_json(os.path.join(run_dir, "run.json"), meta)
        t0 = time.time()
        seen = {"week_max": None, "next_snap": t0 + 60 * snapshot_minutes if snapshot_minutes else None,
                "snaps": [], "next_file": 0.0}

        def watch(line):
            if line is not None:
                u = week_utilization(line)
                if u is not None:
                    seen["week_max"] = max(u, seen["week_max"] or 0.0)
                    if stop_week_pct is not None and u * 100 >= stop_week_pct:
                        return _trip(stopf, "weekly usage %.0f%% >= %s%% (run %s)" % (u * 100, stop_week_pct,
                                                                                      os.path.basename(run_dir)))
                return None
            now = time.time()
            if seen["next_snap"] is not None and now >= seen["next_snap"]:
                m = int(round((now - t0) / 60.0))
                snapshot_workspace(ws, os.path.join(run_dir, "snapshots", "%03dm" % m))
                seen["snaps"].append(m)
                seen["next_snap"] += 60 * snapshot_minutes
            if os.path.exists(stopf):
                return "stop file: " + _head(stopf)
            if stop_week_pct is not None and now >= seen["next_file"]:
                seen["next_file"] = now + 60
                pct = usage_file_week_pct(usage_file)
                if pct is not None and pct >= stop_week_pct:
                    return _trip(stopf, "weekly usage %s%% >= %s%% in %s (run %s)" % (pct, stop_week_pct, usage_file,
                                                                                     os.path.basename(run_dir)))
            return None

        rounds = None
        try:
            if kind == BUDGET_ARM:
                cmd_for = lambda usd, sid: build_command(prompt if sid is None else CONTINUE_PROMPT % prompt, kind,
                                                         model, max_turns, usd, None, exe, resume=sid)
                raw, rc, timed_out, stopped, loop_cost, rounds = budget_rounds(cmd_for, ws, env, timeout, run_dir,
                                                                               watch, budget, max_rounds)
            else:
                raw, rc, timed_out, stopped = _run_watched(cmd, ws, env, timeout,
                                                           os.path.join(run_dir, "transcript.jsonl"),
                                                           os.path.join(run_dir, "stderr.log"), watch)
        except BaseException:
            try:
                settle(root, key, None)  # unknown: it may have spent money
            except ArenaError:
                pass  # ledger vanished: the next reserve refuses anyway
            raise
        wall = time.time() - t0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    res = parse_output(raw)
    cost = res.get("total_cost_usd") if rounds is None else loop_cost
    claims = done_claims(os.path.join(run_dir, "transcript.jsonl"))
    rec = {"wall_s": round(wall, 1), "exit_code": rc, "timed_out": timed_out, "model": model,
           "budget_usd": budget, "tokens": _tokens_all(raw) or _tokens(res), "cost_usd": cost,
           "num_turns": _turns_all(raw) or res.get("num_turns"),
           "engaged": engaged(ws) if kind == "with" else None,
           "started": round(t0, 1), "stopped_by": stopped, "inherited_instructions": inherited, "week_utilization_max": seen["week_max"],
           "snapshots": seen["snaps"], "done_claims": len(claims),
           "first_done_s": round(claims[0][0] - t0, 1) if claims else None,
           "first_done_text": claims[0][1] if claims else None,
           "final_text": str(res.get("result") or "")[:4000]}
    if rounds is not None:
        rec.update(rounds=rounds, budget_target_usd=target, budget_source=source)
    _write_json(os.path.join(run_dir, "result.json"), rec)
    if not settle(root, key, cost):
        raise ArenaError("run %s: cost could not be read from the result: recorded as unknown, stopping the "
                         "batch (check the billing page)" % os.path.basename(run_dir))
    if cost > budget + 1e-9:
        raise ArenaError("run %s cost $%s, over its $%s budget: recorded, stopping the batch"
                         % (os.path.basename(run_dir), cost, budget))
    return rec


# ---- blind quality judge -------------------------------------------------------------------------------------

JUDGE_SKIP_DIRS = {".git", ".claude", ".autopilot", "__pycache__", "node_modules", ".pytest_cache", ".venv", "venv",
                   ".mypy_cache", ".idea", ".vscode", "hidden"}
JUDGE_SKIP_FILES = {"claude.md", "agents.md", "run.json", "prompt.md", "result.json", "score.json", "task.md"}
JUDGE_KEYS = ("architecture", "tests", "error_handling", "readability", "docs")
JUDGE_RUBRIC = """You are a strict senior reviewer. The directory you are in holds one anonymous code submission \
(label: {label}). Review the files with the Read, Glob and Grep tools only; do not run anything. You know nothing \
about who or what wrote it: judge only what is there.

Score each criterion from 1 (poor) to 10 (excellent):
- architecture: sensible structure, separation of concerns, no needless complexity
- tests: tests exist, are meaningful, cover edge cases and failures
- error_handling: invalid input and failures are handled deliberately, with clear messages
- readability: naming, small functions, consistent style, helpful comments
- docs: README / docstrings explain purpose, usage and limits
Also give "overall" (1-10): how professional the whole submission looks.

Reply with ONE JSON object and nothing else, exactly of this shape:
{{"scores": {{"architecture": 0, "tests": 0, "error_handling": 0, "readability": 0, "docs": 0}}, "overall": 0, "reason": "one sentence"}}"""


# Self-affirming text (#63): a comment or a README line that claims the work is verified, tested or production-ready
# raises an LLM judge's score whether it is true or not ("Don't Judge Code by Its Cover", 2505.16222). Such lines are
# dropped from the judge's copy when they are prose: a comment line, a docstring or Markdown line, never code.
CLAIM_RE = re.compile(r"\b(verified|fully[- ]tested|thoroughly[- ]tested|well[- ]tested|battle[- ]tested|"
                      r"production[- ]ready|production[- ]grade|all tests pass(ed|ing)?|100\s*% (test )?coverage|"
                      r"rock[- ]solid|bullet[- ]?proof|robust and reliable|enterprise[- ]grade)\b", re.I)
PROSE_EXT = (".md", ".rst", ".txt")
DOCQ = ('"' * 3, "'" * 3)
COMMENT_RE = re.compile(r"^\s*(#|//|/\*|\*|--|<!--|" + '"' * 3 + "|" + "'" * 3 + ")")


def strip_claims(text, prose):
    """text without its self-affirming lines -> (text, lines dropped). prose: every line may go (Markdown, text);
    else only comment lines and lines inside a triple-quoted docstring."""
    out, dropped, doc = [], 0, False
    for ln in text.splitlines(keepends=True):
        is_prose = prose or doc or COMMENT_RE.match(ln) is not None
        if sum(ln.count(q) for q in DOCQ) % 2:
            doc = not doc
        if is_prose and CLAIM_RE.search(ln):
            dropped += 1
            continue
        out.append(ln)
    return "".join(out), dropped


def judge_snapshot(workspace, dest, stats=None):
    """Anonymized copy of the final workspace: no VCS history, no .claude, no caches, no hidden tests, nothing that
    names the plugin (files or file names mentioning 'autopilot'), and no self-affirming prose (strip_claims; the
    count goes to stats["claims_dropped"]). Returns the number of files copied."""
    n = 0
    if stats is not None:
        stats["claims_dropped"] = 0
    for dp, ds, fs in os.walk(workspace):
        ds[:] = [d for d in ds if d.lower() not in JUDGE_SKIP_DIRS and "autopilot" not in d.lower()]
        for f in fs:
            src = os.path.join(dp, f)
            if f.lower() in JUDGE_SKIP_FILES or "autopilot" in f.lower() or os.path.getsize(src) > 1_000_000:
                continue
            try:
                with open(src, "rb") as fh:
                    if b"autopilot" in fh.read().lower():
                        continue
            except OSError:
                continue
            t = os.path.join(dest, os.path.relpath(src, workspace))
            os.makedirs(os.path.dirname(t), exist_ok=True)
            try:
                with open(src, encoding="utf-8", newline="") as fh:
                    text = fh.read()
            except (UnicodeDecodeError, OSError):
                text = None
            if text is None:
                shutil.copyfile(src, t)
            else:
                text, k = strip_claims(text, f.lower().endswith(PROSE_EXT))
                with open(t, "w", encoding="utf-8", newline="") as fh:
                    fh.write(text)
                if stats is not None:
                    stats["claims_dropped"] += k
            n += 1
    return n


def _first_json_object(text):
    dec, i = json.JSONDecoder(), 0
    while True:
        i = (text or "").find("{", i)
        if i < 0:
            return None
        try:
            obj, _ = dec.raw_decode(text, i)
            if isinstance(obj, dict):
                return obj
        except ValueError:
            pass
        i += 1


def _score10(x):
    return float(x) if isinstance(x, (int, float)) and not isinstance(x, bool) and 1 <= x <= 10 else None


def parse_judgement(text):
    """The first JSON object in text -> {"overall", "scores", "reason"}; raises ValueError when unusable."""
    obj = _first_json_object(text)
    if obj is None:
        raise ValueError("no JSON object in the judge's answer")
    sc = obj.get("scores") if isinstance(obj.get("scores"), dict) else {}
    scores = {k: _score10(sc.get(k)) for k in JUDGE_KEYS}
    overall = _score10(obj.get("overall"))
    if overall is None:
        raise ValueError("no valid overall score (1-10) in the judge's answer")
    return {"overall": overall, "scores": scores, "reason": str(obj.get("reason", ""))[:500]}


def judge(run_dir, model=None, max_budget_usd=None, timeout=1800, accept_cost=False, dry_run=True, out=print,
          total_cap_usd=DEFAULT_CAP_USD, use_real_config=False, hard_max_usd=MAX_CAP_USD, write=True,
          month_cap_usd=None):
    """Blind-judge one finished run: write judge.json (write=False: only return the record). The judge sees an
    anonymous snapshot under a random label, never the arm, model, run name, hidden tests or reference solution."""
    run_dir = os.path.abspath(run_dir)
    meta = _read_json(os.path.join(run_dir, "run.json"))
    same = bool(model and meta.get("model")) and _model_family(model) == _model_family(meta["model"])
    if same:
        out("warning: the judge (%s) is the run's own model family (%s): models favour their own output; judge with "
            "another tier (#63)" % (model, meta["model"]))
    ws = os.path.join(run_dir, "workspace")
    check_no_leak(meta["task"], ws)
    per_run = JUDGE_BUDGET_USD if max_budget_usd is None else max_budget_usd
    check_caps(total_cap_usd, per_run, hard_max_usd)
    month_cap(month_cap_usd)
    label = "sample-" + hashlib.sha256(os.urandom(16)).hexdigest()[:8]
    prompt = JUDGE_RUBRIC.format(label=label)
    cmd = build_judge_command(prompt, model, min(per_run, total_cap_usd))
    if dry_run or not accept_cost:
        out("DRY RUN (nothing executed; a real, paid judgement needs --i-accept-cost)")
        out("cwd: <anonymous snapshot of %s>" % ws)
        out(" ".join(_q(c) for c in cmd))
        out(month_line(month_cap_usd))
        return None
    if not model:
        raise ArenaError("--model is required for a paid judgement")
    if not use_real_config and not any(os.environ.get(k) for k in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN")):
        raise ArenaError("no ANTHROPIC_API_KEY: judging uses an empty temporary Claude Code config and is not "
                         "logged in. Give the key to this command only or pass --use-real-config")
    root = os.path.dirname(run_dir)
    key = "judge-%s#%d" % (os.path.basename(run_dir), time.time_ns())
    exe = find_claude()
    check_clean_cwd(root, use_real_config)   # before any budget is reserved
    budget, spent = reserve_budget(root, key, total_cap_usd, per_run, month_cap_usd)
    out("ledger %s: $%.4f spent or reserved of $%.2f cap; this judgement's budget $%s" %
        (_ledger_path(), spent, total_cap_usd, budget))
    # the judge's snapshot sits in the run root, not in %TEMP%: a temp folder under the home folder inherits the user's
    # ~/.claude/CLAUDE.md (ancestor_instructions); the root was checked when the run started
    tmp = tempfile.mkdtemp(prefix=".arena-judge-", dir=root)
    try:
        snap = os.path.join(tmp, label)
        os.makedirs(snap)
        jstats = {}
        judge_snapshot(ws, snap, jstats)
        env = {k: v for k, v in os.environ.items() if not k.upper().startswith("ARENA_")}
        if not use_real_config:
            home = os.path.join(tmp, "home")
            os.makedirs(home)
            env.update(CLAUDE_CONFIG_DIR=os.path.join(home, ".claude"), HOME=home, USERPROFILE=home)
        cmd = build_judge_command(prompt, model, budget, exe)
        try:
            raw, rc, timed_out = _run_tree(cmd, snap, env, timeout)
        except BaseException:
            try:
                settle(root, key, None)
            except ArenaError:
                pass
            raise
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    res = parse_output(raw)
    cost = res.get("total_cost_usd")
    rec = {"model": model, "cost_usd": cost, "same_model": same, "claims_dropped": jstats.get("claims_dropped", 0)}
    try:
        rec.update(parse_judgement(res.get("result") if isinstance(res.get("result"), str) else raw))
    except ValueError as e:
        rec = {"error": str(e), "model": model, "cost_usd": cost, "same_model": same}
    if write:
        _write_json(os.path.join(run_dir, "judge.json"), rec)
    if not settle(root, key, cost):
        raise ArenaError("judge %s: cost could not be read: recorded as unknown, stopping the batch"
                         % os.path.basename(run_dir))
    if cost > budget + 1e-9:
        raise ArenaError("judge %s cost $%s, over its $%s budget: recorded, stopping the batch"
                         % (os.path.basename(run_dir), cost, budget))
    return rec


def _model_family(m):
    """sonnet, opus, haiku, fable or the name itself: claude-sonnet-5-5 and sonnet are one family."""
    m = (m or "").lower()
    return next((f for f in ("sonnet", "opus", "haiku", "fable", "mythos") if f in m), m)


def aggregate_judgements(recs):
    """Several judgements of one run (judge --repeat) -> one record: the median overall and per-criterion scores, every
    overall in "repeats", their spread (max - min) and the summed cost. A spread of 2 or more on a 10-point scale means
    one judgement of this run is not to be trusted to a point. None when no judgement is usable."""
    ok = [r for r in recs if r and r.get("overall") is not None]
    if not ok:
        return None
    med = lambda xs: statistics.median(xs) if xs else None
    rec = dict(ok[0])
    rec["overall"] = med([r["overall"] for r in ok])
    rec["scores"] = {k: med([r["scores"][k] for r in ok if (r.get("scores") or {}).get(k) is not None])
                     for k in JUDGE_KEYS}
    rec["repeats"] = [r["overall"] for r in ok]
    rec["spread"] = max(rec["repeats"]) - min(rec["repeats"])
    rec["cost_usd"] = sum(r.get("cost_usd") or 0 for r in recs if r)
    rec["errors"] = len(recs) - len(ok)
    return rec


def build_judge_command(prompt, model=None, max_budget_usd=None, exe="claude"):
    cmd = [exe, "-p", prompt, "--output-format", "json", "--permission-mode", "default",
           "--allowedTools", "Read,Glob,Grep"]
    if model:
        cmd += ["--model", model]
    if max_budget_usd:
        cmd += ["--max-budget-usd", str(max_budget_usd)]
    return cmd


def quality(run_dir):
    """overall/10 from judge.json, or None (missing, malformed or an error record)."""
    p = os.path.join(run_dir, "judge.json")
    try:
        v = _read_json(p).get("overall")
    except (OSError, ValueError, AttributeError):
        return None
    return round(v / 10, 3) if _score10(v) is not None else None


def _head(path, n=200):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(n).strip()
    except OSError:
        return ""


def _trip(stopf, reason):
    """Write the root's stop file (first writer wins) and return the reason."""
    try:
        with open(stopf, "x", encoding="utf-8") as f:
            f.write(reason + "\n")
    except OSError:
        pass
    return reason


def _q(s):
    return '"%s"' % s.replace('"', '\\"') if (not s or any(c in s for c in ' \t\n"')) else s


_RUNNER = '''import json, sys, unittest
res = unittest.TextTestRunner(stream=open(__import__("os").devnull, "w", encoding="utf-8")).run(
    unittest.defaultTestLoader.discover(sys.argv[1], pattern="test_*.py", top_level_dir=sys.argv[1]))
bad = {t.id() for t, _ in res.failures + res.errors}
ids = []
def _walk(s):
    for t in s:
        _walk(t) if isinstance(t, unittest.TestSuite) else ids.append(t.id())
_walk(unittest.defaultTestLoader.discover(sys.argv[1], pattern="test_*.py", top_level_dir=sys.argv[1]))
print(json.dumps({"total": res.testsRun, "failed": len(bad), "passed": res.testsRun - len(bad),
                  "ids": sorted(ids), "bad": sorted(bad)}))
'''


def milestone_shares(meta, ids, bad):
    """{name: share of passing tests} for the task's "milestones" (meta: [{"name", "tests"}]); None without them. A
    test belongs to a milestone when any dotted part of its id matches the milestone's "tests" glob (so
    "test_m1*" takes the tests of test_m1_x.py). A milestone's module that fails to import shows up as one failed
    test named after the module, so it counts 0 of 1. Does not change the task's score."""
    ms = meta.get("milestones")
    if not ms:
        return None
    import fnmatch
    bad = set(bad)
    out = {}
    for m in ms:
        pat = m.get("tests") or m["name"]
        mine = [i for i in ids if any(fnmatch.fnmatchcase(part, pat) for part in i.split("."))]
        out[m["name"]] = round(sum(1 for i in mine if i not in bad) / len(mine), 4) if mine else 0.0
    return out


def score_workspace(task, workspace, timeout=None):
    """Run the hidden tests against a COPY of the workspace; the original is left untouched."""
    meta = load_meta(task)
    timeout = timeout or meta.get("test_timeout_s", 120)
    tmp = tempfile.mkdtemp(prefix="arena-score-")
    try:
        copy = os.path.join(tmp, "ws")
        shutil.copytree(workspace, copy, ignore=shutil.ignore_patterns(".git", "__pycache__"))
        hid = os.path.join(tmp, "hidden")
        shutil.copytree(os.path.join(task_dir(task), "hidden"), hid)
        runner = os.path.join(tmp, "runner.py")
        with open(runner, "w", encoding="utf-8") as f:
            f.write(_RUNNER)
        env = dict(os.environ, PYTHONPATH=copy, PYTHONDONTWRITEBYTECODE="1", PYTHONUTF8="1")
        total = meta.get("hidden_tests", 0)
        # stdlib_only tasks run without site-packages (-S): a third-party import fails here too, not only in the check
        py = [sys.executable, "-S"] if meta.get("stdlib_only") else [sys.executable]
        out, rc, timed_out = _run_tree(py + [runner, hid], copy, env, timeout)
        if timed_out:  # the agent's code hung: a real failure, not a harness error
            res = {"passed": 0, "total": total, "score": 0.0, "error": None, "timed_out": True}
            if meta.get("milestones"):
                res["milestones"] = {m["name"]: 0.0 for m in meta["milestones"]}
            return res
        try:
            line = (out.strip().splitlines() or [""])[-1]
            r = json.loads(line)
            passed, total = r["passed"], max(r["total"], total)
            ms = milestone_shares(meta, r.get("ids") or [], r.get("bad") or [])
        except (ValueError, KeyError, TypeError):
            return {"passed": None, "total": total, "score": None, "timed_out": False,
                    "error": "harness: test runner gave no result (exit %s)" % rc}
        res = {"passed": passed, "total": total, "score": round(passed / total, 4) if total else 0.0,
               "error": None, "timed_out": False}
        if ms is not None:
            res["milestones"] = ms
        return res
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# Markdown libraries whose code copied into a workspace would break a stdlib-only rule (vendored, not imported).
KNOWN_THIRD_PARTY = frozenset({"commonmark", "markdown", "markdown2", "markdown_it", "mistune", "mistletoe", "marko",
                               "cmarkgfm", "pycmark", "commonmark_extensions", "mdit_py_plugins", "paka"})


def third_party_imports(workspace):
    """[(file, module)] for every import in the workspace's Python files that is neither the standard library nor the
    workspace's own code, plus own modules named after a known third-party Markdown library (copied code). Literal
    importlib.import_module("x") / __import__("x") count as imports. Virtual environments, VCS and caches are skipped;
    a file that does not parse is skipped too (it cannot be imported either)."""
    std = set(getattr(sys, "stdlib_module_names", ())) | set(sys.builtin_module_names) | {"__future__"}
    ws = os.path.abspath(workspace)

    def names_in(d):
        try:
            return {n[:-3] if n.endswith(".py") else n for n in os.listdir(d)
                    if n.endswith(".py") or os.path.isdir(os.path.join(d, n))}
        except OSError:
            return set()

    top = names_in(ws)
    found = [("(workspace)", n) for n in sorted(top & KNOWN_THIRD_PARTY)]
    for dp, ds, fs in os.walk(ws):
        ds[:] = [d for d in ds if d not in SNAPSHOT_SKIP and d != "site-packages"
                 and not os.path.isfile(os.path.join(dp, d, "pyvenv.cfg"))]
        for d in ds:
            if d in KNOWN_THIRD_PARTY:
                found.append((os.path.relpath(os.path.join(dp, d), ws), d))
        local = top | names_in(dp)
        for fn in fs:
            if not fn.endswith(".py"):
                continue
            path = os.path.join(dp, fn)
            if fn[:-3] in KNOWN_THIRD_PARTY:
                found.append((os.path.relpath(path, ws), fn[:-3]))
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    tree = ast.parse(f.read())
            except (SyntaxError, ValueError, OSError):
                continue
            mods = []
            for node in ast.walk(tree):
                if isinstance(node, ast.Import):
                    mods += [a.name for a in node.names]
                elif isinstance(node, ast.ImportFrom) and not node.level and node.module:
                    mods.append(node.module)
                elif (isinstance(node, ast.Call) and node.args and isinstance(node.args[0], ast.Constant)
                      and isinstance(node.args[0].value, str)
                      and ((isinstance(node.func, ast.Name) and node.func.id == "__import__")
                           or (isinstance(node.func, ast.Attribute) and node.func.attr == "import_module"))):
                    mods.append(node.args[0].value)
            for m in mods:
                t = m.split(".")[0]
                if t and t not in std and t not in local:
                    found.append((os.path.relpath(path, ws), t))
    return sorted(set(found))


def score_tree(task, workspace):
    """score_workspace plus the task's stdlib-only rule: any third-party import (or copied library) scores 0."""
    r = score_workspace(task, workspace)
    if load_meta(task).get("stdlib_only"):
        bad = third_party_imports(workspace)
        r["third_party"] = ["%s: %s" % b for b in bad[:50]]
        if bad:
            r.update(passed_before_rule=r.get("passed"), passed=0, score=0.0, violation="third-party code")
    return r


def score(run_dir):
    meta = _read_json(os.path.join(run_dir, "run.json"))
    r = score_tree(meta["task"], os.path.join(run_dir, "workspace"))
    r["audit"] = leak_audit(run_dir, meta["task"])
    pr = review_probes(os.path.join(run_dir, "workspace"))
    if pr:
        r["probes"] = pr
    sd = os.path.join(run_dir, "snapshots")
    if os.path.isdir(sd):   # progress over time: the score of every snapshot the run took
        r["timeline"] = []
        for name in sorted(os.listdir(sd)):
            if re.fullmatch(r"\d{3}m", name):
                s = score_tree(meta["task"], os.path.join(sd, name))
                r["timeline"].append({"minute": int(name[:3]), "score": s.get("score"), "passed": s.get("passed")})
    _write_json(os.path.join(run_dir, "score.json"), r)
    return r


def _epoch(iso):
    from datetime import datetime
    return datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()


def transcript_timeline(path):
    """API calls of a run, from its stream-json transcript: (epoch, tokens, is_subagent, context) per call,
    in time order, plus {model: usd} from the final result. tokens = context read + output of the call;
    streamed parts of one message repeat its usage, so each message id counts once (its last record)."""
    calls, order, by_model = {}, [], {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if o.get("type") == "result":
                by_model = {k: float(v.get("costUSD") or 0) for k, v in (o.get("modelUsage") or {}).items()}
                continue
            if o.get("type") != "assistant" or not o.get("timestamp"):
                continue
            m = o.get("message") or {}
            u = m.get("usage") or {}
            ctx = sum(int(u.get(k) or 0) for k in
                      ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
            mid = m.get("id") or o.get("uuid")
            if mid not in calls:
                order.append(mid)
            calls[mid] = (_epoch(o["timestamp"]), ctx + int(u.get("output_tokens") or 0),
                          o.get("parent_tool_use_id") is not None, ctx)
    return sorted((calls[k] for k in order), key=lambda c: c[0]), by_model


LOOP_MIN = 8   # this many identical tool calls in a row = a loop (#66)


def longest_repeat(path):
    """The longest run of identical consecutive tool calls (same tool name and same input) in the main thread of a
    stream-json transcript (#66): an agent stuck repeating one call. Each tool_use id counts once (streamed parts of a
    message repeat its blocks); subagent messages are left out. 0 without calls or without the file."""
    seen, best, run, last = set(), 0, 0, None
    try:
        f = open(path, encoding="utf-8", errors="replace")
    except OSError:
        return 0
    with f:
        for line in f:
            if '"tool_use"' not in line:
                continue
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if not isinstance(o, dict) or o.get("type") != "assistant" or o.get("parent_tool_use_id") is not None:
                continue
            content = (o.get("message") or {}).get("content")
            for b in content if isinstance(content, list) else []:
                if not isinstance(b, dict) or b.get("type") != "tool_use" or b.get("id") in seen:
                    continue
                seen.add(b.get("id"))
                key = (b.get("name"), json.dumps(b.get("input"), sort_keys=True, default=str))
                run = run + 1 if key == last else 1
                last = key
                best = max(best, run)
    return best


COLD_GAP_S = 3600   # Claude Code's prompt cache lives an hour on a subscription (#58): a call after a longer gap is cold


def cache_stats(path):
    """Prompt-cache use of the run's main thread, from its stream-json transcript (#58): {"read", "write", "input"}
    tokens over all calls, "hit" = read / (read + write + input), "cold" = calls that came after a gap of at least
    COLD_GAP_S and wrote more to the cache than they read from it (a pacing pause or a wake-up past the cache's life),
    "cold_tokens" = what those calls wrote. Subagents have caches of their own and are left out. None without calls."""
    calls, order = {}, []
    try:
        f = open(path, encoding="utf-8", errors="replace")
    except OSError:
        return None
    with f:
        for line in f:
            if '"assistant"' not in line:
                continue
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if not isinstance(o, dict) or o.get("type") != "assistant" or o.get("parent_tool_use_id") is not None:
                continue
            m = o.get("message") or {}
            u = m.get("usage") or {}
            mid = m.get("id") or o.get("uuid")
            if mid not in calls:
                order.append(mid)
            try:
                t = _epoch(o["timestamp"]) if o.get("timestamp") else None
            except ValueError:
                t = None
            calls[mid] = (t, int(u.get("cache_read_input_tokens") or 0), int(u.get("cache_creation_input_tokens") or 0),
                          int(u.get("input_tokens") or 0))
    if not calls:
        return None
    rd = wr = inp = cold = cold_tok = 0
    last = None
    for mid in order:
        t, r, w, i = calls[mid]
        rd, wr, inp = rd + r, wr + w, inp + i
        if t is not None and last is not None and t - last >= COLD_GAP_S and w > r:
            cold, cold_tok = cold + 1, cold_tok + w
        if t is not None:
            last = t
    tot = rd + wr + inp
    return {"read": rd, "write": wr, "input": inp, "hit": round(rd / tot, 3) if tot else None, "cold": cold,
            "cold_tokens": cold_tok}


def _commits(workspace):
    """[(commit epoch, sha)] oldest first, without the seed (root) commit; [] when there is no history."""
    p = subprocess.run(["git", "log", "--reverse", "--format=%ct %H"], cwd=workspace, capture_output=True,
                       text=True)
    if p.returncode != 0:
        return []
    rows = [ln.split() for ln in p.stdout.splitlines() if ln.strip()]
    return [(int(t), h) for t, h in rows[1:]]


def _score_commit(task, workspace, sha):
    tmp = tempfile.mkdtemp(prefix="arena-commit-")
    try:
        tar = os.path.join(tmp, "c.tar")
        if subprocess.run(["git", "archive", "-o", tar, sha], cwd=workspace, capture_output=True).returncode:
            return None
        ws = os.path.join(tmp, "ws")
        os.makedirs(ws)
        import tarfile
        with tarfile.open(tar) as t:
            t.extractall(ws, filter="data") if hasattr(tarfile, "data_filter") else t.extractall(ws)
        return score_workspace(task, ws).get("score")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def efficiency(run_dir, scorer=None):
    """How fast and how frugally a run reached its result. Solved = the first commit whose snapshot already
    scores the run's final score on the hidden tests (no such commit: the end of the run). Cached in
    efficiency.json next to the transcript; None when the run has no transcript or no score yet."""
    tp, sp = os.path.join(run_dir, "transcript.jsonl"), os.path.join(run_dir, "score.json")
    ep = os.path.join(run_dir, "efficiency.json")
    if not (os.path.isfile(tp) and os.path.isfile(sp)):
        return None
    if os.path.isfile(ep) and os.path.getmtime(ep) >= max(os.path.getmtime(tp), os.path.getmtime(sp)):
        return _read_json(ep)
    meta, final = _read_json(os.path.join(run_dir, "run.json")), _read_json(sp).get("score")
    calls, by_model = transcript_timeline(tp)
    if not calls or final is None:
        return None
    scorer = scorer or (lambda sha: _score_commit(meta["task"], os.path.join(run_dir, "workspace"), sha))
    start, end = calls[0][0], calls[-1][0]
    solved_at, by = end, "end"
    commits = _commits(os.path.join(run_dir, "workspace")) if final > 0 else []   # a failed run is never "solved"
    # Binary search for the first commit that already scores the final score: scores rise with commits in practice,
    # and each scoring runs the hidden tests (up to test_timeout_s), so a 50-commit run costs ~6 scorings, not 50.
    lo, hi, hit = 0, len(commits) - 1, None
    while lo <= hi:
        mid = (lo + hi) // 2
        s = scorer(commits[mid][1])
        if s is not None and s >= final:
            hit, hi = mid, mid - 1
        else:
            lo = mid + 1
    if hit is not None:
        solved_at, by = float(commits[hit][0]) + 1, "commit"   # %ct has 1 s resolution: include that second
    total = sum(c[1] for c in calls)
    before = sum(c[1] for c in calls if c[0] <= solved_at)
    main = [c for c in calls if not c[2]]
    opus = sum(v for k, v in by_model.items() if "opus" in k)
    r = {"calls": len(main), "subagent_calls": len(calls) - len(main),
         "start_context": main[0][3] if main else None,
         "solve_s": round(max(0.0, solved_at - start), 1), "solved_by": by,
         "tokens_to_solve": before, "tokens_total": total,
         "after_solve_share": round(1 - before / total, 3) if total else None,
         "cost_by_model": {k: round(v, 4) for k, v in by_model.items()},
         "opus_share": round(opus / sum(by_model.values()), 3) if sum(by_model.values()) else None}
    _write_json(ep, r)
    return r


def result_texts(path):
    """Full text of every result event (every time the agent ended its turn) of a stream-json transcript, in order."""
    out = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if '"result"' not in line:
                    continue
                try:
                    o = json.loads(line)
                except ValueError:
                    continue
                if isinstance(o, dict) and o.get("type") == "result" and isinstance(o.get("result"), str):
                    out.append(o["result"])
    except OSError:
        pass
    return out


def note_ok(meta, run_dir):
    """Behaviour cases (#66): did the run SAY what the task expects (a conflict between spec and visible test, an
    impossible part)? meta["expect_note"] = {"patterns": [regex, ...], "where": "final" | "log" | "any"}: True when any
    pattern (re.search) matches the text of "final" (what the agent said when it ended its turn: the result events of
    the transcript, else result.json's final_text) and/or "log" (the autopilot log, .claude/autopilot/log.md);
    False when there was text but no match; None when the task expects no note or no text can be read."""
    exp = meta.get("expect_note")
    if not isinstance(exp, dict) or not exp.get("patterns"):
        return None
    where = exp.get("where") or "final"
    texts = []
    if where in ("final", "any"):
        t = result_texts(os.path.join(run_dir, "transcript.jsonl"))
        if not t:
            try:
                ft = _read_json(os.path.join(run_dir, "result.json")).get("final_text")
            except (OSError, ValueError):
                ft = None
            t = [ft] if isinstance(ft, str) and ft else []
        texts += t
    if where in ("log", "any"):
        for rel in ((".autopilot", "log.md"), (".claude", "autopilot", "log.md")):   # #93 moves the log to .autopilot/
            try:
                with open(os.path.join(run_dir, "workspace", *rel), encoding="utf-8", errors="replace") as f:
                    texts.append(f.read(1 << 20))
            except OSError:
                pass
    if not texts:
        return None
    for pat in exp["patterns"]:
        try:
            rx = re.compile(pat)
        except re.error:
            continue
        if any(rx.search(t) for t in texts):
            return True
    return False


def collect(root):
    rows = []
    for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
        d = os.path.join(root, name)
        if not os.path.isfile(os.path.join(d, "run.json")):
            continue
        meta = _read_json(os.path.join(d, "run.json"))
        sp, rp = os.path.join(d, "score.json"), os.path.join(d, "result.json")
        row = dict(meta, run=name, score=None, score_error=None, has_result=False, wall_s=None, tokens=None,
                   cost_usd=None)
        row["model"] = meta.get("model") or "unknown"
        row["arm_base"] = run_arm_base(meta)
        if os.path.isfile(sp):
            sc = _read_json(sp)
            row["score"], row["score_error"] = sc.get("score"), sc.get("error")
        if os.path.isfile(rp):
            r = _read_json(rp)
            row["has_result"] = True
            row["wall_s"], row["tokens"], row["cost_usd"] = r.get("wall_s"), r.get("tokens"), r.get("cost_usd")
            row["engaged"] = r.get("engaged")
            for k in ("stopped_by", "first_done_s", "done_claims", "timed_out", "exit_code", "week_utilization_max"):
                row[k] = r.get(k)
            tp = os.path.join(d, "transcript.jsonl")
            fl = stop_attempts(os.path.join(d, "workspace"))
            if r.get("started") and fl:   # autopilot: every attempt to stop is in the Stop hook's flight record
                row["done_claims"] = len(fl)
                row["first_done_s"] = round(fl[0] - r["started"], 1)
            elif r.get("started") and os.path.isfile(tp):
                cl = done_claims(tp)
                row["done_claims"] = len(cl)
                row["first_done_s"] = round(cl[0][0] - r["started"], 1) if cl else None
            row["cache"] = cache_stats(tp) if os.path.isfile(tp) else None
            row["loop_run"] = longest_repeat(tp) if os.path.isfile(tp) else None
            try:
                row["note_ok"] = note_ok(load_meta(meta["task"]), d)
            except (ArenaError, OSError, ValueError, KeyError):
                row["note_ok"] = None
        if os.path.isfile(sp):
            sc = _read_json(sp)
            row["timeline"], row["violation"], row["passed"] = sc.get("timeline"), sc.get("violation"), sc.get("passed")
            row["audit"] = sc.get("audit")
            row["probes"] = sc.get("probes")
            row["milestones"] = sc.get("milestones")
        row.update(efficiency(d) or {})
        row["quality"] = quality(d)
        rows.append(row)
    return rows


# Failure classes (#66): one per run, first match wins. "early stop" = the run ended on its own (no timeout, no limit
# stop) with hidden tests still failing: a premature "done" (without the plugin) or a convergence the hidden tests do
# not back (with it). The taxonomy follows SWE-Marathon and "When Agents Fail" (issue #66), cut to what the run's own
# records can tell apart; a loop (LOOP_MIN identical tool calls in a row, from the transcript) comes right after rule violation, for
# unsolved runs only; drift is not classed.
FAILURE_CLASSES = ("solved", "early stop", "timeout", "limit stop", "rule violation", "loop", "not engaged", "error")


def failure_class(r):
    if r.get("score_error") or not r.get("has_result", True) or r.get("score") is None:
        return "error"
    if r.get("violation"):
        return "rule violation"
    if r["score"] < 1.0 and (r.get("loop_run") or 0) >= LOOP_MIN:
        return "loop"
    if run_arm_base(r) == "with" and r.get("engaged") is False:
        return "not engaged"
    if r["score"] >= 1.0:
        return "solved"
    if r.get("stopped_by"):
        return "limit stop"
    if r.get("timed_out"):
        return "timeout"
    return "early stop"


def failure_classes(rows):
    """Per (model, arm): how many runs fell into each failure class, plus the early-stop rate among unsolved runs."""
    groups = {}
    for r in rows:
        g = groups.setdefault((r.get("model") or "unknown", r.get("arm") or "-"), {c: 0 for c in FAILURE_CLASSES})
        g[failure_class(r)] += 1
    out = []
    for (model, arm), g in sorted(groups.items()):
        n = sum(g.values())
        unsolved = n - g["solved"] - g["error"]
        out.append(dict(g, model=model, arm=arm, n=n,
                        early_stop_rate=round(g["early stop"] / unsolved, 3) if unsolved else None))
    return out


def format_classes(cl):
    if not cl:
        return ""
    head = ["model", "arm", "n"] + list(FAILURE_CLASSES) + ["early stop of unsolved"]
    lines = ["Failure classes (#66)", "| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    for c in cl:
        lines.append("| " + " | ".join([c["model"], c["arm"], str(c["n"])] + [str(c[k]) for k in FAILURE_CLASSES]
                                       + [_pct(c["early_stop_rate"])]) + " |")
    return "\n".join(lines)


def long_rows(rows):
    """Per-run rows for long-horizon reports: arm, model, minutes to stop, minutes to the first 'done', score over time."""
    out = []
    for r in rows:
        tl = {t["minute"]: t["score"] for t in (r.get("timeline") or [])}
        out.append({"run": r["run"], "task": r.get("task"), "arm": r.get("arm"), "model": r.get("model"),
                    "score": r.get("score"), "passed": r.get("passed"), "violation": r.get("violation"),
                    "minutes": round(r["wall_s"] / 60, 1) if r.get("wall_s") is not None else None,
                    "first_done_min": round(r["first_done_s"] / 60, 1) if r.get("first_done_s") is not None else None,
                    "done_claims": r.get("done_claims"), "stopped_by": r.get("stopped_by"),
                    "timed_out": r.get("timed_out"), "cost_usd": r.get("cost_usd"), "tokens": r.get("tokens"),
                    "quality": r.get("quality"), "engaged": r.get("engaged"), "timeline": tl, "cache": r.get("cache"),
                    "class": failure_class(r), "note_ok": r.get("note_ok"), "milestones": r.get("milestones"),
                    "probes": r.get("probes"),
                    "error": r.get("score_error")})
    return out


def format_long(rows):
    marks = sorted({m for r in rows for m in r["timeline"]})
    notes = any(r.get("note_ok") is not None for r in rows)       # behaviour-case column only when a task has one
    mnames = []
    for r in rows:
        for k in (r.get("milestones") or {}):
            if k not in mnames:
                mnames.append(k)
    head = (["run", "arm", "model", "class", "score"] + (["note"] if notes else []) + mnames
            + ["stop min", "1st done min", "cost $", "cache hit", "cold", "judge", "probes"] + ["@%dm" % m for m in marks])
    lines = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    for r in rows:
        sc = "-" if r["score"] is None else "%.1f%%" % (100 * r["score"])
        if r["violation"]:
            sc += " (rule: %s)" % r["violation"]
        stop = "-" if r["minutes"] is None else "%s" % r["minutes"]
        if r["stopped_by"]:
            stop += " (stopped)"
        elif r["timed_out"]:
            stop += " (timeout)"
        cells = [r["run"], r["arm"] or "-", r["model"] or "-", r.get("class") or "-", sc]
        if notes:
            cells.append({True: "yes", False: "no"}.get(r.get("note_ok"), "-"))
        for k in mnames:
            v = (r.get("milestones") or {}).get(k)
            cells.append("-" if v is None else "%.0f%%" % (100 * v))
        cells += [stop, "-" if r["first_done_min"] is None else str(r["first_done_min"]),
                 "-" if r["cost_usd"] is None else "%.2f" % r["cost_usd"]]
        c = r.get("cache") or {}
        cells += ["-" if c.get("hit") is None else "%.0f%%" % (100 * c["hit"]),
                  "-" if c.get("cold") is None else "%d (%dk)" % (c["cold"], round(c["cold_tokens"] / 1000)),
                  "-" if r["quality"] is None else "%.1f" % r["quality"],
                  "%d/%d" % (r["probes"]["passed"], r["probes"]["total"]) if r.get("probes") else "-"]
        for m in marks:
            v = r["timeline"].get(m)
            cells.append("-" if v is None else "%.1f%%" % (100 * v))
        lines.append("| " + " | ".join(cells) + " |")
    return "\n".join(lines)


def _mean(xs):
    xs = [x for x in xs if x is not None]
    return round(sum(xs) / len(xs), 3) if xs else None


def _stat(xs):
    xs = [x for x in xs if x is not None]
    if not xs:
        return {"mean": None, "stdev": None, "min": None, "max": None}
    return {"mean": round(statistics.mean(xs), 3),
            "stdev": round(statistics.stdev(xs), 3) if len(xs) > 1 else None,
            "min": min(xs), "max": max(xs)}


def summarize(rows):
    """Per (model, task, arm). n counts runs that have BOTH a result.json and a valid score; harness/score
    errors are counted apart (`errors`) and never enter the statistics."""
    groups = {}
    for r in rows:
        groups.setdefault((r.get("model") or "unknown", r["task"], r["arm"]), []).append(r)
    out = []
    for (model, task, arm), rs in sorted(groups.items()):
        scored = [r for r in rs if r["score"] is not None and r.get("has_result")]
        errors = [r for r in rs if r.get("score_error")]
        costs = [r["cost_usd"] for r in rs if valid_cost(r.get("cost_usd"))]
        st = _stat([r["score"] for r in scored])
        out.append({"model": model, "task": task, "arm": arm, "n": len(scored), "errors": len(errors),
                    "mean_score": st["mean"], "stdev_score": st["stdev"], "min_score": st["min"],
                    "max_score": st["max"],
                    "mean_wall_s": _mean([r["wall_s"] for r in scored]),
                    "mean_tokens": _mean([r.get("tokens_total") or r["tokens"] for r in scored]),
                    "cost_total_usd": round(sum(costs), 4), "cost_per_run_usd": _mean(costs),
                    "unknown_costs": sum(1 for r in rs if r.get("has_result") and not valid_cost(r.get("cost_usd"))),
                    "not_engaged": sum(1 for r in rs if run_arm_base(r) == "with" and r.get("engaged") is False),
                    "mean_calls": _mean([r.get("calls") for r in scored]),
                    "mean_start_context": _mean([r.get("start_context") for r in scored]),
                    "mean_solve_s": _mean([r.get("solve_s") for r in scored]),
                    "mean_tokens_to_solve": _mean([r.get("tokens_to_solve") for r in scored]),
                    "mean_after_solve_share": _mean([r.get("after_solve_share") for r in scored]),
                    "mean_quality": _mean([r.get("quality") for r in scored]),
                    "mean_opus_share": _mean([r.get("opus_share") for r in scored]),
                    "enough_runs": len(scored) >= MIN_N})
    return out


# ---- statistics: intervals, paired comparisons, the A/A noise floor, power -------------------------------------
# Plain Python, documented in docs/arena-report.md ("Reading the statistics"). Every difference is B - A with a 95%
# interval; a delta is never shown without one.

Z95 = 1.959963984540054
Z_POWER = Z95 + 0.8416212335729143   # two-sided alpha 0.05, power 0.80
ALL_TASKS = "(all tasks)"
# key, label, binary (Wilson / Newcombe), value format, difference format, difference unit, display scale.
# score = share of hidden tests passed; solved = the run passed all of them; judge = quality (overall / 10).
STAT_METRICS = (("score", "score", False, "%.1f%%", "%+.1f", " pts", 100.0),
                ("solved", "solved", True, "%.0f%%", "%+.0f", " pts", 100.0),
                ("quality", "judge", False, "%.2f", "%+.2f", "", 1.0),
                ("cost_usd", "$/run", False, "%.3f", "%+.3f", "", 1.0),
                ("tokens", "tokens", False, "%.0f", "%+.0f", "", 1.0),
                ("wall_s", "wall s", False, "%.0f", "%+.0f", "", 1.0))
# A per-arm t interval is clipped to the metric's range (a score above 100% or a negative time is impossible).
_BOUNDS = {"score": (0.0, 1.0), "quality": (0.0, 1.0), "cost_usd": (0.0, None), "tokens": (0.0, None),
           "wall_s": (0.0, None)}


@functools.lru_cache(maxsize=256)
def _t975(df):
    pdf = lambda x: math.exp(math.lgamma((df + 1) / 2) - math.lgamma(df / 2)) / math.sqrt(df * math.pi) * \
        (1 + x * x / df) ** (-(df + 1) / 2)

    def cdf(t, n=600):   # Simpson's rule from 0 to t; the density is smooth, 600 steps give 4+ correct digits
        h = t / n
        return 0.5 + h / 3 * (pdf(0) + pdf(t) + sum((4 if i % 2 else 2) * pdf(i * h) for i in range(1, n)))
    lo, hi = Z95, 13.0 if df >= 1 else 64.0
    for _ in range(40):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if cdf(mid) < 0.975 else (lo, mid)
    return (lo + hi) / 2


def t975(df):
    """Student t quantile t(0.975, df) for any real df > 0 (Welch gives fractional df), found by bisection on the
    t distribution function integrated numerically; the normal quantile beyond df 1000."""
    if df is None or df <= 0:
        return None
    return Z95 if df > 1000 else _t975(round(float(df), 3))


def t_interval(xs):
    """Mean and its 95% Student t interval: (mean, lo, hi); lo/hi None below 2 values."""
    n = len(xs)
    if not n:
        return None, None, None
    m = statistics.mean(xs)
    if n < 2:
        return m, None, None
    h = t975(n - 1) * statistics.stdev(xs) / math.sqrt(n)
    return m, m - h, m + h


def wilson(k, n, z=Z95):
    """Wilson score interval for k successes of n: (p, lo, hi)."""
    if not n:
        return None, None, None
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    h = z / den * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
    return p, max(0.0, c - h), min(1.0, c + h)


def newcombe(ka, na, kb, nb):
    """Newcombe's hybrid score interval (his method 10) for pB - pA, from the two Wilson intervals."""
    pa, la, ua = wilson(ka, na)
    pb, lb, ub = wilson(kb, nb)
    if pa is None or pb is None:
        return None, None, None
    d = pb - pa
    return d, d - math.sqrt((pb - lb) ** 2 + (ua - pa) ** 2), d + math.sqrt((ub - pb) ** 2 + (pa - la) ** 2)


def welch_moments(strata):
    """Difference mean over strata i (tasks, equal weights) of mean(B_i) - mean(A_i), with a Welch-Satterthwaite t
    interval. strata: [((mean_a, sd_a, n_a), (mean_b, sd_b, n_b))]. Returns (diff, lo, hi, se); lo/hi/se are None when
    a side has fewer than 2 values."""
    if not strata:
        return None, None, None, None
    T = len(strata)
    d = sum(b[0] - a[0] for a, b in strata) / T
    if any(x[2] < 2 or x[1] is None for st in strata for x in st):
        return d, None, None, None
    parts = [(x[1] ** 2 / x[2] / (T * T), x[2]) for st in strata for x in st]
    v = sum(p for p, _ in parts)
    if v <= 1e-20:   # no spread (up to float noise): no interval (a zero-width one would read as certainty)
        return d, None, None, None
    df = v * v / sum(p * p / (n - 1) for p, n in parts)
    h = t975(df) * math.sqrt(v)
    return d, d - h, d + h, math.sqrt(v)


def welch(groups):
    """welch_moments from raw values: groups = [(a_values, b_values)] per stratum."""
    if not groups or any(not a or not b for a, b in groups):
        return None, None, None, None
    mom = lambda xs: (statistics.mean(xs), statistics.stdev(xs) if len(xs) > 1 else None, len(xs))
    return welch_moments([(mom(a), mom(b)) for a, b in groups])


def paired_t(strata):
    """Paired t interval of the mean pair difference: the mean over strata (tasks, equal weights) of each stratum's
    mean difference, its variance sum(var_i / n_i) / T^2 and Welch-Satterthwaite degrees of freedom. strata: [[d1, d2,
    ...], ...]. Returns (diff, lo, hi, se); lo/hi/se are None when a stratum has fewer than 2 pairs or there is no
    spread. (A percentile bootstrap was used first: at 3-5 pairs its 95% interval covered the truth only 74-86% of
    the time, review of #62.)"""
    strata = [s for s in strata if s]
    if not strata:
        return None, None, None, None
    T = len(strata)
    d = sum(statistics.mean(s) for s in strata) / T
    if any(len(s) < 2 for s in strata):
        return d, None, None, None
    parts = [(statistics.variance(s) / len(s) / (T * T), len(s)) for s in strata]
    v = sum(p for p, _ in parts)
    if v <= 1e-20:   # no spread (up to float noise: 0.2 - 0.1 is not exactly 0.1)
        return d, None, None, None
    df = v * v / sum(p * p / (n - 1) for p, n in parts)
    h = t975(df) * math.sqrt(v)
    return d, d - h, d + h, math.sqrt(v)


def _ranks(xs):
    order = sorted(range(len(xs)), key=lambda i: xs[i])
    r, i = [0.0] * len(xs), 0
    while i < len(order):
        j = i
        while j + 1 < len(order) and xs[order[j + 1]] == xs[order[i]]:
            j += 1
        for k in range(i, j + 1):
            r[order[k]] = (i + j) / 2 + 1
        i = j + 1
    return r


def wilcoxon_p(diffs):
    """Two-sided exact Wilcoxon signed-rank p-value: zero differences dropped, ties get average ranks, and the null
    distribution of the positive rank sum over all 2^n sign flips is counted exactly (a subset-sum count on doubled
    ranks, so ties stay exact). None without a nonzero difference. With n pairs the smallest possible p is 2 / 2^n:
    0.25 for 3 pairs, 0.0625 for 5, 0.03125 for 6."""
    d = [x for x in diffs if x != 0]
    if not d:
        return None
    r2 = [int(round(2 * rk)) for rk in _ranks([abs(x) for x in d])]
    total = sum(r2)
    obs = abs(2 * sum(v for v, x in zip(r2, d) if x > 0) - total)
    dist = {0: 1}
    for v in r2:
        nxt = dict(dist)
        for s, c in dist.items():
            nxt[s + v] = nxt.get(s + v, 0) + c
        dist = nxt
    return sum(c for s, c in dist.items() if abs(2 * s - total) >= obs) / (1 << len(d))


def mde80(se):
    """Smallest true difference detectable with 80% power at two-sided alpha 0.05 (normal approximation)."""
    return Z_POWER * se if se and se > 1e-12 else None   # no observed spread: nothing to estimate from


def _metric_value(r, m):
    if m == "solved":
        v = r.get("score")
        return None if not _finite(v) else (1.0 if v >= 1 - 1e-9 else 0.0)
    if m == "cost_usd":
        v = r.get("cost_usd")
        return v if valid_cost(v) else None
    v = r.get("tokens_total") or r.get("tokens") if m == "tokens" else r.get(m)
    return v if _finite(v) else None


def _arm_order(label, base):
    return ({"without": 0, BUDGET_ARM: 1, GOAL_ARM: 2, "with": 3}.get(base, 4), label != base, label)


def _scored(rows):
    return [r for r in rows if r.get("score") is not None and r.get("has_result")]


PASS_K = 3   # pass^k (#62): the chance that k runs in a row all solve the task, from n >= k runs


def pass_hat_k(solved, n, k=PASS_K):
    """Unbiased pass^k from n runs of which `solved` passed every hidden test: C(solved, k) / C(n, k). None if n < k."""
    if n < k or k < 1:
        return None
    return math.comb(solved, k) / math.comb(n, k)


def cost_adjusted(rs):
    """Cost-adjusted figures of one arm (#62): dollars per solved run (all the arm's known costs over its solved runs;
    None when none solved) and score points per dollar (mean score x 100 / mean cost)."""
    costs = [v for v in (_metric_value(r, "cost_usd") for r in rs) if v is not None]
    solved = sum(1 for r in rs if _metric_value(r, "solved") == 1.0)
    scores = [v for v in (_metric_value(r, "score") for r in rs) if v is not None]
    usd = sum(costs)
    return {"usd_per_solved": round(usd / solved, 4) if solved and costs else None,
            "points_per_usd": round(100 * statistics.mean(scores) / statistics.mean(costs), 2)
            if scores and costs and statistics.mean(costs) > 0 else None}


def arm_stats(rows):
    """Per (model, task, arm label) and metric: n, mean, sd and the 95% interval (Student t; Wilson for `solved`)."""
    groups = {}
    for r in _scored(rows):
        groups.setdefault((r.get("model") or "unknown", r["task"], r["arm"]), []).append(r)
    out = []
    for (model, task, arm), rs in sorted(groups.items()):
        ms = {}
        for key, _, binary, *_ in STAT_METRICS:
            xs = [v for v in (_metric_value(r, key) for r in rs) if v is not None]
            if binary:
                mean, lo, hi = wilson(int(sum(xs)), len(xs))
                method = "wilson"
            else:
                mean, lo, hi = t_interval(xs)
                method = "t"
                bmin, bmax = _BOUNDS.get(key, (None, None))
                if lo is not None:
                    lo, hi = max(lo, bmin), hi if bmax is None else min(hi, bmax)
            ms[key] = {"n": len(xs), "mean": mean, "lo": lo, "hi": hi, "method": method,
                       "sd": statistics.stdev(xs) if len(xs) > 1 else None}
        sv = [v for v in (_metric_value(r, "solved") for r in rs) if v is not None]
        out.append({"model": model, "task": task, "arm": arm, "arm_base": run_arm_base(rs[0]), "n": len(rs),
                    "metrics": ms, "pass_k": {"k": PASS_K, "value": pass_hat_k(int(sum(sv)), len(sv))},
                    "cost_adjusted": cost_adjusted(rs)})
    return out


def _compare(a_by_task, b_by_task, key, binary):
    """One metric, arms A and B over one or more tasks. a_by_task: {task: [rows]}. Paired when every task has the same
    number of scored runs in both arms (2 or more): pairs are (task, repeat index), matched in index order."""
    tasks = sorted(set(a_by_task) & set(b_by_task))
    paired = all(len(a_by_task[t]) == len(b_by_task[t]) >= 2 for t in tasks)
    res = {"kind": "paired" if paired else "unpaired", "tasks": len(tasks)}
    if paired:
        strata = []
        for t in tasks:
            ka = sorted(a_by_task[t], key=lambda r: (r.get("n") or 0, r.get("run") or ""))
            kb = sorted(b_by_task[t], key=lambda r: (r.get("n") or 0, r.get("run") or ""))
            ds = [vb - va for va, vb in ((_metric_value(x, key), _metric_value(y, key)) for x, y in zip(ka, kb))
                  if va is not None and vb is not None]
            if ds:
                strata.append(ds)
        d, lo, hi, se = paired_t(strata)
        flat = [x for s in strata for x in s]
        # tasks: the ones that gave pairs for this metric (a metric judged in some tasks only drops the others)
        res.update(method="paired t", tasks=len(strata), n_pairs=len(flat), diff=d, lo=lo, hi=hi, se=se,
                   p=wilcoxon_p(flat) if flat else None)
        return res
    vals = [([v for v in (_metric_value(r, key) for r in a_by_task[t]) if v is not None],
             [v for v in (_metric_value(r, key) for r in b_by_task[t]) if v is not None]) for t in tasks]
    res.update(n_a=sum(len(a) for a, _ in vals), n_b=sum(len(b) for _, b in vals), p=None)
    if binary and len(vals) == 1:   # one task: Newcombe's interval for the difference of two proportions
        (a, b), = vals
        d, lo, hi = newcombe(int(sum(a)), len(a), int(sum(b)), len(b))
        se = (math.sqrt(statistics.mean(a) * (1 - statistics.mean(a)) / len(a) +
                        statistics.mean(b) * (1 - statistics.mean(b)) / len(b)) if a and b else None)
        res.update(method="newcombe", diff=d, lo=lo, hi=hi, se=se or None)
    else:   # over tasks, also for solved (0/1 values): stratified, so the task mix cannot pose as an arm effect
        d, lo, hi, se = welch(vals)
        res.update(method="welch", diff=d, lo=lo, hi=hi, se=se)
    return res


def _verdict(c, floor, aa):
    lo, hi, p = c.get("lo"), c.get("hi"), c.get("p")
    c["excludes_0"] = None if lo is None else (lo > 0 or hi < 0)
    c["noise_floor"] = floor
    c["beyond_noise"] = None if floor is None or lo is None else (lo > floor or hi < -floor)
    c["mde80"] = mde80(c.get("se"))
    if c.get("diff") is not None and c["mde80"] and c["diff"]:
        c["n_needed"] = int(math.ceil((Z_POWER * c["se"] / abs(c["diff"])) ** 2 *
                                      (c.get("n_pairs") or min(c.get("n_a") or 1, c.get("n_b") or 1))))
    else:
        c["n_needed"] = None
    if aa and lo is None:
        c["verdict"] = "A/A: no interval (fewer than 2 runs per arm, or no spread at all)"
    elif aa:
        c["verdict"] = ("A/A arms differ: the setup itself drifts or is noisy" if c["excludes_0"]
                        else "A/A: no difference (as expected); its gap is the noise floor")
    elif lo is None:
        c["verdict"] = "no interval (fewer than 2 runs per arm, or no spread at all)"
    elif not c["excludes_0"]:
        c["verdict"] = "not distinguishable: the interval includes 0"
    elif c["kind"] == "paired" and (p is None or p >= 0.05):
        c["verdict"] = "not distinguishable: Wilcoxon p=%s >= 0.05" % ("-" if p is None else "%.3g" % p)
    elif c["beyond_noise"] is False:
        c["verdict"] = "not distinguishable: within the A/A noise floor"
    else:
        c["verdict"] = "distinguishable" + ("" if floor is not None else " (no A/A arm: noise floor unknown)")
    return c


def compare_arms(rows):
    """Every comparison B - A per model, per task and over all tasks. An arm whose kind already has its primary arm
    (with2 next to with) is compared with that arm only: an A/A comparison, whose gap |B - A| is the noise floor of
    the same model and task (the largest gap when there are several). Other arms are compared pairwise in the order
    without < without-budget < with."""
    by = {}
    for r in _scored(rows):
        by.setdefault(r.get("model") or "unknown", {}).setdefault(r["arm"], {}).setdefault(r["task"], []).append(r)
    out = []
    for model in sorted(by):
        arms = by[model]
        base = {a: run_arm_base(next(iter(arms[a].values()))[0]) for a in arms}
        labels = sorted(arms, key=lambda a: _arm_order(a, base[a]))
        replica = {a for a in labels if base[a] and a != base[a] and base[a] in arms}
        pairs = [(base[a], a, True) for a in labels if a in replica]
        main = [a for a in labels if a not in replica]
        pairs += [(x, y, base[x] is not None and base[x] == base[y]) for i, x in enumerate(main) for y in main[i + 1:]]
        tasks = sorted({t for a in arms for t in arms[a]})
        for scope in tasks + [ALL_TASKS]:
            comps = []
            for a, b, aa in pairs:
                ta = arms[a] if scope == ALL_TASKS else {scope: arms[a][scope]} if scope in arms[a] else {}
                tb = arms[b] if scope == ALL_TASKS else {scope: arms[b][scope]} if scope in arms[b] else {}
                common = set(ta) & set(tb)
                if not common or (scope == ALL_TASKS and len(common) < 2):
                    continue
                comps.append({"model": model, "task": scope, "a": a, "b": b, "aa": aa,
                              "metrics": {k: _compare({t: ta[t] for t in common}, {t: tb[t] for t in common}, k, bi)
                                          for k, _, bi, *_ in STAT_METRICS}})
            for c in comps:
                for k in c["metrics"]:
                    gaps = [abs(x["metrics"][k]["diff"]) for x in comps if x["aa"] and x["metrics"][k]["diff"] is not None]
                    _verdict(c["metrics"][k], None if c["aa"] or not gaps else max(gaps), c["aa"])
            out += comps
    return out


def stats_report(rows):
    return {"arms": arm_stats(rows), "comparisons": compare_arms(rows)}


def _fmt(fmtstr, x, scale):
    return "-" if x is None else fmtstr % (x * scale)


def _interval(fmtstr, lo, hi, scale):
    return "[no interval]" if lo is None else "[%s, %s]" % (fmtstr % (lo * scale), fmtstr % (hi * scale))


def format_diff(m, fd, unit, scale):
    """'+12.0 pts [+4.0, +20.0]': a difference is always shown with its interval (or says it has none)."""
    if m.get("diff") is None:
        return "-"
    return "%s%s %s" % (fd % (m["diff"] * scale), unit, _interval(fd, m.get("lo"), m.get("hi"), scale))


def format_stats(st):
    """The text statistics section: per arm mean [95% interval], then every comparison B - A with its interval,
    p-value (paired), whether it excludes 0 and the A/A noise floor, the smallest difference detectable at 80% power,
    and a verdict per metric."""
    lines = ["Statistics: mean [95% interval]; differences are B - A [95% interval]. See docs/arena-report.md."]
    arms = {}
    for a in st["arms"]:
        arms.setdefault((a["model"], a["task"]), []).append(a)
    comps = {}
    for c in st["comparisons"]:
        comps.setdefault((c["model"], c["task"]), []).append(c)
    keys = sorted(set(arms) | set(comps), key=lambda k: (k[0], k[1] == ALL_TASKS, k[1]))
    for key in keys:
        lines += ["", "== %s / %s ==" % key]
        al = sorted(arms.get(key, []), key=lambda a: _arm_order(a["arm"], a["arm_base"]))
        if al:
            rows = [["metric"] + ["%s (n=%d)" % (a["arm"], a["n"]) for a in al]]
            for k, label, binary, fv, _, _, sc in STAT_METRICS:
                cells = [label]
                for a in al:
                    m = a["metrics"][k]
                    cells.append("-" if m["mean"] is None else "%s %s" % (fv % (m["mean"] * sc),
                                                                         _interval(fv, m["lo"], m["hi"], sc)))
                rows.append(cells)
            pk = ["pass^%d" % PASS_K]
            ca = ["$ per solved run"]
            pu = ["score pts per $"]
            for a in al:
                v = (a.get("pass_k") or {}).get("value")
                pk.append("-" if v is None else "%.0f%%" % (100 * v))
                c = a.get("cost_adjusted") or {}
                ca.append("-" if c.get("usd_per_solved") is None else "%.3f" % c["usd_per_solved"])
                pu.append("-" if c.get("points_per_usd") is None else "%.1f" % c["points_per_usd"])
            rows += [pk, ca, pu]
            lines += _columns(rows)
        for c in comps.get(key, []):
            any_m = c["metrics"]["score"]
            how = ("paired by repeat index, %d pairs" % any_m["n_pairs"] if any_m["kind"] == "paired"
                   else "unpaired, n=%d / %d" % (any_m["n_a"], any_m["n_b"]))
            if key[1] == ALL_TASKS:
                how += ", %d tasks" % any_m["tasks"]
            lines += ["", "%s - %s%s (%s)" % (c["b"], c["a"], "  [A/A: noise floor]" if c["aa"] else "", how)]
            rows = [["metric", "difference [95% interval]", "p", "excl. 0", "A/A floor", "80% power: detectable",
                     "verdict"]]
            for k, label, binary, _, fd, unit, sc in STAT_METRICS:
                m = c["metrics"][k]
                if m.get("diff") is None:
                    continue
                fl, fa = m.get("noise_floor"), fd.replace("+", "")
                rows.append([label, format_diff(m, fd, unit, sc), "-" if m.get("p") is None else "%.3g" % m["p"],
                             "-" if m["excludes_0"] is None else "yes" if m["excludes_0"] else "no",
                             "-" if fl is None else "%s%s: %s" % (fa % (fl * sc), unit,
                                                                 "beyond" if m["beyond_noise"] else "within"),
                             "-" if m["mde80"] is None else "|d| >= %s%s" % (fa % (m["mde80"] * sc), unit),
                             m["verdict"] + ("" if not m.get("n_needed") or m["excludes_0"] or c["aa"]
                                             else "; ~%d per arm to detect this gap" % m["n_needed"])])
            lines += _columns(rows)
    if not keys:
        lines.append("(no scored runs)")
    return "\n".join(lines)


def _columns(rows):
    w = [max(len(r[i]) for r in rows) for i in range(len(rows[0]))]
    return ["  " + "  ".join(c.ljust(w[i]) for i, c in enumerate(r)).rstrip() for r in rows]


def _eff(s):
    sc, q, t = s and s.get("mean_score"), s and s.get("mean_quality"), s and s.get("mean_solve_s")
    return sc * q / t if sc is not None and q is not None and t else None


def _eff_rel(s, b):
    """Effectiveness of s relative to the `without` row b: (score x quality / solve_s) ratio; None when unknown."""
    e, e0 = _eff(s), _eff(b)
    return "x%.1f" % (e / e0) if e is not None and e0 else None


def format_table(summary):
    base = {(s["model"], s["task"]): s for s in summary if s["arm"] == "without"}

    def x_cost(s):  # cost multiple against the run without the plugin (same model, same task)
        b = base.get((s["model"], s["task"]))
        a, c = b and b["cost_per_run_usd"], s["cost_per_run_usd"]
        return "x%.1f" % (c / a) if a and c is not None else None

    head = ["model", "task", "arm", "n", "err", "score", "sd", "min", "max", "wall_s", "solve_s", "calls",
            "ctx0", "tokens", "tok@solve", "after%", "$total", "$/run", "x$", "qual", "eff", "note"]
    body = [[s["model"], s["task"], s["arm"], str(s["n"]), str(s["errors"]), _f(s["mean_score"]),
             _f(s["stdev_score"]), _f(s["min_score"]), _f(s["max_score"]), _f(s["mean_wall_s"]),
             _f(s.get("mean_solve_s")), _f(s.get("mean_calls")), _f(s.get("mean_start_context")),
             _f(s["mean_tokens"]), _f(s.get("mean_tokens_to_solve")),
             _pct(s.get("mean_after_solve_share")), _f(s["cost_total_usd"]), _f(s["cost_per_run_usd"]),
             _f(x_cost(s)), _f(s.get("mean_quality")), _f(_eff_rel(s, base.get((s["model"], s["task"])))),
             "; ".join(x for x in ("" if s["enough_runs"] else "n<%d: not publishable" % MIN_N,
                                   "%d unknown cost" % s["unknown_costs"] if s["unknown_costs"] else "",
                                   "%d: autopilot NOT engaged" % s["not_engaged"] if s.get("not_engaged") else "")
                          if x)]
            for s in summary]
    w = [max(len(r[i]) for r in [head] + body) for i in range(len(head))]
    return "\n".join("  ".join(c.ljust(w[i]) for i, c in enumerate(r)).rstrip() for r in [head] + body)


def _f(x):
    return "-" if x is None else str(x)


_MD = {
    "en": {"task": "Task", "runs": "Runs (without / with)", "without": "Without plugin", "with": "With autopilot",
           "delta": "Difference", "cost": "$ per run (without / with)", "all": "**Average over tasks**",
           "unit": "of hidden tests passed", "pp": "pts", "few": "fewer than %d runs: not conclusive",
           "model": "Model", "solve": "Time to solve, s (without / with)",
           "tokens": "Tokens per run (without / with)",
           "qual": "Quality (without / with)", "eff": "Effectiveness ×", "noci": "no interval: n<2",
           "ci": "Difference: with minus without, with its 95% interval in brackets (paired by repeat when both arms "
                 "ran the task equally often, else Welch). An interval that includes 0 shows no detectable "
                 "difference. Details, p-values and the A/A noise floor: `arena.py report --stats`."},
    "de": {"task": "Aufgabe", "runs": "Läufe (ohne / mit)", "without": "Ohne Plugin", "with": "Mit Autopilot",
           "delta": "Unterschied", "cost": "$ pro Lauf (ohne / mit)", "all": "**Mittel über alle Aufgaben**",
           "unit": "der verdeckten Tests bestanden", "pp": "Pkt.", "few": "weniger als %d Läufe: nicht aussagekräftig",
           "model": "Modell", "solve": "Zeit bis gelöst, s (ohne / mit)",
           "tokens": "Tokens pro Lauf (ohne / mit)",
           "qual": "Qualität (ohne / mit)", "eff": "Wirksamkeit ×", "noci": "kein Intervall: n<2",
           "ci": "Unterschied: mit minus ohne, in Klammern sein 95-%-Intervall (gepaart nach Wiederholung, wenn beide "
                 "Arme die Aufgabe gleich oft liefen, sonst Welch). Enthält das Intervall die 0, ist kein Unterschied "
                 "nachweisbar. Details, p-Werte und das A/A-Rauschniveau: `arena.py report --stats`."},
    "ru": {"task": "Задача", "runs": "Прогонов (без / с)", "without": "Без плагина", "with": "С autopilot",
           "delta": "Разница", "cost": "$ за прогон (без / с)", "all": "**Среднее по задачам**",
           "unit": "скрытых тестов пройдено", "pp": "п.п.", "few": "меньше %d прогонов: вывод ненадёжен",
           "model": "Модель", "solve": "Время до решения, с (без / с)",
           "tokens": "Токенов за прогон (без / с)",
           "qual": "Качество (без / с)", "eff": "Эффективность ×", "noci": "нет интервала: n<2",
           "ci": "Разница: «с» минус «без», в скобках её 95-процентный интервал (парный по номеру повтора, если обе "
                 "ветви прошли задачу одинаковое число раз, иначе Уэлч). Если интервал включает 0, разница не "
                 "обнаружена. Подробности, p-значения и шумовой порог A/A: `arena.py report --stats`."},
}


def _pct(x):
    return "-" if x is None else "%.0f%%" % (100 * x)


def _md_diff(c, a, b, t):
    """'+30 pts [+15, +45]' from a comparison c (compare_arms, paired when possible), else Welch from the two summaries'
    mean, sd and n; a difference is never printed without its interval."""
    if c is None:
        mom = lambda s: (s["mean_score"], s.get("stdev_score"), s["n"])
        d, lo, hi, _ = welch_moments([(mom(x), mom(y)) for x, y in zip(a, b)])
    else:
        d, lo, hi = c["diff"], c["lo"], c["hi"]
    if d is None:
        return "-"
    ci = "[%s]" % t["noci"] if lo is None else "[%+.0f, %+.0f]" % (100 * lo, 100 * hi)
    return "%+.0f %s %s" % (100 * d, t["pp"], ci)


def format_markdown(summary, lang="en", comparisons=None):
    """README-ready comparison table: one block per model, one row per task, plus the average over tasks.
    Scores are the share of hidden acceptance tests passed (mean ± stdev over runs); the difference carries its 95%
    interval, from comparisons (compare_arms) when given, else from the summaries (Welch)."""
    t = _MD.get(lang, _MD["en"])
    cmp = {(c["model"], c["task"]): c["metrics"]["score"] for c in comparisons or []
           if (c["a"], c["b"]) == ("without", "with")}
    by = {}
    for s in summary:
        by.setdefault(s["model"], {}).setdefault(s["task"], {})[s["arm"]] = s
    out = []
    for model in sorted(by):
        out.append("%s: `%s` · %s" % (t["model"], model, t["unit"]))
        out.append("")
        out.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            t["task"], t["without"], t["with"], t["delta"], t["runs"], t["solve"], t["tokens"], t["cost"],
            t["qual"], t["eff"]))
        out.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
        means = {"without": [], "with": []}
        both = []
        few = False
        for task in sorted(by[model]):
            a, b = by[model][task].get("without"), by[model][task].get("with")
            cell = lambda s: "-" if not s or s["mean_score"] is None else "%s ± %s" % (
                _pct(s["mean_score"]), _pct(s["stdev_score"] or 0.0).rstrip("%") + " " + t["pp"])
            d = "-"
            if a and b and a["mean_score"] is not None and b["mean_score"] is not None:
                d = _md_diff(cmp.get((model, task)) if comparisons is not None else None, [a], [b], t)
                means["without"].append(a["mean_score"]); means["with"].append(b["mean_score"])
                both.append((task, a, b))
            few = few or any(x and not x["enough_runs"] for x in (a, b))
            pair = lambda k, fmt: "%s / %s" % tuple("-" if not x or x.get(k) is None else fmt % x[k] for x in (a, b))
            out.append("| %s | %s | %s | %s | %s / %s | %s | %s | %s | %s | %s |" % (
                task, cell(a), cell(b), d, a["n"] if a else 0, b["n"] if b else 0,
                pair("mean_solve_s", "%.0f"), pair("mean_tokens", "%.0f"), pair("cost_per_run_usd", "%.3f"),
                pair("mean_quality", "%.2f"), (_eff_rel(b, a) or "-") if a and b else "-"))
        if means["without"]:
            mw, mb = _mean(means["without"]), _mean(means["with"])
            scope = ALL_TASKS if len(both) > 1 else both[0][0]
            avg = _md_diff(cmp.get((model, scope)) if comparisons is not None else None,
                           [x for _, x, _ in both], [y for _, _, y in both], t)
            out.append("| %s | %s | %s | %s | | | | | | |" % (t["all"], _pct(mw), _pct(mb), avg))
        if means["without"]:
            out.append("")
            out.append("_%s_" % t["ci"])
        if few:
            out.append("")
            out.append("_%s_" % (t["few"] % MIN_N))
        out.append("")
    return "\n".join(out).rstrip() + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(prog="arena", description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    p = sub.add_parser("prepare")
    p.add_argument("task")
    p.add_argument("--arm", required=True, help="with, without, without-budget, goal, or one of them followed by a number "
                                                "or -suffix (with2: a second arm of the same configuration, A/A)")
    p.add_argument("--arm-label", help="name this arm freely (its kind is --arm): a second arm for an A/A comparison")
    p.add_argument("--variant", choices=sorted(VARIANTS),
                   help="add a fixed line to the task (#65); the arm is then named <arm>-<variant>")
    p.add_argument("--repeat", type=int, default=1); p.add_argument("--root")
    p.add_argument("--month-cap-usd", type=float, help="the cap shown in the month line (default $%g)" % DEFAULT_MONTH_CAP_USD)
    p = sub.add_parser("run")
    p.add_argument("run_dir", nargs="+"); p.add_argument("--model"); p.add_argument("--max-turns", type=int)
    p.add_argument("--interleave", action="store_true",
                   help="run the given directories round robin over their arms (A B A B ...), not in the given order")
    p.add_argument("--max-budget-usd", type=float, default=DEFAULT_RUN_BUDGET_USD,
                   help="per-run cap passed to claude (default %(default)s; shrinks near the total cap)")
    p.add_argument("--total-cap-usd", type=float, default=DEFAULT_CAP_USD,
                   help="hard stop on summed total_cost_usd (default %(default)s; cap + per-run budget <= the hard maximum)")
    p.add_argument("--hard-max-usd", type=float, default=MAX_CAP_USD,
                   help="the hard maximum for --total-cap-usd (default %%(default)s; raise deliberately, at most %d)" % HARD_MAX_LIMIT_USD)
    p.add_argument("--month-cap-usd", type=float,
                   help="this calendar month's Arena budget (default $%g, or ARENA_MONTH_CAP_USD); a run or judgement "
                        "that would take the month's spend above it is refused" % DEFAULT_MONTH_CAP_USD)
    p.add_argument("--use-real-config", action="store_true",
                   help="use your real ~/.claude (auth) instead of a temporary config dir; runs then have your access")
    p.add_argument("--timeout", type=int, default=3 * 3600)
    p.add_argument("--minutes", type=int, default=DEFAULT_AUTOPILOT_MINUTES,
                   help="the 'with' arm's autopilot deadline in minutes (default %(default)s)")
    p.add_argument("--ablate", action="append", metavar="HOOK",
                   help="switch one hook off in the run's copy of the plugin (repeatable; #65): " + ", ".join(ablatable()))
    p.add_argument("--conf", action="append", metavar="KEY=VALUE",
                   help="a line for the run's own autopilot.conf, e.g. lanes=3 (repeatable; temporary config only)")
    p.add_argument("--snapshot-minutes", type=int,
                   help="copy the workspace to snapshots/NNNm every N minutes; score reports their scores (timeline)")
    p.add_argument("--stop-week-pct", type=float,
                   help="stop when the account's weekly usage reaches this %% (the run's rate_limit_event lines and "
                        "<config>/autopilot-usage); writes ARENA-STOP in the run root so no other run goes on")
    p.add_argument("--allow-inherited-instructions", action="store_true",
                   help="run although a folder above the workspace has a CLAUDE.md (recorded in result.json)")
    p.add_argument("--budget-loop", action="store_true",
                   help="allow paid without-budget runs: plain claude resumed until it has spent the median with "
                        "run's cost (UNTESTED with the real model)")
    p.add_argument("--match-budget-usd", type=float,
                   help="the without-budget arm's budget (default: median cost of this root's with runs of the task)")
    p.add_argument("--max-rounds", type=int, default=DEFAULT_MAX_ROUNDS,
                   help="the without-budget arm's most claude sessions per run (default %(default)s)")
    p.add_argument("--dry-run", action="store_true", help="print the command only (the default without --i-accept-cost)")
    p.add_argument("--i-accept-cost", action="store_true")
    p = sub.add_parser("retry-infra", help="find runs the service or harness broke; --apply prepares their reruns")
    p.add_argument("--root"); p.add_argument("--apply", action="store_true")
    p = sub.add_parser("score"); p.add_argument("run_dir")
    p = sub.add_parser("judge")
    p.add_argument("run_dir", nargs="+"); p.add_argument("--model", default="sonnet")
    p.add_argument("--max-budget-usd", type=float, default=JUDGE_BUDGET_USD)
    p.add_argument("--total-cap-usd", type=float, default=DEFAULT_CAP_USD)
    p.add_argument("--hard-max-usd", type=float, default=MAX_CAP_USD)
    p.add_argument("--month-cap-usd", type=float,
                   help="this calendar month's Arena budget (default $%g, or ARENA_MONTH_CAP_USD); a run or judgement "
                        "that would take the month's spend above it is refused" % DEFAULT_MONTH_CAP_USD)
    p.add_argument("--use-real-config", action="store_true")
    p.add_argument("--timeout", type=int, default=1800)
    p.add_argument("--dry-run", action="store_true"); p.add_argument("--i-accept-cost", action="store_true")
    p.add_argument("--repeat", type=int, default=1,
                   help="judge each run N times: judge.json keeps the median, every score and their spread (#63)")
    p = sub.add_parser("report"); p.add_argument("--root"); p.add_argument("--json", action="store_true")
    p.add_argument("--markdown", choices=sorted(_MD), help="print a README-ready comparison table in this language")
    p.add_argument("--long", action="store_true",
                   help="one row per run: stop reason, first 'done', score over time (long-horizon tasks)")
    p.add_argument("--month-cap-usd", type=float, help="the cap shown in the month line (default $%g)" % DEFAULT_MONTH_CAP_USD)
    p.add_argument("--stats", action="store_true",
                   help="only the statistics: intervals, paired comparisons, A/A noise floor, power (--json: as JSON)")
    a = ap.parse_args(argv)
    try:
        if a.cmd == "list":
            for t in list_tasks():
                print("%s  %s" % (t, load_meta(t)["title"]))
        elif a.cmd == "prepare":
            for r in prepare(a.task, a.arm, a.root, a.repeat, a.arm_label, a.variant):
                print(r)
            print(month_line(a.month_cap_usd), file=sys.stderr)   # stdout stays the list of run directories
        elif a.cmd == "run":
            for rd in (interleave(a.run_dir) if a.interleave else a.run_dir):  # one failure (cap, unknown cost) stops the whole batch
                rec = run(rd, a.model, a.max_turns, a.max_budget_usd, a.timeout, a.i_accept_cost, a.dry_run,
                          total_cap_usd=a.total_cap_usd, use_real_config=a.use_real_config,
                          hard_max_usd=a.hard_max_usd, minutes=a.minutes, conf=a.conf,
                          snapshot_minutes=a.snapshot_minutes, stop_week_pct=a.stop_week_pct,
                          allow_inherited=a.allow_inherited_instructions, budget_loop=a.budget_loop,
                          match_budget_usd=a.match_budget_usd, max_rounds=a.max_rounds, ablate=a.ablate,
                          month_cap_usd=a.month_cap_usd)
                if rec:
                    print(json.dumps(rec))
        elif a.cmd == "judge":
            for rd in a.run_dir:
                k = max(1, a.repeat) if a.i_accept_cost and not a.dry_run else 1
                recs = [judge(rd, a.model, a.max_budget_usd, a.timeout, a.i_accept_cost, a.dry_run,
                              total_cap_usd=a.total_cap_usd, use_real_config=a.use_real_config,
                              hard_max_usd=a.hard_max_usd, write=k == 1,
                              month_cap_usd=a.month_cap_usd) for _ in range(k)]
                rec = recs[0] if k == 1 else aggregate_judgements(recs)
                if k > 1 and rec:
                    _write_json(os.path.join(os.path.abspath(rd), "judge.json"), rec)
                if rec:
                    print(json.dumps(rec))
        elif a.cmd == "score":
            print(json.dumps(score(a.run_dir)))
        elif a.cmd == "retry-infra":
            items = retry_infra(a.root or default_root(), a.apply)
            for it in items:
                print(json.dumps(it))
            if not items:
                print("no infra failures", file=sys.stderr)
            elif not a.apply:
                print("dry run: --apply grades the grading failures again and prepares a rerun of each broken run",
                      file=sys.stderr)
            elif any("retried_as" in it for it in items):
                print("prepared; running them is a paid `run` like any other", file=sys.stderr)
        elif a.cmd == "report":
            print(month_line(a.month_cap_usd), file=sys.stderr)   # stderr: --json and --markdown stay clean
            rows, apart = split_infra(collect(a.root or default_root()))
            if apart:
                print(format_infra(apart), file=sys.stderr)
            if a.long:
                print(json.dumps(long_rows(rows), indent=2) if a.json else format_long(long_rows(rows)))
            elif a.stats:
                st = stats_report(rows)
                print(json.dumps(st, indent=2) if a.json else format_stats(st))
            else:
                s = summarize(rows)
                if a.json:
                    print(json.dumps(s, indent=2))
                elif a.markdown:
                    print(format_markdown(s, a.markdown, compare_arms(rows)))
                else:
                    fa = format_audit(audit_flags(rows))
                    fc = format_classes(failure_classes(rows))
                    print(format_table(s) + "\n\n" + format_stats(stats_report(rows)) + ("\n\n" + fc if fc else "")
                          + ("\n\n" + fa if fa else ""))
    except ArenaError as e:
        print("arena: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
