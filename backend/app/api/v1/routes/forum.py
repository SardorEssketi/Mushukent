"""Forum topics (ADR-0026). Replies use the comment routes in ``comments.py``."""

from __future__ import annotations

from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, Query, Request, UploadFile, status
from pydantic import ValidationError

from app.api.v1.publications import publish
from app.api.v1.uploads import read_image_uploads
from app.core.dependencies import (
    get_current_active_user,
    get_forum_service,
    get_optional_current_user,
)
from app.core.security import api_error
from app.features.auth.application.schemas import ApiSuccess
from app.features.auth.domain.models import AuthUser
from app.features.forum.schemas import (
    FORUM_MAX_PHOTOS,
    ForumMetaResponse,
    ForumTopicCreateRequest,
    ForumTopicListItem,
    ForumTopicResponse,
    ForumTopicUpdateRequest,
)
from app.features.forum.service import ForumService
from app.features.notifications.removal_reasons import RemovalReason
from app.features.posts.application.schemas import GenericListResponse
from app.infrastructure.db.enums import ForumCategory

router = APIRouter(prefix="/forum")


@router.get("/meta", response_model=ApiSuccess[ForumMetaResponse])
def forum_meta(
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumMetaResponse]:
    return ApiSuccess(data=forum_service.meta())


@router.get("/topics", response_model=ApiSuccess[GenericListResponse[ForumTopicListItem]])
def list_topics(
    category: ForumCategory | None = Query(default=None),
    mine: bool = Query(default=False),
    unanswered: bool = Query(default=False),
    limit: int = Query(default=20, ge=1, le=50),
    cursor: str | None = Query(default=None),
    current_user: AuthUser | None = Depends(get_optional_current_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[GenericListResponse[ForumTopicListItem]]:
    return ApiSuccess(
        data=forum_service.list_topics(
            viewer=current_user,
            category=category,
            limit=limit,
            cursor=cursor,
            mine=mine,
            unanswered=unanswered,
        )
    )


@router.post(
    "/topics",
    response_model=ApiSuccess[ForumTopicResponse],
    status_code=status.HTTP_201_CREATED,
)
async def create_topic(
    request: Request,
    category: str = Form(...),
    title: str = Form(...),
    body: str = Form(...),
    photos: list[UploadFile] | None = File(default=None),
    current_user: AuthUser = Depends(get_current_active_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumTopicResponse]:
    try:
        payload = ForumTopicCreateRequest.model_validate(
            {"category": category, "title": title, "body": body}
        )
    except ValidationError as exc:
        raise api_error(
            422,
            "VALIDATION_ERROR",
            "Validation failed.",
            details={"body": exc.errors(include_url=False, include_context=False)},
        ) from exc
    photo_payloads = await read_image_uploads(
        photos or [], purpose="forum_topic_create", max_files=FORUM_MAX_PHOTOS
    )
    created = await publish(
        request,
        current_user,
        payload,
        photo_payloads,
        kind="forum_topic",
        create=forum_service.create_topic,
        read=lambda topic_id: forum_service.get_topic(topic_id, current_user),
    )
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None and not getattr(request.state, "publication_replayed", False):
        posthog_client.capture(
            "forum_topic_created",
            properties={"category": payload.category.value, "photo_count": len(photo_payloads)},
        )
    return ApiSuccess(data=created)


@router.get("/topics/{topic_id}", response_model=ApiSuccess[ForumTopicResponse])
def get_topic(
    topic_id: UUID,
    current_user: AuthUser | None = Depends(get_optional_current_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumTopicResponse]:
    return ApiSuccess(data=forum_service.get_topic(topic_id, current_user))


@router.patch("/topics/{topic_id}", response_model=ApiSuccess[ForumTopicResponse])
def update_topic(
    topic_id: UUID,
    payload: ForumTopicUpdateRequest,
    current_user: AuthUser = Depends(get_current_active_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumTopicResponse]:
    return ApiSuccess(data=forum_service.update_topic(topic_id, current_user, payload))


@router.delete("/topics/{topic_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_topic(
    topic_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    forum_service: ForumService = Depends(get_forum_service),
    removal_reason: RemovalReason | None = Query(default=None),
):
    forum_service.delete_topic(topic_id, current_user, removal_reason=removal_reason)
    return None


@router.post("/topics/{topic_id}/pin", response_model=ApiSuccess[ForumTopicResponse])
def pin_topic(
    topic_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumTopicResponse]:
    return ApiSuccess(data=forum_service.set_pinned(topic_id, current_user, pinned=True))


@router.delete("/topics/{topic_id}/pin", response_model=ApiSuccess[ForumTopicResponse])
def unpin_topic(
    topic_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    forum_service: ForumService = Depends(get_forum_service),
) -> ApiSuccess[ForumTopicResponse]:
    return ApiSuccess(data=forum_service.set_pinned(topic_id, current_user, pinned=False))
