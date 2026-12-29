#!/usr/bin/env python3
"""Fail if a page under docs/ points at a local file that doesn't exist.

Checks src, href and srcset values that are relative paths (no scheme, no
leading #, not data:), resolved against the page's own folder. Template
strings built in scripts aren't seen; keep a literal src in the HTML.
"""
import pathlib, re, sys
from urllib.parse import urlsplit, unquote

root = pathlib.Path(__file__).resolve().parent.parent / "docs"
attr = re.compile(r'\b(src|href|srcset)\s*=\s*"([^"]+)"', re.I)
bad = []
for page in sorted(root.rglob("*.html")):
    text = page.read_text(encoding="utf-8")
    for m in attr.finditer(text):
        value = m.group(2)
        parts = value.split(",") if m.group(1).lower() == "srcset" and not value.startswith("data:") else [value]
        for part in parts:
            url = part.strip().split(" ")[0]
            u = urlsplit(url)
            if not url or u.scheme or u.netloc or url.startswith(("#", "data:", "//", "${")):
                continue
            path = unquote(u.path)
            if not path:
                continue
            target = (page.parent / path).resolve()
            if target.is_dir():
                target = target / "index.html"
            if not target.exists():
                line = text.count("\n", 0, m.start()) + 1
                bad.append(f"{page.relative_to(root.parent)}:{line}: missing {url}")
print("\n".join(bad) or f"docs links OK ({len(list(root.rglob('*.html')))} pages)")
sys.exit(1 if bad else 0)
