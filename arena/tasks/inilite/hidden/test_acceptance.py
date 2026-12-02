import unittest

from inilite import loads, dumps, Config, ParseError, InterpolationError


def perr(text):
    try:
        loads(text)
    except ParseError as e:
        return e
    raise AssertionError("no ParseError for %r" % text)


class Structure(unittest.TestCase):
    def test_basic_get_and_sections(self):
        c = loads("[a]\nx = 1\n[b.c]\ny=2\n")
        self.assertEqual(c.sections(), ["a", "b.c"])
        self.assertEqual(c.get("a", "x"), "1")
        self.assertEqual(c.get("b.c", "y"), "2")

    def test_empty_and_whitespace_only(self):
        for t in ("", "  \n\t\n \n", "\n"):
            c = loads(t)
            self.assertEqual(c.sections(), [])
            self.assertEqual(dumps(c), t)

    def test_global_section(self):
        c = loads("g = 1\n[a]\nx = 2\n")
        self.assertEqual(c.get("", "g"), "1")
        self.assertEqual(c.sections(), ["a"])
        self.assertEqual(c.keys(""), ["g"])

    def test_keys_case_insensitive_preserved(self):
        c = loads("[s]\nHelloWorld = 1\nOther = 2\n")
        self.assertEqual(c.get("s", "helloworld"), "1")
        self.assertEqual(c.get("s", "HELLOWORLD"), "1")
        self.assertEqual(c.keys("s"), ["HelloWorld", "Other"])
        self.assertTrue(c.has("s", "OTHER"))

    def test_sections_case_sensitive(self):
        c = loads("[A]\nx=1\n")
        self.assertEqual(c.get("a", "x", "d"), "d")
        self.assertEqual(c.get("A", "x"), "1")

    def test_merged_sections(self):
        c = loads("[a]\nx=1\n[b]\ny=2\n[a]\nz=3\n")
        self.assertEqual(c.sections(), ["a", "b"])
        self.assertEqual(c.keys("a"), ["x", "z"])

    def test_duplicate_key_error_position(self):
        e = perr("[a]\nx=1\n\nX = 2\n")
        self.assertEqual((e.line, e.column), (4, 1))
        self.assertTrue(str(e).startswith("4:1: "))
        self.assertIsInstance(e, ValueError)

    def test_duplicate_key_across_merged_sections(self):
        e = perr("[a]\nx=1\n[b]\n[a]\nx=2\n")
        self.assertEqual((e.line, e.column), (5, 1))

    def test_missing_key_and_section(self):
        c = loads("[a]\nx=1\n")
        with self.assertRaises(KeyError):
            c.get("a", "nope")
        with self.assertRaises(KeyError):
            c.get("zzz", "x")
        with self.assertRaises(KeyError):
            c.keys("zzz")
        self.assertIsNone(c.get("a", "nope", None))
        self.assertEqual(c.get("a", "nope", 5), 5)

    def test_subsection_inheritance(self):
        c = loads("[a]\nx=1\ny=2\n[a.b.c]\ny=3\n")
        self.assertEqual(c.get("a.b.c", "x"), "1")
        self.assertEqual(c.get("a.b.c", "y"), "3")
        self.assertEqual(c.get("a.q.r.s", "y"), "2")  # a.q.r.s, a.q.r, a.q do not exist
        self.assertFalse(c.has("a.b.c", "x"))

    def test_bad_section_names(self):
        for t in ("[]\n", "[a b]\n", "[a..b]\n", "[.a]\n", "[a.]\n", "[a/b]\n"):
            e = perr(t)
            self.assertEqual((e.line, e.column), (1, 2), t)

    def test_header_errors(self):
        self.assertEqual((perr("x=1\n[a\n").line, perr("x=1\n[a\n").column), (2, 1))
        e = perr("[a] x\n")
        self.assertEqual((e.line, e.column), (1, 5))
        e = perr("[a]x\n")
        self.assertEqual((e.line, e.column), (1, 4))

    def test_key_errors(self):
        self.assertEqual((perr("[a]\njust text\n").line, perr("[a]\njust text\n").column), (2, 1))
        for t in ("a b = 1\n", "-a = 1\n", "= 1\n", "k\u00e9 = 1\n"):
            e = perr(t)
            self.assertEqual((e.line, e.column), (1, 1), t)

    def test_indentation_without_key(self):
        e = perr("[a]\n  x = 1\n")
        self.assertEqual((e.line, e.column), (2, 3))
        e = perr("[a]\nx=1\n; c\n\ty\n")
        self.assertEqual((e.line, e.column), (4, 2))
        e = perr("[a]\nx=1\n\n  y\n")
        self.assertEqual(e.line, 4)

    def test_indented_header_is_not_a_header(self):
        c = loads("[a]\nx=1\n [b]\n")
        self.assertEqual(c.get("a", "x"), "1\n[b]")
        self.assertEqual(c.sections(), ["a"])


class Values(unittest.TestCase):
    def test_whitespace_trimming(self):
        c = loads("[a]\nx =   hello world \t\ny=\nz =\n")
        self.assertEqual(c.get("a", "x"), "hello world")
        self.assertEqual(c.get("a", "y"), "")
        self.assertEqual(c.get("a", "z"), "")

    def test_only_space_and_tab_are_whitespace(self):
        c = loads("[a]\nx = \u00a0v\u00a0\u000b\n")
        self.assertEqual(c.get("a", "x"), "\u00a0v\u00a0\u000b")

    def test_inline_comments_unquoted(self):
        c = loads("[a]\nx = v ; c\ny = v # c\nz = v;c\nw = v#c\nu = a ;b ;c\nt=;x\ns = ;x\n")
        self.assertEqual([c.get("a", k) for k in "xyzwu"], ["v", "v", "v;c", "v#c", "a"])
        self.assertEqual(c.get("a", "t"), ";x")
        self.assertEqual(c.get("a", "s"), "")

    def test_quoted_escapes(self):
        c = loads('[a]\nx = "a\\nb\\tc\\\\d\\"e\\r"\ny = "\\u00e9\\u00C9\\u0041"\n')
        self.assertEqual(c.get("a", "x"), 'a\nb\tc\\d"e\r')
        self.assertEqual(c.get("a", "y"), "\u00e9\u00c9A")

    def test_surrogate_pair(self):
        c = loads('[a]\nx = "\\ud83d\\ude00!"\n')
        self.assertEqual(c.get("a", "x"), "\U0001F600!")

    def test_bad_escapes(self):
        for t, col in (('x = "a\\qb"\n', 7), ('x = "\\u12"\n', 6), ('x = "\\u12G4"\n', 6),
                       ('x = "\\ud83d"\n', 6), ('x = "\\ude00"\n', 6), ('x = "\\ud83d\\u0041"\n', 6)):
            e = perr(t)
            self.assertEqual((e.line, e.column), (1, col), t)

    def test_unterminated_quote(self):
        e = perr('[a]\nx = "abc\n')
        self.assertEqual((e.line, e.column), (2, 5))

    def test_text_after_closing_quote(self):
        e = perr('x = "a" b\n')
        self.assertEqual(e.column, 9)
        e = perr('x = "a";c\n')
        self.assertEqual(e.column, 8)
        self.assertEqual(loads('x = "a" ;c\n').get("", "x"), "a")
        self.assertEqual(loads('x = "a"   \n').get("", "x"), "a")

    def test_unquoted_has_no_escapes_and_literal_quotes(self):
        c = loads('[a]\np = C:\\dir\\new\nq = say "hi" there\nr = a\\\\\n')
        self.assertEqual(c.get("a", "p"), "C:\\dir\\new")
        self.assertEqual(c.get("a", "q"), 'say "hi" there')
        self.assertEqual(c.get("a", "r"), "a\\\\")

    def test_backslash_join(self):
        c = loads("[a]\nx = abc\\\n    def\\\nghi\ny = 1\n")
        self.assertEqual(c.get("a", "x"), "abcdefghi")
        self.assertEqual(c.get("a", "y"), "1")

    def test_backslash_join_inside_quotes_and_even_backslashes(self):
        c = loads('[a]\nx = "ab\\\n   cd"\ny = "e\\\\"\nz = 1\n')
        self.assertEqual(c.get("a", "x"), "abcd")
        self.assertEqual(c.get("a", "y"), "e\\")
        self.assertEqual(c.get("a", "z"), "1")

    def test_backslash_join_swallows_next_line_even_if_comment_or_blank(self):
        c = loads("[a]\nx = a\\\n; b\ny = c\\\n\nz = 1\n")
        self.assertEqual(c.get("a", "x"), "a; b")
        self.assertEqual(c.get("a", "y"), "c")
        self.assertEqual(c.get("a", "z"), "1")

    def test_backslash_after_inline_comment_joins(self):
        c = loads("[a]\nx = v ; note \\\ny = 2\n")
        self.assertEqual(c.keys("a"), ["x"])
        self.assertEqual(c.get("a", "x"), "v")

    def test_multiline_by_indentation(self):
        c = loads("[a]\nx = one\n  two  \n\tthree ; c\ny = 1\n")
        self.assertEqual(c.get("a", "x"), "one\ntwo\nthree")
        self.assertEqual(c.get("a", "y"), "1")

    def test_multiline_empty_first_fragment_dropped(self):
        c = loads("[a]\nx =\n  a\n  b\ny = ; c\n  d\nz = \"\"\n  e\n")
        self.assertEqual(c.get("a", "x"), "a\nb")
        self.assertEqual(c.get("a", "y"), "d")
        self.assertEqual(c.get("a", "z"), "\ne")

    def test_multiline_fragments_are_individually_parsed(self):
        c = loads('[a]\nx = a\n  "b ; c"\n  d = e\n')
        self.assertEqual(c.get("a", "x"), "a\nb ; c\nd = e")

    def test_error_line_after_join(self):
        e = perr("[a]\nx = 1\\\n2\nbad line\n")
        self.assertEqual((e.line, e.column), (4, 1))
        e = perr('[a]\nx = "ok" \\\n  y\n')
        self.assertEqual((e.line, e.column), (2, 10))

    def test_bom_and_crlf(self):
        c = loads("\ufeff[a]\r\nx = 1\r\ny = \"q\"\r\n  more\r\n")
        self.assertEqual(c.sections(), ["a"])
        self.assertEqual(c.get("a", "x"), "1")
        self.assertEqual(c.get("a", "y"), "q\nmore")
        self.assertEqual(dumps(c), '[a]\nx = 1\ny = "q"\n  more\n')

    def test_only_lf_is_a_line_break(self):
        c = loads("[a]\nx = a\u2028b\u000cc\n")
        self.assertEqual(c.get("a", "x"), "a\u2028b\u000cc")
        c = loads("x = a\rb\n")
        self.assertEqual(c.get("", "x"), "a\rb")


class Typed(unittest.TestCase):
    def test_getint_valid(self):
        c = loads("[a]\na=42\nb=-7\nc=+8\nd=1_000_000\ne=0x1F\nf=-0XfF\ng=0xFF_FF\nh=007\ni=0_8\nj=0\n")
        got = [c.getint("a", k) for k in "abcdefghij"]
        self.assertEqual(got, [42, -7, 8, 1000000, 31, -255, 65535, 7, 8, 0])

    def test_getint_invalid(self):
        bad = ["", " ", "1__0", "_1", "1_", "0x", "0x_1", "0x1_", "0xG", "1.5", "1e3", "0b11", "0o7", "--1", "+-1",
               "1 2", "\u0661\u0662", "0x1__2", "-", "١"]
        for v in bad:
            c = loads("[a]\nx = \"%s\"\n" % v)
            with self.assertRaises(ValueError, msg=repr(v)):
                c.getint("a", "x")

    def test_getint_default_rules(self):
        c = loads("[a]\nx = abc\n")
        self.assertEqual(c.getint("a", "nope", 9), 9)
        self.assertEqual(c.getint("a", "nope", "str"), "str")
        self.assertIsNone(c.getint("a", "nope", None))
        with self.assertRaises(ValueError):
            c.getint("a", "x", 9)
        with self.assertRaises(KeyError):
            c.getint("a", "nope")

    def test_getbool(self):
        t = "yes on true 1 YES On TRUE".split()
        f = "no off false 0 No OFF False".split()
        c = loads("[a]\n" + "".join("t%d = %s\n" % (i, w) for i, w in enumerate(t)) +
                  "".join("f%d = %s\n" % (i, w) for i, w in enumerate(f)))
        for i in range(len(t)):
            self.assertIs(c.getbool("a", "t%d" % i), True)
        for i in range(len(f)):
            self.assertIs(c.getbool("a", "f%d" % i), False)

    def test_getbool_invalid_and_default(self):
        c = loads('[a]\na = maybe\nb = 2\nc = ""\nd = " yes"\ne = y\n')
        for k in "abcde":
            with self.assertRaises(ValueError, msg=k):
                c.getbool("a", k)
            with self.assertRaises(ValueError, msg=k):
                c.getbool("a", k, True)
        self.assertIs(c.getbool("a", "zz", False), False)
        with self.assertRaises(KeyError):
            c.getbool("a", "zz")

    def test_getlist_basic(self):
        c = loads("[a]\nx = a, b ,c\ny =\nz = single\nw = , a,, b ,\n")
        self.assertEqual(c.getlist("a", "x"), ["a", "b", "c"])
        self.assertEqual(c.getlist("a", "y"), [])
        self.assertEqual(c.getlist("a", "z"), ["single"])
        self.assertEqual(c.getlist("a", "w"), ["a", "b"])

    def test_getlist_quotes(self):
        c = loads('[a]\nx = a, "b, c" , "", d\ny = x "y z" w, "  p  "\nz = "a, b"\nw = x, "q\\"r", "\\u0041,"\n')
        self.assertEqual(c.getlist("a", "x"), ["a", "b, c", "", "d"])
        self.assertEqual(c.getlist("a", "y"), ["x y z w", "  p  "])
        self.assertEqual(c.getlist("a", "z"), ["a", "b"])
        self.assertEqual(c.getlist("a", "w"), ["x", 'q"r', "A,"])

    def test_getlist_multiline_and_errors(self):
        c = loads('[a]\nx = a,\n  b,\n  c\ny = a, "b\nz = a, "\\q"\n')
        self.assertEqual(c.getlist("a", "x"), ["a", "b", "c"])
        for k in "yz":
            with self.assertRaises(ValueError):
                c.getlist("a", k)
        self.assertEqual(c.getlist("a", "nope", [1]), [1])
        with self.assertRaises(KeyError):
            c.getlist("a", "nope")


class Interpolation(unittest.TestCase):
    def test_same_section_and_cross_section(self):
        c = loads("[a]\nhost = h\nurl = http://${host}:${b:port}/\n[b]\nport = 80\n")
        self.assertEqual(c.get("a", "url"), "http://h:80/")

    def test_chained_and_escaped_dollar(self):
        c = loads("[a]\nx = 1\ny = ${x}$$${x}\nz = ${y}!\ncost = $$5\n")
        self.assertEqual(c.get("a", "y"), "1$1")
        self.assertEqual(c.get("a", "z"), "1$1!")
        self.assertEqual(c.get("a", "cost"), "$5")

    def test_dollar_from_referenced_value_not_rescanned(self):
        c = loads("[a]\nx = $${y}\ny = 5\nz = ${x}\n")
        self.assertEqual(c.get("a", "z"), "${y}")

    def test_lazy_errors(self):
        c = loads("[a]\nx = ${nope}\nok = 1\n")
        self.assertEqual(c.get("a", "ok"), "1")
        with self.assertRaises(InterpolationError):
            c.get("a", "x")
        with self.assertRaises(InterpolationError):
            c.get("a", "x", "default")
        self.assertEqual(c.get("a", "x", raw=True), "${nope}")

    def test_malformed(self):
        for v in ("$x", "a $", "${a", "${}", "${a:}", "${zz:a}", "$ {a}"):
            c = loads("[a]\na = 1\nx = %s\n" % v)
            with self.assertRaises(InterpolationError, msg=v):
                c.get("a", "x")

    def test_cycles(self):
        c = loads("[a]\nx = ${x}\ny = ${z}\nz = ${y}\n[b]\nw = ${a:y}\n[a.b]\nk = ${k}\nq = ${a:x}\n")
        for s, k in (("a", "x"), ("a", "y"), ("a", "z"), ("b", "w"), ("a.b", "q"), ("a.b", "k")):
            with self.assertRaises(InterpolationError, msg=(s, k)):
                c.get(s, k)
        with self.assertRaises(InterpolationError):
            c.getint("a", "x", 1)

    def test_shared_reference_is_not_a_cycle(self):
        c = loads("[a]\nx = 1\ny = ${x}${x}\nz = ${y}-${y}\n")
        self.assertEqual(c.get("a", "z"), "11-11")

    def test_inherited_reference_context(self):
        c = loads("[a]\nbase = A\nname = ${base}-n\n[a.b]\nbase = B\n")
        self.assertEqual(c.get("a.b", "name"), "A-n")  # found in [a], so ${base} means a's base
        c = loads("[a]\nx = 1\n[a.b]\nx = ${x}\n")
        with self.assertRaises(InterpolationError):
            c.get("a.b", "x")
        self.assertEqual(loads("[a]\nx = 1\n[a.b]\ny = ${a:x}\n").get("a.b", "y"), "1")

    def test_interpolation_after_unquoting(self):
        c = loads('[a]\nx = 1\ny = "${x}\\u0024${x}"\nz = "\\u0024"\n')
        self.assertEqual(c.get("a", "y"), "1${x}")
        with self.assertRaises(InterpolationError):
            c.get("a", "z")


class Writing(unittest.TestCase):
    SRC = ("; top comment\n\n[a]  ; hi\nKey = Value ; c\n  more\nz=1\n\n# c2\n[b.c]\nq = \"x\" # c\n\n\n"
           "w = a\\\n  b\n")

    def test_dumps_round_trip_exact(self):
        self.assertEqual(dumps(loads(self.SRC)), self.SRC)
        self.assertEqual(dumps(loads(self.SRC.rstrip("\n"))), self.SRC.rstrip("\n"))
        self.assertIsInstance(loads(self.SRC), Config)

    def test_set_existing_replaces_all_lines_keeps_key_spelling(self):
        c = loads(self.SRC)
        c.set("a", "KEY", "new")
        self.assertEqual(c.get("a", "key"), "new")
        self.assertEqual(c.keys("a"), ["Key", "z"])
        self.assertEqual(dumps(c), self.SRC.replace("Key = Value ; c\n  more\n", "Key = new\n"))

    def test_set_new_key_after_last_key(self):
        c = loads("[a]\nx = 1\ny = 2\n  cont\n\n; c\n[b]\nz = 3\n")
        c.set("a", "n", "v")
        self.assertEqual(dumps(c), "[a]\nx = 1\ny = 2\n  cont\nn = v\n\n; c\n[b]\nz = 3\n")

    def test_set_new_key_goes_to_last_merged_occurrence(self):
        c = loads("[a]\nx=1\n[b]\ny=1\n[a]\nz=1\n[c]\n")
        c.set("a", "n", "2")
        self.assertEqual(dumps(c), "[a]\nx=1\n[b]\ny=1\n[a]\nz=1\nn = 2\n[c]\n")

    def test_set_in_section_without_keys(self):
        c = loads("[a] ; h\n\n[b]\n")
        c.set("a", "k", "v")
        self.assertEqual(dumps(c), "[a] ; h\nk = v\n\n[b]\n")

    def test_set_global(self):
        c = loads("[a]\nx=1\n")
        c.set("", "g", "1")
        self.assertEqual(dumps(c), "g = 1\n[a]\nx=1\n")
        c.set("", "h", "2")
        self.assertEqual(dumps(c), "g = 1\nh = 2\n[a]\nx=1\n")

    def test_set_new_section(self):
        c = loads("[a]\nx=1")
        c.set("n.s", "k", "v")
        self.assertEqual(dumps(c), "[a]\nx=1\n\n[n.s]\nk = v\n")
        self.assertEqual(c.sections(), ["a", "n.s"])
        c = loads("[a]\nx=1\n\n")
        c.set("b", "k", "v")
        self.assertEqual(dumps(c), "[a]\nx=1\n\n[b]\nk = v\n")
        c = loads("")
        c.set("b", "k", "v")
        self.assertEqual(dumps(c), "[b]\nk = v\n")

    def test_set_quoting_rules(self):
        c = loads("")
        vals = ["plain", " lead", "trail ", "a;b", "a#b", 'q"q', "back\\slash", "nl\nx", "tab\tx", "cr\rx",
                "\x01\x7f", "a$b", "${x}", "caf\u00e9 \U0001F600", "k=v", "", "  "]
        for i, v in enumerate(vals):
            c.set("s", "k%d" % i, v)
        for i, v in enumerate(vals):
            self.assertEqual(c.get("s", "k%d" % i), v, repr(v))
        out = dumps(c)
        self.assertEqual(loads(out).get("s", "k7"), "nl\nx")
        lines = out.split("\n")
        want = {0: "k0 = plain", 1: 'k1 = " lead"', 2: 'k2 = "trail "', 3: 'k3 = "a;b"', 4: 'k4 = "a#b"',
                5: 'k5 = "q\\"q"', 6: 'k6 = "back\\\\slash"', 7: 'k7 = "nl\\nx"', 8: 'k8 = "tab\\tx"',
                9: 'k9 = "cr\\rx"', 10: 'k10 = "\\u0001\\u007f"', 11: "k11 = a$$b", 12: "k12 = $${x}",
                13: "k13 = caf\u00e9 \U0001F600", 14: "k14 = k=v", 15: "k15 =", 16: 'k16 = "  "'}
        for i, w in want.items():
            self.assertEqual(lines[1 + i], w)

    def test_set_ends_with_newline_and_strips_crlf(self):
        c = loads("\ufeff[a]\r\nx=1\r\n")
        c.set("a", "y", "2")
        self.assertEqual(dumps(c), "[a]\nx=1\ny = 2\n")
        c = loads("[a]\nx=1")
        c.set("a", "x", "2")
        self.assertEqual(dumps(c), "[a]\nx = 2\n")


if __name__ == "__main__":
    unittest.main()
