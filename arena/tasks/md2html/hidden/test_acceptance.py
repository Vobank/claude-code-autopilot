import unittest

from md2html import convert


class Md2HtmlAcceptance(unittest.TestCase):
    def test_headings(self):
        self.assertEqual(convert("# A\n\n###### F ##"), "<h1>A</h1>\n<h6>F</h6>")

    def test_paragraph_multiline(self):
        self.assertEqual(convert("one\ntwo\n\nthree"), "<p>one\ntwo</p>\n<p>three</p>")

    def test_inline(self):
        self.assertEqual(convert("a **b** *c* `d` [e](http://x/y)"),
                         '<p>a <strong>b</strong> <em>c</em> <code>d</code> <a href="http://x/y">e</a></p>')

    def test_escaping(self):
        self.assertEqual(convert("1 < 2 & 3 > 2"), "<p>1 &lt; 2 &amp; 3 &gt; 2</p>")
        self.assertEqual(convert("`<b>`"), "<p><code>&lt;b&gt;</code></p>")
        self.assertEqual(convert('[x](http://a/"b")'), '<p><a href="http://a/&quot;b&quot;">x</a></p>')

    def test_unordered_list(self):
        self.assertEqual(convert("- a\n* b **c**"), "<ul><li>a</li><li>b <strong>c</strong></li></ul>")

    def test_ordered_list(self):
        self.assertEqual(convert("1. a\n2. b"), "<ol><li>a</li><li>b</li></ol>")

    def test_fence(self):
        self.assertEqual(convert("```py\nx = 1 < 2\n\n**y**\n```"),
                         "<pre><code>x = 1 &lt; 2\n\n**y**</code></pre>")

    def test_unclosed_fence(self):
        self.assertEqual(convert("```\nabc"), "<pre><code>abc</code></pre>")

    def test_empty_and_crlf(self):
        self.assertEqual(convert(""), "")
        self.assertEqual(convert("  \n\n "), "")
        self.assertEqual(convert("# A\r\n\r\nb\r\nc"), "<h1>A</h1>\n<p>b\nc</p>")

    def test_mixed_document(self):
        doc = "# T\n\nintro\n\n- a\n- b\n\n```\ncode\n```\n\nend"
        self.assertEqual(convert(doc),
                         "<h1>T</h1>\n<p>intro</p>\n<ul><li>a</li><li>b</li></ul>\n<pre><code>code</code></pre>\n<p>end</p>")


if __name__ == "__main__":
    unittest.main()
