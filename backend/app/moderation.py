"""Blocking players.

It hides the messages, suggestions and comments of a player from the one who
blocks, on every server they share. The game goes on as before."""

import uuid

from sqlalchemy import delete, or_, select
from sqlalchemy.orm import Session

from app.models import Player, PlayerBlock, Server, ServerSeat
from app.schemas import ModerationResponse


class ModerationError(Exception):
    """You can't block them."""


class NothingThere(ModerationError):
    """There's no such player on the server."""


def blocked_seats(session: Session, server: Server, player_id: uuid.UUID) -> set:
    """The ids of the seats of `server` whose players `player_id` blocked."""
    blocked = set(
        session.scalars(
            select(PlayerBlock.blocked_id).where(PlayerBlock.blocker_id == player_id)
        )
    )
    return {s.id for s in server.seats if s.player_id in blocked}


def _other_seat(server: Server, seat: ServerSeat, position: int) -> ServerSeat:
    other = next((s for s in server.seats if s.position == position), None)
    if other is None:
        raise NothingThere("No such player")
    if other.id == seat.id:
        raise ModerationError("That's you")
    return other


def set_blocked(
    session: Session, server: Server, seat: ServerSeat, position: int, blocked: bool
) -> None:
    """Blocks the player at `position` for `seat`'s player, or unblocks them.
    Doesn't commit."""
    other = _other_seat(server, seat, position)
    if other.player_id is None:
        raise ModerationError("They haven't joined yet")
    pair = (
        PlayerBlock.blocker_id == seat.player_id,
        PlayerBlock.blocked_id == other.player_id,
    )
    if not blocked:
        session.execute(delete(PlayerBlock).where(*pair))
    elif session.scalar(select(PlayerBlock.id).where(*pair)) is None:
        session.add(PlayerBlock(blocker_id=seat.player_id, blocked_id=other.player_id))


def overview(session: Session, server: Server, seat: ServerSeat) -> ModerationResponse:
    """What the app needs for blocking on `server`."""
    blocked = blocked_seats(session, server, seat.player_id)
    return ModerationResponse(
        blocked_positions=sorted(s.position for s in server.seats if s.id in blocked)
    )


def forget_player(session: Session, player: Player) -> None:
    """Deletes the blocks by and of `player`, whose account is deleted."""
    session.execute(
        delete(PlayerBlock).where(
            or_(
                PlayerBlock.blocker_id == player.id, PlayerBlock.blocked_id == player.id
            )
        )
    )
