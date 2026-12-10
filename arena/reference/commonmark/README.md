# commonmark: no reference solution here

The hidden tests are the 652 examples of the CommonMark 0.31.2 spec, whose expected HTML comes from the spec's own
reference implementations (cmark, commonmark.js), so they are passable by construction. What this repository proves
instead is the scoring path: `tests/test_arena.py` (`LongHorizonTests`) scores an oracle that answers every example
from `spec.json` (652 of 652), the seed stub (0), a converter importing a third-party package (0, rule violation) and
one that hangs on a single example (651: only that example fails).
