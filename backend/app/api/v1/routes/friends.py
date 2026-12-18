"""Friends (docs/FRIENDS.md). A user's friends list is private to that user: no route lists
another user's friends; their friend count is on the public profile."""

from uuid import UUID

from fastapi import APIRouter, Depends, Query, Request, status

from app.core.dependencies import get_current_active_user, get_friends_service
from app.features.auth.application.schemas import ApiSuccess
from app.features.auth.domain.models import AuthUser
from app.features.friends.schemas import (
    FriendItem,
    FriendRequestDirection,
    FriendRequestItem,
    FriendshipState,
)
from app.features.friends.service import ACCEPTED, SENT, FriendsService
from app.features.posts.application.schemas import GenericListResponse

router = APIRouter(prefix="/users")


def _capture(request: Request, event: str) -> None:
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None:
        posthog_client.capture(event)


@router.get(
    "/me/friends",
    response_model=ApiSuccess[GenericListResponse[FriendItem]],
    response_model_exclude_none=True,
)
def list_my_friends(
    limit: int = Query(default=20, ge=1, le=100),
    cursor: str | None = Query(default=None),
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
) -> ApiSuccess[GenericListResponse[FriendItem]]:
    return ApiSuccess(data=friends_service.list_friends(current_user, limit=limit, cursor=cursor))


@router.get(
    "/me/friend-requests",
    response_model=ApiSuccess[GenericListResponse[FriendRequestItem]],
    response_model_exclude_none=True,
)
def list_my_friend_requests(
    direction: FriendRequestDirection = Query(default=FriendRequestDirection.INCOMING),
    limit: int = Query(default=20, ge=1, le=100),
    cursor: str | None = Query(default=None),
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
) -> ApiSuccess[GenericListResponse[FriendRequestItem]]:
    return ApiSuccess(
        data=friends_service.list_requests(
            current_user,
            incoming=direction == FriendRequestDirection.INCOMING,
            limit=limit,
            cursor=cursor,
        )
    )


@router.post("/{user_id}/friend-request", response_model=ApiSuccess[FriendshipState])
def send_friend_request(
    request: Request,
    user_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
) -> ApiSuccess[FriendshipState]:
    result = friends_service.send_request(current_user, user_id)
    if result.outcome == SENT:
        _capture(request, "friend_request_sent")
    elif result.outcome == ACCEPTED:
        _capture(request, "friend_request_accepted")
    return ApiSuccess(data=result.state)


@router.delete("/{user_id}/friend-request", status_code=status.HTTP_204_NO_CONTENT)
def cancel_friend_request(
    user_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
):
    friends_service.cancel_request(current_user, user_id)
    return None


@router.post("/{user_id}/friend-request/accept", response_model=ApiSuccess[FriendshipState])
def accept_friend_request(
    request: Request,
    user_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
) -> ApiSuccess[FriendshipState]:
    state = friends_service.accept_request(current_user, user_id)
    _capture(request, "friend_request_accepted")
    return ApiSuccess(data=state)


@router.post("/{user_id}/friend-request/decline", response_model=ApiSuccess[FriendshipState])
def decline_friend_request(
    user_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
) -> ApiSuccess[FriendshipState]:
    return ApiSuccess(data=friends_service.decline_request(current_user, user_id))


@router.delete("/{user_id}/friend", status_code=status.HTTP_204_NO_CONTENT)
def remove_friend(
    request: Request,
    user_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    friends_service: FriendsService = Depends(get_friends_service),
):
    if friends_service.remove_friend(current_user, user_id):
        _capture(request, "friend_removed")
    return None
