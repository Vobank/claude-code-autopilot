#!/usr/bin/env python3
"""Verify an autopilot run receipt (python stdlib only).

  verify.py receipt.json [--repo DIR] [--replay SHA[,SHA...]|all --run-commands] [--gate SUBSTRING] [--allowed-signers FILE --identity ID]

Always: recompute the hash chain (hash = sha256(prev_hash + canonical entry JSON)); with --repo also check that every
commit exists and its tree sha matches. By default NOTHING is executed: only the chain and trees are checked.
With --replay AND --run-commands: for the chosen commits, run the gate commands recorded for them in a THROWAWAY git
worktree (a temp folder, removed afterwards; your checkout is never used) and compare the sha256 of the output with the
recorded one. The commands come from the receipt file, i.e. this is ARBITRARY CODE from that file running on your machine
(a throwaway worktree is not a sandbox: it has your user's full access). Replay only receipts you wrote or fully trust.

This proves CONSISTENCY, not truth: the chain shows the record was not edited after it was written; it does not show
the gates really ran as recorded. A hash chain without a signature proves only internal consistency: anyone can build a new valid chain, so it shows
neither authorship nor that the receipt was not replaced. A signature (ssh-keygen -Y) adds who vouches for the head hash.
Exit: 0 ok, 1 chain/repo mismatch, 2 usage, 3 replay output differs.
"""
import argparse, hashlib, json, os, re, shutil, subprocess, sys, tempfile

ZERO = "0" * 64


def canon(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def git(repo, *a, check=True):
    r = subprocess.run(["git", "-c", "core.fsmonitor=false", "--no-optional-locks", "-C", repo] + list(a),
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and r.returncode != 0:
        raise RuntimeError("git %s: %s" % (" ".join(a), r.stderr.decode("utf-8", "replace").strip()))
    return r.stdout.decode("utf-8", "replace").strip()


def malformed(rc):
    """Return a description of the first structural problem, or None. Checked before anything uses the fields."""
    if not isinstance(rc, dict) or not isinstance(rc.get("entries"), list):
        return "not a receipt object with an entries list"
    for i, e in enumerate(rc["entries"]):
        if not isinstance(e, dict):
            return "entry %d is not an object" % i
        for k in ("commit", "tree", "hash"):
            if not isinstance(e.get(k), str):
                return "entry %d: %s is not a string" % (i, k)
        for k in ("gates", "reviews"):
            if not isinstance(e.get(k), list) or not all(isinstance(x, dict) for x in e[k]):
                return "entry %d: %s is not a list of objects" % (i, k)
        for g in e["gates"]:
            if not isinstance(g.get("cmd"), str) or not isinstance(g.get("output_sha256"), str):
                return "entry %d: a gate lacks a string cmd or output_sha256" % i
    for k in ("head_hash", "base"):
        if not isinstance(rc.get(k), str):
            return "%s is not a string" % k
    return None


def check_chain(rc):
    prev, bad = ZERO, []
    for i, e in enumerate(rc.get("entries", [])):
        body = {k: v for k, v in e.items() if k != "hash"}
        h = hashlib.sha256(prev.encode("ascii") + canon(body)).hexdigest()
        if h != e.get("hash"):
            bad.append("entry %d (%s): hash mismatch" % (i, str(e.get("commit"))[:10]))
        prev = e.get("hash") or ""   # follow the stored hash so one edit is reported once, not for every later entry
    if rc.get("head_hash") != (rc["entries"][-1].get("hash") if rc.get("entries") else ZERO):
        bad.append("head_hash does not match the last entry")
    return bad


def run_gate(cmd, cwd):
    b = shutil.which("bash")
    r = subprocess.run([b, "-c", cmd] if b else cmd, shell=not b, cwd=cwd,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return hashlib.sha256(r.stdout).hexdigest()


def replay(repo, rc, wanted, gate_filter):
    diffs = 0
    todo = [e for e in rc["entries"] if wanted == "all" or any(e["commit"].startswith(w) for w in wanted)]
    if not todo:
        print("replay: no entry matches")
        return 2
    for e in todo:
        for g in e["gates"]:
            if gate_filter and gate_filter not in g["cmd"]:
                continue
            tmp = tempfile.mkdtemp(prefix="receipt-replay-")
            wt = os.path.join(tmp, "wt")
            try:
                git(repo, "worktree", "add", "--detach", "-q", wt, e["commit"])
                got = run_gate(g["cmd"], wt)
            finally:
                git(repo, "worktree", "remove", "--force", wt, check=False)
                shutil.rmtree(tmp, ignore_errors=True)
            same = got == g["output_sha256"]
            diffs += 0 if same else 1
            print("replay %s %s: %s" % (e["commit"][:10], g["cmd"], "same output" if same else
                  "DIFFERENT output (recorded %s, got %s)" % (g["output_sha256"][:12], got[:12])))
    return 3 if diffs else 0


def main(argv):
    ap = argparse.ArgumentParser(prog="verify")
    ap.add_argument("receipt")
    ap.add_argument("--repo")
    ap.add_argument("--replay", help="comma-separated commit prefixes, or 'all'")
    ap.add_argument("--run-commands", action="store_true",
                    help="required with --replay: allow running the commands recorded in the receipt (arbitrary code)")
    ap.add_argument("--gate", help="replay only gates whose command contains this text")
    ap.add_argument("--allowed-signers")
    ap.add_argument("--identity")
    a = ap.parse_args(argv)
    try:
        with open(a.receipt, encoding="utf-8") as f:
            rc = json.load(f)
    except Exception as ex:
        print("cannot read receipt: %s" % ex)
        return 2
    why = malformed(rc)
    if why:
        print("cannot use receipt: %s" % why)
        return 2
    bad = check_chain(rc)
    if a.repo:
        for rev in (rc["base"], rc.get("head") or rc["base"]):   # never let a receipt field be read as a git option
            if not (isinstance(rev, str) and re.fullmatch(r"[0-9a-fA-F]{7,64}", rev)):
                print("cannot use receipt: base/head is not a commit hash")
                return 2
        try:   # the chain must cover every commit of base..head: a truncated chain is not the run
            listed = git(a.repo, "rev-list", "--reverse", "%s..%s" % (rc["base"], rc.get("head") or rc["base"])).split()
            if listed != [e["commit"] for e in rc["entries"]]:
                bad.append("entries do not match the commits of base..head (%d in the repository, %d in the receipt)"
                           % (len(listed), len(rc["entries"])))
        except RuntimeError as ex:
            bad.append("cannot list base..head: %s" % ex)
        for e in rc["entries"]:
            try:
                t = git(a.repo, "rev-parse", e["commit"] + "^{tree}")
            except RuntimeError:
                bad.append("commit %s not in the repository" % str(e["commit"])[:10])
                continue
            if t != e.get("tree"):
                bad.append("commit %s: tree differs from the receipt" % e["commit"][:10])
    sig = a.receipt + ".sig"
    if os.path.exists(sig):
        if a.allowed_signers and a.identity and shutil.which("ssh-keygen"):
            r = subprocess.run(["ssh-keygen", "-Y", "verify", "-f", a.allowed_signers, "-I", a.identity,
                                "-n", "autopilot-receipt", "-s", sig], input=(rc.get("head_hash", "") + "\n").encode(),
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            print("signature: %s" % ("valid" if r.returncode == 0 else "INVALID"))
            if r.returncode != 0:
                bad.append("signature invalid")
        else:
            print("signature: present, not checked (pass --allowed-signers and --identity)")
    else:
        print("signature: none (unsigned)")
    for b in bad:
        print("FAIL: " + b)
    if bad:
        print("chain: BROKEN")
        return 1
    print("chain: consistent (%d entries, head %s)" % (len(rc["entries"]), rc.get("head_hash", "")[:12]))
    print("Note: this proves consistency, not truth or authorship (a chain without a signature can be rebuilt by anyone).")
    if a.replay:
        if not a.repo:
            print("--replay needs --repo")
            return 2
        if not a.run_commands:
            print("--replay would run the commands recorded in the receipt, which is arbitrary code from that file.\n"
                  "Nothing was run. Read the commands first; if you trust the receipt, add --run-commands.")
            return 2
        return replay(a.repo, rc, "all" if a.replay == "all" else [w for w in a.replay.split(",") if w], a.gate)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
