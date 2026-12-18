import enum
import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    ForeignKey,
    Integer,
    String,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now
from app.randomness import new_id


class TradeStatus(enum.StrEnum):
    # Waiting for its receiver's answer.
    OPEN = "open"
    # Its cards changed hands.
    ACCEPTED = "accepted"
    DECLINED = "declined"
    # Taken back by its sender.
    WITHDRAWN = "withdrawn"
    # Not answered in time (`rules.TRADE_OFFER_DAYS`).
    EXPIRED = "expired"
    # One of its cards went elsewhere: in another trade or an army.
    CANCELLED = "cancelled"


class Trade(Base):
    """A trade one player offered another of the same server
    (`app.trades`): the cards its sender gives and those it asks for in
    return (`TradeCard`), either side empty (a gift, or a request), sent on
    `day` and answered (`status`) on `answered_day`."""

    __tablename__ = "trade"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False, index=True
    )
    sender_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    receiver_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    status: Mapped[str] = mapped_column(
        String(16), nullable=False, default=TradeStatus.OPEN.value
    )
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    answered_day: Mapped[int | None] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    cards: Mapped[list[TradeCard]] = relationship(
        back_populates="trade", cascade="all, delete-orphan"
    )


class TradeCard(Base):
    """A card of a trade: one its sender gives, or one it asks for
    (`asked`)."""

    __tablename__ = "trade_card"

    trade_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("trade.id", ondelete="CASCADE"), primary_key=True
    )
    card_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("card.id", ondelete="CASCADE"), primary_key=True, index=True
    )
    asked: Mapped[bool] = mapped_column(Boolean, nullable=False)

    trade: Mapped[Trade] = relationship(back_populates="cards")
