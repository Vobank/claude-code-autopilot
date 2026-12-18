import unittest

from calc import Session, CalcError


class SessionTests(unittest.TestCase):
    def test_assignment_and_use(self):
        s = Session()
        self.assertEqual(s.run("x = 2 + 3"), 5)
        self.assertEqual(s.run("x * 2"), 10)
        self.assertEqual(s.vars["x"], 5)

    def test_ans(self):
        s = Session()
        self.assertRaises(CalcError, s.run, "ans")
        s.run("4*5")
        self.assertEqual(s.run("ans + 1"), 21)
        self.assertEqual(s.run("y = ans"), 21)
        self.assertEqual(s.run("ans"), 21)
        self.assertRaises(CalcError, s.run, "ans = 3")

    def test_statements_in_one_line(self):
        s = Session()
        self.assertEqual(s.run("a = 2; b = a * 3; a + b"), 8)
        self.assertEqual(s.run(";; 5 ;"), 5)
        self.assertIsNone(s.run(""))
        self.assertIsNone(s.run("  ; ; "))
        self.assertEqual(s.run("ans"), 5)

    def test_failed_line_changes_nothing(self):
        s = Session()
        s.run("a = 1")
        before = (dict(s.vars), list(s.history))
        for bad in ("a = 5; b = 7; 1/0", "a = 2; zzz", "q = 1; 2 +"):
            self.assertRaises(CalcError, s.run, bad)
            self.assertEqual((s.vars, s.history), before, bad)

    def test_history(self):
        s = Session()
        s.run("x = 3")
        s.run("")
        try:
            s.run("1/0")
        except CalcError:
            pass
        s.run("x^2")
        self.assertEqual(s.history, [("x = 3", 3), ("x^2", 9)])

    def test_chained_assignment_is_an_error(self):
        s = Session()
        self.assertRaises(CalcError, s.run, "a = b = 1")
        self.assertRaises(CalcError, s.run, "x =")
        self.assertRaises(CalcError, s.run, "1 = 2")
        self.assertEqual(s.vars, {})
