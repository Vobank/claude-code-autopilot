import threading, time


class TokenBucket:
    def __init__(self, rate, capacity, clock=time.monotonic):
        if not rate > 0 or not isinstance(capacity, int) or capacity < 1:
            raise ValueError("rate must be > 0 and capacity an int >= 1")
        self.rate, self.capacity, self._clock = rate, capacity, clock
        self._b = {}
        self._lock = threading.Lock()

    def _refill(self, key):
        now = self._clock()
        tok, last = self._b.get(key, (float(self.capacity), now))
        tok = min(float(self.capacity), tok + max(0.0, now - last) * self.rate)
        self._b[key] = (tok, max(now, last))
        return tok

    def _check(self, cost):
        if cost < 1 or cost > self.capacity:
            raise ValueError("cost out of range")

    def allow(self, key="default", cost=1):
        self._check(cost)
        with self._lock:
            tok = self._refill(key)
            if tok >= cost:
                self._b[key] = (tok - cost, self._b[key][1])
                return True
            return False

    def retry_after(self, key="default", cost=1):
        self._check(cost)
        with self._lock:
            tok = self._refill(key)
            return 0.0 if tok >= cost else (cost - tok) / self.rate

    def tokens(self, key="default"):
        with self._lock:
            return self._refill(key)

    def reset(self, key=None):
        with self._lock:
            if key is None:
                self._b.clear()
            else:
                self._b.pop(key, None)
