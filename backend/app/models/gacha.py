import uuid
from datetime import datetime

from sqlalchemy import (
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now
from app.models.character import Character
from app.randomness import new_id


class PullGrant(Base):
    """One gacha pull awarded to a seat.

    `reason` names what earned it (e.g. "launch-bonus:3"), so the same reward
    can never be awarded twice.
    """

    __tablename__ = "pull_grant"
    __table_args__ = (UniqueConstraint("seat_id", "reason"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    reason: Mapped[str] = mapped_column(String(100), nullable=False)
    granted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class StarGrant(Base):
    """Stars, the currency, awarded to a seat (`app.stars`).

    `reason` names what earned them (e.g. "prompt:day-3"), so the same reward
    can never be awarded twice.
    """

    __tablename__ = "star_grant"
    __table_args__ = (UniqueConstraint("seat_id", "reason"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    reason: Mapped[str] = mapped_column(String(100), nullable=False)
    stars: Mapped[int] = mapped_column(Integer, nullable=False)
    granted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class Pull(Base):
    """A gacha pull: spends exactly one grant on a character of the pool."""

    __tablename__ = "pull"
    __table_args__ = (UniqueConstraint("seat_id", "number"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    # Each grant pays for one pull only.
    grant_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("pull_grant.id", ondelete="CASCADE"), nullable=False, unique=True
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The seat's pulls in order: 1, 2, 3, …
    number: Mapped[int] = mapped_column(Integer, nullable=False)
    # The rarity pulled, which the pity follows from. An `app.rules.Rarity`.
    rarity: Mapped[str] = mapped_column(String(20), nullable=False)
    # The banner pulled on, an `app.gacha.Banner`; the beginner guarantee
    # counts the standard one's pulls.
    banner: Mapped[str] = mapped_column(
        String(20), nullable=False, default="standard", server_default="standard"
    )
    pulled_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    character: Mapped[Character] = relationship()


class StandardRateUp(Base):
    """The legend a player chose to rate up on the standard banner for a
    week (`app.pulls.standard_rate_up`): one of the setup legends. Chosen
    once a week; only the current week's choice counts, so the banner goes
    back to equal chances every Monday."""

    __tablename__ = "standard_rate_up"
    __table_args__ = (UniqueConstraint("seat_id", "week"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    # The week it's for: its first day of the game (`days.week_start`).
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    chosen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
