"""Fail a CI run whose pytest report contains skipped tests or no tests at all.

The database tests skip themselves when RUN_DB_INTEGRATION_TESTS is not 1, so a plain `pytest`
can pass with half the suite unrun. CI runs pytest with `--junitxml` and then this script:

    python scripts/check_pytest_skips.py pytest-report.xml

Exit status 0 when at least one test ran and none was skipped; 1 otherwise, with every skipped
test and its reason printed. A test that is expected to skip in CI (for example the live R2 smoke
test) must be deselected with `-m`, not left to skip. JUnit counts xfail as skipped, so an xfail
also fails the check.
"""

from __future__ import annotations

import argparse
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def _suites(root: ET.Element) -> list[ET.Element]:
    if root.tag == "testsuite":
        return [root]
    return list(root.iter("testsuite"))


def check_report(path: Path) -> list[str]:
    """Return the problems found in a pytest JUnit XML report (empty when it passes)."""
    if not path.is_file():
        return [f"{path}: report not found; did pytest run with --junitxml={path}?"]
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as exc:
        return [f"{path}: not valid XML ({exc})"]

    suites = _suites(root)
    total = sum(int(suite.get("tests", "0")) for suite in suites)
    problems: list[str] = []
    if total == 0:
        problems.append(f"{path}: no tests ran")

    for suite in suites:
        for case in suite.iter("testcase"):
            skipped = case.find("skipped")
            if skipped is None:
                continue
            name = "::".join(part for part in (case.get("classname"), case.get("name")) if part)
            reason = skipped.get("message") or skipped.get("type") or "no reason given"
            problems.append(f"skipped: {name} ({reason})")
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("report", type=Path, help="pytest --junitxml report")
    args = parser.parse_args(argv)

    problems = check_report(args.report)
    if problems:
        for problem in problems:
            print(problem)
        print(
            f"FAIL: {len(problems)} problem(s). CI must run every test: start the database "
            "service, set RUN_DB_INTEGRATION_TESTS=1, or deselect a test that cannot run in CI "
            "with -m."
        )
        return 1
    print(f"OK: {args.report} has no skipped tests.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
