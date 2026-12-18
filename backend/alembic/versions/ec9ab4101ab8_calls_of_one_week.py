"""calls of one week

An army now takes only cards of its hero's week (#558): the calls to arms
nobody answered yet go, so they're drawn again under that rule, each one
answerable with its own week's cards (`app.armies.settle`, on the next visit
to the Trading Post). Answered ones stay, with their recruits and cards.

Revision ID: ec9ab4101ab8
Revises: ad9abecced5a
Create Date: 2026-12-18 11:34:55.707260

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "ec9ab4101ab8"
down_revision: str | Sequence[str] | None = "ad9abecced5a"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.execute(
        """
        DELETE FROM game.call_to_arms c
        WHERE NOT EXISTS (SELECT 1 FROM game.recruit r WHERE r.call_id = c.id)
        """
    )


def downgrade() -> None:
    """Downgrade schema."""
    # The deleted calls can't come back; they're drawn again on demand.
