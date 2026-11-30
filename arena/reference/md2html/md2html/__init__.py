import re


def _esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _inline(s):
    codes = []

    def stash(m):
        codes.append("<code>%s</code>" % _esc(m.group(1)))
        return "\x00%d\x00" % (len(codes) - 1)
    s = re.sub(r"`([^`]+)`", stash, s)
    links = []

    def link(m):
        links.append('<a href="%s">%s</a>' % (_esc(m.group(2)).replace('"', "&quot;"), _inline_fmt(m.group(1))))
        return "\x01%d\x01" % (len(links) - 1)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", link, s)
    s = _inline_fmt(s)
    s = re.sub("\x01(\\d+)\x01", lambda m: links[int(m.group(1))], s)
    return re.sub("\x00(\\d+)\x00", lambda m: codes[int(m.group(1))], s)


def _inline_fmt(s):
    s = _esc(s)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    return re.sub(r"\*(.+?)\*", r"<em>\1</em>", s)


def convert(text):
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    out, i = [], 0
    ul, ol = re.compile(r"^[-*] (.*)$"), re.compile(r"^\d+\. (.*)$")
    while i < len(lines):
        ln = lines[i]
        if not ln.strip():
            i += 1
        elif ln.startswith("```"):
            i += 1
            buf = []
            while i < len(lines) and not lines[i].startswith("```"):
                buf.append(lines[i])
                i += 1
            i += 1
            out.append("<pre><code>%s</code></pre>" % _esc("\n".join(buf)))
        elif re.match(r"^#{1,6} ", ln):
            n = len(ln) - len(ln.lstrip("#"))
            out.append("<h%d>%s</h%d>" % (n, _inline(ln[n + 1:].rstrip("# ").strip()), n))
            i += 1
        elif ul.match(ln) or ol.match(ln):
            rx, tag = (ul, "ul") if ul.match(ln) else (ol, "ol")
            items = []
            while i < len(lines) and rx.match(lines[i]):
                items.append("<li>%s</li>" % _inline(rx.match(lines[i]).group(1)))
                i += 1
            out.append("<%s>%s</%s>" % (tag, "".join(items), tag))
        else:
            buf = []
            while i < len(lines) and lines[i].strip() and not lines[i].startswith("```") \
                    and not re.match(r"^#{1,6} ", lines[i]) and not ul.match(lines[i]) and not ol.match(lines[i]):
                buf.append(lines[i])
                i += 1
            out.append("<p>%s</p>" % _inline("\n".join(buf)))
    return "\n".join(out)
