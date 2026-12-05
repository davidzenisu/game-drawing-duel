"""The premade prompts standing in for the ones nobody wrote portray the
players nobody picked that day yet, so each day's challengers portray as many
players as can be; on a tie, the fewest that day, then that week, then chance.
Never the author, nor the player who draws it (#240)."""

import random
import unittest
from collections import Counter
from datetime import UTC, datetime
from unittest import mock

from app import days
from app.models import Server
from tests.test_shuffle import HandoutTestCase


class PremadeSubjectTests(HandoutTestCase):
    def server(self, players: int, shuffled_from_day: int | None = 1) -> Server:
        """Launched after `days.OWN_STANDINS_FROM`, on day 40."""
        server = super().server(players, shuffled_from_day)
        server.launched_at = datetime(2026, 12, 7, tzinfo=UTC)
        self.session.commit()
        return server

    def portrayed(self, server: Server, day: int) -> dict[str, tuple[str, bool]]:
        """Every player's prompt of `day`, by author: its person and whether
        it's premade."""
        names = {s.id: s.name for s in server.seats}
        return {
            names[a]: (names[p.subject_seat_id], p.premade)
            for a, p in days.prompts_of(self.session, server, day).items()
        }

    def test_skipped_prompts_portray_who_the_written_ones_did_not(self) -> None:
        server = self.server(6)
        # Alex, Sam and Robin write prompts of Kim, Jo and Max.
        self.write(server, 1, {0: 3, 1: 4, 2: 5})
        prompts = self.portrayed(server, 1)
        premade = {subject for subject, is_premade in prompts.values() if is_premade}
        self.assertEqual(premade, {"Alex", "Sam", "Robin"})
        self.assertEqual(len({subject for subject, _ in prompts.values()}), 6)

    def test_as_many_players_as_can_be_portrayed_every_day(self) -> None:
        rng = random.Random(240)
        for players in range(3, 11):
            server = self.server(players)
            names = [s.name for s in days.active_seats(server)]
            for day in range(1, 8):
                self.write(
                    server,
                    day,
                    {
                        a: rng.choice([s for s in range(players) if s != a])
                        for a in range(players)
                        if rng.random() < 0.5
                    },
                )
                prompts = self.portrayed(server, day)
                drawers = {
                    days.author_for(self.session, server, day, d).name: d.name
                    for d in days.active_seats(server)
                }
                taken = Counter(s for s, premade in prompts.values() if not premade)
                # In roster order: a premade one portrays someone nobody did
                # yet whenever there's anyone left but its author and drawer.
                for author in names:
                    subject, premade = prompts[author]
                    if not premade:
                        continue
                    self.assertNotEqual(subject, author)
                    self.assertNotEqual(subject, drawers[author], "not its drawer")
                    free = [
                        n
                        for n in names
                        if taken[n] == 0 and n not in (author, drawers[author])
                    ]
                    if free:
                        self.assertIn(subject, free, (players, day, author))
                    taken[subject] += 1

    def test_a_tie_goes_to_whom_the_week_picked_least(self) -> None:
        server = self.server(3)
        alex, sam, robin = days.active_seats(server)
        # Alex writes one of Sam, Sam one of Alex: Robin's premade one has
        # Alex and Sam left, both portrayed once that day.
        self.write(server, 1, {0: 1, 1: 0})
        stored = days._stored_prompts(self.session, server, 1)
        for least, most in ((alex, sam), (sam, alex)):
            with mock.patch.object(
                days, "week_picks", return_value={least.id: 1, most.id: 4}
            ):
                subjects = days.premade_subjects(self.session, server, 1, stored, [robin])
            self.assertEqual(subjects[robin.id], least)

    def test_the_skipper_who_draws_a_lone_prompt_hands_over_one_not_of_its_author(
        self,
    ) -> None:
        for _ in range(12):
            server = self.server(4)
            self.write(server, 1, {0: 1})
            alex = days.active_seats(server)[0]
            (swap,) = [
                d
                for d in days.active_seats(server)
                if days.author_for(self.session, server, 1, d) == alex
            ]
            drawn = days.prompt_to_draw(self.session, server, 2, alex)
            self.assertEqual(drawn.author, swap, "the skipper's premade one")
            self.assertNotEqual(drawn.subject, alex)

    def test_speed_sessions_balance_the_day_alone(self) -> None:
        server = self.server(5)
        server.is_test, server.mode = False, "speed"
        self.session.commit()
        authors = days.active_seats(server)
        with mock.patch.object(days, "week_picks", side_effect=AssertionError):
            subjects = days.premade_subjects(self.session, server, 1, {}, authors)
        # Everyone once, unless the last one is left with only themselves.
        self.assertGreaterEqual(len(set(subjects.values())), 4)

    def test_the_same_every_time_it_is_asked(self) -> None:
        server = self.server(6)
        server.test_day = 2
        self.session.commit()
        self.write(server, 2, {0: 1})
        authors = [s for s in days.active_seats(server) if s.position]
        stored = days._stored_prompts(self.session, server, 2)
        first = days.premade_subjects(self.session, server, 2, stored, authors)
        again = days.premade_subjects(self.session, server, 2, stored, authors)
        self.assertEqual(first, again)


if __name__ == "__main__":
    unittest.main()
