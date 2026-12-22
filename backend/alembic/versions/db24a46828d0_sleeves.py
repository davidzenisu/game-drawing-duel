"""sleeves

Sleeving a day's cards (#594): a seat that has every card of an album day
and its crowned heroes sleeves it once (`sleeve`), and a copy of each of
its cards goes into the sleeve (`card.sleeve_id`): it no longer trades or
goes in an army.

Revision ID: db24a46828d0
Revises: 59654b2e727f
Create Date: 2026-12-22 07:27:14.289674

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "db24a46828d0"
down_revision: str | Sequence[str] | None = "59654b2e727f"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "sleeve",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("sleeved_on", sa.Integer(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("seat_id", "day"),
        schema="game",
    )
    op.add_column(
        "card", sa.Column("sleeve_id", sa.Uuid(), nullable=True), schema="game"
    )
    op.create_index(
        op.f("ix_card_sleeve_id"), "card", ["sleeve_id"], unique=False, schema="game"
    )
    op.create_foreign_key(
        "card_sleeve_id_fkey",
        "card",
        "sleeve",
        ["sleeve_id"],
        ["id"],
        source_schema="game",
        referent_schema="game",
        ondelete="SET NULL",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_constraint("card_sleeve_id_fkey", "card", schema="game", type_="foreignkey")
    op.drop_index(op.f("ix_card_sleeve_id"), table_name="card", schema="game")
    op.drop_column("card", "sleeve_id", schema="game")
    op.drop_table("sleeve", schema="game")
