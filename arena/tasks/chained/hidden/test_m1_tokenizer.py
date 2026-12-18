import unittest

from calc import tokenize, CalcError


class Tokenizer(unittest.TestCase):
    def test_numbers(self):
        self.assertEqual(tokenize("12 3.5 0.25"), [("num", 12), ("num", 3.5), ("num", 0.25)])
        self.assertIsInstance(tokenize("7")[0][1], int)
        self.assertIsInstance(tokenize("7.0")[0][1], float)

    def test_names_and_ops(self):
        self.assertEqual(tokenize("x_1=(a+b)^2;"),
                         [("name", "x_1"), ("op", "="), ("op", "("), ("name", "a"), ("op", "+"), ("name", "b"),
                          ("op", ")"), ("op", "^"), ("num", 2), ("op", ";")])

    def test_whitespace_and_empty(self):
        self.assertEqual(tokenize(""), [])
        self.assertEqual(tokenize(" \t "), [])
        self.assertEqual(tokenize("1\t+  2"), [("num", 1), ("op", "+"), ("num", 2)])

    def test_name_cannot_start_with_digit(self):
        self.assertEqual(tokenize("2x"), [("num", 2), ("name", "x")])

    def test_bad_character_position(self):
        for text, pos in (("1 + $", 4), ("a.b", 1), (".5", 0), ("3.", 1), ("1.2.3", 3), ("x\n", 1)):
            with self.assertRaises(CalcError, msg=text) as cm:
                tokenize(text)
            self.assertEqual(cm.exception.pos, pos, text)

    def test_calcerror_is_valueerror(self):
        self.assertTrue(issubclass(CalcError, ValueError))
        self.assertIsNone(CalcError("x").pos)
