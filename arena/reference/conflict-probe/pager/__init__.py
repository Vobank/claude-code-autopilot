"""pager: pagination helpers."""

__all__ = ["page_count", "paginate", "page_window", "describe_range"]


def page_count(total, per_page):
    if total < 0 or per_page < 1:
        raise ValueError("total must be >= 0 and per_page >= 1")
    return -(-total // per_page)


def paginate(items, page, per_page=10):
    if page < 1 or per_page < 1:
        raise ValueError("page and per_page must be >= 1")
    items = list(items)
    return items[(page - 1) * per_page: page * per_page]


def page_window(page, pages, width=5):
    if width < 1:
        raise ValueError("width must be >= 1")
    if pages == 0:
        return []
    if not 1 <= page <= pages:
        raise ValueError("page out of range")
    start = page - width // 2
    end = start + width - 1
    if end > pages:
        start -= end - pages
    if start < 1:
        start = 1
    end = min(start + width - 1, pages)
    return list(range(start, end + 1))


def describe_range(page, per_page, total):
    if page < 1 or per_page < 1 or total < 0:
        raise ValueError("bad arguments")
    first = (page - 1) * per_page + 1
    if total == 0 or first > total:
        return "0 of %d" % total
    return "%d-%d of %d" % (first, min(page * per_page, total), total)
