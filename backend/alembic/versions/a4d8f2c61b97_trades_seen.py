"""trades seen

When the player who put up a trade saw that it was accepted (#641): the
notification board shows those not seen yet. The trades accepted before
count as seen, so nobody gets old news.

Revision ID: a4d8f2c61b97
Revises: e7a3c1b8d502
Create Date: 2026-12-24 16:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "a4d8f2c61b97"
down_revision: str | Sequence[str] | None = "e7a3c1b8d502"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "trade",
        sa.Column("seen_at", sa.DateTime(timezone=True), nullable=True),
        schema="game",
    )
    op.execute("UPDATE game.trade SET seen_at = now() WHERE status = 'accepted'")


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("trade", "seen_at", schema="game")
