#!/usr/bin/env python3
"""claude-code-autopilot v2.3.1 - helper of scripts/autopilot-try.sh (the "proof card"). Not meant to be run by hand.

  autopilot-try.py discover            -> "<plugin>\\t<install dir>" lines for fresh-web, arms, autopilot-panel,
                                          autopilot-remote (read-only: `claude plugin list --json`, else installed_plugins.json)
  autopilot-try.py mcp KIND DIR SECS [--host-screenshot]
                                       -> start the plugin's MCP server over stdio and talk to it (KIND fresh-web | arms)
  autopilot-try.py files KIND DIR      -> read-only file check (KIND panel | remote)

Output: "key<TAB>value" lines (status ok|fail, detail, fix, ms, note). Standard library only; run with python -I.
Safety: the arms session only ever calls `doctor` (else `world_status`), plus `screenshot` of the host when the user
passed --host-screenshot; it never calls world_start or any input tool. fresh-web gets one small web_search.
Test hooks (tests/run.sh): AUTOPILOT_TRY_PLUGIN_LIST=<file holding the JSON `claude plugin list --json` prints>.
"""
import ast
import json
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time

PLUGINS = ("fresh-web", "arms", "autopilot-panel", "autopilot-remote")


def clean(s, n=300):
    s = re.sub(r"[\x00-\x1f\x7f]+", " ", str(s)).strip()
    return s if len(s) <= n else s[: n - 1] + "..."


def emit(**kv):
    for k, v in kv.items():
        if v not in (None, ""):
            print("%s\t%s" % (k, clean(v)))


def kill_tree(p):
    """Kill the child and everything it started (taskkill /T /F on Windows, the process group elsewhere)."""
    try:
        if os.name == "nt":
            tk = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "taskkill.exe")
            subprocess.run([tk if os.path.exists(tk) else "taskkill", "/T", "/F", "/PID", str(p.pid)],
                           stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        else:
            import signal
            os.killpg(p.pid, signal.SIGKILL)
    except Exception:
        pass
    try:
        p.kill()
    except Exception:
        pass


def run_limited(cmd, secs, env=None):
    """(returncode, stdout) of a short command; (None, "") on timeout or when it cannot start. Tree-killed on timeout."""
    try:
        p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env,
                             start_new_session=(os.name != "nt"))
    except OSError:
        return None, ""
    try:
        out, _ = p.communicate(timeout=secs)
        return p.returncode, out.decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        kill_tree(p)
        try:
            p.communicate(timeout=5)
        except Exception:
            pass
        return None, ""


# --- discover -----------------------------------------------------------------------------------------------------
def discover():
    entries = None
    fake = os.environ.get("AUTOPILOT_TRY_PLUGIN_LIST")
    if fake:
        try:
            with open(fake, encoding="utf-8") as f:
                entries = json.load(f)
        except (OSError, ValueError):
            entries = None
    else:
        exe = shutil.which("claude")
        if exe:
            rc, out = run_limited([exe, "plugin", "list", "--json"], 25)
            if rc == 0:
                try:
                    entries = json.loads(out)
                except ValueError:
                    entries = None
        if entries is None:   # older CLI: the registry file the CLI itself keeps
            cfg = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
            try:
                with open(os.path.join(cfg, "plugins", "installed_plugins.json"), encoding="utf-8") as f:
                    reg = json.load(f).get("plugins", {})
                entries = [dict(e, id=k) for k, v in reg.items() if isinstance(v, list) for e in v if isinstance(e, dict)]
            except (OSError, ValueError, AttributeError):
                entries = []
    best = {}
    for e in entries if isinstance(entries, list) else []:
        if not isinstance(e, dict):
            continue
        name = str(e.get("id", "")).split("@")[0]
        path = e.get("installPath")
        if name in PLUGINS and isinstance(path, str) and os.path.isdir(path):
            if name not in best or (e.get("enabled") is not False and best[name][1] is False):
                best[name] = (path, e.get("enabled") is not False)
    for name in PLUGINS:
        if name in best:
            print("%s\t%s%s" % (name, clean(best[name][0], 1000), "" if best[name][1] else "\tdisabled"))


# --- MCP over stdio -----------------------------------------------------------------------------------------------
class Fail(Exception):
    def __init__(self, detail, fix=""):
        Exception.__init__(self, detail)
        self.detail, self.fix = detail, fix


class Session:
    def __init__(self, cmd, env, deadline):
        self.deadline = deadline
        self.errf = tempfile.TemporaryFile()
        self.p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.errf, env=env,
                                  cwd=tempfile.gettempdir(), start_new_session=(os.name != "nt"))
        self.q = queue.Queue()
        threading.Thread(target=self._pump, daemon=True).start()
        self.nid = 0

    def _pump(self):
        try:
            for line in iter(self.p.stdout.readline, b""):
                self.q.put(line)
        finally:
            self.q.put(None)

    def stderr_tail(self):
        try:
            self.errf.seek(0)
            t = self.errf.read()[-600:].decode("utf-8", "replace")
            return clean(t.strip().splitlines()[-1] if t.strip() else "", 200)
        except Exception:
            return ""

    def send(self, obj):
        try:
            self.p.stdin.write((json.dumps(obj) + "\n").encode("utf-8"))
            self.p.stdin.flush()
        except (OSError, ValueError):
            pass   # a dead server is reported by the read that follows

    def request(self, method, params, secs, what):
        self.nid += 1
        rid = self.nid
        self.send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
        end = min(time.time() + secs, self.deadline)
        while True:
            left = end - time.time()
            if left <= 0:
                raise Fail("%s: no answer within %d s" % (what, secs), "the server is slow or hung: try again; if it repeats, "
                           "restart Claude Code (a hung server process may still be running: end it in the task manager)")
            try:
                line = self.q.get(timeout=min(left, 0.5))
            except queue.Empty:
                continue
            if line is None:
                try:
                    rc = self.p.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    rc = self.p.poll()
                err = self.stderr_tail()
                fix = "run the server's launcher by hand to see its error"
                if rc == 127 or re.search(r"python.*not found", err, re.I):
                    fix = "install Python 3.9+ from python.org (Windows: turn off the Microsoft Store python alias), then restart"
                raise Fail("%s: the server exited (code %s) before answering%s" % (what, rc, (": " + err) if err else ""), fix)
            try:
                msg = json.loads(line.decode("utf-8"))
            except ValueError:
                raise Fail("%s: the server wrote something that is not JSON on stdout (%s)" % (what, clean(line.decode("utf-8", "replace"), 60)),
                           "the server prints to stdout, which is the protocol channel: reinstall or update the plugin")
            if not isinstance(msg, dict) or msg.get("id") != rid:
                continue   # a notification or a log message
            if "error" in msg:
                e = msg["error"] if isinstance(msg["error"], dict) else {}
                raise Fail("%s: %s" % (what, clean(e.get("message", "error"), 160)), "update the plugin")
            r = msg.get("result")
            return r if isinstance(r, dict) else {}

    def close(self):
        try:
            self.p.stdin.close()
        except Exception:
            pass
        if self.p.poll() is None:
            try:
                self.p.wait(timeout=1.5)
            except Exception:
                pass
        if self.p.poll() is None or os.name == "nt":
            kill_tree(self.p)


def find_launcher(kind, d):
    """(argv, extra env) from the plugin's own .mcp.json (command, args, env; ${CLAUDE_PLUGIN_ROOT} substituted),
    else bin/<name>. On Windows the .cmd launcher next to a bin/<name> shell script is preferred."""
    def sub(v):
        return str(v).replace("${CLAUDE_PLUGIN_ROOT}", d)
    command, args, extra = None, [], {}
    try:
        with open(os.path.join(d, ".mcp.json"), encoding="utf-8") as f:
            servers = json.load(f).get("mcpServers", {})
        srv = servers.get(kind) or (list(servers.values())[0] if len(servers) == 1 else None)
        if isinstance(srv, dict) and isinstance(srv.get("command"), str):
            command = sub(srv["command"])
            args = [sub(x) for x in srv.get("args", []) if isinstance(x, (str, int))]
            extra = {str(k): sub(v) for k, v in (srv.get("env") or {}).items()}
    except (OSError, ValueError, AttributeError):
        pass
    if command is None:   # no .mcp.json: the launcher folder (launcher/ since 04.12; bin/ in older versions)
        exe = {"fresh-web": "fresh-web", "arms": "claude-arms"}[kind]
        command = os.path.join(d, "launcher", exe)
        if not (os.path.isfile(command) or os.path.isfile(command + ".cmd")):
            command = os.path.join(d, "bin", exe)
    sh = shutil.which("sh")
    if os.path.isfile(command):
        if os.name == "nt" and os.path.isfile(command + ".cmd"):
            return [command + ".cmd"] + args, extra
        if (os.name == "nt" or not os.access(command, os.X_OK)) and sh:
            return [sh, command] + args, extra
        return [command] + args, extra
    if os.name == "nt" and os.path.isfile(command + ".cmd"):
        return [command + ".cmd"] + args, extra
    found = shutil.which(command)
    return ([found] + args, extra) if found else (None, {})


def text_of(result):
    return "\n".join(b.get("text", "") for b in result.get("content", []) if isinstance(b, dict) and b.get("type") == "text")


def init(s, secs):
    s.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                             "clientInfo": {"name": "autopilot-try", "version": "2.3.1"}}, secs, "initialize")
    s.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    r = s.request("tools/list", {}, secs, "tools/list")
    names = [t.get("name") for t in r.get("tools", []) if isinstance(t, dict)]
    if not names:
        raise Fail("tools/list: the server offers no tools", "update the plugin")
    return names


def try_fresh_web(s, secs):
    names = init(s, 15)
    if "web_search" not in names:
        raise Fail("the server has no web_search tool", "update fresh-web: claude plugin update fresh-web@vobank")
    t0 = time.time()
    r = s.request("tools/call", {"name": "web_search", "arguments": {"query": "python programming language", "max_results": 3}},
                  secs, "web_search")
    ms = int((time.time() - t0) * 1000)
    txt = text_of(r)
    ok_b = re.search(r"^Backends: (.*?)(?: \(cached\))?$", txt, re.M)
    failed = re.search(r"^Failed: (.*)$", txt, re.M)
    n = len(re.findall(r"^\d+\. ", txt, re.M))
    if r.get("isError") or not ok_b or ok_b.group(1).strip() == "none" or n == 0:
        why = clean(txt.strip().splitlines()[-1] if txt.strip() else "no text", 160)
        if re.search(r"every backend failed|network|resolve|timed out|refused|unreachable", txt, re.I):
            raise Fail("web_search: no backend answered (%s)" % why,
                       "network blocked: allow this machine outbound HTTPS to duckduckgo.com and bing.com (firewall, proxy, VPN), then retry")
        raise Fail("web_search returned no results (%s)" % why, "retry in a minute; if it repeats run /fresh-web:doctor")
    emit(status="ok", ms=ms, detail="web_search answered via %s, %d result(s), %.1f s" % (ok_b.group(1).strip(), n, ms / 1000.0),
         note=("%s failed - ok, %s answered" % (failed.group(1).strip(), ok_b.group(1).strip())) if failed else "")


def try_arms(s, secs, host):
    names = init(s, 15)
    tool = "doctor" if "doctor" in names else "world_status" if "world_status" in names else None
    if not tool:
        raise Fail("the server has neither doctor nor world_status", "update arms: claude plugin update arms@vobank")
    t0 = time.time()
    r = s.request("tools/call", {"name": tool, "arguments": {}}, secs, tool)
    ms = int((time.time() - t0) * 1000)
    txt = text_of(r)
    if r.get("isError"):
        raise Fail("%s: %s" % (tool, clean(txt, 160)),
                   "run the arms doctor: python -m claude_arms doctor (from the plugin folder)" if tool == "doctor"
                   else "update arms: claude plugin update arms@vobank, then restart Claude Code")
    parts, bad = [], []
    if tool == "doctor":
        lines = txt.splitlines()
        for i, ln in enumerate(lines):
            m = re.match(r"\s*\[\s*(OK|WARN|FAIL)\s*\]\s*(.*?):\s*(.*)$", ln)
            if not m:
                continue
            st, name, det = m.groups()
            if re.match(r"(Windows Sandbox|Docker|World running)", name):
                parts.append("%s: %s" % (name.split(" (")[0].lower(), clean(det, 50)))
            if st == "FAIL":
                fix = lines[i + 1].strip() if i + 1 < len(lines) and "fix:" in lines[i + 1] else ""
                bad.append((name, det, fix.replace("fix:", "").strip()))
    else:
        try:
            st = json.loads(txt)
        except ValueError:
            st = None
        if not isinstance(st, dict) or not st:
            raise Fail("world_status gave no usable answer (%s)" % (clean(txt, 80) or "empty"),
                       "update arms: claude plugin update arms@vobank, then restart Claude Code")
        word = st.get("state") or st.get("status")
        if not word:
            word = ", ".join("%s=%s" % (k, v) for k, v in list(st.items())[:3] if isinstance(v, (str, int, bool)))
        parts.append("world: " + clean(word, 80))
        parts.append("no doctor tool in this arms version: update it for sandbox/Docker details")
    if bad:
        name, det, fix = bad[0]
        raise Fail("arms doctor: %s: %s%s" % (name, clean(det, 100), "" if len(bad) == 1 else " (+%d more)" % (len(bad) - 1)),
                   fix or "run the arms doctor tool: python -m claude_arms doctor (from the plugin folder)")
    extra = ""
    if host:
        r2 = s.request("tools/call", {"name": "screenshot", "arguments": {}}, 25, "screenshot")
        imgs = [b for b in r2.get("content", []) if isinstance(b, dict) and b.get("type") == "image"]
        if r2.get("isError") or not imgs:
            raise Fail("host screenshot: %s" % clean(text_of(r2) or "no image", 140),
                       "host control must be allowed on purpose: start with ARMS_ALLOW_HOST=1 and confirm the dialog")
        extra = " - host screenshot ok (%d KB)" % (len(imgs[0].get("data", "")) * 3 // 4096)
    emit(status="ok", ms=ms, detail=("%s answered; %s%s" % (tool, "; ".join(parts) or "no sandbox/world details", extra)))


def mcp(kind, d, secs, host):
    t0 = time.time()
    cmd, extra = find_launcher(kind, d)
    if not cmd:
        emit(status="fail", detail="no launcher found (.mcp.json command or %s/bin)" % d, fix="reinstall: claude plugin install %s@vobank" % kind)
        return
    work = tempfile.mkdtemp(prefix="autopilot-try-")
    env = dict(os.environ)
    env.update(extra)
    if kind == "fresh-web":
        env["FRESH_WEB_CACHE_DIR"] = os.path.join(work, "cache")
    if kind == "arms" and host:
        env["ARMS_ALLOW_HOST"] = "1"
        env["ARMS_TARGET"] = "host"
    s = None
    try:
        s = Session(cmd, env, t0 + secs)
        (try_fresh_web(s, min(secs, 40)) if kind == "fresh-web" else try_arms(s, min(secs, 30), host))
    except Fail as f:
        emit(status="fail", detail=f.detail, fix=f.fix, ms=int((time.time() - t0) * 1000))
    except OSError as e:
        emit(status="fail", detail="cannot start the server: %s" % clean(e, 120), fix="reinstall: claude plugin install %s@vobank" % kind,
             ms=int((time.time() - t0) * 1000))
    finally:
        if s:
            s.close()
        shutil.rmtree(work, ignore_errors=True)


def files(kind, d):
    need = {"panel": ["hooks/hooks.json", "hooks/register.tsx", ".claude-plugin/plugin.json"],
            "remote": ["server/autopilot_remote.py", "launcher/autopilot-remote", ".claude-plugin/plugin.json"]}[kind]
    missing = [f for f in need if not os.path.isfile(os.path.join(d, *f.split("/")))]
    if missing:
        emit(status="fail", detail="missing %s" % ", ".join(missing),
             fix="reinstall: claude plugin install autopilot-%s@vobank" % kind)
        return
    try:
        with open(os.path.join(d, ".claude-plugin", "plugin.json"), encoding="utf-8") as f:
            ver = json.load(f).get("version", "?")
        if kind == "remote":
            with open(os.path.join(d, "server", "autopilot_remote.py"), "rb") as f:
                ast.parse(f.read())
    except (OSError, ValueError, SyntaxError) as e:
        emit(status="fail", detail="a file is unreadable or broken (%s)" % clean(e, 100),
             fix="reinstall: claude plugin install autopilot-%s@vobank" % kind)
        return
    emit(status="ok", detail="v%s, files present%s" % (ver, "; the server need not be running" if kind == "remote" else ""))


def main(a):
    if a[:1] == ["discover"]:
        discover()
    elif len(a) >= 4 and a[0] == "mcp" and a[1] in ("fresh-web", "arms") and a[3].isdigit():
        mcp(a[1], a[2], int(a[3]), "--host-screenshot" in a[4:])
    elif len(a) == 3 and a[0] == "files" and a[1] in ("panel", "remote"):
        files(a[1], a[2])
    else:
        sys.stderr.write("autopilot-try.py: internal helper of autopilot-try.sh\n")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
