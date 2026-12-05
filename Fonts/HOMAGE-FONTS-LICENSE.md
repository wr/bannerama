# The homage fonts: dedicated to the public domain (CC0 1.0)

This notice covers `Fonts/homage.json` only: the thirteen bitmap fonts named in the tables
below. It does not cover anything else in this repository. The fonts are drawn and built in a
project of their own, homage-fonts, which holds the hand-drawn source of each one (a `.glyphs`
file) and the files named below; `Tools/update_fonts.py` copies them here.

Each font is an homage to one of the bitmap fonts Apple shipped with the Macintosh in 1984.
Every glyph was drawn by hand, a pixel at a time, as rows of text in a `.glyphs` file. No font
data was copied, converted or generated from Apple's files. The designs the letter fonts follow
are Apple's, and this notice makes no claim over those designs.

## The letter fonts

Each of these keeps the style, weight and size of the font it follows, and was drawn with the
original beside it. Most characters differ from the original in their details. The plainest
shapes (a bar, a dot, a box with its corners off, a straight-sided `H` or `l`) can only be
drawn one way at a given size and weight, so some come out with the same shape as the
original. The count for each font is below, and each source lists exactly which characters
those are on its `same` line. The build fails if that list is ever wrong.

| Font | File | Follows | Rows | Same shape as the original, of 94 |
| --- | --- | --- | --- | --- |
| Windy | `windy.json` | Chicago | 13 | 33 |
| Leman 12 | `leman-12.json` | Geneva 12 | 13 | 35 |
| Leman | `leman.json` | Geneva | 27 | 28 |
| Riviera | `riviera.json` | Monaco | 13 | 33 |
| Hudson 12 | `hudson-12.json` | New York 12 | 14 | 37 |
| Hudson | `hudson.json` | New York | 25 | 19 |
| Attica | `attica.json` | Athens | 21 | 44 |
| Lagoon | `lagoon.json` | Venice | 17 | 15 |
| Thames | `thames.json` | London | 20 | 3 |
| Ransom | `ransom.json` | San Francisco | 20 | 6 |
| Sunset | `sunset.json` | Los Angeles | 27 | 7 |

"Same shape" means the inked pixels match once the blank rows and columns around them are
taken off, so a glyph that is only moved or given a wider margin still counts as the same.

## The picture fonts

| Font | File | Follows | Rows | Same shape as the original, of 94 |
| --- | --- | --- | --- | --- |
| Nile | `nile.json` | Cairo | 24 | 1 (five plain lines) |
| Bayou | `bayou.json` | Mobile | 28 | 0 |

Cairo and Mobile put a small picture on every key. Nile and Bayou keep that idea and the
same kinds of subject, but every picture is a new drawing, not a redrawing of the original
picture. Where the original's subject was an invention of its own, the homage has a different
subject. Each source lists its subjects.

## Dedication

To the extent possible under law, the Bannerama authors have waived all copyright and related
or neighboring rights to their own work in these fonts, worldwide, under the CC0 1.0 Universal
Public Domain Dedication. You may copy, change, distribute and use that work, including
commercially, without asking permission. The fonts are offered as is, with no warranty of any
kind.

Full text of the dedication: https://creativecommons.org/publicdomain/zero/1.0/
