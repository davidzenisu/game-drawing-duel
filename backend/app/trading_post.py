"""The Trading Post (`docs/concept/trading-post.md`): a week's challengers
become cards in the fourth week of their cycle (week X + 3), a week after
their campaign world opened. Every day brings each player a pack of
`rules.CARD_PACK_SIZE` cards drawn from every week that reached it by then,
the newest one's rated up (`draw_pack`); a pack waits
`rules.CARD_PACKS_KEPT` days to be opened (`waiting_packs`). A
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


def first_pack_day(session: Session, server: Server) -> int | None:
    """The first day with a pack: the first week's cards reached the
    Trading Post (`first_day`) and its campaign world is there. None before,
    and in speed mode. Cheap, for the daily polls: it doesn't load the
    worlds."""
    if speed.is_speed(server):
        return None
    first = session.scalar(
        select(func.min(CampaignWorld.week)).where(CampaignWorld.server_id == server.id)
    )
    if first is None:
        return None
    return max(first_day(server), opens_on(first))


def waiting_packs(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> list[int]:
    """The days whose packs wait for you on `day`, oldest first: those of
    the last `rules.CARD_PACKS_KEPT` days, today included, that you haven't
    opened, from the first one on (`first_pack_day`), joined late or not.
    Cheap, like `first_pack_day`."""
    first = first_pack_day(session, server)
    if first is None or day < first:
        return []
    days = range(max(first, day - rules.CARD_PACKS_KEPT + 1), day + 1)
    opened = set(
        session.scalars(
            # The cards you opened, used up in an army or traded or not.
            select(Card.day).where(Card.seat_id == seat.id, Card.day.in_(list(days)))
        )
    )
    return [d for d in days if d not in opened]


def rate_up_week(session: Session, server: Server, day: int) -> int | None:
    """The newest week whose cards reached the Trading Post by `day`: the
    one `day`'s pack's rate up is for (`open_pack`). Cheap, like
    `waiting_packs`."""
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
    """Opens the oldest pack waiting on `day` (`waiting_packs`), as it was
    its own day: `rules.CARD_PACK_SIZE` cards drawn at random from the weeks
    that had reached the Trading Post by then, the same one any number of
    times, with the newest of them rated up (`draw_pack`). Its cards are
    dated its day.
    Doesn't commit; opening it twice at once breaks the cards' unique
    constraint."""
    if speed.is_speed(server):
        raise PackError("Speed mode has no Trading Post")
    if day < first_day(server):
        raise PackError("The Trading Post isn't open yet")
    waiting = waiting_packs(session, server, seat, day)
    if not waiting:
        raise PackError("No pack to open")
    pack_day = waiting[0]
    cards = pool(open_worlds(session, server, pack_day))
    if not cards:
        raise PackError("No cards yet")
    pack = [
        Card(
            seat_id=seat.id,
            owner_id=seat.id,
            character_id=drawn.character_id,
            week=drawn.week,
            day=pack_day,
            slot=slot,
        )
        for slot, drawn in enumerate(draw_pack(cards, randomness.rng()))
    ]
    session.add_all(pack)
    session.flush()
    return pack


def cards_of(session: Session, seat: ServerSeat) -> list[Card]:
    """Your cards, the latest pack's first: those you have (opened or
    traded for) and haven't used up in an army."""
    return list(
        session.scalars(
            select(Card)
            .where(Card.owner_id == seat.id, Card.recruit_id.is_(None))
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
