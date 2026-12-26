"""The Arena: every player votes on matchups of two challengers, and the
Arena's top 3 by everyone's votes become Arena winners, for the Arena banner.

Week X's challengers are drawn, boosted and fought in week X (they count for
the week of their fight, like in the finale). Once week X is over, its
finale crowns its weekly heroes; the Arena of week X opens with all the
others, and everyone votes on it through week X+1. Once week X+1 is over,
the Arena's top 3 are crowned Arena winners and join the gacha pool as a
legend, a hero and an adventurer by place; the other challengers leave the Arena. So the
Arena only ever holds a past week's challengers, never the present one's,
and the first one opens in a server's second week. A week that leaves fewer
than `MIN_CHALLENGERS` to vote on (too few drawn, like in a launch week that
ends before the first fights) has none.

A player never gets a matchup with a drawing of their own, and votes on each
pair once: for one of them, or a draw ("can't decide"). A day's first
`rules.ARENA_PACK` votes earn `rules.ARENA_PACK_STARS` stars; voting goes on
after them, unrewarded, up to the day's cap (`rules.arena_daily_cap`): as
many as they like, as long as a pack's pairs stay for every day left. Matchups are picked by the fewest
votes first, then balancing the pairs of players the challengers portray,
then by close ratings. The ratings (`rules.arena_ratings`) are computed from
all of the Arena's votes at once, each voter weighing
`rules.ARENA_VOTER_WEIGHT_CAP` votes at most, and stay secret until it's
decided. Speed
mode sessions have no weeks, so no Arena.
"""

import itertools
import random
import uuid
from collections import Counter
from collections.abc import Collection, Iterable
from dataclasses import dataclass, replace

from sqlalchemy import case, func, insert, or_, select, union_all
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, aliased, selectinload

from app import days, finale, rules, speed, stars
from app.models import (
    ArenaHero,
    ArenaResult,
    ArenaVote,
    Character,
    Server,
    ServerSeat,
    WeeklyHero,
)

# An Arena is voted on for the 7 days of the week after its challengers'.
DAYS = 7

# A matchup takes two challengers: with fewer, there's no Arena that week.
MIN_CHALLENGERS = 2


def open_week(server: Server, day: int) -> int | None:
    """The Arena open on `day`: the last day of the week before (its
    challengers' week); None in the first week and in speed mode. There's
    only one if the week left enough challengers (`MIN_CHALLENGERS`)."""
    if speed.is_speed(server):
        return None
    week = days.week_start(server, day) - 1
    return week if week >= finale.finale_day(server, 1) else None


def ends_on(week: int) -> int:
    """The last day to vote in the Arena of `week`."""
    return week + DAYS


def challengers(
    session: Session, server: Server, week: int, *, ranked: bool = True
) -> list[Character]:
    """The Arena of `week`'s challengers: the ones fought that week, but its
    weekly heroes, in the order of their week's ranking, or in no particular
    order without `ranked` (cheaper). Its finale must be decided
    (`finale.settle`)."""
    heroes = finale.heroes_of(session, server, week)
    if not ranked:
        drawn_from, drawn_to = days.drawn_for_fights(week - 6, week)
        return [
            c
            for c in session.scalars(
                select(Character)
                .where(
                    Character.server_id == server.id,
                    Character.assignment_id.is_(None),
                    Character.day >= drawn_from,
                    Character.day <= drawn_to,
                )
                .order_by(Character.created_at, Character.id)
            )
            if c.id not in heroes
        ]
    return [
        r.challenger
        for r in finale.ranking(session, server, week)
        if r.challenger.id not in heroes
    ]


def votes_of(session: Session, server: Server, week: int) -> list[ArenaVote]:
    """Every vote of the Arena of `week`, for its ranking. There can be
    thousands: a decided Arena's rankings are stored (`results`), and what
    runs on every vote or `/today` counts them in SQL instead (`tally`,
    `_votes_by_day`)."""
    return list(
        session.scalars(
            select(ArenaVote).where(
                ArenaVote.server_id == server.id, ArenaVote.week == week
            )
        )
    )


def _pair(a: uuid.UUID, b: uuid.UUID) -> tuple[uuid.UUID, uuid.UUID]:
    """A pair in its fixed order."""
    return (a, b) if str(a) < str(b) else (b, a)


@dataclass(frozen=True)
class Standing:
    challenger: Character
    rating: float
    # Its score in its matchups (a draw counts a half), and how many.
    score: float
    matchups: int
    # The average win share of the challengers it met, once per matchup
    # (`rules.arena_opponents`); None without matchups.
    opponents: float | None = None
    # The matchups it needs to be ranked: `rules.ARENA_MIN_MATCHUPS`, or
    # `rules.ARENA_PERSONAL_MIN_MATCHUPS` in a player's own ranking.
    min_matchups: int = rules.ARENA_MIN_MATCHUPS

    @property
    def qualified(self) -> bool:
        """Whether it took part in enough matchups to be ranked, and
        crowned (`min_matchups`)."""
        return rules.arena_qualified(self.matchups, self.min_matchups)


def standings(
    entries: list[Character],
    votes: list[ArenaVote],
    *,
    min_matchups: int = rules.ARENA_MIN_MATCHUPS,
    weighted: bool = True,
) -> list[Standing]:
    """The Arena's challengers best first (`rules.arena_order`): the ones
    with `min_matchups` ranked by their rating, then the others, unranked.
    From `entries` in the order of their week's ranking. Unless `weighted`,
    every vote weighs the same."""
    index = {c.id: i for i, c in enumerate(entries)}
    matchups = []
    voters = []
    for vote in votes:
        if vote.first_id not in index or vote.second_id not in index:
            continue
        i, j = index[vote.first_id], index[vote.second_id]
        score = (
            0.5 if vote.winner_id is None else float(vote.winner_id == vote.first_id)
        )
        matchups.append((i, j, score))
        voters.append(vote.voter_seat_id)
    # Each voter weighs `rules.ARENA_VOTER_WEIGHT_CAP` votes at most in the
    # ratings; the matchups and scores count every vote.
    cast = Counter(voters)
    weights = [rules.arena_voter_weight(cast[v]) for v in voters] if weighted else None
    ratings = rules.arena_ratings(len(entries), matchups, weights=weights)
    opponents = rules.arena_opponents(len(entries), matchups)
    scores = [0.0] * len(entries)
    counts = [0] * len(entries)
    for i, j, score in matchups:
        scores[i] += score
        scores[j] += 1 - score
        counts[i] += 1
        counts[j] += 1
    return [
        Standing(
            entries[i], ratings[i], scores[i], counts[i], opponents[i], min_matchups
        )
        for i in rules.arena_order(len(entries), matchups, ratings, min_matchups)
    ]


def personal_standings(
    entries: list[Character], votes: list[ArenaVote], seat: ServerSeat
) -> list[Standing]:
    """`seat`'s own ranking of an Arena, best first: from their votes alone,
    each weighing the same, every challenger they voted on at least once
    ranked (`rules.ARENA_PERSONAL_MIN_MATCHUPS`), then the others, not voted
    on. Their own drawings are left out, as they never vote on them."""
    return standings(
        [c for c in entries if c.artist_seat_id != seat.id],
        _mine(votes, seat),
        min_matchups=rules.ARENA_PERSONAL_MIN_MATCHUPS,
        weighted=False,
    )


@dataclass(frozen=True)
class ArenaState:
    """A player's Arena on a day."""

    # The Arena open today; None when there's none (the first week, a
    # week with too few challengers before it, speed mode).
    week: int | None = None
    # How many challengers it holds, and how many pairs you can vote on.
    challengers: int = 0
    # Your votes today, and the most you can cast today.
    votes_today: int = 0
    cap: int = 0
    # Whether today's pack earned its stars already.
    rewarded: bool = False
    # The next matchup to vote on, None at the cap or without pairs left,
    # and the one after it, to show below it (None if it's the day's last).
    matchup: tuple[Character, Character] | None = None
    next_matchup: tuple[Character, Character] | None = None

    @property
    def pack(self) -> int:
        """The votes today's stars take: the pack, or the cap if lower."""
        return min(rules.ARENA_PACK, self.cap)


def _mine(votes: list[ArenaVote], seat: ServerSeat) -> list[ArenaVote]:
    return [v for v in votes if v.voter_seat_id == seat.id]


def _subjects(a: uuid.UUID, b: uuid.UUID) -> tuple[str, str]:
    """A pair of portrayed players, in a fixed order."""
    return tuple(sorted((str(a), str(b))))


@dataclass(frozen=True)
class Tally:
    """An Arena's votes so far, everyone's, as far as picking matchups
    (`_matchups`) needs them."""

    # Per challenger: the votes on it, and its score in them (a draw counts
    # a half).
    counts: Counter[uuid.UUID]
    scores: Counter[uuid.UUID]
    # The votes between each two portrayed players (`_subjects`).
    met: Counter[tuple[str, str]]

    @property
    def votes(self) -> int:
        """How many votes there are, each on two challengers."""
        return self.counts.total() // 2

    @classmethod
    def of(cls, entries: list[Character], votes: list[ArenaVote]) -> Tally:
        """Of `votes` already loaded, on the challengers `entries`."""
        subjects = {c.id: c.subject_seat_id for c in entries}
        result = cls(Counter(), Counter(), Counter())
        for v in votes:
            for side in (v.first_id, v.second_id):
                result.counts[side] += 1
                result.scores[side] += (
                    0.5 if v.winner_id is None else float(v.winner_id == side)
                )
            result.met[_subjects(subjects[v.first_id], subjects[v.second_id])] += 1
        return result


def tally(session: Session, server: Server, week: int) -> Tally:
    """The `Tally` of the Arena of `week`, counted by the database: a row per
    challenger and per pair of portrayed players, however many votes."""
    in_week = (ArenaVote.server_id == server.id, ArenaVote.week == week)
    sides = union_all(
        *(
            select(
                side.label("challenger_id"),
                # In half points, so the sum stays a whole number.
                case(
                    (ArenaVote.winner_id.is_(None), 1),
                    (ArenaVote.winner_id == side, 2),
                    else_=0,
                ).label("halves"),
            ).where(*in_week)
            for side in (ArenaVote.first_id, ArenaVote.second_id)
        )
    ).subquery()
    result = Tally(Counter(), Counter(), Counter())
    for challenger_id, count, halves in session.execute(
        select(sides.c.challenger_id, func.count(), func.sum(sides.c.halves)).group_by(
            sides.c.challenger_id
        )
    ):
        result.counts[challenger_id] = count
        result.scores[challenger_id] = halves / 2
    first, second = aliased(Character), aliased(Character)
    for a, b, count in session.execute(
        select(first.subject_seat_id, second.subject_seat_id, func.count())
        .select_from(ArenaVote)
        .join(first, first.id == ArenaVote.first_id)
        .join(second, second.id == ArenaVote.second_id)
        .where(*in_week)
        .group_by(first.subject_seat_id, second.subject_seat_id)
    ):
        # Either player may come first.
        result.met[_subjects(a, b)] += count
    return result


def _votes_by_day(session: Session, seat: ServerSeat, week: int) -> Counter[int]:
    """How many votes `seat` cast on each day of the Arena of `week`."""
    rows = session.execute(
        select(ArenaVote.day, func.count())
        .where(ArenaVote.voter_seat_id == seat.id, ArenaVote.week == week)
        .group_by(ArenaVote.day)
    )
    return Counter({day: count for day, count in rows})


def _drawn_by(session: Session, server: Server, week: int) -> Counter[uuid.UUID]:
    """How many of the Arena of `week`'s challengers (`challengers`) each
    seat drew, counted by the database."""
    drawn_from, drawn_to = days.drawn_for_fights(week - 6, week)
    heroes = select(WeeklyHero.character_id).where(
        WeeklyHero.server_id == server.id,
        WeeklyHero.day == week,
        WeeklyHero.character_id.is_not(None),
    )
    rows = session.execute(
        select(Character.artist_seat_id, func.count())
        .where(
            Character.server_id == server.id,
            Character.assignment_id.is_(None),
            Character.day >= drawn_from,
            Character.day <= drawn_to,
            Character.id.not_in(heroes),
        )
        .group_by(Character.artist_seat_id)
    )
    return Counter({seat_id: count for seat_id, count in rows})


def _voted_pairs(
    session: Session, seat: ServerSeat, week: int
) -> dict[tuple[uuid.UUID, uuid.UUID], int]:
    """The pairs `seat` voted on in the Arena of `week`, in their fixed
    order (`_pair`), with the day of each vote."""
    return {
        (first, second): day
        for first, second, day in session.execute(
            select(ArenaVote.first_id, ArenaVote.second_id, ArenaVote.day).where(
                ArenaVote.voter_seat_id == seat.id, ArenaVote.week == week
            )
        )
    }


def _pairs(
    entries: list[Character], seat: ServerSeat
) -> list[tuple[Character, Character]]:
    """Every pair of the Arena `seat` can vote on: none with a drawing of
    their own."""
    theirs = [c for c in entries if c.artist_seat_id != seat.id]
    return list(itertools.combinations(theirs, 2))


def _matchups(
    server: Server,
    seat: ServerSeat,
    day: int,
    entries: list[Character],
    voted: Collection[tuple[uuid.UUID, uuid.UUID]],
    cast: Tally,
    count: int,
) -> list[tuple[Character, Character]]:
    """The next `count` pairs for `seat` to vote on, the first one first,
    from the pairs they `voted` on (`_pair`) and everyone's votes (`cast`):
    the fewest votes between both first, then the pair of portrayed players
    that met the least, then the closest win shares (their score per
    matchup, with a draw to start from: as quick as it gets, unlike the
    ratings, which only the ranking needs); random among the rest, the same
    until something changes. The ones after the first are picked as if the
    ones before were voted on. Each is shown in random order."""
    left = [p for p in _pairs(entries, seat) if _pair(p[0].id, p[1].id) not in voted]
    if not left:
        return []
    counts = cast.counts.copy()
    met = cast.met.copy()
    shares = {c.id: (cast.scores[c.id] + 0.5) / (counts[c.id] + 1) for c in entries}
    rng = random.Random(f"{server.id}:{seat.id}:{day}:{len(voted)}:{cast.votes}")
    rng.shuffle(left)

    def key(pair: tuple[Character, Character]) -> tuple:
        a, b = pair
        return (
            counts[a.id] + counts[b.id],
            met[_subjects(a.subject_seat_id, b.subject_seat_id)],
            abs(shares[a.id] - shares[b.id]),
        )

    picked = []
    while left and len(picked) < count:
        a, b = min(left, key=key)
        left.remove((a, b))
        picked.append((a, b) if rng.random() < 0.5 else (b, a))
        # As if it were voted on.
        counts[a.id] += 1
        counts[b.id] += 1
        met[_subjects(a.subject_seat_id, b.subject_seat_id)] += 1
    return picked


def _pack_reason(day: int) -> str:
    return f"arena-pack:{day}"


def state(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    *,
    with_matchup: bool = True,
) -> ArenaState:
    """`seat`'s Arena on `day`, with its next matchup unless not
    `with_matchup`. The finales must be decided (`finale.settle`). A few
    queries for the Arena, whatever its size: its challengers (not ranked:
    matchups don't need their week's ranking) and your votes, both only
    counted without the matchup, and everyone's votes, counted (`tally`)."""
    week = open_week(server, day)
    if week is None:
        return ArenaState()
    if with_matchup:
        entries = challengers(session, server, week, ranked=False)
        if len(entries) < MIN_CHALLENGERS:
            return ArenaState()
        voted = _voted_pairs(session, seat, week)
        return _state(session, server, seat, day, week, entries, voted)
    drawn = _drawn_by(session, server, week)
    if drawn.total() < MIN_CHALLENGERS:
        return ArenaState()
    by_day = _votes_by_day(session, seat, week)
    return _counted(session, server, seat, day, week, drawn, by_day)


def _counted(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    week: int,
    drawn: Counter[uuid.UUID],
    by_day: Counter[int],
    rewarded: bool | None = None,
) -> ArenaState:
    """`seat`'s Arena of `week` on `day`, without its matchups, from how
    many of its challengers each seat drew (`_drawn_by`) and how many votes
    `seat` cast on each day; whether today's pack earned its stars is looked
    up unless `rewarded`."""
    theirs = drawn.total() - drawn[seat.id]
    pairs = theirs * (theirs - 1) // 2  # As many as `_pairs` gives.
    before = sum(n for d, n in by_day.items() if d < day)
    return ArenaState(
        week=week,
        challengers=drawn.total(),
        votes_today=by_day[day],
        cap=rules.arena_daily_cap(pairs - before, ends_on(week) - day + 1),
        rewarded=bool(stars.granted(session, seat.id, [_pack_reason(day)]))
        if rewarded is None
        else rewarded,
    )


def _state(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    week: int,
    entries: list[Character],
    voted: dict[tuple[uuid.UUID, uuid.UUID], int],
    rewarded: bool | None = None,
) -> ArenaState:
    """`_counted` with the next matchups, from the pairs `seat` voted on
    (`_voted_pairs`)."""
    drawn = Counter(c.artist_seat_id for c in entries)
    state = _counted(
        session, server, seat, day, week, drawn, Counter(voted.values()), rewarded
    )
    left = state.cap - state.votes_today
    if left <= 0:
        return state
    cast = tally(session, server, week)
    upcoming = _matchups(server, seat, day, entries, voted, cast, min(2, left))
    return replace(
        state,
        matchup=upcoming[0] if upcoming else None,
        next_matchup=upcoming[1] if len(upcoming) > 1 else None,
    )


class VoteRejected(Exception):
    pass


def vote(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    pair: tuple[uuid.UUID, uuid.UUID],
    winner: uuid.UUID | None,
) -> ArenaState:
    """Votes for `winner`, one of `pair`, or a draw without one; earns the
    day's pack stars with its last vote. Commits. Raises `VoteRejected`.
    Answers with the Arena after the vote: its challengers and the pairs you
    voted on are loaded once, everyone's votes only counted (`tally`)."""
    week = open_week(server, day)
    if week is None:
        raise VoteRejected("The Arena isn't open")
    a, b = pair
    if a == b:
        raise VoteRejected("A matchup takes two challengers")
    if winner is not None and winner not in pair:
        raise VoteRejected("The winner must be one of the matchup")
    in_arena = challengers(session, server, week, ranked=False)
    if len(in_arena) < MIN_CHALLENGERS:
        raise VoteRejected("The Arena isn't open")
    voted = _voted_pairs(session, seat, week)
    drawn = Counter(c.artist_seat_id for c in in_arena)
    current = _counted(session, server, seat, day, week, drawn, Counter(voted.values()))
    if current.votes_today >= current.cap:
        raise VoteRejected("That's all for today")
    entries = {c.id: c for c in in_arena}
    if a not in entries or b not in entries:
        raise VoteRejected("Both challengers must be in the Arena")
    if seat.id in (entries[a].artist_seat_id, entries[b].artist_seat_id):
        raise VoteRejected("You can't vote on your own drawings")
    first, second = _pair(a, b)
    if (first, second) in voted:
        raise VoteRejected("You voted on this matchup already")
    cast = ArenaVote(
        server_id=server.id,
        voter_seat_id=seat.id,
        week=week,
        day=day,
        first_id=first,
        second_id=second,
        winner_id=winner,
    )
    session.add(cast)
    earned = current.votes_today + 1 >= current.pack and not current.rewarded
    if earned:
        session.add(stars.grant(seat.id, _pack_reason(day), rules.ARENA_PACK_STARS))
    try:
        session.commit()
    except IntegrityError as error:
        # Cast at the same time elsewhere.
        session.rollback()
        raise VoteRejected("You voted on this matchup already") from error
    voted[first, second] = day
    rewarded = current.rewarded or earned
    return _state(session, server, seat, day, week, in_arena, voted, rewarded)


def _decide(session: Session, server: Server, week: int) -> list[ArenaHero]:
    """The Arena's result: the top of its ranking crowned, as many as took
    part in enough matchups (up to `rules.ARENA_RARITIES`), each character
    taking the rarity of its place; one row without a character if none
    did, so it counts as decided."""
    ranked = [
        s
        for s in standings(
            challengers(session, server, week), votes_of(session, server, week)
        )
        if s.qualified
    ]
    if not ranked:
        return [ArenaHero(server_id=server.id, week=week)]
    heroes = []
    for place, (s, rarity) in enumerate(zip(ranked, rules.ARENA_RARITIES), 1):
        s.challenger.rarity = rarity.value
        heroes.append(
            ArenaHero(
                server_id=server.id,
                week=week,
                character_id=s.challenger.id,
                place=place,
                rarity=rarity.value,
                rating=s.rating,
                score=s.score,
                matchups=s.matchups,
            )
        )
    return heroes


def settle(session: Session, server: Server) -> None:
    """Decides every Arena whose week of votes is over and isn't yet, once
    its finale is. Commits."""
    if speed.is_speed(server):
        return
    today = days.current_day(server)
    decided = set(
        session.scalars(select(ArenaHero.week).where(ArenaHero.server_id == server.id))
    )
    finales = set(
        session.scalars(select(WeeklyHero.day).where(WeeklyHero.server_id == server.id))
    )
    heroes = []
    week = finale.finale_day(server, 1)
    while ends_on(week) < today:
        if week not in decided and week in finales:
            heroes.extend(_decide(session, server, week))
        week += 7
    if not heroes:
        return
    session.add_all(heroes)
    try:
        session.commit()
    except IntegrityError:
        session.rollback()  # Someone else decided it at the same time.


def latest_week(session: Session, server: Server) -> int | None:
    """The latest decided Arena, with or without winners."""
    return session.scalar(
        select(func.max(ArenaHero.week)).where(ArenaHero.server_id == server.id)
    )


def winners_of(session: Session, server: Server, week: int) -> list[ArenaHero]:
    """The winners the Arena of `week` crowned, by place."""
    return list(
        session.scalars(
            select(ArenaHero)
            .where(
                ArenaHero.server_id == server.id,
                ArenaHero.week == week,
                ArenaHero.character_id.is_not(None),
            )
            .order_by(ArenaHero.place)
            .options(selectinload(ArenaHero.character))
        )
    )


def latest_winners(session: Session, server: Server) -> list[ArenaHero]:
    """The winners of the latest decided Arena, by place; none if it had
    none, or before the first one."""
    week = latest_week(session, server)
    return [] if week is None else winners_of(session, server, week)


def ranking(
    session: Session,
    server: Server,
    week: int,
    winners: list[ArenaHero] | None = None,
    *,
    entries: list[Character] | None = None,
    votes: list[ArenaVote] | None = None,
) -> list[Standing]:
    """The decided Arena of `week`, best first: its winners first, by place,
    then the others by their standing, the ones without enough matchups
    last. `winners`, `entries` and `votes` are `winners_of`'s,
    `challengers`' and `votes_of`'s, if already loaded."""
    ranked = standings(
        challengers(session, server, week) if entries is None else entries,
        votes_of(session, server, week) if votes is None else votes,
    )
    if winners is None:
        winners = winners_of(session, server, week)
    places = {h.character_id: h.place for h in winners}
    standing = {s.challenger.id: i for i, s in enumerate(ranked)}
    return sorted(
        ranked,
        key=lambda s: places.get(
            s.challenger.id, len(places) + 1 + standing[s.challenger.id]
        ),
    )


@dataclass(frozen=True)
class Result:
    """A `Standing` in a decided Arena, as stored (`ArenaResult`): with the
    challenger's id only."""

    challenger_id: uuid.UUID
    rating: float
    score: float
    matchups: int
    opponents: float | None
    min_matchups: int

    @property
    def qualified(self) -> bool:
        """As `Standing.qualified`."""
        return rules.arena_qualified(self.matchups, self.min_matchups)


def results(
    session: Session, server: Server, seat: ServerSeat, weeks: Iterable[int]
) -> dict[int, tuple[list[Result], list[Result]]]:
    """Everyone's ranking (`ranking`) and `seat`'s own (`personal_standings`)
    of the Arenas of `weeks`, best first. A decided Arena's are stored
    (`ArenaResult`) the first time anyone asks, every player's at once, so
    its votes are loaded once and not again (#628). They go in with the
    request's next commit."""
    weeks = set(weeks)
    everyones: dict[int, list[Result]] = {week: [] for week in weeks}
    own: dict[int, list[Result]] = {week: [] for week in weeks}
    for week, is_everyones, *values in session.execute(
        select(
            ArenaResult.week,
            ArenaResult.seat_id.is_(None),
            ArenaResult.character_id,
            ArenaResult.rating,
            ArenaResult.score,
            ArenaResult.matchups,
            ArenaResult.opponents,
        )
        .where(
            ArenaResult.server_id == server.id,
            ArenaResult.week.in_(weeks),
            or_(ArenaResult.seat_id.is_(None), ArenaResult.seat_id == seat.id),
        )
        .order_by(ArenaResult.place)
    ):
        if is_everyones:
            everyones[week].append(Result(*values, rules.ARENA_MIN_MATCHUPS))
        else:
            own[week].append(Result(*values, rules.ARENA_PERSONAL_MIN_MATCHUPS))
    for week in sorted(weeks):
        if not everyones[week] or not own[week]:
            computed = _computed_results(session, server, week)
            everyones[week], own[week] = computed[None], computed[seat.id]
    return {week: (everyones[week], own[week]) for week in weeks}


def _computed_results(
    session: Session, server: Server, week: int
) -> dict[uuid.UUID | None, list[Result]]:
    """The Arena of `week`'s rankings from its votes, by seat, everyone's
    under None; stored if it's decided."""
    entries = challengers(session, server, week)
    votes = votes_of(session, server, week)
    ranked = {None: ranking(session, server, week, entries=entries, votes=votes)}
    for seat in server.seats:
        ranked[seat.id] = personal_standings(entries, votes, seat)
    computed = {
        seat_id: [
            Result(
                s.challenger.id,
                s.rating,
                s.score,
                s.matchups,
                s.opponents,
                s.min_matchups,
            )
            for s in standings_
        ]
        for seat_id, standings_ in ranked.items()
    }
    decided = select(ArenaHero.id).where(
        ArenaHero.server_id == server.id, ArenaHero.week == week
    )
    if session.scalar(decided.limit(1)) is None:
        return computed
    there = set(
        session.scalars(
            select(ArenaResult.seat_id)
            .where(ArenaResult.server_id == server.id, ArenaResult.week == week)
            .distinct()
        )
    )
    rows = [
        {
            "server_id": server.id,
            "week": week,
            "seat_id": seat_id,
            "character_id": r.challenger_id,
            "place": place,
            "rating": r.rating,
            "score": r.score,
            "matchups": r.matchups,
            "opponents": r.opponents,
        }
        for seat_id, results_ in computed.items()
        if seat_id not in there
        for place, r in enumerate(results_, 1)
    ]
    if rows:
        try:
            with session.begin_nested():
                session.execute(insert(ArenaResult), rows)
        except IntegrityError:
            pass  # Someone else stored them at the same time.
    return computed


def decided_rankings(
    session: Session, server: Server, seat: ServerSeat, week: int
) -> tuple[list[Standing], list[Standing]]:
    """`results` of one decided Arena, with its challengers."""
    everyone, personal = results(session, server, seat, [week])[week]
    ids = [r.challenger_id for r in everyone]
    characters = {
        c.id: c for c in session.scalars(select(Character).where(Character.id.in_(ids)))
    }

    def standings_of(ranked: list[Result]) -> list[Standing]:
        return [
            Standing(
                characters[r.challenger_id],
                r.rating,
                r.score,
                r.matchups,
                r.opponents,
                r.min_matchups,
            )
            for r in ranked
        ]

    return standings_of(everyone), standings_of(personal)
