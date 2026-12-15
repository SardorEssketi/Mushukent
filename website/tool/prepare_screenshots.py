"""Resize the reviewed captures of the app (warmth pass) for the homepage.

Usage: python website/tool/prepare_screenshots.py --input .data/warmth-qa/site-captures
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
    "ru/map": "1c560b5fae472a2e47378d7bb62b6802586848dd906151709d9acedf5dd13f1e",
    "ru/feed": "c3ae669275f23248ab587adf6207b6c79b0ba59fa9df62990b338a85308bfc0f",
    "ru/leaderboard": "d51826a57b9ea7a5b6e2fda3818403de1d24c91c2bc90b87c8e2fd4033d9d9e1",
    "ru/profile": "603f4c38cf5d17a432a66896c0feb396680fbfeae45d535340ca4206d50e264a",
    "en/map": "0ed0e2ee5c5421873052123c749180fbf39560a9953dff1a0538bb0bbdf28fb5",
    "en/feed": "dc98faa43c3d058d8b26d39b9e2933745818a8203fb28072dc94f6f76d504783",
    "en/leaderboard": "870b160084055ed5381e65348bdbc9c9444de1b847e536cdc432bfeead021240",
    "en/profile": "0f6ec1917dd2decadf9b9f4836e60536abf442b214510d66faef26d0ff1a1ea9",
    "uz/map": "51a3b582cd27e6cde90f237ba98a1473d237ba0f66d2fbde579604c7a82d15f4",
    "uz/feed": "cc2c55ae3bd10f587ba3f4f09a9e9169bda82beabbb711fd13cc24896648fd3a",
    "uz/leaderboard": "82bd5164f26d5224e740d06e163d40c9a3ac741a8438af0076652463a41968ce",
    "uz/profile": "281ac4ed4c4ce714ee24c4d77b1a71811ca69dba2b30c97cf86649bff1672801",
}
REVIEW = ("Captures of the warmth («Соседи») web build on a local stack, 2026-12-15, with the "
          "interface and the demo posts in the page's language, each language from its own fresh "
          "demo database. Demo accounts and free-licence stock cat photographs only "
          "(see website/SOURCES.md): no real user, user photograph or contact detail is shown, "
          "so nothing is redacted. The map shows the public basemap and demo ear pins.")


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
