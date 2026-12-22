import uuid
from datetime import datetime

from sqlalchemy import (
    JSON,
    Boolean,
    DateTime,
    ForeignKey,
    Integer,
    Text,
    UniqueConstraint,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base, utc_now
from app.randomness import new_id


class CampaignWorld(Base):
    """A week's campaign world (`app.campaign`), generated once the Arena of
    its challengers is decided and frozen with everything it needs in
    `data`: its stages (`app.campaign.stage_data`), its challengers' stars,
    themes, players and Arena ratings at the time (`foes`, by character id),
    and the win rates that Arena gave (`win_rates`, by seat id). `data` never
    changes once saved: read it through `app.campaign_worlds.worlds`, which
    keeps it in memory."""

    __tablename__ = "campaign_world"
    __table_args__ = (UniqueConstraint("server_id", "week"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False
    )
    # The last day of its challengers' week (their finale's day).
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    name: Mapped[str] = mapped_column(Text, nullable=False)
    data: Mapped[dict] = mapped_column(JSON, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class CampaignProgress(Base):
    """A player's progress in a stage of a campaign world: whether they
    cleared it, the medals they earned (`app.campaign.Medal` values), and
    the fights of their current attempt, in order (each its heroes'
    character ids and whether it was won; empty before an attempt), and the
    supporting hero picked for that attempt: another player's shared hero
    (`CampaignSharedHero`), locked in as it was when picked (`support`: its
    character id `hero`, its owner's seat id `owner`, and the owner's
    `upgrades` and `element` for it), or None."""

    __tablename__ = "campaign_progress"
    __table_args__ = (UniqueConstraint("world_id", "seat_id", "stage"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    world_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("campaign_world.id", ondelete="CASCADE"), nullable=False
    )
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The stage's number in its world, from 1.
    stage: Mapped[int] = mapped_column(Integer, nullable=False)
    cleared: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default="false"
    )
    medals: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    attempt: Mapped[list] = mapped_column(JSON, nullable=False, default=list)
    support: Mapped[dict | None] = mapped_column(JSON)


class CampaignSharedHero(Base):
    """The hero a player shares for the campaign: one of theirs, which the
    other players of the server can borrow as a supporting hero for a
    stage. A seat without one shares none."""

    __tablename__ = "campaign_shared_hero"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False, unique=True
    )
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
