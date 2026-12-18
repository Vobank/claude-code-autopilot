import unittest

from slugify import slugify


class Slugify(unittest.TestCase):
    def test_basic(self):
        self.assertEqual(slugify("Hello, World!"), "hello-world")

    def test_accents_dropped(self):
        self.assertEqual(slugify("Crème brûlée à la carte"), "creme-brulee-a-la-carte")

    def test_runs_collapse_and_edges_trimmed(self):
        self.assertEqual(slugify("  --a__b  c--  "), "a-b-c")

    def test_digits_kept(self):
        self.assertEqual(slugify("Top 10 of 2026"), "top-10-of-2026")

    def test_nothing_left(self):
        self.assertEqual(slugify("!!! ***"), "")
        self.assertEqual(slugify(""), "")

    def test_custom_sep(self):
        self.assertEqual(slugify("Hello big World", sep="_"), "hello_big_world")
        self.assertEqual(slugify("a b", sep="--"), "a--b")

    def test_max_len_whole_words(self):
        self.assertEqual(slugify("the quick brown fox", max_len=15), "the-quick-brown")
        self.assertEqual(slugify("the quick brown fox", max_len=14), "the-quick")

    def test_max_len_not_needed(self):
        self.assertEqual(slugify("short one", max_len=50), "short-one")

    def test_max_len_long_first_word(self):
        self.assertEqual(slugify("Supercalifragilistic word", max_len=5), "super")

    def test_compatibility_forms(self):
        self.assertEqual(slugify("ﬁne Ⅻ ½"), "fine-xii-1-2")

    def test_type_error(self):
        with self.assertRaises(TypeError):
            slugify(None)
        with self.assertRaises(TypeError):
            slugify(b"bytes")

    def test_value_errors(self):
        for kw in ({"sep": ""}, {"sep": "x"}, {"sep": "1"}, {"max_len": 0}, {"max_len": -3}, {"max_len": 2.5}):
            with self.assertRaises(ValueError, msg=str(kw)):
                slugify("a b", **kw)
