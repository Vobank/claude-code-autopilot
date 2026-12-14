#!/usr/bin/env python3
"""claude-code-autopilot run receipt (python stdlib only).

  autopilot-receipt.py gate   [--project DIR] [--in WORKTREE] -- <command...>   run a gate, append its output hash
  autopilot-receipt.py review [--project DIR] [--in WORKTREE] --round N --verdict TEXT [--commit SHA]

--in (isolation=worktree): the gate runs in WORKTREE and the commit is WORKTREE's HEAD, while the log stays in the
project's own state folder (<project>/.claude/autopilot), where the review packet reads it.
  autopilot-receipt.py build  --repo DIR --base REV --ref REV --flight FILE --out FILE

The receipt log (<project>/.claude/autopilot/receipt-log.jsonl, append-only, separate from the Stop hook's flight.jsonl,
which the hook rotates and trims) is one JSON object per line:
  {"type":"gate","commit":SHA,"cmd":TEXT,"exit":N,"output_sha256":HEX}
  {"type":"review","commit":SHA,"round":N,"verdict":TEXT}
`build` writes receipt.json: a hash chain over the commits base..ref (oldest first). Each entry carries the commit sha,
its tree sha, the gates and reviews recorded for it; hash = sha256(prev_hash + canonical entry JSON), prev_hash of the
first entry is 64 zeros. The receipt proves CONSISTENCY (nothing was edited after the fact), not truth: whoever writes
the log writes what it says; without a signature it does not prove authorship either. Optional signature:
AUTOPILOT_RECEIPT_SSH_KEY=<private key> and ssh-keygen -Y sign; if requested but impossible, build says so on stderr.
"""
import argparse, hashlib, json, os, shlex, shutil, subprocess, sys

ZERO = "0" * 64
NOTE = ("This receipt proves consistency (the chain was not edited after it was written), not truth: the gate and "
        "review records are whatever the run wrote down. Unsigned, it also does not prove who wrote it. Re-running the "
        "recorded commands (verify.py --replay --run-commands) executes whatever the receipt contains.")


def canon(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def chain_hash(prev, entry):
    return hashlib.sha256(prev.encode("ascii") + canon(entry)).hexdigest()


def git(repo, *a):
    r = subprocess.run(["git", "-c", "core.fsmonitor=false", "--no-optional-locks", "-C", repo] + list(a),
                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    if r.returncode != 0:
        raise RuntimeError("git %s failed" % " ".join(a))
    return r.stdout.decode("utf-8", "replace").strip()


def shell_argv(cmd):
    b = shutil.which("bash")
    return [b, "-c", cmd] if b else None


NOFOLLOW = getattr(os, "O_NOFOLLOW", 0)


def open_safe(path, flags, mode=0o600):
    """Open for writing; a symlink at the path is refused (never written through)."""
    if os.path.islink(path):
        raise OSError("refusing to write through a link: %s" % path)
    return os.open(path, flags | NOFOLLOW | getattr(os, "O_BINARY", 0), mode)


def append(flight, rec):
    os.makedirs(os.path.dirname(os.path.abspath(flight)), exist_ok=True)
    line = (json.dumps(rec, sort_keys=True, ensure_ascii=False) + "\n").encode("utf-8")
    fd = open_safe(flight, os.O_WRONLY | os.O_APPEND | os.O_CREAT)
    with os.fdopen(fd, "ab") as f:
        f.write(line)


def tmp_name(out, tag):
    return "%s.%s.%d.%s" % (out, tag, os.getpid(), os.urandom(4).hex())


def dirty(repo):
    """True if tracked files have uncommitted changes. Untracked files do not count (they are not in any commit's tree
    but also rarely change a gate's result; the flag is a hint, not a guarantee)."""
    try:
        return bool(git(repo, "status", "--porcelain", "--untracked-files=no"))
    except RuntimeError:
        return False


def read_flight(path):
    recs = []
    try:
        if os.path.islink(path):
            return recs
        with open(path, encoding="utf-8") as f:
            for ln in f:
                try:
                    o = json.loads(ln)
                except ValueError:
                    continue
                if isinstance(o, dict) and o.get("type") in ("gate", "review"):
                    recs.append(o)
    except OSError:
        pass
    return recs


def build(repo, base, ref, flight, out):
    shas = git(repo, "rev-list", "--reverse", "%s..%s" % (base, ref)).split()
    full = {}
    entries, prev = [], ZERO
    recs = read_flight(flight)
    used = set()
    for sha in shas:
        full[sha] = sha
        gates, reviews = [], []
        for r in recs:
            c = str(r.get("commit") or "")
            if len(c) < 7 or not sha.startswith(c):
                continue
            used.add(id(r))
            if r["type"] == "gate":
                g = {"cmd": str(r.get("cmd", "")), "output_sha256": str(r.get("output_sha256", ""))}
                if "exit" in r:
                    g["exit"] = r["exit"]
                if r.get("dirty"):
                    g["dirty"] = True   # the gate ran with uncommitted changes: its output is not of this commit alone
                gates.append(g)
            else:
                reviews.append({"round": r.get("round"), "verdict": str(r.get("verdict", ""))})
        e = {"commit": sha, "tree": git(repo, "rev-parse", sha + "^{tree}"), "gates": gates, "reviews": reviews}
        prev = chain_hash(prev, e)
        entries.append(dict(e, hash=prev))
    rc = {"version": 1, "base": git(repo, "rev-parse", base + "^{commit}"), "head": shas[-1] if shas else None,
          "entries": entries, "head_hash": prev, "note": NOTE}
    orphans = sum(1 for r in recs if id(r) not in used)
    if orphans:
        rc["orphan_records"] = orphans
        print("receipt: %d recorded gate/review record(s) belong to commits no longer in %s..%s (amended or rebased "
              "away) and are not in the receipt" % (orphans, base, ref), file=sys.stderr)
    ndirty = sum(1 for e in entries for g in e["gates"] if g.get("dirty"))
    if ndirty:
        print("receipt: %d gate run(s) happened with uncommitted changes (marked dirty in the receipt)" % ndirty,
              file=sys.stderr)
    tmp = tmp_name(out, "tmp")
    fd = open_safe(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL)
    with os.fdopen(fd, "wb") as f:
        f.write(json.dumps(rc, indent=1, sort_keys=True, ensure_ascii=False).encode("utf-8") + b"\n")
    os.replace(tmp, out)
    key = os.environ.get("AUTOPILOT_RECEIPT_SSH_KEY", "")
    if os.path.exists(out + ".sig"):
        os.remove(out + ".sig")   # never leave a signature of an older receipt next to a new one
    if key:   # optional: sign the head hash; if asked and it fails, say so (the receipt stays, unsigned)
        why = ""
        if not shutil.which("ssh-keygen"):
            why = "ssh-keygen not found"
        elif not os.path.isfile(key):
            why = "key file not found: %s" % key
        else:
            hp = tmp_name(out, "head")
            try:
                with os.fdopen(open_safe(hp, os.O_WRONLY | os.O_CREAT | os.O_EXCL), "wb") as f:
                    f.write((prev + "\n").encode("ascii"))
                subprocess.run(["ssh-keygen", "-Y", "sign", "-q", "-f", key, "-n", "autopilot-receipt", hp],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30, check=True)
                os.replace(hp + ".sig", out + ".sig")
            except Exception as ex:
                why = "ssh-keygen failed (%s)" % (ex.__class__.__name__)
            for x in (hp, hp + ".sig"):
                try:
                    os.remove(x)
                except OSError:
                    pass
        if why:
            print("receipt: signing requested (AUTOPILOT_RECEIPT_SSH_KEY) but %s; receipt written NOT signed" % why,
                  file=sys.stderr)
    return 0


def main(argv):
    ap = argparse.ArgumentParser(prog="autopilot-receipt")
    sub = ap.add_subparsers(dest="op", required=True)
    for n in ("gate", "review"):
        p = sub.add_parser(n)
        p.add_argument("--project", default=os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd())
        p.add_argument("--in", dest="work", default="")
        p.add_argument("--commit", default="")
        if n == "gate":
            p.add_argument("cmd", nargs=argparse.REMAINDER)
        else:
            p.add_argument("--round", type=int, required=True)
            p.add_argument("--verdict", required=True)
    b = sub.add_parser("build")
    for k in ("repo", "base", "ref", "flight", "out"):
        b.add_argument("--" + k, required=True)
    a = ap.parse_args(argv)
    if a.op == "build":
        try:
            return build(a.repo, a.base, a.ref, a.flight, a.out)
        except Exception as ex:
            print("receipt: %s" % ex, file=sys.stderr)
            return 1
    flight = os.path.join(a.project, ".claude", "autopilot", "receipt-log.jsonl")
    work = a.work or a.project
    if not os.path.isdir(work):
        print("receipt: --in %s is not a folder" % work, file=sys.stderr)
        return 2
    commit = a.commit
    if not commit:
        try:
            commit = git(work, "rev-parse", "HEAD")
        except RuntimeError:
            commit = ""
    if a.op == "review":
        try:
            append(flight, {"type": "review", "commit": commit, "round": a.round, "verdict": a.verdict})
        except OSError as ex:
            print("receipt: not recorded: %s" % ex, file=sys.stderr)
            return 1
        return 0
    cmd = a.cmd
    if cmd and cmd[0] == "--":
        cmd = cmd[1:]
    if not cmd:
        print("gate: no command", file=sys.stderr)
        return 2
    # One argument is shell text as given; several are quoted one by one, so `-- bash -c 'bash tests/run.sh'` runs that
    # script and is not mangled into `bash -c bash tests/run.sh` (an empty interactive bash: exit 0, no output, seen live).
    text = " ".join(shlex.quote(c) for c in cmd) if len(cmd) > 1 else cmd[0]
    argv2 = shell_argv(text)
    r = subprocess.run(argv2 or text, shell=argv2 is None, cwd=work,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    sys.stdout.buffer.write(r.stdout)
    sys.stdout.buffer.flush()
    if not r.stdout.strip():
        print("gate: the command printed nothing: check that it really ran your gate (recorded with bytes=0)", file=sys.stderr)
    try:
        append(flight, {"type": "gate", "commit": commit, "cmd": text, "exit": r.returncode,
                        "output_sha256": hashlib.sha256(r.stdout).hexdigest(), "bytes": len(r.stdout),
                        "dirty": dirty(work)})
    except OSError as ex:
        print("receipt: gate result not recorded: %s" % ex, file=sys.stderr)
        return 1
    return r.returncode


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
