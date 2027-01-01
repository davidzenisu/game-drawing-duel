"""Who fights and boosts which of a day's challengers, handed out for the
whole day at once (#726): nobody meets a challenger they know from the steps
before, one they drew or one drawn from a prompt they wrote. Nothing here
reads the database: `app.fights` gives it who drew and who wrote.
"""

import random
import uuid
from collections import Counter
from dataclasses import dataclass, field

# What a pairing costs in `_cheapest_pairing`: the random part of every
# pair's cost is below 1, so all of a day's pairs together stay far below one
# own prompt, and all of its own prompts far below one pair ruled out.
_OWN_PROMPT = 1_000.0
_RULED_OUT = 1_000_000.0


@dataclass
class Handout:
    """The challengers of one day, by the seat of the artist who drew each:
    the one each seat fights, and the ones it may boost, in the order it
    sees them."""

    fights: dict[uuid.UUID, uuid.UUID] = field(default_factory=dict)
    boosts: dict[uuid.UUID, list[uuid.UUID]] = field(default_factory=dict)


def _cheapest_pairing(costs: list[list[float]]) -> list[int]:
    """The column each row gets, every column going to one row, with the
    lowest costs in all (the Hungarian algorithm, for a square `costs`)."""
    n = len(costs)
    row_price, column_price = [0.0] * (n + 1), [0.0] * (n + 1)
    # By column, from 1: its row, from 1, or 0 while it's free.
    row_of = [0] * (n + 1)
    for row in range(1, n + 1):
        row_of[0] = row
        column = 0
        lowest = [float("inf")] * (n + 1)
        came_from = [0] * (n + 1)
        seen = [False] * (n + 1)
        while row_of[column] != 0:
            seen[column] = True
            current, step, following = row_of[column], float("inf"), 0
            for c in range(1, n + 1):
                if seen[c]:
                    continue
                cost = costs[current - 1][c - 1] - row_price[current] - column_price[c]
                if cost < lowest[c]:
                    lowest[c], came_from[c] = cost, column
                if lowest[c] < step:
                    step, following = lowest[c], c
            for c in range(n + 1):
                if seen[c]:
                    row_price[row_of[c]] += step
                    column_price[c] -= step
                else:
                    lowest[c] -= step
            column = following
        while column:
            row_of[column] = row_of[came_from[column]]
            column = came_from[column]
    columns = [0] * n
    for c in range(1, n + 1):
        columns[row_of[c] - 1] = c - 1
    return columns


def hand_out(
    seats: list[uuid.UUID],
    artists: list[uuid.UUID],
    authors: dict[uuid.UUID, uuid.UUID],
    boosts: int,
    rng: random.Random,
) -> Handout:
    """Hands the challengers the `artists` among `seats` drew out to `seats`:
    one each to fight, then up to `boosts` others each to boost. `authors`
    has who wrote the prompt of each, by artist, without the premade ones.

    Nobody gets their own drawing, or one challenger twice. One from their
    own prompt only if there's no way round it, and then to boost rather
    than to fight. The artists go first, in rounds giving each of them one
    challenger: so every challenger is fought by one artist, boosted by as
    many as each other one and comes first for one of them (#373). There's
    always another round, as long as there are challengers left: everyone
    lacks their own and one per round before, and so does every challenger.
    The seats who drew none get theirs on top, spread evenly too."""
    handout = Handout(boosts={s: [] for s in seats})
    known: dict[uuid.UUID, set[uuid.UUID]] = {s: {s} for s in seats}

    def give(seat: uuid.UUID, artist: uuid.UUID, turn: int) -> None:
        known[seat].add(artist)
        if turn == 0:
            handout.fights[seat] = artist
        else:
            handout.boosts[seat].append(artist)

    def cost(seat: uuid.UUID, artist: uuid.UUID) -> float:
        if artist in known[seat]:
            return _RULED_OUT
        return rng.random() + (_OWN_PROMPT if authors.get(artist) == seat else 0)

    for turn in range(min(boosts + 1, len(artists) - 1)):
        columns = _cheapest_pairing([[cost(s, a) for a in artists] for s in artists])
        for seat, column in zip(artists, columns, strict=True):
            give(seat, artists[column], turn)

    others = [s for s in seats if s not in artists]
    rng.shuffle(others)
    for turn in range(min(boosts + 1, len(artists))):
        taken: Counter[uuid.UUID] = Counter()
        for seat in others:
            left = [a for a in artists if a not in known[seat]]
            rng.shuffle(left)
            pick = min(left, key=lambda a: (authors.get(a) == seat, taken[a]))
            taken[pick] += 1
            give(seat, pick, turn)
    return handout
