"""Responses built from models that several routers send."""

import uuid
from collections import defaultdict
from typing import Literal

from sqlalchemy import select
from sqlalchemy.orm import Session, load_only

from app import boost_balance, days, fights, finale, pulls, rules, speed, stars
from app.models import (
    Boost,
    Character,
    Fight,
    Player,
    Server,
    ServerSeat,
    WeeklyHero,
)
from app.schemas import (
    BoostBalanceResponse,
    CharacterResponse,
    FighterResponse,
    FightResponse,
    GachaResponse,
    OutcomeResponse,
    RankedBoost,
    RankedChallenger,
    RankedFight,
    SeatResponse,
    ServerResponse,
)


def character_response(
    character: Character, author: tuple[int | None, bool] | None = None
) -> CharacterResponse:
    """`author`: who wrote its prompt and whether a premade title stood in,
    from `app.days.prompt_authors`, where the response shows it."""
    position, premade = author or (None, False)
    return CharacterResponse(
        id=character.id,
        title=character.title,
        rarity=rules.card_rarity(character.rarity),
        prompt=character.prompt,
        artist_position=character.artist.position,
        subject_position=character.subject.position,
        day=character.day,
        theme=character.theme,
        prompt_author_position=position,
        default_prompt=premade,
    )


def balance_response(
    balance: boost_balance.Balance | None,
) -> BoostBalanceResponse | None:
    if balance is None:
        return None
    return BoostBalanceResponse(
        from_day=balance.from_day,
        to_day=balance.to_day,
        fights=balance.fights,
        hero_wins=balance.hero_wins,
        min_fights=rules.BOOST_BALANCE_MIN_FIGHTS,
        previous_stars=balance.previous_stars,
        step=balance.step,
        stars=balance.stars,
    )


def phase(
    server: Server,
) -> Literal["lobby", "setup", "running", "finished", "cancelled"]:
    if server.cancelled_at is not None:
        return "cancelled"
    if server.launched_at is not None:
        if speed.is_speed(server) and speed.clock(server).over:
            return "finished"
        return "running"
    return "lobby" if server.setup_started_at is None else "setup"


def server_response(
    server: Server, player: Player, *, waiting_on_you: bool = False
) -> ServerResponse:
    your_seat = next((s for s in server.seats if s.player_id == player.id), None)
    return ServerResponse(
        code=server.code,
        created_at=server.created_at,
        mode=server.mode,
        is_test=server.is_test,
        is_admin=server.admin_id == player.id,
        phase=phase(server),
        cancelled_by=server.cancelled_by,
        setup_ends_at=speed.setup_ends_at(server),
        your_position=your_seat.position if your_seat else None,
        waiting_on_you=waiting_on_you,
        seats=[
            SeatResponse(
                position=s.position,
                name=s.name,
                joined=s.player_id is not None,
                setup_done=s.setup_done_at is not None,
            )
            for s in server.seats
        ],
    )


def ranked_challengers(
    session: Session,
    server: Server,
    ranked: list[finale.Ranked],
    heroes: dict[uuid.UUID, WeeklyHero],
) -> list[RankedChallenger]:
    """`ranked`, a week's ranking (or part of it) in order, with their
    details: who wrote their prompts, their boosts and their fights; the
    weekly `heroes` with the places they were crowned with."""
    positions = {s.id: s.position for s in server.seats}
    boosts: dict[uuid.UUID, list[Boost]] = defaultdict(list)
    for boost in session.scalars(
        select(Boost)
        .where(Boost.challenger_id.in_([r.challenger.id for r in ranked]))
        .order_by(Boost.by_chance, Boost.boosted_at)
        .options(
            load_only(
                Boost.challenger_id,
                Boost.booster_seat_id,
                Boost.stars,
                Boost.by_chance,
            )
        )
    ):
        boosts[boost.challenger_id].append(boost)

    authors = days.prompt_authors(session, server, [r.challenger for r in ranked])
    entries = []
    for place, r in enumerate(ranked, 1):
        author, premade = authors[r.challenger.id]
        hero = heroes.get(r.challenger.id)
        entries.append(
            RankedChallenger(
                character=character_response(r.challenger),
                stars=r.stars,
                place=place if hero is None else hero.place,
                artist_boost_stars=r.artist_boost_stars,
                hero_rarity=None if hero is None else hero.rarity,
                fights=r.fights,
                wins=r.wins,
                prompt_author_position=author,
                default_prompt=premade,
                boosts=[
                    RankedBoost(
                        booster_position=positions[b.booster_seat_id],
                        stars=b.stars,
                        by_chance=b.by_chance,
                    )
                    for b in boosts[r.challenger.id]
                    if b.stars > 0
                ],
                fought_by=[
                    RankedFight(player_position=positions[seat], challenger_won=won)
                    for seat, won in r.against
                ],
            )
        )
    return entries


def fight_response(session: Session, server: Server, fight: Fight) -> FightResponse:
    """A fight as replays show it, with the stars that decided it."""
    positions = {s.id: s.position for s in server.seats}
    result = fights.outcome(session, fight)
    return FightResponse(
        id=fight.id,
        day=fight.day,
        owner_position=positions[fight.owner_seat_id],
        challenger=character_response(fight.challenger),
        fighters=[
            FighterResponse(
                character=character_response(f.character),
                upgrades=f.upgrades.split(",") if f.upgrades else [],
                element=f.element,
                extra_stars=f.extra_stars,
            )
            for f in fight.fighters
        ],
        by_chance=fight.by_chance,
        surrendered=fight.surrendered,
        unwinnable=fights.unwinnable(fight),
        one_more=fight.one_more,
        held=fight.held,
        forfeited=fight.forfeited,
        outcome=OutcomeResponse(
            fighter_stars=result.fighter_stars,
            boost_stars=result.boosts,
            challenger_stars=result.challenger_stars,
            fighter_extra_stars=result.fighter_extra_stars,
            challenger_extra_stars=result.challenger_extra_stars,
            fighters_win=result.fighters_win,
            victory_stars=result.victory_stars,
        ),
    )


def gacha_response(session: Session, seat: ServerSeat) -> GachaResponse:
    """Your pulls, pity progress, stars and the rate-up characters: from
    `GET /gacha`, and with the actions that change them, so the app needs
    no second request."""
    # A week's hero joins the pool, and the rate-up, once its finale is over.
    finale.settle(session, seat.server)
    state = pulls.gacha_state(session, seat.id)
    balance = stars.balance(session, seat.id)
    choice = pulls.standard_rate_up_choice(session, seat)
    return GachaResponse(
        tickets=pulls.tickets(session, seat.id),
        total_pulls=state.total_pulls,
        pulls_until_legend=state.pulls_until_legend,
        beginner_pulls_left=state.beginner_pulls_left,
        rate_up=sorted(pulls.rate_up(session, seat.server_id)),
        arena_rate_up=sorted(pulls.arena_rate_up(session, seat.server_id)),
        standard_rate_up=choice.character_id if choice and not choice.pulled else None,
        standard_rate_up_pulled=choice.character_id
        if choice and choice.pulled
        else None,
        # Once, never in speed mode.
        can_choose_standard_rate_up=choice is None and not speed.is_speed(seat.server),
        stars=balance,
        victory_stars=balance,
    )
