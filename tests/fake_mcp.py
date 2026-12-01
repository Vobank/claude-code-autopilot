"""A tiny fake MCP server over stdio (newline-delimited JSON-RPC) for tests/try.sh.
usage: fake_mcp.py <fresh|arms> <mode>
modes: ok, slow (never answers tools/call), crash (exits at once), badjson, cooling (one backend failed), netdown,
       nodoctor (arms without doctor: world_status), emptystatus (no doctor, empty world_status), armsfail (doctor reports a FAIL), logs (calls arms tools it must never get)
Every tools/call name is appended to $FAKE_MCP_LOG, so a test can assert which tools were (not) called."""
import json
import os
import sys
import time

kind, mode = sys.argv[1], sys.argv[2]
log = os.environ.get("FAKE_MCP_LOG")


def out(o):
    sys.stdout.write(json.dumps(o) + "\n")
    sys.stdout.flush()


if mode == "crash":
    sys.stderr.write("fake: boom\n")
    sys.exit(3)
if mode == "badjson":
    sys.stdout.write("this is not json\n")
    sys.stdout.flush()
    time.sleep(5)
    sys.exit(0)

TOOLS = {"fresh": ["web_search", "web_read"],
         "arms": ["screenshot", "click", "type_text", "world_start", "world_status", "world_stop"] + ([] if mode in ("nodoctor", "emptystatus") else ["doctor"])}
DOCTOR = ("[ OK ] Python: 3.13\n[ OK ] Windows Sandbox: enabled (C:/x)\n[WARN] Docker (Linux world): docker not found\n"
          "         fix: install Docker\n[ OK ] World running: no sandbox is running\nAll required checks passed.")
for line in sys.stdin:
    m = json.loads(line)
    i, meth = m.get("id"), m.get("method")
    if meth == "initialize":
        out({"jsonrpc": "2.0", "id": i, "result": {"protocolVersion": "2025-06-18", "capabilities": {"tools": {}}, "serverInfo": {"name": "fake", "version": "0"}}})
    elif meth == "tools/list":
        out({"jsonrpc": "2.0", "id": i, "result": {"tools": [{"name": n, "inputSchema": {"type": "object"}} for n in TOOLS[kind]]}})
    elif meth == "tools/call":
        name = m["params"]["name"]
        if log:
            with open(log, "a") as f:
                f.write(name + " " + json.dumps(m["params"].get("arguments", {}), sort_keys=True) + "\n")
        if mode == "slow":
            time.sleep(60)
        if name == "web_search":
            if mode == "netdown":
                txt = 'Search: "x"\nBackends: none\nFailed: bing (timed out); ddg (resolve error)\n\nNo results: every backend failed (network issue or blocking).'
            else:
                txt = 'Search: "x" - kind=web\nBackends: bing 3' + ("\nFailed: ddg (cooling down)" if mode == "cooling" else ", ddg 3") + "\n\n1. A\n   a.example\n2. B\n   b.example\n3. C\n   c.example"
            out({"jsonrpc": "2.0", "id": i, "result": {"content": [{"type": "text", "text": txt}]}})
        elif name == "doctor":
            txt = DOCTOR if mode != "armsfail" else "[FAIL] Windows Sandbox: not enabled\n         fix: enable the Windows Sandbox feature and restart\n1 problem(s) to fix."
            out({"jsonrpc": "2.0", "id": i, "result": {"content": [{"type": "text", "text": txt}]}})
        elif name == "world_status":
            out({"jsonrpc": "2.0", "id": i, "result": {"content": [{"type": "text", "text": "" if mode == "emptystatus" else json.dumps({"state": "stopped"})}]}})
        elif name == "screenshot":
            out({"jsonrpc": "2.0", "id": i, "result": {"content": [{"type": "image", "mimeType": "image/png", "data": "QUJD" * 100}]}})
        else:
            out({"jsonrpc": "2.0", "id": i, "result": {"isError": True, "content": [{"type": "text", "text": "unexpected tool"}]}})
    elif i is not None:
        out({"jsonrpc": "2.0", "id": i, "result": {}})
