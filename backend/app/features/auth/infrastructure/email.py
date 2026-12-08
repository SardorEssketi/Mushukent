from __future__ import annotations

import json
from html import escape as html_escape
from urllib import error, request
from urllib.parse import quote

from app.core.config import Settings
from app.core.security import api_error

RESEND_EMAILS_API_URL = "https://api.resend.com/emails"
RESEND_USER_AGENT = "mushukistan-backend/1.0"


def _hours_en(hours: int) -> str:
    return f"{hours} hour" if hours == 1 else f"{hours} hours"


def _hours_ru(hours: int) -> str:
    if hours % 10 == 1 and hours % 100 != 11:
        word = "час"
    elif hours % 10 in (2, 3, 4) and hours % 100 not in (12, 13, 14):
        word = "часа"
    else:
        word = "часов"
    return f"{hours} {word}"


# Verification email copy per account language. Unknown values fall back to Russian.
VERIFICATION_EMAIL_COPY: dict[str, dict[str, str]] = {
    "en": {
        "subject": "Verify your Mushukistan account",
        "title": "Verify your Mushukistan email",
        "heading": "Verify your email",
        "intro": "Thanks for creating a Mushukistan account. Please verify your email "
        "address to finish setting up your account.",
        "button": "Verify email address",
        "expires": "This link expires in {hours}.",
        "ignore_text": "If you did not create this account, ignore this email.",
        "ignore_html": "If you didn't create this account, you can ignore this email.",
        "fallback": "Button not working? Copy and paste this link:",
        "footer": "This is an automated account email from Mushukistan.",
    },
    "ru": {
        "subject": "Подтвердите аккаунт Mushukistan",
        "title": "Подтвердите email в Mushukistan",
        "heading": "Подтвердите email",
        "intro": "Спасибо за регистрацию в Mushukistan. Подтвердите адрес электронной "
        "почты, чтобы завершить создание аккаунта.",
        "button": "Подтвердить email",
        "expires": "Ссылка действительна {hours}.",
        "ignore_text": "Если вы не создавали этот аккаунт, просто проигнорируйте это письмо.",
        "ignore_html": "Если вы не создавали этот аккаунт, просто проигнорируйте это письмо.",
        "fallback": "Кнопка не работает? Скопируйте и вставьте эту ссылку:",
        "footer": "Это автоматическое письмо от Mushukistan.",
    },
    "uz": {
        "subject": "Mushukistan hisobingizni tasdiqlang",
        "title": "Mushukistan uchun emailni tasdiqlang",
        "heading": "Emailingizni tasdiqlang",
        "intro": "Mushukistan’da hisob ochganingiz uchun rahmat. Hisobni sozlashni "
        "yakunlash uchun email manzilingizni tasdiqlang.",
        "button": "Emailni tasdiqlash",
        "expires": "Havola {hours} davomida amal qiladi.",
        "ignore_text": "Agar bu hisobni siz ochmagan bo‘lsangiz, ushbu xatni e’tiborsiz qoldiring.",
        "ignore_html": "Agar bu hisobni siz ochmagan bo‘lsangiz, ushbu xatni e’tiborsiz qoldiring.",
        "fallback": "Tugma ishlamayaptimi? Ushbu havolani nusxalab, brauzerga qo‘ying:",
        "footer": "Bu Mushukistan’dan avtomatik yuborilgan xat.",
    },
}
DEFAULT_EMAIL_LANGUAGE = "ru"

# Password reset email (RET-03, owner-approved texts). The button and link use the same layout as
# the verification email; the fallback line and footer are the verification email's.
PASSWORD_RESET_EMAIL_COPY: dict[str, dict[str, str]] = {
    "en": {
        "subject": "Reset your Mushukistan password",
        "title": "Reset your Mushukistan password",
        "heading": "Reset your password",
        "intro": "",
        "button": "Set a new password",
        "expires": "This link expires in {hours}.",
        "ignore_text": "If you did not ask to reset your password, ignore this email: "
        "your password will not change.",
        "ignore_html": "If you did not ask to reset your password, ignore this email: "
        "your password will not change.",
        "fallback": VERIFICATION_EMAIL_COPY["en"]["fallback"],
        "footer": VERIFICATION_EMAIL_COPY["en"]["footer"],
    },
    "ru": {
        "subject": "Сброс пароля Mushukistan",
        "title": "Сброс пароля Mushukistan",
        "heading": "Сбросьте пароль",
        "intro": "",
        "button": "Задать новый пароль",
        "expires": "Ссылка действительна {hours}.",
        "ignore_text": "Если вы не запрашивали сброс, просто проигнорируйте это письмо: "
        "пароль не изменится.",
        "ignore_html": "Если вы не запрашивали сброс, просто проигнорируйте это письмо: "
        "пароль не изменится.",
        "fallback": VERIFICATION_EMAIL_COPY["ru"]["fallback"],
        "footer": VERIFICATION_EMAIL_COPY["ru"]["footer"],
    },
    "uz": {
        "subject": "Mushukistan parolini tiklash",
        "title": "Mushukistan parolini tiklash",
        "heading": "Parolni tiklang",
        "intro": "",
        "button": "Yangi parol oʻrnatish",
        "expires": "Havola {hours} davomida amal qiladi.",
        "ignore_text": "Agar parolni tiklashni soʻramagan boʻlsangiz, bu xatga eʼtibor bermang: "
        "parolingiz oʻzgarmaydi.",
        "ignore_html": "Agar parolni tiklashni soʻramagan boʻlsangiz, bu xatga eʼtibor bermang: "
        "parolingiz oʻzgarmaydi.",
        "fallback": VERIFICATION_EMAIL_COPY["uz"]["fallback"],
        "footer": VERIFICATION_EMAIL_COPY["uz"]["footer"],
    },
}

# Sent instead of a reset link to an account that has no password (owner decision Q3). No link.
# The quoted button label is the app's exact "Continue with Google" text per language.
GOOGLE_ONLY_RESET_EMAIL_COPY: dict[str, dict[str, str]] = {
    "en": {
        "subject": "Signing in to Mushukistan",
        "title": "Signing in to Mushukistan",
        "heading": "Signing in to Mushukistan",
        "intro": "Your account signs in with Google and has no password. "
        'Open the app and tap "Continue with Google".',
        "footer": VERIFICATION_EMAIL_COPY["en"]["footer"],
    },
    "ru": {
        "subject": "Вход в Mushukistan",
        "title": "Вход в Mushukistan",
        "heading": "Вход в Mushukistan",
        "intro": "Ваш аккаунт входит через Google, пароля у него нет. "
        "Откройте приложение и нажмите «Продолжить с Google».",
        "footer": VERIFICATION_EMAIL_COPY["ru"]["footer"],
    },
    "uz": {
        "subject": "Mushukistanʼga kirish",
        "title": "Mushukistanʼga kirish",
        "heading": "Mushukistanʼga kirish",
        "intro": "Hisobingiz Google orqali kiradi, uning paroli yoʻq. "
        "Ilovani oching va «Google bilan davom etish» tugmasini bosing.",
        "footer": VERIFICATION_EMAIL_COPY["uz"]["footer"],
    },
}


def _hours_label(language: str, hours: int) -> str:
    if language == "ru":
        return _hours_ru(hours)
    if language == "uz":
        return f"{hours} soat"
    return _hours_en(hours)


def _render_account_email(
    copy: dict[str, str], lang: str, url: str | None, expiration_note: str | None
) -> tuple[str, str]:
    """Plain text and HTML of an account email.

    Heading, optional intro, optional button with its expiry note, optional "ignore" line, and the
    link again as text when there is a button.
    """
    text_parts = ["Mushukistan", copy["heading"]]
    if copy.get("intro"):
        text_parts.append(copy["intro"])
    if url is not None:
        text_parts.append(f"{copy['button']}:\n{url}")
        if expiration_note:
            text_parts.append(expiration_note)
    if copy.get("ignore_text"):
        text_parts.append(copy["ignore_text"])
    text = "\n\n".join(text_parts)

    intro_html = ""
    if copy.get("intro"):
        intro_html = f"""\
              <p style="margin:0 0 26px; color:#716861; font-size:16px;
                        line-height:25px;">{copy["intro"]}</p>
"""
    action_html = ""
    fallback_html = ""
    if url is not None:
        escaped_url = html_escape(url, quote=True)
        action_html = f"""\
              <table role="presentation" border="0" cellpadding="0" cellspacing="0"
                     style="margin:0 0 22px;">
                <tr>
                  <td align="center" bgcolor="#9D3F2D"
                      style="border-radius:8px; background-color:#9D3F2D;">
                    <a href="{escaped_url}"
                       style="display:inline-block; padding:15px 24px;
                              border:1px solid #9D3F2D; border-radius:8px;
                              color:#FFFFFF; font-size:16px; line-height:20px;
                              font-weight:700; text-decoration:none;">{copy["button"]}</a>
                  </td>
                </tr>
              </table>
              <p style="margin:0 0 12px; color:#716861; font-size:14px;
                        line-height:22px;">{expiration_note}</p>
"""
        fallback_html = f"""\
              <table role="presentation" width="100%" border="0"
                     cellpadding="0" cellspacing="0"
                     style="width:100%; margin-top:28px;
                            border-top:1px solid #E8DED4;">
                <tr>
                  <td style="padding-top:20px;">
                    <p style="margin:0 0 8px; color:#716861; font-size:13px;
                              line-height:19px;">{copy["fallback"]}</p>
                    <p style="margin:0; color:#9D3F2D; font-size:13px;
                              line-height:20px; word-break:break-all;
                              word-wrap:break-word;">
                      <a href="{escaped_url}"
                         style="color:#9D3F2D; text-decoration:underline;
                                word-break:break-all; word-wrap:break-word;">
                        {escaped_url}</a>
                    </p>
                  </td>
                </tr>
              </table>
"""
    ignore_html = ""
    if copy.get("ignore_html"):
        ignore_html = f"""\
              <p style="margin:0; color:#716861; font-size:14px; line-height:22px;">
                {copy["ignore_html"]}</p>
"""
    html = f"""<!doctype html>
<html lang="{lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="x-apple-disable-message-reformatting">
  <title>{copy["title"]}</title>
  <style>
    @media only screen and (max-width: 600px) {{
      .email-shell {{ padding: 20px 12px !important; }}
      .email-content {{ padding: 30px 22px !important; }}
      .email-title {{ font-size: 27px !important; }}
    }}
  </style>
</head>
<body bgcolor="#FFF8F0"
      style="margin:0; padding:0; background-color:#FFF8F0;
             font-family:Arial, Helvetica, sans-serif; color:#2C2724;">
  <table role="presentation" width="100%" border="0" cellpadding="0"
         cellspacing="0" bgcolor="#FFF8F0"
         style="width:100%; background-color:#FFF8F0;">
    <tr>
      <td align="center" class="email-shell" style="padding:36px 16px;">
        <table role="presentation" width="600" border="0" cellpadding="0"
               cellspacing="0" bgcolor="#FFFCF7"
               style="width:100%; max-width:600px; background-color:#FFFCF7;
                      border:1px solid #E8DED4; border-radius:12px;">
          <tr>
            <td height="5" bgcolor="#C95F45"
                style="height:5px; line-height:5px; font-size:0;
                       background-color:#C95F45; border-radius:12px 12px 0 0;">&nbsp;</td>
          </tr>
          <tr>
            <td class="email-content" style="padding:40px 44px 36px;">
              <p style="margin:0 0 30px; color:#9D3F2D; font-size:18px;
                        line-height:26px; font-weight:700;">Mushukistan</p>
              <h1 class="email-title"
                  style="margin:0 0 16px; color:#2C2724; font-size:30px;
                         line-height:1.2; font-weight:700;">{copy["heading"]}</h1>
{intro_html}{action_html}{ignore_html}{fallback_html}            </td>
          </tr>
        </table>
        <p style="margin:18px 0 0; color:#716861; font-size:12px;
                  line-height:18px;">{copy["footer"]}</p>
      </td>
    </tr>
  </table>
</body>
</html>"""
    return text, html


def _send_via_resend(settings: Settings, payload: dict[str, object], failure_message: str) -> None:
    data = json.dumps(payload).encode("utf-8")
    resend_request = request.Request(
        RESEND_EMAILS_API_URL,
        data=data,
        headers={
            "Authorization": f"Bearer {settings.resend_api_key}",
            "Content-Type": "application/json",
            "User-Agent": RESEND_USER_AGENT,
        },
        method="POST",
    )
    try:
        with request.urlopen(resend_request, timeout=10) as response:
            if response.status >= 400:
                raise api_error(502, "EMAIL_DELIVERY_FAILED", failure_message)
    except error.HTTPError as exc:
        raise api_error(502, "EMAIL_DELIVERY_FAILED", failure_message) from exc
    except error.URLError as exc:
        raise api_error(502, "EMAIL_DELIVERY_FAILED", failure_message) from exc


def _email_language(language: str | None, copies: dict[str, dict[str, str]]) -> str:
    return language if language in copies else DEFAULT_EMAIL_LANGUAGE


class EmailVerificationSender:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def send_verification_email(
        self, *, email: str, token: str, language: str | None = None
    ) -> None:
        if self.settings.allows_dev_diagnostics:
            return
        if (
            not self.settings.resend_api_key
            or not self.settings.resend_from_email
            or not self.settings.public_app_base_url
        ):
            raise api_error(
                500,
                "EMAIL_NOT_CONFIGURED",
                "Email verification is not configured.",
            )

        encoded_token = quote(token, safe="")
        verify_url = (
            f"{self.settings.public_app_base_url.rstrip('/')}/verify-email?token={encoded_token}"
        )
        expiration_hours = self.settings.email_verification_token_exp_hours
        lang = _email_language(language, VERIFICATION_EMAIL_COPY)
        copy = VERIFICATION_EMAIL_COPY[lang]
        expiration_note = copy["expires"].format(hours=_hours_label(lang, expiration_hours))
        text, html = _render_account_email(copy, lang, verify_url, expiration_note)
        payload = {
            "from": self.settings.resend_from_email,
            "to": [email],
            "subject": copy["subject"],
            "text": text,
            "html": html,
        }
        _send_via_resend(self.settings, payload, "Email verification could not be sent.")


class PasswordResetSender:
    """Reset link (RET-03) or, for an account without a password, a "sign in with Google" note."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def _check_configured(self) -> None:
        if (
            not self.settings.resend_api_key
            or not self.settings.resend_from_email
            or not self.settings.public_app_base_url
        ):
            raise api_error(500, "EMAIL_NOT_CONFIGURED", "Password reset is not configured.")

    def send_reset_email(self, *, email: str, token: str, language: str | None = None) -> None:
        if self.settings.allows_dev_diagnostics:
            return
        self._check_configured()
        reset_url = (
            f"{self.settings.public_app_base_url.rstrip('/')}/reset-password?token="
            f"{quote(token, safe='')}"
        )
        lang = _email_language(language, PASSWORD_RESET_EMAIL_COPY)
        copy = PASSWORD_RESET_EMAIL_COPY[lang]
        hours = max(1, round(self.settings.password_reset_token_exp_minutes / 60))
        expiration_note = copy["expires"].format(hours=_hours_label(lang, hours))
        text, html = _render_account_email(copy, lang, reset_url, expiration_note)
        payload = {
            "from": self.settings.resend_from_email,
            "to": [email],
            "subject": copy["subject"],
            "text": text,
            "html": html,
        }
        _send_via_resend(self.settings, payload, "Password reset email could not be sent.")

    def send_google_only_email(self, *, email: str, language: str | None = None) -> None:
        if self.settings.allows_dev_diagnostics:
            return
        self._check_configured()
        lang = _email_language(language, GOOGLE_ONLY_RESET_EMAIL_COPY)
        copy = GOOGLE_ONLY_RESET_EMAIL_COPY[lang]
        text, html = _render_account_email(copy, lang, None, None)
        payload = {
            "from": self.settings.resend_from_email,
            "to": [email],
            "subject": copy["subject"],
            "text": text,
            "html": html,
        }
        _send_via_resend(self.settings, payload, "Password reset email could not be sent.")


class AccountDeletionConfirmationSender:
    def __init__(self, settings: Settings) -> None:
        self.settings = settings

    def send_confirmation_email(self, *, email: str, token: str) -> None:
        if self.settings.allows_dev_diagnostics:
            return
        if (
            not self.settings.resend_api_key
            or not self.settings.resend_from_email
            or not self.settings.public_app_base_url
        ):
            raise api_error(
                500,
                "EMAIL_NOT_CONFIGURED",
                "Account deletion email is not configured.",
            )

        confirm_url = (
            f"{self.settings.public_app_base_url.rstrip('/')}/delete-account?token={token}"
        )
        text = (
            "Open this link to confirm deletion of your Mushukistan account:\n\n"
            f"{confirm_url}\n\n"
            "After the page opens, press Confirm account deletion to complete deletion. "
            "This link is time-limited. If you did not request account deletion, "
            "ignore this email and your account will not be deleted."
        )
        payload = {
            "from": self.settings.resend_from_email,
            "to": [email],
            "subject": "Confirm deletion of your Mushukistan account",
            "text": text,
        }
        data = json.dumps(payload).encode("utf-8")
        resend_request = request.Request(
            RESEND_EMAILS_API_URL,
            data=data,
            headers={
                "Authorization": f"Bearer {self.settings.resend_api_key}",
                "Content-Type": "application/json",
                "User-Agent": RESEND_USER_AGENT,
            },
            method="POST",
        )

        try:
            with request.urlopen(resend_request, timeout=10) as response:
                if response.status >= 400:
                    raise api_error(
                        502,
                        "EMAIL_DELIVERY_FAILED",
                        "Account deletion email could not be sent.",
                    )
        except error.HTTPError as exc:
            raise api_error(
                502,
                "EMAIL_DELIVERY_FAILED",
                "Account deletion email could not be sent.",
            ) from exc
        except error.URLError as exc:
            raise api_error(
                502,
                "EMAIL_DELIVERY_FAILED",
                "Account deletion email could not be sent.",
            ) from exc
