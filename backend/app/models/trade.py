import enum
import uuid
from datetime import datetime

from sqlalchemy import (
    DateTime,
    ForeignKey,
    Integer,
    String,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class TradeStatus(enum.StrEnum):
    # Waiting for someone to accept it.
    OPEN = "open"
    # Its cards changed hands.
    ACCEPTED = "accepted"
    # Taken back by the player who put it up.
    WITHDRAWN = "withdrawn"
    # Not accepted in time (`rules.TRADE_HOURS`).
    EXPIRED = "expired"
    # Its card went elsewhere: in an army.
    CANCELLED = "cancelled"
    # Put up again by its player, as a new trade of the same cards. Kept
    # for the day's count only: nobody is shown it.
    RENEWED = "renewed"


class Trade(Base):
    """A trade a player put up on their server (`app.trades`): one of their
    cards (`card_id`) for a copy of the challenger they want
    (`wanted_id`), for anyone to accept who has one. Put up on `day`, open
    until `expires_at`; once accepted, `receiver_id` is who accepted it,
    with the card they gave (`received_card_id`), on `answered_day`, and
    `seen_at` when its sender saw that it was."""

    __tablename__ = "trade"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False, index=True
    )
    sender_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    card_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("card.id", ondelete="CASCADE"), nullable=False, index=True
    )
    wanted_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    receiver_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), index=True
    )
    received_card_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("card.id", ondelete="CASCADE"), index=True
    )
    status: Mapped[str] = mapped_column(
        String(16), nullable=False, default=TradeStatus.OPEN.value
    )
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    answered_day: Mapped[int | None] = mapped_column(Integer)
    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    # When its sender saw it was accepted (`app.trades.see`): until then the
    # notification board tells them. Null for any other trade.
    seen_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
