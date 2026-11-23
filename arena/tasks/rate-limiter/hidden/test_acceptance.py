import threading, unittest

from ratelimit import TokenBucket


class Clock:
    def __init__(self): self.t = 100.0
    def __call__(self): return self.t


class RateLimiterAcceptance(unittest.TestCase):
    def setUp(self):
        self.c = Clock()
        self.b = TokenBucket(2, 4, clock=self.c)

    def test_starts_full_then_denies(self):
        self.assertEqual([self.b.allow() for _ in range(5)], [True] * 4 + [False])

    def test_refill(self):
        for _ in range(4): self.b.allow()
        self.c.t += 1.0
        self.assertEqual([self.b.allow() for _ in range(3)], [True, True, False])

    def test_capacity_cap(self):
        self.b.allow(); self.c.t += 1000
        self.assertEqual(self.b.tokens(), 4)

    def test_keys_independent(self):
        for _ in range(4): self.b.allow("a")
        self.assertFalse(self.b.allow("a"))
        self.assertTrue(self.b.allow("b"))

    def test_cost_and_denied_takes_nothing(self):
        self.assertTrue(self.b.allow(cost=3))
        self.assertFalse(self.b.allow(cost=2))
        self.assertAlmostEqual(self.b.tokens(), 1.0)

    def test_retry_after(self):
        for _ in range(4): self.b.allow()
        self.assertAlmostEqual(self.b.retry_after(), 0.5)
        self.assertAlmostEqual(self.b.retry_after(cost=3), 1.5)
        self.assertAlmostEqual(self.b.tokens(), 0.0)
        self.c.t += 0.5
        self.assertEqual(self.b.retry_after(), 0.0)

    def test_validation(self):
        for bad in ((0, 1), (-1, 1), (1, 0)):
            with self.assertRaises(ValueError): TokenBucket(*bad)
        with self.assertRaises(ValueError): self.b.allow(cost=5)
        with self.assertRaises(ValueError): self.b.allow(cost=0)

    def test_clock_backwards_and_reset(self):
        for _ in range(4): self.b.allow()
        self.c.t -= 50
        self.assertFalse(self.b.allow())
        self.c.t += 50 + 0.5
        self.assertTrue(self.b.allow())
        self.b.reset("default")
        self.assertEqual(self.b.tokens(), 4)
        self.b.allow("x"); self.b.reset()
        self.assertEqual(self.b.tokens("x"), 4)

    def test_thread_safety(self):
        b = TokenBucket(1, 500, clock=lambda: 0.0)
        got = []
        def work():
            n = 0
            for _ in range(200):
                if b.allow(): n += 1
            got.append(n)
        ts = [threading.Thread(target=work) for _ in range(8)]
        for t in ts: t.start()
        for t in ts: t.join()
        self.assertEqual(sum(got), 500)


if __name__ == "__main__":
    unittest.main()
