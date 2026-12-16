"""Write the QR code for the Google Play page as a static SVG (one-time generation).

Usage:
    python -m pip install --target <scratch dir> segno==1.6.6
    PYTHONPATH=<scratch dir> python website/tool/make_qr.py

The build stays standard-library only: it copies the committed `src/qr-play.svg` and never
generates the code. Run this again only if `PLAY_URL` in build.py changes, then scan the result
with a phone (or any QR decoder) before committing it. test_site.py checks that the SVG is
inert and that build.py still has the URL the code was made for (`QR_URL` below).
"""

from __future__ import annotations

import sys
from pathlib import Path

import segno

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from build import PLAY_URL  # noqa: E402

QR_URL = "https://play.google.com/store/apps/details?id=uz.mushukistan.app"


def main() -> None:
    assert PLAY_URL == QR_URL, "PLAY_URL changed: update QR_URL, regenerate and rescan the code"
    # Error correction M; a 2-module quiet zone inside the SVG plus the white plate around it
    # on the page. Ink modules on white, as the page's own ink.
    code = segno.make(PLAY_URL, error="m", micro=False)
    target = ROOT / "src/qr-play.svg"
    code.save(target, kind="svg", scale=1, border=2, dark="#221A14", light="#ffffff",
              xmldecl=False, svgclass=None, lineclass=None, omitsize=True, nl=False)
    print(f"Wrote {target} (version {code.version}, error {code.error})")


if __name__ == "__main__":
    main()
