"""Tests for skills/good-shark/scripts/gs.py. No network: gh is replaced by fixtures.

Run: python3 -m unittest tests.test_good_shark   (or python tests/test_good_shark.py)
"""

import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "skills" / "good-shark" / "scripts"))
import gs  # noqa: E402

NOW = datetime(2026, 12, 10, 12, 0, tzinfo=timezone.utc)


def at(days_ago=0.0, hours_ago=0.0):
    return gs.iso(NOW - timedelta(days=days_ago, hours=hours_ago))


def user(login, kind="User"):
    return {"login": login, "type": kind}


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = {k: os.environ.get(k) for k in ("GOOD_SHARK_HOME", "GOOD_SHARK_GH", "GOOD_SHARK_USER")}
        os.environ["GOOD_SHARK_HOME"] = self.tmp.name
        os.environ["GOOD_SHARK_GH"] = os.path.join(self.tmp.name, "no-such-gh")  # any real call fails loudly
        os.environ["GOOD_SHARK_USER"] = "me"
        gs._ME = None

    def tearDown(self):
        for k, v in self.env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        gs._ME = None
        self.tmp.cleanup()


class SpeedTests(Base):
    def pr(self, n, created_days, state="closed", merged_days=None, closed_days=None):
        return {"number": n, "created_at": at(created_days), "state": state,
                "merged_at": at(merged_days) if merged_days is not None else None,
                "closed_at": at(closed_days) if closed_days is not None else None}

    def test_fast_project(self):
        prs = [self.pr(i, 20 + i, merged_days=19.5 + i, closed_days=19.5 + i) for i in range(5)]
        s = gs.response_stats(prs, {}, NOW)
        self.assertEqual(s["verdict"], "fast")
        self.assertEqual(s["merged"], 5)
        self.assertAlmostEqual(s["median_hours"], 12.0, places=1)

    def test_hanging_prs_make_it_slow(self):
        prs = [self.pr(i, 40 + i, state="open") for i in range(5)]
        s = gs.response_stats(prs, {}, NOW)
        self.assertEqual(s["verdict"], "slow")
        self.assertEqual(s["hanging_over_14_days"], 5)
        self.assertEqual(s["answered"], 0)

    def test_comment_counts_as_answer(self):
        prs = [self.pr(i, 10, state="open") for i in range(4)]
        responses = {i: [NOW - timedelta(days=9)] for i in range(4)}
        s = gs.response_stats(prs, responses, NOW)
        self.assertEqual(s["answered"], 4)
        self.assertEqual(s["verdict"], "fast")

    def test_too_few_prs(self):
        s = gs.response_stats([self.pr(1, 3, merged_days=2)], {}, NOW)
        self.assertEqual(s["verdict"], "unknown")

    def test_fetch_speed_counts_only_maintainers(self):
        pulls = [
            {"number": 1, "created_at": at(10), "state": "open", "merged_at": None, "closed_at": None,
             "author_association": "CONTRIBUTOR", "user": user("alice")},
            {"number": 2, "created_at": at(9), "state": "open", "merged_at": None, "closed_at": None,
             "author_association": "MEMBER", "user": user("insider")},  # not outside: ignored
            {"number": 3, "created_at": at(8), "state": "open", "merged_at": None, "closed_at": None,
             "author_association": "NONE", "user": user("dependabot[bot]", "Bot")},  # bot: ignored
        ]
        comments = [
            {"issue_url": "https://api.github.com/repos/o/r/issues/1", "created_at": at(9.9),
             "author_association": "CONTRIBUTOR", "user": user("alice")},  # the author: not an answer
            {"issue_url": "https://api.github.com/repos/o/r/issues/1", "created_at": at(9.5),
             "author_association": "OWNER", "user": user("boss")},
        ]

        def pages(path, params=None, **kw):
            if path.endswith("/pulls"):
                return pulls
            if path.endswith("/issues/comments"):
                return comments
            return []

        old = gs.gh_pages, gs.gh_json
        gs.gh_pages, gs.gh_json = pages, (lambda *a, **k: [])
        try:
            s = gs.fetch_speed("o/r")
        finally:
            gs.gh_pages, gs.gh_json = old
        self.assertEqual(s["outside_prs"], 1)
        self.assertEqual(s["answered"], 1)
        self.assertLess(s["prs"][0]["hours"], 13)


class RulesTests(Base):
    def test_ai_ban_found(self):
        f = gs.scan_rules({"CONTRIBUTING.md": "Thanks!\nAI-generated pull requests will be closed without review.\n"})
        self.assertTrue(f["ai_ban"])
        self.assertIn("CONTRIBUTING.md:2", f["ai_ban"][0])

    def test_benign_ai_mentions(self):
        text = ("This library classifies images with AI models.\nPlease maintain the email format.\n"
                "Tests are run by hand before a release.\n")
        f = gs.scan_rules({"README.md": text})
        self.assertFalse(f["ai_ban"])
        self.assertFalse(f["write_yourself"])

    def test_disclosure(self):
        f = gs.scan_rules({"CONTRIBUTING.md": "If you used an LLM, please mention that in the PR description.\n"})
        self.assertTrue(f["ai_disclosure"])
        self.assertFalse(f["ai_ban"])

    def test_write_yourself(self):
        f = gs.scan_rules({".github/pull_request_template.md": "The description must be written by a human.\n"})
        self.assertTrue(f["write_yourself"])

    def test_cla_and_dco(self):
        f = gs.scan_rules({
            ".github/workflows/cla.yml": "uses: contributor-assistant/github-action@v2\n",
            "CONTRIBUTING.md": "All commits need a Signed-off-by line (DCO).\n",
        })
        self.assertTrue(f["cla"])
        self.assertTrue(f["dco"])

    def test_cla_word_is_case_sensitive(self):
        f = gs.scan_rules({"README.md": "Run the cla command-line tool.\n"})
        self.assertFalse(f["cla"])

    def test_agents_file_is_not_a_ban(self):
        f = gs.scan_rules({"AGENTS.md": "AI agents must not commit secrets.\nAI agents must not push to main.\n"})
        self.assertTrue(f["agent_instructions"])
        self.assertFalse(f["ai_ban"])

    def test_rule_file_pattern(self):
        for p in ("CONTRIBUTING.md", ".github/CONTRIBUTING.md", "docs/contributing/index.md",
                  ".github/PULL_REQUEST_TEMPLATE.md", "AI_POLICY.md", "AGENTS.md", "CLA.md"):
            self.assertTrue(gs.RULE_FILE.search(p), p)
        for p in ("src/contrib.py", "docs/claims.md"):
            self.assertFalse(gs.RULE_FILE.search(p), p)


class VerdictTests(Base):
    def info(self, **kw):
        base = {"owner": "someone", "archived": False, "license": "MIT", "last_commit": at(3), "pushed_at": at(3),
                "active_committers_90d": 2, "stars": 300}
        base.update(kw)
        return base

    def rules(self, **flags):
        f = {k: [] for k in ("ai_ban", "ai_disclosure", "write_yourself", "cla", "dco", "agent_instructions")}
        f.update(flags)
        return {"files_read": [], "flags": f}

    def test_go(self):
        v = gs.verdict(self.info(), {"verdict": "fast", "median_hours": 10, "hanging_over_14_days": 0}, self.rules(),
                       "me", NOW)
        self.assertEqual(v["verdict"], "GO")

    def test_own_repo_is_skipped(self):
        self.assertEqual(gs.verdict(self.info(owner="Me"), None, None, "me", NOW)["verdict"], "SKIP")

    def test_dead_unlicensed_archived(self):
        for kw in ({"last_commit": at(60), "pushed_at": at(60)}, {"license": None}, {"license": "NOASSERTION"},
                   {"archived": True}):
            self.assertEqual(gs.verdict(self.info(**kw), None, None, "me", NOW)["verdict"], "SKIP", kw)

    def test_slow_means_answers_only(self):
        v = gs.verdict(self.info(), {"verdict": "slow", "median_hours": 300, "hanging_over_14_days": 9},
                       self.rules(), "me", NOW)
        self.assertEqual(v["verdict"], "ANSWERS")

    def test_rule_flags(self):
        self.assertEqual(gs.verdict(self.info(), None, self.rules(ai_ban=["x"]), "me", NOW)["verdict"], "SKIP")
        self.assertEqual(gs.verdict(self.info(), None, self.rules(cla=["x"]), "me", NOW)["verdict"], "SKIP")
        v = gs.verdict(self.info(), None, self.rules(dco=["x"], agent_instructions=["x"]), "me", NOW)
        self.assertEqual(v["verdict"], "GO")
        self.assertTrue(any("DCO" in n for n in v["notes"]))
        self.assertTrue(any("AGENTS.md" in n for n in v["notes"]))

    def test_score_prefers_small_active(self):
        small = gs.score_repo(150, 2, 2, True)
        crowded = gs.score_repo(150, 2, 25, True)
        stale = gs.score_repo(150, 40, 2, True)
        self.assertGreater(small, crowded)
        self.assertGreater(crowded, stale)

    def test_list_repos_skipped(self):
        self.assertTrue(gs.is_list_repo({"name": "awesome-python"}))
        self.assertTrue(gs.is_list_repo({"name": "tools", "topics": ["awesome-list"]}))
        self.assertFalse(gs.is_list_repo({"name": "topydo", "topics": ["todo"]}))


class RecentHelpTests(Base):
    def issue(self, n, days, labels=(), assignees=(), repo="o/r", pr=False):
        it = {"number": n, "title": f"issue {n}", "created_at": at(days), "updated_at": at(days), "comments": 0,
              "html_url": f"https://github.com/{repo}/issues/{n}", "labels": [{"name": l} for l in labels],
              "assignees": [{"login": a} for a in assignees],
              "repository_url": f"https://api.github.com/repos/{repo}"}
        if pr:
            it["pull_request"] = {}
        return it

    def test_issue_rows_keep_recent_only(self):
        items = [self.issue(1, 3, ["bug"]), self.issue(2, 150, ["bug"]), self.issue(3, 5, ["good first issue"]),
                 self.issue(4, 2, assignees=["bob"]), self.issue(5, 1, pr=True), self.issue(6, 10, ["wontfix"]),
                 self.issue(7, 20)]
        rows, too_old, newcomers = gs.issue_rows(items, NOW, 30)
        self.assertEqual([r["number"] for r in rows], [1, 7])  # bug first, then the unlabelled one
        self.assertEqual(too_old, 1)
        self.assertEqual(newcomers, 1)
        rows, too_old, _ = gs.issue_rows(items, NOW, 0)  # 0 = any age
        self.assertEqual(too_old, 0)
        self.assertIn(2, [r["number"] for r in rows])

    def test_group_help_issues(self):
        items = [self.issue(1, 3, repo="a/x"), self.issue(2, 10, repo="a/x"), self.issue(3, 1, repo="me/mine"),
                 self.issue(4, 2, repo="b/y", assignees=["z"])]
        g = gs.group_help_issues(items, "me", NOW)
        self.assertEqual(set(g), {"a/x"})
        self.assertEqual(g["a/x"]["recent_help"], 2)
        self.assertAlmostEqual(g["a/x"]["newest_days"], 3, places=3)

    def test_recent_requests_rank_first(self):
        asked = gs.score_repo(300, 5, 2, True, recent_help=2)
        quiet = gs.score_repo(300, 5, 2, True, recent_help=0)
        self.assertGreater(asked, quiet)
        self.assertEqual(gs.score_repo(300, 5, 2, None), gs.score_repo(300, 5, 2, True) - 1)  # unknown license: neutral

    def test_parse_range(self):
        self.assertEqual(gs.parse_range("20..2000"), (20, 2000))
        self.assertEqual(gs.parse_range("*..500"), (None, 500))
        self.assertEqual(gs.parse_range("nonsense"), (None, None))


class DupesTests(Base):
    def test_claims(self):
        comments = [
            {"user": user("bob"), "body": "I'd like to work on this!", "created_at": at(5), "html_url": "u1"},
            {"user": user("carol"), "body": "Can I take this one?", "created_at": at(200), "html_url": "u2"},
            {"user": user("dave"), "body": "Same problem here, thanks.", "created_at": at(1), "html_url": "u3"},
            {"user": user("me"), "body": "I'll fix it", "created_at": at(1), "html_url": "u4"},
        ]
        claims = gs.detect_claims(comments, "me", NOW)
        self.assertEqual([c["by"] for c in claims], ["bob", "carol"])
        self.assertTrue(claims[0]["recent"])
        self.assertFalse(claims[1]["recent"])

    def test_linked_prs(self):
        timeline = [{"event": "cross-referenced", "source": {"issue": {
            "html_url": "https://github.com/o/r/pull/50", "state": "open", "user": user("eve"),
            "pull_request": {"merged_at": None}}}},
            {"event": "cross-referenced", "source": {"issue": {"html_url": "https://github.com/o/r/issues/9",
                                                               "state": "open", "user": user("x")}}}]
        pulls = [{"html_url": "https://github.com/o/r/pull/51", "title": "Fix", "body": "Fixes #12",
                  "user": user("me")},
                 {"html_url": "https://github.com/o/r/pull/52", "title": "Other", "body": "Fixes #123",
                  "user": user("zed")}]
        prs = gs.linked_prs(12, timeline, pulls, "me")
        urls = sorted(p["url"] for p in prs)
        self.assertEqual(urls, ["https://github.com/o/r/pull/50", "https://github.com/o/r/pull/51"])
        self.assertTrue([p for p in prs if p["url"].endswith("/51")][0]["ours"])

    def test_verdicts(self):
        free = {"state": "open", "assignees": []}
        self.assertEqual(gs.dupes_verdict(free, [], [], "me")["status"], "FREE")
        self.assertEqual(gs.dupes_verdict({"state": "closed"}, [], [], "me")["status"], "CLOSED")
        taken = [{"url": "u", "state": "open", "by": "eve", "merged": False, "ours": False}]
        self.assertEqual(gs.dupes_verdict(free, taken, [], "me")["status"], "TAKEN")
        self.assertEqual(gs.dupes_verdict({"state": "open", "assignees": [{"login": "bob"}]}, [], [], "me")["status"],
                         "ASSIGNED")
        recent = [{"by": "bob", "at": at(3), "url": "u", "recent": True}]
        self.assertEqual(gs.dupes_verdict(free, [], recent, "me")["status"], "CLAIMED")
        old = [{"by": "bob", "at": at(300), "url": "u", "recent": False}]
        self.assertEqual(gs.dupes_verdict(free, [], old, "me")["status"], "OLD_CLAIM")


class FollowupTests(Base):
    def test_priorities(self):
        base = {"conflicts": False, "ci": "passing", "review": "none", "new_from": [], "last_ours": at(2)}
        self.assertIn("waiting", gs.decide_followup(base, NOW, False)[0])
        self.assertIn("conflicts", gs.decide_followup({**base, "conflicts": True}, NOW, False)[0])
        self.assertIn("CI fails", gs.decide_followup({**base, "ci": "failing"}, NOW, False)[0])
        self.assertIn("reply to bob", gs.decide_followup({**base, "new_from": ["bob"]}, NOW, False)[0])
        self.assertIn("approved", gs.decide_followup({**base, "review": "approved"}, NOW, False)[0])
        self.assertIn("one short", gs.decide_followup({**base, "last_ours": at(20)}, NOW, False)[0])
        self.assertIn("nothing to do", gs.decide_followup({**base, "last_ours": at(20)}, NOW, True)[0])
        self.assertIn("no more pings", gs.decide_followup({**base, "last_ours": at(60)}, NOW, False)[0])

    def test_ci_and_reviews(self):
        self.assertEqual(gs.ci_state({"check_runs": [{"status": "completed", "conclusion": "failure"}]}, None),
                         "failing")
        self.assertEqual(gs.ci_state({"check_runs": [{"status": "in_progress", "conclusion": None}]}, None),
                         "running")
        self.assertEqual(gs.ci_state({"check_runs": [{"status": "completed", "conclusion": "success"}]}, None),
                         "passing")
        self.assertEqual(gs.ci_state({"check_runs": []}, {"state": "pending", "total_count": 0}), "none")
        reviews = [{"user": user("boss"), "state": "CHANGES_REQUESTED"}, {"user": user("boss"), "state": "APPROVED"}]
        self.assertEqual(gs.review_state(reviews, "me"), "approved")
        self.assertEqual(gs.review_state(reviews[:1], "me"), "changes_requested")


class LimitsAndLogTests(Base):
    def test_limits(self):
        st = gs.default_state()
        self.assertTrue(gs.check_limits(st, "pr", NOW)["ok"])
        gs.record_action(st, "pr", NOW)
        r = gs.check_limits(st, "comment", NOW + timedelta(minutes=5))
        self.assertFalse(r["ok"])
        self.assertEqual(r["wait_minutes"], 15)
        r = gs.check_limits(st, "pr", NOW + timedelta(minutes=30))
        self.assertEqual(r["wait_minutes"], 30)
        self.assertTrue(gs.check_limits(st, "comment", NOW + timedelta(minutes=25))["ok"])
        gs.record_action(st, "pr", NOW + timedelta(minutes=70))
        r = gs.check_limits(st, "pr", NOW + timedelta(hours=5))
        self.assertFalse(r["ok"])
        self.assertIsNone(r["wait_minutes"])
        self.assertIn("daily limit", r["reasons"][0])

    def test_open_pr_per_repo_and_ping_once(self):
        st = gs.default_state()
        r = gs.check_limits(st, "pr", NOW, {"o/r": 1}, "O/R")
        self.assertFalse(r["ok"])
        r = gs.check_limits(st, "ping", NOW, None, None, {"https://x/1"}, "https://x/1")
        self.assertFalse(r["ok"])

    def test_paused(self):
        st = gs.default_state()
        st["paused"] = True
        self.assertFalse(gs.check_limits(st, "answer", NOW)["ok"])

    def test_counters_keep_two_weeks(self):
        st = gs.default_state()
        for d in range(20):
            gs.record_action(st, "comment", NOW - timedelta(days=20 - d))
        self.assertLessEqual(len(st["days"]), 14)

    def test_log_roundtrip(self):
        gs.add_log_row("pr", "o/r", "https://github.com/o/r/pull/1", "open", "15", "fix | test", NOW)
        rows = gs.read_log_rows()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["note"], "fix / test")
        self.assertTrue(gs.update_log_status("https://github.com/o/r/pull/1", "merged", "thanks from boss"))
        row = gs.read_log_rows()[0]
        self.assertEqual(row["status"], "merged")
        self.assertIn("thanks from boss", row["note"])
        self.assertFalse(gs.update_log_status("https://nowhere", "merged"))

    def test_tiers(self):
        self.assertEqual(gs.tier(0, gs.PULL_SHARK), {"count": 0, "level": 0, "next": 2, "to_next": 2})
        self.assertEqual(gs.tier(16, gs.PULL_SHARK)["level"], 2)
        self.assertIsNone(gs.tier(5000, gs.PULL_SHARK)["next"])

    def test_repo_arg(self):
        self.assertEqual(gs.check_repo_arg("https://github.com/topydo/topydo.git"), "topydo/topydo")
        self.assertEqual(gs.check_repo_arg("o/r/"), "o/r")
        with self.assertRaises(SystemExit):
            gs.check_repo_arg("not a repo")


class CliTests(Base):
    def run_cli(self, *argv):
        buf = io.StringIO()
        with redirect_stdout(buf), redirect_stderr(io.StringIO()):
            code = gs.main(list(argv))
        return code, buf.getvalue()

    def test_set_log_limits(self):
        code, out = self.run_cli("set", "mode", "auto")
        self.assertEqual(code, 0)
        self.assertIn("mode: auto", out)
        code, _ = self.run_cli("limits", "--kind", "comment")
        self.assertEqual(code, 0)
        code, _ = self.run_cli("log", "--kind", "comment", "--repo", "o/r", "--url", "https://github.com/o/r/issues/2")
        self.assertEqual(code, 0)
        code, out = self.run_cli("limits", "--kind", "comment")
        self.assertEqual(code, gs.NOT_NOW)
        self.assertIn("human pace", out)

    def test_pr_limits_without_gh_fall_back_to_log(self):
        # gh is missing in tests: the open-PR count comes from LOG.md instead
        gs.add_log_row("pr", "o/r", "https://github.com/o/r/pull/3", "open", "", "", NOW - timedelta(days=2))
        code, out = self.run_cli("limits", "--kind", "pr", "--repo", "o/r")
        self.assertEqual(code, gs.NOT_NOW)
        self.assertIn("open PR", out)

    def test_missing_gh_is_a_clear_error(self):
        os.environ.pop("GOOD_SHARK_USER")
        gs._ME = None
        code, _ = self.run_cli("progress")
        self.assertEqual(code, 2)


if __name__ == "__main__":
    unittest.main()
