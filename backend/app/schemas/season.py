import uuid

from pydantic import BaseModel

from app.schemas.character import CharacterResponse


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


class RecapBoosted(BaseModel):
    """One of your most boosted challengers of the season."""

    character: CharacterResponse
    # Its boost stars, and the most it could have got: every player who had
    # it among their boost targets giving it all of their stars of the day.
    stars: int
    possible: int


class RecapFight(BaseModel):
    """A fight of yours: the challenger, its stars in the fight and your
    fighters' as the fight counted them, with their win rate extra stars
    (`extra_stars`, `your_extra_stars`), its day, and whether you gave it up
    (no fighters, 0 stars)."""

    character: CharacterResponse
    stars: int
    your_stars: int
    day: int
    extra_stars: int = 0
    your_extra_stars: int = 0
    surrendered: bool = False


class RecapPlayerTotal(BaseModel):
    """A player and how much: your biggest fan's boost stars, the ones you
    gave your favourite, or your hurrier's hurries."""

    position: int
    value: int
    # Your hurrier's messages, newest first, a few at most.
    messages: list[str] = []


class RecapYou(BaseModel):
    """Your own season: your story's pages."""

    # The challengers you drew that were fought in the season, by day.
    drawings: list[CharacterResponse]
    # The boost stars they got, from everyone.
    boost_stars: int
    # The player who gave them the most boost stars.
    fan: RecapPlayerTotal | None = None
    # The boost stars you gave the challengers fought in the season, and the
    # player whose challengers got the most of them.
    boosts_given: int
    favourite: RecapPlayerTotal | None = None
    # Your three most boosted challengers, the most boosted first.
    top: list[RecapBoosted]
    # The strongest challenger you defeated, and the strongest that defeated
    # you (in a fight you sent fighters to).
    best_win: RecapFight | None = None
    nemesis: RecapFight | None = None
    # The player whose hurries hit you most.
    hurrier: RecapPlayerTotal | None = None


class SeasonRecapResponse(BaseModel):
    """A finished season's recap, open from the first day of the next
    season: your own season, every player's season totals and the
    entire server's challengers."""

    season: int
    # In roster order.
    players: list[RecapPlayer]
    you: RecapYou
    # The challengers the other players drew that were fought in the season,
    # by day: only their ids, as there can be hundreds, for their drawings
    # (`POST /characters/sketches`).
    others: list[uuid.UUID] = []
