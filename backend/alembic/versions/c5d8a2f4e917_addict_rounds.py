"""addict rounds

The Addict streak starts over every 4 weeks and is now stored for every
day, not only the days a walk back passed: the stored streaks were worked
out across those rounds, so they're dropped and worked out afresh on the
next request.

Revision ID: c5d8a2f4e917
Revises: b7e3f9a1c406
Create Date: 2026-12-10 12:00:00.000000

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c5d8a2f4e917"
down_revision: str | Sequence[str] | None = "b7e3f9a1c406"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.execute("DELETE FROM game.busy_streak_day")


def downgrade() -> None:
    """Downgrade schema."""
    # The older code works them out again the same way, without rounds.
    op.execute("DELETE FROM game.busy_streak_day")
