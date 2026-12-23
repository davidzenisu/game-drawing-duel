"""christmas hints

The prompt hints of the Christmas days (`app.rules.is_christmas`):
`theme_hint` rows of a pool of their own, not of a weekday theme.

Revision ID: c5d2e4f60718
Revises: db24a46828d0
Create Date: 2026-12-23 10:30:00.000000

"""

from collections.abc import Sequence
from datetime import UTC, datetime

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c5d2e4f60718"
down_revision: str | Sequence[str] | None = "db24a46828d0"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# A hint counts from the day after it was created: back-dated, so they count
# whenever this runs.
SEEDED_AT = datetime(2026, 12, 1, tzinfo=UTC)
# Description and premade title.
HINTS = (
    (
        "a challenger who still hasn't bought a single present",
        "Last-Minute Gift Hunter",
    ),
    ("a challenger untangling the fairy lights", "Untangler of the Fairy Lights"),
    ("a challenger who ate every cookie meant for Santa", "The Cookie Plate Bandit"),
    (
        "a challenger wearing the ugliest Christmas sweater",
        "Baron of the Itchy Sweater",
    ),
    ("a challenger who wraps presents terribly", "Sticky Tape Sorcerer"),
    (
        "a challenger hauling a tree that won't fit through the door",
        "Bearer of the Oversized Tree",
    ),
    ("a challenger singing carols off-key", "Caroller of the Wrong Note"),
    ("a challenger stuck in the chimney", "The One Stuck in the Chimney"),
    ("a challenger waiting under the mistletoe", "Mistletoe Ambusher"),
    ("a challenger who drank too much eggnog", "Admiral of the Eggnog Sea"),
    ("a challenger whose snowman looks better than they do", "Rival of the Snowman"),
    ("a challenger who is definitely on the naughty list", "Top of the Naughty List"),
    ("a challenger fighting the crowd at the Christmas market", "Mulled Wine Marauder"),
    (
        "a challenger leading the reindeer the wrong way",
        "Navigator of the Lost Reindeer",
    ),
    ("a challenger who hates Christmas", "Grump of the Silent Night"),
    (
        "a challenger who starts playing Christmas songs in October",
        "Herald of the Early Jingle",
    ),
    ("a challenger who baked four hundred cookies", "Warlord of the Cookie Tins"),
    ("a challenger working overtime in Santa's workshop", "Elf on Unpaid Overtime"),
    (
        "a challenger wearing reindeer antlers at the office party",
        "Antlered Legend of Accounting",
    ),
    ("a challenger visited by three ghosts in one night", "Host of the Three Ghosts"),
    ("a challenger too tall to be an elf", "The Two-Metre Elf"),
    ("a challenger trapped in a snow globe", "Captive of the Snow Globe"),
    ("a challenger riding a reindeer into battle", "Cavalry of the Red Nose"),
    (
        "a challenger pulling a candy cane from a stone",
        "Heir of the Candy Cane in the Stone",
    ),
    (
        "a challenger buried under an avalanche of presents",
        "Survivor of the Gift Avalanche",
    ),
    ("a challenger fighting the angel for the top of the tree", "Usurper of the Star"),
    ("a challenger who turns into a tree at full moon", "The Were-Fir"),
    ("a challenger jousting with giant candy canes", "Peppermint Jouster"),
    ("a challenger leading the elves on strike", "Union Boss of the Elves"),
    ("a challenger with a candy cane for a pirate hook", "Captain Peppermint Hook"),
    (
        "a challenger living in a treehouse in a Christmas tree",
        "Squatter of the Spruce",
    ),
    ("a challenger jumping out of a giant present", "The Surprise Inside"),
    ("a challenger whose present is ticking", "Defuser of the Ticking Gift"),
    (
        "a challenger who has waited under the mistletoe since last year",
        "Cobwebbed Romantic",
    ),
)

theme_hint = sa.table(
    "theme_hint",
    sa.column("theme", sa.String),
    sa.column("text", sa.Text),
    sa.column("premade_title", sa.String),
    sa.column("created_at", sa.DateTime(timezone=True)),
    schema="game",
)


def upgrade() -> None:
    """Upgrade schema."""
    op.bulk_insert(
        theme_hint,
        [
            {
                "theme": "christmas",
                "text": text,
                "premade_title": title,
                "created_at": SEEDED_AT,
            }
            for text, title in HINTS
        ],
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.execute(theme_hint.delete().where(theme_hint.c.theme == "christmas"))
