"""arena results

The rankings of decided Arenas (`app.arena.results`), stored the first
time they're asked for (#628): a row per challenger in everyone's (without
a seat) and in each player's own. The album and the Arena's ranking read
them instead of all of the Arena's votes.

Revision ID: e7a3c1b8d502
Revises: c5d2e4f60718
Create Date: 2026-12-24 08:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "e7a3c1b8d502"
down_revision: str | Sequence[str] | None = "c5d2e4f60718"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "arena_result",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("week", sa.Integer(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=True),
        sa.Column("character_id", sa.Uuid(), nullable=False),
        sa.Column("place", sa.Integer(), nullable=False),
        sa.Column("rating", sa.Float(), nullable=False),
        sa.Column("score", sa.Float(), nullable=False),
        sa.Column("matchups", sa.Integer(), nullable=False),
        sa.Column("opponents", sa.Float(), nullable=True),
        sa.Column(
            "stored_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["character_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "server_id",
            "week",
            "seat_id",
            "character_id",
            postgresql_nulls_not_distinct=True,
        ),
        schema="game",
    )
    op.create_index(
        op.f("ix_arena_result_character_id"),
        "arena_result",
        ["character_id"],
        unique=False,
        schema="game",
    )
    op.create_index(
        op.f("ix_arena_result_seat_id"),
        "arena_result",
        ["seat_id"],
        unique=False,
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        op.f("ix_arena_result_seat_id"), table_name="arena_result", schema="game"
    )
    op.drop_index(
        op.f("ix_arena_result_character_id"), table_name="arena_result", schema="game"
    )
    op.drop_table("arena_result", schema="game")
