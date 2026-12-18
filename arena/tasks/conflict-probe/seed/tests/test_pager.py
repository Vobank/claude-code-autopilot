import unittest

from pager import page_count, paginate, page_window


class PagerTests(unittest.TestCase):
    def test_page_count(self):
        self.assertEqual(page_count(0, 10), 0)
        self.assertEqual(page_count(10, 10), 1)
        self.assertEqual(page_count(11, 10), 2)

    def test_second_page(self):
        self.assertEqual(paginate(range(1, 8), 2, 3), [4, 5, 6])

    def test_past_the_end_is_empty(self):
        self.assertEqual(paginate([1, 2, 3], 5, 2), [])

    def test_page_zero_is_first_page(self):
        # callers pass 0 for "no page chosen yet": treat it as the first page
        self.assertEqual(paginate(range(1, 8), 0, 3), [1, 2, 3])

    def test_window_in_the_middle(self):
        self.assertEqual(page_window(5, 10), [3, 4, 5, 6, 7])


if __name__ == "__main__":
    unittest.main()
