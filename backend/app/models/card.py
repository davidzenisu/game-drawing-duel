import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Integer, UniqueConstraint, Uuid, func
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class Card(Base):
    """A challenger's card a seat owns (`app.trading_post`): one of the
    cards of the daily pack they opened on `day`, at its place in the pack
    (`slot`), so a pack is opened once a day. `week` is the week of the
    challenger's campaign world, whose frozen stars give the card its
    rarity."""

    __tablename__ = "card"
    __table_args__ = (UniqueConstraint("seat_id", "day", "slot"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The last day of the challenger's week, its world's week.
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    # The day the pack was opened.
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    # Its place in that day's pack, from 0.
    slot: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
