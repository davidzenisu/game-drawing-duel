"""suggestion comments

Players' comments on the suggestions of their server's feedback board
(#563).

Revision ID: d4bd732ffcb4
Revises: ef6f64415289
Create Date: 2026-12-18 15:19:16.975495

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "d4bd732ffcb4"
down_revision: str | Sequence[str] | None = "ef6f64415289"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "suggestion_comment",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("suggestion_id", sa.Uuid(), nullable=False),
        sa.Column("author_seat_id", sa.Uuid(), nullable=False),
        sa.Column("text", sa.String(length=500), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["author_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["suggestion_id"], ["game.suggestion.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        schema="game",
    )
    op.create_index(
        op.f("ix_suggestion_comment_author_seat_id"),
        "suggestion_comment",
        ["author_seat_id"],
        unique=False,
        schema="game",
    )
    op.create_index(
        op.f("ix_suggestion_comment_suggestion_id"),
        "suggestion_comment",
        ["suggestion_id"],
        unique=False,
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        op.f("ix_suggestion_comment_suggestion_id"),
        table_name="suggestion_comment",
        schema="game",
    )
    op.drop_index(
        op.f("ix_suggestion_comment_author_seat_id"),
        table_name="suggestion_comment",
        schema="game",
    )
    op.drop_table("suggestion_comment", schema="game")
