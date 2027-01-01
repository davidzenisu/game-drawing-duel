import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    ForeignKey,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    false,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now
from app.models.player import Player
from app.randomness import new_id


class Suggestion(Base):
    """An idea or a bug report a player posted on their server's feedback
    board. Only its players upvote it; they and server admins see it."""

    __tablename__ = "suggestion"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False, index=True
    )
    author_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # "idea" or "bug".
    kind: Mapped[str] = mapped_column(String(10), nullable=False)
    title: Mapped[str] = mapped_column(String(80), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)
    # "open", "in_progress", "rejected" or "in_review", set by server admins,
    # or "done" once its author confirmed it's fixed.
    status: Mapped[str] = mapped_column(
        String(12), nullable=False, default="open", server_default="open"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    votes: Mapped[list[SuggestionVote]] = relationship(
        back_populates="suggestion", cascade="all, delete-orphan"
    )
    comments: Mapped[list[SuggestionComment]] = relationship(
        back_populates="suggestion",
        cascade="all, delete-orphan",
        order_by="SuggestionComment.created_at",
    )


class SuggestionVote(Base):
    """A seat's upvote of a suggestion: one each, never the author's own."""

    __tablename__ = "suggestion_vote"
    __table_args__ = (UniqueConstraint("suggestion_id", "seat_id"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    suggestion_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("suggestion.id", ondelete="CASCADE"), nullable=False
    )
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    voted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    suggestion: Mapped[Suggestion] = relationship(back_populates="votes")


class SuggestionComment(Base):
    """A player's comment on a suggestion, to add to it: plain text, never
    edited, removed by its author or a server admin. Its author is a seat, or
    a server admin without one."""

    __tablename__ = "suggestion_comment"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    suggestion_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("suggestion.id", ondelete="CASCADE"), nullable=False, index=True
    )
    author_seat_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), index=True
    )
    # The server admin who wrote it, if they have no seat on the server.
    author_player_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("player.id", ondelete="CASCADE"), index=True
    )
    # Whether its author had the admin permission when they wrote it: the
    # permission is only known from their own token.
    by_admin: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    text: Mapped[str] = mapped_column(String(500), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    suggestion: Mapped[Suggestion] = relationship(back_populates="comments")
    author_player: Mapped[Player | None] = relationship()
