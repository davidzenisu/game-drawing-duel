import uuid
from concurrent.futures import ThreadPoolExecutor

from fastapi import APIRouter, HTTPException, Response, status
from sqlalchemy import select

from app.auth import CurrentPlayer
from app.deps import DbSession
from app.models import Character, ServerSeat
from app.schemas.character import SketchesRequest
from app.storage import FileNotFound, Files, FileStore, StorageUnavailable

router = APIRouter(prefix="/characters", tags=["characters"])

# Drawings downloaded from storage at the same time for one request.
_PARALLEL_DOWNLOADS = 16


@router.get(
    "/{character_id}/sketch",
    response_class=Response,
    responses={200: {"content": {"application/json": {}}}},
)
def get_sketch(
    character_id: uuid.UUID, player: CurrentPlayer, session: DbSession, files: Files
) -> Response:
    """The strokes of a character, for the players of its server.

    A character never changes (redrawing creates a new one), unless an admin
    removes it, so it's cached for an hour only.
    """
    character = session.scalar(
        select(Character)
        .join(ServerSeat, ServerSeat.server_id == Character.server_id)
        .where(Character.id == character_id, ServerSeat.player_id == player.id)
    )
    if character is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        data = files.download(str(character.id))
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
        headers={"Cache-Control": "private, max-age=3600"},
    )


@router.post(
    "/sketches",
    response_class=Response,
    responses={200: {"content": {"application/json": {}}}},
)
def get_sketches(
    request: SketchesRequest, player: CurrentPlayer, session: DbSession, files: Files
) -> Response:
    """The strokes of many characters at once, by character id: one request
    instead of one per drawing, for the screens that show many.

    Characters you can't see (not of your servers) and drawings missing from
    storage are left out; asking for one of them alone (`GET
    /characters/{character_id}/sketch`) says which it is.
    """
    ids = session.scalars(
        select(Character.id)
        .join(ServerSeat, ServerSeat.server_id == Character.server_id)
        .where(Character.id.in_(set(request.ids)), ServerSeat.player_id == player.id)
        .distinct()
    ).all()
    try:
        drawings = _download_all(files, [str(i) for i in ids])
    except StorageUnavailable as error:
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE, detail="Couldn't load the drawings"
        ) from error
    # The stored drawings are JSON already: put together as they are, not
    # read and written again. Ids are UUIDs, which need no escaping.
    body = b"{" + b",".join(b'"%s":%s' % (n.encode(), d) for n, d in drawings) + b"}"
    return Response(body, media_type="application/json")


def _download_all(files: FileStore, names: list[str]) -> list[tuple[str, bytes]]:
    """The files with `names` that exist, downloaded side by side."""

    def download(name: str) -> tuple[str, bytes] | None:
        try:
            return name, files.download(name)
        except FileNotFound:
            return None

    if not names:
        return []
    with ThreadPoolExecutor(max_workers=min(_PARALLEL_DOWNLOADS, len(names))) as pool:
        return [found for found in pool.map(download, names) if found is not None]
