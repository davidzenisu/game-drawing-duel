"""Trades between players (`docs/concept/trading-post.md`): a player puts up
one of their cards for a copy of a challenger they want, picked in the
album, and anyone else on the server who has one can accept: the two cards
change hands at once, one for one, and accepting earns
`rules.TRADE_ACCEPT_STARS` stars (`reason`). A trade stays open
`rules.TRADE_HOURS` hours, and the player who put it up can withdraw it
until it's accepted, or renew it (`renew`), also shortly after it expired,
for another of their trades of the day. Each player takes part in `rules.TRADES_PER_DAY`
trades a day at most (`trades_left`). Any card you have and haven't used up
in an army or sleeved trades, but a card is up in one trade at a time; one
sent in an army cancels its trade (`cancel_holding`). The player who put a
trade up is told once it's accepted (`unseen`), until they've seen it
(`see`)."""

import uuid
from collections import Counter
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import datetime, timedelta

from sqlalchemy import ColumnElement, and_, func, or_, select, update
from sqlalchemy.orm import Session, aliased

from app import pulls, rules, stars, trading_post
from app.models import Card, Character, Server, ServerSeat, Trade, TradeStatus

# How many days a closed trade stays listed for its players (`of`), and an
# expired one can be renewed (`renew`).
LATELY_DAYS = 3


class TradeError(Exception):
    pass


@dataclass(frozen=True)
class Accepted:
    """A trade of yours someone accepted: who, and the titles of the card
    you gave and the one you got."""

    id: uuid.UUID
    receiver_id: uuid.UUID
    gave: str
    got: str


def reason(trade_id: uuid.UUID) -> str:
    """The reason of the stars for accepting a trade (`StarGrant`)."""
    return f"trade-accepted:{trade_id}"


def expire(session: Session, server: Server, day: int, now: datetime) -> None:
    """Marks the open trades of `server` nobody accepted in time as
    expired. Doesn't commit."""
    session.execute(
        update(Trade)
        .where(
            Trade.server_id == server.id,
            Trade.status == TradeStatus.OPEN.value,
            Trade.expires_at <= now,
        )
        .values(status=TradeStatus.EXPIRED.value, answered_day=day)
        .execution_options(synchronize_session=False)
    )


def trades_left(session: Session, seat: ServerSeat, day: int) -> int:
    """The trades you may still take part in on `day`: a trade counts the
    day it's put up, for the player who put it up (accepted or not), and
    the day it's accepted, for the one who accepts it."""
    used = session.scalar(
        select(func.count(Trade.id)).where(
            or_(
                and_(Trade.sender_id == seat.id, Trade.day == day),
                and_(Trade.receiver_id == seat.id, Trade.answered_day == day),
            )
        )
    )
    return max(0, rules.TRADES_PER_DAY - (used or 0))


def in_open_trades(session: Session, seat: ServerSeat) -> set[uuid.UUID]:
    """Your cards up in your open trades."""
    return set(
        session.scalars(
            select(Trade.card_id).where(
                Trade.sender_id == seat.id, Trade.status == TradeStatus.OPEN.value
            )
        )
    )


def copy_to_give(
    session: Session, seat: ServerSeat, wanted_id: uuid.UUID
) -> Card | None:
    """The card of challenger `wanted_id` you'd give to accept a trade: one
    you have, haven't used up or sleeved and haven't put up in a trade of
    your own, the most recent first."""
    held = in_open_trades(session, seat)
    return next(
        (
            card
            for card in session.scalars(
                select(Card)
                .where(
                    Card.owner_id == seat.id,
                    Card.character_id == wanted_id,
                    Card.recruit_id.is_(None),
                    Card.sleeve_id.is_(None),
                )
                .order_by(Card.day.desc(), Card.slot, Card.id)
            )
            if card.id not in held
        ),
        None,
    )


def _givable(server: Server, seat: ServerSeat, now: datetime) -> ColumnElement[bool]:
    """The cards other players of `server` could give to accept a trade, as
    `copy_to_give` picks them: those they have, haven't used up or sleeved
    and haven't put up in an open trade. For a query of `Card` joined to its
    owner's `ServerSeat`."""
    up = select(Trade.card_id).where(
        Trade.server_id == server.id,
        Trade.status == TradeStatus.OPEN.value,
        Trade.expires_at > now,
    )
    return and_(
        ServerSeat.server_id == server.id,
        Card.owner_id != seat.id,
        Card.recruit_id.is_(None),
        Card.sleeve_id.is_(None),
        Card.id.not_in(up),
    )


def holders(
    session: Session, server: Server, seat: ServerSeat, now: datetime
) -> Counter[uuid.UUID]:
    """How many other players of `server` could give a card of each
    challenger to accept a trade (`_givable`)."""
    rows = session.execute(
        select(Card.character_id, func.count(Card.owner_id.distinct()))
        .join(ServerSeat, ServerSeat.id == Card.owner_id)
        .where(_givable(server, seat, now))
        .group_by(Card.character_id)
    )
    return Counter({id: n for id, n in rows})


def needs(
    session: Session,
    server: Server,
    seat: ServerSeat,
    wanted_id: uuid.UUID,
    now: datetime,
) -> tuple[int, dict[uuid.UUID, int]]:
    """How many other players could give a card of challenger `wanted_id`
    (as `holders` counts them) and, for each challenger `seat` has a card
    of, how many of those don't have one. A sleeved card or one up in a
    trade is still theirs; one used up in an army isn't."""
    givers = set(
        session.scalars(
            select(Card.owner_id)
            .join(ServerSeat, ServerSeat.id == Card.owner_id)
            .where(Card.character_id == wanted_id, _givable(server, seat, now))
        )
    )
    having: dict[uuid.UUID, set[uuid.UUID]] = {}
    for character_id, owner_id in session.execute(
        select(Card.character_id, Card.owner_id)
        .where(Card.owner_id.in_({*givers, seat.id}), Card.recruit_id.is_(None))
        .distinct()
    ):
        having.setdefault(character_id, set()).add(owner_id)
    return len(givers), {
        id: len(givers - owners) for id, owners in having.items() if seat.id in owners
    }


def offer(
    session: Session,
    server: Server,
    seat: ServerSeat,
    card_id: uuid.UUID,
    wanted_id: uuid.UUID,
    day: int,
    now: datetime,
) -> Trade:
    """Puts up `seat`'s card `card_id` for a copy of challenger
    `wanted_id`, one of the cards there are (`trading_post.card_worlds`). Doesn't
    commit; the seat is locked, so the same card can't be put up twice at
    once."""
    pulls.lock(session, seat.id)
    card = session.get(Card, card_id)
    if card is None or card.owner_id != seat.id or card.recruit_id is not None:
        raise TradeError("That isn't your card any more")
    if card.sleeve_id is not None:
        raise TradeError("That card is sleeved: only its duplicates trade")
    if card_id in in_open_trades(session, seat):
        raise TradeError("That card is up in another trade of yours")
    cards = {
        d.character_id
        for d in trading_post.pool(trading_post.card_worlds(session, server, day))
    }
    if wanted_id not in cards:
        raise TradeError("No such card at the Trading Post")
    if wanted_id == card.character_id:
        raise TradeError("That's the same card")
    if trades_left(session, seat, day) == 0:
        raise TradeError(f"You've made your {rules.TRADES_PER_DAY} trades for today")
    trade = Trade(
        server_id=server.id,
        sender_id=seat.id,
        card_id=card_id,
        wanted_id=wanted_id,
        day=day,
        expires_at=now + timedelta(hours=rules.TRADE_HOURS),
    )
    session.add(trade)
    session.flush()
    return trade


def _trade(session: Session, server: Server, trade_id: uuid.UUID) -> Trade:
    trade = session.get(Trade, trade_id)
    if trade is None or trade.server_id != server.id:
        raise TradeError("No such trade")
    return trade


def _close(
    session: Session, trade: Trade, status: TradeStatus, day: int, now: datetime
) -> None:
    """Closes `trade` if it's still open and hasn't expired."""
    closed = session.execute(
        update(Trade)
        .where(
            Trade.id == trade.id,
            Trade.status == TradeStatus.OPEN.value,
            Trade.expires_at > now,
        )
        .values(status=status.value, answered_day=day)
        # Compared in the database: SQLite's datetimes come back naive.
        .execution_options(synchronize_session=False)
    )
    if closed.rowcount == 0:
        raise TradeError("That trade isn't open any more")
    session.refresh(trade)


def cancel_holding(session: Session, card_ids: Iterable[uuid.UUID], day: int) -> None:
    """Cancels the open trades of any of `card_ids`: those cards went
    elsewhere. Doesn't commit."""
    ids = list(card_ids)
    if not ids:
        return
    session.execute(
        update(Trade)
        .where(Trade.card_id.in_(ids), Trade.status == TradeStatus.OPEN.value)
        .values(status=TradeStatus.CANCELLED.value, answered_day=day)
        .execution_options(synchronize_session=False)
    )


def accept(
    session: Session,
    server: Server,
    seat: ServerSeat,
    trade_id: uuid.UUID,
    day: int,
    now: datetime,
) -> Trade:
    """Accepts another player's trade: `seat` gives a copy of the wanted
    challenger (`copy_to_give`) and gets the card put up, and
    `rules.TRADE_ACCEPT_STARS` stars. Doesn't commit; both seats are
    locked, so their cards can't go elsewhere at the same time."""
    trade = _trade(session, server, trade_id)
    if trade.sender_id == seat.id:
        raise TradeError("That's your own trade")
    for id in sorted([trade.sender_id, seat.id]):
        pulls.lock(session, id)
    session.refresh(trade)
    if trades_left(session, seat, day) == 0:
        raise TradeError(f"You've made your {rules.TRADES_PER_DAY} trades for today")
    card = session.get(Card, trade.card_id)
    if (
        card.owner_id != trade.sender_id
        or card.recruit_id is not None
        or card.sleeve_id is not None
    ):
        raise TradeError("That card is gone")
    given = copy_to_give(session, seat, trade.wanted_id)
    if given is None:
        raise TradeError("You don't have that card to give")
    _close(session, trade, TradeStatus.ACCEPTED, day, now)
    trade.receiver_id = seat.id
    trade.received_card_id = given.id
    card.owner_id = seat.id
    given.owner_id = trade.sender_id
    session.add(stars.grant(seat.id, reason(trade.id), rules.TRADE_ACCEPT_STARS))
    session.flush()
    return trade


def withdraw(
    session: Session,
    server: Server,
    seat: ServerSeat,
    trade_id: uuid.UUID,
    day: int,
    now: datetime,
) -> Trade:
    """Takes back a trade `seat` put up, while it's open. Doesn't commit."""
    trade = _trade(session, server, trade_id)
    if trade.sender_id != seat.id:
        raise TradeError("That trade isn't yours")
    _close(session, trade, TradeStatus.WITHDRAWN, day, now)
    return trade


def renew(
    session: Session,
    server: Server,
    seat: ServerSeat,
    trade_id: uuid.UUID,
    day: int,
    now: datetime,
) -> Trade:
    """Puts up a trade of `seat` again, for a full `rules.TRADE_HOURS` from
    now: one that's still open, or that expired in the last few days. The
    old trade closes and a new one of the same cards takes its place, so
    both count on the day they were put up (`trades_left`), and what goes
    for a new trade goes for it (`offer`). Doesn't commit."""
    trade = _trade(session, server, trade_id)
    if trade.sender_id != seat.id:
        raise TradeError("That trade isn't yours")
    pulls.lock(session, seat.id)
    closed = session.execute(
        update(Trade)
        .where(
            Trade.id == trade.id,
            or_(
                Trade.status == TradeStatus.OPEN.value,
                and_(
                    Trade.status == TradeStatus.EXPIRED.value,
                    Trade.answered_day > day - LATELY_DAYS,
                ),
            ),
        )
        .values(status=TradeStatus.RENEWED.value, answered_day=day)
        .execution_options(synchronize_session=False)
    )
    if closed.rowcount == 0:
        raise TradeError("That trade can't be renewed any more")
    session.refresh(trade)
    return offer(session, server, seat, trade.card_id, trade.wanted_id, day, now)


def of(session: Session, server: Server, seat: ServerSeat, day: int) -> list[Trade]:
    """The trades to show you: every open trade of the server, and yours
    (put up or accepted) closed in the last few days, the newest first. Not those renewed: the
    trade that took their place is there."""
    return list(
        session.scalars(
            select(Trade)
            .where(
                Trade.server_id == server.id,
                or_(
                    Trade.status == TradeStatus.OPEN.value,
                    and_(
                        or_(Trade.sender_id == seat.id, Trade.receiver_id == seat.id),
                        Trade.answered_day > day - LATELY_DAYS,
                        Trade.status != TradeStatus.RENEWED.value,
                    ),
                ),
            )
            .order_by(Trade.created_at.desc(), Trade.id)
        )
    )


def acceptable(
    session: Session, server: Server, seat: ServerSeat, now: datetime
) -> int:
    """The open trades of other players you could accept: you have a copy
    of the card they want to give. Cheap enough for the status."""
    open_trades = list(
        session.execute(
            select(Trade.wanted_id).where(
                Trade.server_id == server.id,
                Trade.status == TradeStatus.OPEN.value,
                Trade.expires_at > now,
                Trade.sender_id != seat.id,
            )
        ).scalars()
    )
    if not open_trades:
        return 0
    held = in_open_trades(session, seat)
    copies: dict[uuid.UUID, int] = {}
    for card in session.execute(
        select(Card.id, Card.character_id).where(
            Card.owner_id == seat.id,
            Card.recruit_id.is_(None),
            Card.sleeve_id.is_(None),
            Card.character_id.in_(set(open_trades)),
        )
    ):
        if card.id not in held:
            copies[card.character_id] = copies.get(card.character_id, 0) + 1
    return sum(1 for wanted in open_trades if copies.get(wanted))


def unseen(session: Session, seat: ServerSeat) -> list[Accepted]:
    """The trades `seat` put up that were accepted, which they haven't seen
    yet (`see`), however long ago; the latest first. Cheap enough for the
    status."""
    gave, got = aliased(Character), aliased(Character)
    rows = session.execute(
        select(Trade.id, Trade.receiver_id, gave.title, got.title)
        .join(Card, Card.id == Trade.card_id)
        .join(gave, gave.id == Card.character_id)
        .join(got, got.id == Trade.wanted_id)
        .where(
            Trade.sender_id == seat.id,
            Trade.status == TradeStatus.ACCEPTED.value,
            Trade.seen_at.is_(None),
        )
        .order_by(Trade.answered_day.desc(), Trade.created_at.desc(), Trade.id)
    )
    return [Accepted(*row) for row in rows]


def see(
    session: Session, seat: ServerSeat, trade_ids: Iterable[uuid.UUID], now: datetime
) -> None:
    """Marks those of `trade_ids` that `seat` put up and were accepted as
    seen; the others are left alone. Doesn't commit."""
    session.execute(
        update(Trade)
        .where(
            Trade.id.in_(list(trade_ids)),
            Trade.sender_id == seat.id,
            Trade.status == TradeStatus.ACCEPTED.value,
            Trade.seen_at.is_(None),
        )
        .values(seen_at=now)
        .execution_options(synchronize_session=False)
    )
