from __future__ import annotations

import json
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, File, Form, Query, Request, Response, UploadFile, status
from pydantic import ValidationError

from app.api.v1.publications import publish
from app.api.v1.uploads import read_image_uploads, run_upload_processing
from app.core.dependencies import (
    get_current_active_user,
    get_lost_pets_service,
    get_optional_current_user,
)
from app.core.security import api_error
from app.features.auth.application.schemas import ApiSuccess
from app.features.auth.domain.models import AuthUser
from app.features.contact_reveal.schemas import ContactRevealResponse
from app.features.contact_reveal.service import (
    contact_consent_version,
    is_reveal_mode,
    mark_private,
)
from app.features.lost_pets.application.schemas import (
    LostPetCreateRequest,
    LostPetFollowUpAnswer,
    LostPetFollowUpItem,
    LostPetListItem,
    LostPetMapListItem,
    LostPetResolutionRequest,
    LostPetResponse,
    LostPetUpdateRequest,
)
from app.features.lost_pets.application.service import LostPetsService
from app.features.notifications.removal_reasons import RemovalReason
from app.features.posts.application.schemas import GenericListResponse

router = APIRouter(prefix="/lost-pets")


def _parse_create_payload(
    last_seen_location: str,
    pet_name: str,
    additional_info: str | None,
    owner_phone_publication_consent: bool | None,
) -> LostPetCreateRequest:
    try:
        location = json.loads(last_seen_location)
    except json.JSONDecodeError as exc:
        raise api_error(
            422,
            "VALIDATION_ERROR",
            "Validation failed.",
            details={"last_seen_location": ["invalid_json"]},
        ) from exc
    try:
        return LostPetCreateRequest.model_validate(
            {
                "last_seen_location": location,
                "pet_name": pet_name,
                "additional_info": additional_info,
                "owner_phone_publication_consent": owner_phone_publication_consent,
            }
        )
    except ValidationError as exc:
        details: dict[str, Any] = {"body": exc.errors()}
        raise api_error(422, "VALIDATION_ERROR", "Validation failed.", details=details) from exc


async def _parse_update_request(
    request: Request,
) -> tuple[LostPetUpdateRequest, list[UploadFile]]:
    if request.headers.get("content-type", "").startswith("multipart/form-data"):
        form = await request.form()
        data: dict[str, Any] = dict(form)
        uploads = [item for item in form.getlist("photos") if hasattr(item, "read")]
        data.pop("photos", None)
        if isinstance(data.get("last_seen_location"), str):
            try:
                data["last_seen_location"] = json.loads(data["last_seen_location"])
            except json.JSONDecodeError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"last_seen_location": ["invalid_json"]},
                ) from exc
    else:
        try:
            data = await request.json()
        except Exception as exc:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"body": ["invalid_json"]},
            ) from exc
        if not isinstance(data, dict):
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"body": ["object_required"]},
            )
        uploads = []
    try:
        return LostPetUpdateRequest.model_validate(data), uploads
    except ValidationError as exc:
        raise api_error(
            422,
            "VALIDATION_ERROR",
            "Validation failed.",
            details={"body": exc.errors()},
        ) from exc


@router.post(
    "",
    response_model=ApiSuccess[LostPetResponse],
    status_code=status.HTTP_201_CREATED,
    response_model_exclude_none=True,
)
async def create_lost_pet(
    request: Request,
    last_seen_location: str = Form(...),
    pet_name: str = Form(...),
    additional_info: str | None = Form(default=None),
    owner_phone_publication_consent: bool | None = Form(default=None),
    photos: list[UploadFile] = File(...),
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[LostPetResponse]:
    payload = _parse_create_payload(
        last_seen_location,
        pet_name,
        additional_info,
        owner_phone_publication_consent,
    )
    photo_payloads = await read_image_uploads(photos, purpose="lost_pet_create")
    created_report = await publish(
        request,
        current_user,
        payload,
        photo_payloads,
        kind="lost_pet",
        create=lost_pets_service.create_lost_pet,
        read=lambda post_id: lost_pets_service.get_lost_pet(
            post_id, current_user, reveal_mode=True
        ),
        contact_consent_version=contact_consent_version(
            payload.owner_phone_publication_consent, reveal_mode=is_reveal_mode(request)
        ),
    )
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None and not getattr(request.state, "publication_replayed", False):
        posthog_client.capture(
            "lost_pet_report_created",
            properties={"photo_count": len(photo_payloads)},
        )
    return ApiSuccess(data=created_report)


@router.get(
    "",
    response_model=ApiSuccess[GenericListResponse[LostPetListItem]],
    response_model_exclude_none=True,
)
def list_lost_pets(
    limit: int = Query(default=20, ge=1, le=100),
    cursor: str | None = Query(default=None),
    latitude: float | None = Query(default=None, alias="lat"),
    longitude: float | None = Query(default=None, alias="lon"),
    radius_meters: int | None = Query(default=None, ge=1, le=5000),
    bbox: str | None = Query(default=None),
    valid_for_map: bool = Query(default=False),
    current_user: AuthUser | None = Depends(get_optional_current_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[GenericListResponse[LostPetListItem]]:
    return ApiSuccess(
        data=lost_pets_service.list_lost_pets(
            limit=limit,
            cursor=cursor,
            latitude=latitude,
            longitude=longitude,
            radius_meters=radius_meters,
            bbox=bbox,
            valid_for_map=valid_for_map,
            viewer=current_user,
        )
    )


@router.get(
    "/map",
    response_model=ApiSuccess[GenericListResponse[LostPetMapListItem]],
    response_model_exclude_none=True,
)
def list_lost_pet_map_markers(
    bbox: str = Query(...),
    limit: int = Query(default=100, ge=1, le=100),
    current_user: AuthUser | None = Depends(get_optional_current_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[GenericListResponse[LostPetMapListItem]]:
    return ApiSuccess(
        data=lost_pets_service.list_map_markers(limit=limit, bbox=bbox, viewer=current_user)
    )


@router.get("/mine", response_model=ApiSuccess[GenericListResponse[LostPetListItem]])
def list_my_lost_pets(
    limit: int = Query(default=20, ge=1, le=100),
    cursor: str | None = Query(default=None),
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[GenericListResponse[LostPetListItem]]:
    return ApiSuccess(
        data=lost_pets_service.list_my_lost_pets(current_user, limit=limit, cursor=cursor)
    )


@router.get("/follow-ups/due", response_model=ApiSuccess[list[LostPetFollowUpItem]])
def list_due_follow_ups(
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[list[LostPetFollowUpItem]]:
    return ApiSuccess(data=lost_pets_service.list_due_follow_ups(current_user))


@router.post("/follow-ups/{follow_up_id}/answer", response_model=ApiSuccess[LostPetResponse])
def answer_follow_up(
    follow_up_id: UUID,
    payload: LostPetFollowUpAnswer,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[LostPetResponse]:
    return ApiSuccess(data=lost_pets_service.answer_follow_up(follow_up_id, current_user, payload))


@router.post(
    "/{lost_pet_id}/contact-reveal",
    response_model=ApiSuccess[ContactRevealResponse],
)
def reveal_contact(
    response: Response,
    lost_pet_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[ContactRevealResponse]:
    mark_private(response, authenticated=True)
    return ApiSuccess(data=lost_pets_service.reveal_contact(lost_pet_id, current_user))


@router.post("/{lost_pet_id}/contact", status_code=status.HTTP_204_NO_CONTENT)
def contact_owner(
    request: Request,
    lost_pet_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> None:
    lost_pets_service.contact_owner(lost_pet_id, current_user)
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None:
        posthog_client.capture("lost_pet_owner_contacted")


@router.patch("/{lost_pet_id}/resolution", response_model=ApiSuccess[LostPetResponse])
def set_resolution(
    request: Request,
    lost_pet_id: UUID,
    payload: LostPetResolutionRequest,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[LostPetResponse]:
    resolved_report = lost_pets_service.set_resolution(lost_pet_id, current_user, payload)
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None:
        posthog_client.capture("lost_pet_report_resolved")
    return ApiSuccess(data=resolved_report)


@router.patch(
    "/{lost_pet_id}",
    response_model=ApiSuccess[LostPetResponse],
    response_model_exclude_none=True,
)
async def update_lost_pet(
    lost_pet_id: UUID,
    request: Request,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[LostPetResponse]:
    payload, uploads = await _parse_update_request(request)
    photo_payloads = await read_image_uploads(uploads, purpose="lost_pet_update")
    return ApiSuccess(
        data=await run_upload_processing(
            lost_pets_service.update_lost_pet,
            lost_pet_id,
            current_user,
            payload,
            photos=photo_payloads,
        )
    )


@router.delete("/{lost_pet_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_lost_pet(
    lost_pet_id: UUID,
    current_user: AuthUser = Depends(get_current_active_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
    removal_reason: RemovalReason | None = Query(default=None),
) -> None:
    lost_pets_service.delete_lost_pet(lost_pet_id, current_user, removal_reason=removal_reason)


@router.get(
    "/{lost_pet_id}",
    response_model=ApiSuccess[LostPetResponse],
    response_model_exclude_none=True,
)
def get_lost_pet(
    request: Request,
    response: Response,
    lost_pet_id: UUID,
    current_user: AuthUser | None = Depends(get_optional_current_user),
    lost_pets_service: LostPetsService = Depends(get_lost_pets_service),
) -> ApiSuccess[LostPetResponse]:
    mark_private(response, authenticated=current_user is not None)
    return ApiSuccess(
        data=lost_pets_service.get_lost_pet(
            lost_pet_id, current_user, reveal_mode=is_reveal_mode(request)
        )
    )
