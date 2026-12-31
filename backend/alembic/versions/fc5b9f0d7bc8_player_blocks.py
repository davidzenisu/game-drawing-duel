"""player blocks

The players who blocked each other (#707).

Revision ID: fc5b9f0d7bc8
Revises: 6cad80e8f337
Create Date: 2026-12-31 08:59:57.897558

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "fc5b9f0d7bc8"
down_revision: str | Sequence[str] | None = "6cad80e8f337"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "player_block",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("blocker_id", sa.Uuid(), nullable=False),
        sa.Column("blocked_id", sa.Uuid(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(["blocked_id"], ["game.player.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["blocker_id"], ["game.player.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("blocker_id", "blocked_id"),
        schema="game",
    )
    op.create_index(
        op.f("ix_player_block_blocked_id"),
        "player_block",
        ["blocked_id"],
        unique=False,
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        op.f("ix_player_block_blocked_id"), table_name="player_block", schema="game"
    )
    op.drop_table("player_block", schema="game")
