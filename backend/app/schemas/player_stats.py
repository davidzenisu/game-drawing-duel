from datetime import date

from pydantic import BaseModel

from app.schemas.day import BoostBalanceResponse, FightResponse


class PlacedPlayer(BaseModel):
    """A player's value of a stat and their place (tied players share one),
    both null while the stat is secret; and the trophies they won in it so
    far."""

    player_position: int
    value: int | None
    place: int | None
    trophies: int


class PlayerStat(BaseModel):
    """A player stat (`app.player_stats`), every player who joined ranked."""

    # "most-wins", "most-boosted", "busy-streak", "most-hurried" or
    # "most-prompted".
    key: str
    # Hidden until the week is over: the players come in roster order.
    secret: bool
    players: list[PlacedPlayer]


class PortrayedPlayer(BaseModel):
    """How many of the week's challengers portray a player."""

    player_position: int
    challengers: int


class PlayerStatsResponse(BaseModel):
    """How the players did from `from_day` to `to_day`, a stat at a time."""

    # "week" (the ongoing one) or "last-week" (the latest finished one).
    period: str
    from_day: int
    to_day: int
    # The stars of each trophy, won by the first places once the week is over.
    trophy_stars: int
    stats: list[PlayerStat]
    # Every player of the roster, with the challengers portraying them of the
    # ones the week ranks (fought that week), drawn so far; their stars stay
    # out.
    portrayed: list[PortrayedPlayer]
    # The ongoing week only: the boost stars given today and why, the ones
    # the week's challengers are boosted with; on Sunday next week's (see
    # `boost_next_week`). Null when they're the first week's.
    boost_balance: BoostBalanceResponse | None = None
    # Whether `boost_balance` is next week's: on Sunday, as the challengers
    # boosted that day are fought on Monday.
    boost_next_week: bool = False


class ReceivedHurry(BaseModel):
    """A hurry that hit a player: who sent it, never its message."""

    # The day it hit.
    day: int
    # The calendar day (UTC) it fell on.
    date: date
    sender_position: int


class PlayerWeekResponse(BaseModel):
    """What a player's counts of the latest finished week are made of, from
    `from_day` to `to_day`: their fights, the ones Giant Slayer counted among
    them, and the hurries Hurry Crew counted. Grand Artist's and Prompt
    Engineer's challengers are the week ranking's own
    (`GET /servers/{code}/ranking`)."""

    from_day: int
    to_day: int
    player_position: int
    # Every fight they had, picked or by chance, won, lost or given up, by
    # day: Giant Slayer counts the ones they won with fighters they picked
    # (`by_chance` false, `outcome.fighters_win` true) and the ones they gave
    # up against an unwinnable challenger (`unwinnable` true).
    fights: list[FightResponse]
    # The hurries that hit them, by day, then in the order they were sent.
    hurries: list[ReceivedHurry]


class StreakResponse(BaseModel):
    """Your Addict streak (`app.player_stats`): the days in a row of this
    4-week round you did every daily step you could, today once it's done,
    and your longest one ever on the server."""

    current: int
    longest: int
    # The calendar day (UTC) the streak starts over: the next round's first
    # day, a Monday.
    starts_over_on: date
