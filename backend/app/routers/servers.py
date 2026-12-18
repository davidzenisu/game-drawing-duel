import uuid
from typing import Annotated

from fastapi import APIRouter, HTTPException, Path, status
from sqlalchemy import func, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app import randomness, speed
from app.auth import ADMIN_PERMISSION, CurrentPlayer, TokenClaims
from app.database import utc_now
from app.day_flow import waiting_on
from app.deps import Code, DbSession, load_server, require_not_launched, your_seat
from app.game_data import delete_game_data
from app.models import Server, ServerSeat
from app.responses import server_response
from app.rules import MAX_SERVERS, SERVER_CODE_LENGTH
from app.schemas import ServerCreate, ServerResponse
from app.setup import assign_setup
from app.storage import Files, delete_many_quietly

router = APIRouter(prefix="/servers", tags=["servers"])

# Retries when a random code is already taken.
_CODE_ATTEMPTS = 10


def _new_code() -> str:
    return "".join(
        str(randomness.rng().randrange(10)) for _ in range(SERVER_CODE_LENGTH)
    )


def _counts(mode: str, is_test: bool) -> bool:
    """Whether a server counts towards `MAX_SERVERS`: speed mode sessions
    and test sessions don't."""
    return mode != speed.SPEED and not is_test


def _require_room(session: Session, player_id: uuid.UUID) -> None:
    """Refuses another regular server once you're on `MAX_SERVERS` of them
    that weren't cancelled."""
    count = session.scalar(
        select(func.count())
        .select_from(Server)
        .join(ServerSeat)
        .where(
            ServerSeat.player_id == player_id,
            Server.cancelled_at.is_(None),
            Server.mode != speed.SPEED,
            Server.is_test.is_(False),
        )
    )
    if count >= MAX_SERVERS:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail=f"You're on {MAX_SERVERS} servers already, the most at once. "
            "Speed sessions don't count.",
        )


@router.post("", response_model=ServerResponse, status_code=status.HTTP_201_CREATED)
def create_server(
    body: ServerCreate, player: CurrentPlayer, claims: TokenClaims, session: DbSession
) -> ServerResponse:
    """Creates a server with the full list of players; you are its admin and
    take the first seat, under your account's first name unless you pick
    another one for this server. Test sessions are for accounts with the
    admin permission only."""
    if body.is_test and ADMIN_PERMISSION not in claims["permissions"]:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, detail=f"Missing permission {ADMIN_PERMISSION}"
        )
    if body.is_test and body.mode != "regular":
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="A test session can't be in speed mode",
        )
    if _counts(body.mode, body.is_test):
        _require_room(session, player.id)
    names = [body.your_name or player.first_name, *body.other_names]
    if len({name.casefold() for name in names}) != len(names):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Every player needs a different name",
        )
    for _ in range(_CODE_ATTEMPTS):
        server = Server(
            code=_new_code(), admin_id=player.id, mode=body.mode, is_test=body.is_test
        )
        server.seats = [
            ServerSeat(position=position, name=name)
            for position, name in enumerate(names)
        ]
        server.seats[0].player_id = player.id
        server.seats[0].joined_at = func.now()
        session.add(server)
        try:
            session.commit()
        except IntegrityError:
            session.rollback()
            continue
        return server_response(load_server(session, server.code), player)
    raise HTTPException(
        status.HTTP_503_SERVICE_UNAVAILABLE, detail="Could not generate a server code"
    )


@router.get("/mine", response_model=list[ServerResponse])
def my_servers(player: CurrentPlayer, session: DbSession) -> list[ServerResponse]:
    """The servers you joined, newest first, each with whether it waits on
    you. A cancelled one stays until you dismiss it."""
    servers = session.scalars(
        select(Server)
        .join(ServerSeat)
        .where(ServerSeat.player_id == player.id, ServerSeat.dismissed_at.is_(None))
        .options(selectinload(Server.seats))
        .order_by(Server.created_at.desc())
    ).all()
    return [
        server_response(
            server,
            player,
            waiting_on_you=waiting_on(session, server, your_seat(server, player.id)),
        )
        for server in servers
    ]


@router.get("/{code}", response_model=ServerResponse)
def get_server(code: Code, player: CurrentPlayer, session: DbSession) -> ServerResponse:
    """The roster and who joined. Knowing the code is the invitation."""
    return server_response(load_server(session, code, cancelled_ok=True), player)


@router.post("/{code}/seats/{position}/claim", response_model=ServerResponse)
def claim_seat(
    code: Code,
    position: Annotated[int, Path(ge=0)],
    player: CurrentPlayer,
    session: DbSession,
) -> ServerResponse:
    """Joins the server as the player the admin listed at `position`."""
    server = load_server(session, code)
    require_not_launched(server)
    seat = next((s for s in server.seats if s.position == position), None)
    if seat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such seat")
    current = next((s for s in server.seats if s.player_id == player.id), None)
    if current is not None:
        if current.position == position:
            return server_response(server, player)
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You already joined this server"
        )
    if _counts(server.mode, server.is_test):
        _require_room(session, player.id)
    # Only claims a free seat, even if someone else claims it at the same time.
    claimed = session.execute(
        update(ServerSeat)
        .where(ServerSeat.id == seat.id, ServerSeat.player_id.is_(None))
        .values(player_id=player.id, joined_at=func.now())
    ).rowcount
    if not claimed:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail="This seat is taken")
    if server.is_test and server.setup_started_at is not None:
        # Joining a test session late: draw along with everyone who joined.
        session.refresh(seat)
        session.add_all(assign_setup(server, [seat]))
    try:
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You already joined this server"
        ) from error
    session.expire_all()
    return server_response(load_server(session, code), player)


@router.delete("/{code}", status_code=status.HTTP_204_NO_CONTENT)
def cancel_server(
    code: Code, player: CurrentPlayer, session: DbSession, files: Files
) -> None:
    """Cancels the server for everyone and deletes all its drawings and game
    data, at any point of the game.

    Any player who joined can, e.g. the admin when setting it up went wrong
    or a player dropping out. The server and its seats stay, marked
    cancelled, so the others find out when they return (see `dismiss`).
    """
    server = load_server(session, code)
    seat = your_seat(server, player.id)
    # Locked, so a second cancel at the same time waits and then finds out.
    session.scalar(select(Server.id).where(Server.id == server.id).with_for_update())
    session.refresh(server)
    if server.cancelled_at is not None:
        raise HTTPException(status.HTTP_410_GONE, detail="The server was cancelled")
    character_ids = delete_game_data(session, server)
    now = utc_now()
    server.cancelled_at = now
    server.cancelled_by = seat.name
    seat.dismissed_at = now
    session.commit()
    delete_many_quietly(files, [str(i) for i in character_ids])


@router.post("/{code}/dismiss", status_code=status.HTTP_204_NO_CONTENT)
def dismiss_cancelled_server(
    code: Code, player: CurrentPlayer, session: DbSession
) -> None:
    """You saw that the server was cancelled: it's no longer one of yours."""
    server = load_server(session, code, cancelled_ok=True)
    seat = your_seat(server, player.id)
    if server.cancelled_at is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="The server wasn't cancelled"
        )
    if seat.dismissed_at is None:
        seat.dismissed_at = utc_now()
        session.commit()
