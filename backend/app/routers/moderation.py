"""Blocking players (see `app.moderation`)."""

from typing import Annotated

from fastapi import APIRouter, HTTPException, Path, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import moderation
from app.auth import CurrentPlayer
from app.deps import Code, DbSession, load_server, your_seat
from app.models import Player
from app.schemas import ModerationResponse

router = APIRouter(prefix="/servers", tags=["moderation"])

Position = Annotated[int, Path(ge=0)]


def _http_error(error: moderation.ModerationError) -> HTTPException:
    missing = isinstance(error, moderation.NothingThere)
    return HTTPException(
        status.HTTP_404_NOT_FOUND if missing else status.HTTP_422_UNPROCESSABLE_CONTENT,
        detail=str(error),
    )


@router.get("/{code}/moderation", response_model=ModerationResponse)
def get_moderation(
    code: Code, player: CurrentPlayer, session: DbSession
) -> ModerationResponse:
    """Who you blocked."""
    server = load_server(session, code)
    seat = your_seat(server, player.id)
    return moderation.overview(session, server, seat)


def _set_blocked(
    session: Session, code: str, player: Player, position: int, blocked: bool
) -> None:
    server = load_server(session, code)
    seat = your_seat(server, player.id)
    try:
        moderation.set_blocked(session, server, seat, position, blocked)
        session.commit()
    except moderation.ModerationError as error:
        raise _http_error(error) from error
    except IntegrityError:
        session.rollback()  # Blocked at the same time on another device.


@router.put("/{code}/players/{position}/block", status_code=status.HTTP_204_NO_CONTENT)
def block(
    code: Code, position: Position, player: CurrentPlayer, session: DbSession
) -> None:
    """Hides the messages, suggestions and comments of a player from you, on
    every server you share. They aren't told, and the game goes on."""
    _set_blocked(session, code, player, position, True)


@router.delete(
    "/{code}/players/{position}/block", status_code=status.HTTP_204_NO_CONTENT
)
def unblock(
    code: Code, position: Position, player: CurrentPlayer, session: DbSession
) -> None:
    """Shows what a player writes again."""
    _set_blocked(session, code, player, position, False)
