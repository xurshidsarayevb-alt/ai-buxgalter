from typing import Literal
from uuid import UUID

from pydantic import Field, field_validator, model_validator

from app.core.permissions import Role
from app.modules.auth.schemas import StrictInput, normalize_email, normalize_phone


class CompanyCreate(StrictInput):
    name: str = Field(min_length=1, max_length=160)
    legal_name: str | None = Field(default=None, max_length=254)
    tin: str | None = Field(default=None, pattern=r"^\d{9}(?:\d{5})?$")
    address: str | None = Field(default=None, max_length=500)
    phone: str | None = Field(default=None, max_length=40)
    email: str | None = Field(default=None, max_length=254)
    currency: Literal["UZS"] = "UZS"
    timezone: Literal["Asia/Tashkent"] = "Asia/Tashkent"

    @field_validator("name")
    @classmethod
    def clean_name(cls, value):
        if not value.strip():
            raise ValueError("Nomi bo‘sh bo‘lishi mumkin emas")
        return value.strip()

    @field_validator("phone")
    @classmethod
    def clean_phone(cls, value):
        return normalize_phone(value) if value else None

    @field_validator("email")
    @classmethod
    def clean_email(cls, value):
        return normalize_email(value) if value else None


class CompanyUpdate(StrictInput):
    name: str = Field(min_length=1, max_length=160)
    version: int = Field(ge=1)

    @field_validator("name")
    @classmethod
    def clean_name(cls, value):
        return CompanyCreate.clean_name(value)


class MembershipCreate(StrictInput):
    user_id: UUID
    role: Role


class MembershipUpdate(StrictInput):
    role: Role
    status: Literal["ACTIVE", "INACTIVE"] = "ACTIVE"


class BranchCreate(StrictInput):
    name: str = Field(min_length=1, max_length=160)
    address: str | None = Field(default=None, max_length=500)

    @field_validator("name")
    @classmethod
    def clean_name(cls, value):
        return CompanyCreate.clean_name(value)


class ScopeUpdate(StrictInput):
    scope_mode: Literal["ALL", "ASSIGNED"]
    branch_ids: list[UUID] = Field(default_factory=list, max_length=100)

    @model_validator(mode="after")
    def valid_scope(self):
        if len(set(self.branch_ids)) != len(self.branch_ids):
            raise ValueError("Filial takrorlanmasin")
        if self.scope_mode == "ALL" and self.branch_ids:
            raise ValueError("ALL uchun branch_ids bo‘sh bo‘lishi kerak")
        return self
