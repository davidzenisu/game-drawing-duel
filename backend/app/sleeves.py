"""Sleeving a week's cards (`docs/concept/trading-post.md`): once a player
has every card of a week (every challenger of its campaign world, duds
included), they can sleeve the week, once, for `rules.SLEEVE_STARS` stars.
A copy of each of its cards goes into the sleeve for good: it stays theirs,
but doesn't trade or go in an army any more; their other copies still do.
A copy up in one of their open trades is only sleeved when it's their last
one, and its trade is withdrawn."""

import uuid
from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import pulls, rules, stars, trades, trading_post
from app.models import Card, Server, ServerSeat, Sleeve, Trade, TradeStatus


class SleeveError(Exception):
    pass


@dataclass(frozen=True)
class Sleeved:
    """A week just sleeved, and the trades it withdrew."""

    sleeve: Sleeve
    withdrawn: int


def reason(week: int) -> str:
    """The star grant's reason for sleeving `week`."""
    return f"sleeve:week-{week}"


def weeks(session: Session, seat: ServerSeat) -> set[int]:
    """The weeks `seat` sleeved."""
    return set(session.scalars(select(Sleeve.week).where(Sleeve.seat_id == seat.id)))


def week_cards(session: Session, server: Server, day: int, week: int) -> set[uuid.UUID]:
    """The challengers of `week` that are cards by `day`: its whole set."""
    return {
        d.character_id
        for d in trading_post.pool(trading_post.card_worlds(session, server, day))
        if d.week == week
    }


def sleeve(
    session: Session,
    server: Server,
    seat: ServerSeat,
    week: int,
    day: int,
    now: datetime,
) -> Sleeved:
    """Sleeves `week` for `seat`, who has every one of its cards: one copy
    of each, preferably one not up in an open trade (else its trade is
    withdrawn), and the stars. Doesn't commit; the seat is locked, so its
    cards can't go elsewhere at the same time."""
    pulls.lock(session, seat.id)
    if week in weeks(session, seat):
        raise SleeveError("You already sleeved that week")
    wanted = week_cards(session, server, day, week)
    if not wanted:
        raise SleeveError("No such week at the Trading Post")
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
        raise SleeveError(f"You're missing {missing} of the week's {len(wanted)} cards")
    withdrawn = [c.id for c in chosen.values() if c.id in held]
    for trade in session.scalars(
        select(Trade).where(
            Trade.card_id.in_(withdrawn), Trade.status == TradeStatus.OPEN.value
        )
    ):
        trades.withdraw(session, server, seat, trade.id, day, now)
    row = Sleeve(seat_id=seat.id, week=week, day=day)
    session.add(row)
    session.flush()
    for card in chosen.values():
        card.sleeve_id = row.id
    session.add(stars.grant(seat.id, reason(week), rules.SLEEVE_STARS))
    session.flush()
    return Sleeved(sleeve=row, withdrawn=len(withdrawn))
