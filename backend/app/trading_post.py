"""The Trading Post (`docs/concept/trading-post.md`): a week's challengers
become cards in the fourth week of their cycle (week X + 3), a week after
their campaign world opened. Every day, each player opens a pack of
`rules.CARD_PACK_SIZE` cards drawn from every week that reached it, the
newest one's rated up (`draw_pack`). A
card's rarity goes by its challenger's stars in its world
(`rules.card_tier`), and its role there (boss, enemy or dud) stays with it.
Speed mode sessions have no weeks, and no Trading Post."""

import random
import uuid
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app import arena, campaign, campaign_worlds, finale, randomness, rules, speed
from app.models import CampaignWorld, Card, Character, Server, ServerSeat

# A week's cards come a week after its campaign world opens (the day after
# its Arena's last day).
OPENS_AFTER_ARENA = 8


def opens_on(week: int) -> int:
    """The day the challengers of `week` reach the Trading Post."""
    return arena.ends_on(week) + OPENS_AFTER_ARENA


def first_day(server: Server) -> int:
    """The day the Trading Post opens: when the first week's cards come."""
    return opens_on(finale.finale_day(server, 1))


def open_worlds(session: Session, server: Server, day: int) -> list[CampaignWorld]:
    """The worlds whose challengers reached the Trading Post by `day`,
    newest first."""
    return [
        w for w in campaign_worlds.worlds(session, server) if opens_on(w.week) <= day
    ]


@dataclass(frozen=True)
class Drawn:
    """A card in a pack: a world's challenger."""

    week: int
    character_id: uuid.UUID


def pool(worlds: list[CampaignWorld]) -> list[Drawn]:
    """Every card a pack can hold: each challenger of `worlds`, crowned ones
    left out (a world has none), duds included."""
    return [
        Drawn(week=w.week, character_id=id)
        for w in worlds
        for id in campaign_worlds.character_ids(w)
    ]


def pack_opened(session: Session, seat: ServerSeat, day: int) -> bool:
    return (
        session.scalar(
            select(Card.id).where(Card.seat_id == seat.id, Card.day == day).limit(1)
        )
        is not None
    )


def pack_ready(session: Session, server: Server, seat: ServerSeat, day: int) -> bool:
    """Whether today's pack is there to open: a week reached the Trading
    Post, and you haven't opened it yet. Cheap, for the daily polls: it
    doesn't load the worlds."""
    if speed.is_speed(server) or day < first_day(server):
        return False
    reached = session.scalar(
        select(CampaignWorld.id)
        .where(
            CampaignWorld.server_id == server.id,
            # opens_on(week) <= day
            CampaignWorld.week <= day - opens_on(0),
        )
        .limit(1)
    )
    return reached is not None and not pack_opened(session, seat, day)


def rate_up_week(session: Session, server: Server, day: int) -> int | None:
    """The newest week whose cards reached the Trading Post by `day`: the
    one a pack's rate up is for (`open_pack`). Cheap, like `pack_ready`."""
    if speed.is_speed(server) or day < first_day(server):
        return None
    return session.scalar(
        select(func.max(CampaignWorld.week)).where(
            CampaignWorld.server_id == server.id,
            # opens_on(week) <= day
            CampaignWorld.week <= day - opens_on(0),
        )
    )


def draw_pack(cards: list[Drawn], rng: random.Random) -> list[Drawn]:
    """A pack's `rules.CARD_PACK_SIZE` cards out of `cards`, the same one
    any number of times. Each is, with `rules.CARD_RATE_UP` chance, one of
    the newest week's (the rate up), else one of the older weeks'; all the
    newest week's while it's the only one."""
    newest = max(c.week for c in cards)
    rated_up = [c for c in cards if c.week == newest]
    older = [c for c in cards if c.week != newest]

    def draw() -> Drawn:
        if not older or rng.random() < rules.CARD_RATE_UP:
            return rng.choice(rated_up)
        return rng.choice(older)

    return [draw() for _ in range(rules.CARD_PACK_SIZE)]


class PackError(Exception):
    pass


def open_pack(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> list[Card]:
    """Opens today's pack: `rules.CARD_PACK_SIZE` cards drawn at random, the
    same one any number of times, with the newest week's rated up
    (`draw_pack`).
    Doesn't commit; opening it twice at once breaks the cards' unique
    constraint."""
    if speed.is_speed(server):
        raise PackError("Speed mode has no Trading Post")
    if day < first_day(server):
        raise PackError("The Trading Post isn't open yet")
    if pack_opened(session, seat, day):
        raise PackError("Today's pack is already open")
    cards = pool(open_worlds(session, server, day))
    if not cards:
        raise PackError("No cards yet")
    pack = [
        Card(
            seat_id=seat.id,
            character_id=drawn.character_id,
            week=drawn.week,
            day=day,
            slot=slot,
        )
        for slot, drawn in enumerate(draw_pack(cards, randomness.rng()))
    ]
    session.add_all(pack)
    session.flush()
    return pack


def cards_of(session: Session, seat: ServerSeat) -> list[Card]:
    """Your cards, the latest pack's first."""
    return list(
        session.scalars(
            select(Card)
            .where(Card.seat_id == seat.id)
            .order_by(Card.day.desc(), Card.slot)
        )
    )


@dataclass(frozen=True)
class CardInfo:
    """A card as its challenger's world froze it."""

    card: Card
    character: Character
    role: campaign.Role
    stars: int
    theme: str

    @property
    def rarity(self) -> rules.CardRarity:
        return rules.card_tier(self.stars)


def describe(session: Session, server: Server, cards: list[Card]) -> list[CardInfo]:
    """`cards` with their challenger, role, stars and theme in their
    world."""
    weeks = {c.week for c in cards}
    worlds = {
        w.week: w for w in campaign_worlds.worlds(session, server) if w.week in weeks
    }
    roles = {week: campaign.roles(w.data) for week, w in worlds.items()}
    foes = {week: campaign_worlds.foes_of(w) for week, w in worlds.items()}
    ids = {c.character_id for c in cards}
    characters = {
        c.id: c for c in session.scalars(select(Character).where(Character.id.in_(ids)))
    }
    return [
        CardInfo(
            card=c,
            character=characters[c.character_id],
            role=roles[c.week][str(c.character_id)],
            stars=foes[c.week][str(c.character_id)].total,
            theme=foes[c.week][str(c.character_id)].theme,
        )
        for c in cards
    ]
