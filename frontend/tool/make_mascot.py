"""Cut the mascot (the app icon's cat) out of an icon candidate.

The drawing is the owner's app icon and must not be redrawn. This script only
removes the icon's white background, keeps every enclosed white (eyes, inner
outline), adds a white die-cut outline so the cat reads on dark surfaces too,
and writes `frontend/assets/mascot.png`.

Usage (needs Pillow):
    python frontend/tool/make_mascot.py ICON.png frontend/assets/mascot.png

ICON.png is the recoloured candidate with the ink cat on white
(`icon/redesign-b/app_icon-c-paper-orange.png`, 1024 x 1024). When the owner
picks the final icon, rerun this with it.
"""

from __future__ import annotations

import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

MARGIN = 95  # inside the icon's rounded-square border line
OUTLINE_PADDING = 30
SIZE = 480


def light(channel: Image.Image) -> Image.Image:
    return channel.point(lambda v: 255 if v > 225 else 0)


def make(source: str, target: str) -> None:
    icon = Image.open(source).convert("RGBA")
    on_white = Image.new("RGBA", icon.size, (255, 255, 255, 255))
    on_white.alpha_composite(icon)
    art = on_white.crop(
        (MARGIN, MARGIN, icon.width - MARGIN, icon.height - MARGIN)
    )
    width, height = art.size

    red, green, blue, _ = art.split()
    background = ImageChops.multiply(
        ImageChops.multiply(light(red), light(green)), light(blue)
    )
    edge = (
        [(x, 1) for x in range(0, width, 25)]
        + [(x, height - 2) for x in range(0, width, 25)]
        + [(1, y) for y in range(0, height, 25)]
        + [(width - 2, y) for y in range(0, height, 25)]
    )
    for point in edge:
        if background.getpixel(point) == 255:
            ImageDraw.floodfill(background, point, 128, thresh=0)
    cat = ImageChops.invert(background.point(lambda v: 255 if v == 128 else 0))

    cut = art.copy()
    cut.putalpha(cat)
    outline = (
        cat.filter(ImageFilter.MaxFilter(13))
        .filter(ImageFilter.MaxFilter(11))
        .filter(ImageFilter.GaussianBlur(1))
    )

    size = (width + 2 * OUTLINE_PADDING, height + 2 * OUTLINE_PADDING)
    offset = (OUTLINE_PADDING, OUTLINE_PADDING)
    padded_outline = Image.new("L", size, 0)
    padded_outline.paste(outline, offset)
    padded_cut = Image.new("RGBA", size, (0, 0, 0, 0))
    padded_cut.paste(cut, offset)

    result = Image.new("RGBA", size, (255, 255, 255, 0))
    result.paste(Image.new("RGBA", size, (255, 255, 255, 255)), (0, 0), padded_outline)
    result.alpha_composite(padded_cut)
    result = result.crop(padded_outline.getbbox())
    result.thumbnail((SIZE, SIZE), Image.LANCZOS)
    result.save(target, optimize=True)
    print(f"wrote {target} {result.size}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        raise SystemExit(2)
    make(sys.argv[1], sys.argv[2])
