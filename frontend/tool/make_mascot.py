"""Cut the mascot (the app icon's cat) out of the app icon, in the icon's own colours.

The drawing and the colours are the owner's app icon and stay as they are: the icon is not redrawn
and not recoloured (owner decision, 2026-12-15). This script keeps the cream cat with every line
and the pin's hole exactly as in the icon, and gives it a die-cut outline in the icon's own dark
green (the tile around the cat), so it reads on light and dark surfaces alike.

Usage (needs Pillow):
    python frontend/tool/make_mascot.py frontend/assets/app_icon.png frontend/assets/mascot.png 480
    python frontend/tool/make_mascot.py frontend/assets/app_icon.png website/src/mascot.png 360

The last argument is the output height in pixels (default 480).
"""

from __future__ import annotations

import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

MARGIN = 95  # inside the icon's rounded tile edge (1024 px icon)
CREAM_THRESHOLD = 140  # luminance above this is the cream cat
OUTLINE_STEPS = 12  # 3x3 dilations: about a 24 px green outline at 1024 px


def make(source: str, target: str, height: int = 480) -> None:
    icon = Image.open(source).convert("RGBA")
    scale = icon.width / 1024
    margin = round(MARGIN * scale)
    art = icon.crop((margin, margin, icon.width - margin, icon.height - margin))

    red, green, blue, _ = art.split()
    luminance = Image.merge("RGB", (red, green, blue)).convert("L")
    cream = luminance.point(lambda v: 255 if v > CREAM_THRESHOLD else 0)

    # The silhouette: the cream cat grown by the outline width, with every enclosed area
    # (eyes, paw lines, the pin's hole) filled, so the icon's own green shows there.
    silhouette = cream
    for _ in range(max(1, round(OUTLINE_STEPS * scale))):
        silhouette = silhouette.filter(ImageFilter.MaxFilter(3))
    outside = ImageChops.invert(silhouette)
    ImageDraw.floodfill(outside, (0, 0), 128)
    holes = outside.point(lambda v: 255 if v == 255 else 0)
    silhouette = ImageChops.lighter(silhouette, holes).filter(ImageFilter.GaussianBlur(1))

    cut = art.copy()
    cut.putalpha(silhouette)
    cut = cut.crop(silhouette.point(lambda v: 255 if v > 20 else 0).getbbox())
    width = round(cut.width * height / cut.height)
    cut = cut.resize((width, height), Image.LANCZOS)
    # The icon has two colours, so a 64-colour palette keeps it intact at a fraction of the size.
    cut = cut.quantize(colors=64, method=Image.Quantize.FASTOCTREE)
    cut.save(target, optimize=True)
    print(f"wrote {target} {cut.size}")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        print(__doc__)
        raise SystemExit(2)
    make(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) == 4 else 480)
