import uuid
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel


class AdminDrawing(BaseModel):
    """A drawing of a server, for admins to look at: a setup drawing (no
    `day`) or a day's challenger."""

    id: uuid.UUID
    # The day a challenger was drawn and the calendar day (UTC) it was
    # played on; both null for the initial setup drawings.
    day: int | None
    date: date | None
    artist: str
    subject: str
    title: str
    rarity: str
    prompt: str


# The export of a whole server's drawings with their details
# (`GET /manage/servers/{code}/drawings/export`). Players appear by their
# name on the server and roster position only, never by their account.


class ExportPlayer(BaseModel):
    position: int
    name: str


class ExportBoost(BaseModel):
    """Boost stars a player gave the drawing, or chance spread for them."""

    booster: ExportPlayer
    # The day of the boost, the day before the challenger's fights.
    day: int
    stars: int
    by_chance: bool
    boosted_at: datetime


class ExportWeeklyHero(BaseModel):
    """The drawing was crowned a weekly hero by its week's finale."""

    # The finale day of the week.
    day: int
    place: int | None
    stars: int | None
    rarity: str | None
    decided_at: datetime


class ExportArenaVote(BaseModel):
    """A player's vote on an Arena matchup the drawing was part of."""

    # The Arena: the last day of its challengers' week.
    week: int
    # The day the vote was cast on.
    day: int
    voter: ExportPlayer
    opponent_id: uuid.UUID
    opponent_title: str
    result: Literal["won", "lost", "draw"]
    voted_at: datetime


class ExportArenaHero(BaseModel):
    """The drawing was crowned by its Arena."""

    week: int
    place: int | None
    rarity: str | None
    rating: float | None
    score: float | None
    matchups: int | None
    decided_at: datetime


class ExportDrawing(BaseModel):
    """A drawing with every detail the game has on it so far. Its strokes
    are at `GET /manage/characters/{id}/sketch`."""

    id: uuid.UUID
    title: str
    rarity: str
    # An `app.rules.SetupPrompt` for setup drawings, "challenger" otherwise.
    prompt: str
    # The day a challenger was drawn and its calendar day (UTC); both null
    # for the initial setup drawings.
    day: int | None
    date: date | None
    created_at: datetime
    artist: ExportPlayer
    subject: ExportPlayer
    # For challengers: the prompt's `app.rules.Theme` and the description
    # its author wrote it for, if the theme had any.
    theme: str | None
    hint: str | None
    # Who wrote the prompt; null with `premade_prompt` when a premade title
    # stood in, and for setup drawings.
    prompt_author: ExportPlayer | None
    premade_prompt: bool
    boosts: list[ExportBoost]
    weekly_hero: ExportWeeklyHero | None
    arena_votes: list[ExportArenaVote]
    arena_hero: ExportArenaHero | None


class ExportTrophy(BaseModel):
    """A player stat's first place in a week."""

    player: ExportPlayer
    # An `app.player_stats.STATS` key, and the finale day of the week.
    stat: str
    day: int
    won_at: datetime


class DrawingExport(BaseModel):
    code: str
    # "regular" or "speed".
    mode: str
    is_test: bool
    created_at: datetime
    launched_at: datetime | None
    exported_at: datetime
    players: list[ExportPlayer]
    trophies: list[ExportTrophy]
    # Setup drawings first, then each day's challengers, like
    # `GET /manage/servers/{code}/drawings`.
    drawings: list[ExportDrawing]
