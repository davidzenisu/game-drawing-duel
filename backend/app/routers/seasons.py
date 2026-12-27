"""A finished season's recap, see `app.season_recap`."""

from fastapi import APIRouter, HTTPException, status

from app import days, finale, season_recap, speed
from app.auth import CurrentPlayer
from app.deps import Code, DbSession, running_game
from app.models import Character
from app.responses import character_response, gacha_response
from app.schemas import (
    GachaResponse,
    RecapBoosted,
    RecapFight,
    RecapPlayer,
    RecapPlayerTotal,
    RecapStat,
    RecapYou,
    SeasonRecapResponse,
)

router = APIRouter(prefix="/servers", tags=["seasons"])


@router.get("/{code}/seasons/{season}/recap", response_model=SeasonRecapResponse)
def get_season_recap(
    code: Code, season: int, player: CurrentPlayer, session: DbSession
) -> SeasonRecapResponse:
    """`season`'s recap, from the first day of the next season on: your own
    season (your drawings, the boost stars they got and from whom most, your
    most boosted, your best win and your nemesis, your hurrier) and every
    player's season totals of the week stats with their trophies and the
    season champions. Speed mode sessions have no seasons."""
    server, seat = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_404_NOT_FOUND, detail="Speed mode has no seasons"
        )
    if not season_recap.is_open(server, season, days.current_day(server)):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail=f"Season {season}'s recap opens when season {season + 1} starts",
        )
    # Decides the season's last finale, for its trophies.
    finale.settle(session, server)
    recap = season_recap.recap(session, server, season, seat)
    # Keeps the Addict streaks it worked out (`app.player_stats`).
    session.commit()
    return _response(recap)


@router.post("/{code}/seasons/{season}/recap/seen", response_model=GachaResponse)
def see_season_recap(
    code: Code, season: int, player: CurrentPlayer, session: DbSession
) -> GachaResponse:
    """You closed `season`'s recap: the first time, it earns
    `rules.SEASON_RECAP_PULLS` pulls; again, nothing. Returns your pulls and
    stars."""
    server, seat = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_404_NOT_FOUND, detail="Speed mode has no seasons"
        )
    if not season_recap.is_open(server, season, days.current_day(server)):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail=f"Season {season}'s recap opens when season {season + 1} starts",
        )
    season_recap.seen(session, seat, season)
    session.commit()
    return gacha_response(session, seat)


def _response(recap: season_recap.Recap) -> SeasonRecapResponse:
    def character(c: Character):
        return character_response(c, recap.authors.get(c.id))

    def fight(f: season_recap.Fought | None) -> RecapFight | None:
        if f is None:
            return None
        return RecapFight(
            character=character(f.character),
            stars=f.stars,
            your_stars=f.your_stars,
            day=f.day,
        )

    def total(t: season_recap.PlayerTotal | None) -> RecapPlayerTotal | None:
        if t is None:
            return None
        return RecapPlayerTotal(
            position=t.seat.position, value=t.value, messages=t.messages
        )

    you = recap.you
    return SeasonRecapResponse(
        season=recap.season,
        players=[
            RecapPlayer(
                position=p.position,
                stats=[
                    RecapStat(
                        stat=s.stat,
                        value=s.value,
                        trophies=s.trophies,
                        champion=s.champion,
                    )
                    for s in p.stats
                ],
            )
            for p in recap.players
        ],
        you=RecapYou(
            drawings=[character(c) for c in you.drawings],
            boost_stars=you.boost_stars,
            fan=total(you.fan),
            boosts_given=you.boosts_given,
            favourite=total(you.favourite),
            top=[
                RecapBoosted(
                    character=character(b.character),
                    stars=b.stars,
                    possible=b.possible,
                )
                for b in you.top
            ],
            best_win=fight(you.best_win),
            nemesis=fight(you.nemesis),
            hurrier=total(you.hurrier),
        ),
    )
