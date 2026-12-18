import unittest

from calc import parse, CalcError


def err(text):
    with unittest.TestCase().assertRaises(CalcError) as cm:
        parse(text)
    return cm.exception


class Parser(unittest.TestCase):
    def test_atoms(self):
        self.assertEqual(parse("4"), ("num", 4))
        self.assertEqual(parse("x"), ("var", "x"))
        self.assertEqual(parse("((2.5))"), ("num", 2.5))

    def test_precedence_and_left_assoc(self):
        self.assertEqual(parse("1+2*3"), ("+", ("num", 1), ("*", ("num", 2), ("num", 3))))
        self.assertEqual(parse("8-3-2"), ("-", ("-", ("num", 8), ("num", 3)), ("num", 2)))
        self.assertEqual(parse("8/4*2"), ("*", ("/", ("num", 8), ("num", 4)), ("num", 2)))
        self.assertEqual(parse("(1+2)*3"), ("*", ("+", ("num", 1), ("num", 2)), ("num", 3)))

    def test_power_is_right_associative(self):
        self.assertEqual(parse("2^3^2"), ("^", ("num", 2), ("^", ("num", 3), ("num", 2))))

    def test_unary_minus_and_power(self):
        self.assertEqual(parse("-2^2"), ("neg", ("^", ("num", 2), ("num", 2))))
        self.assertEqual(parse("2^-1"), ("^", ("num", 2), ("neg", ("num", 1))))
        self.assertEqual(parse("--3"), ("neg", ("neg", ("num", 3))))
        self.assertEqual(parse("2*-3"), ("*", ("num", 2), ("neg", ("num", 3))))

    def test_error_positions(self):
        for text, pos in (("1 +", 3), ("(1", 2), ("1 2", 2), ("", 0), ("1 + * 2", 4), ("1)", 1), ("*", 0), ("2^", 2)):
            self.assertEqual(err(text).pos, pos, text)

    def test_statement_tokens_are_not_expressions(self):
        for text in ("x = 1", "1;2", "=1"):
            err(text)

    def test_tokenizer_errors_pass_through(self):
        self.assertEqual(err("1 + #").pos, 4)
