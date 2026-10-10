from uuid import UUID

from pydantic import Field

from app.modules.auth.schemas import StrictInput
from app.modules.expenses.schemas import ExpenseCreate


class DocumentReview(StrictInput):
    version: int = Field(ge=1, strict=True)
    client_action_id: UUID
    expense: ExpenseCreate
