"""A finished season's recap, see `app.season_recap`."""

from fastapi import APIRouter, HTTPException, status
from sqlalchemy.orm import Session

from app import campaign_worlds, days, finale, season_recap, speed
from app.auth import CurrentPlayer
from app.deps import Code, DbSession, running_game
from app.models import Character
from app.responses import character_response
from app.schemas import (
    RecapCard,
    RecapHighlight,
    RecapPlayer,
    RecapStat,
    RecapWeek,
    SeasonRecapResponse,
)

router = APIRouter(prefix="/servers", tags=["seasons"])


@router.get("/{code}/seasons/{season}/recap", response_model=SeasonRecapResponse)
def get_season_recap(
    code: Code, season: int, player: CurrentPlayer, session: DbSession
) -> SeasonRecapResponse:
    """`season`'s recap, from the first day of the next season on: each of
    its weeks' weekly heroes, Arena winners and campaign bosses (its last
    weeks' as they come), every player's season totals of the week stats with
    their trophies and the season champions, and its highlights. Speed mode
    sessions have no seasons."""
    server, _ = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_404_NOT_FOUND, detail="Speed mode has no seasons"
        )
    if not season_recap.is_open(server, season, days.current_day(server)):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail=f"Season {season}'s recap opens when season {season + 1} starts",
        )
    finale.settle(session, server)
    campaign_worlds.settle(session, server)
    recap = season_recap.recap(session, server, season)
    # Keeps the Addict streaks it worked out (`app.player_stats`).
    session.commit()
    return _response(session, recap)


def _response(session: Session, recap: season_recap.Recap) -> SeasonRecapResponse:
    def card(
        c: Character,
        place: int | None = None,
        stars: int | None = None,
        stage: str | None = None,
    ) -> RecapCard:
        return RecapCard(
            character=character_response(c, recap.authors.get(c.id)),
            place=place,
            stars=stars,
            stage=stage,
        )

    def highlight(h: season_recap.Highlight | None) -> RecapHighlight | None:
        return (
            None if h is None else RecapHighlight(card=card(h.character), value=h.value)
        )

    return SeasonRecapResponse(
        season=recap.season,
        weeks=[
            RecapWeek(
                week=w.week,
                day=w.day,
                heroes=[card(h.character, h.place, h.stars) for h in w.heroes],
                arena=[card(h.character, h.place) for h in w.arena],
                world=w.world,
                bosses=[
                    card(b.character, stars=b.stars, stage=b.stage) for b in w.bosses
                ],
            )
            for w in recap.weeks
        ],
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
        most_boosted=highlight(recap.most_boosted),
        most_wins=highlight(recap.most_wins),
    )
