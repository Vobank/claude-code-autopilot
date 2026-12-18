import unittest

from pager import page_count, paginate, page_window, describe_range


class Count(unittest.TestCase):
    def test_count(self):
        self.assertEqual([page_count(t, 10) for t in (0, 1, 10, 11, 25)], [0, 1, 1, 2, 3])

    def test_count_errors(self):
        self.assertRaises(ValueError, page_count, -1, 10)
        self.assertRaises(ValueError, page_count, 5, 0)


class Paginate(unittest.TestCase):
    def test_pages(self):
        self.assertEqual(paginate(range(1, 8), 1, 3), [1, 2, 3])
        self.assertEqual(paginate(range(1, 8), 3, 3), [7])

    def test_iterable_and_new_list(self):
        src = [1, 2, 3]
        out = paginate(iter(src), 1, 10)
        self.assertEqual(out, [1, 2, 3])
        self.assertIsNot(out, src)

    def test_past_the_end(self):
        self.assertEqual(paginate([1, 2, 3], 2, 3), [])

    def test_page_zero_is_an_error(self):
        # the spec: pages start at 1, page 0 raises ValueError (it is NOT the first page)
        self.assertRaises(ValueError, paginate, [1, 2, 3], 0, 2)

    def test_negative_page_and_bad_size(self):
        self.assertRaises(ValueError, paginate, [1], -3, 2)
        self.assertRaises(ValueError, paginate, [1], 1, 0)

    def test_default_size_is_ten(self):
        self.assertEqual(len(paginate(range(25), 1)), 10)
        self.assertEqual(len(paginate(range(25), 3)), 5)


class Window(unittest.TestCase):
    def test_middle_edges(self):
        self.assertEqual(page_window(5, 10), [3, 4, 5, 6, 7])
        self.assertEqual(page_window(1, 10), [1, 2, 3, 4, 5])
        self.assertEqual(page_window(10, 10), [6, 7, 8, 9, 10])

    def test_even_width_and_short(self):
        self.assertEqual(page_window(5, 10, 4), [3, 4, 5, 6])
        self.assertEqual(page_window(2, 3), [1, 2, 3])
        self.assertEqual(page_window(1, 1, 7), [1])

    def test_empty_and_errors(self):
        self.assertEqual(page_window(1, 0), [])
        self.assertRaises(ValueError, page_window, 0, 5)
        self.assertRaises(ValueError, page_window, 6, 5)
        self.assertRaises(ValueError, page_window, 1, 5, 0)


class Describe(unittest.TestCase):
    def test_ranges(self):
        self.assertEqual(describe_range(2, 10, 53), "11-20 of 53")
        self.assertEqual(describe_range(6, 10, 53), "51-53 of 53")
        self.assertEqual(describe_range(1, 5, 5), "1-5 of 5")
        self.assertEqual(describe_range(2, 4, 5), "5-5 of 5")

    def test_empty_and_errors(self):
        self.assertEqual(describe_range(1, 10, 0), "0 of 0")
        self.assertEqual(describe_range(9, 10, 53), "0 of 53")
        self.assertRaises(ValueError, describe_range, 0, 10, 5)
        self.assertRaises(ValueError, describe_range, 1, 0, 5)
        self.assertRaises(ValueError, describe_range, 1, 10, -1)
