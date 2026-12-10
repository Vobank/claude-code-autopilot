# Third-party files in this folder

- `spec.json`: the examples of the CommonMark Spec, version 0.31.2, exactly as published at
  <https://spec.commonmark.org/0.31.2/spec.json> (SHA-256 `d431b29d97b6f73e69d547109cf5081578fac931e72afe95639ebe766c1b2a20`).
  CommonMark Spec, Copyright (C) 2014-16 John MacFarlane, released under the Creative Commons
  Attribution-ShareAlike 4.0 International license (CC-BY-SA 4.0), <https://creativecommons.org/licenses/by-sa/4.0/>.
  Not modified. Because of the ShareAlike term, this file stays under CC-BY-SA 4.0 here, not under this repository's
  license.
- `normalize.py`: `test/normalize.py` of <https://github.com/commonmark/commonmark-spec> at tag 0.31.2, unmodified:
  the HTML normalisation the CommonMark test suite (`spec_tests.py`) applies to both expected and actual output.
  Copyright (c) 2014, John MacFarlane (BSD 2-clause), derived in part from markdowntest, Copyright 2013 Karl Dubost
  (MIT).
- `LICENSE-commonmark-spec.txt`: the full license text of that repository (CC-BY-SA 4.0 notice for the spec, BSD
  2-clause for the test software, MIT for the normalisation code it derives from).

`test_spec.py` is this repository's own code (MIT): one test per spec example, scored as the CommonMark test suite
does (normalised expected HTML == normalised actual HTML).
