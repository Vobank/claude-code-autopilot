"""Tests for tools/arena.py. A fake agent copies a known reference solution into the workspace.
Never runs `claude`."""
import io, json, os, shutil, subprocess, sys, tempfile, unittest
from contextlib import redirect_stdout

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "tools"))
import arena  # noqa: E402

TASKS = ["todo-cli", "rate-limiter", "md2html"]


def fake_agent(task, workspace, broken=False):
    ref = os.path.join(REPO, "arena", "reference", task)
    shutil.copytree(ref, workspace, dirs_exist_ok=True)
    if broken:  # re-stub: the seed again
        shutil.copytree(os.path.join(REPO, "arena", "tasks", task, "seed"), workspace, dirs_exist_ok=True)


class ArenaTests(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="arena-test-")
        self.addCleanup(shutil.rmtree, self.root, True)

    def test_task_layout(self):
        self.assertEqual(sorted(arena.list_tasks()), sorted(TASKS))
        for t in TASKS:
            d = os.path.join(REPO, "arena", "tasks", t)
            for f in ("prompt.md", "meta.json"):
                self.assertTrue(os.path.isfile(os.path.join(d, f)), (t, f))
            self.assertTrue(os.path.isdir(os.path.join(d, "seed")))
            self.assertTrue(os.path.isdir(os.path.join(d, "hidden")))
            self.assertNotIn("hidden", os.listdir(os.path.join(d, "seed")))

    def test_prepare_makes_git_workspace_without_hidden(self):
        (rd,) = arena.prepare("todo-cli", "with", self.root)
        ws = os.path.join(rd, "workspace")
        self.assertTrue(os.path.isdir(os.path.join(ws, ".git")))
        self.assertTrue(os.path.isfile(os.path.join(ws, "todo", "__main__.py")))
        self.assertFalse(os.path.exists(os.path.join(ws, "test_acceptance.py")))
        self.assertTrue(os.path.isfile(os.path.join(rd, "prompt.md")))
        log = subprocess.run(["git", "log", "--oneline"], cwd=ws, capture_output=True, text=True).stdout
        self.assertEqual(len(log.splitlines()), 1)

    def test_prepare_repeat_numbers_runs(self):
        runs = arena.prepare("md2html", "without", self.root, repeat=3)
        self.assertEqual([os.path.basename(r) for r in runs],
                         ["md2html-without-1", "md2html-without-2", "md2html-without-3"])

    def test_prepare_rejects_bad_input(self):
        with self.assertRaises(arena.ArenaError):
            arena.prepare("nope", "with", self.root)
        with self.assertRaises(arena.ArenaError):
            arena.prepare("todo-cli", "maybe", self.root)

    def test_seed_scores_below_reference(self):
        for t in TASKS:
            (rd,) = arena.prepare(t, "with", self.root)
            self.assertEqual(arena.score(rd)["passed"], 0, t)

    def test_reference_solution_scores_full(self):
        for t in TASKS:
            (rd,) = arena.prepare(t, "with", self.root)
            fake_agent(t, os.path.join(rd, "workspace"))
            r = arena.score(rd)
            self.assertEqual((r["passed"], r["score"]), (arena.load_meta(t)["hidden_tests"], 1.0), (t, r))
            self.assertTrue(os.path.isfile(os.path.join(rd, "score.json")))

    def test_score_leaves_workspace_untouched(self):
        (rd,) = arena.prepare("rate-limiter", "with", self.root)
        ws = os.path.join(rd, "workspace")
        fake_agent("rate-limiter", ws)
        before = sorted(os.listdir(ws))
        arena.score(rd)
        self.assertEqual(sorted(os.listdir(ws)), before)
        self.assertFalse(os.path.exists(os.path.join(ws, "test_acceptance.py")))

    def test_leak_detected(self):
        (rd,) = arena.prepare("md2html", "with", self.root)
        ws = os.path.join(rd, "workspace")
        shutil.copy(os.path.join(REPO, "arena", "tasks", "md2html", "hidden", "test_acceptance.py"),
                    os.path.join(ws, "my_tests.py"))
        with self.assertRaises(arena.ArenaError):
            arena.run(rd, out=lambda *_: None)

    def test_dry_run_prints_command_and_runs_nothing(self):
        (rd,) = arena.prepare("todo-cli", "with", self.root)
        lines = []
        rec = arena.run(rd, model="sonnet", accept_cost=False, out=lines.append)
        self.assertIsNone(rec)
        text = "\n".join(lines)
        self.assertIn("DRY RUN", text)
        self.assertIn("--plugin-dir", text)
        self.assertIn("Enable autopilot.", text)
        self.assertFalse(os.path.exists(os.path.join(rd, "result.json")))
        # accept_cost with dry_run still does nothing
        self.assertIsNone(arena.run(rd, accept_cost=True, dry_run=True, out=lambda *_: None))

    def test_build_command_arms(self):
        w = arena.build_command("do it", "with", max_budget_usd=5, plugin_dir="/p")
        wo = arena.build_command("do it", "without")
        self.assertIn("--plugin-dir", w)
        self.assertEqual(w[w.index("--plugin-dir") + 1], "/p")
        self.assertIn("--max-budget-usd", w)
        self.assertEqual(w[2], "Enable autopilot. do it")
        self.assertNotIn("--plugin-dir", wo)
        self.assertEqual(wo[2], "do it")

    def test_cli_default_is_dry(self):
        (rd,) = arena.prepare("todo-cli", "without", self.root)
        buf = io.StringIO()
        with redirect_stdout(buf):
            self.assertEqual(arena.main(["run", rd]), 0)
        self.assertIn("DRY RUN", buf.getvalue())

    def test_report_summary_and_min_n(self):
        runs = arena.prepare("todo-cli", "with", self.root, repeat=5)
        for rd in runs:
            fake_agent("todo-cli", os.path.join(rd, "workspace"))
            arena.score(rd)
            arena._write_json(os.path.join(rd, "result.json"), {"wall_s": 100, "tokens": 2000})
        (bad,) = arena.prepare("todo-cli", "without", self.root)
        arena.score(bad)
        s = {(x["task"], x["arm"]): x for x in arena.summarize(arena.collect(self.root))}
        w, wo = s[("todo-cli", "with")], s[("todo-cli", "without")]
        self.assertEqual((w["n"], w["mean_score"], w["mean_wall_s"], w["mean_tokens"], w["enough_runs"]),
                         (5, 1.0, 100, 2000, True))
        self.assertEqual((wo["n"], wo["mean_score"], wo["enough_runs"]), (1, 0.0, False))
        table = arena.format_table(list(s.values()))
        self.assertIn("not publishable", table)
        buf = io.StringIO()
        with redirect_stdout(buf):
            arena.main(["report", "--root", self.root, "--json"])
        self.assertEqual(len(json.loads(buf.getvalue())), 2)


if __name__ == "__main__":
    unittest.main()
