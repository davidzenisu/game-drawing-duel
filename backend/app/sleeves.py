"""Sleeving a day's cards (`docs/concept/trading-post.md`): once a player
has every card of an album day (every challenger fought that day, duds
included) and owns every hero crowned from that day (the weekly hero and
the Arena's winners), they can sleeve the day, once, for
`rules.SLEEVE_STARS` stars. A copy of each of its cards goes into the sleeve
for good: it stays theirs, but doesn't trade or go in an army any more;
their other copies still do. Heroes don't trade anyway, so they're only
checked. A copy up in one of their open trades is only sleeved when it's
their last one, and its trade is withdrawn."""

import uuid
from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import album, pulls, rules, stars, trades
from app.models import Card, Server, ServerSeat, Sleeve, Trade, TradeStatus


class SleeveError(Exception):
    pass


@dataclass(frozen=True)
class Sleeved:
    """A day just sleeved, and the trades it withdrew."""

    sleeve: Sleeve
    withdrawn: int


def reason(day: int) -> str:
    """The star grant's reason for sleeving album day `day`."""
    return f"sleeve:day-{day}"


def days(session: Session, seat: ServerSeat) -> set[int]:
    """The album days `seat` sleeved."""
    return set(session.scalars(select(Sleeve.day).where(Sleeve.seat_id == seat.id)))


def sleeve(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    today: int,
    now: datetime,
) -> Sleeved:
    """Sleeves album day `day` for `seat`, who has every one of its cards
    and its crowned heroes: one copy of each card, preferably one not up in
    an open trade (else its trade is withdrawn), and the stars. Doesn't
    commit; the seat is locked, so its cards can't go elsewhere at the same
    time."""
    pulls.lock(session, seat.id)
    if day in days(session, seat):
        raise SleeveError("You already sleeved that day")
    entries = [
        e
        for e in album.entries(session, server, today)
        if e.season > 0 and e.day == day
    ]
    wanted = {e.character.id for e in entries if e.kind == album.Kind.CARD}
    heroes = {e.character.id for e in entries if e.kind == album.Kind.HERO}
    if not wanted:
        raise SleeveError("No such day at the Trading Post")
    copies = pulls.copies(session, seat)
    missing_heroes = sum(1 for id in heroes if not copies.get(id))
    held = trades.in_open_trades(session, seat)
    chosen: dict[uuid.UUID, Card] = {}
    for card in session.scalars(
        select(Card)
        .where(
            Card.owner_id == seat.id,
            Card.recruit_id.is_(None),
            Card.sleeve_id.is_(None),
            Card.character_id.in_(wanted),
        )
        # The oldest first, so the newest copies stay to trade.
        .order_by(Card.day, Card.slot, Card.id)
    ):
        best = chosen.get(card.character_id)
        if best is None or (best.id in held and card.id not in held):
            chosen[card.character_id] = card
    missing = len(wanted - chosen.keys())
    if missing:
        raise SleeveError(f"You're missing {missing} of the day's {len(wanted)} cards")
    if missing_heroes:
        raise SleeveError(
            f"You're missing {missing_heroes} of the day's {len(heroes)} heroes"
        )
    withdrawn = [c.id for c in chosen.values() if c.id in held]
    for trade in session.scalars(
        select(Trade).where(
            Trade.card_id.in_(withdrawn), Trade.status == TradeStatus.OPEN.value
        )
    ):
        trades.withdraw(session, server, seat, trade.id, today, now)
    row = Sleeve(seat_id=seat.id, day=day, sleeved_on=today)
    session.add(row)
    session.flush()
    for card in chosen.values():
        card.sleeve_id = row.id
    session.add(stars.grant(seat.id, reason(day), rules.SLEEVE_STARS))
    session.flush()
    return Sleeved(sleeve=row, withdrawn=len(withdrawn))
