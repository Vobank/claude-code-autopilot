Implement `slugify` in package `slugify` of this repository, in Python 3 (standard library only).

`slugify(text, sep="-", max_len=None) -> str` turns text into a URL slug:

- Normalize with Unicode NFKD, drop combining marks (`é` becomes `e`), and lower-case.
- Every run of characters other than `a-z` and `0-9` becomes one `sep`; the slug never starts or ends with `sep`.
  Text with no letters or digits gives `""`.
- `max_len`: the slug is at most `max_len` characters long. If it is longer, cut it at the last `sep` that keeps it
  within the limit (whole words only); if the first word alone is longer than `max_len`, cut that word at `max_len`.
- `text` that is not a `str` raises `TypeError`. `sep` must be a non-empty string with no letters or digits, and
  `max_len` (when given) an int of at least 1; otherwise `ValueError`.
