"""Narrow the Uzbek apostrophes in Nunito so «oʻ gʻ» set without gaps.

Nunito draws U+02BB (modifier letter turned comma, the Uzbek `ʻ` in oʻ, gʻ) on a
500-unit advance and U+02BC (`ʼ`) on 300, about twice Onest's proportion, so a
large Uzbek title reads «qo ʻ shamiz». This script gives both glyphs an advance
in Onest's proportion (Onest: 261 for `ʻ` against 595 for `o`), centres the
outline in the new advance and writes the patched font.

Nunito is licensed under the SIL Open Font License 1.1 without a Reserved Font
Name, so a modified version may keep the name. Keep `OFL.txt` next to the font.

Usage (needs fontTools):
    python frontend/tool/patch_nunito.py SOURCE.ttf frontend/assets/fonts/Nunito.ttf

SOURCE.ttf is the upstream variable font `Nunito[wght].ttf` from
https://github.com/google/fonts/tree/main/ofl/nunito .
"""

from __future__ import annotations

import sys

from fontTools.ttLib import TTFont

# Onest's apostrophe advance relative to its `o`.
TARGET_RATIO = 261 / 595
MIN_SIDE_BEARING = 30


def patch(source: str, target: str) -> None:
    font = TTFont(source)
    cmap = font.getBestCmap()
    glyf = font["glyf"]
    hmtx = font["hmtx"]
    o_advance = hmtx[cmap[ord("o")]][0]
    wanted = round(o_advance * TARGET_RATIO)

    for codepoint in (0x02BB, 0x02BC):
        name = cmap[codepoint]
        glyph = glyf[name]
        if glyph.isComposite():
            glyph.expand(glyf)
            # Decompose so the outline can be moved on its own.
            coords, end_pts, flags = glyph.getCoordinates(glyf)
            glyph.coordinates, glyph.endPtsOfContours, glyph.flags = (
                coords,
                end_pts,
                flags,
            )
            glyph.numberOfContours = len(end_pts)
            del glyph.components
        glyph.recalcBounds(glyf)
        width = glyph.xMax - glyph.xMin
        advance = max(wanted, width + 2 * MIN_SIDE_BEARING)
        shift = round((advance - width) / 2) - glyph.xMin
        glyph.coordinates.translate((shift, 0))
        glyph.recalcBounds(glyf)
        old = hmtx[name][0]
        hmtx[name] = (advance, glyph.xMin)
        print(f"U+{codepoint:04X} {name}: advance {old} -> {advance}")

    font.save(target)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        raise SystemExit(2)
    patch(sys.argv[1], sys.argv[2])
