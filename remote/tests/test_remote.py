"""Tests for the autopilot-remote server. Run: python -m unittest discover -s remote/tests"""

import http.client
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "server"))

import autopilot_remote as ar  # noqa: E402

ar.LOG_REQUESTS = False

REPO = HERE.parent.parent
HOOK = REPO / "scripts" / "autopilot-stop.sh"
TOKEN = "t" * 43


class ServerCase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.cfg = self.tmp / "cfg"
        self.cfg.mkdir()
        self.env_backup = os.environ.get("CLAUDE_CONFIG_DIR")
        os.environ["CLAUDE_CONFIG_DIR"] = str(self.cfg)
        self.proj = self.tmp / "my-app"
        self.state = self.proj / ".claude" / "autopilot"
        self.state.mkdir(parents=True)
        (self.state / "log.md").write_text(
            "# Goal\nShip the API\n\n# Readiness\nReadiness: 40% (8 of 20)\n\n# Plan\n- [x] old\n- [ ] [large] Auth slice — ~2 h\n"
            "\n# Done\n- [x] Walking skeleton — tests 12/12\n\n# Waiting for you\n- Publish\n- Buy domain\n",
            encoding="utf-8")
        self.project = ar.Project(self.proj)
        self.httpd = ar.serve([self.project], TOKEN, "127.0.0.1", 0)
        self.port = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        if self.env_backup is None:
            os.environ.pop("CLAUDE_CONFIG_DIR", None)
        else:
            os.environ["CLAUDE_CONFIG_DIR"] = self.env_backup
        shutil.rmtree(self.tmp, ignore_errors=True)

    def turn_on(self, flag="session=abcdef123456\n"):
        (self.state / "on").write_text(flag, encoding="utf-8")

    def req(self, method, path, body=None, token=TOKEN, headers=None, raw=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        h = dict(headers or {})
        if token:
            h["Authorization"] = "Bearer " + token
        data = raw
        if body is not None:
            data = json.dumps(body).encode()
            h.setdefault("Content-Type", "application/json")
        conn.request(method, path, body=data, headers=h)
        res = conn.getresponse()
        payload = res.read()
        conn.close()
        try:
            parsed = json.loads(payload.decode())
        except ValueError:
            parsed = payload
        return res.status, parsed, dict(res.getheaders())


class StaticAndAuth(ServerCase):
    def test_app_shell_is_public_with_security_headers(self):
        status, body, headers = self.req("GET", "/", token=None)
        self.assertEqual(status, 200)
        self.assertIn(b"Autopilot", body)
        self.assertIn("default-src 'self'", headers["Content-Security-Policy"])
        self.assertEqual(headers["X-Content-Type-Options"], "nosniff")
        for path in ("/app.js", "/style.css", "/manifest.webmanifest", "/sw.js", "/icon.svg", "/icon-192.png",
                     "/pair.js", "/vendor/qrcode.min.js"):
            self.assertEqual(self.req("GET", path, token=None)[0], 200, path)

    def test_unknown_paths_and_traversal_are_404(self):
        for path in ("/../server/autopilot_remote.py", "/%2e%2e/server/autopilot_remote.py", "/web/app.js", "/api/nope"):
            self.assertEqual(self.req("GET", path)[0], 404, path)

    def test_api_requires_the_token(self):
        self.assertEqual(self.req("GET", "/api/status", token=None)[0], 401)
        self.assertEqual(self.req("GET", "/api/status", token="x" * 43)[0], 401)
        self.assertEqual(self.req("POST", "/api/stop", {"id": self.project.id}, token=None)[0], 401)
        self.assertEqual(self.req("GET", "/api/status")[0], 200)

    def test_failed_tokens_are_throttled(self):
        for _ in range(ar.AUTH_MAX_FAILURES):
            self.assertEqual(self.req("GET", "/api/status", token="wrong-token-" + "x" * 32)[0], 401)
        self.assertEqual(self.req("GET", "/api/status", token="wrong-token-" + "x" * 32)[0], 429)
        self.assertEqual(self.req("GET", "/api/status")[0], 429)   # even the right token waits out the window

    def test_pairing_page_only_for_a_local_browser(self):
        status, info, _ = self.req("GET", "/pair/info", token=None, headers={"Host": f"127.0.0.1:{self.port}"})
        self.assertEqual(status, 200)
        self.assertTrue(info["url"].endswith("#pair=" + TOKEN))
        self.assertEqual(self.req("GET", "/pair", token=None, headers={"Host": f"localhost:{self.port}"})[0], 200)
        # A reverse proxy also connects from 127.0.0.1: forwarded headers or a foreign Host mean "not local".
        for h in ({"Host": f"127.0.0.1:{self.port}", "X-Forwarded-For": "203.0.113.9"},
                  {"Host": f"127.0.0.1:{self.port}", "Tailscale-User-Login": "someone@example.com"},
                  {"Host": f"127.0.0.1:{self.port}", "Cf-Connecting-Ip": "203.0.113.9"},
                  {"Host": "pc.tailnet.ts.net"}, {"Host": "evil.example:8787"}):
            self.assertEqual(self.req("GET", "/pair/info", token=None, headers=h)[0], 403, h)

    def test_pairing_link_uses_a_public_origin_when_given(self):
        self.assertEqual(ar.origin_for("192.168.1.5", 8787), "http://192.168.1.5:8787")
        self.assertEqual(ar.origin_for("https://pc.tailnet.ts.net/", 8787), "https://pc.tailnet.ts.net")
        self.assertEqual(ar.pairing_url("http://h:1", "abc"), "http://h:1/#pair=abc")


class Status(ServerCase):
    def test_status_reads_the_log_like_the_panel(self):
        self.turn_on("session=abcdef123456\nnonce=secretnonce99\nuntil=1999999999\n")
        status, data, _ = self.req("GET", "/api/status")
        self.assertEqual(status, 200)
        p = data["projects"][0]
        self.assertEqual(p["name"], "my-app")
        self.assertTrue(p["on"])
        self.assertEqual(p["owner"], "abcdef12")            # shortened
        self.assertNotIn("secretnonce99", json.dumps(data))   # the nonce never leaves the computer
        self.assertEqual(p["until"], 1999999999)
        self.assertEqual(p["goal"], "Ship the API")
        self.assertEqual(p["readiness"], "40% (8 of 20)")
        self.assertEqual(p["next"], "[large] Auth slice — ~2 h")
        self.assertEqual(p["last_done"], "Walking skeleton — tests 12/12")
        self.assertEqual(p["waiting"], ["Publish", "Buy domain"])
        self.assertFalse(p["stop_requested"])
        self.assertNotIn(str(self.proj), json.dumps(data))   # no absolute paths sent to the phone

    def test_russian_log_headings(self):
        (self.state / "log.md").write_text("# Цель\nСделать сайт\n# Планка готового продукта\n- [ ] Критерий планки\n"
                                           "# План (самое ценное — сверху)\n- [ ] Форма входа\n# Ждёт тебя\n- Оплата\n"
                                           "Готовность: 10%\n", encoding="utf-8")
        p = self.req("GET", "/api/status")[1]["projects"][0]
        self.assertEqual((p["goal"], p["next"], p["waiting"], p["readiness"]),
                         ("Сделать сайт", "Форма входа", ["Оплата"], "10%"))

    def test_off_and_linked_state(self):
        p = self.req("GET", "/api/status")[1]["projects"][0]
        self.assertFalse(p["on"])

    def test_limits_ignore_expired_or_unknown_windows(self):
        now = int(time.time())
        (self.cfg / "autopilot-usage").write_text(
            f"five_pct=41\nfive_reset={now + 3600}\nweek_pct=72\nweek_reset={now - 5}\nupdated={now}\n")
        limits = self.req("GET", "/api/status")[1]["limits"]
        self.assertEqual((limits["five_pct"], limits["week_pct"]), (41, None))
        self.assertEqual(ar.parse_usage("five_pct=50\n", now)["five_pct"], None)

    def test_log_endpoint(self):
        status, data, _ = self.req("GET", f"/api/log?id={self.project.id}")
        self.assertEqual(status, 200)
        self.assertIn("Ship the API", data["log"])
        self.assertEqual(self.req("GET", "/api/log?id=nope")[0], 404)


class Control(ServerCase):
    def test_message_needs_a_running_autopilot(self):
        status, data, _ = self.req("POST", "/api/message", {"id": self.project.id, "text": "hi"})
        self.assertEqual(status, 409)
        self.assertFalse((self.state / "inbox.md").exists())

    def test_message_is_appended_on_one_line(self):
        self.turn_on()
        status, _, _ = self.req("POST", "/api/message", {"id": self.project.id, "text": "  add dark mode\n\nthen tests\x07 "})
        self.assertEqual(status, 200)
        self.req("POST", "/api/message", {"id": self.project.id, "text": "второе"})
        lines = (self.state / "inbox.md").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(lines), 2)
        self.assertRegex(lines[0], r"^- \d{4}-\d\d-\d\d \d\d:\d\d · add dark mode / then tests$")
        self.assertTrue(lines[1].endswith("· второе"))
        self.assertEqual(self.req("GET", "/api/status")[1]["projects"][0]["inbox_pending"], 2)

    def test_message_limits_and_validation(self):
        self.turn_on()
        pid = self.project.id
        self.assertEqual(self.req("POST", "/api/message", {"id": pid, "text": "x" * (ar.MAX_MESSAGE + 1)})[0], 413)
        self.assertEqual(self.req("POST", "/api/message", {"id": pid, "text": "   \n "})[0], 400)
        self.assertEqual(self.req("POST", "/api/message", {"id": pid, "text": 5})[0], 400)
        self.assertEqual(self.req("POST", "/api/message", {"id": "other", "text": "x"})[0], 404)
        self.assertEqual(self.req("POST", "/api/message", raw=b"{oops", headers={"Content-Type": "application/json"})[0], 400)
        self.assertEqual(self.req("POST", "/api/message", raw=b"{}", headers={"Content-Type": "text/plain"})[0], 415)
        self.assertEqual(self.req("POST", "/api/message", raw=b"x" * (ar.MAX_BODY + 1),
                                  headers={"Content-Type": "application/json"})[0], 413)
        codes = {self.req("POST", "/api/message", {"id": pid, "text": "y" * 1900})[0] for _ in range(12)}
        self.assertIn(429, codes)   # undelivered inbox is capped
        self.assertLessEqual((self.state / "inbox.md").stat().st_size, ar.MAX_INBOX)

    def test_stop_writes_the_stop_file_only_while_running(self):
        self.assertEqual(self.req("POST", "/api/stop", {"id": self.project.id})[0], 409)
        self.assertFalse((self.state / "stop").exists())
        self.turn_on()
        self.assertEqual(self.req("POST", "/api/stop", {"id": self.project.id})[0], 200)
        self.assertEqual((self.state / "stop").read_text(), "stop=1\n")
        self.assertTrue(self.req("GET", "/api/status")[1]["projects"][0]["stop_requested"])

    def test_symlinked_state_dir_is_ignored(self):
        real = self.tmp / "elsewhere"
        real.mkdir()
        (real / "on").write_text("session=x\n")
        shutil.rmtree(self.state)
        try:
            os.symlink(real, self.state, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("symlinks unavailable")
        self.assertFalse(self.req("GET", "/api/status")[1]["projects"][0]["on"])
        self.assertEqual(self.req("POST", "/api/stop", {"id": self.project.id})[0], 409)
        self.assertFalse((real / "stop").exists())


class Settings(unittest.TestCase):
    def test_token_is_created_once_and_kept_private(self):
        with tempfile.TemporaryDirectory() as d:
            old = os.environ.get("CLAUDE_CONFIG_DIR")
            os.environ["CLAUDE_CONFIG_DIR"] = d
            try:
                s = ar.load_settings()
                t1 = ar.ensure_token(s)
                t2 = ar.ensure_token(ar.load_settings())
                self.assertEqual(t1, t2)
                self.assertGreaterEqual(len(t1), 40)
                self.assertNotEqual(ar.ensure_token(ar.load_settings(), rotate=True), t1)
                if os.name == "posix":
                    self.assertEqual(os.stat(ar.settings_path()).st_mode & 0o777, 0o600)
            finally:
                if old is None:
                    os.environ.pop("CLAUDE_CONFIG_DIR", None)
                else:
                    os.environ["CLAUDE_CONFIG_DIR"] = old


@unittest.skipUnless(shutil.which("bash"), "bash not available")
class EndToEnd(ServerCase):
    """Phone -> server -> inbox.md -> Stop hook -> the reason Claude reads."""

    def hook(self, session):
        env = dict(os.environ, HOME=str(self.tmp), CLAUDE_PROJECT_DIR=str(self.proj), CLAUDE_CONFIG_DIR=str(self.cfg))
        env.pop("CLAUDE_PLUGIN_ROOT", None)
        bash = shutil.which("bash")
        if os.name == "nt":   # prefer Git Bash over WSL's bash.exe
            git_bash = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Git" / "bin" / "bash.exe"
            bash = str(git_bash) if git_bash.exists() else bash
        out = subprocess.run([bash, str(HOOK)], input=json.dumps({"session_id": session}), capture_output=True,
                             text=True, env=env, timeout=30)
        return out.stdout

    def test_phone_message_reaches_the_owner_session(self):
        self.turn_on("session=sess-owner\n")
        self.assertEqual(self.req("POST", "/api/message", {"id": self.project.id, "text": 'use "Postgres" please'})[0], 200)
        self.assertEqual(self.hook("someone-else"), "")
        reason = json.loads(self.hook("sess-owner"))["reason"]
        self.assertIn("MESSAGE FROM THE USER via the autopilot phone app", reason)
        self.assertIn('use "Postgres" please', reason)
        self.assertFalse((self.state / "inbox.md").exists())
        self.assertEqual(self.req("GET", "/api/status")[1]["projects"][0]["inbox_pending"], 0)

    def test_phone_stop_switches_autopilot_off(self):
        self.turn_on("session=sess-owner\n")
        self.req("POST", "/api/stop", {"id": self.project.id})
        reason = json.loads(self.hook("sess-owner"))["reason"]
        self.assertIn("pressed Stop", reason)
        self.assertFalse((self.state / "on").exists())
        self.assertFalse((self.state / "stop").exists())
        self.assertFalse(self.req("GET", "/api/status")[1]["projects"][0]["on"])


if __name__ == "__main__":
    unittest.main()
