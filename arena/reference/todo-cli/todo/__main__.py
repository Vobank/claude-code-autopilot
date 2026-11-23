import json, os, sys


def load(path):
    if not os.path.exists(path):
        return {"next": 1, "items": []}
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main(argv=None):
    a = list(sys.argv[1:] if argv is None else argv)
    if len(a) < 3 or a[0] != "--file":
        print("usage: todo --file PATH add|list|done|rm", file=sys.stderr)
        return 2
    path, cmd, rest = a[1], a[2], a[3:]
    if cmd not in ("add", "list", "done", "rm"):
        print("unknown command: " + cmd, file=sys.stderr)
        return 2
    try:
        db = load(path)
    except (ValueError, OSError) as e:
        print("cannot read %s: %s" % (path, e), file=sys.stderr)
        return 1
    if cmd == "list":
        for it in db["items"]:
            print("%d [%s] %s" % (it["id"], "x" if it["done"] else " ", it["text"]))
        return 0
    if cmd == "add":
        n = db["next"]
        db["items"].append({"id": n, "text": " ".join(rest), "done": False})
        db["next"] = n + 1
        msg = "added %d" % n
    else:
        try:
            n = int(rest[0])
        except (IndexError, ValueError):
            print("bad id", file=sys.stderr)
            return 1
        hit = [i for i in db["items"] if i["id"] == n]
        if not hit:
            print("no such item: %d" % n, file=sys.stderr)
            return 1
        if cmd == "done":
            hit[0]["done"] = True
            msg = "done %d" % n
        else:
            db["items"].remove(hit[0])
            msg = "removed %d" % n
    with open(path, "w", encoding="utf-8") as f:
        json.dump(db, f, ensure_ascii=False)
    print(msg)
    return 0


if __name__ == "__main__":
    sys.exit(main())
