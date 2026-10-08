from datetime import date
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

ReportName = Literal[
    "sales",
    "expenses",
    "profit-loss",
    "cashflow",
    "debts",
    "inventory",
    "product-sales",
    "product-profitability",
]


class ReportQuery(BaseModel):
    model_config = ConfigDict(extra="forbid")
    date_from: date | None = None
    date_to: date | None = None
    branch_id: UUID | None = None
    group_by: Literal["day", "month"] = "day"
    limit: int = Field(default=50, ge=1, le=100)
    after: UUID | None = None
