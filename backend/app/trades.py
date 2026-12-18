"""Trades between players (`docs/concept/trading-post.md`): a player offers
another of the same server some of their cards and asks for some of the
other's in return, either side empty (a gift, or a request). The receiver
accepts or declines; on accept, the cards change hands at once
(`Card.owner_id`). The sender can withdraw an offer until it's answered,
and it expires after `rules.TRADE_OFFER_DAYS` days. Each player takes part
in `rules.TRADES_PER_DAY` trades a day at most (`trades_left`). Any card
you have and haven't used up in an army trades, as long as it isn't in
another open offer of yours; a card that goes elsewhere (in a trade or an
army) cancels the open offers holding it (`cancel_holding`)."""

import uuid
from collections.abc import Iterable

from sqlalchemy import and_, func, or_, select, update
from sqlalchemy.orm import Session

from app import pulls, rules
from app.models import Card, Server, ServerSeat, Trade, TradeCard, TradeStatus


class TradeError(Exception):
    pass


def expires_on(trade: Trade) -> int:
    """The day an open offer expires, unanswered."""
    return trade.day + rules.TRADE_OFFER_DAYS


def expire(session: Session, server: Server, day: int) -> None:
    """Marks the open offers of `server` that weren't answered in time as
    expired. Doesn't commit."""
    session.execute(
        update(Trade)
        .where(
            Trade.server_id == server.id,
            Trade.status == TradeStatus.OPEN.value,
            Trade.day <= day - rules.TRADE_OFFER_DAYS,
        )
        .values(status=TradeStatus.EXPIRED.value, answered_day=day)
    )


def trades_left(session: Session, seat: ServerSeat, day: int) -> int:
    """The trades you may still take part in on `day`: an offer counts the
    day it's sent, for its sender (answered or not), and the day it's
    accepted, for its receiver."""
    used = session.scalar(
        select(func.count(Trade.id)).where(
            or_(
                and_(Trade.sender_id == seat.id, Trade.day == day),
                and_(
                    Trade.receiver_id == seat.id,
                    Trade.status == TradeStatus.ACCEPTED.value,
                    Trade.answered_day == day,
                ),
            )
        )
    )
    return max(0, rules.TRADES_PER_DAY - (used or 0))


def partners(session: Session, server: Server, seat: ServerSeat) -> list[ServerSeat]:
    """The players you can trade with: everyone else who joined `server`
    and is still in it, by roster position."""
    return [
        s
        for s in sorted(server.seats, key=lambda s: s.position)
        if s.id != seat.id and s.player_id is not None and s.dismissed_at is None
    ]


def cards_of(
    session: Session, seats: Iterable[ServerSeat]
) -> dict[uuid.UUID, list[Card]]:
    """The cards each of `seats` has and hasn't used up, by seat id, the
    latest pack's first."""
    ids = [s.id for s in seats]
    result: dict[uuid.UUID, list[Card]] = {id: [] for id in ids}
    if not ids:
        return result
    for card in session.scalars(
        select(Card)
        .where(Card.owner_id.in_(ids), Card.recruit_id.is_(None))
        .order_by(Card.day.desc(), Card.slot, Card.id)
    ):
        result[card.owner_id].append(card)
    return result


def _usable(
    session: Session, owner: ServerSeat, card_ids: list[uuid.UUID]
) -> list[Card]:
    """`card_ids`, if they're all `owner`'s and not used up."""
    if not card_ids:
        return []
    cards = list(
        session.scalars(
            select(Card).where(
                Card.id.in_(card_ids),
                Card.owner_id == owner.id,
                Card.recruit_id.is_(None),
            )
        )
    )
    if len(cards) != len(card_ids):
        raise TradeError(f"Those aren't all {owner.name}'s cards any more")
    return cards


def offer(
    session: Session,
    server: Server,
    seat: ServerSeat,
    receiver_position: int,
    offered: list[uuid.UUID],
    asked: list[uuid.UUID],
    day: int,
) -> Trade:
    """Offers the player at `receiver_position` a trade: `seat`'s cards
    `offered` for theirs `asked`. Doesn't commit; the seat is locked, so
    the same cards can't be offered twice at once."""
    pulls.lock(session, seat.id)
    receiver = next(
        (s for s in partners(session, server, seat) if s.position == receiver_position),
        None,
    )
    if receiver is None:
        raise TradeError("No such player to trade with")
    if not offered and not asked:
        raise TradeError("Pick at least one card")
    if len(set(offered)) != len(offered) or len(set(asked)) != len(asked):
        raise TradeError("A card can only be traded once")
    if max(len(offered), len(asked)) > rules.TRADE_MAX_CARDS:
        raise TradeError(f"At most {rules.TRADE_MAX_CARDS} cards each way")
    if trades_left(session, seat, day) == 0:
        raise TradeError(f"You've made your {rules.TRADES_PER_DAY} trades for today")
    _usable(session, seat, offered)
    _usable(session, receiver, asked)
    # Your cards in your other open offers.
    held = set(
        session.scalars(
            select(TradeCard.card_id)
            .join(Trade, Trade.id == TradeCard.trade_id)
            .where(
                Trade.sender_id == seat.id,
                Trade.status == TradeStatus.OPEN.value,
                TradeCard.asked.is_(False),
            )
        )
    )
    if held & set(offered):
        raise TradeError("One of those cards is in another offer of yours")
    trade = Trade(
        server_id=server.id,
        sender_id=seat.id,
        receiver_id=receiver.id,
        day=day,
        cards=[TradeCard(card_id=id, asked=False) for id in offered]
        + [TradeCard(card_id=id, asked=True) for id in asked],
    )
    session.add(trade)
    session.flush()
    return trade


def _trade(session: Session, server: Server, trade_id: uuid.UUID) -> Trade:
    trade = session.get(Trade, trade_id)
    if trade is None or trade.server_id != server.id:
        raise TradeError("No such trade")
    return trade


def _answer(session: Session, trade: Trade, status: TradeStatus, day: int) -> None:
    """Answers `trade` if it's still open."""
    answered = session.execute(
        update(Trade)
        .where(Trade.id == trade.id, Trade.status == TradeStatus.OPEN.value)
        .values(status=status.value, answered_day=day)
    )
    if answered.rowcount == 0:
        raise TradeError("That offer was answered already")
    session.refresh(trade)


def cancel_holding(
    session: Session,
    card_ids: Iterable[uuid.UUID],
    day: int,
    keep: uuid.UUID | None = None,
) -> None:
    """Cancels the open offers holding any of `card_ids` (but `keep`):
    those cards went elsewhere. Doesn't commit."""
    ids = list(card_ids)
    if not ids:
        return
    holding = select(TradeCard.trade_id).where(TradeCard.card_id.in_(ids))
    conditions = [Trade.id.in_(holding), Trade.status == TradeStatus.OPEN.value]
    if keep is not None:
        conditions.append(Trade.id != keep)
    session.execute(
        update(Trade)
        .where(*conditions)
        .values(status=TradeStatus.CANCELLED.value, answered_day=day)
        .execution_options(synchronize_session=False)
    )


def accept(
    session: Session, server: Server, seat: ServerSeat, trade_id: uuid.UUID, day: int
) -> Trade:
    """Accepts an offer made to `seat`: its cards change hands, if both
    players still have them. Doesn't commit; both seats are locked, so
    their cards can't go elsewhere at the same time."""
    trade = _trade(session, server, trade_id)
    if trade.receiver_id != seat.id:
        raise TradeError("That offer isn't for you")
    for id in sorted([trade.sender_id, trade.receiver_id]):
        pulls.lock(session, id)
    session.refresh(trade)
    if trade.status != TradeStatus.OPEN.value:
        raise TradeError("That offer was answered already")
    if day >= expires_on(trade):
        raise TradeError("That offer expired")
    if trades_left(session, seat, day) == 0:
        raise TradeError(f"You've made your {rules.TRADES_PER_DAY} trades for today")
    sender = session.get(ServerSeat, trade.sender_id)
    offered = _usable(session, sender, [c.card_id for c in trade.cards if not c.asked])
    asked = _usable(session, seat, [c.card_id for c in trade.cards if c.asked])
    _answer(session, trade, TradeStatus.ACCEPTED, day)
    for card in offered:
        card.owner_id = seat.id
    for card in asked:
        card.owner_id = sender.id
    session.flush()
    cancel_holding(session, [c.id for c in offered + asked], day, keep=trade.id)
    return trade


def decline(
    session: Session, server: Server, seat: ServerSeat, trade_id: uuid.UUID, day: int
) -> Trade:
    """Declines an offer made to `seat`. Doesn't commit."""
    trade = _trade(session, server, trade_id)
    if trade.receiver_id != seat.id:
        raise TradeError("That offer isn't for you")
    _answer(session, trade, TradeStatus.DECLINED, day)
    return trade


def withdraw(
    session: Session, server: Server, seat: ServerSeat, trade_id: uuid.UUID, day: int
) -> Trade:
    """Takes back an offer `seat` made, while it's open. Doesn't commit."""
    trade = _trade(session, server, trade_id)
    if trade.sender_id != seat.id:
        raise TradeError("That offer isn't yours")
    _answer(session, trade, TradeStatus.WITHDRAWN, day)
    return trade


def of(session: Session, seat: ServerSeat, day: int) -> list[Trade]:
    """Your trades: the open offers you made or got, and those answered in
    the last `rules.TRADE_OFFER_DAYS` days, newest first."""
    return list(
        session.scalars(
            select(Trade)
            .where(
                or_(Trade.sender_id == seat.id, Trade.receiver_id == seat.id),
                or_(
                    Trade.status == TradeStatus.OPEN.value,
                    Trade.answered_day > day - rules.TRADE_OFFER_DAYS,
                ),
            )
            .order_by(Trade.created_at.desc(), Trade.id)
        )
    )


def incoming(session: Session, seat: ServerSeat, day: int) -> int:
    """The open offers waiting for your answer: cheap, for the
    notification board."""
    return (
        session.scalar(
            select(func.count(Trade.id)).where(
                Trade.receiver_id == seat.id,
                Trade.status == TradeStatus.OPEN.value,
                Trade.day > day - rules.TRADE_OFFER_DAYS,
            )
        )
        or 0
    )
