"""The one-off user_registered backfill: correct methods, no duplicates, safe by default."""

from __future__ import annotations

from datetime import UTC, datetime
from uuid import uuid4

import pytest

from scripts import backfill_user_registrations as backfill
from scripts.backfill_user_registrations import Account, event_uuid, send_backfill


class Recorder:
    def __init__(self) -> None:
        self.calls: list[tuple[str, dict]] = []

    def __getattr__(self, name: str):
        def record(*args, **kwargs):
            self.calls.append((name, kwargs | {"args": args}))

        return record

    def events(self) -> list[dict]:
        return [kwargs for name, kwargs in self.calls if name == "capture"]


def _account(*, password: bool, google: bool, moderator: bool = False) -> Account:
    return Account(
        id=uuid4(),
        created_at=datetime(2026, 11, 21, 9, 30, tzinfo=UTC),
        preferred_language="uz",
        is_moderator=moderator,
        has_password=password,
        has_google=google,
    )


def test_each_account_gets_one_event_with_its_method_and_creation_time() -> None:
    google = _account(password=False, google=True)
    password = _account(password=True, google=False)
    linked = _account(password=True, google=True)
    deleted = _account(password=False, google=False)
    recorder = Recorder()

    counts = send_backfill(recorder, [google, password, linked, deleted], frozenset())

    assert counts == {"google": 1, "password": 2, "unknown": 1}
    by_id = {event["distinct_id"]: event for event in recorder.events()}
    assert by_id[str(google.id)]["properties"] == {
        "method": "google",
        "language": "uz",
        "platform": "unknown",
        "environment": "production",
        "backfilled": True,
    }
    assert by_id[str(linked.id)]["properties"]["method"] == "password"
    assert by_id[str(deleted.id)]["properties"]["method"] == "unknown"
    assert by_id[str(google.id)]["timestamp"] == google.created_at
    assert all(event["args"] == ("user_registered",) for event in recorder.events())


def test_event_ids_are_stable_so_a_rerun_is_deduplicated() -> None:
    account = _account(password=False, google=True)
    first, second = Recorder(), Recorder()
    send_backfill(first, [account], frozenset())
    send_backfill(second, [account], frozenset())
    assert first.events()[0]["uuid"] == second.events()[0]["uuid"] == event_uuid(account.id)
    assert event_uuid(account.id) != event_uuid(uuid4())


def test_already_registered_accounts_get_person_properties_but_no_second_event() -> None:
    old = _account(password=True, google=False)
    recorder = Recorder()

    counts = send_backfill(recorder, [old], frozenset(), skip_event_ids=frozenset({str(old.id)}))

    assert counts == {}
    assert recorder.events() == []
    names = [name for name, _ in recorder.calls]
    assert names == ["set_once", "set"]


def test_moderators_and_allowlisted_accounts_are_marked_internal() -> None:
    moderator = _account(password=True, google=False, moderator=True)
    tester = _account(password=True, google=False)
    person = _account(password=False, google=True)
    recorder = Recorder()

    send_backfill(recorder, [moderator, tester, person], frozenset({str(tester.id)}))

    flags = {
        kwargs["distinct_id"]: kwargs["properties"]["$internal_or_test_user"]
        for name, kwargs in recorder.calls
        if name == "set"
    }
    assert flags == {str(moderator.id): True, str(tester.id): True, str(person.id): False}


def test_no_personal_fields_are_read_or_sent() -> None:
    sql = str(backfill._ACCOUNTS_SQL).lower()
    for column in ("email", "name,", "phone", "telegram", "bio", "password_hash,"):
        assert column not in sql, column


@pytest.fixture()
def accounts(monkeypatch: pytest.MonkeyPatch):
    found = [_account(password=False, google=True), _account(password=True, google=False)]
    monkeypatch.setattr(backfill, "load_accounts", lambda url, before: found)
    sent: list[Recorder] = []

    def client():
        recorder = Recorder()
        sent.append(recorder)
        return recorder

    monkeypatch.setattr(backfill, "_posthog_client", client)
    return found, sent


def test_dry_run_is_the_default_and_sends_nothing(accounts, capsys) -> None:
    _, sent = accounts
    code = backfill.main(["--database-url", "postgresql://x", "--before", "2026-12-01T10:00Z"])
    assert code == 0
    assert sent == []
    assert "nothing sent" in capsys.readouterr().err


def test_send_refuses_a_wrong_confirmation_count(accounts) -> None:
    _, sent = accounts
    code = backfill.main(
        [
            "--database-url",
            "postgresql://x",
            "--before",
            "2026-12-01T10:00Z",
            "--send",
            "--confirm-count",
            "3",
        ]
    )
    assert code == 2
    assert sent == []


def test_send_with_the_right_count_sends_and_flushes(accounts) -> None:
    found, sent = accounts
    code = backfill.main(
        [
            "--database-url",
            "postgresql://x",
            "--before",
            "2026-12-01T10:00Z",
            "--send",
            "--confirm-count",
            str(len(found)),
        ]
    )
    assert code == 0
    (recorder,) = sent
    assert len(recorder.events()) == 2
    assert [name for name, _ in recorder.calls][-2:] == ["flush", "shutdown"]


def test_cut_over_without_a_time_zone_is_rejected() -> None:
    with pytest.raises(SystemExit):
        backfill.main(["--database-url", "postgresql://x", "--before", "2026-12-01T10:00"])
