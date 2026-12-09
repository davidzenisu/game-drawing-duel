"""surrendered fights

Whether the owner gave up a fight instead of picking fighters (#489): it has
no fighters, and the challenger wins it. Earlier fights weren't given up.

Revision ID: c5d8e2f1a347
Revises: abeec70f71ef
Create Date: 2026-12-09 10:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c5d8e2f1a347"
down_revision: str | Sequence[str] | None = "abeec70f71ef"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "fight",
        sa.Column(
            "surrendered", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("fight", "surrendered", schema="game")
