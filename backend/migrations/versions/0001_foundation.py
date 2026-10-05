"""Establish a migration baseline without inventing business tables.

Revision ID: 0001_foundation
"""

revision = "0001_foundation"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    """Alembic itself creates and stamps the alembic_version table."""


def downgrade() -> None:
    """No domain schema exists yet; Alembic removes the revision stamp."""
