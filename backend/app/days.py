"""The days of a running game: which day it is, and who writes and draws what.

Most choices are random but derived from the server, day and seat, so they
stay the same on every request without being stored beforehand. The prompt
hints are stored when first given out, as a server uses each one once only,
and the premade prompts standing in for the ones nobody wrote once their day
is over (`prompts_of`), so later rule changes never change what was drawn.
"""

import hashlib
import random
import uuid
from collections import Counter, defaultdict
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta

from sqlalchemy import or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, selectinload

from app import speed
from app.models import (
    ChallengerPrompt,
    Character,
    HintAssignment,
    Server,
    ServerSeat,
    ThemeHint,
)
from app.request_cache import cached
from app.rules import (
    SPEED_LAST_PROMPT_DAY,
    HintPool,
    Theme,
    is_christmas,
    least_picked,
    season_of,
    season_theme,
    speed_theme,
)

# Stands in if the author of a missing prompt got no hint ("NO PROMPT").
FALLBACK_TITLE = "The Mystery Challenger"

# How long after midnight UTC a regular server still takes the drawing of the
# day before, for one started before midnight: the drawing time, a slow
# upload and some looking at it.
LATE_DRAWING = timedelta(minutes=10)


def _launch_date(server: Server) -> date:
    launched = server.launched_at
    if launched.tzinfo is None:  # SQLite drops the time zone.
        launched = launched.replace(tzinfo=UTC)
    return launched.astimezone(UTC).date()


def current_day(server: Server, now: datetime | None = None) -> int:
    """Day 1 is the launch day. Regular servers move on at midnight UTC,
    speed mode sessions on their timers or once everyone is done (past the
    last day, the session is over), test sessions when the admin or everyone
    ends the day."""
    if server.is_test:
        return server.test_day or 1
    if speed.is_speed(server):
        return speed.clock(server, now).day
    today = (now or datetime.now(UTC)).astimezone(UTC).date()
    return (today - _launch_date(server)).days + 1


class DayOver(Exception):
    """What a player sent was made for a day that's over."""


def day_sent_for(
    server: Server, sent: int | None, *, late: timedelta = timedelta()
) -> int:
    """The day of the game something a player sends counts for: today, if it
    was made for today (`sent`, the day the app showed; None from app
    versions that don't tell). On a regular server, what was made for
    yesterday still counts for yesterday until `late` after midnight UTC.
    Raises `DayOver` otherwise, so nothing ever counts for a day it wasn't
    made for."""
    now = datetime.now(UTC)
    today = current_day(server, now)
    if sent is None or sent == today:
        return today
    if (
        sent == today - 1
        and not server.is_test
        and not speed.is_speed(server)
        and now - datetime.combine(now.date(), time(), tzinfo=UTC) < late
    ):
        return sent
    raise DayOver


def date_of_day(server: Server, day: int) -> date:
    """The calendar day (UTC) a day of the game falls on. Test sessions count
    on from their launch date as the days advance."""
    return _launch_date(server) + timedelta(days=day - 1)


def calendar_date(server: Server, day: int) -> date:
    """The calendar day (UTC) a day of the game was played on: a speed mode
    session plays all of its days on its launch date."""
    if speed.is_speed(server):
        return _launch_date(server)
    return date_of_day(server, day)


def theme_of(server: Server, day: int) -> Theme:
    """The theme of a day of the game: the one of its weekday in its season
    (by the week it falls in, week 0 the launch week). Speed mode has no
    seasons and mixes them (`rules.speed_theme`)."""
    weekday = date_of_day(server, day).weekday()
    if speed.is_speed(server):
        return speed_theme(day, weekday)
    week = (week_start(server, day) - week_start(server, 1)) // 7
    return season_theme(season_of(week), weekday)


def week_start(server: Server, day: int) -> int:
    """The first day of the game in `day`'s week. Weeks start on Monday (UTC),
    like the themes; the launch week may start before day 1."""
    return day - date_of_day(server, day).weekday()


# A challenger is fought three days after its prompt was written: it's drawn
# the day after, boosted the day after that, and fought the next day. It
# takes the theme of the day it's fought.
FIGHT_DAY_OFFSET = 3

# A challenger is fought this many days after it was drawn (its prompt is
# written the day before): boosted the day after, fought the day after that.
FIGHT_AFTER_DRAWING = FIGHT_DAY_OFFSET - 1


def drawn_for_fights(first: int, last: int) -> tuple[int, int]:
    """The first and last day the challengers fought from day `first` to day
    `last` were drawn on: the ones a week ranks, for that week's days."""
    return first - FIGHT_AFTER_DRAWING, last - FIGHT_AFTER_DRAWING


def challenger_theme(server: Server, prompt_day: int) -> Theme:
    """The theme of a challenger whose prompt is written on `prompt_day`: the
    theme of the day it's fought, so a day shows the theme of the
    challengers fought on it."""
    return theme_of(server, prompt_day + FIGHT_DAY_OFFSET)


def _in_use(server: Server, day: int, theme: str, model) -> tuple:
    """Filters `model`'s rows (hints) to `theme`'s on `day`. Only rows
    created before the day began count, and retired ones until the end of the day they were retired, so adding or retiring rows
    never changes a day's picks."""
    day_start = datetime.combine(date_of_day(server, day), time(), tzinfo=UTC)
    return (
        model.theme == theme,
        model.created_at < day_start,
        or_(model.retired_at.is_(None), model.retired_at >= day_start),
    )


def hints_on(session: Session, server: Server, day: int, theme: str) -> list[ThemeHint]:
    """The hints in use on `day` of `theme`, an `app.rules.HintPool`."""
    return list(
        session.scalars(
            select(ThemeHint)
            .where(*_in_use(server, day, theme, ThemeHint))
            .order_by(ThemeHint.created_at, ThemeHint.id)
        )
    )


def active_seats(server: Server) -> list[ServerSeat]:
    """The players of a running game, in roster order."""
    return sorted(
        (s for s in server.seats if s.player_id is not None), key=lambda s: s.position
    )


def _drawers(
    session: Session, server: Server, prompt_day: int
) -> dict[uuid.UUID, ServerSeat]:
    """Who draws the prompt each player wrote, or the premade one standing in,
    on `prompt_day`, by the author's seat. The players who wrote one draw
    each other's (`_hand_out`); the ones who wrote none draw the premade one
    standing in for their own, so skipping costs nobody else. A lone prompt
    goes to one of them picked by chance, who hands their premade one to
    its author. The same every time it's asked, once the day's prompts are
    in. Kept for the request (`app.request_cache`)."""
    return dict(
        cached(
            session,
            ("drawers", server.id, prompt_day),
            lambda: _hand_out_day(session, server, prompt_day),
        )
    )


def _hand_out_day(
    session: Session, server: Server, prompt_day: int
) -> dict[uuid.UUID, ServerSeat]:
    seats = active_seats(server)
    if len(seats) < 2:
        return {}
    written = _written_subjects(session, server, prompt_day)
    writers = [s for s in seats if s.id in written]
    skippers = [s for s in seats if s.id not in written]
    drawers = {s.id: s for s in skippers}
    if len(writers) == 1:
        # Nobody else wrote one to swap with: a skipper picked by chance
        # draws it, and its author draws that skipper's premade one.
        (writer,) = writers
        swap = _lone_swap(server, prompt_day, skippers)
        drawers[writer.id] = swap
        drawers[swap.id] = writer
    elif writers:
        drawers |= _hand_out(
            server, prompt_day, writers, {s.id: written[s.id] for s in writers}
        )
    return drawers


def _lone_swap(
    server: Server, prompt_day: int, skippers: list[ServerSeat]
) -> ServerSeat:
    """The player who wrote no prompt on `prompt_day` and draws the only
    one written, picked by chance among `skippers` (see `_drawers`)."""
    return random.Random(f"{server.id}:{prompt_day}:lone-drawer").choice(skippers)


def _written_subjects(
    session: Session, server: Server, prompt_day: int
) -> dict[uuid.UUID, uuid.UUID]:
    """The subject of each prompt a player wrote on `prompt_day`, by author
    seat."""
    return {
        author_id: p.subject_seat_id
        for author_id, p in prompts_of(session, server, prompt_day).items()
        if not p.premade
    }


def _hand_out(
    server: Server,
    prompt_day: int,
    seats: list[ServerSeat],
    subjects: dict[uuid.UUID, uuid.UUID],
) -> dict[uuid.UUID, ServerSeat]:
    """Who of `seats` draws the prompt of which of `seats`, by author: a
    fresh random hand-out per day, never their own prompt and, where
    possible, never one of themselves (`subjects`, by author). Two seats at
    least."""
    rng = random.Random(f"{server.id}:{prompt_day}:drawers")
    best: list[ServerSeat] | None = None
    best_clashes = len(seats) + 1
    # Random orders until one gives nobody their own prompt or a prompt of
    # themselves; with everyone's prompt of the same player there's none,
    # so the fewest drawers of themselves.
    for _ in range(500):
        order = seats[:]
        rng.shuffle(order)
        if any(d.id == a.id for a, d in zip(seats, order, strict=True)):
            continue
        clashes = sum(d.id == subjects[a.id] for a, d in zip(seats, order, strict=True))
        if clashes < best_clashes:
            best, best_clashes = order, clashes
            if clashes == 0:
                break
    if best is None:  # No derangement found: practically impossible.
        best = seats[1:] + seats[:1]
    return {a.id: d for a, d in zip(seats, best, strict=True)}


def written_prompt_authors(
    session: Session, server: Server, first: int, last: int
) -> dict[tuple[uuid.UUID, int], uuid.UUID]:
    """Who wrote the prompt each challenger drawn from day `first` to day
    `last` came from, by (artist seat, day drawn): only the prompts a player
    wrote, not the premade ones standing in. In one query, whatever the days
    (`prompt_to_draw` asks one prompt at a time)."""
    return {
        (artist_id, day): author_id
        for artist_id, day, author_id in session.execute(
            select(
                Character.artist_seat_id,
                Character.day,
                ChallengerPrompt.author_seat_id,
            )
            .join(ChallengerPrompt, ChallengerPrompt.id == Character.prompt_id)
            .where(
                Character.server_id == server.id,
                Character.day >= first,
                Character.day <= last,
                ChallengerPrompt.premade.is_(False),
                ChallengerPrompt.author_seat_id.in_(
                    [s.id for s in active_seats(server)]
                ),
            )
        )
    }


def author_for(
    session: Session, server: Server, prompt_day: int, drawer: ServerSeat
) -> ServerSeat | None:
    """Whose prompt of `prompt_day` `drawer` draws, see `_drawers`."""
    for author_id, d in _drawers(session, server, prompt_day).items():
        if d.id == drawer.id:
            return next(s for s in server.seats if s.id == author_id)
    return None


def _rng(server: Server, day: int, seat: ServerSeat, purpose: str) -> random.Random:
    return random.Random(f"{server.id}:{day}:{seat.id}:{purpose}")


def _stored_prompts(
    session: Session, server: Server, prompt_day: int
) -> dict[uuid.UUID, ChallengerPrompt]:
    """The prompts of `prompt_day` in the database, by author seat."""
    return {
        p.author_seat_id: p
        for p in session.scalars(
            select(ChallengerPrompt).where(
                ChallengerPrompt.day == prompt_day,
                ChallengerPrompt.author_seat_id.in_(
                    [s.id for s in active_seats(server)]
                ),
            )
        )
    }


def prompts_of(
    session: Session, server: Server, prompt_day: int
) -> dict[uuid.UUID, ChallengerPrompt]:
    """Every player's prompt of `prompt_day`, by author seat: the one they
    wrote, or the premade one standing in (`_premade_prompts`). Once the day
    is over, nobody can write theirs any more: the premade ones are stored
    the first time they're asked for (`_store_premade`) and read from then
    on. Before, they're made up afresh, unsaved. Kept for the request
    (`app.request_cache`)."""

    def load() -> dict[uuid.UUID, ChallengerPrompt]:
        prompts = _stored_prompts(session, server, prompt_day)
        missing = [s for s in active_seats(server) if s.id not in prompts]
        if missing and prompt_day < current_day(server):
            _store_premade(session, server, prompt_day, prompts, missing)
            prompts = _stored_prompts(session, server, prompt_day)
            missing = [s for s in missing if s.id not in prompts]
        return prompts | _premade_prompts(session, server, prompt_day, prompts, missing)

    return dict(cached(session, ("prompts", server.id, prompt_day), load))


def _premade_prompts(
    session: Session,
    server: Server,
    day: int,
    prompts: dict[uuid.UUID, ChallengerPrompt],
    authors: list[ServerSeat],
) -> dict[uuid.UUID, ChallengerPrompt]:
    """The premade prompts standing in for `authors`' on `day`, unsaved, by
    author: the premade title of the hint each got (`FALLBACK_TITLE`
    without one), for a person `premade_subjects` picks. `prompts` are the
    day's prompts stored so far."""
    subjects = premade_subjects(session, server, day, prompts, authors)
    premade = {}
    for author in authors:
        hint = assigned_hint(session, server, day, author)
        premade[author.id] = ChallengerPrompt(
            author_seat_id=author.id,
            day=day,
            subject_seat_id=subjects[author.id].id,
            title=hint.premade_title if hint else FALLBACK_TITLE,
            theme=challenger_theme(server, day).value,
            hint=hint.text if hint else None,
            premade=True,
        )
    return premade


def _store_premade(
    session: Session,
    server: Server,
    day: int,
    prompts: dict[uuid.UUID, ChallengerPrompt],
    authors: list[ServerSeat],
) -> None:
    """Stores the premade prompts standing in for `authors`' on `day`, a
    day that is over. Commits."""
    # The hints first: giving them out commits too.
    for author in authors:
        assigned_hint(session, server, day, author)
    premade = _premade_prompts(session, server, day, prompts, authors)
    try:
        with session.begin_nested():
            session.add_all(premade.values())
    except IntegrityError:
        pass  # Someone else stored them at the same time.
    session.commit()


def _hint_assignments(
    session: Session, server: Server, day: int
) -> dict[uuid.UUID, HintAssignment]:
    """The hints of `day` by seat. Kept for the request
    (`app.request_cache`)."""

    def load() -> dict[uuid.UUID, HintAssignment]:
        return {
            a.seat_id: a
            for a in session.scalars(
                select(HintAssignment)
                .where(HintAssignment.server_id == server.id, HintAssignment.day == day)
                .options(selectinload(HintAssignment.hint))
            )
        }

    return dict(cached(session, ("hint_assignments", server.id, day), load))


def _assign_hints(session: Session, server: Server, day: int) -> None:
    """Gives every seat without one a hint of the challenger's theme for
    `day` that the server never used, in an order of the server's own, and
    none once they're used up. On the Christmas days, the Christmas hints
    come first. Commits."""
    assigned = _hint_assignments(session, server, day)
    used = set(
        session.scalars(
            select(HintAssignment.hint_id).where(
                HintAssignment.server_id == server.id,
                HintAssignment.hint_id.is_not(None),
            )
        )
    )
    pools = [challenger_theme(server, day).value]
    if is_christmas(calendar_date(server, day)):
        pools.insert(0, HintPool.CHRISTMAS.value)
    unused = [
        hint
        for pool in pools
        for hint in sorted(
            hints_on(session, server, day, pool),
            key=lambda hint: hashlib.sha256(f"{server.id}:{hint.id}".encode()).digest(),
        )
        if hint.id not in used
    ]
    try:
        with session.begin_nested():
            for seat in active_seats(server):
                if seat.id not in assigned:
                    hint = unused.pop(0) if unused else None
                    session.add(
                        HintAssignment(
                            server_id=server.id,
                            seat_id=seat.id,
                            day=day,
                            hint_id=hint.id if hint else None,
                        )
                    )
    except IntegrityError:
        pass  # Someone else assigned them at the same time.
    session.commit()


def assigned_hint(
    session: Session, server: Server, day: int, author: ServerSeat
) -> ThemeHint | None:
    """The hint `author` picks a person and writes a title for on `day`, of
    the challenger's theme, or a Christmas one on those days. A server uses every hint once at most; once the
    theme's hints are used up, there's none."""
    assigned = _hint_assignments(session, server, day)
    if author.id not in assigned:
        _assign_hints(session, server, day)
        assigned = _hint_assignments(session, server, day)
    assignment = assigned.get(author.id)
    return assignment.hint if assignment else None


def prompts_on(server: Server, day: int) -> bool:
    """Whether challenger prompts are written on `day`: every day, but only
    the first days of a speed mode session."""
    return not speed.is_speed(server) or day <= SPEED_LAST_PROMPT_DAY


def draws_on(server: Server, day: int) -> bool:
    """Whether challengers are drawn on `day`: the day after a prompt day."""
    return day >= 2 and prompts_on(server, day - 1)


def prompt_hint(
    session: Session, server: Server, day: int, author: ServerSeat
) -> str | None:
    """The description of `author`'s hint on `day`, see `assigned_hint`."""
    hint = assigned_hint(session, server, day, author)
    return hint.text if hint else None


def can_be_subject(author: ServerSeat, subject: ServerSeat) -> bool:
    """Anyone of the roster but yourself, whether they joined or not."""
    return subject.server_id == author.server_id and subject.id != author.id


def premade_subjects(
    session: Session,
    server: Server,
    day: int,
    prompts: dict[uuid.UUID, ChallengerPrompt],
    authors: list[ServerSeat],
) -> dict[uuid.UUID, ServerSeat]:
    """The people of the premade prompts standing in for `authors`' on
    `day`, by author, so the day's challengers portray as many players as
    can be: one after the other in roster order, anyone of the roster but
    the author and the player who draws it (`_premade_drawer`) whom the
    day's prompts portray least so far (`prompts`, the ones stored, then
    the premade ones picked before), then the week before the day
    (`week_picks`, none in speed mode), then picked by chance."""
    portrayed = Counter(p.subject_seat_id for p in prompts.values())
    week = {} if speed.is_speed(server) else week_picks(session, server, day)
    roster = sorted(server.seats, key=lambda s: s.position)
    subjects = {}
    for author in sorted(authors, key=lambda s: s.position):
        drawer = _premade_drawer(server, day, prompts, author)
        allowed = [s for s in roster if can_be_subject(author, s)]
        candidates = [s for s in allowed if s.id != drawer.id] or allowed
        _rng(server, day, author, "subject").shuffle(candidates)
        subject = min(
            candidates,
            key=lambda s: (portrayed[s.id], week.get(s.id, 0) + portrayed[s.id]),
        )
        portrayed[subject.id] += 1
        subjects[author.id] = subject
    return subjects


def _premade_drawer(
    server: Server,
    day: int,
    prompts: dict[uuid.UUID, ChallengerPrompt],
    author: ServerSeat,
) -> ServerSeat:
    """Who draws the premade prompt standing in for `author`'s on `day`
    (`_drawers`): the author themselves, except the skipper who draws a
    lone written prompt and hands theirs to its author."""
    seats = active_seats(server)
    writers = [s for s in seats if s.id in prompts and not prompts[s.id].premade]
    if len(writers) == 1:
        skippers = [s for s in seats if s.id != writers[0].id]
        if _lone_swap(server, day, skippers).id == author.id:
            return writers[0]
    return author


def week_picks(session: Session, server: Server, day: int) -> dict[uuid.UUID, int]:
    """How often the prompts of `day`'s week before `day` picked each seat
    of the roster: the ones players wrote, and the premade ones standing in
    for the players who wrote none."""
    first = max(week_start(server, day), 1)
    seats = active_seats(server)
    stored: dict[int, dict[uuid.UUID, uuid.UUID]] = defaultdict(dict)
    for author_id, prompt_day, subject_id in session.execute(
        select(
            ChallengerPrompt.author_seat_id,
            ChallengerPrompt.day,
            ChallengerPrompt.subject_seat_id,
        ).where(
            ChallengerPrompt.author_seat_id.in_([s.id for s in seats]),
            ChallengerPrompt.day >= first,
            ChallengerPrompt.day < day,
        )
    ):
        stored[prompt_day][author_id] = subject_id
    picks = {s.id: 0 for s in server.seats}
    for prompt_day in range(first, day):
        if not prompts_on(server, prompt_day):
            continue
        subjects = stored[prompt_day]
        if any(s.id not in subjects for s in seats):
            # Premade ones not stored yet: stores them (`prompts_of`).
            subjects = {
                a: p.subject_seat_id
                for a, p in prompts_of(session, server, prompt_day).items()
            }
        for author in seats:
            picks[subjects[author.id]] += 1
    return picks


def least_picked_seats(session: Session, server: Server, day: int) -> set[uuid.UUID]:
    """The seats a prompt written on `day` earns `rules.STARS_FOR_LEAST_PICKED`
    for: the ones the week picked least so far (`rules.least_picked`), the
    whole roster counted, whether they joined or not. None on a week's first
    day, nor in speed mode, which has no weeks."""
    if speed.is_speed(server) or day <= week_start(server, day):
        return set()
    picks = week_picks(session, server, day)
    roster = sorted(server.seats, key=lambda s: s.position)
    return {roster[i].id for i in least_picked([picks[s.id] for s in roster])}


@dataclass(frozen=True)
class PromptToDraw:
    author: ServerSeat
    subject: ServerSeat
    title: str
    theme: Theme
    # The description the author chose the person and wrote the title for.
    hint: str | None
    # Nobody wrote it: a premade title stands in.
    premade: bool
    # The stored prompt (`prompts_of`); None while its day isn't over.
    prompt_id: uuid.UUID | None = None


def prompt_to_draw(
    session: Session, server: Server, day: int, drawer: ServerSeat
) -> PromptToDraw | None:
    """The prompt `drawer` draws on `day`: the one a player handed to them
    at random wrote the day before (see `_drawers`), or a premade one if
    they didn't. In speed mode, only the prompts of the days that have them
    are drawn. Kept for the request (`app.request_cache`)."""
    return cached(
        session,
        ("prompt_to_draw", server.id, day, drawer.id),
        lambda: _prompt_to_draw(session, server, day, drawer),
    )


def _prompt_to_draw(
    session: Session, server: Server, day: int, drawer: ServerSeat
) -> PromptToDraw | None:
    if day <= 1 or not prompts_on(server, day - 1):
        return None
    author = author_for(session, server, day - 1, drawer)
    if author is None:
        return None
    prompt = prompts_of(session, server, day - 1)[author.id]
    return PromptToDraw(
        author=author,
        subject=next(s for s in server.seats if s.id == prompt.subject_seat_id),
        title=prompt.title,
        theme=Theme(prompt.theme),
        hint=prompt.hint,
        premade=prompt.premade,
        prompt_id=prompt.id,
    )


def prompt_authors(
    session: Session, server: Server, challengers: list[Character]
) -> dict[uuid.UUID, tuple[int | None, bool]]:
    """Who wrote the prompt each of `challengers` was drawn from, by roster
    position, and whether a premade title stood in for theirs, by challenger
    id; (None, True) for one drawn without a prompt. In one query."""
    ids = {c.prompt_id for c in challengers if c.prompt_id is not None}
    prompts = (
        {
            prompt_id: (author_id, premade)
            for prompt_id, author_id, premade in session.execute(
                select(
                    ChallengerPrompt.id,
                    ChallengerPrompt.author_seat_id,
                    ChallengerPrompt.premade,
                ).where(ChallengerPrompt.id.in_(ids))
            )
        }
        if ids
        else {}
    )
    positions = {s.id: s.position for s in server.seats}
    authors: dict[uuid.UUID, tuple[int | None, bool]] = {}
    for challenger in challengers:
        author_id, premade = prompts.get(challenger.prompt_id, (None, True))
        authors[challenger.id] = (positions.get(author_id), premade)
    return authors


def drawn_challenger(session: Session, seat: ServerSeat, day: int) -> Character | None:
    """The challenger `seat` drew on `day`, if any. Kept for the request
    (`app.request_cache`)."""
    return cached(
        session,
        ("drawn_challenger", seat.id, day),
        lambda: session.scalar(
            select(Character).where(
                Character.artist_seat_id == seat.id, Character.day == day
            )
        ),
    )
