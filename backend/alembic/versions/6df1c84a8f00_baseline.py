"""baseline

All tables as they were at 3be984f7bd0e, in the game schema, with the seeded
theme hints. Replaces the migrations up to there.

Revision ID: 6df1c84a8f00
Revises:
Create Date: 2026-10-20 15:59:52.051451

"""

from collections.abc import Sequence
from datetime import UTC, datetime

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "6df1c84a8f00"
down_revision: str | Sequence[str] | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# The seeded hints (docs/concept/themes.md), each with its premade title.
# Dated well before any game day, so they count from the first day on; rows
# added later count from the day after they were added.
SEEDED_AT = datetime(2026, 1, 1, tzinfo=UTC)
HINTS = {
    "forest": (
        ("a challenger lost on the way to work", "Druid of the Delayed 7:42"),
        ("a challenger who walks the dog at dawn", "Ranger of the Dog Park"),
        (
            "a challenger waiting at a bus stop in the rain",
            "Keeper of the Last Bus Seat",
        ),
        ("a challenger hiding from Monday morning", "Moss-Covered Monday Survivor"),
        ("a challenger jogging laps in the park", "Squirrel-Feeding Sage"),
        ("a challenger cultivating their balcony garden", "Elder of the Allotment"),
    ),
    "beach": (
        ("a challenger doing laps at the public pool", "Lifeguard of the Kiddie Pool"),
        (
            "a challenger planning a holiday in spreadsheets",
            "Towel Warlord of Sunbed Row",
        ),
        (
            "a challenger building castles in the playground sandbox",
            "Sandbox Architect",
        ),
        (
            "a challenger fixing their broken down car on a road trip",
            "Guardian of the Last Sandwich",
        ),
        ("a challenger relaxing in a bubble bath", "Captain of the Rubber Duck"),
        ("a challenger who forgot the sunscreen", "Sunscreen Skeptic"),
    ),
    "volcano": (
        (
            "a challenger who can take the heat in the sauna",
            "Lord of the Top Sauna Bench",
        ),
        ("a challenger who burns dinner every night", "Smoke Alarm Summoner"),
        (
            "a challenger whose laptop is overheating",
            "Keeper of the Overheating Laptop",
        ),
        ("a challenger who orders the spiciest dish", "Fire-Breather of the Hot Sauce"),
        (
            "a challenger about to lose their temper in a meeting",
            "Midweek Meltdown Monarch",
        ),
        ("a challenger who drinks their coffee scalding hot", "Espresso Eruption"),
        ("a challenger in charge of the barbecue", "Grill Master of the Burnt Sausage"),
    ),
    "snow": (
        (
            "a challenger who can't decide on an ice cream flavour",
            "Brain-Freeze Champion",
        ),
        ("a challenger scraping ice off the windshield", "Windshield Scraper Knight"),
        ("a challenger who keeps the air conditioning on full", "Thermostat Tyrant"),
        ("a challenger braving a cold shower", "Ice Cube Hoarder"),
        ("a challenger defrosting the freezer", "Duke of the Defrosted Fridge"),
        ("a challenger who wears shorts in winter", "The Shorts-in-January Legend"),
    ),
    "jungle": (
        ("a challenger who gets lost in the club", "Explorer of the Sticky Floor"),
        ("a challenger ruling the dance floor", "Dancer in the Dry-Ice Mist"),
        ("a challenger whose houseplants have taken over", "Monstera Whisperer"),
        ("a challenger untangling the cables behind the TV", "Cable Tangle Tamer"),
        (
            "a challenger fighting through the Friday rush hour jungle",
            "Vine-Swinging Commuter",
        ),
        ("a challenger at a muddy music festival", "Festival Mud Wrestler"),
    ),
    "space": (
        (
            "a challenger lost in a furniture store maze",
            "Navigator of the Showroom Maze",
        ),
        ("a challenger fixing their washing machine", "Astronaut of the Endless Spin"),
        (
            "a challenger stuck in a waiting room for hours",
            "Waiting Room Time Traveller",
        ),
        ("a challenger who stays up all night gaming", "Midnight Console Pilot"),
        (
            "a challenger hunting for a parking space at the mall",
            "Parking Lot Satellite",
        ),
        (
            "a challenger stargazing from the rooftop",
            "Captain of the Rooftop Telescope",
        ),
    ),
    "castle": (
        ("a challenger who rules from the couch", "The Nap Emperor"),
        ("a challenger hosting Sunday brunch", "Baron of the Brunch Table"),
        ("a challenger building a fort out of blankets", "Duke of the Duvet Fort"),
        ("a challenger who refuses to tidy their room", "Knight of the Messy Bedroom"),
        ("a challenger guarding the TV remote", "Sovereign of the Remote"),
        ("a challenger bad at losing board games", "Board Game Tyrant"),
    ),
}


def upgrade() -> None:
    """Upgrade schema."""
    # ### commands auto generated by Alembic - please adjust! ###
    op.create_table(
        "player",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("auth0_id", sa.String(length=255), nullable=False),
        sa.Column("first_name", sa.Text(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("auth0_id"),
        schema="game",
    )
    op.create_table(
        "theme_hint",
        sa.Column(
            "id", sa.Uuid(), server_default=sa.text("gen_random_uuid()"), nullable=False
        ),
        sa.Column("theme", sa.String(length=20), nullable=False),
        sa.Column("text", sa.Text(), nullable=False),
        sa.Column("premade_title", sa.String(length=60), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("retired_at", sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint("id"),
        schema="game",
    )
    op.create_index(
        op.f("ix_theme_hint_theme"),
        "theme_hint",
        ["theme"],
        unique=False,
        schema="game",
    )
    op.create_table(
        "server",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("code", sa.String(length=6), nullable=False),
        sa.Column("admin_id", sa.Uuid(), nullable=False),
        sa.Column(
            "is_test", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("setup_started_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("launched_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("test_day", sa.Integer(), nullable=True),
        sa.Column("cancelled_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("cancelled_by", sa.Text(), nullable=True),
        sa.ForeignKeyConstraint(
            ["admin_id"],
            ["game.player.id"],
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("code"),
        schema="game",
    )
    op.create_table(
        "tutorial_seen",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("player_id", sa.Uuid(), nullable=False),
        sa.Column("key", sa.String(length=40), nullable=False),
        sa.Column(
            "seen_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(["player_id"], ["game.player.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("player_id", "key"),
        schema="game",
    )
    op.create_table(
        "server_seat",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("name", sa.Text(), nullable=False),
        sa.Column("player_id", sa.Uuid(), nullable=True),
        sa.Column("joined_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("setup_done_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("dismissed_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["player_id"],
            ["game.player.id"],
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("server_id", "player_id"),
        sa.UniqueConstraint("server_id", "position"),
        schema="game",
    )
    op.create_table(
        "challenger_prompt",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("author_seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("subject_seat_id", sa.Uuid(), nullable=False),
        sa.Column("title", sa.Text(), nullable=False),
        sa.Column("theme", sa.String(length=20), nullable=False),
        sa.Column("hint", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["author_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["subject_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("author_seat_id", "day"),
        schema="game",
    )
    op.create_table(
        "day_end",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column(
            "ended_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("seat_id", "day"),
        schema="game",
    )
    op.create_table(
        "hint_assignment",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("hint_id", sa.Uuid(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["hint_id"], ["game.theme_hint.id"], ondelete="SET NULL"
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("seat_id", "day"),
        sa.UniqueConstraint("server_id", "hint_id"),
        schema="game",
    )
    op.create_table(
        "hurry",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("sender_seat_id", sa.Uuid(), nullable=False),
        sa.Column("target_seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("at_fraction", sa.Float(), nullable=False),
        sa.Column(
            "sent_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["sender_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["target_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("sender_seat_id", "day"),
        schema="game",
    )
    op.create_table(
        "pull_grant",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("reason", sa.String(length=100), nullable=False),
        sa.Column(
            "granted_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("seat_id", "reason"),
        schema="game",
    )
    op.create_table(
        "setup_assignment",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("artist_seat_id", sa.Uuid(), nullable=False),
        sa.Column("subject_seat_id", sa.Uuid(), nullable=False),
        sa.Column("prompt", sa.String(length=20), nullable=False),
        sa.Column("based_on_id", sa.Uuid(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["artist_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["based_on_id"], ["game.setup_assignment.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["subject_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("artist_seat_id", "prompt"),
        schema="game",
    )
    op.create_table(
        "character",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("artist_seat_id", sa.Uuid(), nullable=False),
        sa.Column("subject_seat_id", sa.Uuid(), nullable=False),
        sa.Column("assignment_id", sa.Uuid(), nullable=True),
        sa.Column("title", sa.Text(), nullable=False),
        sa.Column("rarity", sa.String(length=20), nullable=False),
        sa.Column("prompt", sa.Text(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=True),
        sa.Column("theme", sa.String(length=20), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["artist_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["assignment_id"], ["game.setup_assignment.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(
            ["subject_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "artist_seat_id", "day", name="character_artist_seat_id_day_key"
        ),
        sa.UniqueConstraint("assignment_id"),
        schema="game",
    )
    op.create_table(
        "boost",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("booster_seat_id", sa.Uuid(), nullable=False),
        sa.Column("challenger_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column(
            "boosted_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["booster_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["challenger_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("booster_seat_id", "day"),
        schema="game",
    )
    op.create_index(
        op.f("ix_boost_challenger_id"),
        "boost",
        ["challenger_id"],
        unique=False,
        schema="game",
    )
    op.create_table(
        "fight",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("owner_seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("challenger_id", sa.Uuid(), nullable=False),
        sa.Column(
            "by_chance", sa.Boolean(), server_default=sa.text("false"), nullable=False
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["challenger_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["owner_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("owner_seat_id", "day"),
        schema="game",
    )
    op.create_table(
        "finale_vote",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("voter_seat_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("first_id", sa.Uuid(), nullable=False),
        sa.Column("second_id", sa.Uuid(), nullable=False),
        sa.Column("chosen_id", sa.Uuid(), nullable=False),
        sa.Column(
            "voted_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["chosen_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["first_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["second_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["voter_seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("voter_seat_id", "first_id", "second_id"),
        schema="game",
    )
    op.create_index(
        op.f("ix_finale_vote_chosen_id"),
        "finale_vote",
        ["chosen_id"],
        unique=False,
        schema="game",
    )
    op.create_table(
        "pull",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("grant_id", sa.Uuid(), nullable=False),
        sa.Column("character_id", sa.Uuid(), nullable=False),
        sa.Column("number", sa.Integer(), nullable=False),
        sa.Column("rarity", sa.String(length=20), nullable=False),
        sa.Column(
            "pulled_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["character_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["grant_id"], ["game.pull_grant.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("grant_id"),
        sa.UniqueConstraint("seat_id", "number"),
        schema="game",
    )
    op.create_table(
        "upgrade",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("seat_id", sa.Uuid(), nullable=False),
        sa.Column("character_id", sa.Uuid(), nullable=False),
        sa.Column("effect", sa.String(length=20), nullable=False),
        sa.Column("element", sa.String(length=20), nullable=True),
        sa.Column(
            "unlocked_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["character_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["seat_id"], ["game.server_seat.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("seat_id", "character_id", "effect"),
        schema="game",
    )
    op.create_table(
        "weekly_hero",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("server_id", sa.Uuid(), nullable=False),
        sa.Column("day", sa.Integer(), nullable=False),
        sa.Column("character_id", sa.Uuid(), nullable=True),
        sa.Column("stars", sa.Integer(), nullable=True),
        sa.Column("votes", sa.Integer(), nullable=True),
        sa.Column(
            "decided_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["character_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["server_id"], ["game.server.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("character_id"),
        sa.UniqueConstraint("server_id", "day"),
        schema="game",
    )
    op.create_table(
        "fighter",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("fight_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("character_id", sa.Uuid(), nullable=False),
        sa.Column("upgrades", sa.String(length=100), nullable=False),
        sa.Column("element", sa.String(length=20), nullable=True),
        sa.ForeignKeyConstraint(
            ["character_id"], ["game.character.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["fight_id"], ["game.fight.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("fight_id", "character_id"),
        sa.UniqueConstraint("fight_id", "position"),
        schema="game",
    )
    # ### end Alembic commands ###
    theme_hint = sa.table(
        "theme_hint",
        sa.column("theme", sa.String),
        sa.column("text", sa.Text),
        sa.column("premade_title", sa.String),
        sa.column("created_at", sa.DateTime(timezone=True)),
        schema="game",
    )
    op.bulk_insert(
        theme_hint,
        [
            {
                "theme": theme,
                "text": text,
                "premade_title": title,
                "created_at": SEEDED_AT,
            }
            for theme, pairs in HINTS.items()
            for text, title in pairs
        ],
    )


def downgrade() -> None:
    """Downgrade schema."""
    # ### commands auto generated by Alembic - please adjust! ###
    op.drop_table("fighter", schema="game")
    op.drop_table("weekly_hero", schema="game")
    op.drop_table("upgrade", schema="game")
    op.drop_table("pull", schema="game")
    op.drop_index(
        op.f("ix_finale_vote_chosen_id"), table_name="finale_vote", schema="game"
    )
    op.drop_table("finale_vote", schema="game")
    op.drop_table("fight", schema="game")
    op.drop_index(op.f("ix_boost_challenger_id"), table_name="boost", schema="game")
    op.drop_table("boost", schema="game")
    op.drop_table("character", schema="game")
    op.drop_table("setup_assignment", schema="game")
    op.drop_table("pull_grant", schema="game")
    op.drop_table("hurry", schema="game")
    op.drop_table("hint_assignment", schema="game")
    op.drop_table("day_end", schema="game")
    op.drop_table("challenger_prompt", schema="game")
    op.drop_table("server_seat", schema="game")
    op.drop_table("tutorial_seen", schema="game")
    op.drop_table("server", schema="game")
    op.drop_index(op.f("ix_theme_hint_theme"), table_name="theme_hint", schema="game")
    op.drop_table("theme_hint", schema="game")
    op.drop_table("player", schema="game")
    # ### end Alembic commands ###
