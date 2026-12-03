"""Stdlib HTML-to-text extraction for bounded terms snapshots (convenience copy only)."""
import html, re, sys
from html.parser import HTMLParser

class _Extractor(HTMLParser):
    _SKIP = {"script", "style", "noscript", "svg", "template"}
    _BLOCK = {"p", "div", "br", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "table", "section", "article", "header", "footer", "dt", "dd", "blockquote", "pre"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []
        self.skip = 0

    def handle_starttag(self, tag, attrs):
        if tag in self._SKIP:
            self.skip += 1
        elif tag in self._BLOCK:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in self._SKIP:
            self.skip = max(0, self.skip - 1)
        elif tag in self._BLOCK:
            self.parts.append("\n")

    def handle_data(self, data):
        if not self.skip:
            self.parts.append(data)

def main():
    raw = open(sys.argv[1], "rb").read().decode("utf-8", "replace")
    ex = _Extractor()
    ex.feed(raw)
    text = "".join(ex.parts)
    lines = [re.sub(r"[ \t ]+", " ", l).strip() for l in text.splitlines()]
    out = []
    for l in lines:
        if l or (out and out[-1]):
            out.append(l)
    sys.stdout.write("\n".join(out).strip() + "\n")

main()
