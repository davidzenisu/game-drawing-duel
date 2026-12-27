"""A per-request cache of values the same request asks for several times,
like who draws which prompt or which challenger a seat fights: `/today`
asks for them in the completion passes, then again for each part of its
response.

The values live in the session (`Session.info`), so a request never sees
another's. They're dropped whenever the session writes or ends its
transaction (flush, commit, rollback): a value is only reused while nothing
it could depend on has changed.
"""

from collections.abc import Callable, Hashable

from sqlalchemy import event
from sqlalchemy.orm import Session

_KEY = "request_cache"


def cached[T](session: Session, key: Hashable, compute: Callable[[], T]) -> T:
    """The value of `key` computed earlier in this transaction, or
    `compute()`'s, kept for the next ask."""
    values = session.info.setdefault(_KEY, {})
    if key not in values:
        values[key] = compute()
    return values[key]


def preload(session: Session, key: Hashable, value: object) -> None:
    """Keeps `value` for `key`, loaded together with others in one query,
    unless it's already kept."""
    session.info.setdefault(_KEY, {}).setdefault(key, value)


def clear(session: Session) -> None:
    session.info.pop(_KEY, None)


@event.listens_for(Session, "after_flush")
def _after_flush(session: Session, _flush_context: object) -> None:
    clear(session)


@event.listens_for(Session, "after_commit")
def _after_commit(session: Session) -> None:
    clear(session)


@event.listens_for(Session, "after_soft_rollback")
def _after_rollback(session: Session, _previous_transaction: object) -> None:
    clear(session)
