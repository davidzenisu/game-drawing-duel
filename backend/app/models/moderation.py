import uuid
from datetime import datetime

from sqlalchemy import (
    DateTime,
    ForeignKey,
    Index,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class Report(Base):
    """A player's report of something another player of their server made or
    wrote, or of the player themselves (`app.moderation`)."""

    __tablename__ = "report"
    # What was reported, for deciding all its reports at once.
    __table_args__ = (Index("ix_report_content_id", "content_id"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False, index=True
    )
    reporter_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # Who made or wrote it.
    author_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # "drawing", "message", "suggestion", "comment" or "player".
    kind: Mapped[str] = mapped_column(String(12), nullable=False)
    # The id of the character, hurry, suggestion, comment or seat. No foreign
    # key: the report stays when it's gone.
    content_id: Mapped[uuid.UUID] = mapped_column(Uuid, nullable=False)
    # What it said when it was reported: a drawing's title, a player's name.
    text: Mapped[str] = mapped_column(Text, nullable=False)
    # Why, in the reporter's words, if they said.
    reason: Mapped[str | None] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
    # "removed" or "kept", once an admin decided.
    decision: Mapped[str | None] = mapped_column(String(10))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class PlayerBlock(Base):
    """A player who doesn't want to read what another one writes, on any
    server they share. The game itself goes on as before."""

    __tablename__ = "player_block"
    __table_args__ = (UniqueConstraint("blocker_id", "blocked_id"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    blocker_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("player.id", ondelete="CASCADE"), nullable=False
    )
    blocked_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("player.id", ondelete="CASCADE"), nullable=False, index=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
