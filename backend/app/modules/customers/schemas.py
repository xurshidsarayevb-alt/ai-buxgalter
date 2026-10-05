from typing import Annotated

from pydantic import Field, StringConstraints, field_validator, model_validator

from app.modules.auth.schemas import StrictInput, normalize_phone

CustomerName = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=160)
]


class CustomerCreate(StrictInput):
    name: CustomerName
    phone: str | None = Field(default=None, max_length=40)
    address: str | None = Field(default=None, max_length=500)
    notes: str | None = Field(default=None, max_length=2000)

    @field_validator("phone")
    @classmethod
    def phone_format(cls, value):
        return normalize_phone(value) if value else None


class CustomerUpdate(StrictInput):
    version: int = Field(ge=1, strict=True)
    name: CustomerName | None = None
    phone: str | None = Field(default=None, max_length=40)
    address: str | None = Field(default=None, max_length=500)
    notes: str | None = Field(default=None, max_length=2000)
    is_active: bool | None = Field(default=None, strict=True)

    @field_validator("phone")
    @classmethod
    def phone_format(cls, value):
        return normalize_phone(value) if value else None

    @model_validator(mode="after")
    def valid_update(self):
        if self.model_fields_set == {"version"}:
            raise ValueError("O‘zgarish kiriting")
        for key in self.model_fields_set & {"name", "is_active"}:
            if getattr(self, key) is None:
                raise ValueError(f"{key} null bo‘lishi mumkin emas")
        return self
