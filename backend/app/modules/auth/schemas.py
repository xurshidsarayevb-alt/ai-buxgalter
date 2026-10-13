import re
from typing import Self

from email_validator import EmailNotValidError, validate_email
from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator, model_validator


def normalize_email(value: str) -> str:
    try:
        return validate_email(value.strip(), check_deliverability=False).normalized.lower()
    except EmailNotValidError:
        raise ValueError("Email formati noto‘g‘ri") from None


def normalize_phone(value: str) -> str:
    phone = re.sub(r"[\s()-]", "", value)
    if not re.fullmatch(r"\+998\d{9}", phone):
        raise ValueError("Telefon +998XXXXXXXXX formatida bo‘lishi kerak")
    return phone


def normalize_identifier(value: str) -> str:
    return normalize_email(value) if "@" in value else normalize_phone(value)


class StrictInput(BaseModel):
    model_config = ConfigDict(extra="forbid")


class RegisterInput(StrictInput):
    name: str = Field(min_length=1, max_length=120)
    email: str | None = Field(default=None, max_length=254)
    phone: str | None = Field(default=None, max_length=40)
    password: SecretStr = Field(min_length=12, max_length=128)

    @field_validator("name")
    @classmethod
    def nonempty_name(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("Ism bo‘sh bo‘lishi mumkin emas")
        return value.strip()

    @field_validator("email")
    @classmethod
    def email_value(cls, value):
        return normalize_email(value) if value is not None else None

    @field_validator("phone")
    @classmethod
    def phone_value(cls, value):
        return normalize_phone(value) if value is not None else None

    @model_validator(mode="after")
    def require_identifier(self) -> Self:
        if not self.email and not self.phone:
            raise ValueError("Email yoki telefon kerak")
        return self


class LoginInput(StrictInput):
    identifier: str = Field(max_length=254)
    password: SecretStr = Field(min_length=1, max_length=128)

    @field_validator("identifier")
    @classmethod
    def normalize(cls, value: str) -> str:
        return normalize_identifier(value)


class RefreshInput(StrictInput):
    refresh_token: str = Field(min_length=20, max_length=4096)


class ChallengeRequest(StrictInput):
    identifier: str = Field(max_length=254)
    purpose: str = Field(pattern=r"^(VERIFY|RESET)$")

    @field_validator("identifier")
    @classmethod
    def normalize(cls, value):
        return normalize_identifier(value)


class ChallengeConfirm(StrictInput):
    identifier: str = Field(max_length=254)
    code: str = Field(pattern=r"^[0-9]{8}$")

    @field_validator("identifier")
    @classmethod
    def normalize(cls, value):
        return normalize_identifier(value)


class PasswordReset(ChallengeConfirm):
    password: SecretStr = Field(min_length=12, max_length=128)
    password_confirmation: SecretStr = Field(min_length=12, max_length=128)

    @model_validator(mode="after")
    def same_password(self):
        if self.password.get_secret_value() != self.password_confirmation.get_secret_value():
            raise ValueError("Parollar mos kelmadi")
        return self
