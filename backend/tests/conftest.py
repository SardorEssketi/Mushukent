from __future__ import annotations

import os
from collections.abc import Iterator
from uuid import uuid4

import pytest
from db_safety import (
    UnsafeTestDatabaseError,
    allowed_extra_hosts,
    assert_safe_test_database,
)
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import Session, sessionmaker

from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager

os.environ["APP_ENV"] = "test"
os.environ["APP_DEBUG"] = "false"
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")


def _integration_enabled() -> bool:
    return os.getenv("RUN_DB_INTEGRATION_TESTS") == "1"


def _database_url() -> str | None:
    return os.getenv("TEST_DATABASE_URL") or os.getenv("DATABASE_URL")


@pytest.fixture(scope="session")
def integration_database_url() -> str:
    if not _integration_enabled():
        pytest.skip("Set RUN_DB_INTEGRATION_TESTS=1 to enable live database tests.")

    database_url = _database_url()
    if not database_url:
        # The live tests were asked for: a missing URL is a broken setup, not a reason to skip.
        pytest.fail(
            "RUN_DB_INTEGRATION_TESTS=1 but neither TEST_DATABASE_URL nor DATABASE_URL is set.",
            pytrace=False,
        )

    # The fixtures below truncate every table: refuse anything that is not clearly a local test DB.
    try:
        assert_safe_test_database(database_url, extra_hosts=allowed_extra_hosts())
    except UnsafeTestDatabaseError as exc:
        pytest.fail(str(exc), pytrace=False)

    return database_url


@pytest.fixture(scope="session")
def integration_engine(integration_database_url: str) -> Iterator[Engine]:
    engine = create_engine(integration_database_url, pool_pre_ping=True)

    try:
        with engine.begin() as connection:
            connection.execute(text("CREATE EXTENSION IF NOT EXISTS postgis"))
            connection.execute(text("CREATE EXTENSION IF NOT EXISTS pgcrypto"))

            available_extensions = {
                row[0] for row in connection.execute(text("SELECT extname FROM pg_extension"))
            }
            missing_extensions = {"postgis", "pgcrypto"} - available_extensions
            if missing_extensions:
                pytest.fail(
                    "Required database extensions are missing: "
                    + ", ".join(sorted(missing_extensions)),
                    pytrace=False,
                )

            schema.Base.metadata.create_all(connection)
    except Exception as exc:  # pragma: no cover - exercised only in a live DB environment
        # Fail, never skip: a skip here would let a run pass with every database test unrun.
        engine.dispose()
        pytest.fail(f"Live database setup failed: {exc}", pytrace=False)

    try:
        yield engine
    finally:
        if os.getenv("DROP_DB_AFTER_TESTS") == "1":
            with engine.begin() as connection:
                schema.Base.metadata.drop_all(connection)
        engine.dispose()


@pytest.fixture(autouse=True)
def clean_integration_database(request: pytest.FixtureRequest) -> Iterator[None]:
    if not _integration_enabled():
        yield
        return

    integration_engine = request.getfixturevalue("integration_engine")
    table_names = [
        table.name
        for table in schema.Base.metadata.sorted_tables
        if table.name != "alembic_version"
    ]

    if table_names:
        quoted_tables = ", ".join(f'"{table_name}"' for table_name in table_names)
        with integration_engine.begin() as connection:
            connection.execute(text(f"TRUNCATE TABLE {quoted_tables} RESTART IDENTITY CASCADE"))

    yield

    if table_names:
        with integration_engine.begin() as connection:
            connection.execute(text(f"TRUNCATE TABLE {quoted_tables} RESTART IDENTITY CASCADE"))


@pytest.fixture()
def db_session_manager(integration_database_url: str) -> Iterator[DatabaseSessionManager]:
    manager = DatabaseSessionManager(integration_database_url)
    try:
        yield manager
    finally:
        manager.dispose()


@pytest.fixture()
def integration_session(integration_engine: Engine) -> Iterator[Session]:
    session_factory = sessionmaker(
        bind=integration_engine,
        class_=Session,
        expire_on_commit=False,
        autoflush=False,
        autocommit=False,
    )
    session = session_factory()
    try:
        yield session
    finally:
        session.rollback()
        session.close()


def unique_email(prefix: str) -> str:
    return f"{prefix}-{uuid4().hex}@example.com"
