import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    false,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now


class Server(Base):
    """A group of friends playing together, joined with a 6-digit code."""

    __tablename__ = "server"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    code: Mapped[str] = mapped_column(String(6), nullable=False, unique=True)
    admin_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("player.id"), nullable=False)
    # "regular", or "speed" for a one-off session on timers (see
    # `app.speed`).
    mode: Mapped[str] = mapped_column(
        String(10), nullable=False, default="regular", server_default="regular"
    )
    # Test sessions start without everyone, use a short setup and let the
    # day be advanced on demand. Only accounts with the admin permission
    # create them (see README, "Test sessions").
    is_test: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
    # When the admin started the initial drawing setup; null in the lobby.
    setup_started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # When everyone finished the setup and the game began.
    launched_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # The current day of a test session, which advances on demand. Regular
    # servers count days from the launch, at midnight UTC.
    test_day: Mapped[int | None] = mapped_column(Integer)
    # The first day whose prompts, and so their challengers' boosts and
    # fights, are handed round at random (`app.days.shuffled`): day 1 for
    # games launched since, the day after the change went live for the ones
    # running then; null keeps the roster order (speed sessions running
    # then, which were over within days).
    shuffled_from_day: Mapped[int | None] = mapped_column(Integer)
    # The first day whose players who wrote no prompt draw the premade one
    # standing in for theirs, the others handing round only the prompts
    # written (`app.days.own_standins`): day 1 for games launched since, the
    # day this went live for the ones running then; null hands the premade
    # ones round too (speed sessions running then, over within days).
    own_standins_from_day: Mapped[int | None] = mapped_column(Integer)
    # Speed mode: the latest day that started early, once everyone was done,
    # and when; later days follow on their timers (`app.speed`). Day 1 from
    # the launch on.
    speed_day: Mapped[int | None] = mapped_column(Integer)
    speed_day_started_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True)
    )
    # When a player cancelled the server and its game data was deleted. The
    # server and its seats stay so the others find out when they return.
    cancelled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # The seat name of the player who cancelled it.
    cancelled_by: Mapped[str | None] = mapped_column(Text)
    # Stored markers: the last day whose boosts, and whose fights, were
    # completed by chance (`app.fights.complete_boosts`,
    # `app.fights.complete_fights`). Set in the transaction that completes
    # that day, once it's over; completing a day up to the marker returns
    # at once, since an over day's completion doesn't change. Null: nothing
    # completed yet, so the next request runs the full passes. Cleared by
    # `POST /manage/servers/{code}/recalculate` (or by setting them to null
    # by hand), e.g. after a rules fix or a data repair (README, "Stored
    # markers").
    boosts_completed_through: Mapped[int | None] = mapped_column(Integer)
    fights_completed_through: Mapped[int | None] = mapped_column(Integer)
    # Stored marker: every finale and Arena that was over by this day is
    # decided (`app.finale.settle`), so settling returns at once until the
    # next day. Null: not settled yet. Cleared like the markers above.
    settled_through_day: Mapped[int | None] = mapped_column(Integer)

    seats: Mapped[list[ServerSeat]] = relationship(
        back_populates="server",
        order_by="ServerSeat.position",
        cascade="all, delete-orphan",
    )


class ServerSeat(Base):
    """A player name the admin prepopulated; claimed when that player joins."""

    __tablename__ = "server_seat"
    __table_args__ = (
        UniqueConstraint("server_id", "position"),
        UniqueConstraint("server_id", "player_id"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False
    )
    position: Mapped[int] = mapped_column(Integer, nullable=False)
    name: Mapped[str] = mapped_column(Text, nullable=False)
    player_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("player.id"), index=True
    )
    joined_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # When the player finished their setup drawings.
    setup_done_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    # When the player saw that the server was cancelled; it then no longer
    # counts as one of theirs.
    dismissed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    server: Mapped[Server] = relationship(back_populates="seats")
