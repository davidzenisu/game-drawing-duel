"""The daily loop: today's prompt and challenger, and moving days on."""

import uuid
from datetime import timedelta
from typing import Annotated

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import and_, delete, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import (
    arena,
    boost_balance,
    day_flow,
    days,
    fights,
    finale,
    moderation,
    pulls,
    randomness,
    season_recap,
    speed,
    stars,
    win_rates,
)
from app.auth import CurrentPlayer, Reveal
from app.deps import Code, DbSession, running_game
from app.drawings import save_character
from app.models import (
    BusyStreakDay,
    ChallengerPrompt,
    Character,
    DayEnd,
    Fight,
    Hurry,
    PullGrant,
    Server,
    ServerSeat,
)
from app.responses import (
    balance_response,
    character_response,
    fight_response,
    gacha_response,
    ranked_challengers,
)
from app.routers import arena as arena_routes
from app.rules import (
    BOOST_STARS,
    CHALLENGER,
    SPEED_DAYS,
    STARS_FOR_CHALLENGER,
    STARS_FOR_LEAST_PICKED,
    STARS_FOR_PROMPT,
    WIN_RATE_CONFIDENCE,
    WIN_RATE_EXTRA_STARS,
    WIN_RATE_MATCHUPS_PER_VOTER,
    WIN_RATE_MIN_VOTERS,
    hurry_hits,
)
from app.schemas import (
    BoostStep,
    BoostSubmit,
    BoostTarget,
    ChallengerResponse,
    ChallengersCollected,
    ChallengerSubmit,
    FightDay,
    FightersSubmit,
    FightResponse,
    FightStep,
    HurrySubmit,
    IncomingHurry,
    PromptSubmit,
    PromptToDrawResponse,
    RankingResponse,
    TodayResponse,
    WeeklyHeroResponse,
    WinRate,
    WinRatesResponse,
    YourPrompt,
)
from app.storage import Files

router = APIRouter(prefix="/servers", tags=["today"])

SentDay = Annotated[
    int | None,
    Query(
        alias="day",
        description="The day of the game this was made for. Answers 412 if that "
        "day is over, instead of counting it for today. Without it, it counts "
        "for today.",
    ),
]


def _day_sent_for(
    server: Server,
    sent: int | None,
    *,
    late: timedelta = timedelta(),
    detail: str = "That day is over, a new day has started",
) -> int:
    """`days.day_sent_for`, answering 412 once that day is over: 410 is a
    cancelled server's."""
    try:
        return days.day_sent_for(server, sent, late=late)
    except days.DayOver as error:
        raise HTTPException(
            status.HTTP_412_PRECONDITION_FAILED, detail=detail
        ) from error


def _least_picked_positions(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> list[int]:
    """Who of the players `seat` can choose today earns the least-picked
    stars, by roster position."""
    seats = days.least_picked_seats(session, server, day)
    return sorted(s.position for s in server.seats if s.id in seats and s.id != seat.id)


def _today(session: Session, server: Server, seat: ServerSeat) -> TodayResponse:
    day = days.current_day(server)
    # Yesterday's boosts and fights nobody finished are needed for today's
    # fights, the results and the finale.
    fights.complete_boosts(session, server, day - 1)
    fights.complete_fights(session, server, day - 1)
    fights.decide_fights(session, server)
    finale.settle(session, server)
    written = session.scalar(
        select(ChallengerPrompt).where(
            ChallengerPrompt.author_seat_id == seat.id,
            ChallengerPrompt.day == day,
            ChallengerPrompt.premade.is_(False),
        )
    )
    to_draw = days.prompt_to_draw(session, server, day, seat)
    drawn = days.drawn_challenger(session, seat, day)
    ended = (
        session.scalars(
            select(ServerSeat.position)
            .join(DayEnd, DayEnd.seat_id == ServerSeat.id)
            .where(ServerSeat.server_id == server.id, DayEnd.day == day)
            .order_by(ServerSeat.position)
        ).all()
        if server.is_test or speed.is_speed(server)
        else []
    )
    hurry_target, hurry_message = _hurry_sent(session, server, seat, day)
    retries = stars.challenger_retries(session, seat.id, day) if to_draw else 0
    return TodayResponse(
        day=day,
        theme=days.theme_of(server, day).value,
        ends_at=speed.clock(server).ends_at if speed.is_speed(server) else None,
        prompt=YourPrompt(
            hint=days.prompt_hint(session, server, day, seat),
            theme=days.challenger_theme(server, day).value,
            subject_position=next(
                s.position for s in server.seats if s.id == written.subject_seat_id
            )
            if written
            else None,
            title=written.title if written else None,
            least_picked=_least_picked_positions(session, server, day, seat),
        )
        if days.prompts_on(server, day)
        else None,
        to_draw=None
        if to_draw is None
        else PromptToDrawResponse(
            author_position=to_draw.author.position,
            subject_position=to_draw.subject.position,
            title=to_draw.title,
            theme=to_draw.theme.value,
            hint=to_draw.hint,
            premade=to_draw.premade,
            challenger=character_response(drawn) if drawn else None,
            retries=retries,
            retry_stars=None
            if drawn or speed.is_speed(server)
            else stars.next_retry_stars(retries),
        ),
        fight=_fight_step(session, server, day, seat),
        rest_days=fights.resting(session, server, seat, day, sent_today=True),
        boost=_boost_step(session, server, day, seat),
        boost_forfeited=fights.missed_drawing(session, server, day, seat),
        results=[
            fight_response(session, server, f)
            for f in fights.fights_on(session, server, day - 1, seat)
        ],
        hurry_sent_to=hurry_target,
        hurry_message=hurry_message,
        incoming_hurries=_incoming_hurries(session, server, seat, day),
        day_ended=list(ended),
        weekly_heroes=_weekly_heroes(session, server),
        arena=arena_routes.arena_status(
            arena.state(session, server, seat, day, with_matchup=False)
        ),
        arena_heroes=arena_routes.arena_heroes(session, server),
        unseen_recaps=season_recap.unseen(session, server, seat, day),
    )


def _boost_step(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> BoostStep | None:
    targets = fights.boost_targets(session, server, day, seat)
    if not targets:
        return None
    given = fights.given_boosts(session, seat, day)
    balance = boost_balance.balance(session, server, day)
    to_give = BOOST_STARS if balance is None else balance.stars
    return BoostStep(
        targets=[
            BoostTarget(challenger=character_response(c), stars=given.get(c.id, 0))
            for c in targets
        ],
        stars=to_give,
        max_per_challenger=to_give,
        balance=balance_response(balance),
        next_week=boost_balance.next_week(server, day),
    )


def _weekly_heroes(session: Session, server: Server) -> list[WeeklyHeroResponse]:
    return [
        WeeklyHeroResponse(
            character=character_response(hero.character),
            day=hero.day,
            stars=hero.stars,
            place=hero.place,
        )
        for hero in finale.latest_heroes(session, server)
    ]


def _hurry_sent(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> tuple[int | None, str | None]:
    """Who `seat` sent `day`'s hurry to, and its message: it hits the day
    after."""
    hurry = session.scalar(
        select(Hurry).where(Hurry.sender_seat_id == seat.id, Hurry.day == day + 1)
    )
    if hurry is None:
        return None, None
    target = next(
        (s.position for s in server.seats if s.id == hurry.target_seat_id), None
    )
    return target, hurry.message


def _incoming_hurries(
    session: Session, server: Server, seat: ServerSeat, day: int
) -> list[IncomingHurry]:
    """The hurries hitting `seat`'s drawing on `day`, spread out in the
    order they were sent."""
    positions = {s.id: s.position for s in server.seats}
    hurries = session.scalars(
        select(Hurry)
        .where(Hurry.target_seat_id == seat.id, Hurry.day == day)
        .order_by(Hurry.sent_at, Hurry.id)
    ).all()
    blocked = moderation.blocked_seats(session, server, seat.player_id)
    hits = hurry_hits([hurry.at_fraction for hurry in hurries])
    return [
        IncomingHurry(
            by_position=positions[hurry.sender_seat_id],
            left_seconds=left,
            message=None if hurry.sender_seat_id in blocked else hurry.message,
        )
        for hurry, left in zip(hurries, hits, strict=True)
    ]


def _fight_step(
    session: Session, server: Server, day: int, seat: ServerSeat
) -> FightStep | None:
    challenger = fights.fight_challenger(session, server, day, seat)
    if challenger is None:
        return None
    chain = fights.chain_of(session, seat, day)
    yours = chain[0] if chain else None
    one_more = fights.one_more_challenger(session, server, day, seat)
    return FightStep(
        challenger=character_response(challenger),
        yours=None if yours is None else fight_response(session, server, yours),
        one_more_fights=[fight_response(session, server, f) for f in chain[1:]],
        one_more=None if one_more is None else character_response(one_more),
        held=any(f.held for f in chain),
        one_more_accepted=fights.one_more_accepted(chain),
    )


def _with_gacha(
    session: Session, today: TodayResponse, seat: ServerSeat
) -> TodayResponse:
    """An action that changes your pulls or stars answers with them too, so
    the app doesn't have to ask `GET /gacha` after it."""
    today.gacha = gacha_response(session, seat)
    return today


@router.get("/{code}/today", response_model=TodayResponse)
def get_today(code: Code, player: CurrentPlayer, session: DbSession) -> TodayResponse:
    """Today's day and theme, your prompt to write and your prompt to draw."""
    server, seat = running_game(session, code, player.id)
    return _today(session, server, seat)


@router.post("/{code}/today/prompt", response_model=TodayResponse)
def write_prompt(
    code: Code,
    body: PromptSubmit,
    player: CurrentPlayer,
    session: DbSession,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Step 1: chooses the person who fits today's description best (anyone
    but yourself) and writes their challenger title; the next player draws
    it tomorrow. Earns stars (`rules.STARS_FOR_PROMPT`), and more for one of
    the players the week picked least so far (`rules.STARS_FOR_LEAST_PICKED`,
    see `days.least_picked_seats`). Once a day."""
    server, seat = running_game(session, code, player.id)
    day = _day_sent_for(server, sent_day)
    if not days.prompts_on(server, day):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="No challenger prompts today"
        )
    subject = next(
        (s for s in server.seats if s.position == body.subject_position), None
    )
    if subject is None or not days.can_be_subject(seat, subject):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Choose another player of the server",
        )
    # Before adding the prompt, so the query doesn't flush it.
    least_picked = subject.id in days.least_picked_seats(session, server, day)
    session.add(
        ChallengerPrompt(
            author_seat_id=seat.id,
            day=day,
            subject_seat_id=subject.id,
            title=body.title,
            theme=days.challenger_theme(server, day).value,
            hint=days.prompt_hint(session, server, day, seat),
        )
    )
    session.add(stars.grant(seat.id, f"prompt:day-{day}", STARS_FOR_PROMPT))
    if least_picked:
        session.add(
            stars.grant(
                seat.id, f"prompt-least-picked:day-{day}", STARS_FOR_LEAST_PICKED
            )
        )
    try:
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You wrote today's prompt already"
        ) from error
    day_flow.end_speed_day_if_done(session, server)
    return _with_gacha(session, _today(session, server, seat), seat)


@router.put("/{code}/today/challenger", response_model=TodayResponse)
def draw_challenger(
    code: Code,
    body: ChallengerSubmit,
    player: CurrentPlayer,
    session: DbSession,
    files: Files,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Step 2: draws today's prompt. The challenger joins the pool as a hero
    and earns a pull and stars (`rules.STARS_FOR_CHALLENGER`). Once a day.

    One drawn for yesterday (`day`) still counts for yesterday, its prompt
    and its rewards, for a few minutes after midnight UTC
    (`days.LATE_DRAWING`)."""
    server, seat = running_game(session, code, player.id)
    day = _day_sent_for(server, sent_day, late=days.LATE_DRAWING)
    prompt = days.prompt_to_draw(session, server, day, seat)
    if prompt is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no prompt to draw today"
        )
    if days.drawn_challenger(session, seat, day) is not None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You drew today's challenger already"
        )
    character = Character(
        id=randomness.new_id(),
        server_id=server.id,
        artist=seat,
        subject=prompt.subject,
        title=prompt.title,
        rarity=CHALLENGER,
        prompt="challenger",
        day=day,
        theme=prompt.theme.value,
        prompt_id=prompt.prompt_id,
    )

    def reward() -> None:
        # Besides a won fight, the only pull to earn each day.
        session.add(PullGrant(seat_id=seat.id, reason=f"challenger:day-{day}"))
        session.add(stars.grant(seat.id, f"challenger:day-{day}", STARS_FOR_CHALLENGER))
        # Sent after its day: the streak may have counted that day as skipped
        # already, so it's worked out again.
        session.execute(
            delete(BusyStreakDay).where(
                BusyStreakDay.seat_id == seat.id, BusyStreakDay.day >= day
            )
        )

    save_character(
        session,
        files,
        server,
        character,
        body.sketch,
        kind="challenger",
        conflict="You drew today's challenger already",
        before_insert=reward,
    )
    day_flow.end_speed_day_if_done(session, server)
    return _with_gacha(session, _today(session, server, seat), seat)


@router.post("/{code}/today/challenger/retry", response_model=TodayResponse)
def retry_challenger(
    code: Code,
    player: CurrentPlayer,
    session: DbSession,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Pays the stars for drawing today's prompt again
    (`rules.CHALLENGER_RETRY_STARS`): the app throws the drawing it hasn't
    sent yet away and starts over, hurries and all. Up to three times a day,
    before the challenger is sent; not in speed mode."""
    server, seat = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There are no retries in speed mode"
        )
    day = _day_sent_for(
        server,
        sent_day,
        detail="A new day has started: you can't draw this one again, but you can "
        "still send it for a few minutes",
    )
    if days.prompt_to_draw(session, server, day, seat) is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no prompt to draw today"
        )
    pulls.lock(session, seat.id)
    if days.drawn_challenger(session, seat, day) is not None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You drew today's challenger already"
        )
    try:
        stars.pay_challenger_retry(session, seat.id, day)
    except stars.CantRetry as error:
        session.rollback()
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    session.commit()
    return _with_gacha(session, _today(session, server, seat), seat)


def _fighters(
    session: Session,
    server: Server,
    seat: ServerSeat,
    day: int,
    challenger: Character,
    body: FightersSubmit,
) -> list[Character]:
    """The fighters of `body`, if `seat` may send them against `challenger`:
    their own, each once, not resting, of different players, none the
    challenger's."""
    if len(set(body.character_ids)) != len(body.character_ids):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Pick every fighter once"
        )
    fighters = fights.owned_characters(session, seat, body.character_ids)
    if fighters is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You can only send your own characters"
        )
    resting = fights.resting(session, server, seat, day, sent_today=True)
    if resting.keys() & set(body.character_ids):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail="A character rests for a few days after a fight",
        )
    if len({f.subject_seat_id for f in fighters}) < len(fighters):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Pick fighters of different players",
        )
    if any(f.subject_seat_id == challenger.subject_seat_id for f in fighters):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="Pick fighters of other players than the challenger's",
        )
    return fighters


@router.put("/{code}/today/fighters", response_model=TodayResponse)
def pick_fighters(
    code: Code,
    body: FightersSubmit,
    player: CurrentPlayer,
    session: DbSession,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Step 4: sends up to four of your characters against today's
    challenger, boosted yesterday, each portraying a different player, none
    of them the challenger's. The stars decide right away: a win earns
    a pull (`fight:day-N`), or in speed mode one per challenger star
    (`fight:day-N:1`, …), and its victory stars (`rules.victory_stars`).
    Once a day, with characters that don't rest after a fight
    (`rules.REST_DAYS`). Outside speed mode, a win's rewards are held while
    One more is offered (`fights.hold_win`)."""
    server, seat = running_game(session, code, player.id)
    day = _day_sent_for(server, sent_day)
    fights.complete_boosts(session, server, day - 1)
    # Last week's fights give this week's win rates.
    fights.complete_fights(session, server, day - 1)
    challenger = fights.fight_challenger(session, server, day, seat)
    if challenger is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no challenger to fight today"
        )
    if fights.fight_of(session, seat, day) is not None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You picked today's fighters already"
        )
    fighters = _fighters(session, server, seat, day, challenger, body)
    fight = fights.new_fight(session, seat, day, challenger, fighters)
    try:
        if fight.fighters_win:
            fights.hold_win(session, server, seat, fight)
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You picked today's fighters already"
        ) from error
    day_flow.end_speed_day_if_done(session, server)
    return _with_gacha(session, _today(session, server, seat), seat)


@router.post("/{code}/today/surrender", response_model=TodayResponse)
def surrender(
    code: Code, player: CurrentPlayer, session: DbSession, sent_day: SentDay = None
) -> TodayResponse:
    """Step 4, giving up: instead of picking fighters, gives up today's fight
    against a challenger you think can't be won. It counts as a loss, and
    the challenger's artist gets its stars as from any fight it won. Against
    an unwinnable challenger (`rules.unwinnable`: 16 stars or more, its own
    and boost stars), it still earns the pull a win earns, without the
    stars. The challenger's stars stay secret until then, so it can be
    pressed against any challenger. Once a day, instead of picking fighters;
    not in speed mode."""
    server, seat = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no giving up in speed mode"
        )
    day = _day_sent_for(server, sent_day)
    fights.complete_boosts(session, server, day - 1)
    fights.complete_fights(session, server, day - 1)
    challenger = fights.fight_challenger(session, server, day, seat)
    if challenger is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no challenger to fight today"
        )
    fight = fights.surrender(session, seat, day, challenger)
    if fights.unwinnable(fight):
        session.add_all(
            PullGrant(seat_id=seat.id, reason=reason)
            for reason in fights.win_rewards(server, day, fight)
        )
    try:
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You picked today's fighters already"
        ) from error
    return _with_gacha(session, _today(session, server, seat), seat)


@router.put("/{code}/today/one-more", response_model=TodayResponse)
def fight_one_more(
    code: Code,
    body: FightersSubmit,
    player: CurrentPlayer,
    session: DbSession,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Step 4, double or nothing: fights the accepted One more, like
    `PUT .../today/fighters`. A win's rewards are held with the chain's; a
    loss loses them all and turns its wins into losses."""
    server, seat = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no One more in speed mode"
        )
    day = _day_sent_for(server, sent_day)
    fights.complete_boosts(session, server, day - 1)
    fights.complete_fights(session, server, day - 1)
    challenger = fights.one_more_challenger(session, server, day, seat)
    if challenger is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="There's no One more to fight"
        )
    fighters = _fighters(session, server, seat, day, challenger, body)
    chain = fights.chain_of(session, seat, day)
    if not fights.one_more_accepted(chain):
        raise HTTPException(status.HTTP_409_CONFLICT, detail="Accept One more first")
    chain[-1].chain_status = fights.HELD
    fight = fights.new_fight(
        session, seat, day, challenger, fighters, one_more=len(chain)
    )
    try:
        if fight.fighters_win:
            fights.hold_win(session, server, seat, fight)
        else:
            fights.forfeit_chain(session, seat, day)
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You fought this One more already"
        ) from error
    return _with_gacha(session, _today(session, server, seat), seat)


@router.post("/{code}/today/one-more/accept", response_model=TodayResponse)
def accept_one_more(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TodayResponse:
    """Step 4: accepts the One more offered. It must be fought now: leaving
    it (`.../one-more/abandon`, or the day ending) loses the held rewards."""
    server, seat = running_game(session, code, player.id)
    day = days.current_day(server)
    chain = fights.chain_of(session, seat, day)
    if not fights.one_more_accepted(chain):
        if not fights.accept_one_more(session, server, seat, day):
            raise HTTPException(
                status.HTTP_409_CONFLICT, detail="There's no One more to fight"
            )
        session.commit()
    return _today(session, server, seat)


@router.post("/{code}/today/one-more/abandon", response_model=TodayResponse)
def abandon_one_more(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TodayResponse:
    """Step 4: leaves the accepted One more unfought: the held rewards are
    lost."""
    server, seat = running_game(session, code, player.id)
    if fights.abandon_one_more(session, seat, days.current_day(server)):
        session.commit()
    return _today(session, server, seat)


@router.post("/{code}/today/one-more/decline", response_model=TodayResponse)
def decline_one_more(
    code: Code, player: CurrentPlayer, session: DbSession
) -> TodayResponse:
    """Step 4: stops without (another) One more: pays the held rewards."""
    server, seat = running_game(session, code, player.id)
    day = days.current_day(server)
    if fights.one_more_accepted(fights.chain_of(session, seat, day)):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail="Fight the One more you accepted, or leave it",
        )
    try:
        if fights.pay_held(session, server, seat, day):
            session.commit()
    except IntegrityError:
        session.rollback()  # Paid at the same time elsewhere.
    return _with_gacha(session, _today(session, server, seat), seat)


@router.put("/{code}/today/boosts", response_model=TodayResponse)
def boost(
    code: Code,
    body: BoostSubmit,
    player: CurrentPlayer,
    session: DbSession,
    sent_day: SentDay = None,
) -> TodayResponse:
    """Step 3: spreads your boost stars across today's challengers to boost,
    replacing the ones you gave today. Once the day is over, chance spreads
    the stars you left."""
    server, seat = running_game(session, code, player.id)
    day = _day_sent_for(server, sent_day)
    # The fights of the week before give the boost stars (`app.boost_balance`).
    fights.complete_boosts(session, server, day - 1)
    fights.complete_fights(session, server, day - 1)
    given = {b.challenger_id: b.stars for b in body.boosts}
    if len(given) != len(body.boosts):
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, detail="Boost every challenger once"
        )
    try:
        fights.set_boosts(session, server, day, seat, given)
    except fights.InvalidBoost as error:
        raise HTTPException(status.HTTP_409_CONFLICT, detail=str(error)) from error
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Your boosts changed at the same time"
        ) from error
    day_flow.end_speed_day_if_done(session, server)
    return _today(session, server, seat)


@router.post("/{code}/today/hurry", response_model=TodayResponse)
def send_hurry(
    code: Code, body: HurrySubmit, player: CurrentPlayer, session: DbSession
) -> TodayResponse:
    """Sends today's free hurry: it cuts the target's challenger drawing time
    tomorrow at a random moment, which they find out while drawing. Once a
    day, on the days before a drawing day."""
    server, seat = running_game(session, code, player.id)
    hits_on = days.current_day(server) + 1
    if not days.draws_on(server, hits_on) or (
        speed.is_speed(server) and speed.clock(server).over
    ):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Nobody draws a challenger tomorrow"
        )
    target = next(
        (s for s in days.active_seats(server) if s.position == body.target_position),
        None,
    )
    if target is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such player")
    if target.id == seat.id:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT, detail="You can't hurry yourself"
        )
    session.add(
        Hurry(
            sender_seat_id=seat.id,
            target_seat_id=target.id,
            day=hits_on,
            at_fraction=randomness.rng().random(),
            message=body.message or None,
        )
    )
    try:
        session.commit()
    except IntegrityError as error:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="You sent today's hurry already"
        ) from error
    return _today(session, server, seat)


def _day_controls(server: Server) -> None:
    if not (server.is_test or speed.is_speed(server)):
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail="Only test sessions and speed mode move on before midnight UTC",
        )


@router.post("/{code}/today/end", response_model=TodayResponse)
def end_day(code: Code, player: CurrentPlayer, session: DbSession) -> TodayResponse:
    """Test sessions and speed mode: you're done for today. Once everyone
    is, the next day starts."""
    server, seat = running_game(session, code, player.id)
    _day_controls(server)
    day_flow.end_day(session, server, seat)
    return _today(session, server, seat)


@router.post("/{code}/days/next", response_model=TodayResponse)
def next_day(code: Code, player: CurrentPlayer, session: DbSession) -> TodayResponse:
    """Test sessions and speed mode: the admin starts the next day for
    everyone."""
    server, seat = running_game(session, code, player.id)
    _day_controls(server)
    if server.admin_id != player.id:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, detail="Only the admin can start the next day"
        )
    day_flow.advance(session, server, days.current_day(server))
    session.commit()
    session.refresh(server)
    return _today(session, server, seat)


@router.get("/{code}/challengers", response_model=list[ChallengerResponse])
def get_challengers(
    code: Code, player: CurrentPlayer, session: DbSession
) -> list[ChallengerResponse]:
    """The challengers you encountered, newest first: the ones you drew,
    fought against or boosted, with their decided fights and wins, and for
    the ones you drew, the stars they won to collect. Challengers aren't
    part of the gacha pool."""
    server, seat = running_game(session, code, player.id)
    # Chance picks the fighters left of yesterday's fights first.
    fights.complete_fights(session, server, days.current_day(server) - 1)
    return _challengers(
        session, seat, fights.encountered_challengers(session, server, seat)
    )


def _challengers(
    session: Session, seat: ServerSeat, records: list[fights.ChallengerRecord]
) -> list[ChallengerResponse]:
    rewards = {r.challenger.id: stars.challenger_stars(r, seat.id) for r in records}
    collected = stars.granted(
        session, seat.id, [reason for won in rewards.values() for reason, _ in won]
    )
    return [
        ChallengerResponse(
            character=character_response(record.challenger),
            fights=record.fights,
            wins=record.wins,
            stars_to_collect=sum(
                n
                for reason, n in rewards[record.challenger.id]
                if reason not in collected
            ),
            stars_collected=sum(
                n for reason, n in rewards[record.challenger.id] if reason in collected
            ),
        )
        for record in records
    ]


@router.post(
    "/{code}/challengers/{challenger_id}/stars",
    response_model=ChallengersCollected,
)
def collect_challenger_stars(
    code: Code, challenger_id: uuid.UUID, player: CurrentPlayer, session: DbSession
) -> ChallengersCollected:
    """Collects the stars your challenger won in its fights: each one's
    victory stars, once that fight's day is over. Returns the challengers you
    encountered, and your pulls and stars. Collecting again changes
    nothing."""
    server, seat = running_game(session, code, player.id)
    fights.complete_fights(session, server, days.current_day(server) - 1)
    records = fights.encountered_challengers(session, server, seat)
    record = next((r for r in records if r.challenger.id == challenger_id), None)
    if record is None or record.challenger.artist_seat_id != seat.id:
        raise HTTPException(
            status.HTTP_404_NOT_FOUND, detail="You didn't draw this challenger"
        )
    rewards = stars.challenger_stars(record, seat.id)
    collected = stars.granted(session, seat.id, [reason for reason, _ in rewards])
    for reason, n in rewards:
        if reason not in collected:
            session.add(stars.grant(seat.id, reason, n))
    try:
        session.commit()
    except IntegrityError:
        # Collected at the same time elsewhere. What was loaded is stale now.
        session.rollback()
        records = fights.encountered_challengers(session, server, seat)
    return ChallengersCollected(
        items=_challengers(session, seat, records), gacha=gacha_response(session, seat)
    )


@router.get("/{code}/ranking", response_model=RankingResponse | None)
def get_ranking(
    code: Code, player: CurrentPlayer, session: DbSession, reveal: Reveal
) -> RankingResponse | None:
    """The latest finished week's challengers, most stars first, and its
    weekly heroes (`app.finale`). Null before the first week is over.

    In speed mode, all of the session's challengers once it's over.

    With `reveal`, for accounts with the admin permission, the ongoing
    week's challengers instead (in speed mode, the ongoing session's), as
    they rank so far, for debugging: their boosts and fights up to now,
    nothing completed by chance; `day` is the week's last day."""
    server, _ = running_game(session, code, player.id)
    if speed.is_speed(server):
        last_day = SPEED_DAYS
        if speed.clock(server).over:
            # The last day's boosts and fights nobody finished count too.
            fights.complete_boosts(session, server, last_day)
            fights.complete_fights(session, server, last_day)
        elif not reveal:
            return None
        ranked = finale.ranking(session, server, last_day + 1)
        heroes = {}
    elif reveal:
        finale.settle(session, server)
        last_day = finale.finale_day(server, days.current_day(server))
        ranked = finale.ranking(session, server, last_day)
        heroes = {}
    else:
        finale.settle(session, server)
        week = finale.latest_finale(session, server)
        if week is None:
            return None
        last_day = week.day
        ranked = finale.ranking(session, server, week.day)
        heroes = finale.heroes_of(session, server, week.day)
    entries = ranked_challengers(session, server, ranked, heroes)
    return RankingResponse(
        day=last_day,
        challengers=entries,
    )


@router.get("/{code}/win-rates", response_model=WinRatesResponse)
def get_win_rates(
    code: Code, player: CurrentPlayer, session: DbSession
) -> WinRatesResponse:
    """This week's win rates, from the Arena voted on last week: a player's
    characters get extra stars against another player's after their
    portraits clearly won their matchups. Speed mode sessions have none."""
    server, _ = running_game(session, code, player.id)
    if speed.is_speed(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Speed mode sessions have no win rates"
        )
    day = days.current_day(server)
    positions = {s.id: s.position for s in server.seats}
    first, last = win_rates.counted_week(server, day)
    return WinRatesResponse(
        from_day=first,
        to_day=last,
        matchups_per_voter=WIN_RATE_MATCHUPS_PER_VOTER,
        min_voters=WIN_RATE_MIN_VOTERS,
        confidence=WIN_RATE_CONFIDENCE,
        extra_stars=WIN_RATE_EXTRA_STARS,
        win_rates=[
            WinRate(
                player_position=positions[r.player],
                against_position=positions[r.against],
                matchups=r.matchups,
                wins=r.wins,
                voters=r.voters,
                wins_needed=r.wins_needed,
                extra_stars=r.extra_stars,
            )
            for r in win_rates.records(session, server, day)
        ],
    )


@router.get("/{code}/fights", response_model=list[FightDay])
def get_fight_days(
    code: Code, player: CurrentPlayer, session: DbSession
) -> list[FightDay]:
    """The days before today with fights you may replay, newest first: ones
    you picked the fighters for, or against a challenger you drew."""
    server, seat = running_game(session, code, player.id)
    today = days.current_day(server)
    fights.complete_fights(session, server, today - 1)
    fought = session.scalars(
        select(Fight.day)
        .join(Character, Character.id == Fight.challenger_id)
        .where(
            Fight.day < today,
            or_(
                and_(Fight.owner_seat_id == seat.id, Fight.by_chance.is_(False)),
                Character.artist_seat_id == seat.id,
            ),
        )
        .distinct()
        .order_by(Fight.day.desc())
    ).all()
    return [FightDay(day=day, date=days.calendar_date(server, day)) for day in fought]


@router.get("/{code}/fights/{day}", response_model=list[FightResponse])
def get_fights_of_day(
    code: Code, day: int, player: CurrentPlayer, session: DbSession
) -> list[FightResponse]:
    """The fights of a day before today you may replay, in roster order of
    the fighters' players: ones you picked the fighters for, or against a
    challenger you drew."""
    server, seat = running_game(session, code, player.id)
    if day >= days.current_day(server):
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="Only the fights of past days replay"
        )
    fights.complete_fights(session, server, day)
    fights.decide_fights(session, server)
    # In roster order of the fighters' players.
    return [
        fight_response(session, server, fight)
        for fight in fights.fights_on(session, server, day, seat)
        if fights.your_fight(fight, seat)
    ]
