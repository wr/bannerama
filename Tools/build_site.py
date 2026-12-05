#!/usr/bin/env python3
"""Builds the web page into .build/site: a copy of site/ with its Markdown pages filled in.

A page in site/ may hold a line like <!-- markdown: PRIVACY.md -->. That file, named from the
top of the repo, is turned into HTML in the line's place, so the page shows the same words as
the file and they are written only once. Everything else is copied as it is, and the repo's
social preview picture is put in as img/card.png.

With from "…", as in <!-- markdown: CHANGELOG.md from "## v" -->, the file is used from its
first line that starts with those characters, which leaves out a note at the top meant for
whoever edits the file.

    python3 Tools/build_site.py

To look at the result, serve it with python3 -m http.server -d .build/site and open
http://localhost:8000.
"""
import pathlib, re, shutil, sys

from md_to_release_notes import render_body

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / ".build" / "site"
MARK = re.compile(r'<!--\s*markdown:\s*(\S+)(?:\s+from\s+"([^"]+)")?\s*-->')


def fill(m: re.Match) -> str:
    name, start = m.group(1), m.group(2)
    lines = (ROOT / name).read_text(encoding="utf-8").splitlines()
    if start:
        at = next((i for i, line in enumerate(lines) if line.startswith(start)), None)
        if at is None:
            sys.exit(f"{name} has no line that starts with {start!r}")
        lines = lines[at:]
    return render_body("\n".join(lines))


shutil.rmtree(OUT, ignore_errors=True)
shutil.copytree(ROOT / "site", OUT)
# The picture link previews show is the repo's own social preview, kept in one place.
shutil.copy(ROOT / ".github" / "social-preview.png", OUT / "img" / "card.png")

for page in sorted(OUT.rglob("*.html")):
    text = page.read_text(encoding="utf-8")
    filled = MARK.sub(fill, text)
    if filled != text:
        page.write_text(filled, encoding="utf-8")
        print(f"filled {page.relative_to(OUT)}")

print(f"built {OUT.relative_to(ROOT)}")
