"""Reporting what other players made or wrote, removing it, and blocking
players.

A report goes to the server's admin, the player who created it; reports about
the admin's own things don't, and accounts with the admin permission
(`auth.ADMIN_PERMISSION`) see all reports of all servers. Removing keeps the
game going: a drawing becomes a placeholder, a message or a player's name
goes, a suggestion or comment is deleted.

Blocking hides the messages, suggestions and comments of a player from the
one who blocks, on every server they share. The game goes on as before."""

import uuid
from collections.abc import Iterable

from sqlalchemy import delete, or_, select, update
from sqlalchemy.orm import Session

from app import days
from app.database import utc_now
from app.models import (
    ChallengerPrompt,
    Character,
    Gift,
    Hurry,
    Player,
    PlayerBlock,
    Report,
    Server,
    ServerSeat,
    Suggestion,
    SuggestionComment,
)
from app.schemas import (
    ModerationResponse,
    ReceivedMessage,
    ReportedContent,
    ReportSubmit,
    SketchData,
)
from app.schemas.character import FillData, StrokeData
from app.storage import FileStore

REMOVED_TITLE = "Removed drawing"

# How many days back the messages you got can be reported.
MESSAGE_DAYS = 7

# The most reported things a request returns, newest first.
MAX_LISTED = 200


def _placeholder() -> SketchData:
    """A grey card with a crossed-out frame, in place of a removed drawing."""
    grey, dark = 0xFFD5D5D5, 0xFF8A8A8A
    low, high = 0.2, 0.8
    frame = [low, low, high, low, high, high, low, high, low, low]
    return SketchData(
        strokes=[
            FillData(type="fill", color=grey, contours=[[0, 0, 1, 0, 1, 1, 0, 1]]),
            StrokeData(color=dark, width=0.02, points=frame),
            StrokeData(color=dark, width=0.02, points=[low, high, high, low]),
        ]
    )


class ModerationError(Exception):
    """You can't report or block that."""


class NothingThere(ModerationError):
    """There's no such thing on the server, or it isn't yours to see."""


def blocked_seats(session: Session, server: Server, player_id: uuid.UUID) -> set:
    """The ids of the seats of `server` whose players `player_id` blocked."""
    blocked = set(
        session.scalars(
            select(PlayerBlock.blocked_id).where(PlayerBlock.blocker_id == player_id)
        )
    )
    return {s.id for s in server.seats if s.player_id in blocked}


def _other_seat(server: Server, seat: ServerSeat, position: int) -> ServerSeat:
    other = next((s for s in server.seats if s.position == position), None)
    if other is None:
        raise NothingThere("No such player")
    if other.id == seat.id:
        raise ModerationError("That's you")
    return other


def set_blocked(
    session: Session, server: Server, seat: ServerSeat, position: int, blocked: bool
) -> None:
    """Blocks the player at `position` for `seat`'s player, or unblocks them.
    Doesn't commit."""
    other = _other_seat(server, seat, position)
    if other.player_id is None:
        raise ModerationError("They haven't joined yet")
    pair = (
        PlayerBlock.blocker_id == seat.player_id,
        PlayerBlock.blocked_id == other.player_id,
    )
    if not blocked:
        session.execute(delete(PlayerBlock).where(*pair))
    elif session.scalar(select(PlayerBlock.id).where(*pair)) is None:
        session.add(PlayerBlock(blocker_id=seat.player_id, blocked_id=other.player_id))


def _received(server: Server, seat: ServerSeat):
    """The hurries with a message that hit `seat` lately: not one still on
    its way, which is a surprise."""
    day = days.current_day(server)
    return select(Hurry).where(
        Hurry.target_seat_id == seat.id,
        Hurry.message.is_not(None),
        Hurry.day <= day,
        Hurry.day > day - MESSAGE_DAYS,
    )


def overview(
    session: Session, server: Server, seat: ServerSeat, can_review: bool
) -> ModerationResponse:
    """What the app needs for reporting and blocking on `server`."""
    blocked = blocked_seats(session, server, seat.player_id)
    positions = {s.id: s.position for s in server.seats}
    hurries = (
        session.scalars(
            _received(server, seat).order_by(Hurry.day.desc(), Hurry.sent_at.desc())
        ).all()
        if server.launched_at is not None
        else []
    )
    return ModerationResponse(
        blocked_positions=sorted(positions[i] for i in blocked),
        messages=[
            ReceivedMessage(
                id=hurry.id,
                by_position=positions[hurry.sender_seat_id],
                day=hurry.day,
                text=hurry.message,
            )
            for hurry in hurries
            if hurry.sender_seat_id not in blocked
        ],
        removed_drawings=list(
            session.scalars(
                select(Character.id).where(
                    Character.server_id == server.id, Character.removed_at.is_not(None)
                )
            )
        ),
        can_review=can_review,
        open_reports=len(for_server(session, server)) if can_review else 0,
    )


def _reported(
    session: Session, server: Server, seat: ServerSeat, body: ReportSubmit
) -> tuple[uuid.UUID, uuid.UUID, str]:
    """The id, the author's seat and the text of what `body` reports."""
    found: tuple[uuid.UUID, str] | None = None
    match body.kind:
        case "player":
            other = _other_seat(server, seat, body.position)
            return other.id, other.id, other.name
        case "drawing":
            drawing = session.get(Character, body.content_id)
            if drawing is not None and drawing.server_id == server.id:
                found = drawing.artist_seat_id, drawing.title
        case "message" if server.launched_at is not None:
            hurry = session.scalar(
                _received(server, seat).where(Hurry.id == body.content_id)
            )
            if hurry is not None:
                found = hurry.sender_seat_id, hurry.message
        case "suggestion":
            idea = session.get(Suggestion, body.content_id)
            if idea is not None and idea.server_id == server.id:
                found = idea.author_seat_id, f"{idea.title}\n\n{idea.description}"
        case "comment":
            comment = session.get(SuggestionComment, body.content_id)
            if comment is not None and comment.suggestion.server_id == server.id:
                if comment.author_seat_id is None:
                    raise ModerationError("A server admin wrote that")
                found = comment.author_seat_id, comment.text
    if found is None:
        raise NothingThere("It's not there any more")
    author_id, text = found
    if author_id == seat.id:
        raise ModerationError("That's yours")
    return body.content_id, author_id, text


def report(
    session: Session, server: Server, seat: ServerSeat, body: ReportSubmit
) -> None:
    """Reports something to the admins; again changes nothing while the first
    report waits. Doesn't commit."""
    content_id, author_id, text = _reported(session, server, seat, body)
    waiting = session.scalar(
        select(Report.id).where(
            Report.reporter_seat_id == seat.id,
            Report.content_id == content_id,
            Report.decision.is_(None),
        )
    )
    if waiting is None:
        session.add(
            Report(
                server_id=server.id,
                reporter_seat_id=seat.id,
                author_seat_id=author_id,
                kind=body.kind,
                content_id=content_id,
                text=text,
                reason=body.reason or None,
            )
        )


def _listed(session: Session, *conditions) -> list[ReportedContent]:
    """The reported things under `conditions`, newest first: one entry for
    all reports of the same thing that wait, or were decided together."""
    rows = session.execute(
        select(Report, Server.code, ServerSeat.name)
        .join(Server, Server.id == Report.server_id)
        .join(ServerSeat, ServerSeat.id == Report.author_seat_id)
        .where(*conditions)
        .order_by(Report.created_at.desc(), Report.id)
        .limit(MAX_LISTED)
    ).all()
    entries: dict[tuple, ReportedContent] = {}
    for row, code, author in rows:
        entry = entries.setdefault(
            (row.content_id, row.decided_at),
            ReportedContent(
                id=row.id,
                server_code=code,
                kind=row.kind,
                content_id=row.content_id,
                author=author,
                text=row.text,
                reports=0,
                reasons=[],
                reported_at=row.created_at,
                decision=row.decision,
            ),
        )
        entry.reports += 1
        if row.reason:
            entry.reasons.append(row.reason)
    return list(entries.values())


def _for_admin(server: Server) -> tuple:
    """The reports `server`'s admin decides: those that wait, but not about
    the admin themselves."""
    own = [s.id for s in server.seats if s.player_id == server.admin_id]
    return (
        Report.server_id == server.id,
        Report.decision.is_(None),
        Report.author_seat_id.not_in(own),
    )


def for_server(session: Session, server: Server) -> list[ReportedContent]:
    """What `server`'s admin has to decide."""
    return _listed(session, *_for_admin(server))


def everywhere(session: Session) -> list[ReportedContent]:
    """The latest reports of every server, decided ones too."""
    return _listed(session)


def decide(
    session: Session,
    files: FileStore,
    report_id: uuid.UUID,
    remove: bool,
    server: Server | None = None,
) -> None:
    """Removes or keeps what was reported, which settles all its reports that
    wait. With `server`, only one its admin decides; without, any, also one
    that was kept before. Doesn't commit."""
    conditions = _for_admin(server) if server is not None else ()
    found = session.scalar(select(Report).where(Report.id == report_id, *conditions))
    if found is None:
        raise NothingThere("This report was decided already")
    if remove:
        _remove(session, files, found)
    # Removing also settles the reports that were decided to keep it.
    settled = Report.decision.is_(None)
    if remove:
        settled |= Report.decision == "kept"
    session.execute(
        update(Report)
        .where(Report.content_id == found.content_id, settled)
        .values(decision="removed" if remove else "kept", decided_at=utc_now())
        .execution_options(synchronize_session=False)
    )


def _remove(session: Session, files: FileStore, found: Report) -> None:
    """Takes what was reported out of the game, if it's still there."""
    match found.kind:
        case "drawing":
            drawing = session.get(Character, found.content_id)
            if drawing is not None:
                _remove_drawing(session, files, drawing)
        case "message":
            session.execute(
                update(Hurry).where(Hurry.id == found.content_id).values(message=None)
            )
        case "suggestion":
            session.execute(delete(Suggestion).where(Suggestion.id == found.content_id))
        case "comment":
            session.execute(
                delete(SuggestionComment).where(
                    SuggestionComment.id == found.content_id
                )
            )
        case "player":
            seat = session.get(ServerSeat, found.content_id)
            if seat is not None:
                rename_seat(session, seat.server, seat, f"Player {seat.position + 1}")


def _remove_drawing(session: Session, files: FileStore, drawing: Character) -> None:
    """Puts the placeholder in a drawing's place, and takes its title away,
    also from the prompt it was drawn from."""
    files.upload(
        str(drawing.id),
        _placeholder().model_dump_json().encode(),
        content_type="application/json",
        metadata={"kind": "removed"},
    )
    drawing.title = REMOVED_TITLE
    drawing.removed_at = utc_now()
    if drawing.prompt_id is not None:
        session.execute(
            update(ChallengerPrompt)
            .where(ChallengerPrompt.id == drawing.prompt_id)
            .values(title=REMOVED_TITLE)
        )


def rename_seat(session: Session, server: Server, seat: ServerSeat, name: str) -> None:
    """Gives `seat` the new `name`, numbered if someone has it already, also
    where the old one was written down. Doesn't commit."""
    old, new = seat.name, _free_name(server, seat, name)
    # The thanks for a supporting hero (`app.campaign_support.thank`).
    for gift in session.scalars(
        select(Gift).where(
            Gift.server_id == server.id,
            Gift.sender_id.is_(None),
            Gift.message.contains(" cleared world ", autoescape=True),
        )
    ):
        if gift.message.startswith(f"{old} cleared world "):
            gift.message = new + gift.message.removeprefix(old)
        if gift.message.endswith(f" with your {old}!"):
            gift.message = f"{gift.message.removesuffix(f'{old}!')}{new}!"
    if server.cancelled_by == old:
        server.cancelled_by = new
    seat.name = new


def _free_name(server: Server, seat: ServerSeat, name: str) -> str:
    """`name`, numbered from the second one on the server on."""
    taken = {s.name.casefold() for s in server.seats if s.id != seat.id}
    free, number = name, 2
    while free.casefold() in taken:
        free = f"{name} {number}"
        number += 1
    return free


def forget_player(session: Session, player: Player) -> None:
    """Deletes the blocks by and of `player`, whose account is deleted."""
    session.execute(
        delete(PlayerBlock).where(
            or_(
                PlayerBlock.blocker_id == player.id, PlayerBlock.blocked_id == player.id
            )
        )
    )


def forget_seats(session: Session, seat_ids: Iterable[uuid.UUID]) -> None:
    """Deletes what the players of `seat_ids` reported, and the reports about
    what they wrote. Those about their drawings stay: the drawings do too."""
    ids = list(seat_ids)
    session.execute(
        delete(Report).where(
            or_(
                Report.reporter_seat_id.in_(ids),
                Report.author_seat_id.in_(ids) & (Report.kind != "drawing"),
            )
        )
    )
