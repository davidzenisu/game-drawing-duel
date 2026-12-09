"""one more fights

A seat can have One more fights after a win (#474): `one_more` counts them,
`held` marks wins whose rewards wait, `one_more_accepted` a One more that
must be fought, `forfeited` wins lost on a later one.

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
