from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Integer,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class Document(Base):
    __tablename__ = "documents"
    __table_args__ = (
        UniqueConstraint("company_id", "user_id", "client_upload_id"),
        UniqueConstraint("company_id", "source_hash"),
        UniqueConstraint("company_id", "stored_hash"),
        ForeignKeyConstraint(["company_id", "branch_id"], ["branches.company_id", "branches.id"]),
        ForeignKeyConstraint(
            ["company_id", "action_id", "user_id"],
            [
                "ai_action_proposals.company_id",
                "ai_action_proposals.id",
                "ai_action_proposals.user_id",
            ],
        ),
        CheckConstraint("file_size>0 AND file_size<=16777216 AND version>=1", name="size_version"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    branch_id: Mapped[UUID]
    client_upload_id: Mapped[UUID]
    source_hash: Mapped[str] = mapped_column(String(64))
    stored_hash: Mapped[str] = mapped_column(String(64))
    file_size: Mapped[int] = mapped_column(Integer)
    provider: Mapped[str] = mapped_column(String(32))
    extraction: Mapped[dict] = mapped_column(JSONB)
    action_id: Mapped[UUID | None]
    version: Mapped[int] = mapped_column(Integer, server_default="1")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
