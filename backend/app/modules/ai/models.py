from datetime import datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    ForeignKeyConstraint,
    Index,
    String,
    UniqueConstraint,
    func,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class AIConversation(Base):
    __tablename__ = "ai_conversations"
    __table_args__ = (UniqueConstraint("company_id", "id", "user_id"),)
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    title: Mapped[str] = mapped_column(String(80))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class AIMessage(Base):
    """One immutable question/answer turn; facts stay private to their author and scope."""

    __tablename__ = "ai_messages"
    __table_args__ = (
        UniqueConstraint("company_id", "user_id", "client_message_id"),
        ForeignKeyConstraint(
            ["company_id", "conversation_id", "user_id"],
            ["ai_conversations.company_id", "ai_conversations.id", "ai_conversations.user_id"],
        ),
        Index("ix_ai_messages_conversation", "company_id", "conversation_id", "created_at"),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    conversation_id: Mapped[UUID]
    client_message_id: Mapped[UUID]
    request_hash: Mapped[str] = mapped_column(String(64))
    scope_hash: Mapped[str] = mapped_column(String(64))
    question: Mapped[str] = mapped_column(String(3000))
    answer: Mapped[dict] = mapped_column(JSONB)
    provider: Mapped[str] = mapped_column(String(32))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())


class AIAction(Base):
    __tablename__ = "ai_action_proposals"
    __table_args__ = (
        UniqueConstraint("company_id", "id", "user_id"),
        UniqueConstraint("company_id", "user_id", "client_action_id"),
        ForeignKeyConstraint(
            ["company_id", "conversation_id", "user_id"],
            ["ai_conversations.company_id", "ai_conversations.id", "ai_conversations.user_id"],
        ),
        ForeignKeyConstraint(
            ["company_id", "operation_id"],
            ["business_operations.company_id", "business_operations.id"],
        ),
        CheckConstraint("kind IN ('DEBT_OPENING','EXPENSE')", name="kind"),
        CheckConstraint("status IN ('PENDING','EXECUTED','CANCELLED')", name="status"),
        CheckConstraint(
            "(status='EXECUTED' AND operation_id IS NOT NULL AND result IS NOT NULL) OR "
            "(status<>'EXECUTED' AND operation_id IS NULL AND result IS NULL)",
            name="execution",
        ),
    )
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid4)
    company_id: Mapped[UUID] = mapped_column(ForeignKey("companies.id"))
    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id"))
    conversation_id: Mapped[UUID | None]
    client_action_id: Mapped[UUID]
    kind: Mapped[str] = mapped_column(String(32))
    payload: Mapped[dict] = mapped_column(JSONB)
    payload_hash: Mapped[str] = mapped_column(String(64))
    request_hash: Mapped[str] = mapped_column(String(64))
    scope_hash: Mapped[str] = mapped_column(String(64))
    resource_versions: Mapped[dict] = mapped_column(JSONB)
    preview: Mapped[dict] = mapped_column(JSONB)
    status: Mapped[str] = mapped_column(String(16), server_default="PENDING")
    operation_id: Mapped[UUID | None]
    result: Mapped[dict | None] = mapped_column(JSONB(none_as_null=True))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
