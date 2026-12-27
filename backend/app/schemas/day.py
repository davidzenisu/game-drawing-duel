import uuid
from datetime import date, datetime
from typing import Annotated

from pydantic import BaseModel, Field, StringConstraints

from app.rules import (
    BOOST_CHALLENGERS,
    BOOST_MAX_STARS,
    HURRY_MESSAGE_MAX_LENGTH,
    MAX_FIGHTERS,
)
from app.schemas.arena import ArenaHeroResponse, ArenaStatus
from app.schemas.character import CharacterResponse
from app.schemas.gacha import GachaResponse


class YourPrompt(BaseModel):
    """Step 1: the person you choose for today's description, and the title
    you write for them."""

    # The description to choose a person and write a title for, or null if
    # there's none.
    hint: str | None
    # The challenger's `app.rules.Theme`: the theme of the day it's fought,
    # three days from now.
    theme: str
    # Who you chose and what you wrote, or null.
    subject_position: int | None
    title: str | None
    # The roster positions of the players you can choose that earn
    # `app.rules.STARS_FOR_LEAST_PICKED` more: the ones picked least this
    # week so far (`app.days.least_picked_seats`).
    least_picked: list[int]


class PromptToDrawResponse(BaseModel):
    """Step 2: the prompt you draw today, from the day before."""

    author_position: int
    subject_position: int
    title: str
    # An `app.rules.Theme`.
    theme: str
    # The description the author chose the person and wrote the title for,
    # or the one a premade title came with; null if they got none.
    hint: str | None
    # Nobody wrote it: a premade title stands in.
    premade: bool
    # What you drew, or null.
    challenger: CharacterResponse | None
    # The times you paid to throw today's drawing away and draw it again
    # (`rules.CHALLENGER_RETRY_STARS`), and what the next retry costs: null
    # once they're all used, in speed mode and once you sent the drawing.
    retries: int = 0
    retry_stars: int | None = None


class FighterResponse(BaseModel):
    character: CharacterResponse
    # The upgrades it had when it was sent in (`app.rules.UpgradeEffect`).
    upgrades: list[str]
    element: str | None
    # Its extra stars from its player's win rate against the challenger's.
    extra_stars: int


class OutcomeResponse(BaseModel):
    """The stars decide: the fighters win with more than the challenger,
    each side with its win rate extra stars."""

    # The fighters' stars: their rarities' (upgrades don't count yet).
    fighter_stars: int
    # The challenger's boost stars, and its stars with them.
    boost_stars: int
    challenger_stars: int
    # Both sides' extra stars from their players' win rates of last week
    # (`GET /servers/{code}/win-rates`): the fighters' all together.
    fighter_extra_stars: int
    challenger_extra_stars: int
    # Ties go to the challenger. False for a `forfeited` win too.
    fighters_win: bool
    # The stars the fight pays its winner, the owner or the challenger's
    # artist: the difference between both sides with their extra stars, at
    # most 5 (`rules.victory_stars`); none for a tie. Fights decided before
    # victory stars pay the challenger's stars.
    victory_stars: int


class FightResponse(BaseModel):
    id: uuid.UUID
    # The day the fighters were picked.
    day: int
    owner_position: int
    challenger: CharacterResponse
    fighters: list[FighterResponse]
    # The owner picked nobody, so chance did.
    by_chance: bool
    # The owner gave up instead of picking fighters: no fighters, and the
    # challenger wins. `unwinnable` when the challenger had 16 stars or more
    # (`rules.UNWINNABLE_STARS`, its own and boost stars): giving up still
    # earned the win's pull, and Giant Slayer counts it as a win.
    surrendered: bool = False
    unwinnable: bool = False
    # 0 for the day's own fight, n for the n-th One more; a win whose rewards
    # are held, or one lost on a later One more.
    one_more: int = 0
    held: bool = False
    forfeited: bool = False
    # The stars of both sides: decided as soon as the fighters are picked.
    outcome: OutcomeResponse


class BoostTarget(BaseModel):
    """One of yesterday's challengers you may boost, and the stars you gave
    it."""

    challenger: CharacterResponse
    stars: int


class BoostBalanceResponse(BaseModel):
    """A week's boost stars a day, the ones its challengers are boosted
    with, and why: the week before's, changed by the heroes' share of its
    decided fights from Monday to Saturday (`app.boost_balance`)."""

    # The first and last day of the week before whose fights count.
    from_day: int
    to_day: int
    # Its decided fights, and how many the heroes won.
    fights: int
    hero_wins: int
    # The fights it takes to change the stars.
    min_fights: int
    # The week before's boost stars, the change its fights give, and the
    # week's stars within the minimum and maximum.
    previous_stars: int
    step: int
    stars: int


class BoostStep(BaseModel):
    """Step 3: spread your boost stars across a few of yesterday's
    challengers, never the one you drew or the one you fight tomorrow. Change
    them all day; once it's over, chance spreads the stars you left."""

    targets: list[BoostTarget]
    # The stars you spread, and how many one challenger takes at most.
    stars: int
    max_per_challenger: int
    # Why the week of today's challengers' fights has `stars`; null in the
    # first week and in speed mode.
    balance: BoostBalanceResponse | None = None
    # Whether `stars` are next week's: on Sunday, as the challengers boosted
    # today are fought on Monday.
    next_week: bool = False


class FightStep(BaseModel):
    """Step 4: the challenger you pick fighters against today. Its stars stay
    secret until you picked them."""

    challenger: CharacterResponse
    # Your fighters and how they fared, once picked.
    yours: FightResponse | None
    # Your One more fights today; the challenger One more offers; whether
    # rewards are held; whether the One more was accepted and must be fought.
    one_more_fights: list[FightResponse] = []
    one_more: CharacterResponse | None = None
    held: bool = False
    one_more_accepted: bool = False


class IncomingHurry(BaseModel):
    """Someone cut your challenger drawing time today: by
    `rules.HURRY_CUT_SECONDS` when it hits."""

    by_position: int
    # When it hits: the drawing time left then, in seconds.
    left_seconds: float
    # The sender's short message, if they added one.
    message: str | None = None


class WeeklyHeroResponse(BaseModel):
    """A hero of the latest finale, now in the gacha pool with the rarity it
    was crowned with (its character's)."""

    character: CharacterResponse
    # The finale day it was crowned on: the last day of its week.
    day: int
    # Its own stars plus its boost stars.
    stars: int
    # Its place in the week's ranking, 1 to 3.
    place: int


class RankedBoost(BaseModel):
    """Boost stars a player gave a ranked challenger."""

    booster_position: int
    stars: int
    # Spread by chance, from the stars the player didn't give themselves.
    by_chance: bool


class RankedFight(BaseModel):
    """A fight of a ranked challenger: who fought it, and whether it won."""

    player_position: int
    challenger_won: bool


class RankedChallenger(BaseModel):
    character: CharacterResponse
    # Its own stars plus its boost stars.
    stars: int
    # Its place in the ranking (`app.rules.finale_order`); a weekly hero's
    # is the one it was crowned with.
    place: int
    # The boost stars all of its artist's challengers ranked that week got,
    # its own included: the ranking's first tiebreak.
    artist_boost_stars: int = 0
    # The `app.rules.Rarity` it was crowned with as a weekly hero; null if
    # it wasn't (always in speed mode).
    hero_rarity: str | None = None
    # Its fights by the end of the week, and how many of them it won.
    fights: int
    wins: int
    # Who wrote its prompt: the player before its artist. `default_prompt`
    # if they wrote none, so it was drawn from a premade title.
    prompt_author_position: int | None = None
    default_prompt: bool = False
    # Its boosts, by player: theirs and the ones chance spread for them.
    boosts: list[RankedBoost] = []
    # Its fights by the end of the week.
    fought_by: list[RankedFight] = []


class RankingResponse(BaseModel):
    """The latest finished week's challengers, most stars first; its weekly
    heroes joined the gacha pool."""

    # The last day of the week.
    day: int
    challengers: list[RankedChallenger]


class TodayResponse(BaseModel):
    day: int
    # An `app.rules.Theme`.
    theme: str
    # Speed mode: when today ends, at the latest.
    ends_at: datetime | None = None
    # Null on days without challenger prompts (the last days of a speed mode
    # session).
    prompt: YourPrompt | None
    to_draw: PromptToDrawResponse | None
    fight: FightStep | None
    # Your characters that rest after a fight (`rules.REST_DAYS`), with how
    # many days each still rests from today on: 1 is back tomorrow. Today's
    # fighters count too: they rest from tomorrow on, so their rest days plus
    # one. Sent every day, with a fight step or not.
    rest_days: dict[uuid.UUID, int]
    boost: BoostStep | None
    # You skipped yesterday's drawing, so you can't boost today.
    boost_forfeited: bool = False
    # Yesterday's fights you picked the fighters for (or chance did), or
    # drew the challenger of.
    results: list[FightResponse]
    # The seat you sent today's free hurry to; it hits their drawing
    # tomorrow.
    hurry_sent_to: int | None
    # The short message you added to it, if any.
    hurry_message: str | None = None
    # Every hurry sent to you yesterday, for today's challenger drawing, in
    # the order they hit.
    incoming_hurries: list[IncomingHurry]
    # Test sessions: the seats that ended the day. Empty on regular servers.
    day_ended: list[int]
    # The latest finale's heroes, by place; empty before the first finale
    # and after a week without any.
    weekly_heroes: list[WeeklyHeroResponse] = []
    # The Arena open today (`app.arena`); null in the first week and in
    # speed mode.
    arena: ArenaStatus | None = None
    # The latest Arena's winners, by place; empty before the first one is
    # decided and after an Arena without any.
    arena_heroes: list[ArenaHeroResponse] = []
    # Your pulls and stars, from the actions that change them (prompt,
    # challenger, fighters); null from `GET /today`, which polls.
    gacha: GachaResponse | None = None
    # The seasons whose recap is open and you haven't closed yet, oldest
    # first (`app.season_recap`): closing one earns its pulls.
    unseen_recaps: list[int] = []


class ChallengerResponse(BaseModel):
    """A challenger you encountered and how it fared."""

    character: CharacterResponse
    # Its decided fights, and how many of them it won.
    fights: int
    wins: int
    # For its artist: the stars it won in its fights, to collect, and the
    # ones collected already.
    stars_to_collect: int = 0
    stars_collected: int = 0


class ChallengersCollected(BaseModel):
    """The challengers you encountered after collecting one's stars, and
    your pulls and stars."""

    items: list[ChallengerResponse]
    gacha: GachaResponse


class FightersSubmit(BaseModel):
    character_ids: list[uuid.UUID] = Field(min_length=1, max_length=MAX_FIGHTERS)


class BoostGiven(BaseModel):
    challenger_id: uuid.UUID
    stars: int = Field(ge=0, le=BOOST_MAX_STARS)


class BoostSubmit(BaseModel):
    # Replaces the stars you gave today.
    boosts: list[BoostGiven] = Field(max_length=BOOST_CHALLENGERS)


HurryMessage = Annotated[
    str,
    StringConstraints(strip_whitespace=True, max_length=HURRY_MESSAGE_MAX_LENGTH),
]


class HurrySubmit(BaseModel):
    target_position: int
    # An optional short message, shown to the target when it hits; blank is
    # none.
    message: HurryMessage | None = None


class WinRate(BaseModel):
    """How a player's portraits did against another player's in last week's
    Arena, and the extra stars that gives their characters against that
    player this week."""

    player_position: int
    against_position: int
    # The Arena matchups of both that counted, how many of those
    # `player_position` won, and how many voters they came from.
    matchups: int
    wins: int
    voters: int
    # The wins those matchups take for extra stars; None if even all of them
    # don't.
    wins_needed: int | None
    extra_stars: int


class WinRatesResponse(BaseModel):
    """This week's win rates, from the Arena voted on last week: a vote for
    a challenger portraying one player over one portraying another is a
    matchup the first player won."""

    # The first and last day of the Arena's votes, the week before this one;
    # its challengers are the ones of the week before that.
    from_day: int
    to_day: int
    # How many of each voter's matchups on a pair of players count, the
    # voters a win rate takes, how sure in percent its wins must make it
    # that a player's portraits are picked more often than not, and the
    # extra stars it gives.
    matchups_per_voter: int
    min_voters: int
    confidence: int
    extra_stars: int
    # Every pair of players whose portraits met, both ways.
    win_rates: list[WinRate]


class FightDay(BaseModel):
    """A past day with fights to replay."""

    day: int
    # The calendar day (UTC) it fell on.
    date: date
