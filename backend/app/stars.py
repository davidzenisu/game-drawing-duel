"""Stars, the currency players collect: for writing a challenger title,
drawing a challenger and winning a fight (`rules.STARS_FOR_PROMPT`, …),
and, for its artist, the victory stars of every fight a challenger won, to
collect once the fight's day is over (`challenger_stars`). Stars buy pulls, any
time (`buy_pulls`): a pull tops up the ones it's short of with them. They
also pay for drawing today's challenger again (`pay_challenger_retry`).
Each reward is a `StarGrant` with a reason that names it, so it's never
awarded twice."""

import uuid

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models import PullGrant, StarGrant
from app.rules import CHALLENGER_RETRY_STARS, STARS_PER_PULL


def grant(seat_id: uuid.UUID, reason: str, stars: int) -> StarGrant:
    """The grant of `stars` for `reason`, to add to the session."""
    return StarGrant(seat_id=seat_id, reason=reason, stars=stars)


def balance(session: Session, seat_id: uuid.UUID) -> int:
    """The stars the seat has."""
    return session.scalar(
        select(func.coalesce(func.sum(StarGrant.stars), 0)).where(
            StarGrant.seat_id == seat_id
        )
    )


def granted(session: Session, seat_id: uuid.UUID, reasons: list[str]) -> set[str]:
    """Which of `reasons` the seat was granted stars for already."""
    if not reasons:
        return set()
    return set(
        session.scalars(
            select(StarGrant.reason).where(
                StarGrant.seat_id == seat_id, StarGrant.reason.in_(reasons)
            )
        )
    )


def challenger_stars(record, seat_id: uuid.UUID) -> list[tuple[str, int]]:
    """The stars `seat_id` gets for its challenger of `record`
    (`fights.ChallengerRecord`): the victory stars of each decided fight it
    won, by reason; none for a tie. None for someone else's challenger."""
    if record.challenger.artist_seat_id != seat_id:
        return []
    return [
        (f"challenger-won:{fight.id}", stars) for fight, stars in record.won if stars
    ]


class CantBuyPull(Exception):
    pass


def buy_pulls(session: Session, seat_id: uuid.UUID, count: int) -> None:
    """Spends `rules.STARS_PER_PULL` stars on each of `count` pulls, whether
    or not the seat has pulls left. Each purchase is numbered, so the same
    one never counts twice. The caller commits (and locks the seat, so two
    purchases at once don't take the same numbers)."""
    if count <= 0:
        return
    if balance(session, seat_id) < count * STARS_PER_PULL:
        raise CantBuyPull(
            f"{count} {'pull costs' if count == 1 else 'pulls cost'} "
            f"{count * STARS_PER_PULL} stars"
        )
    bought = session.scalar(
        select(func.count()).where(
            StarGrant.seat_id == seat_id, StarGrant.reason.like("pull:%")
        )
    )
    for n in range(bought + 1, bought + count + 1):
        session.add(grant(seat_id, f"pull:{n}", -STARS_PER_PULL))
        session.add(PullGrant(seat_id=seat_id, reason=f"stars:{n}"))
    session.flush()


class CantRetry(Exception):
    pass


def _retry_reason(day: int, n: int) -> str:
    return f"challenger-retry:day-{day}:{n}"


def challenger_retries(session: Session, seat_id: uuid.UUID, day: int) -> int:
    """How many times the seat paid to draw `day`'s challenger again."""
    return session.scalar(
        select(func.count()).where(
            StarGrant.seat_id == seat_id,
            StarGrant.reason.like(f"challenger-retry:day-{day}:%"),
        )
    )


def next_retry_stars(retries: int) -> int | None:
    """What the next retry of a day costs after `retries`, or None once
    they're all used (`rules.CHALLENGER_RETRY_STARS`)."""
    if retries >= len(CHALLENGER_RETRY_STARS):
        return None
    return CHALLENGER_RETRY_STARS[retries]


def pay_challenger_retry(session: Session, seat_id: uuid.UUID, day: int) -> None:
    """Spends the stars for the next retry of `day`'s challenger drawing.
    Each retry is numbered, so the same one is never paid twice. The caller
    commits (and locks the seat, so two retries at once don't take the same
    number)."""
    retries = challenger_retries(session, seat_id, day)
    price = next_retry_stars(retries)
    if price is None:
        raise CantRetry("You retried today's drawing as often as you can")
    if balance(session, seat_id) < price:
        raise CantRetry(f"A retry costs {price} {'star' if price == 1 else 'stars'}")
    session.add(grant(seat_id, _retry_reason(day, retries + 1), -price))
    session.flush()
