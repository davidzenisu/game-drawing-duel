"""Housekeeping for the accounts with the admin permission
(`auth.ADMIN_PERMISSION`)."""

import uuid
from datetime import timedelta

from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy import delete, or_, select
from sqlalchemy.orm import aliased, selectinload

from app import days, drawing_export, fights, gifts, speed
from app.auth import Auth0Subject, require_server_admin
from app.database import utc_now
from app.days import calendar_date
from app.deps import DbSession, load_server
from app.models import (
    BoostBalanceWeek,
    BusyStreakDay,
    Character,
    Player,
    Server,
    ServerSeat,
)
from app.schemas import (
    AdminDrawing,
    AdminPlayer,
    AdminServer,
    CleanupResponse,
    DrawingExport,
    GiftSend,
    GiftSent,
    RecalculateResponse,
)
from app.storage import (
    FileNotFound,
    Files,
    StorageUnavailable,
    delete_many_quietly,
)

router = APIRouter(
    # Not /admin: the Azure Functions host keeps every path under /admin for
    # its own API and answers 404 before the app sees the request.
    prefix="/manage",
    tags=["admin"],
    dependencies=[Depends(require_server_admin)],
)

# Test sessions and speed mode sessions are deleted once they're this old.
SHORT_LIVED_FOR = timedelta(days=1)


@router.post("/servers/cleanup", response_model=CleanupResponse)
def clean_up_servers(session: DbSession, files: Files) -> CleanupResponse:
    """Deletes every test session and speed mode session created more than
    a day ago, with its seats, game data and drawings: they're one-offs.

    One `DELETE` for all of them: the database's `ON DELETE CASCADE`s take
    their seats and game data along. Then their drawings, in batches."""
    stale = session.execute(
        select(Server.id, Server.code).where(
            or_(Server.is_test.is_(True), Server.mode == speed.SPEED),
            Server.created_at < utc_now() - SHORT_LIVED_FOR,
        )
    ).all()
    server_ids = [server_id for server_id, _ in stale]
    character_ids = session.scalars(
        select(Character.id).where(Character.server_id.in_(server_ids))
    ).all()
    session.execute(delete(Server).where(Server.id.in_(server_ids)))
    session.commit()
    delete_many_quietly(files, [str(i) for i in character_ids])
    return CleanupResponse(deleted=sorted(code for _, code in stale))


@router.get("/servers", response_model=list[AdminServer])
def list_servers(session: DbSession) -> list[AdminServer]:
    """Every server that wasn't cancelled, newest first, with its players:
    what a gift can go to."""
    servers = session.scalars(
        select(Server)
        .where(Server.cancelled_at.is_(None))
        .order_by(Server.created_at.desc())
        .options(selectinload(Server.seats))
    )
    return [
        AdminServer(
            code=server.code,
            speed=speed.is_speed(server),
            launched=server.launched_at is not None,
            players=[
                AdminPlayer(
                    position=s.position, name=s.name, joined=s.player_id is not None
                )
                for s in sorted(server.seats, key=lambda s: s.position)
            ],
        )
        for server in servers
    ]


@router.post("/gifts", response_model=GiftSent, status_code=status.HTTP_201_CREATED)
def send_gift(body: GiftSend, subject: Auth0Subject, session: DbSession) -> GiftSent:
    """Gives pulls and stars outside the regular rewards, with a message (or
    just a message, with neither): to everyone on every server without
    `server_code`, else to everyone on that server, or only the players at
    `positions`. They see it on the app's notification board and get the
    pulls and stars once they accept it."""
    if body.server_code is None and body.positions is not None:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Pick a server to send to chosen players",
        )
    server = (
        None if body.server_code is None else load_server(session, body.server_code)
    )
    sender = session.scalar(select(Player.id).where(Player.auth0_id == subject))
    try:
        gift, count = gifts.send(
            session,
            sender,
            body.message,
            body.pulls,
            server,
            body.positions,
            stars=body.stars,
        )
    except gifts.GiftError as error:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(error)
        ) from error
    return GiftSent(id=gift.id, recipients=count)


@router.post("/servers/{code}/recalculate", response_model=RecalculateResponse)
def recalculate(
    code: str, session: DbSession, complete: bool = False
) -> RecalculateResponse:
    """Clears the server's stored markers (`Server.boosts_completed_through`,
    `Server.fights_completed_through`, `Server.settled_through_day`), stored
    weekly boost balances (`BoostBalanceWeek`) and busy streaks
    (`BusyStreakDay`), so the next request runs the full completion passes
    again, checks what's left to settle and works the others out afresh,
    e.g. after a rules fix or a data repair. With `complete`, runs them
    right away for the days up to yesterday, like
    `GET /servers/{code}/today` does, and sets the markers again. Either
    way it only adds what's missing: boosts and fights already stored stay
    as they are."""
    server = load_server(session, code)
    server.boosts_completed_through = None
    server.fights_completed_through = None
    server.settled_through_day = None
    session.execute(
        delete(BoostBalanceWeek).where(BoostBalanceWeek.server_id == server.id)
    )
    session.execute(
        delete(BusyStreakDay).where(
            BusyStreakDay.seat_id.in_([s.id for s in server.seats])
        )
    )
    session.commit()
    if complete and server.launched_at is not None:
        day = days.current_day(server)
        fights.complete_boosts(session, server, day - 1)
        fights.complete_fights(session, server, day - 1)
        fights.decide_fights(session, server)
    return RecalculateResponse(
        boosts_completed_through=server.boosts_completed_through,
        fights_completed_through=server.fights_completed_through,
    )


@router.get("/servers/{code}/drawings", response_model=list[AdminDrawing])
def list_drawings(code: str, session: DbSession) -> list[AdminDrawing]:
    """Every drawing of a server: the initial setup drawings first, then each
    day's challengers, in roster order of their artists."""
    server = load_server(session, code)
    artist = aliased(ServerSeat)
    subject = aliased(ServerSeat)
    rows = session.execute(
        select(Character, artist.name, subject.name)
        .join(artist, artist.id == Character.artist_seat_id)
        .join(subject, subject.id == Character.subject_seat_id)
        .where(Character.server_id == server.id)
        .order_by(
            Character.day.is_not(None),
            Character.day,
            artist.position,
            Character.created_at,
        )
    ).all()
    return [
        AdminDrawing(
            id=character.id,
            day=character.day,
            date=None
            if character.day is None
            else calendar_date(server, character.day),
            artist=artist_name,
            subject=subject_name,
            title=character.title,
            rarity=character.rarity,
            prompt=character.prompt,
        )
        for character, artist_name, subject_name in rows
    ]


@router.get("/servers/{code}/drawings/export", response_model=DrawingExport)
def export_drawings(code: str, session: DbSession) -> DrawingExport:
    """Every drawing of a server, in the order of `list_drawings`, with every
    detail the game has on it so far: who drew it and who it shows, who wrote
    its prompt, its theme, boosts, fights, weekly hero and Arena; and the
    server's players and trophies. For downloading them all; the strokes are
    at `GET /manage/characters/{id}/sketch`. Completes what chance gives for
    the days that are over first, like the players' requests do."""
    server = load_server(session, code)
    drawing_export.bring_up_to_date(session, server)
    return drawing_export.export(session, server)


@router.get(
    "/characters/{character_id}/sketch",
    response_class=Response,
    responses={200: {"content": {"application/json": {}}}},
)
def get_any_sketch(
    character_id: uuid.UUID, session: DbSession, files: Files
) -> Response:
    """The strokes of any server's character, like the players' own
    `GET /characters/{id}/sketch`."""
    if session.get(Character, character_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        data = files.download(str(character_id))
    except FileNotFound as error:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND, detail="The drawing is missing"
        ) from error
    except StorageUnavailable as error:
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE, detail="Couldn't load the drawing"
        ) from error
    return Response(
        data,
        media_type="application/json",
        headers={"Cache-Control": "private, max-age=31536000, immutable"},
    )
