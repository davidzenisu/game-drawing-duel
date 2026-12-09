import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
    Uuid,
    false,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database import Base, utc_now
from app.models.character import Character
from app.randomness import new_id


class Fight(Base):
    """Step 4 of the daily loop: up to four fighters a seat sent against a
    challenger drawn two days before, which the others boosted the day
    before. Decided right away: the stars decide. Or, with no fighters, a
    fight the owner gave up (`surrendered`): the challenger wins it.

    After winning it, the owner may risk the win on One more fight against
    another of the day's challengers, and again after each win
    (`app.fights.one_more_challenger`): `one_more` counts them, 0 being the
    day's own fight. The rewards of a chain's wins are `held` until it ends;
    a lost One more turns them into losses (`forfeited`)."""

    __tablename__ = "fight"
    __table_args__ = (UniqueConstraint("owner_seat_id", "day", "one_more"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    owner_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    # The day the fighters were picked.
    day: Mapped[int] = mapped_column(Integer, nullable=False, index=True)
    challenger_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The owner picked nobody, so the fighters were picked by chance.
    by_chance: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    # The owner gave up instead of picking fighters (`app.fights.surrender`):
    # no fighters, and the challenger wins.
    surrendered: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    # 0 for the day's own fight, n for the owner's n-th One more of the day.
    one_more: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    # A win whose rewards wait for its One more chain to end: paid when the
    # owner stops (`app.fights.pay_held`), none if a One more is lost.
    held: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    # On the chain's latest win: the owner accepted One more after it, so
    # they must fight it. If they leave instead, chance sends a random team
    # and the chain's held rewards are lost (`app.fights.abandon_one_more`).
    one_more_accepted: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    # A win the stars decided, lost because a later One more of its chain
    # was: `fighters_win` is false, it counts as a loss everywhere.
    forfeited: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    # The result, stored when the fight is decided under the rules of that
    # time: `boosts` holds the challenger's boost stars. Null for fights
    # picked before results were stored, until `app.fights.decide_fights`.
    boosts: Mapped[int | None] = mapped_column(Integer)
    fighter_stars: Mapped[int | None] = mapped_column(Integer)
    challenger_stars: Mapped[int | None] = mapped_column(Integer)
    fighters_win: Mapped[bool | None] = mapped_column(Boolean)
    # The challenger's extra stars from its player's win rates against the
    # fighters' players (`app.win_rates`); each fighter has its own.
    challenger_extra_stars: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )

    challenger: Mapped[Character] = relationship()
    fighters: Mapped[list[Fighter]] = relationship(
        order_by="Fighter.position", cascade="all, delete-orphan"
    )


class Fighter(Base):
    """A character sent into a fight, with the upgrades it had then."""

    __tablename__ = "fighter"
    __table_args__ = (
        UniqueConstraint("fight_id", "position"),
        UniqueConstraint("fight_id", "character_id"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    fight_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("fight.id", ondelete="CASCADE"), nullable=False
    )
    position: Mapped[int] = mapped_column(Integer, nullable=False)
    character_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # Comma-separated `app.rules.UpgradeEffect`s, in path order.
    upgrades: Mapped[str] = mapped_column(String(100), nullable=False, default="")
    # An `app.rules.Element`.
    element: Mapped[str | None] = mapped_column(String(20))
    # Its extra stars from its player's win rate against the challenger's
    # player (`app.win_rates`).
    extra_stars: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default="0"
    )

    character: Mapped[Character] = relationship()


class Boost(Base):
    """Step 3: boost stars a seat gave one of the day before's challengers.
    Every day, a seat spreads `rules.BOOST_STARS` across the challengers
    `app.fights.boost_targets` gives them; once the day is over, chance
    spreads the ones they left (`by_chance`)."""

    __tablename__ = "boost"
    __table_args__ = (
        UniqueConstraint("booster_seat_id", "day", "challenger_id", "by_chance"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    booster_seat_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server_seat.id", ondelete="CASCADE"), nullable=False
    )
    challenger_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("character.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # The day of the boost, the day before the challenger's fights.
    day: Mapped[int] = mapped_column(Integer, nullable=False)
    stars: Mapped[int] = mapped_column(
        Integer, nullable=False, default=1, server_default="1"
    )
    by_chance: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=false()
    )
    boosted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )


class BoostBalanceWeek(Base):
    """A stored value: a week's boost balance (`app.boost_balance`), the
    stars its challengers are boosted with and why. It only depends on the
    fights of the weeks before, so it's stored the first time it's asked
    for once those are all completed and decided (up to the week before's
    Saturday, `Server.fights_completed_through`), and read from here on.
    Cleared with the server's markers by
    `POST /manage/servers/{code}/recalculate` (or by deleting the rows by
    hand), and computed afresh the next time (README, "Stored markers")."""

    __tablename__ = "boost_balance_week"
    __table_args__ = (UniqueConstraint("server_id", "week"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=new_id)
    server_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("server.id", ondelete="CASCADE"), nullable=False
    )
    # The week's first day (a Monday).
    week: Mapped[int] = mapped_column(Integer, nullable=False)
    # As in `app.boost_balance.Balance`.
    from_day: Mapped[int] = mapped_column(Integer, nullable=False)
    to_day: Mapped[int] = mapped_column(Integer, nullable=False)
    fights: Mapped[int] = mapped_column(Integer, nullable=False)
    hero_wins: Mapped[int] = mapped_column(Integer, nullable=False)
    previous_stars: Mapped[int] = mapped_column(Integer, nullable=False)
    step: Mapped[int] = mapped_column(Integer, nullable=False)
    stored_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=utc_now,
        server_default=func.now(),
    )
