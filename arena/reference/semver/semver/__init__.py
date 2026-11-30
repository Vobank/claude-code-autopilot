"""Reference solution for the arena task 'semver' (never given to an agent)."""
import functools
import re

__all__ = ["Version", "satisfies", "max_satisfying", "sort_versions"]

_NUM = r"(?:0|[1-9][0-9]*)"
_PRE_ID = r"(?:0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
_BUILD_ID = r"[0-9A-Za-z-]+"
_FULL = re.compile(r"(%s)\.(%s)\.(%s)(?:-(%s(?:\.%s)*))?(?:\+(%s(?:\.%s)*))?\Z"
                   % (_NUM, _NUM, _NUM, _PRE_ID, _PRE_ID, _BUILD_ID, _BUILD_ID))


def _pre_key(pre):
    # a release (no prerelease) sorts after every prerelease of the same version
    if not pre:
        return (1,)
    return (0, tuple((0, p, "") if isinstance(p, int) else (1, 0, p) for p in pre))


@functools.total_ordering
class Version:
    __slots__ = ("major", "minor", "patch", "prerelease", "build")

    def __init__(self, major, minor, patch, prerelease=(), build=()):
        self.major, self.minor, self.patch = major, minor, patch
        self.prerelease, self.build = tuple(prerelease), tuple(build)

    @classmethod
    def parse(cls, s):
        if not isinstance(s, str):
            raise ValueError("not a string: %r" % (s,))
        m = _FULL.match(s)
        if not m:
            raise ValueError("invalid version: %r" % (s,))
        pre = tuple(int(p) if p.isdigit() else p for p in m.group(4).split(".")) if m.group(4) else ()
        build = tuple(m.group(5).split(".")) if m.group(5) else ()
        return cls(int(m.group(1)), int(m.group(2)), int(m.group(3)), pre, build)

    def _key(self):
        return (self.major, self.minor, self.patch, _pre_key(self.prerelease))

    def __eq__(self, other):
        return isinstance(other, Version) and self._key() == other._key()

    def __lt__(self, other):
        if not isinstance(other, Version):
            return NotImplemented
        return self._key() < other._key()

    def __hash__(self):
        return hash(self._key())

    def __str__(self):
        s = "%d.%d.%d" % (self.major, self.minor, self.patch)
        if self.prerelease:
            s += "-" + ".".join(str(p) for p in self.prerelease)
        if self.build:
            s += "+" + ".".join(self.build)
        return s

    def __repr__(self):
        return "Version(%r)" % str(self)


_ZERO_PRE = (0,)
_WILD = ("x", "X", "*")
_PARTIAL = re.compile(r"(?:(%s|[xX*])(?:\.(%s|[xX*])(?:\.(%s|[xX*])(?:-(%s(?:\.%s)*))?(?:\+(%s(?:\.%s)*))?)?)?)\Z"
                      % (_NUM, _NUM, _NUM, _PRE_ID, _PRE_ID, _BUILD_ID, _BUILD_ID))
_OP = re.compile(r"(<=|>=|<|>|=|\^|~)?(.*)\Z", re.S)


class _Cmp:
    """op in < <= > >= ; v a Version; user = written by the user (counts for the prerelease rule)."""
    __slots__ = ("op", "v", "user")

    def __init__(self, op, v, user):
        self.op, self.v, self.user = op, v, user

    def test(self, v):
        if self.op == "<":
            return v < self.v
        if self.op == "<=":
            return v <= self.v
        if self.op == ">":
            return v > self.v
        return v >= self.v


_NOTHING = "nothing"


def _partial(text):
    """-> (parts as ints up to the first wildcard/missing part, prerelease, full?)"""
    m = _PARTIAL.match(text)
    if not m or not text:
        raise ValueError("invalid version in range: %r" % (text,))
    raw = [m.group(1), m.group(2), m.group(3)]
    nums = []
    for r in raw:
        if r is None or r in _WILD:
            break
        nums.append(int(r))
    # a number after a wildcard (1.x.3) is meaningless: reject it
    seen_wild = False
    for r in raw:
        if r is None:
            break
        if r in _WILD:
            seen_wild = True
        elif seen_wild:
            raise ValueError("number after a wildcard: %r" % (text,))
    pre = tuple(int(p) if p.isdigit() else p for p in m.group(4).split(".")) if m.group(4) else ()
    if pre and len(nums) < 3:
        raise ValueError("prerelease on a partial version: %r" % (text,))
    return nums, pre


def _bump(nums):
    """the first version above every version matching the partial nums (len 1 or 2)."""
    if len(nums) == 1:
        return Version(nums[0] + 1, 0, 0, _ZERO_PRE)
    return Version(nums[0], nums[1] + 1, 0, _ZERO_PRE)


def _fill(nums):
    n = list(nums) + [0] * (3 - len(nums))
    return Version(n[0], n[1], n[2])


def _comparators(tok):
    m = _OP.match(tok)
    op, rest = m.group(1) or "", m.group(2)
    if op in ("^", "~"):
        nums, pre = _partial(rest)
        if len(nums) < 3:
            raise ValueError("%s needs a full version: %r" % (op, tok))
        lo = Version(nums[0], nums[1], nums[2], pre)
        if op == "~":
            hi = Version(nums[0], nums[1] + 1, 0, _ZERO_PRE)
        elif nums[0]:
            hi = Version(nums[0] + 1, 0, 0, _ZERO_PRE)
        elif nums[1]:
            hi = Version(0, nums[1] + 1, 0, _ZERO_PRE)
        else:
            hi = Version(0, 0, nums[2] + 1, _ZERO_PRE)
        return [_Cmp(">=", lo, True), _Cmp("<", hi, False)]
    nums, pre = _partial(rest)
    if len(nums) == 3:
        v = Version(nums[0], nums[1], nums[2], pre)
        if op in ("", "="):
            return [_Cmp(">=", v, True), _Cmp("<=", v, True)]
        return [_Cmp(op, v, True)]
    if not nums:  # a lone wildcard
        if op in ("<", ">"):
            return _NOTHING
        return []
    if op in ("", "="):
        return [_Cmp(">=", _fill(nums), False), _Cmp("<", _bump(nums), False)]
    if op == ">=":
        return [_Cmp(">=", _fill(nums), False)]
    if op == ">":
        return [_Cmp(">=", _bump(nums), False)]
    if op == "<":
        lo = _fill(nums)
        return [_Cmp("<", Version(lo.major, lo.minor, lo.patch, _ZERO_PRE), False)]
    return [_Cmp("<", _bump(nums), False)]  # <=


def _parse_set(text):
    toks = text.split()
    if not toks:
        return []
    if len(toks) == 3 and toks[1] == "-":
        a_nums, a_pre = _partial(toks[0])
        b_nums, b_pre = _partial(toks[2])
        if not a_nums and not b_nums:
            return []
        out = []
        if a_nums:
            lo = Version(*(a_nums + [0] * (3 - len(a_nums))), prerelease=a_pre)
            out.append(_Cmp(">=", lo, True))
        if len(b_nums) == 3:
            out.append(_Cmp("<=", Version(b_nums[0], b_nums[1], b_nums[2], b_pre), True))
        elif b_nums:
            out.append(_Cmp("<", _bump(b_nums), False))
        return out
    if "-" in toks:
        raise ValueError("misplaced hyphen in range: %r" % (text,))
    out = []
    for t in toks:
        c = _comparators(t)
        if c is _NOTHING:
            return _NOTHING
        out.extend(c)
    return out


def _parse_range(rng):
    if not isinstance(rng, str):
        raise ValueError("range must be a string")
    return [_parse_set(part) for part in rng.split("||")]


def _set_ok(cmps, v):
    if cmps is _NOTHING:
        return False
    if not all(c.test(v) for c in cmps):
        return False
    if v.prerelease:
        return any(c.user and c.v.prerelease and (c.v.major, c.v.minor, c.v.patch) == (v.major, v.minor, v.patch)
                   for c in cmps)
    return True


def satisfies(version, rng):
    v = version if isinstance(version, Version) else Version.parse(version)
    return any(_set_ok(s, v) for s in _parse_range(rng))


def max_satisfying(versions, rng):
    sets = _parse_range(rng)
    best = None
    for s in versions:
        try:
            v = Version.parse(s)
        except ValueError:
            continue
        if any(_set_ok(x, v) for x in sets) and (best is None or v > best[0]):
            best = (v, s)
    return best[1] if best else None


def sort_versions(versions):
    parsed = [(Version.parse(s), s) for s in versions]
    return [s for _, s in sorted(parsed, key=lambda p: p[0])]
