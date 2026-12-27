"""A season's recap (`docs/concept/seasons.md`): what a finished season
crowned and who did best in it, to look back on once the next season
starts, for good. Nothing to play and nothing to win; speed mode sessions
have no seasons, and no recap.

- **Weeks**: each of its weeks' weekly heroes and Arena winners, and its
  campaign world's bosses (each stage's boss fight's first challenger,
  `campaign.roles`). A week's Arena is decided and its world generated in
  the weeks after it, so the season's last ones fill in after it's over.
- **Players**: every player's season totals of the week stats
  (`player_stats.values` over the season's days; the Addict stat its
  longest streak within the season), the trophies they won in its weeks,
  and the season champions: each stat's first places, ties included.
- **Highlights**: its most boosted challenger (the most boost stars, of the
  ones fought in its weeks) and the hero that won the most fights (in its
  weeks, picked or by chance), the earlier one on a tie.

Nothing is stored: it's all read from the finales, the Arenas, the worlds,
the fights, the boosts and the trophies."""

import uuid
from collections import defaultdict
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.orm import Session, selectinload

from app import campaign_worlds, days, player_stats, rules
from app.models import (
    ArenaHero,
    Boost,
    BusyStreakDay,
    Character,
    Fight,
    Fighter,
    Server,
    ServerSeat,
    Trophy,
    WeeklyHero,
)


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


@dataclass(frozen=True)
class Crowned:
    """A crowned hero: its place in its week's ranking or its Arena."""

    character: Character
    place: int
    stars: int | None = None


@dataclass(frozen=True)
class Boss:
    """A world's boss: the stage it's the boss of."""

    character: Character
    stage: str
    stars: int


@dataclass(frozen=True)
class Week:
    # The week's number (week 0 is the launch week) and its last day.
    week: int
    day: int
    heroes: list[Crowned]
    arena: list[Crowned]
    # Its world's name, once it's generated, and its bosses, stage by stage.
    world: str | None
    bosses: list[Boss]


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
class Highlight:
    character: Character
    value: int


@dataclass(frozen=True)
class Recap:
    season: int
    weeks: list[Week]
    players: list[Player]
    most_boosted: Highlight | None
    most_wins: Highlight | None
    # Who wrote each challenger's prompt, by character id
    # (`days.prompt_authors`).
    authors: dict[uuid.UUID, tuple[int | None, bool]]


def recap(session: Session, server: Server, season: int) -> Recap:
    """`season`'s recap as it stands, its last weeks' Arenas and worlds once
    they're there."""
    first, last = first_day(server, season), last_day(server, season)
    week_days = [
        days.week_start(server, 1) + 7 * w + 6 for w in rules.season_weeks(season)
    ]
    characters: dict[uuid.UUID, Character] = {}

    def load(ids: set[uuid.UUID]) -> None:
        missing = ids - characters.keys()
        if missing:
            for c in session.scalars(
                select(Character)
                .where(Character.id.in_(missing))
                .options(
                    selectinload(Character.artist), selectinload(Character.subject)
                )
            ):
                characters[c.id] = c

    heroes: dict[int, list[tuple[uuid.UUID, int, int | None]]] = defaultdict(list)
    for day, id, place, stars in session.execute(
        select(
            WeeklyHero.day, WeeklyHero.character_id, WeeklyHero.place, WeeklyHero.stars
        )
        .where(
            WeeklyHero.server_id == server.id,
            WeeklyHero.day.in_(week_days),
            WeeklyHero.character_id.is_not(None),
        )
        .order_by(WeeklyHero.place)
    ):
        heroes[day].append((id, place or 1, stars))
    winners: dict[int, list[tuple[uuid.UUID, int]]] = defaultdict(list)
    for week, id, place in session.execute(
        select(ArenaHero.week, ArenaHero.character_id, ArenaHero.place)
        .where(
            ArenaHero.server_id == server.id,
            ArenaHero.week.in_(week_days),
            ArenaHero.character_id.is_not(None),
        )
        .order_by(ArenaHero.place)
    ):
        winners[week].append((id, place or 1))
    worlds = {
        w.week: w
        for w in campaign_worlds.worlds(session, server)
        if w.week in week_days
    }
    bosses: dict[int, list[tuple[uuid.UUID, str, int]]] = defaultdict(list)
    for day, world in worlds.items():
        foes = campaign_worlds.foes_of(world)
        for stage in campaign_worlds.stages_of(world):
            if stage.fights:
                id = stage.fights[-1][0]
                bosses[day].append((uuid.UUID(id), stage.name, foes[id].total))

    most_boosted = _most_boosted(session, server, first, last)
    most_wins = _most_wins(session, server, first, last)
    load(
        {id for crowned in heroes.values() for id, *_ in crowned}
        | {id for crowned in winners.values() for id, _ in crowned}
        | {id for stage in bosses.values() for id, *_ in stage}
        | {id for id, _ in (most_boosted, most_wins) if id is not None}
    )
    weeks = [
        Week(
            week=player_stats.week_number(server, day),
            day=day,
            heroes=[
                Crowned(characters[id], place, stars)
                for id, place, stars in heroes[day]
            ],
            arena=[Crowned(characters[id], place) for id, place in winners[day]],
            world=worlds[day].name if day in worlds else None,
            bosses=[
                Boss(characters[id], stage, stars) for id, stage, stars in bosses[day]
            ],
        )
        for day in week_days
        if day >= 1
    ]

    def highlight(found: tuple[uuid.UUID | None, int]) -> Highlight | None:
        id, value = found
        return Highlight(characters[id], value) if id is not None else None

    challengers = [c for c in characters.values() if c.assignment_id is None]
    return Recap(
        season=season,
        weeks=weeks,
        players=_players(session, server, first, last),
        most_boosted=highlight(most_boosted),
        most_wins=highlight(most_wins),
        authors=days.prompt_authors(session, server, challengers),
    )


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


def _most_boosted(
    session: Session, server: Server, first: int, last: int
) -> tuple[uuid.UUID | None, int]:
    """The challenger fought from day `first` to day `last` with the most
    boost stars, and its stars; the earlier fought on a tie."""
    drawn_from, drawn_to = days.drawn_for_fights(first, last)
    best = session.execute(
        select(Character.id, func.sum(Boost.stars).label("stars"))
        .join(Boost, Boost.challenger_id == Character.id)
        .where(
            Character.server_id == server.id,
            Character.assignment_id.is_(None),
            Character.day >= drawn_from,
            Character.day <= drawn_to,
        )
        .group_by(Character.id, Character.day)
        .order_by(func.sum(Boost.stars).desc(), Character.day, Character.id)
        .limit(1)
    ).first()
    if best is None or not best.stars:
        return None, 0
    return best.id, best.stars


def _most_wins(
    session: Session, server: Server, first: int, last: int
) -> tuple[uuid.UUID | None, int]:
    """The hero that won the most fights from day `first` to day `last`,
    picked or by chance, and how many; the one that got there first on a
    tie."""
    best = session.execute(
        select(Fighter.character_id, func.count().label("wins"))
        .join(Fight, Fight.id == Fighter.fight_id)
        .where(
            Fight.owner_seat_id.in_(
                select(ServerSeat.id).where(ServerSeat.server_id == server.id)
            ),
            Fight.day >= first,
            Fight.day <= last,
            Fight.settled(),
            Fight.fighters_win.is_(True),
        )
        .group_by(Fighter.character_id)
        .order_by(func.count().desc(), func.min(Fight.day), Fighter.character_id)
        .limit(1)
    ).first()
    if best is None:
        return None, 0
    return best.character_id, best.wins
