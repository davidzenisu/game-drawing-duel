"""Shared and supporting heroes in the campaign (`app.campaign`).

Every player can share one of their heroes (`CampaignSharedHero`), or none,
and change it any time. Before the first fight of an attempt at a stage, a
player can borrow another player's shared hero, one they own no copy of, as
the attempt's supporting hero (`CampaignProgress.support`). It's locked in
for the attempt as it was then, with its owner's upgrades, even if its owner
shares another hero meanwhile, and fights as one of theirs: one of the 4,
once per stage, with the same team rules. A retry and a clear end it.

A player's first clear of a stage with a supporting hero picked, whether or
not it fought, gives its owner `campaign.SUPPORT_STARS` stars, as a gift
to accept on the notification board. It's sent once per player and stage
(its `Gift.reason`), even if their progress is reset.
"""

import uuid
from dataclasses import dataclass

from sqlalchemy import select
from sqlalchemy.orm import Session

from app import campaign, pulls, upgrades
from app.models import (
    CampaignSharedHero,
    CampaignWorld,
    Character,
    Gift,
    GiftDelivery,
    Server,
    ServerSeat,
)

# The longest gift message (`Gift.message`).
MAX_MESSAGE = 200


class SupportError(Exception):
    pass


@dataclass(frozen=True)
class Shared:
    """A player's shared hero: its owner, the character and the owner's
    upgrades (`app.rules.UpgradeEffect` values) and element for it."""

    owner: ServerSeat
    character: Character
    upgrades: list[str]
    element: str | None


def shared(session: Session, server: Server) -> dict[uuid.UUID, Shared]:
    """The shared heroes of the server's players, by their owner's seat id.
    A hero its owner no longer owns isn't shared."""
    seats = {s.id: s for s in server.seats}
    rows = list(
        session.scalars(
            select(CampaignSharedHero).where(CampaignSharedHero.seat_id.in_(seats))
        )
    )
    characters = {
        c.id: c
        for c in session.scalars(
            select(Character).where(Character.id.in_([r.character_id for r in rows]))
        )
    }
    result = {}
    for row in rows:
        owner = seats[row.seat_id]
        if row.character_id not in pulls.copies(session, owner):
            continue
        unlocked = upgrades.unlocked(session, owner.id).get(row.character_id)
        result[owner.id] = Shared(
            owner=owner,
            character=characters[row.character_id],
            upgrades=[str(e) for e in unlocked.shown] if unlocked else [],
            element=str(unlocked.element) if unlocked and unlocked.element else None,
        )
    return result


def share(session: Session, seat: ServerSeat, character_id: uuid.UUID | None) -> None:
    """Shares one of the seat's heroes, or none. The caller commits."""
    row = session.scalar(
        select(CampaignSharedHero).where(CampaignSharedHero.seat_id == seat.id)
    )
    if character_id is None:
        if row is not None:
            session.delete(row)
        return
    if character_id not in pulls.copies(session, seat):
        raise SupportError("Share a hero you own")
    if row is None:
        session.add(CampaignSharedHero(seat_id=seat.id, character_id=character_id))
    else:
        row.character_id = character_id


def support(session: Session, seat: ServerSeat, owner_position: int) -> dict:
    """The supporting hero `seat` borrows from the player at
    `owner_position`, locked in as `CampaignProgress.support`."""
    owner = next((s for s in seat.server.seats if s.position == owner_position), None)
    if owner is None or owner.id == seat.id:
        raise SupportError("Borrow the hero of another player")
    hero = shared(session, seat.server).get(owner.id)
    if hero is None:
        raise SupportError(f"{owner.name} shares no hero")
    if hero.character.id in pulls.copies(session, seat):
        raise SupportError("You own this hero: borrow one you don't have")
    return {
        "hero": str(hero.character.id),
        "owner": str(owner.id),
        "upgrades": hero.upgrades,
        "element": hero.element,
    }


def locked(server: Server, support: dict, character: Character) -> Shared | None:
    """The supporting hero locked in for an attempt
    (`CampaignProgress.support`, its `character`), as it was when picked;
    None if its owner's seat is gone."""
    owner = next((s for s in server.seats if str(s.id) == support["owner"]), None)
    if owner is None:
        return None
    return Shared(owner, character, support["upgrades"], support["element"])


def reason(seat: ServerSeat, world: CampaignWorld, stage: int) -> str:
    """The `Gift.reason` of the stars for `seat`'s first clear of a stage
    with a supporting hero."""
    return f"campaign-support:{seat.id}:{world.week}:{stage}"


def thank(
    session: Session,
    seat: ServerSeat,
    world: CampaignWorld,
    stage: campaign.Stage,
    support: dict,
) -> None:
    """Sends the supporting hero's owner their stars for `seat`'s first
    clear of `stage`, unless they were sent already. The caller commits."""
    key = reason(seat, world, stage.number)
    if session.scalar(select(Gift.id).where(Gift.reason == key)) is not None:
        return
    owner = next((s for s in seat.server.seats if str(s.id) == support["owner"]), None)
    if owner is None:
        return
    hero = session.get(Character, uuid.UUID(support["hero"]))
    cleared = f"{seat.name} cleared stage {stage.number} of {world.name}"
    message = (
        f"{cleared} with your hero {hero.subject.name}, {hero.title}. "
        "Thanks for the help!"
    )
    if len(message) > MAX_MESSAGE:
        message = f"{cleared} with your hero. Thanks for the help!"[:MAX_MESSAGE]
    session.add(
        Gift(
            message=message,
            pulls=0,
            stars=campaign.SUPPORT_STARS,
            server_id=seat.server_id,
            reason=key,
            deliveries=[GiftDelivery(seat_id=owner.id)],
        )
    )
