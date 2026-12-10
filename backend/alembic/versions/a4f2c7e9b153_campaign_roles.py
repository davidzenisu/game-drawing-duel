"""campaign roles

What a week's campaign world made of each of its challengers (#505) is kept
in their rarity, in place of the "hero" they were saved as: "boss" (a
stage's boss), "enemy" (another challenger it fights) or "dud" (one it
doesn't fight). Crowned ones keep their real rarity. Filled here for the
worlds generated before, from their frozen data: their bosses stay the ones
they were generated with (their last fights' first challengers).

Revision ID: a4f2c7e9b153
Revises: c5d8a2f4e917
Create Date: 2026-12-10 14:00:00.000000

"""

import json
from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "a4f2c7e9b153"
down_revision: str | Sequence[str] | None = "c5d8a2f4e917"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

ROLES = ("boss", "enemy", "dud")


def roles(data: dict) -> dict[str, str]:
    """A world's roles by character id, as `app.campaign.roles` gives them
    (copied, so this migration doesn't change with the app)."""
    result = {id: "dud" for id in data["foes"]}
    for stage in data["stages"]:
        for fight in stage["fights"]:
            for id in fight:
                if result.get(id) != "boss":
                    result[id] = "enemy"
    for stage in data["stages"]:
        if stage["fights"]:
            result[stage["fights"][-1][0]] = "boss"
    return result


def upgrade() -> None:
    """Upgrade schema."""
    backfill(op.get_bind())


def backfill(bind: sa.Connection) -> None:
    """Marks the challengers of every world there is with their roles: only
    the ones out of the gacha pool (no setup drawing, weekly hero or Arena
    winner), whose rarity is the "hero" they were saved as."""
    worlds = bind.execute(sa.text("SELECT server_id, data FROM game.campaign_world"))
    for server_id, data in worlds.all():
        if isinstance(data, str):
            data = json.loads(data)
        for id, role in roles(data).items():
            bind.execute(
                sa.text(
                    "UPDATE game.character SET rarity = :role "
                    "WHERE id = CAST(:id AS uuid) AND server_id = :server_id "
                    "AND assignment_id IS NULL "
                    "AND id NOT IN (SELECT character_id FROM game.weekly_hero "
                    "WHERE character_id IS NOT NULL) "
                    "AND id NOT IN (SELECT character_id FROM game.arena_hero "
                    "WHERE character_id IS NOT NULL)"
                ),
                {"role": role, "id": id, "server_id": server_id},
            )


def downgrade() -> None:
    """Downgrade schema."""
    # The older code knows no roles: they're the heroes they were saved as.
    op.execute(
        "UPDATE game.character SET rarity = 'hero' "
        "WHERE rarity IN ('boss', 'enemy', 'dud')"
    )
