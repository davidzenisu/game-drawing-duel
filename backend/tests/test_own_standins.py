"""A player who wrote no challenger prompt draws the premade one standing in
for theirs, not a prompt another player wrote: only the prompts written are
handed round, so skipping costs nobody else (#384)."""

import random
import unittest

from app import days, setup
from app.models import Server
from tests.test_shuffle import HandoutTestCase, unavoidable_clashes


class OwnStandinTests(HandoutTestCase):
    def server(
        self,
        players: int,
        shuffled_from_day: int | None = 1,
        own_standins_from_day: int | None = 1,
    ) -> Server:
        server = super().server(players, shuffled_from_day)
        server.own_standins_from_day = own_standins_from_day
        self.session.commit()
        return server

    def drawn(self, server: Server, prompt_day: int) -> dict[str, days.PromptToDraw]:
        return {
            drawer.name: days.prompt_to_draw(self.session, server, prompt_day + 1, drawer)
            for drawer in days.active_seats(server)
        }

    def test_skippers_draw_their_own_premade_prompt_and_writers_each_others(self) -> None:
        rng = random.Random(384)
        for players in range(3, 11):
            for shuffled_from_day in (1, None):
                server = self.server(players, shuffled_from_day)
                for day in range(1, 12):
                    writers = [a for a in range(players) if rng.random() < 0.6]
                    self.write(
                        server,
                        day,
                        {a: rng.choice([s for s in range(players) if s != a]) for a in writers},
                    )
                    drawn = self.drawn(server, day)
                    names = [s.name for s in days.active_seats(server)]
                    writer_names = {names[a] for a in writers}
                    if len(writer_names) == 1:
                        continue  # See the lone prompt's test.
                    for drawer, prompt in drawn.items():
                        self.assertIsNotNone(prompt)
                        if drawer in writer_names:
                            self.assertFalse(prompt.premade, "a written prompt")
                            self.assertIn(prompt.author.name, writer_names)
                            self.assertNotEqual(prompt.author.name, drawer, "not their own")
                        else:
                            self.assertTrue(prompt.premade, "their own premade one")
                            self.assertEqual(prompt.author.name, drawer)
                            self.assertNotEqual(prompt.subject.name, drawer, "not of themselves")
                    authors = sorted(p.author.name for p in drawn.values())
                    self.assertEqual(authors, sorted(drawn), "every prompt drawn once")
                    if shuffled_from_day is not None and writer_names:
                        subjects = {
                            p.author.name: p.subject.name
                            for d, p in drawn.items()
                            if d in writer_names
                        }
                        clashes = [
                            d for d, p in drawn.items() if d in writer_names and d == p.subject.name
                        ]
                        self.assertEqual(len(clashes), unavoidable_clashes(subjects))

    def test_the_premade_prompt_is_the_title_of_the_hint_they_got(self) -> None:
        server = self.server(4)
        self.write(server, 1, {0: 1, 1: 0})
        drawn = self.drawn(server, 1)
        for name in ("Robin", "Kim"):
            seat = next(s for s in server.seats if s.name == name)
            hint = days.assigned_hint(self.session, server, 1, seat)
            self.assertEqual(
                drawn[name].title, hint.premade_title if hint else days.FALLBACK_TITLE
            )
        self.assertEqual(drawn["Alex"].author.name, "Sam")
        self.assertEqual(drawn["Sam"].author.name, "Alex")

    def test_a_lone_prompt_goes_to_a_skipper_who_hands_theirs_to_its_author(self) -> None:
        swaps = set()
        for _ in range(6):
            server = self.server(5)
            self.write(server, 1, {0: 1})
            drawn = self.drawn(server, 1)
            (swap,) = [d for d, p in drawn.items() if p.author.name == "Alex"]
            self.assertNotEqual(swap, "Alex")
            self.assertFalse(drawn[swap].premade)
            self.assertEqual(drawn["Alex"].author.name, swap, "the skipper's premade one")
            self.assertTrue(drawn["Alex"].premade)
            for drawer, prompt in drawn.items():
                if drawer not in ("Alex", swap):
                    self.assertEqual(prompt.author.name, drawer)
            self.assertEqual(drawn, self.drawn(server, 1), "the same every time it's asked")
            swaps.add(swap)
        self.assertGreater(len(swaps), 1, "a skipper picked by chance")

    def test_nobody_wrote_one_so_everyone_draws_their_own(self) -> None:
        server = self.server(4)
        for drawer, prompt in self.drawn(server, 1).items():
            self.assertEqual(prompt.author.name, drawer)
            self.assertTrue(prompt.premade)

    def test_running_servers_hand_the_premade_ones_round_until_their_switch_day(self) -> None:
        for own_standins_from_day in (3, None):
            server = self.server(6, own_standins_from_day=own_standins_from_day)
            for day in range(1, 8):
                self.write(server, day, {0: 1, 1: 0})
                own = any(p.author.name == d for d, p in self.drawn(server, day).items())
                self.assertEqual(
                    own,
                    own_standins_from_day is not None and day >= own_standins_from_day,
                    (own_standins_from_day, day),
                )

    def test_games_launched_from_now_on_do_it_from_day_1(self) -> None:
        server = self.server(5, None, None)
        setup.launch(self.session, server)
        self.assertEqual(server.own_standins_from_day, 1)


if __name__ == "__main__":
    unittest.main()
