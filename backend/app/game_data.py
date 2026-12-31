"""Everything played on a server, for deleting it all at once."""

import uuid

from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.database import utc_now
from app.models import (
    ArenaResult,
    Boost,
    BoostBalanceWeek,
    BusyStreakDay,
    ChallengerPrompt,
    Character,
    DayEnd,
    Fight,
    Fighter,
    Gift,
    GiftDelivery,
    HintAssignment,
    Hurry,
    Pull,
    PullGrant,
    Report,
    Server,
    SetupAssignment,
    Upgrade,
)


def delete_game_data(session: Session, server: Server) -> list[uuid.UUID]:
    """Deletes everything played on `server` but the server and its seats;
    returns the ids of the deleted characters, whose drawings to delete."""
    seat_ids = [s.id for s in server.seats]
    character_ids = list(
        session.scalars(select(Character.id).where(Character.server_id == server.id))
    )
    fight_ids = select(Fight.id).where(Fight.owner_seat_id.in_(seat_ids))
    for statement in (
        delete(Report).where(Report.server_id == server.id),
        delete(Boost).where(Boost.booster_seat_id.in_(seat_ids)),
        delete(Fighter).where(Fighter.fight_id.in_(fight_ids)),
        delete(Fight).where(Fight.owner_seat_id.in_(seat_ids)),
        delete(Upgrade).where(Upgrade.seat_id.in_(seat_ids)),
        delete(Pull).where(Pull.seat_id.in_(seat_ids)),
        delete(PullGrant).where(PullGrant.seat_id.in_(seat_ids)),
        delete(GiftDelivery).where(GiftDelivery.seat_id.in_(seat_ids)),
        delete(Gift).where(Gift.server_id == server.id),
        delete(Hurry).where(Hurry.sender_seat_id.in_(seat_ids)),
        delete(DayEnd).where(DayEnd.seat_id.in_(seat_ids)),
        delete(HintAssignment).where(HintAssignment.server_id == server.id),
        delete(ChallengerPrompt).where(ChallengerPrompt.author_seat_id.in_(seat_ids)),
        delete(Character).where(Character.server_id == server.id),
        delete(SetupAssignment).where(SetupAssignment.artist_seat_id.in_(seat_ids)),
        delete(ArenaResult).where(ArenaResult.server_id == server.id),
        delete(BoostBalanceWeek).where(BoostBalanceWeek.server_id == server.id),
        delete(BusyStreakDay).where(BusyStreakDay.seat_id.in_(seat_ids)),
    ):
        session.execute(statement)
    # The stored markers of what was completed go with it.
    server.boosts_completed_through = None
    server.fights_completed_through = None
    server.settled_through_day = None
    return character_ids


def cancel(session: Session, server: Server, by: str) -> list[uuid.UUID]:
    """Cancels `server` for everyone and deletes everything played on it; the
    server and its seats stay, so the others find out `by` whom. Returns the
    ids of the deleted characters, whose drawings to delete."""
    character_ids = delete_game_data(session, server)
    server.cancelled_at = utc_now()
    server.cancelled_by = by
    return character_ids
