from pydantic import BaseModel

from app.schemas.character import CharacterResponse


class RecapCard(BaseModel):
    """A drawing of a season's recap (`app.season_recap`), with what got it
    there."""

    character: CharacterResponse
    # A crowned hero's place: in its week's ranking or its Arena.
    place: int | None = None
    # Its stars: a weekly hero's own and boost stars, a boss's in its world.
    stars: int | None = None
    # A boss: the name of the stage it's the boss of.
    stage: str | None = None


class RecapWeek(BaseModel):
    """A week of a season: what it crowned, and its world's bosses."""

    # Its number (week 0 is the launch week) and its last day.
    week: int
    day: int
    heroes: list[RecapCard]
    # Its Arena's winners, once it's decided (the week after).
    arena: list[RecapCard]
    # Its campaign world's name, once it's generated (two weeks later), and
    # its bosses, stage by stage.
    world: str | None = None
    bosses: list[RecapCard]


class RecapStat(BaseModel):
    # An `app.player_stats.STATS` key.
    stat: str
    # The season's total; the Addict stat's longest streak in the season.
    value: int
    # The trophies of the stat they won in the season's weeks.
    trophies: int
    # One of the stat's first places (ties included); never with 0.
    champion: bool


class RecapPlayer(BaseModel):
    position: int
    stats: list[RecapStat]


class RecapHighlight(BaseModel):
    card: RecapCard
    # The boost stars it got, or the fights it won.
    value: int


class SeasonRecapResponse(BaseModel):
    """A finished season's recap, open from the first day of the next
    season: its weeks, every player's season totals, and its highlights."""

    season: int
    weeks: list[RecapWeek]
    # In roster order.
    players: list[RecapPlayer]
    # The challenger fought in the season with the most boost stars.
    most_boosted: RecapHighlight | None = None
    # The hero that won the most fights in the season.
    most_wins: RecapHighlight | None = None
