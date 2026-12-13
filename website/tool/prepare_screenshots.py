"""Resize the reviewed captures of the redesigned app for the homepage.

Usage: python website/tool/prepare_screenshots.py --input .data/redesign-b-qa/site-captures
Requires Pillow 11.2.1. The inputs are 1170 x 2397 PNG captures of the web build
(phone layout, 390 x 799 at 3x) running against a local stack with demo data.
Unexpected input bytes fail closed because a changed capture needs a new review.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "src/screenshots"
SOURCE_SIZE = (1170, 2397)
WIDTHS = (270, 540)
SOURCES = {
    "map": "4f304faa1a4e90d2257b4e8d9cf2d34da7dcc66ef3fe495a8c97ae0162c42d89",
    "feed": "fcdc6516f307db33fc141d23b30d12759d72cb3244df3e515d3bb0ff4e040797",
    "leaderboard": "311917cd8314d8ac18b8cd7905fbf1bf9c735f622956fa33e6f43797bc366ea9",
    "profile": "2d39764e0b47c2efdd58221ba602cdb8abac1f65d5293e8c793f19970d9ec67b",
}
REVIEW = ("Captures of the design B web build on a local stack, 2026-12-13. Demo accounts and "
          "generated placeholder cat pictures only: no real user, photograph or contact detail "
          "is shown, so nothing is redacted. The map shows the public basemap and demo pins.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    args = parser.parse_args()
    # Validate ALL sources before writing any public derivative.
    originals = {}
    for name, expected in SOURCES.items():
        path = args.input / f"{name}.png"
        assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, f"Unreviewed capture: {name}"
        with Image.open(path) as source:
            assert source.size == SOURCE_SIZE, f"Unexpected dimensions: {name}"
            image = source.convert("RGB")
            image.info.clear()
            originals[name] = image
    OUTPUT.mkdir(parents=True, exist_ok=True)
    variants = {}
    for name, image in originals.items():
        for width in WIDTHS:
            height = SOURCE_SIZE[1] * width // SOURCE_SIZE[0]  # both sizes keep the ratio
            resized = image.resize((width, height), Image.Resampling.LANCZOS)
            for extension in ("webp", "jpg"):
                file = OUTPUT / f"app-{name}-{width}.{extension}"
                if extension == "webp":
                    resized.save(file, "WEBP", quality=84, method=6)
                else:
                    resized.save(file, "JPEG", quality=85, optimize=True, progressive=True)
                variants[file.name] = {"width": width, "height": height,
                                       "sha256": hashlib.sha256(file.read_bytes()).hexdigest()}
    (OUTPUT / "publication.json").write_text(json.dumps({
        "recipe_version": 2, "source_size": list(SOURCE_SIZE),
        "publication_review": REVIEW,
        "source_sha256": SOURCES, "variants": variants,
    }, indent=2) + "\n", encoding="utf-8")
    print(f"Prepared {len(variants)} metadata-free, reviewed derivatives in {OUTPUT}")


if __name__ == "__main__":
    main()
