"""Achievements: goals each player reaches on their own, each rewarded once
with stars they collect (`collect`). Progress is worked out from the game
itself, nothing is stored but the collected rewards: a `StarGrant` whose
reason is `achievement:<key>`.

- `artist:<position>`: own every starter hero (setup drawing) drawn by
  another player. Your own drawings are yours from the start.
- `portrait:<position>`: own every starter hero portraying a player, you
  included.
- `rarity:<rarity>`: own every starter hero of a rarity.
- `wins:<n>`: win n fights you picked the fighters for (chance's wins earn
  nothing, as everywhere). One more fights count once their chain ends.
- `streak:<n>`: win n of those fights in a row; a lost one starts over,
  days without one of your own fights don't. A fight given up counts as a
  lost one, except against an unwinnable challenger (`fights.unwinnable`),
  which counts for nothing here: neither a win nor a loss.
- `close:<n>`: win n of those fights by exactly one star (a close call),
  win rate extra stars included, like 9 against 8.
- `slayer:<n>` (King Slayer): win one of those fights against a challenger
  of n stars or more, its boost and extra stars included; one fight can
  reach several levels.

A speed mode session lists no wins, streaks, close calls or King Slayer
levels it can't reach
(above `ACHIEVEMENT_SPEED_MAX_GOAL`), so they can't be collected there.
"""

from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, load_only

from app import fights as fight_rules
from app import pulls, speed, stars
from app.models import Character, Fight, Fighter, Server, ServerSeat, StarGrant
from app.rules import (
    ACHIEVEMENT_CLOSE_CALLS,
    ACHIEVEMENT_FIGHT_STARS,
    ACHIEVEMENT_PLAYER_STARS,
    ACHIEVEMENT_RARITY_STARS,
    ACHIEVEMENT_SLAYER,
    ACHIEVEMENT_SPEED_MAX_GOAL,
    ACHIEVEMENT_STREAKS,
    ACHIEVEMENT_WINS,
    Rarity,
)

REASON_PREFIX = "achievement:"


@dataclass(frozen=True)
class Achievement:
    key: str
    # "artist", "portrait", "rarity", "wins", "streak", "close" or "slayer".
    kind: str
    # The player of an artist or portrait achievement.
    position: int | None
    # The rarity of a rarity achievement.
    rarity: Rarity | None
    goal: int
    # Towards the goal, at most the goal.
    progress: int
    stars: int
    collected: bool

    @property
    def done(self) -> bool:
        return self.progress >= self.goal


def player_stars(server: Server) -> int:
    """The reward of an artist or portrait achievement: fewer players, more
    stars."""
    players = len(server.seats)
    lowest, highest = min(ACHIEVEMENT_PLAYER_STARS), max(ACHIEVEMENT_PLAYER_STARS)
    return ACHIEVEMENT_PLAYER_STARS[min(max(players, lowest), highest)]


@dataclass(frozen=True)
class _FightTally:
    wins: int
    # The most won in a row.
    best_streak: int
    # The wins by exactly one star.
    close_calls: int
    # The stars of the strongest challenger beaten, extra stars included.
    strongest_beaten: int


def _fight_tally(session: Session, seat: ServerSeat) -> _FightTally:
    """How the fights `seat` picked the fighters for went. The fighters' extra
    stars are added up by the database, not loaded (#628)."""
    extra_stars = dict(
        session.execute(
            select(Fighter.fight_id, func.sum(Fighter.extra_stars))
            .join(Fight, Fight.id == Fighter.fight_id)
            .where(
                Fight.owner_seat_id == seat.id,
                Fight.by_chance.is_(False),
                Fighter.extra_stars != 0,
            )
            .group_by(Fighter.fight_id)
        ).all()
    )
    fights = session.scalars(
        select(Fight)
        .where(
            Fight.owner_seat_id == seat.id,
            Fight.by_chance.is_(False),
            Fight.fighters_win.is_not(None),
            # Held wins count once their One more chain ends.
            Fight.settled(),
        )
        .order_by(Fight.day, Fight.one_more)
        .options(
            load_only(
                Fight.fighters_win,
                Fight.surrendered,
                Fight.boosts,
                Fight.fighter_stars,
                Fight.challenger_stars,
                Fight.challenger_extra_stars,
            )
        )
    ).all()
    wins = best = streak = close = strongest = 0
    for fight in fights:
        # Giving up against an unwinnable challenger counts for nothing here.
        if fight_rules.unwinnable(fight):
            continue
        won = bool(fight.fighters_win)
        streak = streak + 1 if won else 0
        wins += won
        best = max(best, streak)
        fighters = fight.fighter_stars + extra_stars.get(fight.id, 0)
        challenger = fight.challenger_stars + fight.challenger_extra_stars
        close += won and fighters == challenger + 1
        if won:
            strongest = max(strongest, challenger)
    return _FightTally(wins, best, close, strongest)


def of(session: Session, server: Server, seat: ServerSeat) -> list[Achievement]:
    """`seat`'s achievements: the players' first (artists, then portraits),
    then the rarities, the wins, the streaks, the close calls and King
    Slayer, each level from the lowest."""
    owned = set(pulls.copies(session, seat))
    starters = session.scalars(
        select(Character)
        .where(Character.server_id == server.id, Character.assignment_id.is_not(None))
        .options(
            load_only(
                Character.artist_seat_id, Character.subject_seat_id, Character.rarity
            )
        )
    ).all()
    collected = set(
        session.scalars(
            select(StarGrant.reason).where(
                StarGrant.seat_id == seat.id,
                StarGrant.reason.like(f"{REASON_PREFIX}%"),
            )
        )
    )

    entries: list[Achievement] = []

    def add(
        key: str,
        kind: str,
        goal: int,
        progress: int,
        reward: int,
        position: int | None = None,
        rarity: Rarity | None = None,
    ) -> None:
        entries.append(
            Achievement(
                key=key,
                kind=kind,
                position=position,
                rarity=rarity,
                goal=goal,
                progress=min(progress, goal),
                stars=reward,
                collected=f"{REASON_PREFIX}{key}" in collected,
            )
        )

    def add_set(
        key: str, kind: str, heroes: list[Character], reward: int, **about
    ) -> None:
        # Only sets with heroes in them: a player who drew nothing has none.
        if heroes:
            owned_ones = sum(c.id in owned for c in heroes)
            add(key, kind, len(heroes), owned_ones, reward, **about)

    reward = player_stars(server)
    for other in sorted(server.seats, key=lambda s: s.position):
        if other.id == seat.id:
            continue
        drawn = [c for c in starters if c.artist_seat_id == other.id]
        add_set(
            f"artist:{other.position}", "artist", drawn, reward, position=other.position
        )
    for subject in sorted(server.seats, key=lambda s: s.position):
        portraits = [c for c in starters if c.subject_seat_id == subject.id]
        add_set(
            f"portrait:{subject.position}",
            "portrait",
            portraits,
            reward,
            position=subject.position,
        )
    for rarity, rarity_reward in ACHIEVEMENT_RARITY_STARS.items():
        of_rarity = [c for c in starters if c.rarity == rarity.value]
        add_set(
            f"rarity:{rarity.value}", "rarity", of_rarity, rarity_reward, rarity=rarity
        )
    tally = _fight_tally(session, seat)
    max_goal = ACHIEVEMENT_SPEED_MAX_GOAL if server.mode == speed.SPEED else None
    for kind, goals, progress in (
        ("wins", ACHIEVEMENT_WINS, tally.wins),
        ("streak", ACHIEVEMENT_STREAKS, tally.best_streak),
        ("close", ACHIEVEMENT_CLOSE_CALLS, tally.close_calls),
        ("slayer", ACHIEVEMENT_SLAYER, tally.strongest_beaten),
    ):
        for n in goals:
            if max_goal is None or n <= max_goal:
                add(f"{kind}:{n}", kind, n, progress, ACHIEVEMENT_FIGHT_STARS)
    return entries


class CantCollect(Exception):
    pass


def collect(session: Session, server: Server, seat: ServerSeat, key: str) -> None:
    """Collects the stars of `seat`'s achievement `key`, once it's done.
    Collecting again changes nothing. Commits."""
    achievement = next((a for a in of(session, server, seat) if a.key == key), None)
    if achievement is None:
        raise CantCollect("No such achievement")
    if not achievement.done:
        raise CantCollect("Not achieved yet")
    if achievement.collected:
        return
    session.add(stars.grant(seat.id, f"{REASON_PREFIX}{key}", achievement.stars))
    try:
        session.commit()
    except IntegrityError:
        session.rollback()  # Collected at the same time elsewhere.
