"""The Trading Post (`app.trading_post`): its status today, your cards,
the packs waiting for you, the calls to arms (`app.armies`) and trades with
other players (`app.trades`)."""

import uuid
from collections import Counter

from fastapi import APIRouter, HTTPException, status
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
    pulls,
    rules,
    sleeves,
    speed,
    trades,
    trading_post,
)
from app.auth import CurrentPlayer
from app.database import utc_now
from app.deps import Code, DbSession, running_game
from app.models import CallToArms, Card, Character, Server, ServerSeat, TradeStatus
from app.responses import character_response
from app.schemas import (
    AcceptedTradeResponse,
    AlbumEntryResponse,
    AlbumResponse,
    ArenaStanding,
    ArmyOrderResponse,
    ArmyRequest,
    CallToArmsResponse,
    CharacterResponse,
    SeenTradesRequest,
    SleeveResponse,
    TradeNeedsResponse,
    TradeRequest,
    TradeResponse,
    TradesResponse,
    TradingCardResponse,
    TradingPostResponse,
    TradingPostStatus,
    WantedCardResponse,
)

router = APIRouter(prefix="/servers", tags=["trading-post"])


def trading_post_status(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
) -> TradingPostStatus:
    """The Trading Post today, with the open trades you can accept and
    yours that were accepted."""
    opens_on = trading_post.first_day(server)
    waiting = trading_post.waiting_packs(session, server, seat, day)
    medals = trading_post.medal_packs(session, server, seat, day)
    calls = trading_post.next_calls(session, server, day)
    return TradingPostStatus(
        opens_on=opens_on,
        open=day >= opens_on,
        pack_ready=bool(waiting or medals),
        packs=len(waiting) + len(medals),
        medal_packs=len(medals),
        pack_week=trading_post.pack_week(session, server, day),
        # A pack waits only from the day the first cards reached it
        # (`trading_post.first_pack_day`), so each has a week.
        pack_weeks=[
            week
            for pack_day in waiting
            if (week := trading_post.pack_week(session, server, pack_day)) is not None
        ]
        + [week for week, _ in medals],
        next_calls_week=calls,
        next_calls_on=None if calls is None else trading_post.opens_on(calls),
        trade_offers=trades.acceptable(session, server, seat, utc_now()),
        accepted_trades=_accepted(session, server, seat),
    )


def _accepted(
    session: Session, server: Server, seat: ServerSeat
) -> list[AcceptedTradeResponse]:
    """Your trades that were accepted, those you haven't seen yet."""
    accepted = trades.unseen(session, seat)
    if not accepted:
        return []
    positions = {s.id: s.position for s in server.seats}
    return [
        AcceptedTradeResponse(
            id=t.id,
            receiver_position=positions[t.receiver_id],
            gave=t.gave,
            got=t.got,
        )
        for t in accepted
    ]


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
            sleeved=info.card.sleeve_id is not None,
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
    owned = pulls.copies(session, seat)
    result = []
    # The ones you answered left out, and the ones for heroes you have last.
    for row in sorted(
        (r for r in rows if r.id not in answered),
        key=lambda r: r.character_id in owned,
    ):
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
                        rarity=rules.card_tier(roles[row.week][id]).value,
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
                owned=row.character_id in owned,
            )
        )
    return result


def _response(
    session: Session,
    server: Server,
    seat: ServerSeat,
    opened: list[Card],
    recruited: CharacterResponse | None = None,
) -> TradingPostResponse:
    day = days.current_day(server)
    entries = _album_cards(session, server)
    return TradingPostResponse(
        status=trading_post_status(session, server, seat, day),
        cards=_cards(session, server, trading_post.cards_of(session, seat), entries),
        opened=_cards(session, server, opened, entries),
        calls=_calls(session, server, seat),
        recruited=recruited,
    )


@router.get("/{code}/trading-post/status", response_model=TradingPostStatus)
def get_status(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TradingPostStatus:
    """Whether the Trading Post is open, the packs there to open and the
    open trades you can accept: cheap, for the hub, without your cards."""
    server, seat = _game(session, code, player.id)
    return trading_post_status(session, server, seat, days.current_day(server))


@router.get("/{code}/trading-post", response_model=TradingPostResponse)
def get_trading_post(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TradingPostResponse:
    """Your cards, the packs there to open, and the calls to arms."""
    server, seat = _game(session, code, player.id)
    return _response(session, server, seat, [])


@router.post("/{code}/trading-post/pack", response_model=TradingPostResponse)
def open_pack(
    code: Code, player: CurrentPlayer, session: DbSession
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
    return _response(session, server, seat, opened)


@router.post(
    "/{code}/trading-post/calls/{call_id}/army",
    response_model=TradingPostResponse,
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
    return _response(session, server, seat, [], character_response(hero))


def _trades(session: Session, server: Server, seat: ServerSeat) -> TradesResponse:
    day = days.current_day(server)
    rows = trades.of(session, server, seat, day)
    yours = trading_post.cards_of(session, seat)
    ids = {r.card_id for r in rows} | {
        r.received_card_id for r in rows if r.received_card_id
    }
    in_trades = (
        list(session.scalars(select(Card).where(Card.id.in_(ids)))) if ids else []
    )
    entries = _album_cards(session, server)
    unique = list({c.id: c for c in [*yours, *in_trades]}.values())
    described = {r.id: r for r in _cards(session, server, unique, entries)}
    positions = {s.id: s.position for s in server.seats}
    wanted = _AlbumEntries(session, server, seat)
    held = trades.in_open_trades(session, seat)
    giving = {
        c.character_id for c in yours if c.id not in held and c.sleeve_id is None
    }  # Copies you could give.

    def response(row) -> TradeResponse:
        open_ = row.status == TradeStatus.OPEN.value
        return TradeResponse(
            id=row.id,
            sender_position=positions[row.sender_id],
            mine=row.sender_id == seat.id,
            offered=described[row.card_id],
            wanted=wanted.response(entries[row.wanted_id]),
            status=row.status,
            expires_at=row.expires_at,
            can_accept=open_ and row.sender_id != seat.id and row.wanted_id in giving,
            receiver_position=positions.get(row.receiver_id),
            received=described.get(row.received_card_id),
            answered_day=row.answered_day,
        )

    return TradesResponse(
        trades_left=trades.trades_left(session, seat, day),
        trades=[response(row) for row in rows],
        cards=[described[c.id] for c in yours],
        accepted=_accepted(session, server, seat),
    )


def _trade_game(session: Session, code: str, player_id) -> tuple[Server, ServerSeat]:
    """`_game`, with the trades nobody accepted in time expired."""
    server, seat = _game(session, code, player_id)
    trades.expire(session, server, days.current_day(server), utc_now())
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
)
def get_trades(code: Code, player: CurrentPlayer, session: DbSession) -> TradesResponse:
    """The trades of your server: every open one, and yours closed in the
    last few days; and your cards, to put one up."""
    server, seat = _trade_game(session, code, player.id)
    shown = _trades(session, server, seat)
    # Keeps the Arena rankings it worked out (`ArenaResult`).
    session.commit()
    return shown


@router.post(
    "/{code}/trading-post/trades",
    response_model=TradesResponse,
)
def offer_trade(
    code: Code, body: TradeRequest, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Puts up one of your cards for a copy of a card you want, for anyone
    who has one to accept within a day. A few trades a day at most."""
    server, seat = _trade_game(session, code, player.id)
    day = days.current_day(server)
    _trade_action(
        session,
        lambda: trades.offer(
            session, server, seat, body.card_id, body.wanted_id, day, utc_now()
        ),
    )
    return _trades(session, server, seat)


@router.post("/{code}/trading-post/trades/seen", response_model=TradingPostStatus)
def see_trades(
    code: Code, body: SeenTradesRequest, player: CurrentPlayer, session: DbSession
) -> TradingPostStatus:
    """Marks trades of yours that were accepted as seen: the notification
    board no longer shows them."""
    server, seat = _game(session, code, player.id)
    trades.see(session, seat, body.trade_ids, utc_now())
    session.commit()
    return trading_post_status(session, server, seat, days.current_day(server))


@router.get("/{code}/trading-post/needs/{wanted_id}", response_model=TradeNeedsResponse)
def get_trade_needs(
    code: Code, wanted_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradeNeedsResponse:
    """For a trade you're putting up for card `wanted_id`: how many other
    players could give it, and how many of those don't have each of your
    cards, so you can offer one they need. Only how many, never who."""
    # Changes nothing, so there's nothing to settle (`_game`).
    server, seat = running_game(session, code, player.id)
    holders, needs = trades.needs(session, server, seat, wanted_id, utc_now())
    return TradeNeedsResponse(holders=holders, needs=needs)


def _answer(code: str, trade_id: uuid.UUID, player_id, session: Session, answer):
    server, seat = _trade_game(session, code, player_id)
    day = days.current_day(server)
    _trade_action(
        session, lambda: answer(session, server, seat, trade_id, day, utc_now())
    )
    return _trades(session, server, seat)


@router.post(
    "/{code}/trading-post/trades/{trade_id}/accept",
    response_model=TradesResponse,
)
def accept_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Accepts another player's trade: you give a copy of the card they
    want and get theirs, at once, and earn a star. Counts as one of your
    trades of the day."""
    response = _answer(code, trade_id, player.id, session, trades.accept)
    response.stars = rules.TRADE_ACCEPT_STARS
    return response


@router.post(
    "/{code}/trading-post/trades/{trade_id}/withdraw",
    response_model=TradesResponse,
)
def withdraw_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Takes back a trade you put up, while it's open."""
    return _answer(code, trade_id, player.id, session, trades.withdraw)


@router.post(
    "/{code}/trading-post/trades/{trade_id}/renew",
    response_model=TradesResponse,
)
def renew_trade(
    code: Code, trade_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> TradesResponse:
    """Puts up a trade of yours again for a full day, while it's open or
    shortly after it expired. Counts as one of your trades of the day."""
    return _answer(code, trade_id, player.id, session, trades.renew)


class _AlbumEntries:
    """Album entries as `seat` sees them: those they have with their
    drawing and details, the others only by name."""

    def __init__(self, session: Session, server: Server, seat: ServerSeat) -> None:
        self.session = session
        self.server = server
        self.seat = seat
        self.cards, self.copies = album.owned(session, seat)
        self.sleeved = album.sleeved(session, seat)
        self.sleeved_days = sleeves.days(session, seat)
        # How many others could trade each card, once looked up (the album).
        self.holders: Counter[uuid.UUID] | None = None
        self._authors: dict = {}
        # Each week's decided Arena, everyone's ranking and yours, by
        # challenger.
        self._arenas: dict[int, tuple[dict, dict]] = {}

    def look_up(self, entries: list[album.Entry]) -> None:
        """Looks up the prompt authors and Arenas of `entries`' you have, at
        once."""
        held = [
            e
            for e in entries
            if album.copies_of(e, self.cards, self.copies)
            and e.kind != album.Kind.STARTER
        ]
        self._authors |= days.prompt_authors(
            self.session, self.server, [e.character for e in held]
        )
        weeks = {e.week for e in held} - self._arenas.keys()
        if not weeks:
            return
        results = arena.results(self.session, self.server, self.seat, weeks)
        for week, rankings in results.items():
            self._arenas[week] = tuple(
                {
                    r.challenger_id: _standing(place, r)
                    for place, r in enumerate(ranked, 1)
                }
                for ranked in rankings
            )

    def free(self, character_id: uuid.UUID) -> bool:
        """Whether you have a card of the challenger that isn't sleeved: a
        sleeve holds one copy of each."""
        return self.cards[character_id] > (character_id in self.sleeved)

    def response(self, entry: album.Entry) -> AlbumEntryResponse:
        c = entry.character
        n = album.copies_of(entry, self.cards, self.copies)
        details: dict = {}
        if n and entry.kind != album.Kind.STARTER:
            if c.id not in self._authors or entry.week not in self._arenas:
                self.look_up([entry])
            author, premade = self._authors.get(c.id, (None, True))
            everyone, mine = self._arenas[entry.week]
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
                "own": c.artist_seat_id == self.seat.id,
            }
        elif n:
            details = {"own": c.artist_seat_id == self.seat.id}
        return AlbumEntryResponse(
            season=entry.season,
            number=entry.number,
            id=c.id,
            kind=entry.kind.value,
            day=entry.day,
            week=entry.week,
            subject_position=c.subject.position,
            artist_position=c.artist.position,
            title=c.title,
            theme=c.theme,
            copies=n,
            character=character_response(c) if n else None,
            holders=(
                self.holders[c.id]
                if self.holders is not None and entry.kind == album.Kind.CARD
                else None
            ),
            role=entry.role.value if entry.role else None,
            stars=entry.stars,
            rarity=(
                rules.card_tier(entry.role).value
                if entry.role is not None
                else rules.card_rarity(c.rarity)
            ),
            # A card you sleeved a copy of, or a hero of a day you sleeved.
            sleeved=c.id in self.sleeved
            if entry.kind == album.Kind.CARD
            else entry.kind == album.Kind.HERO and entry.day in self.sleeved_days,
            **details,
        )


@router.get("/{code}/trading-post/album", response_model=AlbumResponse)
def get_album(code: Code, player: CurrentPlayer, session: DbSession) -> AlbumResponse:
    """The card album: every card, crowned hero and setup drawing, each
    numbered by season; the ones you have with their drawing and details
    (its prompt's author, its stars, its crown, its Arena standing), the
    others only by name, with how many other players could trade a card."""
    server, seat = _game(session, code, player.id)
    return _album(session, server, seat)


def _album(session: Session, server: Server, seat: ServerSeat) -> AlbumResponse:
    entries = album.entries(session, server, days.current_day(server))
    builder = _AlbumEntries(session, server, seat)
    builder.look_up(entries)
    # Keeps the Arena rankings it worked out (`ArenaResult`).
    session.commit()
    builder.holders = trades.holders(session, server, seat, utc_now())
    return AlbumResponse(
        entries=[builder.response(e) for e in entries],
        sleeved_days=sorted(sleeves.days(session, seat)),
    )


@router.post("/{code}/trading-post/sleeves/{day}", response_model=SleeveResponse)
def sleeve_day(
    code: Code, day: int, player: CurrentPlayer, session: DbSession
) -> SleeveResponse:
    """Sleeves an album day whose every card and crowned hero you have,
    once, for a few stars: a copy of each card stays yours for good, and no
    longer trades or goes in an army. A trade holding your last copy of one
    is withdrawn."""
    server, seat = _trade_game(session, code, player.id)
    try:
        sleeved = sleeves.sleeve(
            session, server, seat, day, days.current_day(server), utc_now()
        )
        session.commit()
    except (sleeves.SleeveError, trades.TradeError) as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    except IntegrityError:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You already sleeved that day"
        ) from None
    return SleeveResponse(
        day=day,
        stars=rules.SLEEVE_STARS,
        withdrawn=sleeved.withdrawn,
        album=_album(session, server, seat),
    )


@router.get(
    "/{code}/trading-post/calls/{call_id}/missing", response_model=AlbumResponse
)
def get_missing_cards(
    code: Code, call_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> AlbumResponse:
    """The cards an army for a call to arms could take that you don't have,
    or only in a sleeve, which can't go:
    those of the hero's week, as the album shows them, with how many other
    players could trade each. Unlike the album, cheap enough to load with
    every call you open: no other week's cards, nor any details."""
    # The call was drawn already, so there's nothing to settle (`_game`).
    server, seat = running_game(session, code, player.id)
    call = session.get(CallToArms, call_id)
    if call is None or call.server_id != server.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such call to arms")
    builder = _AlbumEntries(session, server, seat)
    builder.holders = trades.holders(session, server, seat, utc_now())
    return AlbumResponse(
        entries=[
            builder.response(e)
            for e in album.entries_of(
                session, server, days.current_day(server), call.week
            )
            if e.kind == album.Kind.CARD and not builder.free(e.character.id)
        ]
    )


def _standing(place: int, s: arena.Result) -> ArenaStanding:
    return ArenaStanding(
        place=place,
        rating=s.rating,
        score=s.score,
        matchups=s.matchups,
        opponents=s.opponents,
        qualified=s.qualified,
    )
