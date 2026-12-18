import unittest

from calc import evaluate, CalcError


class Evaluator(unittest.TestCase):
    def test_arithmetic(self):
        self.assertEqual(evaluate("1+2*3"), 7)
        self.assertEqual(evaluate("(1+2)*3-4"), 5)
        self.assertEqual(evaluate("-2^2"), -4)
        self.assertEqual(evaluate("2^3^2"), 512)

    def test_int_and_float_results(self):
        for text, want, typ in (("6/3", 2, int), ("7/2", 3.5, float), ("2*3", 6, int), ("2.0*3", 6.0, float),
                                ("2^3", 8, int), ("2^-1", 0.5, float), ("4^0.5", 2.0, float), ("1.5+1.5", 3.0, float)):
            r = evaluate(text)
            self.assertEqual(r, want, text)
            self.assertIs(type(r), typ, text)

    def test_big_ints_stay_exact(self):
        self.assertEqual(evaluate("2^100"), 2 ** 100)
        self.assertEqual(evaluate("10^20/10^19"), 10)

    def test_env(self):
        env = {"x": 4, "y": 2.5}
        self.assertEqual(evaluate("x*y", env), 10.0)
        self.assertEqual(env, {"x": 4, "y": 2.5})

    def test_unknown_name(self):
        with self.assertRaises(CalcError) as cm:
            evaluate("1 + foo")
        self.assertIn("foo", str(cm.exception))

    def test_division_by_zero(self):
        for text in ("1/0", "1/(2-2)", "0^-1", "5/0.0"):
            with self.assertRaises(CalcError, msg=text) as cm:
                evaluate(text)
            self.assertIn("division by zero", str(cm.exception), text)

    def test_not_a_real_number_and_parse_errors(self):
        with self.assertRaises(CalcError) as cm:
            evaluate("(-8)^0.5")
        self.assertIn("not a real number", str(cm.exception))
        self.assertRaises(CalcError, evaluate, "1 +")
