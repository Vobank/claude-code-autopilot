"""cronx: a small cron-expression library (standard library only)."""

import calendar
import re
from datetime import datetime, timedelta

__all__ = ["Cron", "CronError", "next_fire", "prev_fire", "fires_between"]


class CronError(ValueError):
    """Invalid cron expression, or a search that cannot produce a result."""


_MACROS = {
    "@yearly": "0 0 1 1 *",
    "@annually": "0 0 1 1 *",
    "@monthly": "0 0 1 * *",
    "@weekly": "0 0 * * 0",
    "@daily": "0 0 * * *",
    "@midnight": "0 0 * * *",
    "@hourly": "0 * * * *",
}

_MONTH_NAMES = {n: i for i, n in enumerate(
    "jan feb mar apr may jun jul aug sep oct nov dec".split(), 1)}
_DAY_NAMES = {n: i for i, n in enumerate(
    "sun mon tue wed thu fri sat".split())}

# (label, min, max, names)
_FIELDS = (
    ("minute", 0, 59, {}),
    ("hour", 0, 23, {}),
    ("day of month", 1, 31, {}),
    ("month", 1, 12, _MONTH_NAMES),
    ("day of week", 0, 7, _DAY_NAMES),
)

_ATOM = r"([0-9]+|[A-Za-z]{3})"
_ITEM_RE = re.compile(
    r"(?:(\*)|%s(?:-%s)?)(?:/([0-9]+))?\Z" % (_ATOM, _ATOM))
_STAR = object()


def _parse_field(text, label, lo, hi, names):
    def fail(msg):
        raise CronError("%s: %s (%r)" % (label, msg, text))

    def value(tok):
        if tok.isdigit():
            n = int(tok)
        elif tok.lower() in names:
            n = names[tok.lower()]
        else:
            fail("invalid value %r" % tok)
        if not lo <= n <= hi:
            fail("%d out of range %d-%d" % (n, lo, hi))
        return n

    result = set()
    for item in text.split(","):
        m = _ITEM_RE.match(item)
        if not m:
            fail("invalid item %r" % item)
        star, a, b, step = m.groups()
        if step is not None:
            step = int(step)
            if step < 1:
                fail("step must be >= 1")
        if star:
            start, end = lo, (6 if hi == 7 else hi)
        else:
            start = value(a)
            if b is not None:
                end = value(b)
                if start > end:
                    fail("range start greater than end in %r" % item)
            else:
                end = hi if step is not None else start
        result.update(range(start, end + 1, step or 1))
    if hi == 7:
        result = {v % 7 for v in result}
    return tuple(sorted(result))


class Cron:
    """A parsed five-field cron expression."""

    def __init__(self, expr):
        if isinstance(expr, Cron):
            expr = expr._text
        if not isinstance(expr, str):
            raise TypeError("cron expression must be a string")
        self._text = expr.strip()
        parts = re.split(r"[ \t]+", self._text)
        if len(parts) == 1 and parts[0].startswith("@"):
            macro = _MACROS.get(parts[0].lower())
            if macro is None:
                raise CronError("unknown macro %r" % parts[0])
            parts = macro.split()
        if len(parts) != 5:
            raise CronError("expected 5 fields, got %d" % len(parts))
        vals = [_parse_field(p, *f) for p, f in zip(parts, _FIELDS)]
        self.minutes, self.hours, self.days, self.months, self.weekdays = vals
        dom_any, dow_any = parts[2] == "*", parts[4] == "*"
        dom, dow = set(self.days), set(self.weekdays)
        # _match[d][w]: does day-of-month d falling on weekday w match?
        self._match = tuple(
            tuple(
                True if dom_any and dow_any
                else (w in dow) if dom_any
                else (d in dom) if dow_any
                else (d in dom or w in dow)
                for w in range(7))
            for d in range(32))
        self._day_possible = tuple(any(row) for row in self._match)
        self._key = (self.minutes, self.hours, self.months, self._match[1:])

    def __str__(self):
        return self._text

    def __repr__(self):
        return "Cron(%r)" % self._text

    def __eq__(self, other):
        if not isinstance(other, Cron):
            return NotImplemented
        return self._key == other._key

    def __hash__(self):
        return hash(self._key)

    def can_fire(self):
        """True if some (month, day) combination can ever exist and match."""
        for m in self.months:
            dim = 29 if m == 2 else calendar.mdays[m]
            if any(self._day_possible[1:dim + 1]):
                return True
        return False


def _cron(expr):
    return expr if isinstance(expr, Cron) else Cron(expr)


def _dim(year, month):
    return calendar.monthrange(year, month)[1]


def _dow(year, month, day):
    return (datetime(year, month, day).weekday() + 1) % 7


def _first_in_day(cron, h, mi):
    """Earliest (hour, minute) of a day that is >= (h, mi), or None."""
    for hr in cron.hours:
        if hr < h:
            continue
        lo = mi if hr == h else 0
        for mn in cron.minutes:
            if mn >= lo:
                return hr, mn
    return None


def _last_in_day(cron, h, mi):
    """Latest (hour, minute) of a day that is <= (h, mi), or None."""
    for hr in reversed(cron.hours):
        if hr > h:
            continue
        hi = mi if hr == h else 59
        for mn in reversed(cron.minutes):
            if mn <= hi:
                return hr, mn
    return None


def _out_of_range():
    return CronError("search leaves the datetime range")


def _search_forward(cron, t):
    """First fire time >= t (t is minute-aligned)."""
    if not cron.can_fire():
        raise CronError("expression can never fire: %s" % cron)
    for year in range(t.year, 10000):
        for month in cron.months:
            if (year, month) < (t.year, t.month):
                continue
            first = (year, month) == (t.year, t.month)
            for day in range(t.day if first else 1, _dim(year, month) + 1):
                if not cron._match[day][_dow(year, month, day)]:
                    continue
                same = first and day == t.day
                hit = _first_in_day(cron, t.hour if same else 0,
                                    t.minute if same else 0)
                if hit:
                    return datetime(year, month, day, *hit)
    raise _out_of_range()


def _search_backward(cron, t):
    """Last fire time <= t (t is minute-aligned)."""
    if not cron.can_fire():
        raise CronError("expression can never fire: %s" % cron)
    for year in range(t.year, 0, -1):
        for month in reversed(cron.months):
            if (year, month) > (t.year, t.month):
                continue
            first = (year, month) == (t.year, t.month)
            last_day = t.day if first else _dim(year, month)
            for day in range(last_day, 0, -1):
                if not cron._match[day][_dow(year, month, day)]:
                    continue
                same = first and day == t.day
                hit = _last_in_day(cron, t.hour if same else 23,
                                   t.minute if same else 59)
                if hit:
                    return datetime(year, month, day, *hit)
    raise _out_of_range()


def next_fire(expr, after):
    """First fire time strictly later than `after`."""
    cron = _cron(expr)
    try:
        t = after.replace(second=0, microsecond=0) + timedelta(minutes=1)
    except OverflowError:
        raise _out_of_range() from None
    return _search_forward(cron, t)


def prev_fire(expr, before):
    """Last fire time strictly earlier than `before`."""
    cron = _cron(expr)
    t = before.replace(second=0, microsecond=0)
    if t == before:
        try:
            t -= timedelta(minutes=1)
        except OverflowError:
            raise _out_of_range() from None
    return _search_backward(cron, t)


def fires_between(expr, start, end):
    """Every fire time t with start <= t < end, ascending."""
    cron = _cron(expr)
    if end < start:
        raise ValueError("end is before start")
    result = []
    t = start.replace(second=0, microsecond=0)
    if t < start:
        try:
            t += timedelta(minutes=1)
        except OverflowError:
            return result
    while t < end:
        try:
            t = _search_forward(cron, t)
        except CronError:
            break
        if t >= end:
            break
        result.append(t)
        try:
            t += timedelta(minutes=1)
        except OverflowError:
            break
    return result
