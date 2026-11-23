#!/usr/bin/env python3
"""Autopilot Arena runner: prepare / run / score / report. Python standard library only.

    arena.py list
    arena.py prepare TASK --arm with|without [--repeat N] [--root DIR]
    arena.py run RUN_DIR [--model M] [--max-turns N] [--timeout S]        # dry-run by default
    arena.py run RUN_DIR --i-accept-cost [--max-budget-usd X]             # a real, paid session
    arena.py score RUN_DIR
    arena.py report [--root DIR] [--json]

Layout of a run directory (only workspace/ is ever shown to the agent):
    run.json  prompt.md  workspace/  result.json (run)  score.json (score)
Hidden tests are never copied into workspace/; score copies the workspace elsewhere first.
"""
import argparse, hashlib, json, os, shutil, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
ARENA = os.path.join(REPO, "arena")
TASKS = os.path.join(ARENA, "tasks")
ARMS = ("with", "without")
MIN_N = 5
GIT_ID = ["-c", "user.name=arena", "-c", "user.email=arena@localhost"]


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
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def _hashes(root):
    out = set()
    for dp, _, fs in os.walk(root):
        for n in fs:
            with open(os.path.join(dp, n), "rb") as f:
                out.add(hashlib.sha256(f.read()).hexdigest())
    return out


def check_no_leak(task, workspace):
    """Anti-leak: no hidden file (by content) and no `hidden` dir may exist in the workspace."""
    hid = os.path.join(task_dir(task), "hidden")
    bad = _hashes(hid) & _hashes(workspace) if os.path.isdir(workspace) else set()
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


def build_command(prompt, arm, model=None, max_turns=None, max_budget_usd=None, plugin_dir=None):
    """The `claude -p` argv for one run. With autopilot: the plugin is loaded and explicitly enabled."""
    cmd = ["claude", "-p", ("Enable autopilot. " if arm == "with" else "") + prompt,
           "--output-format", "json", "--permission-mode", "acceptEdits",
           "--allowedTools", "Bash,Read,Write,Edit,Glob,Grep"]
    if arm == "with":
        cmd += ["--plugin-dir", plugin_dir or REPO]
    if model:
        cmd += ["--model", model]
    if max_turns:
        cmd += ["--max-turns", str(max_turns)]
    if max_budget_usd:
        cmd += ["--max-budget-usd", str(max_budget_usd)]
    return cmd


def _tokens(res):
    u = res.get("usage") or {}
    return sum(int(u.get(k) or 0) for k in
               ("input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))


def run(run_dir, model=None, max_turns=None, max_budget_usd=None, timeout=3 * 3600,
        accept_cost=False, dry_run=True, out=print):
    meta = _read_json(os.path.join(run_dir, "run.json"))
    ws = os.path.join(run_dir, "workspace")
    check_no_leak(meta["task"], ws)
    with open(os.path.join(run_dir, "prompt.md"), encoding="utf-8") as f:
        prompt = f.read().strip()
    cmd = build_command(prompt, meta["arm"], model, max_turns, max_budget_usd)
    if dry_run or not accept_cost:
        out("DRY RUN (nothing executed; a real, paid run needs --i-accept-cost)")
        out("cwd: " + ws)
        out(" ".join(_q(c) for c in cmd))
        return None
    t0 = time.time()
    timed_out = False
    try:
        p = subprocess.run(cmd, cwd=ws, capture_output=True, text=True, encoding="utf-8", timeout=timeout)
        raw, rc = p.stdout, p.returncode
    except subprocess.TimeoutExpired as e:
        raw, rc, timed_out = (e.stdout or "") if isinstance(e.stdout, str) else "", None, True
    wall = time.time() - t0
    try:
        res = json.loads(raw)
    except ValueError:
        res = {}
    rec = {"wall_s": round(wall, 1), "exit_code": rc, "timed_out": timed_out,
           "tokens": _tokens(res), "cost_usd": res.get("total_cost_usd"), "num_turns": res.get("num_turns")}
    _write_json(os.path.join(run_dir, "result.json"), rec)
    return rec


def _q(s):
    return '"%s"' % s.replace('"', '\\"') if (not s or any(c in s for c in ' \t\n"')) else s


_RUNNER = '''import json, sys, unittest
res = unittest.TextTestRunner(stream=open(__import__("os").devnull, "w")).run(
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
        env = dict(os.environ, PYTHONPATH=copy, PYTHONDONTWRITEBYTECODE="1")
        total = meta.get("hidden_tests", 0)
        try:
            p = subprocess.run([sys.executable, runner, hid], cwd=copy, env=env, capture_output=True,
                               text=True, timeout=timeout)
            line = (p.stdout.strip().splitlines() or [""])[-1]
            r = json.loads(line)
            passed, total = r["passed"], max(r["total"], total)
        except subprocess.TimeoutExpired:
            passed = 0
        except (ValueError, KeyError):
            passed = 0
        return {"passed": passed, "total": total, "score": round(passed / total, 4) if total else 0.0}
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def score(run_dir):
    meta = _read_json(os.path.join(run_dir, "run.json"))
    r = score_workspace(meta["task"], os.path.join(run_dir, "workspace"))
    _write_json(os.path.join(run_dir, "score.json"), r)
    return r


def collect(root):
    rows = []
    for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
        d = os.path.join(root, name)
        if not os.path.isfile(os.path.join(d, "run.json")):
            continue
        meta = _read_json(os.path.join(d, "run.json"))
        sp, rp = os.path.join(d, "score.json"), os.path.join(d, "result.json")
        row = dict(meta, run=name, score=None, wall_s=None, tokens=None)
        if os.path.isfile(sp):
            row["score"] = _read_json(sp)["score"]
        if os.path.isfile(rp):
            r = _read_json(rp)
            row["wall_s"], row["tokens"] = r.get("wall_s"), r.get("tokens")
        rows.append(row)
    return rows


def _mean(xs):
    xs = [x for x in xs if x is not None]
    return round(sum(xs) / len(xs), 3) if xs else None


def summarize(rows):
    groups = {}
    for r in rows:
        groups.setdefault((r["task"], r["arm"]), []).append(r)
    out = []
    for (task, arm), rs in sorted(groups.items()):
        scored = [r for r in rs if r["score"] is not None]
        out.append({"task": task, "arm": arm, "n": len(scored), "mean_score": _mean([r["score"] for r in scored]),
                    "mean_wall_s": _mean([r["wall_s"] for r in scored]),
                    "mean_tokens": _mean([r["tokens"] for r in scored]),
                    "enough_runs": len(scored) >= MIN_N})
    return out


def format_table(summary):
    head = ["task", "arm", "n", "score", "wall_s", "tokens", "note"]
    body = [[s["task"], s["arm"], str(s["n"]), _f(s["mean_score"]), _f(s["mean_wall_s"]), _f(s["mean_tokens"]),
             "" if s["enough_runs"] else "n<%d: not publishable" % MIN_N] for s in summary]
    w = [max(len(r[i]) for r in [head] + body) for i in range(len(head))]
    return "\n".join("  ".join(c.ljust(w[i]) for i, c in enumerate(r)).rstrip() for r in [head] + body)


def _f(x):
    return "-" if x is None else str(x)


def main(argv=None):
    ap = argparse.ArgumentParser(prog="arena", description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    p = sub.add_parser("prepare")
    p.add_argument("task"); p.add_argument("--arm", required=True, choices=ARMS)
    p.add_argument("--repeat", type=int, default=1); p.add_argument("--root")
    p = sub.add_parser("run")
    p.add_argument("run_dir"); p.add_argument("--model"); p.add_argument("--max-turns", type=int)
    p.add_argument("--max-budget-usd", type=float); p.add_argument("--timeout", type=int, default=3 * 3600)
    p.add_argument("--dry-run", action="store_true", help="print the command only (the default without --i-accept-cost)")
    p.add_argument("--i-accept-cost", action="store_true")
    p = sub.add_parser("score"); p.add_argument("run_dir")
    p = sub.add_parser("report"); p.add_argument("--root"); p.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)
    try:
        if a.cmd == "list":
            for t in list_tasks():
                print("%s  %s" % (t, load_meta(t)["title"]))
        elif a.cmd == "prepare":
            for r in prepare(a.task, a.arm, a.root, a.repeat):
                print(r)
        elif a.cmd == "run":
            rec = run(a.run_dir, a.model, a.max_turns, a.max_budget_usd, a.timeout, a.i_accept_cost, a.dry_run)
            if rec:
                print(json.dumps(rec))
        elif a.cmd == "score":
            print(json.dumps(score(a.run_dir)))
        elif a.cmd == "report":
            s = summarize(collect(a.root or default_root()))
            print(json.dumps(s, indent=2) if a.json else format_table(s))
    except ArenaError as e:
        print("arena: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
