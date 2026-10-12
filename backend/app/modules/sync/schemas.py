import hashlib
import json
from datetime import datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, field_validator, model_validator

from app.modules.auth.schemas import StrictInput
from app.modules.cash.schemas import OpeningCreate
from app.modules.debts.schemas import DebtPaymentCreate


def canonical_json(value) -> bytes:
    def check(item, depth=0):
        if depth > 12:
            raise ValueError("JSON nesting limit")
        if item is None or isinstance(item, (str, bool)):
            return
        if isinstance(item, int) and abs(item) <= 9007199254740991:
            return
        if isinstance(item, list):
            for child in item:
                check(child, depth + 1)
            return
        if isinstance(item, dict) and all(isinstance(k, str) for k in item):
            for child in item.values():
                check(child, depth + 1)
            return
        raise ValueError("Amounts must be decimal strings; JSON floats are forbidden")

    check(value)
    return json.dumps(
        value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False
    ).encode("utf-8")


def payload_digest(value) -> str:
    return hashlib.sha256(canonical_json(value)).hexdigest()


class DeviceRegister(StrictInput):
    id: UUID
    name: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
    platform: Literal["android", "ios", "linux", "test"]


class SyncCommand(StrictInput):
    client_operation_id: UUID
    company_id: UUID
    actor_id: UUID
    device_id: UUID
    schema_version: int = Field(ge=1, strict=True)
    kind: str = Field(pattern=r"^[A-Z_]{1,32}$")
    payload: dict
    payload_hash: str = Field(pattern=r"^[0-9a-f]{64}$")
    depends_on: list[UUID] = Field(default_factory=list, max_length=10)
    client_created_at: datetime

    @field_validator("payload")
    @classmethod
    def bounded_payload(cls, value):
        if len(canonical_json(value)) > 32768:
            raise ValueError("Operation exceeds 32 KiB")
        return value

    @model_validator(mode="after")
    def valid_metadata(self):
        if self.client_created_at.utcoffset() is None:
            raise ValueError("Client timestamp requires timezone")
        if (
            len(set(self.depends_on)) != len(self.depends_on)
            or self.client_operation_id in self.depends_on
        ):
            raise ValueError("Dependencies must be distinct and cannot include self")
        return self


class PushRequest(StrictInput):
    device_id: UUID
    commands: list[SyncCommand] = Field(min_length=1, max_length=20)

    @model_validator(mode="after")
    def unique_commands(self):
        if len({c.client_operation_id for c in self.commands}) != len(self.commands):
            raise ValueError("Operation IDs must be distinct")
        return self


class CashOpening(OpeningCreate):
    account_id: UUID


class DebtPayment(DebtPaymentCreate):
    debt_id: UUID
