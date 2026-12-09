"""one more fights

After winning their daily fight, a player may risk it on One more fight
against another of the day's challengers (#474): a seat can have several
fights a day, counted by `one_more` (0 for the day's own), with the
rewards of a chain's wins `held` until it ends, `one_more_accepted` once
the owner accepted the next One more, and `forfeited` for wins a lost One
more turned into losses. Earlier fights are each the day's own.

Revision ID: b7e3f9a1c406
Revises: c5d8e2f1a347
Create Date: 2026-12-09 20:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "b7e3f9a1c406"
down_revision: str | Sequence[str] | None = "c5d8e2f1a347"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "fight",
        sa.Column("one_more", sa.Integer(), server_default="0", nullable=False),
        schema="game",
    )
    op.add_column(
        "fight",
        sa.Column("held", sa.Boolean(), server_default=sa.text("false"), nullable=False),
        schema="game",
    )
    op.add_column(
        "fight",
        sa.Column(
            "one_more_accepted",
            sa.Boolean(),
            server_default=sa.text("false"),
            nullable=False,
        ),
        schema="game",
    )
    op.add_column(
        "fight",
        sa.Column(
            "forfeited", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        schema="game",
    )
    op.drop_constraint("fight_owner_seat_id_day_key", "fight", schema="game", type_="unique")
    op.create_unique_constraint(
        "fight_owner_seat_id_day_one_more_key",
        "fight",
        ["owner_seat_id", "day", "one_more"],
        schema="game",
    )


def downgrade() -> None:
    """Downgrade schema."""
    # Keeps each day's own fight, as before.
    op.execute("delete from game.fight where one_more > 0")
    op.drop_constraint(
        "fight_owner_seat_id_day_one_more_key", "fight", schema="game", type_="unique"
    )
    op.create_unique_constraint(
        "fight_owner_seat_id_day_key", "fight", ["owner_seat_id", "day"], schema="game"
    )
    op.drop_column("fight", "forfeited", schema="game")
    op.drop_column("fight", "one_more_accepted", schema="game")
    op.drop_column("fight", "held", schema="game")
    op.drop_column("fight", "one_more", schema="game")
