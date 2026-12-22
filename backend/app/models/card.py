import uuid
from datetime import datetime

from sqlalchemy import (
    JSON,
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class Card(Base):
    """A challenger's card (`app.trading_post`): one of the cards of a pack
    a seat opened (`seat_id`), at its place in the pack (`slot`). `pack` is
    which: `daily` for the daily pack of `day`, so each day's is opened
    once, or `medals:<week>:<stage>` for a stage's medal pack, opened on
    `day`, so each stage's is opened once. `owner_id` is the seat that
    has it now: the one that opened it, until it's traded (`app.trades`).
    `week` is the week of the challenger's campaign world, whose frozen
    stars give the card its rarity. Once sent in an army (`recruit_id`),
    it's used up but stays, so its pack stays opened. Once sleeved with its
    week's other cards (`sleeve_id`, `app.sleeves`), it stays yours for
    good: it doesn't trade or go in an army any more."""

    __tablename__ = "card"
    __table_args__ = (UniqueConstraint("seat_id", "pack", "day", "slot"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    # The seat that opened its pack.
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The seat that has it now.
    owner_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The last day of the challenger's week, its world's week.
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    # The pack it came in: "daily", or a stage's "medals:<week>:<stage>"
    # (`app.trading_post.medal_pack`).
    pack: Mapped[str] = mapped_column(
        String(32), nullable=False, default="daily", server_default="daily"
    )
    # The day whose daily pack it came in (opened then or a few days later),
    # or the day a medal pack was opened.
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    # Its place in that day's pack, from 0.
    slot: Mapped[int] = mapped_column(Integer, nullable=False)
    # The army it was sent in (`app.armies`), using it up; none while it's
    # yours to use.
    recruit_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("recruit.id", ondelete="CASCADE"), nullable=True, index=True
    )
    # The sleeve that holds it (`app.sleeves`); none while it trades.
    sleeve_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("sleeve.id", ondelete="SET NULL"), nullable=True, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class Sleeve(Base):
    """An album day a seat sleeved (`app.sleeves`): once it had every card
    of the day and its crowned heroes, a copy of each card went into its
    sleeve (`Card.sleeve_id`) for good, for `rules.SLEEVE_STARS` stars, on
    `sleeved_on`. Each seat sleeves a day once."""

    __tablename__ = "sleeve"
    __table_args__ = (UniqueConstraint("seat_id", "day"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    # The album day sleeved: the day its cards were fought, like the
    # album's entries.
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    # The day it was sleeved.
    sleeved_on: Mapped[int] = mapped_column(Integer, nullable=False)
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
    army's cards are used up (`Card.recruit_id`); `cards` keeps their
    character ids, and `day` the day it was sent."""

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
