import logging
from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.account_deletion import delete_account
from app.auth import ADMIN_PERMISSION, CONTENT_PERMISSION, Auth0Subject, TokenClaims
from app.auth0_management import AccountsUnavailable, Auth0Users
from app.database import get_db, utc_now
from app.models import Player, TutorialSeen
from app.schemas import MeResponse, PlayerUpdate
from app.storage import Files, delete_many_quietly
from app.terms import TERMS_VERSION

logger = logging.getLogger("app")

router = APIRouter(prefix="/me", tags=["players"])


def _find(session: Session, subject: str) -> Player | None:
    return session.scalar(select(Player).where(Player.auth0_id == subject))


def _me(session: Session, player: Player, claims: dict) -> MeResponse:
    return MeResponse(
        id=player.id,
        first_name=player.first_name,
        created_at=player.created_at,
        can_edit_content=CONTENT_PERMISSION in claims["permissions"],
        can_manage_servers=ADMIN_PERMISSION in claims["permissions"],
        terms_accepted=player.terms_version == TERMS_VERSION,
        tutorials_seen=list(
            session.scalars(
                select(TutorialSeen.key)
                .where(TutorialSeen.player_id == player.id)
                .order_by(TutorialSeen.seen_at, TutorialSeen.key)
            )
        ),
    )


def _signed_up(session: Session, subject: str) -> Player:
    player = _find(session, subject)
    if player is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Not signed up yet",
        )
    return player


@router.get("", response_model=MeResponse)
def get_me(
    subject: Auth0Subject,
    claims: TokenClaims,
    session: Annotated[Session, Depends(get_db)],
) -> MeResponse:
    """The signed-in player. 404 until they finished signing up."""
    return _me(session, _signed_up(session, subject), claims)


def _update(player: Player, update: PlayerUpdate) -> None:
    player.first_name = update.first_name
    if update.accept_terms and player.terms_version != TERMS_VERSION:
        player.terms_version = TERMS_VERSION
        player.terms_accepted_at = utc_now()


@router.put("", response_model=MeResponse)
def put_me(
    update: PlayerUpdate,
    subject: Auth0Subject,
    claims: TokenClaims,
    session: Annotated[Session, Depends(get_db)],
) -> MeResponse:
    """Finishes signing up by picking a first name, or changes it later, and
    accepts the terms of use.

    The first call creates the player and links it to the Auth0 account.
    """
    player = _find(session, subject)
    if player is None:
        player = Player(auth0_id=subject)
        _update(player, update)
        session.add(player)
        try:
            session.commit()
        except IntegrityError:
            # Signed up concurrently, e.g. from two tabs: update that record.
            session.rollback()
            player = _find(session, subject)
            if player is None:
                raise
            _update(player, update)
            session.commit()
    else:
        _update(player, update)
        session.commit()
    session.refresh(player)
    return _me(session, player, claims)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
def delete_me(
    subject: Auth0Subject,
    accounts: Auth0Users,
    files: Files,
    session: Annotated[Session, Depends(get_db)],
) -> None:
    """Deletes your account for good: your sign-in, your data and your
    drawings.

    Running games go on for the others: your seat becomes "Deleted player"
    and your drawings stay there. Servers that haven't started yet are
    cancelled, and those nobody else plays on are deleted. If the sign-in
    can't be deleted, nothing is, so you can try again.
    """
    player = session.scalar(
        select(Player).where(Player.auth0_id == subject).with_for_update()
    )
    character_ids = delete_account(session, player) if player is not None else []
    # Before the commit: should that fail, deleting the user again is fine.
    try:
        accounts.delete(subject)
    except AccountsUnavailable as error:
        session.rollback()
        logger.exception("Deleting an Auth0 user failed")
        raise HTTPException(
            status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Your account couldn't be deleted. Try again in a moment.",
        ) from error
    session.commit()
    delete_many_quietly(files, [str(i) for i in character_ids])


TutorialKey = Annotated[str, Path(pattern=r"^[a-z0-9-]{1,40}$")]


@router.put("/tutorials/{key}", response_model=MeResponse)
def see_tutorial(
    key: TutorialKey,
    subject: Auth0Subject,
    claims: TokenClaims,
    session: Annotated[Session, Depends(get_db)],
) -> MeResponse:
    """Marks a tutorial as seen, so the app doesn't show it again on any
    device. Seeing it again changes nothing."""
    player = _signed_up(session, subject)
    try:
        with session.begin_nested():
            session.add(TutorialSeen(player_id=player.id, key=key))
    except IntegrityError:
        pass  # Seen already, maybe at the same time on another device.
    session.commit()
    return _me(session, player, claims)
