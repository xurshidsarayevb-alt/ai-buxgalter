from datetime import date
from decimal import Decimal
from typing import Annotated, Literal
from uuid import UUID

from pydantic import Field, StringConstraints, field_validator, model_validator

from app.modules.auth.schemas import StrictInput
from app.modules.debts.schemas import DebtOpeningCreate
from app.modules.expenses.schemas import ExpenseCreate

ToolName = Literal[
    "get_sales_summary",
    "get_profit_summary",
    "get_inventory_status",
    "get_customer_debts",
    "get_expense_analysis",
    "get_cash_flow",
    "get_top_products",
    "compare_periods",
    "get_stock_forecast",
    "propose_debt",
    "help",
]


class ToolPlan(StrictInput):
    tool: ToolName
    date_from: date | None = None
    date_to: date | None = None
    comparison_from: date | None = None
    comparison_to: date | None = None
    party_name: str | None = Field(default=None, max_length=160)
    amount: str | None = Field(default=None, pattern=r"^[0-9]{1,16}(\.[0-9]{1,2})?$")
    debt_type: Literal["RECEIVABLE", "PAYABLE"] | None = None
    due_date: date | None = None

    @model_validator(mode="after")
    def valid_command(self):
        if self.tool == "propose_debt" and (
            not self.party_name
            or not self.party_name.strip()
            or not self.amount
            or Decimal(self.amount) <= 0
            or not self.debt_type
        ):
            raise ValueError("A debt proposal requires a party, positive amount and type")
        return self


class ChatInput(StrictInput):
    message: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=3000)]
    client_message_id: UUID
    conversation_id: UUID | None = None
    branch_id: UUID | None = None
    locale: Literal["uz", "ru"] = "uz"


class DebtProposal(StrictInput):
    kind: Literal["DEBT_OPENING"]
    payload: DebtOpeningCreate


class ExpenseProposal(StrictInput):
    kind: Literal["EXPENSE"]
    payload: ExpenseCreate


Proposal = Annotated[DebtProposal | ExpenseProposal, Field(discriminator="kind")]


class ActionInput(StrictInput):
    command: Proposal
    client_action_id: UUID
    conversation_id: UUID | None = None


class ConfirmInput(StrictInput):
    confirmed: Literal[True]
    payload_hash: str = Field(pattern=r"^[a-f0-9]{64}$")

    @field_validator("confirmed", mode="before")
    @classmethod
    def literal_confirmation(cls, value):
        if value is not True:
            raise ValueError("Tasdiq true bo‘lishi kerak")
        return value
