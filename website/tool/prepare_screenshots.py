"""Resize the reviewed captures of the redesigned app for the homepage.

Usage: python website/tool/prepare_screenshots.py --input .data/redesign-b-qa/site-captures
Requires Pillow 11.2.1. The inputs are 1170 x 2397 PNG captures of the web build
(phone layout, 390 x 799 at 3x) running against a local stack with demo data, one
set per page language: <input>/ru, <input>/en and <input>/uz.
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
    "ru/map": "e6d74d0126389ba8b5eb50a0559945500a528f98f30cd776eacccccf4c9e129a",
    "ru/feed": "9594a10bed565e60142fe48b2231fd1aa30e7b7a7173153d5e8ebcc525c1f8b4",
    "ru/leaderboard": "b3f87907d614a645194af565b1094024c169ff9b18b2e8b012eb112f1d787abc",
    "ru/profile": "ced94d4ebb32d1a019ece8c18a6ae9fee60aaa7ca6682ded8a36b687a6b7aaf6",
    "en/map": "65e4a61ea25f39386cac8fc88a56a1f6fa1eabaca3eaa8a1f17d5abd22e93111",
    "en/feed": "ff671af27a73493139b34357d92968fdc7a85a075596e749c46fbcc652ba910c",
    "en/leaderboard": "40e8dc5bbc4f785962c33d4f6f71b1400096480851af7c4db62b1c8325e6ff14",
    "en/profile": "f7850f86c7eb98db70f8315c10c0a0d3d3350ae763e258fb1ded602cf7e5fe14",
    "uz/map": "e3bca16ab45f818db99d259bde9ad76f379af1c74b7ed111e1b5c6bdfcab9387",
    "uz/feed": "d35ab1f01e59361674ac83328953da3aaa4d8c172a42f90559c79a84eca7ce64",
    "uz/leaderboard": "d3ad02d5aa583f08b242e6cbd5e2e7f5ec66c4be509e9447400080bb64ddc26b",
    "uz/profile": "8de992930b3881a1dd37fdc25ca1dd3a2152ccfd905be0100360316f6a59cfc6",
}
REVIEW = ("Captures of the design B web build on a local stack, 2026-12-14, with the interface "
          "in the page's language. Demo accounts and free-licence stock cat photographs only "
          "(see website/SOURCES.md): no real user, user photograph or contact detail is shown, "
          "so nothing is redacted. The map shows the public basemap and demo pins.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    args = parser.parse_args()
    # Validate ALL sources before writing any public derivative.
    originals = {}
    for name, expected in SOURCES.items():
        path = args.input / f"{name}.png"  # name is "<lang>/<screen>"
        assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, f"Unreviewed capture: {name}"
        with Image.open(path) as source:
            assert source.size == SOURCE_SIZE, f"Unexpected dimensions: {name}"
            image = source.convert("RGB")
            image.info.clear()
            originals[name] = image
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for stale in OUTPUT.glob("app-*"):  # the allowlist is exact: drop derivatives of older recipes
        stale.unlink()
    variants = {}
    for name, image in originals.items():
        for width in WIDTHS:
            height = SOURCE_SIZE[1] * width // SOURCE_SIZE[0]  # both sizes keep the ratio
            resized = image.resize((width, height), Image.Resampling.LANCZOS)
            for extension in ("webp", "jpg"):
                file = OUTPUT / f"app-{name.replace('/', '-')}-{width}.{extension}"
                if extension == "webp":
                    resized.save(file, "WEBP", quality=84, method=6)
                else:
                    resized.save(file, "JPEG", quality=85, optimize=True, progressive=True)
                variants[file.name] = {"width": width, "height": height,
                                       "sha256": hashlib.sha256(file.read_bytes()).hexdigest()}
    (OUTPUT / "publication.json").write_text(json.dumps({
        "recipe_version": 3, "source_size": list(SOURCE_SIZE),
        "publication_review": REVIEW,
        "source_sha256": SOURCES, "variants": variants,
    }, indent=2) + "\n", encoding="utf-8")
    print(f"Prepared {len(variants)} metadata-free, reviewed derivatives in {OUTPUT}")


if __name__ == "__main__":
    main()
