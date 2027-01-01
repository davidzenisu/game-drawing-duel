"""Nobody boosts or fights a challenger they know from the steps before: one
they drew, one drawn from a prompt they wrote or, in a fight, one they could
boost (#726)."""

import random
import unittest
import uuid
from collections import Counter
from datetime import timedelta
from unittest.mock import patch

from app import days, fights, handout
from app.models import Character, Server, ServerSeat
from tests.test_shuffle import HandoutTestCase


class PairingTests(unittest.TestCase):
    def hand_out(
        self, players: int, writers: set[int], drawers: set[int], seed: int
    ) -> tuple[handout.Handout, dict[uuid.UUID, uuid.UUID]]:
        """A hand-out with `writers`' prompts drawn by each other, as
        `days._hand_out` does, and who wrote each one drawn, by artist."""
        rng = random.Random(seed)
        seats = [uuid.UUID(int=i + 1) for i in range(players)]
        wrote = sorted(writers)
        order = wrote[:]
        while len(wrote) > 1 and any(a == d for a, d in zip(wrote, order, strict=True)):
            rng.shuffle(order)
        authors = {
            seats[d]: seats[a]
            for a, d in zip(wrote, order, strict=True)
            if d in drawers and a != d
        }
        artists = [seats[i] for i in sorted(drawers)]
        return handout.hand_out(seats, artists, authors, 3, rng), authors

    def own_prompts(
        self, handed_out: handout.Handout, authors: dict[uuid.UUID, uuid.UUID]
    ) -> tuple[int, int]:
        """How many fights and boosts are from a player's own prompt."""
        fought = sum(authors.get(a) == s for s, a in handed_out.fights.items())
        boosted = sum(
            authors.get(a) == s for s, given in handed_out.boosts.items() for a in given
        )
        return fought, boosted

    def test_with_six_or_more_players_nobody_meets_their_own_prompt(self) -> None:
        for players in range(6, 11):
            everyone = set(range(players))
            for seed in range(40):
                result = self.hand_out(players, everyone, everyone, seed)
                self.assertEqual(self.own_prompts(*result), (0, 0), (players, seed))

    def test_with_five_only_the_last_to_boost_is_from_their_own_prompt(self) -> None:
        for seed in range(40):
            handed_out, authors = self.hand_out(5, set(range(5)), set(range(5)), seed)
            self.assertEqual(self.own_prompts(handed_out, authors), (0, 5))
            for seat, given in handed_out.boosts.items():
                self.assertEqual([authors[a] == seat for a in given], [0, 0, 1])

    def test_skipped_days_keep_it_even(self) -> None:
        """However many skip their prompt or drawing: no own drawing, nothing
        twice, and as many boosters for every challenger (#373)."""
        for seed in range(400):
            rng = random.Random(seed)
            players = rng.randint(5, 10)
            writers = set(rng.sample(range(players), rng.randint(0, players)))
            drawers = set(rng.sample(range(players), rng.randint(0, players)))
            with self.subTest(players=players, writers=writers, drawers=drawers):
                handed_out, authors = self.hand_out(players, writers, drawers, seed)
                artists = [uuid.UUID(int=i + 1) for i in sorted(drawers)]
                drew = len(artists)
                for number in range(1, players + 1):
                    seat = uuid.UUID(int=number)
                    met = handed_out.boosts[seat][:]
                    if seat in handed_out.fights:
                        met.append(handed_out.fights[seat])
                    self.assertNotIn(seat, met)
                    self.assertEqual(len(met), len(set(met)))
                    others = drew - (seat in artists)
                    self.assertEqual(len(met), min(4, others))
                fought = Counter(handed_out.fights.get(a) for a in artists)
                boosted = Counter(b for a in artists for b in handed_out.boosts[a])
                if drew > 1:
                    self.assertEqual(fought, Counter(artists))
                boosters = max(0, min(3, drew - 2))
                self.assertEqual(
                    boosted, Counter({a: boosters for a in artists if boosters})
                )
                if drew >= 4:
                    self.assertEqual(self.own_prompts(handed_out, authors)[0], 0)

    def test_the_pairing_is_the_cheapest(self) -> None:
        self.assertEqual(
            handout._cheapest_pairing([[1, 2, 9], [1, 5, 9], [9, 3, 4]]), [1, 0, 2]
        )
        self.assertEqual(handout._cheapest_pairing([]), [])


class UnseenChallengersTests(HandoutTestCase):
    """The same through the steps themselves, in a server's database."""

    def draw(self, server: Server, day: int) -> dict[uuid.UUID, uuid.UUID]:
        """Everyone draws on `day`: who wrote their prompt, by artist."""
        authors = {}
        for seat in days.active_seats(server):
            prompt = days.prompt_to_draw(self.session, server, day, seat)
            authors[seat.id] = prompt.author.id
            self.session.add(
                Character(
                    server_id=server.id,
                    artist_seat_id=seat.id,
                    subject_seat_id=prompt.subject.id,
                    title=prompt.title,
                    rarity="challenger",
                    prompt=prompt.title,
                    prompt_id=prompt.prompt_id,
                    day=day,
                )
            )
        self.session.commit()
        return authors

    def steps(
        self, server: Server, drawn_day: int, seat: ServerSeat
    ) -> tuple[list[uuid.UUID], uuid.UUID]:
        """The artists of what `seat` boosts and fights."""
        targets = fights.boost_targets(self.session, server, drawn_day + 1, seat)
        fought = fights.fight_challenger(self.session, server, drawn_day + 2, seat)
        assert fought is not None
        return [c.artist_seat_id for c in targets], fought.artist_seat_id

    def test_nobody_meets_a_challenger_they_know(self) -> None:
        players = 7
        server = self.server(players)
        seats = days.active_seats(server)
        fought_by_alex = set()
        with patch("app.rules.UNSEEN_CHALLENGERS_FROM", days.date_of_day(server, 1)):
            for prompt_day in range(1, 11):
                self.write(
                    server, prompt_day, {a: (a + 1) % players for a in range(players)}
                )
                authors = self.draw(server, prompt_day + 1)
                for seat in seats:
                    boosted, fought = self.steps(server, prompt_day + 1, seat)
                    self.assertEqual(len(boosted), 3)
                    for artist in [*boosted, fought]:
                        self.assertNotEqual(artist, seat.id, "not your drawing")
                        self.assertNotEqual(authors[artist], seat.id, "nor your prompt")
                    self.assertNotIn(fought, boosted)
                    self.assertEqual(
                        self.steps(server, prompt_day + 1, seat),
                        (boosted, fought),
                        "the same every time it's asked",
                    )
                fought_by_alex.add(self.steps(server, prompt_day + 1, seats[0])[1])
        self.assertGreater(len(fought_by_alex), 3, "fresh every day")

    def test_challengers_drawn_before_keep_their_order(self) -> None:
        server = self.server(6)
        self.write(server, 1, {a: (a + 1) % 6 for a in range(6)})
        self.draw(server, 2)
        seats = days.active_seats(server)

        def steps_from(drawn_day: int) -> list:
            first = days.date_of_day(server, 1) + timedelta(days=drawn_day - 1)
            with patch("app.rules.UNSEEN_CHALLENGERS_FROM", first):
                return [self.steps(server, 2, s) for s in seats]

        before = steps_from(40)
        self.assertEqual(steps_from(3), before, "boosted and fought after the start")
        self.assertNotEqual(steps_from(2), before)


if __name__ == "__main__":
    unittest.main()
