"""Source files carry no invisible control characters.

A bulk replacement once wrote U+0001 instead of the letter before an Uzbek ʼ, so an email and a
push notification read "ʼtiborsiz" and "ʼlon". Such a character is invisible in most editors.
"""

from __future__ import annotations

import re
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / "app"
CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def test_app_sources_have_no_control_characters() -> None:
    found = []
    for path in sorted(APP.rglob("*.py")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if CONTROL.search(line):
                found.append(f"{path.relative_to(APP.parent)}:{number}")
    assert found == []
