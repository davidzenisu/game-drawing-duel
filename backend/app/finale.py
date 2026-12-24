"""Once a week, the finale: the week's challengers ranked, its 1st crowned.

A challenger counts for the week of its fight, once its whole lifecycle
is through: title, drawing the day after, boosting the next day and the
fight the day after that, two days after it was drawn. A challenger titled
on a Monday is fought on Thursday and ranks that week; one titled on a
Friday is fought on Monday and ranks the next. Its stars are final by its
fight: its own 3 plus the boost stars it got. Every challenger is ranked,
one place at a time (`rules.finale_order`): by its boost stars, then
whether its artist has no drawing ranked above it yet, then the boost stars
all of its artist's challengers got that week, then its win rate, then the
latest day it was drawn; everyone can see the ranking.

Once the week is over, its 1st place is crowned weekly hero and joins the
server's gacha pool as a hero (`rules.FINALE_RARITIES`). Finales from before
crowned their top 3 as a legend, a hero and an adventurer, and keep them.
"""

import uuid
from collections import Counter, defaultdict
from dataclasses import dataclass, replace

from sqlalchemy import func, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, load_only, selectinload
from sqlalchemy.orm.attributes import set_committed_value

from app import days, fights, player_stats, rules, speed
from app.models import Boost, Character, Fight, Server, WeeklyHero


def finale_day(server: Server, day: int) -> int:
    """The last day of `day`'s week (Sunday, UTC), the day of its finale."""
    return days.week_start(server, day) + 6


@dataclass(frozen=True)
class Ranked:
    challenger: Character
    # Its own stars plus its boost stars.
    stars: int
    # Its fights by the end of the week, and how many of them it won.
    fights: int
    wins: int
    # Those fights: the seat that fought it, and whether it won.
    against: tuple[tuple[uuid.UUID, bool], ...] = ()
    # The boost stars all of its artist's challengers ranked that week got,
    # its own included (as the Grand Artist player stat).
    artist_boost_stars: int = 0

    @property
    def boost_stars(self) -> int:
        return self.stars - rules.CHALLENGER_STARS

    @property
    def win_rate(self) -> float:
        """Its fights won out of its fights; 0 without any."""
        return self.wins / self.fights if self.fights else 0.0


def ranking(session: Session, server: Server, day: int) -> list[Ranked]:
    """The challengers of the week that ends on `day`, its last day, best
    first (`rules.finale_order`; then the one drawn last): the ones fought
    that week. Their boosts and fights must be
    complete (`app.fights.complete_boosts`, `app.fights.complete_fights`).

    A few queries whatever the number of challengers: the challengers, all of
    their fights and all of their boost stars at once. Of the fights only who
    won, not the fighters: the campaign ranks every week it has (#628)."""
    drawn_from, drawn_to = days.drawn_for_fights(day - 6, day)
    challengers = session.scalars(
        select(Character)
        .where(
            Character.server_id == server.id,
            Character.assignment_id.is_(None),
            Character.day >= drawn_from,
            Character.day <= drawn_to,
        )
        .options(selectinload(Character.artist), selectinload(Character.subject))
    ).all()
    ids = [c.id for c in challengers]
    fought: defaultdict[uuid.UUID, list[Fight]] = defaultdict(list)
    for fight in session.scalars(
        select(Fight)
        .where(Fight.challenger_id.in_(ids), Fight.day <= day)
        .order_by(Fight.day, Fight.id)
        .options(
            load_only(Fight.challenger_id, Fight.owner_seat_id, Fight.fighters_win)
        )
    ):
        fought[fight.challenger_id].append(fight)
    boosted = dict(
        session.execute(
            select(Boost.challenger_id, func.coalesce(func.sum(Boost.stars), 0))
            .where(Boost.challenger_id.in_(ids))
            .group_by(Boost.challenger_id)
        ).all()
    )
    entries = []
    for challenger in challengers:
        against = fought[challenger.id]
        won = [(f.owner_seat_id, not _fighters_won(session, f)) for f in against]
        wins = sum(w for _, w in won)
        stars = rules.challenger_stars(boosted.get(challenger.id, 0))
        entries.append(Ranked(challenger, stars, len(against), wins, tuple(won)))
    by_artist: Counter[uuid.UUID] = Counter()
    for r in entries:
        by_artist[r.challenger.artist_seat_id] += r.boost_stars
    entries = [
        replace(r, artist_boost_stars=by_artist[r.challenger.artist_seat_id])
        for r in entries
    ]
    # Still tied: the one drawn last first.
    entries.sort(key=lambda r: (r.challenger.created_at, str(r.challenger.id)))
    entries.reverse()
    order = rules.finale_order(
        [
            rules.FinaleEntry(
                r.challenger.artist_seat_id,
                r.boost_stars,
                r.artist_boost_stars,
                r.wins,
                r.fights,
                r.challenger.day,
            )
            for r in entries
        ]
    )
    return [entries[i] for i in order]


def _fighters_won(session: Session, fight: Fight) -> bool:
    """As `fights.outcome`, which loads the fighters: only needed for fights
    picked before results were stored (`fights.decide_fights`)."""
    if fight.fighters_win is None:
        return fights.outcome(session, fight).fighters_win
    return fight.fighters_win


def heroes_of(
    session: Session, server: Server, day: int
) -> dict[uuid.UUID, WeeklyHero]:
    """The heroes the finale of `day` crowned, by character."""
    return {
        h.character_id: h
        for h in session.scalars(
            select(WeeklyHero).where(
                WeeklyHero.server_id == server.id,
                WeeklyHero.day == day,
                WeeklyHero.character_id.is_not(None),
            )
        )
    }


def _decide(session: Session, server: Server, day: int) -> list[WeeklyHero]:
    """The finale's result: the top of its ranking crowned, each character
    taking the rarity of its place; one row without a character if the week
    had no challengers."""
    ranked = ranking(session, server, day)
    if not ranked:
        return [WeeklyHero(server_id=server.id, day=day)]
    heroes = []
    for place, (r, rarity) in enumerate(zip(ranked, rules.FINALE_RARITIES), 1):
        r.challenger.rarity = rarity.value
        heroes.append(
            WeeklyHero(
                server_id=server.id,
                day=day,
                character_id=r.challenger.id,
                stars=r.stars,
                place=place,
                rarity=rarity.value,
            )
        )
    return heroes


def settle(session: Session, server: Server) -> None:
    """Decides every finale that's over and isn't yet, with the trophies of
    its player stats (`app.player_stats`), then every Arena that's over
    (`app.arena.settle`). Commits. Speed mode sessions have no weeks.

    Returns at once once a day, after the first time: what's over only
    changes when the day does (`Server.settled_through_day`)."""
    if speed.is_speed(server):
        return
    yesterday = days.current_day(server) - 1
    settled = server.settled_through_day
    if settled is not None and settled >= yesterday:
        return
    _settle_finales(session, server)
    # The Arena of a week holds the challengers its finale didn't crown.
    from app import arena

    arena.settle(session, server)
    # A decided Arena's challengers become a campaign world.
    from app import campaign_worlds

    campaign_worlds.settle(session, server)
    # Everything over by yesterday is decided now, by this request or
    # another at the same time. Only ever moves up.
    session.execute(
        update(Server)
        .where(
            Server.id == server.id,
            or_(
                Server.settled_through_day.is_(None),
                Server.settled_through_day < yesterday,
            ),
        )
        .values(settled_through_day=yesterday)
    )
    session.commit()
    set_committed_value(server, "settled_through_day", yesterday)


def _settle_finales(session: Session, server: Server) -> None:
    if speed.is_speed(server):
        return
    today = days.current_day(server)
    decided = set(
        session.scalars(select(WeeklyHero.day).where(WeeklyHero.server_id == server.id))
    )
    day = finale_day(server, 1)
    heroes = []
    awarded = []
    while day < today:
        if day not in decided:
            # The boosts and fights nobody finished on the last day count
            # too: the fights' wins break ties.
            fights.complete_boosts(session, server, day)
            fights.complete_fights(session, server, day)
            heroes.extend(_decide(session, server, day))
            awarded.extend(player_stats.award(session, server, day))
        day += 7
    if not heroes:
        return
    # Decided together, so a week's trophies are only awarded once.
    session.add_all(heroes)
    session.add_all(awarded)
    try:
        session.commit()
    except IntegrityError:
        session.rollback()  # Someone else decided it at the same time.


def latest_finale(session: Session, server: Server) -> WeeklyHero | None:
    """The latest decided finale, with or without a hero."""
    return session.scalar(
        select(WeeklyHero)
        .where(WeeklyHero.server_id == server.id)
        .order_by(WeeklyHero.day.desc())
        .limit(1)
        .options(selectinload(WeeklyHero.character))
    )


def latest_heroes(session: Session, server: Server) -> list[WeeklyHero]:
    """The heroes of the latest decided finale, by place; none if it had
    none."""
    finale = latest_finale(session, server)
    if finale is None:
        return []
    return sorted(
        heroes_of(session, server, finale.day).values(), key=lambda h: h.place
    )
