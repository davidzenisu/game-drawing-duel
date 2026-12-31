"""Deleting a player's account.

A running game goes on for the others, so what they play with stays: the
player's seat with its drawings, cards and fights, as "Deleted player". The
game works out past days from the seats that were taken, so the seat stays
taken, by a player record with nothing personal left in it. What the player
wrote to others, and everything on servers nobody else plays on, is deleted.
"""

import uuid

from sqlalchemy import delete, exists, or_, select, update
from sqlalchemy.orm import Session, selectinload

from app import moderation
from app.game_data import cancel, delete_game_data
from app.models import (
    Gift,
    GiftDelivery,
    Hurry,
    Player,
    Server,
    ServerSeat,
    Suggestion,
    SuggestionComment,
    SuggestionVote,
    Trade,
    TradeStatus,
    TutorialSeen,
)

DELETED_NAME = "Deleted player"
# In place of the Auth0 user ID, which has the connection's name there.
_DELETED_PREFIX = "deleted|"


def delete_account(session: Session, player: Player) -> list[uuid.UUID]:
    """Deletes `player`'s account; returns the ids of the deleted characters,
    whose drawings to delete. The caller commits."""
    servers = session.scalars(
        select(Server)
        .where(
            or_(
                Server.admin_id == player.id,
                Server.id.in_(
                    select(ServerSeat.server_id).where(
                        ServerSeat.player_id == player.id
                    )
                ),
            )
        )
        .options(selectinload(Server.seats))
        # Always in the same order, so two deletions at once can't block
        # each other.
        .order_by(Server.id)
        .with_for_update()
    ).all()
    character_ids: list[uuid.UUID] = []
    for server in servers:
        others = _others(session, server, player)
        if not others:
            character_ids += delete_game_data(session, server)
            session.flush()
            session.execute(delete(Server).where(Server.id == server.id))
            continue
        seat = next((s for s in server.seats if s.player_id == player.id), None)
        if server.launched_at is None and server.cancelled_at is None:
            # It can't start without everyone's drawings.
            character_ids += cancel(session, server, by=DELETED_NAME)
        if server.admin_id == player.id and server.cancelled_at is None:
            server.admin_id = others[0].player_id
        if seat is not None:
            _empty_seat(session, server, seat)
    session.flush()
    session.execute(delete(TutorialSeen).where(TutorialSeen.player_id == player.id))
    session.execute(
        update(Gift).where(Gift.sender_id == player.id).values(sender_id=None)
    )
    moderation.forget_player(session, player)
    # Kept only as long as a seat needs it: on servers others play on.
    player.auth0_id = f"{_DELETED_PREFIX}{player.id}"
    player.first_name = DELETED_NAME
    session.flush()
    session.execute(
        delete(Player).where(
            Player.auth0_id.like(f"{_DELETED_PREFIX}%"),
            ~exists().where(ServerSeat.player_id == Player.id),
            ~exists().where(Server.admin_id == Player.id),
        )
    )
    return character_ids


def _others(session: Session, server: Server, player: Player) -> list[ServerSeat]:
    """The seats of the other players with an account, in roster order."""
    return list(
        session.scalars(
            select(ServerSeat)
            .join(Player, Player.id == ServerSeat.player_id)
            .where(
                ServerSeat.server_id == server.id,
                Player.id != player.id,
                Player.auth0_id.not_like(f"{_DELETED_PREFIX}%"),
            )
            .order_by(ServerSeat.position)
        )
    )


def _free_name(server: Server) -> str:
    """ "Deleted player", numbered from the second one on the server on."""
    taken = {s.name for s in server.seats}
    name, number = DELETED_NAME, 2
    while name in taken:
        name = f"{DELETED_NAME} {number}"
        number += 1
    return name


def _empty_seat(session: Session, server: Server, seat: ServerSeat) -> None:
    """Takes the player's name off `seat`, and what they wrote to others."""
    old, new = seat.name, _free_name(server)
    for statement in (
        delete(SuggestionVote).where(SuggestionVote.seat_id == seat.id),
        delete(SuggestionComment).where(SuggestionComment.author_seat_id == seat.id),
        delete(Suggestion).where(Suggestion.author_seat_id == seat.id),
        delete(GiftDelivery).where(GiftDelivery.seat_id == seat.id),
        update(Hurry).where(Hurry.sender_seat_id == seat.id).values(message=None),
        update(Trade)
        .where(Trade.sender_id == seat.id, Trade.status == TradeStatus.OPEN.value)
        .values(status=TradeStatus.WITHDRAWN.value),
    ):
        session.execute(statement)
    # The thanks for a supporting hero (`app.campaign_support.thank`).
    for gift in session.scalars(
        select(Gift).where(
            Gift.server_id == server.id,
            Gift.sender_id.is_(None),
            Gift.message.contains(" cleared world ", autoescape=True),
        )
    ):
        if gift.message.startswith(f"{old} cleared world "):
            gift.message = new + gift.message.removeprefix(old)
        if gift.message.endswith(f" with your {old}!"):
            gift.message = f"{gift.message.removesuffix(f'{old}!')}{new}!"
    if server.cancelled_by == old:
        server.cancelled_by = new
    seat.name = new
