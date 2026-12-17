"""``is_liked_by_me`` for lost-pet posts, adoption posts, Forum topics and comments.

Each target has its own like table (``lost_pet_likes``, ``adoption_post_likes``,
``forum_topic_likes``, ``comment_likes``; ``likes`` for cat posts). ``like_count`` is the stored,
global counter on the target row (it includes likes of users the viewer blocked, like
``posts.like_count``, docs/BLOCKING.md); only ``is_liked_by_me`` depends on the viewer. It is
false for anonymous viewers.
"""

from __future__ import annotations

from collections.abc import Iterable
from uuid import UUID

from sqlalchemy import exists, literal, select
from sqlalchemy.orm import InstrumentedAttribute, Session


def liked_by_viewer(
    like_target_column: InstrumentedAttribute,
    like_user_column: InstrumentedAttribute,
    target_id_column,
    viewer_user_id: UUID | None,
):
    """Correlated ``EXISTS``: the viewer liked the outer query's row (false when anonymous)."""
    if viewer_user_id is None:
        return literal(False)
    return exists().where(
        like_target_column == target_id_column, like_user_column == viewer_user_id
    )


def liked_ids(
    session: Session,
    like_target_column: InstrumentedAttribute,
    like_user_column: InstrumentedAttribute,
    target_ids: Iterable[UUID],
    viewer_user_id: UUID | None,
) -> set[UUID]:
    """The ids among ``target_ids`` the viewer liked, in one query (a page of results)."""
    ids = list(dict.fromkeys(target_ids))
    if viewer_user_id is None or not ids:
        return set()
    return set(
        session.scalars(
            select(like_target_column).where(
                like_target_column.in_(ids), like_user_column == viewer_user_id
            )
        )
    )
