"""A season's recap (`docs/concept/seasons.md`): your own season, like a
"wrapped", and every player's season totals, to look back on once the next
season starts, for good. Nothing to play and nothing to win; speed mode
sessions have no seasons, and no recap.

- **You**: the challengers you drew that were fought in the season's weeks
  (as the week ranking counts them), the boost stars they got (chance's
  too) and from whom most, the boost stars you gave the challengers fought
  in its weeks (chance's too) and to whose most, your three most boosted
  by their share of the most they could have got (the earliest drawn first
  on a tie), the strongest challenger you defeated and the strongest that
  defeated you, given up or not (by its stars in the fight with its win
  rate extra stars, the earlier on a tie), and the player whose hurries hit
  you most, with a few of their messages.
- **Players**: every player's season totals of the week stats
  (`player_stats.values` over the season's days; the Addict stat its
  longest streak within the season), the trophies they won in its weeks,
  and the season champions: each stat's first places, ties included.

Nothing is stored: it's all read from the drawings, the boosts, the fights,
the hurries and the trophies. Closing a season's recap for the first time
earns `rules.SEASON_RECAP_PULLS` pulls, once per season: their grants also
tell whether you've seen it."""

import uuid
from collections import Counter
from dataclasses import dataclass, field
from fractions import Fraction

from sqlalchemy import func, select
from sqlalchemy.orm import Session, selectinload

from app import boost_balance, days, fights, player_stats, rules
from app.models import (
    Boost,
    BusyStreakDay,
    Character,
    Fight,
    PullGrant,
    Server,
    ServerSeat,
    Trophy,
)
from app.request_cache import preload

# Your most boosted challengers shown, and your hurrier's messages.
TOP = 3
MESSAGES = 5


def first_day(server: Server, season: int) -> int:
    """The first day of `season` (day 1 for season 1)."""
    return max(1, days.week_start(server, 1) + 7 * rules.season_weeks(season)[0])


def last_day(server: Server, season: int) -> int:
    """The last day of `season`, its last week's Sunday."""
    return days.week_start(server, 1) + 7 * rules.season_weeks(season)[-1] + 6


def is_open(server: Server, season: int, today: int) -> bool:
    """Whether `season`'s recap is open on `today`: once the next season
    started."""
    return season >= 1 and today > last_day(server, season)


def open_seasons(server: Server, today: int) -> list[int]:
    """The seasons whose recap is open on `today`, oldest first; none in
    speed mode, which has no seasons."""
    if server.mode == "speed":
        return []
    seasons = []
    while is_open(server, len(seasons) + 1, today):
        seasons.append(len(seasons) + 1)
    return seasons


def _reason(season: int, n: int) -> str:
    return f"season-recap:{season}:{n}"


def unseen(session: Session, server: Server, seat: ServerSeat, today: int) -> list[int]:
    """The open seasons whose recap `seat` hasn't closed yet, oldest first:
    their pulls are still to earn."""
    seasons = open_seasons(server, today)
    if not seasons:
        return []
    seen = set(
        session.scalars(
            select(PullGrant.reason).where(
                PullGrant.seat_id == seat.id,
                PullGrant.reason.in_([_reason(s, 1) for s in seasons]),
            )
        )
    )
    return [s for s in seasons if _reason(s, 1) not in seen]


def seen(session: Session, seat: ServerSeat, season: int) -> None:
    """`seat` closed `season`'s recap: the first time, its pulls are theirs."""
    if session.scalar(
        select(PullGrant.id).where(
            PullGrant.seat_id == seat.id, PullGrant.reason == _reason(season, 1)
        )
    ):
        return
    session.add_all(
        PullGrant(seat_id=seat.id, reason=_reason(season, n))
        for n in range(1, rules.SEASON_RECAP_PULLS + 1)
    )


@dataclass(frozen=True)
class Stat:
    stat: str
    value: int
    trophies: int
    champion: bool


@dataclass(frozen=True)
class Player:
    position: int
    stats: list[Stat]


@dataclass(frozen=True)
class Boosted:
    character: Character
    stars: int
    # The most it could have got (`possible_boost_stars`).
    possible: int


@dataclass(frozen=True)
class Fought:
    character: Character
    # The challenger's stars in the fight, and your fighters', as the fight
    # counted them: with their win rate extra stars (`app.win_rates`).
    stars: int
    your_stars: int
    day: int
    # Of those, the win rate extra stars.
    extra_stars: int = 0
    your_extra_stars: int = 0
    # You gave it up (`app.fights.surrender`): no fighters, 0 stars.
    surrendered: bool = False


@dataclass(frozen=True)
class PlayerTotal:
    seat: ServerSeat
    value: int
    messages: list[str] = field(default_factory=list)


@dataclass(frozen=True)
class You:
    drawings: list[Character]
    boost_stars: int
    fan: PlayerTotal | None
    boosts_given: int
    favourite: PlayerTotal | None
    top: list[Boosted]
    best_win: Fought | None
    nemesis: Fought | None
    hurrier: PlayerTotal | None


@dataclass(frozen=True)
class Recap:
    season: int
    players: list[Player]
    you: You
    # Who wrote each challenger's prompt, by character id
    # (`days.prompt_authors`).
    authors: dict[uuid.UUID, tuple[int | None, bool]]


def recap(
    session: Session,
    server: Server,
    season: int,
    seat: ServerSeat,
    until: int | None = None,
) -> Recap:
    """`season`'s recap for `seat`; with `until`, only up to that day, for an
    admin's preview of a season going on (its numbers so far)."""
    first, last = first_day(server, season), last_day(server, season)
    if until is not None:
        last = min(last, until)
    you = _you(session, server, seat, first, last)
    challengers = [
        *you.drawings,
        *(f.character for f in (you.best_win, you.nemesis) if f is not None),
    ]
    return Recap(
        season=season,
        players=_players(session, server, first, last),
        you=you,
        authors=days.prompt_authors(session, server, challengers),
    )


def _you(
    session: Session, server: Server, seat: ServerSeat, first: int, last: int
) -> You:
    drawn_from, drawn_to = days.drawn_for_fights(first, last)
    drawings = list(
        session.scalars(
            select(Character)
            .where(
                Character.server_id == server.id,
                Character.assignment_id.is_(None),
                Character.artist_seat_id == seat.id,
                Character.day >= drawn_from,
                Character.day <= drawn_to,
            )
            .options(selectinload(Character.artist), selectinload(Character.subject))
            .order_by(Character.day, Character.id)
        )
    )
    by_id = {c.id: c for c in drawings}
    stars: Counter[uuid.UUID] = Counter()
    fans: Counter[uuid.UUID] = Counter()
    if by_id:
        for booster, challenger, given in session.execute(
            select(Boost.booster_seat_id, Boost.challenger_id, func.sum(Boost.stars))
            .where(Boost.challenger_id.in_(list(by_id)))
            .group_by(Boost.booster_seat_id, Boost.challenger_id)
        ):
            stars[challenger] += given
            fans[booster] += given
    seats = {s.id: s for s in server.seats}

    def most(counts: Counter[uuid.UUID]) -> PlayerTotal | None:
        """The seat with the most, the first in the roster on a tie."""
        found = max(
            counts.items(),
            key=lambda item: (item[1], -seats[item[0]].position),
            default=None,
        )
        return PlayerTotal(seats[found[0]], found[1]) if found else None

    favourites: Counter[uuid.UUID] = Counter(
        dict(
            session.execute(
                select(Character.artist_seat_id, func.sum(Boost.stars))
                .join(Boost, Boost.challenger_id == Character.id)
                .where(
                    Boost.booster_seat_id == seat.id,
                    Character.server_id == server.id,
                    Character.day >= drawn_from,
                    Character.day <= drawn_to,
                )
                .group_by(Character.artist_seat_id)
            ).all()
        )
    )
    # Your most boosted by their share of the most they could have got, the
    # earliest drawn first on a tie.
    _load_drawings(session, server, [c.day or 0 for c in drawings if stars[c.id] > 0])
    boosted = [
        Boosted(
            c, stars[c.id], max(stars[c.id], possible_boost_stars(session, server, c))
        )
        for c in drawings
        if stars[c.id] > 0
    ]
    top = sorted(
        boosted,
        key=lambda b: (-Fraction(b.stars, b.possible), b.character.day or 0),
    )[:TOP]
    return You(
        drawings=drawings,
        boost_stars=sum(stars.values()),
        fan=most(fans),
        boosts_given=sum(favourites.values()),
        favourite=most(favourites),
        top=top,
        best_win=_strongest(session, seat, first, last, won=True),
        nemesis=_strongest(session, seat, first, last, won=False),
        hurrier=_hurrier(session, server, seat, first, last),
    )


def _load_drawings(session: Session, server: Server, drawn_days: list[int]) -> None:
    """Loads the challengers drawn on every day `possible_boost_stars` looks
    at for drawings of `drawn_days` in one query, into the request cache
    the boost targets read them from (`fights._drawn`,
    `days.drawn_challenger`), instead of a few queries a day."""
    if not drawn_days:
        return
    # Each drawing's boost day looks at the day before (the drawings to
    # boost, who drew one) and the day before that (whose fight is next).
    first = min(drawn_days) - 1
    last = max(drawn_days) + days.FIGHT_AFTER_DRAWING
    by_day: dict[int, list[Character]] = {d: [] for d in range(first, last + 1)}
    for c in session.scalars(
        select(Character).where(
            Character.server_id == server.id,
            Character.day >= first,
            Character.day <= last,
        )
    ):
        by_day[c.day].append(c)
    for day, drawn in by_day.items():
        own = [c for c in drawn if c.assignment_id is None]
        preload(session, ("drawn", server.id, day), {c.artist_seat_id: c for c in own})
        for seat in server.seats:
            mine = [c for c in drawn if c.artist_seat_id == seat.id]
            if len(mine) <= 1:
                preload(
                    session,
                    ("drawn_challenger", seat.id, day),
                    mine[0] if mine else None,
                )


def possible_boost_stars(
    session: Session, server: Server, challenger: Character
) -> int:
    """The most boost stars `challenger` could have got: the boost stars of
    its day (`boost_balance.stars`) from every player who had it among their
    boost targets (`fights.boost_targets`), had they given it all of them."""
    # Boosted the day after it was drawn, the day before its fights.
    day = (challenger.day or 0) + days.FIGHT_AFTER_DRAWING - 1
    boosters = sum(
        challenger in fights.boost_targets(session, server, day, s)
        for s in days.active_seats(server)
    )
    return boosters * boost_balance.stars(session, server, day)


def _strongest(
    session: Session, seat: ServerSeat, first: int, last: int, *, won: bool
) -> Fought | None:
    """The strongest challenger `seat` defeated (`won`), or that defeated
    them, given up or not: the most stars in the fight with its win rate
    extra stars, the earlier fight on a tie."""
    fight = session.scalars(
        select(Fight)
        .where(
            Fight.owner_seat_id == seat.id,
            Fight.day >= first,
            Fight.day <= last,
            Fight.settled(),
            Fight.fighters_win.is_(won),
            Fight.challenger_stars.is_not(None),
        )
        .options(
            selectinload(Fight.challenger).selectinload(Character.artist),
            selectinload(Fight.challenger).selectinload(Character.subject),
            selectinload(Fight.fighters),
        )
        .order_by(
            (Fight.challenger_stars + Fight.challenger_extra_stars).desc(),
            Fight.day,
            Fight.one_more,
        )
        .limit(1)
    ).first()
    if fight is None:
        return None
    your_extra = sum(f.extra_stars for f in fight.fighters)
    return Fought(
        fight.challenger,
        (fight.challenger_stars or 0) + fight.challenger_extra_stars,
        (fight.fighter_stars or 0) + your_extra,
        fight.day,
        extra_stars=fight.challenger_extra_stars,
        your_extra_stars=your_extra,
        surrendered=fight.surrendered,
    )


def _hurrier(
    session: Session, server: Server, seat: ServerSeat, first: int, last: int
) -> PlayerTotal | None:
    """The player whose hurries hit `seat` most in the season, the first to
    hurry them on a tie, with their latest messages."""
    hurries = player_stats.received_hurries(session, server, seat, first, last)
    counts = Counter(h.sender_seat_id for h in hurries)
    if not counts:
        return None
    # Counter keeps the order they first hurried in, so the first wins a tie.
    sender, count = counts.most_common(1)[0]
    messages: list[str] = []
    for h in reversed(hurries):
        if h.sender_seat_id == sender and h.message and h.message not in messages:
            messages.append(h.message)
    seats = {s.id: s for s in server.seats}
    return PlayerTotal(seats[sender], count, messages[:MESSAGES])


def _players(session: Session, server: Server, first: int, last: int) -> list[Player]:
    """Every player's season totals, trophies and championships, in roster
    order."""
    seats = days.active_seats(server)
    totals = player_stats.values(session, server, first, last)
    # Every day of the season is stored by now (`player_stats.values`).
    longest = dict.fromkeys((s.id for s in seats), 0)
    for seat_id, streak in session.execute(
        select(BusyStreakDay.seat_id, func.max(BusyStreakDay.streak))
        .where(
            BusyStreakDay.seat_id.in_(list(longest)),
            BusyStreakDay.day >= first,
            BusyStreakDay.day <= last,
        )
        .group_by(BusyStreakDay.seat_id)
    ):
        longest[seat_id] = max(streak or 0, totals["busy-streak"].get(seat_id, 0))
    totals["busy-streak"] = longest
    trophies: dict[tuple[uuid.UUID, str], int] = {
        (seat_id, stat): won
        for seat_id, stat, won in session.execute(
            select(Trophy.seat_id, Trophy.stat, func.count())
            .where(
                Trophy.seat_id.in_(list(longest)),
                Trophy.day >= first,
                Trophy.day <= last,
            )
            .group_by(Trophy.seat_id, Trophy.stat)
        )
    }
    champions = {
        stat: {s.id for s in player_stats.first_places(server, totals[stat])}
        for stat in player_stats.STATS
    }
    return [
        Player(
            position=seat.position,
            stats=[
                Stat(
                    stat=stat,
                    value=totals[stat].get(seat.id, 0),
                    trophies=trophies.get((seat.id, stat), 0),
                    champion=seat.id in champions[stat],
                )
                for stat in player_stats.STATS
            ],
        )
        for seat in seats
    ]
