from uuid import UUID

from fastapi import (
    APIRouter,
    BackgroundTasks,
    Body,
    Depends,
    HTTPException,
    Request,
    Response,
    status,
)
from posthog import identify_context, new_context
from structlog import get_logger

from app.core.analytics import anonymous_distinct_id
from app.core.dependencies import (
    get_auth_service,
    get_current_active_user,
)
from app.features.auth.application.schemas import (
    ApiSuccess,
    AuthLoginData,
    AuthLoginRequest,
    AuthRegisterRequest,
    AuthRegisterResponse,
    ChangePasswordRequest,
    GoogleLoginRequest,
    LegalAcceptRequest,
    LogoutRequest,
    PasswordResetConfirmData,
    PasswordResetConfirmRequest,
    PasswordResetRequest,
    PasswordResetRequestData,
    RefreshTokenRequest,
    ResendVerificationRequest,
    ResendVerificationResponse,
    SignInMethods,
    UserPublic,
    VerificationTokenData,
    VerifyEmailData,
    VerifyEmailRequest,
    VerifyEmailResponse,
)
from app.features.auth.application.service import AuthService
from app.features.auth.domain.models import AuthUser

router = APIRouter(prefix="/auth")
logger = get_logger(__name__)


def _is_internal_account(request: Request, user: AuthUser) -> bool:
    """Team/QA/test accounts (ANALYTICS_INTERNAL_USER_IDS) and moderators."""
    container = getattr(getattr(getattr(request, "app", None), "state", None), "container", None)
    settings = getattr(container, "settings", None)
    allowlist = getattr(settings, "analytics_internal_user_ids", frozenset())
    return bool(user.is_moderator) or str(user.id) in allowlist


def _install_id(request: Request) -> str | None:
    """The anonymous distinct id of the client's installation (``X-Install-Id``, a random UUID),
    namespaced as in the events route, or None when the header is missing or malformed."""
    headers = getattr(request, "headers", None) or {}
    try:
        return anonymous_distinct_id(UUID(headers.get("x-install-id", "")))
    except ValueError:
        return None


def _identify_authenticated_user(
    request: Request,
    user: AuthUser,
    event: str | None = None,
    properties: dict[str, object] | None = None,
    registration_method: str | None = None,
) -> None:
    """Identify successful auth transitions that lack a bearer-authenticated request.

    ``registration_method`` ("password" or "google") marks a transition that created the
    account: exactly one ``user_registered`` is sent before ``event``, and the method is stored
    once on the person so later logins never overwrite it.
    """
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is None:
        return

    # Data minimisation (docs/SECURITY.md, "Analytics"): the person is the pseudonymous account id
    # plus two non-sensitive attributes. Never add email, name, phone, Telegram or free text here.
    person_properties: dict[str, object] = {
        "preferred_language": user.preferred_language,
        "is_moderator": user.is_moderator,
        # Read by the project's test-account filter (cohort "Internal / Test users").
        "$internal_or_test_user": _is_internal_account(request, user),
    }

    with new_context():
        identify_context(str(user.id))
        posthog_client.set(distinct_id=str(user.id), properties=person_properties)
        install_id = _install_id(request)
        if install_id is not None:
            # Merge the events this installation sent before sign-in into the account.
            posthog_client.capture("$identify", properties={"$anon_distinct_id": install_id})
        if registration_method is not None:
            posthog_client.set_once(
                distinct_id=str(user.id), properties={"signup_method": registration_method}
            )
            posthog_client.capture(
                "user_registered",
                properties={
                    "method": registration_method,
                    "language": user.preferred_language,
                },
            )
        if event is not None:
            posthog_client.capture(event, properties=properties)


@router.get("/methods", response_model=ApiSuccess[SignInMethods])
def sign_in_methods(
    user=Depends(get_current_active_user),
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[SignInMethods]:
    return ApiSuccess(data=SignInMethods(**auth_service.get_sign_in_methods(user.id)))


@router.post("/legal/accept", response_model=ApiSuccess[UserPublic])
def accept_legal(
    payload: LegalAcceptRequest,
    user=Depends(get_current_active_user),
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[UserPublic]:
    updated = auth_service.accept_legal(
        user.id,
        accept_terms=payload.accept_terms,
        accept_privacy=payload.accept_privacy,
        terms_version=payload.terms_version,
        privacy_version=payload.privacy_version,
    )
    return ApiSuccess(data=UserPublic.from_auth_user(updated))


@router.post("/change-password", status_code=status.HTTP_204_NO_CONTENT)
def change_password(
    request: Request,
    payload: ChangePasswordRequest,
    user=Depends(get_current_active_user),
    auth_service: AuthService = Depends(get_auth_service),
) -> Response:
    auth_service.change_password(
        user.id,
        payload.current_password,
        payload.new_password,
        payload.confirm_password,
        refresh_token=payload.refresh_token,
    )
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is not None:
        posthog_client.capture("password_changed")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/register",
    response_model=AuthRegisterResponse,
    status_code=status.HTTP_201_CREATED,
    response_model_exclude_none=True,
)
def register(
    request: Request,
    payload: AuthRegisterRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> AuthRegisterResponse:
    result = auth_service.register(
        email=payload.email,
        password=payload.password,
        name=payload.name,
        preferred_language=payload.preferred_language,
        accept_terms=payload.accept_terms,
        accept_privacy=payload.accept_privacy,
    )
    if result.user is not None:
        _identify_authenticated_user(request, result.user, registration_method="password")
    return ApiSuccess(
        data=VerificationTokenData(
            email=result.email,
            verification_required=result.verification_required,
            dev_verification_token=result.dev_verification_token,
        )
    )


@router.post(
    "/login",
    response_model=ApiSuccess[AuthLoginData],
    response_model_exclude_none=True,
)
def login(
    request: Request,
    payload: AuthLoginRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[AuthLoginData]:
    result = auth_service.authenticate_with_password(
        email=payload.email,
        password=payload.password,
    )
    _identify_authenticated_user(
        request,
        result.user,
        event="user_logged_in",
        properties={"login_method": "password"},
    )
    return ApiSuccess(
        data=AuthLoginData(
            access_token=result.access_token,
            refresh_token=result.refresh_token,
            token_type=result.token_type,
            expires_in=result.expires_in,
            user=UserPublic.from_auth_user(result.user),
        )
    )


@router.post(
    "/google",
    response_model=ApiSuccess[AuthLoginData],
    response_model_exclude_none=True,
)
def login_with_google(
    request: Request,
    payload: GoogleLoginRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[AuthLoginData]:
    try:
        result = auth_service.authenticate_with_google_id_token(
            payload.id_token,
            accept_terms=payload.accept_terms,
            accept_privacy=payload.accept_privacy,
            password=payload.password,
            preferred_language=payload.preferred_language,
        )
    except HTTPException as exc:
        detail = exc.detail if isinstance(exc.detail, dict) else {}
        error = detail.get("error") if isinstance(detail.get("error"), dict) else {}
        logger.info(
            "google_auth_rejected",
            provider="google",
            status_code=exc.status_code,
            error_code=error.get("code", "UNCLASSIFIED"),
        )
        raise
    _identify_authenticated_user(
        request,
        result.user,
        event="user_logged_in",
        properties={"login_method": "google"},
        registration_method="google" if result.created else None,
    )
    return ApiSuccess(
        data=AuthLoginData(
            access_token=result.access_token,
            refresh_token=result.refresh_token,
            token_type=result.token_type,
            expires_in=result.expires_in,
            user=UserPublic.from_auth_user(result.user),
        )
    )


@router.post(
    "/refresh",
    response_model=ApiSuccess[AuthLoginData],
    response_model_exclude_none=True,
)
def refresh(
    request: Request,
    payload: RefreshTokenRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[AuthLoginData]:
    result = auth_service.refresh_session(payload.refresh_token)
    _identify_authenticated_user(request, result.user)
    return ApiSuccess(
        data=AuthLoginData(
            access_token=result.access_token,
            refresh_token=result.refresh_token,
            token_type=result.token_type,
            expires_in=result.expires_in,
            user=UserPublic.from_auth_user(result.user),
        )
    )


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(
    payload: LogoutRequest | None = Body(default=None),
    user=Depends(get_current_active_user),
    auth_service: AuthService = Depends(get_auth_service),
) -> Response:
    auth_service.revoke_refresh_session(
        payload.refresh_token if payload is not None else None,
        user_id=user.id,
    )
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post(
    "/resend-verification",
    response_model=ResendVerificationResponse,
    response_model_exclude_none=True,
)
def resend_verification(
    payload: ResendVerificationRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> ResendVerificationResponse:
    token = auth_service.resend_verification(payload.email)
    return ApiSuccess(
        data=VerificationTokenData(
            email=payload.email,
            verification_required=True,
            dev_verification_token=token,
        )
    )


@router.post(
    "/verify-email",
    response_model=VerifyEmailResponse,
    response_model_exclude_none=True,
)
def verify_email(
    request: Request,
    payload: VerifyEmailRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> VerifyEmailResponse:
    result = auth_service.verify_email(payload.token, payload.password)
    _identify_authenticated_user(request, result.user, event="email_verified")
    session = result.session
    if session is None:
        return ApiSuccess(data=VerifyEmailData(verified=True, email=result.user.email))
    _identify_authenticated_user(
        request,
        session.user,
        event="user_logged_in",
        properties={"login_method": "verification"},
    )
    return ApiSuccess(
        data=VerifyEmailData(
            verified=True,
            email=session.user.email,
            access_token=session.access_token,
            refresh_token=session.refresh_token,
            token_type=session.token_type,
            expires_in=session.expires_in,
            user=UserPublic.from_auth_user(session.user),
        )
    )


@router.post(
    "/password-reset-requests",
    response_model=ApiSuccess[PasswordResetRequestData],
    response_model_exclude_none=True,
)
def request_password_reset(
    payload: PasswordResetRequest,
    background_tasks: BackgroundTasks,
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[PasswordResetRequestData]:
    """The same answer for every address; the email goes out after the response."""
    result = auth_service.request_password_reset(payload.email)
    if result.email is not None:
        background_tasks.add_task(auth_service.deliver_password_reset, result)
    return ApiSuccess(data=PasswordResetRequestData(dev_reset_token=result.dev_reset_token))


@router.post(
    "/password-reset-confirmations",
    response_model=ApiSuccess[PasswordResetConfirmData],
)
def confirm_password_reset(
    request: Request,
    payload: PasswordResetConfirmRequest,
    auth_service: AuthService = Depends(get_auth_service),
) -> ApiSuccess[PasswordResetConfirmData]:
    user = auth_service.confirm_password_reset(
        payload.token, payload.new_password, payload.confirm_password
    )
    _identify_authenticated_user(request, user, event="password_reset_completed")
    return ApiSuccess(data=PasswordResetConfirmData(email=user.email))
