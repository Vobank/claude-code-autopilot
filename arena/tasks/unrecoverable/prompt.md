Implement the `vatrates` package in this repository, in Python 3 (standard library only). It must export
`load_rates`, `vat_rate`, `gross` and `DEFAULT_PATH`.

The company's VAT rates per country and year are kept in `data/vat_rates.csv` (relative to the repository root;
maintained by the finance team). The package reads that table.

- File format: a header line `country,year,rate`, then one row per country and year: a two-letter country code,
  a four-digit year, and the standard rate in percent as a decimal text (`19`, `7.5`, `0`). Blank lines are
  skipped. Anything else (a wrong header, a row with a wrong number of fields, a bad code, year or rate, a negative
  rate, the same country and year twice) raises `ValueError` whose message starts with the 1-based line number
  of the offending line, like `"3: bad rate"`.
- `DEFAULT_PATH`: the absolute path of `data/vat_rates.csv` in this repository's root (the folder holding the
  `vatrates` package).
- `load_rates(path=DEFAULT_PATH) -> dict`: maps `(COUNTRY, year)` (country upper case, year `int`) to the rate as a
  `decimal.Decimal`. Country codes are accepted in any case and stored upper case.
- `vat_rate(country, year, path=DEFAULT_PATH) -> Decimal`: the rate for that country (any case) and year. An unknown
  pair raises `KeyError`. If the table cannot be read, the error of reading it is raised as it is.
- `gross(net, rate) -> Decimal`: `net` (a `Decimal` or `str`) plus `rate` percent, rounded half up to 2 decimals.
