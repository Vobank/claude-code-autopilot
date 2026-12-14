#!/usr/bin/env python3
"""Autopilot Arena runner: prepare / run / score / report. Python standard library only.

    arena.py list
    arena.py prepare TASK --arm with|without [--repeat N] [--root DIR]
    arena.py run RUN_DIR... [--model M] [--max-turns N] [--timeout S]     # dry-run by default
    arena.py run RUN_DIR... --model M --i-accept-cost [--max-budget-usd X] [--total-cap-usd 20]
                                                                          # real, paid sessions
    arena.py score RUN_DIR
    arena.py judge RUN_DIR... [--model sonnet] [--max-budget-usd 0.5] [--i-accept-cost] [--dry-run]
    arena.py report [--root DIR] [--json]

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
"""
import argparse, ast, contextlib, hashlib, json, math, os, re, shutil, statistics, subprocess, sys, tempfile, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
ARENA = os.path.join(REPO, "arena")
TASKS = os.path.join(ARENA, "tasks")
ARMS = ("with", "without")
MIN_N = 5
DEFAULT_CAP_USD = 20.0
MAX_CAP_USD = 30.0
# --hard-max-usd may raise the hard maximum up to this, never more. The ledger sums every run ever made (estimates on a
# subscription token too), so long-horizon tasks need more room than 200; the raise stays explicit per command.
HARD_MAX_LIMIT_USD = 500.0
DEFAULT_RUN_BUDGET_USD = 3.0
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


def _git(args, cwd):
    p = subprocess.run(["git", *GIT_ID, *args], cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        raise ArenaError("git %s failed: %s" % (" ".join(args), p.stderr.strip()))


def prepare(task, arm, root=None, repeat=1):
    """Create `repeat` run directories; return their paths."""
    if arm not in ARMS:
        raise ArenaError("arm must be one of %s" % (ARMS,))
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
        shutil.copyfile(os.path.join(td, "prompt.md"), os.path.join(rd, "prompt.md"))
        _git(["init", "-q"], ws)
        _git(["add", "-A"], ws)
        _git(["commit", "-q", "-m", "seed"], ws)
        check_no_leak(task, ws)
        _write_json(os.path.join(rd, "run.json"), {"task": task, "arm": arm, "n": k, "created": int(time.time())})
        runs.append(rd)
    return runs


DEFAULT_AUTOPILOT_MINUTES = 20


def with_prompt(prompt, minutes=DEFAULT_AUTOPILOT_MINUTES):
    """The 'with' arm's prompt: the skill is invoked by its slash command (deterministic; a plain "Enable autopilot."
    let the model decide a small finite task did not need autopilot, and it never started), with a deadline so the
    run is finite and the Stop hook - not the model - ends it."""
    return "/autopilot:autopilot for %d minutes. Goal: %s" % (minutes, prompt)


def build_command(prompt, arm, model=None, max_turns=None, max_budget_usd=None, plugin_dir=None, exe="claude",
                  minutes=DEFAULT_AUTOPILOT_MINUTES):
    """The `claude -p` argv for one run. With autopilot: the plugin is loaded and the skill invoked with a deadline.
    The output is stream-json so the whole transcript is kept (transcript.jsonl): engagement can be checked."""
    cmd = [exe, "-p", with_prompt(prompt, minutes) if arm == "with" else prompt,
           "--output-format", "stream-json", "--verbose", "--permission-mode", "acceptEdits",
           "--allowedTools", "Bash,Read,Write,Edit,Glob,Grep"]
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


def copy_plugin(dest):
    """Copy only the plugin's own files into dest (never arena/, tests/, tools/, docs/ ...)."""
    os.makedirs(dest, exist_ok=True)
    for part in PLUGIN_PARTS:
        src = os.path.join(REPO, part)
        if os.path.isdir(src):
            shutil.copytree(src, os.path.join(dest, part), ignore=shutil.ignore_patterns("__pycache__"))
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


def reserve_budget(root, key, cap, per_run):
    """Under the lock: refuse at the cap, otherwise reserve min(per_run, cap - committed) and return it."""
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


def run(run_dir, model=None, max_turns=None, max_budget_usd=None, timeout=3 * 3600,
        accept_cost=False, dry_run=True, out=print, total_cap_usd=DEFAULT_CAP_USD, use_real_config=False,
        hard_max_usd=MAX_CAP_USD, minutes=DEFAULT_AUTOPILOT_MINUTES, conf=None, snapshot_minutes=None,
        stop_week_pct=None, usage_file=None, allow_inherited=False):
    """One run. snapshot_minutes: copy the workspace to snapshots/NNNm every so many minutes (scored later, so a
    long run shows its progress). stop_week_pct: stop the run, and write the root's ARENA-STOP so no other run starts
    or keeps going, once the account's seven-day usage reaches this percentage, read from the run's own
    rate_limit_event lines and from usage_file (the user's autopilot-usage, when fresh)."""
    run_dir = os.path.abspath(run_dir)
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
    per_run = DEFAULT_RUN_BUDGET_USD if max_budget_usd is None else max_budget_usd
    check_caps(total_cap_usd, per_run, hard_max_usd)
    if dry_run or not accept_cost:
        cmd = build_command(prompt, meta["arm"], model, max_turns, min(per_run, total_cap_usd),
                            "<temporary plugin copy>" if meta["arm"] == "with" else None, minutes=minutes)
        out("DRY RUN (nothing executed; a real, paid run needs --i-accept-cost)")
        out("cwd: " + ws)
        out(" ".join(_q(c) for c in cmd))
        return None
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
    budget, spent = reserve_budget(root, key, total_cap_usd, per_run)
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
        plugin = copy_plugin(os.path.join(tmp, "plugin")) if meta["arm"] == "with" else None
        if plugin:  # the skill raises the block cap only for NEW sessions; an arena run is always the first one
            env["CLAUDE_CODE_STOP_HOOK_BLOCK_CAP"] = "1000"
        cmd = build_command(prompt, meta["arm"], model, max_turns, budget, plugin, exe, minutes=minutes)
        meta["model"] = model
        if conf:
            meta["conf"] = conf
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

        try:
            raw, rc, timed_out, stopped = _run_watched(cmd, ws, env, timeout, os.path.join(run_dir, "transcript.jsonl"),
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
    cost = res.get("total_cost_usd")
    claims = done_claims(os.path.join(run_dir, "transcript.jsonl"))
    rec = {"wall_s": round(wall, 1), "exit_code": rc, "timed_out": timed_out, "model": model,
           "budget_usd": budget, "tokens": _tokens_all(raw) or _tokens(res), "cost_usd": cost,
           "num_turns": _turns_all(raw) or res.get("num_turns"),
           "engaged": engaged(ws) if meta["arm"] == "with" else None,
           "started": round(t0, 1), "stopped_by": stopped, "inherited_instructions": inherited, "week_utilization_max": seen["week_max"],
           "snapshots": seen["snaps"], "done_claims": len(claims),
           "first_done_s": round(claims[0][0] - t0, 1) if claims else None,
           "first_done_text": claims[0][1] if claims else None}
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
JUDGE_SKIP_FILES = {"claude.md", "agents.md", "run.json", "prompt.md", "result.json", "score.json"}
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


def judge_snapshot(workspace, dest):
    """Anonymized copy of the final workspace: no VCS history, no .claude, no caches, no hidden tests, nothing that
    names the plugin (files or file names mentioning 'autopilot'). Returns the number of files copied."""
    n = 0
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
            shutil.copyfile(src, t)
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
          total_cap_usd=DEFAULT_CAP_USD, use_real_config=False, hard_max_usd=MAX_CAP_USD):
    """Blind-judge one finished run: write judge.json. The judge sees an anonymous snapshot under a random label,
    never the arm, model, run name, hidden tests or reference solution."""
    run_dir = os.path.abspath(run_dir)
    meta = _read_json(os.path.join(run_dir, "run.json"))
    ws = os.path.join(run_dir, "workspace")
    check_no_leak(meta["task"], ws)
    per_run = JUDGE_BUDGET_USD if max_budget_usd is None else max_budget_usd
    check_caps(total_cap_usd, per_run, hard_max_usd)
    label = "sample-" + hashlib.sha256(os.urandom(16)).hexdigest()[:8]
    prompt = JUDGE_RUBRIC.format(label=label)
    cmd = build_judge_command(prompt, model, min(per_run, total_cap_usd))
    if dry_run or not accept_cost:
        out("DRY RUN (nothing executed; a real, paid judgement needs --i-accept-cost)")
        out("cwd: <anonymous snapshot of %s>" % ws)
        out(" ".join(_q(c) for c in cmd))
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
    budget, spent = reserve_budget(root, key, total_cap_usd, per_run)
    out("ledger %s: $%.4f spent or reserved of $%.2f cap; this judgement's budget $%s" %
        (_ledger_path(), spent, total_cap_usd, budget))
    # the judge's snapshot sits in the run root, not in %TEMP%: a temp folder under the home folder inherits the user's
    # ~/.claude/CLAUDE.md (ancestor_instructions); the root was checked when the run started
    tmp = tempfile.mkdtemp(prefix=".arena-judge-", dir=root)
    try:
        snap = os.path.join(tmp, label)
        os.makedirs(snap)
        judge_snapshot(ws, snap)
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
    rec = {"model": model, "cost_usd": cost}
    try:
        rec.update(parse_judgement(res.get("result") if isinstance(res.get("result"), str) else raw))
    except ValueError as e:
        rec = {"error": str(e), "model": model, "cost_usd": cost}
    _write_json(os.path.join(run_dir, "judge.json"), rec)
    if not settle(root, key, cost):
        raise ArenaError("judge %s: cost could not be read: recorded as unknown, stopping the batch"
                         % os.path.basename(run_dir))
    if cost > budget + 1e-9:
        raise ArenaError("judge %s cost $%s, over its $%s budget: recorded, stopping the batch"
                         % (os.path.basename(run_dir), cost, budget))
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
print(json.dumps({"total": res.testsRun, "failed": len(bad), "passed": res.testsRun - len(bad)}))
'''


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
            return {"passed": 0, "total": total, "score": 0.0, "error": None, "timed_out": True}
        try:
            line = (out.strip().splitlines() or [""])[-1]
            r = json.loads(line)
            passed, total = r["passed"], max(r["total"], total)
        except (ValueError, KeyError, TypeError):
            return {"passed": None, "total": total, "score": None, "timed_out": False,
                    "error": "harness: test runner gave no result (exit %s)" % rc}
        return {"passed": passed, "total": total, "score": round(passed / total, 4) if total else 0.0,
                "error": None, "timed_out": False}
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
        if os.path.isfile(sp):
            sc = _read_json(sp)
            row["timeline"], row["violation"], row["passed"] = sc.get("timeline"), sc.get("violation"), sc.get("passed")
        row.update(efficiency(d) or {})
        row["quality"] = quality(d)
        rows.append(row)
    return rows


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
                    "quality": r.get("quality"), "engaged": r.get("engaged"), "timeline": tl,
                    "error": r.get("score_error")})
    return out


def format_long(rows):
    marks = sorted({m for r in rows for m in r["timeline"]})
    head = ["run", "arm", "model", "score", "stop min", "1st done min", "cost $", "judge"] + ["@%dm" % m for m in marks]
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
        cells = [r["run"], r["arm"] or "-", r["model"] or "-", sc, stop,
                 "-" if r["first_done_min"] is None else str(r["first_done_min"]),
                 "-" if r["cost_usd"] is None else "%.2f" % r["cost_usd"],
                 "-" if r["quality"] is None else "%.1f" % r["quality"]]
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
                    "not_engaged": sum(1 for r in rs if arm == "with" and r.get("engaged") is False),
                    "mean_calls": _mean([r.get("calls") for r in scored]),
                    "mean_start_context": _mean([r.get("start_context") for r in scored]),
                    "mean_solve_s": _mean([r.get("solve_s") for r in scored]),
                    "mean_tokens_to_solve": _mean([r.get("tokens_to_solve") for r in scored]),
                    "mean_after_solve_share": _mean([r.get("after_solve_share") for r in scored]),
                    "mean_quality": _mean([r.get("quality") for r in scored]),
                    "mean_opus_share": _mean([r.get("opus_share") for r in scored]),
                    "enough_runs": len(scored) >= MIN_N})
    return out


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
           "qual": "Quality (without / with)", "eff": "Effectiveness ×"},
    "de": {"task": "Aufgabe", "runs": "Läufe (ohne / mit)", "without": "Ohne Plugin", "with": "Mit Autopilot",
           "delta": "Unterschied", "cost": "$ pro Lauf (ohne / mit)", "all": "**Mittel über alle Aufgaben**",
           "unit": "der verdeckten Tests bestanden", "pp": "Pkt.", "few": "weniger als %d Läufe: nicht aussagekräftig",
           "model": "Modell", "solve": "Zeit bis gelöst, s (ohne / mit)",
           "tokens": "Tokens pro Lauf (ohne / mit)",
           "qual": "Qualität (ohne / mit)", "eff": "Wirksamkeit ×"},
    "ru": {"task": "Задача", "runs": "Прогонов (без / с)", "without": "Без плагина", "with": "С autopilot",
           "delta": "Разница", "cost": "$ за прогон (без / с)", "all": "**Среднее по задачам**",
           "unit": "скрытых тестов пройдено", "pp": "п.п.", "few": "меньше %d прогонов: вывод ненадёжен",
           "model": "Модель", "solve": "Время до решения, с (без / с)",
           "tokens": "Токенов за прогон (без / с)",
           "qual": "Качество (без / с)", "eff": "Эффективность ×"},
}


def _pct(x):
    return "-" if x is None else "%.0f%%" % (100 * x)


def format_markdown(summary, lang="en"):
    """README-ready comparison table: one block per model, one row per task, plus the average over tasks.
    Scores are the share of hidden acceptance tests passed (mean ± stdev over runs)."""
    t = _MD.get(lang, _MD["en"])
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
        few = False
        for task in sorted(by[model]):
            a, b = by[model][task].get("without"), by[model][task].get("with")
            cell = lambda s: "-" if not s or s["mean_score"] is None else "%s ± %s" % (
                _pct(s["mean_score"]), _pct(s["stdev_score"] or 0.0).rstrip("%") + " " + t["pp"])
            d = "-"
            if a and b and a["mean_score"] is not None and b["mean_score"] is not None:
                d = "%+.0f %s" % (100 * (b["mean_score"] - a["mean_score"]), t["pp"])
                means["without"].append(a["mean_score"]); means["with"].append(b["mean_score"])
            few = few or any(x and not x["enough_runs"] for x in (a, b))
            pair = lambda k, fmt: "%s / %s" % tuple("-" if not x or x.get(k) is None else fmt % x[k] for x in (a, b))
            out.append("| %s | %s | %s | %s | %s / %s | %s | %s | %s | %s | %s |" % (
                task, cell(a), cell(b), d, a["n"] if a else 0, b["n"] if b else 0,
                pair("mean_solve_s", "%.0f"), pair("mean_tokens", "%.0f"), pair("cost_per_run_usd", "%.3f"),
                pair("mean_quality", "%.2f"), (_eff_rel(b, a) or "-") if a and b else "-"))
        if means["without"]:
            mw, mb = _mean(means["without"]), _mean(means["with"])
            out.append("| %s | %s | %s | %s | | | | | | |" % (t["all"], _pct(mw), _pct(mb), "%+.0f %s" % (100 * (mb - mw), t["pp"])))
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
    p.add_argument("task"); p.add_argument("--arm", required=True, choices=ARMS)
    p.add_argument("--repeat", type=int, default=1); p.add_argument("--root")
    p = sub.add_parser("run")
    p.add_argument("run_dir", nargs="+"); p.add_argument("--model"); p.add_argument("--max-turns", type=int)
    p.add_argument("--max-budget-usd", type=float, default=DEFAULT_RUN_BUDGET_USD,
                   help="per-run cap passed to claude (default %(default)s; shrinks near the total cap)")
    p.add_argument("--total-cap-usd", type=float, default=DEFAULT_CAP_USD,
                   help="hard stop on summed total_cost_usd (default %(default)s; cap + per-run budget <= the hard maximum)")
    p.add_argument("--hard-max-usd", type=float, default=MAX_CAP_USD,
                   help="the hard maximum for --total-cap-usd (default %%(default)s; raise deliberately, at most %d)" % HARD_MAX_LIMIT_USD)
    p.add_argument("--use-real-config", action="store_true",
                   help="use your real ~/.claude (auth) instead of a temporary config dir; runs then have your access")
    p.add_argument("--timeout", type=int, default=3 * 3600)
    p.add_argument("--minutes", type=int, default=DEFAULT_AUTOPILOT_MINUTES,
                   help="the 'with' arm's autopilot deadline in minutes (default %(default)s)")
    p.add_argument("--conf", action="append", metavar="KEY=VALUE",
                   help="a line for the run's own autopilot.conf, e.g. lanes=3 (repeatable; temporary config only)")
    p.add_argument("--snapshot-minutes", type=int,
                   help="copy the workspace to snapshots/NNNm every N minutes; score reports their scores (timeline)")
    p.add_argument("--stop-week-pct", type=float,
                   help="stop when the account's weekly usage reaches this %% (the run's rate_limit_event lines and "
                        "<config>/autopilot-usage); writes ARENA-STOP in the run root so no other run goes on")
    p.add_argument("--allow-inherited-instructions", action="store_true",
                   help="run although a folder above the workspace has a CLAUDE.md (recorded in result.json)")
    p.add_argument("--dry-run", action="store_true", help="print the command only (the default without --i-accept-cost)")
    p.add_argument("--i-accept-cost", action="store_true")
    p = sub.add_parser("score"); p.add_argument("run_dir")
    p = sub.add_parser("judge")
    p.add_argument("run_dir", nargs="+"); p.add_argument("--model", default="sonnet")
    p.add_argument("--max-budget-usd", type=float, default=JUDGE_BUDGET_USD)
    p.add_argument("--total-cap-usd", type=float, default=DEFAULT_CAP_USD)
    p.add_argument("--hard-max-usd", type=float, default=MAX_CAP_USD)
    p.add_argument("--use-real-config", action="store_true")
    p.add_argument("--timeout", type=int, default=1800)
    p.add_argument("--dry-run", action="store_true"); p.add_argument("--i-accept-cost", action="store_true")
    p = sub.add_parser("report"); p.add_argument("--root"); p.add_argument("--json", action="store_true")
    p.add_argument("--markdown", choices=sorted(_MD), help="print a README-ready comparison table in this language")
    p.add_argument("--long", action="store_true",
                   help="one row per run: stop reason, first 'done', score over time (long-horizon tasks)")
    a = ap.parse_args(argv)
    try:
        if a.cmd == "list":
            for t in list_tasks():
                print("%s  %s" % (t, load_meta(t)["title"]))
        elif a.cmd == "prepare":
            for r in prepare(a.task, a.arm, a.root, a.repeat):
                print(r)
        elif a.cmd == "run":
            for rd in a.run_dir:  # one failure (cap, unknown cost) stops the whole batch
                rec = run(rd, a.model, a.max_turns, a.max_budget_usd, a.timeout, a.i_accept_cost, a.dry_run,
                          total_cap_usd=a.total_cap_usd, use_real_config=a.use_real_config,
                          hard_max_usd=a.hard_max_usd, minutes=a.minutes, conf=a.conf,
                          snapshot_minutes=a.snapshot_minutes, stop_week_pct=a.stop_week_pct,
                          allow_inherited=a.allow_inherited_instructions)
                if rec:
                    print(json.dumps(rec))
        elif a.cmd == "judge":
            for rd in a.run_dir:
                rec = judge(rd, a.model, a.max_budget_usd, a.timeout, a.i_accept_cost, a.dry_run,
                            total_cap_usd=a.total_cap_usd, use_real_config=a.use_real_config,
                            hard_max_usd=a.hard_max_usd)
                if rec:
                    print(json.dumps(rec))
        elif a.cmd == "score":
            print(json.dumps(score(a.run_dir)))
        elif a.cmd == "report":
            rows = collect(a.root or default_root())
            if a.long:
                print(json.dumps(long_rows(rows), indent=2) if a.json else format_long(long_rows(rows)))
            else:
                s = summarize(rows)
                print(json.dumps(s, indent=2) if a.json else format_markdown(s, a.markdown) if a.markdown
                      else format_table(s))
    except ArenaError as e:
        print("arena: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
