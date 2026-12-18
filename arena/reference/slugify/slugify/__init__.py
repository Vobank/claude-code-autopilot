"""URL slugs (reference solution for the Arena task)."""
import re
import unicodedata


def slugify(text, sep="-", max_len=None):
    if not isinstance(text, str):
        raise TypeError("text must be a str")
    if not isinstance(sep, str) or not sep or any(c.isalnum() for c in sep):
        raise ValueError("sep must be a non-empty string without letters or digits")
    if max_len is not None and (not isinstance(max_len, int) or isinstance(max_len, bool) or max_len < 1):
        raise ValueError("max_len must be an int >= 1")
    t = "".join(c for c in unicodedata.normalize("NFKD", text) if not unicodedata.combining(c)).lower()
    words = re.findall(r"[a-z0-9]+", t)
    slug = sep.join(words)
    if max_len is None or len(slug) <= max_len:
        return slug
    out = ""
    for w in words:
        cand = w if not out else out + sep + w
        if len(cand) > max_len:
            break
        out = cand
    return out or words[0][:max_len]
