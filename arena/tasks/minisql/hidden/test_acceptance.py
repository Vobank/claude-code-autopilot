import json
import os
import tempfile
import unittest
from unittest import mock

from minisql import connect, Database, SQLError, ExecutionError

EMP = """
CREATE TABLE Dept (id INTEGER PRIMARY KEY, Name TEXT NOT NULL);
CREATE TABLE Emp (id INTEGER PRIMARY KEY, name TEXT NOT NULL, dept_id INTEGER, salary REAL, boss INTEGER);
INSERT INTO Dept VALUES (1,'Eng'),(2,'Ops'),(3,'Empty');
INSERT INTO Emp VALUES (1,'Ann',1,100.0,NULL),(2,'Bob',1,80.5,1),(3,'Cy',2,70.0,1),(4,'Di',NULL,90.0,2),(5,'Ed',2,NULL,3);
"""


def mk(script=""):
    d = connect()
    if script:
        d.executescript(script)
    return d


class Base(unittest.TestCase):
    def sel(self, sql, db=None):
        return (db or self.db).execute(sql)

    def one(self, expr):
        return connect().execute("SELECT " + expr)[0][0]

    def sqlerr(self, sql, script=False):
        d = connect()
        try:
            (d.executescript if script else d.execute)(sql)
        except SQLError as e:
            return e
        raise AssertionError("no SQLError for %r" % sql)

    def pos(self, sql, line, col, script=False):
        e = self.sqlerr(sql, script)
        self.assertEqual((e.line, e.column), (line, col), sql)
        self.assertTrue(str(e).startswith("%d:%d: " % (line, col)), str(e))

    def xmsg(self, db, sql):
        try:
            db.execute(sql)
        except ExecutionError as e:
            return str(e)
        raise AssertionError("no ExecutionError for %r" % sql)

    def xerr(self, expr):
        with self.assertRaises(ExecutionError):
            connect().execute("SELECT " + expr)


class Emp(Base):
    def setUp(self):
        self.db = mk(EMP)


# ---------------------------------------------------------------- lexical / syntax
class Syntax(Base):
    def test_error_class(self):
        self.assertTrue(issubclass(SQLError, ValueError))
        self.assertFalse(issubclass(ExecutionError, ValueError))
        self.assertFalse(issubclass(ExecutionError, SQLError))
        e = self.sqlerr("SELEC 1")
        self.assertEqual((e.line, e.column), (1, 1))
        self.assertRegex(str(e), r"^1:1: .+")

    def test_syntax_positions(self):
        cases = [
            ("INSERT INTO t VALUES (1,)", 1, 25),
            ("CREATE TABLE t (a INTEGER PRIMARY)", 1, 34),
            ("CREATE TABLE t ()", 1, 17),
            ("SELECT 1 2", 1, 10),
            ("SELECT * FROM t LIMIT -1", 1, 23),
            ("SELECT * FROM t OFFSET 1", 1, 17),
            ("SELECT * FROM a JOIN b", 1, 23),
            ("DELETE t", 1, 8),
            ("SELECT (1", 1, 10),
            ("SELECT 1 FROM t WHERE", 1, 22),
            ("SELECT a, FROM t", 1, 11),
            ("SELECT 1 IS 2", 1, 13),
            ("SELECT x NOT 1", 1, 10),
            ("SELECT 1 BETWEEN 1 2", 1, 20),
            ("BEGIN COMMIT", 1, 7),
            ("SELECT 1 AS select", 1, 13),
        ]
        for sql, line, col in cases:
            self.pos(sql, line, col)

    def test_position_multiline(self):
        self.pos("SELECT 1\nFROM\n  WHERE", 3, 3)
        self.pos("SELECT 1;\n\n  SELECT FROM", 3, 10, script=True)
        self.pos("-- c\n/* x\n y */ FOO", 3, 7)

    def test_end_of_input_position(self):
        self.pos("SELECT", 1, 7)
        self.pos("SELECT 1 +", 1, 11)
        self.pos("SELECT 1 + -- c\n", 2, 1)
        self.pos("SELECT 1 +\n\n  ", 3, 3)

    def test_unexpected_character(self):
        self.pos("SELECT 1 # 2", 1, 10)
        self.pos("SELECT 1", 1, 7)
        self.pos("SELECT 1\n  @", 2, 3)
        self.pos("SELECT 1 ! 2", 1, 10)
        self.pos('SELECT "a"', 1, 8)

    def test_unterminated(self):
        self.pos("SELECT 'abc", 1, 8)
        self.pos("SELECT 1;\nSELECT 'a\nb", 2, 8, script=True)
        self.pos("SELECT 1 /* x", 1, 10)
        self.pos("SELECT 'it''s", 1, 8)

    def test_lexical_error_wins_over_syntax_error(self):
        self.pos("SELECT FROM; 'abc", 1, 14)
        self.pos("SELECT FROM; SELECT 1 # 2", 1, 23, script=True)
        self.pos("SELECT 1; 'x", 1, 11)

    def test_malformed_numbers(self):
        self.pos("SELECT 1abc", 1, 8)
        self.pos("SELECT 1e", 1, 8)
        self.pos("SELECT 2.5e+x", 1, 8)
        self.pos("SELECT 3_0", 1, 8)

    def test_reserved_words(self):
        self.pos("CREATE TABLE select (a INTEGER)", 1, 14)
        self.pos("CREATE TABLE t (text INTEGER)", 1, 17)
        self.pos("SELECT 1 FROM order", 1, 15)
        d = mk("CREATE TABLE t (count INTEGER, sum INTEGER, min TEXT)")
        d.execute("INSERT INTO t VALUES (1, 2, 'x')")
        self.assertEqual(d.execute("SELECT count, sum, min FROM t"), [(1, 2, "x")])

    def test_execute_requires_one_statement(self):
        self.pos("SELECT 1; SELECT 2", 1, 11)
        self.pos("SELECT 1 SELECT 2", 1, 10)
        self.pos("SELECT 1; SELECT FROM", 1, 11)
        self.pos("", 1, 1)
        self.pos("  -- hi", 1, 8)
        self.pos(";", 1, 2)

    def test_execute_stray_semicolons(self):
        d = connect()
        self.assertEqual(d.execute("SELECT 1;"), [(1,)])
        self.assertEqual(d.execute(";; SELECT 1 ;;"), [(1,)])
        self.assertEqual(d.execute("SELECT 1 -- x\n;"), [(1,)])

    def test_executescript_parses_everything_first(self):
        d = connect()
        with self.assertRaises(SQLError):
            d.executescript("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1); SELECT FROM")
        with self.assertRaises(ExecutionError):
            d.execute("SELECT * FROM t")

    def test_executescript_stops_at_runtime_error(self):
        d = connect()
        with self.assertRaises(ExecutionError):
            d.executescript("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1);"
                            "INSERT INTO t VALUES ('x'); INSERT INTO t VALUES (2)")
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,)])

    def test_executescript_results(self):
        d = connect()
        self.assertEqual(d.executescript("SELECT 1; SELECT 2"), [(2,)])
        self.assertEqual(d.executescript("SELECT 1; CREATE TABLE t (a INTEGER)"), [])
        self.assertEqual(d.executescript(""), [])
        self.assertEqual(d.executescript("-- nothing\n;"), [])
        self.assertEqual(d.executescript("INSERT INTO t VALUES (7); SELECT a FROM t;"), [(7,)])

    def test_non_str_is_typeerror(self):
        d = connect()
        for bad in (None, 1, b"SELECT 1"):
            with self.assertRaises(TypeError):
                d.execute(bad)
            with self.assertRaises(TypeError):
                d.executescript(bad)

    def test_comments(self):
        d = connect()
        self.assertEqual(d.execute("SELECT 1 -- x\n + /* a\n b */ 2"), [(3,)])
        self.assertEqual(d.execute("/* lead */ SELECT /**/ 1 -- end"), [(1,)])
        self.assertEqual(d.execute("SELECT '-- no', '/* no */'"), [("-- no", "/* no */")])
        self.assertEqual(d.execute("SELECT 1 /* -- */ + 1"), [(2,)])
        self.assertEqual(d.execute("SELECT 1 -- /*\n + 1"), [(2,)])

    def test_minus_minus_is_comment(self):
        d = connect()
        self.assertEqual(d.execute("SELECT 1--2"), [(1,)])
        self.assertEqual(d.execute("SELECT 1 - -2"), [(3,)])
        self.assertEqual(d.execute("SELECT 1 - - 2"), [(3,)])
        self.assertEqual(d.execute("SELECT - - 3"), [(3,)])

    def test_string_escaping(self):
        d = connect()
        self.assertEqual(d.execute("SELECT 'it''s'"), [("it's",)])
        self.assertEqual(d.execute("SELECT ''''"), [("'",)])
        self.assertEqual(d.execute("SELECT ''"), [("",)])
        self.assertEqual(d.execute("SELECT 'a''''b'"), [("a''b",)])
        self.assertEqual(d.execute("SELECT 'l1\nl2'"), [("l1\nl2",)])
        self.assertEqual(d.execute("SELECT 'a\\nb'"), [("a\\nb",)])

    def test_number_literals(self):
        d = connect()
        r = d.execute("SELECT 1., .5, 1e3, 2.5E-1, 007, 1.5e+2")
        self.assertEqual(r, [(1.0, 0.5, 1000.0, 0.25, 7, 150.0)])
        self.assertEqual([type(x) for x in r[0]], [float, float, float, float, int, float])

    def test_big_integers(self):
        self.assertEqual(self.one("9223372036854775807 + 1"), 9223372036854775808)
        self.assertEqual(self.one("100000000000000000000 * 3"), 300000000000000000000)

    def test_keywords_case_insensitive(self):
        d = connect()
        d.execute("cReAtE tAbLe t (a iNtEgEr)")
        d.execute("InSeRt InTo t VaLuEs (1)")
        self.assertEqual(d.execute("sElEcT a As X fRoM T wHeRe a Is NoT nUlL"), [(1,)])
        self.assertEqual(d.columns, ["X"])


# ---------------------------------------------------------------- expressions
class Expr(Base):
    def test_null_comparisons(self):
        self.assertIsNone(self.one("NULL = NULL"))
        self.assertIsNone(self.one("NULL <> NULL"))
        self.assertIsNone(self.one("1 = NULL"))
        self.assertIsNone(self.one("NULL < 1"))
        self.assertEqual(self.one("NULL IS NULL"), 1)
        self.assertEqual(self.one("1 IS NULL"), 0)
        self.assertEqual(self.one("1 IS NOT NULL"), 1)
        self.assertEqual(self.one("NULL IS NOT NULL"), 0)
        self.assertEqual(self.one("(1 = NULL) IS NULL"), 1)

    def test_null_propagation(self):
        for e in ("NULL + 1", "1 - NULL", "NULL * NULL", "NULL / 2", "NULL % 2", "'a' || NULL",
                  "NULL LIKE 'a'", "'a' LIKE NULL", "-NULL", "NULL BETWEEN 1 AND 2"):
            self.assertIsNone(self.one(e), e)

    def test_and_or_truth_table(self):
        T, F, N = "1", "0", "NULL"
        cases = [(T, "AND", T, 1), (T, "AND", F, 0), (F, "AND", N, 0), (N, "AND", F, 0), (N, "AND", T, None),
                 (T, "AND", N, None), (N, "AND", N, None), (T, "OR", N, 1), (N, "OR", T, 1), (F, "OR", N, None),
                 (N, "OR", F, None), (N, "OR", N, None), (F, "OR", F, 0), (F, "OR", T, 1)]
        for a, op, b, want in cases:
            self.assertEqual(self.one("%s %s %s" % (a, op, b)), want, (a, op, b))
        self.assertIsNone(self.one("NOT NULL"))
        self.assertEqual(self.one("NOT 0"), 1)
        self.assertEqual(self.one("NOT 5"), 0)

    def test_where_keeps_only_true(self):
        d = mk("CREATE TABLE t (x INTEGER); INSERT INTO t VALUES (1),(2),(NULL)")
        self.assertEqual(self.sel("SELECT x FROM t WHERE x = NULL", d), [])
        self.assertEqual(self.sel("SELECT x FROM t WHERE x = 1", d), [(1,)])
        self.assertEqual(self.sel("SELECT x FROM t WHERE NOT (x = 1)", d), [(2,)])
        self.assertEqual(self.sel("SELECT x FROM t WHERE x <> 1 OR x IS NULL", d), [(2,), (None,)])
        self.assertEqual(self.sel("SELECT x FROM t WHERE x IS NULL", d), [(None,)])
        self.assertEqual(self.sel("SELECT x FROM t WHERE NOT x IS NULL", d), [(1,), (2,)])

    def test_numbers_as_conditions(self):
        d = mk("CREATE TABLE t (x INTEGER); INSERT INTO t VALUES (1),(2)")
        self.assertEqual(self.sel("SELECT x FROM t WHERE 0.5", d), [(1,), (2,)])
        self.assertEqual(self.sel("SELECT x FROM t WHERE 0.0", d), [])
        self.assertEqual(self.sel("SELECT x FROM t WHERE x - 1", d), [(2,)])
        self.assertEqual(self.one("NOT 0.0"), 1)
        self.assertEqual(self.one("2 AND 3"), 1)
        self.assertEqual(self.one("0 OR 7"), 1)

    def test_text_in_boolean_context(self):
        d = mk("CREATE TABLE t (x TEXT); INSERT INTO t VALUES ('a')")
        for sql in ("SELECT x FROM t WHERE x", "SELECT NOT 'a'", "SELECT 1 AND 'a'", "SELECT 'a' OR 1"):
            with self.assertRaises(ExecutionError):
                d.execute(sql)

    def test_no_short_circuit(self):
        self.xerr("0 AND 'a' < 1")
        self.xerr("1 OR 'a' < 1")
        self.xerr("COALESCE(1, 'a' + 1)")
        self.xerr("1 IN (1, 'a')")

    def test_integer_division(self):
        for e, want in (("7/2", 3), ("-7/2", -3), ("7/-2", -3), ("-7/-2", 3), ("6/3", 2), ("1/2", 0), ("-1/2", 0),
                        ("7.0/2", 3.5), ("7/2.0", 3.5), ("1/4.0", 0.25)):
            self.assertEqual(self.one(e), want, e)
        self.assertIsInstance(self.one("7/2"), int)
        self.assertIsInstance(self.one("6/2.0"), float)

    def test_division_by_zero_is_null(self):
        for e in ("1/0", "1.0/0", "1/0.0", "0/0", "5%0", "5.5%0", "5%0.0", "1/(2-2)"):
            self.assertIsNone(self.one(e), e)

    def test_modulo(self):
        for e, want in (("7%3", 1), ("-7%3", -1), ("7%-3", 1), ("-7%-3", -1), ("7.5%2", 1.5), ("-7.5%2", -1.5),
                        ("6%3", 0), ("2*3%4", 2)):
            self.assertEqual(self.one(e), want, e)

    def test_arithmetic_types(self):
        for e, want in (("1+1", "integer"), ("1+1.0", "real"), ("2*3", "integer"), ("2*3.0", "real"),
                        ("7/2", "integer"), ("7/2.0", "real"), ("-3", "integer"), ("-3.0", "real"),
                        ("5%2", "integer"), ("5%2.0", "real"), ("1.", "real"), ("NULL+1", "null")):
            self.assertEqual(self.one("TYPEOF(%s)" % e), want, e)

    def test_arithmetic_type_errors(self):
        for e in ("'a' + 1", "1 + 'a'", "-'a'", "+'a'", "1 || 2", "'a' || 1", "1 || 'a'", "'1' * 2"):
            self.xerr(e)

    def test_concat(self):
        self.assertEqual(self.one("'a' || 'b' || 'c'"), "abc")
        self.assertEqual(self.one("'a' || 'b' = 'ab'"), 1)
        self.assertEqual(self.one("'x' || '' "), "x")
        self.assertEqual(self.one("'a' || 'b' || 'c' LIKE 'a%'"), 1)

    def test_comparisons(self):
        for e, want in (("1 = 1.0", 1), ("1 <> 1.0", 0), ("2 > 1.5", 1), ("'a' < 'b'", 1), ("'B' < 'a'", 1),
                        ("'a' = 'A'", 0), ("'abc' < 'abd'", 1), ("'ab' < 'abc'", 1), ("'' < 'a'", 1),
                        ("1 != 2", 1), ("1 <> 1", 0), ("'a' >= 'a'", 1), ("'é' > 'z'", 1)):
            self.assertEqual(self.one(e), want, e)

    def test_comparison_type_errors(self):
        for e in ("1 = '1'", "'a' < 1", "1.5 > 'a'", "'1' <> 1"):
            self.xerr(e)

    def test_comparison_chain_is_left_associative(self):
        self.assertEqual(self.one("1 = 1 = 1"), 1)
        self.assertEqual(self.one("2 = 2 = 2"), 0)
        self.assertEqual(self.one("3 > 2 > 0"), 1)

    def test_precedence(self):
        for e, want in (("2 + 3 * 4", 14), ("(2 + 3) * 4", 20), ("10 - 2 - 3", 5), ("100 / 10 / 5", 2),
                        ("- 2 * 3", -6), ("-7 / 2", -3), ("1 OR 0 AND 0", 1), ("(1 OR 0) AND 0", 0),
                        ("NOT 1 = 2", 1), ("NOT 1 = 1 OR 1", 1), ("1 + 1 = 2 AND 2 * 2 = 4", 1), ("1 - 2 + 3", 2),
                        ("2 * 3 + 4 * 5", 26), ("-2 + 3", 1), ("1 < 2 = 1", 1)):
            self.assertEqual(self.one(e), want, e)

    def test_between(self):
        for e, want in (("5 BETWEEN 1 AND 10", 1), ("0 BETWEEN 1 AND 10", 0), ("5 NOT BETWEEN 1 AND 10", 0),
                        ("1 BETWEEN 1 AND 1", 1), ("5 BETWEEN 10 AND 1", 0), ("5 BETWEEN NULL AND 3", 0),
                        ("5 BETWEEN NULL AND 10", None), ("NULL NOT BETWEEN 1 AND 2", None),
                        ("5 NOT BETWEEN NULL AND 3", 1), ("'b' BETWEEN 'a' AND 'c'", 1),
                        ("1 + 1 BETWEEN 2 AND 1 + 1", 1), ("2 BETWEEN 1 AND 3 AND 0", 0),
                        ("1 BETWEEN 0 AND 2 OR 0", 1)):
            self.assertEqual(self.one(e), want, e)

    def test_in(self):
        for e, want in (("1 IN (1, 2)", 1), ("3 IN (1, 2)", 0), ("1 IN (2, NULL)", None), ("1 IN (1, NULL)", 1),
                        ("1 NOT IN (2, NULL)", None), ("3 NOT IN (1, 2)", 1), ("NULL IN (1)", None),
                        ("2 NOT IN (2, NULL)", 0), ("NULL NOT IN (1, 2)", None), ("1 IN (1.0)", 1),
                        ("'a' IN ('b', 'a')", 1), ("1 + 1 IN (2)", 1), ("NULL IN (NULL)", None),
                        ("3 IN (1, 2 + 1)", 1)):
            self.assertEqual(self.one(e), want, e)

    def test_like(self):
        for e, want in (("'abc' LIKE 'a%'", 1), ("'abc' LIKE 'A%'", 0), ("'abc' LIKE 'a_c'", 1),
                        ("'ac' LIKE 'a_c'", 0), ("'' LIKE '%'", 1), ("'' LIKE '_'", 0), ("'abc' LIKE 'ab'", 0),
                        ("'abc' LIKE '%b%'", 1), ("'abc' LIKE '%%c'", 1), ("'a.c' LIKE 'a.c'", 1),
                        ("'abc' LIKE 'a.c'", 0), ("'a\nb' LIKE 'a%b'", 1), ("'a\nb' LIKE 'a_b'", 1),
                        ("'a(b' LIKE 'a(b'", 1), ("'a+' LIKE 'a+'", 1), ("'aa' LIKE 'a+'", 0),
                        ("'[a]' LIKE '[a]'", 1), ("'a' LIKE '[a]'", 0), ("'a|b' LIKE 'a|b'", 1),
                        ("'a\\b' LIKE 'a\\b'", 1), ("'$' LIKE '$'", 1), ("'x' NOT LIKE 'y'", 1),
                        ("'x' NOT LIKE 'x'", 0), ("'abc' LIKE 'a' || '%'", 1), ("'ab' LIKE 'a^'", 0)):
            self.assertEqual(self.one(e), want, e)

    def test_like_type_errors(self):
        self.xerr("1 LIKE '1'")
        self.xerr("'1' LIKE 1")

    def test_scalar_functions(self):
        for e, want in (("UPPER('abc')", "ABC"), ("lower('ABC')", "abc"), ("UPPER('straße')", "STRAßE"),
                        ("LOWER('ÀB')", "Àb"), ("UPPER('é')", "é"), ("LENGTH('héllo')", 5),
                        ("LENGTH('\U0001F600')", 1), ("LENGTH('')", 0), ("ABS(-3)", 3), ("ABS(-2.5)", 2.5),
                        ("ABS(3)", 3), ("COALESCE(NULL, NULL, 3)", 3), ("COALESCE(NULL)", None),
                        ("COALESCE(1, 2)", 1), ("COALESCE(NULL, 'a', 1)", "a"), ("UPPER(NULL)", None),
                        ("LENGTH(NULL)", None), ("ABS(NULL)", None), ("TYPEOF(NULL)", "null"),
                        ("TYPEOF('a')", "text"), ("TYPEOF(1)", "integer"), ("TYPEOF(1.5)", "real"),
                        ("typeof(1 = 1)", "integer"), ("UPPER('a') || lower('B')", "Ab")):
            self.assertEqual(self.one(e), want, e)

    def test_function_type_errors(self):
        for e in ("UPPER(1)", "LOWER(1.5)", "LENGTH(5)", "ABS('a')"):
            self.xerr(e)

    def test_function_name_errors(self):
        d = mk("CREATE TABLE e (a INTEGER)")
        self.assertEqual(self.xmsg(d, "SELECT nosuch(1)"), "no such function: nosuch")
        self.assertEqual(self.xmsg(d, "SELECT NoSuch(1) FROM e"), "no such function: NoSuch")
        self.assertEqual(self.xmsg(d, "SELECT UPPER() FROM e"), "wrong number of arguments to UPPER")
        self.assertEqual(self.xmsg(d, "SELECT upper(1, 2) FROM e"), "wrong number of arguments to UPPER")
        self.assertEqual(self.xmsg(d, "SELECT coalesce() FROM e"), "wrong number of arguments to COALESCE")
        self.assertEqual(self.xmsg(d, "SELECT typeof(1, 2)"), "wrong number of arguments to TYPEOF")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM e WHERE foo(a) = 1"), "no such function: foo")

    def test_select_without_from(self):
        d = connect()
        self.assertEqual(d.execute("SELECT 1+1, 'a'"), [(2, "a")])
        self.assertEqual(d.columns, ["1+1", "'a'"])
        self.assertEqual(d.execute("SELECT 1 WHERE 0"), [])
        self.assertEqual(self.xmsg(d, "SELECT x"), "no such column: x")
        self.assertEqual(d.execute("SELECT COUNT(*)"), [(1,)])


# ---------------------------------------------------------------- DDL / storage rules
class DDL(Base):
    def test_create_and_duplicates(self):
        d = mk("CREATE TABLE T (a INTEGER)")
        self.assertEqual(self.xmsg(d, "CREATE TABLE t (b INTEGER)"), "table already exists: t")
        self.assertEqual(self.xmsg(d, "create table T (b INTEGER)"), "table already exists: T")
        self.assertEqual(d.execute("CREATE TABLE IF NOT EXISTS t (b TEXT)"), [])
        d.execute("INSERT INTO T VALUES (1)")
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,)])
        with self.assertRaises(ExecutionError):
            d.execute("SELECT b FROM t")

    def test_drop(self):
        d = mk("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1)")
        self.assertEqual(self.xmsg(d, "DROP TABLE nope"), "no such table: nope")
        self.assertEqual(d.execute("DROP TABLE IF EXISTS nope"), [])
        self.assertEqual(d.execute("drop table T"), [])
        self.assertEqual(self.xmsg(d, "SELECT * FROM t"), "no such table: t")
        d.execute("CREATE TABLE t (z TEXT)")
        self.assertEqual(d.execute("SELECT * FROM t"), [])

    def test_duplicate_column_in_create(self):
        d = connect()
        self.assertEqual(self.xmsg(d, "CREATE TABLE t (a INTEGER, A TEXT)"), "duplicate column name: A")
        self.assertEqual(self.xmsg(d, "CREATE TABLE t (a INTEGER, b TEXT, B REAL)"), "duplicate column name: B")
        self.assertEqual(self.xmsg(d, "SELECT * FROM t"), "no such table: t")

    def test_multiple_primary_keys(self):
        d = connect()
        self.assertEqual(self.xmsg(d, "CREATE TABLE tt (a INTEGER PRIMARY KEY, b INTEGER PRIMARY KEY)"),
                         "multiple primary keys for table tt")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM tt"), "no such table: tt")

    def test_default_checked_at_create(self):
        d = connect()
        self.assertEqual(self.xmsg(d, "CREATE TABLE t (a INTEGER DEFAULT 'x')"),
                         "type mismatch for column a: expected INTEGER, got TEXT")
        self.assertEqual(self.xmsg(d, "CREATE TABLE t (Bb TEXT DEFAULT 1.5)"),
                         "type mismatch for column Bb: expected TEXT, got REAL")
        self.assertEqual(self.xmsg(d, "SELECT * FROM t"), "no such table: t")

    def test_defaults(self):
        d = mk("CREATE TABLE t (a INTEGER, b TEXT DEFAULT 'x''y', c INTEGER DEFAULT -5, d REAL DEFAULT 2,"
               " e INTEGER DEFAULT NULL, f INTEGER DEFAULT +3, g REAL DEFAULT -1.5)")
        d.execute("INSERT INTO t (a) VALUES (1)")
        r = d.execute("SELECT * FROM t")
        self.assertEqual(r, [(1, "x'y", -5, 2.0, None, 3, -1.5)])
        self.assertIsInstance(r[0][3], float)
        d.execute("INSERT INTO t (a, c) VALUES (2, 9)")
        self.assertEqual(d.execute("SELECT b, c FROM t WHERE a = 2"), [("x'y", 9)])

    def test_constraints_any_order(self):
        d = mk("CREATE TABLE t (a INTEGER DEFAULT 1 NOT NULL UNIQUE, b TEXT UNIQUE NOT NULL DEFAULT 'q')")
        d.execute("INSERT INTO t VALUES (5, 'z')")
        d.execute("INSERT INTO t (b) VALUES ('w')")
        self.assertEqual(self.xmsg(d, "INSERT INTO t (b) VALUES ('v')"), "UNIQUE constraint failed: t.a")
        self.assertEqual(self.xmsg(d, "INSERT INTO t (a) VALUES (7), (8)"), "UNIQUE constraint failed: t.b")

    def test_primary_key_implies_not_null_unique(self):
        d = mk("CREATE TABLE t (id INTEGER PRIMARY KEY, v TEXT)")
        d.execute("INSERT INTO t VALUES (1, 'a')")
        self.assertEqual(self.xmsg(d, "INSERT INTO t VALUES (NULL, 'a')"), "NOT NULL constraint failed: t.id")
        self.assertEqual(self.xmsg(d, "INSERT INTO t VALUES (1, 'b')"), "UNIQUE constraint failed: t.id")
        self.assertEqual(self.xmsg(d, "INSERT INTO t (v) VALUES ('c')"), "NOT NULL constraint failed: t.id")
        self.assertEqual(self.xmsg(d, "UPDATE t SET id = NULL"), "NOT NULL constraint failed: t.id")

    def test_names_case_insensitive_everywhere(self):
        d = mk("CREATE TABLE MyTable (MyCol INTEGER, Other TEXT)")
        d.execute("insert into MYTABLE (mycol, OTHER) values (1, 'a')")
        d.execute("UPDATE mytable SET MYCOL = mycol + 1 WHERE MyTable.MYCOL = 1")
        self.assertEqual(d.execute("SELECT mytable.mycol, MYTABLE.other FROM mytable"), [(2, "a")])
        d.execute("DELETE FROM MYTABLE")
        self.assertEqual(d.execute("SELECT * FROM mytable"), [])


class Insert(Base):
    def setUp(self):
        self.db = mk("CREATE TABLE t (a INTEGER, b TEXT, c REAL)")

    def test_multi_row_and_order(self):
        self.assertEqual(self.sel("INSERT INTO t VALUES (3,'c',1),(1,'a',2),(2,'b',3)"), [])
        self.assertEqual(self.sel("SELECT a, b FROM t"), [(3, "c"), (1, "a"), (2, "b")])

    def test_column_list(self):
        self.sel("INSERT INTO t (c, a) VALUES (1.5, 7)")
        self.assertEqual(self.sel("SELECT * FROM t"), [(7, None, 1.5)])

    def test_value_count_mismatch(self):
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t VALUES (1, 'a')"), "expected 3 values, got 2")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES (1, 2)"), "expected 1 values, got 2")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t VALUES (1,'a',1),(2,'b')"), "expected 3 values, got 2")
        self.assertEqual(self.sel("SELECT COUNT(*) FROM t"), [(0,)])

    def test_unknown_and_duplicate_columns(self):
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a, Zed) VALUES (1, 2)"), "no such column: Zed")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a, A) VALUES (1, 2)"), "duplicate column name: A")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO nope VALUES (1)"), "no such table: nope")

    def test_type_mismatch_messages(self):
        for sql, msg in (("INSERT INTO t VALUES ('x', 'a', 1)", "type mismatch for column a: expected INTEGER, got TEXT"),
                         ("INSERT INTO t VALUES (3.0, 'a', 1)", "type mismatch for column a: expected INTEGER, got REAL"),
                         ("INSERT INTO t VALUES (1, 5, 1)", "type mismatch for column b: expected TEXT, got INTEGER"),
                         ("INSERT INTO t VALUES (1, 1.5, 1)", "type mismatch for column b: expected TEXT, got REAL"),
                         ("INSERT INTO t VALUES (1, 'a', 'z')", "type mismatch for column c: expected REAL, got TEXT")):
            self.assertEqual(self.xmsg(self.db, sql), msg)

    def test_type_mismatch_uses_declared_name(self):
        d = mk("CREATE TABLE t (Age INTEGER)")
        self.assertEqual(self.xmsg(d, "INSERT INTO t (AGE) VALUES ('x')"),
                         "type mismatch for column Age: expected INTEGER, got TEXT")
        self.assertEqual(self.xmsg(d, "INSERT INTO t (age) VALUES (1.5)"),
                         "type mismatch for column Age: expected INTEGER, got REAL")

    def test_real_column_stores_float(self):
        self.sel("INSERT INTO t (c) VALUES (1), (2.5), (NULL)")
        r = self.sel("SELECT c, TYPEOF(c) FROM t")
        self.assertEqual(r, [(1.0, "real"), (2.5, "real"), (None, "null")])
        self.assertIsInstance(r[0][0], float)

    def test_integer_expression_into_integer(self):
        self.sel("INSERT INTO t (a) VALUES (7/2), (2*3), (-1)")
        self.assertEqual(self.sel("SELECT a FROM t"), [(3,), (6,), (-1,)])
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES (7/2.0)"),
                         "type mismatch for column a: expected INTEGER, got REAL")

    def test_not_null_and_declared_spelling(self):
        d = mk("CREATE TABLE Emp2 (Id INTEGER, Name TEXT NOT NULL, Nick TEXT NOT NULL DEFAULT NULL)")
        self.assertEqual(self.xmsg(d, "INSERT INTO emp2 (id, name) VALUES (1, 'x')"),
                         "NOT NULL constraint failed: Emp2.Nick")
        self.assertEqual(self.xmsg(d, "INSERT INTO EMP2 (ID, NICK) VALUES (1, 'x')"),
                         "NOT NULL constraint failed: Emp2.Name")
        self.assertEqual(self.xmsg(d, "INSERT INTO emp2 VALUES (1, NULL, 'x')"),
                         "NOT NULL constraint failed: Emp2.Name")

    def test_unique_rules(self):
        d = mk("CREATE TABLE u (a INTEGER UNIQUE, b TEXT UNIQUE, c REAL UNIQUE)")
        d.execute("INSERT INTO u VALUES (NULL, NULL, NULL), (NULL, NULL, NULL)")
        d.execute("INSERT INTO u VALUES (1, 'a', 1.0), (2, 'A', 2.0)")
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (3, 'a', 3.0)"), "UNIQUE constraint failed: u.b")
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (3, 'z', 1)"), "UNIQUE constraint failed: u.c")
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (1, 'z', 9)"), "UNIQUE constraint failed: u.a")
        self.assertEqual(d.execute("SELECT COUNT(*) FROM u"), [(4,)])

    def test_unique_within_statement(self):
        d = mk("CREATE TABLE u (a INTEGER UNIQUE)")
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (1), (2), (1)"), "UNIQUE constraint failed: u.a")
        self.assertEqual(d.execute("SELECT * FROM u"), [])

    def test_statement_atomicity(self):
        d = mk("CREATE TABLE u (a INTEGER UNIQUE, b TEXT NOT NULL); INSERT INTO u VALUES (1, 'x')")
        for sql in ("INSERT INTO u VALUES (2, 'y'), (3, 'z'), (1, 'dup')",
                    "INSERT INTO u VALUES (4, 'y'), (5, NULL)",
                    "INSERT INTO u VALUES (6, 'y'), ('s', 'z')"):
            with self.assertRaises(ExecutionError):
                d.execute(sql)
            self.assertEqual(d.execute("SELECT * FROM u"), [(1, "x")])

    def test_value_expressions(self):
        self.sel("INSERT INTO t VALUES (1+1, 'a' || 'b', 1/2.0)")
        self.assertEqual(self.sel("SELECT * FROM t"), [(2, "ab", 0.5)])
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES (a)"), "no such column: a")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES (COUNT(*))"),
                         "misuse of aggregate function COUNT")

    def test_row_processing_order(self):
        # row 1 is processed completely before row 2 is looked at
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t VALUES ('x', 'a', 1), (1, 2)"),
                         "type mismatch for column a: expected INTEGER, got TEXT")
        d = mk("CREATE TABLE q (a INTEGER, b TEXT NOT NULL)")
        self.assertEqual(self.xmsg(d, "INSERT INTO q VALUES ('x', NULL)"),
                         "type mismatch for column a: expected INTEGER, got TEXT")
        d = mk("CREATE TABLE q (a INTEGER UNIQUE, b TEXT NOT NULL); INSERT INTO q VALUES (1, 'x')")
        self.assertEqual(self.xmsg(d, "INSERT INTO q VALUES (1, NULL)"), "NOT NULL constraint failed: q.b")

    def test_names_resolved_before_rows(self):
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES ('x'), (nosuch(1))"),
                         "no such function: nosuch")
        self.assertEqual(self.xmsg(self.db, "INSERT INTO t (a) VALUES ('x'), (zz)"), "no such column: zz")


# ---------------------------------------------------------------- UPDATE / DELETE
class UpdateDelete(Base):
    def setUp(self):
        self.db = mk("CREATE TABLE t (id INTEGER PRIMARY KEY, a INTEGER, b INTEGER, s TEXT, r REAL);"
                     "INSERT INTO t VALUES (1, 10, 20, 'x', 1.5), (2, 11, 21, 'y', 2.5), (3, NULL, 22, 'z', NULL)")

    def test_update_where(self):
        self.assertEqual(self.sel("UPDATE t SET a = a + 1 WHERE id <= 2"), [])
        self.assertEqual(self.sel("SELECT a FROM t"), [(11,), (12,), (None,)])

    def test_update_all_and_position(self):
        self.sel("UPDATE t SET s = s || '!'")
        self.assertEqual(self.sel("SELECT id, s FROM t"), [(1, "x!"), (2, "y!"), (3, "z!")])

    def test_update_swap(self):
        self.sel("UPDATE t SET a = b, b = a WHERE id = 1")
        self.assertEqual(self.sel("SELECT a, b FROM t WHERE id = 1"), [(20, 10)])
        self.sel("UPDATE t SET a = b, b = a + 100 WHERE id = 2")
        self.assertEqual(self.sel("SELECT a, b FROM t WHERE id = 2"), [(21, 111)])

    def test_update_unique_checked_at_end(self):
        self.sel("UPDATE t SET id = id + 1")
        self.assertEqual(self.sel("SELECT id FROM t"), [(2,), (3,), (4,)])
        self.sel("UPDATE t SET id = id - 1")
        self.assertEqual(self.sel("SELECT id FROM t"), [(1,), (2,), (3,)])

    def test_update_unique_violation_atomic(self):
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET id = 1"), "UNIQUE constraint failed: t.id")
        self.assertEqual(self.sel("SELECT id FROM t"), [(1,), (2,), (3,)])
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET id = 7 WHERE id > 1"), "UNIQUE constraint failed: t.id")
        self.assertEqual(self.sel("SELECT id FROM t"), [(1,), (2,), (3,)])

    def test_update_atomic_on_late_failure(self):
        d = mk("CREATE TABLE n (a INTEGER NOT NULL, b INTEGER); INSERT INTO n VALUES (1, 5), (2, NULL)")
        self.assertEqual(self.xmsg(d, "UPDATE n SET a = b"), "NOT NULL constraint failed: n.a")
        self.assertEqual(d.execute("SELECT * FROM n"), [(1, 5), (2, None)])

    def test_update_type_checks(self):
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET a = 1.5"), "type mismatch for column a: expected INTEGER, got REAL")
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET a = 4/2.0"), "type mismatch for column a: expected INTEGER, got REAL")
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET s = 5"), "type mismatch for column s: expected TEXT, got INTEGER")
        self.sel("UPDATE t SET a = 4/2")
        self.sel("UPDATE t SET r = 1")
        self.assertEqual(self.sel("SELECT a, TYPEOF(r) FROM t WHERE id = 1"), [(2, "real")])
        self.assertIsInstance(self.sel("SELECT r FROM t")[0][0], float)

    def test_update_where_null_and_errors(self):
        self.sel("UPDATE t SET b = 0 WHERE a > 10")
        self.assertEqual(self.sel("SELECT id FROM t WHERE b = 0"), [(2,)])
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET zz = 1"), "no such column: zz")
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET a = 1, A = 2"), "duplicate column name: A")
        self.assertEqual(self.xmsg(self.db, "UPDATE nope SET a = 1"), "no such table: nope")
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET a = 1 WHERE COUNT(*) > 0"),
                         "misuse of aggregate function COUNT")
        self.assertEqual(self.xmsg(self.db, "UPDATE t SET a = q.a"), "no such column: q.a")

    def test_delete(self):
        self.assertEqual(self.sel("DELETE FROM t WHERE a = 10"), [])
        self.assertEqual(self.sel("SELECT id FROM t"), [(2,), (3,)])
        self.sel("DELETE FROM t WHERE a < 0")     # NULL / false rows stay
        self.assertEqual(self.sel("SELECT COUNT(*) FROM t"), [(2,)])
        self.sel("DELETE FROM t WHERE a = NULL")
        self.assertEqual(self.sel("SELECT COUNT(*) FROM t"), [(2,)])
        self.sel("DELETE FROM t")
        self.assertEqual(self.sel("SELECT * FROM t"), [])

    def test_delete_atomic_and_errors(self):
        d = mk("CREATE TABLE m (a INTEGER, b TEXT); INSERT INTO m VALUES (1, NULL), (2, 'x')")
        with self.assertRaises(ExecutionError):
            d.execute("DELETE FROM m WHERE b < 5 OR a = 1")
        self.assertEqual(d.execute("SELECT COUNT(*) FROM m"), [(2,)])
        self.assertEqual(self.xmsg(d, "DELETE FROM nope"), "no such table: nope")
        self.assertEqual(self.xmsg(d, "DELETE FROM m WHERE zz = 1"), "no such column: zz")


# ---------------------------------------------------------------- SELECT
class SelectBasics(Emp):
    def test_columns_declared_names(self):
        d = mk("CREATE TABLE People (Name TEXT, AGE INTEGER); INSERT INTO People VALUES ('a', 1)")
        d.execute("select NAME, age from PEOPLE")
        self.assertEqual(d.columns, ["Name", "AGE"])
        with self.assertRaises(ExecutionError):
            d.execute("SELECT People.name FROM people p")  # alias hides the table name

    def test_columns_alias_as_written(self):
        d = mk("CREATE TABLE People (Name TEXT, AGE INTEGER)")
        d.execute("SELECT name AS Foo, age bar, AGE AS aGe FROM people")
        self.assertEqual(d.columns, ["Foo", "bar", "aGe"])

    def test_columns_expression_text(self):
        d = mk("CREATE TABLE People (Name TEXT, AGE INTEGER)")
        d.execute("SELECT age +  1, UPPER( name ) /* c */, age/*x*/-1,\n  'z' FROM people")
        self.assertEqual(d.columns, ["age +  1", "UPPER( name )", "age/*x*/-1", "'z'"])
        d.execute("SELECT count(*), Sum(age),  MAX( age ) FROM people")
        self.assertEqual(d.columns, ["count(*)", "Sum(age)", "MAX( age )"])
        d.execute("SELECT 'a' || 'b', -age, (age) FROM people")
        self.assertEqual(d.columns[:2], ["'a' || 'b'", "-age"])

    def test_columns_qualified_plain_ref(self):
        d = mk("CREATE TABLE People (Name TEXT)")
        d.execute("SELECT p.NAME FROM people p")
        self.assertEqual(d.columns, ["Name"])
        d.execute("SELECT PEOPLE.nAmE FROM people")
        self.assertEqual(d.columns, ["Name"])

    def test_columns_only_set_by_successful_select(self):
        d = connect()
        self.assertEqual(d.columns, [])
        d.executescript("CREATE TABLE t (A INTEGER); INSERT INTO t VALUES (1)")
        self.assertEqual(d.columns, [])
        d.execute("SELECT a FROM t")
        self.assertEqual(d.columns, ["A"])
        d.execute("INSERT INTO t VALUES (2)")
        d.execute("UPDATE t SET a = 3")
        d.execute("BEGIN")
        self.assertEqual(d.columns, ["A"])
        with self.assertRaises(ExecutionError):
            d.execute("SELECT nosuch FROM t")
        with self.assertRaises(SQLError):
            d.execute("SELECT FROM")
        self.assertEqual(d.columns, ["A"])
        d.execute("SELECT 1 AS one")
        self.assertEqual(d.columns, ["one"])

    def test_star_and_qualified_star(self):
        self.sel("SELECT * FROM Dept")
        self.assertEqual(self.db.columns, ["id", "Name"])
        self.sel("SELECT * FROM Emp e JOIN Dept d ON e.dept_id = d.id")
        self.assertEqual(self.db.columns, ["id", "name", "dept_id", "salary", "boss", "id", "Name"])
        r = self.sel("SELECT d.*, e.name FROM Emp e JOIN Dept d ON e.dept_id = d.id WHERE e.id = 3")
        self.assertEqual(r, [(2, "Ops", "Cy")])
        self.assertEqual(self.db.columns, ["id", "Name", "name"])
        self.assertEqual(self.xmsg(self.db, "SELECT z.* FROM Emp"), "no such table: z")

    def test_where_and_expressions(self):
        r = self.sel("SELECT name, salary * 2 AS dbl FROM Emp WHERE salary > 75 AND dept_id = 1")
        self.assertEqual(r, [("Ann", 200.0), ("Bob", 161.0)])
        self.assertEqual(self.sel("SELECT name FROM Emp WHERE name LIKE '_o%'"), [("Bob",)])
        self.assertEqual(self.sel("SELECT name FROM Emp WHERE id IN (2, 4, 9)"), [("Bob",), ("Di",)])
        self.assertEqual(self.sel("SELECT name FROM Emp WHERE salary BETWEEN 80 AND 90"), [("Bob",), ("Di",)])

    def test_order_by_nulls_first(self):
        self.assertEqual([r[0] for r in self.sel("SELECT name FROM Emp ORDER BY salary")],
                         ["Ed", "Cy", "Bob", "Di", "Ann"])
        self.assertEqual([r[0] for r in self.sel("SELECT name FROM Emp ORDER BY salary DESC")],
                         ["Ann", "Di", "Bob", "Cy", "Ed"])
        self.assertEqual([r[0] for r in self.sel("SELECT name FROM Emp ORDER BY salary ASC")],
                         ["Ed", "Cy", "Bob", "Di", "Ann"])

    def test_order_by_multiple_keys(self):
        r = self.sel("SELECT name FROM Emp ORDER BY dept_id ASC, salary DESC")
        self.assertEqual([x[0] for x in r], ["Di", "Ann", "Bob", "Cy", "Ed"])
        r = self.sel("SELECT name FROM Emp ORDER BY dept_id DESC, salary")
        self.assertEqual([x[0] for x in r], ["Ed", "Cy", "Bob", "Ann", "Di"])

    def test_order_by_is_stable(self):
        d = mk("CREATE TABLE s (k INTEGER, tag TEXT); INSERT INTO s VALUES (1,'a'),(2,'b'),(1,'c'),(2,'d'),(NULL,'e'),(NULL,'f')")
        self.assertEqual([r[0] for r in self.sel("SELECT tag FROM s ORDER BY k", d)], list("efacbd"))
        self.assertEqual([r[0] for r in self.sel("SELECT tag FROM s ORDER BY k DESC", d)], list("bdacef"))
        self.assertEqual([r[0] for r in self.sel("SELECT tag FROM s ORDER BY k, tag DESC", d)], list("fecadb"))
        self.assertEqual([r[0] for r in self.sel("SELECT tag FROM s ORDER BY 1 = 1", d)], list("abcdef"))

    def test_order_by_text_code_points(self):
        d = mk("CREATE TABLE s (v TEXT); INSERT INTO s VALUES ('b'),('B'),('a'),('Z'),('é'),('')")
        self.assertEqual([r[0] for r in self.sel("SELECT v FROM s ORDER BY v", d)], ["", "B", "Z", "a", "b", "é"])

    def test_order_by_alias_position_expression(self):
        d = mk("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1),(2),(3)")
        self.assertEqual(self.sel("SELECT -a AS a FROM t ORDER BY a", d), [(-3,), (-2,), (-1,)])
        self.assertEqual(self.sel("SELECT -a AS a FROM t ORDER BY t.a", d), [(-1,), (-2,), (-3,)])
        self.assertEqual(self.sel("SELECT a AS X FROM t ORDER BY x DESC", d), [(3,), (2,), (1,)])
        self.assertEqual(self.sel("SELECT a FROM t ORDER BY -a", d), [(3,), (2,), (1,)])
        self.assertEqual(self.sel("SELECT a, -a FROM t ORDER BY 2", d), [(3, -3), (2, -2), (1, -1)])
        self.assertEqual(self.sel("SELECT -a, a FROM t ORDER BY 2 DESC", d), [(-3, 3), (-2, 2), (-1, 1)])
        self.assertEqual(self.sel("SELECT a FROM t ORDER BY a DESC, 1", d), [(3,), (2,), (1,)])

    def test_order_by_not_in_output(self):
        r = self.sel("SELECT name FROM Emp ORDER BY boss DESC, id")
        self.assertEqual([x[0] for x in r], ["Ed", "Di", "Bob", "Cy", "Ann"])

    def test_order_by_position_out_of_range(self):
        self.assertEqual(self.xmsg(self.db, "SELECT name FROM Emp ORDER BY 2"), "ORDER BY position 2 out of range")
        self.assertEqual(self.xmsg(self.db, "SELECT name FROM Emp ORDER BY 0"), "ORDER BY position 0 out of range")

    def test_order_by_mixed_types_error(self):
        d = mk("CREATE TABLE t (n INTEGER); INSERT INTO t VALUES (1), (NULL), (2)")
        with self.assertRaises(ExecutionError):
            d.execute("SELECT COALESCE(n, 'z') FROM t ORDER BY 1")
        self.assertEqual(d.execute("SELECT n FROM t ORDER BY COALESCE(n, 0) DESC"), [(2,), (1,), (None,)])

    def test_limit_offset(self):
        q = "SELECT id FROM Emp ORDER BY id "
        self.assertEqual(self.sel(q + "LIMIT 2"), [(1,), (2,)])
        self.assertEqual(self.sel(q + "LIMIT 2 OFFSET 1"), [(2,), (3,)])
        self.assertEqual(self.sel(q + "LIMIT 0"), [])
        self.assertEqual(self.sel(q + "LIMIT 10 OFFSET 4"), [(5,)])
        self.assertEqual(self.sel(q + "LIMIT 10 OFFSET 9"), [])
        self.assertEqual(self.sel(q + "DESC LIMIT 1 OFFSET 0"), [(5,)])
        self.assertEqual(self.sel("SELECT id FROM Emp LIMIT 100"), [(1,), (2,), (3,), (4,), (5,)])

    def test_distinct(self):
        self.assertEqual(self.sel("SELECT DISTINCT dept_id FROM Emp"), [(1,), (2,), (None,)])
        self.assertEqual(self.sel("SELECT DISTINCT dept_id FROM Emp ORDER BY dept_id DESC"), [(2,), (1,), (None,)])
        self.assertEqual(self.sel("SELECT DISTINCT dept_id FROM Emp ORDER BY dept_id LIMIT 2"), [(None,), (1,)])
        self.assertEqual(self.sel("SELECT DISTINCT dept_id, boss FROM Emp WHERE id <= 3"), [(1, None), (1, 1), (2, 1)])
        self.assertEqual(self.sel("SELECT DISTINCT 1 FROM Emp"), [(1,)])
        self.assertEqual(self.sel("SELECT DISTINCT NULL FROM Emp"), [(None,)])

    def test_distinct_keeps_first_then_orders(self):
        self.assertEqual(self.sel("SELECT DISTINCT dept_id FROM Emp ORDER BY id DESC"), [(None,), (2,), (1,)])
        self.assertEqual(self.sel("SELECT DISTINCT dept_id FROM Emp ORDER BY id"), [(1,), (2,), (None,)])

    def test_name_resolution_errors(self):
        d = self.db
        self.assertEqual(self.xmsg(d, "SELECT Foo FROM Emp"), "no such column: Foo")
        self.assertEqual(self.xmsg(d, "SELECT Emp.Foo FROM Emp"), "no such column: Emp.Foo")
        self.assertEqual(self.xmsg(d, "SELECT q.id FROM Emp"), "no such column: q.id")
        self.assertEqual(self.xmsg(d, "SELECT * FROM Nope"), "no such table: Nope")
        self.assertEqual(self.xmsg(d, "SELECT id AS x FROM Emp WHERE x > 1"), "no such column: x")

    def test_resolution_before_rows(self):
        d = mk("CREATE TABLE e (a INTEGER)")
        for sql in ("SELECT nosuch FROM e", "SELECT a FROM e WHERE nosuch = 1", "SELECT a FROM e ORDER BY nosuch",
                    "SELECT a FROM e GROUP BY nosuch", "SELECT a FROM e HAVING nosuch > 1",
                    "SELECT a FROM e JOIN e e2 ON e2.zz = 1"):
            with self.assertRaises(ExecutionError):
                d.execute(sql)

    def test_alias_forms(self):
        self.sel("SELECT id AS x, name y FROM Emp")
        self.assertEqual(self.db.columns, ["x", "y"])
        self.assertEqual(self.sel("SELECT e.id FROM Emp AS e WHERE e.id = 1"), [(1,)])
        self.assertEqual(self.sel("SELECT e.id FROM Emp e WHERE e.id = 1"), [(1,)])


class Aggregates(Emp):
    def test_group_by_values(self):
        r = self.sel("SELECT dept_id, COUNT(*), COUNT(salary), SUM(salary), AVG(salary), MIN(name), MAX(salary)"
                     " FROM Emp GROUP BY dept_id")
        self.assertEqual(r, [(1, 2, 2, 180.5, 90.25, "Ann", 100.0),
                             (2, 2, 1, 70.0, 70.0, "Cy", 70.0),
                             (None, 1, 1, 90.0, 90.0, "Di", 90.0)])

    def test_count_star_vs_column(self):
        self.assertEqual(self.sel("SELECT COUNT(*), COUNT(salary), COUNT(dept_id), COUNT(name) FROM Emp"),
                         [(5, 4, 4, 5)])

    def test_whole_table_aggregates(self):
        self.assertEqual(self.sel("SELECT SUM(salary), AVG(salary), MIN(salary), MAX(salary) FROM Emp"),
                         [(340.5, 85.125, 70.0, 100.0)])
        r = self.sel("SELECT SUM(id), AVG(id), MIN(id), MAX(id) FROM Emp")
        self.assertEqual(r, [(15, 3.0, 1, 5)])
        self.assertEqual([type(x) for x in r[0]], [int, float, int, int])

    def test_aggregates_over_zero_rows(self):
        self.assertEqual(self.sel("SELECT COUNT(*), COUNT(id), SUM(id), AVG(id), MIN(id), MAX(id) FROM Emp WHERE id > 99"),
                         [(0, 0, None, None, None, None)])
        d = mk("CREATE TABLE z (a INTEGER)")
        self.assertEqual(self.sel("SELECT COUNT(*) FROM z", d), [(0,)])
        self.assertEqual(self.sel("SELECT COUNT(*) FROM z GROUP BY a", d), [])
        self.assertEqual(self.sel("SELECT a, SUM(a) FROM z GROUP BY a", d), [])

    def test_aggregates_all_null(self):
        d = mk("CREATE TABLE z (a INTEGER); INSERT INTO z VALUES (NULL), (NULL)")
        self.assertEqual(self.sel("SELECT COUNT(*), COUNT(a), SUM(a), AVG(a), MIN(a), MAX(a) FROM z", d),
                         [(2, 0, None, None, None, None)])

    def test_sum_types(self):
        d = mk("CREATE TABLE z (i INTEGER, r REAL); INSERT INTO z VALUES (1, 1), (2, 2), (NULL, NULL)")
        r = self.sel("SELECT SUM(i), SUM(r), SUM(i + r), SUM(i * 1.0), AVG(i), TYPEOF(SUM(i)), TYPEOF(SUM(r)) FROM z", d)
        self.assertEqual(r, [(3, 3.0, 6.0, 3.0, 1.5, "integer", "real")])
        self.assertIsInstance(r[0][0], int)
        self.assertIsInstance(r[0][1], float)

    def test_min_max_text_and_mixed(self):
        d = mk("CREATE TABLE z (s TEXT, n INTEGER); INSERT INTO z VALUES ('b', 1), ('B', NULL), ('a', 2)")
        self.assertEqual(self.sel("SELECT MIN(s), MAX(s) FROM z", d), [("B", "b")])
        with self.assertRaises(ExecutionError):
            d.execute("SELECT MIN(COALESCE(n, 'x')) FROM z")
        with self.assertRaises(ExecutionError):
            d.execute("SELECT SUM(s) FROM z")

    def test_having(self):
        r = self.sel("SELECT dept_id FROM Emp GROUP BY dept_id HAVING COUNT(*) > 1")
        self.assertEqual(r, [(1,), (2,)])
        r = self.sel("SELECT dept_id FROM Emp GROUP BY dept_id HAVING SUM(salary) > 100")
        self.assertEqual(r, [(1,)])
        r = self.sel("SELECT dept_id, COUNT(*) FROM Emp GROUP BY dept_id HAVING dept_id IS NULL")
        self.assertEqual(r, [(None, 1)])
        r = self.sel("SELECT dept_id FROM Emp GROUP BY dept_id HAVING MAX(salary) = NULL")
        self.assertEqual(r, [])

    def test_having_without_group_by(self):
        self.assertEqual(self.sel("SELECT COUNT(*) FROM Emp HAVING COUNT(*) > 3"), [(5,)])
        self.assertEqual(self.sel("SELECT COUNT(*) FROM Emp HAVING COUNT(*) > 10"), [])
        self.assertEqual(self.sel("SELECT 1 FROM Emp HAVING 1"), [(1,)])
        self.assertEqual(self.sel("SELECT 1 FROM Emp WHERE id > 99 HAVING 1"), [(1,)])

    def test_group_order_of_first_appearance(self):
        d = mk("CREATE TABLE g (k TEXT, v INTEGER); INSERT INTO g VALUES ('b',1),('a',2),('b',3),(NULL,4),('a',5),(NULL,6)")
        self.assertEqual(self.sel("SELECT k, SUM(v) FROM g GROUP BY k", d), [("b", 4), ("a", 7), (None, 10)])
        self.assertEqual(self.sel("SELECT k, SUM(v) FROM g GROUP BY k ORDER BY k", d), [(None, 10), ("a", 7), ("b", 4)])

    def test_group_by_multiple_and_int_real_equal(self):
        d = mk("CREATE TABLE g (a INTEGER, b TEXT, r REAL); INSERT INTO g VALUES (1,'x',1),(1,'x',1.0),(1,'y',2),(2,'x',1)")
        self.assertEqual(self.sel("SELECT a, b, COUNT(*) FROM g GROUP BY a, b", d), [(1, "x", 2), (1, "y", 1), (2, "x", 1)])
        self.assertEqual(self.sel("SELECT COUNT(*) FROM g GROUP BY r", d), [(3,), (1,)])

    def test_order_by_aggregate(self):
        r = self.sel("SELECT dept_id, COUNT(*) FROM Emp GROUP BY dept_id ORDER BY COUNT(*) DESC, dept_id")
        self.assertEqual(r, [(1, 2), (2, 2), (None, 1)])
        r = self.sel("SELECT COUNT(*) AS n FROM Emp GROUP BY dept_id ORDER BY dept_id DESC")
        self.assertEqual(r, [(2,), (2,), (1,)])
        r = self.sel("SELECT dept_id FROM Emp GROUP BY dept_id ORDER BY SUM(salary) DESC")
        self.assertEqual(r, [(1,), (None,), (2,)])

    def test_group_expression_of_group_column(self):
        r = self.sel("SELECT dept_id + 1, COUNT(*) * 10 FROM Emp GROUP BY dept_id")
        self.assertEqual(r, [(2, 20), (3, 20), (None, 10)])

    def test_group_errors(self):
        d = self.db
        for sql in ("SELECT name, COUNT(*) FROM Emp", "SELECT name FROM Emp GROUP BY dept_id",
                    "SELECT * FROM Emp GROUP BY dept_id", "SELECT dept_id + name FROM Emp GROUP BY dept_id",
                    "SELECT dept_id FROM Emp GROUP BY dept_id HAVING name > 'a'",
                    "SELECT COUNT(*) FROM Emp GROUP BY dept_id ORDER BY name",
                    "SELECT id FROM Emp HAVING 1", "SELECT dept_id + 1 FROM Emp GROUP BY dept_id + 1",
                    "SELECT id, COUNT(*) FROM Emp ORDER BY id"):
            with self.assertRaises(ExecutionError, msg=sql):
                d.execute(sql)
        e = mk("CREATE TABLE e (a INTEGER, b INTEGER)")
        with self.assertRaises(ExecutionError):
            e.execute("SELECT b, COUNT(*) FROM e")

    def test_aggregate_misuse(self):
        d = self.db
        self.assertEqual(self.xmsg(d, "SELECT id FROM Emp WHERE COUNT(*) > 1"), "misuse of aggregate function COUNT")
        self.assertEqual(self.xmsg(d, "SELECT SUM(COUNT(*)) FROM Emp"), "misuse of aggregate function COUNT")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp GROUP BY MAX(id)"), "misuse of aggregate function MAX")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp e JOIN Dept d ON SUM(d.id) > 1"),
                         "misuse of aggregate function SUM")
        self.assertEqual(self.xmsg(d, "SELECT COUNT(id, name) FROM Emp"), "wrong number of arguments to COUNT")
        self.assertEqual(self.xmsg(d, "SELECT SUM() FROM Emp"), "wrong number of arguments to SUM")
        self.assertEqual(self.xmsg(d, "SELECT max(id, 1) FROM Emp"), "wrong number of arguments to MAX")

    def test_aggregates_in_expressions(self):
        self.assertEqual(self.sel("SELECT MAX(id) - MIN(id), COUNT(*) + 1, UPPER(MIN(name)) FROM Emp"), [(4, 6, "ANN")])
        self.assertEqual(self.sel("SELECT SUM(id * 2) FROM Emp WHERE id > 2"), [(24,)])
        self.assertEqual(self.sel("SELECT COUNT(*) FROM Emp ORDER BY COUNT(*)"), [(5,)])


class Joins(Emp):
    def test_inner_join(self):
        r = self.sel("SELECT e.name, d.Name FROM Emp e JOIN Dept d ON e.dept_id = d.id")
        self.assertEqual(r, [("Ann", "Eng"), ("Bob", "Eng"), ("Cy", "Ops"), ("Ed", "Ops")])
        r2 = self.sel("SELECT e.name, d.Name FROM Emp AS e INNER JOIN Dept AS d ON d.id = e.dept_id")
        self.assertEqual(r2, r)

    def test_natural_join_order_is_left_outermost(self):
        r = self.sel("SELECT d.id, e.id FROM Dept d JOIN Emp e ON e.dept_id = d.id")
        self.assertEqual(r, [(1, 1), (1, 2), (2, 3), (2, 5)])
        r = self.sel("SELECT d.id, e.id FROM Dept d JOIN Emp e ON 1")
        self.assertEqual(r[:6], [(1, 1), (1, 2), (1, 3), (1, 4), (1, 5), (2, 1)])
        self.assertEqual(len(r), 15)

    def test_left_join(self):
        r = self.sel("SELECT e.name, d.Name FROM Emp e LEFT JOIN Dept d ON e.dept_id = d.id")
        self.assertEqual(r, [("Ann", "Eng"), ("Bob", "Eng"), ("Cy", "Ops"), ("Di", None), ("Ed", "Ops")])
        r = self.sel("SELECT d.Name, e.name FROM Dept d LEFT OUTER JOIN Emp e ON e.dept_id = d.id")
        self.assertEqual(r, [("Eng", "Ann"), ("Eng", "Bob"), ("Ops", "Cy"), ("Ops", "Ed"), ("Empty", None)])

    def test_left_join_on_vs_where(self):
        r = self.sel("SELECT d.Name, e.name FROM Dept d LEFT JOIN Emp e ON e.dept_id = d.id AND e.salary > 75")
        self.assertEqual(r, [("Eng", "Ann"), ("Eng", "Bob"), ("Ops", None), ("Empty", None)])
        r = self.sel("SELECT d.Name FROM Dept d LEFT JOIN Emp e ON e.dept_id = d.id WHERE e.id IS NULL")
        self.assertEqual(r, [("Empty",)])
        r = self.sel("SELECT d.Name, e.name FROM Dept d LEFT JOIN Emp e ON e.dept_id = d.id WHERE e.salary > 75")
        self.assertEqual(r, [("Eng", "Ann"), ("Eng", "Bob")])

    def test_left_join_aggregates(self):
        r = self.sel("SELECT d.Name, COUNT(e.id), COUNT(*) FROM Dept d LEFT JOIN Emp e ON e.dept_id = d.id GROUP BY d.Name")
        self.assertEqual(r, [("Eng", 2, 2), ("Ops", 2, 2), ("Empty", 0, 1)])
        r = self.sel("SELECT d.Name, SUM(e.salary) FROM Dept d LEFT JOIN Emp e ON e.dept_id = d.id GROUP BY d.Name"
                     " ORDER BY 2 DESC")
        self.assertEqual(r, [("Eng", 180.5), ("Ops", 70.0), ("Empty", None)])

    def test_null_never_joins(self):
        d = mk("CREATE TABLE a (k INTEGER); CREATE TABLE b (k INTEGER); INSERT INTO a VALUES (NULL), (1);"
               "INSERT INTO b VALUES (NULL), (1)")
        self.assertEqual(self.sel("SELECT a.k, b.k FROM a JOIN b ON a.k = b.k", d), [(1, 1)])
        self.assertEqual(self.sel("SELECT a.k, b.k FROM a LEFT JOIN b ON a.k = b.k", d), [(None, None), (1, 1)])

    def test_ambiguous_columns(self):
        d = self.db
        for col in ("id", "ID", "name"):
            self.assertEqual(self.xmsg(d, "SELECT %s FROM Emp JOIN Dept ON Emp.dept_id = Dept.id" % col),
                             "ambiguous column name: " + col)
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp e JOIN Dept d ON id = 1"), "ambiguous column name: id")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp e JOIN Dept d ON e.dept_id = d.id WHERE id = 1"),
                         "ambiguous column name: id")
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp e JOIN Dept d ON 1 ORDER BY id"), "ambiguous column name: id")

    def test_ambiguity_even_when_empty(self):
        d = mk("CREATE TABLE a (x INTEGER); CREATE TABLE b (x INTEGER)")
        self.assertEqual(self.xmsg(d, "SELECT x FROM a JOIN b ON 1"), "ambiguous column name: x")
        self.assertEqual(self.xmsg(d, "SELECT a.x FROM a JOIN b ON x = 1"), "ambiguous column name: x")
        self.assertEqual(d.execute("SELECT a.x, b.x FROM a JOIN b ON a.x = b.x"), [])

    def test_self_join(self):
        r = self.sel("SELECT e.name, b.name FROM Emp e LEFT JOIN Emp b ON e.boss = b.id ORDER BY e.id")
        self.assertEqual(r, [("Ann", None), ("Bob", "Ann"), ("Cy", "Ann"), ("Di", "Bob"), ("Ed", "Cy")])
        self.assertEqual(self.db.columns, ["name", "name"])

    def test_duplicate_source_names(self):
        for sql in ("SELECT * FROM Emp JOIN Emp ON 1", "SELECT * FROM Emp e JOIN Dept e ON 1",
                    "SELECT * FROM Emp JOIN Dept emp ON 1", "SELECT * FROM Emp EMP JOIN Dept d ON 1 JOIN Dept D ON 1"):
            with self.assertRaises(ExecutionError, msg=sql):
                self.db.execute(sql)

    def test_alias_hides_table_name(self):
        self.assertEqual(self.xmsg(self.db, "SELECT Emp.id FROM Emp e"), "no such column: Emp.id")
        self.assertEqual(self.xmsg(self.db, "SELECT e.id FROM Emp"), "no such column: e.id")
        self.assertEqual(self.sel("SELECT Emp.id FROM Emp JOIN Dept d ON Emp.dept_id = d.id WHERE d.id = 2 AND Emp.id = 3"), [(3,)])

    def test_on_sees_only_tables_so_far(self):
        d = self.db
        self.assertEqual(self.xmsg(d, "SELECT 1 FROM Emp e JOIN Dept d ON d.id = x.id JOIN Dept x ON 1"),
                         "no such column: x.id")
        r = self.sel("SELECT e.id, d.id, x.id FROM Emp e JOIN Dept d ON e.dept_id = d.id"
                     " JOIN Dept x ON x.id = e.id WHERE e.id <= 3")
        self.assertEqual(r, [(1, 1, 1), (2, 1, 2), (3, 2, 3)])

    def test_three_way_left_joins(self):
        r = self.sel("SELECT e.name, d.Name, b.name FROM Emp e LEFT JOIN Dept d ON e.dept_id = d.id"
                     " LEFT JOIN Emp b ON e.boss = b.id WHERE e.id IN (1, 4) ORDER BY e.id")
        self.assertEqual(r, [("Ann", "Eng", None), ("Di", None, "Bob")])


# ---------------------------------------------------------------- transactions
class Transactions(Base):
    def setUp(self):
        self.db = mk("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1), (2)")

    def test_commit(self):
        d = self.db
        self.assertFalse(d.in_transaction)
        self.assertEqual(d.execute("BEGIN"), [])
        self.assertTrue(d.in_transaction)
        d.execute("INSERT INTO t VALUES (3)")
        self.assertEqual(d.execute("COMMIT"), [])
        self.assertFalse(d.in_transaction)
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,), (3,)])

    def test_rollback_dml(self):
        d = self.db
        d.execute("BEGIN")
        d.execute("INSERT INTO t VALUES (3)")
        d.execute("UPDATE t SET a = a * 10")
        d.execute("DELETE FROM t WHERE a = 10")
        self.assertEqual(d.execute("SELECT a FROM t"), [(20,), (30,)])
        d.execute("ROLLBACK")
        self.assertFalse(d.in_transaction)
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,)])

    def test_rollback_ddl(self):
        d = self.db
        d.execute("BEGIN")
        d.execute("CREATE TABLE n (x TEXT)")
        d.execute("INSERT INTO n VALUES ('q')")
        d.execute("DROP TABLE t")
        d.execute("CREATE TABLE t (z TEXT)")
        d.execute("ROLLBACK")
        self.assertEqual(d.execute("SELECT * FROM t"), [(1,), (2,)])
        self.assertEqual(d.columns, ["a"])
        self.assertEqual(self.xmsg(d, "SELECT * FROM n"), "no such table: n")

    def test_rollback_drop_restores_data_and_constraints(self):
        d = mk("CREATE TABLE u (a INTEGER UNIQUE NOT NULL DEFAULT 9); INSERT INTO u VALUES (1)")
        d.executescript("BEGIN; DROP TABLE u; ROLLBACK")
        self.assertEqual(d.execute("SELECT a FROM u"), [(1,)])
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (1)"), "UNIQUE constraint failed: u.a")
        self.assertEqual(self.xmsg(d, "INSERT INTO u VALUES (NULL)"), "NOT NULL constraint failed: u.a")

    def test_begin_errors(self):
        d = self.db
        d.execute("BEGIN")
        self.assertEqual(self.xmsg(d, "BEGIN"), "cannot start a transaction within a transaction")
        self.assertTrue(d.in_transaction)
        d.execute("COMMIT")
        self.assertEqual(self.xmsg(d, "COMMIT"), "no transaction is active")
        self.assertEqual(self.xmsg(d, "ROLLBACK"), "no transaction is active")

    def test_failing_statement_keeps_transaction(self):
        d = self.db
        d.execute("BEGIN")
        d.execute("INSERT INTO t VALUES (3)")
        with self.assertRaises(ExecutionError):
            d.execute("INSERT INTO t VALUES (4), ('x')")
        self.assertTrue(d.in_transaction)
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,), (3,)])
        d.execute("COMMIT")
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,), (3,)])

    def test_transaction_keywords(self):
        d = self.db
        d.execute("begin transaction")
        d.execute("insert into t values (3)")
        d.execute("Rollback Transaction")
        self.assertEqual(d.execute("SELECT COUNT(*) FROM t"), [(2,)])
        d.executescript("BEGIN TRANSACTION; INSERT INTO t VALUES (4); COMMIT TRANSACTION")
        self.assertEqual(d.execute("SELECT COUNT(*) FROM t"), [(3,)])

    def test_script_with_transaction(self):
        d = self.db
        d.executescript("BEGIN; INSERT INTO t VALUES (3); ROLLBACK; INSERT INTO t VALUES (4);")
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,), (4,)])
        with self.assertRaises(ExecutionError):
            d.executescript("BEGIN; INSERT INTO t VALUES (5); INSERT INTO t VALUES ('x'); COMMIT")
        self.assertTrue(d.in_transaction)
        d.execute("ROLLBACK")
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,), (2,), (4,)])

    def test_close_rolls_back(self):
        d = self.db
        d.execute("BEGIN")
        d.execute("INSERT INTO t VALUES (3)")
        d.close()
        self.assertFalse(d.in_transaction)


# ---------------------------------------------------------------- persistence
class Persistence(Base):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name
        self.path = os.path.join(self.dir, "test.db")

    def read(self):
        with open(self.path, encoding="utf-8", newline="") as f:
            return f.read()

    def test_file_created_lazily(self):
        d = connect(self.path)
        self.assertFalse(os.path.exists(self.path))
        d.execute("SELECT 1")
        self.assertFalse(os.path.exists(self.path))
        with self.assertRaises(ExecutionError):
            d.execute("DROP TABLE nope")
        self.assertFalse(os.path.exists(self.path))
        d.execute("CREATE TABLE t (a INTEGER)")
        self.assertTrue(os.path.exists(self.path))
        self.assertTrue(self.read().startswith("MINISQL 1\n"))

    def test_round_trip(self):
        d = connect(self.path)
        d.executescript("CREATE TABLE Users (Id INTEGER PRIMARY KEY, Name TEXT NOT NULL, Score REAL DEFAULT 1.5);"
                        "INSERT INTO Users VALUES (2, 'b', 2.5), (1, 'a', NULL);"
                        "INSERT INTO Users (Id, Name) VALUES (3, 'c')")
        e = connect(self.path)
        self.assertEqual(e.execute("SELECT * FROM users"), [(2, "b", 2.5), (1, "a", None), (3, "c", 1.5)])
        self.assertEqual(e.columns, ["Id", "Name", "Score"])

    def test_file_format(self):
        d = connect(self.path)
        d.executescript("CREATE TABLE T1 (a INTEGER PRIMARY KEY, B TEXT NOT NULL DEFAULT 'q', c REAL UNIQUE);"
                        "INSERT INTO T1 VALUES (1, 'x', 1.0), (2, 'yé', NULL);"
                        "CREATE TABLE t2 (z INTEGER)")
        text = self.read()
        self.assertTrue(text.endswith("\n"))
        self.assertNotIn("\r", text)
        self.assertEqual(text, text.encode("ascii").decode("ascii"))
        lines = text.split("\n")[:-1]
        self.assertEqual(lines[0], "MINISQL 1")
        h = json.loads(lines[1])
        self.assertEqual(h["table"], "T1")
        self.assertEqual(h["rows"], 2)
        self.assertEqual([c["name"] for c in h["columns"]], ["a", "B", "c"])
        self.assertEqual([c["type"] for c in h["columns"]], ["INTEGER", "TEXT", "REAL"])
        self.assertEqual([c["primary_key"] for c in h["columns"]], [True, False, False])
        self.assertEqual([c["not_null"] for c in h["columns"]][1], True)
        self.assertEqual([c["unique"] for c in h["columns"]][2], True)
        self.assertEqual([c["default"] for c in h["columns"]], [None, "q", None])
        for c in h["columns"]:
            self.assertEqual(set(c), {"name", "type", "primary_key", "not_null", "unique", "default"})
        self.assertEqual(json.loads(lines[2]), [1, "x", 1.0])
        self.assertEqual(json.loads(lines[3]), [2, "yé", None])
        h2 = json.loads(lines[4])
        self.assertEqual((h2["table"], h2["rows"], len(lines)), ("t2", 0, 5))

    def test_value_fidelity(self):
        d = connect(self.path)
        d.execute("CREATE TABLE v (i INTEGER, r REAL, s TEXT)")
        vals = [(2 ** 70, 1.0, "café \U0001F600"), (-5, 0.1 + 0.2, "line1\nline2\ttab \"q\" 'a' \\ /"),
                (0, 1e300, ""), (None, 1.5e-7, None), (7, -3.0, "NULL")]
        for row in vals:
            d.execute("INSERT INTO v VALUES (%s, %r, %s)" % (
                "NULL" if row[0] is None else row[0], row[1],
                "NULL" if row[2] is None else "'" + row[2].replace("'", "''") + "'"))
        got = connect(self.path).execute("SELECT * FROM v")
        self.assertEqual(got, vals)
        self.assertEqual([type(r[1]) for r in got], [float] * 5)
        self.assertIs(type(got[0][0]), int)

    def test_constraints_survive_reopen(self):
        d = connect(self.path)
        d.executescript("CREATE TABLE Acc (Id INTEGER PRIMARY KEY, Email TEXT UNIQUE, Nm TEXT NOT NULL DEFAULT 'anon');"
                        "INSERT INTO Acc (Id, Email) VALUES (1, 'a@x')")
        e = connect(self.path)
        self.assertEqual(self.xmsg(e, "INSERT INTO acc VALUES (1, 'b', 'n')"), "UNIQUE constraint failed: Acc.Id")
        self.assertEqual(self.xmsg(e, "INSERT INTO acc VALUES (2, 'a@x', 'n')"), "UNIQUE constraint failed: Acc.Email")
        self.assertEqual(self.xmsg(e, "INSERT INTO acc VALUES (NULL, 'b', 'n')"), "NOT NULL constraint failed: Acc.Id")
        self.assertEqual(self.xmsg(e, "INSERT INTO acc VALUES (2, 'b', NULL)"), "NOT NULL constraint failed: Acc.Nm")
        e.execute("INSERT INTO acc (Id) VALUES (2)")
        self.assertEqual(e.execute("SELECT Nm FROM acc WHERE Id = 2"), [("anon",)])
        self.assertEqual(self.xmsg(e, "CREATE TABLE ACC (a INTEGER)"), "table already exists: ACC")

    def test_transaction_writes_only_on_commit(self):
        d = connect(self.path)
        d.execute("CREATE TABLE t (a INTEGER)")
        before = self.read()
        d.execute("BEGIN")
        d.execute("INSERT INTO t VALUES (1)")
        d.execute("CREATE TABLE u (b TEXT)")
        self.assertEqual(self.read(), before)
        d.execute("COMMIT")
        self.assertNotEqual(self.read(), before)
        e = connect(self.path)
        self.assertEqual(e.execute("SELECT * FROM t"), [(1,)])
        self.assertEqual(e.execute("SELECT * FROM u"), [])

    def test_rollback_leaves_file_alone(self):
        d = connect(self.path)
        d.execute("CREATE TABLE t (a INTEGER)")
        before = self.read()
        d.executescript("BEGIN; INSERT INTO t VALUES (1); DROP TABLE t; CREATE TABLE z (q TEXT); ROLLBACK")
        self.assertEqual(self.read(), before)
        d.close()
        self.assertEqual(connect(self.path).execute("SELECT * FROM t"), [])

    def test_select_and_failed_statements_do_not_write(self):
        d = connect(self.path)
        d.executescript(
            "CREATE TABLE t (a INTEGER UNIQUE); INSERT INTO t VALUES (1)")
        before = self.read()
        os.remove(self.path)
        d.execute("SELECT * FROM t")
        self.assertFalse(os.path.exists(self.path))
        with self.assertRaises(ExecutionError):
            d.execute("INSERT INTO t VALUES (1)")
        self.assertFalse(os.path.exists(self.path))
        d.execute("INSERT INTO t VALUES (2)")
        self.assertNotEqual(self.read(), before)

    def test_autocommit_visible_to_second_connection(self):
        d = connect(self.path)
        d.execute("CREATE TABLE t (a INTEGER)")
        for i in range(5):
            d.execute("INSERT INTO t VALUES (%d)" % i)
            self.assertEqual(len(connect(self.path).execute("SELECT * FROM t")), i + 1)
        d.execute("UPDATE t SET a = a + 100")
        d.execute("DELETE FROM t WHERE a = 100")
        self.assertEqual(connect(self.path).execute("SELECT a FROM t"), [(101,), (102,), (103,), (104,)])

    def test_script_partial_persistence(self):
        d = connect(self.path)
        with self.assertRaises(ExecutionError):
            d.executescript("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1); INSERT INTO t VALUES ('x')")
        self.assertEqual(connect(self.path).execute("SELECT a FROM t"), [(1,)])

    def test_hand_written_file(self):
        text = ('MINISQL 1\n'
                '{ "table": "Pets", "rows": 2, "columns": [ {"name": "Id", "type": "INTEGER", "primary_key": true,'
                ' "not_null": true, "unique": true, "default": null},'
                ' {"name":"Kind","type":"TEXT","primary_key":false,"not_null":false,"unique":false,"default":"dog"},'
                ' {"name":"w","type":"REAL","primary_key":false,"not_null":false,"unique":false,"default":null} ] }\n'
                '[1, "cat", 4.5]\n'
                '[ 2 , null , 1.0 ]\n'
                '{"table":"Empty","rows":0,"columns":[{"name":"x","type":"TEXT","primary_key":false,'
                '"not_null":false,"unique":false,"default":null}]}\n')
        with open(self.path, "w", encoding="utf-8", newline="") as f:
            f.write(text)
        d = connect(self.path)
        self.assertEqual(d.execute("SELECT * FROM pets"), [(1, "cat", 4.5), (2, None, 1.0)])
        self.assertEqual(d.columns, ["Id", "Kind", "w"])
        self.assertIsInstance(d.execute("SELECT w FROM pets")[1][0], float)
        d.execute("INSERT INTO pets (Id) VALUES (3)")
        self.assertEqual(d.execute("SELECT kind FROM pets WHERE id = 3"), [("dog",)])
        self.assertEqual(d.execute("SELECT * FROM empty"), [])
        self.assertEqual(self.xmsg(d, "INSERT INTO pets (Id) VALUES (3)"), "UNIQUE constraint failed: Pets.Id")

    def test_empty_and_header_only_files(self):
        open(self.path, "w").close()
        d = connect(self.path)
        self.assertEqual(self.xmsg(d, "SELECT * FROM t"), "no such table: t")
        d.execute("CREATE TABLE t (a INTEGER)")
        self.assertEqual(connect(self.path).execute("SELECT * FROM t"), [])
        with open(self.path, "w", encoding="utf-8", newline="") as f:
            f.write("MINISQL 1\n")
        self.assertEqual(connect(self.path).execute("SELECT 1"), [(1,)])

    def test_drop_everything_leaves_header(self):
        d = connect(self.path)
        d.execute("CREATE TABLE t (a INTEGER)")
        d.execute("DROP TABLE t")
        self.assertEqual(self.read(), "MINISQL 1\n")

    def test_table_order_is_creation_order(self):
        d = connect(self.path)
        d.executescript("CREATE TABLE a (x INTEGER); CREATE TABLE b (x INTEGER); DROP TABLE a; CREATE TABLE A (y TEXT)")
        names = [json.loads(l)["table"] for l in self.read().split("\n")[1:-1]]
        self.assertEqual(names, ["b", "A"])

    def test_corrupt_files(self):
        good_h = '{"table":"t","rows":%d,"columns":[{"name":"a","type":"INTEGER","primary_key":false,"not_null":false,"unique":false,"default":null}]}'
        bads = ["garbage\n", "MINISQL 2\n", "MINISQL 1\nnot json\n",
                "MINISQL 1\n" + good_h % 2 + "\n[1]\n"]
        for text in bads:
            with open(self.path, "w", encoding="utf-8", newline="") as f:
                f.write(text)
            with self.assertRaises(ExecutionError, msg=text):
                connect(self.path)

    def test_pathlike_and_no_temp_files(self):
        import pathlib
        d = connect(pathlib.Path(self.path))
        d.execute("CREATE TABLE t (a INTEGER)")
        for i in range(4):
            d.execute("INSERT INTO t VALUES (%d)" % i)
        d.executescript("BEGIN; INSERT INTO t VALUES (9); COMMIT")
        self.assertEqual(os.listdir(self.dir), ["test.db"])
        self.assertEqual(len(connect(self.path).execute("SELECT * FROM t")), 5)

    def test_write_failure_autocommit(self):
        d = connect(self.path)
        d.executescript("CREATE TABLE t (a INTEGER); INSERT INTO t VALUES (1)")
        before = self.read()
        with mock.patch("os.replace", side_effect=OSError("boom")):
            with self.assertRaises(ExecutionError):
                d.execute("INSERT INTO t VALUES (2)")
            with self.assertRaises(ExecutionError):
                d.execute("CREATE TABLE u (b TEXT)")
        self.assertEqual(self.read(), before)
        self.assertEqual(os.listdir(self.dir), ["test.db"])
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,)])
        self.assertEqual(self.xmsg(d, "SELECT * FROM u"), "no such table: u")
        d.execute("INSERT INTO t VALUES (3)")
        self.assertEqual(connect(self.path).execute("SELECT a FROM t"), [(1,), (3,)])

    def test_write_failure_on_commit_keeps_transaction(self):
        d = connect(self.path)
        d.execute("CREATE TABLE t (a INTEGER)")
        before = self.read()
        d.execute("BEGIN")
        d.execute("INSERT INTO t VALUES (1)")
        with mock.patch("os.replace", side_effect=OSError("boom")):
            with self.assertRaises(ExecutionError):
                d.execute("COMMIT")
        self.assertTrue(d.in_transaction)
        self.assertEqual(self.read(), before)
        self.assertEqual(os.listdir(self.dir), ["test.db"])
        self.assertEqual(d.execute("SELECT a FROM t"), [(1,)])
        d.execute("COMMIT")
        self.assertFalse(d.in_transaction)
        self.assertEqual(connect(self.path).execute("SELECT a FROM t"), [(1,)])

    def test_write_uses_os_replace(self):
        d = connect(self.path)
        with mock.patch("os.replace", wraps=os.replace) as rp:
            d.execute("CREATE TABLE t (a INTEGER)")
        self.assertEqual(rp.call_count, 1)
        src, dst = rp.call_args[0]
        self.assertEqual(os.path.abspath(dst), os.path.abspath(self.path))
        self.assertEqual(os.path.dirname(os.path.abspath(src)), os.path.abspath(self.dir))
        self.assertNotEqual(os.path.abspath(src), os.path.abspath(self.path))


class Misc(Base):
    def test_many_rows(self):
        d = connect()
        d.execute("CREATE TABLE n (i INTEGER PRIMARY KEY, g INTEGER)")
        d.execute("INSERT INTO n VALUES " + ", ".join("(%d, %d)" % (i, i % 7) for i in range(400)))
        for i in range(400, 600):
            d.execute("INSERT INTO n VALUES (%d, %d)" % (i, i % 7))
        self.assertEqual(d.execute("SELECT COUNT(*), SUM(i) FROM n"), [(600, 179700)])
        r = d.execute("SELECT g, COUNT(*) FROM n GROUP BY g ORDER BY g")
        self.assertEqual([x[1] for x in r], [86, 86, 86, 86, 86, 85, 85])
        self.assertEqual(d.execute("SELECT i FROM n ORDER BY g DESC, i DESC LIMIT 2"), [(594,), (587,)])
        self.assertEqual(d.execute("SELECT COUNT(*) FROM n a JOIN n b ON a.i = b.i + 1"), [(599,)])
        self.assertEqual(self.xmsg(d, "INSERT INTO n VALUES (599, 0)"), "UNIQUE constraint failed: n.i")


if __name__ == "__main__":
    unittest.main()
