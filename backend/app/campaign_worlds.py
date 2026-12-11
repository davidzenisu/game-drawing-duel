"""Campaign worlds in the database (`app.campaign`): one per week, generated
once the Arena of its challengers is decided (`app.arena.settle`), frozen
with its challengers' stars and ratings and its win rates. Generating one
marks what it made of each of its challengers in its rarity
(`campaign.Role`, `Character.rarity`)."""

import dataclasses
import uuid

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import arena, campaign, days, finale, pulls, speed, win_rates
from app.models import ArenaHero, CampaignWorld, Character, Server


def snapshot(
    session: Session, server: Server, week: int
) -> tuple[list[campaign.Foe], list[campaign.WinRate]]:
    """The challengers of `week` a world fights (its weekly heroes and
    Arena winners left out), with their stars, Arena ratings and Arena stars
    by rank among them (`campaign.arena_stars`), and the win
    rates its Arena gave (the ones of the week after its votes)."""
    heroes = finale.heroes_of(session, server, week)
    winners = arena.winners_of(session, server, week)
    crowned = set(heroes) | {w.character_id for w in winners}
    ratings = {
        s.challenger.id: s.rating
        for s in arena.ranking(session, server, week, winners)
        if s.qualified
    }
    foes = [
        campaign.Foe(
            id=str(r.challenger.id),
            subject=str(r.challenger.subject_seat_id),
            theme=r.challenger.theme or campaign.THEME_ORDER[0].value,
            stars=r.stars,
            rating=ratings.get(r.challenger.id),
        )
        for r in finale.ranking(session, server, week)
        if r.challenger.id not in crowned
    ]
    stars = campaign.arena_stars([f.rating for f in foes])
    foes = [dataclasses.replace(f, arena_stars=s) for f, s in zip(foes, stars)]
    rates = [
        campaign.WinRate(
            player=str(r.player),
            against=str(r.against),
            matchups=r.matchups,
            wins=r.wins,
            voters=r.voters,
        )
        for r in win_rates.records(session, server, arena.ends_on(week) + 1)
    ]
    return foes, rates


def fight_themes(server: Server, week: int) -> list[str]:
    """The themes of the days of `week` (its last day) that had fights: all
    seven, but the first week's start on day 4 (the first prompts' fights)
    and may start before day 1, so it has fewer."""
    first = max(week - 6, 1 + days.FIGHT_DAY_OFFSET)
    return [days.theme_of(server, d).value for d in range(first, week + 1)]


def generate(session: Session, server: Server, week: int) -> CampaignWorld:
    """The world of `week`, generated now (not saved): a stage for each day
    its week had fights."""
    foes, rates = snapshot(session, server, week)
    world = campaign.generate(
        foes, rates, seed=f"{server.id}:{week}", themes=fight_themes(server, week)
    )
    return CampaignWorld(
        server_id=server.id,
        week=week,
        name=world.name,
        data={
            "stages": [campaign.stage_data(s) for s in world.stages],
            "foes": {
                f.id: {
                    "subject": f.subject,
                    "theme": f.theme,
                    "stars": f.stars,
                    "rating": f.rating,
                    "arena_stars": f.arena_stars,
                }
                for f in foes
            },
            "win_rates": [
                {
                    "player": r.player,
                    "against": r.against,
                    "matchups": r.matchups,
                    "wins": r.wins,
                    "voters": r.voters,
                }
                for r in rates
            ],
        },
    )


def settle(session: Session, server: Server) -> None:
    """Generates the world of every decided Arena that has none yet.
    Commits. Speed mode sessions have no weeks."""
    if speed.is_speed(server):
        return
    decided = set(
        session.scalars(select(ArenaHero.week).where(ArenaHero.server_id == server.id))
    )
    generated = set(
        session.scalars(
            select(CampaignWorld.week).where(CampaignWorld.server_id == server.id)
        )
    )
    worlds = [generate(session, server, week) for week in sorted(decided - generated)]
    if not worlds:
        return
    session.add_all(worlds)
    for world in worlds:
        mark_roles(session, world)
    try:
        session.commit()
    except IntegrityError:
        session.rollback()  # Someone else generated them at the same time.


def mark_roles(session: Session, world: CampaignWorld) -> None:
    """Marks each of `world`'s challengers with its role (`campaign.roles`):
    boss, enemy or dud, in its rarity, in place of the hero it was saved as
    (`rules.CHALLENGER_RARITY`). Never a character of the gacha pool, whose
    rarity is real (`pulls.in_pool`): a world has none. Doesn't commit."""
    by_role: dict[campaign.Role, list[uuid.UUID]] = {}
    for id, role in campaign.roles(world.data).items():
        by_role.setdefault(role, []).append(uuid.UUID(id))
    for role, ids in by_role.items():
        session.execute(
            update(Character)
            .where(
                Character.server_id == world.server_id,
                Character.id.in_(ids),
                ~pulls.in_pool(),
            )
            .values(rarity=role.value)
            .execution_options(synchronize_session=False)
        )


def worlds(session: Session, server: Server) -> list[CampaignWorld]:
    """The server's worlds, newest first."""
    return list(
        session.scalars(
            select(CampaignWorld)
            .where(CampaignWorld.server_id == server.id)
            .order_by(CampaignWorld.week.desc())
        )
    )


def foes_of(world: CampaignWorld) -> dict[str, campaign.Foe]:
    return {
        id: campaign.Foe(
            id=id,
            subject=f["subject"],
            theme=f["theme"],
            stars=f["stars"],
            rating=f["rating"],
            # Worlds generated before #509 have none: their stars came from
            # the share of the Arena's votes.
            arena_stars=f["arena_stars"]
            if "arena_stars" in f
            else campaign.legacy_arena_stars(f["rating"]),
        )
        for id, f in world.data["foes"].items()
    }


def rates_of(world: CampaignWorld) -> list[campaign.WinRate]:
    return [campaign.WinRate(**r) for r in world.data["win_rates"]]


def stages_of(world: CampaignWorld) -> list[campaign.Stage]:
    return [campaign.stage_from(s) for s in world.data["stages"]]


def character_ids(world: CampaignWorld) -> list[uuid.UUID]:
    return [uuid.UUID(id) for id in world.data["foes"]]
