"""The campaign (`app.campaign`): every finished week's world with your
progress, a stage's next fight, and a retry. A stage's first clear gives
its pull, and each medal its stars, once: grants named after the stage
(`campaign:<week>:<stage>:pull:<n>`, `campaign:<week>:<stage>:<medal>`), so a stage
cleared again after its progress was reset gives nothing twice."""

import uuid

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import (
    arena,
    campaign,
    campaign_worlds,
    fights,
    finale,
    pulls,
    speed,
    stars,
    upgrades,
)
from app.auth import CurrentPlayer
from app.deps import Code, DbSession, running_game
from app.models import (
    CampaignProgress,
    CampaignWorld,
    Character,
    PullGrant,
    Server,
    ServerSeat,
)
from app.responses import character_response, ranked_challengers
from app.rules import Rarity, win_rate_wins_needed
from app.schemas import (
    CampaignChallenger,
    CampaignFighter,
    CampaignFightResponse,
    CampaignFightResult,
    CampaignFightSubmit,
    CampaignResponse,
    CampaignStageResponse,
    CampaignWorldResponse,
    WinRate,
)

router = APIRouter(prefix="/servers", tags=["campaign"])


def _game(
    session: Session, code: str, player_id: uuid.UUID
) -> tuple[Server, ServerSeat]:
    server, seat = running_game(session, code, player_id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Speed mode has no campaign"
        )
    # Worlds are generated once their Arena is decided. The daily settle
    # does it, but only once a day, so a world whose Arena was decided
    # before it could be (a server that settled the day before the campaign
    # came) is generated here.
    finale.settle(session, server)
    campaign_worlds.settle(session, server)
    return server, seat


def _progress(
    session: Session, world: CampaignWorld, seat: ServerSeat
) -> dict[int, CampaignProgress]:
    return {
        p.stage: p
        for p in session.scalars(
            select(CampaignProgress).where(
                CampaignProgress.world_id == world.id,
                CampaignProgress.seat_id == seat.id,
            )
        )
    }


def _heroes(
    characters: dict[uuid.UUID, Character], ids: list[str]
) -> list[campaign.Hero]:
    return [
        campaign.Hero(
            id=id,
            subject=str(characters[uuid.UUID(id)].subject_seat_id),
            rarity=Rarity(characters[uuid.UUID(id)].rarity),
        )
        for id in ids
    ]


def _fight_response(
    world: CampaignWorld,
    stage: campaign.Stage,
    index: int,
    record: dict,
    characters: dict[uuid.UUID, Character],
) -> CampaignFightResponse:
    foes = campaign_worlds.foes_of(world)
    fight_foes = [foes[id] for id in stage.fights[index]]
    ability = stage.ability if index == len(stage.fights) - 1 else None
    result = campaign.fight(
        fight_foes,
        _heroes(characters, record["heroes"]),
        campaign_worlds.rates_of(world),
        ability,
    )
    return CampaignFightResponse(
        challenger_ids=[uuid.UUID(f.id) for f in fight_foes],
        fighters=[
            CampaignFighter(
                character=character_response(characters[uuid.UUID(id)]),
                upgrades=record["upgrades"].get(id, []),
                element=record["elements"].get(id),
                extra_stars=result.fighter_extra[i],
                ability_stars=result.fighter_ability[i],
            )
            for i, id in enumerate(record["heroes"])
        ],
        challenger_extra_stars=result.challenger_extra,
        boss_ability_stars=result.boss_ability,
        fighters_win=result.fighters_win,
    )


def _characters(session: Session, ids: set[uuid.UUID]) -> dict[uuid.UUID, Character]:
    return {c.id: c for c in fights.characters(session, list(ids))}


def _world_response(
    session: Session, server: Server, world: CampaignWorld, seat: ServerSeat
) -> CampaignWorldResponse:
    progress = _progress(session, world, seat)
    stages = campaign_worlds.stages_of(world)
    foes = campaign_worlds.foes_of(world)
    ranked = [
        r
        for r in finale.ranking(session, server, world.week)
        if str(r.challenger.id) in foes
    ]
    hero_ids = {
        uuid.UUID(id)
        for p in progress.values()
        for record in p.attempt
        for id in record["heroes"]
    }
    characters = _characters(session, hero_ids)
    positions = {str(s.id): s.position for s in server.seats}
    winners = arena.winners_of(session, server, world.week)
    return CampaignWorldResponse(
        week=world.week,
        name=world.name,
        presenter=character_response(winners[0].character) if winners else None,
        challengers=[
            CampaignChallenger(
                ranked=entry,
                rating=foes[str(entry.character.id)].rating,
                arena_stars=foes[str(entry.character.id)].arena_stars,
            )
            for entry in ranked_challengers(session, server, ranked, {})
        ],
        win_rates=[
            WinRate(
                player_position=positions[r.player],
                against_position=positions[r.against],
                matchups=r.matchups,
                wins=r.wins,
                voters=r.voters,
                wins_needed=win_rate_wins_needed(r.matchups),
                extra_stars=r.extra_stars,
            )
            for r in campaign_worlds.rates_of(world)
            if r.player in positions and r.against in positions
        ],
        stages=[
            CampaignStageResponse(
                number=stage.number,
                theme=stage.theme,
                name=stage.name,
                fights=[[uuid.UUID(id) for id in fight] for fight in stage.fights],
                gallery=[uuid.UUID(id) for id in stage.gallery],
                ability=stage.ability.value,
                twist=stage.twist.value,
                hero_par=stage.hero_par,
                cleared=stage.number in progress and progress[stage.number].cleared,
                medals=list(progress[stage.number].medals)
                if stage.number in progress
                else [],
                attempt=[
                    _fight_response(world, stage, i, record, characters)
                    for i, record in enumerate(progress[stage.number].attempt)
                ]
                if stage.number in progress
                else [],
            )
            for stage in stages
        ],
    )


def _world(session: Session, server: Server, week: int) -> CampaignWorld:
    world = session.scalar(
        select(CampaignWorld).where(
            CampaignWorld.server_id == server.id, CampaignWorld.week == week
        )
    )
    if world is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such world")
    return world


def _stage(world: CampaignWorld, number: int) -> campaign.Stage:
    stages = campaign_worlds.stages_of(world)
    if not 1 <= number <= len(stages):
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such stage")
    return stages[number - 1]


@router.get("/{code}/campaign", response_model=CampaignResponse)
def get_campaign(
    code: Code, player: CurrentPlayer, session: DbSession
) -> CampaignResponse:
    """Every finished week's world whose Arena is decided, newest first,
    with your progress."""
    server, seat = _game(session, code, player.id)
    return CampaignResponse(
        worlds=[
            _world_response(session, server, w, seat)
            for w in campaign_worlds.worlds(session, server)
        ]
    )


def _reward(
    session: Session,
    seat: ServerSeat,
    week: int,
    number: int,
    stage_pulls: int,
    medals: list[str],
) -> None:
    """Gives a clear's pulls and its new medals' stars, unless the stage
    already gave them (its progress reset since)."""
    stage = f"campaign:{week}:{number}"
    pull_reasons = [f"{stage}:pull:{n}" for n in range(1, stage_pulls + 1)]
    given = set(
        session.scalars(
            select(PullGrant.reason).where(
                PullGrant.seat_id == seat.id, PullGrant.reason.in_(pull_reasons)
            )
        )
    )
    session.add_all(
        PullGrant(seat_id=seat.id, reason=reason)
        for reason in pull_reasons
        if reason not in given
    )
    reasons = {f"{stage}:{m}": campaign.Medal(m).stars for m in medals}
    already = stars.granted(session, seat.id, list(reasons))
    session.add_all(
        stars.grant(seat.id, reason, count)
        for reason, count in reasons.items()
        if reason not in already
    )


@router.post(
    "/{code}/campaign/{week}/stages/{number}/fights", response_model=CampaignFightResult
)
def fight(
    code: Code,
    week: int,
    number: int,
    body: CampaignFightSubmit,
    player: CurrentPlayer,
    session: DbSession,
) -> CampaignFightResult:
    """Fights the next fight of a stage with fighters you own, the first of
    a new attempt when none is running. A stage opens once the one before
    it is cleared; clearing it ends the attempt."""
    server, seat = _game(session, code, player.id)
    world = _world(session, server, week)
    stage = _stage(world, number)
    progress = _progress(session, world, seat)
    if number > 1 and not (number - 1 in progress and progress[number - 1].cleared):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Clear the stage before it first"
        )
    current = progress.get(number) or CampaignProgress(
        world_id=world.id,
        seat_id=seat.id,
        stage=number,
        cleared=False,
        medals=[],
        attempt=[],
    )
    ids = [str(i) for i in body.fighter_ids]
    owned = fights.owned_characters(
        session, seat, list(dict.fromkeys(body.fighter_ids))
    )
    if owned is None:
        raise HTTPException(status.HTTP_409_CONFLICT, detail="Pick characters you own")
    characters = {c.id: c for c in owned} | _characters(
        session, {uuid.UUID(id) for r in current.attempt for id in r["heroes"]}
    )
    heroes = _heroes(characters, ids)
    used = {id for r in current.attempt for id in r["heroes"]}
    foes = campaign_worlds.foes_of(world)
    upcoming = stage.fights[len(current.attempt) :][:1]
    challengers = {foes[id].subject for fight in upcoming for id in fight}
    if problem := campaign.problem(
        stage, current.attempt, used, heroes, challengers
    ):
        raise HTTPException(status.HTTP_409_CONFLICT, detail=problem)
    index = len(current.attempt)
    rates = campaign_worlds.rates_of(world)
    last = index == len(stage.fights) - 1
    result = campaign.fight(
        [foes[id] for id in stage.fights[index]],
        heroes,
        rates,
        stage.ability if last else None,
    )
    unlocked = upgrades.unlocked(session, seat.id)
    record = {
        "heroes": ids,
        "won": result.fighters_win,
        "upgrades": {id: [str(e) for e in unlocked[uuid.UUID(id)].shown] for id in ids},
        "elements": {
            id: str(unlocked[uuid.UUID(id)].element)
            for id in ids
            if unlocked[uuid.UUID(id)].element
        },
    }
    attempt = [*current.attempt, record]
    response = _fight_response(world, stage, index, record, characters)
    cleared = result.fighters_win and last
    medals: list[str] = []
    stage_pulls = 0
    if cleared:
        played = [
            (
                [foes[id] for id in stage.fights[i]],
                _heroes(characters, r["heroes"]),
                campaign.fight(
                    [foes[id] for id in stage.fights[i]],
                    _heroes(characters, r["heroes"]),
                    rates,
                    stage.ability if i == len(stage.fights) - 1 else None,
                ),
            )
            for i, r in enumerate(attempt)
        ]
        earned = campaign.medals(stage, played)
        medals = sorted(m.value for m in earned if m.value not in current.medals)
        stage_pulls = 0 if current.cleared else campaign.STAGE_PULLS
        _reward(session, seat, world.week, stage.number, stage_pulls, medals)
        current.cleared = True
        current.medals = sorted({*current.medals, *medals})
        current.attempt = []
    else:
        current.attempt = attempt
    session.add(current)
    try:
        session.commit()
    except IntegrityError:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Fought at the same time"
        ) from None
    return CampaignFightResult(
        world=_world_response(session, server, world, seat),
        fight=response,
        cleared=cleared,
        pulls=stage_pulls,
        medals=medals,
        tickets=pulls.tickets(session, seat.id),
        stars=stars.balance(session, seat.id),
    )


@router.post(
    "/{code}/campaign/{week}/stages/{number}/retry",
    response_model=CampaignWorldResponse,
)
def retry(
    code: Code, week: int, number: int, player: CurrentPlayer, session: DbSession
) -> CampaignWorldResponse:
    """Ends the current attempt at a stage, so the next one starts with
    every hero back."""
    server, seat = _game(session, code, player.id)
    world = _world(session, server, week)
    _stage(world, number)
    current = _progress(session, world, seat).get(number)
    if current is not None and current.attempt:
        current.attempt = []
        session.commit()
    return _world_response(session, server, world, seat)
