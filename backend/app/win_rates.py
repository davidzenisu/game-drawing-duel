"""Win rates: after each week, a player's characters get extra stars this
week against the players whose portraits clearly won their Arena matchups
against theirs last week.

A challenger counts for the player it portrays. In the Arena voted on last
week (`app.arena`, on the challengers of the week before), a vote for a
challenger portraying one player over one portraying another is a meeting
the first player won. Draws ("can't decide") and matchups of two portraits
of the same player count for nothing, and each voter's first
`rules.WIN_RATE_MATCHUPS_PER_VOTER` votes on a pair of players count, so no
one voter swings it. A player who won enough of their meetings with another
player (`rules.win_rate_wins_needed`: the fewer, the clearer the lead), from
at least `rules.WIN_RATE_MIN_VOTERS` voters, gets
`rules.win_rate_extra_stars`: each of their fighters gets them against a
challenger of that player, and a challenger of theirs gets them for each
fighter of that player. The fights themselves don't count. Until the first
Arena is over (a server's third week) there are none; speed mode sessions
have no weeks, so no Arena and no win rates.
"""

import uuid
from collections import Counter
from dataclasses import dataclass

from sqlalchemy import case, func, select
from sqlalchemy.orm import Session, aliased

from app import days, rules, speed
from app.models import ArenaVote, Character, Server, ServerSeat


@dataclass(frozen=True)
class Meetings:
    """A pair of players' meetings, from one side: how many it won, of how
    many, and how many voters they came from."""

    wins: int
    matchups: int
    voters: int


@dataclass(frozen=True)
class Record:
    """How `player`'s portraits did against `against`'s in last week's
    Arena: the meetings counted, how many `player` won, and how many voters
    they came from."""

    player: uuid.UUID
    against: uuid.UUID
    matchups: int
    wins: int
    voters: int

    @property
    def wins_needed(self) -> int | None:
        return rules.win_rate_wins_needed(self.matchups)

    @property
    def extra_stars(self) -> int:
        return rules.win_rate_extra_stars(self.wins, self.matchups, self.voters)


def meetings[P](
    votes: list[tuple[object, P, P]], per_voter: int | None
) -> dict[tuple[P, P], Meetings]:
    """Every pair of players' meetings, both ways, from `votes` of (voter,
    winner's player, loser's player) in the order cast: each voter's first
    `per_voter` on a pair of players count (all without a cap). Votes
    between two portraits of the same player count for nothing."""
    cast: Counter[tuple[object, frozenset]] = Counter()
    wins: Counter[tuple[P, P]] = Counter()
    matchups: Counter[tuple[P, P]] = Counter()
    voters: dict[tuple[P, P], set] = {}
    for voter, winner, loser in votes:
        if winner == loser:
            continue
        key = (voter, frozenset((winner, loser)))
        if per_voter is not None and cast[key] >= per_voter:
            continue
        cast[key] += 1
        wins[(winner, loser)] += 1
        for pair in ((winner, loser), (loser, winner)):
            matchups[pair] += 1
            voters.setdefault(pair, set()).add(voter)
    return {
        pair: Meetings(wins[pair], n, len(voters[pair])) for pair, n in matchups.items()
    }


def counted_week(server: Server, day: int) -> tuple[int, int]:
    """The first and last day of the week before `day`'s, whose Arena votes
    give the win rates of `day`'s week."""
    start = days.week_start(server, day)
    return start - 7, start - 1


def arena_week(server: Server, day: int) -> int:
    """The Arena whose votes give the win rates of `day`'s week: the one
    voted on during the week before (`app.arena`), on the challengers of the
    week before that."""
    return days.week_start(server, day) - 8


def _counted_meetings(
    session: Session, server: Server, week: int
) -> dict[tuple[uuid.UUID, uuid.UUID], Meetings]:
    """Every pair of players' meetings in the Arena of `week`, both ways:
    what `meetings` makes of its votes, counted by the database, a row per
    pair of players however many votes. Every fight asks for them (#628)."""
    winner, loser = aliased(Character), aliased(Character)
    won, lost = winner.subject_seat_id, loser.subject_seat_id
    # The pair of players in a fixed order, whoever won.
    first = case((won < lost, won), else_=lost)
    second = case((won < lost, lost), else_=won)
    votes = (
        select(
            ArenaVote.voter_seat_id.label("voter"),
            first.label("first"),
            second.label("second"),
            case((won < lost, 1), else_=0).label("first_won"),
            # Which of the voter's votes on the two players it is.
            func.row_number()
            .over(
                partition_by=(ArenaVote.voter_seat_id, first, second),
                order_by=(ArenaVote.voted_at, ArenaVote.id),
            )
            .label("nth"),
        )
        .join(winner, winner.id == ArenaVote.winner_id)
        .join(
            loser,
            loser.id
            == case(
                (ArenaVote.winner_id == ArenaVote.first_id, ArenaVote.second_id),
                else_=ArenaVote.first_id,
            ),
        )
        .where(
            ArenaVote.server_id == server.id,
            ArenaVote.week == week,
            won != lost,
        )
        .subquery()
    )
    counted: dict[tuple[uuid.UUID, uuid.UUID], Meetings] = {}
    for a, b, a_wins, matchups, voters in session.execute(
        select(
            votes.c.first,
            votes.c.second,
            func.sum(votes.c.first_won),
            func.count(),
            func.count(votes.c.voter.distinct()),
        )
        .where(votes.c.nth <= rules.WIN_RATE_MATCHUPS_PER_VOTER)
        .group_by(votes.c.first, votes.c.second)
    ):
        counted[a, b] = Meetings(a_wins, matchups, voters)
        counted[b, a] = Meetings(matchups - a_wins, matchups, voters)
    return counted


def records(session: Session, server: Server, day: int) -> list[Record]:
    """Every player's record against every other player in the Arena voted
    on in the week before `day`'s, both ways, by roster order."""
    if speed.is_speed(server):
        return []
    counted = _counted_meetings(session, server, arena_week(server, day))
    order = {s.id: s.position for s in server.seats}
    return [
        Record(player, against, m.matchups, m.wins, m.voters)
        for (player, against), m in sorted(
            counted.items(), key=lambda item: (order[item[0][0]], order[item[0][1]])
        )
    ]


def extra_stars(
    session: Session, server: Server, day: int
) -> dict[tuple[uuid.UUID, uuid.UUID], int]:
    """The extra stars a player's characters get against another player's on
    `day`, by (player, against); pairs without any are left out."""
    return {
        (r.player, r.against): r.extra_stars
        for r in records(session, server, day)
        if r.extra_stars
    }


@dataclass(frozen=True)
class FightExtraStars:
    challenger: int
    # By fighter, in the order given.
    fighters: list[int]


def for_fight(
    session: Session,
    seat: ServerSeat,
    day: int,
    challenger: Character,
    fighters: list[Character],
) -> FightExtraStars:
    """The extra stars of both sides of a fight on `day`."""
    extra = extra_stars(session, seat.server, day)
    against = challenger.subject_seat_id
    return FightExtraStars(
        challenger=sum(extra.get((against, f.subject_seat_id), 0) for f in fighters),
        fighters=[extra.get((f.subject_seat_id, against), 0) for f in fighters],
    )
