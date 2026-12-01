import unittest

from semver import Version, max_satisfying, satisfies, sort_versions


class Parse(unittest.TestCase):
    def test_fields_and_round_trip(self):
        v = Version.parse("1.20.3-rc.1.x-y+build.007")
        self.assertEqual((v.major, v.minor, v.patch), (1, 20, 3))
        self.assertEqual(v.prerelease, ("rc", 1, "x-y"))
        self.assertEqual(v.build, ("build", "007"))
        self.assertEqual(str(v), "1.20.3-rc.1.x-y+build.007")
        self.assertEqual(str(Version.parse("0.0.0")), "0.0.0")

    def test_invalid(self):
        for s in ("1.2", "1.2.3.4", "01.2.3", "1.02.3", "1.2.03", "v1.2.3", " 1.2.3", "1.2.3 ", "1.2.3-",
                  "1.2.3+", "1.2.3-01", "1.2.3-a..b", "1.2.3-a_b", "1.2.3+a..b", "", "a.b.c", "-1.2.3"):
            with self.assertRaises(ValueError, msg=s):
                Version.parse(s)

    def test_valid_edge(self):
        for s in ("1.2.3-0", "1.2.3-0a", "1.2.3-a.0", "1.2.3+0001", "1.2.3--", "1.2.3-x.7.z.92+exp.sha.5114f85"):
            self.assertEqual(str(Version.parse(s)), s)


class Order(unittest.TestCase):
    def test_spec_chain(self):
        chain = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2",
                 "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0", "10.0.0"]
        vs = [Version.parse(s) for s in chain]
        for a, b in zip(vs, vs[1:]):
            self.assertTrue(a < b, (a, b))
            self.assertTrue(b > a and a <= b and b >= a and a != b)

    def test_numeric_below_alnum_and_ascii(self):
        self.assertLess(Version.parse("1.0.0-9"), Version.parse("1.0.0-a"))
        self.assertLess(Version.parse("1.0.0-B"), Version.parse("1.0.0-a"))
        self.assertLess(Version.parse("1.0.0-2"), Version.parse("1.0.0-10"))

    def test_build_ignored_for_eq_and_hash(self):
        a, b = Version.parse("1.2.3+a"), Version.parse("1.2.3+b")
        self.assertEqual(a, b)
        self.assertEqual(hash(a), hash(b))
        self.assertEqual(len({a, b}), 1)
        self.assertFalse(a < b or b < a)


class Ranges(unittest.TestCase):
    def check(self, rng, yes=(), no=()):
        for v in yes:
            self.assertTrue(satisfies(v, rng), "%s should satisfy %r" % (v, rng))
        for v in no:
            self.assertFalse(satisfies(v, rng), "%s should not satisfy %r" % (v, rng))

    def test_plain_and_or(self):
        self.check("1.2.3", ["1.2.3", "1.2.3+b"], ["1.2.4", "1.2.3-rc"])
        self.check(">=1.2.3 <2.0.0", ["1.2.3", "1.9.9"], ["2.0.0", "1.2.2"])
        self.check("<1.0.0 || >=3.0.0", ["0.9.0", "3.0.0"], ["1.0.0", "2.9.9"])
        self.check("  ", ["0.0.0", "9.9.9"])
        self.check("", ["1.2.3"])

    def test_x_ranges(self):
        self.check("*", ["0.0.0", "99.0.0"], ["1.0.0-beta"])
        self.check("1.x", ["1.0.0", "1.99.99"], ["2.0.0", "0.9.9", "2.0.0-0"])
        self.check("1.2.*", ["1.2.0", "1.2.9"], ["1.3.0"])
        self.check("1", ["1.0.0", "1.5.0"], ["2.0.0"])
        self.check("=1.2", ["1.2.0", "1.2.5"], ["1.3.0"])

    def test_partial_with_operators(self):
        self.check(">1.2", ["1.3.0"], ["1.2.9"])
        self.check(">1", ["2.0.0"], ["1.9.9"])
        self.check(">=1.2", ["1.2.0"], ["1.1.9"])
        self.check("<1.2", ["1.1.9"], ["1.2.0"])
        self.check("<=1.2", ["1.2.9"], ["1.3.0"])
        self.check("<=1", ["1.9.9"], ["2.0.0"])
        self.check("<*", [], ["0.0.0", "1.0.0"])
        self.check(">*", [], ["1.0.0"])
        self.check(">=*", ["0.0.0"])

    def test_caret(self):
        self.check("^1.2.3", ["1.2.3", "1.9.0"], ["2.0.0", "1.2.2", "2.0.0-alpha"])
        self.check("^0.2.3", ["0.2.3", "0.2.9"], ["0.3.0"])
        self.check("^0.0.3", ["0.0.3"], ["0.0.4"])
        self.check("^1.2.3-beta.2", ["1.2.3-beta.2", "1.2.3-beta.10", "1.2.3", "1.5.0"],
                   ["1.2.3-beta.1", "1.2.4-beta"])

    def test_tilde(self):
        self.check("~1.2.3", ["1.2.3", "1.2.99"], ["1.3.0", "1.2.2"])
        self.check("~0.0.1", ["0.0.1", "0.0.9"], ["0.1.0"])

    def test_hyphen(self):
        self.check("1.2.3 - 2.3.4", ["1.2.3", "2.3.4"], ["2.3.5", "1.2.2"])
        self.check("1.2 - 2.3.4", ["1.2.0"], ["1.1.9"])
        self.check("1.2.3 - 2.3", ["2.3.9"], ["2.4.0"])
        self.check("1.2.3 - 2", ["2.9.9"], ["3.0.0"])

    def test_prerelease_rule(self):
        self.check(">1.2.3", [], ["1.2.4-beta"])
        self.check(">1.2.3-beta.1", ["1.2.3-beta.2", "1.2.3", "1.3.0"], ["3.4.5-alpha.9"])
        self.check(">1.2.3-alpha.3 <4", ["1.2.3-alpha.7"], ["3.4.5-alpha.9"])
        self.check("1.2.3-alpha - 1.2.3", ["1.2.3-beta"], ["1.2.2"])
        self.check("<1.2.3 || >=1.2.3-rc.1 <1.2.3", ["1.2.3-rc.2"], ["1.2.2-rc.9"])
        self.check("<2.0.0", ["1.0.0"], ["2.0.0-0", "1.5.0-rc"])

    def test_version_object_accepted(self):
        self.assertTrue(satisfies(Version.parse("1.2.3"), "^1.0.0"))

    def test_invalid_ranges(self):
        for r in ("^1.2", "~1", ">= 1.2.3", "1.2.3 -", "- 1.2.3", "1.x.3", "abc", "1.2.3 - 2.0.0 - 3.0.0",
                  ">=01.2.3", "=", "1.2-beta"):
            with self.assertRaises(ValueError, msg=r):
                satisfies("1.2.3", r)
        with self.assertRaises(ValueError):
            satisfies("1.2", "*")


class Helpers(unittest.TestCase):
    def test_max_satisfying(self):
        vs = ["1.2.3", "1.2.4", "1.3.0-beta", "1.10.0", "2.0.0", "junk", "1.2.04"]
        self.assertEqual(max_satisfying(vs, "^1.2.3"), "1.10.0")
        self.assertEqual(max_satisfying(vs, "~1.2.3"), "1.2.4")
        self.assertIsNone(max_satisfying(vs, ">3"))
        self.assertEqual(max_satisfying(["1.0.0+b1"], "1"), "1.0.0+b1")

    def test_sort_versions_stable_and_numeric(self):
        vs = ["1.10.0", "1.2.0", "1.2.0-rc.1", "1.2.0+b", "0.9.0", "1.2.0+a"]
        self.assertEqual(sort_versions(vs), ["0.9.0", "1.2.0-rc.1", "1.2.0", "1.2.0+b", "1.2.0+a", "1.10.0"])
        with self.assertRaises(ValueError):
            sort_versions(["1.0.0", "nope"])


if __name__ == "__main__":
    unittest.main()
