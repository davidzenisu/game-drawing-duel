import uuid
from datetime import datetime

from sqlalchemy import (
    JSON,
    DateTime,
    ForeignKey,
    Integer,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class CardPack(Base):
    """A daily pack a seat opened (`app.trading_post`): `day` is the day it
    was the pack of, which may be before the day it was opened (packs wait
    for a few days). Each day's pack is opened once; it stays opened even
    once its cards are used up in an army."""

    __tablename__ = "card_pack"
    __table_args__ = (UniqueConstraint("seat_id", "day"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class Card(Base):
    """A challenger's card a seat owns (`app.trading_post`): one of the
    cards of the daily pack of `day` they opened (`CardPack`), at its place
    in the pack (`slot`). `week` is the week of the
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
    # The day whose pack it came in (opened then or a few days later).
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    # Its place in that day's pack, from 0.
    slot: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class CallToArms(Base):
    """A crowned hero's call to arms (`app.armies`): the army it asks for,
    drawn once its week (`week`, its world's) reaches the Trading Post and
    frozen then, the same for every player. `stars` are the stars the hero
    was crowned with; `data` holds the army's rules: its `size`, star
    `target`, the `wanted` cards (character ids) and its `orders` (each a
    `kind`, a `count` or the seat ids it names, `seats`)."""

    __tablename__ = "call_to_arms"
    __table_args__ = (UniqueConstraint("server_id", "character_id"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    stars: Mapped[int] = mapped_column(Integer, nullable=False)
    data: Mapped[dict] = mapped_column(JSON, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class Recruit(Base):
    """A hero a seat recruited by answering its call to arms with an army
    (`app.armies`): a copy of it (`character_id`), like a pulled one, but
    not a pull, so not counted for pity. Each seat answers a call once. The
    army's cards are used up; `cards` keeps their character ids, and `day`
    the day it was sent."""

    __tablename__ = "recruit"
    __table_args__ = (UniqueConstraint("seat_id", "call_id"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    call_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("call_to_arms.id", ondelete="CASCADE"), nullable=False, index=True
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    cards: Mapped[list] = mapped_column(JSON, nullable=False)
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
