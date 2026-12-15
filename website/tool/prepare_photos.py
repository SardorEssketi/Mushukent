"""Resize the Pexels cat photographs used by the demo posts on the homepage.

Usage: python website/tool/prepare_photos.py --input <folder with pexels-<id>.jpg>
Requires Pillow 11.2.1. The inputs are the 900 px Pexels downloads of the warmth design pass
(docs/design/warmth/directions/shared/photos on the design branch). Each output keeps the
`pexels-<id>` name, so the source stays traceable (see website/SOURCES.md). Metadata (EXIF,
ICC) is dropped. Widths are 400 and 800 px, or the source width when it is smaller.
"""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "src/photos"
# The three demo posts: lost (Рыжик), needs help (Уголёк), looking for a home (Персик).
PHOTOS = ("11325933", "1416791", "1870376")
WIDTHS = (400, 800)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    args = parser.parse_args()
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for stale in OUTPUT.glob("pexels-*"):
        stale.unlink()
    for photo in PHOTOS:
        with Image.open(args.input / f"pexels-{photo}.jpg") as source:
            image = source.convert("RGB")
        image.info.clear()
        for width in sorted({min(width, image.width) for width in WIDTHS}):
            height = round(image.height * width / image.width)
            resized = image.resize((width, height), Image.Resampling.LANCZOS)
            resized.save(OUTPUT / f"pexels-{photo}-{width}.webp", "WEBP", quality=80, method=6)
            resized.save(OUTPUT / f"pexels-{photo}-{width}.jpg", "JPEG", quality=82, optimize=True,
                         progressive=True)
            print(f"pexels-{photo}-{width}: {width}x{height}")


if __name__ == "__main__":
    main()
