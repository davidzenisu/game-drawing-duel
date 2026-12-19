"""medal packs

A stage's medal pack (#574): every card remembers the pack it came in
(`card.pack`), "daily" for every card so far, so a daily pack opens once a
day and a stage's medal pack once.

Revision ID: 59654b2e727f
Revises: b38f56927bb4
Create Date: 2026-12-19 12:12:03.030150

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "59654b2e727f"
down_revision: str | Sequence[str] | None = "b38f56927bb4"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "card",
        sa.Column("pack", sa.String(length=32), server_default="daily", nullable=False),
        schema="game",
    )
    op.drop_constraint(
        op.f("card_seat_id_day_slot_key"), "card", schema="game", type_="unique"
    )
    op.create_unique_constraint(
        "card_seat_id_pack_day_slot_key",
        "card",
        ["seat_id", "pack", "day", "slot"],
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    # Medal packs' cards go, as they could clash with a daily pack's.
    op.execute("DELETE FROM game.card WHERE pack <> 'daily'")
    op.drop_constraint(
        "card_seat_id_pack_day_slot_key", "card", schema="game", type_="unique"
    )
    op.create_unique_constraint(
        op.f("card_seat_id_day_slot_key"),
        "card",
        ["seat_id", "day", "slot"],
        schema="game",
    )
    op.drop_column("card", "pack", schema="game")
