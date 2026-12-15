# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Removal reasons and the suspended explanation (QA P9, PLAN_BATCH3B 0.2, migration 0041).

A moderator's category reaches the owner's inbox with the removed item's name, by direct
deletion and through a report. Released moderator apps send no category and keep working. A
suspended account gets ``details.reason = "suspended"`` with ACCOUNT_DISABLED. Runs against the
disposable integration database.
"""

from __future__ import annotations

import sys
from datetime import UTC, datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    client,
    make_lost_pet,
    make_post,
    make_user,
    runtime,
)
from test_moderator_publication_deletion import SPECIAL, handle, report, row  # noqa: E402

from app.infrastructure.db.models import schema  # noqa: E402


def inbox(client, person) -> list[dict]:
    response = client.get(f"{API}/notifications", headers=person.h)
    assert response.status_code == 200, response.text
    return response.json()["data"]["items"]


def test_direct_removal_carries_the_reason_and_the_item_name(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner = make_user(runtime, "Owner")
    for (path, model, factory, _), reason in zip(
        SPECIAL.values(), ("spam", "harassment"), strict=True
    ):
        target = factory(runtime, owner)
        response = client.delete(
            f"{API}{path}/{target}", params={"removal_reason": reason}, headers=moderator.h
        )
        assert response.status_code == 204, response.text
        item = next(i for i in inbox(client, owner) if i["target_id"] == str(target))
        assert item["kind"] == "publication_removed"
        assert item["removal_reason"] == reason
        assert item["target_title"] == row(runtime, model, target).pet_name


def test_removal_without_a_reason_still_works(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner = make_user(runtime, "Owner")
    post = make_post(runtime, owner)
    assert client.delete(f"{API}/posts/{post}", headers=moderator.h).status_code == 204
    item = inbox(client, owner)[0]
    assert item["removal_reason"] is None
    assert item["target_title"] == "Cat"  # a cat post is named after its cat


def test_unknown_reason_is_rejected_and_nothing_is_removed(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner = make_user(runtime, "Owner")
    lost_pet = make_lost_pet(runtime, owner)
    response = client.delete(
        f"{API}/lost-pets/{lost_pet}", params={"removal_reason": "rude"}, headers=moderator.h
    )
    assert response.status_code == 422
    assert row(runtime, schema.LostPet, lost_pet).deleted_at is None


def test_owner_deletion_with_a_reason_sends_no_notice(client, runtime):
    owner = make_user(runtime, "Owner")
    lost_pet = make_lost_pet(runtime, owner)
    response = client.delete(
        f"{API}/lost-pets/{lost_pet}", params={"removal_reason": "spam"}, headers=owner.h
    )
    assert response.status_code == 204
    assert inbox(client, owner) == []


def test_report_resolution_stores_the_chosen_reason(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner, reporter = make_user(runtime, "Owner"), make_user(runtime, "Reporter")
    lost_pet = make_lost_pet(runtime, owner)
    report_id = report(client, reporter, "lost_pet", lost_pet)
    response = client.patch(
        f"{API}/moderation/reports/{report_id}",
        json={
            "status": "resolved",
            "action": "soft_delete_post",
            "removal_reason": "inappropriate",
        },
        headers=moderator.h,
    )
    assert response.status_code == 200, response.text
    item = inbox(client, owner)[0]
    assert (item["target_kind"], item["removal_reason"]) == ("lost_pet", "inappropriate")

    # A released moderator app sends no reason: the removal still happens, without one.
    other = make_lost_pet(runtime, owner)
    assert handle(client, moderator, report(client, reporter, "lost_pet", other)).status_code == 200
    item = next(i for i in inbox(client, owner) if i["target_id"] == str(other))
    assert item["removal_reason"] is None


def test_reason_without_a_removal_is_rejected(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner, reporter = make_user(runtime, "Owner"), make_user(runtime, "Reporter")
    report_id = report(client, reporter, "lost_pet", make_lost_pet(runtime, owner))
    for body in (
        {"status": "dismissed", "removal_reason": "spam"},
        {"status": "resolved", "removal_reason": "spam"},
    ):
        response = client.patch(
            f"{API}/moderation/reports/{report_id}", json=body, headers=moderator.h
        )
        assert response.status_code == 422, response.text


def test_suspended_account_is_told_it_is_suspended(client, runtime):
    suspended, deactivated = make_user(runtime, "Suspended"), make_user(runtime, "Gone")
    with runtime.manager.session_scope() as session:
        user = session.get(schema.User, suspended.id)
        user.is_active, user.suspended_at = False, datetime.now(UTC)
        session.get(schema.User, deactivated.id).is_active = False

    response = client.get(f"{API}/users/me", headers=suspended.h)
    assert response.status_code == 403
    error = response.json()["error"]
    assert error["code"] == "ACCOUNT_DISABLED"
    assert error["details"] == {"reason": "suspended"}

    response = client.get(f"{API}/users/me", headers=deactivated.h)
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "ACCOUNT_DISABLED"
    assert "details" not in response.json()["error"]


def test_suspended_sign_in_is_told_it_is_suspended(client, runtime):
    person = make_user(runtime, "Suspended")
    with runtime.manager.session_scope() as session:
        user = session.get(schema.User, person.id)
        user.is_active, user.suspended_at, user.email_verified = False, datetime.now(UTC), True
        email = user.email
    response = client.post(f"{API}/auth/login", json={"email": email, "password": "StrongPass123"})
    assert response.status_code == 403, response.text
    assert response.json()["error"]["details"] == {"reason": "suspended"}


def test_moderation_post_route_carries_the_reason(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner = make_user(runtime, "Owner")
    post = make_post(runtime, owner)
    response = client.delete(
        f"{API}/moderation/posts/{post}",
        params={"removal_reason": "child_safety"},
        headers=moderator.h,
    )
    assert response.status_code == 204, response.text
    assert inbox(client, owner)[0]["removal_reason"] == "child_safety"
