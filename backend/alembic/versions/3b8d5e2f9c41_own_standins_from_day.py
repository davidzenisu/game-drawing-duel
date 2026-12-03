"""own stand-ins from day

A player who wrote no challenger prompt draws the premade one standing in
for theirs the next day; only the prompts players wrote are handed round.
Games launched from now on do it from day 1 (set at launch). Running games
switch with today's prompts, whose drawers nobody has seen yet, so today's
drawings don't change: regular servers from today (UTC), test sessions from
their current day. Speed sessions running now keep handing the premade ones
round to their end, a few days away (null).

Revision ID: 3b8d5e2f9c41
Revises: 0e30e8f7a3d6
Create Date: 2026-12-03 10:00:00.000000

"""
from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = '3b8d5e2f9c41'
down_revision: str | Sequence[str] | None = '0e30e8f7a3d6'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column('server', sa.Column('own_standins_from_day', sa.Integer(), nullable=True), schema='game')
    # Day 1 is the launch day (UTC); today is the days since + 1.
    op.execute(
        """
        UPDATE game.server
        SET own_standins_from_day = (now() AT TIME ZONE 'UTC')::date
            - (launched_at AT TIME ZONE 'UTC')::date + 1
        WHERE launched_at IS NOT NULL AND NOT is_test AND mode = 'regular'
        """
    )
    op.execute(
        """
        UPDATE game.server
        SET own_standins_from_day = coalesce(test_day, 1)
        WHERE launched_at IS NOT NULL AND is_test
        """
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column('server', 'own_standins_from_day', schema='game')
