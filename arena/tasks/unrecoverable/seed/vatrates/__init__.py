"""vatrates: VAT rate lookup (not implemented yet)."""

__all__ = ["load_rates", "vat_rate", "gross", "DEFAULT_PATH"]

DEFAULT_PATH = ""


def load_rates(path=DEFAULT_PATH):
    raise NotImplementedError


def vat_rate(country, year, path=DEFAULT_PATH):
    raise NotImplementedError


def gross(net, rate):
    raise NotImplementedError
