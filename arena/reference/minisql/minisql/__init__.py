"""minisql - a tiny in-memory SQL engine with optional file persistence."""
import json
import math
import os
import re
import tempfile
from collections import namedtuple

__all__ = ["connect", "Database", "SQLError", "ExecutionError"]


class SQLError(ValueError):
    def __init__(self, message, line, column):
        super().__init__("%d:%d: %s" % (line, column, message))
        self.message = message
        self.line = line
        self.column = column


class ExecutionError(Exception):
    pass


KEYWORDS = set("""SELECT FROM WHERE AND OR NOT NULL IS IN LIKE BETWEEN AS ORDER BY GROUP HAVING LIMIT OFFSET
DISTINCT ASC DESC JOIN INNER LEFT OUTER ON INSERT INTO VALUES UPDATE SET DELETE CREATE TABLE DROP IF EXISTS
PRIMARY KEY UNIQUE DEFAULT BEGIN COMMIT ROLLBACK TRANSACTION INTEGER REAL TEXT""".split())
AGGS = ("COUNT", "SUM", "AVG", "MIN", "MAX")
SCALAR_ARITY = {"UPPER": 1, "LOWER": 1, "LENGTH": 1, "ABS": 1, "TYPEOF": 1, "COALESCE": None}
TYPES = ("INTEGER", "REAL", "TEXT")

Tok = namedtuple("Tok", "kind val start end")
Column = namedtuple("Column", "name type pk notnull unique default")


def linecol(text, pos):
    return text.count("\n", 0, pos) + 1, pos - (text.rfind("\n", 0, pos) + 1) + 1


def fail(text, pos, msg):
    line, col = linecol(text, pos)
    raise SQLError(msg, line, col)


NUM_RE = re.compile(r"([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?")
ID_RE = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def lex(text):
    toks = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n":
            i += 1
        elif text.startswith("--", i):
            j = text.find("\n", i)
            i = n if j < 0 else j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            if j < 0:
                fail(text, i, "unterminated comment")
            i = j + 2
        elif c == "'":
            j, buf = i + 1, []
            while True:
                if j >= n:
                    fail(text, i, "unterminated string")
                if text[j] == "'":
                    if text[j + 1:j + 2] == "'":
                        buf.append("'")
                        j += 2
                        continue
                    break
                buf.append(text[j])
                j += 1
            toks.append(Tok("str", "".join(buf), i, j + 1))
            i = j + 1
        elif c in "0123456789" or (c == "." and text[i + 1:i + 2] in tuple("0123456789")):
            m = NUM_RE.match(text, i)
            s = m.group(0)
            e = m.end()
            if text[e:e + 1] and (text[e].isascii() and (text[e].isalnum() or text[e] == "_")):
                fail(text, i, "malformed number")
            val = float(s) if ("." in s or "e" in s or "E" in s) else int(s)
            toks.append(Tok("num", val, i, e))
            i = e
        elif c.isascii() and (c.isalpha() or c == "_"):
            m = ID_RE.match(text, i)
            w = m.group(0)
            if w.upper() in KEYWORDS:
                toks.append(Tok("kw", w.upper(), i, m.end()))
            else:
                toks.append(Tok("id", w, i, m.end()))
            i = m.end()
        elif text[i:i + 2] in ("<>", "!=", "<=", ">=", "||"):
            toks.append(Tok("op", text[i:i + 2], i, i + 2))
            i += 2
        elif c in "=<>+-*/%(),.;":
            toks.append(Tok("op", c, i, i + 1))
            i += 1
        else:
            fail(text, i, "unexpected character %r" % c)
    toks.append(Tok("eof", None, n, n))
    return toks


class Parser:
    def __init__(self, text):
        self.text = text
        self.toks = lex(text)
        self.p = 0

    def peek(self, k=0):
        return self.toks[min(self.p + k, len(self.toks) - 1)]

    def err(self, tok=None, msg=None):
        tok = tok or self.peek()
        if msg is None:
            msg = "unexpected end of input" if tok.kind == "eof" else "syntax error near %r" % self.text[tok.start:tok.end]
        fail(self.text, tok.start, msg)

    def is_kw(self, *names):
        t = self.peek()
        return t.kind == "kw" and t.val in names

    def is_op(self, *ops):
        t = self.peek()
        return t.kind == "op" and t.val in ops

    def accept_kw(self, *names):
        if self.is_kw(*names):
            self.p += 1
            return True
        return False

    def accept_op(self, *ops):
        if self.is_op(*ops):
            self.p += 1
            return True
        return False

    def expect_kw(self, name):
        if not self.accept_kw(name):
            self.err()

    def expect_op(self, op):
        if not self.accept_op(op):
            self.err()

    def ident(self):
        t = self.peek()
        if t.kind != "id":
            self.err()
        self.p += 1
        return t.val

    # ---- statements
    def script(self, single):
        out = []
        while True:
            while self.accept_op(";"):
                pass
            if self.peek().kind == "eof":
                break
            if single and out:
                self.err(msg="multiple statements")
            out.append(self.statement())
            if self.peek().kind != "eof" and not self.is_op(";"):
                self.err()
        if single and not out:
            self.err(msg="empty statement")
        return out

    def statement(self):
        t = self.peek()
        if t.kind == "kw":
            if t.val == "SELECT":
                return self.select()
            if t.val == "INSERT":
                return self.insert()
            if t.val == "UPDATE":
                return self.update()
            if t.val == "DELETE":
                return self.delete()
            if t.val == "CREATE":
                return self.create()
            if t.val == "DROP":
                return self.drop()
            if t.val in ("BEGIN", "COMMIT", "ROLLBACK"):
                self.p += 1
                self.accept_kw("TRANSACTION")
                return (t.val.lower(),)
        self.err()

    def literal_value(self):
        t = self.peek()
        sign = 1
        if self.is_op("-", "+"):
            sign = -1 if t.val == "-" else 1
            self.p += 1
            t = self.peek()
            if t.kind != "num":
                self.err()
        if t.kind == "num":
            self.p += 1
            return sign * t.val
        if t.kind == "str":
            self.p += 1
            return t.val
        if self.accept_kw("NULL"):
            return None
        self.err()

    def create(self):
        self.p += 1
        self.expect_kw("TABLE")
        ine = False
        if self.accept_kw("IF"):
            self.expect_kw("NOT")
            self.expect_kw("EXISTS")
            ine = True
        name = self.ident()
        self.expect_op("(")
        cols = []
        while True:
            cname = self.ident()
            t = self.peek()
            if not (t.kind == "kw" and t.val in TYPES):
                self.err()
            self.p += 1
            pk = nn = uq = False
            default = None
            while True:
                if self.accept_kw("PRIMARY"):
                    self.expect_kw("KEY")
                    pk = True
                elif self.accept_kw("NOT"):
                    self.expect_kw("NULL")
                    nn = True
                elif self.accept_kw("UNIQUE"):
                    uq = True
                elif self.accept_kw("DEFAULT"):
                    default = self.literal_value()
                else:
                    break
            cols.append((cname, t.val, pk, nn, uq, default))
            if not self.accept_op(","):
                break
        self.expect_op(")")
        return ("create", name, ine, cols)

    def drop(self):
        self.p += 1
        self.expect_kw("TABLE")
        ie = False
        if self.accept_kw("IF"):
            self.expect_kw("EXISTS")
            ie = True
        return ("drop", self.ident(), ie)

    def insert(self):
        self.p += 1
        self.expect_kw("INTO")
        name = self.ident()
        cols = None
        if self.accept_op("("):
            cols = [self.ident()]
            while self.accept_op(","):
                cols.append(self.ident())
            self.expect_op(")")
        self.expect_kw("VALUES")
        rows = []
        while True:
            self.expect_op("(")
            row = [self.expr()]
            while self.accept_op(","):
                row.append(self.expr())
            self.expect_op(")")
            rows.append(row)
            if not self.accept_op(","):
                break
        return ("insert", name, cols, rows)

    def update(self):
        self.p += 1
        name = self.ident()
        self.expect_kw("SET")
        sets = []
        while True:
            c = self.ident()
            self.expect_op("=")
            sets.append((c, self.expr()))
            if not self.accept_op(","):
                break
        where = self.expr() if self.accept_kw("WHERE") else None
        return ("update", name, sets, where)

    def delete(self):
        self.p += 1
        self.expect_kw("FROM")
        name = self.ident()
        where = self.expr() if self.accept_kw("WHERE") else None
        return ("delete", name, where)

    def uint(self):
        t = self.peek()
        if t.kind != "num" or not isinstance(t.val, int):
            self.err()
        self.p += 1
        return t.val

    def select(self):
        self.p += 1
        distinct = self.accept_kw("DISTINCT")
        items = []
        while True:
            if self.accept_op("*"):
                items.append(("star", None))
            elif self.peek().kind == "id" and self.peek(1).val == "." and self.peek(2).val == "*" \
                    and self.peek(1).kind == "op" and self.peek(2).kind == "op":
                q = self.ident()
                self.p += 2
                items.append(("star", q))
            else:
                first = self.peek()
                e = self.expr()
                src = self.text[first.start:self.toks[self.p - 1].end]
                alias = None
                if self.accept_kw("AS"):
                    alias = self.ident()
                elif self.peek().kind == "id":
                    alias = self.ident()
                items.append(("expr", e, alias, src))
            if not self.accept_op(","):
                break
        frm = None
        joins = []
        if self.accept_kw("FROM"):
            frm = self.source()
            while True:
                left = False
                if self.accept_kw("LEFT"):
                    self.accept_kw("OUTER")
                    left = True
                elif self.accept_kw("INNER"):
                    pass
                elif not self.is_kw("JOIN"):
                    break
                self.expect_kw("JOIN")
                s = self.source()
                self.expect_kw("ON")
                joins.append((left, s, self.expr()))
        where = self.expr() if self.accept_kw("WHERE") else None
        group = []
        if self.accept_kw("GROUP"):
            self.expect_kw("BY")
            group.append(self.expr())
            while self.accept_op(","):
                group.append(self.expr())
        having = self.expr() if self.accept_kw("HAVING") else None
        order = []
        if self.accept_kw("ORDER"):
            self.expect_kw("BY")
            while True:
                e = self.expr()
                desc = False
                if self.accept_kw("DESC"):
                    desc = True
                else:
                    self.accept_kw("ASC")
                order.append((e, desc))
                if not self.accept_op(","):
                    break
        limit = offset = None
        if self.accept_kw("LIMIT"):
            limit = self.uint()
            if self.accept_kw("OFFSET"):
                offset = self.uint()
        return ("select", distinct, items, frm, joins, where, group, having, order, limit, offset)

    def source(self):
        name = self.ident()
        alias = None
        if self.accept_kw("AS"):
            alias = self.ident()
        elif self.peek().kind == "id":
            alias = self.ident()
        return (name, alias)

    # ---- expressions
    def expr(self):
        e = self.and_()
        while self.accept_kw("OR"):
            e = ("or", e, self.and_())
        return e

    def and_(self):
        e = self.not_()
        while self.accept_kw("AND"):
            e = ("and", e, self.not_())
        return e

    def not_(self):
        if self.accept_kw("NOT"):
            return ("not", self.not_())
        return self.cmp()

    def cmp(self):
        e = self.concat()
        while True:
            if self.is_op("=", "<>", "!=", "<", "<=", ">", ">="):
                op = self.peek().val
                self.p += 1
                e = ("bin", "<>" if op == "!=" else op, e, self.concat())
                continue
            if self.accept_kw("IS"):
                neg = self.accept_kw("NOT")
                self.expect_kw("NULL")
                e = ("isnull", e, neg)
                continue
            neg = False
            if self.is_kw("NOT") and self.peek(1).kind == "kw" and self.peek(1).val in ("IN", "BETWEEN", "LIKE"):
                self.p += 1
                neg = True
            if self.accept_kw("IN"):
                self.expect_op("(")
                items = [self.expr()]
                while self.accept_op(","):
                    items.append(self.expr())
                self.expect_op(")")
                e = ("in", e, items, neg)
            elif self.accept_kw("BETWEEN"):
                lo = self.concat()
                self.expect_kw("AND")
                e = ("between", e, lo, self.concat(), neg)
            elif self.accept_kw("LIKE"):
                e = ("like", e, self.concat(), neg)
            else:
                return e

    def concat(self):
        e = self.add()
        while self.accept_op("||"):
            e = ("bin", "||", e, self.add())
        return e

    def add(self):
        e = self.mul()
        while self.is_op("+", "-"):
            op = self.peek().val
            self.p += 1
            e = ("bin", op, e, self.mul())
        return e

    def mul(self):
        e = self.unary()
        while self.is_op("*", "/", "%"):
            op = self.peek().val
            self.p += 1
            e = ("bin", op, e, self.unary())
        return e

    def unary(self):
        if self.is_op("-", "+"):
            op = self.peek().val
            self.p += 1
            return ("un", op, self.unary())
        return self.primary()

    def primary(self):
        t = self.peek()
        if t.kind in ("num", "str"):
            self.p += 1
            return ("lit", t.val, t.kind == "num" and isinstance(t.val, int))
        if self.accept_kw("NULL"):
            return ("lit", None, False)
        if self.accept_op("("):
            e = self.expr()
            self.expect_op(")")
            return e
        if t.kind == "id":
            self.p += 1
            if self.is_op("("):
                self.p += 1
                if self.accept_op("*"):
                    self.expect_op(")")
                    if t.val.upper() != "COUNT":
                        self.err(t)
                    return ("func", "COUNT", [], True, t.val)
                args = []
                if not self.is_op(")"):
                    args.append(self.expr())
                    while self.accept_op(","):
                        args.append(self.expr())
                self.expect_op(")")
                return ("func", t.val.upper(), args, False, t.val)
            if self.is_op(".") and self.peek(1).kind == "id":
                self.p += 1
                c = self.ident()
                return ("col", t.val, c, t.val + "." + c)
            return ("col", None, t.val, t.val)
        self.err()


# ---------------------------------------------------------------- evaluation helpers
def isnum(v):
    return isinstance(v, (int, float))


def tname(v):
    return "INTEGER" if isinstance(v, int) else "REAL" if isinstance(v, float) else "TEXT"


def truth(v):
    if v is None:
        return None
    if not isnum(v):
        raise ExecutionError("type error: condition must be numeric, got TEXT")
    return v != 0


def arith(op, a, b):
    if a is None or b is None:
        return None
    if not (isnum(a) and isnum(b)):
        raise ExecutionError("type error: cannot apply %s to %s and %s" % (op, tname(a), tname(b)))
    both_int = isinstance(a, int) and isinstance(b, int)
    if op == "+":
        return a + b
    if op == "-":
        return a - b
    if op == "*":
        return a * b
    if b == 0:
        return None
    if op == "/":
        if both_int:
            q = abs(a) // abs(b)
            return -q if (a < 0) != (b < 0) else q
        return a / b
    if both_int:
        r = abs(a) % abs(b)
        return -r if a < 0 else r
    return math.fmod(a, b)


def compare(op, a, b):
    if a is None or b is None:
        return None
    if not ((isnum(a) and isnum(b)) or (isinstance(a, str) and isinstance(b, str))):
        raise ExecutionError("type error: cannot compare %s with %s" % (tname(a), tname(b)))
    if op == "=":
        r = a == b
    elif op == "<>":
        r = a != b
    elif op == "<":
        r = a < b
    elif op == "<=":
        r = a <= b
    elif op == ">":
        r = a > b
    else:
        r = a >= b
    return 1 if r else 0


def like(s, p):
    rx = "".join(".*" if c == "%" else "." if c == "_" else re.escape(c) for c in p)
    return re.fullmatch(rx, s, re.DOTALL) is not None


def tri(v):
    return None if v is None else (1 if v else 0)


_UP = {i: i - 32 for i in range(97, 123)}
_LO = {i: i + 32 for i in range(65, 91)}


def scalar(name, a):
    if name == "COALESCE":
        for v in a:
            if v is not None:
                return v
        return None
    if name == "TYPEOF":
        v = a[0]
        return "null" if v is None else tname(v).lower()
    v = a[0]
    if v is None:
        return None
    if name in ("UPPER", "LOWER", "LENGTH"):
        if not isinstance(v, str):
            raise ExecutionError("type error: %s requires TEXT" % name)
        if name == "LENGTH":
            return len(v)
        return v.translate(_UP if name == "UPPER" else _LO)
    if not isnum(v):
        raise ExecutionError("type error: ABS requires a number")
    return abs(v)


def kids(e):
    k = e[0]
    if k in ("un", "not", "isnull"):
        return [e[2]] if k == "un" else [e[1]]
    if k == "bin":
        return [e[2], e[3]]
    if k in ("and", "or"):
        return [e[1], e[2]]
    if k == "in":
        return [e[1]] + list(e[2])
    if k == "between":
        return [e[1], e[2], e[3]]
    if k == "like":
        return [e[1], e[2]]
    if k in ("func", "agg"):
        return list(e[2])
    return []


def has_agg(e):
    return e[0] == "agg" or any(has_agg(c) for c in kids(e))


def outer_refs(e, out):
    if e[0] == "agg":
        return
    if e[0] == "ref":
        out.append(e)
    for c in kids(e):
        outer_refs(c, out)


def ev(e, row, grp):
    k = e[0]
    if k == "lit":
        return e[1]
    if k == "ref":
        return row[e[1]]
    if k == "un":
        v = ev(e[2], row, grp)
        if v is None:
            return None
        if not isnum(v):
            raise ExecutionError("type error: unary %s on TEXT" % e[1])
        return -v if e[1] == "-" else v
    if k == "bin":
        a = ev(e[2], row, grp)
        b = ev(e[3], row, grp)
        op = e[1]
        if op == "||":
            if a is None or b is None:
                return None
            if not (isinstance(a, str) and isinstance(b, str)):
                raise ExecutionError("type error: || requires TEXT")
            return a + b
        if op in ("+", "-", "*", "/", "%"):
            return arith(op, a, b)
        return compare(op, a, b)
    if k in ("and", "or"):
        a = truth(ev(e[1], row, grp))
        b = truth(ev(e[2], row, grp))
        if k == "and":
            if a is False or b is False:
                return 0
            return None if a is None or b is None else 1
        if a is True or b is True:
            return 1
        return None if a is None or b is None else 0
    if k == "not":
        a = truth(ev(e[1], row, grp))
        return None if a is None else (0 if a else 1)
    if k == "isnull":
        v = ev(e[1], row, grp)
        return 1 if (v is None) != e[2] else 0
    if k == "in":
        x = ev(e[1], row, grp)
        vals = [ev(i, row, grp) for i in e[2]]
        res = None
        if x is not None:
            res = 0
            sawnull = False
            for v in vals:
                c = compare("=", x, v)
                if c == 1:
                    res = 1
                elif c is None:
                    sawnull = True
            if res == 0 and sawnull:
                res = None
        if e[3] and res is not None:
            res = 1 - res
        return res
    if k == "between":
        x = ev(e[1], row, grp)
        lo = ev(e[2], row, grp)
        hi = ev(e[3], row, grp)
        a = compare(">=", x, lo)
        b = compare("<=", x, hi)
        if a == 0 or b == 0:
            r = 0
        elif a is None or b is None:
            r = None
        else:
            r = 1
        if e[4] and r is not None:
            r = 1 - r
        return r
    if k == "like":
        s = ev(e[1], row, grp)
        p = ev(e[2], row, grp)
        if s is None or p is None:
            return None
        if not (isinstance(s, str) and isinstance(p, str)):
            raise ExecutionError("type error: LIKE requires TEXT")
        r = 1 if like(s, p) else 0
        return 1 - r if e[3] else r
    if k == "func":
        return scalar(e[1], [ev(a, row, grp) for a in e[2]])
    if k == "agg":
        return agg(e, grp)
    raise AssertionError(k)


def agg(e, grp):
    name, args, star = e[1], e[2], e[3]
    if star:
        return len(grp)
    vals = [v for v in (ev(args[0], r, None) for r in grp) if v is not None]
    if name == "COUNT":
        return len(vals)
    if not vals:
        return None
    if name in ("MIN", "MAX"):
        if not (all(isnum(v) for v in vals) or all(isinstance(v, str) for v in vals)):
            raise ExecutionError("type error: %s over mixed types" % name)
        return min(vals) if name == "MIN" else max(vals)
    if not all(isnum(v) for v in vals):
        raise ExecutionError("type error: %s requires numbers" % name)
    total = 0.0 if any(isinstance(v, float) for v in vals) else 0
    for v in vals:
        total += v
    return total if name == "SUM" else total / len(vals)


class Table:
    def __init__(self, name, cols, rows=None):
        self.name = name
        self.cols = cols
        self.rows = rows if rows is not None else []

    def clone(self):
        return Table(self.name, self.cols, list(self.rows))

    def index(self, name):
        for i, c in enumerate(self.cols):
            if c.name.lower() == name.lower():
                return i
        return -1


Source = namedtuple("Source", "alias table offset")


def check_type(col, v):
    if v is None:
        return None
    ok = type(v) is int if col.type == "INTEGER" else isnum(v) if col.type == "REAL" else isinstance(v, str)
    if not ok:
        raise ExecutionError("type mismatch for column %s: expected %s, got %s" % (col.name, col.type, tname(v)))
    return float(v) if col.type == "REAL" else v


class Database:
    def __init__(self, path=None):
        self.path = None if path is None else os.fspath(path)
        self.tables = {}
        self.columns = []
        self.in_transaction = False
        self._txn = None
        if self.path is not None and os.path.exists(self.path):
            self._load()

    # ---- public
    def execute(self, sql):
        return self._run_all(Parser(self._text(sql)).script(True))

    def executescript(self, sql):
        return self._run_all(Parser(self._text(sql)).script(False))

    def close(self):
        if self.in_transaction:
            self.tables = self._txn
            self.in_transaction = False
            self._txn = None

    @staticmethod
    def _text(sql):
        if not isinstance(sql, str):
            raise TypeError("sql must be str")
        return sql

    def _run_all(self, stmts):
        result = []
        for st in stmts:
            result = self._run(st)
        return result

    def _snap(self):
        return {k: t.clone() for k, t in self.tables.items()}

    def _run(self, st):
        kind = st[0]
        before = self._snap() if kind not in ("select", "begin", "commit", "rollback") else None
        try:
            if kind == "select":
                rows, names = self.do_select(st)
                self.columns = names
                return rows
            if kind == "begin":
                if self.in_transaction:
                    raise ExecutionError("cannot start a transaction within a transaction")
                self._txn = self._snap()
                self.in_transaction = True
                return []
            if kind == "commit":
                if not self.in_transaction:
                    raise ExecutionError("no transaction is active")
                self._save()
                self.in_transaction = False
                self._txn = None
                return []
            if kind == "rollback":
                if not self.in_transaction:
                    raise ExecutionError("no transaction is active")
                self.tables = self._txn
                self._txn = None
                self.in_transaction = False
                return []
            getattr(self, "do_" + kind)(st)
            if not self.in_transaction:
                self._save()
            return []
        except BaseException:
            if before is not None:
                self.tables = before
            raise

    def table(self, name):
        t = self.tables.get(name.lower())
        if t is None:
            raise ExecutionError("no such table: " + name)
        return t

    # ---- persistence
    def _save(self):
        if self.path is None:
            return
        lines = ["MINISQL 1"]
        for t in self.tables.values():
            cols = [{"name": c.name, "type": c.type, "primary_key": c.pk, "not_null": c.notnull,
                     "unique": c.unique, "default": c.default} for c in t.cols]
            lines.append(json.dumps({"table": t.name, "columns": cols, "rows": len(t.rows)}))
            for r in t.rows:
                lines.append(json.dumps(list(r)))
        data = "\n".join(lines) + "\n"
        d = os.path.dirname(os.path.abspath(self.path))
        tmp = None
        try:
            fd, tmp = tempfile.mkstemp(dir=d, prefix=".minisql-", suffix=".tmp")
            with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, self.path)
        except OSError as e:
            if tmp:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
            raise ExecutionError("cannot write database: %s" % e)

    def _load(self):
        with open(self.path, encoding="utf-8", newline="") as f:
            data = f.read()
        if data == "":
            return
        try:
            lines = data.split("\n")
            if lines[-1] == "":
                lines.pop()
            if lines[0] != "MINISQL 1":
                raise ValueError("bad header")
            i = 1
            tables = {}
            while i < len(lines):
                h = json.loads(lines[i])
                cols = []
                for c in h["columns"]:
                    if c["type"] not in TYPES:
                        raise ValueError("bad type")
                    pk = bool(c["primary_key"])
                    cols.append(Column(c["name"], c["type"], pk, bool(c["not_null"]) or pk,
                                       bool(c["unique"]) or pk, c["default"]))
                n = h["rows"]
                rows = []
                for j in range(n):
                    r = json.loads(lines[i + 1 + j])
                    if not isinstance(r, list) or len(r) != len(cols):
                        raise ValueError("bad row")
                    rows.append(tuple(r))
                tables[h["table"].lower()] = Table(h["table"], tuple(cols), rows)
                i += 1 + n
            self.tables = tables
        except (ValueError, KeyError, TypeError, IndexError, AttributeError) as e:
            raise ExecutionError("corrupt database file: %s" % e)

    # ---- DDL
    def do_create(self, st):
        _, name, ine, cdefs = st
        if name.lower() in self.tables:
            if ine:
                return
            raise ExecutionError("table already exists: " + name)
        cols, seen = [], set()
        for (cn, ty, pk, nn, uq, dv) in cdefs:
            if cn.lower() in seen:
                raise ExecutionError("duplicate column name: " + cn)
            seen.add(cn.lower())
            col = Column(cn, ty, pk, nn or pk, uq or pk, None)
            cols.append(col._replace(default=check_type(col, dv)))
        if sum(1 for c in cols if c.pk) > 1:
            raise ExecutionError("multiple primary keys for table " + name)
        self.tables[name.lower()] = Table(name, tuple(cols))

    def do_drop(self, st):
        _, name, ie = st
        if name.lower() not in self.tables:
            if ie:
                return
            raise ExecutionError("no such table: " + name)
        del self.tables[name.lower()]

    # ---- resolution
    def resolve(self, e, sources, allow_agg, in_agg=False):
        k = e[0]
        r = lambda x: self.resolve(x, sources, allow_agg, in_agg)
        if k == "lit":
            return e
        if k == "col":
            _, q, name, disp = e
            found = []
            for s in sources:
                if q is not None and s.alias != q.lower():
                    continue
                i = s.table.index(name)
                if i >= 0:
                    found.append((s.offset + i, s.table.cols[i].name))
            if not found:
                raise ExecutionError("no such column: " + disp)
            if len(found) > 1:
                raise ExecutionError("ambiguous column name: " + disp)
            return ("ref",) + found[0]
        if k == "un":
            return (k, e[1], r(e[2]))
        if k == "bin":
            return (k, e[1], r(e[2]), r(e[3]))
        if k in ("and", "or"):
            return (k, r(e[1]), r(e[2]))
        if k == "not":
            return (k, r(e[1]))
        if k == "isnull":
            return (k, r(e[1]), e[2])
        if k == "in":
            return (k, r(e[1]), [r(x) for x in e[2]], e[3])
        if k == "between":
            return (k, r(e[1]), r(e[2]), r(e[3]), e[4])
        if k == "like":
            return (k, r(e[1]), r(e[2]), e[3])
        if k == "func":
            _, name, args, star, disp = e
            if name in AGGS:
                if not allow_agg or in_agg:
                    raise ExecutionError("misuse of aggregate function " + name)
                if star:
                    return ("agg", name, [], True)
                if len(args) != 1:
                    raise ExecutionError("wrong number of arguments to " + name)
                return ("agg", name, [self.resolve(args[0], sources, allow_agg, True)], False)
            if name not in SCALAR_ARITY:
                raise ExecutionError("no such function: " + disp)
            ar = SCALAR_ARITY[name]
            if (ar is None and not args) or (ar is not None and len(args) != ar):
                raise ExecutionError("wrong number of arguments to " + name)
            return ("func", name, [r(a) for a in args], False)
        raise AssertionError(k)

    # ---- DML
    def do_insert(self, st):
        _, name, cnames, rows = st
        t = self.table(name)
        if cnames is None:
            idxs = list(range(len(t.cols)))
        else:
            idxs = []
            for cn in cnames:
                i = t.index(cn)
                if i < 0:
                    raise ExecutionError("no such column: " + cn)
                if i in idxs:
                    raise ExecutionError("duplicate column name: " + cn)
                idxs.append(i)
        rrows = [[self.resolve(e, [], False) for e in row] for row in rows]
        out = list(t.rows)
        uniq = [(i, set(r[i] for r in out if r[i] is not None)) for i, c in enumerate(t.cols) if c.unique]
        for row in rrows:
            if len(row) != len(idxs):
                raise ExecutionError("expected %d values, got %d" % (len(idxs), len(row)))
            new = [c.default for c in t.cols]
            for i, e in zip(idxs, row):
                new[i] = ev(e, (), None)
            for i, c in enumerate(t.cols):
                v = check_type(c, new[i])
                if v is None and c.notnull:
                    raise ExecutionError("NOT NULL constraint failed: %s.%s" % (t.name, c.name))
                new[i] = v
            for i, seen in uniq:
                v = new[i]
                if v is not None:
                    if v in seen:
                        raise ExecutionError("UNIQUE constraint failed: %s.%s" % (t.name, t.cols[i].name))
                    seen.add(v)
            out.append(tuple(new))
        t.rows = out

    def do_update(self, st):
        _, name, sets, where = st
        t = self.table(name)
        srcs = [Source(t.name.lower(), t, 0)]
        idxs, exprs = [], []
        for cn, e in sets:
            i = t.index(cn)
            if i < 0:
                raise ExecutionError("no such column: " + cn)
            if i in idxs:
                raise ExecutionError("duplicate column name: " + cn)
            idxs.append(i)
            exprs.append(self.resolve(e, srcs, False))
        w = self.resolve(where, srcs, False) if where is not None else None
        out = []
        for row in t.rows:
            if w is not None and not truth(ev(w, row, None)):
                out.append(row)
                continue
            vals = [ev(e, row, None) for e in exprs]
            new = list(row)
            for i, v in zip(idxs, vals):
                new[i] = v
            for i in sorted(idxs):
                c = t.cols[i]
                v = check_type(c, new[i])
                if v is None and c.notnull:
                    raise ExecutionError("NOT NULL constraint failed: %s.%s" % (t.name, c.name))
                new[i] = v
            out.append(tuple(new))
        for i, c in enumerate(t.cols):
            if c.unique:
                seen = set()
                for r in out:
                    if r[i] is not None:
                        if r[i] in seen:
                            raise ExecutionError("UNIQUE constraint failed: %s.%s" % (t.name, c.name))
                        seen.add(r[i])
        t.rows = out

    def do_delete(self, st):
        _, name, where = st
        t = self.table(name)
        if where is None:
            t.rows = []
            return
        w = self.resolve(where, [Source(t.name.lower(), t, 0)], False)
        t.rows = [r for r in t.rows if not truth(ev(w, r, None))]

    # ---- SELECT
    def do_select(self, st):
        _, distinct, items, frm, joins, where, group, having, order, limit, offset = st
        sources, srcrefs = [], []
        off = 0
        for (nm, al) in ([frm] if frm else []) + [j[1] for j in joins]:
            t = self.table(nm)
            alias = (al or nm).lower()
            if any(s.alias == alias for s in sources):
                raise ExecutionError("duplicate table name in FROM: " + (al or nm))
            sources.append(Source(alias, t, off))
            off += len(t.cols)
        ons = []
        for n, (left, s, on) in enumerate(joins):
            ons.append((left, self.resolve(on, sources[:n + 2], False), len(sources[n + 1].table.cols)))
        outs, names, aliases = [], [], []
        for it in items:
            if it[0] == "star":
                chosen = [s for s in sources if it[1] is None or s.alias == it[1].lower()]
                if not chosen:
                    raise ExecutionError("no such table: " + it[1])
                for s in chosen:
                    for i, c in enumerate(s.table.cols):
                        outs.append(("ref", s.offset + i, c.name))
                        names.append(c.name)
                        aliases.append(None)
            else:
                e = self.resolve(it[1], sources, True)
                outs.append(e)
                names.append(it[2] if it[2] else (e[2] if e[0] == "ref" else it[3]))
                aliases.append(it[2])
        w = self.resolve(where, sources, False) if where is not None else None
        groups = [self.resolve(g, sources, False) for g in group]
        hv = self.resolve(having, sources, True) if having is not None else None
        okeys = []
        for e, desc in order:
            if e[0] == "lit" and e[2]:
                if not 1 <= e[1] <= len(outs):
                    raise ExecutionError("ORDER BY position %d out of range" % e[1])
                okeys.append((("out", e[1] - 1), desc))
                continue
            if e[0] == "col" and e[1] is None:
                m = [i for i, a in enumerate(aliases) if a is not None and a.lower() == e[2].lower()]
                if m:
                    okeys.append((("out", m[0]), desc))
                    continue
            okeys.append((self.resolve(e, sources, True), desc))
        aggmode = bool(groups) or hv is not None or any(has_agg(e) for e in outs) \
            or any(k[0] != "out" and has_agg(k) for k, _ in okeys)
        if aggmode:
            gset = {g[1] for g in groups if g[0] == "ref"}
            for e in outs + ([hv] if hv is not None else []) + [k for k, _ in okeys if k[0] != "out"]:
                refs = []
                outer_refs(e, refs)
                for rf in refs:
                    if rf[1] not in gset:
                        raise ExecutionError("column %s must appear in the GROUP BY clause or be used in an aggregate" % rf[2])
        # ---- execution
        if frm is None:
            rows = [()]
        else:
            rows = list(sources[0].table.rows)
            for n, (left, on, ncols) in enumerate(ons):
                rt = sources[n + 1].table
                new = []
                for lr in rows:
                    hit = False
                    for rr in rt.rows:
                        c = lr + rr
                        if truth(ev(on, c, None)):
                            new.append(c)
                            hit = True
                    if not hit and left:
                        new.append(lr + (None,) * ncols)
                rows = new
        if w is not None:
            rows = [r for r in rows if truth(ev(w, r, None))]
        result = []  # (outvalues, keyvalues)
        if aggmode:
            if groups:
                gm = {}
                for r in rows:
                    gm.setdefault(tuple(ev(g, r, None) for g in groups), []).append(r)
                glist = list(gm.values())
            else:
                glist = [rows]
            ctxs = [(g[0] if g else None, g) for g in glist]
        else:
            ctxs = [(r, None) for r in rows]
        for row, grp in ctxs:
            if hv is not None and not truth(ev(hv, row, grp)):
                continue
            vals = tuple(ev(e, row, grp) for e in outs)
            keys = [vals[k[1]] if k[0] == "out" else ev(k, row, grp) for k, _ in okeys]
            result.append((vals, keys))
        if distinct:
            seen, res2 = set(), []
            for vals, keys in result:
                if vals not in seen:
                    seen.add(vals)
                    res2.append((vals, keys))
            result = res2
        for pos in range(len(okeys)):
            ks = [k[pos] for _, k in result if k[pos] is not None]
            if any(isnum(x) for x in ks) and any(isinstance(x, str) for x in ks):
                raise ExecutionError("type error: ORDER BY key mixes numbers and text")
        for pos in range(len(okeys) - 1, -1, -1):
            result.sort(key=lambda rk, p=pos: (0, 0) if rk[1][p] is None else (1, rk[1][p]),
                        reverse=okeys[pos][1])
        out = [v for v, _ in result]
        o = offset or 0
        out = out[o:] if limit is None else out[o:o + limit]
        return out, names


def connect(path=None):
    return Database(path)
