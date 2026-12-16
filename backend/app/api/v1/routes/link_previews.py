"""Link previews for messenger crawlers (docs/LINK_PREVIEWS.md).

nginx sends known preview crawlers that open /posts/{id}, /lost-pets/{id}, /adoption-posts/{id}
or /forum/topics/{id} here. Each route reads the publication through the same service call an
anonymous visitor's detail request uses, so every visibility rule (deleted, not public, removed
cat, suspended author, ...) applies unchanged. The Authorization header is ignored on purpose:
the answer is the same for everyone and may be cached for five minutes.
"""

from __future__ import annotations

from collections.abc import Callable
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse

from app.core.dependencies import (
    get_adoption_posts_service,
    get_forum_service,
    get_lost_pets_service,
    get_posts_service,
)
from app.features.adoption_posts.application.service import AdoptionPostsService
from app.features.forum.service import ForumService
from app.features.link_previews.previews import (
    LinkPreview,
    adoption_preview,
    forum_topic_preview,
    generic_preview,
    lost_pet_preview,
    post_preview,
    render,
)
from app.features.lost_pets.application.service import LostPetsService
from app.features.posts.application.service import PostsService

router = APIRouter(prefix="/link-preview")

CACHE_CONTROL = "public, max-age=300"
# Answers that mean "an anonymous visitor cannot see this": all get the same generic card.
_HIDDEN_STATUSES = frozenset({403, 404})


def _base_url(request: Request) -> str:
    configured = request.app.state.container.settings.public_app_base_url
    return (configured or str(request.base_url)).rstrip("/")


def _answer(
    request: Request, raw_id: str, build: Callable[[str, UUID], LinkPreview]
) -> HTMLResponse:
    base_url = _base_url(request)
    preview = generic_preview(base_url)
    try:
        publication_id = UUID(raw_id)
    except ValueError:
        publication_id = None
    if publication_id is not None:
        try:
            preview = build(base_url, publication_id)
        except HTTPException as exc:
            if exc.status_code not in _HIDDEN_STATUSES:
                raise
    return HTMLResponse(
        render(preview),
        headers={"Cache-Control": CACHE_CONTROL, "X-Robots-Tag": "noindex"},
    )


@router.get("/posts/{post_id}", response_class=HTMLResponse)
def post_link_preview(
    post_id: str,
    request: Request,
    posts_service: PostsService = Depends(get_posts_service),
) -> HTMLResponse:
    return _answer(
        request,
        post_id,
        lambda base, uid: post_preview(base, posts_service.get_post(uid, current_user=None)),
    )


@router.get("/lost-pets/{lost_pet_id}", response_class=HTMLResponse)
def lost_pet_link_preview(
    lost_pet_id: str,
    request: Request,
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> HTMLResponse:
    return _answer(
        request,
        lost_pet_id,
        lambda base, uid: lost_pet_preview(base, lost_pets_service.get_lost_pet(uid, None)),
    )


@router.get("/adoption-posts/{adoption_post_id}", response_class=HTMLResponse)
def adoption_post_link_preview(
    adoption_post_id: str,
    request: Request,
    adoption_posts_service: AdoptionPostsService = Depends(get_adoption_posts_service),
) -> HTMLResponse:
    return _answer(
        request,
        adoption_post_id,
        lambda base, uid: adoption_preview(
            base, adoption_posts_service.get_adoption_post(uid, None)
        ),
    )


@router.get("/forum-topics/{topic_id}", response_class=HTMLResponse)
def forum_topic_link_preview(
    topic_id: str,
    request: Request,
    forum_service: ForumService = Depends(get_forum_service),
) -> HTMLResponse:
    return _answer(
        request,
        topic_id,
        lambda base, uid: forum_topic_preview(base, forum_service.get_topic(uid, None)),
    )
