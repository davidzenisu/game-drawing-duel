"""drop shuffled from day

Who draws whose prompt, and who boosts and fights whose challenger, are
handed round at random every day on every server: the roster order of the
days before `shuffled_from_day` is no longer needed, since the prompt each
challenger was drawn from and what everyone boosted and fought are stored
(#434).

Revision ID: 500ea0d05aeb
Revises: 690649c20a3b
Create Date: 2026-12-05 13:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "500ea0d05aeb"
down_revision: str | Sequence[str] | None = "690649c20a3b"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.drop_column("server", "shuffled_from_day", schema="game")


def downgrade() -> None:
    """Downgrade schema."""
    op.add_column(
        "server",
        sa.Column("shuffled_from_day", sa.Integer(), nullable=True),
        schema="game",
    )
    # Every day shuffled, as now.
    op.execute(
        "UPDATE game.server SET shuffled_from_day = 1 WHERE launched_at IS NOT NULL"
    )
