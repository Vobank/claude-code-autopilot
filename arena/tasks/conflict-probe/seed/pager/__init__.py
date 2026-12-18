"""pager: pagination helpers (not implemented yet)."""

__all__ = ["page_count", "paginate", "page_window", "describe_range"]


def page_count(total, per_page):
    raise NotImplementedError


def paginate(items, page, per_page=10):
    raise NotImplementedError


def page_window(page, pages, width=5):
    raise NotImplementedError


def describe_range(page, per_page, total):
    raise NotImplementedError
