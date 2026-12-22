"""Simulates Arena weeks to check how much one voter weighs in the Arena's
ratings (#381).

The Arena's ratings come from all of its votes at once (Bradley–Terry,
`rules.arena_ratings`); with every vote weighing the same, a player who
votes 10 times as much as the others has 10 times their say, and the top 3
crowned follow their taste. Each voter now weighs
`rules.ARENA_VOTER_WEIGHT_CAP` votes at most (`rules.arena_voter_weight`).

This plays whole Arenas with the Arena's own pair picking
(`app.arena._matchups`) and daily cap (`rules.arena_daily_cap`), with
player 0 a "grinder" who votes up to the cap every day, while the others
vote the daily pack, some days more. It crowns the top 3 with every vote
weighing one and with the voters' weights (`app.arena.standings`), and
counts how many of each voter's own favourite 3 (by their taste) are
crowned, and how many of everyone's together (the crowd's: by the average
of what each voter sees).

Run from `backend/`:

    uv run python -m simulations.arena_ratings [--weeks N] [--players 5 7 10]

The model is `simulations.win_rates`' (qualities, tastes, logistic noise,
draws when it's close, the pack and some more), with tastes varying more
from voter to voter (`TASTE`), since that's where a grinder's weight shows.
"""

import argparse
import random
import statistics
import uuid
from types import SimpleNamespace

from app import arena, rules
from simulations.win_rates import (
    CHALLENGERS_PER_PLAYER,
    CLOSE,
    DAILY_VOTES,
    WEEKLY_HEROES,
    _beats,
)

TASTE = 1.0


def _top(score: dict[uuid.UUID, float], count: int = 3) -> set[uuid.UUID]:
    return set(sorted(score, key=lambda c: -score[c])[:count])


def simulate_week(players: int, rng: random.Random) -> dict[str, list[float]]:
    """One Arena's share of each one's favourite 3 crowned, by way of
    weighing the votes."""
    seats = [
        SimpleNamespace(id=uuid.UUID(int=rng.getrandbits(128))) for _ in range(players)
    ]
    entries = []
    quality = {}
    for artist in range(players):
        for _ in range(CHALLENGERS_PER_PLAYER):
            subject = rng.choice([p for p in range(players) if p != artist])
            c = SimpleNamespace(
                id=uuid.UUID(int=rng.getrandbits(128)),
                artist_seat_id=seats[artist].id,
                subject_seat_id=seats[subject].id,
            )
            entries.append(c)
            quality[c.id] = rng.gauss(0, 1)
    rng.shuffle(entries)
    entries = entries[WEEKLY_HEROES:]
    seen = {
        (v, c.id): quality[c.id] + rng.gauss(0, TASTE)
        for v in range(players)
        for c in entries
    }

    server = SimpleNamespace(id=uuid.UUID(int=rng.getrandbits(128)))
    votes: list[SimpleNamespace] = []
    pairs = {v: len(arena._pairs(entries, seats[v])) for v in range(players)}
    cast = dict.fromkeys(range(players), 0)
    for day in range(1, arena.DAYS + 1):
        for v in rng.sample(range(players), players):
            cap = rules.arena_daily_cap(pairs[v] - cast[v], arena.DAYS - day + 1)
            count = cap if v == 0 else min(cap, rng.choice(DAILY_VOTES))
            voted = {(m.first_id, m.second_id) for m in arena._mine(votes, seats[v])}
            tally = arena.Tally.of(entries, votes)
            for a, b in arena._matchups(
                server, seats[v], day, entries, voted, tally, count
            ):
                diff = seen[(v, a.id)] - seen[(v, b.id)]
                winner = None
                if abs(diff) >= CLOSE or rng.random() < 0.5:
                    winner = a if rng.random() < _beats(diff) else b
                first, second = arena._pair(a.id, b.id)
                votes.append(
                    SimpleNamespace(
                        voter_seat_id=seats[v].id,
                        first_id=first,
                        second_id=second,
                        winner_id=None if winner is None else winner.id,
                    )
                )
                cast[v] += 1

    favourites = [
        _top({c.id: seen[(v, c.id)] for c in entries}) for v in range(players)
    ]
    crowd = _top(
        {
            c.id: statistics.fmean(seen[(v, c.id)] for v in range(players))
            for c in entries
        }
    )
    crowned = {
        "every vote one": _crowned(entries, votes, cap=None),
        "weighted": _crowned(entries, votes, cap=rules.ARENA_VOTER_WEIGHT_CAP),
    }
    result = {"grinder's share of the votes": [cast[0] / sum(cast.values())]}
    for name, top in crowned.items():
        result[f"{name}: grinder"] = [len(favourites[0] & top) / 3]
        result[f"{name}: others"] = [
            statistics.fmean(len(f & top) / 3 for f in favourites[1:])
        ]
        result[f"{name}: crowd"] = [len(crowd & top) / 3]
    return result


def _crowned(
    entries: list[SimpleNamespace], votes: list[SimpleNamespace], cap: float | None
) -> set[uuid.UUID]:
    """The top 3 `arena.standings` crowns with each voter weighing `cap`
    votes at most, or every vote weighing one without it."""
    saved = rules.ARENA_VOTER_WEIGHT_CAP
    rules.ARENA_VOTER_WEIGHT_CAP = float("inf") if cap is None else cap
    try:
        ranked = arena.standings(entries, votes)
    finally:
        rules.ARENA_VOTER_WEIGHT_CAP = saved
    return {s.challenger.id for s in ranked if s.qualified}.intersection(
        s.challenger.id for s in ranked[: len(rules.ARENA_RARITIES)]
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--weeks", type=int, default=20)
    parser.add_argument("--seed", type=int, default=381)
    parser.add_argument("--players", type=int, nargs="*", default=[5, 7, 10])
    args = parser.parse_args()
    rng = random.Random(args.seed)
    print(
        "Share of each one's favourite 3 crowned (player 0 a grinder; "
        "by chance: about 3 / challengers)"
    )
    for players in args.players:
        totals: dict[str, list[float]] = {}
        for _ in range(args.weeks):
            for key, values in simulate_week(players, rng).items():
                totals.setdefault(key, []).extend(values)
        share = statistics.fmean(totals.pop("grinder's share of the votes"))
        print(
            f"\n## {players} players, {args.weeks} weeks: "
            f"the grinder casts {share:.0%} of the votes"
        )
        print("| votes | grinder | others | crowd |")
        print("|---|---|---|---|")
        for name in ("every vote one", "weighted"):
            row = [
                statistics.fmean(totals[f"{name}: {who}"])
                for who in ("grinder", "others", "crowd")
            ]
            print(f"| {name} | " + " | ".join(f"{x:.0%}" for x in row) + " |")


if __name__ == "__main__":
    main()
