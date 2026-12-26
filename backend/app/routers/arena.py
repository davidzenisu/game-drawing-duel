"""The Arena (`app.arena`): today's matchup, voting on it, and the latest
decided Arena's ranking, everyone's or your own."""

from fastapi import APIRouter, HTTPException, status
from sqlalchemy.orm import Session

from app import arena, days, finale, rules, stars
from app.auth import CurrentPlayer, Reveal
from app.deps import Code, DbSession, running_game
from app.models import Server, ServerSeat
from app.responses import character_response
from app.schemas import (
    ArenaHeroResponse,
    ArenaRanked,
    ArenaRankingResponse,
    ArenaResponse,
    ArenaStanding,
    ArenaStatus,
    ArenaVoteSubmit,
)

router = APIRouter(prefix="/servers", tags=["arena"])


def arena_status(state: arena.ArenaState) -> ArenaStatus | None:
    if state.week is None:
        return None
    return ArenaStatus(
        week=state.week,
        ends_on=arena.ends_on(state.week),
        challengers=state.challengers,
        votes_today=state.votes_today,
        cap=state.cap,
        pack=state.pack,
        pack_stars=rules.ARENA_PACK_STARS,
        rewarded=state.rewarded,
    )


def arena_heroes(session: Session, server: Server) -> list[ArenaHeroResponse]:
    return [
        ArenaHeroResponse(
            character=character_response(hero.character),
            week=hero.week,
            place=hero.place,
        )
        for hero in arena.latest_winners(session, server)
    ]


def _response(
    session: Session, seat: ServerSeat, state: arena.ArenaState
) -> ArenaResponse:
    return ArenaResponse(
        status=arena_status(state),
        matchup=None
        if state.matchup is None
        else [character_response(c) for c in state.matchup],
        next_matchup=None
        if state.next_matchup is None
        else [character_response(c) for c in state.next_matchup],
        stars=stars.balance(session, seat.id),
    )


@router.get("/{code}/arena", response_model=ArenaResponse)
def get_arena(code: Code, player: CurrentPlayer, session: DbSession) -> ArenaResponse:
    """Your Arena today, with the next matchup to vote on."""
    server, seat = running_game(session, code, player.id)
    finale.settle(session, server)
    return _response(
        session, seat, arena.state(session, server, seat, days.current_day(server))
    )


@router.post("/{code}/arena/votes", response_model=ArenaResponse)
def vote(
    code: Code, body: ArenaVoteSubmit, player: CurrentPlayer, session: DbSession
) -> ArenaResponse:
    """Votes on a matchup: for one of its challengers, or a draw without a
    winner. Answers with the next matchup."""
    server, seat = running_game(session, code, player.id)
    finale.settle(session, server)
    first, second = body.challenger_ids
    try:
        after = arena.vote(
            session,
            server,
            seat,
            days.current_day(server),
            (first, second),
            body.winner_id,
        )
    except arena.VoteRejected as error:
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    return _response(session, seat, after)


@router.get("/{code}/arena/ranking", response_model=ArenaRankingResponse | None)
def get_arena_ranking(
    code: Code,
    player: CurrentPlayer,
    session: DbSession,
    reveal: Reveal,
    mine: bool = False,
    this_week: bool = False,
) -> ArenaRankingResponse | None:
    """The latest decided Arena, best first, with its winners, each with its
    standing in your own ranking too. Null before the first one is decided,
    and always in speed mode.

    With `mine`, your own ranking of it instead, from your votes alone:
    every challenger you voted on at least once ranked, then the others,
    your own drawings left out, each with its standing in everyone's
    ranking. With `this_week` too, your ranking of the Arena open today, so
    far; everyone's stays secret until it's decided.

    With `reveal`, for accounts with the admin permission, the Arena open
    today instead, ranked by its votes so far, without winners yet, for
    debugging (your own, with everyone's standings, with `mine`). Null
    without an open Arena."""
    server, seat = running_game(session, code, player.id)
    if this_week and not (mine or reveal):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            detail="The open Arena's ranking stays secret until it's decided",
        )
    finale.settle(session, server)
    week = (
        arena.open_week(server, days.current_day(server))
        if reveal or this_week
        else arena.latest_week(session, server)
    )
    if week is None:
        return None
    crowned = arena.winners_of(session, server, week)
    winners = {h.character_id: h for h in crowned}
    if reveal or this_week:
        # The open Arena, by its votes so far.
        entries = arena.challengers(session, server, week)
        if len(entries) < arena.MIN_CHALLENGERS:
            return None
        votes = arena.votes_of(session, server, week)
        personal = arena.personal_standings(entries, votes, seat)
        # Everyone's ranking stays secret until the Arena is decided.
        everyone = (
            arena.ranking(session, server, week, crowned, entries=entries, votes=votes)
            if reveal
            else []
        )
    else:
        everyone, personal = arena.decided_rankings(session, server, seat, week)
        # Keeps the rankings it worked out (`ArenaResult`).
        session.commit()

    def standing(place: int, s: arena.Standing) -> ArenaStanding:
        return ArenaStanding(
            place=place,
            rating=s.rating,
            score=s.score,
            matchups=s.matchups,
            opponents=s.opponents,
            qualified=s.qualified,
        )

    personal_places = {
        s.challenger.id: standing(place, s) for place, s in enumerate(personal, 1)
    }
    everyone_places = {
        s.challenger.id: standing(place, s) for place, s in enumerate(everyone, 1)
    }
    shown = personal if mine else everyone
    authors = days.prompt_authors(session, server, [s.challenger for s in shown])

    def ranked(place: int, s: arena.Standing) -> ArenaRanked:
        author, premade = authors[s.challenger.id]
        return ArenaRanked(
            character=character_response(s.challenger),
            place=place,
            hero_rarity=winners[s.challenger.id].rarity
            if s.challenger.id in winners
            else None,
            rating=s.rating,
            score=s.score,
            matchups=s.matchups,
            opponents=s.opponents,
            qualified=s.qualified,
            prompt_author_position=author,
            default_prompt=premade,
            everyone=everyone_places.get(s.challenger.id) if mine else None,
            mine=None if mine else personal_places.get(s.challenger.id),
            own=not mine and s.challenger.artist_seat_id == seat.id,
        )

    return ArenaRankingResponse(
        mine=mine,
        week=week,
        ends_on=arena.ends_on(week),
        min_matchups=rules.ARENA_PERSONAL_MIN_MATCHUPS
        if mine
        else rules.ARENA_MIN_MATCHUPS,
        challengers=[ranked(place, s) for place, s in enumerate(shown, 1)],
    )
