"""The premade prompts standing in for the ones nobody wrote are stored once
their day is over, and every challenger links to the prompt it was drawn
from, so later rule changes never change what was drawn (#431)."""

import random
import unittest
from unittest import mock

from sqlalchemy import delete, func, select

from app import days, player_stats, prompt_links, request_cache
from app.models import ChallengerPrompt, Character, Server
from tests.test_finale import FinaleTestCase
from tests.test_shuffle import HandoutTestCase


class StoredPremadeTests(HandoutTestCase):
    def stored(self, server: Server, day: int) -> dict[str, ChallengerPrompt]:
        names = {s.id: s.name for s in server.seats}
        return {
            names[p.author_seat_id]: p
            for p in self.session.scalars(
                select(ChallengerPrompt).where(
                    ChallengerPrompt.day == day,
                    ChallengerPrompt.author_seat_id.in_([s.id for s in server.seats]),
                )
            )
        }

    def test_they_are_stored_the_first_time_a_day_that_is_over_is_asked_for(self) -> None:
        server = self.server(5)  # On day 40.
        self.write(server, 1, {0: 1, 2: 3})
        names = [s.name for s in days.active_seats(server)]
        self.assertEqual(len(self.stored(server, 1)), 2, "only the ones written")

        prompts = days.prompts_of(self.session, server, 1)
        stored = self.stored(server, 1)
        self.assertEqual(set(stored), set(names), "everyone's now")
        for name, prompt in stored.items():
            self.assertEqual(prompt.premade, name not in (names[0], names[2]))
            self.assertEqual(prompts[prompt.author_seat_id].id, prompt.id)
        for seat in days.active_seats(server):
            prompt = stored[seat.name]
            if prompt.premade:
                hint = days.assigned_hint(self.session, server, 1, seat)
                self.assertEqual(
                    prompt.title, hint.premade_title if hint else days.FALLBACK_TITLE
                )
                self.assertEqual(prompt.theme, days.challenger_theme(server, 1).value)

        days.prompts_of(self.session, server, 1)
        self.session.expire_all()
        self.assertEqual(len(self.stored(server, 1)), 5, "once only")

    def test_before_the_day_is_over_they_are_made_up_unsaved(self) -> None:
        server = self.server(4)
        server.test_day = 3
        self.session.commit()
        self.write(server, 3, {0: 1})
        prompts = days.prompts_of(self.session, server, 3)
        self.assertEqual(len(prompts), 4)
        self.assertEqual(sum(p.premade for p in prompts.values()), 3)
        self.assertEqual(len(self.stored(server, 3)), 1, "only the one written")

    def test_storing_them_twice_at_once_keeps_one_each(self) -> None:
        server = self.server(4)
        days.prompts_of(self.session, server, 2)
        # Another request storing them at the same time as this one.
        days._store_premade(self.session, server, 2, {}, days.active_seats(server))
        self.session.expire_all()
        self.assertEqual(len(self.stored(server, 2)), 4)

    def test_a_rule_change_leaves_the_stored_ones_alone(self) -> None:
        server = self.server(5)
        before = {
            d.name: days.prompt_to_draw(self.session, server, 2, d)
            for d in days.active_seats(server)
        }
        request_cache.clear(self.session)  # Asked afresh, as a later request.
        anyone = days.active_seats(server)[0]
        with mock.patch.object(
            days,
            "premade_subjects",
            lambda _session, _server, _day, _prompts, authors: {
                a.id: anyone for a in authors
            },
        ):
            after = {
                d.name: days.prompt_to_draw(self.session, server, 2, d)
                for d in days.active_seats(server)
            }
        self.assertEqual(
            {n: (p.subject.id, p.prompt_id) for n, p in before.items()},
            {n: (p.subject.id, p.prompt_id) for n, p in after.items()},
        )

    def test_only_the_prompts_players_wrote_count_as_done(self) -> None:
        server = self.server(4)
        self.write(server, 1, {0: 1})
        days.prompts_of(self.session, server, 1)
        done = player_stats._done(self.session, server, 1, 1)
        self.assertEqual(done.prompts, {(days.active_seats(server)[0].id, 1)})


class BackfillTests(HandoutTestCase):
    def test_challengers_drawn_before_link_to_the_prompts_they_were_drawn_from(
        self,
    ) -> None:
        rng = random.Random(431)
        servers = [self.server(5, shuffled_from_day=None), self.server(6)]
        expected = {}
        for server in servers:
            for day in range(1, 8):
                self.write(
                    server,
                    day,
                    {
                        a: rng.choice([s for s in range(5) if s != a])
                        for a in range(5)
                        if rng.random() < 0.6
                    },
                )
            for day in range(2, 8):
                for drawer in days.active_seats(server):
                    drawn = days.prompt_to_draw(self.session, server, day, drawer)
                    character = Character(
                        server_id=server.id,
                        artist=drawer,
                        subject=drawn.subject,
                        title=drawn.title,
                        rarity="hero",
                        prompt="challenger",
                        day=day,
                        theme=drawn.theme.value,
                    )
                    self.session.add(character)
                    self.session.flush()
                    expected[character.id] = (drawn.author.position, drawn.premade)
        self.session.commit()
        # As before: no premade prompts stored, no links.
        self.session.execute(delete(ChallengerPrompt).where(ChallengerPrompt.premade))
        self.session.commit()
        self.session.expire_all()

        prompt_links.store_all(self.session)

        characters = self.session.scalars(select(Character)).all()
        self.assertTrue(all(c.prompt_id is not None for c in characters))
        for server in servers:
            own = [c for c in characters if c.server_id == server.id]
            authors = days.prompt_authors(self.session, server, own)
            for c in own:
                self.assertEqual(authors[c.id], expected[c.id])
        premade = self.session.scalar(
            select(func.count()).where(ChallengerPrompt.premade)
        )
        self.assertGreater(premade, 0)


class DrawingLinkTests(FinaleTestCase):
    def test_a_drawn_challenger_links_to_the_prompt_it_was_drawn_from(self) -> None:
        with self.session_factory() as session:
            challengers = session.scalars(
                select(Character).where(Character.assignment_id.is_(None))
            ).all()
            self.assertTrue(challengers)
            for c in challengers:
                prompt = session.get(ChallengerPrompt, c.prompt_id)
                self.assertEqual(prompt.day, c.day - 1)
                self.assertEqual(prompt.subject_seat_id, c.subject_seat_id)
                self.assertEqual(prompt.title, c.title)


if __name__ == "__main__":
    unittest.main()
