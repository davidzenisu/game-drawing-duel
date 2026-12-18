"""The Trading Post (`app.trading_post`): its status today, your cards,
the packs waiting for you, the calls to arms (`app.armies`) and trades with
other players (`app.trades`). The calls to arms and trades are for now only
for accounts that manage servers, while they're tried out
(`armies_open`)."""

import uuid
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import (
    album,
    arena,
    armies,
    campaign,
    campaign_worlds,
    days,
    finale,
    rules,
    speed,
    trades,
    trading_post,
)
from app.auth import ADMIN_PERMISSION, CurrentPlayer, TokenClaims, require_server_admin
from app.deps import Code, DbSession, running_game
from app.models import Card, Character, Server, ServerSeat
from app.responses import character_response
from app.schemas import (
    AlbumEntryResponse,
    AlbumResponse,
    ArenaStanding,
    ArmyOrderResponse,
    ArmyRequest,
    CallToArmsResponse,
    CharacterResponse,
    TradeRequest,
    TradeResponse,
    TraderResponse,
    TradesResponse,
    TradingCardResponse,
    TradingPostResponse,
    TradingPostStatus,
    WantedCardResponse,
)

router = APIRouter(prefix="/servers", tags=["trading-post"])


def armies_open(claims: TokenClaims) -> bool:
    """Whether you may answer the calls to arms and trade with other
    players: for now only accounts with the admin permission, while they're
    tried out; the others see neither."""
    return ADMIN_PERMISSION in claims["permissions"]


ArmiesOpen = Annotated[bool, Depends(armies_open)]


def trading_post_status(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    armies_open: bool = False,
) -> TradingPostStatus:
    """The Trading Post today, with the trade offers waiting for you if
    you may trade (`armies_open`)."""
    opens_on = trading_post.first_day(server)
    waiting = trading_post.waiting_packs(session, server, seat, day)
    return TradingPostStatus(
        opens_on=opens_on,
        open=day >= opens_on,
        pack_ready=bool(waiting),
        packs=len(waiting),
        rate_up_week=trading_post.rate_up_week(session, server, day),
        # A pack waits only from a day the first week's cards reached it
        # (`trading_post.first_pack_day`), so each has a rate up.
        pack_rate_up_weeks=[
            week
            for pack_day in waiting
            if (week := trading_post.rate_up_week(session, server, pack_day))
            is not None
        ],
        trade_offers=trades.incoming(session, seat, day) if armies_open else 0,
    )


def _game(session: Session, code: str, player_id) -> tuple[Server, ServerSeat]:
    server, seat = running_game(session, code, player_id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Speed mode has no Trading Post"
        )
    # Cards come from the campaign worlds, generated lazily, and so do the
    # calls to arms.
    finale.settle(session, server)
    campaign_worlds.settle(session, server)
    armies.settle(session, server, days.current_day(server))
    return server, seat


def _album_cards(session: Session, server: Server) -> dict[uuid.UUID, album.Entry]:
    """The album's cards, by challenger: what a card prints of it."""
    return {
        e.character.id: e
        for e in album.entries(session, server, days.current_day(server))
        if e.kind == album.Kind.CARD
    }


def _cards(
    session: Session,
    server: Server,
    cards: list[Card],
    entries: dict[uuid.UUID, album.Entry],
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
            theme=info.theme,
            season=entries[info.character.id].season,
            number=entries[info.character.id].number,
            boost_stars=entries[info.character.id].boost_stars or 0,
            arena_stars=entries[info.character.id].arena_stars or 0,
        )
        for info in trading_post.describe(session, server, cards)
    ]


def _calls(
    session: Session, server: Server, seat: ServerSeat
) -> list[CallToArmsResponse]:
    rows = armies.calls_of(session, server)
    if not rows:
        return []
    positions = {
        str(s.id): s.position
        for s in session.scalars(
            select(ServerSeat).where(ServerSeat.server_id == server.id)
        )
    }
    wanted = {uuid.UUID(id) for row in rows for id in row.data["wanted"]}
    characters = {
        c.id: c
        for c in session.scalars(
            select(Character).where(
                Character.id.in_(wanted | {row.character_id for row in rows})
            )
        )
    }
    weeks = {row.week for row in rows}
    worlds = [w for w in campaign_worlds.worlds(session, server) if w.week in weeks]
    foes = {w.week: campaign_worlds.foes_of(w) for w in worlds}
    roles = {w.week: campaign.roles(w.data) for w in worlds}
    answered = armies.answered(session, seat)
    result = []
    for row in rows:
        call = armies.call_of(row)
        result.append(
            CallToArmsResponse(
                id=row.id,
                hero=character_response(characters[row.character_id]),
                hero_stars=row.stars,
                week=row.week,
                size=call.size,
                target=call.target,
                wanted=[
                    WantedCardResponse(
                        character=character_response(characters[uuid.UUID(id)]),
                        role=roles[row.week][id].value,
                        stars=foes[row.week][id].total,
                        rarity=rules.card_tier(foes[row.week][id].total).value,
                        theme=foes[row.week][id].theme,
                    )
                    for id in call.wanted
                ],
                orders=[
                    ArmyOrderResponse(
                        kind=o.kind.value,
                        count=o.count,
                        positions=sorted(
                            positions[s] for s in o.seats if s in positions
                        ),
                    )
                    for o in call.orders
                ],
                answered=row.id in answered,
            )
        )
    return result


def _response(
    session: Session,
    server: Server,
    seat: ServerSeat,
    opened: list[Card],
    armies_open: bool,
    recruited: CharacterResponse | None = None,
) -> TradingPostResponse:
    day = days.current_day(server)
    entries = _album_cards(session, server)
    return TradingPostResponse(
        status=trading_post_status(session, server, seat, day, armies_open),
        cards=_cards(session, server, trading_post.cards_of(session, seat), entries),
        opened=_cards(session, server, opened, entries),
        calls=_calls(session, server, seat) if armies_open else [],
        recruited=recruited,
    )


@router.get("/{code}/trading-post/status", response_model=TradingPostStatus)
def get_status(
    code: Code, player: CurrentPlayer, session: DbSession, armies: ArmiesOpen
) -> TradingPostStatus:
    """Whether the Trading Post is open, the packs there to open and the
    trade offers waiting for your answer (for now only for accounts that
    manage servers): cheap, for the hub, without your cards."""
    server, seat = _game(session, code, player.id)
    return trading_post_status(session, server, seat, days.current_day(server), armies)


@router.get("/{code}/trading-post", response_model=TradingPostResponse)
def get_trading_post(
    code: Code, player: CurrentPlayer, session: DbSession, armies: ArmiesOpen
) -> TradingPostResponse:
    """Your cards, the packs there to open, and the calls to arms (for now
    only for accounts that manage servers)."""
    server, seat = _game(session, code, player.id)
    return _response(session, server, seat, [], armies)


@router.post("/{code}/trading-post/pack", response_model=TradingPostResponse)
def open_pack(
    code: Code, player: CurrentPlayer, session: DbSession, armies: ArmiesOpen
) -> TradingPostResponse:
    """Opens the oldest pack of cards waiting for you: a pack comes every
    day and waits a few days."""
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
            status.HTTP_409_CONFLICT, detail="That pack is already open"
        ) from None
    return _response(session, server, seat, opened, armies)


@router.post(
    "/{code}/trading-post/calls/{call_id}/army",
    response_model=TradingPostResponse,
    # For now only for accounts that manage servers, see `armies_open`.
    dependencies=[Depends(require_server_admin)],
)
def send_army(
    code: Code,
    call_id: uuid.UUID,
    body: ArmyRequest,
    player: CurrentPlayer,
    session: DbSession,
) -> TradingPostResponse:
    """Answers a call to arms with an army of your cards, once a call: uses
    them up and brings a copy of the hero to your roster."""
    server, seat = _game(session, code, player.id)
    day = days.current_day(server)
    try:
        recruit = armies.send(session, server, seat, call_id, body.card_ids, day)
        session.commit()
    except armies.ArmyError as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    except IntegrityError:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You already answered this call"
        ) from None
    hero = session.get(Character, recruit.character_id)
    return _response(session, server, seat, [], True, character_response(hero))


def _trades(session: Session, server: Server, seat: ServerSeat) -> TradesResponse:
    day = days.current_day(server)
    rows = trades.of(session, seat, day)
    partners = trades.partners(session, server, seat)
    held = trades.cards_of(session, [seat, *partners])
    in_trades = [session.get(Card, c.card_id) for row in rows for c in row.cards]
    entries = _album_cards(session, server)
    every = [c for cs in held.values() for c in cs] + [c for c in in_trades if c]
    unique = list({c.id: c for c in every}.values())
    described = {r.id: r for r in _cards(session, server, unique, entries)}
    positions = {s.id: s.position for s in server.seats}

    def cards(ids: list[uuid.UUID]) -> list[TradingCardResponse]:
        return [described[id] for id in ids if id in described]

    return TradesResponse(
        trades_left=trades.trades_left(session, seat, day),
        trades=[
            TradeResponse(
                id=row.id,
                sender_position=positions[row.sender_id],
                receiver_position=positions[row.receiver_id],
                offered=cards([c.card_id for c in row.cards if not c.asked]),
                asked=cards([c.card_id for c in row.cards if c.asked]),
                status=row.status,
                day=row.day,
                expires_on=trades.expires_on(row),
                answered_day=row.answered_day,
            )
            for row in rows
        ],
        cards=cards([c.id for c in held[seat.id]]),
        traders=[
            TraderResponse(position=s.position, cards=cards([c.id for c in held[s.id]]))
            for s in partners
        ],
    )


def _trade_game(session: Session, code: str, player_id) -> tuple[Server, ServerSeat]:
    """`_game`, with the offers nobody answered in time expired."""
    server, seat = _game(session, code, player_id)
    trades.expire(session, server, days.current_day(server))
    session.commit()
    return server, seat


def _trade_action(session: Session, action) -> None:
    try:
        action()
        session.commit()
    except trades.TradeError as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error


@router.get(
    "/{code}/trading-post/trades",
    response_model=TradesResponse,
    # For now only for accounts that manage servers, see `armies_open`.
    dependencies=[Depends(require_server_admin)],
)
def get_trades(code: Code, player: CurrentPlayer, session: DbSession) -> TradesResponse:
    """Your trades with other players: the open offers you made or got, and
    those answered in the last few days; your cards and those of everyone
    you can trade with."""
    server, seat = _trade_game(session, code, player.id)
    return _trades(session, server, seat)


@router.post(
    "/{code}/trading-post/trades",
    response_model=TradesResponse,
    dependencies=[Depends(require_server_admin)],
)
def offer_trade(
    code: Code, body: TradeRequest, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Offers another player a trade: your cards for theirs, either side
    empty (a gift, or a request). A few trades a day at most."""
    server, seat = _trade_game(session, code, player.id)
    day = days.current_day(server)
    _trade_action(
        session,
        lambda: trades.offer(
            session,
            server,
            seat,
            body.receiver_position,
            body.offered,
            body.asked,
            day,
        ),
    )
    return _trades(session, server, seat)


def _answer(code: str, trade_id: uuid.UUID, player_id, session: Session, answer):
    server, seat = _trade_game(session, code, player_id)
    day = days.current_day(server)
    _trade_action(session, lambda: answer(session, server, seat, trade_id, day))
    return _trades(session, server, seat)


@router.post(
    "/{code}/trading-post/trades/{trade_id}/accept",
    response_model=TradesResponse,
    dependencies=[Depends(require_server_admin)],
)
def accept_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Accepts a trade offered to you: its cards change hands at once, if
    you both still have them. Counts as one of your trades of the day."""
    return _answer(code, trade_id, player.id, session, trades.accept)


@router.post(
    "/{code}/trading-post/trades/{trade_id}/decline",
    response_model=TradesResponse,
    dependencies=[Depends(require_server_admin)],
)
def decline_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Declines a trade offered to you."""
    return _answer(code, trade_id, player.id, session, trades.decline)


@router.post(
    "/{code}/trading-post/trades/{trade_id}/withdraw",
    response_model=TradesResponse,
    dependencies=[Depends(require_server_admin)],
)
def withdraw_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Takes back a trade you offered, while it's unanswered."""
    return _answer(code, trade_id, player.id, session, trades.withdraw)


@router.get("/{code}/trading-post/album", response_model=AlbumResponse)
def get_album(code: Code, player: CurrentPlayer, session: DbSession) -> AlbumResponse:
    """The card album: every card, crowned hero and setup drawing, each
    numbered by season; the ones you have with their drawing and details
    (its prompt's author, its stars, its crown, its Arena standing), the
    others only by name."""
    server, seat = _game(session, code, player.id)
    cards, copies = album.owned(session, seat)
    entries = [
        (entry, album.copies_of(entry, cards, copies))
        for entry in album.entries(session, server, days.current_day(server))
    ]
    held = [e.character for e, n in entries if n and e.kind != album.Kind.STARTER]
    authors = days.prompt_authors(session, server, held)
    # Each week's decided Arena, everyone's ranking and yours, by challenger.
    arenas: dict[int, tuple[dict, dict]] = {}

    def standings(week: int) -> tuple[dict, dict]:
        if week not in arenas:
            entries_ = arena.challengers(session, server, week)
            votes = arena.votes_of(session, server, week)
            everyone = arena.ranking(
                session, server, week, entries=entries_, votes=votes
            )
            mine = arena.personal_standings(entries_, votes, seat)
            arenas[week] = tuple(
                {
                    s.challenger.id: _standing(place, s)
                    for place, s in enumerate(ranked, 1)
                }
                for ranked in (everyone, mine)
            )
        return arenas[week]

    result = []
    for entry, n in entries:
        c = entry.character
        details: dict = {}
        if n and entry.kind != album.Kind.STARTER:
            author, premade = authors.get(c.id, (None, True))
            everyone, mine = standings(entry.week)
            details = {
                "prompt_author_position": author,
                "default_prompt": premade,
                "boost_stars": entry.boost_stars,
                "arena_stars": entry.arena_stars,
                "crown": entry.crown.value if entry.crown else None,
                "crown_place": entry.crown_place,
                "arena": everyone.get(c.id),
                "arena_mine": mine.get(c.id),
                "arena_total": len(everyone) if c.id in everyone else None,
                "arena_mine_total": len(mine) if c.id in mine else None,
                "own": c.artist_seat_id == seat.id,
            }
        elif n:
            details = {"own": c.artist_seat_id == seat.id}
        result.append(
            AlbumEntryResponse(
                season=entry.season,
                number=entry.number,
                kind=entry.kind.value,
                day=entry.day,
                week=entry.week,
                subject_position=c.subject.position,
                title=c.title,
                theme=c.theme,
                copies=n,
                character=character_response(c) if n else None,
                role=entry.role.value if entry.role else None,
                stars=entry.stars,
                rarity=(
                    rules.card_tier(entry.stars).value
                    if entry.stars is not None
                    else rules.card_rarity(c.rarity)
                ),
                **details,
            )
        )
    return AlbumResponse(entries=result)


def _standing(place: int, s: arena.Standing) -> ArenaStanding:
    return ArenaStanding(
        place=place,
        rating=s.rating,
        score=s.score,
        matchups=s.matchups,
        opponents=s.opponents,
        qualified=s.qualified,
    )
