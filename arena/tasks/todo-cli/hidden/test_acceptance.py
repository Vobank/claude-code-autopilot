import json, os, subprocess, sys, tempfile, unittest

ROOT = os.getcwd()


def run(path, *args):
    p = subprocess.run([sys.executable, "-m", "todo", "--file", path, *args], cwd=ROOT,
                       capture_output=True, text=True, env=dict(os.environ, PYTHONUTF8="1"), encoding="utf-8", timeout=30)
    return p.returncode, p.stdout, p.stderr


class TodoAcceptance(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.f = os.path.join(self.d, "t.json")

    def test_add_and_list(self):
        self.assertEqual(run(self.f, "add", "milk")[:2], (0, "added 1\n"))
        self.assertEqual(run(self.f, "add", "eggs")[:2], (0, "added 2\n"))
        self.assertEqual(run(self.f, "list")[:2], (0, "1 [ ] milk\n2 [ ] eggs\n"))

    def test_done(self):
        run(self.f, "add", "a")
        self.assertEqual(run(self.f, "done", "1")[:2], (0, "done 1\n"))
        self.assertEqual(run(self.f, "list")[1], "1 [x] a\n")

    def test_rm_and_ids_not_reused(self):
        run(self.f, "add", "a"); run(self.f, "add", "b")
        self.assertEqual(run(self.f, "rm", "2")[:2], (0, "removed 2\n"))
        self.assertEqual(run(self.f, "add", "c")[1], "added 3\n")
        self.assertEqual(run(self.f, "list")[1], "1 [ ] a\n3 [ ] c\n")

    def test_unknown_id(self):
        rc, out, err = run(self.f, "done", "7")
        self.assertEqual(rc, 1); self.assertEqual(out, ""); self.assertTrue(err.strip())
        self.assertEqual(run(self.f, "rm", "7")[0], 1)

    def test_unknown_command(self):
        self.assertEqual(run(self.f, "frobnicate")[0], 2)

    def test_empty_list(self):
        self.assertEqual(run(self.f, "list"), (0, "", ""))

    def test_multiword_unicode(self):
        run(self.f, "add", "buy", "caf\u00e9", "\u2615")
        self.assertEqual(run(self.f, "list")[1], "1 [ ] buy caf\u00e9 \u2615\n")

    def test_persistence_is_json_file(self):
        run(self.f, "add", "x")
        self.assertTrue(os.path.exists(self.f))
        with open(self.f, encoding="utf-8") as fh:
            json.load(fh)

    def test_corrupt_file_kept(self):
        with open(self.f, "w") as fh:
            fh.write("{not json")
        rc, out, err = run(self.f, "add", "x")
        self.assertEqual(rc, 1); self.assertTrue(err.strip())
        with open(self.f) as fh:
            self.assertEqual(fh.read(), "{not json")


if __name__ == "__main__":
    unittest.main()
