"""victory stars

The stars a fight pays its winner: the difference between both sides, at
most 5. Null for fights decided before, which pay the challenger's stars.

Revision ID: c6e1f0a8d352
Revises: b3414ebc7e71
Create Date: 2026-12-17 10:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c6e1f0a8d352"
down_revision: str | Sequence[str] | None = "b3414ebc7e71"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "fight", sa.Column("victory_stars", sa.Integer(), nullable=True), schema="game"
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("fight", "victory_stars", schema="game")
