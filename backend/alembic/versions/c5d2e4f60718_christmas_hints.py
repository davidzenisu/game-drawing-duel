"""christmas hints

The prompt hints of the Christmas days (`app.rules.is_christmas`), four days'
worth for a full server. They're `theme_hint` rows of a pool of their own,
not of a weekday theme.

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
    ("a challenger who burnt the Christmas roast", "Roaster of the Charred Goose"),
    ("a challenger singing carols off-key", "Caroller of the Wrong Note"),
    (
        "a challenger shaking the presents to guess what's inside",
        "Shaker of the Sealed Box",
    ),
    ("a challenger stuck in the chimney", "The One Stuck in the Chimney"),
    (
        "a challenger who opened the whole advent calendar at once",
        "Advent Calendar Raider",
    ),
    ("a challenger waiting under the mistletoe", "Mistletoe Ambusher"),
    ("a challenger surviving the family dinner", "Survivor of the Second Helping"),
    ("a challenger who drank too much eggnog", "Admiral of the Eggnog Sea"),
    ("a challenger building a crooked gingerbread house", "Gingerbread Architect"),
    ("a challenger who got socks again", "Heir to the Eternal Socks"),
    ("a challenger whose snowman looks better than they do", "Rival of the Snowman"),
    (
        "a challenger driving home for Christmas in a traffic jam",
        "Sleigh Driver of Lane Three",
    ),
    (
        "a challenger who has watched the same Christmas movie ten times",
        "Keeper of the Holiday Rerun",
    ),
    ("a challenger guarding the last mince pie", "Guardian of the Last Mince Pie"),
    ("a challenger defending the tree from the cat", "Bauble Bodyguard"),
    ("a challenger dressed up as Santa for the kids", "Santa of the Slipping Beard"),
    ("a challenger who is definitely on the naughty list", "Top of the Naughty List"),
    ("a challenger re-gifting last year's present", "Regifter of the Scented Candle"),
    ("a challenger fighting the crowd at the Christmas market", "Mulled Wine Marauder"),
    ("a challenger pretending to love their gift", "Actor of the Grateful Smile"),
    (
        "a challenger whose house lights can be seen from space",
        "Lord of the Blinking Roof",
    ),
    ("a challenger napping after Christmas lunch", "The Turkey Coma King"),
    (
        "a challenger cheating at the family board game night",
        "Cheat of the Holiday Game Night",
    ),
    ("a challenger finding pine needles everywhere", "Sweeper of the Pine Needles"),
    ("a challenger assembling a toy without the manual", "Elf of the Missing Screw"),
    ("a challenger who asks Santa for far too much", "Author of the Endless Wish List"),
    (
        "a challenger leading the reindeer the wrong way",
        "Navigator of the Lost Reindeer",
    ),
    ("a challenger who sneaks a peek at midnight", "Midnight Present Peeker"),
    ("a challenger queuing to return their gifts", "Knight of the Gift Receipt"),
    (
        "a challenger eating leftovers for the third day in a row",
        "Lord of the Leftovers",
    ),
    ("a challenger hiding from the visiting relatives", "Hermit of the Guest Bathroom"),
    ("a challenger who takes Secret Santa far too seriously", "Secret Santa Spymaster"),
    ("a challenger catching snowflakes with their tongue", "Snowflake Sommelier"),
    ("a challenger decorating everything that stands still", "Tinsel Tyrant"),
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
