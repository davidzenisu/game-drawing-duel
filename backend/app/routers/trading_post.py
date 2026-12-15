"""The Trading Post (`app.trading_post`): its status today, your cards and
today's pack. For now only for accounts that manage servers, while it's
being tried out."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import campaign_worlds, days, finale, speed, trading_post
from app.auth import CurrentPlayer, require_server_admin
from app.deps import Code, DbSession, running_game
from app.models import Card, Server, ServerSeat
from app.responses import character_response
from app.schemas import TradingCardResponse, TradingPostResponse, TradingPostStatus

router = APIRouter(
    prefix="/servers",
    tags=["trading-post"],
    dependencies=[Depends(require_server_admin)],
)


def trading_post_status(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> TradingPostStatus:
    """The Trading Post today."""
    opens_on = trading_post.first_day(server)
    return TradingPostStatus(
        opens_on=opens_on,
        open=day >= opens_on,
        pack_ready=trading_post.pack_ready(session, server, seat, day),
    )


def _game(session: Session, code: str, player_id) -> tuple[Server, ServerSeat]:
    server, seat = running_game(session, code, player_id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Speed mode has no Trading Post"
        )
    # Cards come from the campaign worlds, generated lazily.
    finale.settle(session, server)
    campaign_worlds.settle(session, server)
    return server, seat


def _cards(
    session: Session, server: Server, cards: list[Card]
) -> list[TradingCardResponse]:
    return [
        TradingCardResponse(
            id=info.card.id,
            character=character_response(info.character),
            week=info.card.week,
            day=info.card.day,
            role=info.role.value,
            stars=info.stars,
            rarity=info.rarity.value,
        )
        for info in trading_post.describe(session, server, cards)
    ]


def _response(
    session: Session, server: Server, seat: ServerSeat, opened: list[Card]
) -> TradingPostResponse:
    day = days.current_day(server)
    return TradingPostResponse(
        status=trading_post_status(session, server, seat, day),
        cards=_cards(session, server, trading_post.cards_of(session, seat)),
        opened=_cards(session, server, opened),
    )


@router.get("/{code}/trading-post/status", response_model=TradingPostStatus)
def get_status(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TradingPostStatus:
    """Whether the Trading Post is open, and today's pack there to open:
    cheap, for the hub, without your cards."""
    server, seat = _game(session, code, player.id)
    return trading_post_status(session, server, seat, days.current_day(server))


@router.get("/{code}/trading-post", response_model=TradingPostResponse)
def get_trading_post(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TradingPostResponse:
    """Your cards, and whether today's pack is there to open."""
    server, seat = _game(session, code, player.id)
    return _response(session, server, seat, [])


@router.post("/{code}/trading-post/pack", response_model=TradingPostResponse)
def open_pack(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TradingPostResponse:
    """Opens today's pack of cards, once a day."""
    server, seat = _game(session, code, player.id)
    day = days.current_day(server)
    try:
        opened = trading_post.open_pack(session, server, seat, day)
        session.commit()
    except trading_post.PackError as error:
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    except IntegrityError:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Today's pack is already open"
        ) from None
    return _response(session, server, seat, opened)
