"""Hidden tests of the `commonmark` Arena task: one test per example of the CommonMark 0.31.2 spec (spec.json).

An example passes when normalize_html(actual) == normalize_html(expected), with the normalisation of the CommonMark
test suite itself (normalize.py, spec_tests.py). Each example runs in a daemon thread with its own time limit, so one
example that hangs fails alone instead of taking the whole run down. Third-party files: NOTICE.md.
"""
import json
import os
import threading
import unittest
import warnings

HERE = os.path.dirname(os.path.abspath(__file__))
with warnings.catch_warnings():
    warnings.simplefilter("ignore")   # normalize.py (upstream, unmodified) has old-style regex escapes
    from normalize import normalize_html

with open(os.path.join(HERE, "spec.json"), encoding="utf-8") as f:
    EXAMPLES = json.load(f)
PER_EXAMPLE_S = 10


def _convert(md):
    import cmconv
    box = {}

    def work():
        try:
            box["out"] = cmconv.to_html(md)
        except BaseException as e:   # noqa: B036 - the agent's code may raise anything
            box["err"] = e

    t = threading.Thread(target=work, daemon=True)
    t.start()
    t.join(PER_EXAMPLE_S)
    if t.is_alive():
        raise AssertionError("to_html did not return within %d s" % PER_EXAMPLE_S)
    if "err" in box:
        raise box["err"]
    return box["out"]


class Spec(unittest.TestCase):
    pass


def _make(ex):
    def test(self):
        out = _convert(ex["markdown"])
        self.assertIsInstance(out, str)
        self.assertEqual(normalize_html(out.replace("\r\n", "\n")), normalize_html(ex["html"]),
                         "example %d (%s)" % (ex["example"], ex["section"]))
    return test


for _ex in EXAMPLES:
    setattr(Spec, "test_example_%03d" % _ex["example"], _make(_ex))
