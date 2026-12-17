from uuid import UUID

from fastapi import APIRouter, Depends, Request, status

from app.core.dependencies import get_current_active_user, get_likes_service
from app.features.auth.application.schemas import ApiSuccess
from app.features.auth.domain.models import AuthUser
from app.features.likes.application.schemas import LikeResponse
from app.features.likes.application.service import LikesService

router = APIRouter()


def _posthog(request: Request):
    return getattr(request.app.state, "posthog_client", None)


@router.post(
    "/posts/{post_id}/likes",
    response_model=ApiSuccess[LikeResponse],
    status_code=status.HTTP_200_OK,
)
def like_post(
    request: Request,
    post_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
) -> ApiSuccess[LikeResponse]:
    like = likes_service.like_post(post_id, current_user)
    posthog_client = _posthog(request)
    if posthog_client is not None:
        posthog_client.capture("post_liked", properties={"like_target": "post"})
    return ApiSuccess(data=like)


@router.delete(
    "/posts/{post_id}/likes",
    status_code=status.HTTP_204_NO_CONTENT,
)
def unlike_post(
    post_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
):
    likes_service.unlike_post(post_id, current_user)
    return None


def _like_publication(
    request: Request, target: str, target_id: UUID, user: AuthUser, service: LikesService
) -> ApiSuccess[LikeResponse]:
    like, _ = service.like_target(target, target_id, user)
    posthog_client = _posthog(request)
    if posthog_client is not None:
        posthog_client.capture("post_liked", properties={"like_target": target})
    return ApiSuccess(data=like)


@router.post(
    "/lost-pets/{lost_pet_id}/likes",
    response_model=ApiSuccess[LikeResponse],
    status_code=status.HTTP_200_OK,
)
def like_lost_pet(
    request: Request,
    lost_pet_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
) -> ApiSuccess[LikeResponse]:
    return _like_publication(request, "lost_pet", lost_pet_id, current_user, likes_service)


@router.delete("/lost-pets/{lost_pet_id}/likes", status_code=status.HTTP_204_NO_CONTENT)
def unlike_lost_pet(
    lost_pet_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
):
    likes_service.unlike_target("lost_pet", lost_pet_id, current_user)
    return None


@router.post(
    "/adoption-posts/{adoption_post_id}/likes",
    response_model=ApiSuccess[LikeResponse],
    status_code=status.HTTP_200_OK,
)
def like_adoption_post(
    request: Request,
    adoption_post_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
) -> ApiSuccess[LikeResponse]:
    return _like_publication(
        request, "adoption_post", adoption_post_id, current_user, likes_service
    )


@router.delete("/adoption-posts/{adoption_post_id}/likes", status_code=status.HTTP_204_NO_CONTENT)
def unlike_adoption_post(
    adoption_post_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
):
    likes_service.unlike_target("adoption_post", adoption_post_id, current_user)
    return None


@router.post(
    "/forum/topics/{topic_id}/likes",
    response_model=ApiSuccess[LikeResponse],
    status_code=status.HTTP_200_OK,
)
def like_forum_topic(
    request: Request,
    topic_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
) -> ApiSuccess[LikeResponse]:
    return _like_publication(request, "forum_topic", topic_id, current_user, likes_service)


@router.delete("/forum/topics/{topic_id}/likes", status_code=status.HTTP_204_NO_CONTENT)
def unlike_forum_topic(
    topic_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
):
    likes_service.unlike_target("forum_topic", topic_id, current_user)
    return None


@router.post(
    "/comments/{comment_id}/likes",
    response_model=ApiSuccess[LikeResponse],
    status_code=status.HTTP_200_OK,
)
def like_comment(
    request: Request,
    comment_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
) -> ApiSuccess[LikeResponse]:
    """Comments of every publication, Forum replies included."""
    like, comment_target = likes_service.like_target("comment", comment_id, current_user)
    posthog_client = _posthog(request)
    if posthog_client is not None:
        posthog_client.capture("comment_liked", properties={"comment_target": comment_target})
    return ApiSuccess(data=like)


@router.delete("/comments/{comment_id}/likes", status_code=status.HTTP_204_NO_CONTENT)
def unlike_comment(
    comment_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    likes_service: LikesService = Depends(get_likes_service),
):
    likes_service.unlike_target("comment", comment_id, current_user)
    return None
