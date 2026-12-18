"""stored prompts

The premade prompts standing in for the ones nobody wrote are stored as
challenger prompts (`premade`) once their day is over, and every challenger
links to the prompt it was drawn from (`character.prompt_id`), so later rule
changes never change what was drawn (#431).

Fills both for what was played so far with the app's own code
(`app.prompt_links`): the hand-out is seeded Python randomness, which SQL
can't work out. A fresh database has nothing to fill.

Revision ID: 690649c20a3b
Revises: 3bd3a39a84ce
Create Date: 2026-12-05 12:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from sqlalchemy.orm import Session

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "690649c20a3b"
down_revision: str | Sequence[str] | None = "3bd3a39a84ce"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "challenger_prompt",
        sa.Column(
            "premade", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        schema="game",
    )
    op.add_column(
        "character", sa.Column("prompt_id", sa.Uuid(), nullable=True), schema="game"
    )
    op.create_index(
        op.f("ix_character_prompt_id"),
        "character",
        ["prompt_id"],
        unique=False,
        schema="game",
    )
    op.create_foreign_key(
        "character_prompt_id_fkey",
        "character",
        "challenger_prompt",
        ["prompt_id"],
        ["id"],
        source_schema="game",
        referent_schema="game",
        ondelete="SET NULL",
    )

    from app import prompt_links

    # Inside the migration's transaction: its commits only end savepoints.
    with Session(
        bind=op.get_bind(), join_transaction_mode="create_savepoint"
    ) as session:
        prompt_links.store_all(session)


def downgrade() -> None:
    """Downgrade schema."""
    op.execute("DELETE FROM game.challenger_prompt WHERE premade")
    op.drop_constraint(
        "character_prompt_id_fkey", "character", schema="game", type_="foreignkey"
    )
    op.drop_index(op.f("ix_character_prompt_id"), table_name="character", schema="game")
    op.drop_column("character", "prompt_id", schema="game")
    op.drop_column("challenger_prompt", "premade", schema="game")
