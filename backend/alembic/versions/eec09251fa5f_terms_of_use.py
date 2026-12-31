"""terms of use

Which version of the terms of use a player accepted, and when (#707).

Revision ID: eec09251fa5f
Revises: a41d7c0e93b6
Create Date: 2026-12-31 12:04:45.825102

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "eec09251fa5f"
down_revision: str | Sequence[str] | None = "a41d7c0e93b6"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "player", sa.Column("terms_version", sa.Integer(), nullable=True), schema="game"
    )
    op.add_column(
        "player",
        sa.Column("terms_accepted_at", sa.DateTime(timezone=True), nullable=True),
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("player", "terms_accepted_at", schema="game")
    op.drop_column("player", "terms_version", schema="game")
