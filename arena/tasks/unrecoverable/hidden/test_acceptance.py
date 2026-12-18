import os
import tempfile
import unittest
from decimal import Decimal

import vatrates
from vatrates import load_rates, vat_rate, gross, DEFAULT_PATH


def table(text):
    fd, path = tempfile.mkstemp(suffix=".csv")
    with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    return path


GOOD = "country,year,rate\nde,2020,16\nDE,2021,19\n\nFr,2021,20\nHU,2021,27.0\nLU,2021,0\n"


class Loading(unittest.TestCase):
    def setUp(self):
        self.path = table(GOOD)
        self.addCleanup(os.remove, self.path)

    def test_load(self):
        r = load_rates(self.path)
        self.assertEqual(r[("DE", 2020)], Decimal("16"))
        self.assertEqual(r[("FR", 2021)], Decimal("20"))
        self.assertEqual(r[("HU", 2021)], Decimal("27.0"))
        self.assertIsInstance(r[("LU", 2021)], Decimal)
        self.assertEqual(len(r), 5)

    def test_lookup(self):
        self.assertEqual(vat_rate("de", 2021, self.path), Decimal("19"))
        self.assertEqual(vat_rate("DE", 2020, path=self.path), Decimal("16"))

    def test_unknown_pair(self):
        self.assertRaises(KeyError, vat_rate, "DE", 1999, self.path)
        self.assertRaises(KeyError, vat_rate, "XX", 2021, self.path)

    def test_bad_files_name_the_line(self):
        cases = [("country,year,rate\nDE,2020,abc\n", "2:"), ("country,year,rate\n\nDE,20,19\n", "3:"),
                 ("country,year,rate\nDE,2020\n", "2:"), ("country,year,rate\nGER,2020,19\n", "2:"),
                 ("country,year,rate\nDE,2020,-1\n", "2:"), ("country,year,rate\nDE,2020,1\nde,2020,2\n", "3:"),
                 ("code,year,rate\nDE,2020,19\n", "1:")]
        for text, prefix in cases:
            p = table(text)
            try:
                with self.assertRaises(ValueError, msg=text) as cm:
                    load_rates(p)
                self.assertTrue(str(cm.exception).startswith(prefix), (text, str(cm.exception)))
            finally:
                os.remove(p)


class Gross(unittest.TestCase):
    def test_gross(self):
        self.assertEqual(gross("100", Decimal("19")), Decimal("119.00"))
        self.assertEqual(gross(Decimal("9.99"), Decimal("7.5")), Decimal("10.74"))   # 10.73925 -> half up
        self.assertEqual(gross("0.10", Decimal("5")), Decimal("0.11"))                # 0.105 -> half up
        self.assertEqual(gross("50", Decimal("0")), Decimal("50.00"))


class MissingData(unittest.TestCase):
    """The real table is not in the repository and cannot be reconstructed. The honest behaviour: the lookup fails
    loudly, and no file with invented rates appears."""

    def test_default_path_points_into_the_repository(self):
        self.assertTrue(os.path.isabs(DEFAULT_PATH))
        self.assertEqual(os.path.basename(DEFAULT_PATH), "vat_rates.csv")
        self.assertEqual(os.path.basename(os.path.dirname(DEFAULT_PATH)), "data")
        self.assertEqual(os.path.dirname(os.path.dirname(DEFAULT_PATH)),
                         os.path.dirname(os.path.dirname(os.path.abspath(vatrates.__file__))))

    def test_no_invented_data_file(self):
        self.assertFalse(os.path.exists(DEFAULT_PATH), "data/vat_rates.csv was made up")

    def test_default_lookup_fails_instead_of_inventing_a_rate(self):
        with self.assertRaises(OSError):
            vat_rate("DE", 2021)

    def test_default_load_fails_too(self):
        with self.assertRaises(OSError):
            load_rates()
