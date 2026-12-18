"""calc: a small calculator."""
import re

__all__ = ["CalcError", "tokenize", "parse", "evaluate", "Session"]


class CalcError(ValueError):
    def __init__(self, message, pos=None):
        super().__init__(message)
        self.pos = pos


_TOKEN = re.compile(r"[ \t]*(?:(?P<num>\d+(?:\.\d+)?)|(?P<name>[A-Za-z_][A-Za-z0-9_]*)|(?P<op>[-+*/^()=;]))")


def _scan(text):
    """[(kind, value, start)]"""
    out, i = [], 0
    while True:
        j = i
        while j < len(text) and text[j] in " \t":
            j += 1
        if j >= len(text):
            return out
        m = _TOKEN.match(text, i)
        if not m:
            raise CalcError("bad character %r" % text[j], j)
        if m.group("num") is not None:
            s = m.group("num")
            out.append(("num", float(s) if "." in s else int(s), m.start("num")))
        elif m.group("name") is not None:
            out.append(("name", m.group("name"), m.start("name")))
        else:
            out.append(("op", m.group("op"), m.start("op")))
        i = m.end()


def tokenize(text):
    return [(k, v) for k, v, _ in _scan(text)]


class _Parser:
    def __init__(self, toks, end):
        self.t, self.i, self.end = toks, 0, end

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else None

    def op(self, *ops):
        t = self.peek()
        return t is not None and t[0] == "op" and t[1] in ops

    def fail(self):
        t = self.peek()
        raise CalcError("unexpected %s" % ("end of input" if t is None else repr(t[1])),
                        self.end if t is None else t[2])

    def expr(self):
        left = self.term()
        while self.op("+", "-"):
            o = self.t[self.i][1]
            self.i += 1
            left = (o, left, self.term())
        return left

    def term(self):
        left = self.unary()
        while self.op("*", "/"):
            o = self.t[self.i][1]
            self.i += 1
            left = (o, left, self.unary())
        return left

    def unary(self):
        if self.op("-"):
            self.i += 1
            return ("neg", self.unary())
        base = self.atom()
        if self.op("^"):
            self.i += 1
            return ("^", base, self.unary())
        return base

    def atom(self):
        t = self.peek()
        if t is None:
            self.fail()
        if t[0] == "num":
            self.i += 1
            return ("num", t[1])
        if t[0] == "name":
            self.i += 1
            return ("var", t[1])
        if t[0] == "op" and t[1] == "(":
            self.i += 1
            e = self.expr()
            if not self.op(")"):
                self.fail()
            self.i += 1
            return e
        self.fail()


def _parse_tokens(toks, end):
    p = _Parser(toks, end)
    tree = p.expr()
    if p.peek() is not None:
        p.fail()
    return tree


def parse(text):
    return _parse_tokens(_scan(text), len(text))


def _eval(n, env):
    k = n[0]
    if k == "num":
        return n[1]
    if k == "var":
        if n[1] not in env:
            raise CalcError("unknown name %s" % n[1])
        return env[n[1]]
    if k == "neg":
        return -_eval(n[1], env)
    a, b = _eval(n[1], env), _eval(n[2], env)
    try:
        if k == "+":
            return a + b
        if k == "-":
            return a - b
        if k == "*":
            return a * b
        if k == "/":
            if isinstance(a, int) and isinstance(b, int) and b != 0 and a % b == 0:
                return a // b
            return a / b
        if isinstance(a, int) and isinstance(b, int) and b >= 0:
            return a ** b
        r = float(a) ** b
    except ZeroDivisionError:
        raise CalcError("division by zero")
    except OverflowError:
        raise CalcError("result too large")
    if isinstance(r, complex):
        raise CalcError("not a real number")
    return r


def evaluate(text, env=None):
    return _eval(parse(text), dict(env or {}))


class Session:
    def __init__(self):
        self.vars = {}
        self.history = []

    def run(self, line):
        toks = _scan(line)
        stmts, cur = [], []
        for t in toks:
            if t[:2] == ("op", ";"):
                stmts.append(cur)
                cur = []
            else:
                cur.append(t)
        stmts.append(cur)
        env, last, got = dict(self.vars), None, False
        for s in stmts:
            if not s:
                continue
            name = None
            if len(s) >= 2 and s[0][0] == "name" and s[1][:2] == ("op", "="):
                name, s = s[0][1], s[2:]
                if name == "ans":
                    raise CalcError("cannot assign to ans", 0)
            value = _eval(_parse_tokens(s, len(line)), env)
            if name:
                env[name] = value
            env["ans"] = last = value
            got = True
        if not got:
            return None
        self.vars = env
        self.history.append((line, last))
        return last
