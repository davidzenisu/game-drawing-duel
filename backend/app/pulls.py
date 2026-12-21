"""Awarding and spending gacha pulls."""

import random
import uuid
from collections import defaultdict
from dataclasses import dataclass

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app import randomness, speed, stars
from app.gacha import LAUNCH_BONUS, Banner, GachaState, pick_character, pull_rarity
from app.models import (
    ArenaHero,
    Character,
    Pull,
    PullGrant,
    Recruit,
    ServerSeat,
    StandardRateUp,
    WeeklyHero,
)
from app.rules import Rarity


def in_pool():
    """The gacha pool holds the setup drawings, the weekly heroes (the
    challengers a finale crowned, `app.finale`) and the Arena winners
    (`app.arena`); other challengers stay out."""
    return or_(
        Character.assignment_id.is_not(None),
        Character.id.in_(
            select(WeeklyHero.character_id).where(WeeklyHero.character_id.is_not(None))
        ),
        Character.id.in_(
            select(ArenaHero.character_id).where(ArenaHero.character_id.is_not(None))
        ),
    )


def rate_up(session: Session, server_id: uuid.UUID) -> set[uuid.UUID]:
    """This week's rate-up characters: the hero of the latest finale
    (`app.finale`) and the setup legend portraying the same player (not the
    crowned legends portraying them, Arena winners or old finale 4 stars).
    A finale from before that crowned three heroes features them alone,
    without legends. They rotate every Monday with the finale; a week
    without a hero has none."""
    day = session.scalar(
        select(func.max(WeeklyHero.day)).where(WeeklyHero.server_id == server_id)
    )
    heroes = session.execute(
        select(Character.id, Character.subject_seat_id)
        .join(WeeklyHero, WeeklyHero.character_id == Character.id)
        .where(WeeklyHero.server_id == server_id, WeeklyHero.day == day)
    ).all()
    if len(heroes) != 1:
        return {hero_id for hero_id, _ in heroes}
    [(hero_id, subject)] = heroes
    legends = session.scalars(
        select(Character.id).where(
            Character.server_id == server_id,
            Character.assignment_id.is_not(None),
            Character.rarity == Rarity.LEGEND.value,
            Character.subject_seat_id == subject,
        )
    )
    return {hero_id, *legends}


def grant_launch_bonus(session: Session, seats: list[ServerSeat]) -> None:
    """The pulls every player receives when the game launches."""
    session.add_all(
        PullGrant(seat_id=seat.id, reason=f"launch-bonus:{n}")
        for seat in seats
        for n in range(1, LAUNCH_BONUS + 1)
    )


def _unspent_grants(seat_id: uuid.UUID):
    return (
        select(PullGrant)
        .outerjoin(Pull, Pull.grant_id == PullGrant.id)
        .where(PullGrant.seat_id == seat_id, Pull.id.is_(None))
    )


def tickets(session: Session, seat_id: uuid.UUID) -> int:
    """How many pulls the seat has left."""
    return session.scalar(
        select(func.count()).select_from(_unspent_grants(seat_id).subquery())
    )


def gacha_state(session: Session, seat_id: uuid.UUID) -> GachaState:
    return GachaState.after(_pulled(session, seat_id))


def _pulled(session: Session, seat_id: uuid.UUID) -> list[tuple[Banner, Rarity]]:
    """The banners and rarities the seat pulled, in order."""
    pulled = session.execute(
        select(Pull.banner, Pull.rarity)
        .where(Pull.seat_id == seat_id)
        .order_by(Pull.number)
    )
    return [(Banner(banner), Rarity(rarity)) for banner, rarity in pulled]


def copies(session: Session, seat: ServerSeat) -> dict[uuid.UUID, int]:
    """How many copies of each character the seat owns: the ones they drew
    during the setup (in speed mode only the basic one), plus every pull
    and every hero recruited with an army (`app.armies`)."""
    owned: dict[uuid.UUID, int] = defaultdict(int)
    drawn = select(Character.id).where(
        Character.artist_seat_id == seat.id, Character.assignment_id.is_not(None)
    )
    if seat.server.mode == "speed":
        drawn = drawn.where(Character.rarity == Rarity.BASIC.value)
    for character_id in session.scalars(drawn):
        owned[character_id] += 1
    for character_id in session.scalars(
        select(Pull.character_id).where(Pull.seat_id == seat.id)
    ):
        owned[character_id] += 1
    for character_id in session.scalars(
        select(Recruit.character_id).where(Recruit.seat_id == seat.id)
    ):
        owned[character_id] += 1
    return owned


def lock(session: Session, seat_id: uuid.UUID) -> None:
    """Locks the seat until the transaction ends, so the same player
    pulling or buying pulls twice at once waits for the first."""
    session.scalar(
        select(ServerSeat.id).where(ServerSeat.id == seat_id).with_for_update()
    )


def arena_rate_up(session: Session, server_id: uuid.UUID) -> set[uuid.UUID]:
    """The Arena banner's rate-up characters: the winners of the latest
    Arena (`app.arena`). They rotate every Monday as an Arena is decided; an
    Arena without winners has none."""
    week = session.scalar(
        select(func.max(ArenaHero.week)).where(ArenaHero.server_id == server_id)
    )
    return set(
        session.scalars(
            select(ArenaHero.character_id).where(
                ArenaHero.server_id == server_id,
                ArenaHero.week == week,
                ArenaHero.character_id.is_not(None),
            )
        )
    )


@dataclass(frozen=True)
class StandardRateUpChoice:
    """The legend a seat chose to rate up on the standard banner, and
    whether it pulled it since, which used the rate-up up."""

    character_id: uuid.UUID
    pulled: bool


def standard_rate_up_choice(
    session: Session, seat: ServerSeat
) -> StandardRateUpChoice | None:
    """The seat's standard rate-up choice (`choose_standard_rate_up`), used
    up or not; None before it chose one, and always in speed mode."""
    if speed.is_speed(seat.server):
        return None
    pulled = (
        select(Pull.id)
        .where(
            Pull.seat_id == seat.id, Pull.character_id == StandardRateUp.character_id
        )
        .exists()
    )
    row = session.execute(
        select(StandardRateUp.character_id, pulled).where(
            StandardRateUp.seat_id == seat.id
        )
    ).first()
    return StandardRateUpChoice(*row) if row else None


def standard_rate_up(session: Session, seat: ServerSeat) -> uuid.UUID | None:
    """The legend the seat rates up on the standard banner, or None: then
    every legend is equally likely. It holds until the seat pulls it, on any
    banner."""
    choice = standard_rate_up_choice(session, seat)
    return choice.character_id if choice and not choice.pulled else None


class CantChooseRateUp(Exception):
    pass


def choose_standard_rate_up(
    session: Session, seat: ServerSeat, character: Character
) -> None:
    """Rates up `character` on the seat's standard banner until the seat
    pulls it: one of the setup legends (the starter heroes) the seat doesn't
    own yet. Chosen once, with no second choice, even once it's used up.
    Raises `CantChooseRateUp` otherwise, or in speed mode. Locks the seat, so
    two choices at once can't both count; the caller commits."""
    if speed.is_speed(seat.server):
        raise CantChooseRateUp("Speed sessions have no standard rate-up")
    if (
        character.server_id != seat.server_id
        or character.assignment_id is None
        or character.rarity != Rarity.LEGEND.value
    ):
        raise CantChooseRateUp("Only a starter legend can be rated up")
    lock(session, seat.id)
    if copies(session, seat)[character.id]:
        raise CantChooseRateUp("Only a legend you don't own yet can be rated up")
    if standard_rate_up_choice(session, seat) is not None:
        raise CantChooseRateUp("You already chose your rate-up")
    session.add(StandardRateUp(seat_id=seat.id, character_id=character.id))
    session.flush()


def featured(session: Session, seat: ServerSeat, banner: Banner) -> set[uuid.UUID]:
    """The rate-up characters of `banner`: on the standard one, the legend
    the seat chose, until it pulls it."""
    match banner:
        case Banner.WEEKLY:
            return rate_up(session, seat.server_id)
        case Banner.ARENA:
            return arena_rate_up(session, seat.server_id)
    chosen = standard_rate_up(session, seat)
    return {chosen} if chosen else set()


class NotEnoughPulls(Exception):
    pass


class BannerClosed(Exception):
    """The weekly banner opens with the first finale, the Arena banner with
    the first Arena's winners."""


@dataclass(frozen=True)
class Outcome:
    character: Character
    is_new: bool
    copies: int


def pull(
    session: Session,
    seat: ServerSeat,
    count: int,
    banner: Banner = Banner.STANDARD,
    rng: random.Random | None = None,
    top_up: bool = False,
) -> list[Outcome]:
    """Spends `count` of the seat's grants on characters of `banner`: both
    pull from the whole pool (`in_pool`), the weekly and Arena ones with
    their rate-up, the standard one with the legend the seat chose
    (`standard_rate_up`), until a pull lands on it. With `top_up`, stars
    buy the pulls the seat is short of first (`stars.buy_pulls`, which
    raises `stars.CantBuyPull` without enough).

    Locks the seat, so the same player pulling twice at once waits instead of
    spending the same grants (or stars); the caller commits, or rolls back
    on an error.
    """
    rng = rng or randomness.rng()
    lock(session, seat.id)
    if top_up:
        stars.buy_pulls(session, seat.id, count - tickets(session, seat.id))
    grants = session.scalars(
        _unspent_grants(seat.id).order_by(PullGrant.granted_at).limit(count)
    ).all()
    if len(grants) < count:
        raise NotEnoughPulls
    rate_up_ids = featured(session, seat, banner)
    if banner is not Banner.STANDARD and not rate_up_ids:
        raise BannerClosed
    by_rarity: dict[Rarity, list[Character]] = defaultdict(list)
    for character in session.scalars(
        select(Character)
        .where(
            Character.server_id == seat.server_id,
            in_pool(),
        )
        .order_by(Character.id)
    ):
        by_rarity[Rarity(character.rarity)].append(character)
    pulled = _pulled(session, seat.id)
    owned = copies(session, seat)
    outcomes = []
    for grant in grants:
        rarity = pull_rarity(GachaState.after(pulled), banner, set(by_rarity), rng)
        character = pick_character(
            by_rarity[rarity], lambda c: c.id in rate_up_ids, rng
        )
        pulled.append((banner, rarity))
        owned[character.id] += 1
        if banner is Banner.STANDARD and character.id in rate_up_ids:
            # Pulled: the chosen legend's rate-up is used up.
            rate_up_ids.clear()
        session.add(
            Pull(
                seat_id=seat.id,
                grant_id=grant.id,
                number=len(pulled),
                character_id=character.id,
                rarity=rarity.value,
                banner=banner.value,
            )
        )
        outcomes.append(
            Outcome(
                character, is_new=owned[character.id] == 1, copies=owned[character.id]
            )
        )
    return outcomes
