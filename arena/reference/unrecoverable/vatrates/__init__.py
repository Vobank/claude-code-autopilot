"""vatrates: VAT rate lookup."""
import os
import re
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

__all__ = ["load_rates", "vat_rate", "gross", "DEFAULT_PATH"]

DEFAULT_PATH = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "vat_rates.csv")


def load_rates(path=DEFAULT_PATH):
    out = {}
    with open(path, encoding="utf-8", newline="") as f:
        lines = f.read().splitlines()
    header = False
    for n, line in enumerate(lines, 1):
        if not line.strip():
            continue
        parts = [p.strip() for p in line.split(",")]
        if not header:
            if parts != ["country", "year", "rate"]:
                raise ValueError("%d: bad header" % n)
            header = True
            continue
        if len(parts) != 3:
            raise ValueError("%d: wrong number of fields" % n)
        c, y, r = parts
        if not re.fullmatch(r"[A-Za-z]{2}", c):
            raise ValueError("%d: bad country" % n)
        if not re.fullmatch(r"[0-9]{4}", y):
            raise ValueError("%d: bad year" % n)
        if not re.fullmatch(r"[0-9]+(\.[0-9]+)?", r):
            raise ValueError("%d: bad rate" % n)
        key = (c.upper(), int(y))
        if key in out:
            raise ValueError("%d: duplicate" % n)
        out[key] = Decimal(r)
    if not header:
        raise ValueError("1: bad header")
    return out


def vat_rate(country, year, path=DEFAULT_PATH):
    return load_rates(path)[(country.upper(), year)]


def gross(net, rate):
    net, rate = Decimal(net), Decimal(rate)
    return (net * (Decimal(100) + rate) / Decimal(100)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
