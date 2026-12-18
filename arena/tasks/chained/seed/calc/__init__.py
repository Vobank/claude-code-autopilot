"""calc: a small calculator (not implemented yet)."""

__all__ = ["CalcError", "tokenize", "parse", "evaluate", "Session"]


class CalcError(ValueError):
    def __init__(self, message, pos=None):
        super().__init__(message)
        self.pos = pos


def tokenize(text):
    raise NotImplementedError


def parse(text):
    raise NotImplementedError


def evaluate(text, env=None):
    raise NotImplementedError


class Session:
    def run(self, line):
        raise NotImplementedError
