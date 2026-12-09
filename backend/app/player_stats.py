"""Player stats: how every player did in a week, a category at a time, each
a full ranking of the players (`ranking`). The week ranking shows them for
the ongoing week and the last finished one. Once a week is over, the first
place of each category wins a trophy (`Trophy`), worth
`rules.STARS_FOR_WEEK_STAT` stars as a gift to accept (`award`); tied first
places each win one. Speed mode sessions have none.

- `most-wins` (Giant Slayer): the fights won, of the ones they picked the fighters for
  (chance's don't count, as everywhere). A fight given up against an
  unwinnable challenger (`fights.unwinnable`) counts as won too.
- `most-boosted` (Grand Artist): the boost stars the challengers they drew got, counted in
  the week of their fight (as the week ranking), so a ranking never gives
  away a challenger that isn't fought yet. Secret during the ongoing week
  (`SECRET`): it would tell how strong a drawing is.
- `busy-streak` (Addict): the run of days up to the week's last one, across weeks,
  on which they did every daily step they could themselves: their title,
  drawing, boosts and fight (`_did_all`). A step with nothing to do doesn't
  break it. In the ongoing week, today counts once it's done, and doesn't
  break it before. Stored through each day that's over (`BusyStreakDay`),
  so working it out only checks the days since.
- `most-hurried` (Hurry Crew): the hurries they received, in the week of the
  day each hits (the day after it was sent), whether or not they drew that
  day. Today's count once they drew today's challenger, as they hit while
  drawing; until then, or if they don't draw, from tomorrow on, so the
  ranking never gives away a hurry before it hits.

A stat of the ongoing week only counts what the player it ranks has already
seen: one that would tell more is secret until the week is over.
- `most-prompted` (Prompt Engineer): the boost stars the challengers drawn
  from prompts they wrote got, counted in the week of their fight like
  Grand Artist. A challenger drawn from a premade title counts for nobody.
  Secret during the ongoing week, like Grand Artist.

Once a week is over, what each player's count is made of shows too: the
player's fights, the ones Giant Slayer counted among them (`week_fights`),
and who sent the hurries Hurry Crew counted (`received_hurries`), never their messages. Grand Artist's and
Prompt Engineer's challengers are the week ranking's own.
"""

import uuid
from collections import defaultdict
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import days, fights, pulls, rules
from app.models import (
    Boost,
    BusyStreakDay,
    ChallengerPrompt,
    Character,
    Fight,
    Gift,
    GiftDelivery,
    Hurry,
    Server,
    ServerSeat,
    Trophy,
)

STATS = ("most-wins", "most-boosted", "busy-streak", "most-hurried", "most-prompted")

# Hidden during the ongoing week.
SECRET = frozenset({"most-boosted", "most-prompted"})

NAMES = {
    "most-wins": "Giant Slayer",
    "most-boosted": "Grand Artist",
    "busy-streak": "Addict",
    "most-hurried": "Hurry Crew",
    "most-prompted": "Prompt Engineer",
}

# A challenger is fought this many days after it was drawn.
_FIGHT_AFTER_DRAWING = days.FIGHT_DAY_OFFSET - 1


@dataclass(frozen=True)
class Placed:
    seat: ServerSeat
    value: int
    # 1 for the first; tied players share a place, the next skips theirs.
    place: int


@dataclass(frozen=True)
class _Done:
    """The daily steps players did themselves, as (seat, day) pairs."""

    prompts: set[tuple[uuid.UUID, int]]
    drawings: set[tuple[uuid.UUID, int]]
    boosts: set[tuple[uuid.UUID, int]]
    fights: set[tuple[uuid.UUID, int]]


def _done(session: Session, server: Server, first: int, last: int) -> _Done:
    """What players did themselves from day `first` to day `last`."""
    seats = [s.id for s in server.seats]
    return _Done(
        prompts={
            tuple(row)
            for row in session.execute(
                select(ChallengerPrompt.author_seat_id, ChallengerPrompt.day).where(
                    ChallengerPrompt.author_seat_id.in_(seats),
                    ChallengerPrompt.day.between(first, last),
                    ChallengerPrompt.premade.is_(False),
                )
            )
        },
        drawings={
            tuple(row)
            for row in session.execute(
                select(Character.artist_seat_id, Character.day).where(
                    Character.server_id == server.id,
                    Character.assignment_id.is_(None),
                    Character.day.between(first, last),
                )
            )
        },
        boosts={
            tuple(row)
            for row in session.execute(
                select(Boost.booster_seat_id, Boost.day).where(
                    Boost.booster_seat_id.in_(seats),
                    Boost.by_chance.is_(False),
                    Boost.stars > 0,
                    Boost.day.between(first, last),
                )
            )
        },
        fights={
            tuple(row)
            for row in session.execute(
                select(Fight.owner_seat_id, Fight.day).where(
                    Fight.owner_seat_id.in_(seats),
                    Fight.by_chance.is_(False),
                    Fight.day.between(first, last),
                )
            )
        },
    )


def _did_all(
    session: Session, server: Server, seat: ServerSeat, day: int, done: _Done
) -> bool:
    """Whether `seat` did every step of `day` they could themselves. What's
    done is looked up first: whether there was anything to do only matters
    for what wasn't."""
    key = (seat.id, day)
    if key not in done.prompts and days.prompts_on(server, day):
        return False
    if (
        key not in done.drawings
        and days.prompt_to_draw(session, server, day, seat) is not None
    ):
        return False
    if key not in done.boosts and fights.boost_targets(session, server, day, seat):
        return False
    if key not in done.fights and fights.fight_challenger(session, server, day, seat):
        available = set(pulls.copies(session, seat)) - set(
            fights.resting(session, server, seat, day)
        )
        if available:
            return False
    return True


def _streak_through(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    done: _Done,
    stored: dict[int, int],
) -> dict[int, int]:
    """The seat's streak through `day`, a day that's over, and through every
    day it checked on the way, by day, to store: walks back from `day`
    until a day they missed a step (0) or one whose streak is `stored`."""
    kept_up: list[int] = []
    base = 0
    streaks: dict[int, int] = {}
    while day >= 1:
        if day in stored:
            base = stored[day]
            break
        if not _did_all(session, server, seat, day, done):
            streaks[day] = 0
            break
        kept_up.append(day)
        day -= 1
    # Up from where the walk stopped, each day kept up adds one.
    for added, kept_day in enumerate(reversed(kept_up), 1):
        streaks[kept_day] = base + added
    return streaks


def _busy_streaks(
    session: Session, server: Server, seats: list[ServerSeat], last: int
) -> dict[uuid.UUID, int]:
    """Every seat's busy streak up to `last`. Today isn't over: it only
    counts once it's done. Adds the streaks it worked out through the days
    that are over (`BusyStreakDay`), which go in with the request's next
    commit."""
    today = days.current_day(server)
    over = min(last, today - 1)
    stored: dict[uuid.UUID, dict[int, int]] = defaultdict(dict)
    for seat_id, day, streak in session.execute(
        select(BusyStreakDay.seat_id, BusyStreakDay.day, BusyStreakDay.streak).where(
            BusyStreakDay.seat_id.in_([s.id for s in seats]),
            BusyStreakDay.day <= over,
        )
    ):
        stored[seat_id][day] = streak
    # Only the days since the earliest seat's latest stored streak.
    since = min((max(stored[s.id], default=0) for s in seats), default=0) + 1
    done = _done(session, server, since, last)
    streaks: dict[uuid.UUID, int] = {}
    new: list[BusyStreakDay] = []
    for seat in seats:
        worked_out = _streak_through(session, server, seat, over, done, stored[seat.id])
        new += [
            BusyStreakDay(seat_id=seat.id, day=day, streak=streak)
            for day, streak in worked_out.items()
        ]
        through = worked_out.get(over, stored[seat.id].get(over, 0))
        if last == today and _did_all(session, server, seat, today, done):
            through += 1
        streaks[seat.id] = through
    if new:
        try:
            with session.begin_nested():
                session.add_all(new)
        except IntegrityError:
            pass  # Someone else stored them at the same time.
    return streaks


def _hurry_hit(server: Server):
    """Whether a hurry hit its target already: on a day that's over, or
    today once they drew today's challenger."""
    today = days.current_day(server)
    drew_today = (
        select(Character.id)
        .where(
            Character.server_id == server.id,
            Character.assignment_id.is_(None),
            Character.artist_seat_id == Hurry.target_seat_id,
            Character.day == today,
        )
        .exists()
    )
    return (Hurry.day < today) | ((Hurry.day == today) & drew_today)


def values(
    session: Session, server: Server, first: int, last: int
) -> dict[str, dict[uuid.UUID, int]]:
    """Every stat of every seat that joined, from day `first` to day `last`
    (the Addict streak up to `last`)."""
    seats = days.active_seats(server)
    ids = [s.id for s in seats]
    stats: dict[str, dict[uuid.UUID, int]] = {
        stat: dict.fromkeys(ids, 0) for stat in STATS
    }

    unwinnable = Fight.surrendered.is_(True) & (
        Fight.boosts >= rules.UNWINNABLE_STARS - rules.CHALLENGER_STARS
    )
    for seat_id, won in session.execute(
        select(Fight.owner_seat_id, func.count())
        .where(
            Fight.owner_seat_id.in_(ids),
            Fight.day >= first,
            Fight.day <= last,
            Fight.by_chance.is_(False),
            Fight.held.is_(False),
            Fight.fighters_win.is_(True) | unwinnable,
        )
        .group_by(Fight.owner_seat_id)
    ):
        stats["most-wins"][seat_id] = won

    drawn_from = first - _FIGHT_AFTER_DRAWING
    drawn_to = last - _FIGHT_AFTER_DRAWING
    authors = days.written_prompt_authors(session, server, drawn_from, drawn_to)
    for artist_id, day, boosted in session.execute(
        select(Character.artist_seat_id, Character.day, func.sum(Boost.stars))
        .join(Boost, Boost.challenger_id == Character.id)
        .where(
            Character.server_id == server.id,
            Character.assignment_id.is_(None),
            Character.day >= drawn_from,
            Character.day <= drawn_to,
        )
        .group_by(Character.id, Character.artist_seat_id, Character.day)
    ):
        if artist_id in stats["most-boosted"]:
            stats["most-boosted"][artist_id] += boosted or 0
        author_id = authors.get((artist_id, day))
        if author_id in stats["most-prompted"]:
            stats["most-prompted"][author_id] += boosted or 0

    for seat_id, hurried in session.execute(
        select(Hurry.target_seat_id, func.count())
        .where(
            Hurry.target_seat_id.in_(ids),
            Hurry.day >= first,
            Hurry.day <= last,
            _hurry_hit(server),
        )
        .group_by(Hurry.target_seat_id)
    ):
        stats["most-hurried"][seat_id] = hurried

    stats["busy-streak"] = _busy_streaks(session, server, seats, last)
    return stats


def week_fights(
    session: Session, server: Server, seat: ServerSeat, first: int, last: int
) -> list[Fight]:
    """Every fight `seat` had from day `first` to day `last`, picked or by
    chance, won, lost or given up, by day (One more fights after the day's
    own), but not wins held for a One more chain that hasn't ended. Giant
    Slayer counts the ones they won with the fighters they picked, and the
    ones they gave up against an unwinnable challenger."""
    return list(
        session.scalars(
            select(Fight)
            .where(
                Fight.owner_seat_id == seat.id,
                Fight.day >= first,
                Fight.day <= last,
                Fight.held.is_(False),
            )
            .order_by(Fight.day, Fight.one_more)
        )
    )


def received_hurries(
    session: Session, server: Server, seat: ServerSeat, first: int, last: int
) -> list[Hurry]:
    """The hurries that hit `seat` from day `first` to day `last`, the ones
    Hurry Crew counts: by day, then in the order they were sent."""
    return list(
        session.scalars(
            select(Hurry)
            .where(
                Hurry.target_seat_id == seat.id,
                Hurry.day >= first,
                Hurry.day <= last,
                _hurry_hit(server),
            )
            .order_by(Hurry.day, Hurry.sent_at, Hurry.id)
        )
    )


def portrayed(session: Session, server: Server, week_end: int) -> dict[uuid.UUID, int]:
    """How many of the challengers the week ending on `week_end` ranks
    (fought that week, as `app.finale.ranking`) portray each seat, of the
    ones drawn so far."""
    first = days.week_start(server, week_end)
    return dict(
        session.execute(
            select(Character.subject_seat_id, func.count())
            .where(
                Character.server_id == server.id,
                Character.assignment_id.is_(None),
                Character.day >= first - _FIGHT_AFTER_DRAWING,
                Character.day <= week_end - _FIGHT_AFTER_DRAWING,
            )
            .group_by(Character.subject_seat_id)
        ).all()
    )


def ranking(server: Server, by_seat: dict[uuid.UUID, int]) -> list[Placed]:
    """The players who joined, best first (then in roster order), with their
    place: tied players share one."""
    seats = sorted(
        days.active_seats(server), key=lambda s: (-by_seat.get(s.id, 0), s.position)
    )
    placed: list[Placed] = []
    for i, seat in enumerate(seats):
        value = by_seat.get(seat.id, 0)
        place = placed[-1].place if placed and placed[-1].value == value else i + 1
        placed.append(Placed(seat, value, place))
    return placed


def first_places(server: Server, by_seat: dict[uuid.UUID, int]) -> list[ServerSeat]:
    """The players who share the first place, none if it's 0."""
    return [p.seat for p in ranking(server, by_seat) if p.place == 1 and p.value > 0]


def week_number(server: Server, day: int) -> int:
    """The week `day` falls in: week 1 is the launch week (Monday to Sunday,
    so it may be short)."""
    return (days.week_start(server, day) - days.week_start(server, 1)) // 7 + 1


def award(session: Session, server: Server, day: int) -> list[Trophy | Gift]:
    """The trophies of the week that ends on `day`, and the gifts of their
    stars, to add to the session."""
    stats = values(session, server, days.week_start(server, day), day)
    awarded: list[Trophy | Gift] = []
    for stat in STATS:
        winners = first_places(server, stats[stat])
        if not winners:
            continue
        awarded.extend(Trophy(seat_id=s.id, stat=stat, day=day) for s in winners)
        awarded.append(
            Gift(
                message=f"Trophy: {NAMES[stat]} in week {week_number(server, day)}!",
                pulls=0,
                stars=rules.STARS_FOR_WEEK_STAT,
                server_id=server.id,
                deliveries=[GiftDelivery(seat_id=seat.id) for seat in winners],
            )
        )
    return awarded


def trophies(session: Session, server: Server) -> dict[str, dict[uuid.UUID, int]]:
    """How many trophies each seat won so far, by stat."""
    counts: dict[str, dict[uuid.UUID, int]] = defaultdict(dict)
    for seat_id, stat, won in session.execute(
        select(Trophy.seat_id, Trophy.stat, func.count())
        .where(Trophy.seat_id.in_([s.id for s in server.seats]))
        .group_by(Trophy.seat_id, Trophy.stat)
    ):
        counts[stat][seat_id] = won
    return counts
