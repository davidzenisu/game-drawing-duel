"""Every drawing of a server with every detail the game has on it, for
server admins to download (`GET /manage/servers/{code}/drawings/export`).

Players appear by their name on the server and roster position only, never
by their account."""

import uuid
from collections import defaultdict

from sqlalchemy import select
from sqlalchemy.orm import Session, aliased, selectinload

from app import days, fights, finale
from app.database import utc_now
from app.models import (
    ArenaHero,
    ArenaVote,
    Boost,
    ChallengerPrompt,
    Character,
    Fight,
    Server,
    ServerSeat,
    Trophy,
    WeeklyHero,
)
from app.schemas.admin_drawing import (
    DrawingExport,
    ExportArenaHero,
    ExportArenaVote,
    ExportBoost,
    ExportDrawing,
    ExportFight,
    ExportFighter,
    ExportPlayer,
    ExportTrophy,
    ExportWeeklyHero,
)


def bring_up_to_date(session: Session, server: Server) -> None:
    """Completes the boosts and fights chance gives for the days up to
    yesterday and decides what's over, like the players' requests do, so the
    export holds everything that happened so far. Commits."""
    if server.launched_at is None or server.cancelled_at is not None:
        return
    yesterday = days.current_day(server) - 1
    fights.complete_boosts(session, server, yesterday)
    fights.complete_fights(session, server, yesterday)
    fights.decide_fights(session, server)
    finale.settle(session, server)


def characters(session: Session, server: Server) -> list[Character]:
    """The server's drawings: the setup drawings first, then each day's
    challengers, in roster order of their artists."""
    artist = aliased(ServerSeat)
    return list(
        session.scalars(
            select(Character)
            .join(artist, artist.id == Character.artist_seat_id)
            .where(Character.server_id == server.id)
            .order_by(
                Character.day.is_not(None),
                Character.day,
                artist.position,
                Character.created_at,
            )
        )
    )


def export(session: Session, server: Server) -> DrawingExport:
    """A few queries whatever the number of drawings."""
    seats = {s.id: ExportPlayer(position=s.position, name=s.name) for s in server.seats}
    drawings = characters(session, server)
    by_id = {c.id: c for c in drawings}

    prompt_ids = {c.prompt_id for c in drawings if c.prompt_id is not None}
    prompts = (
        {
            p.id: p
            for p in session.scalars(
                select(ChallengerPrompt).where(ChallengerPrompt.id.in_(prompt_ids))
            )
        }
        if prompt_ids
        else {}
    )

    boosts: defaultdict[uuid.UUID, list[ExportBoost]] = defaultdict(list)
    for boost in session.scalars(
        select(Boost)
        .join(Character, Character.id == Boost.challenger_id)
        .where(Character.server_id == server.id, Boost.stars > 0)
        .order_by(Boost.day, Boost.by_chance, Boost.boosted_at)
    ):
        boosts[boost.challenger_id].append(
            ExportBoost(
                booster=seats[boost.booster_seat_id],
                day=boost.day,
                stars=boost.stars,
                by_chance=boost.by_chance,
                boosted_at=boost.boosted_at,
            )
        )

    fought: defaultdict[uuid.UUID, list[ExportFight]] = defaultdict(list)
    for fight in session.scalars(
        select(Fight)
        .join(Character, Character.id == Fight.challenger_id)
        .where(Character.server_id == server.id)
        .order_by(Fight.day, Fight.created_at)
        .options(selectinload(Fight.fighters))
    ):
        challenger = by_id[fight.challenger_id]
        fighters = [
            ExportFighter(
                character_id=f.character_id,
                title=by_id[f.character_id].title,
                subject=seats[by_id[f.character_id].subject_seat_id].name,
                upgrades=[e for e in f.upgrades.split(",") if e],
                element=f.element,
            )
            for f in fight.fighters
        ]

        def entry(role, won, fight=fight, challenger=challenger, fighters=fighters):
            return ExportFight(
                role=role,
                day=fight.day,
                date=days.calendar_date(server, fight.day),
                owner=seats[fight.owner_seat_id],
                by_chance=fight.by_chance,
                challenger_id=challenger.id,
                challenger_title=challenger.title,
                fighters=fighters,
                boosts=fight.boosts,
                fighter_stars=fight.fighter_stars,
                challenger_stars=fight.challenger_stars,
                won=won,
            )

        decided = fight.fighters_win
        fought[challenger.id].append(
            entry("challenger", None if decided is None else not decided)
        )
        for f in fight.fighters:
            fought[f.character_id].append(entry("fighter", decided))

    heroes = {
        h.character_id: ExportWeeklyHero(
            day=h.day,
            place=h.place,
            stars=h.stars,
            rarity=h.rarity,
            decided_at=h.decided_at,
        )
        for h in session.scalars(
            select(WeeklyHero).where(
                WeeklyHero.server_id == server.id, WeeklyHero.character_id.is_not(None)
            )
        )
    }
    arena_heroes = {
        h.character_id: ExportArenaHero(
            week=h.week,
            place=h.place,
            rarity=h.rarity,
            rating=h.rating,
            score=h.score,
            matchups=h.matchups,
            decided_at=h.decided_at,
        )
        for h in session.scalars(
            select(ArenaHero).where(
                ArenaHero.server_id == server.id, ArenaHero.character_id.is_not(None)
            )
        )
    }

    votes: defaultdict[uuid.UUID, list[ExportArenaVote]] = defaultdict(list)
    for vote in session.scalars(
        select(ArenaVote)
        .where(ArenaVote.server_id == server.id)
        .order_by(ArenaVote.week, ArenaVote.voted_at)
    ):
        for own, other in (
            (vote.first_id, vote.second_id),
            (vote.second_id, vote.first_id),
        ):
            votes[own].append(
                ExportArenaVote(
                    week=vote.week,
                    day=vote.day,
                    voter=seats[vote.voter_seat_id],
                    opponent_id=other,
                    opponent_title=by_id[other].title,
                    result="draw"
                    if vote.winner_id is None
                    else "won"
                    if vote.winner_id == own
                    else "lost",
                    voted_at=vote.voted_at,
                )
            )

    trophies = [
        ExportTrophy(player=seats[t.seat_id], stat=t.stat, day=t.day, won_at=t.won_at)
        for t in session.scalars(
            select(Trophy)
            .where(Trophy.seat_id.in_(list(seats)))
            .order_by(Trophy.day, Trophy.stat, Trophy.won_at)
        )
    ]

    def drawing(c: Character) -> ExportDrawing:
        prompt = prompts.get(c.prompt_id) if c.prompt_id is not None else None
        author = (
            seats.get(prompt.author_seat_id)
            if prompt is not None and not prompt.premade
            else None
        )
        return ExportDrawing(
            id=c.id,
            title=c.title,
            rarity=c.rarity,
            prompt=c.prompt,
            day=c.day,
            date=None if c.day is None else days.calendar_date(server, c.day),
            created_at=c.created_at,
            artist=seats[c.artist_seat_id],
            subject=seats[c.subject_seat_id],
            theme=c.theme,
            hint=None if prompt is None else prompt.hint,
            prompt_author=author,
            # Challengers drawn without a stored prompt had none of their own.
            premade_prompt=c.day is not None and author is None,
            boosts=boosts[c.id],
            fights=fought[c.id],
            weekly_hero=heroes.get(c.id),
            arena_votes=votes[c.id],
            arena_hero=arena_heroes.get(c.id),
        )

    return DrawingExport(
        code=server.code,
        mode=server.mode,
        is_test=server.is_test,
        created_at=server.created_at,
        launched_at=server.launched_at,
        exported_at=utc_now(),
        players=list(seats.values()),
        trophies=trophies,
        drawings=[drawing(c) for c in drawings],
    )
