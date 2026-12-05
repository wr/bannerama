#!/usr/bin/env python3
"""Copies the bitmap fonts into Fonts/homage.json from a checkout of the homage-fonts project,
where they are drawn and built, in the order the font menu shows them. If the fonts changed,
check the counts in Fonts/HOMAGE-FONTS-LICENSE.md against that project's LICENSE.md.

    python3 Tools/update_fonts.py ../homage-fonts
"""
import json, os, sys

ORDER = ["windy", "leman", "leman-12", "hudson", "hudson-12", "riviera", "ransom", "attica", "thames",
         "sunset", "lagoon", "nile", "bayou"]
source = sys.argv[1]
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fonts = [json.load(open(os.path.join(source, "fonts", name + ".json")))[0] for name in ORDER]
with open(os.path.join(here, "Fonts", "homage.json"), "w") as out:
    json.dump(fonts, out)
print("wrote Fonts/homage.json:", ", ".join(f["name"] for f in fonts))
