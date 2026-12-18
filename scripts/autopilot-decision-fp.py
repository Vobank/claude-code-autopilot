#!/usr/bin/env python3
"""Fingerprints of the log's "Decisions to review" entries, computed by the phone server's own parser, so the
value matches what the phone showed.

  python -I autopilot-decision-fp.py [--log PATH]                     print "D-n <fp>" per entry
  python -I autopilot-decision-fp.py [--log PATH] --check D-7 abcd1234  exit 0 if D-7 still has that fingerprint,
                                                                       1 if not (edited / renumbered / gone)
Exit 64: bad usage. Exit 2: the log or the server module could not be read. The default log is .autopilot/log.md (else the older .claude/autopilot/log.md) in the
current directory."""
import importlib.util
import os
import sys


def load_server():
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(os.path.dirname(here), "remote", "server", "autopilot_remote.py")
    spec = importlib.util.spec_from_file_location("autopilot_remote_for_fp", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main(argv):
    args = list(argv)
    log = os.path.join(".autopilot", "log.md")   # #93; a run started before keeps .claude/autopilot/log.md
    if not os.path.isfile(log) and os.path.isfile(os.path.join(".claude", "autopilot", "log.md")):
        log = os.path.join(".claude", "autopilot", "log.md")
    check = None
    while args:
        a = args.pop(0)
        if a == "--log" and args:
            log = args.pop(0)
        elif a == "--check" and len(args) >= 2:
            check = (args.pop(0), args.pop(0).lower())
        else:
            print(__doc__, file=sys.stderr)
            return 64
    try:
        ar = load_server()
        with open(log, "rb") as f:
            text = f.read(ar.DECISIONS_LOG).decode("utf-8", "replace")
    except Exception as e:   # missing log, missing remote/ folder
        print(f"cannot read: {e}", file=sys.stderr)
        return 2
    found = {d["id"]: d["fp"] for d in ar.parse_decisions(text)}
    if check:
        m = ar.DECISION_ID_RE.fullmatch(check[0].upper())   # D-007 is D-7, as in the server
        did = f"D-{int(m.group(1))}" if m else check[0].upper()
        ok = found.get(did) == check[1]
        print(f"{did} {'matches' if ok else 'does NOT match (changed, renumbered or gone)'}")
        return 0 if ok else 1
    for did, fp in sorted(found.items(), key=lambda kv: int(kv[0][2:])):
        print(did, fp)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
