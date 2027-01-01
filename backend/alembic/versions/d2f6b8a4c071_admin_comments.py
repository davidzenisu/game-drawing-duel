"""admin comments

Comments on suggestions by server admins: marked as theirs, and written
without a seat on the server (#724).

Revision ID: d2f6b8a4c071
Revises: eec09251fa5f
Create Date: 2027-01-01 10:05:21.604118

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "d2f6b8a4c071"
down_revision: str | Sequence[str] | None = "eec09251fa5f"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "suggestion_comment",
        sa.Column("author_player_id", sa.Uuid(), nullable=True),
        schema="game",
    )
    op.add_column(
        "suggestion_comment",
        sa.Column(
            "by_admin", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        schema="game",
    )
    op.alter_column(
        "suggestion_comment",
        "author_seat_id",
        existing_type=sa.Uuid(),
        nullable=True,
        schema="game",
    )
    op.create_index(
        op.f("ix_suggestion_comment_author_player_id"),
        "suggestion_comment",
        ["author_player_id"],
        unique=False,
        schema="game",
    )
    op.create_foreign_key(
        op.f("suggestion_comment_author_player_id_fkey"),
        "suggestion_comment",
        "player",
        ["author_player_id"],
        ["id"],
        source_schema="game",
        referent_schema="game",
        ondelete="CASCADE",
    )


def downgrade() -> None:
    """Downgrade schema."""
    # Comments without a seat can't be kept: the column needs one again.
    op.execute("DELETE FROM game.suggestion_comment WHERE author_seat_id IS NULL")
    op.drop_constraint(
        op.f("suggestion_comment_author_player_id_fkey"),
        "suggestion_comment",
        schema="game",
        type_="foreignkey",
    )
    op.drop_index(
        op.f("ix_suggestion_comment_author_player_id"),
        table_name="suggestion_comment",
        schema="game",
    )
    op.alter_column(
        "suggestion_comment",
        "author_seat_id",
        existing_type=sa.Uuid(),
        nullable=False,
        schema="game",
    )
    op.drop_column("suggestion_comment", "by_admin", schema="game")
    op.drop_column("suggestion_comment", "author_player_id", schema="game")
