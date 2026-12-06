"""Where the app's randomness comes from: the system's in the game, which
nobody can predict, and a seeded generator in tests (`seeded`), so every
test run gets the same pulls, setup, IDs and chance keyed on them.

Nothing but the tests seeds it: there's no setting or variable for it, so a
real server can't be made predictable.
"""

import random
import uuid
from collections.abc import Iterator
from contextlib import contextmanager

_seeded: random.Random | None = None


def rng() -> random.Random:
    """A generator for a choice nobody may predict: the system's, or the
    seeded one in tests."""
    return random.SystemRandom() if _seeded is None else _seeded


def new_id() -> uuid.UUID:
    """A new random ID (a version 4 UUID), the default of every model's."""
    if _seeded is None:
        return uuid.uuid4()
    return uuid.UUID(int=_seeded.getrandbits(128), version=4)


@contextmanager
def seeded(seed: int | str) -> Iterator[None]:
    """Within it, the randomness of `rng` and `new_id` comes from `seed`.
    For tests only."""
    global _seeded
    previous, _seeded = _seeded, random.Random(seed)
    try:
        yield
    finally:
        _seeded = previous
