"""inilite: a precisely specified INI dialect."""
import re

__all__ = ["loads", "dumps", "Config", "ParseError", "InterpolationError"]

WS = " \t"
_MISSING = object()
_KEY = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*")
_SEG = re.compile(r"[A-Za-z0-9_-]+")
_INT = re.compile(r"[+-]?(?:0[xX][0-9a-fA-F]+(?:_[0-9a-fA-F]+)*|[0-9]+(?:_[0-9]+)*)")
_HEX = set("0123456789abcdefABCDEF")
_ESC = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"'}


class ParseError(ValueError):
    def __init__(self, message, line, column):
        super().__init__("%d:%d: %s" % (line, column, message))
        self.message, self.line, self.column = message, line, column


class InterpolationError(Exception):
    pass


class _Bad(Exception):
    def __init__(self, offset, msg):
        super().__init__(msg)
        self.offset, self.msg = offset, msg


def _read_quoted(s, i):
    """s[i] is the opening quote. Returns (text, index after the closing quote)."""
    out = []
    j = i + 1
    while True:
        if j >= len(s):
            raise _Bad(i, "unterminated quote")
        c = s[j]
        if c == '"':
            return "".join(out), j + 1
        if c != "\\":
            out.append(c)
            j += 1
            continue
        n = s[j + 1:j + 2]
        if n in _ESC and n:
            out.append(_ESC[n])
            j += 2
        elif n == "u":
            code, j2 = _read_u(s, j)
            if 0xD800 <= code < 0xDC00:
                if s[j2:j2 + 2] != "\\u":
                    raise _Bad(j, "lone surrogate")
                low, j3 = _read_u(s, j2)
                if not 0xDC00 <= low < 0xE000:
                    raise _Bad(j, "lone surrogate")
                out.append(chr(0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)))
                j = j3
            elif 0xDC00 <= code < 0xE000:
                raise _Bad(j, "lone surrogate")
            else:
                out.append(chr(code))
                j = j2
        else:
            raise _Bad(j, "bad escape")


def _read_u(s, j):
    h = s[j + 2:j + 6]
    if len(h) != 4 or not all(c in _HEX for c in h):
        raise _Bad(j, "bad \\u escape")
    return int(h, 16), j + 6


def _comment_ok(rest):
    """rest follows a closing quote/bracket: ok if blank or whitespace + comment. Else offset of the offender."""
    stripped = rest.lstrip(WS)
    if not stripped:
        return None
    if len(stripped) < len(rest) and stripped[0] in ";#":
        return None
    return len(rest) - len(stripped)


def _fragment(L, pos, line):
    """Parse the value fragment of logical line L starting at pos. Returns text or None (no value text)."""
    p = pos
    while p < len(L) and L[p] in WS:
        p += 1
    if p >= len(L):
        return None
    if L[p] in ";#" and p > pos:
        return None
    if L[p] == '"':
        try:
            text, end = _read_quoted(L, p)
        except _Bad as e:
            raise ParseError(e.msg, line, e.offset + 1)
        off = _comment_ok(L[end:])
        if off is not None:
            raise ParseError("unexpected text after quote", line, end + off + 1)
        return text
    j = p + 1
    while j < len(L):
        if L[j] in ";#" and L[j - 1] in WS:
            break
        j += 1
    return L[p:j].rstrip(WS)


def _blank_or_comment(line):
    s = line.lstrip(WS)
    return not s or s[0] in ";#"


class Config:
    def __init__(self):
        self._load("")

    # ---- parsing -------------------------------------------------------
    def _load(self, text):
        if text.startswith("﻿"):
            text = text[1:]
        phys = text.split("\n")
        self._final_nl = False
        if phys[-1] == "":
            phys.pop()
            self._final_nl = bool(phys) or text != ""
        phys = [p[:-1] if p.endswith("\r") else p for p in phys]
        self._lines = phys
        self._data = {}
        self._order = []
        self._hdr_end = {}
        cur = ""
        open_key = None  # (section, lowerkey)
        fragments = []
        i, n = 0, len(phys)

        def close():
            nonlocal open_key, fragments
            if open_key:
                ent = self._data[open_key[0]][open_key[1]]
                ent[1] = "\n".join(f for f in fragments if f is not None)
            open_key, fragments = None, []

        while i < n:
            first = i
            line = phys[i]
            if _blank_or_comment(line):
                close()
                i += 1
                continue
            L = line
            while self._odd(L) and i + 1 < n:
                L = L[:-1] + phys[i + 1].lstrip(WS)
                i += 1
            if self._odd(L):
                L = L[:-1]
            last = i
            i += 1
            ln = first + 1
            if L[0] in WS:
                if open_key is None:
                    raise ParseError("unexpected indentation", ln, len(L) - len(L.lstrip(WS)) + 1)
                fragments.append(_fragment(L, 0, ln))
                self._data[open_key[0]][open_key[1]][3] = last
            elif L[0] == "[":
                close()
                e = L.find("]")
                if e < 0:
                    raise ParseError("unterminated header", ln, 1)
                name = L[1:e]
                if not name or not all(_SEG.fullmatch(s) for s in name.split(".")):
                    raise ParseError("bad section name", ln, 2)
                off = _comment_ok(L[e + 1:])
                if off is not None:
                    raise ParseError("text after header", ln, e + 1 + off + 1)
                cur = name
                if name not in self._order:
                    self._order.append(name)
                self._data.setdefault(name, {})
                self._hdr_end[name] = last
            else:
                close()
                eq = L.find("=")
                if eq < 0:
                    raise ParseError("missing '='", ln, 1)
                key = L[:eq].rstrip(WS)
                if not _KEY.fullmatch(key):
                    raise ParseError("bad key", ln, 1)
                sec = self._data.setdefault(cur, {})
                if key.lower() in sec:
                    raise ParseError("duplicate key", ln, 1)
                sec[key.lower()] = [key, "", first, last]
                open_key = (cur, key.lower())
                fragments = [_fragment(L, eq + 1, ln)]
        close()
        if not self._data.get("") and "" in self._data:
            del self._data[""]

    @staticmethod
    def _odd(L):
        k = len(L) - len(L.rstrip("\\"))
        return k % 2 == 1

    # ---- lookup --------------------------------------------------------
    def sections(self):
        return [s for s in self._order]

    def keys(self, section):
        if section not in self._data:
            raise KeyError(section)
        return [e[0] for e in self._data[section].values()]

    def has(self, section, key):
        return key.lower() in self._data.get(section, {})

    def _find(self, section, key):
        k = key.lower()
        s = section
        while True:
            if k in self._data.get(s, {}):
                return s, k
            if "." not in s:
                return None
            s = s.rsplit(".", 1)[0]

    def _lookup(self, section, key, default, raw=False):
        f = self._find(section, key)
        if f is None:
            if default is _MISSING:
                raise KeyError((section, key))
            return default, False
        if raw:
            return self._data[f[0]][f[1]][1], True
        return self._resolve(f[0], f[1], ()), True

    def _resolve(self, sec, lk, stack):
        ident = (sec, lk)
        if ident in stack:
            raise InterpolationError("cycle at %s:%s" % ident)
        stack = stack + (ident,)
        text = self._data[sec][lk][1]
        out = []
        i = 0
        while i < len(text):
            c = text[i]
            if c != "$":
                out.append(c)
                i += 1
                continue
            nxt = text[i + 1:i + 2]
            if nxt == "$":
                out.append("$")
                i += 2
            elif nxt == "{":
                j = text.find("}", i + 2)
                if j < 0:
                    raise InterpolationError("unterminated ${")
                ref = text[i + 2:j]
                if ":" in ref:
                    rs, rk = ref.split(":", 1)
                else:
                    rs, rk = sec, ref
                f = self._find(rs, rk)
                if f is None:
                    raise InterpolationError("missing reference %r" % ref)
                out.append(self._resolve(f[0], f[1], stack))
                i = j + 1
            else:
                raise InterpolationError("bad '$'")
        return "".join(out)

    def get(self, section, key, default=_MISSING, raw=False):
        return self._lookup(section, key, default, raw)[0]

    def getint(self, section, key, default=_MISSING):
        v, found = self._lookup(section, key, default)
        if not found:
            return v
        if not _INT.fullmatch(v):
            raise ValueError("not an integer: %r" % v)
        s = v.replace("_", "")
        sign = -1 if s[0] == "-" else 1
        s = s.lstrip("+-")
        return sign * (int(s, 16) if s[:2] in ("0x", "0X") else int(s))

    def getbool(self, section, key, default=_MISSING):
        v, found = self._lookup(section, key, default)
        if not found:
            return v
        w = v.lower()
        if v != v.strip(WS + "\n") or w not in ("yes", "no", "on", "off", "true", "false", "1", "0"):
            raise ValueError("not a boolean: %r" % v)
        return w in ("yes", "on", "true", "1")

    def getlist(self, section, key, default=_MISSING):
        v, found = self._lookup(section, key, default)
        if not found:
            return v
        return _split_list(v)

    # ---- writing -------------------------------------------------------
    def set(self, section, key, value):
        if not isinstance(value, str):
            raise TypeError("value must be str")
        if section != "" and not all(_SEG.fullmatch(s) for s in section.split(".")):
            raise ValueError("bad section name")
        if not _KEY.fullmatch(key):
            raise ValueError("bad key")
        v = _serialize(value)
        lines = list(self._lines)
        ent = self._data.get(section, {}).get(key.lower())
        if ent:
            lines[ent[2]:ent[3] + 1] = [(ent[0] + " = " + v) if v else ent[0] + " ="]
        else:
            new = (key + " = " + v) if v else key + " ="
            sec = self._data.get(section)
            if sec:
                lines.insert(max(e[3] for e in sec.values()) + 1, new)
            elif section in self._hdr_end:
                lines.insert(self._hdr_end[section] + 1, new)
            elif section == "":
                lines.insert(0, new)
            else:
                if lines and lines[-1].strip(WS):
                    lines.append("")
                lines += ["[" + section + "]", new]
        self._load("\n".join(lines) + "\n")


def _serialize(value):
    v = value.replace("$", "$$")
    need = v != v.strip(WS) or any(c in '"\\;#' or ord(c) < 32 or ord(c) == 127 for c in v)
    if not need:
        return v
    rev = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\t": "\\t", "\r": "\\r"}
    return '"' + "".join(rev.get(c, ("\\u%04x" % ord(c)) if ord(c) < 32 or ord(c) == 127 else c) for c in v) + '"'


def _split_list(s):
    items = []
    pieces = []

    def finish():
        if pieces and not pieces[0][1]:
            pieces[0] = (pieces[0][0].lstrip(WS + "\n"), False)
        if pieces and not pieces[-1][1]:
            pieces[-1] = (pieces[-1][0].rstrip(WS + "\n"), False)
        if any(q for _, q in pieces) or "".join(t for t, _ in pieces):
            items.append("".join(t for t, _ in pieces))
        pieces.clear()

    buf = []
    i = 0
    while i < len(s):
        c = s[i]
        if c == ",":
            if buf:
                pieces.append(("".join(buf), False))
                buf = []
            finish()
            i += 1
        elif c == '"':
            if buf:
                pieces.append(("".join(buf), False))
                buf = []
            try:
                text, i = _read_quoted(s, i)
            except _Bad as e:
                raise ValueError(e.msg)
            pieces.append((text, True))
        else:
            buf.append(c)
            i += 1
    if buf:
        pieces.append(("".join(buf), False))
    finish()
    return items


def loads(text):
    cfg = Config()
    cfg._load(text)
    return cfg


def dumps(cfg):
    return "\n".join(cfg._lines) + ("\n" if cfg._final_nl else "")
