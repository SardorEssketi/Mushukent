from __future__ import annotations

import importlib.util
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "check_pytest_skips.py"
spec = importlib.util.spec_from_file_location("check_pytest_skips", SCRIPT)
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)


def _write(tmp_path: Path, body: str) -> Path:
    report = tmp_path / "report.xml"
    report.write_text(body, encoding="utf-8")
    return report


def test_clean_report_passes(tmp_path: Path, capsys) -> None:
    report = _write(
        tmp_path,
        '<testsuites><testsuite name="pytest" tests="2" skipped="0">'
        '<testcase classname="tests.test_a" name="test_one"/>'
        '<testcase classname="tests.test_a" name="test_two"/>'
        "</testsuite></testsuites>",
    )

    assert checker.main([str(report)]) == 0
    assert "OK" in capsys.readouterr().out


def test_skipped_database_test_fails_and_is_named(tmp_path: Path, capsys) -> None:
    report = _write(
        tmp_path,
        '<testsuites><testsuite name="pytest" tests="2" skipped="1">'
        '<testcase classname="tests.test_a" name="test_one"/>'
        '<testcase classname="tests.test_db" name="test_rows">'
        '<skipped type="pytest.skip" message="Set RUN_DB_INTEGRATION_TESTS=1"/>'
        "</testcase></testsuite></testsuites>",
    )

    assert checker.main([str(report)]) == 1
    out = capsys.readouterr().out
    assert "tests.test_db::test_rows (Set RUN_DB_INTEGRATION_TESTS=1)" in out
    assert "FAIL" in out


def test_bare_testsuite_root_is_read(tmp_path: Path) -> None:
    report = _write(
        tmp_path,
        '<testsuite name="pytest" tests="1">'
        '<testcase classname="tests.test_a" name="test_one"><skipped message="x"/></testcase>'
        "</testsuite>",
    )

    assert checker.check_report(report) == ["skipped: tests.test_a::test_one (x)"]


def test_empty_run_fails(tmp_path: Path) -> None:
    report = _write(tmp_path, '<testsuites><testsuite name="pytest" tests="0"/></testsuites>')

    assert checker.check_report(report) == [f"{report}: no tests ran"]


def test_missing_or_broken_report_fails(tmp_path: Path) -> None:
    missing = tmp_path / "missing.xml"
    assert "report not found" in checker.check_report(missing)[0]

    broken = _write(tmp_path, "<testsuites>")
    assert "not valid XML" in checker.check_report(broken)[0]
