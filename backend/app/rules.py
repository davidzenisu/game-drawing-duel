"""Game rules the server enforces.

The frontend implements the same rules (`frontend/lib/game/rules`); both are
checked against `shared/rules.json`.
"""

import math
import random
from dataclasses import dataclass
from datetime import date
from enum import StrEnum
from fractions import Fraction

from app import randomness

MIN_PLAYERS = 5
MAX_PLAYERS = 10
SERVER_CODE_LENGTH = 6
# The most regular servers a player can be on at once; speed mode sessions
# and test sessions don't count.
MAX_SERVERS = 3


class Rarity(StrEnum):
    BASIC = "basic"
    ADVENTURER = "adventurer"
    HERO = "hero"
    LEGEND = "legend"

    @property
    def stars(self) -> int:
        """1 for a basic up to 4 for a legend."""
        return list(Rarity).index(self) + 1


# A challenger is saved as a challenger, in its rarity, until its week's
# finale or Arena crowns it, giving it the rarity of its place, or its
# campaign world gives it its role (`app.campaign.Role`) in its place. Not a
# `Rarity`: an uncrowned challenger is never in the gacha pool.
CHALLENGER = "challenger"
# The rarity an uncrowned challenger (or its campaign role) shows as: a hero,
# as challengers always have.
CHALLENGER_CARD_RARITY = Rarity.HERO


def card_rarity(stored: str) -> str:
    """A character's rarity as the API shows it: an uncrowned challenger
    (`CHALLENGER`), or its campaign role stored in its place
    (`app.campaign.Role`), shows as a hero (`CHALLENGER_CARD_RARITY`)."""
    return (
        stored
        if stored in Rarity.__members__.values()
        else CHALLENGER_CARD_RARITY.value
    )


class CardRarity(StrEnum):
    """A Trading Post card's rarity (`app.trading_post`): its type, its
    challenger's role in its campaign world (`app.campaign.Role`), from the
    commonest to the rarest."""

    DUD = "dud"
    ENEMY = "enemy"
    BOSS = "boss"


# The cards in the daily pack.
CARD_PACK_SIZE = 3
# How many days a pack waits to be opened, the day it comes included: the
# packs of the last 5 days you haven't opened (`app.trading_post`).
CARD_PACKS_KEPT = 5
# A pack holds only the newest world's cards that reached the Trading Post
# by its day, each drawn with a weight of 1 / its stars, so a card with
# twice the stars comes half as often (`app.trading_post.draw_pack`).

# The stars for sleeving an album day's cards, once a player has every one
# of them and the day's crowned heroes (`app.sleeves`), once a day.
SLEEVE_STARS = 3
# Trades between players (`app.trades`): each player takes part in up to
# this many a day (a trade counts the day it's put up, for the player who
# put it up, and the day it's accepted, for the one who accepts it); and a
# trade stays open this many hours.
TRADES_PER_DAY = 3
TRADE_HOURS = 24
# The stars for accepting another player's trade, for the one who accepts it.
TRADE_ACCEPT_STARS = 1


# A crowned hero's call to arms (`app.armies`), by the stars it was crowned
# with: the cards its army takes (one per theme), the share of its week's
# average card stars each card must bring on average (the star target is
# the size times that average times this, rounded half up), how many orders
# it draws, and how many different players (or artists) a "many faces"
# (or "many hands") order asks for.
ARMY_SIZES = {2: 5, 3: 6, 4: 7}
ARMY_TARGET_FACTORS = {2: 1.0, 3: 1.1, 4: 1.2}
ARMY_ORDERS = {2: 1, 3: 2, 4: 3}
ARMY_DISTINCT = {2: 3, 3: 4, 4: 5}
# The wanted cards of a call: enemies or duds of the hero's week, of
# different themes.
ARMY_WANTED = 2


def card_tier(role: str) -> CardRarity:
    """The rarity of a card whose challenger had `role` in its world
    (`app.campaign.Role`): its type."""
    return CardRarity(role)


class SetupPrompt(StrEnum):
    """The default prompts of the initial drawing setup."""

    BASIC = "basic"
    ALTER = "alter"
    KNIGHT = "knight"
    MAGE = "mage"
    ROGUE = "rogue"
    # Not in any setup plan yet: kept for the speed mode.
    HERO = "hero"
    LEGEND = "legend"

    @property
    def rarity(self) -> Rarity:
        return _PROMPT_RARITY[self]

    @property
    def based_on(self) -> SetupPrompt | None:
        """The prompt this one builds on; it is drawn of the same subject."""
        return SetupPrompt.BASIC if self is SetupPrompt.ALTER else None


_PROMPT_RARITY = {
    SetupPrompt.BASIC: Rarity.BASIC,
    SetupPrompt.ALTER: Rarity.BASIC,
    SetupPrompt.KNIGHT: Rarity.ADVENTURER,
    SetupPrompt.MAGE: Rarity.ADVENTURER,
    SetupPrompt.ROGUE: Rarity.ADVENTURER,
    SetupPrompt.HERO: Rarity.HERO,
    SetupPrompt.LEGEND: Rarity.LEGEND,
}

# The short setup of a test session, drawn by every player who joined.
TEST_PROMPTS = (SetupPrompt.BASIC, SetupPrompt.KNIGHT, SetupPrompt.LEGEND)


def prompts_for(player_count: int) -> tuple[SetupPrompt, ...]:
    """The prompts every player draws, so the pool holds ~30 characters."""
    if not MIN_PLAYERS <= player_count <= MAX_PLAYERS:
        raise ValueError(f"A server has {MIN_PLAYERS} to {MAX_PLAYERS} players")
    if player_count == 5:
        return (
            SetupPrompt.BASIC,
            SetupPrompt.ALTER,
            SetupPrompt.KNIGHT,
            SetupPrompt.MAGE,
            SetupPrompt.ROGUE,
            SetupPrompt.LEGEND,
        )
    if player_count == 6:
        return (
            SetupPrompt.BASIC,
            SetupPrompt.ALTER,
            SetupPrompt.KNIGHT,
            SetupPrompt.MAGE,
            SetupPrompt.LEGEND,
        )
    if player_count <= 8:
        return (
            SetupPrompt.BASIC,
            SetupPrompt.KNIGHT,
            SetupPrompt.MAGE,
            SetupPrompt.LEGEND,
        )
    return (SetupPrompt.BASIC, SetupPrompt.KNIGHT, SetupPrompt.LEGEND)


@dataclass(frozen=True)
class Assignment:
    prompt: SetupPrompt
    # Index of the depicted player in the list of players.
    subject: int


def assignments_for(player_count: int, artist: int) -> list[Assignment]:
    """What the player at index `artist` draws in a regular server."""
    return _assign(player_count, artist, prompts_for(player_count))


def test_assignments_for(
    player_count: int, artist: int, rng: random.Random | None = None
) -> list[Assignment]:
    """What the player at index `artist` draws in a test session: the test
    prompts of different, randomly picked other players of the whole roster,
    whether they joined or not."""
    others = [i for i in range(player_count) if i != artist]
    subjects = (rng or randomness.rng()).sample(others, len(TEST_PROMPTS))
    return [Assignment(p, s) for p, s in zip(TEST_PROMPTS, subjects, strict=True)]


# Speed mode: a one-off session of about 20 minutes. Its setup and its days
# run on these timers, back to back; challenger prompts are written on the
# first days only, so the last days finish the loop.
SPEED_SETUP_SECONDS = 300
SPEED_DAY_SECONDS = (60, 120, 180, 180, 120, 60)
SPEED_DAYS = len(SPEED_DAY_SECONDS)
SPEED_LAST_PROMPT_DAY = 3

# Per player count, the higher-rarity drawing of each artist (by roster
# index) in a speed mode setup, besides the basic one.
_SPEED_SETUP = {
    5: ("legend", "hero", "knight", "legend", "hero"),
    6: ("legend", "hero", "knight", "legend", "hero", "mage"),
    7: ("legend", "hero", "knight", "legend", "hero", "mage", "hero"),
    8: ("legend", "hero", "knight", "legend", "hero", "mage", "hero", "rogue"),
    9: (
        "legend",
        "hero",
        "knight",
        "legend",
        "hero",
        "mage",
        "legend",
        "hero",
        "rogue",
    ),
    10: (
        "legend",
        "hero",
        "knight",
        "legend",
        "hero",
        "mage",
        "legend",
        "hero",
        "rogue",
        "knight",
    ),
}


def speed_prompts_for(player_count: int) -> tuple[SetupPrompt, ...]:
    """The higher-rarity drawing of each artist in a speed mode setup."""
    if player_count not in _SPEED_SETUP:
        raise ValueError(f"A server has {MIN_PLAYERS} to {MAX_PLAYERS} players")
    return tuple(SetupPrompt(p) for p in _SPEED_SETUP[player_count])


def speed_assignments_for(player_count: int, artist: int) -> list[Assignment]:
    """What the player at index `artist` draws in a speed mode setup: the
    basic of the next player and a higher-rarity character of the one after,
    so everyone is drawn twice."""
    return [
        Assignment(SetupPrompt.BASIC, (artist + 1) % player_count),
        Assignment(
            speed_prompts_for(player_count)[artist], (artist + 2) % player_count
        ),
    ]


def _assign(
    count: int, artist: int, prompts: tuple[SetupPrompt, ...]
) -> list[Assignment]:
    # Every prompt group (the alter shares its subject with the basic) shifts
    # the subject by a different offset, so nobody draws themselves and every
    # player is depicted exactly once per prompt.
    assignments = []
    group = -1
    for prompt in prompts:
        if prompt.based_on is None:
            group += 1
        offset = 1 + group % (count - 1)
        assignments.append(Assignment(prompt, (artist + offset) % count))
    return assignments


# The longest title of a drawn character.
MAX_TITLE_LENGTH = 60


class UpgradeEffect(StrEnum):
    """Special effects unlocked by spending duplicates."""

    SHADOW = "shadow"
    OUTLINE = "outline"
    LIGHT = "light"
    ELEMENT = "element"
    AURA = "aura"
    GLITTER = "glitter"
    ECHO = "echo"
    ALIVE = "alive"
    HALO = "halo"


class Element(StrEnum):
    """The choice made when unlocking the element upgrade."""

    FIRE = "fire"
    ICE = "ice"
    STORM = "storm"


# Each rarity has its own (deeper) upgrade path, unlocked in order: the
# effects every rarity gets, plus the element from 2 stars, the aura from 3
# and the halo for legends. Every path keeps the order the effects are
# declared in.
_EVERYONE = (
    UpgradeEffect.SHADOW,
    UpgradeEffect.OUTLINE,
    UpgradeEffect.LIGHT,
    UpgradeEffect.GLITTER,
    UpgradeEffect.ECHO,
    UpgradeEffect.ALIVE,
)
_FROM = {
    Rarity.BASIC: set(),
    Rarity.ADVENTURER: {UpgradeEffect.ELEMENT},
    Rarity.HERO: {UpgradeEffect.ELEMENT, UpgradeEffect.AURA},
    Rarity.LEGEND: {UpgradeEffect.ELEMENT, UpgradeEffect.AURA, UpgradeEffect.HALO},
}
UPGRADE_PATHS = {
    rarity: tuple(e for e in UpgradeEffect if e in _EVERYONE or e in extra)
    for rarity, extra in _FROM.items()
}

# How many duplicates each step of a rarity's upgrade path costs: never
# less than the step before, and the common rarities, pulled most, take
# about 30 to max out.
UPGRADE_COSTS = {
    Rarity.BASIC: (1, 2, 3, 5, 7, 10),
    Rarity.ADVENTURER: (1, 1, 2, 3, 5, 7, 10),
    Rarity.HERO: (1, 1, 1, 1, 2, 2, 3, 3),
    Rarity.LEGEND: (1, 1, 1, 1, 1, 2, 2, 2, 3),
}


class Theme(StrEnum):
    """The daily prompt themes: every season has its own seven, one per
    weekday from Monday to Sunday (`SEASON_THEMES`), listed season by
    season."""

    # Season 1.
    FOREST = "forest"
    BEACH = "beach"
    VOLCANO = "volcano"
    SNOW = "snow"
    JUNGLE = "jungle"
    SPACE = "space"
    CASTLE = "castle"
    # Season 2.
    SUNKEN = "sunken"
    BAZAAR = "bazaar"
    SWAMP = "swamp"
    TEMPLE = "temple"
    FRONTIER = "frontier"
    SKY = "sky"
    CANDY = "candy"


# Each season's themes, Monday to Sunday: season 1's first. A season without
# a set of its own keeps the last one's until it's added.
SEASON_THEMES = (
    (
        Theme.FOREST,
        Theme.BEACH,
        Theme.VOLCANO,
        Theme.SNOW,
        Theme.JUNGLE,
        Theme.SPACE,
        Theme.CASTLE,
    ),
    (
        Theme.SUNKEN,
        Theme.BAZAAR,
        Theme.SWAMP,
        Theme.TEMPLE,
        Theme.FRONTIER,
        Theme.SKY,
        Theme.CANDY,
    ),
)


def season_theme(season: int, weekday: int) -> Theme:
    """The theme of `weekday` (Monday 0) in `season` (from 1)."""
    return SEASON_THEMES[min(max(season, 1), len(SEASON_THEMES)) - 1][weekday]


def speed_theme(day: int, weekday: int) -> Theme:
    """The theme of a speed mode session's `day` (from 1), on `weekday`
    (Monday 0): speed mode has no seasons, so it mixes all of them, each day
    the theme of its weekday in the next set (season 1's on day 1, season
    2's on day 2 and so on)."""
    return SEASON_THEMES[(day - 1) % len(SEASON_THEMES)][weekday]


class HintPool(StrEnum):
    """The pools of prompt hints (`ThemeHint.theme`): one per `Theme`, and
    one for the Christmas days, which isn't a theme: those days keep the one
    of their weekday."""

    FOREST = "forest"
    BEACH = "beach"
    VOLCANO = "volcano"
    SNOW = "snow"
    JUNGLE = "jungle"
    SPACE = "space"
    CASTLE = "castle"
    SUNKEN = "sunken"
    BAZAAR = "bazaar"
    SWAMP = "swamp"
    TEMPLE = "temple"
    FRONTIER = "frontier"
    SKY = "sky"
    CANDY = "candy"
    CHRISTMAS = "christmas"


def is_christmas(day: date) -> bool:
    """Whether a calendar day (UTC) is a Christmas day, December 24 to 27:
    its prompt hints are festive, and the app decorates its scenery
    (`Christmas` in the frontend)."""
    return day.month == 12 and 24 <= day.day <= 27


# Up to this many fighters face a challenger.
MAX_FIGHTERS = 4

# The stars of a challenger before boosts.
CHALLENGER_STARS = 3

# After a fight, a character rests this many days before it can fight again:
# with 1, a character that fought on Monday rests on Tuesday and is back on
# Wednesday.
REST_DAYS = {
    Rarity.BASIC: 1,
    Rarity.ADVENTURER: 2,
    Rarity.HERO: 3,
    Rarity.LEGEND: 4,
}

# Every day, a player spreads boost stars across this many of the day
# before's challengers, all of them on one at most: this many in the first
# week and in speed mode, then balanced week by week (`boost_balance_step`).
BOOST_CHALLENGERS = 3
BOOST_STARS = 3

# The first day whose challengers aren't boosted or fought by who wrote their
# prompt, where possible (#726). The ones drawn before keep the order they
# had, so nobody's boosts or fight change halfway through.
UNSEEN_CHALLENGERS_FROM = date(2027, 1, 4)

# The boost balance starts with the week of this Monday (UTC): the weeks
# before kept `BOOST_STARS` a day, and it stacks from there.
BOOST_BALANCE_FROM = date(2026, 11, 23)

# Each week starts from the week before's boost stars and changes them by
# the heroes' share of the week before's decided fights from Monday to
# Saturday, once there were at least this many: winning at least a share of
# `MORE` gives that many more stars (the most of every share reached), less
# than a share of `FEWER` that many fewer (the most of every share
# undercut). Never fewer than the minimum or more than the maximum. A week's
# stars are the ones its challengers are boosted with: from the Sunday
# before (boosted challengers are fought the day after) to its Saturday.
BOOST_BALANCE_MIN_FIGHTS = 6
BOOST_BALANCE_MORE = ((0.7, 1), (0.9, 2))
BOOST_BALANCE_FEWER = ((0.5, 1), (0.3, 2))
BOOST_MIN_STARS = 3
BOOST_MAX_STARS = 6


def boost_balance_step(hero_wins: int, fights: int) -> int:
    """How many boost stars more (or fewer) a week gives after the heroes
    won `hero_wins` of the week before's `fights`. Shares compare in whole
    percents, so an edge like 70% of 10 is exact."""
    if fights < BOOST_BALANCE_MIN_FIGHTS:
        return 0
    won = 100 * hero_wins

    def edge(share: float) -> int:
        return round(100 * share) * fights

    more = max((n for s, n in BOOST_BALANCE_MORE if won >= edge(s)), default=0)
    fewer = max((n for s, n in BOOST_BALANCE_FEWER if won < edge(s)), default=0)
    return more - fewer


def balanced_boost_stars(previous: int, step: int) -> int:
    """A week's boost stars: the week before's changed by `step`, within
    the minimum and maximum."""
    return min(BOOST_MAX_STARS, max(BOOST_MIN_STARS, previous + step))


# A challenger with this many stars (its own and boost stars) or more is
# unwinnable for a team on its own: four legends at most reach it, and ties
# go to the challenger. Giving up against one still earns the win's pull
# (`app.routers.today.surrender`).
UNWINNABLE_STARS = MAX_FIGHTERS * Rarity.LEGEND.stars


# One more fights a day at most, after a win.
MAX_ONE_MORE = 2


def unwinnable(boost_stars: int) -> bool:
    """Whether a challenger with `boost_stars` is unwinnable: giving up
    against it earns the win's pull, without its stars."""
    return challenger_stars(boost_stars) >= UNWINNABLE_STARS


def team_stars(team: list[Rarity]) -> int:
    """The stars of a team: its rarities'. Upgrades don't count (yet)."""
    return sum(r.stars for r in team)


def challenger_stars(boost_stars: int) -> int:
    """A challenger's stars with the boost stars it got."""
    return CHALLENGER_STARS + boost_stars


def fighters_win(
    fighter_stars: int,
    boost_stars: int,
    *,
    fighter_extra_stars: int = 0,
    challenger_extra_stars: int = 0,
) -> bool:
    """The fighters win with more stars than the boosted challenger, each
    side with its win rate extra stars; ties go to the challenger."""
    return (
        fighter_stars + fighter_extra_stars
        > challenger_stars(boost_stars) + challenger_extra_stars
    )


# The most victory stars a fight pays.
VICTORY_STARS_MAX = 5


def victory_stars(fighter_total: int, challenger_total: int) -> int:
    """The stars a fight pays its winner, the fight's owner or the
    challenger's artist: the difference between both sides' stars as they
    decided the fight, win rate extra stars included, at most
    `VICTORY_STARS_MAX`. A tie, which the challenger wins, pays none; a
    fight given up pays the challenger's stars (the fighters have none)."""
    return min(VICTORY_STARS_MAX, abs(fighter_total - challenger_total))


# The weekly finale (`app.finale`) crowns the 1st place of the week's
# ranking as its weekly hero, a hero.
FINALE_RARITIES = (Rarity.HERO,)
FINALE_MAX_HEROES = len(FINALE_RARITIES)


@dataclass(frozen=True)
class FinaleEntry:
    """What a week's challenger is ranked by."""

    # Who drew it: any value that tells artists apart.
    artist: object
    boost_stars: int
    # The boost stars all of its artist's challengers ranked that week got.
    artist_boost_stars: int
    wins: int
    fights: int
    # The day it was drawn.
    day: int


def finale_order(entries: list[FinaleEntry]) -> list[int]:
    """The indexes of a week's challengers, best first, picked one place at
    a time: the most boost stars, then one whose artist has no drawing
    ranked above it yet, then the most boost stars its artist's challengers
    got that week, then the best win rate (none without fights), then the
    latest day it was drawn, then the first in `entries`."""

    def key(i: int) -> tuple:
        e = entries[i]
        win_rate = Fraction(e.wins, e.fights) if e.fights else Fraction(0)
        return (
            -e.boost_stars,
            e.artist in ranked_artists,
            -e.artist_boost_stars,
            -win_rate,
            -e.day,
            i,
        )

    left = list(range(len(entries)))
    ranked_artists: set[object] = set()
    order = []
    while left:
        best = min(left, key=key)
        left.remove(best)
        order.append(best)
        ranked_artists.add(entries[best].artist)
    return order


# The Arena (`app.arena`): every player votes on matchups of two of the week
# before's challengers that the finale didn't crown. Once the week of votes
# is over, the top 3 by their rating are crowned Arena winners: 1st place a
# legend, 2nd a hero, 3rd an adventurer.
ARENA_RARITIES = (Rarity.LEGEND, Rarity.HERO, Rarity.ADVENTURER)
# A day's first matchups earn these stars once all are voted on; voting goes
# on after them, unrewarded, up to the day's cap (`arena_daily_cap`).
ARENA_PACK = 10
ARENA_PACK_STARS = 3
# Each challenger also draws once against a virtual one of strength 1, so
# ratings stay finite and one without votes sits in the middle.
ARENA_PRIOR_DRAWS = 1
# A challenger takes part in this many matchups at least to be ranked, and
# crowned; the others are left unranked. All votes count for the ratings,
# also the ones against those left out.
ARENA_MIN_MATCHUPS = 5
# A voter weighs this many votes at most in an Arena's ratings: one with more
# has each vote weighted down to that total (`arena_voter_weight`), so voting
# more spreads your say over more matchups but doesn't add to it. A week of
# daily packs.
ARENA_VOTER_WEIGHT_CAP = 70


def arena_daily_cap(pairs_left: int, days_left: int) -> int:
    """How many matchups a player can vote on today, with `pairs_left` pairs
    they haven't voted on at the start of the day and `days_left` days of the
    Arena, today included: as many as they like, as long as a pack's pairs
    stay for every day after today, so the daily stars never run out before
    the Arena ends; but always the pack while pairs are left."""
    if pairs_left <= 0 or days_left <= 0:
        return 0
    spare = pairs_left - ARENA_PACK * (days_left - 1)
    return min(pairs_left, max(ARENA_PACK, spare))


def arena_voter_weight(votes: int) -> float:
    """The weight of each of a voter's votes in an Arena's ratings, with
    `votes` votes in it: 1, or less so that they weigh
    `ARENA_VOTER_WEIGHT_CAP` votes in all."""
    return min(1.0, ARENA_VOTER_WEIGHT_CAP / votes) if votes > 0 else 1.0


def arena_ratings(
    count: int,
    matchups: list[tuple[int, int, float]],
    iterations: int = 500,
    weights: list[float] | None = None,
) -> list[float]:
    """The Bradley–Terry strengths of `count` challengers from `matchups` of
    (i, j, i's score: 1 a win, 0.5 a draw, 0 a loss), computed from all of
    them at once, so their order doesn't matter. Each matchup counts as much
    as its weight in `weights` (`arena_voter_weight`), 1 without them. Each
    challenger also has `ARENA_PRIOR_DRAWS` draws against a virtual one of
    strength 1.

    Each iteration goes through the pairs that met (with how often), not
    every vote, until no strength moves by more than a 1e-10 share."""
    if weights is None:
        weights = [1.0] * len(matchups)
    wins = [ARENA_PRIOR_DRAWS * 0.5] * count
    met: dict[tuple[int, int], float] = {}
    for (i, j, score), weight in zip(matchups, weights, strict=True):
        wins[i] += weight * score
        wins[j] += weight * (1 - score)
        pair = (i, j) if i < j else (j, i)
        met[pair] = met.get(pair, 0.0) + weight
    opponents: list[list[tuple[int, float]]] = [[] for _ in range(count)]
    for (i, j), times in sorted(met.items()):
        opponents[i].append((j, times))
        opponents[j].append((i, times))
    strengths = [1.0] * count
    for _ in range(iterations):
        new = [
            wins[i]
            / (
                ARENA_PRIOR_DRAWS / (strengths[i] + 1)
                + sum(
                    times / (strengths[i] + strengths[j]) for j, times in opponents[i]
                )
            )
            for i in range(count)
        ]
        done = all(abs(n - s) <= 1e-10 * max(s, 1) for n, s in zip(new, strengths))
        strengths = new
        if done:
            break
    return strengths


def arena_order(
    count: int,
    matchups: list[tuple[int, int, float]],
    ratings: list[float] | None = None,
    min_matchups: int = ARENA_MIN_MATCHUPS,
) -> list[int]:
    """The indexes of an Arena's challengers, best first: the ones with at
    least `min_matchups` matchups before the others, then the highest
    rating (`arena_ratings`, from all of the matchups; computed unless
    given), then the first in the list (the challengers come in the order of
    their week's ranking)."""
    if ratings is None:
        ratings = arena_ratings(count, matchups)
    taken = arena_matchups(count, matchups)
    return sorted(
        range(count),
        key=lambda i: (taken[i] < min_matchups, -round(ratings[i], 9), i),
    )


def arena_matchups(count: int, matchups: list[tuple[int, int, float]]) -> list[int]:
    """How many of `matchups` each of `count` challengers took part in."""
    taken = [0] * count
    for i, j, _ in matchups:
        taken[i] += 1
        taken[j] += 1
    return taken


def arena_opponents(
    count: int, matchups: list[tuple[int, int, float]]
) -> list[float | None]:
    """How strong each of `count` challengers' opponents were in `matchups`
    (as in `arena_ratings`): the average win share of the ones it met (their
    score per matchup, from all of theirs, a draw counting a half), once per
    matchup, so one met twice counts twice. None without matchups."""
    scores = [0.0] * count
    taken = arena_matchups(count, matchups)
    for i, j, score in matchups:
        scores[i] += score
        scores[j] += 1 - score
    shares = [s / t if t else 0.0 for s, t in zip(scores, taken)]
    met = [0.0] * count
    for i, j, _ in matchups:
        met[i] += shares[j]
        met[j] += shares[i]
    return [m / t if t else None for m, t in zip(met, taken)]


def arena_qualified(matchups: int, min_matchups: int = ARENA_MIN_MATCHUPS) -> bool:
    """Whether a challenger with that many matchups is ranked, and can be
    crowned (with `min_matchups`, ranked in a player's own ranking)."""
    return matchups >= min_matchups


# A player's own ranking of an Arena, from their votes alone, ranks every
# challenger they voted on at least once (`app.arena.personal_standings`).
ARENA_PERSONAL_MIN_MATCHUPS = 1


# A player's characters get extra stars against another player's after
# their portraits clearly won their meetings in last week's Arena
# (`app.win_rates`): each voter's first few votes on a pair of players
# count, it takes votes from a few voters, and enough wins for the meetings
# counted (`win_rate_wins_needed`). From a simulation of Arena weeks
# (`simulations.win_rates`).
WIN_RATE_MATCHUPS_PER_VOTER = 3
WIN_RATE_MIN_VOTERS = 3
# How sure, in percent, the wins must make it that a player's portraits are
# picked more often than not: from a uniform prior on their share.
WIN_RATE_CONFIDENCE = 95
WIN_RATE_EXTRA_STARS = 1


def win_rate_wins_needed(matchups: int) -> int | None:
    """The fewest wins of `matchups` that make it at least
    `WIN_RATE_CONFIDENCE` percent sure a player's portraits are picked more
    often than not, from a uniform prior on their share; None if even all of
    them don't. That chance is P(Bin(matchups + 1, 1/2) <= wins)."""
    total = 2 ** (matchups + 1)
    below = 0
    for wins in range(matchups + 1):
        below += math.comb(matchups + 1, wins)
        if below * 100 >= WIN_RATE_CONFIDENCE * total:
            return wins
    return None


def win_rate_extra_stars(wins: int, matchups: int, voters: int) -> int:
    """The extra stars for winning `wins` of `matchups`, from `voters`
    different voters, in last week's Arena."""
    needed = win_rate_wins_needed(matchups)
    if voters < WIN_RATE_MIN_VOTERS or needed is None or wins < needed:
        return 0
    return WIN_RATE_EXTRA_STARS


# The time limit for drawing a challenger.
CHALLENGER_DRAW_SECONDS = 90

# A free daily hurry takes away these seconds of drawing time when it hits.
# Every hurry a player receives counts: they hit with between the first and
# the last seconds left, spread out.
HURRY_CUT_SECONDS = 5.0
HURRY_FIRST_LEFT_SECONDS = 55.0
HURRY_LAST_LEFT_SECONDS = 15.0
# The longest short message a hurry's sender can add.
HURRY_MESSAGE_MAX_LENGTH = 60

# Stars, the currency players collect (`app.stars`): writing a challenger
# title and drawing a challenger earn these; a fight earns its winner its
# victory stars (`victory_stars`).
STARS_FOR_PROMPT = 3
STARS_FOR_CHALLENGER = 3
# Stars buy a pull for this many, any time.
STARS_PER_PULL = 10
# Before sending today's challenger, a player can throw the drawing away and
# draw the prompt again, paying these stars for the first, second and third
# retry of the day; no more after that. Not in speed mode.
CHALLENGER_RETRY_STARS = (1, 2, 3)
# Once a week is over, the first place of each player stat (`app.player_stats`)
# wins a trophy worth these stars, as a gift; tied first places each win one.
STARS_FOR_WEEK_STAT = 3
# A season is this many weeks. Season 1 has the launch week (week 0, usually
# not a full one) on top: it's weeks 0 to 6, season 2 weeks 7 to 12 and so on.
# The card album numbers its cards by season (season 0 holds the setup
# drawings).
SEASON_WEEKS = 6
# Closing a season's recap for the first time earns this many pulls, once per
# season (`app.season_recap`).
SEASON_RECAP_PULLS = 10


def season_of(week: int) -> int:
    """The season of week `week` (week 0 is the launch week)."""
    return max(week - 1, 0) // SEASON_WEEKS + 1


def season_weeks(season: int) -> range:
    """The weeks of `season`: weeks 0 to 6 for season 1 (the launch week on
    top), then `SEASON_WEEKS` each."""
    first = 0 if season == 1 else (season - 1) * SEASON_WEEKS + 1
    return range(first, season * SEASON_WEEKS + 1)


# The Addict streak (`app.player_stats`) starts over every this many weeks,
# counted from the launch week: weeks 0 to 3, 4 to 7 and so on.
ADDICT_ROUND_WEEKS = 4
# Writing a challenger title for one of the players picked least this week
# earns these stars on top of `STARS_FOR_PROMPT` (see `least_picked`).
STARS_FOR_LEAST_PICKED = 1
# How many of the least-picked players at most earn that bonus.
LEAST_PICKED_MAX = 3


def least_picked(picks: list[int]) -> list[int]:
    """The players (by index in `picks`, each one's picks this week) that
    earn `STARS_FOR_LEAST_PICKED`: the fewest picked first, a whole tie at a
    time, as long as there are `LEAST_PICKED_MAX` of them at most. A tie that
    would make more gets none, nor anyone after it, so it can be fewer, or
    none."""
    chosen: list[int] = []
    for count in sorted(set(picks)):
        tied = [i for i, c in enumerate(picks) if c == count]
        if len(chosen) + len(tied) > LEAST_PICKED_MAX:
            break
        chosen += tied
    return sorted(chosen)


# Achievements (`app.achievements`), each rewarded once with stars:
# - owning every starter hero of another player's, or portraying a player,
#   by the number of players in the roster (fewer is harder);
ACHIEVEMENT_PLAYER_STARS = {5: 10, 6: 9, 7: 8, 8: 7, 9: 6, 10: 5}
# - owning every starter hero of a rarity;
ACHIEVEMENT_RARITY_STARS = {
    Rarity.BASIC: 10,
    Rarity.ADVENTURER: 15,
    Rarity.LEGEND: 20,
}
# - winning this many fights you picked the fighters for, this many of them
#   in a row, and this many of them by exactly one star (close calls), each
#   level worth the same.
ACHIEVEMENT_WINS = (1, 3, 5, 10, 25, 50)
ACHIEVEMENT_STREAKS = tuple(range(3, 26))
ACHIEVEMENT_CLOSE_CALLS = (1, 3, 5, 10, 25, 50)
# - beating a challenger of this many stars or more (King Slayer), extra
#   stars included, in one of those fights: one fight can reach several.
ACHIEVEMENT_SLAYER = tuple(range(10, 19))
ACHIEVEMENT_FIGHT_STARS = 5
# A speed mode session has no levels above this one: it has no more fights
# of your own.
ACHIEVEMENT_SPEED_MAX_GOAL = 3


def hurry_hits(jitters: list[float]) -> list[float]:
    """The seconds left at which each of a day's hurries hits, in the order
    they were sent, from a random share in [0, 1) each (its jitter).

    They're spread evenly: the window's time not taken by the cuts of the
    hurries before is split into one stretch per hurry, and each hits
    somewhere in its own, so together they never run past the last moment."""
    n = len(jitters)
    room = max(
        0.0,
        HURRY_FIRST_LEFT_SECONDS
        - HURRY_LAST_LEFT_SECONDS
        - (n - 1) * HURRY_CUT_SECONDS,
    )
    return [
        HURRY_FIRST_LEFT_SECONDS - i * HURRY_CUT_SECONDS - room / n * (i + jitter)
        for i, jitter in enumerate(jitters)
    ]
