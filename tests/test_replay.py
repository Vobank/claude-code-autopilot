"""Fixture tests for tools/replay.py: a synthetic flight.jsonl and a throwaway git repository.

Run: python tests/test_replay.py   (also run by tests/run.sh). Standard library only; touches only a temp folder.
"""

from __future__ import annotations

import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import replay  # noqa: E402

HAS_GIT = shutil.which("git") is not None


def git(repo: str, *args: str) -> str:
    env = dict(os.environ, GIT_AUTHOR_NAME="Jane Q Secret", GIT_AUTHOR_EMAIL="jane@example.org",
               GIT_COMMITTER_NAME="Jane Q Secret", GIT_COMMITTER_EMAIL="jane@example.org")
    return subprocess.run(["git", "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", "-c", "core.autocrlf=false", "-C", repo, *args],
                          check=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env).stdout.decode().strip()


def slurp(path: str) -> str:
    with open(path, encoding="utf-8") as f:
        return f.read()


def data_of(page: str) -> dict:
    m = re.search(r'<script type="application/json" id="data">(.*?)</script>', page, re.S)
    assert m, "no data block"
    return json.loads(m.group(1))


class ReplayFixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="replay-test-")
        self.proj = os.path.join(self.tmp, "proj")
        self.state = os.path.join(self.proj, ".claude", "autopilot")
        os.makedirs(self.state)
        self.heads: list[str] = []
        if HAS_GIT:
            git(self.proj, "init", "-q")
            self.commit("a.txt", "one\n", "Initial")
            git(self.proj, "tag", "autopilot-start-20261123-0900")
            self.heads.append(git(self.proj, "rev-parse", "HEAD"))
            self.commit("src/parser.py", "x = 1\n" * 10, "Add the parser")
            self.commit("src/parser.py", "x = 2\n" * 12, f"Fix quoting in {self.proj}/src/parser.py")
            self.heads.append(git(self.proj, "rev-parse", "HEAD"))
            self.commit("README.md", "docs\n" * 5, "Document <script>alert(1)</script> usage")
            self.heads.append(git(self.proj, "rev-parse", "HEAD"))
        else:
            self.heads = ["a" * 40, "b" * 40, "c" * 40]
        self.t0 = 1795400000

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def commit(self, rel: str, text: str, msg: str):
        p = os.path.join(self.proj, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "a", encoding="utf-8", newline="\n") as f:
            f.write(text)
        git(self.proj, "add", rel)
        git(self.proj, "commit", "-q", "-m", msg)

    def line(self, rnd, dt, head, **kw):
        rec = {"v": 1, "t": self.t0 + dt, "round": rnd, "ev": "round", "why": "", "progress": True, "idle": 0,
               "head": head, "ready": 10 * rnd, "item": f"[major] item {rnd}", "five": 5 * rnd, "week": 2 * rnd,
               "lim_age": 30, "dt": 600 if rnd > 1 else None, "run": "autopilot-start-20261123-0900", "wt": False}
        rec.update(kw)
        return json.dumps(rec, ensure_ascii=False)

    def write_flight(self, lines, name="flight.jsonl"):
        with open(os.path.join(self.state, name), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(lines) + "\n")

    def run_replay(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = replay.main([self.proj, *args])
        return code, out.getvalue().strip(), err.getvalue()

    def standard(self):
        h = self.heads
        self.write_flight([
            self.line(1, 0, h[0]),
            self.line(2, 600, h[1], item=f"Parse input at {self.proj}/src and C:\\Users\\someone\\x.txt"),
            "not json at all",
            '{"t":"bad"}',
            self.line(3, 1200, h[1], progress=False, idle=1),
            self.line(4, 1800, h[2], ready=80),
            self.line(5, 2400, "", ev="off", why="limit5", progress=None, five=71),
        ])

    def test_writes_one_self_contained_page(self):
        self.standard()
        code, out, err = self.run_replay()
        self.assertEqual(code, 0, err)
        self.assertEqual(out, os.path.join(self.state, "replay.html"))
        page = slurp(out)
        self.assertTrue(page.startswith("<!doctype html>"))
        # No external assets: no src= / href= / url( / @import, no <link>; the only URL is the SVG namespace string.
        self.assertNotRegex(page, r"\b(src|href)\s*=")
        self.assertNotRegex(page, r"<link\b|@import|url\(")
        self.assertEqual(re.findall(r"https?://[^\s\"']+", page), ["http://www.w3.org/2000/svg"])
        self.assertIn("prefers-color-scheme:dark", page)
        self.assertIn('data-theme="dark"', page)
        d = data_of(page)
        self.assertEqual(len(d["rounds"]), 5, "garbage lines are skipped")
        self.assertEqual([r["round"] for r in d["rounds"]], [1, 2, 3, 4, 5])
        self.assertEqual(d["rounds"][-1]["ev"], "off")
        self.assertEqual(d["rounds"][-1]["why"], "limit5")
        self.assertEqual(d["seconds"], 90)

    @unittest.skipUnless(HAS_GIT, "git not available")
    def test_slices_carry_commits_and_diff_stats(self):
        self.standard()
        code, out, _ = self.run_replay()
        self.assertEqual(code, 0)
        d = data_of(slurp(out))
        with_commits = [s for s in d["slices"] if s["commits"]]
        self.assertEqual(len(with_commits), 2)
        first, second = with_commits
        self.assertEqual([c["subject"][:14] for c in first["commits"]], ["Add the parser", "Fix quoting in"])
        self.assertEqual(first["commits"][0]["add"], 10)
        self.assertEqual(first["commits"][0]["files"][0]["path"], "src/parser.py")
        self.assertEqual(second["commits"][0]["files"][0], {"path": "README.md", "add": 5, "del": 0})
        self.assertEqual(first["item"], "[major] item 1", "a slice names what was being worked on before it")
        # The markup in a commit subject stays data: no raw "<script>" inside the page.
        page = slurp(out)
        self.assertEqual(page.count("<script"), 2)

    @unittest.skipUnless(HAS_GIT, "git not available")
    def test_first_slice_counts_from_the_run_tag(self):
        h = self.heads
        self.write_flight([self.line(1, 0, h[1]), self.line(2, 600, h[2])])
        code, out, _ = self.run_replay()
        d = data_of(slurp(out))
        subjects = [c["subject"] for s in d["slices"] for c in s["commits"]]
        self.assertEqual(len(subjects), 3, subjects)   # 2 before the first stop (from the tag) + 1

    def test_privacy_by_default(self):
        self.standard()
        code, out, _ = self.run_replay()
        page = slurp(out)
        for needle in (self.proj, self.proj.replace("\\", "/"), self.tmp, "C:\\Users\\someone", "someone",
                       "Jane Q Secret", "jane@example.org"):
            self.assertNotIn(needle, page, needle)
        self.assertNotIn(os.path.expanduser("~"), page)
        self.assertIn("&lt;project&gt;", page.replace("\\u003c", "&lt;").replace("\\u003e", "&gt;"))

    @unittest.skipUnless(HAS_GIT, "git not available")
    def test_include_paths_keeps_them(self):
        self.standard()
        code, out, _ = self.run_replay("--include-paths")
        page = slurp(out)
        d = data_of(page)
        self.assertEqual(d["projectPath"], os.path.abspath(self.proj))
        authors = {c.get("author") for s in d["slices"] for c in s["commits"]}
        self.assertEqual(authors, {"Jane Q Secret"})

    def test_latest_run_by_default_all_on_request(self):
        h = self.heads
        self.write_flight([self.line(1, 0, h[0], run=""), self.line(2, 60, h[0], run="")], "flight.1.jsonl")
        self.write_flight([self.line(1, 7200, h[1]), self.line(2, 7800, h[2])])
        _, out, _ = self.run_replay()
        d = data_of(slurp(out))
        self.assertEqual(len(d["rounds"]), 2)
        self.assertEqual(d["runsInFile"], 2)
        _, out, _ = self.run_replay("--all", "--out", os.path.join(self.tmp, "all.html"))
        self.assertEqual(out, os.path.join(self.tmp, "all.html"))
        d = data_of(slurp(out))
        self.assertEqual(len(d["rounds"]), 4, "the rotated file is read too, oldest first")

    def test_no_data_exit_1(self):
        code, out, err = self.run_replay()
        self.assertEqual(code, 1)
        self.assertEqual(out, "")
        self.assertIn("no flight data", err)
        self.assertFalse(os.path.exists(os.path.join(self.state, "replay.html")))

    def test_bad_seconds_exit_2(self):
        self.standard()
        code, _, _ = self.run_replay("--seconds", "1")
        self.assertEqual(code, 2)

    def test_without_git_still_renders(self):
        self.standard()
        code, out, _ = self.run_replay("--git", self.tmp)   # not a repository
        self.assertEqual(code, 0)
        d = data_of(slurp(out))
        self.assertFalse(d["git"])
        self.assertEqual(sum(len(s["commits"]) for s in d["slices"]), 0)

    def test_hostile_values_are_bounded(self):
        self.write_flight([
            self.line(1, 0, "--output=/tmp/x", item="x" * 5000, ready=900, five=-3),
            self.line(2, 60, "zz" * 20, run="-c.core.pager=x"),
        ])
        code, out, _ = self.run_replay()
        self.assertEqual(code, 0)
        d = data_of(slurp(out))
        r1, r2 = d["rounds"]
        self.assertEqual(r1["head"], "", "a non-hex HEAD is never passed to git")
        self.assertEqual(r2["head"], "")
        self.assertLessEqual(len(r1["item"]), replay.MAX_TEXT)
        self.assertIsNone(r1["ready"])
        self.assertIsNone(r1["five"])
        self.assertEqual(r2["run"], "")

    def test_scrubber(self):
        s = replay.Scrubber(True, self.proj, ["alice"])
        self.assertEqual(s("see /home/alice/proj/x.py and src/a.py"), "see <path> and src/a.py")
        self.assertEqual(s("open D:\\work\\a.txt now"), "open <path> now")
        self.assertEqual(s("https://example.com/a/b stays"), "https://example.com/a/b stays")
        self.assertEqual(s("/autopilot:stop and and/or"), "/autopilot:stop and and/or")
        self.assertEqual(s("mail bob@corp.example"), "mail <email>")
        self.assertEqual(s("thanks Alice"), "thanks <user>")
        self.assertEqual(replay.Scrubber(False, self.proj, ["alice"])("/home/alice/x/y"), "/home/alice/x/y")


if __name__ == "__main__":
    unittest.main(verbosity=1)
