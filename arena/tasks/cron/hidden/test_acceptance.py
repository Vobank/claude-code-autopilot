"""Hidden acceptance tests for the `cronx` task.

Written from the task statement (prompt.md) alone, without any reference
implementation. Every expected datetime was worked out by hand and checked
against the calendar. Only behaviour the statement spells out is tested.
"""
import time
import unittest
from datetime import datetime

from cronx import Cron, CronError, next_fire, prev_fire, fires_between

D = datetime


def err_text(expr):
    try:
        Cron(expr)
    except CronError as e:
        return str(e).lower()
    raise AssertionError("no CronError for %r" % (expr,))


class ParseValid(unittest.TestCase):
    def test_star_expansion(self):
        c = Cron("* * * * *")
        self.assertEqual(c.minutes, tuple(range(60)))
        self.assertEqual(c.hours, tuple(range(24)))
        self.assertEqual(c.days, tuple(range(1, 32)))
        self.assertEqual(c.months, tuple(range(1, 13)))
        self.assertEqual(c.weekdays, tuple(range(7)))

    def test_star_step_minutes(self):
        self.assertEqual(Cron("*/15 * * * *").minutes, (0, 15, 30, 45))

    def test_range_step(self):
        self.assertEqual(Cron("5-20/10 * * * *").minutes, (5, 15))

    def test_number_step_runs_to_field_max(self):
        self.assertEqual(Cron("10/20 * * * *").minutes, (10, 30, 50))
        self.assertEqual(Cron("* 20/2 * * *").hours, (20, 22))

    def test_day_of_month_and_month_steps_start_at_one(self):
        self.assertEqual(Cron("* * */10 * *").days, (1, 11, 21, 31))
        self.assertEqual(Cron("* * * */5 *").months, (1, 6, 11))

    def test_list_is_sorted_and_deduplicated(self):
        self.assertEqual(Cron("10,5-7,6,5 * * * *").minutes, (5, 6, 7, 10))

    def test_list_mixing_range_step_and_number(self):
        self.assertEqual(Cron("0-30/10,45 * * * *").minutes, (0, 10, 20, 30, 45))

    def test_leading_zeros(self):
        c = Cron("05 08 03 02 *")
        self.assertEqual((c.minutes, c.hours, c.days, c.months), ((5,), (8,), (3,), (2,)))

    def test_month_names(self):
        self.assertEqual(Cron("* * * jan,JUL *").months, (1, 7))
        self.assertEqual(Cron("* * * MAR/2 *").months, (3, 5, 7, 9, 11))
        self.assertEqual(Cron("* * * Oct-Dec *").months, (10, 11, 12))

    def test_weekday_names(self):
        self.assertEqual(Cron("* * * * MON-FRI").weekdays, (1, 2, 3, 4, 5))
        self.assertEqual(Cron("* * * * sat,Sun").weekdays, (0, 6))
        self.assertEqual(Cron("* * * * SUN-SAT").weekdays, tuple(range(7)))

    def test_seven_is_sunday_without_duplicates(self):
        self.assertEqual(Cron("* * * * 7").weekdays, (0,))
        self.assertEqual(Cron("* * * * 0,7").weekdays, (0,))
        self.assertEqual(Cron("* * * * 5-7").weekdays, (0, 5, 6))

    def test_weekday_steps(self):
        self.assertEqual(Cron("* * * * */2").weekdays, (0, 2, 4, 6))
        self.assertEqual(Cron("* * * * 1/3").weekdays, (0, 1, 4))

    def test_whitespace_separators_and_padding(self):
        c = Cron("  5 \t 6   7\t8  * \t")
        self.assertEqual((c.minutes, c.hours, c.days, c.months), ((5,), (6,), (7,), (8,)))

    def test_cronerror_is_valueerror(self):
        self.assertTrue(issubclass(CronError, ValueError))


class ParseInvalid(unittest.TestCase):
    def assertInvalid(self, expr):
        with self.assertRaises(CronError, msg=repr(expr)):
            Cron(expr)

    def test_out_of_range_numbers(self):
        for e in ("60 * * * *", "* 24 * * *", "* * 0 * *", "* * 32 * *", "* * * 0 *",
                  "* * * 13 *", "* * * * 8"):
            self.assertInvalid(e)

    def test_range_errors(self):
        for e in ("5-1 * * * *", "* * * * 7-0", "* * * 12-1 *", "1-60 * * * *", "1-2-3 * * * *"):
            self.assertInvalid(e)

    def test_empty_items(self):
        for e in ("1,,2 * * * *", ",1 * * * *", "1, * * * *", "* * * , *"):
            self.assertInvalid(e)

    def test_bad_steps(self):
        for e in ("*/0 * * * *", "*/ * * * *", "1-5/ * * * *", "*/-1 * * * *", "1/2/3 * * * *",
                  "/5 * * * *", "5/0 * * * *"):
            self.assertInvalid(e)

    def test_negative_and_garbage_characters(self):
        for e in ("-1 * * * *", "1.5 * * * *", "a * * * *", "? * * * *", "L * * * *",
                  "*5 * * * *", "1-* * * * *", "+5 * * * *"):
            self.assertInvalid(e)

    def test_wrong_number_of_fields(self):
        for e in ("", "   ", "*", "* * * *", "* * * * * *", "0 0 * * * *"):
            self.assertInvalid(e)

    def test_names_in_wrong_field_or_unknown(self):
        for e in ("* * * MON *", "* * * * JAN", "* * * FOO *", "* * * * FOO",
                  "* * * * MONDAY", "* * * JANUARY *", "MON * * * *", "* * * * MO"):
            self.assertInvalid(e)

    def test_error_names_minute_and_hour(self):
        self.assertIn("minute", err_text("61 * * * *"))
        self.assertIn("hour", err_text("* 25 * * *"))

    def test_error_names_day_of_month(self):
        self.assertIn("day of month", err_text("* * 32 * *"))
        self.assertIn("day of month", err_text("* * 0 * *"))

    def test_error_names_month(self):
        self.assertIn("month", err_text("* * * 13 *"))
        self.assertIn("month", err_text("* * * MON *"))

    def test_error_names_day_of_week(self):
        self.assertIn("day of week", err_text("* * * * 8"))
        self.assertIn("day of week", err_text("* * * * JAN"))

    def test_error_names_field_for_bad_step(self):
        self.assertIn("hour", err_text("0 */0 * * *"))
        self.assertIn("day of week", err_text("0 0 * * 1-3/0"))


class Macros(unittest.TestCase):
    def test_macros_equal_long_forms(self):
        pairs = {"@yearly": "0 0 1 1 *", "@annually": "0 0 1 1 *", "@monthly": "0 0 1 * *",
                 "@weekly": "0 0 * * 0", "@daily": "0 0 * * *", "@midnight": "0 0 * * *",
                 "@hourly": "0 * * * *"}
        for m, long_form in pairs.items():
            self.assertEqual(Cron(m), Cron(long_form), m)

    def test_macros_case_insensitive_and_expanded(self):
        c = Cron("@WeeKly")
        self.assertEqual((c.minutes, c.hours, c.weekdays), ((0,), (0,), (0,)))
        self.assertEqual(Cron("@YEARLY").months, (1,))

    def test_unknown_macros_rejected(self):
        for e in ("@reboot", "@foo", "@", "@daily extra", "@dailyy"):
            with self.assertRaises(CronError, msg=e):
                Cron(e)


class EqualityHashStr(unittest.TestCase):
    def test_spec_equalities(self):
        self.assertEqual(Cron("0 0 * * 7"), Cron("@weekly"))
        self.assertEqual(Cron("*/30 * * * *"), Cron("0,30 * * * *"))
        self.assertEqual(Cron("0 0 1-31 * *"), Cron("@daily"))

    def test_hash_matches_equality(self):
        self.assertEqual(hash(Cron("0 0 * * 7")), hash(Cron("@weekly")))
        self.assertEqual(hash(Cron("*/30 * * * *")), hash(Cron("0,30 * * * *")))
        self.assertEqual(len({Cron("0 0 * * 7"), Cron("@weekly"), Cron("0 0 * * SUN")}), 1)

    def test_day_rule_difference(self):
        self.assertNotEqual(Cron("0 0 13 * *"), Cron("0 0 13 * FRI"))

    def test_equal_by_effective_day_matching(self):
        self.assertEqual(Cron("0 0 */1 * MON"), Cron("0 0 * * *"))
        self.assertEqual(hash(Cron("0 0 */1 * MON")), hash(Cron("0 0 * * *")))
        self.assertEqual(Cron("0 0 * * 0-6"), Cron("0 0 * * *"))

    def test_unequal_when_fields_differ(self):
        self.assertNotEqual(Cron("0 * * * *"), Cron("1 * * * *"))
        self.assertNotEqual(Cron("0 0 * * *"), Cron("0 1 * * *"))
        self.assertNotEqual(Cron("0 0 * 1 *"), Cron("0 0 * 2 *"))
        self.assertNotEqual(Cron("0 0 1 * *"), Cron("0 0 2 * *"))
        self.assertNotEqual(Cron("0 0 * * MON"), Cron("0 0 */1 * MON"))

    def test_str_is_expression_as_given_stripped(self):
        self.assertEqual(str(Cron("  */5  *\t* * MON-FRI \t")), "*/5  *\t* * MON-FRI")
        self.assertEqual(str(Cron("@Daily")), "@Daily")


class DayRule(unittest.TestCase):
    def test_both_restricted_is_or(self):
        # June 2024: Fridays are 7,14,21,28; the 13th is a Thursday.
        got = fires_between("0 0 13 * FRI", D(2024, 6, 1), D(2024, 7, 1))
        self.assertEqual(got, [D(2024, 6, d) for d in (7, 13, 14, 21, 28)])

    def test_dow_star_only_dom_decides(self):
        got = fires_between("0 0 13 * *", D(2024, 6, 1), D(2024, 7, 1))
        self.assertEqual(got, [D(2024, 6, 13)])

    def test_dom_star_only_dow_decides(self):
        got = fires_between("0 0 * * FRI", D(2024, 6, 1), D(2024, 7, 1))
        self.assertEqual(got, [D(2024, 6, d) for d in (7, 14, 21, 28)])

    def test_star_slash_one_is_a_restriction(self):
        got = fires_between("0 0 */1 * MON", D(2024, 1, 1), D(2024, 1, 8))
        self.assertEqual(got, [D(2024, 1, d) for d in range(1, 8)])

    def test_full_range_is_a_restriction(self):
        got = fires_between("0 0 1-31 * MON", D(2024, 1, 1), D(2024, 1, 8))
        self.assertEqual(got, [D(2024, 1, d) for d in range(1, 8)])

    def test_or_rule_with_dom_that_never_exists_in_month(self):
        # day 30 never occurs in February, but Mondays still fire (Feb 5 2024).
        self.assertEqual(next_fire("0 0 30 2 MON", D(2024, 1, 1)), D(2024, 2, 5))

    def test_month_still_restricts_in_or_rule(self):
        # 13th or Friday, but only in December 2024 (Dec 13 is a Friday).
        got = fires_between("0 0 13 12 FRI", D(2024, 11, 1), D(2025, 1, 1))
        self.assertEqual(got, [D(2024, 12, d) for d in (6, 13, 20, 27)])


class NextFire(unittest.TestCase):
    def test_every_minute_drops_seconds(self):
        self.assertEqual(next_fire("* * * * *", D(2024, 5, 5, 10, 20, 30, 123456)),
                         D(2024, 5, 5, 10, 21))

    def test_strictly_later_than_after(self):
        self.assertEqual(next_fire("* * * * *", D(2024, 5, 5, 10, 20)), D(2024, 5, 5, 10, 21))
        self.assertEqual(next_fire("20 10 * * *", D(2024, 5, 5, 10, 20)), D(2024, 5, 6, 10, 20))

    def test_sub_minute_before_fire_time(self):
        self.assertEqual(next_fire("20 10 * * *", D(2024, 5, 5, 10, 19, 59, 999999)),
                         D(2024, 5, 5, 10, 20))

    def test_after_with_seconds_past_fire_time(self):
        self.assertEqual(next_fire("20 10 * * *", D(2024, 5, 5, 10, 20, 0, 1)),
                         D(2024, 5, 6, 10, 20))

    def test_step_rolls_over_hour(self):
        self.assertEqual(next_fire("*/15 * * * *", D(2024, 5, 5, 12, 50)), D(2024, 5, 5, 13, 0))

    def test_year_rollover(self):
        self.assertEqual(next_fire("0 0 1 1 *", D(2024, 1, 1)), D(2025, 1, 1))
        self.assertEqual(next_fire("@yearly", D(2024, 12, 31, 23, 59)), D(2025, 1, 1))

    def test_day_31_skips_short_months(self):
        self.assertEqual(next_fire("0 0 31 * *", D(2024, 4, 1)), D(2024, 5, 31))
        self.assertEqual(next_fire("0 0 31 * *", D(2024, 1, 31)), D(2024, 3, 31))

    def test_weekday_range_skips_weekend(self):
        # 2024-05-03 is a Friday.
        self.assertEqual(next_fire("30 2 * * MON-FRI", D(2024, 5, 3, 10, 0)), D(2024, 5, 6, 2, 30))

    def test_accepts_cron_object_and_macro(self):
        self.assertEqual(next_fire(Cron("@hourly"), D(2024, 5, 5, 10, 20)), D(2024, 5, 5, 11, 0))
        self.assertEqual(next_fire("@daily", D(2024, 5, 5, 10, 20)), D(2024, 5, 6, 0, 0))

    def test_result_has_zero_seconds(self):
        r = next_fire("*/7 * * * *", D(2024, 5, 5, 10, 20, 45, 999))
        self.assertEqual((r.second, r.microsecond), (0, 0))

    def test_invalid_expression_raises_cronerror(self):
        with self.assertRaises(CronError):
            next_fire("61 * * * *", D(2024, 1, 1))


class PrevFire(unittest.TestCase):
    def test_every_minute_floors(self):
        self.assertEqual(prev_fire("* * * * *", D(2024, 5, 5, 10, 20, 30)), D(2024, 5, 5, 10, 20))

    def test_strictly_earlier_than_before(self):
        self.assertEqual(prev_fire("* * * * *", D(2024, 5, 5, 10, 20)), D(2024, 5, 5, 10, 19))
        self.assertEqual(prev_fire("20 10 * * *", D(2024, 5, 5, 10, 20)), D(2024, 5, 4, 10, 20))

    def test_microsecond_after_fire_time(self):
        self.assertEqual(prev_fire("20 10 * * *", D(2024, 5, 5, 10, 20, 0, 1)),
                         D(2024, 5, 5, 10, 20))

    def test_year_rollover_back(self):
        self.assertEqual(prev_fire("0 0 1 1 *", D(2024, 1, 1)), D(2023, 1, 1))

    def test_day_31_skips_short_months_backwards(self):
        self.assertEqual(prev_fire("0 0 31 * *", D(2024, 5, 15)), D(2024, 3, 31))

    def test_or_rule_backwards(self):
        # June 2024: 13th is Thursday, Fridays are 7 and 14.
        self.assertEqual(prev_fire("0 0 13 * FRI", D(2024, 6, 14)), D(2024, 6, 13))
        self.assertEqual(prev_fire("0 0 13 * FRI", D(2024, 6, 13)), D(2024, 6, 7))

    def test_result_has_zero_seconds(self):
        r = prev_fire("*/7 * * * *", D(2024, 5, 5, 10, 20, 45, 999))
        self.assertEqual((r.second, r.microsecond), (0, 0))


class FiresBetween(unittest.TestCase):
    def test_start_inclusive_end_exclusive(self):
        got = fires_between("0 * * * *", D(2024, 5, 5, 10, 0), D(2024, 5, 5, 13, 0))
        self.assertEqual(got, [D(2024, 5, 5, h) for h in (10, 11, 12)])

    def test_unaligned_start_excludes_earlier_minute(self):
        got = fires_between("*/20 * * * *", D(2024, 1, 1, 0, 20, 30), D(2024, 1, 1, 1, 0, 30))
        self.assertEqual(got, [D(2024, 1, 1, 0, 40), D(2024, 1, 1, 1, 0)])

    def test_equal_bounds_empty_and_reversed_raises(self):
        self.assertEqual(fires_between("* * * * *", D(2024, 1, 1), D(2024, 1, 1)), [])
        with self.assertRaises(ValueError):
            fires_between("* * * * *", D(2024, 1, 2), D(2024, 1, 1))

    def test_weekday_count_in_january_2024(self):
        got = fires_between("0 9 * * MON-FRI", D(2024, 1, 1), D(2024, 2, 1))
        self.assertEqual(len(got), 23)
        self.assertEqual(got, sorted(got))
        self.assertEqual(got[0], D(2024, 1, 1, 9))
        self.assertEqual(got[-1], D(2024, 1, 31, 9))

    def test_never_firing_returns_empty(self):
        self.assertEqual(fires_between("0 0 30 2 *", D(2000, 1, 1), D(2100, 1, 1)), [])

    def test_leap_days_across_2100(self):
        got = fires_between("0 0 29 2 *", D(2000, 1, 1), D(2105, 1, 1))
        self.assertEqual(len(got), 26)
        self.assertEqual(got[0], D(2000, 2, 29))
        self.assertFalse(any(t.year == 2100 for t in got))  # 2100 is not a leap year
        self.assertEqual(got[-2:], [D(2096, 2, 29), D(2104, 2, 29)])


class NeverAndLeap(unittest.TestCase):
    def assertNeverFires(self, expr):
        t0 = time.perf_counter()
        with self.assertRaises(CronError):
            next_fire(expr, D(2024, 1, 1))
        with self.assertRaises(CronError):
            prev_fire(expr, D(2024, 1, 1))
        self.assertLess(time.perf_counter() - t0, 1.5, expr)

    def test_feb_30_never_fires(self):
        self.assertNeverFires("0 0 30 2 *")

    def test_day_31_in_30_day_months_never_fires(self):
        self.assertNeverFires("0 0 31 4,6,9,11 *")

    def test_feb_29_after_2096_is_2104(self):
        self.assertEqual(next_fire("0 0 29 2 *", D(2096, 2, 29)), D(2104, 2, 29))
        self.assertEqual(next_fire("0 0 29 2 *", D(2097, 1, 1)), D(2104, 2, 29))

    def test_feb_29_before_2104_is_2096(self):
        self.assertEqual(prev_fire("0 0 29 2 *", D(2104, 2, 29)), D(2096, 2, 29))
        self.assertEqual(prev_fire("0 0 29 2 *", D(2100, 3, 1)), D(2096, 2, 29))

    def test_2000_is_leap_and_2024_to_2028(self):
        self.assertEqual(next_fire("0 0 29 2 *", D(1999, 1, 1)), D(2000, 2, 29))
        self.assertEqual(next_fire("0 0 29 2 *", D(2024, 3, 1)), D(2028, 2, 29))


class Performance(unittest.TestCase):
    CASES = [
        ("n", "0 0 29 2 *", D(1, 1, 1), D(4, 2, 29, 0, 0)),
        ("p", "0 0 29 2 *", D(9998, 1, 1), D(9996, 2, 29, 0, 0)),
        ("n", "59 23 31 12 *", D(1, 1, 1), D(1, 12, 31, 23, 59)),
        ("p", "0 0 1 1 *", D(9998, 12, 31), D(9998, 1, 1, 0, 0)),
        ("n", "0 0 29 2 *", D(2097, 1, 1), D(2104, 2, 29, 0, 0)),
        ("n", "0 0 31 * *", D(2024, 4, 1), D(2024, 5, 31, 0, 0)),
        ("n", "59 23 31 12 FRI", D(2024, 12, 1), D(2024, 12, 6, 23, 59)),
        ("p", "0 0 29 2 *", D(2100, 3, 1), D(2096, 2, 29, 0, 0)),
    ]

    def test_hard_cases_are_correct_and_fast(self):
        reps = 3
        t0 = time.perf_counter()
        results = []
        for _ in range(reps):
            for kind, expr, at, want in self.CASES:
                f = next_fire if kind == "n" else prev_fire
                results.append((f(expr, at), want))
        elapsed = time.perf_counter() - t0
        for got, want in results:
            self.assertEqual(got, want)
        self.assertLess(elapsed, 2.0)  # 24 calls, spec asks for < 50 ms each

    def test_sparse_expression_in_far_future_is_fast(self):
        t0 = time.perf_counter()
        for _ in range(20):
            r = next_fire("0 0 29 2 *", D(9990, 1, 1))
            self.assertEqual(r, D(9992, 2, 29))
        self.assertLess(time.perf_counter() - t0, 2.0)

    def test_never_fire_deep_in_range_is_fast(self):
        t0 = time.perf_counter()
        with self.assertRaises(CronError):
            next_fire("0 0 31 2,4,6,9,11 *", D(5000, 1, 1))
        with self.assertRaises(CronError):
            prev_fire("0 0 31 2,4,6,9,11 *", D(5000, 1, 1))
        self.assertLess(time.perf_counter() - t0, 1.5)


class DatetimeRangeEdges(unittest.TestCase):
    def test_search_past_datetime_max_raises(self):
        with self.assertRaises(CronError):
            next_fire("* * * * *", D(9999, 12, 31, 23, 59))
        with self.assertRaises(CronError):
            next_fire("0 0 29 2 *", D(9996, 3, 1))

    def test_search_before_datetime_min_raises(self):
        with self.assertRaises(CronError):
            prev_fire("* * * * *", D(1, 1, 1, 0, 0))

    def test_extreme_but_reachable_results(self):
        self.assertEqual(next_fire("* * * * *", D(9999, 12, 31, 23, 58)), D(9999, 12, 31, 23, 59))
        self.assertEqual(prev_fire("* * * * *", D(1, 1, 1, 0, 1)), D(1, 1, 1, 0, 0))


if __name__ == "__main__":
    unittest.main()
