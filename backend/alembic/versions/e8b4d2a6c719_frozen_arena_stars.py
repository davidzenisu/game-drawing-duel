"""frozen arena stars

A world's Arena stars now go by rank among its challengers and are frozen
with it, per foe, as `arena_stars` in its data (#509). The worlds generated
before only froze their challengers' ratings and got their stars from the
share of the Arena's votes: they're given those stars here, so they keep
them and every world is read the same way.

Revision ID: e8b4d2a6c719
Revises: a4f2c7e9b153
Create Date: 2026-12-11 09:00:00.000000

"""

import json
from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "e8b4d2a6c719"
down_revision: str | Sequence[str] | None = "a4f2c7e9b153"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# Before #509: a challenger that beat an average drawing at least this often
# in the Arena got these extra stars (best first).
FAVOURITES = ((0.85, 2), (0.70, 1))


def share_stars(rating: float | None) -> int:
    """The extra stars a challenger with Arena `rating` got before #509."""
    if rating is None:
        return 0
    share = rating / (rating + 1)
    return next((stars for at_least, stars in FAVOURITES if share >= at_least), 0)


def upgrade() -> None:
    """Upgrade schema."""
    backfill(op.get_bind())


def backfill(bind: sa.Connection) -> None:
    """Gives every foe of every world without Arena stars of its own the
    ones it had."""
    worlds = bind.execute(sa.text("SELECT id, data FROM game.campaign_world"))
    for id, data in worlds.all():
        if isinstance(data, str):
            data = json.loads(data)
        missing = [f for f in data["foes"].values() if "arena_stars" not in f]
        if not missing:
            continue
        for f in missing:
            f["arena_stars"] = share_stars(f["rating"])
        bind.execute(
            sa.text(
                "UPDATE game.campaign_world SET data = CAST(:data AS json) WHERE id = :id"
            ),
            {"data": json.dumps(data), "id": id},
        )


def downgrade() -> None:
    """Downgrade schema."""
    # Nothing to undo: the older code doesn't read the Arena stars, and
    # works the same ones out from the ratings again.
