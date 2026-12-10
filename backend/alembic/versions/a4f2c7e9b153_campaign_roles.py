"""campaign roles

What a week's campaign world made of each of its challengers (#505):
`character.campaign_role` is "boss" (a stage's boss), "enemy" (another
challenger it fights) or "dud" (one it doesn't fight); none for its crowned
ones. Filled here for the worlds generated before, from their frozen data:
their bosses stay the ones they were generated with (their last fights'
first challengers).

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
    op.add_column(
        "character",
        sa.Column("campaign_role", sa.String(length=10), nullable=True),
        schema="game",
    )
    backfill(op.get_bind())


def backfill(bind: sa.Connection) -> None:
    """Marks the challengers of every world there is with their roles."""
    worlds = bind.execute(sa.text("SELECT server_id, data FROM game.campaign_world"))
    for server_id, data in worlds.all():
        if isinstance(data, str):
            data = json.loads(data)
        for id, role in roles(data).items():
            bind.execute(
                sa.text(
                    "UPDATE game.character SET campaign_role = :role "
                    "WHERE id = CAST(:id AS uuid) AND server_id = :server_id"
                ),
                {"role": role, "id": id, "server_id": server_id},
            )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("character", "campaign_role", schema="game")
