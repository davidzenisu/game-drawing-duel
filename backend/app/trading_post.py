"""The Trading Post (`docs/concept/trading-post.md`): a week's challengers
become cards in the fourth week of their cycle (week X + 3), a week after
their campaign world opened. Every day brings each player a pack of
`rules.CARD_PACK_SIZE` cards of the newest week that reached it by then
(`draw_pack`); a pack waits `rules.CARD_PACKS_KEPT` days to be opened
(`waiting_packs`), and the same week's calls to arms are drawn then
(`armies.settle`). Earning all three medals of a campaign stage gives a
pack of its world's cards, which waits until opened (`medal_packs`): from
the day its world opens, so a world's cards exist from then on
(`card_worlds`), in the album and trades too. A
card keeps its challenger's role there (boss, enemy or dud), which is its
rarity (`rules.card_tier`), and its stars there.
Speed mode sessions have no weeks, and no Trading Post."""

import random
import uuid
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import arena, campaign, campaign_worlds, finale, randomness, rules, speed
from app.models import (
    CampaignProgress,
    CampaignWorld,
    Card,
    Character,
    Server,
    ServerSeat,
)

# A week's cards come a week after its campaign world opens (the day after
# its Arena's last day).
OPENS_AFTER_ARENA = 8

# The daily pack's `Card.pack`.
DAILY = "daily"


def medal_pack(week: int, stage: int) -> str:
    """The `Card.pack` of the medal pack of `stage` of week `week`'s
    world."""
    return f"medals:{week}:{stage}"


def opens_on(week: int) -> int:
    """The day the challengers of `week` reach the Trading Post."""
    return arena.ends_on(week) + OPENS_AFTER_ARENA


def cards_on(week: int) -> int:
    """The day the challengers of `week` become cards: the day its campaign
    world opens, the day after its Arena's last day. Only medal packs hold
    them before they reach the Trading Post (`opens_on`)."""
    return arena.ends_on(week) + 1


def first_day(server: Server) -> int:
    """The day the Trading Post opens: when the first week's cards come."""
    return opens_on(finale.finale_day(server, 1))


def card_weeks(session: Session, server: Server) -> list[int]:
    """The weeks whose campaign world has cards, oldest first. A week may
    leave none: nobody drew, all its challengers were crowned, or the launch
    week ended before the first fights. Its world is there, but empty.
    Cheap, for the daily polls: a process reads each world only once
    (`campaign_worlds.worlds`)."""
    return sorted(
        w.week for w in campaign_worlds.worlds(session, server) if w.data["foes"]
    )


def open_weeks(session: Session, server: Server, day: int) -> set[int]:
    """The weeks of `open_worlds` that have cards (`card_weeks`)."""
    return {w for w in card_weeks(session, server) if opens_on(w) <= day}


def open_worlds(session: Session, server: Server, day: int) -> list[CampaignWorld]:
    """The worlds whose challengers reached the Trading Post by `day`,
    newest first."""
    return [
        w for w in campaign_worlds.worlds(session, server) if opens_on(w.week) <= day
    ]


def card_worlds(session: Session, server: Server, day: int) -> list[CampaignWorld]:
    """The worlds whose challengers are cards by `day` (`cards_on`), newest
    first: the ones that reached the Trading Post and the campaign's newest,
    whose cards only medal packs hold. None before the Trading Post opens."""
    if day < first_day(server):
        return []
    return [
        w for w in campaign_worlds.worlds(session, server) if cards_on(w.week) <= day
    ]


def next_calls(session: Session, server: Server, day: int) -> int | None:
    """The oldest week whose campaign world is there but whose calls to arms
    aren't yet: they come on `opens_on` of it, with its first cards. Weeks
    without cards have no calls (`card_weeks`). None without one. Cheap,
    like `card_weeks`."""
    if speed.is_speed(server):
        return None
    weeks = card_weeks(session, server)
    return min((w for w in weeks if opens_on(w) > day), default=None)


@dataclass(frozen=True)
class Drawn:
    """A card in a pack: a world's challenger, with its stars in its world
    (`campaign.Foe.total`), which make it rarer."""

    week: int
    character_id: uuid.UUID
    stars: int


def pool(worlds: list[CampaignWorld]) -> list[Drawn]:
    """Every card a pack can hold: each challenger of `worlds`, crowned ones
    left out (a world has none), duds included."""
    return [
        Drawn(week=w.week, character_id=uuid.UUID(id), stars=foe.total)
        for w in worlds
        for id, foe in campaign_worlds.foes_of(w).items()
    ]


def first_pack_day(session: Session, server: Server) -> int | None:
    """The first day with a pack: the first week that has cards
    (`card_weeks`) reached the Trading Post. None before its campaign world
    is there, and in speed mode. Cheap, like `card_weeks`."""
    if speed.is_speed(server):
        return None
    weeks = card_weeks(session, server)
    return max(first_day(server), opens_on(weeks[0])) if weeks else None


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
            select(Card.day).where(
                Card.seat_id == seat.id, Card.pack == DAILY, Card.day.in_(list(days))
            )
        )
    )
    return [d for d in days if d not in opened]


def medal_packs(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> list[tuple[int, int]]:
    """The medal packs waiting for you on `day`, as (week, stage), oldest
    world first: one for each campaign stage you earned all three medals
    of (`campaign.Medal`), from the day its world opens (`cards_on`, the
    Trading Post open), until you open it. Worked out from your medals, so it
    waits however long ago they were earned, and a stage's pack opens once,
    even if its progress is reset. Cheap: one query for the medals and one
    for the opened packs."""
    if speed.is_speed(server) or day < first_day(server):
        return []
    full = {m.value for m in campaign.Medal}
    earned = sorted(
        (week, stage)
        for week, stage, medals in session.execute(
            select(CampaignWorld.week, CampaignProgress.stage, CampaignProgress.medals)
            .join(CampaignWorld, CampaignWorld.id == CampaignProgress.world_id)
            .where(
                CampaignProgress.seat_id == seat.id,
                CampaignWorld.server_id == server.id,
            )
        )
        if full <= set(medals) and cards_on(week) <= day
    )
    if not earned:
        return []
    opened = set(
        session.scalars(
            select(Card.pack)
            .where(Card.seat_id == seat.id, Card.pack.like("medals:%"))
            .distinct()
        )
    )
    return [(w, s) for w, s in earned if medal_pack(w, s) not in opened]


def pack_week(session: Session, server: Server, day: int) -> int | None:
    """The newest week whose cards reached the Trading Post by `day`: the
    one whose cards `day`'s pack holds (`open_pack`). Cheap, like
    `waiting_packs`."""
    if speed.is_speed(server) or day < first_day(server):
        return None
    return max(open_weeks(session, server, day), default=None)


def draw_pack(cards: list[Drawn], rng: random.Random) -> list[Drawn]:
    """A pack's `rules.CARD_PACK_SIZE` cards out of `cards`: only the
    newest week's, the same one any number of times, each drawn with a
    weight of 1 / its stars (`card_weight`), so the more stars, the rarer."""
    newest = max(c.week for c in cards)
    world = [c for c in cards if c.week == newest]
    return rng.choices(
        world, weights=[card_weight(c.stars) for c in world], k=rules.CARD_PACK_SIZE
    )


def card_weight(stars: int) -> float:
    """How likely a card with `stars` is to be drawn in a pack, against
    the others of its world: 1 / its stars (at least 1)."""
    return 1 / max(stars, 1)


class PackError(Exception):
    pass


def open_pack(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> list[Card]:
    """Opens the oldest daily pack waiting on `day` (`waiting_packs`), as
    it was its own day: `rules.CARD_PACK_SIZE` cards of the newest week that
    had reached the Trading Post by then (`pack_week`), the same one any
    number of times, the ones with more stars rarer (`draw_pack`). Its
    cards are dated its day. With no daily pack waiting, the oldest medal
    pack (`medal_packs`): as many cards of its stage's world, dated `day`,
    whether or not its week reached the Trading Post.
    Doesn't commit; opening one twice at once breaks the cards' unique
    constraint."""
    if speed.is_speed(server):
        raise PackError("Speed mode has no Trading Post")
    if day < first_day(server):
        raise PackError("The Trading Post isn't open yet")
    waiting = waiting_packs(session, server, seat, day)
    if waiting:
        pack_day, pack = waiting[0], DAILY
        cards = pool(open_worlds(session, server, pack_day))
    else:
        medals = medal_packs(session, server, seat, day)
        if not medals:
            raise PackError("No pack to open")
        (week, stage), pack_day = medals[0], day
        pack = medal_pack(week, stage)
        cards = pool([w for w in card_worlds(session, server, day) if w.week == week])
    if not cards:
        raise PackError("No cards yet")
    opened = [
        Card(
            seat_id=seat.id,
            owner_id=seat.id,
            character_id=drawn.character_id,
            week=drawn.week,
            pack=pack,
            day=pack_day,
            slot=slot,
        )
        for slot, drawn in enumerate(draw_pack(cards, randomness.rng()))
    ]
    session.add_all(opened)
    session.flush()
    return opened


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
        return rules.card_tier(self.role)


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
