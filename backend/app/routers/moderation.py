"""Reporting what others made or wrote, and blocking players (see
`app.moderation`)."""

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import moderation
from app.auth import CurrentPlayer, require_server_admin
from app.deps import Code, DbSession, load_server, your_seat
from app.models import Player, Server
from app.schemas import (
    ModerationResponse,
    ReportDecision,
    ReportedContent,
    ReportSubmit,
)
from app.storage import Files, FileStore, StorageUnavailable

router = APIRouter(prefix="/servers", tags=["moderation"])

# For the accounts with the admin permission: the reports of every server.
manage_router = APIRouter(
    prefix="/manage", tags=["admin"], dependencies=[Depends(require_server_admin)]
)

Position = Annotated[int, Path(ge=0)]


def _http_error(error: moderation.ModerationError) -> HTTPException:
    missing = isinstance(error, moderation.NothingThere)
    return HTTPException(
        status.HTTP_404_NOT_FOUND if missing else status.HTTP_422_UNPROCESSABLE_CONTENT,
        detail=str(error),
    )


def _decide(
    session: Session,
    files: FileStore,
    report_id: uuid.UUID,
    remove: bool,
    server: Server | None = None,
) -> None:
    try:
        moderation.decide(session, files, report_id, remove, server)
        session.commit()
    except moderation.ModerationError as error:
        raise _http_error(error) from error
    except StorageUnavailable as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE, detail="Couldn't remove the drawing"
        ) from error


def _administered(session: Session, code: str, player: Player) -> Server:
    server = load_server(session, code)
    your_seat(server, player.id)
    if server.admin_id != player.id:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, detail="Only the server's admin sees reports"
        )
    return server


@router.get("/{code}/moderation", response_model=ModerationResponse)
def get_moderation(
    code: Code, player: CurrentPlayer, session: DbSession
) -> ModerationResponse:
    """Who you blocked, the messages you got lately, which drawings were
    removed, and for the server's admin how many reports wait."""
    server = load_server(session, code)
    seat = your_seat(server, player.id)
    return moderation.overview(session, server, seat, server.admin_id == player.id)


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


@router.post("/{code}/reports", status_code=status.HTTP_204_NO_CONTENT)
def report(
    code: Code, body: ReportSubmit, player: CurrentPlayer, session: DbSession
) -> None:
    """Reports a drawing, a message to you, a suggestion, a comment or a
    player to the admins. Nobody sees who reported it."""
    server = load_server(session, code)
    seat = your_seat(server, player.id)
    try:
        moderation.report(session, server, seat, body)
    except moderation.ModerationError as error:
        raise _http_error(error) from error
    session.commit()


@router.get("/{code}/reports", response_model=list[ReportedContent])
def get_reports(
    code: Code, player: CurrentPlayer, session: DbSession
) -> list[ReportedContent]:
    """What waits for the decision of the server's admin, newest first. What
    the admin made themselves is left out: only the game's admins see it."""
    return moderation.for_server(session, _administered(session, code, player))


@router.put(
    "/{code}/reports/{report_id}/decision", status_code=status.HTTP_204_NO_CONTENT
)
def decide_report(
    code: Code,
    report_id: uuid.UUID,
    body: ReportDecision,
    player: CurrentPlayer,
    session: DbSession,
    files: Files,
) -> None:
    """Removes what was reported, or keeps it, for the server's admin. A
    removed drawing can't be brought back."""
    server = _administered(session, code, player)
    _decide(session, files, report_id, body.remove, server)


@manage_router.get("/reports", response_model=list[ReportedContent])
def get_all_reports(session: DbSession) -> list[ReportedContent]:
    """The latest reports of every server, newest first, with what was
    decided."""
    return moderation.everywhere(session)


@manage_router.put(
    "/reports/{report_id}/decision", status_code=status.HTTP_204_NO_CONTENT
)
def decide_any_report(
    report_id: uuid.UUID, body: ReportDecision, session: DbSession, files: Files
) -> None:
    """Removes what was reported on any server, or keeps it: also if the
    server's admin kept it."""
    _decide(session, files, report_id, body.remove)
