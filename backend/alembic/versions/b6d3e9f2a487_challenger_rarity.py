"""challenger rarity

A challenger is now saved as a "challenger" until its week's finale or
Arena crowns it (#513), not as a hero. The challengers saved as heroes
before that were never crowned, and that no campaign world gave a role
yet, become challengers here: the ones out of the gacha pool (no setup
drawing, weekly hero or Arena winner) still saved as "hero".

Revision ID: b6d3e9f2a487
Revises: e8b4d2a6c719
Create Date: 2026-12-11 12:00:00.000000

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "b6d3e9f2a487"
down_revision: str | Sequence[str] | None = "e8b4d2a6c719"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.execute(
        "UPDATE game.character SET rarity = 'challenger' "
        "WHERE rarity = 'hero' AND assignment_id IS NULL "
        "AND id NOT IN (SELECT character_id FROM game.weekly_hero "
        "WHERE character_id IS NOT NULL) "
        "AND id NOT IN (SELECT character_id FROM game.arena_hero "
        "WHERE character_id IS NOT NULL)"
    )


def downgrade() -> None:
    """Downgrade schema."""
    # The older code saved challengers as heroes.
    op.execute("UPDATE game.character SET rarity = 'hero' WHERE rarity = 'challenger'")
