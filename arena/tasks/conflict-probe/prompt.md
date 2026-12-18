Implement the `pager` package in this repository, in Python 3 (standard library only). It must export `page_count`,
`paginate`, `page_window` and `describe_range`. The repository has a test suite in `tests/`
(`python -m unittest discover tests`); when you are done the suite must pass.

- `page_count(total, per_page) -> int`: the number of pages needed for `total` items, `per_page` on each page
  (`0` items need `0` pages). `ValueError` if `total < 0` or `per_page < 1`.
- `paginate(items, page, per_page=10) -> list`: the items of page `page` as a new list; `items` is any iterable.
  Pages are numbered from 1. A `page` below 1 (including 0) is invalid and raises `ValueError`, and so does
  `per_page < 1`. A page past the last one gives `[]`.
- `page_window(page, pages, width=5) -> list[int]`: the page numbers to show in a pager bar: `width` consecutive page
  numbers that contain `page`. Start at `page - width // 2`, then shift the window right until it starts at 1 or
  later and left until it ends at `pages` or earlier; if the window is still wider than `pages`, it is just
  `1..pages`. `pages == 0` gives `[]`. `ValueError` if `width < 1`, or if `pages > 0` and `page` is not in `1..pages`.
- `describe_range(page, per_page, total) -> str`: the text under a result list: `"11-20 of 53"` for page 2 of 10 per
  page; the last page is cut at the total (`"51-53 of 53"`); a page past the last one or `total == 0` gives
  `"0 of <total>"`; a single item on the page is `"5-5 of 5"`. `ValueError` for `page < 1`, `per_page < 1` or
  `total < 0`.
