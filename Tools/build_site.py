#!/usr/bin/env python3
"""Builds the web page into .build/site: a copy of site/ with its Markdown pages filled in.

A page in site/ may hold a line like <!-- markdown: PRIVACY.md -->. That file, named from the
top of the repo, is turned into HTML in the line's place, so the page shows the same words as
the file and they are written only once. Everything else is copied as it is.

    python3 Tools/build_site.py

To look at the result, serve it with python3 -m http.server -d .build/site and open
http://localhost:8000.
"""
import pathlib, re, shutil

from md_to_release_notes import render_body

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / ".build" / "site"
MARK = re.compile(r"<!--\s*markdown:\s*(\S+)\s*-->")

shutil.rmtree(OUT, ignore_errors=True)
shutil.copytree(ROOT / "site", OUT)

for page in sorted(OUT.rglob("*.html")):
    text = page.read_text(encoding="utf-8")
    filled = MARK.sub(lambda m: render_body((ROOT / m.group(1)).read_text(encoding="utf-8")), text)
    if filled != text:
        page.write_text(filled, encoding="utf-8")
        print(f"filled {page.relative_to(OUT)}")

print(f"built {OUT.relative_to(ROOT)}")
