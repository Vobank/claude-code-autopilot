"""inilite: INI-dialect parser and writer."""


class ParseError(ValueError):
    pass


class InterpolationError(Exception):
    pass


class Config:
    def sections(self):
        raise NotImplementedError

    def keys(self, section):
        raise NotImplementedError

    def has(self, section, key):
        raise NotImplementedError

    def get(self, section, key, default=None, raw=False):
        raise NotImplementedError

    def getint(self, section, key, default=None):
        raise NotImplementedError

    def getbool(self, section, key, default=None):
        raise NotImplementedError

    def getlist(self, section, key, default=None):
        raise NotImplementedError

    def set(self, section, key, value):
        raise NotImplementedError


def loads(text):
    raise NotImplementedError


def dumps(cfg):
    raise NotImplementedError
