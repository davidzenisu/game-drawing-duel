"""The characters of a running game: the pool, pulls and your collection."""

import uuid
from collections.abc import Sequence

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app import days, finale, progress, pulls, stars, upgrades
from app.auth import CurrentPlayer
from app.deps import (
    Code,
    DbSession,
    load_server,
    require_launched,
    running_game,
    your_seat,
)
from app.gacha import Banner
from app.models import Character, Server, ServerSeat
from app.responses import character_response, gacha_response
from app.schemas import (
    BuyPullsRequest,
    CharacterResponse,
    EffectsRequest,
    ElementRequest,
    GachaResponse,
    OwnedCharacterResponse,
    ProgressResponse,
    PullOutcomeResponse,
    PullRequest,
    PullsResponse,
    RarityProgressResponse,
    StandardRateUpRequest,
    UpgradeRequest,
)

router = APIRouter(prefix="/servers", tags=["pool"])


def _characters(
    session: DbSession, server: Server, *conditions
) -> list[CharacterResponse]:
    """With who wrote the challengers' prompts."""
    characters = session.scalars(
        select(Character)
        .where(*conditions)
        .options(selectinload(Character.artist), selectinload(Character.subject))
        .order_by(Character.created_at)
    ).all()
    authors = _prompt_authors(session, server, characters)
    return [character_response(c, authors.get(c.id)) for c in characters]


def _prompt_authors(
    session: Session, server: Server, characters: Sequence[Character]
) -> dict[uuid.UUID, tuple[int | None, bool]]:
    """Who wrote the prompts of the challengers among `characters`."""
    return days.prompt_authors(
        session, server, [c for c in characters if c.day is not None]
    )


@router.get("/{code}/pool", response_model=list[CharacterResponse])
def get_pool(
    code: Code, player: CurrentPlayer, session: DbSession
) -> list[CharacterResponse]:
    """The characters the gacha pulls from: everyone's setup drawings and
    the weekly heroes. Other challengers are listed separately, see
    `get_challengers`."""
    server = load_server(session, code)
    your_seat(server, player.id)
    require_launched(server)
    finale.settle(session, server)
    return _characters(
        session, server, Character.server_id == server.id, pulls.in_pool()
    )


@router.get("/{code}/gacha", response_model=GachaResponse)
def get_gacha(code: Code, player: CurrentPlayer, session: DbSession) -> GachaResponse:
    """Your pulls left, pity progress and this week's rate-up characters."""
    _, seat = running_game(session, code, player.id)
    return gacha_response(session, seat)


@router.put("/{code}/gacha/standard-rate-up", response_model=GachaResponse)
def choose_standard_rate_up(
    code: Code, body: StandardRateUpRequest, player: CurrentPlayer, session: DbSession
) -> GachaResponse:
    """Rates up one of the setup legends (the starter heroes) you don't own
    yet on your standard banner until Monday at midnight UTC: when a standard pull lands
    on a legend, it's that one `gacha.RATE_UP` percent of the time. Once a
    week, never in speed mode."""
    _, seat = running_game(session, code, player.id)
    character = session.get(Character, body.character_id)
    if character is None or character.server_id != seat.server_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        pulls.choose_standard_rate_up(session, seat, character)
    except pulls.CantChooseRateUp as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return gacha_response(session, seat)


@router.post("/{code}/stars/pull", response_model=GachaResponse)
def buy_pulls(
    code: Code,
    player: CurrentPlayer,
    session: DbSession,
    body: BuyPullsRequest | None = None,
) -> GachaResponse:
    """Spends `rules.STARS_PER_PULL` of your stars on each of `count` pulls
    (one without a body), pulls left or not. Pulling with `top_up` does the
    same for the pulls you're short of. Returns your pulls and stars."""
    _, seat = running_game(session, code, player.id)
    pulls.lock(session, seat.id)
    try:
        stars.buy_pulls(session, seat.id, body.count if body else 1)
    except stars.CantBuyPull as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return gacha_response(session, seat)


@router.post("/{code}/pulls", response_model=PullsResponse)
def pull(
    code: Code, body: PullRequest, player: CurrentPlayer, session: DbSession
) -> PullsResponse:
    """Spends pulls on random characters of a banner, see `app/gacha.py`."""
    _, seat = running_game(session, code, player.id)
    # A week's hero joins the pool once its finale is over.
    finale.settle(session, seat.server)
    try:
        outcomes = pulls.pull(
            session, seat, body.count, body.banner, top_up=body.top_up
        )
    except stars.CantBuyPull as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    except pulls.NotEnoughPulls as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Not enough pulls"
        ) from error
    except pulls.BannerClosed as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail="The Arena banner opens once an Arena crowns winners"
            if body.banner is Banner.ARENA
            else "The weekly banner opens with the first finale",
        ) from error
    session.commit()
    return PullsResponse(
        outcomes=[
            PullOutcomeResponse(
                character=character_response(o.character),
                is_new=o.is_new,
                copies=o.copies,
            )
            for o in outcomes
        ],
        gacha=gacha_response(session, seat),
    )


@router.get("/{code}/collection", response_model=list[OwnedCharacterResponse])
def get_collection(
    code: Code, player: CurrentPlayer, session: DbSession
) -> list[OwnedCharacterResponse]:
    """Your characters: the ones you drew during the setup and the ones you
    pulled, with how many copies you own."""
    _, seat = running_game(session, code, player.id)
    return _collection(session, seat)


@router.get("/{code}/seats/{position}/progress", response_model=ProgressResponse)
def get_progress(
    code: Code, position: int, player: CurrentPlayer, session: DbSession
) -> ProgressResponse:
    """How far the collection of the player at `position` has come, per
    rarity: yours or any other player's on the server. Only totals, not
    which characters they own, see `app.progress`."""
    server, _ = running_game(session, code, player.id)
    seat = next((s for s in server.seats if s.position == position), None)
    if seat is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such player")
    # A week's hero joins the pool once its finale is over.
    finale.settle(session, server)
    by_rarity = progress.by_rarity(session, seat)
    return ProgressResponse(
        player_position=position,
        rarities=[
            RarityProgressResponse(rarity=rarity, **vars(p))
            for rarity, p in by_rarity.items()
        ],
    )


def _collection(
    session: Session, seat: ServerSeat, *ids: uuid.UUID
) -> list[OwnedCharacterResponse]:
    """The seat's characters, or only those with `ids`."""
    owned = pulls.copies(session, seat)
    done = upgrades.unlocked(session, seat.id)
    characters = session.scalars(
        select(Character)
        .where(Character.id.in_(ids or owned))
        .options(selectinload(Character.artist), selectinload(Character.subject))
        .order_by(Character.created_at)
    ).all()
    authors = _prompt_authors(session, seat.server, characters)
    return [
        OwnedCharacterResponse(
            character=character_response(c, authors.get(c.id)),
            copies=owned[c.id],
            upgrades=[e.value for e in done[c.id].effects],
            element=done[c.id].element,
            hidden=[e.value for e in done[c.id].effects if e in done[c.id].hidden],
        )
        for c in characters
    ]


@router.put(
    "/{code}/collection/{character_id}/effects", response_model=OwnedCharacterResponse
)
def set_effects(
    code: Code,
    character_id: uuid.UUID,
    body: EffectsRequest,
    player: CurrentPlayer,
    session: DbSession,
) -> OwnedCharacterResponse:
    """Switches unlocked effects of a character off, or back on. Fights set
    up from now on leave the switched off ones out."""
    _, seat = running_game(session, code, player.id)
    character = session.get(Character, character_id)
    if character is None or character.server_id != seat.server_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        upgrades.hide(session, seat, character, set(body.hidden))
    except upgrades.UpgradeRejected as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return _collection(session, seat, character.id)[0]


@router.put(
    "/{code}/collection/{character_id}/element", response_model=OwnedCharacterResponse
)
def set_element(
    code: Code,
    character_id: uuid.UUID,
    body: ElementRequest,
    player: CurrentPlayer,
    session: DbSession,
) -> OwnedCharacterResponse:
    """Changes the element of an unlocked element upgrade, for free. Fights
    set up from now on use the new one."""
    _, seat = running_game(session, code, player.id)
    character = session.get(Character, character_id)
    if character is None or character.server_id != seat.server_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        upgrades.change_element(session, seat, character, body.element)
    except upgrades.UpgradeRejected as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return _collection(session, seat, character.id)[0]


@router.post(
    "/{code}/collection/{character_id}/upgrades", response_model=OwnedCharacterResponse
)
def unlock_upgrade(
    code: Code,
    character_id: uuid.UUID,
    body: UpgradeRequest,
    player: CurrentPlayer,
    session: DbSession,
) -> OwnedCharacterResponse:
    """Spends a duplicate on the character's next upgrade."""
    _, seat = running_game(session, code, player.id)
    character = session.get(Character, character_id)
    if character is None or character.server_id != seat.server_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such character")
    try:
        upgrades.unlock_next(session, seat, character, body.element)
    except upgrades.ElementRequired as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(error)
        ) from error
    except upgrades.UpgradeRejected as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return _collection(session, seat, character.id)[0]
