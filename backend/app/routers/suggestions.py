"""Your server's feedback board: ideas and bug reports the players post,
and upvote. Only the players of the same server and server admins
(`auth.ADMIN_PERMISSION`) see them. Authors remove their own; server admins
remove any.

Server admins also set a suggestion's status: open (the default), in
progress, rejected or in review. Once in review, its author confirms it's
fixed: it's done, and they get a pull as a gift (`app.gifts`).

Players comment on suggestions to add to them, while they're open, in
progress or in review: a flat list, oldest first. Comments aren't edited;
their authors remove their own, and server admins any. A comment written by
a server admin says so.

Server admins need no seat on a server to read its board, set a status,
comment and remove; posting, upvoting and confirming a fix are up to its
players.

What players you blocked wrote is left out (`app.moderation`)."""

import uuid

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import select, update
from sqlalchemy.orm import Session, selectinload

from app import gifts, moderation
from app.auth import ADMIN_PERMISSION, CurrentPlayer, TokenClaims
from app.deps import Code, DbSession, load_server, your_seat
from app.models import (
    Server,
    ServerSeat,
    Suggestion,
    SuggestionComment,
    SuggestionVote,
)
from app.schemas import (
    SuggestionCommentResponse,
    SuggestionCommentSubmit,
    SuggestionResponse,
    SuggestionStatusChange,
    SuggestionSubmit,
)

router = APIRouter(prefix="/servers", tags=["suggestions"])

# The pulls its author gets once they confirm their suggestion is fixed.
FIXED_REWARD_PULLS = 1

# The statuses a suggestion takes new comments in: not once rejected or done.
COMMENTABLE = ("open", "in_progress", "in_review")


def fixed_message(title: str) -> str:
    """The message of the gift for a suggestion its author confirmed."""
    return f"{title} has been fixed. Thank you for reporting it."


def _response(
    suggestion: Suggestion,
    server: Server,
    seat: ServerSeat | None,
    player: CurrentPlayer,
    claims: TokenClaims,
    blocked: set[uuid.UUID],
) -> SuggestionResponse:
    names = {s.id: s.name for s in server.seats}
    return SuggestionResponse(
        id=suggestion.id,
        kind=suggestion.kind,
        title=suggestion.title,
        description=suggestion.description,
        status=suggestion.status,
        author=names.get(suggestion.author_seat_id, "?"),
        created_at=suggestion.created_at,
        votes=len(suggestion.votes),
        comments=sum(c.author_seat_id not in blocked for c in suggestion.comments),
        voted=seat is not None and any(v.seat_id == seat.id for v in suggestion.votes),
        yours=_wrote(suggestion, seat, player),
        removable=_can_remove(suggestion, seat, player, claims),
    )


def _comment_response(
    comment: SuggestionComment,
    server: Server,
    seat: ServerSeat | None,
    player: CurrentPlayer,
    claims: TokenClaims,
) -> SuggestionCommentResponse:
    names = {s.id: s.name for s in server.seats}
    if comment.author_player is not None:
        author = comment.author_player.first_name
    else:
        author = names.get(comment.author_seat_id, "?")
    yours = _wrote(comment, seat, player)
    return SuggestionCommentResponse(
        id=comment.id,
        author=author,
        text=comment.text,
        created_at=comment.created_at,
        yours=yours,
        removable=_can_remove(comment, seat, player, claims),
        by_admin=comment.by_admin,
        reportable=not yours and comment.author_seat_id is not None,
    )


def _wrote(
    item: Suggestion | SuggestionComment,
    seat: ServerSeat | None,
    player: CurrentPlayer,
) -> bool:
    """Whether `player`, with `seat` on the server if any, wrote it."""
    if seat is not None and item.author_seat_id == seat.id:
        return True
    return isinstance(item, SuggestionComment) and item.author_player_id == player.id


def _can_remove(
    item: Suggestion | SuggestionComment,
    seat: ServerSeat | None,
    player: CurrentPlayer,
    claims: TokenClaims,
) -> bool:
    """Its author can remove a suggestion or a comment, and server admins any."""
    return _wrote(item, seat, player) or _is_admin(claims)


def _is_admin(claims: TokenClaims) -> bool:
    return ADMIN_PERMISSION in claims["permissions"]


def _board(code: str, player: CurrentPlayer, session: Session):
    """The server with `code` and your seat in it, at any phase."""
    server = load_server(session, code)
    return server, your_seat(server, player.id)


def _open_board(
    code: str, player: CurrentPlayer, claims: TokenClaims, session: Session
) -> tuple[Server, ServerSeat | None]:
    """Like `_board`, but server admins need no seat: it's None without one."""
    server = load_server(session, code)
    if _is_admin(claims) and all(s.player_id != player.id for s in server.seats):
        return server, None
    return server, your_seat(server, player.id)


def _blocked(
    session: Session, server: Server, seat: ServerSeat | None
) -> set[uuid.UUID]:
    """The seats whose suggestions and comments you don't see: those of the
    players you blocked, if you play on the server."""
    if seat is None:
        return set()
    return moderation.blocked_seats(session, server, seat.player_id)


def _suggestion(
    session: Session, server: Server, suggestion_id: uuid.UUID
) -> Suggestion:
    suggestion = session.scalar(
        select(Suggestion)
        .where(Suggestion.id == suggestion_id, Suggestion.server_id == server.id)
        .options(selectinload(Suggestion.votes), selectinload(Suggestion.comments))
    )
    if suggestion is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such suggestion")
    return suggestion


def _reloaded(
    session: Session,
    server: Server,
    seat: ServerSeat | None,
    player: CurrentPlayer,
    claims: TokenClaims,
    suggestion_id: uuid.UUID,
) -> SuggestionResponse:
    """The suggestion as you see it, after a change."""
    blocked = _blocked(session, server, seat)
    suggestion = _suggestion(session, server, suggestion_id)
    return _response(suggestion, server, seat, player, claims, blocked)


@router.get("/{code}/suggestions", response_model=list[SuggestionResponse])
def get_suggestions(
    code: Code, player: CurrentPlayer, claims: TokenClaims, session: DbSession
) -> list[SuggestionResponse]:
    """The server's suggestions, most upvoted first, then newest first."""
    server, seat = _open_board(code, player, claims, session)
    suggestions = session.scalars(
        select(Suggestion)
        .where(Suggestion.server_id == server.id)
        .options(selectinload(Suggestion.votes), selectinload(Suggestion.comments))
    ).all()
    ranked = sorted(
        suggestions, key=lambda s: (len(s.votes), s.created_at), reverse=True
    )
    blocked = _blocked(session, server, seat)
    return [
        _response(s, server, seat, player, claims, blocked)
        for s in ranked
        if s.author_seat_id not in blocked
    ]


@router.post(
    "/{code}/suggestions",
    response_model=SuggestionResponse,
    status_code=status.HTTP_201_CREATED,
)
def post_suggestion(
    code: Code,
    body: SuggestionSubmit,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionResponse:
    """Posts an idea or a bug report on the server's board."""
    server, seat = _board(code, player, session)
    suggestion = Suggestion(
        server_id=server.id,
        author_seat_id=seat.id,
        kind=body.kind,
        title=body.title,
        description=body.description,
    )
    session.add(suggestion)
    session.commit()
    return _reloaded(session, server, seat, player, claims, suggestion.id)


@router.put(
    "/{code}/suggestions/{suggestion_id}/vote", response_model=SuggestionResponse
)
def upvote(
    code: Code,
    suggestion_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionResponse:
    """Upvotes a suggestion, once; not your own. Upvoting again changes
    nothing."""
    server, seat = _board(code, player, session)
    suggestion = _suggestion(session, server, suggestion_id)
    if suggestion.author_seat_id == seat.id:
        raise HTTPException(
            status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="You can't upvote your own suggestion",
        )
    if not any(v.seat_id == seat.id for v in suggestion.votes):
        suggestion.votes.append(SuggestionVote(seat_id=seat.id))
        session.commit()
    return _reloaded(session, server, seat, player, claims, suggestion_id)


@router.delete(
    "/{code}/suggestions/{suggestion_id}/vote", response_model=SuggestionResponse
)
def take_back_vote(
    code: Code,
    suggestion_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionResponse:
    """Takes your upvote back, if you gave one."""
    server, seat = _board(code, player, session)
    suggestion = _suggestion(session, server, suggestion_id)
    for vote in [v for v in suggestion.votes if v.seat_id == seat.id]:
        suggestion.votes.remove(vote)
    session.commit()
    return _reloaded(session, server, seat, player, claims, suggestion_id)


@router.delete(
    "/{code}/suggestions/{suggestion_id}", status_code=status.HTTP_204_NO_CONTENT
)
def remove_suggestion(
    code: Code,
    suggestion_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> None:
    """Removes a suggestion and its upvotes: your own, or any for server
    admins."""
    server, seat = _open_board(code, player, claims, session)
    suggestion = _suggestion(session, server, suggestion_id)
    if not _can_remove(suggestion, seat, player, claims):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            detail="Only its author or a server admin can remove a suggestion",
        )
    session.delete(suggestion)
    session.commit()


@router.put(
    "/{code}/suggestions/{suggestion_id}/status", response_model=SuggestionResponse
)
def set_status(
    code: Code,
    suggestion_id: uuid.UUID,
    body: SuggestionStatusChange,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionResponse:
    """Sets a suggestion's status, for server admins: open, in progress,
    rejected or in review. A done one keeps its status."""
    server, seat = _open_board(code, player, claims, session)
    if not _is_admin(claims):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            detail="Only a server admin can set a suggestion's status",
        )
    suggestion = _suggestion(session, server, suggestion_id)
    if suggestion.status == "done":
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="This suggestion is done already"
        )
    suggestion.status = body.status
    session.commit()
    return _reloaded(session, server, seat, player, claims, suggestion_id)


@router.post(
    "/{code}/suggestions/{suggestion_id}/fixed", response_model=SuggestionResponse
)
def confirm_fixed(
    code: Code,
    suggestion_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionResponse:
    """Confirms your suggestion in review is fixed: it's done, and you get
    a pull as a gift to accept. Only once."""
    server, seat = _board(code, player, session)
    suggestion = _suggestion(session, server, suggestion_id)
    if suggestion.author_seat_id != seat.id:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            detail="Only its author can confirm a suggestion is fixed",
        )
    # Only from in review, and once, even on two devices at once.
    done = session.execute(
        update(Suggestion)
        .where(Suggestion.id == suggestion.id, Suggestion.status == "in_review")
        .values(status="done")
    )
    if done.rowcount == 0:
        session.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT, detail="This suggestion isn't in review"
        )
    # Commits the status with the gift.
    gifts.send(
        session,
        sender_id=None,
        message=fixed_message(suggestion.title),
        pulls=FIXED_REWARD_PULLS,
        server=server,
        positions=[seat.position],
    )
    session.expire_all()
    return _reloaded(session, server, seat, player, claims, suggestion_id)


@router.get(
    "/{code}/suggestions/{suggestion_id}/comments",
    response_model=list[SuggestionCommentResponse],
)
def get_comments(
    code: Code,
    suggestion_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> list[SuggestionCommentResponse]:
    """A suggestion's comments, oldest first."""
    server, seat = _open_board(code, player, claims, session)
    suggestion = _suggestion(session, server, suggestion_id)
    blocked = _blocked(session, server, seat)
    return [
        _comment_response(c, server, seat, player, claims)
        for c in suggestion.comments
        if c.author_seat_id not in blocked
    ]


@router.post(
    "/{code}/suggestions/{suggestion_id}/comments",
    response_model=SuggestionCommentResponse,
    status_code=status.HTTP_201_CREATED,
)
def post_comment(
    code: Code,
    suggestion_id: uuid.UUID,
    body: SuggestionCommentSubmit,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> SuggestionCommentResponse:
    """Comments on a suggestion, while it's open, in progress or in review.
    A server admin without a seat comments with their account's first name."""
    server, seat = _open_board(code, player, claims, session)
    suggestion = _suggestion(session, server, suggestion_id)
    if suggestion.status not in COMMENTABLE:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            detail="This suggestion takes no more comments",
        )
    comment = SuggestionComment(
        author_seat_id=None if seat is None else seat.id,
        author_player=player if seat is None else None,
        by_admin=_is_admin(claims),
        text=body.text,
    )
    suggestion.comments.append(comment)
    session.commit()
    return _comment_response(comment, server, seat, player, claims)


@router.delete(
    "/{code}/suggestions/{suggestion_id}/comments/{comment_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
def remove_comment(
    code: Code,
    suggestion_id: uuid.UUID,
    comment_id: uuid.UUID,
    player: CurrentPlayer,
    claims: TokenClaims,
    session: DbSession,
) -> None:
    """Removes a comment: your own, or any for server admins."""
    server, seat = _open_board(code, player, claims, session)
    suggestion = _suggestion(session, server, suggestion_id)
    comment = next((c for c in suggestion.comments if c.id == comment_id), None)
    if comment is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="No such comment")
    if not _can_remove(comment, seat, player, claims):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            detail="Only its author or a server admin can remove a comment",
        )
    suggestion.comments.remove(comment)
    session.commit()
