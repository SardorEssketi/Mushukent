"""Backfill one ``user_registered`` PostHog event per account created before the cut-over.

Until the analytics-funnel release, Google sign-up sent no ``user_registered`` event, so
PostHog cannot tell how many accounts exist or how they signed up. This script reads the
``users`` table and sends, for every account created before ``--before`` (the cut-over: the
moment the fixed backend went live):

* ``user_registered`` at the account's ``created_at``, with ``method`` (password / google /
  unknown), ``language``, ``platform="unknown"`` and ``backfilled=true``;
* the person properties ``signup_method`` (set once) and ``$internal_or_test_user``
  (moderators and ``ANALYTICS_INTERNAL_USER_IDS``).

``method``: ``google`` when the account has a Google identity and no password, ``password``
when it has a password (an account that signed up with a password and linked Google later is
still ``password``), ``unknown`` for deleted (anonymised) accounts, which keep neither.

Privacy: the only identifier sent is the account UUID, which PostHog already uses as the
person id. No email, name or other profile field is read.

Accounts that already have a real ``user_registered`` (password sign-ups since analytics went
live) must not get a second one: export their ids from PostHog and pass them with
``--skip-ids-file`` (one UUID per line). They get only the person properties. Their original
events carry no ``method``; only the password route sent them, so "method not set" before the
cut-over means password.

Idempotent: each event's uuid is derived from the account id (uuid5), so PostHog
deduplicates a repeated run.

Dry run by default: prints the counts per method and sends nothing. ``--send`` also requires
``--confirm-count`` to equal the number of accounts found, so a wrong database or cut-over is
caught before anything leaves the server. Run only at the owner's gate, inside the backend
container (DATABASE_URL, POSTHOG_PROJECT_TOKEN and POSTHOG_HOST come from its environment):

    python scripts/backfill_user_registrations.py --before 2026-12-01T10:00:00Z
    python scripts/backfill_user_registrations.py --before ... --send --confirm-count N
"""

from __future__ import annotations

import argparse
import os
import sys
from collections import Counter
from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any
from uuid import UUID, uuid5

from sqlalchemy import create_engine, text

# Fixed namespace: the same account always yields the same event uuid.
EVENT_NAMESPACE = UUID("6f1d3c52-8a0e-4b7e-9a51-2f4c8d9e0b17")

_ACCOUNTS_SQL = text(
    """
    SELECT id, created_at, preferred_language, is_moderator,
           password_hash IS NOT NULL AS has_password,
           google_subject IS NOT NULL AS has_google
    FROM users
    WHERE created_at < :before
    ORDER BY created_at
    """
)


@dataclass(frozen=True, slots=True)
class Account:
    id: UUID
    created_at: datetime
    preferred_language: str | None
    is_moderator: bool
    has_password: bool
    has_google: bool


def signup_method(account: Account) -> str:
    if account.has_password:
        return "password"
    if account.has_google:
        return "google"
    return "unknown"


def event_uuid(account_id: UUID) -> str:
    return str(uuid5(EVENT_NAMESPACE, f"user_registered:{account_id}"))


def parse_internal_ids(value: str) -> frozenset[str]:
    """Normalised UUIDs from a comma-separated list; malformed entries are ignored."""
    ids: set[str] = set()
    for item in value.split(","):
        try:
            ids.add(str(UUID(item.strip())))
        except ValueError:
            continue
    return frozenset(ids)


def send_backfill(
    client: Any,
    accounts: Iterable[Account],
    internal_ids: frozenset[str],
    *,
    skip_event_ids: frozenset[str] = frozenset(),
    environment: str = "production",
) -> Counter[str]:
    """Send the events and person properties; returns the number of events per method."""
    counts: Counter[str] = Counter()
    for account in accounts:
        distinct_id = str(account.id)
        method = signup_method(account)
        client.set_once(distinct_id=distinct_id, properties={"signup_method": method})
        client.set(
            distinct_id=distinct_id,
            properties={
                "$internal_or_test_user": account.is_moderator or distinct_id in internal_ids
            },
        )
        if distinct_id in skip_event_ids:
            continue
        counts[method] += 1
        client.capture(
            "user_registered",
            distinct_id=distinct_id,
            properties={
                "method": method,
                "language": account.preferred_language,
                "platform": "unknown",
                "environment": environment,
                "backfilled": True,
            },
            timestamp=account.created_at,
            uuid=event_uuid(account.id),
        )
    return counts


def load_accounts(database_url: str, before: datetime) -> list[Account]:
    engine = create_engine(database_url)
    try:
        with engine.connect() as connection:
            rows = connection.execute(_ACCOUNTS_SQL, {"before": before}).mappings().all()
    finally:
        engine.dispose()
    return [Account(**row) for row in rows]


def _parse_before(value: str) -> datetime:
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise argparse.ArgumentTypeError("--before needs a time zone, e.g. 2026-12-01T10:00:00Z")
    return parsed.astimezone(UTC)


def _parse_args(argv: Sequence[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n", 1)[0])
    parser.add_argument("--database-url", default=os.getenv("DATABASE_URL"))
    parser.add_argument(
        "--before",
        type=_parse_before,
        required=True,
        help="Cut-over time (ISO 8601 with zone): only accounts created before it.",
    )
    parser.add_argument(
        "--skip-ids-file",
        help="Account ids (one per line) that already have user_registered: no second event.",
    )
    parser.add_argument("--send", action="store_true", help="Send to PostHog (default: dry run).")
    parser.add_argument(
        "--confirm-count", type=int, help="Required with --send: the number of accounts found."
    )
    return parser.parse_args(argv)


def _posthog_client() -> Any:
    from posthog import Posthog

    token, host = os.getenv("POSTHOG_PROJECT_TOKEN"), os.getenv("POSTHOG_HOST")
    if not (token and host):
        raise SystemExit("POSTHOG_PROJECT_TOKEN and POSTHOG_HOST are required with --send.")
    return Posthog(
        project_api_key=token, host=host, enable_exception_autocapture=False, disable_geoip=True
    )


def main(argv: Sequence[str] | None = None) -> int:
    args = _parse_args(argv)
    if not args.database_url:
        print("DATABASE_URL or --database-url is required.", file=sys.stderr)
        return 2
    skip_ids = frozenset()
    if args.skip_ids_file:
        with open(args.skip_ids_file, encoding="utf-8") as handle:
            skip_ids = parse_internal_ids(",".join(handle.read().split()))
    accounts = load_accounts(args.database_url, args.before)
    methods = Counter(
        signup_method(account) for account in accounts if str(account.id) not in skip_ids
    )
    summary = ", ".join(f"{method}={count}" for method, count in sorted(methods.items()))
    skipped = sum(1 for account in accounts if str(account.id) in skip_ids)
    if not args.send:
        print(
            f"dry run: {len(accounts)} account(s) created before {args.before.isoformat()}; "
            f"events to send: {summary or 'none'}; {skipped} already registered "
            "(person properties only); nothing sent.",
            file=sys.stderr,
        )
        return 0
    if args.confirm_count != len(accounts):
        print(
            f"Refusing to send: --confirm-count must equal {len(accounts)}.",
            file=sys.stderr,
        )
        return 2
    client = _posthog_client()
    try:
        sent = send_backfill(
            client,
            accounts,
            parse_internal_ids(os.getenv("ANALYTICS_INTERNAL_USER_IDS", "")),
            skip_event_ids=skip_ids,
            environment=os.getenv("APP_ENV", "production"),
        )
        client.flush()
    finally:
        client.shutdown()
    print(f"sent: {sum(sent.values())} user_registered event(s) ({summary}).", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
