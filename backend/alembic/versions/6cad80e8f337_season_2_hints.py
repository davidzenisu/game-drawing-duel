"""season 2 hints

The prompt hints of season 2's seven themes (`app.rules.SEASON_THEMES`): 14
`theme_hint` rows each, written so none repeats one of season 1's.

Revision ID: 6cad80e8f337
Revises: a4d8f2c61b97
Create Date: 2026-12-26 12:00:00.000000

"""

from collections.abc import Sequence
from datetime import UTC, datetime

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "6cad80e8f337"
down_revision: str | Sequence[str] | None = "a4d8f2c61b97"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# A hint counts from the day after it was created: back-dated, so they count
# whenever this runs.
SEEDED_AT = datetime(2026, 12, 1, tzinfo=UTC)
# By theme: description and premade title.
HINTS = {
    "sunken": (
        (
            "a challenger sitting next to a dripping wet dog on the train",
            "Companion of the Soggy Dog",
        ),
        ("a challenger who takes forever in the shower", "Lord of the Endless Shower"),
        ("a challenger tapping on the aquarium glass", "Tapper of the Aquarium Glass"),
        (
            "a challenger catching drips from a leaking roof",
            "Keeper of the Bucket Brigade",
        ),
        ("a challenger mopping the kitchen floor", "Mop Knight of the Kitchen Tiles"),
        ("a challenger at swimming lessons", "Armband Champion of Lane Three"),
        ("a challenger who forgot their umbrella", "Umbrella-less Sea Wanderer"),
        ("a challenger splashing through puddles", "Puddle Kraken"),
        ("a challenger unblocking the sink", "Plunger Lord of the Clogged Sink"),
        ("a challenger snoozing the alarm five times", "Five-Snooze Siren of the Deep"),
        ("a challenger who spills coffee on their keyboard", "Drowner of the Keyboard"),
        (
            "a challenger guarding the office water cooler",
            "Guardian of the Water Cooler",
        ),
        ("a challenger stuck in a car wash", "Captain of the Car Wash"),
        ("a challenger who cries at every film", "Tide of Tears"),
    ),
    "bazaar": (
        ("a challenger queueing at the supermarket", "Sultan of the Express Lane"),
        ("a challenger waiting all day for a parcel", "Watcher of the Tracking Number"),
        (
            "a challenger hunting bargains at a flea market",
            "Flea Market Treasure Hunter",
        ),
        ("a challenger trying on every hat in the shop", "Sultan of a Hundred Hats"),
        ("a challenger who forgot their water bottle", "Parched Pilgrim"),
        ("a challenger who can't resist a sale", "Duke of Three-for-Two Deals"),
        ("a challenger returning an online order", "Caravan of Returns"),
        (
            "a challenger pushing a trolley that pulls to the left",
            "Driver of the Wonky Trolley",
        ),
        ("a challenger comparing prices on their phone", "Oracle of Price Comparisons"),
        ("a challenger collecting loyalty points", "Collector of Stamp Cards"),
        ("a challenger selling old stuff online", "Bazaar Baron of Old Junk"),
        ("a challenger lost in a shopping mall", "Nomad of the Shopping Mall"),
        ("a challenger who tries every free sample", "Taster of Every Free Sample"),
        (
            "a challenger whose card got declined at the till",
            "Caliph of the Declined Card",
        ),
    ),
    "swamp": (
        (
            "a challenger with a sponge that should have been thrown out months ago",
            "Keeper of the Ancient Sponge",
        ),
        (
            "a challenger feeding their sourdough starter",
            "Keeper of the Sourdough Beast",
        ),
        ("a challenger turning the compost", "Compost Shaman"),
        ("a challenger whose shoes squelch all day", "Squelcher of the Soggy Shoes"),
        (
            "a challenger scrubbing mould off the shower tiles",
            "Mould Slayer of the Shower Tiles",
        ),
        ("a challenger with a cold in the middle of the week", "Sniffling Swamp Toad"),
        ("a challenger in a midweek slump", "Slow Ooze of Hump Day"),
        (
            "a challenger with a fridge full of fermenting jars",
            "Alchemist of the Pickle Jars",
        ),
        ("a challenger who never takes the bin out", "Lord of the Overflowing Bin"),
        ("a challenger brewing kombucha", "Brewer of Fizzy Swamp Tea"),
        (
            "a challenger who forgot their gym bag in the car",
            "Bearer of the Forgotten Gym Bag",
        ),
        (
            "a challenger stuck in a meeting that never ends",
            "Sinker in the Meeting Bog",
        ),
        ("a challenger looking after a garden pond", "Frog Prince of the Garden Pond"),
        ("a challenger drinking green smoothies", "Sipper of Green Slime"),
    ),
    "temple": (
        ("a challenger cramming for an exam", "Scholar of the All-Nighter"),
        ("a challenger wandering through a museum", "Guardian of the Gift Shop"),
        (
            "a challenger who still has every school notebook",
            "Keeper of the Ancient Notebooks",
        ),
        (
            "a challenger dusting the ornaments nobody may touch",
            "Guardian of the Untouchable Ornaments",
        ),
        (
            "a challenger explaining tech to their grandparents",
            "Translator of the Ancient Remote",
        ),
        (
            "a challenger rediscovering their teenage diary",
            "Reader of the Forbidden Diary",
        ),
        ("a challenger who never deletes old emails", "Hoarder of Unread Scrolls"),
        ("a challenger reciting facts nobody asked for", "Sage of Unrequested Facts"),
        (
            "a challenger deciphering a doctor's handwriting",
            "Decipherer of the Doctor's Scroll",
        ),
        ("a challenger who keeps every receipt", "Archivist of Faded Receipts"),
        ("a challenger at the pub quiz", "Oracle of the Pub Quiz"),
        ("a challenger meditating in a noisy office", "Monk of the Open Office"),
        (
            "a challenger looking for the right key on a huge keyring",
            "Bearer of a Hundred Keys",
        ),
        (
            "a challenger who still uses a very old phone",
            "Relic Keeper of the Flip Phone",
        ),
    ),
    "frontier": (
        (
            "a challenger buying the first round at the pub",
            "Sheriff of the First Round",
        ),
        ("a challenger in the post office queue", "Outlaw of the Post Office Queue"),
        (
            "a challenger telling the same story every Friday",
            "Storyteller of the Same Old Tale",
        ),
        (
            "a challenger who always sits with their back to the wall",
            "Gunslinger of the Corner Table",
        ),
        ("a challenger at a residents' meeting", "Mayor of the Residents' Meeting"),
        ("a challenger line dancing at a wedding", "Line Dance Desperado"),
        (
            "a challenger leaving work early on a Friday",
            "Fastest Clock-Out in the West",
        ),
        ("a challenger arguing over splitting the bill", "Duelist of the Split Bill"),
        (
            "a challenger shouting at the vending machine",
            "Rustler of the Vending Machine",
        ),
        ("a challenger who knows everyone at the bar", "Saloon Regular of Table Four"),
        ("a challenger at poker night", "Poker Night Card Shark"),
        ("a challenger chasing the last bus home", "Rider of the Last Night Bus"),
        (
            "a challenger stealing yoghurts from the office fridge",
            "Wanted: The Yoghurt Thief",
        ),
        (
            "a challenger riding a mechanical bull at a party",
            "Bull Rider of the Birthday Bash",
        ),
    ),
    "sky": (
        (
            "a challenger who always wants the window seat",
            "Claimant of the Window Seat",
        ),
        ("a challenger at a rooftop bar", "Baron of the Rooftop Bar"),
        ("a challenger who is afraid of heights", "Knight of the Second Ladder Step"),
        ("a challenger making big weekend plans", "Architect of Weekend Plans"),
        ("a challenger staring out of the office window", "Gazer of the Office Window"),
        ("a challenger flying a kite", "Kite Lord of the Windy Hill"),
        (
            "a challenger stuck in a lift between floors",
            "Prisoner of the Floating Lift",
        ),
        (
            "a challenger fighting for the armrest on a plane",
            "Armrest Warlord of Row 23",
        ),
        ("a challenger whose luggage got lost", "Seeker of the Lost Suitcase"),
        ("a challenger chasing a hat the wind blew away", "Chaser of the Runaway Hat"),
        ("a challenger cleaning the gutters", "Gutter Guardian of the High Roof"),
        ("a challenger daydreaming at their desk", "Daydreamer of the Floating Isles"),
        (
            "a challenger on a swing who won't get off",
            "Swing Champion of the Playground",
        ),
        (
            "a challenger who sleeps through the whole flight",
            "Sleeper of the Long-Haul Flight",
        ),
    ),
    "candy": (
        ("a challenger baking a birthday cake", "Baker of Lopsided Cakes"),
        ("a challenger on a sugar rush", "Sugar Rush Royalty"),
        (
            "a challenger at a caf\u00e9 with a huge slice of cake",
            "Countess of the Cake Counter",
        ),
        ("a challenger first in line for the office cake", "First at the Office Cake"),
        ("a challenger raiding the fridge at midnight", "Midnight Snack Marauder"),
        (
            "a challenger blowing out the candles before the song ends",
            "Candle Snuffer of the Birthday Cake",
        ),
        (
            "a challenger hiding chocolate from the family",
            "Hider of the Secret Chocolate",
        ),
        (
            "a challenger with a sweet tooth at the dentist",
            "Candy Knight Facing the Dentist",
        ),
        ("a challenger who eats dessert first", "Rebel of Dessert First"),
        ("a challenger decorating cupcakes", "Supreme Cupcake Decorator"),
        (
            "a challenger starting a diet tomorrow, for sure",
            "Feaster of the Last Diet-Free Day",
        ),
        (
            "a challenger with a giant bucket of popcorn at the cinema",
            "Popcorn Bucket Paladin",
        ),
        (
            "a challenger handing out sweets to the neighbours' kids",
            "Giver of Gummy Bears",
        ),
        ("a challenger licking the mixing bowl", "Licker of the Mixing Bowl"),
    ),
}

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
                "theme": theme,
                "text": text,
                "premade_title": title,
                "created_at": SEEDED_AT,
            }
            for theme, hints in HINTS.items()
            for text, title in hints
        ],
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.execute(theme_hint.delete().where(theme_hint.c.theme.in_(list(HINTS))))
