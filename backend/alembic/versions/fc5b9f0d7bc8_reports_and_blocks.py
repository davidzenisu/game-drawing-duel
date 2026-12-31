"""reports and blocks

Reports of drawings, messages, suggestions, comments and players, the
players who blocked each other, and when a drawing was removed (#707).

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
    op.create_table(
        "report",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("reporter_seat_id", sa.Uuid(), nullable=False),
        sa.Column("author_seat_id", sa.Uuid(), nullable=False),
        sa.Column("kind", sa.String(length=12), nullable=False),
        sa.Column("content_id", sa.Uuid(), nullable=False),
        sa.Column("text", sa.Text(), nullable=False),
        sa.Column("reason", sa.String(length=500), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("decision", sa.String(length=10), nullable=True),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["author_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["reporter_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        schema="game",
    )
    op.create_index(
        op.f("ix_report_author_seat_id"),
        "report",
        ["author_seat_id"],
        unique=False,
        schema="game",
    )
    op.create_index(
        "ix_report_content_id", "report", ["content_id"], unique=False, schema="game"
    )
    op.create_index(
        op.f("ix_report_reporter_seat_id"),
        "report",
        ["reporter_seat_id"],
        unique=False,
        schema="game",
    )
    op.create_index(
        op.f("ix_report_server_id"),
        "report",
        ["server_id"],
        unique=False,
        schema="game",
    )
    op.add_column(
        "character",
        sa.Column("removed_at", sa.DateTime(timezone=True), nullable=True),
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("character", "removed_at", schema="game")
    op.drop_index(op.f("ix_report_server_id"), table_name="report", schema="game")
    op.drop_index(
        op.f("ix_report_reporter_seat_id"), table_name="report", schema="game"
    )
    op.drop_index("ix_report_content_id", table_name="report", schema="game")
    op.drop_index(op.f("ix_report_author_seat_id"), table_name="report", schema="game")
    op.drop_table("report", schema="game")
    op.drop_index(
        op.f("ix_player_block_blocked_id"), table_name="player_block", schema="game"
    )
    op.drop_table("player_block", schema="game")
