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
    "ru/map": "88e850c0e52a1e375830f1398863118f7fba8fccce18d569c91b45153376fb27",
    "ru/feed": "9bb0abec269c29b6b56d1cdeabf1e222c3bfe08a82b591b3f0ba3e6e709cdcca",
    "ru/leaderboard": "9299eea033c69936413028a670392ed0073787d5fe150de5d7591ba881f8d12b",
    "ru/profile": "1d6ebef89981c02e68e49319046543a91033eaead2043f1772c8e2f5e412d4ce",
    "en/map": "efbcd406a504eb23eb83a819b84c6ebe733c8e711be370ea5570bb808629c650",
    "en/feed": "06fa48b412cf7ef8344ba2eb105c6134a11d1191155e6e1966d578f7330357f9",
    "en/leaderboard": "0b99b9d2725028590218b81c8462036f14788e7a5db0075d57e3c8b74061a03b",
    "en/profile": "7f9b06c0229f2589887eacd4a089ac87e77103954ea48c14310893a76680f16d",
    "uz/map": "c8268432d59fe0e6fad7496375b7df817e8f9a49123efad5cea5e85c1552ebbe",
    "uz/feed": "ae8cacae7ceaefc1db9f9ab4f2f7c849cedddf966422e3fa407c1725fc3ee414",
    "uz/leaderboard": "6d4bdf528e803858bcd31366dbdd75fa57dd4bcfd83d8e10a286f4415a0abb7b",
    "uz/profile": "5cf17959026b52031a7575e41eecab1f3fb51e34d421238919dd7f5d5fb6b54b",
}
REVIEW = ("Captures of the design B web build on a local stack, 2026-12-14, with the interface "
          "and the demo posts in the page's language. Demo accounts and free-licence stock cat "
          "photographs only "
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
