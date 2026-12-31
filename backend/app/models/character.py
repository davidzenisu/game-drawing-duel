import uuid
from datetime import datetime

from sqlalchemy import (
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now
from app.models.server import ServerSeat
from app.models.setup import SetupAssignment
from app.randomness import new_id


class Character(Base):
    """A drawn character of a server's pool.

    The drawing itself is a file in storage named after the character's id.
    """

    __tablename__ = "character"
    # One challenger per artist and day.
    __table_args__ = (
        UniqueConstraint(
            "artist_seat_id", "day", name="character_artist_seat_id_day_key"
        ),
        # A server's characters, or its challengers of some days.
        Index("ix_character_server_id_day", "server_id", "day"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False
    )
    artist_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    subject_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The setup drawing this character was drawn for; redrawing replaces it.
    assignment_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("setup_assignment.id", ondelete="CASCADE"), unique=True
    )
    title: Mapped[str] = mapped_column(Text, nullable=False)
    # An `app.rules.Rarity`; for a challenger its week didn't crown,
    # "challenger" (`app.rules.CHALLENGER`), then the role its campaign world
    # gave it (`app.campaign.Role`) once it's generated: `app.rules.card_rarity`
    # for the API.
    rarity: Mapped[str] = mapped_column(String(20), nullable=False)
    # An `app.rules.SetupPrompt` for setup drawings, "challenger" otherwise.
    prompt: Mapped[str] = mapped_column(Text, nullable=False)
    # The day a challenger was drawn and its prompt's `app.rules.Theme`.
    day: Mapped[int | None] = mapped_column(Integer)
    theme: Mapped[str | None] = mapped_column(String(20))
    # The prompt a challenger was drawn from, written or premade.
    prompt_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("challenger_prompt.id", ondelete="SET NULL"), index=True
    )
    # When an admin removed the drawing: a placeholder is in its place
    # (`app.moderation`).
    removed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    artist: Mapped[ServerSeat] = relationship(foreign_keys=[artist_seat_id])
    subject: Mapped[ServerSeat] = relationship(foreign_keys=[subject_seat_id])
    assignment: Mapped[SetupAssignment | None] = relationship()
